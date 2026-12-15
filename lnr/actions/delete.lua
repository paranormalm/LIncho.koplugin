-- Borrado: capítulos descargados, libro generado, novela completa de la biblioteca.
local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")

local Download = require("lnr/actions/download")
local Library = require("lnr/data/library")
local Progress = require("lnr/data/progress")
local Settings = require("lnr/data/settings")
local UI = require("lnr/screens/common")

local Delete = {}

-- Is the open document one of these files (manga: chapter .cbz) or this novel's book?
local function isOpenIn(plugin, entry, chapters)
    if not Library.isManga(entry.meta) then return plugin:isOpen(Library.bookPath(entry)) end
    for _i, ch in ipairs(chapters or entry.meta.chapters) do
        local file = Library.chapterFile(entry, ch)
        if file and plugin:isOpen(file) then return true end
    end
    return false
end

-- Manga chapter files (canonical), to clear them from KOReader's history after deleting.
local function mangaFiles(entry, chapters)
    local out = {}
    if not Library.isManga(entry.meta) then return out end
    for _i, ch in ipairs(chapters or entry.meta.chapters) do
        local file = Library.chapterFile(entry, ch)
        if file then out[#out + 1] = Library.canonical(file) end
    end
    return out
end

local function forgetHistory(plugin, paths)
    if not Settings.hidesHistory(plugin) then return end
    for _i, path in ipairs(paths) do require("lnr/data/history").remove(path) end
end

-- Borra SOLO el libro generado. Capítulos, portada y metadata.json se quedan.
function Delete.removeBook(plugin, path)
    local open = UI.openDocumentFile()
    if open and Library.isSameFile(open, path) then return end
    local entry, chapter = Library.owner(Settings.libraryDir(plugin), path) -- se verifica otra vez al borrar
    if not entry then return end
    local existed = Library.exists(path)
    local ran, ok, err = pcall(Library.removeBook, path)
    if not ran or not ok then
        logger.warn("LNReader: no se pudo borrar el libro", path, ran and err or ok)
        return UI.notify(plugin, _("No se pudo borrar el libro de ") .. entry.meta.title)
    end
    if Settings.hidesHistory(plugin) then
        require("lnr/data/history").remove(path)
    end
    pcall(function()
        local FileManager = require("apps/filemanager/filemanager")
        if FileManager.instance then FileManager.instance:onRefresh() end
    end)
    if existed then
        UIManager:show(InfoMessage:new{
            text = chapter and (_("Capítulo borrado: ") .. entry.meta.title .. " · " .. chapter.name)
                or (_("Libro borrado (los capítulos se conservan): ") .. entry.meta.title),
            timeout = 3,
        })
    end
    return true
end

-- Borra un libro TERMINADO y recuerda sus capítulos como leídos.
function Delete.finishedBook(plugin, path)
    if not Delete.removeBook(plugin, path) then return end
    local entry, chapter = Library.owner(Settings.libraryDir(plugin), path)
    if not entry then return end
    if chapter then -- manga: only that chapter, whose .cbz is gone
        chapter.read, chapter.file = true, nil
        local done, err = Download.build(plugin, entry) -- counts what is left and saves
        if not done then logger.warn("LNReader: no se guardó el capítulo leído", err) end
        return
    end
    Progress.markBookRead(entry)
    local ok, err = Library.save(entry)
    if not ok then logger.warn("LNReader: no se guardaron los capítulos leídos", err) end
end

-- Borra el texto descargado de los capítulos indicados y regenera el libro.
-- quiet: no message; returns true, or false and the error (used by the manga limit).
function Delete.chapters(plugin, ctx, chapters, quiet)
    local entry = ctx.entry
    local files = mangaFiles(entry, chapters)
    local ran, ok, err = pcall(Library.deleteChapters, entry, chapters)
    forgetHistory(plugin, files)
    if not ran then ok, err = false, ok end

    -- reflejar en el libro lo que realmente quedó, aun si el borrado falló a medias
    local remaining, downloaded = 0, 0 -- remaining: sin leer, los que van al libro
    local has, set = Library.downloaded(entry), Progress.bookSet(entry.meta)
    for _i, ch in ipairs(entry.meta.chapters) do
        if has(ch) then
            downloaded = downloaded + 1
            if Progress.keeps(ch, set) then remaining = remaining + 1 end
        end
    end
    local built, berr = true, nil
    if remaining > 0 then
        built, berr = Download.build(plugin, entry)
    else
        -- se borra el libro con su progreso: un libro nuevo no debe heredar una posición vieja
        local book = Library.bookPath(entry)
        if book then
            built, berr = Library.removeBook(book)
            if built and Settings.hidesHistory(plugin) then require("lnr/data/history").remove(book) end
        end
        entry.meta.downloaded, entry.meta.in_book = downloaded, nil
        if built then built, berr = Library.save(entry) else built = false end
    end

    plugin:libraryChanged(ctx)
    if quiet then
        if not ok then return false, err end
        if not built then return false, berr end
        return true
    end
    if not ok then return UI.notify(plugin, _("No se pudo eliminar: ") .. tostring(err)) end
    if not built then return UI.notify(plugin, _("No se pudo actualizar el libro: ") .. tostring(berr)) end
    UI.notify(plugin, string.format(_("Capítulos eliminados: %d"), #chapters))
end

-- Manga storage limit (setting manga_cap), after a manga download: deletes the oldest READ
-- chapters (with their .sdr) until the manga folders fit. Never unread ones or the open chapter.
-- Only unread left over the limit: a warning, nothing deleted. ctx: the download's (its entry in
-- memory is the one changed). Returns the text to show, or nil (nothing to say).
function Delete.enforceCap(plugin, ctx)
    local gb = Settings.mangaCap(plugin)
    if gb <= 0 then return end
    local Storage = require("lnr/data/storage")
    local cap = gb * 1024 * 1024 * 1024
    local open = UI.openDocumentFile()
    local current = ctx and ctx.entry
    local ran, plan = pcall(Storage.capPlan, Settings.libraryDir(plugin), cap, function(path)
        return open ~= nil and Library.isSameFile(open, path)
    end, current)
    if not ran then
        logger.warn("LNReader: límite de manga", plan)
        return
    end
    if plan.total <= cap then return end
    local count, problem = 0, nil
    for _i, group in ipairs(plan.groups) do
        local gctx = group.entry == current and ctx or { entry = group.entry, meta = group.entry.meta }
        local ok, err = Delete.chapters(plugin, gctx, group.chapters, true)
        if ok then count = count + #group.chapters else problem = problem or err end
    end
    local lines = {}
    if count > 0 then
        lines[#lines + 1] = string.format(_("Límite de manga %s GB: se borraron %d capítulos leídos (%s)."),
            tostring(gb), count, Storage.format(plan.freed))
    end
    if problem then lines[#lines + 1] = _("No se pudo borrar todo: ") .. tostring(problem) end
    if plan.over then
        lines[#lines + 1] = string.format(_("Sigues por encima del límite de manga (%s de %s GB): lo que queda está sin leer o abierto, y eso no se borra."),
            Storage.format(plan.total - plan.freed), tostring(gb))
    end
    if #lines > 0 then return table.concat(lines, "\n") end
end

-- after (optional): called once the box is answered (true = deleted), e.g. to show a list again.
function Delete.confirmChapters(plugin, ctx, chapters, label, after)
    local found = {}
    local has = Library.downloaded(ctx.entry) -- one folder read, not one file check per chapter
    for _i, ch in ipairs(chapters) do
        if has(ch) then found[#found + 1] = ch end
    end
    if isOpenIn(plugin, ctx.entry, found) then
        return UI.notify(plugin, _("Cierra el libro antes de eliminar capítulos"))
    end
    if #found == 0 then return UI.notify(plugin, _("No hay capítulos descargados en ese rango")) end
    local remove = {}
    for _i, ch in ipairs(found) do remove[ch] = true end
    local warning = Progress.risk(plugin, ctx.entry, Progress.plannedKeys(ctx.entry, nil, remove, Download.splits(plugin)))
    UIManager:show(ConfirmBox:new{
        text = label .. "\n\n"
            .. string.format(_("Se eliminarán %d capítulos descargados. La novela seguirá en la biblioteca."), #found)
            .. (warning and "\n\n" .. warning or ""),
        ok_text = _("Eliminar"),
        ok_callback = function()
            Delete.chapters(plugin, ctx, found)
            if after then after(true) end
        end,
        cancel_callback = after and function() after(false) end,
    })
end

function Delete.askChapters(plugin, ctx)
    local dialog
    dialog = ButtonDialog:new{
        title = _("Eliminar capítulos descargados"),
        buttons = {
            { { text = _("Todos"), callback = function()
                UIManager:close(dialog)
                Delete.confirmChapters(plugin, ctx, ctx.meta.chapters, _("Todos los descargados"))
            end } },
            { { text = _("Un rango"), callback = function()
                UIManager:close(dialog)
                Delete.range(plugin, ctx)
            end } },
            { { text = _("Cancelar"), callback = function() UIManager:close(dialog) end } },
        },
    }
    UIManager:show(dialog)
end

function Delete.range(plugin, ctx)
    -- números de la pantalla de capítulos: posiciones entre los visibles (filtro de grupos)
    local visible = require("lnr/data/groups").visible(ctx.meta)
    local total = #visible
    UI.ask(plugin, _("Rango a eliminar (ej. 1-20), total: ") .. total, "", function(input)
        local a, b = input:match("^(%d+)%s*%-%s*(%d+)$")
        a, b = tonumber(a), tonumber(b)
        if not a or a < 1 or b < a or b > total then
            return UI.notify(plugin, _("Rango no válido"))
        end
        local chapters = {}
        for p = a, b do chapters[#chapters + 1] = ctx.meta.chapters[visible[p]] end
        Delete.confirmChapters(plugin, ctx, chapters, _("Capítulos ") .. a .. "-" .. b)
    end)
end

-- Quita la novela completa de la biblioteca (incluye capítulos, portada, metadata y progreso).
function Delete.wholeNovel(plugin, ctx)
    local close = ctx._close
    if isOpenIn(plugin, ctx.entry) then
        return UI.notify(plugin, _("Cierra el libro antes de quitarlo"))
    end
    UIManager:show(ConfirmBox:new{
        text = _("¿Quitar esta novela de la biblioteca?\nTambién se borran sus descargas y su progreso de lectura.\n\n")
            .. ctx.meta.title,
        ok_text = _("Quitar"),
        ok_callback = function()
            local book = Library.bookPath(ctx.entry)
            book = book and Library.canonical(book) -- antes de que desaparezca la carpeta
            local files = mangaFiles(ctx.entry)
            local ran, ok, err = pcall(Library.delete, ctx.entry)
            if not ran or not ok then
                return UI.notify(plugin, _("No se pudo quitar: ") .. tostring(ran and err or ok))
            end
            if book then files[#files + 1] = book end
            forgetHistory(plugin, files)
            if close then close() end
            plugin:libraryChanged()
        end,
    })
end

return Delete
