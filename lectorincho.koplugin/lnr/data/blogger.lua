-- Lectura de blogs de Blogger por su feed JSON (/feeds/posts/default?alt=json).
-- Lo usan las fuentes hechas en Blogger. Sin interfaz ni estado: corre en el subproceso.
local Http = require("lnr/data/http")
local Text = require("lnr/data/text")

local str, list = Text.str, Text.list

local Blogger = {}

Blogger.PAGE = 150 -- máximo de entradas que Blogger da por petición

-- "https://x.blogspot.com/2023/01/a.html" -> "/2023/01/a.html"
function Blogger.path(url)
    return str(url):match("^https?://[^/]+([^?#]*)")
end

local function text(v)
    return type(v) == "table" and str(v["$t"]) or ""
end

-- Entrada del feed -> { title, path, content, cover, labels = {...} } (path nil si falta).
function Blogger.entry(e)
    if type(e) ~= "table" then return nil end
    local path
    for _, link in ipairs(list(e.link)) do
        if type(link) == "table" and link.rel == "alternate" then path = Blogger.path(link.href) end
    end
    local labels = {}
    for _, c in ipairs(list(e.category)) do
        if type(c) == "table" and str(c.term) ~= "" then labels[#labels + 1] = str(c.term) end
    end
    local thumb = type(e["media$thumbnail"]) == "table" and str(e["media$thumbnail"].url) or ""
    return {
        title = Text.decode(text(e.title)):match("^%s*(.-)%s*$"),
        path = path,
        content = text(e.content),
        cover = Blogger.cover(thumb),
        labels = labels,
    }
end

-- Blogger sirve las imágenes en cualquier tamaño: se pide una de 400 px.
function Blogger.cover(src)
    src = str(src)
    if src == "" or src:match("^data:") then return "" end
    if src:sub(1, 2) == "//" then src = "https:" .. src end
    if not src:match("^https?://") then return "" end
    src = src:gsub("=[ws]%d+[%w%-]*$", "=s400")
    src = src:gsub("/s%d+[%w%-]*/", "/s400/"):gsub("/w%d+%-h%d+[%w%-]*/", "/s400/")
    return src
end

-- Lista de entradas de un feed. site: "https://x.blogspot.com"; query: lo que va tras "?alt=json".
-- kind: "posts" (por defecto) o "pages" (las páginas fijas, /p/x.html).
function Blogger.feed(site, label, query, kind)
    local url = site .. "/feeds/" .. (kind or "posts") .. "/default"
    if label then url = url .. "/-/" .. Http.encode(label) end
    local data, err = Http.getJSON(url .. "?alt=json" .. (query or ""))
    if not data then return nil, err end
    local feed = type(data.feed) == "table" and data.feed or {}
    local out = {}
    for _, e in ipairs(list(feed.entry)) do
        local item = Blogger.entry(e)
        if item and item.path then out[#out + 1] = item end
    end
    return out
end

-- Todas las entradas de una etiqueta, de la más nueva a la más vieja (hasta `pages` páginas).
function Blogger.label(site, label, pages)
    local all = {}
    for page = 1, pages or 10 do
        local start = (page - 1) * Blogger.PAGE + 1
        local items, err = Blogger.feed(site, label,
            "&start-index=" .. start .. "&max-results=" .. Blogger.PAGE)
        if not items then return nil, err end
        for _, item in ipairs(items) do all[#all + 1] = item end
        if #items < Blogger.PAGE then break end
    end
    return all
end

-- Una entrada por su ruta ("/2023/01/a.html", o una página "/p/a.html"), o nil y mensaje.
function Blogger.post(site, path)
    local kind = path:match("^/p/") and "pages" or "posts"
    local items, err = Blogger.feed(site, nil, "&path=" .. Http.encode(path), kind)
    if not items then return nil, err end
    for _, item in ipairs(items) do
        if item.path == path then return item end
    end
    return nil, "la entrada no está en el feed"
end

-- Texto de una entrada en párrafos, ya escapado. Une las líneas partidas dentro de un párrafo
-- (el HTML pegado desde Word trae saltos de línea a mitad de frase).
function Blogger.paragraphs(html)
    local lines = Text.paragraphs((str(html):gsub("[\r\n\t]+", " ")))
    local out = {}
    for _, line in ipairs(lines) do
        line = line:gsub("\194\160", " "):match("^%s*(.-)%s*$")
        if line ~= "" then out[#out + 1] = Text.escape(line) end
    end
    return out
end

-- Texto de un capítulo para guardar: líneas con solo <b>/<i> y <hr/> (Text.richLines), sin
-- imágenes (en estos blogs son la portada repetida o anuncios). Las sinopsis usan `paragraphs`.
function Blogger.chapterLines(html)
    return Text.richLines((str(html):gsub("[\r\n\t]+", " ")), true)
end

return Blogger
