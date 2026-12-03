-- Reading progress: was the book finished, and which chapters are already read.
-- KOReader keeps the position inside the book (.sdr); here we only keep, per chapter,
-- a "read" flag in metadata.json. It is set when a FINISHED book is deleted, and (setting
-- mark_read) on close from the reading position.
local logger = require("logger")
local _ = require("gettext")
local Library = require("lnr/data/library")
local Settings = require("lnr/data/settings")

local Progress = {}

-- Is the open book showing its last page? Any doubt or error means "no" (keep the book).
function Progress.isAtEnd(plugin)
    local ok, done = pcall(function()
        local ui = plugin.ui
        local doc = ui.document
        if ui.paging then
            -- image documents (manga .cbz, PDF): ReaderPaging knows the page, the document does not
            local total = doc:getPageCount()
            if ui.view and ui.view.page_scroll then -- continuous: the last page is on screen
                for _, state in ipairs(ui.view.page_states or {}) do
                    if state.page == total then return true end
                end
                return false
            end
            return ui.paging.current_page >= total
        end
        if ui.view and ui.view.view_mode == "scroll" then
            -- same limit KOReader uses to stop scrolling at the end of a document
            local max_pos = doc.info.doc_height - ui.dimen.h + ui.view.footer:getHeight()
            return ui.rolling.current_pos >= max_pos - 1
        end
        local visible = doc.getVisiblePageNumberCount and doc:getVisiblePageNumberCount() or 1
        return doc:getCurrentPage() + visible - 1 >= doc:getPageCount()
    end)
    if not ok then logger.warn("LNReader: could not check the reading position", done) end
    return ok and done == true
end

-- Marks as read the chapters contained in the current book.
function Progress.markBookRead(entry)
    local included
    if entry.meta.in_book then
        included = {}
        for _, key in ipairs(entry.meta.in_book) do included[key] = true end
    end
    local has = not included and Library.downloaded(entry)
    for _, ch in ipairs(entry.meta.chapters) do
        local was_in_book
        if included then
            was_in_book = included[Library.chapterKey(ch)]
        else -- book built by the previous version: it held every downloaded chapter
            was_in_book = has(ch)
        end
        if was_in_book then ch.read = true end
    end
    entry.meta.in_book = nil
end

-- A rebuilt novel book with new chapters is not finished, even if KOReader (or ZenOS's
-- "mark as finished at the end") marked it so in its .sdr: put it back to "reading".
-- Closed book only; never creates a .sdr; only the status changes (position is kept).
function Progress.unfinishRebuilt(path, old_keys, new_keys)
    local old = {}
    for _, key in ipairs(old_keys or {}) do old[key] = true end
    local added = false
    for _, key in ipairs(new_keys or {}) do if not old[key] then added = true break end end
    if not added then return false end
    local ok, changed = pcall(function()
        local DocSettings = require("docsettings")
        if not DocSettings:hasSidecarFile(path) then return false end
        local ds = DocSettings:open(path)
        local summary = ds:readSetting("summary")
        if type(summary) ~= "table" or summary.status ~= "complete" then return false end
        summary.status = "reading"
        summary.modified = os.date("%Y-%m-%d", os.time())
        ds:flush()
        require("ui/widget/booklist").setBookInfoCacheProperty(path, "status", "reading")
        return true
    end)
    if not ok then logger.warn("LNReader: could not reset finished status", changed) end
    return ok and changed
end

-- Novel opened while marked finished but not on its last page (more chapters were added):
-- back to "reading", the same way KOReader's own "mark as reading" does it.
function Progress.unfinishOpened(plugin)
    local ok, err = pcall(function()
        local ui = plugin.ui
        local summary = ui.doc_settings:readSetting("summary")
        if type(summary) ~= "table" or summary.status ~= "complete" then return end
        if Progress.isAtEnd(plugin) then return end
        ui.status:markBook(false)
    end)
    if not ok then logger.warn("LNReader: could not reset finished status", err) end
end

-- Most chapters in one book when books are split (after-read "auto" or "ask").
Progress.BOOK_LIMIT = 150

-- The chapters (in order) that go into one book: from the first, whole volumes (runs of
-- chapters with the same ch.volume; no volume counts as one run) while they fit in
-- BOOK_LIMIT. A first volume longer than that is cut at BOOK_LIMIT.
function Progress.bookSlice(chapters)
    local limit, out, i = Progress.BOOK_LIMIT, {}, 1
    while i <= #chapters do
        local j = i
        while j < #chapters and chapters[j + 1].volume == chapters[i].volume do j = j + 1 end
        if #out > 0 and #out + (j - i + 1) > limit then break end
        for k = i, math.min(j, i + limit - 1) do out[#out + 1] = chapters[k] end
        if #out >= limit then break end
        i = j + 1
    end
    return out
end

-- Set of the chapter keys in the current book (meta.in_book).
function Progress.bookSet(meta)
    local set = {}
    for _, key in ipairs(meta.in_book or {}) do set[key] = true end
    return set
end

-- Does a downloaded chapter go into the book? Unread ones do, and so do read ones already
-- in the current book: they stay until that book is deleted, so a rebuild never drops them
-- (dropping them would move the reading position).
function Progress.keeps(ch, book_set)
    return not ch.read or book_set[Library.chapterKey(ch)] == true
end

-- Chapter keys the book would contain: downloaded and unread, plus "add", minus "remove"
-- (both are sets of chapter tables). "add" also covers chapters about to be downloaded.
-- split: only the first book's worth (Progress.bookSlice).
function Progress.plannedKeys(entry, add, remove, split)
    local wanted = {}
    local has, set = Library.downloaded(entry), Progress.bookSet(entry.meta)
    for _, ch in ipairs(entry.meta.chapters) do
        local keep = add and add[ch] or (has(ch) and Progress.keeps(ch, set))
        if keep and not (remove and remove[ch]) then wanted[#wanted + 1] = ch end
    end
    if split then wanted = Progress.bookSlice(wanted) end
    local keys = {}
    for i, ch in ipairs(wanted) do keys[i] = Library.chapterKey(ch) end
    return keys
end

-- True if the two key lists share no chapter: the new book is a different book.
function Progress.disjoint(old, new)
    local seen = {}
    for _, key in ipairs(old or {}) do seen[key] = true end
    for _, key in ipairs(new) do
        if seen[key] then return false end
    end
    return true
end

-- Warning text if turning the current book into one with new_keys can lose or move the
-- reading position; nil if it is safe (or there is no saved position to lose).
function Progress.risk(plugin, entry, new_keys)
    if entry and Library.isManga(entry.meta) then return nil end -- one file per chapter: nothing is rebuilt
    local book = entry and Library.bookPath(entry)
    if not (book and Library.exists(book)) then return nil end
    local ok, saved = pcall(function() return require("docsettings"):hasSidecarFile(book) end)
    if ok and not saved then return nil end -- never opened

    local lost = _("Perderás la posición de lectura, los marcadores y los subrayados de este libro.")
    if #new_keys == 0 then return lost end
    local format = Settings.format(plugin)
    if book:sub(-#format - 1) ~= "." .. format then
        return _("Vas a cambiar el formato del libro.") .. " " .. lost
    end
    local old = entry.meta.in_book or Progress.plannedKeys(entry)
    -- a book with none of the old chapters replaces it: the old progress is deleted
    if entry.meta.in_book and Progress.disjoint(old, new_keys) then return lost end
    for i, key in ipairs(old) do
        -- only adding chapters at the end keeps every position where it was
        if new_keys[i] ~= key then
            return _("La posición de lectura puede desplazarse (se insertan o se quitan capítulos del libro).")
        end
    end
    if #new_keys == #old then return nil end -- same chapters: the book is not rebuilt
    if G_reader_settings and G_reader_settings:readSetting("document_metadata_folder") == "hash" then
        return _("KOReader guarda el progreso según el contenido del archivo: al actualizar el libro puede perderse.")
    end
end

-- Porcentaje leído (0-100) del libro generado, según KOReader. Devuelve además el estado:
--   "none" no hay libro, "updated" se regeneró y aún no se abrió, "new" sin empezar, "reading".
function Progress.percent(plugin, entry)
    local book = Progress.readingPath(entry)
    if not (book and Library.exists(book)) then return 0, "none" end
    book = Library.canonical(book)
    -- tras añadir o quitar capítulos, el porcentaje guardado es del libro anterior
    if (plugin.settings:readSetting("updated_books") or {})[book] then return 0, "updated" end
    local ok, info = pcall(function() return require("ui/widget/booklist").getBookInfo(book) end)
    local done = ok and info and tonumber(info.percent_finished)
    if not done then return 0, "new" end
    return math.max(0, math.min(100, math.floor(done * 100 + 0.5))), "reading"
end

-- Marca (o desmarca) un libro regenerado cuyo porcentaje guardado ya no vale.
function Progress.setUpdated(plugin, path, value)
    local updated = plugin.settings:readSetting("updated_books") or {}
    path = Library.canonical(path)
    if updated[path] == value then return end
    updated[path] = value
    plugin.settings:saveSetting("updated_books", updated)
    plugin.settings:flush()
end

-- Chapter of the current book the reader is in, from the book's table of contents.
-- Our books have one TOC entry per chapter, in meta.in_book order. nil if unsure (TXT, old book).
local function currentChapter(plugin, entry)
    local keys = entry.meta.in_book
    if type(keys) ~= "table" or #keys == 0 then return nil end
    if #keys == 1 then return keys[1], 1 end
    local ok, index = pcall(function()
        local toc = plugin.ui.toc
        local page = plugin.ui.document:getCurrentPage()
        local i = toc:getTocIndexByPage(page)
        if #toc.toc ~= #keys then return nil end -- TOC does not match: do not guess
        return i
    end)
    if not ok then logger.warn("LNReader: could not read the table of contents", index) end
    if ok and index and keys[index] then return keys[index], index end
end

-- Read marks from the reading position (setting mark_read): in the open book, chapters
-- before the current one are read and the rest unread (a TOC peek ahead is undone on the
-- next close); closed on the last page = all read. Only chapters of meta.in_book change.
-- A chapter marked read by hand (`hand_read`, Progress.setRead) is never unmarked here.
local function markFromPosition(plugin, entry, index)
    local keys = entry.meta.in_book
    local at_end = Progress.isAtEnd(plugin)
    local read = {}
    for i, key in ipairs(keys) do read[key] = at_end or i < index end
    for _, ch in ipairs(entry.meta.chapters) do
        local mark = read[Library.chapterKey(ch)]
        if mark == false and ch.hand_read then mark = true end
        if mark ~= nil then ch.read = mark or nil end
    end
end

-- On closing one of our books: remember when the novel was read and the chapter that was open;
-- with mark_read on, also the read marks of the book's chapters (markFromPosition).
-- chapter: the manga chapter whose .cbz was closed (from Library.owner).
function Progress.noteOpened(plugin, entry, chapter)
    local now = os.time()
    entry.meta.last_read = now
    local key, index
    if chapter then key = Library.chapterKey(chapter) else key, index = currentChapter(plugin, entry) end
    entry.meta.last_chapter = key
    if index and Settings.marksRead(plugin) then markFromPosition(plugin, entry, index) end
    -- manga: a chapter closed on its last page is read (also on the jump to the next one);
    -- earlier chapters and a mid-chapter close change nothing
    local finished = chapter and Settings.marksRead(plugin) and Progress.isAtEnd(plugin)
    if key then
        for _, ch in ipairs(entry.meta.chapters) do
            if Library.chapterKey(ch) == key then
                ch.opened = now
                if finished then ch.read = true end
                break
            end
        end
    end
    local ok, err = Library.save(entry)
    if not ok then logger.warn("LNReader: last read time not saved", err) end
end

-- The last opened chapter (table and position), or nil.
function Progress.lastChapter(meta)
    if type(meta.last_chapter) ~= "string" then return nil end
    for i, ch in ipairs(meta.chapters) do
        if Library.chapterKey(ch) == meta.last_chapter then return ch, i end
    end
end

-- Was this file read to its end, according to KOReader? Any doubt means "no".
function Progress.finished(path)
    local ok, info = pcall(function()
        return require("ui/widget/booklist").getBookInfo(Library.canonical(path))
    end)
    local done = ok and type(info) == "table" and tonumber(info.percent_finished) or nil
    return done ~= nil and done >= 0.999
end

-- Manga: the chapter to open now. The last opened one while unfinished, else the next
-- downloaded unread one after it, else (all after it missing) the last opened one again,
-- else the first downloaded unread one. nil if there is none.
function Progress.mangaChapter(entry)
    local has, chapters = Library.downloaded(entry), entry.meta.chapters
    local _ch, last = Progress.lastChapter(entry.meta)
    if last then
        local current = chapters[last]
        if has(current) and not current.read and not Progress.finished(Library.chapterFile(entry, current)) then
            return current
        end
        for i = last + 1, #chapters do
            if has(chapters[i]) and not chapters[i].read then return chapters[i] end
        end
        if has(current) then return current end
    end
    for _, ch in ipairs(chapters) do
        if has(ch) and not ch.read then return ch end
    end
end

-- The file "Leer" and "Continuar leyendo" open: the generated book, or for manga the .cbz
-- of Progress.mangaChapter. May be nil.
function Progress.readingPath(entry)
    if not Library.isManga(entry.meta) then return Library.bookPath(entry) end
    local ch = Progress.mangaChapter(entry)
    return ch and Library.chapterFile(entry, ch)
end

-- "hoy", "ayer", "hace 3 días"... for a saved time; nil if there is none.
-- A time in the future (wrong Kindle clock) counts as today.
function Progress.ago(time)
    time = tonumber(time)
    if not time then return nil end
    local today = os.date("*t")
    today.hour, today.min, today.sec = 12, 0, 0
    local day = os.date("*t", time)
    day.hour, day.min, day.sec = 12, 0, 0
    local days = math.floor((os.time(today) - os.time(day)) / 86400 + 0.5)
    if days <= 0 then return _("hoy") end
    if days == 1 then return _("ayer") end
    if days < 14 then return string.format(_("hace %d días"), days) end
    if days < 60 then return string.format(_("hace %d semanas"), math.floor(days / 7)) end
    if days < 730 then return string.format(_("hace %d meses"), math.floor(days / 30)) end
    return string.format(_("hace %d años"), math.floor(days / 365))
end

-- Marks chapters first..last (positions in meta.chapters) read or unread, by hand.
-- Only the flag changes: no file, book or .sdr is touched. Returns how many changed.
function Progress.setRead(meta, first, last, read)
    local changed = 0
    for i = math.max(1, first), math.min(last, #meta.chapters) do
        local ch = meta.chapters[i]
        local hand = read and true or nil -- closing the book keeps it (markFromPosition)
        if (ch.read == true) ~= (read == true) or ch.hand_read ~= hand then
            ch.read = read and true or nil
            ch.hand_read = hand
            changed = changed + 1
        end
    end
    return changed
end

function Progress.readCount(meta)
    if not meta.chapters and meta.counts then return meta.counts.read end -- light entry (Library.shelf)
    local n = 0
    for _, ch in ipairs(meta.chapters) do
        if ch.read then n = n + 1 end
    end
    return n
end

return Progress
