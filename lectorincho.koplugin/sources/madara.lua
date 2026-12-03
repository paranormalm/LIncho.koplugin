-- Shared code for Spanish manga sites built on the WordPress "Madara" theme. Contract: lnr/data/source.lua.
-- Ported by hand from Keiyoushi's lib-multisrc/madara (github.com/keiyoushi/extensions-source,
-- Apache-2.0, by the Keiyoushi contributors). The sites themselves are listed in sources/madara_sites.lua.
-- List and search = the theme's search page (/page/N/?s=...&post_type=wp-manga), or the plain
-- archive for sites with a custom look. Chapters = POST <manga>/ajax/chapters/ (newest first).
-- Pages = <img class="wp-manga-chapter-img"> (data-src or src, spaces trimmed).
local Http = require("lnr/data/http")
local Sites = require("lnr/data/sites")
local Text = require("lnr/data/text")

local str = Text.str

local MAX_HTML = 4 * 1024 * 1024
local PAGE_DELAY = 0.5 -- the site's own pages: two per second
local BLOCK_MAX = 6000 -- a list card is never longer; stops a card from swallowing the sidebar
local QUICK = 20 -- quick check: newest chapters kept (more new ones -> "gap", full refresh)
local STATUS = {
    ongoing = "En curso", ["on going"] = "En curso", ["en curso"] = "En curso", ["en emisión"] = "En curso",
    activo = "En curso", completed = "Completado", completado = "Completado", finalizado = "Completado",
    terminado = "Completado", ["on hold"] = "En pausa", ["en pausa"] = "En pausa", hiatus = "En pausa",
    canceled = "Cancelado", cancelled = "Cancelado", cancelado = "Cancelado", abandonado = "Cancelado",
}

local Madara = {}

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

-- Path inside the site, without the address (so a new address keeps working).
local function sitePath(href)
    href = Text.decode(str(href))
    return href:match("^https?://[^/]+(/.*)$") or (href:sub(1, 1) == "/" and href) or nil
end

-- Contents of each <div> whose class list has `word`, cut at the next one (and at BLOCK_MAX).
local function blocks(html, word)
    local starts = {}
    for at, class in html:gmatch('()<div%s+class="([^"]*)"') do
        if (" " .. class .. " "):find(" " .. word .. " ", 1, true) then starts[#starts + 1] = at end
    end
    local out = {}
    for i, at in ipairs(starts) do
        local to = math.min((starts[i + 1] or #html + 1) - 1, at + BLOCK_MAX)
        out[i] = html:sub(at, to)
    end
    return out
end

-- Contents of the first <div> whose class list has `word`, counting nested divs.
local function divContent(html, word)
    local from
    for class, after in html:gmatch('<div%s+class="([^"]*)"[^>]*>()') do
        if (" " .. class .. " "):find(" " .. word .. " ", 1, true) then from = after; break end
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

local function meta(html, prop)
    for tag in html:gmatch("<meta%s[^>]*>") do
        if attr(tag, "property") == prop or attr(tag, "name") == prop then return attr(tag, "content") end
    end
end

-- Builds one source. opts: id, name, site (default address), sub ("manga": folder of the manga
-- pages), archive (true: list from /<sub>/page/N/ instead of the search page, for custom looks).
function Madara.new(opts)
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
        if slug and slug ~= "feed" and slug ~= "page" then return "/" .. sub .. "/" .. slug .. "/", slug end
    end

    -- One list card -> { name, path, cover } (nil if it has no manga link).
    local function card(b)
        -- name: text of a plain title link, else the cover link's title, else the cover's alt
        local path, name, alt, cover
        for tag, inner in b:gmatch("<a(%s[^>]*)>(.-)</a>") do
            local p = mangaPath(attr(tag, "href"))
            if p and (not path or p == path) then
                path = p
                local img = inner:match("<img%s[^>]*>")
                if img then
                    cover = cover or imgSrc(img)
                    local t = attr(tag, "title")
                    alt = alt or (t ~= "" and t) or nil
                    alt = alt or (attr(img, "alt") ~= "" and attr(img, "alt")) or nil
                elseif not name then
                    local text = clean(inner)
                    name = text ~= "" and text or nil
                end
            end
        end
        name = name or alt
        cover = cover or imgSrc(b:match("<img%s[^>]*>") or "")
        if path and name and name ~= "" then
            return { name = name, path = path, cover = cover and escapeUrl(cover) or nil }
        end
    end

    local function listing(path)
        local html, err = get(path)
        if not html then
            if tostring(err):find("404", 1, true) then return {} end -- past the last page
            return nil, err
        end
        local parts
        for _, word in ipairs{ "c-tabs-item__content", "manga__item", "page-item-detail" } do
            parts = blocks(html, word)
            if #parts > 0 then break end
        end
        if #parts == 0 then -- custom look: links that wrap a cover
            for a in html:gmatch("<a%s[^>]*>.-</a>") do
                if a:find("wp-post-image", 1, true) then parts[#parts + 1] = a end
            end
        end
        local out, seen = {}, {}
        for _, b in ipairs(parts) do
            local item = card(b)
            if item and not seen[item.path] then
                seen[item.path] = true
                out[#out + 1] = item
            end
        end
        return out
    end

    -- Most viewed first.
    function S.popularNovels(page)
        if opts.archive then
            return listing("/" .. sub .. "/" .. (page > 1 and "page/" .. page .. "/" or "") .. "?m_orderby=views")
        end
        return listing("/page/" .. page .. "/?s=&post_type=wp-manga&m_orderby=views")
    end

    function S.searchNovels(term, page)
        term = str(term):match("^%s*(.-)%s*$")
        if term == "" then return {} end
        return listing("/page/" .. page .. "/?s=" .. Http.encode(term) .. "&post_type=wp-manga")
    end

    -- Value of a "post-content_item" row by its heading (Estado, Status...).
    local function field(html, ...)
        for item in html:gmatch('<div class="post%-content_item[^"]*">(.-)</div>%s*</div>') do
            local heading = clean(item:match("<h5[^>]*>(.-)</h5>") or ""):lower()
            for _, want in ipairs{ ... } do
                if heading:find(want, 1, true) then
                    return clean(item:match('class="summary%-content[^"]*">(.*)$') or "")
                end
            end
        end
        return ""
    end

    -- Chapters, oldest first. Paid ("premium-block") and scheduled chapters are skipped.
    local function chapterList(html, mpath)
        local list, seen, locked = {}, {}, 0
        for class, li in html:gmatch('<li%s+class="([^"]*wp%-manga%-chapter[^"]*)"[^>]*>(.-)</li>') do
            local href, name = li:match("<a%s[^>]-href%s*=%s*\"([^\"]*)\"[^>]*>(.-)</a>")
            local p = href and href:match("^https?://") and sitePath(href)
            if class:find("premium-block", 1, true) or class:find("scheduled", 1, true) then
                locked = locked + 1
            elseif p and p:sub(1, #mpath) == mpath and #p > #mpath and not seen[p] then
                seen[p] = true
                -- upload date: plain text, or a "new" tag whose title says "hace 3 horas"
                local raw = li:match('chapter%-release%-date[^>]*>(.-)</span>')
                local date = raw and clean(raw)
                if date == "" then date = raw:match('title="([^"]*)"') end
                list[#list + 1] = { name = clean(name), path = p, date = date }
            end
        end
        local out = {}
        for i = #list, 1, -1 do out[#out + 1] = list[i] end -- the site gives newest first
        return out, locked
    end

    function S.parseNovel(path)
        local mpath, slug = mangaPath(path)
        if not mpath then return nil, "Dirección de manga no válida" end
        local html, err = get(mpath)
        if not html then return nil, err end
        local title = html:match('<div class="post%-title">%s*<h1[^>]*>(.-)</h1>') or html:match("<h1[^>]*>(.-)</h1>")
        title = clean(str(title):gsub("<span.-</span>", ""))
        if title == "" then return nil, "No se encontró el título del manga" end
        wait()
        local list, locked = {}, 0
        local ajax = Http.post(site() .. mpath .. "ajax/chapters/", MAX_HTML, nil, { Referer = site() .. mpath })
        if ajax then list, locked = chapterList(ajax, mpath) end
        if #list == 0 then -- some sites list them on the manga page itself
            local l2, k2 = chapterList(html, mpath)
            if #l2 > 0 or k2 > 0 then list, locked = l2, k2 end
        end
        if #list == 0 and locked > 0 then
            return nil, opts.name .. ": este manga solo tiene capítulos de pago.", true
        end
        local summary = divContent(html, "summary__content") or divContent(html, "manga-excerpt")
            or divContent(html, "description-summary")
        local paras = Text.paragraphs(summary or "")
        if #paras == 0 then paras = { meta(html, "og:description") } end
        local status = field(html, "status", "estado")
        local genres = {}
        local gblock = divContent(html, "genres-content") or divContent(html, "manga-genres") or ""
        for g in gblock:gmatch("<a%s[^>]*>(.-)</a>") do genres[#genres + 1] = clean(g) end
        local image = divContent(html, "summary_image") or ""
        local cover = imgSrc(image:match("<img%s[^>]*>") or "") or meta(html, "og:image")
        return {
            id = slug,
            path = mpath,
            name = title,
            status = STATUS[status:lower()] or (status ~= "" and status or nil),
            summary = #paras > 0 and Text.escape(table.concat(paras, "\n\n")) or nil,
            cover = cover and escapeUrl(cover) or nil,
            genres = genres,
            chapters = list,
        }
    end

    -- Quick check: only the chapter list request (skips the manga page), cut to the QUICK newest
    -- (a contiguous run, so Quick.split still spots a gap). Cutting also keeps a site-wide change
    -- of chapter addresses from looking like hundreds of new chapters: then none is known -> gap.
    function S.latestChapters(path)
        local mpath = mangaPath(path)
        if not mpath then return nil, "Dirección de manga no válida" end
        wait()
        local ajax, err = Http.post(site() .. mpath .. "ajax/chapters/", MAX_HTML, nil, { Referer = site() .. mpath })
        local list = ajax and chapterList(ajax, mpath) or {}
        if #list == 0 then -- some sites list them on the manga page itself
            local html, gerr = get(mpath)
            if not html then return nil, gerr or err end
            list = chapterList(html, mpath)
        end
        local out = {}
        for i = math.max(1, #list - QUICK + 1), #list do out[#out + 1] = list[i] end
        return out
    end

    -- The chapter's pages, in order, as absolute image URLs.
    function S.parseChapter(path)
        path = sitePath(path)
        if not path then return nil, "Dirección de capítulo no válida" end
        local html, err = get(path)
        if not html then return nil, err end
        local pages = {}
        for tag in html:gmatch("<img%s[^>]*>") do
            if tag:find("wp-manga-chapter-img", 1, true) then
                local url = imgSrc(tag)
                if url then
                    if url:sub(1, 2) == "//" then url = "https:" .. url
                    elseif url:sub(1, 1) == "/" then url = site() .. url end
                    pages[#pages + 1] = escapeUrl(url)
                end
            end
        end
        if #pages == 0 then
            local body = divContent(html, "reading-content") or ""
            if #clean(body) > 200 then
                return nil, opts.name .. ": este capítulo es una novela (texto), no manga.", true
            end
            return nil, "No se encontraron las páginas del capítulo"
        end
        return pages
    end

    return S
end

return Madara
