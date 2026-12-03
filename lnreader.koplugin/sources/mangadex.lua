-- MangaDex (mangadex.org, manga). Contract: lnr/data/source.lua (kind = "manga").
-- Written from the public API docs (api.mangadex.org/docs). Two sources share this code:
-- "mangadex" (Spanish: es + es-la) and "mangadex_en" (English). Never change an id.
-- API limit ~5 requests/s; pages come from MangaDex@Home servers (at-home/server/<chapter>),
-- "data-saver" files (smaller JPG/PNG). All content ratings are listed (user's choice, 0.76.0).
-- Chapters hosted on other sites (externalUrl) or blocked (licensing) are left out.
local Http = require("lnr/data/http")
local Text = require("lnr/data/text")

local str = Text.str

local API = "https://api.mangadex.org"
local COVERS = "https://uploads.mangadex.org/covers/"
local MAX_JSON = 8 * 1024 * 1024
local PER_PAGE = 30
local FEED_LIMIT = 500
local QUICK_LIMIT = 40 -- feed rows for the quick check (several groups per number)
local RATINGS = { "safe", "suggestive", "erotica", "pornographic" }

local SITES = {
    { id = "mangadex", name = "MangaDex", lang = "es", langs = { "es-la", "es" }, chapter = "Capítulo",
      volume = "Volumen", oneshot = "Oneshot",
      none = "Este manga no tiene capítulos en español en MangaDex (suele ser por licencia).",
      status = { ongoing = "En curso", completed = "Completado", hiatus = "En pausa", cancelled = "Cancelado" } },
    { id = "mangadex_en", name = "MangaDex EN", lang = "en", langs = { "en" }, chapter = "Chapter",
      volume = "Volume", oneshot = "Oneshot",
      none = "Este manga no tiene capítulos en inglés en MangaDex (suele ser por licencia).",
      status = { ongoing = "Ongoing", completed = "Completed", hiatus = "Hiatus", cancelled = "Cancelled" } },
}

local function list(v) return type(v) == "table" and v or {} end
local function text(v) return type(v) == "string" and (v:gsub("%s+", " "):match("^ ?(.-) ?$")) or "" end

-- "key[]=a&key[]=b" with the brackets encoded.
local function many(key, values)
    local out = {}
    for i, v in ipairs(values) do out[i] = key .. "%5B%5D=" .. Http.encode(v) end
    return table.concat(out, "&")
end

-- At most ~4 API calls per second inside one subprocess (each starts with a clean clock).
local last = 0
local function api(path)
    local socket = require("socket")
    local now = socket.gettime and socket.gettime() or os.time()
    if now - last < 0.25 then socket.sleep(0.25 - (now - last)) end
    last = socket.gettime and socket.gettime() or os.time()
    local body, err = Http.getBinary(API .. path, MAX_JSON, { Accept = "application/json" }, 60)
    if not body then return nil, err end
    local ok, data = pcall(require("json").decode, body)
    if not ok or type(data) ~= "table" or data.result ~= "ok" then
        return nil, "Respuesta no válida (no es JSON)"
    end
    return data
end

local function relation(item, kind)
    for _, r in ipairs(list(item.relationships)) do
        if type(r) == "table" and r.type == kind then return r end
    end
end

local function names(item, kind, out, seen)
    for _, r in ipairs(list(item.relationships)) do
        local name = type(r) == "table" and r.type == kind and type(r.attributes) == "table" and text(r.attributes.name)
        if name and name ~= "" and not seen[name] then seen[name] = true; out[#out + 1] = name end
    end
end

-- Text in the first of these languages found in a {lang = text} map (or in a list of such maps).
local function pick(maps, langs)
    for _, lang in ipairs(langs) do
        for _, m in ipairs(maps) do
            if type(m) == "table" and text(m[lang]) ~= "" then return text(m[lang]) end
        end
    end
end

local function title(attr, langs)
    local own = { list(attr.title) }
    local alt = list(attr.altTitles)
    local found = pick(alt, langs) or pick(own, langs)
    if found then return found end
    if langs[1] ~= "en" then found = pick(own, { "en" }) or pick(alt, { "en" }) end
    if found then return found end
    for _, v in pairs(list(attr.title)) do if text(v) ~= "" then return text(v) end end
    return ""
end

local function cover(item, size)
    local r = relation(item, "cover_art")
    local file = r and type(r.attributes) == "table" and text(r.attributes.fileName) or ""
    if file == "" then return nil end
    return COVERS .. item.id .. "/" .. file .. "." .. size .. ".jpg"
end

-- Description without Markdown links and the links footer ("---").
local function summary(attr, langs)
    local d, raw = list(attr.description), nil
    for _, lang in ipairs(langs) do raw = raw or (type(d[lang]) == "string" and d[lang] ~= "" and d[lang]) end
    raw = raw or (type(d.en) == "string" and d.en) or ""
    raw = raw:gsub("\r", ""):gsub("\n%-%-%-.*$", ""):gsub("%[([^%]]-)%]%b()", "%1"):gsub("%*%*", ""):gsub("\n\n\n+", "\n\n")
    return (raw:match("^%s*(.-)%s*$"))
end

local function make(cfg)
    local MangaDex = { id = cfg.id, name = cfg.name, lang = cfg.lang, kind = "manga", delay = 0.5 }
    local filter = many("availableTranslatedLanguage", cfg.langs) .. "&" .. many("contentRating", RATINGS)
        .. "&hasAvailableChapters=true&" .. many("includes", { "cover_art" }) .. "&limit=" .. PER_PAGE

    local function items(data)
        local out = {}
        for _, m in ipairs(list(data.data)) do
            local name = type(m) == "table" and type(m.id) == "string" and title(list(m.attributes), cfg.langs) or ""
            if name ~= "" then out[#out + 1] = { name = name, path = "/manga/" .. m.id, cover = cover(m, 256) } end
        end
        return out
    end

    local function listing(query, page)
        local offset = (page - 1) * PER_PAGE
        if offset + PER_PAGE > 10000 then return {} end -- API limit
        local data, err = api("/manga?" .. query .. "&offset=" .. offset .. "&" .. filter)
        if not data then return nil, err end
        if offset >= (tonumber(data.total) or 0) then return {} end
        return items(data)
    end

    function MangaDex.popularNovels(page)
        return listing("order%5BfollowedCount%5D=desc", page)
    end

    function MangaDex.searchNovels(term, page)
        term = str(term):match("^%s*(.-)%s*$")
        if term == "" then return {} end
        return listing("title=" .. Http.encode(term) .. "&order%5Brelevance%5D=desc", page)
    end

    local function number(v) return tonumber(text(v)) end
    local function numText(n) return (string.format("%.2f", n):gsub("0+$", ""):gsub("%.$", "")) end

    local feed = "/feed?" .. many("translatedLanguage", cfg.langs) .. "&" .. many("contentRating", RATINGS)
        .. "&" .. many("includes", { "scanlation_group" }) .. "&includeExternalUrl=0"

    -- Readable rows of one feed answer, added to `all`. Returns how many rows the answer had.
    local function rows(data, all)
        local got = list(data.data)
        for _, ch in ipairs(got) do
            local a = type(ch) == "table" and list(ch.attributes) or {}
            if type(ch.id) == "string" and (tonumber(a.pages) or 0) > 0 and a.isUnavailable ~= true
                and type(a.externalUrl) ~= "string" then
                local groups, seen = {}, {}
                names(ch, "scanlation_group", groups, seen)
                all[#all + 1] = { id = ch.id, n = number(a.chapter), vol = text(a.volume),
                    title = text(a.title), group = table.concat(groups, ", "), at = text(a.publishAt) }
            end
        end
        return #got
    end

    -- Rows sorted oldest-first, as chapter items (several groups = several rows).
    local function finish(all)
        table.sort(all, function(a, b)
            local x, y = a.n or -1, b.n or -1
            if x ~= y then return x < y end
            if a.at ~= b.at then return a.at < b.at end
            return a.id < b.id
        end)
        -- One volume per number (groups disagree), so volume headers don't break into pieces.
        local vol = {}
        for _, ch in ipairs(all) do
            local key = ch.n or ch.id
            if ch.vol ~= "" and not vol[key] then vol[key] = ch.vol end
        end
        local out = {}
        for i, ch in ipairs(all) do
            local name = ch.n and (cfg.chapter .. " " .. numText(ch.n)) or cfg.oneshot
            if ch.title ~= "" then name = name .. " - " .. ch.title end
            local v = vol[ch.n or ch.id]
            out[i] = { name = name, path = "/chapter/" .. ch.id, number = ch.n, date = ch.at,
                group = ch.group ~= "" and ch.group or nil, volume = v and (cfg.volume .. " " .. v) or nil }
        end
        return out
    end

    -- Every readable chapter in our languages, by number.
    local function chapters(id)
        local all, offset, total = {}, 0, 1
        local query = "/manga/" .. id .. feed .. "&limit=" .. FEED_LIMIT .. "&order%5Bchapter%5D=asc&offset="
        while offset < total and offset < 10000 do
            local data, err = api(query .. offset)
            if not data then return nil, err end
            total = tonumber(data.total) or 0
            local got = rows(data, all)
            if got == 0 then break end
            offset = offset + got
        end
        return finish(all)
    end

    -- Quick check: 1 feed request, highest chapter numbers first (no manga info request, no
    -- 500-row pages). When the answer is full, rows of its lowest number are dropped: other
    -- groups' rows of that number may be cut off, and a known one there could hide a gap.
    function MangaDex.latestChapters(path)
        local id = str(path):match("^/manga/([%x%-]+)$")
        if not id then return nil, "Dirección de manga no válida" end
        local data, err = api("/manga/" .. id .. feed .. "&limit=" .. QUICK_LIMIT .. "&order%5Bchapter%5D=desc&offset=0")
        if not data then return nil, err end
        local all = {}
        if rows(data, all) >= QUICK_LIMIT then
            local low, keep = nil, {}
            for _, ch in ipairs(all) do if ch.n and (not low or ch.n < low) then low = ch.n end end
            for _, ch in ipairs(all) do if ch.n ~= low then keep[#keep + 1] = ch end end
            all = keep
        end
        return finish(all)
    end

    function MangaDex.parseNovel(path)
        local id = str(path):match("^/manga/([%x%-]+)$")
        if not id then return nil, "Dirección de manga no válida" end
        local data, err = api("/manga/" .. id .. "?" .. many("includes", { "cover_art", "author", "artist" }))
        if not data then return nil, err end
        local m = list(data.data)
        local attr = list(m.attributes)
        local name = title(attr, cfg.langs)
        if name == "" then return nil, "No se encontró el título del manga" end
        local people, seen = {}, {}
        names(m, "author", people, seen)
        names(m, "artist", people, seen)
        local genres = {}
        for _, t in ipairs(list(attr.tags)) do
            local tn = type(t) == "table" and list(list(t.attributes).name)
            local g = tn and (pick({ tn }, cfg.langs) or text(tn.en)) or ""
            if g ~= "" then genres[#genres + 1] = g end
        end
        local chs, cerr = chapters(id)
        if not chs then return nil, cerr end
        if #chs == 0 then return nil, cfg.none, true end
        return {
            id = id,
            path = "/manga/" .. id,
            name = name,
            author = table.concat(people, ", "),
            status = cfg.status[attr.status],
            summary = summary(attr, cfg.langs),
            cover = cover(m, 512),
            genres = genres,
            chapters = chs,
        }
    end

    -- Page URLs from a MangaDex@Home server (valid ~15 min: asked again for every download).
    function MangaDex.parseChapter(path)
        local id = str(path):match("^/chapter/([%x%-]+)$")
        if not id then return nil, "Dirección de capítulo no válida" end
        local data, err = api("/at-home/server/" .. id)
        if not data then
            if str(err):match("404") then return nil, "Este capítulo ya no está en MangaDex.", true end
            return nil, err
        end
        local ch = list(data.chapter)
        local base, hash = text(data.baseUrl), text(ch.hash)
        local files, folder = list(ch.dataSaver), "/data-saver/"
        if #files == 0 then files, folder = list(ch.data), "/data/" end
        if base == "" or hash == "" or #files == 0 then
            return nil, "Este capítulo no tiene páginas en MangaDex.", true
        end
        local pages = {}
        for i, file in ipairs(files) do pages[i] = base .. folder .. hash .. "/" .. text(file) end
        return pages
    end

    function MangaDex.chapterId(path)
        return str(path):match("^/chapter/([%x%-]+)$")
    end

    return MangaDex
end

local out = {}
for i, cfg in ipairs(SITES) do out[i] = make(cfg) end
return out
