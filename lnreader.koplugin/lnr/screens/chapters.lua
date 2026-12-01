-- Pantalla completa de capítulos: resumen, 4 acciones, 10 filas por página y paginación.
-- Si algún capítulo trae volumen, la lista se agrupa: una cabecera por volumen que se pliega.
-- Aquí solo se dibuja: lo que hace cada toque llega desde novel.lua.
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
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Blitbuffer = require("ffi/blitbuffer")
local _ = require("gettext")

local Draw = require("lnr/screens/draw")
local Icons = require("lnr/screens/icons")
local Tappable = require("lnr/screens/tappable")
local UI = require("lnr/screens/common")

local Screen = Device.screen
local SANS, BOLD, SERIF, SERIF_BOLD = Draw.SANS, Draw.BOLD, Draw.SERIF, "NotoSerif-Bold.ttf"
local WHITE, BLACK, GRAY = Draw.WHITE, Draw.BLACK, Blitbuffer.COLOR_DARK_GRAY
local SHADE = Blitbuffer.COLOR_GRAY_E or Blitbuffer.COLOR_LIGHT_GRAY
local text, spaced, box, tap = Draw.text, Draw.spaced, Draw.box, Draw.tap
local span, gap = Draw.span, Draw.gap

local PER_PAGE = 10

-- Marco de trazos, para la acción de borrar.
local Dashed = WidgetContainer:extend{ width = 0, height = 0, line = 1, dash = 6 }

function Dashed:getSize()
    return Geom:new{ w = self.width, h = self.height }
end

function Dashed:paintTo(bb, x, y)
    CenterContainer.paintTo({ dimen = self:getSize(), self[1] }, bb, x, y)
    local line, dash = self.line, self.dash
    for dx = 0, self.width - 1, 2 * dash do
        local length = math.min(dash, self.width - dx)
        bb:paintRect(x + dx, y, length, line, BLACK)
        bb:paintRect(x + dx, y + self.height - line, length, line, BLACK)
    end
    for dy = 0, self.height - 1, 2 * dash do
        local length = math.min(dash, self.height - dy)
        bb:paintRect(x, y + dy, line, length, BLACK)
        bb:paintRect(x + self.width - line, y + dy, line, length, BLACK)
    end
end

local Chapters = InputContainer:extend{
    plugin = nil,
    title = "",
    -- devuelve { rows = { {name, read, opened, ago?, downloaded, volume?} }, saved = bool, current = índice? }
    data = nil,
    actions = nil, -- { open(i), hold(i), volume(first, last, name)?, update(), range(), mark(), delete(), groups()? }
    close_callback = nil, -- volver (flecha atrás)
    covers_fullscreen = true,
}

function Chapters:init()
    -- se abre en la página del capítulo actual (último abierto o primero sin leer)
    self.cache = self.data()
    self.page = nil -- build() lo pone en la página del actual
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    if Device:hasKeys() then
        self.key_events.Back = { { Device.input.group.Back } }
        if Device.input.group.PgFwd then
            self.key_events.NextPage = { { Device.input.group.PgFwd } }
            self.key_events.PreviousPage = { { Device.input.group.PgBack } }
        end
    end
    if Device:isTouchDevice() then
        self.ges_events.Swipe = { GestureRange:new{ ges = "swipe", range = function() return self.dimen end } }
    end
    self:build()
end

local function rule(u, width)
    return LineWidget:new{ dimen = Geom:new{ w = width, h = u(1) }, background = BLACK }
end

function Chapters:header(u, inner)
    local side = u(40)
    local middle = inner - 2 * side
    return HorizontalGroup:new{
        align = "center",
        tap(side, u(46), Icons.new("back", u(24)), function() self:onBack() end),
        CenterContainer:new{
            dimen = Geom:new{ w = middle, h = u(46) },
            VerticalGroup:new{
                align = "center",
                text(u, spaced(_("CAPÍTULOS")), BOLD, 8),
                span(u(2)),
                text(u, self.title, BOLD, 16, { max_width = middle - u(8) }),
            },
        },
        tap(side, u(46), Icons.new("close", u(22)), function() self:onClose() end),
    }
end

local function actionButton(u, width, icon, label, callback, style)
    local height = u(48)
    local primary = style == "primary" and callback
    local color = primary and WHITE or (callback and BLACK or GRAY)
    local content = VerticalGroup:new{
        align = "center",
        Icons.new(icon, u(18), primary, not callback),
        span(u(4)),
        text(u, label, BOLD, 9, { color = color, max_width = width - u(6) }),
    }
    local framed
    if style == "danger" then
        framed = Dashed:new{ width = width, height = height, line = u(1), dash = u(4), content }
    else
        framed = box(width, height, content, {
            border = u(1), radius = u(4), background = primary and BLACK or nil,
        })
    end
    return tap(width, height, framed, callback)
end

-- Una línea de resumen y las cuatro acciones, siempre a la vista.
function Chapters:panel(u, inner, data)
    local offline, read = 0, 0
    for _i, row in ipairs(data.rows) do
        if row.downloaded then offline = offline + 1 end
        if row.read then read = read + 1 end
    end
    local summary = #data.rows .. " " .. _("capítulos") .. " · " .. offline .. " " .. _("descargados")
        .. " · " .. read .. " " .. _("leídos")
    local between = u(5)
    local each = math.floor((inner - 3 * between) / 4)
    local has_rows = #data.rows > 0
    local panel = VerticalGroup:new{
        align = "left",
        LeftContainer:new{ dimen = Geom:new{ w = inner, h = u(16) },
            text(u, summary, SERIF, 9.5, { max_width = inner }) },
        span(u(6)),
    }
    -- manga con varios grupos de traducción: una línea que abre el filtro
    if data.groups and self.actions.groups then
        local h = u(24)
        panel[#panel + 1] = tap(inner, h, box(inner, h,
            LeftContainer:new{ dimen = Geom:new{ w = inner - u(12), h = h },
                text(u, data.groups, BOLD, 9, { max_width = inner - u(12) }) },
            { border = u(1), radius = u(4) }), self.actions.groups)
        panel[#panel + 1] = span(u(6))
    end
    panel[#panel + 1] = HorizontalGroup:new{
            actionButton(u, each, "refresh", _("Actualizar"), data.saved and self.actions.update or nil),
            gap(between),
            actionButton(u, each, "download", _("Descargar"), has_rows and self.actions.range or nil, "primary"),
            gap(between),
            actionButton(u, each, "check", _("Marcar"), data.saved and has_rows and self.actions.mark or nil),
            gap(between),
            actionButton(u, each, "trash", _("Eliminar"), offline > 0 and self.actions.delete or nil, "danger"),
    }
    return panel
end

-- Leído = relleno negro; abierto sin terminar = borde de trazos; sin leer = borde fino.
local function stateBox(u, w, h, label, size, state)
    local content = text(u, label, SERIF_BOLD, size, { color = state == "read" and WHITE or BLACK })
    if state == "opened" then
        return Dashed:new{ width = w, height = h, line = u(1), dash = u(2), content }
    end
    return box(w, h, content, { border = u(1), background = state == "read" and BLACK or nil })
end

local function rowState(row)
    return row.read and "read" or row.opened and "opened" or "unread"
end

local function numberBox(u, side, number, state)
    return stateBox(u, side, side, string.format("%02d", number), number > 999 and 8 or 11, state)
end

local function legend(u, label, number, state)
    return HorizontalGroup:new{
        align = "center",
        stateBox(u, u(17), u(15), number, 7, state),
        gap(u(4)),
        text(u, label, BOLD, 8.5),
    }
end

function Chapters:row(u, inner, height, index, row, indent)
    indent = indent or 0
    local width = inner - indent
    local body = height - u(1)
    local side = math.min(u(25), body - u(4))
    local circle_side = math.min(u(26), body - u(4))
    local words_width = width - side - u(10) - circle_side - u(8)
    local label = row.read and _("LEÍDO") or row.opened and _("ABIERTO") or _("SIN LEER")
    local state = text(u, label, BOLD, 8)
    local where = row.downloaded and _("Descargado") or _("En línea")
    if row.ago then where = row.ago .. " · " .. where end
    local words = VerticalGroup:new{
        align = "left",
        text(u, row.name, BOLD, 11, { max_width = words_width }),
        HorizontalGroup:new{
            state,
            text(u, " · " .. where, SERIF, 8.5,
                { max_width = words_width - state:getSize().w }),
        },
    }
    local circle = box(circle_side, circle_side,
        Icons.new(row.downloaded and "check" or "download", math.floor(circle_side * 0.55)),
        { border = u(1), radius = math.floor(circle_side / 2) })
    local content = HorizontalGroup:new{
        gap(indent),
        VerticalGroup:new{
            align = "left",
            rule(u, width),
            HorizontalGroup:new{
                align = "center",
                numberBox(u, side, index, rowState(row)),
                gap(u(10)),
                LeftContainer:new{ dimen = Geom:new{ w = words_width, h = body }, words },
                gap(u(8)),
                circle,
            },
        },
    }
    return Tappable:new{
        width = inner, height = height, content = content,
        callback = function() self.actions.open(index) end,
        hold_callback = function() self.actions.hold(index) end,
    }
end

-- Volúmenes: tramos seguidos de filas con el mismo volume. Ninguna fila con volume = nil (lista plana).
local function volumeRuns(rows)
    local any = false
    for _i, row in ipairs(rows) do
        if row.volume then any = true break end
    end
    if not any then return nil end
    local runs, run, seen = {}, nil, {}
    for i, row in ipairs(rows) do
        if not run or row.volume ~= run.name then
            local name = row.volume or ""
            seen[name] = (seen[name] or 0) + 1
            -- clave por nombre (sobrevive a "Actualizar"); un nombre repetido más abajo lleva su número
            run = { name = row.volume, first = i, last = i, read = 0, key = name .. "#" .. seen[name] }
            runs[#runs + 1] = run
        end
        run.last = i
        if row.read then run.read = run.read + 1 end
    end
    return runs
end

-- Lo que se pinta, en orden: número = fila de capítulo, tabla = cabecera de volumen.
-- Devuelve también la posición del capítulo actual (o de su cabecera si está plegado).
function Chapters:entries(data)
    local runs = volumeRuns(data.rows)
    self.runs = runs
    local list, current = {}, data.current
    if not runs then
        for i = 1, #data.rows do list[i] = i end
        return list, current
    end
    if not self.open then
        -- al abrir, solo se despliega el volumen del capítulo actual
        self.open = {}
        local run = self:runOf(current or 1)
        if run then self.open[run.key] = true end
    end
    local current_at
    for _i, run in ipairs(runs) do
        list[#list + 1] = run
        if self.open[run.key] then
            for i = run.first, run.last do
                list[#list + 1] = i
                if i == current then current_at = #list end
            end
        elseif current and current >= run.first and current <= run.last then
            current_at = #list
        end
    end
    return list, current_at
end

function Chapters:runOf(index)
    for _i, run in ipairs(self.runs or {}) do
        if index >= run.first and index <= run.last then return run end
    end
end

function Chapters:volumeRow(u, inner, height, run)
    local open = self.open[run.key]
    local count = text(u, run.read .. "/" .. (run.last - run.first + 1) .. " " .. _("leídos"), SERIF, 9)
    local name_width = inner - u(44) - count:getSize().w - u(12)
    local left = HorizontalGroup:new{
        align = "center",
        gap(u(8)),
        Icons.new(open and "chevron-down" or "chevron", u(16), false, false, true),
        gap(u(8)),
        text(u, run.name or _("Sin volumen"), BOLD, 11, { max_width = name_width }),
    }
    local right = HorizontalGroup:new{ count, gap(u(8)) }
    local framed = box(inner, height - u(4), Draw.spread(inner - 2 * u(1), left, right),
        { border = u(1), radius = u(4), background = SHADE })
    return Tappable:new{
        width = inner, height = height,
        content = CenterContainer:new{ dimen = Geom:new{ w = inner, h = height }, framed },
        callback = function() self:toggle(run) end,
        hold_callback = self.actions.volume and function()
            self.actions.volume(run.first, run.last, run.name)
        end or nil,
    }
end

function Chapters:toggle(run)
    self.open[run.key] = not self.open[run.key] or nil
    self:update()
end

-- Plegar todo (si hay alguno abierto) o desplegar todo.
function Chapters:toggleAll()
    local any_open = next(self.open) ~= nil
    self.open = {}
    if not any_open then
        for _i, run in ipairs(self.runs) do self.open[run.key] = true end
    end
    self.page = any_open and 1 or nil
    self:update()
end

-- "Ir al actual": despliega su volumen si hace falta y va a su página.
function Chapters:goToCurrent()
    local run = self.cache.current and self:runOf(self.cache.current)
    if run then self.open[run.key] = true end
    self.page = nil
    self:update()
end

function Chapters:pager(u, inner, pages)
    local side, height = u(38), u(42)
    local function arrow(icon, target, enabled)
        return tap(side, height, Icons.new(icon, u(21), false, not enabled), enabled and function()
            self:goToPage(target)
        end or nil)
    end
    local middle = inner - 4 * side
    local label = HorizontalGroup:new{
        text(u, _("Página") .. " ", SANS, 11),
        text(u, tostring(self.page), BOLD, 11),
        text(u, " " .. _("de") .. " ", SANS, 11),
        text(u, tostring(pages), BOLD, 11),
    }
    -- "Ir al actual" solo si el capítulo actual está en otra página
    local here = self.current_at and math.ceil(self.current_at / PER_PAGE)
    local centre
    if here and here ~= self.page then
        local jump = text(u, _("Ir al actual"), BOLD, 10)
        local jump_width = jump:getSize().w + u(12)
        centre = HorizontalGroup:new{
            align = "center",
            tap(middle - jump_width, height, label, function() self:askPage() end),
            tap(jump_width, height, box(jump_width, u(24), jump, { border = u(1), radius = u(4) }),
                function() self:goToCurrent() end),
        }
    else
        centre = tap(middle, height, label, function() self:askPage() end)
    end
    return HorizontalGroup:new{
        align = "center",
        arrow("first", 1, self.page > 1),
        arrow("back", self.page - 1, self.page > 1),
        centre,
        arrow("chevron", self.page + 1, self.page < pages),
        arrow("last", pages, self.page < pages),
    }
end

-- Leyenda; con volúmenes, a la derecha el botón Plegar/Desplegar todo.
function Chapters:legendLine(u, inner)
    local legends = HorizontalGroup:new{
        align = "center",
        legend(u, _("Leído"), "01", "read"), gap(u(14)),
        legend(u, _("Abierto"), "02", "opened"), gap(u(14)),
        legend(u, _("Sin leer"), "03", "unread"),
    }
    if not self.runs then
        return LeftContainer:new{ dimen = Geom:new{ w = inner, h = u(15) }, legends }
    end
    local label = text(u, next(self.open) and _("Plegar todo") or _("Desplegar todo"), BOLD, 8.5)
    local w, h = label:getSize().w + u(12), u(22)
    local line = Draw.spread(inner, legends,
        tap(w, h, box(w, h, label, { border = u(1), radius = u(4) }), function() self:toggleAll() end))
    line.align = "center"
    return line
end

function Chapters:build()
    -- leer qué hay descargado cuesta una consulta por capítulo: solo al abrir y tras cambios
    self.cache = self.cache or self.data()
    local data = self.cache
    local width, height = self.dimen.w, self.dimen.h
    local u = Draw.scaler(width, height, 449, 612)
    local inner = math.min(width - 2 * u(18), u(420))

    local list, current_at = self:entries(data)
    self.current_at = current_at
    local total = #list
    local pages = math.max(1, math.ceil(total / PER_PAGE))
    self.pages = pages
    self.page = self.page or (current_at and math.ceil(current_at / PER_PAGE)) or 1
    self.page = math.max(1, math.min(self.page, pages))
    local first = (self.page - 1) * PER_PAGE + 1
    local last = math.min(self.page * PER_PAGE, total)

    local head = {
        span(u(6)),
        self:header(u, inner),
        span(u(5)),
        rule(u, inner),
        span(u(10)),
        self:panel(u, inner, data),
        span(u(10)),
        self:legendLine(u, inner),
        span(u(6)),
    }
    if total == 0 then
        head[#head + 1] = CenterContainer:new{ dimen = Geom:new{ w = inner, h = u(30) },
            text(u, _("No hay capítulos"), BOLD, 10) }
    end
    local foot = {
        rule(u, inner),
        self:pager(u, inner, pages),
        span(u(4)),
    }

    local used = 0
    for _i, part in ipairs(head) do used = used + part:getSize().h end
    for _i, part in ipairs(foot) do used = used + part:getSize().h end
    -- siempre 10 por página: con el panel abierto las filas se estrechan un poco
    local list_height = math.max(0, height - used)
    local row_height = math.max(u(24), math.min(u(36), math.floor(list_height / PER_PAGE)))

    local column = VerticalGroup:new{ align = "center" }
    for _i, part in ipairs(head) do column[#column + 1] = part end
    for k = first, last do
        local entry = list[k]
        if type(entry) == "table" then
            column[#column + 1] = self:volumeRow(u, inner, row_height, entry)
        else
            column[#column + 1] = self:row(u, inner, row_height, entry, data.rows[entry],
                self.runs and u(14) or 0)
        end
    end
    column[#column + 1] = span(math.max(0, list_height - row_height * math.max(0, last - first + 1)))
    for _i, part in ipairs(foot) do column[#column + 1] = part end

    self[1] = FrameContainer:new{
        width = width, height = height, padding = 0, margin = 0, bordersize = 0, background = WHITE,
        CenterContainer:new{ dimen = Geom:new{ w = width, h = height }, ignore = "height", column },
    }
end

-- Los datos cambiaron (descarga, borrado, actualización): volver a leerlos.
function Chapters:reload()
    self.cache = nil
    self:update()
end

-- Redibuja (cambio de página o de panel) sin perder la página.
function Chapters:update()
    self:build()
    if UIManager:isWidgetShown(self) then UIManager:setDirty(self, "ui") end
end

function Chapters:goToPage(page)
    page = math.max(1, math.min(page, self.pages))
    if page == self.page then return end
    self.page = page
    self:update()
end

function Chapters:askPage()
    UI.ask(self.plugin, _("Ir a la página") .. " (1-" .. self.pages .. ")", "", function(input)
        local page = tonumber(input)
        if not page or page % 1 ~= 0 or page < 1 or page > self.pages then
            return UI.notify(self.plugin, _("Página no válida"))
        end
        self:goToPage(page)
    end)
end

function Chapters:onSwipe(_arg, ges)
    if ges.direction == "west" then
        self:goToPage(self.page + 1)
    elseif ges.direction == "east" then
        self:goToPage(self.page - 1)
    end
    return true
end

function Chapters:onNextPage()
    self:goToPage(self.page + 1)
    return true
end

function Chapters:onPreviousPage()
    self:goToPage(self.page - 1)
    return true
end

function Chapters:onShow()
    UIManager:setDirty(self, "ui")
    return true
end

function Chapters:onCloseWidget()
    UIManager:setDirty(nil, "ui")
end

function Chapters:onScreenResize()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self:update()
end

local function dismiss(self)
    UIManager:close(self)
    UI.forget(self.plugin, self)
end

-- Flecha atrás: vuelve a los detalles.
function Chapters:onBack()
    local back = self.close_callback
    dismiss(self)
    if back then back() end
    return true
end

-- X: cierra los capítulos sin volver a los detalles.
function Chapters:onClose()
    dismiss(self)
    if self.on_exit then self.on_exit() end
    return true
end

-- Deslizar desde arriba abre el menú de KOReader / Zen-os (ver UI.passTopSwipe).
function Chapters:onGesture(ev)
    if require("lnr/screens/common").passTopSwipe(ev) then return true end
    return InputContainer.onGesture(self, ev)
end

return Chapters
