local ButtonDialog = require("ui/widget/buttondialog")
local DataStorage = require("datastorage")
local Dispatcher = require("dispatcher")
local LuaSettings = require("luasettings")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local Delete = require("lnr/actions/delete")
local Download = require("lnr/actions/download")
local Groups = require("lnr/data/groups")
local Library = require("lnr/data/library")
local Lifecycle = require("lnr/actions/lifecycle")
local Migrate = require("lnr/data/migrate")
local Menu = require("lnr/screens/menu")
local Novel = require("lnr/screens/novel")
local Shelf = require("lnr/screens/shelf")
local UI = require("lnr/screens/common")
local Timing = require("lnr/actions/timing")

local MAX_BATCH = 100 -- capítulos por descarga

-- Cada pantalla de KOReader crea otra instancia del plugin: la configuración se comparte.
local shared_settings

-- Los módulos de lnr/ reciben esta instancia como "plugin". Los métodos de abajo son solo
-- los eventos de KOReader y lo que esos módulos usan de ella.
local LNReader = WidgetContainer:extend{
    name = "lectorincho", -- KOReader replaces it with the folder name
    is_doc_only = false,
    MAX_BATCH = MAX_BATCH, -- screens/novel lo usa (descargar volumen)
}

function LNReader:init()
    if not shared_settings then pcall(Migrate.settingsFile) end -- 0.97.0: settings/lnreader.lua -> lectorincho.lua
    shared_settings = shared_settings or LuaSettings:open(DataStorage:getSettingsDir() .. "/lectorincho.lua")
    self.settings = shared_settings
    -- 0.97.0: old "lnreader" folders -> "lectorincho" (file browser only, once per start)
    local ok_m, restart = pcall(Migrate.run, self)
    if ok_m and restart then
        UIManager:nextTick(function()
            UIManager:askForRestart(_("LectorIncho cambió de nombre de carpeta.\nReinicia KOReader ahora para terminar."))
        end)
    end
    require("lnr/data/sites").attach(self.settings)
    local S = require("lnr/data/settings"); S.covers_on = S.loadsCovers(self)
    pcall(require("sources/init").syncRakuyomi) -- saved list only, no waiting for Rakuyomi
    -- la versión anterior anotaba libros sin terminar: esas anotaciones no se respetan
    if self.settings:readSetting("pending_delete") then
        self.settings:delSetting("pending_delete")
        self.settings:flush()
    end
    self.menus = {}
    self.ui.menu:registerToMainMenu(self)
    self:onDispatcherRegisterActions()
    pcall(function() require("lnr/screens/icons").installShortcutIcon() end) -- never blocks start-up
    require("lnr/actions/nextchapter").hookEnd(self) -- manga: last page -> next chapter
    require("lnr/actions/nextchapter").hookStart(self) -- manga: back on page 1 -> previous chapter
    pcall(Timing.install, self) -- timing log (off by default)
    pcall(require("lnr/screens/histtap").install, self) -- History tap -> Info (setting, off by default)
    local current = self.ui.document and self.ui.document.file
    UIManager:nextTick(function()
        self:housekeeping(current)
        -- a book opened from LectorIncho was just closed: back to its screen
        if not self.ui.document then require("lnr/screens/goback").resume(self) end
    end)
end

function LNReader:addToMainMenu(menu_items)
    for key, value in pairs(Menu.build(self)) do menu_items[key] = value end
end

-- Acción para gestos y lanzadores externos (p. ej. Zen-os).
function LNReader:onDispatcherRegisterActions()
    Dispatcher:registerAction("lnreader_open", {
        category = "none",
        event    = "OpenLNReader",
        title    = _("Abrir LectorIncho"),
        general  = true,
    })
    Dispatcher:registerAction("lnreader_next_chapter", {
        category = "none",
        event    = "LNReaderNextChapter",
        title    = _("LectorIncho: siguiente capítulo"),
        reader   = true,
    })
    Dispatcher:registerAction("lnreader_prev_chapter", {
        category = "none",
        event    = "LNReaderPrevChapter",
        title    = _("LectorIncho: capítulo anterior (manga)"),
        reader   = true,
    })
end

function LNReader:onOpenLNReader()
    require("lnr/screens/home").show(self)
    return true
end

-- Descarga el siguiente capítulo, rehace el libro y lo reabre ahí (solo si el usuario lo pide).
function LNReader:onLNReaderNextChapter()
    require("lnr/actions/nextchapter").run(self)
    return true
end

-- Manga: abre el capítulo anterior (en su primera página).
function LNReader:onLNReaderPrevChapter()
    require("lnr/actions/nextchapter").previous(self)
    return true
end

-- Ciclo de vida del documento -----------------------------------------------
-- Ningún manejador devuelve true: el evento debe seguir llegando a los demás módulos.

function LNReader:setPending(path, value)
    local pending = self.settings:readSetting("pending_finished") or {}
    if pending[path] == value then return end
    pending[path] = value
    self.settings:saveSetting("pending_finished", pending)
    self.settings:flush() -- sobrevive aunque KOReader se cierre enseguida
end

function LNReader:housekeeping(current)
    return Lifecycle.housekeeping(self, current)
end

function LNReader:onReaderReady()
    Library.forget() -- free the novels kept in memory while a book is being read
    pcall(require("lnr/screens/goback").ready, self.ui.document and self.ui.document.file)
    return Lifecycle.onReaderReady(self)
end

-- Timing log: page turns (does nothing when the log is off; never stops the event).
function LNReader:onPageUpdate() Timing.pageTurn() end
function LNReader:onPosUpdate() Timing.pageTurn() end
function LNReader:onSuspend() Timing.flush(); Timing.saveStats() end
function LNReader:onCloseWidget() Timing.flush(); Timing.saveStats() end

function LNReader:onPreserveCurrentSession()
    return Lifecycle.onPreserveCurrentSession(self)
end

function LNReader:onCloseDocument()
    Timing.flush(); Timing.saveStats()
    pcall(require("lnr/screens/goback").closed, self.ui.document and self.ui.document.file, self.reloading_document)
    return Lifecycle.onCloseDocument(self)
end

-- Red -----------------------------------------------------------------------

function LNReader:online(job)
    return Download.online(self, job)
end

function LNReader:fetch(message, fn)
    return Download.fetch(self, message, fn)
end

-- Pantallas -----------------------------------------------------------------

-- Las acciones avisan de que cambiaron datos; aquí se repinta lo que esté abierto.
function LNReader:libraryChanged(ctx)
    Shelf.refreshLibrary(self)
    Novel.refreshChapters(self, ctx)
end

-- Borrado de descargas (la novela se queda en la biblioteca) -----------------

function LNReader:askDeleteChapters(ctx)
    return Delete.askChapters(self, ctx)
end

function LNReader:confirmDeleteChapters(ctx, chapters, label)
    return Delete.confirmChapters(self, ctx, chapters, label)
end

function LNReader:confirmDelete(ctx, close)
    ctx._close = close
    return Delete.wholeNovel(self, ctx)
end

-- Menú: siguientes 5 / 10 / 20 tras el último descargado o leído, o un rango a mano.
-- Los números que ve el usuario son posiciones entre los capítulos visibles (filtro de grupos).
function LNReader:askRange(ctx, on_done)
    local visible = Groups.visible(ctx.meta)
    if #visible == 0 then return UI.notify(self, _("No hay capítulos")) end
    local pos = Groups.positions(visible)
    local pending = ctx.entry and self:pending(ctx) or visible
    local dialog
    local buttons = {}
    local shown = 0
    for _i, n in ipairs{ 5, 10, 20 } do
        local count = math.min(n, #pending)
        if count > shown then
            shown = count
            local first, last = pos[pending[1]] or pending[1], pos[pending[count]] or pending[count]
            buttons[#buttons + 1] = { { text = string.format(_("Siguientes %d (%d–%d)"), count, first, last),
                callback = function()
                    UIManager:close(dialog)
                    local indices = {}
                    for i = 1, count do indices[i] = pending[i] end
                    self:download(ctx, indices, on_done)
                end } }
        end
    end
    buttons[#buttons + 1] = { { text = _("Elegir rango…"), callback = function()
        UIManager:close(dialog)
        self:askCustomRange(ctx, on_done)
    end } }
    -- novels: pictures for chapters saved before they were downloaded (0.67.0) or made small (0.69.0)
    if ctx.entry and not Library.isManga(ctx.meta) and (ctx.meta.downloaded or 0) > 0 then
        buttons[#buttons + 1] = { { text = _("Imágenes que faltan…"), callback = function()
            UIManager:close(dialog)
            require("lnr/actions/repictures").run(self, ctx)
        end } }
    end
    buttons[#buttons + 1] = { { text = _("Cancelar"), callback = function() UIManager:close(dialog) end } }
    dialog = ButtonDialog:new{
        title = #pending > 0 and _("Descargar capítulos")
            or _("No quedan capítulos sin descargar tras el último"),
        buttons = buttons,
    }
    UIManager:show(dialog)
end

function LNReader:askCustomRange(ctx, on_done)
    local visible = Groups.visible(ctx.meta)
    local total = #visible
    local first = 1
    if ctx.entry then
        local pending = self:pending(ctx)
        first = Groups.positions(visible)[pending[1]] or 1
    end
    local suggestion = first .. "-" .. math.min(total, first + 19)
    UI.ask(self, _("Rango (ej. 1-20), total: ") .. total, suggestion, function(input)
        local a, b = input:match("^(%d+)%s*%-%s*(%d+)$")
        a, b = tonumber(a), tonumber(b)
        if not a or a < 1 or b < a or b > total then
            return UI.notify(self, _("Rango no válido"))
        end
        if b - a + 1 > MAX_BATCH then
            return UI.notify(self, _("Máximo por descarga: ") .. MAX_BATCH)
        end
        local indices = {}
        for p = a, b do indices[#indices + 1] = visible[p] end
        self:download(ctx, indices, on_done)
    end)
end

-- Descarga y guardado -------------------------------------------------------

function LNReader:cacheCover(meta, data)
    return Download.cacheCover(self, meta, data)
end

function LNReader:isOpen(path)
    return self.ui.document ~= nil and Library.isSameFile(self.ui.document.file, path)
end

function LNReader:pending(ctx)
    return Download.pending(self, ctx)
end

function LNReader:build(entry)
    return Download.build(self, entry)
end

-- Manga: asks first if the download would leave less free space than the setting.
function LNReader:download(ctx, indices, on_done)
    return require("lnr/screens/storage").checkSpace(self, ctx, indices, function()
        Download.run(self, ctx, indices, on_done)
    end)
end

-- Acciones de la biblioteca -------------------------------------------------

function LNReader:update(ctx, on_done)
    return Download.update(self, ctx, on_done)
end

return LNReader