-- Space used by the library, free space, and leftovers (Ajustes > Almacenamiento).
-- Read-only except Storage.remove. Folder sizes cost one walk each: the screen measures once and keeps it.
local ffiutil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local Library = require("lnr/data/library")

local Storage = {}

Storage.GUESS = 15 * 1024 * 1024 -- one manga chapter, when that manga has none downloaded yet

-- Every file under path (recursive): fn(file path, size).
local function walk(path, fn)
    local ok, err = pcall(function()
        for name in lfs.dir(path) do
            if name ~= "." and name ~= ".." then
                local full = path .. "/" .. name
                local attr = lfs.attributes(full)
                if type(attr) == "table" then
                    if attr.mode == "directory" then walk(full, fn)
                    elseif attr.mode == "file" then fn(full, attr.size or 0) end
                end
            end
        end
    end)
    if not ok then logger.warn("LNReader: no se pudo medir", path, err) end
end

local function isDir(path) return path and lfs.attributes(path, "mode") == "directory" end

local function fileSize(path)
    local attr = path and lfs.attributes(path)
    return type(attr) == "table" and attr.mode == "file" and (attr.size or 0) or nil
end

function Storage.dirSize(path)
    local total = 0
    if isDir(path) then walk(path, function(_p, size) total = total + size end) end
    return total
end

-- Free bytes on the drive that holds path, or nil.
function Storage.free(path)
    if not isDir(path) then return nil end
    local ok, _total, free = pcall(ffiutil.df, path)
    return ok and tonumber(free) or nil
end

-- "820 MB", "1,8 GB", "35 KB".
function Storage.format(bytes)
    bytes = tonumber(bytes) or 0
    local mb = bytes / (1024 * 1024)
    if mb >= 1024 then return (string.format("%.1f GB", mb / 1024):gsub("%.", ",")) end
    if mb >= 1 then return string.format("%d MB", math.floor(mb + 0.5)) end
    return string.format("%d KB", math.ceil(bytes / 1024))
end

-- One novel: { entry, size, downloaded, read } (read = downloaded chapters marked read).
function Storage.measure(entry)
    local has = Library.downloaded(entry)
    local downloaded, read = 0, 0
    for _i, ch in ipairs(entry.meta.chapters) do
        if has(ch) then
            downloaded = downloaded + 1
            if ch.read then read = read + 1 end
        end
    end
    return { entry = entry, size = Storage.dirSize(entry.dir), downloaded = downloaded, read = read }
end

-- Whole library, biggest first: { total, free, items }. Items { entry, size }: entry is light
-- (Library.shelf), so chapter counts are not in it (Storage.measure on the full novel when tapped).
function Storage.scan(root)
    local items, total = {}, 0
    for _i, entry in ipairs(Library.shelf(root)) do
        if not entry.broken then
            local item = { entry = entry, size = Storage.dirSize(entry.dir) }
            total = total + item.size
            items[#items + 1] = item
        end
    end
    table.sort(items, function(a, b)
        if a.size ~= b.size then return a.size > b.size end
        return a.entry.meta.title:lower() < b.entry.meta.title:lower()
    end)
    return { total = total, free = Storage.free(root), items = items }
end

-- Downloaded chapters to delete: "read" ones, or all but the last `keep` (in list order).
function Storage.pick(entry, how, keep)
    local has, out = Library.downloaded(entry), {}
    for _i, ch in ipairs(entry.meta.chapters) do
        if has(ch) and (how ~= "read" or ch.read) then out[#out + 1] = ch end
    end
    if how == "keep" then
        local n = math.max(0, #out - (tonumber(keep) or 0))
        local older = {}
        for i = 1, n do older[i] = out[i] end
        return older
    end
    return out
end

-- File stem as KOReader names its .sdr: path without the last suffix.
local function stem(name) return name:match("(.*)%.") or name end

-- Orphan .sdr folders in `where` for books of `dir` (a .sdr whose book is gone).
local function orphans(where, dir, stems, skip, out, label)
    if not isDir(where) then return end
    pcall(function()
        for name in lfs.dir(where) do
            local full = where .. "/" .. name
            if name:match("%.sdr$") and isDir(full) then
                local s = name:sub(1, -5)
                if not stems[s] and not skip[dir .. "/" .. s] then
                    out[#out + 1] = { path = full, dir = true, size = Storage.dirSize(full), label = label .. " · " .. name }
                end
            end
        end
    end)
end

-- Leftovers, never touching the open book (open: its file path or nil):
--   *.tmp in novel folders and their chapters/ (a crash during a download or save),
--   .sdr folders whose book is gone (next to the book, or in KOReader's docsettings folder).
-- Each item: { path, size, label, dir? }.
function Storage.leftovers(root, open)
    local out, skip = {}, {}
    if open then skip[Library.canonical(stem(open))] = true end
    local docsettings
    pcall(function() docsettings = require("docsettings").getSidecarStorage("dir") end)
    for _i, entry in ipairs(Library.shelf(root)) do
        local dir, title = ffiutil.realpath(entry.dir) or entry.dir, entry.meta.title
        local stems = {}
        pcall(function()
            for name in lfs.dir(dir) do
                local full = dir .. "/" .. name
                local mode = lfs.attributes(full, "mode")
                if mode == "file" then
                    stems[stem(name)] = true
                    if name:match("%.tmp$") then
                        out[#out + 1] = { path = full, size = fileSize(full) or 0, label = title .. " · " .. name }
                    end
                end
            end
        end)
        local chapters = dir .. "/chapters"
        if isDir(chapters) then
            pcall(function()
                for name in lfs.dir(chapters) do
                    local full = chapters .. "/" .. name
                    if name:match("%.tmp$") and lfs.attributes(full, "mode") == "file" then
                        out[#out + 1] = { path = full, size = fileSize(full) or 0, label = title .. " · chapters/" .. name }
                    elseif name:match("^%x+%.img$") and isDir(full) and not lfs.attributes((full:gsub("%.img$", ".txt")), "mode") then
                        -- pictures of a chapter whose text is gone
                        out[#out + 1] = { path = full, dir = true, size = Storage.dirSize(full), label = title .. " · chapters/" .. name }
                    end
                end
            end)
        end
        orphans(dir, dir, stems, skip, out, title)
        if docsettings then orphans(docsettings .. dir, dir, stems, skip, out, title) end
    end
    return out
end

-- Removes leftover files and .sdr folders. Returns removed count, first error.
function Storage.remove(items)
    local done, problem = 0, nil
    for _i, item in ipairs(items) do
        local ok, err
        if item.dir then ok, err = ffiutil.purgeDir(item.path) else ok, err = os.remove(item.path) end
        if ok then done = done + 1 else problem = problem or err end
    end
    return done, problem
end

-- Bytes in all manga folders of the library, and their light entries.
function Storage.mangaTotal(root)
    local manga, total = {}, 0
    for _i, entry in ipairs(Library.shelf(root)) do
        if not entry.broken and Library.isManga(entry.meta) then
            manga[#manga + 1] = entry
            total = total + Storage.dirSize(entry.dir)
        end
    end
    return total, manga
end

-- Manga storage limit: which READ chapters to delete so the manga folders fit in `cap` bytes.
-- Oldest download first (.cbz file date), across all manga. keep(path) = true for files that must
-- stay (the open chapter). Unread chapters are never picked. Full entries are loaded only when over.
-- current: the entry in memory for the manga just downloaded (used instead of a fresh copy).
-- Returns { total, freed, over, groups = { { entry, chapters } } } (over: still above after the plan).
function Storage.capPlan(root, cap, keep, current)
    local total, manga = Storage.mangaTotal(root)
    local plan = { total = total, freed = 0, over = total > cap, groups = {} }
    if not plan.over then return plan end
    local found = {}
    for _i, light in ipairs(manga) do
        local same = current and (ffiutil.realpath(current.dir) or current.dir) == (ffiutil.realpath(light.dir) or light.dir)
        local entry = same and current or Library.load(light.dir)
        if entry then
            for pos, ch in ipairs(entry.meta.chapters) do
                local file = ch.read and Library.chapterFile(entry, ch)
                local attr = file and lfs.attributes(file)
                if type(attr) == "table" and attr.mode == "file" and not (keep and keep(file)) then
                    found[#found + 1] = { entry = entry, ch = ch, pos = pos, size = attr.size or 0,
                        time = attr.modification or 0 }
                end
            end
        end
    end
    table.sort(found, function(a, b)
        if a.time ~= b.time then return a.time < b.time end
        if a.entry.dir ~= b.entry.dir then return a.entry.dir < b.entry.dir end
        return a.pos < b.pos
    end)
    local by = {}
    for _i, item in ipairs(found) do
        if total - plan.freed <= cap then break end
        local group = by[item.entry]
        if not group then
            group = { entry = item.entry, chapters = {} }
            by[item.entry] = group
            plan.groups[#plan.groups + 1] = group
        end
        group.chapters[#group.chapters + 1] = item.ch
        plan.freed = plan.freed + item.size
    end
    plan.over = total - plan.freed > cap
    return plan
end

-- Bytes a manga download of these chapters may take: average of its .cbz files (or GUESS) per
-- chapter not downloaded yet. Novels: 0 (text is small).
function Storage.need(entry, meta, indices)
    if not Library.isManga(meta) then return 0 end
    local sum, count = 0, 0
    local has = entry and Library.downloaded(entry) -- one folder read for both loops below
    if entry then
        for _i, ch in ipairs(meta.chapters) do
            if has(ch) then
                local size = fileSize(Library.chapterFile(entry, ch))
                if size then sum, count = sum + size, count + 1 end
                if count >= 30 then break end
            end
        end
    end
    local each = count > 0 and sum / count or Storage.GUESS
    local missing = 0
    for _i, i in ipairs(indices) do
        local ch = meta.chapters[i]
        if ch and not (has and has(ch)) then missing = missing + 1 end
    end
    return missing * each
end

return Storage
