local CenterContainer = require("ui/widget/container/centercontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")

-- Zona tocable de tamaño fijo con cualquier contenido centrado.
local Tappable = InputContainer:extend{ width = 0, height = 0, content = nil, callback = nil, hold_callback = nil }

function Tappable:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    local range = function() return self.dimen end
    self.ges_events = {
        TapItem = { GestureRange:new{ ges = "tap", range = range } },
        HoldItem = { GestureRange:new{ ges = "hold", range = range } },
    }
    self:setContent(self.content)
end

function Tappable:setContent(content)
    self[1] = CenterContainer:new{ dimen = Geom:new{ w = self.width, h = self.height }, content }
end

function Tappable:onTapItem()
    if self.callback then self.callback() end
    return true
end

function Tappable:onHoldItem()
    if self.hold_callback then self.hold_callback() end
    return true
end

return Tappable
