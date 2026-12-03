-- Capítulos > "Bajar imágenes que faltan": baja las imágenes de los capítulos que ya están en el
-- libro y no las tienen (descargados antes de 0.67.0) o las tienen grandes (antes de 0.69.0),
-- y regenera el libro. El texto, las marcas de leído y la posición no se tocan.
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")

local Download = require("lnr/actions/download")
local Library = require("lnr/data/library")
local Pictures = require("lnr/data/pictures")
local Progress = require("lnr/data/progress")
local Busy = require("lnr/screens/busy")
local UI = require("lnr/screens/common")
local sources = require("sources/init")

local Repictures = {}

-- Chapters of the current book that need pictures: { { chapter, text, count } }, total count.
function Repictures.scan(entry, md)
    local out, total = {}, 0
    local has, set = Library.downloaded(entry), Progress.bookSet(entry.meta)
    for _i, ch in ipairs(entry.meta.chapters) do
        if has(ch) and Progress.keeps(ch, set) then
            local text = Library.read(Library.chapterFile(entry, ch))
            local n = text and Pictures.missing(text, md, Library.pictureDir(entry, ch)) or 0
            if n > 0 then
                out[#out + 1] = { chapter = ch, text = text, count = n }
                total = total + n
            end
        end
    end
    return out, total
end

local function fetchAll(plugin, ctx, entry, source, todo)
    local card = Busy.show(nil, _("Bajando imágenes…"), 0)
    local done, problem = 0, nil
    for k, item in ipairs(todo) do
        card:update(string.format(_("Capítulo %d de %d"), k, #todo), (k - 1) / #todo)
        local got, err, cancelled = Download.fetch(plugin, card, function()
            local stage = Download.pictureStage()
            Pictures.remove(stage)
            return Pictures.fetch(item.text, source.markdown, stage, source.image_headers, source.delay)
        end)
        if cancelled then problem = _("Cancelado") break end
        if not got then
            logger.warn("LNReader: imágenes", err)
        elseif got > 0 then
            pcall(Pictures.move, Download.pictureStage(), Library.pictureDir(entry, item.chapter))
            done = done + 1
        end
    end
    pcall(Pictures.remove, Download.pictureStage())
    if done == 0 then
        card:close()
        return UI.notify(plugin, problem or _("No se pudo bajar ninguna imagen. Revisa la conexión o prueba más tarde."))
    end
    card:update(_("Generando libro…"), 1)
    card.cancellable = false
    local ran, ok, err = pcall(Download.build, plugin, entry, card, true)
    card:close()
    plugin:libraryChanged(ctx)
    if not (ran and ok) then return UI.notify(plugin, tostring(ran and err or ok)) end
    UIManager:show(InfoMessage:new{
        text = string.format(_("Imágenes listas en %d capítulos."), done) .. (problem and ("\n" .. problem) or ""),
        timeout = 4,
    })
end

function Repictures.run(plugin, ctx)
    local entry = ctx.entry
    if not entry or Library.isManga(entry.meta) then return end
    if plugin:isOpen(Library.bookPath(entry)) then
        return UI.notify(plugin, _("Cierra el libro antes de actualizarlo"))
    end
    local source = ctx.source or sources.get(entry.meta.source)
    if not source then return UI.notify(plugin, _("La fuente de esta novela no está instalada")) end

    local card = Busy.show(nil, _("Buscando imágenes…"), nil, false)
    local ran, todo, total = pcall(Repictures.scan, entry, source.markdown)
    card:close()
    if not ran then return UI.notify(plugin, tostring(todo)) end
    if #todo == 0 then
        return UI.notify(plugin, _("No falta ninguna imagen en los capítulos del libro."))
    end
    UIManager:show(ConfirmBox:new{
        text = string.format(_("Faltan %d imágenes en %d capítulos del libro.\n¿Bajarlas? El texto y tu posición no cambian."),
            total, #todo),
        ok_text = _("Bajar"),
        cancel_text = _("Cancelar"),
        ok_callback = function()
            Download.online(plugin, function() fetchAll(plugin, ctx, entry, source, todo) end)
        end,
    })
end

return Repictures
