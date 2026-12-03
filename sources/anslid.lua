-- Port de la fuente Anslid (LNReader, multisrc madara). Contrato: lnr/data/source.lua.
-- Sitio WordPress con el tema Madara: novelas en /novela/<slug>/, capítulos en
-- /novela/<slug>/capitulo-N/. La lista de capítulos llega por POST a .../ajax/chapters/
-- (más nuevos primero). Los capítulos de pago (con candado) no tienen enlace: se omiten.
local Http = require("lnr/data/http")
local Text = require("lnr/data/text")

local SITE = "https://anslid.com"
local MAX_HTML = 4 * 1024 * 1024

local Anslid = {
    id = "anslid",
    name = "Anslid",
    lang = "es",
    delay = 1,
}

-- HTML -----------------------------------------------------------------------

local function clean(s)
    return (Text.decode(s):gsub("\194\160", " "):gsub("%s+", " "):match("^ ?(.-) ?$"))
end

local function plain(html)
    return clean((html:gsub("<[^<>]*>", " ")))
end

local function attribute(attrs, name)
    name = name:gsub("%-", "%%-")
    return attrs:match("%s" .. name .. '%s*=%s*"([^"]*)"') or attrs:match("%s" .. name .. "%s*=%s*'([^']*)'")
end

-- Ruta dentro del sitio, o nil si el enlace es de otra web o "#".
local function sitePath(href)
    if not href then return nil end
    href = Text.decode(href)
    local path = href:match("^https?://w?w?w?%.?anslid%.com(/[^?#]*)") or href:match("^(/[^/][^?#]*)")
    return path
end

-- Contenido del primer <div> cuya clase contiene `class`, contando los div anidados.
local function divContent(html, class)
    local from
    for attrs, after in html:gmatch("<div(%s[^>]*)>()") do
        local c = " " .. (attribute(attrs, "class") or "") .. " "
        if c:find(" " .. class .. " ", 1, true) then
            from = after
            break
        end
    end
    if not from then return nil end
    local depth = 1
    for start, slash in html:gmatch("()<(/?)div%f[^%w]") do
        if start >= from then
            depth = depth + (slash == "/" and -1 or 1)
            if depth == 0 then return html:sub(from, start - 1) end
        end
    end
    return html:sub(from)
end

local function cover(html)
    local attrs = html:match("<img(%s[^>]*)>")
    if not attrs then return "" end
    local src = attribute(attrs, "data-src") or attribute(attrs, "src") or ""
    src = Text.decode(src)
    return src:match("^https?://") and src or ""
end

-- "Que Alguien Detenga al Papa Novela" -> "Que Alguien Detenga al Papa"
local function title(text)
    local t = clean(text)
    t = t:gsub("%s+[Nn]ovela%s+[Ee]spañol$", ""):gsub("%s+[Nn]ovela$", "")
    return t
end

local function get(path)
    local html, err = Http.getBinary(SITE .. path, MAX_HTML, nil, 60)
    if not html then return nil, "Anslid: " .. tostring(err) end
    return html
end

-- Listas -----------------------------------------------------------------------

local function listing(query, page)
    local html, err = Http.getBinary(SITE .. "/page/" .. page .. "/?" .. query, MAX_HTML, nil, 60)
    if not html then
        if err == "HTTP 404" then return {} end -- pasada la última página
        return nil, "Anslid: " .. tostring(err)
    end
    local out, seen = {}, {}
    local starts, blocks = {}, {}
    for at in html:gmatch("()c%-tabs%-item__content") do starts[#starts + 1] = at end
    for i, at in ipairs(starts) do blocks[i] = html:sub(at, (starts[i + 1] or #html + 1) - 1) end
    for _, block in ipairs(blocks) do
        local href, name = block:match('<div class="post%-title">.-<a%s[^>]*href="([^"]*)"[^>]*>(.-)</a>')
        local path = sitePath(href)
        if path and path:match("^/novela/[^/]+/$") and not seen[path] then
            seen[path] = true
            out[#out + 1] = { name = title(plain(name)), path = path, cover = cover(block) }
        end
    end
    return out
end

function Anslid.popularNovels(page)
    return listing("s=&post_type=wp-manga&m_orderby=views", page)
end

function Anslid.searchNovels(term, page)
    term = term:match("^%s*(.-)%s*$")
    if term == "" then return {} end
    return listing("s=" .. Http.encode(term) .. "&post_type=wp-manga", page)
end

-- Novela -----------------------------------------------------------------------

-- Valor de un bloque "post-content_item" según su encabezado (h5).
local function field(html, ...)
    for item in html:gmatch('<div class="post%-content_item[^"]*">(.-)</div>%s*</div>') do
        local heading = plain(item:match("<h5>(.-)</h5>") or ""):lower()
        for _, want in ipairs{ ... } do
            if heading:find(want, 1, true) then
                local value = item:match('class="summary%-content[^"]*">(.*)$') or ""
                value = plain(value):gsub(" ,", ",")
                return value ~= "N.A" and value or ""
            end
        end
    end
    return ""
end

local STATUS = { ongoing = "En curso", completed = "Finalizada", ["on hold"] = "En pausa",
    canceled = "Cancelada", cancelled = "Cancelada" }

local function chapters(path)
    local html, err = Http.post(SITE .. path .. "ajax/chapters/", MAX_HTML)
    if not html then return nil, "Anslid: " .. tostring(err) end
    local list, seen = {}, {}
    for item in html:gmatch('<li class="wp%-manga%-chapter(.-)</li>') do
        local href, name = item:match('<a%s[^>]*href="([^"]*)"[^>]*>(.-)</a>')
        local target = sitePath(href)
        if target and target:sub(1, #path) == path and #target > #path and not seen[target] then
            seen[target] = true
            list[#list + 1] = { name = plain(name), path = target }
        end
    end
    -- el sitio los da del más nuevo al más viejo
    local out = {}
    for i = #list, 1, -1 do out[#out + 1] = list[i] end
    local locked = select(2, html:gsub("premium%-block", ""))
    return out, locked
end

function Anslid.parseNovel(path)
    local html, err = get(path)
    if not html then return nil, err end
    local list, locked = chapters(path)
    if not list then return nil, locked end
    if #list == 0 then
        if locked > 0 then
            return nil, "Anslid: esta novela solo tiene capítulos de pago.", true
        end
        return nil, "Anslid: no se encontraron capítulos"
    end
    local name = html:match('<div class="post%-title">%s*<h1[^>]*>(.-)</h1>') or ""
    local summary = Text.paragraphs(divContent(html, "summary__content") or "")
    local status = field(html, "status", "estado")
    local image = html:match('<div class="summary_image">(.-)</div>') or ""
    return {
        id = path:match("^/novela/([^/]+)/$") or path,
        path = path,
        name = title(plain(name)),
        cover = cover(image),
        author = field(html, "author", "autor"),
        genres = field(html, "genre", "género"),
        status = STATUS[status:lower()] or status,
        summary = Text.escape(table.concat(summary, "\n")),
        chapters = list,
    }
end

-- Quick check: only the chapter list POST (1 request instead of 2, skips the novel page).
-- It is the whole free list, oldest first, so it can never hide a gap.
function Anslid.latestChapters(path)
    local list, locked = chapters(path)
    if not list then return nil, locked end
    if #list == 0 and locked > 0 then
        return nil, "Anslid: esta novela solo tiene capítulos de pago.", true
    end
    return list
end

-- Capítulo ---------------------------------------------------------------------

function Anslid.parseChapter(path)
    local html, err = get(path)
    if not html then return nil, err end
    local body = divContent(html, "text-left") or divContent(html, "reading-content")
    local lines = Text.richLines(body or "")
    local text = Text.plain(table.concat(lines, " "))
    if #text < 100 then
        return nil, "Anslid: el capítulo no tiene texto legible"
    end
    return table.concat(lines, "\n")
end

return Anslid
