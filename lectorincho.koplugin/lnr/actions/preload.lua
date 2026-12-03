-- Manga preload (Ajustes > Manga > "Capítulos a precargar", setting `preload_manga`, 0 = off).
-- While a manga chapter is open in the reader, the next N chapters (group filter order) are kept
-- downloaded. Missing ones download one at a time in a subprocess (ffiutil.runInSubProcess, not
-- Trapper: a tap must not cancel it), with no card or message, only with Wi-Fi already on.
-- The child only writes "<chapter>.cbz.preload.tmp" and a done mark in the cache folder; the parent
-- renames the file and saves metadata after each whole chapter, then plans the next one.
-- Closing the reader stops it (a reopen of the same manga within a few seconds keeps it going).
local DataStorage = require("datastorage")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local ffiutil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")

local Groups = require("lnr/data/groups")
local Library = require("lnr/data/library")
local Settings = require("lnr/data/settings")

local Preload = {}

Preload.SUFFIX = ".preload.tmp"
local POLL = 3            -- seconds between checks on the subprocess
local TIMEOUT = 20 * 60   -- one chapter; a stuck download is stopped after this
local GRACE = 5           -- seconds after a close before the download is stopped
-- RAM that must be free to start a chapter: the child decodes and shrinks big pages (a 2000x3000
-- WebP and its screen-size copy ~40 MB). On a 512 MB Kindle running short, Linux could kill
-- KOReader itself (the biggest process), so this optional job waits for the next chapter instead.
local MIN_FREE_RAM = 64 * 1024 * 1024

local job      -- { pid, dir, key, tmp, final, name, plugin, started, awake }: the one running download
local reading  -- { dir, key, plugin }: the open manga chapter (nil when the reader is closed)
local halted   -- true after a failed chapter: nothing new until another chapter opens
local generation = 0 -- changes on every open/close, so old timers do nothing

local function stateDir()
    return DataStorage:getDataDir() .. "/cache/lectorincho/preload"
end

local function exists(path)
    return path and lfs.attributes(path, "mode") ~= nil
end

local function writeFile(path, data)
    local f = io.open(path, "wb")
    if not f then return false end
    local ok = f:write(data)
    f:close()
    return ok and true or false
end

-- A LectorIncho screen open over the reader holds its own copy of the metadata: wait for it to close.
local function busy(plugin)
    return plugin and (plugin.screen or #(plugin.menus or {}) > 0)
end

-- Positions in meta.chapters to download: among the next `count` visible chapters after position
-- `at`, the unread ones that are not downloaded yet (`has(ch)` = downloaded). Pure, for tests.
function Preload.plan(meta, at, count, has)
    local out, seen = {}, 0
    if not at or (count or 0) <= 0 then return out end
    for _n, i in ipairs(Groups.visible(meta)) do
        if i > at then
            seen = seen + 1
            local ch = meta.chapters[i]
            if ch and not ch.read and not has(ch) then out[#out + 1] = i end
            if seen >= count then break end
        end
    end
    return out
end

function Preload.running()
    return job ~= nil
end

local function clearState()
    pcall(ffiutil.purgeDir, stateDir())
end

-- Stop the download now (if any). A chapter not yet moved into place is thrown away.
function Preload.stop()
    local j = job
    if not j then return end
    job = nil
    if not ffiutil.isSubProcessDone(j.pid) then
        ffiutil.terminateSubProcess(j.pid)
        ffiutil.isSubProcessDone(j.pid, true) -- killed: this returns at once
    end
    if j.awake then require("lnr/actions/download").keepAwake(false) end
    os.remove(j.tmp)
    clearState()
    logger.info("LNReader: preload stopped")
end

-- Startup: what a download left when KOReader was closed or crashed mid-chapter.
function Preload.housekeeping()
    if job then return end
    local dir = stateDir()
    if lfs.attributes(dir, "mode") ~= "directory" then return end
    local f = io.open(dir .. "/job", "rb")
    local tmp = f and f:read("*a")
    if f then f:close() end
    if tmp and tmp:sub(-#Preload.SUFFIX) == Preload.SUFFIX then os.remove(tmp) end
    clearState()
end

-- Parent: the child finished a whole chapter. Move it into place and save it in the metadata.
local function collect(j)
    local entry = Library.load(j.dir, true)
    if not entry or not Library.isManga(entry.meta) then return false end
    local chapter
    for _i, ch in ipairs(entry.meta.chapters) do
        if Library.chapterKey(ch) == j.key then chapter = ch break end
    end
    if not chapter then return false end
    if Library.hasChapter(entry, chapter) or exists(j.final) then -- downloaded meanwhile
        os.remove(j.tmp)
        return true
    end
    local ok, err = os.rename(j.tmp, j.final)
    if not ok then logger.warn("LNReader: preload rename", err) return false end
    pcall(ffiutil.fsyncDirectory, j.final)
    chapter.file = j.name
    local saved, serr = require("lnr/actions/download").build(j.plugin, entry) -- counts and saves
    if not saved then
        logger.warn("LNReader: preload save", serr)
        chapter.file = nil
        os.remove(j.final)
        return false
    end
    logger.info("LNReader: preloaded", entry.meta.title, chapter.name)
    return true
end

-- Free RAM (KOReader's estimate, already with a margin), or nil where it cannot be read.
local function freeRam()
    local ok, free = pcall(util.calcFreeMem)
    return ok and free or nil
end

-- Room for one more chapter: free space (setting min_free), the manga limit (manga_cap) and RAM.
local function roomFor(plugin, entry, i)
    local ram = freeRam()
    if ram and ram < MIN_FREE_RAM then
        logger.info("LNReader: preload skipped, low RAM", math.floor(ram / 1048576), "MB")
        return false
    end
    local Storage = require("lnr/data/storage")
    local need = Storage.need(entry, entry.meta, { i })
    local free = Storage.free(entry.dir)
    if free and free - need < Settings.minFree(plugin) * 1024 * 1024 then return false end
    local gb = Settings.mangaCap(plugin)
    if gb > 0 and Storage.mangaTotal(Settings.libraryDir(plugin)) + need > gb * 1024 * 1024 * 1024 then
        return false
    end
    return true
end

local poll

-- Plan and start the next chapter, if any. Quiet: any reason not to (no Wi-Fi, no room) = nothing.
local function nextJob()
    if job or halted or not reading then return end
    local plugin = reading.plugin
    local count = Settings.preloadManga(plugin)
    if count <= 0 then return end
    if busy(plugin) then
        local gen = generation
        return UIManager:scheduleIn(POLL, function() if gen == generation then nextJob() end end)
    end
    if not NetworkMgr:isConnected() then return end -- Wi-Fi off: stay silent, never turn it on
    local entry = Library.load(reading.dir)
    if not entry or not Library.isManga(entry.meta) then return end
    local meta = entry.meta
    local source = require("sources/init").get(meta.source)
    if not source then return end
    local at
    for i, ch in ipairs(meta.chapters) do
        if Library.chapterKey(ch) == reading.key then at = i break end
    end
    local i = Preload.plan(meta, at, count, Library.downloaded(entry))[1]
    if not i then return end
    if not roomFor(plugin, entry, i) then return logger.info("LNReader: preload skipped, no room") end -- next open retries

    local chapter = meta.chapters[i]
    local name = Library.mangaFileName(entry, i, chapter)
    local final = entry.dir .. "/" .. name
    local tmp = final .. Preload.SUFFIX
    local dir = stateDir()
    clearState()
    util.makePath(dir)
    if not writeFile(dir .. "/job", tmp) then return end
    local mark = dir .. "/done"
    local shrink = Settings.shrinksPages(plugin)
    local pid = ffiutil.runInSubProcess(function()
        local ok, err = pcall(function()
            if source.fetchChapterFile then -- Rakuyomi: a ready .cbz, moved into tmp
                local done, fe = source.fetchChapterFile(chapter.path, tmp)
                if not done then error(fe or "fetch failed", 0) end
            else
                local socket = require("socket")
                socket.sleep(source.delay or 1)
                local pages, e = source.parseChapter(chapter.path)
                if not pages then
                    socket.sleep(3) -- one retry after a short Wi-Fi or site hiccup
                    pages, e = source.parseChapter(chapter.path)
                end
                if not pages then error(e or "no pages", 0) end
                local cnt, werr = require("lnr/data/cbz").write(tmp, pages, source.image_headers,
                    source.delay, nil, shrink)
                if not cnt then error(werr or "cbz", 0) end
            end
            writeFile(mark, "ok")
        end)
        if not ok then logger.warn("LNReader: preload chapter", err) end
    end)
    if not pid then return clearState() end
    job = { pid = pid, dir = entry.dir, key = Library.chapterKey(chapter), tmp = tmp, final = final,
        name = name, plugin = plugin, started = os.time(), mark = mark,
        awake = require("lnr/actions/download").keepAwake(true) }
    logger.info("LNReader: preload started", meta.title, chapter.name)
    local j = job
    UIManager:scheduleIn(POLL, function() poll(j) end)
end

poll = function(j)
    if job ~= j then return end -- stopped or replaced
    if ffiutil.isSubProcessDone(j.pid) then
        if busy(reading and reading.plugin or j.plugin) then -- screen open: collect after it closes
            return UIManager:scheduleIn(POLL, function() poll(j) end)
        end
        job = nil
        if j.awake then require("lnr/actions/download").keepAwake(false) end
        local ok = false
        if exists(j.mark) then
            local ran, res = pcall(collect, j)
            if not ran then logger.warn("LNReader: preload collect", res) end
            ok = ran and res
        end
        if not ok then
            os.remove(j.tmp)
            halted = true
        end
        clearState()
        return nextJob()
    end
    if os.time() - j.started > TIMEOUT then
        Preload.stop()
        halted = true
        return
    end
    UIManager:scheduleIn(POLL, function() poll(j) end)
end

-- ReaderReady (any document). Manga chapter of ours: keep the next chapters ready.
function Preload.opened(plugin, entry, chapter)
    generation = generation + 1
    halted = nil
    if not (entry and chapter and Library.isManga(entry.meta)) then
        reading = nil
        return Preload.stop()
    end
    if job and job.dir ~= entry.dir then Preload.stop() end
    reading = { dir = entry.dir, key = Library.chapterKey(chapter), plugin = plugin }
    if Settings.preloadManga(plugin) <= 0 then return Preload.stop() end
    if job then return end -- same manga: the running chapter goes on, the next plan follows it
    local gen = generation
    -- a moment later: the open itself stays as fast as before
    UIManager:scheduleIn(POLL, function()
        if gen ~= generation then return end
        local ok, err = pcall(nextJob)
        if not ok then logger.warn("LNReader: preload start", err) end
    end)
end

-- CloseDocument (not for reloads). Stops the download unless the same manga reopens meanwhile
-- (next chapter at the end closes one chapter and opens the next).
function Preload.closed()
    generation = generation + 1
    reading = nil
    if not job then return end
    local gen = generation
    UIManager:scheduleIn(GRACE, function()
        if gen == generation then Preload.stop() end
    end)
end

return Preload
