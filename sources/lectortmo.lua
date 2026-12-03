-- LectorTMO (lectortmo.vip, manga, Spanish). Contract: lnr/data/source.lua (kind = "manga").
-- Ported by hand from Keiyoushi's es.lectortmounoriginal extension (src/es/lectortmounoriginal in
-- github.com/keiyoushi/extensions-source, Apache-2.0, by the Keiyoushi contributors).
-- WordPress site. List = plain pages /manga/page/N/; search = the site's public WordPress
-- search (GET JSON, no token; Keiyoushi uses a token-based form instead). Images on repelishd.onl.
local Http = require("lnr/data/http")
local Sites = require("lnr/data/sites")
local Text = require("lnr/data/text")

local str = Text.str

local DEFAULT_SITE = "https://lectortmo.vip"
local MAX_HTML = 4 * 1024 * 1024
local PAGE_DELAY = 0.5 -- the site's own pages: two per second (same limit as Keiyoushi)
local STATUS = {
    ["en emisión"] = "En curso", ["finalizado"] = "Completado", ["en pausa"] = "En pausa",
    ["descontinuado"] = "Cancelado", ["no publicado"] = "No publicado",
}

local function site() return Sites.base("lectortmo", DEFAULT_SITE) end
local function headers() return { Referer = site() .. "/" } end

local LectorTMO = {
    id = "lectortmo",
    name = "LectorTMO",
    lang = "es",
    kind = "manga",
    site = DEFAULT_SITE,
    delay = 0.5,
    image_headers = headers,
}

local last = 0
local function get(path)
    local socket = require("socket")
    local now = socket.gettime and socket.gettime() or os.time()
    if now - last < PAGE_DELAY then socket.sleep(PAGE_DELAY - (now - last)) end
    last = socket.gettime and socket.gettime() or os.time()
    return Http.getBinary(site() .. path, MAX_HTML, headers())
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
    href = Text.decode(str(href)):gsub("\\/", "/")
    return href:match("^https?://[^/]+(/.*)$") or href
end

-- "/manga/<slug>/" (also accepts a full address).
local function mangaPath(path)
    local slug = sitePath(path):match("^/manga/([^/?#]+)")
    if slug then return "/manga/" .. slug .. "/", slug end
end

-- Browse list: the site's own order (latest updated first), 12 per page.
function LectorTMO.popularNovels(page)
    local html, err = get(page > 1 and "/manga/page/" .. page .. "/" or "/manga/")
    if not html then
        if page > 1 and tostring(err):find("404", 1, true) then return {} end -- past the last page
        return nil, err
    end
    local out, seen = {}, {}
    local marker = '<div class="manga-card-wrapper'
    local from = html:find(marker, 1, true)
    while from do
        local nxt = html:find(marker, from + #marker, true)
        local b = html:sub(from, (nxt or #html + 1) - 1)
        local path = mangaPath(b:match('<a[^>]-href="([^"]+)"') or "")
        local name = clean(b:match('<h3 class="manga%-title[^"]*">(.-)</h3>'))
        if path and name ~= "" and not seen[path] then
            seen[path] = true
            out[#out + 1] = { name = name, path = path,
                cover = absolute(b:match('manga%-cover%-wrap.-<img[^>]-%ssrc="([^"]+)"')) }
        end
        from = nxt
    end
    return out
end

-- Search: the site's public WordPress search (titles only, no covers; cover shows on the manga page).
function LectorTMO.searchNovels(term, page)
    term = str(term):match("^%s*(.-)%s*$")
    if term == "" then return {} end
    local body, err = get("/wp-json/wp/v2/search?subtype=manga&per_page=20&_fields=title,url&page=" .. page
        .. "&search=" .. Http.encode(term))
    if not body then
        if page > 1 and tostring(err):find("400", 1, true) then return {} end -- past the last page
        return nil, err
    end
    local ok, data = pcall(require("json").decode, body)
    if not ok or type(data) ~= "table" then return nil, "Respuesta no válida (no es JSON)" end
    local out, seen = {}, {}
    for _, r in ipairs(data) do
        local path = type(r) == "table" and mangaPath(str(r.url))
        local name = path and clean(r.title) or ""
        if path and name ~= "" and not seen[path] then
            seen[path] = true
            out[#out + 1] = { name = name, path = path }
        end
    end
    return out
end

function LectorTMO.parseNovel(path)
    local mpath, slug = mangaPath(path)
    if not mpath then return nil, "Dirección de manga no válida" end
    local html, err = get(mpath)
    if not html then return nil, err end
    local main = (html:match("<main.*") or html):gsub("<!%-%-.-%-%->", "")
    local title = clean(main:match("<h1[^>]*>(.-)</h1>"))
    if title == "" then return nil, "No se encontró el título del manga" end
    -- badges just above the title: type (Manhwa...) and status
    local status, genres = nil, {}
    local badges = main:match('<div class="flex flex%-wrap gap%-2 mb%-4">(.-)</div>%s*<h1') or ""
    for raw in badges:gmatch("<span[^>]*>(.-)</span>") do
        local b = clean(raw)
        local key = b:lower():gsub("Ó", "ó")
        if STATUS[key] then status = STATUS[key] elseif b ~= "" then genres[#genres + 1] = b end
    end
    for name in main:gmatch('href="[^"]-/manga%-genre/[^"]+"[^>]*>(.-)</a>') do
        genres[#genres + 1] = clean(name)
    end
    local syn = main:match("data%-syn%-full[^>]*>(.-)</div>") or main:match("Sinopsis.-</h2>%s*<div[^>]*>(.-)</div>")
    local paras = {}
    for raw in str(syn):gmatch("<p[^>]*>(.-)</p>") do
        local p = Text.decode((raw:gsub("<br%s*/?>", "\n"):gsub("<[^>]*>", "")))
        p = p:gsub("\r", ""):gsub("[ \t]+", " "):match("^%s*(.-)%s*$")
        if p ~= "" then paras[#paras + 1] = p end
    end
    local original = clean(main:match("</h1>%s*<p[^>]*>(.-)</p>"))
    if original ~= "" and original ~= title then paras[#paras + 1] = "Título original: " .. original end
    -- the site lists oldest first
    local list = main:match('id="mn%-chapters%-list"(.*)') or ""
    local chapters, seen = {}, {}
    for href, inner in list:gmatch('<a href="([^"]+)"%s+class="chapter%-card[^"]*"[^>]*>(.-)</a>') do
        local cpath = sitePath(href)
        if cpath:match("^/manga%-chapter/[^/]+") and not seen[cpath] then
            seen[cpath] = true
            local n = clean(inner:match('<span class="font%-bold[^"]*">(.-)</span>'))
            chapters[#chapters + 1] = { name = n ~= "" and n or clean(inner), path = cpath,
                date = inner:match('>%s*(%d%d?/%d%d?/%d%d%d%d)%s*<') }
        end
    end
    return {
        id = slug,
        path = mpath,
        name = title,
        status = status,
        summary = #paras > 0 and table.concat(paras, "\n\n") or nil,
        cover = absolute(main:match("<section.-<img[^>]-%ssrc=\"([^\"]+)\"")),
        genres = genres,
        chapters = chapters,
    }
end

-- The chapter's pages, in order, as absolute image URLs (only inside the reader strip: skips the logo).
function LectorTMO.parseChapter(path)
    path = sitePath(path)
    if not path:match("^/manga%-chapter/") then return nil, "Dirección de capítulo no válida" end
    local html, err = get(path)
    if not html then return nil, err end
    local from = html:find('id="reader-strip"', 1, true)
    if not from then return nil, "No se encontraron las páginas del capítulo" end
    local to = html:find("</main>", from, true) or #html
    local pages = {}
    for tag in html:sub(from, to):gmatch("<img.->") do
        local url = tag:match('%sdata%-src="([^"]+)"') or tag:match('%ssrc="([^"]+)"')
        if url then pages[#pages + 1] = absolute(url) end
    end
    if #pages == 0 then return nil, "No se encontraron las páginas del capítulo" end
    return pages
end

-- "/manga-chapter/<chapter slug>/"
function LectorTMO.chapterId(path)
    return str(path):match("^/manga%-chapter/([^/?#]+)")
end

return LectorTMO
