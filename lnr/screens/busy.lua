-- Tarjeta de progreso: título, estado, barra fina y "Toca para cancelar".
-- Download.fetch la pasa a Trapper como trap_widget: Trapper le pone dismiss_callback en cada subproceso.
-- Una sola tarjeta dura toda la tanda; cada paso redibuja solo su recuadro (refresco "ui").
local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local ProgressWidget = require("ui/widget/progresswidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local _ = require("gettext")

local Draw = require("lnr/screens/draw")

local Screen = Device.screen

local Card = InputContainer:extend{
    modal = true,
    title = "",
    text = "",
    fraction = nil, -- nil: sin barra
    cancellable = true,
}

function Card:init()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    self.u = Draw.scaler(sw, sh, 449, 612)
    self.width = math.min(self.u(340), sw - self.u(32))
    self.ges_events.TapCancel = {
        GestureRange:new{ ges = "tap", range = Geom:new{ x = 0, y = 0, w = sw, h = sh } },
    }
    if Device:hasKeys() then self.key_events.AnyKeyPressed = { { Device.input.group.Any } } end
    self:build()
end

function Card:build()
    local u = self.u
    local pad = u(16)
    local inner = self.width - 2 * pad
    local group = VerticalGroup:new{ align = "center" }
    local function add(w) group[#group + 1] = w end
    if self.title ~= "" then
        add(Draw.text(u, self.title, Draw.BOLD, 15, { max_width = inner }))
        add(Draw.span(u(6)))
    end
    add(Draw.text(u, self.text, Draw.SANS, 13, { max_width = inner }))
    if self.fraction then
        add(Draw.span(u(12)))
        add(ProgressWidget:new{
            width = inner, height = u(8), percentage = math.max(0, math.min(1, self.fraction)),
            margin_h = 0, margin_v = 0, radius = u(4), bordersize = math.max(1, u(1)),
            fillcolor = Blitbuffer.COLOR_BLACK,
        })
    end
    if self.cancellable then
        add(Draw.span(u(10)))
        add(Draw.text(u, _("Toca para cancelar"), Draw.SANS, 11, { color = Blitbuffer.COLOR_DARK_GRAY }))
    end
    self.frame = FrameContainer:new{
        background = Draw.WHITE, bordersize = math.max(2, u(2)), radius = u(10), padding = pad,
        CenterContainer:new{ dimen = Geom:new{ w = inner, h = group:getSize().h }, group },
    }
    self[1] = CenterContainer:new{ dimen = Screen:getSize(), self.frame }
end

function Card:onShow()
    UIManager:setDirty(self, function() return "ui", self.frame.dimen end)
    return true
end

function Card:onCloseWidget()
    local dimen = self.frame.dimen
    if dimen then UIManager:setDirty(nil, function() return "ui", dimen end) end
end

-- Cambia el texto y/o la barra; fraction nil deja la barra como estaba.
function Card:update(text, fraction)
    if self.closed then return end
    if fraction ~= nil and self.fraction == nil then fraction = nil end -- sin barra desde el inicio: sigue sin ella
    if (text == nil or text == self.text) and (fraction == nil or fraction == self.fraction) then return end
    local old = self.frame.dimen and self.frame.dimen:copy()
    self.text = text or self.text
    if fraction ~= nil then self.fraction = fraction end
    self:build()
    UIManager:setDirty(self, function()
        local now = self.frame.dimen
        if old and now then return "ui", old:combine(now) end
        return "ui", now or old
    end)
    UIManager:forceRePaint()
end

-- Los toques solo llegan mientras corre un subproceso (lo demás no deja respirar a la pantalla).
-- Sin subproceso, la tarjeta quedó huérfana (algo falló antes de cerrarla): se cierra para no bloquear.
function Card:onTapCancel()
    local callback = self.dismiss_callback
    if not callback then
        self:close()
        return true
    end
    if not self.cancellable then return true end
    self.cancelled = true
    self.dismiss_callback = nil
    callback() -- Trapper corta el subproceso y sigue
    return true
end
Card.onAnyKeyPressed = Card.onTapCancel

function Card:close()
    if self.closed then return end
    self.closed = true
    UIManager:close(self)
    UIManager:forceRePaint()
end

local Busy = {}

-- Muestra la tarjeta ya pintada. fraction: 0..1 para barra, nil sin barra.
function Busy.show(title, text, fraction, cancellable)
    local card = Card:new{
        title = title or "", text = text or "", fraction = fraction, cancellable = cancellable ~= false,
    }
    UIManager:show(card)
    UIManager:forceRePaint()
    return card
end

return Busy
