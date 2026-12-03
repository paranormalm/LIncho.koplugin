-- Translation groups (scanlators) per manga: some sources list one chapter per group
-- upload, so a chapter number can repeat. `meta.groups` = { mode = "best"|"only", prefer?, only? }:
--   best: one chapter per number, the `prefer` group first, else the group with most chapters;
--   only: chapters of the groups in `only` ({ [name] = true }).
-- No mode (or fewer than 2 groups) = every chapter, as before.
-- A chapter read, opened, downloaded (ch.file) or in the open book is never hidden.
-- Hidden chapters stay in meta.chapters: positions there do not change, nothing is deleted.
local _ = require("gettext")

local Groups = {}

local function str(v) return type(v) == "string" and v or (type(v) == "number" and tostring(v) or "") end

-- Group fields from the source; manga saved before 0.55.0 have none: guess from the name
-- ("Capítulo 4 (Grupo)" / "Cap. 4 [Grupo]") until the next "Actualizar".
local function fields(meta)
    for _i, ch in ipairs(meta.chapters or {}) do
        if ch.group ~= nil then return true end
    end
    return false
end

function Groups.of(ch, from_fields)
    if from_fields then return str(ch.group) end
    local name = str(ch.name)
    return name:match("%(([^()]+)%)%s*$") or name:match("%[([^%[%]]+)%]%s*$") or ""
end

function Groups.number(ch)
    local n = tonumber(ch.number)
    if n then return n end
    return tonumber(str(ch.name):match("^[Cc]ap[^%d]-([%d]+%.?%d*)"))
end

-- { {name, n}, ... }, most chapters first. Empty for novels.
function Groups.names(meta)
    if meta.kind ~= "manga" then return {} end
    local f, count, out = fields(meta), {}, {}
    for _i, ch in ipairs(meta.chapters or {}) do
        local g = Groups.of(ch, f)
        if g ~= "" then
            if not count[g] then out[#out + 1] = g end
            count[g] = (count[g] or 0) + 1
        end
    end
    for i, g in ipairs(out) do out[i] = { name = g, n = count[g] } end
    table.sort(out, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.name < b.name
    end)
    return out
end

-- The saved choice when it applies (2+ groups), else nil.
function Groups.choice(meta, names)
    local c = type(meta.groups) == "table" and meta.groups or nil
    if not c or (c.mode ~= "best" and c.mode ~= "only") then return nil end
    names = names or Groups.names(meta)
    if #names < 2 then return nil end
    if c.mode == "only" then
        local any = false
        for _i, g in ipairs(names) do any = any or (type(c.only) == "table" and c.only[g.name] == true) end
        if not any then return nil end
    end
    return c
end

local function keeps(ch, book)
    return ch.read or ch.opened or ch.file or book[str(ch.id) ~= "" and ("id:" .. ch.id) or str(ch.path)]
end

-- Positions in meta.chapters to show, in order.
function Groups.visible(meta)
    local chapters, out = meta.chapters or {}, {}
    local names = Groups.names(meta)
    local c = Groups.choice(meta, names)
    if not c then
        for i = 1, #chapters do out[i] = i end
        return out
    end
    local f, book = fields(meta), {}
    for _i, key in ipairs(type(meta.in_book) == "table" and meta.in_book or {}) do book[key] = true end
    local show = {}
    if c.mode == "only" then
        for i, ch in ipairs(chapters) do
            local g = Groups.of(ch, f)
            show[i] = keeps(ch, book) or g == "" or c.only[g] == true
        end
    else
        local rank = {}
        for r, g in ipairs(names) do rank[g.name] = r end
        if c.prefer and rank[c.prefer] then rank[c.prefer] = 0 end
        local by_num, kept = {}, {}
        for i, ch in ipairs(chapters) do
            local n = Groups.number(ch)
            if not n then
                show[i] = true
            elseif keeps(ch, book) then
                show[i], kept[n] = true, true
            else
                local r = rank[Groups.of(ch, f)] or math.huge
                local best = by_num[n]
                if not best or r < best.r then by_num[n] = { i = i, r = r } end
            end
        end
        for n, best in pairs(by_num) do
            if not kept[n] then show[best.i] = true end
        end
    end
    for i = 1, #chapters do
        if show[i] then out[#out + 1] = i end
    end
    return out
end

function Groups.count(meta)
    if not meta.chapters and meta.counts then return meta.counts.total end -- light entry (Library.shelf)
    if not Groups.choice(meta) then return #(meta.chapters or {}) end
    return #Groups.visible(meta)
end

-- { [position in meta.chapters] = shown position } for the visible ones.
function Groups.positions(visible)
    local map = {}
    for pos, i in ipairs(visible) do map[i] = pos end
    return map
end

-- How many of these keys (just added to meta.chapters) are shown.
function Groups.shownKeys(meta, keys, chapterKey)
    local want, n = {}, 0
    for _i, k in ipairs(keys or {}) do want[k] = true end
    for _i, i in ipairs(Groups.visible(meta)) do
        if want[chapterKey(meta.chapters[i])] then n = n + 1 end
    end
    return n
end

-- New-chapter check: of `fresh` chapters (from the source), how many unknown ones would show.
function Groups.newCount(meta, fresh, known, chapterKey)
    local c = Groups.choice(meta)
    local new = {}
    for _i, ch in ipairs(fresh or {}) do
        if not known[chapterKey(ch)] then new[#new + 1] = ch end
    end
    if not c or #new == 0 then return #new end
    -- same rule as Groups.visible on a copy: known chapters plus the new ones
    local copy = { kind = meta.kind, groups = meta.groups, in_book = meta.in_book, chapters = {} }
    for _i, ch in ipairs(meta.chapters or {}) do copy.chapters[#copy.chapters + 1] = ch end
    local first = #copy.chapters + 1
    for _i, ch in ipairs(new) do
        copy.chapters[#copy.chapters + 1] = { name = ch.name, path = ch.path, id = ch.id, group = ch.group, number = ch.number }
    end
    local n = 0
    for _i, i in ipairs(Groups.visible(copy)) do
        if i >= first then n = n + 1 end
    end
    return n
end

-- One line for the chapter screen, or nil when the manga has fewer than 2 groups.
function Groups.label(meta, hidden)
    local names = Groups.names(meta)
    if #names < 2 then return nil end
    local c = Groups.choice(meta, names)
    local line
    if not c then
        line = _("Grupos: todos")
    elseif c.mode == "best" then
        local prefer = c.prefer
        local known = false
        for _i, g in ipairs(names) do known = known or g.name == prefer end
        line = _("Grupos: uno por número") .. " · " .. (known and prefer or names[1].name) .. " " .. _("primero")
    else
        local n = 0
        for _i, g in ipairs(names) do
            if c.only[g.name] then n = n + 1 end
        end
        line = string.format(_("Grupos: solo %d de %d"), n, #names)
    end
    if hidden and hidden > 0 then line = line .. " · " .. string.format(_("%d ocultos"), hidden) end
    return line .. " ›"
end

return Groups
