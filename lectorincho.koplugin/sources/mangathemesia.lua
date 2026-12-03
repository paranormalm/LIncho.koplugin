-- Shared code for Spanish manga sites built on the WordPress "MangaThemesia" (MangaReader) theme.
-- Contract: lnr/data/source.lua. Ported by hand from Keiyoushi's lib-multisrc/mangathemesia
-- (github.com/keiyoushi/extensions-source, Apache-2.0, by the Keiyoushi contributors).
-- The sites themselves are listed in sources/mangathemesia_sites.lua.
-- List = /manga/?page=N&order=popular, search = /manga/?title=...&page=N (cards: div.bsx).
-- Chapters = #chapterlist li (newest first). Pages = the "images" array of ts_reader.run(...)
-- in the chapter page (also base64-hidden), else the <img> tags inside #readerarea.
local Http = require("lnr/data/http")
local Sites = require("lnr/data/sites")
local Text = require("lnr/data/text")

local str = Text.str

local MAX_HTML = 4 * 1024 * 1024
local PAGE_DELAY = 0.5 -- the site's own pages: two per second
local STATUS = {
    ongoing = "En curso", ["en curso"] = "En curso", publishing = "En curso", activo = "En curso",
    completed = "Completado", completado = "Completado", finalizado = "Completado", terminado = "Completado",
    hiatus = "En pausa", ["on hold"] = "En pausa", ["en pausa"] = "En pausa", pausado = "En pausa",
    dropped = "Cancelado", cancelled = "Cancelado", canceled = "Cancelado", cancelado = "Cancelado",
    abandonado = "Cancelado",
}

local Themesia = {}

local function clean(s)
    s = Text.decode((str(s):gsub("<[^>]*>", " ")))
    return (s:gsub("\194\160", " "):gsub("%s+", " "):match("^ ?(.-) ?$"))
end

local function attr(tag, name)
    name = name:gsub("%-", "%%-")
    local v = tag:match("%s" .. name .. '%s*=%s*"([^"]*)"') or tag:match("%s" .. name .. "%s*=%s*'([^']*)'")
    return v and Text.decode(v):match("^%s*(.-)%s*$")
end

-- Image address of an <img> tag (lazy-load attributes first; skips inline placeholders).
local function imgSrc(tag)
    for _, name in ipairs{ "data-src", "data-lazy-src", "src" } do
        local v = attr(tag, name)
        if v and v ~= "" and not v:match("^data:") then return v end
    end
end

-- Spaces and non-ASCII letters in a page address must be escaped for the request.
local function escapeUrl(u)
    return (u:gsub("[%s\128-\255]", function(c) return string.format("%%%02X", c:byte()) end))
end

-- Contents of the <div> that starts at the first match of `open` (a Lua pattern), counting nested divs.
local function divAfter(html, open)
    local _, stop = html:find(open)
    if not stop then return nil end
    local from = html:find(">", stop, true)
    if not from then return nil end
    from = from + 1
    local depth = 1
    for start, slash in html:gmatch("()<(/?)div%f[^%w]") do
        if start >= from then
            depth = depth + (slash == "/" and -1 or 1)
            if depth == 0 then return html:sub(from, start - 1) end
        end
    end
    return html:sub(from)
end

-- Base64 (the theme sometimes hides the reader script in a data: address).
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function unbase64(s)
    s = s:gsub("[^%w%+/=]", "")
    return (s:gsub(".", function(c)
        if c == "=" then return "" end
        local n = B64:find(c, 1, true) - 1
        local bits = ""
        for i = 6, 1, -1 do bits = bits .. (math.floor(n / 2 ^ (i - 1)) % 2) end
        return bits
    end):gsub("%d%d%d?%d?%d?%d?%d?%d?", function(b)
        if #b ~= 8 then return "" end
        return string.char(tonumber(b, 2))
    end))
end

-- Builds one source. opts: id, name, site (default address, may include a folder like /wp),
-- sub ("manga": folder of the manga pages and of the list).
function Themesia.new(opts)
    local sub = opts.sub or "manga"
    local function site() return Sites.base(opts.id, opts.site) end
    local function headers() return { Referer = site() .. "/" } end

    local S = {
        id = opts.id,
        name = opts.name,
        lang = "es",
        kind = "manga",
        site = opts.site,
        delay = 0.5,
        image_headers = headers,
    }

    -- Path inside the site, without the address or its folder (so a new address keeps working).
    local function sitePath(href)
        href = Text.decode(str(href))
        local base = site()
        if href:sub(1, #base + 1) == base .. "/" then return href:sub(#base + 1) end
        local p = href:match("^https?://[^/]+(/.*)$") or (href:sub(1, 1) == "/" and href:sub(2, 2) ~= "/" and href) or nil
        local folder = base:match("^https?://[^/]+(/.-)/?$")
        if p and folder and folder ~= "" and p:sub(1, #folder + 1) == folder .. "/" then p = p:sub(#folder + 1) end
        return p
    end

    local function absolute(u)
        if u:sub(1, 2) == "//" then return "https:" .. u end
        if u:sub(1, 1) == "/" then return site() .. u end
        return u
    end

    local last = 0
    local function wait()
        local socket = require("socket")
        local now = socket.gettime and socket.gettime() or os.time()
        if now - last < PAGE_DELAY then socket.sleep(PAGE_DELAY - (now - last)) end
        last = socket.gettime and socket.gettime() or os.time()
    end
    local function get(path)
        wait()
        return Http.getBinary(site() .. path, MAX_HTML, headers(), 60)
    end

    -- "/<sub>/<slug>/" (also accepts a full address).
    local function mangaPath(path)
        local slug = str(sitePath(path)):match("^/" .. sub:gsub("%-", "%%-") .. "/([^/?#]+)")
        if slug and slug ~= "feed" and slug ~= "page" and slug ~= "list-mode" then
            return "/" .. sub .. "/" .. slug .. "/", slug
        end
    end

    local function listing(path)
        local html, err = get(path)
        if not html then
            if tostring(err):find("404", 1, true) then return {} end -- past the last page
            return nil, err
        end
        local out, seen = {}, {}
        for card in html:gmatch('<div class="bsx">(.-)</a>') do
            local tag = card:match("<a(%s[^>]*)>")
            local p = tag and mangaPath(attr(tag, "href"))
            if p and not seen[p] then
                local name = clean(card:match('<div class="tt">(.-)</div>') or "")
                if name == "" then name = attr(tag, "title") or "" end
                local cover = imgSrc(card:match("<img%s[^>]*>") or "")
                if name ~= "" then
                    seen[p] = true
                    out[#out + 1] = { name = name, path = p, cover = cover and escapeUrl(absolute(cover)) or nil }
                end
            end
        end
        return out
    end

    function S.popularNovels(page)
        return listing("/" .. sub .. "/?page=" .. page .. "&order=popular")
    end

    function S.searchNovels(term, page)
        term = str(term):match("^%s*(.-)%s*$")
        if term == "" then return {} end
        return listing("/" .. sub .. "/?title=" .. Http.encode(term) .. "&page=" .. page)
    end

    -- Status text: table row (<td>Status</td><td>..</td>) or "Estado <i>..</i>" box.
    local function status(html)
        for k, v in html:gmatch("<td>(.-)</td>%s*<td>(.-)</td>") do
            local key = clean(k):lower()
            if key == "status" or key == "estado" then return clean(v) end
        end
        for box in html:gmatch('<div class="imptdt">(.-)</div>') do
            local key = clean(box:gsub("<i>.*", "")):lower()
            if key == "status" or key == "estado" then return clean(box:match("<i>(.-)</i>") or "") end
        end
        return ""
    end

    -- Chapters, oldest first (the site gives newest first).
    local function chapterList(html)
        local area = html:match('id="chapterlist"(.*)$') or ""
        local list, seen = {}, {}
        for li in area:gmatch("<li%s+data%-num=[^>]*>(.-)</li>") do
            local href = li:match("<a%s[^>]-href%s*=%s*\"([^\"]*)\"")
            local p = href and sitePath(href)
            if p and #p > 1 and not seen[p] then
                seen[p] = true
                local name = clean(li:match('class="chapternum">(.-)</span>') or li:match('class="lch">(.-)</div>') or "")
                if name == "" then name = clean((li:gsub('<span class="chapterdate">.-</span>', ""))) end
                list[#list + 1] = { name = name, path = p, date = clean(li:match('class="chapterdate">(.-)</span>') or "") }
            end
        end
        local out = {}
        for i = #list, 1, -1 do out[#out + 1] = list[i] end
        return out
    end

    function S.parseNovel(path)
        local mpath, slug = mangaPath(path)
        if not mpath then return nil, "Dirección de manga no válida" end
        local html, err = get(mpath)
        if not html then return nil, err end
        local title = clean(html:match('<h1[^>]-class="entry%-title"[^>]*>(.-)</h1>') or html:match("<h1[^>]*>(.-)</h1>"))
        if title == "" then return nil, "No se encontró el título del manga" end
        local chapters = chapterList(html)
        local paras = Text.paragraphs(divAfter(html, '<div[^>]-itemprop="description"') or "")
        local genres = {}
        local gblock = html:match('<span class="mgen">(.-)</span>') or divAfter(html, '<div class="seriestugenre"') or ""
        for g in gblock:gmatch("<a%s[^>]*>(.-)</a>") do genres[#genres + 1] = clean(g) end
        local thumb = divAfter(html, '<div class="thumb"') or ""
        local cover = imgSrc(thumb:match("<img%s[^>]*>") or "")
        local st = status(html)
        return {
            id = slug,
            path = mpath,
            name = title,
            status = STATUS[st:lower()] or (st ~= "" and st or nil),
            summary = #paras > 0 and Text.escape(table.concat(paras, "\n\n")) or nil,
            cover = cover and escapeUrl(absolute(cover)) or nil,
            genres = genres,
            chapters = chapters,
        }
    end

    -- The chapter's pages, in order, as absolute image URLs.
    function S.parseChapter(path)
        path = sitePath(path)
        if not path then return nil, "Dirección de capítulo no válida" end
        local html, err = get(path)
        if not html then return nil, err end
        local script = html:match('src="data:text/javascript;base64,(dHNfcmVhZGVyLnJ1bih7[^"]*)"')
        local text = script and unbase64(script) or html
        local list = text:match('["\']?images["\']?%s*[:=]%s*(%b[])')
        local pages = {}
        for u in str(list):gmatch('"([^"]+)"') do
            local url = u:gsub("\\/", "/")
            pages[#pages + 1] = escapeUrl(absolute(url))
        end
        if #pages == 0 then -- older sites: plain <img> tags in the reader
            local area = divAfter(html, '<div[^>]-id="readerarea"') or ""
            area = area:gsub("<noscript>.-</noscript>", "")
            for tag in area:gmatch("<img%s[^>]*>") do
                local u = imgSrc(tag)
                if u then pages[#pages + 1] = escapeUrl(absolute(u)) end
            end
        end
        if #pages == 0 then return nil, "No se encontraron las páginas del capítulo" end
        return pages
    end

    return S
end

Themesia._unbase64 = unbase64 -- for tests

return Themesia
