-- "Continuar leyendo" (Home card), novels only. When the reader is in the last chapter of the
-- book (or the book is gone), it first uses chapters already downloaded, else downloads the next
-- batch (no dialogs), rebuilds and opens the book at the first new chapter. Otherwise it just
-- opens the book. The jump is done on ReaderReady (Continue.onReaderReady).
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")

local Download = require("lnr/actions/download")
local Library = require("lnr/data/library")
local NextChapter = require("lnr/actions/nextchapter")
local Progress = require("lnr/data/progress")
local Quick = require("lnr/actions/quick")
local Settings = require("lnr/data/settings")
local UI = require("lnr/screens/common")
local sources = require("sources/init")

local Continue = {}

local DEFAULT_BATCH = 10 -- when the setting is "Preguntar" (0): this screen never asks
local pending_jump -- { path = canonical book, key = chapter key }, for the next ReaderReady

local function batchSize(plugin)
    local n = Settings.readChapters and tonumber(Settings.readChapters(plugin))
    if not n or n < 1 then return DEFAULT_BATCH end
    return math.floor(n)
end

local indexOf = NextChapter.indexOf

local function chapterIndex(meta, key)
    for i, ch in ipairs(meta.chapters) do
        if Library.chapterKey(ch) == key then return i, ch end
    end
end

-- Where the reader stands: at_end (in the book's last chapter, or no book) and done (that
-- chapter was finished: jump to the new one; else keep KOReader's position).
local function where(entry)
    local meta = entry.meta
    local book = Library.bookPath(entry)
    if not (book and Library.exists(book)) then return true, true end
    local in_book = meta.in_book
    if type(in_book) ~= "table" or #in_book == 0 then return true, true end
    local tail = in_book[#in_book]
    local _i, last = chapterIndex(meta, tail)
    local done = (last and last.read) or Progress.finished(book)
    return done or meta.last_chapter == tail, done
end

-- Open the book; with `key`, jump to that chapter once it is ready.
local function open(plugin, entry, key)
    local book = Library.bookPath(entry)
    if not (book and Library.exists(book)) then
        return UI.notify(plugin, _("No hay capítulos descargados sin leer."))
    end
    pending_jump = key and { path = Library.canonical(book), key = key } or nil
    UI.open(plugin, book)
end

-- First downloaded, unread chapter that is not in the book yet (or, with no book, any).
local function waiting(entry)
    local meta = entry.meta
    if type(meta.in_book) == "table" and #meta.in_book > 0 then return NextChapter.waiting(entry) end
    local has = Library.downloaded(entry)
    for _i, ch in ipairs(meta.chapters) do
        if not ch.read and has(ch) then return ch end
    end
end

-- `full`: refresh with the whole chapter list (the "↻ Actualizar" of a quick-check gap).
function Continue.run(plugin, entry, full)
    local meta = entry.meta
    local book = Library.bookPath(entry)
    -- the book is open behind Home: back to it; on its last page, "Siguiente capítulo" does the rest
    if book and plugin:isOpen(book) then
        local at_end = Progress.isAtEnd(plugin)
        UI.closeAll(plugin)
        if at_end then NextChapter.run(plugin) end
        return
    end

    local at_end, done = where(entry)
    if not at_end then return open(plugin, entry) end

    local source = sources.get(meta.source)
    local ctx = { source = source, entry = entry, meta = meta }
    -- nothing new could be added: a finished book stays closed, an unfinished one opens as it was
    local function giveUp(text)
        if not done and book and Library.exists(book) then
            open(plugin, entry)
            if text then UIManager:scheduleIn(1, function() UI.notify(plugin, text) end) end
            return
        end
        UI.notify(plugin, text or _("Aún no hay capítulos nuevos en la fuente."))
    end

    local first_key -- the chapter to land on
    ctx.on_ready = function(new_entry, added, problem)
        if problem then logger.warn("LNReader: continue reading", problem) end
        entry = new_entry or entry
        if added == 0 and not first_key then return giveUp(problem) end
        if not indexOf(entry.meta.in_book, first_key) then
            -- saved for a later book (new volume or size limit): open the current one as it is
            return open(plugin, entry)
        end
        open(plugin, entry, done and first_key or nil)
    end

    local ready = waiting(entry)
    if ready then
        first_key = Library.chapterKey(ready)
        return Download.run(plugin, ctx, { (chapterIndex(meta, first_key)) }) -- no network needed
    end

    if not source then return giveUp(_("La fuente de esta novela no está instalada")) end
    local function download(pending)
        local batch = {}
        for i = 1, math.min(#pending, batchSize(plugin)) do batch[i] = pending[i] end
        local ch = meta.chapters[batch[1]]
        first_key = ch and Library.chapterKey(ch)
        local keep = ctx.on_ready
        ctx.on_ready = function(new_entry, added, problem)
            -- the first new chapter failed: nothing to land on
            if added == 0 then first_key = nil end
            return keep(new_entry, added, problem)
        end
        Download.run(plugin, ctx, batch)
    end
    local pending = Download.pending(plugin, ctx)
    if #pending > 0 then return download(pending) end

    -- nothing known after the last downloaded chapter: ask the source once (quick check if it
    -- has one; `full` = the whole list, after "↻ Actualizar")
    Download.online(plugin, function()
        local status, info = Quick.update(plugin, _("Buscando capítulos nuevos…"), ctx, full)
        if status == "cancelled" then return end
        if status == "error" then return giveUp(info) end
        if status == "gap" then
            -- more new chapters than the quick list shows: nothing added; Home stays as it is
            return Quick.askRefresh(info, function() Continue.run(plugin, entry, true) end, function()
                if not done and book and Library.exists(book) then open(plugin, entry) end
            end)
        end
        if info then plugin:libraryChanged(ctx) end
        local now = Download.pending(plugin, ctx)
        if #now == 0 then return giveUp(done and _("Aún no hay capítulos nuevos en la fuente.") or nil) end
        UIManager:nextTick(function() download(now) end) -- outside this Trapper job
    end)
end

-- ReaderReady: after "Continuar leyendo" rebuilt the book, go to the first new chapter.
function Continue.onReaderReady(plugin)
    local want = pending_jump
    pending_jump = nil
    if not want then return end
    local file = plugin.ui and plugin.ui.document and plugin.ui.document.file
    if not (file and Library.canonical(file) == want.path) then return end
    local entry = Library.owner(Settings.libraryDir(plugin), file)
    local in_book = entry and entry.meta.in_book
    local index = indexOf(in_book, want.key)
    if not index or index == 1 then return end -- first chapter: the book already starts there
    local reader = plugin.ui
    UIManager:nextTick(function()
        if reader.document then NextChapter.jump(reader, index, #in_book) end
    end)
end

return Continue
