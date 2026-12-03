-- Pantalla de Configuración a pantalla completa (inicio > Configuración).
--  * Arriba: una cuadrícula de 2 columnas con un cuadro por grupo (icono, nombre, detalle).
--  * Al tocar un grupo: una lista a pantalla completa (nombre a la izquierda, valor o casilla a la derecha).
-- Usa las mismas entradas que el menú de KOReader (Menu.settingsItems): text/text_func, mandatory_func,
-- checked_func, enabled_func, help_text (mantener pulsado), sub_item_table, callback(back), stay.
-- Valores: se vuelven a leer en cada dibujo, así que un cambio hecho en otro cuadro (dirección,
-- carpeta) aparece al volver sin más.
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local RightContainer = require("ui/widget/container/rightcontainer")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local Blitbuffer = require("ffi/blitbuffer")
local logger = require("logger")
local _ = require("gettext")

local Draw = require("lnr/screens/draw")
local Icons = require("lnr/screens/icons")
local Tappable = require("lnr/screens/tappable")
local UI = require("lnr/screens/common")

local Screen = Device.screen
local SANS, BOLD, SERIF = Draw.SANS, Draw.BOLD, Draw.SERIF
local WHITE, BLACK, GRAY = Draw.WHITE, Draw.BLACK, Blitbuffer.COLOR_DARK_GRAY
local text, box, span, gap = Draw.text, Draw.box, Draw.span, Draw.gap

local Settings = InputContainer:extend{
    plugin = nil,
    title = nil,
    items = nil,     -- entradas (Menu.settingsItems o un sub_item_table)
    tiles = false,   -- true: cuadrícula de grupos; false: lista
    subtitle = nil,  -- texto o función: línea bajo el título (Almacenamiento: tamaño y espacio libre)
    about = false,   -- true: logo grande y nombre en el espacio libre de abajo (App)
    covers_fullscreen = true,
}

local function rule(u, width, color)
    return LineWidget:new{ dimen = Geom:new{ w = width, h = u(1) }, background = color or BLACK }
end

local function label(item) return item.text_func and item.text_func() or item.text or "" end
local function enabled(item) return not item.enabled_func or item.enabled_func() and true or false end
-- Una opción entre varias (choice): marca y vuelve. Un interruptor (toggle) lleva stay.
local function isRadio(item) return item.checked_func ~= nil and not item.stay end

function Settings:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.page = 1
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    if Device:isTouchDevice() then
        self.ges_events.Swipe = { GestureRange:new{ ges = "swipe", range = function() return self.dimen end } }
    end
    self:build()
end

-- Lo que se ve de cada entrada; si cambió desde el último dibujo, se vuelve a construir.
function Settings:valuesKey()
    local parts = {}
    for _i, item in ipairs(self.items) do
        parts[#parts + 1] = label(item)
        if item.mandatory_func then parts[#parts + 1] = tostring(item.mandatory_func()) end
        if self.tiles and item.detail_func then parts[#parts + 1] = tostring(item.detail_func()) end
        if item.checked_func then parts[#parts + 1] = tostring(item.checked_func() and 1 or 0) end
        if item.enabled_func then parts[#parts + 1] = tostring(enabled(item)) end
    end
    parts[#parts + 1] = self:subtitleText() or ""
    return table.concat(parts, "\0")
end

function Settings:subtitleText()
    if type(self.subtitle) == "function" then return self.subtitle() end
    return self.subtitle
end

function Settings:paintTo(bb, x, y)
    if self:valuesKey() ~= self.key then self:build() end
    InputContainer.paintTo(self, bb, x, y)
end

function Settings:head(u, inner)
    local back = Draw.tap(u(40), u(46), Icons.new("back", u(24)), function() self:onClose() end)
    local head = {
        span(u(6)),
        HorizontalGroup:new{
            align = "center",
            back,
            CenterContainer:new{ dimen = Geom:new{ w = inner - u(80), h = u(46) },
                text(u, self.title, BOLD, 16, { max_width = inner - u(84) }) },
            gap(u(40)),
        },
        span(u(5)),
        rule(u, inner),
    }
    local sub = self:subtitleText()
    if sub then
        head[#head + 1] = span(u(8))
        head[#head + 1] = text(u, sub, BOLD, 12, { max_width = inner })
    end
    local has_help = false
    for _i, item in ipairs(self.items) do if item.help_text then has_help = true end end
    if has_help and not self.tiles then
        head[#head + 1] = span(u(6))
        head[#head + 1] = text(u, _("Mantén pulsado un ajuste para ver la ayuda"), SERIF, 10)
    end
    head[#head + 1] = span(u(10))
    return head
end

-- Cuadro de un grupo: icono, nombre y una línea de detalle.
function Settings:tile(u, item, width, height)
    local detail = item.detail_func and item.detail_func() or (item.mandatory_func and item.mandatory_func()) or ""
    local content = VerticalGroup:new{
        align = "center",
        Icons.new(item.icon or "settings", u(34)),
        span(u(10)),
        text(u, label(item), BOLD, 13.5, { max_width = width - u(10) }),
        span(u(3)),
        text(u, detail, SERIF, 10, { max_width = width - u(10) }),
    }
    return Tappable:new{
        width = width, height = height,
        content = box(width, height, content, { border = u(1), radius = u(6) }),
        callback = function() self:onItem(item) end,
        hold_callback = item.help_text and function() UIManager:show(InfoMessage:new{ text = item.help_text }) end,
    }
end

-- Casilla dibujada (la misma que "¿Dónde buscar?").
local function checkbox(u, on)
    local size = u(17)
    return box(size, size, on and Icons.new("check", u(12)) or gap(1), { border = u(1), radius = u(2) })
end

-- Fila de lista: nombre a la izquierda; a la derecha valor + "›", casilla o marca.
function Settings:row(u, item, width, height)
    local on = enabled(item)
    if item.heading then
        return LeftContainer:new{ dimen = Geom:new{ w = width, h = height },
            text(u, Draw.spaced(label(item)), BOLD, 10, { color = GRAY }) }
    end
    local right = HorizontalGroup:new{ align = "center" }
    if item.checked_func then
        local checked = item.checked_func()
        if isRadio(item) then
            right[#right + 1] = checked and Icons.new("check", u(18), false, not on) or gap(u(18))
        else
            right[#right + 1] = checkbox(u, checked)
        end
    else
        if item.mandatory_func then
            right[#right + 1] = text(u, tostring(item.mandatory_func()), SANS, 11.5,
                { color = on and BLACK or GRAY, max_width = math.floor(width * 0.4) })
        end
        if item.sub_item_table then
            if #right > 0 then right[#right + 1] = gap(u(6)) end
            right[#right + 1] = Icons.new("chevron", u(14), false, not on)
        end
    end
    local right_w = #right > 0 and right:getSize().w or 0
    local left_w = width - right_w - u(12)
    local line = HorizontalGroup:new{
        align = "center",
        LeftContainer:new{ dimen = Geom:new{ w = left_w, h = height },
            text(u, label(item), SANS, 12.5, { color = on and BLACK or GRAY, max_width = left_w - u(4) }) },
        gap(u(12)),
        RightContainer:new{ dimen = Geom:new{ w = right_w, h = height }, right },
    }
    return Tappable:new{
        width = width, height = height, content = line,
        callback = on and function() self:onItem(item) end or nil,
        hold_callback = item.help_text and function() UIManager:show(InfoMessage:new{ text = item.help_text }) end,
    }
end

function Settings:pager(u, inner, pages)
    local side, height = u(38), u(34)
    local function arrow(icon, can, action)
        return Draw.tap(side, height, Icons.new(icon, u(19), false, not can), can and action or nil)
    end
    return HorizontalGroup:new{
        align = "center",
        arrow("back", self.page > 1, function() self:goToPage(self.page - 1) end),
        CenterContainer:new{ dimen = Geom:new{ w = inner - 2 * side, h = height },
            text(u, string.format(_("Página %d de %d"), self.page, pages), SANS, 11) },
        arrow("chevron", self.page < pages, function() self:goToPage(self.page + 1) end),
    }
end

function Settings:build()
    self.key = self:valuesKey()
    local width, height = self.dimen.w, self.dimen.h
    local u = Draw.scaler(width, height, 449, 612)
    local inner = math.min(width - 2 * u(18), u(420))
    local head = self:head(u, inner)
    local used = u(12)
    for _i, part in ipairs(head) do used = used + part:getSize().h end
    local body_h = height - used
    local body = VerticalGroup:new{ align = "left" }
    local pager

    if self.tiles then
        local col_gap, row_gap = u(10), u(10)
        local rows = math.ceil(#self.items / 2)
        local tile_w = math.floor((inner - col_gap) / 2)
        local tile_h = math.min(u(118), math.floor((body_h - (rows - 1) * row_gap) / rows))
        for r = 1, rows do
            local row = HorizontalGroup:new{ align = "top" }
            for c = 1, 2 do
                local item = self.items[(r - 1) * 2 + c]
                if item then
                    if c > 1 then row[#row + 1] = gap(col_gap) end
                    row[#row + 1] = self:tile(u, item, tile_w, tile_h)
                end
            end
            if r > 1 then body[#body + 1] = span(row_gap) end
            body[#body + 1] = row
        end
    else
        local row_h = u(42)
        local per = math.max(1, math.floor(body_h / (row_h + u(1))))
        local pages = math.max(1, math.ceil(#self.items / per))
        if pages > 1 then
            body_h = body_h - self:pager(u, inner, 2):getSize().h
            per = math.max(1, math.floor(body_h / (row_h + u(1))))
            pages = math.ceil(#self.items / per)
        end
        self.pages = pages
        self.page = math.min(math.max(self.page, 1), pages)
        local first = (self.page - 1) * per
        for i = first + 1, math.min(first + per, #self.items) do
            body[#body + 1] = self:row(u, self.items[i], inner, row_h)
            body[#body + 1] = rule(u, inner, Blitbuffer.COLOR_LIGHT_GRAY)
        end
        if pages > 1 then pager = self:pager(u, inner, pages) end
    end

    local column = VerticalGroup:new{ align = "center" }
    for _i, part in ipairs(head) do column[#column + 1] = part end
    column[#column + 1] = body
    local free_h = math.max(0, body_h - body:getSize().h)
    if self.about and not pager then
        -- logo (SVG: nítido a cualquier tamaño) y nombre, centrados en el hueco de abajo
        local size = math.min(u(110), math.floor(free_h * 0.45))
        local art = VerticalGroup:new{
            align = "center",
            Icons.photo("logo", size),
            span(u(12)),
            text(u, _("LIncho"), BOLD, 22),
        }
        if free_h > art:getSize().h + u(20) then
            column[#column + 1] = CenterContainer:new{ dimen = Geom:new{ w = inner, h = free_h }, art }
            free_h = 0
        end
    end
    column[#column + 1] = span(free_h)
    if pager then column[#column + 1] = pager end
    column[#column + 1] = span(u(12))

    local old = self[1]
    self[1] = FrameContainer:new{
        width = width, height = height, padding = 0, margin = 0, bordersize = 0, background = WHITE,
        CenterContainer:new{ dimen = Geom:new{ w = width, h = height }, ignore = "height", column },
    }
    if old then old:free() end
end

function Settings:refresh()
    self:build()
    UIManager:setDirty(self, "ui")
end

-- Tocar una entrada: abre su lista, marca una opción (y vuelve) o la ejecuta.
function Settings:onItem(item)
    if item.sub_item_table then
        return Settings.open(self.plugin, label(item), item.sub_item_table, { about = item.about })
    end
    if not item.callback then return end
    local function back() if UIManager:isWidgetShown(self) then self:refresh() end end
    item.callback(back)
    if isRadio(item) then return self:onClose() end
    if UIManager:isWidgetShown(self) then self:refresh() end
end

function Settings:goToPage(page)
    page = math.max(1, math.min(page, self.pages or 1))
    if page == self.page then return end
    self.page = page
    self:refresh()
end

function Settings:onSwipe(_arg, ges)
    if self.tiles then return end
    local dir = ges and ges.direction
    if dir == "west" then self:goToPage(self.page + 1); return true end
    if dir == "east" then self:goToPage(self.page - 1); return true end
end

function Settings:onShow()
    UIManager:setDirty(self, "ui")
    return true
end

function Settings:onScreenResize()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self:refresh()
end

function Settings:onCloseWidget()
    UIManager:setDirty(nil, "ui")
end

function Settings:onClose()
    UIManager:close(self)
    UI.forget(self.plugin, self)
    return true
end

-- Deslizar desde arriba abre el menú de KOReader / Zen-os (ver UI.passTopSwipe).
function Settings:onGesture(ev)
    if UI.passTopSwipe(ev) then return true end
    return InputContainer.onGesture(self, ev)
end

-- Abre una pantalla; nil si no se pudo construir (el inicio usa entonces sus cuadros de botones).
-- options: tiles, subtitle, about (ver arriba).
function Settings.open(plugin, title, items, options)
    local fields = { plugin = plugin, title = title, items = items }
    for k, v in pairs(options or {}) do fields[k] = v end
    local ok, widget = pcall(Settings.new, Settings, fields)
    if not ok then
        logger.warn("LNReader: pantalla de configuración no disponible", widget)
        return nil
    end
    plugin.menus[#plugin.menus + 1] = widget
    UIManager:show(widget)
    return widget
end

-- Configuración: los grupos en cuadros.
function Settings.show(plugin, items)
    return Settings.open(plugin, _("Configuración"), items, { tiles = true })
end

return Settings
