-- Piezas de dibujo compartidas por las pantallas propias (inicio y detalles).
local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local ImageWidget = require("ui/widget/imagewidget")
local RenderImage = require("ui/renderimage")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local VerticalSpan = require("ui/widget/verticalspan")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local _ = require("gettext")

local Settings = require("lnr/data/settings")
local Tappable = require("lnr/screens/tappable")

local Screen = Device.screen

local Draw = {
    SANS = "cfont", BOLD = "tfont", SERIF = "NotoSerif-Regular.ttf",
    WHITE = Blitbuffer.COLOR_WHITE, BLACK = Blitbuffer.COLOR_BLACK,
}

-- Convierte medidas del diseño original (de base_w x base_h) a las de la pantalla.
function Draw.scaler(width, height, base_w, base_h)
    local factor = math.min(width / base_w, height / base_h)
    return function(n) return math.max(1, math.floor(n * factor + 0.5)) end
end

function Draw.face(u, font, size)
    -- Font:getFace vuelve a escalar el tamaño: aquí se compensa
    return Font:getFace(font, u(size) * 1000 / Screen:scaleBySize(1000))
end

function Draw.text(u, value, font, size, options)
    options = options or {}
    return TextWidget:new{
        text = value, face = Draw.face(u, font, size), fgcolor = options.color or Draw.BLACK,
        bold = options.bold, max_width = options.max_width,
    }
end

-- Letras separadas, como en los rótulos en mayúsculas del diseño.
function Draw.spaced(value)
    return (value:gsub("[%z\1-\127\194-\244][\128-\191]*", "%0\226\128\138"))
end

function Draw.box(width, height, content, options)
    options = options or {}
    local border = options.border or 0
    return FrameContainer:new{
        padding = 0, margin = 0, bordersize = border, radius = options.radius,
        background = options.background, color = options.color,
        CenterContainer:new{ dimen = Geom:new{ w = width - 2 * border, h = height - 2 * border }, content },
    }
end

function Draw.tap(width, height, content, callback)
    return Tappable:new{ width = width, height = height, content = content, callback = callback }
end

-- "left" pegado a la izquierda y "right" a la derecha dentro de un ancho fijo.
function Draw.spread(width, left, right)
    return HorizontalGroup:new{
        left, HorizontalSpan:new{ width = math.max(0, width - left:getSize().w - right:getSize().w) }, right,
    }
end

function Draw.span(n) return VerticalSpan:new{ width = n } end
function Draw.gap(n) return HorizontalSpan:new{ width = n } end

-- Portada reducida para caber en el hueco sin deformar. Si el archivo cambia, se vuelve a leer.
-- cache = { kept = N }: guarda las N últimas (la más reciente al final: { key, bb }).
function Draw.coverImage(path, width, height, cache)
    local info = lfs.attributes(path) or {}
    local key = table.concat({ path, tostring(info.modification), tostring(info.size), width, height }, "|")
    for i, cover in ipairs(cache) do
        if cover.key == key then
            table.insert(cache, table.remove(cache, i))
            return cover.bb
        end
    end
    local bb = assert(RenderImage:renderImageFile(path, false), "imagen no válida")
    local factor = math.min(width / bb:getWidth(), height / bb:getHeight())
    bb = RenderImage:scaleBlitBuffer(bb,
        math.max(1, math.floor(bb:getWidth() * factor)), math.max(1, math.floor(bb:getHeight() * factor)), true)
    cache[#cache + 1] = { key = key, bb = bb }
    if #cache > cache.kept then table.remove(cache, 1) end
    return bb
end

local covers = { kept = 3 }

-- Portada con marco fino (inicio y detalles). Sin archivo o si no se puede leer: "Sin portada".
function Draw.cover(path, width, height, fallback)
    local border = Size.border.thin
    local inner = Geom:new{ w = width - 2 * border, h = height - 2 * border }
    local content
    if Settings.covers_on and path and lfs.attributes(path, "mode") == "file" then
        local ok, err = pcall(function()
            content = ImageWidget:new{
                image = Draw.coverImage(path, inner.w, inner.h, covers),
                image_disposable = false, -- se queda en la caché de arriba
            }
            content:getSize()
        end)
        if not ok then
            content = nil
            logger.warn("LNReader: no se pudo mostrar la portada", err)
        end
    end
    content = content or TextBoxWidget:new{
        text = fallback or _("Sin portada"),
        face = Font:getFace("smallinfofont"),
        width = inner.w - 2 * Size.padding.small,
        alignment = "center",
    }
    return FrameContainer:new{
        padding = 0, margin = 0, bordersize = border,
        CenterContainer:new{ dimen = inner, content },
    }
end

return Draw
