-- AO3, Archive of Our Own (archiveofourown.org, fan fiction). Contract: lnr/data/source.lua.
-- Written from the site's own pages. Two sources share this code: "ao3" (works in Spanish) and
-- "ao3_en" (English). Never change an id. Network, login and pacing: lnr/data/ao3.
-- A work is read whole from one page (?view_full_work=true, cached), so its chapter list and every
-- chapter cost one request. Chapter path = "/works/<id>#<position>": a one-shot has no chapter ids,
-- and keeps its key when the author adds chapter 2.
local Ao3 = require("lnr/data/ao3")
local Http = require("lnr/data/http")
local Text = require("lnr/data/text")

local str = Text.str

local SITES = {
    { id = "ao3", name = "AO3", lang = "es" },
    { id = "ao3_en", name = "AO3 EN", lang = "en" },
}

local function clean(s)
    return (Text.plain(str(s)):gsub("%s+", " "):match("^%s*(.-)%s*$"))
end

local function tags(html, class)
    local block = html:match('<dd class="' .. class .. ' tags">(.-)</dd>') or ""
    local out = {}
    for t in block:gmatch('<a class="tag"[^>]*>(.-)</a>') do out[#out + 1] = clean(t) end
    return out
end

local function workId(path)
    return str(path):match("/works/(%d+)")
end

-- Text between `from` and the first `to` after it (plain find).
local function between(s, from, to, init)
    local a, b = s:find(from, init or 1, true)
    if not a then return nil end
    local c = s:find(to, b + 1, true)
    return s:sub(b + 1, c and c - 1 or #s), c
end

local function chapterBlocks(html)
    local out, pos = {}, 1
    while true do
        local a, b, n = html:find('<div class="chapter" id="chapter%-(%d+)">', pos)
        if not a then break end
        local next_a = html:find('<div class="chapter" id="chapter%-%d+">', b + 1)
        out[#out + 1] = { n = tonumber(n), html = html:sub(b + 1, (next_a or #html + 1) - 1) }
        pos = b + 1
    end
    return out
end

local function chapterText(block)
    local body = between(block, '<div class="userstuff module" role="article">', "<!--/main-->")
        or between(block, '<div class="userstuff">', "<!--/chapter-->")
    if not body then return nil end
    body = body:gsub('<h3 class="landmark heading"[^>]*>.-</h3>', "")
    body = body:gsub("%s*</div>%s*$", "")
    return body
end

local function make(cfg)
    local Source = { id = cfg.id, name = cfg.name, lang = cfg.lang, delay = 0, account = Ao3.KEY }

    local function list(path)
        local html, err, notice = Ao3.get(path)
        if not html then return nil, err, notice end
        local out = {}
        for id, item in html:gmatch('<li id="work_(%d+)"(.-)</dl>') do
            local title = item:match('<h4 class="heading">%s*<a href="[^"]*/works/%d+">(.-)</a>')
            if title then out[#out + 1] = { name = clean(title), path = "/works/" .. id, cover = "" } end
        end
        return out
    end

    local function search(query, page, sort)
        return "/works/search?page=" .. page .. "&work_search%5Bquery%5D=" .. Http.encode(query)
            .. "&work_search%5Blanguage_id%5D=" .. cfg.lang
            .. (sort and "&work_search%5Bsort_column%5D=" .. sort or "")
    end

    function Source.popularNovels(page)
        return list(search("", page, "kudos_count"))
    end

    function Source.searchNovels(term, page)
        return list(search(str(term):match("^%s*(.-)%s*$"), page))
    end

    function Source.parseNovel(path)
        local id = workId(path)
        if not id then return nil, "Dirección no válida" end
        local html, err, notice = Ao3.work(id)
        if not html then return nil, err, notice end
        local name = clean(html:match('<h2 class="title heading">(.-)</h2>'))
        if name == "" then return nil, "No se encontró la obra" end
        local authors = {}
        local byline = html:match('<h3 class="byline heading">(.-)</h3>') or ""
        for a in byline:gmatch('rel="author"[^>]*>(.-)</a>') do authors[#authors + 1] = clean(a) end
        local done, total = (html:match('<dd class="chapters">([^<]*)</dd>') or ""):match("(%d+)/([%d%?]+)")
        local status = done and (done == total and "Completado" or "En curso") or ""
        local summary = html:match('<div class="summary module">.-<blockquote class="userstuff">(.-)</blockquote>')
        local genres = tags(html, "fandom")
        for _i, t in ipairs(tags(html, "freeform")) do genres[#genres + 1] = t end
        local chapters = {}
        for _i, ch in ipairs(chapterBlocks(html)) do
            local title = ch.html:match('<h3 class="title">(.-)</h3>')
            chapters[#chapters + 1] = { name = clean(title), path = "/works/" .. id .. "#" .. ch.n }
        end
        if #chapters == 0 and html:find('id="chapters"', 1, true) then -- one-shot
            chapters[1] = { name = name, path = "/works/" .. id .. "#1" }
        end
        return {
            id = "/works/" .. id, path = "/works/" .. id, name = name,
            author = table.concat(authors, ", "), status = status,
            summary = summary and table.concat(Text.paragraphs(summary), "\n") or "",
            cover = "", genres = genres, chapters = chapters,
        }
    end

    function Source.parseChapter(path)
        local id, n = str(path):match("/works/(%d+)#(%d+)$")
        if not id then return nil, "Dirección no válida" end
        local html, err, notice = Ao3.work(id)
        if not html then return nil, err, notice end
        n = tonumber(n)
        local blocks = chapterBlocks(html)
        local text
        if #blocks == 0 and n == 1 then
            text = chapterText(html:match('id="chapters"(.*)$') or "")
        else
            for _i, ch in ipairs(blocks) do
                if ch.n == n then text = chapterText(ch.html) end
            end
        end
        if not text then return nil, "Este capítulo ya no está en AO3.", true end
        return text
    end

    return Source
end

local out = {}
for i, cfg in ipairs(SITES) do out[i] = make(cfg) end
return out
