-- Visor de novelas a pantalla completa (biblioteca, búsqueda, populares): cuadrícula o
-- lista, con el aspecto de las pantallas nuevas. Las portadas se descargan de una en una
-- sin bloquear los toques.
local CenterContainer = require("ui/widget/container/centercontainer")
local DataStorage = require("datastorage")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local ImageWidget = require("ui/widget/imagewidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local NetworkMgr = require("ui/network/manager")
local RenderImage = require("ui/renderimage")
local TextBoxWidget = require("ui/widget/textboxwidget")
local Trapper = require("ui/trapper")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local Blitbuffer = require("ffi/blitbuffer")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local md5 = require("ffi/sha2").md5
local _ = require("gettext")

local Cover = require("lnr/data/cover")
local Draw = require("lnr/screens/draw")
local Icons = require("lnr/screens/icons")
local Library = require("lnr/data/library")
local Tappable = require("lnr/screens/tappable")

local Screen = Device.screen
local SANS, BOLD, SERIF = Draw.SANS, Draw.BOLD, Draw.SERIF
local WHITE, BLACK, GRAY = Draw.WHITE, Draw.BLACK, Blitbuffer.COLOR_DARK_GRAY
local text, spaced, box, tap = Draw.text, Draw.spaced, Draw.box, Draw.tap
local span, gap, spread = Draw.span, Draw.gap, Draw.spread

-- Portadas ya reducidas, para volver a una página sin decodificar otra vez (unas dos páginas).
local COVERS_KEPT = 20
local covers = {} -- la más reciente al final: { key, bb }

local function coverImage(path, width, height)
    local info = lfs.attributes(path) or {}
    local key = table.concat({ path, tostring(info.modification), tostring(info.size), width, height }, "|")
    for i, cover in ipairs(covers) do
        if cover.key == key then
            table.insert(covers, table.remove(covers, i))
            return cover.bb
        end
    end
    local bb = assert(RenderImage:renderImageFile(path, false), "imagen no válida")
    local factor = math.min(width / bb:getWidth(), height / bb:getHeight())
    bb = RenderImage:scaleBlitBuffer(bb,
        math.max(1, math.floor(bb:getWidth() * factor)), math.max(1, math.floor(bb:getHeight() * factor)), true)
    covers[#covers + 1] = { key = key, bb = bb }
    if #covers > COVERS_KEPT then table.remove(covers, 1) end
    return bb
end

-- Portada con marco fino; si no hay o no se puede leer, un recuadro con el icono de libros.
local function coverBox(u, path, width, height)
    local border = u(1)
    local inner_w, inner_h = width - 2 * border, height - 2 * border
    local content
    if path then
        local ok, err = pcall(function()
            content = ImageWidget:new{ image = coverImage(path, inner_w, inner_h), image_disposable = false }
            content:getSize()
        end)
        if not ok then
            content = nil
            logger.warn("LNReader: portada ilegible", path, err)
        end
    end
    content = content or Icons.new("library", math.min(u(24), math.floor(inner_w / 2)), false, true)
    return FrameContainer:new{
        padding = 0, margin = 0, bordersize = border, color = BLACK, background = WHITE,
        CenterContainer:new{ dimen = Geom:new{ w = inner_w, h = inner_h }, content },
    }
end

local function coverCacheDir()
    return DataStorage:getFullDataDir() .. "/cache/lnreader/covers/list"
end

local function rule(u, width)
    return LineWidget:new{ dimen = Geom:new{ w = width, h = u(1) }, background = BLACK }
end

-- Insignia: capítulos descargados y leídos (con iconos), o el texto de siempre.
local function badgeRow(u, item, max_width, with_time)
    local counts = item.counts
    if counts then
        local row = HorizontalGroup:new{ align = "center" }
        if item.finished then -- serie marcada como terminada
            local label = text(u, "FIN", BOLD, 7.5, { color = WHITE })
            local size = label:getSize()
            row[#row + 1] = box(size.w + u(6), size.h + u(2), label, { radius = u(2), background = BLACK })
            row[#row + 1] = gap(u(6))
        end
        row[#row + 1] = Icons.new("download", u(10))
        row[#row + 1] = gap(u(2))
        row[#row + 1] = text(u, tostring(counts.downloaded), BOLD, 8.5)
        if counts.read > 0 then
            row[#row + 1] = gap(u(8))
            row[#row + 1] = Icons.new("check", u(10))
            row[#row + 1] = gap(u(2))
            row[#row + 1] = text(u, tostring(counts.read), BOLD, 8.5)
        end
        if with_time and counts.ago then -- solo en la vista de lista: en la cuadrícula no cabe
            local used = row:getSize().w
            row[#row + 1] = text(u, "  · " .. counts.ago, SANS, 8.5,
                { max_width = math.max(u(10), max_width - used) })
            row:resetLayout() -- se midió antes de añadir
        end
        return row
    end
    if item.badge then return text(u, item.badge, BOLD, 8.5, { max_width = max_width }) end
end

-- items: { title, badge?, counts? = {downloaded, read, ago?}, cover_path?, cover_url?, headers?, key?,
--          kind? ("manga"/"novel"), callback, hold_callback? }
local Browser = InputContainer:extend{
    plugin = nil,
    kicker = nil,          -- rótulo pequeño sobre el título (BIBLIOTECA, POPULARES…)
    action = nil,          -- botón extra a la derecha: { icon, callback }, o una lista de ellos
    title = "",
    title_callback = nil,  -- function(browser): el título se puede tocar (con flecha ▾), p. ej. cambiar fuente
    items = nil,
    view = "grid",
    load_more = nil,       -- function(browser): trae la página siguiente de la fuente
    on_view_change = nil,  -- function(view)
    tabs = nil,            -- pestañas por tipo: { { id = "all"|"novel"|"manga", label } }, solo si hay de dos tipos
    tab = "all",
    on_tab_change = nil,   -- function(id)
    noun = nil,            -- { "título", "títulos" } para el recuento (por defecto novela/novelas)
    refine = nil,          -- { match? = fn(item) -> bool, order? = fn(a, b), note? } tras la pestaña (biblioteca)
    close_callback = nil,
    on_closed = nil,
    covers_fullscreen = true,
}

function Browser:init()
    self.all_items = self.items or {}
    self:filter()
    self.page = 1
    self.failed = {}
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
        if Device.input.group.PgFwd then
            self.key_events.NextPage = { { Device.input.group.PgFwd } }
            self.key_events.PrevPage = { { Device.input.group.PgBack } }
        end
    end
    if Device:isTouchDevice() then
        self.ges_events.Swipe = { GestureRange:new{ ges = "swipe", range = function() return self.dimen end } }
    end
    self.cover_step = function() self:loadNextCover() end
    self:build()
end

function Browser:layout()
    local portrait = self.dimen.h >= self.dimen.w
    if self.view == "list" then return 1, portrait and 6 or 4 end
    if portrait then return 3, 3 end
    return 5, 2
end

-- Pestaña activa, o nil si no hay pestañas (o todo es del mismo tipo).
function Browser:shownTab()
    if not self.tabs then return nil end
    local kinds, count = {}, 0
    for _i, item in ipairs(self.all_items) do
        if item.kind and not kinds[item.kind] then kinds[item.kind] = true; count = count + 1 end
    end
    if count < 2 then return nil end
    for _i, tab in ipairs(self.tabs) do
        if tab.id == self.tab then return tab.id end
    end
    return self.tabs[1].id
end

-- Sin pestaña (o "all") ni refine, items es la misma tabla que all_items: append sigue funcionando.
function Browser:filter()
    local tab = self:shownTab()
    if tab == "all" then tab = nil end
    local refine = self.refine
    if not tab and not refine then
        self.items = self.all_items
        return
    end
    local match = refine and refine.match
    local items = {}
    for _i, item in ipairs(self.all_items) do
        if (not tab or item.kind == tab) and (not match or match(item)) then items[#items + 1] = item end
    end
    if refine and refine.order then table.sort(items, refine.order) end
    self.items = items
end

-- Cambia orden y filtro (biblioteca): vuelve a la página 1 y repinta una vez.
function Browser:setRefine(refine)
    self.refine = refine
    self.page = 1
    self:filter()
    self:refresh()
end

function Browser:setTab(id)
    if id == self:shownTab() then return end
    self.tab = id
    self.page = 1
    self:filter()
    if self.on_tab_change then self.on_tab_change(id) end
    self:refresh()
end

-- Fila de pestañas: la elegida en negro.
function Browser:tabRow(u, inner)
    local current = self:shownTab()
    local count = #self.tabs
    local tab_gap, height = u(6), u(30)
    local width = math.floor((inner - (count - 1) * tab_gap) / count)
    local row = HorizontalGroup:new{ align = "center" }
    for i, tab in ipairs(self.tabs) do
        local on = tab.id == current
        if i > 1 then row[#row + 1] = gap(tab_gap) end
        local label = text(u, tab.label, BOLD, 11, { color = on and WHITE or BLACK, max_width = width - u(8) })
        local id = tab.id
        row[#row + 1] = tap(width, height,
            box(width, height, label, { border = u(1), radius = u(4), background = on and BLACK or WHITE }),
            function() self:setTab(id) end)
    end
    return row
end

function Browser:pageCount()
    local cols, rows = self:layout()
    return math.max(1, math.ceil(#self.items / (cols * rows)))
end

-- Título en dos líneas como máximo, con puntos suspensivos.
-- fixed = true: siempre alto de dos líneas (cuadrícula, para que todo quede alineado).
function Browser:titleBox(u, value, width, size, alignment, fixed)
    local face = Draw.face(u, BOLD, size)
    local box_ = TextBoxWidget:new{ text = value, face = face, width = width, alignment = alignment }
    local lines = box_:getSize().h
    local line = box_.line_height_px or math.floor(lines / math.max(1, #(box_.vertical_string_list or { 1 })))
    if not fixed and lines <= 2 * line + 1 then return box_ end
    box_:free()
    return TextBoxWidget:new{
        text = value, face = face, width = width, alignment = alignment,
        height = 2 * line, height_overflow_show_ellipsis = true,
    }
end

function Browser:itemContent(item, width, height)
    local u = self.u
    if item.cover_url and not item.cover_path then
        item.cover_path = Cover.cached(coverCacheDir(), md5(item.cover_url))
    end
    if self.view == "list" then
        local body = height - u(1)
        local cover_h = body - 2 * u(6)
        local cover_w = math.floor(cover_h / 1.45)
        local words_w = width - cover_w - u(12) - u(16) - u(4)
        local words = VerticalGroup:new{ align = "left", self:titleBox(u, item.title, words_w, 11.5, "left") }
        local badge = badgeRow(u, item, words_w, true)
        if badge then
            words[#words + 1] = span(u(4))
            words[#words + 1] = badge
        end
        return VerticalGroup:new{
            align = "left",
            rule(u, width),
            HorizontalGroup:new{
                align = "center",
                coverBox(u, item.cover_path, cover_w, cover_h),
                gap(u(12)),
                LeftContainer:new{ dimen = Geom:new{ w = words_w, h = body }, words },
                gap(u(4)),
                Icons.new("chevron", u(16)),
            },
        }
    end
    local title = self:titleBox(u, item.title, width, 9.5, "center", true)
    local badge_h = u(12)
    local cover_h = height - u(5) - title:getSize().h - u(3) - badge_h
    local cover_w = math.min(width, math.floor(cover_h / 1.45))
    cover_h = math.min(cover_h, math.floor(cover_w * 1.45))
    return VerticalGroup:new{
        align = "center",
        coverBox(u, item.cover_path, cover_w, cover_h),
        span(u(5)),
        title,
        span(u(3)),
        CenterContainer:new{ dimen = Geom:new{ w = width, h = badge_h }, badgeRow(u, item, width) or span(1) },
    }
end

function Browser:header(u, inner)
    -- con botones extra, ambos lados se ensanchan para que el título siga centrado
    local actions = self.action and (self.action[1] and self.action or { self.action }) or {}
    local side = u(40) * (1 + #actions)
    local middle = inner - 2 * side
    local words = VerticalGroup:new{ align = "center" }
    if self.kicker then
        words[#words + 1] = text(u, spaced(self.kicker), BOLD, 8)
        words[#words + 1] = span(u(2))
    end
    if self.title_callback then
        local arrow = u(12)
        words[#words + 1] = tap(middle, u(26), HorizontalGroup:new{
            align = "center",
            text(u, self.title, BOLD, 16, { max_width = middle - arrow - u(16) }),
            gap(u(6)),
            Icons.new("chevron-down", arrow),
        }, function() self.title_callback(self) end)
    else
        words[#words + 1] = text(u, self.title, BOLD, 16, { max_width = middle - u(8) })
    end
    -- el icono muestra la vista a la que se cambia
    local other = self.view == "grid" and "list" or "grid"
    local toggle = tap(u(40), u(46), Icons.new(other, u(22)), function() self:toggleView() end)
    local left = tap(u(40), u(46), Icons.new("back", u(24)), function() self:onClose() end)
    local right = toggle
    if #actions > 0 then
        left = HorizontalGroup:new{ align = "center", left, gap(side - u(40)) }
        right = HorizontalGroup:new{ align = "center" }
        for _i, action in ipairs(actions) do
            right[#right + 1] = tap(u(40), u(46), Icons.new(action.icon, u(22)), function() action.callback() end)
        end
        right[#right + 1] = toggle
    end
    return HorizontalGroup:new{
        align = "center",
        left,
        CenterContainer:new{ dimen = Geom:new{ w = middle, h = u(46) }, words },
        right,
    }
end

function Browser:pager(u, inner, pages)
    local side, height = u(38), u(42)
    local more = self.load_more ~= nil
    local function arrow(icon, enabled, action)
        return tap(side, height, Icons.new(icon, u(21), false, not enabled), enabled and action or nil)
    end
    local label = HorizontalGroup:new{
        text(u, _("Página") .. " ", SANS, 11.5),
        text(u, tostring(self.page), BOLD, 11.5),
        text(u, " " .. _("de") .. " ", SANS, 11.5),
        text(u, pages .. (more and "+" or ""), BOLD, 11.5),
    }
    return HorizontalGroup:new{
        align = "center",
        arrow("first", self.page > 1, function() self:goToPage(1) end),
        arrow("back", self.page > 1, function() self:onPrevPage() end),
        tap(inner - 4 * side, height, label, self.plugin and pages > 1 and function() self:askPage() end or nil),
        arrow("chevron", self.page < pages or more, function() self:onNextPage() end),
        arrow("last", self.page < pages, function() self:goToPage(pages) end),
    }
end

function Browser:build()
    local width, height = self.dimen.w, self.dimen.h
    local u = Draw.scaler(width, height, 449, 612)
    self.u = u
    local inner = math.min(width - 2 * u(18), u(420))
    local pages = self:pageCount()
    self.page = math.min(math.max(self.page, 1), pages)
    local cols, rows = self:layout()
    local per_page = cols * rows
    local total = #self.items
    local first = (self.page - 1) * per_page
    local last = math.min(first + per_page, total)
    local range = total > 0 and ((first + 1) .. "–" .. last) or "0"

    local noun = self.noun or { _("novela"), _("novelas") }
    local count = total .. " " .. (total == 1 and noun[1] or noun[2])
    local note = self.refine and self.refine.note
    if note then count = count .. " · " .. note end
    local head = {
        span(u(6)),
        self:header(u, inner),
        span(u(5)),
        rule(u, inner),
        span(u(8)),
    }
    if self:shownTab() then
        head[#head + 1] = self:tabRow(u, inner)
        head[#head + 1] = span(u(8))
    end
    for _i, part in ipairs{
        spread(inner, text(u, count, BOLD, 12, { max_width = inner - u(80) }),
            text(u, range .. " " .. _("de") .. " " .. total .. (self.load_more and "+" or ""), SERIF, 9)),
        span(u(8)),
    } do head[#head + 1] = part end
    local foot = { rule(u, inner), self:pager(u, inner, pages), span(u(4)) }
    local used = 0
    for _i, part in ipairs(head) do used = used + part:getSize().h end
    for _i, part in ipairs(foot) do used = used + part:getSize().h end
    local body_h = math.max(u(40), height - used)

    local body = VerticalGroup:new{ align = "left" }
    self.cells = {}
    if total == 0 then
        body[1] = CenterContainer:new{ dimen = Geom:new{ w = inner, h = body_h }, text(u, note and _("Ninguno con este filtro") or (_("No hay") .. " " .. noun[2]), BOLD, 12) }
    elseif self.view == "list" then
        local row_h = math.floor(body_h / rows)
        for i = first + 1, last do
            local item = self.items[i]
            local cell = Tappable:new{
                width = inner, height = row_h, content = self:itemContent(item, inner, row_h),
                callback = item.callback, hold_callback = item.hold_callback,
            }
            self.cells[#self.cells + 1] = { widget = cell, item = item }
            body[#body + 1] = cell
        end
        -- con la página llena, la línea del pie ya cierra la última fila
        if last - first < rows then body[#body + 1] = rule(u, inner) end
    else
        local col_gap, row_gap = u(10), u(8)
        local cell_w = math.floor((inner - (cols - 1) * col_gap) / cols)
        local cell_h = math.floor((body_h - (rows - 1) * row_gap) / rows)
        for r = 1, rows do
            local row = HorizontalGroup:new{ align = "top" }
            for c = 1, cols do
                local item = self.items[first + (r - 1) * cols + c]
                if item then
                    if c > 1 then row[#row + 1] = gap(col_gap) end
                    local cell = Tappable:new{
                        width = cell_w, height = cell_h, content = self:itemContent(item, cell_w, cell_h),
                        callback = item.callback, hold_callback = item.hold_callback,
                    }
                    self.cells[#self.cells + 1] = { widget = cell, item = item }
                    row[#row + 1] = cell
                end
            end
            if #row > 0 then
                if r > 1 then body[#body + 1] = span(row_gap) end
                body[#body + 1] = row
            end
        end
    end

    local column = VerticalGroup:new{ align = "center" }
    for _i, part in ipairs(head) do column[#column + 1] = part end
    -- alto fijo: el pie queda siempre abajo aunque la página no esté llena
    column[#column + 1] = body
    column[#column + 1] = span(math.max(0, body_h - body:getSize().h))
    for _i, part in ipairs(foot) do column[#column + 1] = part end

    local old = self[1]
    self[1] = FrameContainer:new{
        width = width, height = height, padding = 0, margin = 0, bordersize = 0, background = WHITE,
        CenterContainer:new{ dimen = Geom:new{ w = width, h = height }, ignore = "height", column },
    }
    if old then old:free() end
end

function Browser:goToPage(page)
    page = math.max(1, math.min(page, self:pageCount()))
    if page == self.page then return end
    self.page = page
    self:refresh()
end

function Browser:askPage()
    local pages = self:pageCount()
    local UI = require("lnr/screens/common")
    UI.ask(self.plugin, _("Ir a la página") .. " (1-" .. pages .. ")", "", function(input)
        local page = tonumber(input)
        if not page or page % 1 ~= 0 or page < 1 or page > pages then
            return UI.notify(self.plugin, _("Página no válida"))
        end
        self:goToPage(page)
    end)
end

function Browser:refresh()
    self:build()
    UIManager:setDirty(self, "ui")
    self:scheduleCovers()
end

function Browser:setItems(items)
    self.all_items = items
    self:filter()
    self:refresh()
end

-- Añade resultados de la página siguiente. Devuelve cuántos eran nuevos.
function Browser:append(items)
    local seen, added = {}, 0
    for _i, item in ipairs(self.all_items) do seen[item.key or item] = true end
    for _i, item in ipairs(items) do
        if not seen[item.key or item] then
            self.all_items[#self.all_items + 1] = item
            added = added + 1
        end
    end
    self:filter()
    if added > 0 and not self.closed then
        self.page = math.min(self.page + 1, self:pageCount())
        self:refresh()
    end
    return added
end

function Browser:noMore()
    self.load_more = nil
    if not self.closed then self:refresh() end
end

function Browser:toggleView()
    local cols, rows = self:layout()
    local first = (self.page - 1) * cols * rows
    self.view = self.view == "grid" and "list" or "grid"
    cols, rows = self:layout()
    self.page = math.floor(first / (cols * rows)) + 1
    if self.on_view_change then self.on_view_change(self.view) end
    self:refresh()
end

function Browser:onNextPage()
    if self.page < self:pageCount() then
        self.page = self.page + 1
        self:refresh()
    elseif self.load_more then
        self.load_more(self)
    end
    return true
end

function Browser:onPrevPage()
    if self.page > 1 then
        self.page = self.page - 1
        self:refresh()
    end
    return true
end

function Browser:onSwipe(_arg, ges)
    if ges.direction == "west" then return self:onNextPage() end
    if ges.direction == "east" then return self:onPrevPage() end
    if ges.direction == "south" then return self:onClose() end
end

-- Portadas: una por paso, cada una en un subproceso. Un toque interrumpe la descarga
-- (y se procesa normalmente); se reanuda cuando el visor vuelve a estar al frente.
function Browser:scheduleCovers(delay)
    UIManager:unschedule(self.cover_step)
    if not self.closed then UIManager:scheduleIn(delay or 0.3, self.cover_step) end
end

function Browser:loadNextCover()
    if self.closed or self.loading then return end
    local cell
    for _i, c in ipairs(self.cells) do
        local item = c.item
        if item.cover_url and item.cover_url ~= "" and not item.cover_path and not self.failed[item.cover_url] then
            cell = c
            break
        end
    end
    if not cell or not NetworkMgr:isConnected() then return end
    if UIManager:getTopmostVisibleWidget() ~= self then return self:scheduleCovers(1) end

    local url, headers, dir = cell.item.cover_url, cell.item.headers, coverCacheDir()
    Trapper:wrap(function()
        self.loading = true
        local completed, path = Trapper:dismissableRunInSubprocess(function()
            local data = Cover.download(url, headers)
            return data and Cover.write(dir, md5(url), data, Library.writeFile) or ""
        end, nil, true)
        self.loading = false
        if self.closed then return end
        if not completed then return self:scheduleCovers(1.5) end
        if path and path ~= "" then
            cell.item.cover_path = path
            -- la página pudo cambiar mientras tanto: solo se repinta si la celda sigue visible
            for _i, c in ipairs(self.cells) do
                if c.item == cell.item then
                    local w = c.widget
                    w:setContent(self:itemContent(c.item, w.width, w.height))
                    if UIManager:getTopmostVisibleWidget() == self then
                        UIManager:setDirty(self, "ui", w.dimen)
                    end
                end
            end
        else
            self.failed[url] = true
        end
        self:scheduleCovers(0.1)
    end)
end

function Browser:onShow()
    UIManager:setDirty(self, "ui")
    self:scheduleCovers()
    return true
end

function Browser:onScreenResize()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self:refresh()
end

function Browser:onCloseWidget()
    self.closed = true
    UIManager:unschedule(self.cover_step)
    UIManager:setDirty(nil, "ui")
end

function Browser:onClose()
    UIManager:close(self)
    if self.on_closed then self.on_closed(self) end
    if self.close_callback then self.close_callback() end
    return true
end

-- Deslizar desde arriba abre el menú de KOReader / Zen-os (ver UI.passTopSwipe).
function Browser:onGesture(ev)
    if require("lnr/screens/common").passTopSwipe(ev) then return true end
    return InputContainer.onGesture(self, ev)
end

return Browser
