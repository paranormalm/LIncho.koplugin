-- Mangapill (manga, English). Contract: lnr/data/source.lua (kind = "manga").
-- Plain HTML pages (checked 2026-12-04). Pictures and covers need Referer = the site.
-- The site has no "popular" order: "Populares" = ongoing series, in the site's own order
-- (best known first). Pages show no upload dates and no authors.
local Http = require("lnr/data/http")
local Sites = require("lnr/data/sites")
local Text = require("lnr/data/text")

local str = Text.str

local DEFAULT_SITE = "https://mangapill.com"
local MAX_HTML = 4 * 1024 * 1024
local function site() return Sites.base("mangapill", DEFAULT_SITE) end
local function headers() return { Referer = site() .. "/" } end

local Mangapill = {
    id = "mangapill",
    name = "Mangapill",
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

-- Path inside the site: "/manga/<id>/<slug>" or "/chapters/<id>/<slug>".
local function sitePath(href)
    href = Text.decode(str(href))
    return href:match("^https?://[^/]+(/.*)$") or href
end

-- One card per series: the cover link, then the title link (same address).
local function cards(html)
    local out, seen = {}, {}
    for href, img in html:gmatch('<a href="(/manga/[^"]+)" class="relative block">(.-)</a>') do
        local path = sitePath(href)
        if not seen[path] then
            seen[path] = true
            local from = html:find('<a href="' .. href .. '" class="mb-2">', 1, true)
            local title = from and clean(html:match('<div class="mt%-3[^"]*">(.-)</div>', from)) or ""
            if title == "" then title = path:match("([^/]+)$"):gsub("%-", " ") end
            out[#out + 1] = { name = title, path = path, cover = str(img:match('data%-src="([^"]+)"')) }
        end
    end
    return out
end

local function list(query, page)
    local html, err = get(site() .. "/search?" .. query .. "&page=" .. page)
    if not html then return nil, err end
    return cards(html)
end

function Mangapill.popularNovels(page)
    return list("q=&type=&status=publishing", page)
end

function Mangapill.searchNovels(term, page)
    term = str(term):match("^%s*(.-)%s*$")
    if term == "" then return {} end
    return list("q=" .. Http.encode(term) .. "&type=&status=", page)
end

local STATUS = { publishing = "En curso", finished = "Completado", ["on hiatus"] = "En pausa",
    discontinued = "Cancelado", ["not yet published"] = "Sin publicar" }

-- Text of the <div> after <label>label</label>.
local function field(html, label)
    return clean(html:match('<label[^>]*>%s*' .. label .. '%s*</label>%s*<div>(.-)</div>'))
end

function Mangapill.parseNovel(path)
    local html, err = get(site() .. path)
    if not html then return nil, err end
    local title = clean(html:match("<h1[^>]*>(.-)</h1>"))
    if title == "" then return nil, "No se encontró el título del manga" end
    local genres = {}
    for g in html:gmatch('<a[^>]-href="/search%?genre=[^"]*"[^>]*>(.-)</a>') do genres[#genres + 1] = clean(g) end
    local kind = field(html, "Type")
    if kind ~= "" then table.insert(genres, 1, kind) end
    local status = field(html, "Status")
    local head = html:sub(1, (html:find('id="chapters"', 1, true) or #html))
    local summary = head:match('<p class="text%-sm text%-%-secondary">(.-)</p>')

    -- every chapter is on this page, newest first
    local chapters = {}
    local list_from = html:find('id="chapters"', 1, true)
    if list_from then
        for href, name in html:sub(list_from):gmatch('<a[^>]-href="(/chapters/[^"]+)"[^>]*>(.-)</a>') do
            table.insert(chapters, 1, { name = clean(name), path = sitePath(href) })
        end
    end

    return {
        id = path:match("^/manga/(%d+)"),
        path = path,
        name = title,
        status = STATUS[status:lower()] or status,
        summary = clean(summary),
        cover = str(head:match('<img data%-src="([^"]+)"')),
        genres = genres,
        chapters = chapters,
    }
end

-- The chapter's pages, in order, as absolute image URLs.
function Mangapill.parseChapter(path)
    local html, err = get(site() .. path)
    if not html then return nil, err end
    local pages = {}
    for tag in html:gmatch("<img[^>]+>") do
        if tag:find("js%-page") then
            local url = tag:match('data%-src="([^"]+)"')
            if url then pages[#pages + 1] = Text.decode(url) end
        end
    end
    if #pages == 0 then return nil, "No se encontraron las páginas del capítulo" end
    return pages
end

-- "/chapters/181-10007000/akuma-no-ikenie-chapter-7" -> "181-10007000" (the slug may change).
function Mangapill.chapterId(path)
    return path:match("^/chapters/([%w%-]+)")
end

return Mangapill
