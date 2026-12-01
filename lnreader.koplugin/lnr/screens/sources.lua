-- Pantallas de fuentes a pantalla completa, cuadrícula de 2 columnas:
--  * Picker.show: elegir la fuente en uso (pestañas Novelas/Manga). Tocar = usarla.
--  * Picker.showSearch: "¿Dónde buscar?", casillas de las fuentes de un tipo para la búsqueda
--    del inicio (Sites.setInSearch), con Todas / Ninguna. "Listo" pide al menos una; si se sale
--    sin ninguna, el inicio busca en una sola fuente de ese tipo.
-- Encender/apagar fuentes sigue en Ajustes > Fuentes.
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local logger = require("logger")
local _ = require("gettext")

local Draw = require("lnr/screens/draw")
local Icons = require("lnr/screens/icons")
local Sites = require("lnr/data/sites")
local UI = require("lnr/screens/common")

local Screen = Device.screen
local SANS, BOLD, SERIF = Draw.SANS, Draw.BOLD, Draw.SERIF
local WHITE, BLACK = Draw.WHITE, Draw.BLACK
local text, box, tap = Draw.text, Draw.box, Draw.tap
local span, gap, spread = Draw.span, Draw.gap, Draw.spread

local KINDS = { { id = "novel", label = _("Novelas") }, { id = "manga", label = _("Manga") } }

local Picker = InputContainer:extend{
    plugin = nil,
    sources = nil,   -- lista completa (sources/init)
    active = nil,    -- fuente en uso
    search = false,  -- true: casillas de búsqueda (solo el tipo de "active", que puede ser { kind = ... })
    on_pick = nil,   -- function(source)
    on_done = nil,   -- function(), al cerrar
    covers_fullscreen = true,
}

function Picker:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.page = 1
    self.kind = self.active and self.active.kind or "novel"
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    if Device:isTouchDevice() then
        self.ges_events.Swipe = { GestureRange:new{ ges = "swipe", range = function() return self.dimen end } }
    end
    self:build()
end

-- Fuentes encendidas de un tipo, en el orden de siempre.
local function listOf(sources, kind)
    local out = {}
    for _i, source in ipairs(Sites.enabledList(sources)) do
        if source.kind == kind then out[#out + 1] = source end
    end
    return out
end
Picker.listOf = listOf

-- Cuántas de la lista entran en la búsqueda.
function Picker.searchCount(list)
    local n = 0
    for _i, source in ipairs(list) do
        if Sites.inSearch(source.id) then n = n + 1 end
    end
    return n
end

local function rule(u, width)
    return LineWidget:new{ dimen = Geom:new{ w = width, h = u(1) }, background = BLACK }
end

-- Fila de botones del mismo ancho; "on" en negro.
local function buttonRow(u, inner, height, choices)
    local count, between = #choices, u(6)
    local width = math.floor((inner - (count - 1) * between) / count)
    local row = HorizontalGroup:new{ align = "center" }
    for i, choice in ipairs(choices) do
        if i > 1 then row[#row + 1] = gap(between) end
        local label = text(u, choice.label, BOLD, 11, { color = choice.on and WHITE or BLACK, max_width = width - u(8) })
        row[#row + 1] = tap(width, height,
            box(width, height, label, { border = u(1), radius = u(4), background = choice.on and BLACK or WHITE }),
            choice.callback)
    end
    return row
end
Picker.buttonRow = buttonRow -- el inicio lo usa para Novelas / Manga

-- Casilla dibujada: marco con la marca dentro si está activa.
local function checkbox(u, on)
    local size = u(15)
    return box(size, size, on and Icons.new("check", u(11)) or gap(1), { border = u(1), radius = u(2) })
end

function Picker:cell(u, source, width, height)
    local used = not self.search and self.active and self.active.id == source.id
    local row = HorizontalGroup:new{ align = "center", gap(u(8)) }
    local text_w = width - u(16)
    if self.search then
        row[#row + 1] = checkbox(u, Sites.inSearch(source.id))
        row[#row + 1] = gap(u(7))
        text_w = text_w - u(22)
    end
    row[#row + 1] = LeftContainer:new{
        dimen = Geom:new{ w = text_w, h = height },
        text(u, source.name, used and BOLD or SANS, 11.5, { color = used and WHITE or BLACK, max_width = text_w - u(2) }),
    }
    return tap(width, height,
        box(width, height, row, { border = u(1), radius = u(4), background = used and BLACK or WHITE }),
        function() self:onCell(source) end)
end

function Picker:onCell(source)
    if not self.search then
        self:onClose()
        if self.on_pick then self.on_pick(source) end
        return
    end
    Sites.setInSearch(source.id, not Sites.inSearch(source.id))
    self:refresh()
end

function Picker:setAll(on)
    for _i, source in ipairs(listOf(self.sources, self.kind)) do Sites.setInSearch(source.id, on) end
    self:refresh()
end

function Picker:pager(u, inner, pages)
    local side, height = u(38), u(34)
    local function arrow(icon, enabled, action)
        return tap(side, height, Icons.new(icon, u(19), false, not enabled), enabled and action or nil)
    end
    local label = HorizontalGroup:new{
        text(u, _("Página") .. " ", SANS, 11),
        text(u, tostring(self.page), BOLD, 11),
        text(u, " " .. _("de") .. " ", SANS, 11),
        text(u, tostring(pages), BOLD, 11),
    }
    return HorizontalGroup:new{
        align = "center",
        arrow("back", self.page > 1, function() self:goToPage(self.page - 1) end),
        CenterContainer:new{ dimen = Geom:new{ w = inner - 2 * side, h = height }, label },
        arrow("chevron", self.page < pages, function() self:goToPage(self.page + 1) end),
    }
end

function Picker:build()
    local width, height = self.dimen.w, self.dimen.h
    local u = Draw.scaler(width, height, 449, 612)
    local inner = math.min(width - 2 * u(18), u(420))

    local tabs = {}
    if not self.search then
        for _i, kind in ipairs(KINDS) do
            local n = #listOf(self.sources, kind.id)
            if n > 0 then
                local id = kind.id
                tabs[#tabs + 1] = { id = id, label = kind.label .. "  " .. n, callback = function()
                    if id == self.kind then return end
                    self.kind, self.page = id, 1
                    self:refresh()
                end }
            end
        end
        if #tabs == 1 then self.kind = tabs[1].id end
        for _i, t in ipairs(tabs) do t.on = t.id == self.kind end
    end
    local list = listOf(self.sources, self.kind)

    local title = self.search and _("¿Dónde buscar?") or _("Fuente")
    local close = tap(u(40), u(46), Icons.new("back", u(24)), function() self:onClose() end)
    local head = {
        span(u(6)),
        HorizontalGroup:new{
            align = "center",
            close,
            CenterContainer:new{ dimen = Geom:new{ w = inner - u(80), h = u(46) }, text(u, title, BOLD, 16) },
            gap(u(40)),
        },
        span(u(5)),
        rule(u, inner),
        span(u(8)),
    }
    if #tabs > 1 then
        head[#head + 1] = buttonRow(u, inner, u(30), tabs)
        head[#head + 1] = span(u(8))
    end
    local hint
    if not self.search then
        hint = text(u, _("Toca una fuente para usarla"), SERIF, 10.5)
    else
        local n = Picker.searchCount(list)
        hint = spread(inner,
            text(u, string.format(_("Marcadas %d de %d"), n, #list), BOLD, 11.5),
            text(u, n == 0 and _("Marca al menos una") or _("Toca para marcar o quitar"), SERIF, 9.5))
    end
    head[#head + 1] = hint
    head[#head + 1] = span(u(8))

    local foot_row
    if self.search then
        foot_row = buttonRow(u, inner, u(34), {
            { label = _("Todas"), callback = function() self:setAll(true) end },
            { label = _("Ninguna"), callback = function() self:setAll(false) end },
            { label = _("Listo"), on = true, callback = function()
                if Picker.searchCount(listOf(self.sources, self.kind)) == 0 then
                    return UI.notify(self.plugin, _("Marca al menos una fuente."))
                end
                self:onClose()
            end },
        })
    end

    local used = 0
    for _i, part in ipairs(head) do used = used + part:getSize().h end
    used = used + u(10) + (foot_row and (u(8) + foot_row:getSize().h) or 0)
    local cell_h, row_gap, col_gap = u(30), u(5), u(8)
    local function rowsFor(body_h) return math.max(1, math.floor((body_h + row_gap) / (cell_h + row_gap))) end
    local body_h = height - used
    local rows = rowsFor(body_h)
    local pages = math.max(1, math.ceil(#list / (2 * rows)))
    local pager
    if pages > 1 then -- no cabe todo: hace falta el paginador
        body_h = body_h - self:pager(u, inner, 2):getSize().h
        rows = rowsFor(body_h)
        pages = math.ceil(#list / (2 * rows))
    end
    self.pages = pages
    self.page = math.min(math.max(self.page, 1), pages)
    if pages > 1 then pager = self:pager(u, inner, pages) end

    local body = VerticalGroup:new{ align = "left" }
    local cell_w = math.floor((inner - col_gap) / 2)
    local first = (self.page - 1) * 2 * rows
    for r = 1, rows do
        local row = HorizontalGroup:new{ align = "top" }
        for c = 1, 2 do
            local source = list[first + (r - 1) * 2 + c]
            if source then
                if c > 1 then row[#row + 1] = gap(col_gap) end
                row[#row + 1] = self:cell(u, source, cell_w, cell_h)
            end
        end
        if #row > 0 then
            if r > 1 then body[#body + 1] = span(row_gap) end
            body[#body + 1] = row
        end
    end

    local column = VerticalGroup:new{ align = "center" }
    for _i, part in ipairs(head) do column[#column + 1] = part end
    column[#column + 1] = body
    column[#column + 1] = span(math.max(0, body_h - body:getSize().h))
    if pager then column[#column + 1] = pager end
    if foot_row then
        column[#column + 1] = span(u(8))
        column[#column + 1] = foot_row
    end
    column[#column + 1] = span(u(10))

    local old = self[1]
    self[1] = FrameContainer:new{
        width = width, height = height, padding = 0, margin = 0, bordersize = 0, background = WHITE,
        CenterContainer:new{ dimen = Geom:new{ w = width, h = height }, ignore = "height", column },
    }
    if old then old:free() end
end

-- Redibujo sin destello (e-ink "ui").
function Picker:refresh()
    self:build()
    UIManager:setDirty(self, "ui")
end

function Picker:goToPage(page)
    page = math.max(1, math.min(page, self.pages or 1))
    if page == self.page then return end
    self.page = page
    self:refresh()
end

function Picker:onSwipe(_arg, ges)
    local dir = ges and ges.direction
    if dir == "west" then self:goToPage(self.page + 1); return true end
    if dir == "east" then self:goToPage(self.page - 1); return true end
end

function Picker:onShow()
    UIManager:setDirty(self, "ui")
    return true
end

function Picker:onScreenResize()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self:refresh()
end

function Picker:onCloseWidget()
    UIManager:setDirty(nil, "ui")
end

function Picker:onClose()
    UIManager:close(self)
    UI.forget(self.plugin, self)
    if self.on_done then self.on_done() end
    return true
end

-- Deslizar desde arriba abre el menú de KOReader / Zen-os (ver UI.passTopSwipe).
function Picker:onGesture(ev)
    if UI.passTopSwipe(ev) then return true end
    return InputContainer.onGesture(self, ev)
end

local function open(plugin, fields)
    fields.plugin = plugin
    local ok, widget = pcall(Picker.new, Picker, fields)
    if not ok then
        logger.warn("LNReader: pantalla de fuentes no disponible", widget)
        return nil
    end
    plugin.menus[#plugin.menus + 1] = widget
    UIManager:show(widget)
    return widget
end

-- Elegir la fuente en uso; nil si no se pudo construir (el inicio usa entonces su lista).
function Picker.show(plugin, sources, active, on_pick)
    return open(plugin, { sources = sources, active = active, on_pick = on_pick })
end

-- Casillas de búsqueda del tipo de "active"; on_done al cerrar. nil si no se pudo construir.
function Picker.showSearch(plugin, sources, active, on_done)
    return open(plugin, { sources = sources, active = active, search = true, on_done = on_done })
end

return Picker
