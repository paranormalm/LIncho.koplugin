-- InManga (inmanga.com, manga, Spanish). Contract: lnr/data/source.lua (kind = "manga").
-- Ported by hand from Keiyoushi's es.inmanga extension (src/es/inmanga in
-- github.com/keiyoushi/extensions-source, Apache-2.0, by the Keiyoushi contributors).
-- Lists and search: POST form; chapters: JSON (a JSON string inside "data"); pages: jpg on cdn1.intomanga.com.
local Health = require("lnr/data/health")
local Http = require("lnr/data/http")
local Sites = require("lnr/data/sites")
local Text = require("lnr/data/text")

local str = Text.str

local DEFAULT_SITE = "https://inmanga.com"
local CDN = "https://cdn1.intomanga.com"
local MAX_HTML = 4 * 1024 * 1024
local PER_PAGE = 10
local function statusName(s) -- "En emisión" / "Finalizado"
    if s:match("^En emisi") then return "En curso" end
    if s:match("^Finaliz") then return "Completado" end
    return s ~= "" and s or nil
end

local function site() return Sites.base("inmanga", DEFAULT_SITE) end
local function headers() return { Referer = site() .. "/" } end

local InManga = {
    id = "inmanga",
    name = "InManga",
    lang = "es",
    kind = "manga",
    site = DEFAULT_SITE,
    delay = 1,
    image_headers = headers,
}

-- One site request per second inside a subprocess.
local last = 0
local function wait()
    local socket = require("socket")
    local now = socket.gettime and socket.gettime() or os.time()
    if now - last < InManga.delay then socket.sleep(InManga.delay - (now - last)) end
    last = socket.gettime and socket.gettime() or os.time()
end

local function get(path, xhr)
    wait()
    local h = headers()
    if xhr then h["X-Requested-With"] = "XMLHttpRequest" end
    return Http.getBinary(site() .. path, MAX_HTML, h)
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

local function sitePath(href)
    href = Text.decode(str(href))
    return href:match("^https?://[^/]+(/.*)$") or href
end

-- sortby 1 = most viewed; 10 results per page.
local function consult(page, query)
    local body = "filter%5Bgeneres%5D%5B%5D=-1&filter%5BqueryString%5D=" .. Http.encode(query or "")
        .. "&filter%5Bskip%5D=" .. (page - 1) * PER_PAGE .. "&filter%5Btake%5D=" .. PER_PAGE
        .. "&filter%5Bsortby%5D=1&filter%5BbroadcastStatus%5D=0&filter%5BonlyFavorites%5D=false&d="
    wait()
    local html, err = Http.post(site() .. "/manga/getMangasConsultResult", MAX_HTML, body, headers())
    if not html then return nil, err end
    local out, seen = {}, {}
    local from = html:find('<a href="', 1, true)
    while from do
        local nxt = html:find('<a href="', from + 9, true)
        local b = html:sub(from, (nxt or #html + 1) - 1)
        local path = sitePath(b:match('^<a href="([^"]+)"'))
        local name = clean(b:match('<h4 class="m0[^"]*"[^>]*>(.-)</h4>'))
        if path:match("^/ver/manga/[^/]+/[%x%-]+$") and name ~= "" and not seen[path] then
            seen[path] = true
            out[#out + 1] = { name = name, path = path, cover = absolute(b:match('<img[^>]-data%-src="([^"]+)"')) }
        end
        from = nxt
    end
    return out
end

function InManga.popularNovels(page)
    return consult(page, "")
end

function InManga.searchNovels(term, page)
    term = str(term):match("^%s*(.-)%s*$")
    if term == "" then return {} end
    return consult(page, term)
end

-- "/ver/manga/<slug>/<guid>" (also accepts a full address).
local function mangaPath(path)
    local slug, id = sitePath(path):match("^/ver/manga/([^/]+)/([%x%-]+)")
    if id then return "/ver/manga/" .. slug .. "/" .. id, id:lower() end
end

local function chapterList(id)
    local body, err = get("/chapter/getall?mangaIdentification=" .. id, true)
    if not body then return nil, err end
    local JSON = require("json")
    local ok, outer = pcall(JSON.decode, body)
    if not ok or type(outer) ~= "table" then return nil, "Respuesta no válida (no es JSON)" end
    if type(outer.data) ~= "string" or outer.data == "" then return {} end
    local ok2, data = pcall(JSON.decode, outer.data)
    if not ok2 or type(data) ~= "table" then return nil, "Respuesta no válida (no es JSON)" end
    local rows, seen = {}, {}
    for _, c in ipairs(type(data.result) == "table" and data.result or {}) do
        local cid = type(c.Identification) == "string" and c.Identification:lower() or ""
        if cid:match("^[%x%-]+$") and not seen[cid] then
            seen[cid] = true
            local friendly = type(c.FriendlyChapterNumber) == "string" and c.FriendlyChapterNumber or ""
            rows[#rows + 1] = {
                n = tonumber(c.Number) or 0,
                date = type(c.RegistrationDate) == "string" and c.RegistrationDate or "",
                name = "Capítulo " .. (friendly ~= "" and (friendly:gsub("^0+(%d)", "%1")) or tostring(tonumber(c.Number) or "?")),
                path = "/chapter/chapterIndexControls?identification=" .. cid,
            }
        end
    end
    -- the site sends them unordered: oldest first by number, then by upload date
    table.sort(rows, function(a, b)
        if a.n ~= b.n then return a.n < b.n end
        return a.date < b.date
    end)
    local chapters = {}
    for i, r in ipairs(rows) do chapters[i] = { name = r.name, path = r.path, date = r.date } end
    return chapters
end

function InManga.parseNovel(path)
    local mpath, id = mangaPath(path)
    if not mpath then return nil, "Dirección de manga no válida" end
    local html, err = get(mpath)
    if not html then return nil, err end
    local info = html:match('manga%-index%-sinopsis%-detail(.-)manga%-index%-chapter%-list') or html
    local title = clean(info:match("<h1[^>]*>(.-)</h1>"))
    if title == "" then return nil, "No se encontró el título del manga" end
    local side = html:match('manga%-index%-detail%-cover%-photo%-layout(.-)END widget') or ""
    local status = clean(side:match('<span class="label[^"]*">([^<]*)</span>%s*<em[^>]*></em>%s*Estado'))
    local summary = info:match('<div class="panel%-body">(.-)</div>')
    summary = summary and Text.decode((summary:gsub("<br%s*/?>", "\n"):gsub("<[^>]*>", "")))
    summary = summary and summary:gsub("\r", ""):gsub("[ \t]+", " "):match("^%s*(.-)%s*$")
    local chapters, cerr = chapterList(id)
    if not chapters then return nil, cerr end
    return {
        id = id,
        path = mpath,
        name = title,
        status = statusName(status),
        summary = summary ~= "" and summary or nil,
        cover = absolute(side:match('<img[^>]-%ssrc="([^"]+)"')),
        genres = {},
        chapters = chapters,
    }
end

-- Quick check for new chapters: only the chapter JSON (1 request; parseNovel also loads
-- the manga page). Keeps the newest QUICK, so more new ones than that show up as a gap
-- (no known chapter in the list) instead of being appended blindly.
InManga.QUICK = 20
function InManga.latestChapters(path)
    local _mpath, id = mangaPath(path)
    if not id then return nil, "Dirección de manga no válida" end
    local chapters, err = chapterList(id)
    if not chapters then return nil, err end
    if #chapters == 0 then return nil, "No se encontraron capítulos" end
    local out = {}
    for i = math.max(1, #chapters - InManga.QUICK + 1), #chapters do out[#out + 1] = chapters[i] end
    return out
end

local GONE = Health.NOTICE .. "Las imágenes de este capítulo ya no están en InManga (capítulo antiguo). "
    .. "Prueba con otro capítulo u otra fuente."

-- The chapter's pages, in order, as absolute image URLs.
function InManga.parseChapter(path)
    path = sitePath(path)
    if not path:match("^/chapter/chapterIndexControls%?identification=[%x%-]+$") then
        return nil, "Dirección de capítulo no válida"
    end
    local html, err = get(path)
    if not html then return nil, err end
    local cid = html:match('value="([%x%-]+)" id="ChapterIdentification"')
    local mid = html:match('value="([%x%-]+)" id="MangaIdentification"')
    if not cid or not mid then return nil, "No se encontraron las páginas del capítulo" end
    local pages = {}
    for tag in html:gmatch('<img[^>]-class="ImageContainer"[^>]*>') do
        local pid = tag:match('%sid="([%x%-]+)"')
        if pid then pages[#pages + 1] = CDN .. "/i/m/" .. mid .. "/c/" .. cid .. "/o/" .. pid .. ".jpg" end
    end
    if #pages == 0 then return nil, "No se encontraron las páginas del capítulo" end
    -- some very old chapters lost their images: say so instead of failing on page 1
    local _, perr = Http.getBinary(pages[1], 1, headers(), 20)
    if perr == "HTTP 404" or perr == "HTTP 410" then return nil, GONE end
    return pages
end

-- The chapter's own id (the guid in its address).
function InManga.chapterId(path)
    return str(path):match("identification=([%x%-]+)")
end

return InManga
