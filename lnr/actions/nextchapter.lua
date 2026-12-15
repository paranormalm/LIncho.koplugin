-- "Siguiente capítulo" (gesture / Zen-os action): while one of our books is open, download the
-- next chapter, rebuild the book and reopen it at that chapter. Only when the user calls it.
-- The book stays open until the download worked: any failure leaves it untouched.
local ConfirmBox = require("ui/widget/confirmbox")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")

local Busy = require("lnr/screens/busy")
local Download = require("lnr/actions/download")
local Health = require("lnr/data/health")
local Library = require("lnr/data/library")
local Progress = require("lnr/data/progress")
local Settings = require("lnr/data/settings")
local UI = require("lnr/screens/common")
local sources = require("sources/init")

local NextChapter = {}

function NextChapter.indexOf(list, value)
    for i, v in ipairs(list or {}) do
        if v == value then return i end
    end
end
local indexOf = NextChapter.indexOf

-- After the reopen: keep the old spot in KOReader's "Back" history, then jump to TOC entry `index`.
function NextChapter.jump(reader, index, count)
    local ok, err = pcall(function()
        local toc = reader.toc
        toc:fillToc()
        local item = toc.toc and toc.toc[index]
        if not item or #toc.toc ~= count then return end -- TOC does not match the chapters: stay
        reader.link:addCurrentLocationToStack()
        if item.xpointer then
            reader:handleEvent(require("ui/event"):new("GotoXPointer", item.xpointer, item.xpointer))
        else
            reader:handleEvent(require("ui/event"):new("GotoPage", item.page))
        end
    end)
    if not ok then logger.warn("LNReader: next chapter jump", err) end
end

-- Close the open book (keeping its .sdr), rebuild it, reopen it at chapter `key`.
local function reload(plugin, entry, key)
    local reader = plugin.ui
    -- a reload skips the close-book notes: save "last chapter" now, while the TOC is there
    pcall(Progress.noteOpened, plugin, entry)
    local built, berr
    reader:reloadDocument(function()
        local ran, ok, err = pcall(Download.build, plugin, entry)
        built, berr = ran and ok, ran and err or ok
        if not built then logger.warn("LNReader: next chapter build", berr) end
    end, nil, function(new_reader)
        if not built then
            -- the old book file was not replaced: it reopens where it was
            return UI.notify(new_reader.lectorincho or new_reader.lnreader or plugin, _("No se pudo actualizar el libro: ") .. tostring(berr))
        end
        local index = indexOf(entry.meta.in_book, key)
        if index then NextChapter.jump(new_reader, index, #entry.meta.in_book) end
    end)
end

-- The next chapter is saved: rebuild the open book and reopen it there (or, if it belongs to a
-- later book, just say so).
local function place(plugin, entry, ctx, book, chapter)
    local key = Library.chapterKey(chapter)
    local keys = Progress.plannedKeys(entry, nil, nil, Download.splits(plugin))
    local open = UI.openDocumentFile()
    if not indexOf(keys, key) or not (open and Library.isSameFile(open, book)) then
        -- goes to a later book (new volume or 150-chapter limit), or the book was closed meanwhile
        local bran, bok, berr = pcall(Download.build, plugin, entry)
        if not (bran and bok) then logger.warn("LNReader: next chapter build", bran and berr or bok) end
        plugin:libraryChanged(ctx)
        if not indexOf(keys, key) then
            return UI.notify(plugin, string.format(
                _("Capítulo guardado: %s.\nIrá al siguiente libro; este libro no cambia."), chapter.name))
        end
        return UI.notify(plugin, string.format(_("Capítulo guardado: %s."), chapter.name))
    end
    local warning = Progress.risk(plugin, entry, keys)
    if not warning then return reload(plugin, entry, key) end
    UIManager:show(ConfirmBox:new{
        text = warning .. "\n\n" .. _("¿Continuar?"),
        ok_text = _("Continuar"),
        ok_callback = function() reload(plugin, entry, key) end,
    })
end

-- `full`: refresh with the whole chapter list (the "↻ Actualizar" of a quick-check gap).
function NextChapter.run(plugin, full)
    local file = plugin.ui and plugin.ui.document and plugin.ui.document.file
    if not file then return UI.notify(plugin, _("Abre un libro de LectorIncho para usar «Siguiente capítulo».")) end
    local entry, current = Library.owner(Settings.libraryDir(plugin), file)
    if not entry then return UI.notify(plugin, _("Este libro no es de LectorIncho.")) end
    local meta = entry.meta
    local source = sources.get(meta.source)
    if Library.isManga(meta) then return NextChapter.manga(plugin, entry, current, source) end
    if not source then return UI.notify(plugin, _("La fuente de esta novela no está instalada")) end
    local book = Library.bookPath(entry)
    if not (book and Library.isSameFile(file, book)) then
        return UI.notify(plugin, _("Abre el libro actual de esta novela para usar «Siguiente capítulo».")) -- old copy
    end

    -- a chapter already downloaded and waiting for a later book needs no network
    local waiting = NextChapter.waiting(entry)
    if waiting then return place(plugin, entry, { source = source, entry = entry, meta = meta }, book, waiting) end

    Download.online(plugin, function()
        local ctx = { source = source, entry = entry, meta = meta }
        local card = Busy.show(meta.title, _("Buscando el siguiente capítulo…"), 0)
        local function stop(text)
            card:close()
            if text then UI.notify(plugin, text) end
        end
        local pending = Download.pending(plugin, ctx)
        if #pending == 0 then
            -- nothing known after the last downloaded chapter: ask the source once (quick
            -- check if it has one; `full` = the whole list, after "↻ Actualizar")
            local status, info = require("lnr/actions/quick").update(plugin, card, ctx, full)
            if status == "cancelled" then return stop() end
            if status == "error" then return stop(info) end
            if status == "gap" then
                -- more new chapters than the quick list shows: nothing added, the book stays open
                stop()
                return require("lnr/actions/quick").askRefresh(info, function() NextChapter.run(plugin, true) end)
            end
            pending = Download.pending(plugin, ctx)
        end
        if #pending == 0 then return stop(_("Aún no hay capítulos nuevos en la fuente.")) end

        local chapter = meta.chapters[pending[1]]
        card:update(chapter.name, 0.5)
        local content, err, cancelled = Download.fetch(plugin, card, function()
            local socket = require("socket")
            socket.sleep(source.delay)
            local text, e = source.parseChapter(chapter.path)
            if not text then
                socket.sleep(3) -- one retry after a short Wi-Fi or site hiccup
                text, e = source.parseChapter(chapter.path)
            end
            return text, e
        end)
        if cancelled then return stop() end
        if not content then return stop(Health.explain(source.name, err, true)) end
        local ran, saved, serr = pcall(Library.saveChapter, entry, chapter, content)
        if not ran or not saved then return stop(_("No se pudo guardar el capítulo: ") .. tostring(ran and serr or saved)) end
        card:close()
        place(plugin, entry, ctx, book, chapter)
    end)
end

-- First downloaded, unread chapter after the book's last one (downloaded in the background,
-- or waiting for a later book), or nil.
function NextChapter.waiting(entry)
    local meta = entry.meta
    local in_book = meta.in_book
    if not in_book or #in_book == 0 then return end
    local tail, last = in_book[#in_book], nil
    for i, ch in ipairs(meta.chapters) do
        if Library.chapterKey(ch) == tail then last = i end
    end
    if not last then return end
    local has = Library.downloaded(entry)
    for i = last + 1, #meta.chapters do
        local ch = meta.chapters[i]
        if not ch.read and has(ch) then return ch end
    end
end

-- Where the next opened manga chapter starts: { key = chapter key, at = "first" | "last" }.
-- Set just before opening, used once on ReaderReady (KOReader would restore the .sdr spot).
local landing

-- Manga: each chapter is its own .cbz. Open the next one (or, with `back`, the previous one);
-- download it first if needed. `turned`: reached by turning the page past the end (or, with
-- `back`, before the first page), not called by the user.
function NextChapter.manga(plugin, entry, current, source, turned, back)
    local meta = entry.meta
    local at = current and indexOf(meta.chapters, current)
    if not at then return UI.notify(plugin, _("No se encontró el capítulo abierto.")) end
    -- the next/previous one shown: duplicates hidden by the group filter are skipped
    local i
    for _n, v in ipairs(require("lnr/data/groups").visible(meta)) do
        if back then
            if v < at then i = v end
        elseif v > at then i = v break end
    end
    local target = i and meta.chapters[i]
    if not target then
        if back then return UI.notify(plugin, _("Este es el primer capítulo.")) end
        return UI.notify(plugin, _("Este es el último capítulo conocido.\nBusca capítulos nuevos en Capítulos."))
    end
    -- previous chapter: page 1 from the gesture, last page when turning back from page 1
    landing = back and { key = Library.chapterKey(target), at = turned and "last" or "first", when = os.time() } or nil
    -- the chapter we leave was finished by turning the page, not closed by the user
    local file = plugin.ui and plugin.ui.document and plugin.ui.document.file
    local function quiet()
        if turned and not back and file then require("lnr/actions/lifecycle").quiet[Library.canonical(file)] = true end
    end
    if Library.hasChapter(entry, target) then
        quiet()
        -- going back keeps the page save: the chapter we leave (at its page 1) is the next "Siguiente"
        return UI.open(plugin, Library.chapterFile(entry, target), { quick = true, skip_page = not back })
    end
    if not source then landing = nil return UI.notify(plugin, _("La fuente de esta novela no está instalada")) end
    -- the usual download of one tapped chapter (it offers to open it at the end; `turned` opens it)
    return Download.run(plugin, { source = source, entry = entry, meta = meta,
        open_now = turned, before_open = quiet }, { i })
end

-- ReaderReady: put a previous chapter on its first or last page (once).
function NextChapter.land(plugin, chapter)
    local want = landing
    landing = nil
    if not (want and chapter and Library.chapterKey(chapter) == want.key) then return end
    if os.time() - (want.when or 0) > 900 then return end -- stale (download cancelled or failed): open at the saved spot
    local reader = plugin.ui
    UIManager:nextTick(function()
        local doc = reader.document
        if not doc then return end
        local page = want.at == "last" and doc:getPageCount() or 1
        reader:handleEvent(require("ui/event"):new("GotoPage", page))
    end)
end

-- "Capítulo anterior" (gesture): manga only.
function NextChapter.previous(plugin)
    local file = plugin.ui and plugin.ui.document and plugin.ui.document.file
    if not file then return UI.notify(plugin, _("Abre un manga de LectorIncho para usar «Capítulo anterior».")) end
    local entry, current = Library.owner(Settings.libraryDir(plugin), file)
    if not (entry and Library.isManga(entry.meta)) then
        return UI.notify(plugin, _("«Capítulo anterior» solo funciona con manga de LectorIncho."))
    end
    return NextChapter.manga(plugin, entry, current, sources.get(entry.meta.source), false, true)
end

-- Manga, setting on: turning past the last page opens the next chapter instead of KOReader's
-- end screen. KOReader's ReaderStatus gets EndOfBook before plugins, so its handler is wrapped
-- on this reader only; anything that is not one of our manga chapters goes to KOReader as before.
function NextChapter.atEnd(plugin)
    if not Settings.autoNextManga(plugin) then return false end
    local file = plugin.ui.document and plugin.ui.document.file
    if not file then return false end
    local entry, current = Library.owner(Settings.libraryDir(plugin), file)
    if not (entry and current and Library.isManga(entry.meta)) then return false end
    local now = os.time()
    if plugin.end_jump_at and now - plugin.end_jump_at < 3 then return true end -- double tap
    plugin.end_jump_at = now
    -- two ticks: not inside the page-turn event, and after KOReader's own next-tick work for it
    UIManager:tickAfterNext(function()
        local ok, err = pcall(NextChapter.manga, plugin, entry, current, sources.get(entry.meta.source), true)
        if not ok then logger.warn("LNReader: next chapter at end", err) end
    end)
    return true
end

function NextChapter.hookEnd(plugin)
    local status = plugin.ui and plugin.ui.status
    if not (status and plugin.ui.document) or rawget(status, "onEndOfBook") then return end
    local original = status.onEndOfBook
    status.onEndOfBook = function(st, ...)
        local ok, handled = pcall(NextChapter.atEnd, plugin)
        if not ok then logger.warn("LNReader: end of book", handled) end
        if ok and handled then return true end
        return original(st, ...)
    end
end

-- Manga, same setting: turning back on the first page opens the previous chapter at its last
-- page. ReaderPaging (cbz) does nothing there, so its page turn is wrapped on this reader only:
-- if nothing moved, we were at the very start.
function NextChapter.atStart(plugin)
    if not Settings.autoNextManga(plugin) then return end
    local file = plugin.ui.document and plugin.ui.document.file
    if not file then return end
    local entry, current = Library.owner(Settings.libraryDir(plugin), file)
    if not (entry and current and Library.isManga(entry.meta)) then return end
    local now = os.time()
    if plugin.start_jump_at and now - plugin.start_jump_at < 3 then return end -- double tap
    plugin.start_jump_at = now
    UIManager:tickAfterNext(function()
        local ok, err = pcall(NextChapter.manga, plugin, entry, current, sources.get(entry.meta.source), true, true)
        if not ok then logger.warn("LNReader: previous chapter at start", err) end
    end)
end

function NextChapter.hookStart(plugin)
    local paging = plugin.ui and plugin.ui.paging
    if not (paging and plugin.ui.document) or rawget(paging, "onGotoViewRel") then return end
    local original = paging.onGotoViewRel
    local function spot(pg)
        local va = pg.visible_area
        return pg:getTopPage(), pg:getTopPosition(), va and va.x, va and va.y
    end
    paging.onGotoViewRel = function(pg, diff, no_page_turn, ...)
        local check = type(diff) == "number" and diff < 0 and no_page_turn ~= true
        local okb, p1, t1, x1, y1 = pcall(spot, pg)
        check = check and okb and p1 == 1
        local ret = original(pg, diff, no_page_turn, ...)
        if check then
            local oka, p2, t2, x2, y2 = pcall(spot, pg)
            if oka and p2 == 1 and t2 == t1 and x2 == x1 and y2 == y1 then
                local ok, err = pcall(NextChapter.atStart, plugin)
                if not ok then logger.warn("LNReader: start of book", err) end
            end
        end
        return ret
    end
end

return NextChapter
