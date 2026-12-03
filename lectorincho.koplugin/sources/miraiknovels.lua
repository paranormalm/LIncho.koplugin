-- Port de miraiknovels.ts (LNReader, v1.0.1). Contrato: lnr/source.lua.
-- El sitio es un WordPress con Divi: las listas salen de la API REST y cada novela es una
-- entrada con pestañas (una por volumen) que enlazan a los capítulos (/capitulo-online/...).
local Http = require("lnr/data/http")
local Text = require("lnr/data/text")

local str, list = Text.str, Text.list

local SITE = "https://miraik.nextnovels.com"
local HOST = "miraik.nextnovels.com"
local MAX_HTML = 4 * 1024 * 1024
local PAGE_SIZE = 20
local SEARCH_PAGE_SIZE = 100
local CATEGORIES = "28,13" -- novela ligera, novela web
-- Solo algunas novelas se leen en el sitio (las demás son descargas PDF/EPUB): buscar este
-- texto en las entradas encuentra las que enlazan a capítulos en línea.
local READABLE_MARKER = "capitulo-online"

local MiraiK = {
    id = "miraiknovels",
    name = "MiraiK Novels",
    lang = "es",
    delay = 0.5,
}

-- Texto y HTML ---------------------------------------------------------------

local function clean(s)
    return (s:gsub("\194\160", " "):gsub("&nbsp;", " "):gsub("%s+", " "):match("^ ?(.-) ?$"))
end

local function anyCase(word)
    return (word:gsub("%a", function(c) return "[" .. c:lower() .. c:upper() .. "]" end))
end

local function removeElements(html, names)
    html = html:gsub("<!%-%-.-%-%->", "")
    for _, name in ipairs(names) do
        html = html:gsub("<" .. anyCase(name) .. "%f[^%a].-</" .. anyCase(name) .. "%s*>", "")
    end
    return html
end

local BLOCK = { br = true, div = true, p = true, li = true, ul = true, ol = true, tr = true,
    table = true, blockquote = true, hr = true, h1 = true, h2 = true, h3 = true, h4 = true,
    h5 = true, h6 = true }

-- Líneas de texto plano de un fragmento: una por bloque o salto de línea.
local function lines(html)
    local s = html:gsub("[\r\n\t]+", " ")
    s = s:gsub("<[/!]?(%a%w*)[^<>]*>", function(tag) return BLOCK[tag:lower()] and "\n" or "" end)
    s = Text.decode(s)
    local out = {}
    for raw in s:gmatch("[^\n]+") do
        local line = clean(raw)
        if line ~= "" then out[#out + 1] = line end
    end
    return out
end

local function textOf(html)
    return clean(table.concat(lines(html), " "))
end

local function attribute(attrs, name)
    -- "-" is special in Lua patterns: "data-src" must match a real hyphen
    local prefix = "%s" .. anyCase(name):gsub("%-", "%%-") .. "%s*=%s*"
    local value = attrs:match(prefix .. '"([^"]*)"') or attrs:match(prefix .. "'([^']*)'")
    return value and Text.decode(value)
end

local function hasClass(attrs, name)
    local class = attribute(attrs, "class")
    return class ~= nil and (" " .. class:gsub("%s+", " ") .. " "):find(" " .. name .. " ", 1, true) ~= nil
end

-- Contenido de la etiqueta que se abre justo antes de `from`, contando las anidadas.
local function inner(html, tag, from)
    local depth, pos = 1, from
    local pattern = "()<(/?)" .. anyCase(tag) .. "%f[^%w]"
    while true do
        local start, slash = html:match(pattern, pos)
        if not start then return html:sub(from) end
        depth = depth + (slash == "/" and -1 or 1)
        if depth == 0 then return html:sub(from, start - 1) end
        pos = start + 1
    end
end

-- Contenido de cada <tag> que tenga la clase `name`, en orden.
local function elements(html, tag, name)
    local out = {}
    for attrs, from in html:gmatch("<" .. anyCase(tag) .. "(%s[^>]*)>()") do
        if hasClass(attrs, name) then out[#out + 1] = inner(html, tag, from) end
    end
    return out
end

-- Content of each <tag> having one of the classes in `names`, in page order: { class, html }
local function elementsAny(html, tag, names)
    local out = {}
    for attrs, from in html:gmatch("<" .. anyCase(tag) .. "(%s[^>]*)>()") do
        for _, name in ipairs(names) do
            if hasClass(attrs, name) then
                out[#out + 1] = { class = name, html = inner(html, tag, from) }
                break
            end
        end
    end
    return out
end

-- Todos los enlaces: { href, inner }
local function links(html)
    local out = {}
    for attrs, text in html:gmatch("<[aA](%s[^>]*)>(.-)</[aA]%s*>") do
        out[#out + 1] = { href = attribute(attrs, "href"), inner = text }
    end
    return out
end

-- Minúsculas, con las tildes de "Géneros" y "Sinópsis" quitadas.
local function lower(s)
    return (s:lower():gsub("\195[\169\137]", "e"):gsub("\195[\179\147]", "o"))
end

-- Títulos --------------------------------------------------------------------

local DASHES = { "", "%-", "–", "—" }
local TITLE_SUFFIXES, SITE_SUFFIXES = {}, {}
for _, dash in ipairs(DASHES) do
    for _, kind in ipairs{ "", "%s+ligera", "%s+web" } do
        for _, adult in ipairs{ "", "%s*%+%s*18" } do
            -- "ñ" se cambia por "n~" antes de buscar (mismo número de bytes)
            TITLE_SUFFIXES[#TITLE_SUFFIXES + 1] = "%s*" .. dash .. "%s*novela" .. kind .. adult
                .. "%s+en%s+espan~?ol%s*$"
        end
    end
    if dash ~= "" then SITE_SUFFIXES[#SITE_SUFFIXES + 1] = "%s*" .. dash .. "%s*miraik%s*$" end
end
SITE_SUFFIXES[#SITE_SUFFIXES + 1] = "%s*|%s*miraik%s*$"

local function cutSuffix(t, patterns)
    local low = t:lower():gsub("\195[\145\177]", "n~")
    local cut
    for _, pattern in ipairs(patterns) do
        local at = low:match("()" .. pattern)
        if at and (not cut or at < cut) then cut = at end
    end
    return cut and t:sub(1, cut - 1) or t
end

-- "Gosick &#8211; Novela Ligera en Español" -> "Gosick"
local function cleanTitle(title)
    local decoded = clean(Text.decode(title))
    local t = clean(cutSuffix(cutSuffix(decoded, SITE_SUFFIXES), TITLE_SUFFIXES))
    return t ~= "" and t or decoded
end

-- Rutas ----------------------------------------------------------------------

local function toPath(url)
    local path = url:match("^https?://[^/]+([^?#]*)") or url:match("^[^?#]*")
    return path ~= "" and path or "/"
end

-- Los enlaces a capítulos se normalizan a /capitulo-online/<slug>/: algunas listas traen
-- parámetros, la barra final de menos o de más, o la carpeta mal escrita.
local function chapterPath(href)
    if not href then return nil end
    href = clean(href)
    if href:sub(1, 2) == "//" then href = "https:" .. href end
    local path
    local scheme, host, rest = href:match("^(%a[%w+.%-]*)://([^/?#]*)([^?#]*)")
    if scheme then
        if scheme:lower() ~= "https" or host:lower():gsub(":443$", "") ~= HOST then return nil end
        path = rest
    elseif href:match("^%a[%w+.%-]*:") then
        return nil
    else
        path = href:match("^[^?#]*")
    end
    local segments = {}
    for segment in path:gmatch("[^/]+") do segments[#segments + 1] = segment end
    if #segments > 1 and segments[1]:sub(1, 8) == "capitulo" then
        return "/" .. READABLE_MARKER .. "/" .. segments[#segments] .. "/"
    end
end

local function unescapeURL(s)
    return (s:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
end

-- Listas (API REST de WordPress) ---------------------------------------------

local function listNovels(query)
    local posts, err = Http.getJSON(SITE .. "/wp-json/wp/v2/posts?" .. query
        .. "&_embed=wp:featuredmedia&_fields=id,link,title,_links,_embedded")
    if not posts then
        -- WordPress responde 400 cuando la página pedida pasa de la última
        if tostring(err):match("HTTP 400$") then return {} end
        return nil, "MiraiK Novels: " .. tostring(err)
    end
    return posts
end

local function novelItems(posts)
    local out = {}
    for _, post in ipairs(list(posts)) do
        local link = type(post) == "table" and str(post.link) or ""
        if link ~= "" then
            local embedded = list(post._embedded)
            local media = list(list(embedded["wp:featuredmedia"])[1])
            local sizes = list(list(media.media_details).sizes)
            local medium = str(list(sizes.medium).source_url)
            out[#out + 1] = {
                name = cleanTitle(str(list(post.title).rendered)),
                path = toPath(link),
                cover = medium ~= "" and medium or str(media.source_url),
            }
        end
    end
    return out
end

function MiraiK.popularNovels(page)
    local posts, err = listNovels("categories=" .. CATEGORIES .. "&search=" .. READABLE_MARKER
        .. "&per_page=" .. PAGE_SIZE .. "&page=" .. page .. "&orderby=modified&order=desc")
    if not posts then return nil, err end
    return novelItems(posts)
end

-- Solo se muestran las novelas que se pueden leer en línea (ver READABLE_MARKER).
function MiraiK.searchNovels(term, page)
    term = clean(term)
    if term == "" then return {} end
    local found, err = listNovels("categories=" .. CATEGORIES .. "&search=" .. Http.encode(term)
        .. "&per_page=" .. SEARCH_PAGE_SIZE .. "&page=" .. page)
    if not found then return nil, err end
    local readable = listNovels("categories=" .. CATEGORIES .. "&search=" .. READABLE_MARKER
        .. "&per_page=" .. SEARCH_PAGE_SIZE)
    if readable then
        local links_ok, kept = {}, {}
        for _, post in ipairs(list(readable)) do
            if type(post) == "table" then links_ok[str(post.link)] = true end
        end
        for _, post in ipairs(list(found)) do
            if type(post) == "table" and links_ok[str(post.link)] then kept[#kept + 1] = post end
        end
        found = kept
    end
    return novelItems(found)
end

-- Novela ---------------------------------------------------------------------

local function page(path)
    local html, err = Http.getBinary(SITE .. path, MAX_HTML)
    if not html then return nil, "MiraiK Novels: " .. tostring(err) end
    html = removeElements(html, { "script", "style", "noscript" })
    local content = elements(html, "div", "entry-content")[1]
    if not content then return nil, "MiraiK Novels: la página no tiene contenido" end
    return html, content
end

local function meta(html, property)
    for attrs in html:gmatch("<[mM][eE][tT][aA](%s[^>]*)>") do
        if attribute(attrs, "property") == property then return attribute(attrs, "content") end
    end
end

local function status(text)
    local s = lower(text)
    local function has(...)
        for _, word in ipairs{ ... } do
            if s:find(word, 1, true) then return true end
        end
    end
    if has("abandon", "cancel", "dropped") then return "Cancelada" end
    if has("paus", "hiato", "hiatus") then return "En pausa" end
    if has("finaliz", "complet", "terminad") then return "Finalizada" end
    if has("progreso", "curso") then return "En curso" end
    return ""
end

-- Texto de las pestañas de detalles: "Autor: X", "Ilustrador: Y"...
local function detail(content, label)
    for _, tab in ipairs(elements(content, "div", "et_pb_tab_content")) do
        local s = tab:gsub("</[pP]%s*>", "\n"):gsub("<[bB][rR]%s*/?>", "\n"):gsub("<[^>]+>", "")
        for line in s:gmatch("[^\n]+") do
            local at = line:lower():match("^%s*" .. label .. "e?s?%s*:%s*()")
            if at then
                local value = clean(Text.decode(line:sub(at)))
                if value ~= "" then return value end
            end
        end
    end
end

local function chapters(content)
    local tabs
    for _, block in ipairs(elements(content, "div", "et_pb_tabs")) do
        if block:find("/capitulo", 1, true) then tabs = block break end
    end
    if not tabs then return {} end

    local volumes = {}
    local controls = elements(tabs, "ul", "et_pb_tabs_controls")[1] or ""
    for item in controls:gmatch("<[lL][iI]%f[^%w][^>]*>(.-)</[lL][iI]%s*>") do
        volumes[#volumes + 1] = textOf(item)
    end

    local out, seen = {}, {}
    for index, pane in ipairs(elements(tabs, "div", "et_pb_tab")) do
        for _, link in ipairs(links(pane)) do
            local path = link.href and link.href:find("/capitulo", 1, true) and chapterPath(link.href)
            if path and not seen[path] then
                seen[path] = true
                local title = textOf(link.inner)
                if title == "" then title = unescapeURL(path:match("([^/]+)/$")) end
                local volume = #volumes > 1 and volumes[index] or ""
                out[#out + 1] = { name = volume ~= "" and (volume .. " - " .. title) or title, path = path,
                    volume = tostring(index) }
            end
        end
    end
    return out
end

function MiraiK.parseNovel(path)
    local html, content = page(path)
    if not html then return nil, content end

    local name = cleanTitle(meta(html, "og:title") or html:match("<[tT][iI][tT][lL][eE][^>]*>(.-)</") or "")
    local cover = meta(html, "og:image")
    if not cover or cover == "" then
        local image = elements(content, "div", "et_pb_image_0")[1] or ""
        local attrs = image:match("<[iI][mM][gG](%s[^>]*)>")
        cover = attrs and attribute(attrs, "data-src") or ""
    end

    -- El módulo de texto que sigue a una etiqueta ("Estado:", "Géneros:", "Sinópsis").
    local modules = elements(content, "div", "et_pb_text_inner")
    local function afterLabel(pattern)
        for i, module in ipairs(modules) do
            if lower(textOf(module)):match(pattern) then return modules[i + 1] end
        end
    end

    local genres = {}
    for _, link in ipairs(links(afterLabel("^generos%s*:?%s*$") or "")) do
        local genre = textOf(link.inner)
        if genre ~= "" then genres[#genres + 1] = genre end
    end

    local synopsis = afterLabel("^sinopsis$")

    local list_ = chapters(content)
    if #list_ == 0 then
        return nil, "MiraiK Novels: esta novela no tiene capítulos para leer en línea "
            .. "(el sitio solo ofrece descargas o enlaces externos).", true
    end

    return {
        path = path,
        name = name ~= "" and name or "Sin título",
        cover = cover,
        author = detail(content, "autor"),
        status = status(textOf(afterLabel("^estado%s*:?%s*$") or "")),
        genres = genres,
        summary = Text.escape(table.concat(synopsis and lines(synopsis) or {}, "\n")),
        chapters = list_,
    }
end

-- Capítulo -------------------------------------------------------------------

-- A wide, thin picture (e.g. the 300x67 butterfly) is a scene-break ornament, not an illustration.
local function ornament(attrs, src)
    local w, h = tonumber(attribute(attrs, "width")), tonumber(attribute(attrs, "height"))
    if not (w and h) then w, h = src:match("%-(%d+)x(%d+)%.%w+$"); w, h = tonumber(w), tonumber(h) end
    return w and h and h > 0 and h <= 120 and w >= 3 * h
end

local function imageTag(attrs)
    local src = attribute(attrs, "data-src")
    if not src or src == "" then src = attribute(attrs, "src") or "" end
    if ornament(attrs, src) then return "<hr/>" end
    -- la imagen original en vez de la miniatura "-201x300"
    if src:match("^https?:") then src = src:gsub("%-%d+x%d+(%.%w+)$", "%1") end
    return '<img src="' .. Text.escape(src) .. '" alt="' .. Text.escape(attribute(attrs, "alt") or "") .. '"/>'
end

function MiraiK.parseChapter(path)
    local html, content = page(path)
    if not html then return nil, content end
    -- La primera sección tiene el capítulo; la segunda, "entradas relacionadas".
    local section = elements(content, "div", "et_pb_section")[1] or ""
    -- Text modules hold the chapter; "code" modules hold pictures only (cover, illustrations).
    local modules = elementsAny(section, "div", { "et_pb_text_inner", "et_pb_code_inner" })
    local texts = 0
    for _, m in ipairs(modules) do if m.class == "et_pb_text_inner" then texts = texts + 1 end end
    -- Un primer módulo de texto corto es solo el título, que el texto siguiente repite.
    local body, skip = {}, texts > 1
    for _, m in ipairs(modules) do
        if m.class == "et_pb_code_inner" then
            for tag in m.html:gmatch("<[iI][mM][gG]%s[^>]*>") do body[#body + 1] = "<p>" .. tag .. "</p>" end
        elseif skip then skip = false
        else body[#body + 1] = m.html end
    end

    local s = removeElements(table.concat(body, "\n"), { "iframe", "form" })
    -- Sin atributos; los enlaces (notas al pie que no existen aquí) se quitan dejando su texto.
    s = s:gsub("<(/?)(%a%w*)(%f[^%w][^>]*)>", function(slash, tag, attrs)
        tag = tag:lower()
        if tag == "a" then return "" end
        if tag == "img" then return slash == "" and imageTag(attrs) or "" end
        return "<" .. slash .. tag .. (attrs:match("/%s*$") and "/" or "") .. ">"
    end)
    s = s:gsub("<p>(.-)</p>", function(text)
        if textOf(text) == "" and not text:find("<img", 1, true) and not text:find("<hr", 1, true) then return "" end
    end)
    s = clean(s)

    local _, length = textOf(s):gsub("[%z\1-\127\194-\244][\128-\191]*", "")
    if length < 100 then return nil, "MiraiK Novels: no se encontró el texto del capítulo." end
    return s
end

return MiraiK
