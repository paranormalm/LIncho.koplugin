-- NOVA (novelasligeras.net). Contrato: lnr/data/source.lua.
-- El sitio está detrás de Cloudflare: solo funciona con cookies copiadas del navegador
-- (ver cookies en lnr/data/http).
-- Novelas en /index.php/producto/<slug>/; capítulos en /index.php/AAAA/MM/DD/<slug>/,
-- agrupados bajo títulos "Volumen N" en la página de la novela.
local Http = require("lnr/data/http")
local JSON = require("json")
local Text = require("lnr/data/text")

local SITE = "https://novelasligeras.net"
local MAX_HTML = 6 * 1024 * 1024

local Nova = {
    id = "nova",
    name = "NOVA",
    lang = "es",
    delay = 1,
}

local function clean(s)
    return (Text.decode(s):gsub("\194\160", " "):gsub("%s+", " "):match("^ ?(.-) ?$"))
end

local function plain(html)
    return clean((html:gsub("<[^<>]*>", " ")))
end

local function sitePath(href)
    if not href then return nil end
    href = Text.decode(href):gsub("\\/", "/")
    return href:match("^https?://novelasligeras%.net(/[^?#]*)") or href:match("^(/[^/][^?#]*)")
end

local function get(path)
    local html, err = Http.getBinary(SITE .. path, MAX_HTML, nil, 60)
    if not html then return nil, "NOVA: " .. tostring(err) end
    return html
end

-- Listas -----------------------------------------------------------------------

local function listing(query, page)
    local html, err = Http.getBinary(SITE .. "/index.php/page/" .. page .. "/?" .. query, MAX_HTML, nil, 60)
    if not html then
        if err == "HTTP 404" then return {} end
        return nil, "NOVA: " .. tostring(err)
    end
    local out, seen = {}, {}
    for cell in html:gmatch('<div class="wf%-cell.-</article>') do
        local href, name = cell:match('<h4 class="entry%-title">%s*<a href="([^"]*)"[^>]*>(.-)</a>')
        local path = sitePath(href)
        if path and not seen[path] then
            seen[path] = true
            local cover = cell:match('data%-src="(https?://[^"]*)"') or ""
            out[#out + 1] = { name = plain(name), path = path, cover = Text.decode(cover) }
        end
    end
    return out
end

function Nova.popularNovels(page)
    return listing("post_type=product&orderby=popularity", page)
end

function Nova.searchNovels(term, page)
    term = term:match("^%s*(.-)%s*$")
    if term == "" then return {} end
    if page > 1 then
        return listing("s=" .. Http.encode(term) .. "&post_type=product&title=1&excerpt=1&orderby=popularity&ixwps=1", page)
    end
    local body, err = Http.post(SITE .. "/wp-admin/admin-ajax.php?limit=30&order=DESC&order_by=title"
        .. "&product_thumbnails=1&title=1&excerpt=1&categories=1&attributes=1&tags=1", MAX_HTML,
        "action=product_search&product-search=1&product-query=" .. Http.encode(term))
    if not body then return nil, "NOVA: " .. tostring(err) end
    local ok, data = pcall(JSON.decode, body)
    if not ok or type(data) ~= "table" then return nil, "NOVA: respuesta de búsqueda no válida" end
    local out = {}
    for _, item in ipairs(data) do
        local path = type(item) == "table" and sitePath(item.url)
        if path and type(item.title) == "string" then
            out[#out + 1] = { name = clean(item.title), path = path,
                cover = type(item.thumbnail) == "string" and item.thumbnail or "" }
        end
    end
    return out
end

-- Novela -----------------------------------------------------------------------

local function attr(html, name)
    local cell = html:match('attribute_pa_' .. name .. '">.-<td[^>]*>(.-)</td>')
    return cell and plain(cell) or ""
end

function Nova.parseNovel(path)
    local html, err = get(path)
    if not html then return nil, err end
    -- títulos "Volumen N" y enlaces de capítulo, en el orden de la página
    local marks = {}
    for at, t in html:gmatch('()<div class="dt%-fancy%-title">(.-)</div>') do
        local title = plain(t)
        if title:match("^Volumen") then marks[#marks + 1] = { at = at, volume = title } end
    end
    if #marks == 0 then return nil, "NOVA: no se encontraron volúmenes" end
    local chapters, seen, m = {}, {}, 1
    for at, href, name in html:gmatch('()<div class="post%-content"><p><a href="([^"]*)"[^>]*>(.-)</a>') do
        while marks[m + 1] and marks[m + 1].at < at do m = m + 1 end
        local target = sitePath(href)
        if at > marks[1].at and target and target:match("^/index%.php/%d%d%d%d/") and not seen[target] then
            seen[target] = true
            chapters[#chapters + 1] = { name = plain(name), path = target, volume = marks[m].volume }
        end
    end
    if #chapters == 0 then return nil, "NOVA: no se encontraron capítulos" end
    local gallery = html:match('woocommerce%-product%-gallery__image.-<img(%s[^>]*)>') or ""
    local summary = Text.paragraphs(html:match('short%-description">(.-)</div>') or "")
    return {
        id = path:match("/producto/([^/]+)/") or path,
        path = path,
        name = plain(html:match("<h1[^>]*>(.-)</h1>") or ""),
        cover = Text.decode(gallery:match('%ssrc="(https?://[^"]*)"') or ""),
        author = attr(html, "escritor"),
        status = attr(html, "estado"),
        summary = Text.escape(table.concat(summary, "\n")),
        chapters = chapters,
    }
end

-- Capítulo ---------------------------------------------------------------------

function Nova.parseChapter(path)
    local html, err = get(path)
    if not html then return nil, err end
    local from = html:find('wpb_text_column wpb_content_element', 1, true)
    if not from then return nil, "NOVA: el capítulo no tiene texto" end
    local body = html:sub(from)
    local stop = body:find('<div class="vc_row', 1, true)
    if stop then body = body:sub(1, stop - 1) end
    body = body:gsub("<center>.-</center>", "") -- anuncios
    local lines = Text.richLines(body:gsub("^[^>]*>", ""))
    local text = Text.plain(table.concat(lines, " "))
    if #text < 100 then return nil, "NOVA: el capítulo no tiene texto legible" end
    return table.concat(lines, "\n")
end

return Nova
