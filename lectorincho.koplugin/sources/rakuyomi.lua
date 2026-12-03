-- One Rakuyomi source seen as a LectorIncho manga source (through lnr/data/rakuyomi).
-- Manga path: "<manga id, %-encoded>#<title>" (the title travels with it: Rakuyomi has no
-- details page). Chapter path: "<manga id>/<chapter id>[?n=<number>]", both %-encoded.
-- Rakuyomi has no "popular" list: Populares shows this source's manga in the Rakuyomi library.
-- Chapters come as a ready .cbz that we MOVE into our library (Rakuyomi then sees it as not downloaded).
local Bridge = require("lnr/data/rakuyomi")
local Sites = require("lnr/data/sites")

local Rakuyomi = {}

local function num(v)
    v = tonumber(v)
    if not v then return nil end
    return v == math.floor(v) and string.format("%d", v) or tostring(v)
end

local function ready()
    if not Sites.bridge() then return nil, Bridge.OFF, true end
    return true
end

function Rakuyomi.new(rid, name)
    local base = "/mangas/" .. Bridge.encode(rid) .. "/"
    local S = {
        id = Bridge.toId(rid),
        name = name .. " (Rakuyomi)",
        lang = "es",
        kind = "manga",
        delay = 0,
        rakuyomi = true,
    }

    local function items(list)
        local out = {}
        for _i, m in ipairs(list) do
            if type(m) == "table" and m.id ~= nil and type(m.source) == "table" and m.source.id == rid then
                local title = type(m.title) == "string" and m.title or ""
                out[#out + 1] = { name = title, path = Bridge.encode(m.id) .. "#" .. title, cover = "" }
            end
        end
        return out
    end

    function S.popularNovels(page)
        local ok, err, notice = ready()
        if not ok then return nil, err, notice end
        if page > 1 then return {} end
        local list, lerr = Bridge.request("/library", { timeout = 10 })
        if type(list) ~= "table" then return nil, lerr or Bridge.CHANGED, true end
        return items(list)
    end

    function S.searchNovels(term, page)
        local ok, err, notice = ready()
        if not ok then return nil, err, notice end
        if page > 1 then return {} end -- Rakuyomi answers everything at once
        local list, serr = Bridge.search(term)
        if not list then return nil, serr, true end
        return items(list)
    end

    function S.parseNovel(path)
        local ok, err, notice = ready()
        if not ok then return nil, err, notice end
        local mid, title = tostring(path):match("^([^#]*)#?(.*)$")
        if mid == "" then return nil, Bridge.CHANGED, true end
        local url = base .. mid
        -- ask the site for new chapters; offline, keep what Rakuyomi already knows
        Bridge.request(url .. "/refresh-chapters", { method = "POST", timeout = 60 })
        local list, lerr = Bridge.request(url .. "/chapters", { timeout = 20 })
        if type(list) ~= "table" then return nil, lerr or Bridge.CHANGED, true end
        local rows = {}
        for i, ch in ipairs(list) do
            if type(ch) == "table" and ch.id ~= nil then rows[#rows + 1] = { ch = ch, i = i } end
        end
        -- Rakuyomi lists newest first: oldest first here, by number when both have one
        table.sort(rows, function(a, b)
            local x, y = tonumber(a.ch.chapter_num), tonumber(b.ch.chapter_num)
            if x and y and x ~= y then return x < y end
            return a.i > b.i
        end)
        local chapters = {}
        for _i, row in ipairs(rows) do
            local ch = row.ch
            local n = num(ch.chapter_num)
            local name = n and ("Cap. " .. n) or ""
            local t = type(ch.title) == "string" and ch.title or ""
            if t ~= "" and t ~= "Unknown title" and t ~= n then name = name ~= "" and (name .. " - " .. t) or t end
            if type(ch.scanlator) == "string" and ch.scanlator ~= "" then name = name .. " [" .. ch.scanlator .. "]" end
            chapters[#chapters + 1] = {
                name = name,
                path = mid .. "/" .. Bridge.encode(ch.id) .. (n and ("?n=" .. n) or ""),
                volume = num(ch.volume_num) and ("Vol. " .. num(ch.volume_num)) or nil,
                group = type(ch.scanlator) == "string" and ch.scanlator or nil,
                number = tonumber(n),
            }
        end
        return { id = Bridge.decode(mid), path = path, name = Bridge.decode(title), author = "", status = "",
            summary = "", cover = "", chapters = chapters }
    end

    function S.chapterId(path)
        return tostring(path):match("^[^/]*/([^?]*)")
    end

    -- Rakuyomi gives whole chapters only (see fetchChapterFile).
    function S.parseChapter()
        return nil, "Rakuyomi", true
    end

    -- Downloads the chapter with Rakuyomi, then moves its .cbz to dest.
    function S.fetchChapterFile(path, dest)
        local ok, err, notice = ready()
        if not ok then return nil, err, notice end
        local mid, rest = tostring(path):match("^([^/]*)/(.*)$")
        local cid, n = (rest or ""):match("^([^?]*)%?n=(.*)$")
        if not cid then cid, n = rest, "" end
        if not mid or mid == "" or not cid or cid == "" then return nil, Bridge.CHANGED, true end
        local file, ferr = Bridge.request(base .. mid .. "/chapters/" .. cid .. "/download",
            { method = "POST", query = n ~= "" and { chapter_num = n } or nil, timeout = 900 })
        if type(file) ~= "string" or file == "" then return nil, ferr or Bridge.CHANGED, true end
        local moved, merr = Bridge.move(file, dest)
        if not moved then return nil, merr, true end
        return true
    end

    return S
end

return Rakuyomi
