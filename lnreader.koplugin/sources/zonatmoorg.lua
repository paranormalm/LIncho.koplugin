-- ZonaTMO (.org) (zonatmo.org, manga, Spanish). Contract: lnr/data/source.lua (kind = "manga").
-- A different site from zonatmo.to (sources/zonatmo.lua); separate id so saved books never mix.
-- Ported by hand from Keiyoushi's es.zonatmoorgunoriginal extension (src/es/zonatmoorgunoriginal in
-- github.com/keiyoushi/extensions-source, Apache-2.0, by the Keiyoushi contributors).
-- Lists come from <site>/biblioteca as JSON {html = ...}; manga and chapter pages are plain HTML;
-- page images live on storage.zonatmo.org (webp).
local Http = require("lnr/data/http")
local Sites = require("lnr/data/sites")
local Text = require("lnr/data/text")

local str = Text.str

local DEFAULT_SITE = "https://zonatmo.org"
local MAX_HTML = 4 * 1024 * 1024
local STATUS = { publishing = "En curso", ended = "Completado", hiatus = "En pausa", cancelled = "Cancelado" }

local function site() return Sites.base("zonatmoorg", DEFAULT_SITE) end
local function headers() return { Referer = site() .. "/" } end

local ZonaTMOOrg = {
    id = "zonatmoorg",
    name = "ZonaTMO (.org)",
    lang = "es",
    kind = "manga",
    site = DEFAULT_SITE,
    delay = 1,
    image_headers = headers,
}

-- One site page per second inside a subprocess (Keiyoushi allows 2 per second).
local last = 0
local function get(path, h)
    local socket = require("socket")
    local now = socket.gettime and socket.gettime() or os.time()
    if now - last < ZonaTMOOrg.delay then socket.sleep(ZonaTMOOrg.delay - (now - last)) end
    last = socket.gettime and socket.gettime() or os.time()
    return Http.getBinary(site() .. path, MAX_HTML, h or headers())
end

local function clean(s)
    s = Text.decode((str(s):gsub("<[^>]*>", " ")))
    return (s:gsub("\194\160", " "):gsub("%s+", " "):match("^ ?(.-) ?$"))
end

local function absolute(url)
    url = Text.decode(str(url))
    if url:sub(1, 2) == "//" then return "https:" .. url end
    if url:sub(1, 1) == "/" then return site() .. url end
    return url ~= "" and url or nil
end

-- Path inside the site, without the address (so a new address keeps working).
local function sitePath(href)
    href = Text.decode(str(href))
    return href:match("^https?://[^/]+(/.*)$") or href
end

-- "/library/<type>/<id>/<slug>" (also accepts a full address).
local function mangaPath(path)
    local kind, id, slug = sitePath(path):match("^/library/([%w%-]+)/(%d+)/([^/?#]+)")
    if id then return "/library/" .. kind .. "/" .. id .. "/" .. slug, id, kind end
end

-- The library list: JSON {html = "..."} with one div.element per manga.
local function library(query, page)
    local h = headers()
    h.Referer = site() .. "/biblioteca"
    h["X-Requested-With"] = "XMLHttpRequest"
    local body, err = get("/biblioteca?" .. query .. "&page=" .. page, h)
    if not body then return nil, err end
    local ok, data = pcall(require("json").decode, body)
    if not ok or type(data) ~= "table" or type(data.html) ~= "string" then
        return nil, "Respuesta no válida (no es JSON)"
    end
    local out, seen = {}, {}
    local html = data.html
    local from = html:find('class="element ', 1, true)
    while from do
        local nxt = html:find('class="element ', from + 1, true)
        local b = html:sub(from, (nxt or #html + 1) - 1)
        local path, _, kind = mangaPath(b:match('<a[^>]-href="([^"]*/library/[^"]+)"') or "")
        local name = clean(b:match('<h4[^>]-title="([^"]*)"') or "")
        -- novels have text chapters, not images
        if path and kind ~= "novel" and name ~= "" and not seen[path] then
            seen[path] = true
            out[#out + 1] = { name = name, path = path, cover = absolute(b:match('<img[^>]-%ssrc="([^"]+)"')) }
        end
        from = nxt
    end
    return out
end

-- Most liked first.
function ZonaTMOOrg.popularNovels(page)
    return library("title=&_pg=1&order_item=likes_count&order_dir=desc", page)
end

function ZonaTMOOrg.searchNovels(term, page)
    term = str(term):match("^%s*(.-)%s*$")
    if term == "" then return {} end
    return library("title=" .. Http.encode(term) .. "&_pg=1", page)
end

function ZonaTMOOrg.parseNovel(path)
    local mpath, id = mangaPath(path)
    if not mpath then return nil, "Dirección de manga no válida" end
    local html, err = get(mpath)
    if not html then return nil, err end
    local title = clean(html:match('<h1 class="zt%-hd__title"[^>]*>(.-)</h1>'))
    if title == "" then return nil, "No se encontró el título del manga" end
    local genres, seen = {}, {}
    local kicker = html:match('<p class="zt%-hd__kicker"[^>]*>(.-)</p>') or ""
    for _, attrs, g in kicker:gmatch("<(%a+)([^>]*)>(.-)</%1>") do
        g = clean(g)
        if g ~= "" and not attrs:find("zt-hd__state", 1, true) and not seen[g:lower()] then
            seen[g:lower()] = true
            genres[#genres + 1] = g:sub(1, 1):upper() .. g:sub(2)
        end
    end
    for g in html:gmatch('<a[^>]-class="zt%-hd__genre[^"]*"[^>]*>(.-)</a>') do
        g = clean(g)
        if g ~= "" and not seen[g:lower()] then
            seen[g:lower()] = true
            genres[#genres + 1] = g:sub(1, 1):upper() .. g:sub(2)
        end
    end
    local authors = {}
    local facts = html:match('<dl class="zt%-hd__facts"(.-)</dl>') or ""
    for _, role in ipairs({ "author", "artist" }) do
        for a in facts:gmatch('<a[^>]-href="[^"]*filter_by=' .. role .. '[^"]*"[^>]*>(.-)</a>') do
            authors[#authors + 1] = clean(a)
        end
    end
    local summary = html:match('<p[^>]-id="manga%-synopsis"[^>]*>(.-)</p>')
    if summary then
        summary = Text.decode((summary:gsub("<br%s*/?>", "\n"):gsub("<[^>]*>", "")))
        summary = summary:gsub("\r", ""):gsub("[ \t]+", " "):match("^%s*(.-)%s*$")
    end
    -- one row per chapter number, newest first; a row may hold uploads from several groups
    local rows, seenc, chapters = {}, {}, {}
    local from = html:find('upload%-link" data%-chapter%-number="')
    while from do
        local nxt = html:find('upload%-link" data%-chapter%-number="', from + 1)
        local b = html:sub(from, (nxt or #html + 1) - 1)
        local num = b:match('data%-chapter%-number="([^"]*)"')
        local ups = {}
        local at = b:find('href="[^"]*/view_uploads/%d+"')
        while at do
            local href = b:match('href="([^"]*/view_uploads/%d+)"', at)
            local after = b:find('href="[^"]*/view_uploads/%d+"', at + 1)
            local rest = b:sub(at, (after or #b + 1) - 1)
            local cpath = sitePath(href)
            if not seenc[cpath] then
                seenc[cpath] = true
                ups[#ups + 1] = { path = cpath, group = clean(rest:match('/groups/[^"]*"[^>]*>(.-)</a>') or ""),
                    date = rest:match('fa%-calendar.-(%d%d?/%d%d?/%d%d%d%d)') }
            end
            at = after
        end
        for _, u in ipairs(ups) do
            local name = "Capítulo " .. clean(num)
            if #ups > 1 and u.group ~= "" then name = name .. " (" .. u.group .. ")" end
            rows[#rows + 1] = { name = name, path = u.path, group = u.group, number = tonumber(clean(num)), date = u.date }
        end
        from = nxt
    end
    for i = #rows, 1, -1 do chapters[#chapters + 1] = rows[i] end
    local state = html:match('zt%-hd__state%-%-(%a+)')
    return {
        id = id,
        path = mpath,
        name = title,
        author = table.concat(authors, ", "),
        status = STATUS[state or ""],
        summary = summary,
        cover = absolute(html:match('<div class="zt%-hd__cover">%s*<img[^>]-%ssrc="([^"]+)"')),
        genres = genres,
        chapters = chapters,
    }
end

-- The chapter's pages, in order, as absolute image URLs.
function ZonaTMOOrg.parseChapter(path)
    path = sitePath(path)
    if not path:match("^/view_uploads/%d+") then return nil, "Dirección de capítulo no válida" end
    local html, err = get(path)
    if not html then return nil, err end
    local from = html:find('id="reader-wrap"', 1, true)
    if not from then return nil, "No se encontraron las páginas del capítulo" end
    local pages = {}
    -- <img> tags span several lines here; [^>] also matches line breaks
    for tag in html:sub(from):gmatch("<img([^>]*)>") do
        if tag:find('class="reader-image', 1, true) then
            local src = tag:match('%ssrc="([^"]+)"')
            if src then pages[#pages + 1] = absolute(src) end
        end
    end
    if #pages == 0 then return nil, "No se encontraron las páginas del capítulo" end
    return pages
end

-- "/view_uploads/<id>": one upload of one chapter.
function ZonaTMOOrg.chapterId(path)
    return str(path):match("^/view_uploads/(%d+)")
end

return ZonaTMOOrg
