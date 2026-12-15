-- UI helpers: notifications, input dialogs, opening/reading and closing plugin screens.
local InputDialog = require("ui/widget/inputdialog")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local _ = require("gettext")

local Health = require("lnr/data/health")
local Library = require("lnr/data/library")
local Settings = require("lnr/data/settings")

local UI = {}

-- after: optional, runs when the message is closed.
function UI.notify(plugin, text, after)
    UIManager:show(InfoMessage:new{ text = Health.strip(text), dismiss_callback = after })
end

function UI.ask(plugin, title, value, callback)
    local dialog
    dialog = InputDialog:new{
        title = title,
        input = value or "",
        buttons = {{
            { text = _("Cancelar"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Aceptar"), is_enter_default = true, callback = function()
                local input = dialog:getInputText():match("^%s*(.-)%s*$")
                UIManager:close(dialog)
                if input ~= "" then callback(input) end
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

-- Like UI.ask, with several answer buttons: choices = { { text, callback(input) } }.
function UI.askWith(plugin, title, value, choices)
    local dialog
    local row = { { text = _("Cancelar"), id = "close", callback = function() UIManager:close(dialog) end } }
    for _i, choice in ipairs(choices) do
        row[#row + 1] = { text = choice.text, callback = function()
            local input = dialog:getInputText():match("^%s*(.-)%s*$")
            UIManager:close(dialog)
            if input ~= "" then choice.callback(input) end
        end }
    end
    dialog = InputDialog:new{ title = title, input = value or "", buttons = { row } }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

-- "a-b" or a single "n" -> a, b inside 1..total; nil if not valid.
function UI.parseRange(input, total)
    local a, b = input:match("^(%d+)%s*%-%s*(%d+)$")
    if not a then a = input:match("^(%d+)$") b = a end
    a, b = tonumber(a), tonumber(b)
    if not a or a < 1 or b < a or b > total then return nil end
    return a, b
end

-- Quita de la pila una pantalla que el usuario ya cerró.
function UI.forget(plugin, widget)
    for i = #plugin.menus, 1, -1 do
        if plugin.menus[i] == widget then table.remove(plugin.menus, i) end
    end
end

function UI.closeLists(plugin)
    for _i, menu in ipairs(plugin.menus) do UIManager:close(menu) end
    plugin.menus = {}
    plugin.library_menu = nil
end

function UI.closeAll(plugin)
    if plugin.screen then UIManager:close(plugin.screen) end
    -- sin esto, cerrar la lista de capítulos volvería a abrir los detalles
    for _i, menu in ipairs(plugin.menus) do menu.close_callback = nil end
    UI.closeLists(plugin)
end

-- Set by the timing log (lnr/actions/timing) while it is on: UI.phase(name) marks a step of UI.open.
UI.phase = nil

-- opts.quick (manga "Siguiente" from the reader): KOReader switches without its "Opening" message
-- (seamless) and the first page gets one full e-ink refresh; opts.skip_page also skips DocCache:serialize
-- (saves the last page to disk for a fast reopen: useless for a finished chapter, slow on the Kindle).
local function quickSwitch(reader, path, skip_page)
    local DocCache = require("document/doccache")
    local serialize = DocCache.serialize
    if skip_page then DocCache.serialize = function() end end
    local ok, err = pcall(reader.switchDocument, reader, path, true, function()
        UIManager:setDirty(nil, "full")
    end)
    DocCache.serialize = serialize
    if not ok then error(err) end
end

-- Zen-pm stops its backend on every CloseWidget (shell calls + a fixed 0.8 s sleep), meant for KOReader's
-- exit: ~1 s per book switch on a PW4. Our opens are not an exit: skip it on the closing screen only for
-- this call, then put it back (a deferred close, e.g. KOReader's "restore metadata?" box, runs it as usual).
local function withoutZenpmClose(ui, fn)
    local skipped = {}
    for _, m in ipairs(type(ui) == "table" and ui or {}) do
        if type(m) == "table" and type(m.name) == "string" and m.name:match("zenpm$")
                and rawget(m, "onCloseWidget") == nil and m.onCloseWidget ~= nil then
            m.onCloseWidget = function() end
            skipped[#skipped + 1] = m
        end
    end
    local ok, err = pcall(fn)
    for _, m in ipairs(skipped) do m.onCloseWidget = nil end
    if not ok then error(err) end
end

function UI.open(plugin, path, opts)
    local phase = UI.phase
    require("lnr/screens/goback").opening(plugin, path) -- before the screens close
    UI.closeAll(plugin)
    -- From the reader: drop KOReader's pending "Back" save of the page just turned. It would run
    -- after the book is closed (document = nil) and crash KOReader (seen with Zen-os, 0.51.0).
    local back = plugin.ui and plugin.ui.document and plugin.ui.back
    if back and back._addPreviousLocationToStackCallback then
        pcall(back._addPreviousLocationToStack, back) -- keep the spot while the book is still open
        UIManager:unschedule(back._addPreviousLocationToStackCallback)
    end
    if phase then pcall(phase, "screens") end
    -- from the reader this closes the open book first (KOReader's switchDocument), all before it returns
    local doc = plugin.ui and plugin.ui.document
    -- Opción A: si el usuario toca un libro en el historial KOReader y tiene activado el atajo,
    -- abrir la pantalla de info en lugar de leer el libro (solo para libros del plugin).
    local libDir = Settings.libraryDir(plugin)
    if Settings.openInInfoShortcut(plugin) and libDir then
        local entry = Library.owner(libDir, path)
        if entry and not entry.meta.kind then -- novela (manga tiene kind=="manga")
            -- Abrir pantalla de info en lugar de lector
            require("lnr/screens/novel").showDetails(plugin, { entry = entry, meta = entry.meta })
            if phase then pcall(phase, "handoff") end
            return
        end
    end
    withoutZenpmClose(plugin.ui, function()
        if opts and opts.quick and doc and doc.file ~= path and plugin.ui.switchDocument then
            quickSwitch(plugin.ui, path, opts.skip_page)
        else
            filemanagerutil.openFile(plugin.ui, path, nil, true)
        end
    end)
    if phase then pcall(phase, "handoff") end
end

function UI.read(plugin, ctx, close)
    if Library.isManga(ctx.entry.meta) then
        local path = require("lnr/data/progress").readingPath(ctx.entry)
        if not path then
            return UI.notify(plugin, _("No hay capítulos descargados sin leer.\nDescarga más en Capítulos."))
        end
        close()
        return UI.open(plugin, path)
    end
    local path = Library.bookPath(ctx.entry)
    if not Library.exists(path) then
        local ok, err = plugin:build(ctx.entry) -- regenerar si se borró el archivo
        if not ok then return UI.notify(plugin, err) end
        path = Library.bookPath(ctx.entry)
    end
    close()
    UI.open(plugin, path)
end

-- Archivo abierto en el lector (de cualquier instancia), o nil.
function UI.openDocumentFile()
    local reader = require("apps/reader/readerui").instance
    return reader and reader.document and reader.document.file
end

-- Deslizar hacia abajo desde el borde superior: se pasa a la pantalla de KOReader que hay
-- debajo (lector o explorador), para que abran su menú, Zen-os o los gestos del usuario.
-- Solo esa franja y esa dirección; el resto de gestos sigue en la pantalla del plugin.
function UI.passTopSwipe(ev)
    if not ev or ev.ges ~= "swipe" or ev.direction ~= "south" or not ev.pos then return false end
    local Screen = require("device").screen
    local w, h = Screen:getWidth(), Screen:getHeight()
    local function inZone(key, default)
        local z = G_defaults and G_defaults:readSetting(key)
        if type(z) ~= "table" then z = default end
        return ev.pos.x >= w * z.x and ev.pos.x <= w * (z.x + z.w)
            and ev.pos.y >= h * z.y and ev.pos.y <= h * (z.y + z.h)
    end
    if not inZone("DTAP_ZONE_MENU", { x = 0, y = 0, w = 1, h = 1 / 8 })
        and not inZone("DTAP_ZONE_MENU_EXT", { x = 1 / 4, y = 0, w = 2 / 4, h = 1 / 5 }) then
        return false
    end
    local below = require("apps/reader/readerui").instance or require("apps/filemanager/filemanager").instance
    if not below then return false end
    local Event = require("ui/event")
    below:handleEvent(Event:new("Gesture", ev))
    return true -- consumido aunque nadie lo use: no cerrar la pantalla por error
end

return UI
