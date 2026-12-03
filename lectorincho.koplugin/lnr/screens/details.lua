-- Pantalla completa de detalles: cabecera, portada y datos, acciones y descripción deslizable.
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local ScrollTextWidget = require("ui/widget/scrolltextwidget")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextViewer = require("ui/widget/textviewer")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local logger = require("logger")
local _ = require("gettext")

local Draw = require("lnr/screens/draw")
local Icons = require("lnr/screens/icons")
local Tappable = require("lnr/screens/tappable")

local Screen = Device.screen
local text, spaced, box, tap = Draw.text, Draw.spaced, Draw.box, Draw.tap
local span, gap = Draw.span, Draw.gap

local Details = InputContainer:extend{
    data = nil, -- ver Details.open
    covers_fullscreen = true,
}

function Details:coverWidget(width, height)
    return Draw.cover(self.data.cover_path, width, height)
end

local function actionBox(u, action, width, height)
    local color = action.primary and Draw.WHITE or Draw.BLACK
    local content = VerticalGroup:new{
        align = "center",
        Icons.new(action.icon, u(action.primary and 26 or 20), action.primary),
        span(u(7)),
        text(u, action.text, Draw.BOLD, action.primary and 14 or 11, { color = color, max_width = width - u(8) }),
    }
    return tap(width, height, box(width, height, content, {
        border = u(1), radius = u(5), background = action.primary and Draw.BLACK or nil,
    }), action.callback)
end

-- Título con pulsación larga (data.title_hold: buscar o copiar); sin ella, el widget tal cual.
function Details:holdable(widget)
    if not self.data.title_hold then return widget end
    local size = widget:getSize()
    return Tappable:new{ width = size.w, height = size.h, content = widget, hold_callback = self.data.title_hold }
end

function Details:metaColumn(u, width)
    local data = self.data
    local column = VerticalGroup:new{
        align = "left",
        self:holdable(TextBoxWidget:new{
            text = data.title, face = Draw.face(u, Draw.BOLD, 16), bold = true, width = width,
            height = u(44), height_adjust = true, height_overflow_show_ellipsis = true,
        }),
        span(u(5)),
    }
    for _i, field in ipairs(data.fields) do
        local label = text(u, field[1] .. ": ", Draw.BOLD, 11.5)
        column[#column + 1] = HorizontalGroup:new{
            label,
            text(u, field[2], Draw.SANS, 11.5, { max_width = width - label:getSize().w }),
        }
        column[#column + 1] = span(u(3))
    end
    if data.downloads then
        column[#column + 1] = span(u(5))
        column[#column + 1] = HorizontalGroup:new{
            align = "center",
            Icons.new("download", u(14)),
            gap(u(6)),
            text(u, data.downloads, Draw.BOLD, 11, { max_width = width - u(20) }),
        }
    end
    if data.genres then
        column[#column + 1] = span(u(8))
        column[#column + 1] = TextBoxWidget:new{
            text = data.genres, face = Draw.face(u, Draw.SANS, 10), width = width,
            height = u(30), height_adjust = true, height_overflow_show_ellipsis = true,
        }
    end
    return column
end

function Details:init()
    local data = self.data
    local width, height = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = width, h = height }
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    local u = Draw.scaler(width, height, 398, 532)
    local inner = math.min(width - 2 * u(18), u(420))

    local close_size = u(40)
    local header = Draw.spread(inner,
        self:holdable(LeftContainer:new{
            dimen = Geom:new{ w = inner - close_size, h = close_size },
            VerticalGroup:new{
                align = "left",
                text(u, spaced(data.kicker or "LNREADER"), Draw.BOLD, 8, { max_width = inner - close_size - u(8) }),
                span(u(1)),
                text(u, data.title, Draw.BOLD, 17, { max_width = inner - close_size - u(8) }),
            },
        }),
        tap(close_size, close_size, Icons.new("close", u(22)), function() self:onClose() end))

    local cover_width, cover_height = u(100), u(150)
    local summary = HorizontalGroup:new{
        align = "top",
        self:coverWidget(cover_width, cover_height),
        gap(u(13)),
        self:metaColumn(u, inner - cover_width - u(13)),
    }

    local action_gap, action_height = u(7), u(74)
    local action_width = math.floor((inner - 2 * action_gap) / #data.actions)
    local row = HorizontalGroup:new{}
    for i, action in ipairs(data.actions) do
        if i > 1 then row[#row + 1] = gap(action_gap) end
        row[#row + 1] = actionBox(u, action, action_width, action_height)
    end

    local top = VerticalGroup:new{
        align = "center",
        span(u(8)),
        header,
        span(u(8)),
        LineWidget:new{ dimen = Geom:new{ w = inner, h = u(1) }, background = Draw.BLACK },
        span(u(16)),
        LeftContainer:new{ dimen = Geom:new{ w = inner, h = summary:getSize().h }, summary },
        span(u(14)),
        row,
        span(u(7)),
        text(u, data.note, Draw.BOLD, 8.5, { max_width = inner }),
        span(u(7)),
    }

    local border, pad, bottom = u(1), u(12), u(14)
    local heading = text(u, _("Descripción"), Draw.BOLD, 12)
    local text_width = inner - 2 * pad - 2 * border
    local text_height = math.max(u(50),
        height - top:getSize().h - heading:getSize().h - u(8) - 2 * pad - 2 * border - bottom)
    top[#top + 1] = FrameContainer:new{
        padding = pad, margin = 0, bordersize = border, radius = u(5),
        VerticalGroup:new{
            align = "left",
            LeftContainer:new{ dimen = Geom:new{ w = text_width, h = heading:getSize().h }, heading },
            span(u(8)),
            ScrollTextWidget:new{
                text = data.summary,
                face = Draw.face(u, Draw.SERIF, 11.5),
                width = text_width,
                height = text_height,
                dialog = self,
            },
        },
    }
    top:resetLayout() -- ya se midió antes de añadir la descripción

    self[1] = FrameContainer:new{
        width = width,
        height = height,
        padding = 0,
        margin = 0,
        bordersize = 0,
        background = Draw.WHITE,
        CenterContainer:new{ dimen = Geom:new{ w = width, h = height }, ignore = "height", top },
    }
end

function Details:onShow()
    UIManager:setDirty(self, "ui")
    return true
end

function Details:onCloseWidget()
    UIManager:setDirty(nil, "ui")
end

function Details:onClose()
    UIManager:close(self)
    return true
end

-- data = { title, fields = { {etiqueta, valor} }, downloads?, genres?, note, summary, cover_path?,
--          actions = { {icon, text, primary?, callback(close)} } }
-- Si la pantalla con portada fallara, se usa un TextViewer con los mismos botones.
-- Devuelve el widget mostrado.
function Details.open(data)
    local widget
    local function close()
        if widget then UIManager:close(widget) end
    end
    local actions, buttons = {}, {}
    for i, action in ipairs(data.actions) do
        local function run() action.callback(close) end
        actions[i] = { icon = action.icon, text = action.text, primary = action.primary, callback = run }
        buttons[i] = { text = action.text, callback = run }
    end
    local view = {}
    for key, value in pairs(data) do view[key] = value end
    view.actions = actions
    local ok, result = pcall(Details.new, Details, { data = view })
    if ok then
        widget = result
    else
        logger.warn("LNReader: pantalla de detalles no disponible", result)
        local lines = { data.title }
        for _i, field in ipairs(data.fields) do lines[#lines + 1] = field[1] .. ": " .. field[2] end
        lines[#lines + 1] = data.downloads
        lines[#lines + 1] = data.genres
        widget = TextViewer:new{
            title = data.title,
            text = table.concat(lines, "\n") .. "\n\n" .. data.summary,
            buttons_table = { buttons },
            add_default_buttons = true,
        }
    end
    UIManager:show(widget)
    return widget
end

-- Deslizar desde arriba abre el menú de KOReader / Zen-os (ver UI.passTopSwipe).
function Details:onGesture(ev)
    if require("lnr/screens/common").passTopSwipe(ev) then return true end
    return InputContainer.onGesture(self, ev)
end

return Details
