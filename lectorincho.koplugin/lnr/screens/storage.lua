-- Ajustes > Almacenamiento: space per novel/manga, free space, leftovers,
-- and the free-space check before manga downloads. Sizes are measured once per opening (Busy card).
-- Deleting goes through actions/delete (open book refused, position warning, read marks kept).
local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local Busy = require("lnr/screens/busy")
local Library = require("lnr/data/library")
local Settings = require("lnr/data/settings")
local Storage = require("lnr/data/storage")
local UI = require("lnr/screens/common")

local Screen = {}

local MB = 1024 * 1024
local SHOWN = 8 -- leftovers listed by name in the question; the rest as "y N más"

local function leftovers(plugin)
    return Storage.leftovers(Settings.libraryDir(plugin), UI.openDocumentFile())
end

local function sum(items)
    local total = 0
    for _i, item in ipairs(items) do total = total + item.size end
    return total
end

-- Clean leftovers: list them, ask, then remove.
function Screen.clean(plugin, reopen, finished)
    local card = Busy.show(_("Almacenamiento"), _("Buscando restos…"), nil, false)
    local items = leftovers(plugin)
    card:close()
    if #items == 0 then
        UI.notify(plugin, _("No hay restos que limpiar."))
        return
    end
    local lines = {}
    for i, item in ipairs(items) do
        if i > SHOWN then
            lines[#lines + 1] = string.format(_("…y %d más"), #items - SHOWN)
            break
        end
        lines[#lines + 1] = "• " .. item.label .. "  (" .. Storage.format(item.size) .. ")"
    end
    UIManager:show(ConfirmBox:new{
        text = string.format(_("Se borrarán %d restos (%s):"), #items, Storage.format(sum(items)))
            .. "\n\n" .. table.concat(lines, "\n")
            .. "\n\n" .. _("No se toca el libro abierto ni las marcas de leído."),
        ok_text = _("Borrar"),
        ok_callback = function()
            local done, err = Storage.remove(items)
            if finished then finished() end
            if err then return UI.notify(plugin, _("No se pudo borrar todo: ") .. tostring(err)) end
            UI.notify(plugin, string.format(_("Restos borrados: %d"), done))
        end,
        cancel_callback = reopen,
    })
end

-- One novel or manga: its size and three ways to free space.
function Screen.item(plugin, item, reopen, done)
    local full = Library.load(item.entry.dir) -- the list holds light entries (Library.shelf)
    if not full then return UI.notify(plugin, _("No se pudo leer la novela.")) end
    item = Storage.measure(full)
    local entry = item.entry
    local ctx = { entry = entry, meta = entry.meta }
    local manga = Library.isManga(entry.meta)
    local dialog
    local function delete(chapters, label)
        UIManager:close(dialog)
        if #chapters == 0 then return UI.notify(plugin, _("No hay capítulos que borrar.")) end
        -- deleted: its own message stays on screen (the box is measured again on the next opening)
        require("lnr/actions/delete").confirmChapters(plugin, ctx, chapters, label, function(deleted)
            if not deleted then reopen() elseif done then done() end
        end)
    end
    local any = item.downloaded > 0
    dialog = ButtonDialog:new{
        title = entry.meta.title .. "\n" .. Storage.format(item.size) .. " · "
            .. string.format(_("%d capítulos descargados (%d leídos)"), item.downloaded, item.read)
            .. (manga and "" or ("\n" .. _("Borrar capítulos rehace el libro."))),
        buttons = {
            { { text = string.format(_("Borrar leídos (%d)"), item.read), enabled = item.read > 0, callback = function()
                delete(Storage.pick(entry, "read"), _("Capítulos leídos"))
            end } },
            { { text = _("Conservar los últimos…"), enabled = any, callback = function()
                UIManager:close(dialog)
                UI.ask(plugin, string.format(_("¿Cuántos de los últimos conservar? (descargados: %d)"), item.downloaded),
                    "5", function(input)
                        local n = tonumber(input)
                        if not n or n < 0 or n ~= math.floor(n) then return UI.notify(plugin, _("Número no válido")) end
                        local chapters = Storage.pick(entry, "keep", n)
                        if #chapters == 0 then return UI.notify(plugin, _("No hay capítulos que borrar.")) end
                        require("lnr/actions/delete").confirmChapters(plugin, ctx, chapters,
                            string.format(_("Conservar los últimos %d"), n), function(deleted)
                                if not deleted then reopen() elseif done then done() end
                            end)
                    end)
            end } },
            { { text = _("Borrar todos los descargados"), enabled = any, callback = function()
                delete(Storage.pick(entry, "all"), _("Todos los descargados"))
            end } },
            { { text = "‹ " .. _("Volver"), callback = function()
                UIManager:close(dialog)
                reopen()
            end } },
        },
    }
    UIManager:show(dialog)
end

-- The storage box. back: shows the parent settings box (Home), or nil (KOReader menu stays open).
function Screen.show(plugin, back)
    local card = Busy.show(_("Almacenamiento"), _("Midiendo la biblioteca…"), nil, false)
    local ok, data = pcall(Storage.scan, Settings.libraryDir(plugin))
    local found = ok and leftovers(plugin) or {}
    card:close()
    if not ok then return UI.notify(plugin, _("No se pudo medir la biblioteca: ") .. tostring(data)) end
    local showChoices = require("lnr/screens/home").showChoices
    local items, full
    -- full screen: it stays under the dialogs, so "back" has nothing to reopen; after a delete
    -- the sizes are old, so the list closes (opening it again measures again).
    local function close() if full then full:onClose() end end
    local function reopen()
        if full then return end
        showChoices(_("Configuración") .. " › " .. _("Almacenamiento"), items, back, _("Almacenamiento"))
    end
    local function summary()
        local total = 0
        for _i, item in ipairs(data.items) do total = total + item.size end
        return string.format(_("Biblioteca %s · Libre %s"), Storage.format(total),
            data.free and Storage.format(data.free) or "?")
    end
    items = {
        { text = _("Limpiar restos"), keep_menu_open = true,
            help_text = _("Archivos a medias tras un corte (.tmp), progreso (.sdr) de libros que ya no existen y descargas en segundo plano sin añadir. Siempre se muestra la lista antes de borrar."),
            mandatory_func = function() return #found == 0 and _("nada") or Storage.format(sum(found)) end,
            callback = function() Screen.clean(plugin, reopen, close) end },
        require("lnr/screens/menu").minFreeItem(plugin),
        require("lnr/screens/menu").mangaCapItem(plugin),
    }
    if #data.items > 0 then
        items[#items + 1] = { text = _("POR TAMAÑO"), heading = true, enabled_func = function() return false end }
    end
    for _i, item in ipairs(data.items) do
        items[#items + 1] = {
            text = item.entry.meta.title .. (Library.isManga(item.entry.meta) and "  ·  manga" or ""),
            mandatory_func = function() return Storage.format(item.size) end,
            keep_menu_open = true,
            callback = function() Screen.item(plugin, item, reopen, close) end,
        }
    end
    full = require("lnr/screens/settings").open(plugin, _("Almacenamiento"), items, { subtitle = summary })
    if full then return end
    -- the full screen could not be built: the old box, with the summary as its first row
    table.insert(items, 1, { text_func = summary, text = "", enabled_func = function() return false end, callback = function() end })
    reopen()
end

-- Before a manga download: if it would leave less free space than the setting, ask first.
function Screen.checkSpace(plugin, ctx, indices, go)
    local min = Settings.minFree(plugin) * MB
    if min <= 0 or not Library.isManga(ctx.meta) then return go() end
    local need = Storage.need(ctx.entry, ctx.meta, indices)
    local free = Storage.free(Settings.libraryDir(plugin))
    if not free or need <= 0 or free - need >= min then return go() end
    UIManager:show(ConfirmBox:new{
        text = _("Poco espacio en el Kindle.") .. "\n\n"
            .. string.format(_("Libre: %s\nEsta descarga puede ocupar unos %s\nTu mínimo: %s"),
                Storage.format(free), Storage.format(need), Storage.format(min))
            .. "\n\n" .. _("Puedes liberar espacio en Configuración › Almacenamiento."),
        ok_text = _("Descargar igual"),
        ok_callback = go,
    })
end

return Screen
