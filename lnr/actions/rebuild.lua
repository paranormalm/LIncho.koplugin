-- Ajustes > App > "Rehacer libros de novelas": vuelve a generar el libro de cada novela con los
-- capítulos ya guardados y la limpieza de texto actual. No descarga nada. Mismos capítulos en el
-- libro (o solo añadidos al final), así que la posición, marcas y .sdr se conservan.
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")

local Download = require("lnr/actions/download")
local Library = require("lnr/data/library")
local Progress = require("lnr/data/progress")
local Settings = require("lnr/data/settings")
local Busy = require("lnr/screens/busy")
local UI = require("lnr/screens/common")

local Rebuild = {}

-- Novels with a book on disk that can be rebuilt safely.
-- Returns list, open (the book open now: skipped), risky (position could move: skipped).
function Rebuild.candidates(plugin)
    local list, open, risky = {}, 0, 0
    -- light entries first (no full copies of every novel in memory); full load only for candidates
    for _i, light in ipairs(Library.shelf(Settings.libraryDir(plugin))) do
        if not light.broken and not Library.isManga(light.meta) and light.meta.book then
            local entry = Library.load(light.dir, true)
            local book = entry and Library.bookPath(entry)
            if book and Library.exists(book) then
                if plugin:isOpen(book) then
                    open = open + 1
                elseif Progress.risk(plugin, entry, Progress.plannedKeys(entry, nil, nil, Download.splits(plugin))) then
                    risky = risky + 1
                else
                    list[#list + 1] = entry
                end
            end
        end
    end
    return list, open, risky
end

-- KOReader keeps progress by file content ("hash"): any rewrite loses it.
local function hashMode()
    return G_reader_settings and G_reader_settings:readSetting("document_metadata_folder") == "hash"
end

local function finish(plugin, card, done, failed, stopped, skipped)
    card:close()
    plugin:libraryChanged()
    local text = string.format(_("Libros rehechos: %d."), done)
    if failed > 0 then text = text .. "\n" .. string.format(_("No se pudieron rehacer: %d (ver registro)."), failed) end
    if skipped ~= "" then text = text .. "\n" .. skipped end
    if stopped then text = text .. "\n" .. _("Cancelado.") end
    UIManager:show(InfoMessage:new{ text = text })
end

-- One book per tick, so the screen breathes and Cancelar works between books.
local function runAll(plugin, list, skipped)
    local card = Busy.show(nil, _("Rehaciendo libros…"), 0)
    local stop = false
    card.dismiss_callback = function() stop = true end
    local done, failed, i = 0, 0, 0
    local function step()
        i = i + 1
        if stop or i > #list then return finish(plugin, card, done, failed, stop, skipped) end
        local entry = list[i]
        card:update(string.format(_("%d de %d: %s"), i, #list, entry.meta.title), (i - 1) / #list)
        local ran, ok, err = pcall(Download.build, plugin, entry, card, true)
        if ran and ok then
            done = done + 1
        else
            failed = failed + 1
            logger.warn("LNReader: no se pudo rehacer", entry.meta.title, ran and err or ok)
        end
        -- Download.build blocks cancelling while it writes; allow it again for the next book
        card.cancellable = true
        if not stop then card.dismiss_callback = function() stop = true end end
        UIManager:scheduleIn(0.05, step)
    end
    UIManager:scheduleIn(0.05, step)
end

function Rebuild.ask(plugin)
    local card = Busy.show(nil, _("Buscando libros…"), nil, false)
    local ran, list, open, risky = pcall(Rebuild.candidates, plugin)
    card:close()
    if not ran then return UI.notify(plugin, tostring(list)) end
    local skipped = {}
    if open > 0 then skipped[#skipped + 1] = _("Se salta el libro abierto ahora.") end
    if risky > 0 then
        skipped[#skipped + 1] = string.format(_("Se saltan %d libros cuya posición podría moverse."), risky)
    end
    skipped = table.concat(skipped, "\n")
    if #list == 0 then
        return UI.notify(plugin, _("No hay libros de novelas para rehacer.") .. (skipped ~= "" and ("\n" .. skipped) or ""))
    end
    local text = string.format(_("¿Rehacer %d libros de novelas?\nSe usan los capítulos ya guardados y la limpieza de texto actual. No se descarga nada; la posición de lectura y las marcas se conservan."), #list)
    if hashMode() then
        text = text .. "\n\n" .. _("Atención: KOReader guarda el progreso según el contenido del archivo, así que se perderá la posición de estos libros.")
    end
    if skipped ~= "" then text = text .. "\n\n" .. skipped end
    UIManager:show(ConfirmBox:new{
        text = text,
        ok_text = _("Rehacer"),
        cancel_text = _("Cancelar"),
        ok_callback = function() runAll(plugin, list, skipped) end,
    })
end

return Rebuild
