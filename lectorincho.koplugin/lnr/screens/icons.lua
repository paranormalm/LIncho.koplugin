-- Iconos propios (carpeta icons/, trazos tomados del diseño original).
local ImageWidget = require("ui/widget/imagewidget")
local TextWidget = require("ui/widget/textwidget")
local Font = require("ui/font")
local Blitbuffer = require("ffi/blitbuffer")
local logger = require("logger")

local DIR = debug.getinfo(1, "S").source:match("^@(.*)lnr/screens/icons%.lua$") or ""

local Icons = {}

-- Icono negro sobre blanco; con inverted = true, blanco sobre negro.
-- Si el archivo no se puede dibujar, queda un punto en su lugar.
-- alpha: fondo transparente (para iconos sobre gris).
function Icons.new(name, size, inverted, dim, alpha)
    local widget
    local ok, err = pcall(function()
        widget = ImageWidget:new{
            file = DIR .. "icons/" .. name .. ".svg",
            width = size, height = size, -- sin scale_factor: la caché distingue tamaños
            is_icon = true, invert = inverted or nil, dim = dim or nil, alpha = alpha or nil,
        }
        widget:getSize()
    end)
    if ok then return widget end
    logger.warn("LNReader: icono no disponible", name, err)
    return TextWidget:new{
        text = "•", face = Font:getFace("cfont", 20),
        fgcolor = inverted and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK,
    }
end

-- Foto (logo): grises suavizados y colores reales en modo noche (no es un icono blanco y negro).
function Icons.photo(name, size)
    local ok, widget = pcall(function()
        local w = ImageWidget:new{
            file = DIR .. "icons/" .. name .. ".svg",
            width = size, height = size, alpha = true,
        }
        w:getSize()
        return w
    end)
    if ok then return widget end
    logger.warn("LNReader: logo no disponible", name, widget)
    return Icons.new("library", size)
end

-- Copia el icono de atajo (icons/lectorincho.svg) a la carpeta icons de KOReader, para que
-- Zen-os lo ofrezca en su selector. No pisa una copia que ya exista (el usuario pudo cambiarla).
function Icons.installShortcutIcon()
    local ok, err = pcall(function()
        local lfs = require("libs/libkoreader-lfs")
        local dir = require("datastorage"):getFullDataDir() .. "/icons"
        local target = dir .. "/lectorincho.svg"
        if lfs.attributes(target, "mode") then return end
        if lfs.attributes(dir, "mode") ~= "directory" then lfs.mkdir(dir) end
        local src = io.open(DIR .. "icons/lectorincho.svg", "rb")
        if not src then return end
        local data = src:read("*a"); src:close()
        local out = io.open(target, "wb")
        if out then out:write(data); out:close() end
    end)
    if not ok then logger.warn("LNReader: no se pudo copiar el icono de atajo", err) end
end

return Icons
