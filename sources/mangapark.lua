-- MangaPark (manga, English) at mangapark.cc: a copy site, not the original mangapark.net
-- (that one is blocked on some networks). Contract: lnr/data/source.lua (kind = "manga").
-- Plain HTML pages (checked 2026-12-04). The series page shows the newest 200 chapters;
-- older ones come from "<series>/chapters?lang=en&offset=N" in batches of 200.
-- Novels on the site are left out of lists (type filter).
local Http = require("lnr/data/http")
local Sites = require("lnr/data/sites")
local Text = require("lnr/data/text")

local str = Text.str

local DEFAULT_SITE = "https://mangapark.cc"
local MAX_HTML = 4 * 1024 * 1024
local MAX_BATCHES = 50 -- 10,000 chapters: stops a site loop
local TYPES = "type%5B%5D=manga&type%5B%5D=manhwa&type%5B%5D=manhua"
local function site() return Sites.base("mangapark", DEFAULT_SITE) end
local function headers() return { Referer = site() .. "/" } end

local Mangapark = {
    id = "mangapark",
    name = "MangaPark",
    lang = "en",
    kind = "manga",
    site = DEFAULT_SITE,
    image_headers = headers,
}

local function get(url, total)
    return Http.getBinary(url, MAX_HTML, headers(), total)
end

local function clean(s)
    s = Text.decode((str(s):gsub("<br%s*/?>", "\n"):gsub("<[^>]*>", " ")))
    s = s:gsub("\194\160", " "):gsub("[ \t\r]+", " "):gsub(" ?\n ?", "\n"):gsub("\n\n\n+", "\n\n")
    return (s:match("^%s*(.-)%s*$"))
end

local function sitePath(href)
    href = Text.decode(str(href))
    return href:match("^https?://[^/]+(/.*)$") or href
end

-- One card per series: <div class="unit ..."> with the poster link and its cover.
local function cards(html)
    local out, seen = {}, {}
    for href, title, body in html:gmatch('<a href="([^"]+)" class="poster"[^>]-title="([^"]*)"[^>]*>(.-)</a>') do
        local path = sitePath(href)
        if path:find("^/manga/") and not seen[path] then
            seen[path] = true
            out[#out + 1] = { name = clean(title), path = path, cover = str(body:match('<img src="([^"]+)"')) }
        end
    end
    return out
end

local function list(query, page)
    local html, err = get(site() .. "/search?" .. query .. "&" .. TYPES .. "&page=" .. page)
    if not html then return nil, err end
    return cards(html)
end

-- The site has no view counts: "Populares" = best rated.
function Mangapark.popularNovels(page)
    return list("q=&sort=rating", page)
end

function Mangapark.searchNovels(term, page)
    term = str(term):match("^%s*(.-)%s*$")
    if term == "" then return {} end
    return list("q=" .. Http.encode(term), page)
end

local STATUS = { ongoing = "En curso", completed = "Completado", hiatus = "En pausa", ["on hiatus"] = "En pausa",
    cancelled = "Cancelado", canceled = "Cancelado", discontinued = "Cancelado" }

-- "<span>Label:</span> <span>...</span>" in the "More information" box.
local function meta(html, label)
    return html:match("<span>%s*" .. label .. ":%s*</span>%s*<span>(.-)</span>")
end

-- "Chapter 137: Breakers Chapter 137" -> "Chapter 137" (the part after ":" only repeats it).
local function chapterName(s)
    local head, tail = s:match("^(.-):%s*(.+)$")
    if head and tail:lower():find("chapter%s*[%d%.]+%s*$") then return head end
    return s
end

-- Adds the chapters of one HTML batch (newest first) to `into`; `volume` carries over batches.
local function addChapters(html, into, volume)
    for kind, block in html:gmatch('<li class="([%w%-]+)"(.-)</li>') do
        if kind == "volume-group-title" then
            volume = clean(block:match("^[^>]*>(.*)$"))
        elseif kind == "item" then
            local href, body = block:match('<a href="([^"]+)"[^>]*>(.-)</a>')
            if href then
                local spans = {}
                for s in body:gmatch("<span>(.-)</span>") do spans[#spans + 1] = s end
                into[#into + 1] = {
                    name = chapterName(clean(spans[1])),
                    path = sitePath(href),
                    number = tonumber(block:match('data%-number="([^"]+)"')),
                    date = spans[2] and clean(spans[2]) or nil,
                    volume = volume ~= "No Volume" and volume ~= "" and volume or nil,
                }
            end
        end
    end
    return volume
end

local function oldestFirst(newest)
    local out = {}
    for i = #newest, 1, -1 do out[#out + 1] = newest[i] end
    return out
end

local function chapterBlock(html)
    local from = html:find('data-chapters-url="', 1, true)
    return from and html:sub(from) or ""
end

function Mangapark.parseNovel(path)
    local html, err = get(site() .. path)
    if not html then return nil, err end
    local title = clean(html:match("<h1[^>]*>(.-)</h1>"))
    if title == "" then return nil, "No se encontró el título del manga" end
    local info = html:match('<div class="info">(.-)<h1') or ""
    local status = clean(info:match("<p>(.-)</p>"))
    local genres = {}
    for g in str(meta(html, "Genres")):gmatch("<a[^>]*>(.-)</a>") do genres[#genres + 1] = clean(g) end
    local kind = clean(meta(html, "Type"))
    if kind ~= "" then table.insert(genres, 1, kind) end
    local authors = {}
    for a in str(meta(html, "Author")):gmatch("<a[^>]*>(.-)</a>") do authors[#authors + 1] = clean(a) end
    local summary = html:match('id="synopsis".-<div class="modal%-body">(.-)</div>')
        or html:match('<div class="text short">(.-)</div>')

    local newest = {}
    local block = chapterBlock(html)
    local volume = addChapters(block, newest)
    local url = block:match('^data%-chapters%-url="([^"]+)"')
    local more = block:find("chapter-load-more", 1, true)
        and not block:match('class="btn btn%-secondary1 chapter%-load%-more"%s+hidden')
    local batches, offset = 0, #newest
    while more and url and batches < MAX_BATCHES do
        batches = batches + 1
        local part, perr = get(site() .. url .. "?lang=en&offset=" .. offset)
        if not part then return nil, perr end
        local before = #newest
        volume = addChapters(part, newest, volume)
        local next_offset = tonumber(part:match('data%-next%-offset="(%d+)"'))
        more = part:find('data-has-more="true"', 1, true) and #newest > before
            and next_offset and next_offset > offset
        offset = next_offset or offset
    end

    return {
        id = path:match("^/manga/([^/?#]+)"),
        path = path,
        name = title,
        author = #authors > 0 and table.concat(authors, ", ") or nil,
        status = STATUS[status:lower()] or (status ~= "" and status or nil),
        summary = clean(summary),
        cover = str(html:match('<div class="poster">%s*<div><img src="([^"]+)"')),
        genres = genres,
        chapters = oldestFirst(newest),
    }
end

-- Only the newest 200 chapters (the series page), 1 request.
function Mangapark.latestChapters(path)
    local html, err = get(site() .. path)
    if not html then return nil, err end
    local newest = {}
    addChapters(chapterBlock(html), newest)
    return oldestFirst(newest)
end

-- The chapter's pages, in order, as absolute image URLs (alt="Chapter N - Page M").
function Mangapark.parseChapter(path)
    local html, err = get(site() .. path)
    if not html then return nil, err end
    local pages = {}
    for tag in html:gmatch("<img[^>]+>") do
        if tag:find('alt="[^"]*%- Page %d+"') then
            local url = tag:match('src="([^"]+)"')
            if url then pages[#pages + 1] = Text.decode(url) end
        end
    end
    if #pages == 0 then return nil, "No se encontraron las páginas del capítulo" end
    return pages
end

-- "/read/breakers/en/chapter-137" stays the same; it is the id.
function Mangapark.chapterId(path)
    return path:match("^/read/([^?#]+)")
end

return Mangapark
