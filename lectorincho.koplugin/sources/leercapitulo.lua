-- LeerCapitulo (leercapitulo.co, manga, Spanish). Contract: lnr/data/source.lua (kind = "manga").
-- Ported by hand from Keiyoushi's es.leercapitulo extension (src/es/leercapitulo in
-- github.com/keiyoushi/extensions-source, Apache-2.0, by the Keiyoushi contributors).
-- Plain HTML pages; chapter images live on another server (no Referer needed, sent anyway).
local Http = require("lnr/data/http")
local Sites = require("lnr/data/sites")
local Text = require("lnr/data/text")

local str = Text.str

local DEFAULT_SITE = "https://www.leercapitulo.co"
local MAX_HTML = 4 * 1024 * 1024
local PAGE_DELAY = 3 -- the site's own pages: one every 3 s (Keiyoushi uses the same limit)
local STATUS = { Ongoing = "En curso", Paused = "En pausa", Completed = "Completado", Cancelled = "Cancelado" }

local function site() return Sites.base("leercapitulo", DEFAULT_SITE) end
local function headers() return { Referer = site() .. "/" } end

local LeerCapitulo = {
    id = "leercapitulo",
    name = "LeerCapitulo",
    lang = "es",
    kind = "manga",
    site = DEFAULT_SITE,
    delay = 1, -- images come from another server
    image_headers = headers,
}

-- Transient failures (network cut, site busy or throttling): worth waiting and retrying
-- instead of failing the chapter at once. Other errors (404, blocked) fail fast.
local function transient(err)
    err = tostring(err or "")
    return err:find("Error de red", 1, true) ~= nil or err:match("HTTP 5%d%d") ~= nil
        or err:match("HTTP 408") ~= nil or err:match("HTTP 429") ~= nil
end

-- One site page every PAGE_DELAY seconds inside a subprocess; transient failures retry
-- with a longer wait (3 s, then 6 s), at most 3 tries per page.
local last = 0
local function get(path)
    local socket = require("socket")
    local data, err
    for attempt = 1, 3 do
        local now = socket.gettime and socket.gettime() or os.time()
        if now - last < PAGE_DELAY then socket.sleep(PAGE_DELAY - (now - last)) end
        last = socket.gettime and socket.gettime() or os.time()
        data, err = Http.getBinary(site() .. path, MAX_HTML, headers())
        if data or not transient(err) or attempt == 3 then return data, err end
        socket.sleep(attempt * 3)
    end
    return data, err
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

-- Pieces of html that start with `marker` (each up to the next one).
local function blocks(html, marker)
    local out, from = {}, html:find(marker, 1, true)
    while from do
        local nxt = html:find(marker, from + #marker, true)
        out[#out + 1] = html:sub(from, (nxt or #html + 1) - 1)
        from = nxt
    end
    return out
end

-- Cards of the home slider or the search list: link class `name_class`, first <img> = cover.
local function cards(html, marker, name_class)
    local out, seen = {}, {}
    for _, b in ipairs(blocks(html, marker)) do
        local href, name = b:match('<a[^>]-class="' .. name_class .. '[^"]*"[^>]-href="([^"]+)"[^>]*>(.-)</a>')
        local path = href and sitePath(href)
        name = clean(name)
        if path and path:match("^/manga/[^/]+/") and name ~= "" and not seen[path] then
            seen[path] = true
            out[#out + 1] = { name = name, path = path, cover = absolute(b:match('<img[^>]-%ssrc="([^"]+)"')) }
        end
    end
    return out
end

-- The site has only the home slider of popular manga.
function LeerCapitulo.popularNovels(page)
    if page > 1 then return {} end
    local html, err = get("/")
    if not html then return nil, err end
    return cards(html, 'class="lc-slide"', "lc%-slide%-name")
end

function LeerCapitulo.searchNovels(term, page)
    term = str(term):match("^%s*(.-)%s*$")
    if term == "" then return {} end
    local html, err = get("/manga/?q=" .. Http.encode(term) .. (page > 1 and "&page=" .. page or ""))
    if not html then return nil, err end
    -- past the last page the site sends page 1 again
    local active = tonumber(html:match('page%-item active"[^>]*>%s*<span class="page%-link">(%d+)'))
    if page > 1 and active ~= page then return {} end
    return cards(html, '<article class="lc-card', "lc%-card%-name")
end

-- "/manga/<id>/<slug>/" (also accepts a full address or a chapter address).
local function mangaPath(path)
    local id, slug = sitePath(path):match("^/%a+/(%w+)/([^/?#]+)")
    if id then return "/manga/" .. id .. "/" .. slug .. "/", id end
end

local function fact(html, label)
    local v = html:match('<span class="k">' .. label .. '</span>(.-)</li>')
    v = v and clean(v)
    return v ~= "" and v or nil
end

local function chapterName(raw)
    return (clean(raw):gsub("^Capitulo", "Capítulo"))
end

function LeerCapitulo.parseNovel(path)
    local mpath, id = mangaPath(path)
    if not mpath then return nil, "Dirección de manga no válida" end
    local html, err = get(mpath)
    if not html then return nil, err end
    local title = clean(html:match("<h1[^>]*>(.-)</h1>"))
    if title == "" then return nil, "No se encontró el título del manga" end
    local genres = { fact(html, "Tipo") }
    for kind, name in html:gmatch('<a class="badge[^"]*"[^>]-href="/manga/%?(%a+)=[^"]*">(.-)</a>') do
        if kind == "genre" or kind == "theme" then genres[#genres + 1] = clean(name) end
    end
    local authors = {}
    for _, label in ipairs({ "Autor", "Dibujo" }) do
        local v = fact(html, label)
        if v and v ~= authors[1] then authors[#authors + 1] = v end
    end
    local sinopsis = html:match('id="sinopsis"(.-)</section>') or ""
    local summary
    for attrs, p in sinopsis:gmatch("<p([^>]*)>(.-)</p>") do
        if not attrs:find("lc-muted", 1, true) then summary = p break end
    end
    if summary then
        summary = Text.decode((summary:gsub("<br%s*/?>", "\n"):gsub("<[^>]*>", "")))
        summary = summary:gsub("\r", ""):gsub("[ \t]+", " "):match("^%s*(.-)%s*$")
    end
    -- the site lists newest first: keep oldest first
    local rows, seen, chapters = {}, {}, {}
    for href, inner in html:gmatch('<a class="lc%-chapter%-row"[^>]-href="([^"]+)"[^>]*>(.-)</a>') do
        local cpath = sitePath(href)
        if cpath:match("^/leer/") and not seen[cpath] then
            seen[cpath] = true
            local n = inner:match('class="n"[^>]*>(.-)</span>')
            rows[#rows + 1] = { name = n and chapterName(n) or chapterName(inner), path = cpath,
                date = inner:match('class="d"[^>]*>%s*(.-)%s*</span>') }
        end
    end
    for i = #rows, 1, -1 do chapters[#chapters + 1] = rows[i] end
    return {
        id = id,
        path = mpath,
        name = title,
        author = table.concat(authors, ", "),
        status = STATUS[fact(html, "Estado") or ""] or fact(html, "Estado"),
        summary = summary,
        cover = absolute(html:match('lc%-cover%-lg.-<img[^>]-%ssrc="([^"]+)"')),
        genres = genres,
        chapters = chapters,
    }
end

-- The chapter's pages, in order, as absolute image URLs.
function LeerCapitulo.parseChapter(path)
    path = sitePath(path)
    if not path:match("^/leer/") then return nil, "Dirección de capítulo no válida" end
    local html, err = get(path)
    if not html then return nil, err end
    local from = html:find('id="lcPages"', 1, true)
    if not from then return nil, "No se encontraron las páginas del capítulo" end
    local to = html:find("</main>", from, true) or #html
    local pages = {}
    for url in html:sub(from, to):gmatch('<img[^>]-%sdata%-src="([^"]+)"') do
        pages[#pages + 1] = absolute(url)
    end
    if #pages == 0 then return nil, "No se encontraron las páginas del capítulo" end
    return pages
end

-- "/leer/<manga id>/<slug>/<number>/": the number stays if the site renames the slug.
function LeerCapitulo.chapterId(path)
    local id, num = str(path):match("^/leer/(%w+)/[^/]+/([^/?#]+)")
    return id and id .. "/" .. num or nil
end

return LeerCapitulo
