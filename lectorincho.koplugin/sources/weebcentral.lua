-- Weeb Central (manga, English). Contract: lnr/data/source.lua (kind = "manga").
-- Ported by hand from Aidoku's en.weebcentral source (sources/en.weebcentral/src/lib.rs in
-- github.com/Aidoku-Community/sources, MIT / Apache-2.0, by the Aidoku Community contributors).
-- Popular uses the search sorted by popularity (it has pages; "hot updates" has only one).
local Http = require("lnr/data/http")
local Sites = require("lnr/data/sites")
local Text = require("lnr/data/text")

local str = Text.str

local DEFAULT_SITE = "https://weebcentral.com"
local MAX_HTML = 4 * 1024 * 1024
local PAGE_SIZE = 32 -- the site always sends 32, whatever limit asks (checked 2026-11-30)
-- Address chosen in Ajustes > Fuentes (saved books keep only paths, so they follow it).
local function site() return Sites.base("weebcentral", DEFAULT_SITE) end
local function headers() return { Referer = site() .. "/" } end

local WeebCentral = {
    id = "weebcentral",
    name = "Weeb Central",
    lang = "en",
    kind = "manga",
    site = DEFAULT_SITE,
    delay = 1, -- the site asks for about one request per second (Aidoku and Keiyoushi use that)
    image_headers = headers,
}

-- One request per second inside a subprocess (each subprocess starts with a clean clock).
local last = 0
local function get(url, total)
    local socket = require("socket")
    local now = socket.gettime and socket.gettime() or os.time()
    if now - last < WeebCentral.delay then socket.sleep(WeebCentral.delay - (now - last)) end
    last = socket.gettime and socket.gettime() or os.time()
    return Http.getBinary(url, MAX_HTML, headers(), total)
end

local function clean(s)
    s = Text.decode((str(s):gsub("<[^>]*>", " ")))
    return (s:gsub("\194\160", " "):gsub("%s+", " "):match("^ ?(.-) ?$"))
end

-- Path inside the site: "/series/<id>/<slug>" or "/chapters/<id>".
local function sitePath(href)
    href = str(href)
    local base = site()
    if href:sub(1, #base) == base then return href:sub(#base + 1) end
    return href:match("^https?://[^/]+(/.*)$") or href
end

local function absolute(url)
    url = str(url)
    if url:sub(1, 1) == "/" then return site() .. url end
    return url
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

local function searchResults(html)
    local out, seen = {}, {}
    for _, block in ipairs(blocks(html, '<article class="bg-base-300')) do
        local path = sitePath(block:match('href="([^"]*/series/[^"]+)"'))
        local title = clean(block:match('class="line%-clamp%-1[^"]*"[^>]*>(.-)</a>')
            or block:match('alt="([^"]-) cover"'))
        title = title:gsub("^Official ", "")
        if path:match("^/series/") and not seen[path] then
            seen[path] = true
            out[#out + 1] = { name = title, path = path, cover = absolute(block:match('<img[^>]-src="([^"]+)"')) }
        end
    end
    return out
end

local function search(params, page)
    local url = site() .. "/search/data?limit=" .. PAGE_SIZE .. "&offset=" .. (page - 1) * PAGE_SIZE
        .. "&display_mode=Full+Display&official=Any&anime=Any&adult=Any&" .. params
    local html, err = get(url)
    if not html then return nil, err end
    return searchResults(html)
end

function WeebCentral.popularNovels(page)
    return search("sort=Popularity&order=Descending", page)
end

function WeebCentral.searchNovels(term, page)
    -- same characters Aidoku removes (the site's search breaks on them)
    term = str(term):gsub("[%[%]!#:()]", " "):match("^%s*(.-)%s*$")
    if term == "" then return {} end
    return search("text=" .. Http.encode(term) .. "&sort=Best+Match&order=Descending", page)
end

-- The <li> of the details list whose <strong> label starts with `label`.
local function item(html, label)
    local from = html:find("<strong[^>]*>%s*" .. label)
    if not from then return "" end
    local to = html:find("</li>", from, true)
    return html:sub(from, (to or #html) - 1)
end

local function links(html)
    local out = {}
    for text in html:gmatch("<a[^>]*>(.-)</a>") do
        text = clean(text)
        if text ~= "" then out[#out + 1] = text end
    end
    return out
end

local STATUS = { Complete = "Completado", Ongoing = "En curso", Hiatus = "En pausa", Canceled = "Cancelado" }

local function chapterList(html)
    local chapters = {}
    for _, block in ipairs(blocks(html, "x-data=")) do
        local path = sitePath(block:match('href="([^"]*/chapters/[%w]+)"'))
        if path:match("^/chapters/") then
            local name = clean(block:match('<span class="grow[^"]*">%s*<span[^>]*>(.-)</span>'))
            chapters[#chapters + 1] = { name = name, path = path, date = block:match('<time[^>]-datetime="([^"]+)"') }
        end
    end
    -- the site lists the newest first
    local ordered = {}
    for i = #chapters, 1, -1 do ordered[#ordered + 1] = chapters[i] end
    return ordered
end

function WeebCentral.parseNovel(path)
    local html, err = get(site() .. path)
    if not html then return nil, err end
    local title = clean(html:match("<h1[^>]*>(.-)</h1>"))
    if title == "" then return nil, "No se encontró el título del manga" end
    local genres = links(item(html, "Tags?%(s%)"))
    for _, kind in ipairs(links(item(html, "Type"))) do table.insert(genres, 1, kind) end
    local status = clean(item(html, "Status"):match("<a[^>]*>(.-)</a>"))

    -- every chapter: <series>/full-chapter-list (the page itself shows only the latest)
    local list_url = site() .. path:gsub("/[^/]*$", "") .. "/full-chapter-list"
    local list_html, lerr = get(list_url, Http.LIST_TOTAL) -- long series: ~20 s on PC
    if not list_html then return nil, lerr end

    return {
        id = path:match("^/series/(%w+)"),
        path = path,
        name = title,
        author = table.concat(links(item(html, "Author")), ", "),
        status = STATUS[status] or status,
        summary = clean(html:match("<strong>%s*Description%s*</strong>%s*<p[^>]*>(.-)</p>")),
        cover = absolute(html:match('<meta property="og:image" content="([^"]+)"')),
        genres = genres,
        chapters = chapterList(list_html),
    }
end

-- Quick check: the series page already lists the newest chapters, 1 request. Long series
-- (2026-12-02): the 6 newest, a "Show All" button, then the first 3, which are skipped (an old
-- known chapter would hide a gap). Short series: every chapter, no button.
function WeebCentral.latestChapters(path)
    local html, err = get(site() .. path)
    if not html then return nil, err end
    local button = html:find("full-chapter-list", 1, true)
    if button then html = html:sub(1, button) end
    return chapterList(html)
end

-- The chapter's pages, in order, as absolute image URLs.
function WeebCentral.parseChapter(path)
    local html, err = get(site() .. path .. "/images?is_prev=False&reading_style=long_strip")
    if not html then return nil, err end
    local from = html:find("<section[^>]-x%-data=\"[^\"]-scroll") or html:find('id="chapter-images"', 1, true)
    if not from then return nil, "No se encontraron las páginas del capítulo" end
    local to = html:find("</section>", from, true) or #html
    local pages = {}
    for url in html:sub(from, to):gmatch('<img[^>]-%ssrc="([^"]+)"') do
        pages[#pages + 1] = absolute(Text.decode(url))
    end
    if #pages == 0 then return nil, "No se encontraron las páginas del capítulo" end
    return pages
end

function WeebCentral.chapterId(path)
    return path:match("^/chapters/(%w+)")
end

return WeebCentral
