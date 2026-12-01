-- Imágenes dentro de los capítulos de novela: se bajan con el capítulo (en el subproceso),
-- se guardan junto a su texto en chapters/<md5>.img/1.webp, 2.jpg… y van al libro.
-- El número es el orden de la imagen en el texto del capítulo (sin repetidas).
local lfs = require("libs/libkoreader-lfs")
local Text = require("lnr/data/text")

local Pictures = {
    MAX = 40, -- por capítulo: una página llena de imágenes haría el libro lentísimo en el Kindle
}

local EXT = { jpg = "image/jpeg", png = "image/png", gif = "image/gif", webp = "image/webp" }
Pictures.MIME = EXT

-- Direcciones de las imágenes del capítulo, en orden y sin repetir.
function Pictures.urls(content, md)
    local out, seen = {}, {}
    for _, b in ipairs(Text.rich(content, md)) do
        if b.kind == "img" and not seen[b.src] then
            seen[b.src] = true
            out[#out + 1] = b.src
        end
    end
    return out
end

-- Tamaño máximo de una imagen guardada (Paperwhite 10: 1072x1448). Más chica pesa menos y abre
-- más rápido; el lector puede verla entera con una pulsación larga.
Pictures.MAX_WIDTH = 1072
Pictures.MAX_HEIGHT = 650 -- ~45 % de la página: nunca ocupa una página sola
Pictures.MAX_PIXELS = 25000000 -- más grande que esto no se toca (memoria del Kindle)
Pictures.QUALITY = 80

-- Nuevo tamaño para w x h dentro del máximo (sin agrandar nunca).
function Pictures.fit(w, h)
    local scale = math.min(1, Pictures.MAX_WIDTH / w, Pictures.MAX_HEIGHT / h)
    return math.max(1, math.floor(w * scale + 0.5)), math.max(1, math.floor(h * scale + 0.5))
end

-- BLOQUEANTE (subproceso). La imagen como JPG gris y achicado, o nil para guardarla como vino
-- (lo que falle: memoria, formato raro). Lo transparente queda blanco. tmp: archivo de trabajo.
function Pictures.grey(data, tmp)
    local ok, out = pcall(function()
        local ffi = require("ffi")
        local BB = require("ffi/blitbuffer")
        local RenderImage = require("ui/renderimage")
        local Jpeg = require("ffi/jpeg")
        local bb = RenderImage:renderImageData(data, #data, false)
        if not bb then return end
        local w, h = bb:getWidth(), bb:getHeight()
        if w * h > Pictures.MAX_PIXELS then bb:free() return end
        local tw, th = Pictures.fit(w, h)
        if tw ~= w or th ~= h then
            local scaled = require("ffi/mupdf").scaleBlitBuffer(bb, tw, th)
            bb:free()
            bb = scaled
        end
        local rgb = BB.new(tw, th, BB.TYPE_BBRGB32)
        rgb:fill(BB.COLOR_WHITE)
        if bb:getType() == BB.TYPE_BBRGB32 then rgb:alphablitFrom(bb, 0, 0, 0, 0, tw, th)
        else rgb:blitFrom(bb, 0, 0, 0, 0, tw, th) end
        bb:free()
        local wrote = Jpeg.encodeToFile(tmp, ffi.cast("unsigned char *", rgb.data), tw, th, 4,
            Pictures.QUALITY, rgb.stride, ffi.C.TJSAMP_GRAY)
        rgb:free()
        if not wrote then return end
        local f = io.open(tmp, "rb")
        local bytes = f and f:read("*a")
        if f then f:close() end
        return bytes
    end)
    os.remove(tmp)
    if ok and out and out:sub(1, 3) == "\255\216\255" then return out end
end

-- BLOQUEANTE: solo dentro de un subproceso. Baja las imágenes a dir; la que falla se salta
-- (el capítulo se guarda igual). Devuelve cuántas guardó.
function Pictures.fetch(content, md, dir, headers, delay)
    local urls = Pictures.urls(content, md)
    if #urls == 0 then return 0 end
    local Cover = require("lnr/data/cover")
    local socket = require("socket")
    require("util").makePath(dir)
    local saved = 0
    for i = 1, math.min(#urls, Pictures.MAX) do
        if i > 1 then socket.sleep(delay or 0.3) end
        local data = Cover.download(urls[i], headers)
        local ext = Cover.detect(data)
        local small = ext and Pictures.grey(data, dir .. "/tmp.jpg")
        if small then data, ext = small, "jpg" end
        local f = ext and io.open(dir .. "/" .. i .. "." .. ext, "wb")
        if f then
            local ok = f:write(data)
            f:close()
            if ok then saved = saved + 1 else os.remove(dir .. "/" .. i .. "." .. ext) end
        end
    end
    return saved
end

-- { [número] = { path, ext } } de las imágenes guardadas en dir (vacío si no hay carpeta).
function Pictures.files(dir)
    local out = {}
    if not dir or lfs.attributes(dir, "mode") ~= "directory" then return out end
    pcall(function()
        for name in lfs.dir(dir) do
            local n, ext = name:match("^(%d+)%.(%a+)$")
            if n and EXT[ext] then out[tonumber(n)] = { path = dir .. "/" .. name, ext = ext } end
        end
    end)
    return out
end

local function removeDir(dir)
    if lfs.attributes(dir, "mode") ~= "directory" then return end
    for name in lfs.dir(dir) do
        if name ~= "." and name ~= ".." then os.remove(dir .. "/" .. name) end
    end
    lfs.rmdir(dir)
end
Pictures.remove = removeDir

-- Pasa las imágenes de una carpeta temporal a la del capítulo. Cada imagen nueva reemplaza
-- la del mismo número (1.webp vieja -> 1.jpg nueva); las que no se volvieron a bajar se quedan.
-- Si algo falla, el capítulo queda sin alguna imagen; nunca se pierde su texto.
function Pictures.move(from, to)
    local files = Pictures.files(from)
    if next(files) == nil then removeDir(from) return true end
    require("util").makePath(to)
    local old = Pictures.files(to)
    for n, file in pairs(files) do
        if old[n] then os.remove(old[n].path) end
        local name = file.path:match("[^/]+$")
        if not os.rename(file.path, to .. "/" .. name) then
            -- otra unidad (tarjeta, carpeta de datos): copiar y borrar
            local src = io.open(file.path, "rb")
            local data = src and src:read("*a")
            if src then src:close() end
            local dst = data and io.open(to .. "/" .. name, "wb")
            if dst then dst:write(data) dst:close() end
        end
    end
    removeDir(from)
    return true
end

-- Ancho y alto de un JPG leyendo solo su cabecera, o nil.
function Pictures.jpegSize(data)
    if type(data) ~= "string" or data:sub(1, 2) ~= "\255\216" then return nil end
    local pos = 3
    while pos + 8 <= #data do
        if data:byte(pos) ~= 255 then return nil end
        local marker = data:byte(pos + 1)
        local len = data:byte(pos + 2) * 256 + data:byte(pos + 3)
        if marker >= 192 and marker <= 207 and marker ~= 196 and marker ~= 200 and marker ~= 204 then
            local h = data:byte(pos + 5) * 256 + data:byte(pos + 6)
            local w = data:byte(pos + 7) * 256 + data:byte(pos + 8)
            return w, h
        end
        pos = pos + 2 + len
    end
end

-- Pictures still to get for a saved chapter: count of missing ones plus old ones (not a JPG,
-- or bigger than the current limits: saved before 0.69.0). 0 = nothing to do.
function Pictures.missing(content, md, dir)
    local raw = type(content) == "string" and content or ""
    if not (raw:find("![", 1, true) or raw:find("<img", 1, true)) then return 0 end
    local wanted = math.min(#Pictures.urls(raw, md), Pictures.MAX)
    if wanted == 0 then return 0 end
    local files, todo = Pictures.files(dir), 0
    for n = 1, wanted do
        local file = files[n]
        if not file or file.ext ~= "jpg" then
            todo = todo + 1
        else
            local f = io.open(file.path, "rb")
            local head = f and f:read(65536)
            if f then f:close() end
            local w, h = Pictures.jpegSize(head)
            if not w or w > Pictures.MAX_WIDTH or h > Pictures.MAX_HEIGHT then todo = todo + 1 end
        end
    end
    return todo
end

return Pictures
