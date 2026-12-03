-- "Mi Biblioteca".
local ButtonDialog = require("ui/widget/buttondialog")
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local Check = require("lnr/actions/check")
local Health = require("lnr/data/health")
local Library = require("lnr/data/library")
local Lists = require("lnr/screens/lists")
local Novel = require("lnr/screens/novel")
local Settings = require("lnr/data/settings")
local UI = require("lnr/screens/common")
local sources = require("sources/init")

local Shelf = {}

-- Orden y filtros de la biblioteca (settings `library_sort`, `library_filter`).
local SORTS = {
    { id = "name", label = _("Nombre") },
    { id = "last_read", label = _("Última lectura") },
    { id = "new", label = _("Nuevos") },
}
local FILTERS = {
    { id = "unread", label = _("Sin leer"), note = _("sin leer") },
    { id = "downloaded", label = _("Descargados"), note = _("descargados") },
    { id = "new", label = _("Con nuevos"), note = _("con nuevos") },
    { id = "hide_finished", label = _("Ocultar terminadas"), note = _("sin terminadas") },
}

function Shelf.view(plugin)
    local sort = plugin.settings:readSetting("library_sort")
    if sort ~= "last_read" and sort ~= "new" then sort = "name" end
    local filter = plugin.settings:readSetting("library_filter")
    return sort, type(filter) == "table" and filter or {}
end

local function byName(a, b) return a.shelf.name < b.shelf.name end
local function byRecent(a, b)
    if a.shelf.last_read ~= b.shelf.last_read then return a.shelf.last_read > b.shelf.last_read end
    return byName(a, b)
end
local function byNew(a, b)
    if a.shelf.new ~= b.shelf.new then return a.shelf.new > b.shelf.new end
    return byRecent(a, b)
end

-- Lo que el visor aplica tras la pestaña: solo datos ya calculados en cada item (sin leer archivos).
function Shelf.refine(plugin)
    local sort, filter = Shelf.view(plugin)
    local notes = {}
    for _i, f in ipairs(FILTERS) do
        if filter[f.id] then notes[#notes + 1] = f.note end
    end
    local function match(item)
        local s = item.shelf
        if filter.unread and s.read >= s.total then return false end
        if filter.downloaded and s.downloaded <= 0 then return false end
        if filter.new and s.new <= 0 then return false end
        if filter.hide_finished and item.finished then return false end
        return true
    end
    return {
        match = #notes > 0 and match or nil,
        order = sort == "new" and byNew or sort == "last_read" and byRecent or byName,
        note = #notes > 0 and table.concat(notes, ", ") or nil,
    }
end

function Shelf.libraryItems(plugin)
    local items = {}
    local counts = plugin.settings:readSetting("new_chapters") or {}
    local finished = plugin.settings:readSetting("finished_series") or {}
    for _i, entry in ipairs(Library.shelf(Settings.libraryDir(plugin))) do
        if entry.broken then
            items[#items + 1] = Shelf.brokenItem(plugin, entry)
            goto continue
        end
        local cover = Library.coverPath(entry)
        local meta = entry.meta
        local item_counts = Lists.counts(meta)
        items[#items + 1] = {
            title = meta.title,
            kind = Lists.kind(meta),
            badge = Lists.badge(meta),
            counts = item_counts,
            finished = Check.isFinished(plugin, meta, finished),
            shelf = {
                name = meta.title:lower(),
                total = require("lnr/data/groups").count(meta),
                read = item_counts.read,
                downloaded = meta.downloaded or 0,
                last_read = tonumber(meta.last_read) or 0,
                new = Check.newCount(plugin, meta, counts),
            },
            cover_path = cover and Library.exists(cover) and cover or nil,
            callback = function()
                Novel.showDetails(plugin, { source = sources.get(meta.source), meta = meta, entry = entry })
            end,
            hold_callback = function() Shelf.finishMenu(plugin, meta) end,
        }
        ::continue::
    end
    return items
end

-- A folder whose metadata.json and its copy are both unreadable: shown, never deleted.
function Shelf.brokenItem(plugin, entry)
    local name = entry.meta.title
    return {
        title = "⚠ " .. name,
        kind = "novel",
        finished = false,
        shelf = { name = name:lower(), total = 0, read = 0, downloaded = 0, last_read = 0, new = 0 },
        callback = function()
            UI.notify(plugin, _("Datos dañados: no se pudo leer metadata.json ni su copia.") .. "\n"
                .. _("Carpeta: ") .. name .. "\n" .. _("No se borró nada."))
        end,
    }
end

-- Pulsación larga en la biblioteca: marcar o quitar "terminada" (la revisión de nuevos la salta).
function Shelf.finishMenu(plugin, meta)
    local finished = Check.isFinished(plugin, meta)
    local dialog
    local function close() UIManager:close(dialog) end
    local buttons = {
        { { text = finished and _("Quitar terminada") or _("Marcar como terminada"), callback = function()
            close()
            Check.setFinished(plugin, meta, not finished)
            Shelf.refreshLibrary(plugin)
        end } },
    }
    for _i, row in ipairs(require("lnr/screens/online").titleButtons(plugin, meta.title, Lists.kind(meta), close)) do
        buttons[#buttons + 1] = row
    end
    buttons[#buttons + 1] = { { text = _("Cancelar"), callback = close } }
    dialog = ButtonDialog:new{
        title = meta.title .. "\n\n" .. (finished
            and _("Marcada como terminada: «Buscar capítulos nuevos» la salta.")
            or _("Una serie terminada no se revisa al buscar capítulos nuevos. Capítulos y progreso no cambian.")),
        buttons = buttons,
    }
    UIManager:show(dialog)
end

-- Botón de filtro: orden + filtros. Cada toque guarda, repinta la biblioteca y deja el cuadro abierto.
function Shelf.askView(plugin)
    local sort, filter = Shelf.view(plugin)
    local dialog
    local function apply()
        plugin.settings:saveSetting("library_sort", sort)
        plugin.settings:saveSetting("library_filter", filter)
        plugin.settings:flush()
        UIManager:close(dialog)
        if plugin.library_menu and plugin.library_menu.setRefine then
            plugin.library_menu:setRefine(Shelf.refine(plugin))
        end
        Shelf.askView(plugin)
    end
    local function mark(on, label) return (on and "✓ " or "") .. label end
    local sort_row = {}
    for _i, s in ipairs(SORTS) do
        sort_row[#sort_row + 1] = { text = mark(sort == s.id, s.label), callback = function()
            if sort == s.id then return end
            sort = s.id
            apply()
        end }
    end
    local function toggle(f)
        return { text = mark(filter[f.id], f.label), callback = function()
            filter[f.id] = (not filter[f.id]) or nil
            apply()
        end }
    end
    local any = next(filter) ~= nil
    local last = { { text = _("Listo"), callback = function() UIManager:close(dialog) end } }
    if any then
        table.insert(last, 1, { text = _("Quitar filtros"), callback = function()
            filter = {}
            apply()
        end })
    end
    dialog = ButtonDialog:new{
        title = _("Ordenar por · Mostrar solo") .. "\n"
            .. _("Mantén pulsada una portada para marcarla como terminada."),
        buttons = {
            sort_row,
            { toggle(FILTERS[1]), toggle(FILTERS[2]) },
            { toggle(FILTERS[3]), toggle(FILTERS[4]) },
            last,
        },
    }
    UIManager:show(dialog)
end

function Shelf.showLibrary(plugin)
    local items = Shelf.libraryItems(plugin)
    if #items == 0 then
        return UI.notify(plugin, _("La biblioteca está vacía.\nCarpeta: ") .. Settings.libraryDir(plugin))
    end
    plugin.library_menu = Lists.showBrowser(plugin, _("Mi Biblioteca"), items, nil, _("BIBLIOTECA"), {
            { icon = "refresh", callback = function() Shelf.checkNew(plugin) end },
            { icon = "filter", callback = function() Shelf.askView(plugin) end },
        }, {
            -- las pestañas solo se ven si hay novelas y manga a la vez
            tabs = { { id = "all", label = _("Todo") }, { id = "novel", label = _("Novelas") },
                { id = "manga", label = _("Manga") } },
            tab = plugin.settings:readSetting("library_tab") or "all",
            on_tab_change = function(id)
                plugin.settings:saveSetting("library_tab", id)
                plugin.settings:flush()
            end,
            noun = { _("título"), _("títulos") },
            refine = Shelf.refine(plugin),
        })
    plugin.library_menu.close_callback = function() plugin.library_menu = nil end
end

function Shelf.refreshLibrary(plugin)
    if plugin.library_menu then
        local items = Shelf.libraryItems(plugin)
        if plugin.library_menu.setItems then
            plugin.library_menu:setItems(items)
        else -- lista simple de reserva
            plugin.library_menu:switchItemTable(nil, Lists.rows(items))
        end
    end
end

-- Novels with new chapters on their source. Read-only: tap a row to open the novel.
function Shelf.showReport(plugin, report)
    local rows = {}
    local function open(entry)
        return function()
            Novel.showDetails(plugin, { source = sources.get(entry.meta.source), meta = entry.meta, entry = entry })
        end
    end
    for _i, item in ipairs(report.found) do
        rows[#rows + 1] = { text = item.entry.meta.title, mandatory = item.plus and (item.new .. "+") or ("+" .. item.new), callback = open(item.entry) }
    end
    for _i, item in ipairs(report.failed) do
        local title = item.entry.meta.title
        local source = sources.get(item.entry.meta.source)
        local text, kind = Health.explain(source and source.name or item.entry.meta.source, item.err, true)
        rows[#rows + 1] = { text = title, mandatory = Health.label(kind), callback = function()
            UI.notify(plugin, title .. "\n\n" .. _("No se pudo revisar:") .. "\n" .. text)
        end }
    end
    local note = report.cancelled
        and string.format(_("Cancelado: revisadas %d de %d"), report.checked, report.total)
        or string.format(_("Revisados %d títulos"), report.total)
    if (report.skipped or 0) > 0 then
        note = note .. " · " .. string.format(_("%d terminadas sin revisar"), report.skipped)
    end
    if #rows == 0 then
        return UI.notify(plugin, _("No hay capítulos nuevos.") .. "\n" .. note)
    end
    Lists.showList(plugin, string.format(_("Capítulos nuevos: %d títulos"), #report.found) .. " · " .. note, rows)
end

function Shelf.checkNew(plugin)
    Check.run(plugin, function(report)
        Shelf.refreshLibrary(plugin) -- "Con nuevos" y el orden por nuevos usan el resultado
        Shelf.showReport(plugin, report)
    end)
end

return Shelf
