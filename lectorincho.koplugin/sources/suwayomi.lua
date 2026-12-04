-- One Suwayomi source seen as a LectorIncho manga source (through lnr/data/suwayomi), plus
-- "Suwayomi: Biblioteca" (sid nil): the manga in the Suwayomi library, from any of its sources.
-- Manga path: Suwayomi's manga id ("41"). Chapter path: "<manga id>/<chapter id>".
-- Both ids belong to that server: a new Suwayomi install gives new ids (saved manga then fail).
-- Pages are plain images on the server, downloaded like any manga (data/cbz).
local Bridge = require("lnr/data/suwayomi")
local Sites = require("lnr/data/sites")

local Swy = {}

local STATUS = { ONGOING = "En curso", COMPLETED = "Completado", ON_HIATUS = "En pausa", CANCELLED = "Cancelado",
    PUBLISHING_FINISHED = "Completado" }

local function str(v) return type(v) == "string" and v or "" end

local function base()
    local b = Sites.suwayomi()
    if not b then return nil, Bridge.OFF, true end
    return b
end

local function cover(b, m)
    local t = str(m.thumbnailUrl)
    if t == "" then return "" end
    if t:match("^https?://") then return t end
    return b .. t
end

local function items(b, list)
    local out = {}
    for _i, m in ipairs(type(list) == "table" and list or {}) do
        if type(m) == "table" and m.id ~= nil then
            out[#out + 1] = { name = str(m.title), path = tostring(m.id), cover = cover(b, m) }
        end
    end
    return out
end

local function library(b)
    local data, err = Bridge.graphql("{ mangas(condition: {inLibrary: true}, orderBy: TITLE) { nodes { id title thumbnailUrl } } }")
    if not data then return nil, err, true end
    local nodes = type(data.mangas) == "table" and data.mangas.nodes
    if type(nodes) ~= "table" then return nil, Bridge.CHANGED, true end
    return items(b, nodes)
end

function Swy.new(sid, name, lang)
    local S = {
        id = sid and Bridge.toId(sid) or Bridge.LIBRARY,
        name = "Suwayomi: " .. (sid and name or "Biblioteca"),
        lang = lang or "es",
        kind = "manga",
        delay = 0,
        suwayomi = true,
    }

    -- Popular list of the site, page by page; the library source shows the Suwayomi library.
    function S.popularNovels(page)
        local b, err, notice = base()
        if not b then return nil, err, notice end
        if not sid then
            if page > 1 then return {} end
            return library(b)
        end
        local data, perr = Bridge.get("/source/" .. sid .. "/popular/" .. page)
        if type(data) ~= "table" then return nil, perr, true end
        return items(b, data.mangaList)
    end

    function S.searchNovels(term, page)
        local b, err, notice = base()
        if not b then return nil, err, notice end
        if not sid then
            if page > 1 then return {} end
            local list, lerr, lnotice = library(b)
            if not list then return nil, lerr, lnotice end
            local out, want = {}, tostring(term or ""):lower()
            for _i, it in ipairs(list) do
                if it.name:lower():find(want, 1, true) then out[#out + 1] = it end
            end
            return out
        end
        local data, serr = Bridge.get("/source/" .. sid .. "/search?searchTerm="
            .. require("lnr/data/http").encode(tostring(term or "")) .. "&pageNum=" .. page)
        if type(data) ~= "table" then return nil, serr, true end
        return items(b, data.mangaList)
    end

    function S.parseNovel(path)
        local b, err, notice = base()
        if not b then return nil, err, notice end
        local mid = tostring(path):match("^(%d+)$")
        if not mid then return nil, Bridge.CHANGED, true end
        -- details: ask the site only if Suwayomi never did; offline, keep what it knows
        local m, merr = Bridge.get("/manga/" .. mid)
        if type(m) ~= "table" then return nil, merr, true end
        if m.initialized ~= true then
            local fresh = Bridge.get("/manga/" .. mid .. "?onlineFetch=true")
            if type(fresh) == "table" then m = fresh end
        end
        local list = Bridge.get("/manga/" .. mid .. "/chapters?onlineFetch=true")
        if type(list) ~= "table" then
            local lerr
            list, lerr = Bridge.get("/manga/" .. mid .. "/chapters")
            if type(list) ~= "table" then return nil, lerr, true end
        end
        local rows = {}
        for i, ch in ipairs(list) do
            if type(ch) == "table" and ch.id ~= nil then rows[#rows + 1] = { ch = ch, i = i } end
        end
        -- oldest first: Suwayomi's index grows with newer chapters
        table.sort(rows, function(x, y)
            local a, c = tonumber(x.ch.index), tonumber(y.ch.index)
            if a and c and a ~= c then return a < c end
            return x.i > y.i
        end)
        local chapters = {}
        for _i, row in ipairs(rows) do
            local ch = row.ch
            local n = tonumber(ch.chapterNumber)
            local group = str(ch.scanlator)
            chapters[#chapters + 1] = {
                name = str(ch.name),
                path = mid .. "/" .. tostring(ch.id),
                group = group ~= "" and group or nil,
                number = n and n >= 0 and n or nil,
                date = tonumber(ch.uploadDate) and ch.uploadDate > 0 and ch.uploadDate or nil,
            }
        end
        local genres = type(m.genre) == "table" and m.genre or {}
        return { id = mid, path = mid, name = str(m.title), author = str(m.author),
            status = STATUS[str(m.status)] or "", summary = str(m.description), cover = cover(b, m),
            genres = genres, chapters = chapters }
    end

    -- Page list by chapter id (stable even if the site adds chapters in between). When Suwayomi
    -- already knows the page count, the URLs are built from it: asking for the page list again
    -- makes Suwayomi drop its cached pages (~1 s more per page).
    function S.parseChapter(path)
        local b, err, notice = base()
        if not b then return nil, err, notice end
        local mid, cid = tostring(path):match("^(%d+)/(%d+)$")
        if not cid then return nil, Bridge.CHANGED, true end
        local out = {}
        local known = Bridge.graphql("{ chapter(id: " .. cid .. ") { sourceOrder pageCount } }")
        local ch = type(known) == "table" and type(known.chapter) == "table" and known.chapter
        local count, order = ch and tonumber(ch.pageCount), ch and tonumber(ch.sourceOrder)
        if count and count > 0 and order then
            for i = 1, count do
                out[i] = string.format("%s/api/v1/manga/%s/chapter/%d/page/%d", b, mid, order, i - 1)
            end
            return out
        end
        local data, perr = Bridge.graphql("mutation { fetchChapterPages(input: {chapterId: " .. cid .. "}) { pages } }")
        if not data then return nil, perr, true end
        local pages = type(data.fetchChapterPages) == "table" and data.fetchChapterPages.pages
        if type(pages) ~= "table" or #pages == 0 then
            return nil, "Este capítulo no tiene páginas en Suwayomi.", true
        end
        for i, p in ipairs(pages) do
            p = str(p)
            out[i] = p:match("^https?://") and p or (b .. p)
        end
        return out
    end

    return S
end

return Swy
