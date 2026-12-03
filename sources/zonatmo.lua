-- ZonaTMO (zonatmo.to, manga, Spanish). Contract: lnr/data/source.lua (kind = "manga").
-- Ported by hand from Keiyoushi's es.zonatmoto extension (src/es/zonatmoto in
-- github.com/keiyoushi/extensions-source, Apache-2.0, by the Keiyoushi contributors).
-- The site has a JSON API at <site>/wp-api/api; pages come from cdn.zonatmo.to (webp).
local Http = require("lnr/data/http")
local Sites = require("lnr/data/sites")
local Text = require("lnr/data/text")

local str = Text.str

local DEFAULT_SITE = "https://zonatmo.to" -- mirror: https://otakuteca.net
local CDN = "https://cdn.zonatmo.to/manga/" -- the mirror uses this CDN too
local MAX_JSON = 4 * 1024 * 1024
local NOVEL_TYPE = 214 -- "Novela": text chapters, not images
local STATUS = { [12] = "En curso", [19] = "Completado", [174] = "En pausa", [198] = "Cancelado" }
local TYPES = { [14] = "Manga", [31] = "Manhua", [87] = "Manhwa", [207] = "Doujinshi", [976] = "OEL",
    [12312] = "One shot" }
local GENRES = { [2] = "Acción", [6198] = "Animación", [861] = "Apocalíptico", [26] = "Artes Marciales",
    [3] = "Aventura", [103] = "Boys Love", [356] = "Ciberpunk", [21] = "Ciencia Ficción", [4] = "Comedia",
    [41] = "Crimen", [88] = "Demonios", [37] = "Deporte", [15] = "Drama", [32] = "Ecchi", [1168] = "Extranjero",
    [1027] = "Familia", [5] = "Fantasía", [22] = "Girls Love", [181] = "Gore", [1109] = "Guerra",
    [183] = "Género Bender", [8] = "Harem", [81] = "Historia", [82] = "Horror", [6] = "Magia", [144] = "Mecha",
    [342] = "Militar", [40] = "Misterio", [403] = "Música", [219] = "Niños", [141] = "Oeste", [820] = "Parodia",
    [111] = "Policiaco", [36] = "Psicológico", [147] = "Realidad", [27] = "Realidad Virtual",
    [33] = "Recuentos de la vida", [60] = "Reencarnación", [16] = "Romance", [99] = "Samurái",
    [7] = "Sobrenatural", [116] = "Superpoderes", [112] = "Supervivencia", [470] = "Telenovela",
    [49] = "Thriller", [46] = "Tragedia", [1464] = "Traps", [345] = "Vampiros", [23] = "Vida Escolar" }

-- Address chosen in Ajustes > Fuentes (saved books keep only paths, so they follow it).
local function site() return Sites.base("zonatmo", DEFAULT_SITE) end
local function headers() return { Referer = site() .. "/" } end

local ZonaTMO = {
    id = "zonatmo",
    name = "ZonaTMO",
    lang = "es",
    kind = "manga",
    site = DEFAULT_SITE,
    delay = 1,
    image_headers = headers,
}

-- One request per second inside a subprocess (each subprocess starts with a clean clock).
local last = 0
local function api(path)
    local socket = require("socket")
    local now = socket.gettime and socket.gettime() or os.time()
    if now - last < ZonaTMO.delay then socket.sleep(ZonaTMO.delay - (now - last)) end
    last = socket.gettime and socket.gettime() or os.time()
    local h = headers()
    h.Accept = "application/json"
    h["X-Requested-With"] = "XMLHttpRequest"
    local body, err = Http.getBinary(site() .. "/wp-api/api" .. path, MAX_JSON, h)
    if not body then return nil, err end
    local ok, data = pcall(require("json").decode, body)
    if not ok or type(data) ~= "table" or type(data.data) ~= "table" then
        return nil, "Respuesta no válida (no es JSON)"
    end
    return data.data
end

local function list(v) return type(v) == "table" and v or {} end

local function text(v)
    v = type(v) == "string" and v or ""
    return (Text.decode(v):gsub("%s+", " "):match("^ ?(.-) ?$"))
end

local function cover(path)
    path = text(path)
    if path == "" or path:match("^https?://") then return path ~= "" and path or nil end
    return site() .. "/wp-content/uploads/" .. path:gsub("^/+", "")
end

local function has(ids, id)
    for _, v in ipairs(list(ids)) do if v == id then return true end end
    return false
end

local function items(data)
    local out = {}
    for _, m in ipairs(list(data.items)) do
        local slug, title = text(m.slug), text(m.title)
        if slug ~= "" and title ~= "" and not has(m.types, NOVEL_TYPE) then
            out[#out + 1] = { name = title, path = "/manga/" .. slug, cover = cover(m.cover) }
        end
    end
    return out
end

-- The site has only one "most read this month" page.
function ZonaTMO.popularNovels(page)
    if page > 1 then return {} end
    local data, err = api("/tops/views/month?postType=any&postsPerPage=50")
    if not data then return nil, err end
    return items(data)
end

function ZonaTMO.searchNovels(term, page)
    term = str(term):match("^%s*(.-)%s*$")
    if term == "" then return {} end
    local data, err = api("/listing/manga?page=" .. page .. "&search=" .. Http.encode(term))
    if not data then return nil, err end
    local pages = type(data.pagination) == "table" and tonumber(data.pagination.total_pages)
    if pages and page > pages then return {} end
    return items(data)
end

local function slugOf(path) return str(path):match("^/manga/([^/#?]+)") end

local function chapterName(ch)
    local num = text(ch.chapter_number):gsub("%.0+$", ""):gsub("(%.%d-)0+$", "%1")
    local title = text(ch.title)
    local name = "Capítulo " .. num
    -- skip titles that only repeat the number ("Capítulo 1.00")
    if title ~= "" and not title:lower():match("^cap%S*%s*[%d%.]+$") then
        name = name .. " - " .. title
    end
    return name
end

-- Adds the chapters of one API page to `all` (skipping ids in `seen`).
local function collect(data, slug, all, seen)
    for _, ch in ipairs(list(data.items)) do
        local id, cslug = tonumber(ch.id), text(ch.slug)
        if id and cslug ~= "" and not seen[id] then
            seen[id] = true
            local group = type(ch.group) == "table" and text(ch.group.name) or ""
            all[#all + 1] = { n = tonumber(ch.chapter_number) or -1, id = id, name = chapterName(ch), group = group,
                date = text(ch.release_date),
                path = "/manga/" .. slug .. "/" .. cslug .. "#" .. id }
        end
    end
end

-- Oldest first (by number, then id), in the shape of parseNovel's chapters.
local function finish(all)
    table.sort(all, function(a, b)
        if a.n ~= b.n then return a.n < b.n end
        return a.id < b.id
    end)
    for i, ch in ipairs(all) do
        all[i] = { name = ch.name, path = ch.path, group = ch.group, number = ch.n >= 0 and ch.n or nil, date = ch.date }
    end
    return all
end

local function pagesOf(data)
    return type(data.pagination) == "table" and tonumber(data.pagination.total_pages) or 1
end

-- Every chapter (the API sends 25 per page), oldest first.
local function chapters(slug)
    local all, seen, page, pages = {}, {}, 1, 1
    repeat
        local data, err = api("/single/manga/" .. slug .. "/chapters?page=" .. page .. "&postsPerPage=50&order=asc")
        if not data then return nil, err end
        pages = pagesOf(data)
        collect(data, slug, all, seen)
        page = page + 1
    until page > pages or page > 200
    return finish(all)
end

-- Quick check: 1 request, the newest 25 chapters (order=desc sorts by number, 2026-12-02).
-- If more pages exist, the lowest number on this page is dropped: another group's copy of it
-- may sit on page 2, and a known copy here would hide that gap.
function ZonaTMO.latestChapters(path)
    local slug = slugOf(path)
    if not slug then return nil, "Dirección de manga no válida" end
    local data, err = api("/single/manga/" .. slug .. "/chapters?page=1&postsPerPage=50&order=desc")
    if not data then return nil, err end
    local all = {}
    collect(data, slug, all, {})
    if pagesOf(data) > 1 then
        local low = math.huge
        for _, ch in ipairs(all) do low = math.min(low, ch.n) end
        local keep = {}
        for _, ch in ipairs(all) do if ch.n ~= low then keep[#keep + 1] = ch end end
        all = keep
    end
    return finish(all)
end

function ZonaTMO.parseNovel(path)
    local slug = slugOf(path)
    if not slug then return nil, "Dirección de manga no válida" end
    local m, err = api("/single/manga/" .. slug)
    if not m then return nil, err end
    local title = text(m.title)
    if title == "" then return nil, "No se encontró el título del manga" end
    if has(m.types, NOVEL_TYPE) then return nil, "Es una novela, no un manga", true end
    local genres = {}
    for _, id in ipairs(list(m.types)) do genres[#genres + 1] = TYPES[id] end
    for _, id in ipairs(list(m.genres)) do genres[#genres + 1] = GENRES[id] end
    local authors = {}
    for _, a in ipairs(list(m.author)) do
        if type(a) == "table" and text(a.name) ~= "" then authors[#authors + 1] = text(a.name) end
    end
    local status
    for _, id in ipairs(list(m.status)) do status = status or STATUS[id] end
    local chs, cerr = chapters(slug)
    if not chs then return nil, cerr end
    return {
        id = slug,
        path = "/manga/" .. slug,
        name = title,
        author = table.concat(authors, ", "),
        status = status,
        summary = text(m.overview),
        cover = cover(m.cover),
        genres = genres,
        chapters = chs,
    }
end

-- The chapter's pages, in order, as absolute image URLs.
function ZonaTMO.parseChapter(path)
    local slug, cslug = str(path):match("^/manga/([^/#?]+)/([^/#?]+)")
    if not slug then return nil, "Dirección de capítulo no válida" end
    local data, err = api("/single/manga/" .. slug .. "/" .. cslug)
    if not data then return nil, err end
    local ch = type(data.chapter) == "table" and data.chapter or {}
    local jit, images = text(ch.jit), {}
    for _, img in ipairs(list(ch.images)) do
        if type(img) == "table" and text(img.image_url) ~= "" then images[#images + 1] = img end
    end
    if jit == "" or #images == 0 then return nil, "No se encontraron las páginas del capítulo" end
    table.sort(images, function(a, b) return (tonumber(a.page_number) or 0) < (tonumber(b.page_number) or 0) end)
    local pages = {}
    for i, img in ipairs(images) do pages[i] = CDN .. jit .. "/" .. text(img.image_url) end
    return pages
end

-- Saved as "/manga/<slug>/<chapter slug>#<id>": the id stays even if the title changes.
function ZonaTMO.chapterId(path)
    return str(path):match("#(%d+)$")
end

return ZonaTMO
