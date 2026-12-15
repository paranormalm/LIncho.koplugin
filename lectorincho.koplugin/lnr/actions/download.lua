-- Downloading, saving and rebuilding generated books.
local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Event = require("ui/event")
local ffiUtil = require("ffi/util")
local NetworkMgr = require("ui/network/manager")
local Trapper = require("ui/trapper")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")

local Book = require("lnr/data/book")
local Cbz = require("lnr/data/cbz")
local Cover = require("lnr/data/cover")
local History = require("lnr/data/history")
local Groups = require("lnr/data/groups")
local Library = require("lnr/data/library")
local Pictures = require("lnr/data/pictures")
local Progress = require("lnr/data/progress")
local Settings = require("lnr/data/settings")
local Timing = require("lnr/actions/timing")
local time = require("ui/time")
local Busy = require("lnr/screens/busy")
-- wall clock in seconds (subprocess side of the timing log); test stubs may lack gettime
local function clock() local s = require("socket"); return s.gettime and s.gettime() or os.time() end
local UI = require("lnr/screens/common")
local Health = require("lnr/data/health")
local sources = require("sources/init")

local Download = {}

-- Ejecuta job() con Wi-Fi y dentro de una corrutina (necesaria para poder cancelar).
function Download.online(plugin, job)
    -- Con Wi-Fi conectado pero sin internet, runWhenOnline no llama a job ni avisa.
    if not NetworkMgr:isOnline() and NetworkMgr:isConnected() then
        return UI.notify(plugin, _("Sin conexión a internet.\nRevisa el Wi-Fi (apágalo y enciéndelo) y vuelve a intentarlo."))
    end
    NetworkMgr:runWhenOnline(function()
        Trapper:wrap(job)
    end)
end

-- Corre fn en un subproceso para no congelar la pantalla.
-- message: texto (tarjeta propia) o una tarjeta de Busy.show que ya está en pantalla.
-- Devuelve: resultado, error, cancelado.
function Download.fetch(plugin, message, fn)
    local card, own = message, false
    if type(message) ~= "table" then card, own = Busy.show(nil, message), true end
    -- si el subproceso no llega a arrancar, Trapper vuelve al instante: eso no es cancelar
    local waited = false
    UIManager:nextTick(function() waited = true end)
    local completed, result, err = Trapper:dismissableRunInSubprocess(function()
        local ok, res, e = pcall(fn)
        if not ok then
            logger.warn("LNReader:", res)
            return nil, tostring(res)
        end
        return res, e
    end, card)
    card.dismiss_callback = nil -- un toque entre subprocesos no debe reanudar nada
    if own then card:close() end
    if not completed then
        if waited or card.cancelled then return nil, nil, true end
        return nil, Health.NOTICE .. _("No se pudo iniciar la descarga. Reinicia KOReader e inténtalo de nuevo.")
    end
    if result == nil then return nil, err or (Health.NOTICE .. _("Sin respuesta (revisa crash.log)")) end
    return result
end

-- Long manga downloads: KOReader's auto-suspend waits while the shared flag is set. At the end
-- its idle clock restarts, as if the screen had just been touched. Returns true if it set the flag.
function Download.keepAwake(on)
    local ok, share = pcall(require, "pluginshare")
    if not ok or type(share) ~= "table" then return false end
    if on then
        if share.pause_auto_suspend then return false end -- someone else holds it
        share.pause_auto_suspend = true
        return true
    end
    share.pause_auto_suspend = nil
    Download.stillHere()
end

-- Same signal as a touch: KOReader's idle clock restarts. On Kindle the flag above is ignored
-- (the system sleeps after ~10 min without input), so a batch sends this before each chapter.
function Download.stillHere()
    pcall(function() UIManager.event_hook:execute("InputEvent") end)
end

-- Guarda en la caché los bytes de una portada ya descargada. Devuelve la ruta o nil.
function Download.cacheCover(plugin, meta, data)
    if not data then return nil end
    local ok, path = pcall(Cover.write, DataStorage:getFullDataDir() .. "/cache/lectorincho/covers",
        Library.key(meta), data, Library.writeFile)
    if ok then return path end
    logger.warn("LNReader: no se guardó la portada en caché", path)
end

-- Copia la portada de la caché a la carpeta de la novela.
function Download.storeCover(plugin, entry, file)
    local ok, err = pcall(function()
        local data = file and Library.read(file)
        local ext = Cover.detect(data)
        if not ext then return end
        local name = "cover." .. ext
        if Library.writeFile(entry.dir .. "/" .. name, data) then
            if entry.meta.cover and entry.meta.cover ~= name then os.remove(Library.coverPath(entry)) end
            entry.meta.cover = name
        end
    end)
    if not ok then logger.warn("LNReader: no se guardó la portada", err) end
end

-- Capítulos sin descargar que van después del último descargado (posiciones en
-- meta.chapters). Los repetidos que oculta el filtro de grupos no cuentan.
function Download.pending(plugin, ctx)
    local last = 0
    local has = ctx.entry and Library.downloaded(ctx.entry)
    for i, ch in ipairs(ctx.meta.chapters) do
        if ch.read or (has and has(ch)) then last = i end
    end
    local indices = {}
    for _i, i in ipairs(Groups.visible(ctx.meta)) do
        if i > last then indices[#indices + 1] = i end
    end
    return indices
end

-- Los libros se parten por volúmenes (hasta Progress.BOOK_LIMIT capítulos) solo si los libros
-- terminados se borran: con "off" nada se marca leído y el libro tiene todo lo no leído.
function Download.splits(plugin)
    return Settings.afterRead(plugin) ~= "off"
end

-- Reconstruye el libro con los capítulos guardados y no leídos, en el orden de la fuente.
-- Devuelve ok, err, unchanged (true si el libro ya tenía esos capítulos y no se tocó).
-- force: rewrite even if the book already has exactly these chapters (new pictures).
function Download.build(plugin, entry, card, force)
    local meta = entry.meta
    local unread, chapters, keys, downloaded = {}, {}, {}, 0
    local has, set = Library.downloaded(entry), Progress.bookSet(meta)
    for _i, ch in ipairs(meta.chapters) do
        if has(ch) then
            downloaded = downloaded + 1
            if Progress.keeps(ch, set) then unread[#unread + 1] = ch end
        end
    end
    if Download.splits(plugin) then unread = Progress.bookSlice(unread) end
    for _i, ch in ipairs(unread) do
        local file = Library.chapterFile(entry, ch)
        chapters[#chapters + 1] = { name = ch.name, volume = ch.volume, pictures = Library.pictureDir(entry, ch),
            load = function() return Library.read(file) or "" end }
        keys[#keys + 1] = Library.chapterKey(ch)
    end
    if Library.isManga(meta) then
        -- manga has no generated book: each chapter is already its own .cbz
        meta.downloaded = downloaded
        local saved, serr = Library.save(entry)
        return saved, serr, true
    end
    if downloaded == 0 then return false, _("No hay capítulos descargados") end
    if #chapters == 0 then
        return false, _("Ya leíste todos los capítulos descargados.\nDescarga más, o toca uno en Capítulos para releerlo.")
    end

    local cover
    local data = Library.coverPath(entry) and Library.read(Library.coverPath(entry))
    local ext, mime = Cover.detect(data)
    if ext then cover = { data = data, ext = ext, mime = mime } end

    local format = Settings.format(plugin)
    local name = Library.safeName(meta.title, entry.dir) .. "." .. format
    -- si el título cambió en la fuente, se mantiene el nombre para no perder el progreso
    if meta.book and meta.book:sub(-#format - 1) == "." .. format then name = meta.book end
    local path = entry.dir .. "/" .. name
    local old_keys = meta.in_book
    if not force and meta.book == name and old_keys and Library.exists(path)
        and table.concat(old_keys, "\n") == table.concat(keys, "\n") then
        -- el libro ya tiene justo esos capítulos (lo nuevo va a un volumen posterior): no se toca
        meta.downloaded = downloaded
        local saved, serr = Library.save(entry)
        return saved, serr, true
    end
    if plugin:isOpen(path) then return false, _("Cierra el libro antes de actualizarlo") end
    -- un libro sin ninguno de los capítulos del anterior es otro libro: se borra el viejo con
    -- su progreso (.sdr), para que el nuevo no abra en la posición del anterior
    if old_keys and meta.book == name and Library.exists(path) and Progress.disjoint(old_keys, keys) then
        local removed, rerr = Library.removeBook(path)
        if not removed then return false, tostring(rerr) end
        if Settings.hidesHistory(plugin) then History.remove(path) end
    end

    local busy = card or Busy.show(nil, _("Generando libro…"), nil, false)
    if card then
        card.cancellable = false -- el libro se genera sin pausas: ya no se puede tocar
        card:update(_("Generando libro…"), 1)
    end
    local source = sources.get(meta.source)
    local language = source and source.lang or (meta.lang ~= "" and meta.lang) or nil
    local replaced = Library.exists(path)
    local ran, ok, err = pcall(Book.write, path, format, {
        title = meta.title, author = meta.author, id = meta.source .. ":" .. meta.id,
        cover = cover, language = language, markdown = source and source.markdown or nil,
        clean = Settings.cleansText(plugin) and Settings.cleanPhrases(plugin) or nil,
    }, chapters)
    if not card then busy:close() end
    if not ran then ok, err = false, ok end
    if not ok then
        os.remove(path .. ".tmp")
        logger.warn("LNReader: no se pudo generar", path, err)
        return false, tostring(err)
    end

    if meta.book and meta.book ~= name then
        local old = Library.bookPath(entry)
        Library.removeBook(old)
        if Settings.hidesHistory(plugin) then History.remove(old) end
    end
    if replaced and meta.book == name then Progress.unfinishRebuilt(path, old_keys, keys) end
    meta.book, meta.downloaded, meta.in_book = name, downloaded, keys
    Progress.setUpdated(plugin, path, replaced or nil)
    plugin:setPending(Library.canonical(path), nil) -- un libro nuevo no hereda un borrado pendiente
    UIManager:broadcastEvent(Event:new("InvalidateMetadataCache", path))
    return Library.save(entry)
end

-- Carpeta temporal de las imágenes del capítulo que se está bajando.
function Download.pictureStage()
    return DataStorage:getDataDir() .. "/cache/lectorincho/pictures"
end

-- Descarga y guarda capítulos. Corre dentro de la corrutina de Trapper.
function Download.run(plugin, ctx, indices, on_done)
    local source, meta = ctx.source, ctx.meta
    local manga = Library.isManga(meta)
    local shrink = manga and Settings.shrinksPages(plugin)
    local pictures = not manga and Settings.novelPictures(plugin)
    local read_now = ctx.read_now -- one-shot: set by Info "Leer"
    ctx.read_now = nil
    if ctx.entry and plugin:isOpen(Library.bookPath(ctx.entry)) then
        return UI.notify(plugin, _("Cierra el libro antes de actualizarlo"))
    end

    -- Corre dentro de la corrutina de Trapper. Cada Download.fetch es el único subproceso activo.
    local function work(card)
        local entry, created = ctx.entry, false
        local need_cover = not ctx.cover_file and not (entry and Library.exists(Library.coverPath(entry)))
        local problem, added = nil, 0
        local remaining = {} -- lo que falta de la tanda si un capítulo falla (para "Reintentar")
        local pos = Groups.positions(Groups.visible(meta)) -- numbers the user sees (group filter)
        local t_all = time.now() -- timing log only
        -- manga: stop before a chapter when free space is below the minimum (or below 50 MB when
        -- the batch already started under it, after "Descargar igual"); a stop leaves no gaps
        local floor
        if manga then
            local Storage = require("lnr/data/storage")
            local min, free = Settings.minFree(plugin) * 1024 * 1024, Storage.free(Settings.libraryDir(plugin))
            if free then floor = (min > 0 and free >= min) and min or 50 * 1024 * 1024 end
        end

        for n, i in ipairs(indices) do
            local chapter = meta.chapters[i]
            if chapter and not (entry and Library.hasChapter(entry, chapter)) then
                if not source then
                    problem = _("La fuente de esta novela no está instalada")
                    break
                end
                card:update(string.format(_("Capítulo %d de %d"), n, #indices), (n - 1) / #indices)
                Download.stillHere() -- keeps the Kindle awake during long batches
                local t_ch = time.now() -- timing log only
                local cover_url = need_cover and meta.cover_url or nil
                if manga and floor then
                    local free = require("lnr/data/storage").free(Settings.libraryDir(plugin))
                    if free and free < floor then
                        problem = _("Poco espacio en el Kindle: descarga detenida.") .. "\n"
                            .. _("Puedes liberar espacio en Configuración › Almacenamiento.")
                        for k = n, #indices do remaining[#remaining + 1] = indices[k] end
                        break
                    end
                end
                if manga then
                    -- the folder comes first: the subprocess writes the .cbz straight into it
                    if not entry then
                        local ran, new_entry, cerr = pcall(Library.create, Settings.libraryDir(plugin), meta)
                        if not ran or not new_entry then
                            problem = _("No se pudo crear la carpeta: ") .. tostring(ran and cerr or new_entry)
                            break
                        end
                        entry, created = new_entry, true
                        ctx.entry = entry
                    end
                    local name = Library.mangaFileName(entry, i, chapter)
                    local final = entry.dir .. "/" .. name
                    local tmp = final .. ".tmp"
                    -- the subprocess writes "page total" to a temp file; the card shows it
                    local label = string.format(_("Capítulo %d de %d"), n, #indices)
                    local prog_ok, prog = pcall(os.tmpname)
                    if not prog_ok then prog = nil end
                    local polling = prog ~= nil
                    local function poll()
                        if not polling then return end
                        local f = io.open(prog, "r")
                        if f then
                            local done, total = (f:read("*a") or ""):match("^(%d+) (%d+)")
                            f:close()
                            done, total = tonumber(done), tonumber(total)
                            if done and total and total > 0 then
                                card:update(label .. "\n" .. string.format(_("Página %d de %d"), done, total),
                                    (n - 1 + done / total) / #indices)
                            end
                        end
                        UIManager:scheduleIn(3, poll)
                    end
                    if polling then UIManager:scheduleIn(3, poll) end
                    local function pageDone(done, total)
                        local f = prog and io.open(prog, "w")
                        if f then f:write(done, " ", total); f:close() end
                    end
                    local result, err, cancelled = Download.fetch(plugin, card, function()
                        local socket = require("socket")
                        if source.fetchChapterFile then -- Rakuyomi: a ready .cbz, moved into tmp
                            local done, fe = source.fetchChapterFile(chapter.path, tmp)
                            if not done then return nil, fe end
                            return { pages = 0, cover = Cover.download(cover_url, source.image_headers) }
                        end
                        socket.sleep(source.delay)
                        local t1 = clock()
                        local pages, e = source.parseChapter(chapter.path)
                        if not pages then
                            socket.sleep(3)
                            pages, e = source.parseChapter(chapter.path)
                        end
                        if not pages then return nil, e end
                        local t2 = clock()
                        -- every page, one request per source.delay; a failed page is retried once
                        local count, werr = Cbz.write(tmp, pages, source.image_headers, source.delay, pageDone, shrink)
                        if not count then return nil, werr end
                        return { pages = count, cover = Cover.download(cover_url, source.image_headers),
                            net = t2 - t1, extra = clock() - t2, extra_name = "páginas", wait = source.delay }
                    end)
                    polling = false
                    if prog then os.remove(prog) end
                    local saved, serr = false, nil
                    if result then
                        saved, serr = os.rename(tmp, final)
                        if saved then
                            ffiUtil.fsyncDirectory(final)
                            chapter.file = name
                            saved, serr = Library.save(entry)
                            if not saved then
                                chapter.file = nil
                                os.remove(final)
                            end
                        end
                    end
                    if not saved then os.remove(tmp) end -- cancelled or failed: no half chapter
                    if cancelled then
                        problem = _("Descarga cancelada")
                        break
                    end
                    if not result then
                        problem = _("Falló el capítulo ") .. (pos[i] or i) .. ".\n" .. Health.explain(source.name, err, true)
                        for k = n, #indices do remaining[#remaining + 1] = indices[k] end
                        break
                    end
                    if not saved then
                        problem = _("Falló el capítulo ") .. (pos[i] or i) .. ": " .. tostring(serr)
                        for k = n, #indices do remaining[#remaining + 1] = indices[k] end
                        break
                    end
                    need_cover = false
                    ctx.cover_file = ctx.cover_file or Download.cacheCover(plugin, meta, result.cover)
                    added = added + 1
                    Timing.chapter(t_ch, string.format("cap. %d (%d pág.)", i, result.pages or 0), result)
                else
                    local result, err, cancelled = Download.fetch(plugin, card, function()
                        local socket = require("socket")
                        socket.sleep(source.delay)
                        local t1 = clock()
                        local content, e = source.parseChapter(chapter.path)
                        if not content then
                            -- un corte breve de Wi-Fi o del sitio: un segundo intento tras una pausa
                            socket.sleep(3)
                            content, e = source.parseChapter(chapter.path)
                        end
                        if not content then return nil, e end
                        local t2 = clock()
                        -- las imágenes del texto, a una carpeta temporal; una que falla no frena el capítulo
                        local stage = Download.pictureStage()
                        pcall(Pictures.remove, stage)
                        if pictures then
                            pcall(Pictures.fetch, content, source.markdown, stage, source.image_headers, source.delay)
                        end
                        -- si falta la portada, viaja en el mismo subproceso que el primer capítulo
                        return { content = content, cover = Cover.download(cover_url, source.image_headers),
                            net = t2 - t1, extra = clock() - t2, extra_name = "imágenes", wait = source.delay }
                    end)
                    if cancelled then
                        problem = _("Descarga cancelada")
                        break
                    end
                    if not result then
                        problem = _("Falló el capítulo ") .. (pos[i] or i) .. ".\n" .. Health.explain(source.name, err, true)
                        for k = n, #indices do remaining[#remaining + 1] = indices[k] end
                        break
                    end
                    need_cover = false
                    ctx.cover_file = ctx.cover_file or Download.cacheCover(plugin, meta, result.cover)

                    -- la carpeta se crea solo cuando ya hay algo que guardar
                    if not entry then
                        local ran, new_entry, cerr = pcall(Library.create, Settings.libraryDir(plugin), meta)
                        if not ran or not new_entry then
                            problem = _("No se pudo crear la carpeta: ") .. tostring(ran and cerr or new_entry)
                            break
                        end
                        entry, created = new_entry, true
                        ctx.entry = entry
                    end
                    local ran, saved, serr = pcall(Library.saveChapter, entry, chapter, result.content)
                    if not ran or not saved then
                        problem = _("Falló el capítulo ") .. (pos[i] or i) .. ": " .. tostring(ran and serr or saved)
                        for k = n, #indices do remaining[#remaining + 1] = indices[k] end
                        break
                    end
                    pcall(Pictures.move, Download.pictureStage(), Library.pictureDir(entry, chapter))
                    added = added + 1
                    Timing.chapter(t_ch, "cap. " .. i, result)
                end
            end
        end

        Timing.batch(t_all, added)

        -- tras un fallo: Reintentar sigue desde el capítulo que falló (sin huecos en el libro)
        local function retryText(text)
            return text .. "\n" .. string.format(_("Quedan %d sin descargar."), #remaining)
        end
        local function retry()
            ctx.read_now = read_now -- a retried "Leer" still opens at the end
            Download.run(plugin, ctx, remaining, on_done)
        end
        local function offerRetry(text, open_path)
            local dialog
            local buttons = { { { text = _("Reintentar"), callback = function()
                UIManager:close(dialog)
                retry()
            end } } }
            if open_path then
                buttons[#buttons + 1] = { { text = manga and _("Abrir capítulo") or _("Abrir libro"), callback = function()
                    UIManager:close(dialog)
                    UI.open(plugin, open_path)
                end } }
            end
            buttons[#buttons + 1] = { { text = _("Cerrar"), callback = function() UIManager:close(dialog) end } }
            dialog = ButtonDialog:new{ title = text, buttons = buttons }
            UIManager:show(dialog)
        end

        -- a folder made for this download, with nothing saved in it, is undone
        if created and added == 0 then
            local discarded, derr = pcall(Library.discard, entry)
            if not discarded then logger.warn("LNReader: limpieza fallida", derr) end
            ctx.entry, entry = nil, nil
        end
        if not entry then
            card:close()
            if #remaining > 0 then return offerRetry(retryText(problem)) end
            return UI.notify(plugin, problem or _("No hay capítulos descargados"))
        end
        if not Library.exists(Library.coverPath(entry)) then
            Download.storeCover(plugin, entry, ctx.cover_file)
        end

        -- pedir un capítulo ya leído lo devuelve al libro
        for _i, i in ipairs(indices) do
            local ch = meta.chapters[i]
            if ch and Library.hasChapter(entry, ch) then ch.read = nil end
        end

        -- lo ya descargado se conserva aunque la tanda no haya terminado
        local ran, ok, err, unchanged = pcall(Download.build, plugin, entry, card)
        card:close()
        if not ran then ok, err = false, ok end
        if not ok then
            if created and added == 0 then
                local discarded, derr = pcall(Library.discard, entry)
                if not discarded then logger.warn("LNReader: limpieza fallida", derr) end
                ctx.entry = nil
            else
                pcall(Library.save, entry)
            end
        end
        plugin:libraryChanged(ctx)
        -- manga storage limit: after the download, never while reading (open chapter kept)
        local cap_note = manga and added > 0 and require("lnr/actions/delete").enforceCap(plugin, ctx) or nil
        local function capToast()
            if cap_note then UIManager:show(InfoMessage:new{ text = cap_note, timeout = 5 }) end
        end
        if not ok then
            capToast()
            if #remaining > 0 then return offerRetry(retryText(problem)) end
            return UI.notify(plugin, problem or tostring(err))
        end
        -- "Leer" on Info (setting read_chapters): whole batch saved -> open at once, no "¿Abrir ahora?"
        local direct = read_now and not problem and #remaining == 0
            and (manga and Progress.readingPath(entry) or not manga and Library.bookPath(entry))
        if direct then
            UI.open(plugin, direct)
            return capToast()
        end
        if on_done then on_done() end

        if manga then
            local path = Progress.readingPath(entry)
            -- one chapter tapped in Chapters: that chapter is the one to open
            local tapped = #indices == 1 and meta.chapters[indices[1]]
            if tapped and Library.hasChapter(entry, tapped) then
                path = Library.chapterFile(entry, tapped)
                -- it was already here, or "next chapter at the end" asked for it: open it now
                if (added == 0 or ctx.open_now) and not problem then
                    if plugin:isOpen(path) then capToast(); return UI.closeAll(plugin) end
                    if ctx.before_open then ctx.before_open() end
                    UI.open(plugin, path)
                    return capToast()
                end
            end
            local text = string.format(_("Capítulos descargados: %d."), added)
                .. (cap_note and ("\n\n" .. cap_note) or "")
            if #remaining > 0 then return offerRetry(retryText(problem) .. "\n\n" .. text, path) end
            if not path then return UI.notify(plugin, (problem and problem .. "\n\n" or "") .. text) end
            local name = path:match("([^/]+)%.cbz$") or ""
            return UIManager:show(ConfirmBox:new{
                text = (problem and problem .. "\n\n" or "") .. text .. "\n" .. _("¿Abrir ahora?") .. "\n\n" .. name,
                ok_text = _("Abrir"),
                ok_callback = function() UI.open(plugin, path) end,
            })
        end

        -- "Continuar leyendo": the caller opens the book itself, no dialogs
        if ctx.on_ready then return ctx.on_ready(entry, added, problem) end

        if #remaining > 0 then
            return offerRetry(retryText(problem) .. "\n\n"
                .. string.format(_("Libro listo: %d capítulos."), #meta.in_book), Library.bookPath(entry))
        end

        local ready = string.format(_("Libro listo: %d capítulos."), #meta.in_book)
        if unchanged and added > 0 then
            ready = string.format(_("Capítulos guardados: %d. Irán al siguiente libro.\nEl libro actual no cambia (%d capítulos)."),
                added, #meta.in_book)
        end
        UIManager:show(ConfirmBox:new{
            text = (problem and problem .. "\n\n" or "") .. ready .. "\n" .. _("¿Abrir ahora?"),
            ok_text = _("Abrir"),
            ok_callback = function() UI.open(plugin, Library.bookPath(entry)) end,
        })
    end

    local function run()
        -- a manga preload in the background stops: this download goes first (no two at once)
        if manga then pcall(function() require("lnr/actions/preload").stop() end) end
        local card = Busy.show(meta.title, _("Preparando…"), 0)
        local awake = manga and Download.keepAwake(true)
        -- la tarjeta se cierra siempre, aunque algo falle por el camino
        local ran, err = pcall(work, card)
        if awake then Download.keepAwake(false) end
        card:close()
        if not ran then error(err, 0) end
    end

    local needs_network = false
    for _i, i in ipairs(indices) do
        local ch = meta.chapters[i]
        if ch and not (ctx.entry and Library.hasChapter(ctx.entry, ch)) then needs_network = true end
    end
    local function start()
        if needs_network then
            Download.online(plugin, run)
        else
            Trapper:wrap(run)
        end
    end

    -- avisar ANTES de descargar si el libro nuevo puede perder o mover la posición
    local warning
    if ctx.entry then
        local add = {}
        for _i, i in ipairs(indices) do
            if meta.chapters[i] then add[meta.chapters[i]] = true end
        end
        warning = Progress.risk(plugin, ctx.entry, Progress.plannedKeys(ctx.entry, add, nil, Download.splits(plugin)))
    end
    if not warning then return start() end
    UIManager:show(ConfirmBox:new{
        text = warning .. "\n\n" .. _("¿Continuar?"),
        ok_text = _("Continuar"),
        ok_callback = start,
    })
end

function Download.update(plugin, ctx, on_done)
    local source, entry, meta = ctx.source, ctx.entry, ctx.meta
    if not source then return UI.notify(plugin, _("La fuente de esta novela no está instalada")) end
    Download.online(plugin, function()
        local known_cover = meta.cover_url
        local result, err, cancelled = Download.fetch(plugin, _("Buscando capítulos nuevos…"), function()
            local novel, e = source.parseNovel(meta.path)
            if not novel then return nil, e end
            local url = novel.cover ~= "" and novel.cover or known_cover
            return { novel = novel, cover = Cover.download(url, source.image_headers) }
        end)
        if cancelled then return end
        if not result then return UI.notify(plugin, (Health.explain(source.name, err, true))) end
        local novel = result.novel
        if #meta.chapters > 0 and #novel.chapters == 0 then
            return UI.notify(plugin, _("La fuente no devolvió capítulos; se conserva la lista actual"))
        end

        meta.lang, meta.kind = source.lang, source.kind
        local added, new_keys = Library.apply(entry, meta, novel)
        added = Groups.shownKeys(meta, new_keys, Library.chapterKey) -- sin repetidos ocultos
        Download.storeCover(plugin, entry, Download.cacheCover(plugin, meta, result.cover))
        local ok, serr = Library.save(entry)
        if not ok then return UI.notify(plugin, _("No se pudo guardar: ") .. tostring(serr)) end
        plugin:libraryChanged(ctx)
        if on_done then on_done() end

        local pending = Download.pending(plugin, ctx)
        local summary = string.format(_("Capítulos nuevos en la fuente: %d"), added)
        if #pending == 0 then return UI.notify(plugin, summary) end
        local batch = {}
        local MAX_BATCH = 100
        for i = 1, math.min(#pending, MAX_BATCH) do batch[i] = pending[i] end
        UIManager:show(ConfirmBox:new{
            text = summary .. "\n"
                .. string.format(_("Sin descargar tras el último: %d\n¿Descargar %d ahora?"), #pending, #batch),
            ok_text = _("Descargar"),
            ok_callback = function()
                plugin:download(ctx, batch) -- refresca la lista de capítulos; avisa si falta espacio
            end,
        })
    end)
end

return Download
