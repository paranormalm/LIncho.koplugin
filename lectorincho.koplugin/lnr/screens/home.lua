-- Pantalla de inicio: "Continuar leyendo" con portada, búsqueda (Novelas/Manga, filtro de fuentes) y accesos.
local Blitbuffer = require("ffi/blitbuffer")
local ButtonDialog = require("ui/widget/buttondialog")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Draw = require("lnr/screens/draw")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local LineWidget = require("ui/widget/linewidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local logger = require("logger")
local _ = require("gettext")

local Icons = require("lnr/screens/icons")
local Library = require("lnr/data/library")
local Menu = require("lnr/screens/menu")
local Online = require("lnr/screens/online")
local Progress = require("lnr/data/progress")
local Shelf = require("lnr/screens/shelf")
local Settings = require("lnr/data/settings")
local UI = require("lnr/screens/common")
local VERSION = require("lnr/version")
local sources = require("sources/init")
local Sites = require("lnr/data/sites")

local Screen = Device.screen

local Home = InputContainer:extend{
    plugin = nil,
    close_callback = nil,
    covers_fullscreen = true,
}

local function activeSource(plugin)
    local source = sources.get(plugin.settings:readSetting("active_source"))
    if source and Sites.enabled(source.id) then return source end
    return Sites.enabledList(sources)[1] or sources[1] -- the saved choice was turned off
end

-- Opciones: las mismas entradas que el menú de KOReader, en cuadros de botones.
-- reopen: shows the parent box ("‹ Volver" row on top). name: short label for the child titles
-- ("Configuración › Manga"); defaults to title.
local function showChoices(title, items, reopen, name)
    name = name or title
    local dialog
    local buttons = {}
    local has_help = false
    if reopen then
        buttons[1] = { { text = "‹ " .. _("Volver"), callback = function()
            UIManager:close(dialog)
            reopen()
        end } }
    end
    for _i, item in ipairs(items) do
        local checked = item.checked_func and item.checked_func()
        if item.heading then -- rótulo de grupo: botón apagado
            buttons[#buttons + 1] = { { text = item.text, enabled = false, callback = function() end } }
        else
            local help = item.help_text
            if help then has_help = true end
            buttons[#buttons + 1] = { {
                text = (checked and "✓ " or "") .. (item.text_func and item.text_func() or item.text)
                    .. (item.mandatory_func and ("  ·  " .. item.mandatory_func()) or "")
                    .. (item.sub_item_table and "  ›" or ""),
                enabled = not item.enabled_func or item.enabled_func() and true or false,
                hold_callback = help and function() UIManager:show(InfoMessage:new{ text = help }) end,
                callback = function()
                    UIManager:close(dialog)
                    if item.sub_item_table then
                        return showChoices(name .. " › " .. item.text, item.sub_item_table,
                            function() showChoices(title, items, reopen, name) end, item.text)
                    end
                    -- back: shows this box again (a callback that opens its own box offers "‹ Volver")
                    local function back() showChoices(title, items, reopen, name) end
                    if item.callback(back) == true then return end -- it showed a message instead
                    if item.stay then return showChoices(title, items, reopen, name) end -- a toggle: show it again
                    if item.keep_menu_open then return end -- it opened its own dialog
                    if reopen then reopen() end
                end,
            } }
        end
    end
    local shown = title -- keep `title` as is: toggles reopen with it
    if has_help then shown = title .. "\n" .. _("Mantén pulsado para ver la ayuda") end
    dialog = ButtonDialog:new{ title = shown, buttons = buttons }
    UIManager:show(dialog)
end
Home.showChoices = showChoices -- for the emulator check

function Home:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self:build()
end

local function lastNovel(plugin)
    local last = plugin.settings:readSetting("last_novel")
    if type(last) ~= "table" then return nil end
    return Library.find(Settings.libraryDir(plugin), last.source, last.id)
end

function Home:continueReading()
    local entry = lastNovel(self.plugin) -- puede haberse quitado desde que se dibujó el inicio
    if not entry then
        self:build()
        UIManager:setDirty(self, "ui")
        return UI.notify(self.plugin, _("Esa novela ya no está en la biblioteca."))
    end
    if Library.isManga(entry.meta) then
        return UI.read(self.plugin, { entry = entry, meta = entry.meta }, function() end)
    end
    -- novels: at the end of the book, add the next chapters and open there
    require("lnr/actions/continue").run(self.plugin, entry)
end

local SANS, BOLD, SERIF = Draw.SANS, Draw.BOLD, Draw.SERIF
local WHITE, BLACK = Draw.WHITE, Draw.BLACK
local text, spaced, box, tap = Draw.text, Draw.spaced, Draw.box, Draw.tap
local spread, span, gap = Draw.spread, Draw.span, Draw.gap

-- "Continuar leyendo": portada a la izquierda; título, autor, sinopsis y estado a la derecha;
-- debajo, porcentaje, barra y número de capítulos.
function Home:continueCard(u, width, entry)
    local meta = entry.meta
    local percent, state = Progress.percent(self.plugin, entry)
    local parts = {}
    local note = ({
        none = Library.isManga(meta) and _("Sin capítulos descargados") or _("Sin libro generado"),
        updated = _("Libro actualizado"), new = _("Sin empezar"),
    })[state]
    if note then parts[#parts + 1] = note end
    local _ch, number = Progress.lastChapter(meta)
    if number then parts[#parts + 1] = _("cap.") .. " " .. number end
    local ago = Progress.ago(meta.last_read)
    if ago then parts[#parts + 1] = ago end

    local cover_w, cover_h, col_gap = u(130), u(195), u(14)
    local col_w = width - cover_w - col_gap
    local site = sources.get(meta.source)
    local by = {}
    if type(meta.author) == "string" and meta.author ~= "" then by[#by + 1] = meta.author end
    if site and site.name then by[#by + 1] = site.name end
    local byline = table.concat(by, " · ")
    local column = VerticalGroup:new{
        align = "left",
        text(u, spaced(_("CONTINUAR LEYENDO")), BOLD, 9),
        span(u(5)),
        TextBoxWidget:new{
            text = meta.title or "", face = Draw.face(u, BOLD, 17), bold = true, width = col_w,
            height = u(48), height_adjust = true, height_overflow_show_ellipsis = true,
        },
    }
    if byline ~= "" then
        column[#column + 1] = span(u(4))
        column[#column + 1] = text(u, byline, SANS, 11.5, { max_width = col_w })
    end
    local status = #parts > 0 and text(u, table.concat(parts, " · "), BOLD, 10.5, { max_width = col_w })
    local room = cover_h - column:getSize().h - u(10) - (status and status:getSize().h + u(8) or 0)
    local summary = type(meta.summary) == "string" and meta.summary:gsub("%s+", " "):gsub("^ ", "") or ""
    if summary ~= "" and room >= u(28) then
        column[#column + 1] = span(u(8))
        column[#column + 1] = TextBoxWidget:new{
            text = summary, face = Draw.face(u, SERIF, 10.5), width = col_w,
            height = room, height_adjust = true, height_overflow_show_ellipsis = true,
        }
    end
    if status then
        column[#column + 1] = span(u(8))
        column[#column + 1] = status
    end
    column:resetLayout() -- se midió antes de añadir la sinopsis
    local top = HorizontalGroup:new{
        align = "top",
        Draw.cover(Library.coverPath(entry), cover_w, cover_h, meta.title),
        gap(col_gap),
        column,
    }

    local left = text(u, percent .. " %", BOLD, 11)
    local right = text(u, Progress.readCount(meta) .. "/" .. require("lnr/data/groups").count(meta) .. " " .. _("leídos"), SANS, 11)
    local bar = u(4)
    local track = math.max(u(20), width - left:getSize().w - right:getSize().w - 2 * u(10))
    local filled = math.floor(track * percent / 100)
    local progress = HorizontalGroup:new{
        align = "center",
        left, gap(u(10)),
        LineWidget:new{ dimen = Geom:new{ w = filled, h = bar }, background = BLACK },
        LineWidget:new{ dimen = Geom:new{ w = track - filled, h = bar }, background = Blitbuffer.COLOR_LIGHT_GRAY },
        gap(u(10)), right,
    }
    local card = VerticalGroup:new{
        align = "left",
        LeftContainer:new{ dimen = Geom:new{ w = width, h = math.max(cover_h, column:getSize().h) }, top },
        span(u(12)),
        progress,
    }
    return tap(width, card:getSize().h, card, function() self:continueReading() end)
end

-- Caja de búsqueda; a la derecha, el filtro de fuentes con cuántas están marcadas (count nil = sin filtro).
local function searchBox(u, width, hint, count, callback, on_filter)
    local height = u(47)
    local filter_w = on_filter and u(62) or 0
    local field = HorizontalGroup:new{
        align = "center",
        gap(u(14)),
        Icons.new("search", u(19)),
        gap(u(9)),
        LeftContainer:new{
            dimen = Geom:new{ w = width - filter_w - u(14 + 19 + 9 + 4), h = height },
            text(u, hint, SANS, 14, { color = Blitbuffer.COLOR_GRAY_3 }),
        },
    }
    local row = HorizontalGroup:new{ align = "center", tap(width - filter_w, height, field, callback) }
    if on_filter then
        row[#row + 1] = LineWidget:new{ dimen = Geom:new{ w = u(1), h = height - u(16) }, background = BLACK }
        row[#row + 1] = tap(filter_w - u(1), height, HorizontalGroup:new{
            align = "center",
            Icons.new("filter", u(20)),
            gap(u(4)),
            text(u, tostring(count), BOLD, 11),
        }, on_filter)
    end
    return box(width, height, row, { border = u(1), radius = u(5) })
end

local function tile(u, width, icon, label, detail, callback)
    local height = u(123)
    local content = VerticalGroup:new{
        align = "center",
        Icons.new(icon, u(34)),
        span(u(11)),
        text(u, label, BOLD, 13.5, { max_width = width - u(8) }),
        span(u(3)),
        text(u, detail, SERIF, 10, { max_width = width - u(8) }),
    }
    return tap(width, height, box(width, height, content, { border = u(1), radius = u(6) }), callback)
end

function Home:build()
    local plugin = self.plugin
    local width, height = self.dimen.w, self.dimen.h
    local u = Draw.scaler(width, height, 480, 610)
    local inner = math.min(width - 2 * u(24), u(440))
    local source = activeSource(plugin)

    local mark = Icons.photo("logo", u(40))
    local close = tap(u(44), u(44), Icons.new("close", u(26)), function() self:onClose() end)
    local top = VerticalGroup:new{
        align = "center",
        span(u(12)),
        spread(inner, CenterContainer:new{ dimen = Geom:new{ w = u(40), h = u(44) }, mark }, close),
        span(u(14)),
    }
    local entry = lastNovel(plugin)
    if entry then
        top[#top + 1] = self:continueCard(u, inner, entry)
    end
    local rest = VerticalGroup:new{ align = "center" }
    local kind = self:searchKind()
    local Picker = require("lnr/screens/sources")
    local kinds = {}
    for _i, k in ipairs({ { id = "novel", label = _("Novelas") }, { id = "manga", label = _("Manga") } }) do
        if #Picker.listOf(sources, k.id) > 0 then
            kinds[#kinds + 1] = { label = k.label, on = k.id == kind, callback = function() self:setSearchKind(k.id) end }
        end
    end
    if #kinds > 1 then
        rest[#rest + 1] = Picker.buttonRow(u, inner, u(34), kinds)
        rest[#rest + 1] = span(u(10))
    end
    local list = Picker.listOf(sources, kind)
    local hint = kind == "manga" and _("Buscar manga") or _("Buscar novelas")
    rest[#rest + 1] = searchBox(u, inner, hint, Picker.searchCount(list), function()
        local one = self:searchSource(kind)
        if one then Online.askSearchAll(plugin, one) end
    end, #list > 1 and function() self:chooseSearchSources(kind) end or nil)

    local tile_gap = u(8)
    local tile_width = math.floor((inner - 2 * tile_gap) / 3)
    local tiles = HorizontalGroup:new{
        tile(u, tile_width, "library", _("Biblioteca"), _("Tus novelas guardadas"), function()
            Shelf.showLibrary(plugin)
        end),
        gap(tile_gap),
        tile(u, tile_width, "popular", _("Populares"), source and source.name or _("Lo más leído ahora"), function()
            self:showPopular()
        end),
        gap(tile_gap),
        tile(u, tile_width, "settings", _("Configuración"), _("Lectura y fuentes"), function()
            local items = Menu.settingsItems(plugin, function() -- a source was turned on/off
                self:build()
                UIManager:setDirty(self, "ui")
            end)
            local function spaceHeadings(list) -- same letter-spaced look as the source picker
                for _i, item in ipairs(list) do
                    if item.heading then item.text = spaced(item.text) end
                    if item.sub_item_table then spaceHeadings(item.sub_item_table) end
                end
            end
            if require("lnr/screens/settings").show(plugin, items) then return end
            spaceHeadings(items) -- the full screen could not be built: the old boxes
            showChoices(_("Configuración") .. "  ·  v" .. VERSION, items, nil, _("Configuración"))
        end),
    }

    -- con tarjeta: las fichas abajo y la búsqueda centrada en el hueco que queda entre ambas;
    -- en pantallas bajas cada hueco se queda en su mínimo
    local bottom = u(20)
    local above, below = u(22), u(22)
    if entry then
        local free = height - top:getSize().h - rest:getSize().h - tiles:getSize().h - bottom
        above = math.max(u(22), math.floor(free / 2))
        below = math.max(u(22), free - above)
    end
    self[1] = FrameContainer:new{
        width = width, height = height, padding = 0, margin = 0, bordersize = 0,
        background = WHITE,
        CenterContainer:new{
            dimen = Geom:new{ w = width, h = height },
            ignore = "height",
            VerticalGroup:new{ align = "center", top, span(above), rest, span(below), tiles, span(bottom) },
        },
    }
end

-- Novelas o Manga en la caja de búsqueda: lo guardado, si ese tipo tiene fuentes encendidas;
-- si no, el tipo de la fuente de Populares.
local function searchKindOf(plugin)
    local Picker = require("lnr/screens/sources")
    local saved = plugin.settings:readSetting("search_kind")
    if (saved == "novel" or saved == "manga") and #Picker.listOf(sources, saved) > 0 then return saved end
    local source = activeSource(plugin)
    return source and source.kind or "novel"
end

function Home:searchKind()
    return searchKindOf(self.plugin)
end

function Home:setSearchKind(kind)
    if kind == self:searchKind() then return end
    self.plugin.settings:saveSetting("search_kind", kind)
    self.plugin.settings:flush()
    self:build()
    UIManager:setDirty(self, "ui")
end

-- Fuente que representa al tipo: la de Populares si es de ese tipo, si no la primera encendida.
-- Online.askSearchAll busca en las marcadas; si no hay ninguna, solo en esta.
local function searchSourceOf(plugin, kind)
    local source = activeSource(plugin)
    if source and source.kind == kind then return source end
    return require("lnr/screens/sources").listOf(sources, kind)[1]
end

function Home:searchSource(kind)
    return searchSourceOf(self.plugin, kind)
end

-- KOReader 🔍 menu "Buscar novelas o manga": same search as the home box (same type, same marked sources).
function Home.search(plugin)
    if #Sites.enabledList(sources) == 0 then
        return UI.notify(plugin, _("No hay fuentes encendidas. Enciende una en Configuración > Fuentes."))
    end
    local one = searchSourceOf(plugin, searchKindOf(plugin))
    if one then Online.askSearchAll(plugin, one) end
end

-- Icono de filtro: casillas "¿Dónde buscar?" del tipo elegido.
function Home:chooseSearchSources(kind)
    local shown = require("lnr/screens/sources").showSearch(self.plugin, sources, { kind = kind }, function()
        self:build()
        UIManager:setDirty(self, "ui")
    end)
    if not shown then UI.notify(self.plugin, _("Elige las fuentes de búsqueda en Configuración > Fuentes.")) end
end

-- Populares de la fuente en uso; tocar el título de la lista cambia de fuente.
-- replaced: la lista anterior, que se cierra cuando la nueva ya cargó.
function Home:showPopular(replaced)
    local source = activeSource(self.plugin)
    if not source then return end
    Online.showNovels(self.plugin, source, nil, 1, {
        replaced = replaced,
        choose = function(browser)
            self:chooseSource(function(picked)
                if picked ~= source then self:showPopular(browser) end
            end)
        end,
    })
end

-- Pantalla de fuentes (cuadrícula, pestañas); si falla, la lista de siempre.
-- after(source): tras elegir (Populares recarga su lista).
function Home:chooseSource(after)
    local picked = require("lnr/screens/sources").show(self.plugin, sources, activeSource(self.plugin),
        function(source) self:sourceItem(source, after).callback() end)
    if not picked then self:chooseSourceList(after) end
end

-- Fuentes agrupadas por tipo (Novelas, luego Manga); sin rótulos si todas son del mismo tipo.
function Home:chooseSourceList(after)
    local groups = { { kind = "novel", label = _("NOVELAS") }, { kind = "manga", label = _("MANGA") } }
    local shown = Sites.enabledList(sources)
    local used = 0
    for _g, group in ipairs(groups) do
        for _i, source in ipairs(shown) do
            if source.kind == group.kind then used = used + 1; break end
        end
    end
    local items = {}
    for _g, group in ipairs(groups) do
        local heading = used > 1
        for _i, source in ipairs(shown) do
            if source.kind == group.kind then
                if heading then
                    items[#items + 1] = { text = spaced(group.label), heading = true }
                    heading = false
                end
                items[#items + 1] = self:sourceItem(source, after)
            end
        end
    end
    showChoices(_("Fuente"), items)
end

function Home:sourceItem(source, after)
    return {
        text = source.name,
        checked_func = function() return activeSource(self.plugin) == source end,
        callback = function()
            self.plugin.settings:saveSetting("active_source", source.id)
            self.plugin.settings:flush()
            self:build()
            UIManager:setDirty(self, "ui")
            if after then after(source) end
        end,
    }
end

function Home:onShow()
    UIManager:setDirty(self, "ui")
    return true
end

function Home:onScreenResize()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self:build()
    UIManager:setDirty(self, "ui")
end

function Home:onCloseWidget()
    UIManager:setDirty(nil, "ui")
end

function Home:onClose()
    UIManager:close(self)
    UI.forget(self.plugin, self)
    return true
end

local current -- la única pantalla de inicio abierta

-- Abre el inicio; si no se puede construir, avisa y queda el menú de siempre.
function Home.show(plugin)
    if current and UIManager:isWidgetShown(current) then
        -- repetir la acción no apila otra: si está tapada, se vuelve a poner delante
        if UIManager:getTopmostVisibleWidget() == current then return current end
        UIManager:close(current)
        UI.forget(current.plugin, current)
    end
    local ok, widget = pcall(Home.new, Home, { plugin = plugin })
    if not ok then
        logger.warn("LNReader: pantalla de inicio no disponible", widget)
        return UI.notify(plugin, _("No se pudo abrir la pantalla de inicio. Usa las entradas del menú."))
    end
    plugin.menus[#plugin.menus + 1] = widget
    UIManager:show(widget)
    current = widget
    return widget
end

-- Deslizar desde arriba abre el menú de KOReader / Zen-os (ver UI.passTopSwipe).
function Home:onGesture(ev)
    if require("lnr/screens/common").passTopSwipe(ev) then return true end
    return InputContainer.onGesture(self, ev)
end

return Home
