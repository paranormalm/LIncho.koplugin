-- Pantallas de lista genéricas: lista simple, visor en cuadrícula y la insignia de una novela.
local MenuClass = require("ui/widget/menu")
local Screen = require("device").screen
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local Browser = require("lnr/screens/browser")
local Cover = require("lnr/data/cover")
local Progress = require("lnr/data/progress")
local UI = require("lnr/screens/common")

local Lists = {}

function Lists.showList(plugin, title, items)
    local menu
    menu = MenuClass:new{
        title = title,
        item_table = items,
        is_borderless = true,
        is_popout = false,
        title_multilines = true,
        width = Screen:getWidth(),
        height = Screen:getHeight(),
        onMenuSelect = function(_menu, item)
            if item.callback then item.callback() end
            return true
        end,
        onMenuHold = function(_menu, item)
            if item.hold_callback then item.hold_callback() end
            return true
        end,
    }
    plugin.menus[#plugin.menus + 1] = menu
    UIManager:show(menu)
    return menu
end

-- Elementos del visor convertidos en filas de la lista simple.
function Lists.rows(items)
    local rows = {}
    for i, item in ipairs(items) do
        rows[i] = { text = item.title, mandatory = item.badge, callback = item.callback }
    end
    return rows
end

local CACHED_COVERS = 200 -- por carpeta
local cache_pruned = false

-- Una vez por sesión, y antes de abrir un visor (nadie está usando aún esos archivos).
local function pruneCoverCache()
    if cache_pruned then return end
    cache_pruned = true
    local ok, err = pcall(function()
        local dir = require("datastorage"):getFullDataDir() .. "/cache/lectorincho/covers"
        Cover.prune(dir, CACHED_COVERS)
        Cover.prune(dir .. "/list", CACHED_COVERS)
        local Draw = require("lnr/screens/draw")
        Cover.prune(Draw.THUMB_DIR, Draw.THUMBS_KEPT) -- ready-made covers (see Draw.coverImage)
    end)
    if not ok then require("logger").warn("LNReader: no se limpió la caché de portadas", err) end
end

-- Visor en cuadrícula/lista. Si no se puede construir, se usa la lista simple de siempre.
-- kicker: rótulo pequeño sobre el título (opcional).
-- action: botón extra en la cabecera (opcional), { icon, callback }.
-- extra (opcional): { tabs, tab, on_tab_change, noun, refine } (ver screens/browser).
function Lists.showBrowser(plugin, title, items, load_more, kicker, action, extra)
    extra = extra or {}
    pruneCoverCache()
    local ok, browser = pcall(Browser.new, Browser, {
        plugin = plugin,
        kicker = kicker,
        action = action,
        title = title,
        title_callback = extra.title_callback,
        items = items,
        load_more = load_more,
        tabs = extra.tabs,
        tab = extra.tab,
        on_tab_change = extra.on_tab_change,
        noun = extra.noun,
        refine = extra.refine,
        view = plugin.settings:readSetting("browser_view") == "list" and "list" or "grid",
        on_view_change = function(view)
            plugin.settings:saveSetting("browser_view", view)
            plugin.settings:flush()
        end,
        on_closed = function(widget) UI.forget(plugin, widget) end,
    })
    if not ok then
        require("logger").warn("LNReader: visor no disponible", browser)
        return Lists.showList(plugin, title, Lists.rows(items))
    end
    plugin.menus[#plugin.menus + 1] = browser
    UIManager:show(browser)
    return browser
end

-- ↓ capítulos descargados, ✓ capítulos leídos.
function Lists.badge(meta)
    local badge = "↓ " .. meta.downloaded
    local read = Progress.readCount(meta)
    if read > 0 then badge = badge .. "  ✓ " .. read end
    return badge
end

-- Tipo de una obra guardada, para las pestañas de la biblioteca.
function Lists.kind(meta)
    return meta.kind == "manga" and "manga" or "novel"
end

-- Nombre para el recuento según el tipo de la fuente.
function Lists.noun(kind)
    if kind == "manga" then return { _("manga"), _("mangas") } end
    return { _("novela"), _("novelas") }
end

-- Lo mismo en números, para dibujarlo con iconos.
function Lists.counts(meta)
    return { downloaded = meta.downloaded or 0, read = Progress.readCount(meta), ago = Progress.ago(meta.last_read) }
end

return Lists
