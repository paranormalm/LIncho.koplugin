-- Chikari (chikari.moe, English). Contract: lnr/data/source.lua. Two sources share this code:
-- "chikari" (novels) and "chikari_manga" (manga, manhwa, manhua, OEL). Never change an id.
-- JSON API used by the site itself: list/search = /api/series (type=...), novels under /api/novels/<slug>,
-- comics under /api/series/<slug>. All content ratings are listed (user's choice, 0.77.0).
-- Novel chapter text = paragraphs split by newlines with inline <em>/<i>/<strong>; saved as rich lines.
-- Comic chapters: one row per scan group (?scan=<slug>); pages are WebP/JPG.
-- Images live on cdn.irakich.st and cdn.chikari.moe (same paths); some networks can't reach the first,
-- so every image goes through cdn.chikari.moe (ivo-hr/apikomicreader.koplugin, read, not copied).
-- `number` is the site's own chapter number (it may differ from the "Chapter N" in the title).
local Http = require("lnr/data/http")
local Text = require("lnr/data/text")

local str = Text.str

local SITE = "https://chikari.moe"
local API = SITE .. "/api"
local MIRROR = "cdn.chikari.moe"
local MAX_JSON = 8 * 1024 * 1024
local PER_PAGE = 36
local QUICK = 20 -- chapters asked by the quick check
local RATINGS = "&content_rating=safe,suggestive,erotica,pornographic"
local STATUS = { releasing = "Ongoing", completed = "Completed", hiatus = "Hiatus", cancelled = "Cancelled",
    finished = "Completed", ongoing = "Ongoing" }

local function list(v) return type(v) == "table" and v or {} end
local function text(v) return type(v) == "string" and (v:gsub("%s+", " "):match("^ ?(.-) ?$")) or "" end
local function numText(n) return (string.format("%.2f", n):gsub("0+$", ""):gsub("%.$", "")) end

-- 404 (title or chapter gone) comes back as gone = true.
local function api(path)
    local body, err = Http.getBinary(API .. path, MAX_JSON,
        { Accept = "application/json", Referer = SITE .. "/" }, 60)
    if not body then return nil, err, str(err):match("404") ~= nil end
    local ok, data = pcall(require("json").decode, body)
    if not ok or type(data) ~= "table" then return nil, "Respuesta no válida (no es JSON)" end
    return data
end

local function mirror(url)
    url = text(url)
    local path = url:match("^https?://[^/]+(/.*)$")
    return path and ("https://" .. MIRROR .. path) or url
end

-- Missing spaces around italics/bold on some novels ("the<em>Sutra</em>and" -> "the <em>Sutra</em> and").
local function spaced(body)
    body = body:gsub("([%w:;,%.!%?])(<[eEiIbBsS]%a*>)", function(c, tag)
        local t = tag:lower()
        if t == "<em>" or t == "<i>" or t == "<strong>" or t == "<b>" then return c .. " " .. tag end
    end)
    body = body:gsub("(</[eEiIbBsS]%a*>)(%w)", function(tag, c)
        local t = tag:lower()
        if t == "</em>" or t == "</i>" or t == "</strong>" or t == "</b>" then return tag .. " " .. c end
    end)
    return body
end

local SITES = {
    { id = "chikari", name = "Chikari", kind = "novel", types = "type=novel", api = "/novels/",
      chapters = 500, folder = "/novels/" },
    { id = "chikari_manga", name = "Chikari Manga", kind = "manga", delay = 0.5,
      types = "type=manga&type=manhwa&type=manhua&type=oel", api = "/series/", chapters = 200, folder = "/series/" },
}

local function make(cfg)
    local manga = cfg.kind == "manga"
    local Chikari = { id = cfg.id, name = cfg.name, lang = "en", kind = cfg.kind, delay = cfg.delay,
        image_headers = { Referer = SITE .. "/" } }

    local function listing(query, page)
        local data, err = api("/series?" .. cfg.types .. "&sort=popular&limit=" .. PER_PAGE
            .. "&offset=" .. (page - 1) * PER_PAGE .. RATINGS .. query)
        if not data then return nil, err end
        local out = {}
        for _, r in ipairs(list(data.items)) do
            local slug = type(r) == "table" and text(r.slug) or ""
            local novel = type(r) == "table" and (r.medium == "novel" or r.type == "novel")
            if slug ~= "" and novel ~= manga then
                out[#out + 1] = { name = text(r.title) ~= "" and text(r.title) or slug, path = cfg.folder .. slug,
                    cover = mirror(r.cover_url) }
            end
        end
        return out
    end

    function Chikari.popularNovels(page) return listing("", page) end

    function Chikari.searchNovels(term, page)
        term = str(term):match("^%s*(.-)%s*$")
        if term == "" then return {} end
        return listing("&q=" .. Http.encode(term), page)
    end

    local function slugOf(path)
        return str(path):match("^" .. cfg.folder:gsub("%p", "%%%0") .. "([%w_%-]+)$")
    end

    -- Chapter rows of `items` (API order kept), appended to `out`.
    local function rows(slug, items, out)
        for _, c in ipairs(items) do
            local n = type(c) == "table" and tonumber(c.number)
            if n then
                local num, title = numText(n), text(c.title)
                local name = title
                if name == "" then name = "Chapter " .. num
                elseif manga and not name:lower():find("^ch") then name = "Chapter " .. num .. " - " .. name end
                local vol = text(c.volume)
                vol = vol ~= "" and ("Volume " .. vol) or nil
                if manga then
                    local scans = list(c.scans)
                    if #scans == 0 then scans = { {} } end
                    for _, s in ipairs(scans) do
                        local scan = type(s) == "table" and text(s.slug) or ""
                        out[#out + 1] = { name = name, number = n, volume = vol, date = text(c.created_at),
                            group = type(s) == "table" and text(s.name) ~= "" and text(s.name) or nil,
                            path = cfg.folder .. slug .. "/" .. num .. (scan ~= "" and ("?scan=" .. scan) or "") }
                    end
                else
                    out[#out + 1] = { name = name, volume = vol, date = text(c.created_at),
                        path = cfg.folder .. slug .. "/" .. num }
                end
            end
        end
        return out
    end

    local function chapters(slug)
        local out, offset, total = {}, 0, 1
        while offset < total and offset < 20000 do
            local data, err = api(cfg.api .. slug .. "/chapters?order=asc&limit=" .. cfg.chapters .. "&offset=" .. offset)
            if not data then return nil, err end
            total = tonumber(data.total) or 0
            local got = list(data.items)
            rows(slug, got, out)
            if #got == 0 then break end
            offset = offset + #got
        end
        return out
    end

    -- Quick check: the newest QUICK chapters (newest first from the API, turned oldest-first;
    -- a contiguous block, so no old chapter sits next to new ones), 1 request instead of
    -- the title + every page of 500 (novels) / 200 (comics). Comics: one row per scan, as above.
    function Chikari.latestChapters(path)
        local slug = slugOf(path)
        if not slug then return nil, "Dirección no válida" end
        local data, err = api(cfg.api .. slug .. "/chapters?order=desc&limit=" .. QUICK .. "&offset=0")
        if not data then return nil, err end
        local items, asc = list(data.items), {}
        for i = #items, 1, -1 do asc[#asc + 1] = items[i] end
        return rows(slug, asc, {})
    end

    function Chikari.parseNovel(path)
        local slug = slugOf(path)
        if not slug then return nil, "Dirección no válida" end
        local d, err, gone = api(cfg.api .. slug)
        if not d then
            if gone then return nil, "This title is no longer on Chikari.", true end
            return nil, err
        end
        local name = text(d.title)
        if name == "" then return nil, "No se encontró el título" end
        local people, seen = {}, {}
        for _, a in ipairs(list(d.authors)) do
            local n = type(a) == "table" and text(a.name) or ""
            if n ~= "" and not seen[n] then seen[n] = true; people[#people + 1] = n end
        end
        local genres = {}
        for _, g in ipairs(list(d.genres)) do
            local n = type(g) == "table" and text(g.name) or ""
            if n ~= "" then genres[#genres + 1] = n end
        end
        local chs, cerr = chapters(slug)
        if not chs then return nil, cerr end
        if #chs == 0 then return nil, "This title has no chapters on Chikari yet.", true end
        local summary = type(d.description) == "string" and d.description:gsub("\r", ""):match("^%s*(.-)%s*$") or ""
        return {
            id = slug,
            path = cfg.folder .. slug,
            name = name,
            author = table.concat(people, ", "),
            status = STATUS[text(d.status)],
            summary = summary,
            cover = mirror(d.cover_url),
            genres = genres,
            chapters = chs,
        }
    end

    local function chapterParts(path)
        local slug, num, scan = str(path):match("^" .. cfg.folder:gsub("%p", "%%%0") .. "([%w_%-]+)/([%d%.]+)(.*)$")
        if not slug then return nil end
        scan = scan:match("^%?scan=([%w_%-]+)$") or (scan == "" and "") or nil
        if not scan then return nil end
        return slug, num, scan
    end

    function Chikari.parseChapter(path)
        local slug, num, scan = chapterParts(path)
        if not slug then return nil, "Dirección de capítulo no válida" end
        if manga then
            local d, err, gone = api("/series/" .. slug .. "/chapters/" .. num .. (scan ~= "" and ("?scan=" .. scan) or ""))
            if not d then
                if gone then return nil, "This chapter is no longer on Chikari.", true end
                return nil, err
            end
            local pages = {}
            for _, u in ipairs(list(d.pages)) do
                if text(u):match("^https?://") then pages[#pages + 1] = mirror(u) end
            end
            if #pages == 0 then return nil, "This chapter has no pages on Chikari.", true end
            return pages
        end
        local d, err, gone = api("/novels/" .. slug .. "/chapters/" .. num .. "/read")
        if not d then
            if gone then return nil, "This chapter is no longer on Chikari.", true end
            return nil, err
        end
        if d.locked == true then
            local why = text(d.lock_reason)
            return nil, "This chapter is locked on Chikari" .. (why ~= "" and (": " .. why) or "."), true
        end
        if type(d.body) ~= "string" then return nil, "Chikari: el capítulo no tiene texto" end
        local lines = Text.richLines(spaced(d.body))
        if #Text.plain(table.concat(lines, " ")) < 100 then
            return nil, "Chikari: el capítulo no tiene texto legible"
        end
        return table.concat(lines, "\n")
    end

    -- Key without the slug (survives a title rename): "<number>" or "<number>@<scan>".
    function Chikari.chapterId(path)
        local _slug, num, scan = chapterParts(path)
        if not num then return nil end
        return scan ~= "" and (num .. "@" .. scan) or num
    end

    return Chikari
end

local out = {}
for i, cfg in ipairs(SITES) do out[i] = make(cfg) end
return out
