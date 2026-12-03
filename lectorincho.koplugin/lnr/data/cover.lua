-- Portadas. Una portada que falla nunca es un error fatal.
-- Nada de aquí usa Trapper ni la interfaz.
local logger = require("logger")
local util = require("util")
local Http = require("lnr/data/http")
local Library = require("lnr/data/library")

local Cover = {}

Cover.MAX_BYTES = 3 * 1024 * 1024

-- Devuelve extensión y tipo MIME según los primeros bytes, o nil si no es una imagen.
function Cover.detect(data)
    if type(data) ~= "string" then return nil end
    if data:sub(1, 3) == "\255\216\255" then return "jpg", "image/jpeg" end
    if data:sub(1, 4) == "\137PNG" then return "png", "image/png" end
    if data:sub(1, 4) == "GIF8" then return "gif", "image/gif" end
    if data:sub(1, 4) == "RIFF" and data:sub(9, 12) == "WEBP" then return "webp", "image/webp" end
end

-- BLOQUEANTE: llamar solo desde dentro de un subproceso que ya exista.
-- Devuelve los bytes de la imagen, o nil. Nunca lanza errores.
function Cover.download(url, headers)
    if type(url) ~= "string" or url == "" then return nil end
    local ok, data, err = pcall(Http.getBinary, url, Cover.MAX_BYTES, headers)
    if ok and Cover.detect(data) then return data end
    logger.warn("LNReader: portada no disponible", url, ok and err or data)
end

-- Deja en dir solo los "keep" archivos más recientes y quita restos .tmp.
-- Es una caché: las portadas de la biblioteca viven en la carpeta de cada novela.
function Cover.prune(dir, keep)
    local lfs = require("libs/libkoreader-lfs")
    if lfs.attributes(dir, "mode") ~= "directory" then return end
    local files = {}
    for name in lfs.dir(dir) do
        local path = dir .. "/" .. name
        local info = lfs.attributes(path)
        if info and info.mode == "file" then
            if name:match("%.tmp$") then
                os.remove(path)
            else
                files[#files + 1] = { path = path, time = info.modification }
            end
        end
    end
    table.sort(files, function(a, b) return a.time > b.time end)
    for i = keep + 1, #files do os.remove(files[i].path) end
end

-- Ruta de una portada ya guardada como dir/name.ext, o nil.
function Cover.cached(dir, name)
    for _, ext in ipairs{ "jpg", "png", "gif", "webp" } do
        local path = dir .. "/" .. name .. "." .. ext
        if Library.exists(path) then return path end
    end
end

-- Guarda los bytes en dir/name.ext. Devuelve la ruta, o nil.
function Cover.write(dir, name, data, writeFile)
    local ext = Cover.detect(data)
    if not ext then return nil end
    util.makePath(dir)
    local path = dir .. "/" .. name .. "." .. ext
    if writeFile(path, data) then return path end
end

return Cover
