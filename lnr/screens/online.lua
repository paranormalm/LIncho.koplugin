-- Búsqueda y populares de una fuente.
local _ = require("gettext")

local Cover = require("lnr/data/cover")
local Health = require("lnr/data/health")
local Library = require("lnr/data/library")
local Lists = require("lnr/screens/lists")
local Novel = require("lnr/screens/novel")
local Settings = require("lnr/data/settings")
local Sites = require("lnr/data/sites")
local UI = require("lnr/screens/common")

local Online = {}

function Online.askSearch(plugin, source)
    UI.ask(plugin, _("Buscar en ") .. source.name, plugin.settings:readSetting("last_search"), function(term)
        plugin.settings:saveSetting("last_search", term)
        plugin.settings:flush()
        Online.showNovels(plugin, source, term, 1)
    end)
end

-- Resultados de una fuente convertidos en elementos del visor.
local function onlineItems(plugin, source, novels)
    local saved = Library.savedByPath(Settings.libraryDir(plugin), source.id)
    local items = {}
    for i, novel in ipairs(novels) do
        local entry = saved[novel.path]
        local cover = entry and Library.coverPath(entry)
        items[i] = {
            key = novel.path,
            title = novel.name,
            kind = source.kind,
            badge = entry and Lists.badge(entry.meta) or nil,
            counts = entry and Lists.counts(entry.meta) or nil,
            cover_path = cover and Library.exists(cover) and cover or nil,
            cover_url = novel.cover,
            headers = source.image_headers,
            callback = function() Online.showNovel(plugin, source, novel.path) end,
            hold_callback = function() Online.titleMenu(plugin, novel.name, source.kind) end,
        }
    end
    return items
end

-- Sources the Home search box uses: on, "Incluir en búsqueda", same kind as `source`.
function Online.searchSources(source)
    local out = {}
    for _i, s in ipairs(require("sources/init")) do
        if s.kind == source.kind and Sites.inSearch(s.id) then out[#out + 1] = s end
    end
    return out
end

-- Hold a title > "Buscar en todas las fuentes": every source of the title's kind that is on,
-- ignoring "Incluir en búsqueda" and the Home Novelas/Manga switch.
function Online.kindSources(kind)
    local out = {}
    for _i, s in ipairs(require("sources/init")) do
        if s.kind == kind and Sites.enabled(s.id) then out[#out + 1] = s end
    end
    return out
end

-- Home search box: one source, or every searchable source of that kind (one subprocess each,
-- shown with a progress card; cancel keeps what was found so far).
function Online.askSearchAll(plugin, source)
    local list = Online.searchSources(source)
    if #list <= 1 then return Online.askSearch(plugin, list[1] or source) end
    local title = string.format(_("Buscar en %d fuentes"), #list)
    UI.ask(plugin, title, plugin.settings:readSetting("last_search"), function(term)
        plugin.settings:saveSetting("last_search", term)
        plugin.settings:flush()
        Online.searchAll(plugin, list, term)
    end)
end

-- Pulsación larga en un título: buscarlo en todas las fuentes activadas de su tipo o copiarlo (portapapeles de KOReader).
-- close() cierra el cuadro que muestra estos botones antes de actuar.
function Online.titleButtons(plugin, title, kind, close)
    return {
        { { text = _("Buscar en todas las fuentes"), callback = function()
            close()
            local list = Online.kindSources(kind == "manga" and "manga" or "novel")
            if #list == 0 then
                return UI.notify(plugin, _("No hay fuentes de este tipo activadas. Actívalas en Ajustes > Fuentes."))
            end
            Online.searchAll(plugin, list, title)
        end } },
        { { text = _("Copiar título"), callback = function()
            close()
            require("device").input.setClipboardText(title)
            UI.notify(plugin, _("Título copiado. Mantén pulsado un cuadro de texto de KOReader para pegarlo."))
        end } },
    }
end

function Online.titleMenu(plugin, title, kind)
    if not title or title == "" then return end
    local ButtonDialog = require("ui/widget/buttondialog")
    local UIManager = require("ui/uimanager")
    local dialog
    local function close() UIManager:close(dialog) end
    local buttons = Online.titleButtons(plugin, title, kind, close)
    buttons[#buttons + 1] = { { text = _("Cancelar"), callback = close } }
    dialog = ButtonDialog:new{ title = title, buttons = buttons }
    UIManager:show(dialog)
end

function Online.searchAll(plugin, list, term)
    plugin:online(function()
        local Busy = require("lnr/screens/busy")
        local card = Busy.show(_("Buscando"), "", 0)
        local items, failed, offline = {}, {}, false
        for n, source in ipairs(list) do
            card:update(string.format("%d/%d · %s", n, #list, source.name), (n - 1) / #list)
            local novels, err, cancelled = plugin:fetch(card, function() return source.searchNovels(term, 1) end)
            if cancelled then break end
            if novels then
                for _j, item in ipairs(onlineItems(plugin, source, novels)) do
                    item.key = source.id .. "|" .. item.key
                    item.badge = item.badge or source.name
                    items[#items + 1] = item
                end
            else
                local _text, kind = Health.explain(source.name, err)
                if kind == "offline" then offline = true; break end -- the rest would fail the same way
                failed[kind] = failed[kind] or {}
                table.insert(failed[kind], source.name)
            end
        end
        card:close()
        if offline then return UI.notify(plugin, (Health.explain(list[1].name, "Error de red"))) end
        local lines = {}
        for _j, g in ipairs({
            { "down", _("No respondieron: ") }, { "blocked", _("Bloqueadas por Cloudflare: ") },
            { "changed", _("Cambiaron (falla la búsqueda): ") }, { "notice", _("Avisos: ") },
        }) do
            if failed[g[1]] then lines[#lines + 1] = g[2] .. table.concat(failed[g[1]], ", ") end
        end
        local missing = #lines > 0 and table.concat(lines, "\n") or nil
        if #items == 0 then return UI.notify(plugin, missing or _("Sin resultados")) end
        Lists.showBrowser(plugin, term, items, nil,
            _("BÚSQUEDA") .. " · " .. string.format(_("%d FUENTES"), #list), nil, { noun = Lists.noun(list[1].kind) })
        if missing then UI.notify(plugin, missing) end
    end)
end

-- failed: optional, runs after the error message is closed.
local function fetchPage(plugin, source, term, page, done, failed)
    plugin:online(function()
        local novels, err, cancelled = plugin:fetch(_("Cargando lista…"), function()
            if term then return source.searchNovels(term, page) end
            return source.popularNovels(page)
        end)
        if cancelled then return end
        if not novels then
            local text, kind = Health.explain(source.name, err)
            return UI.notify(plugin, text, kind ~= "offline" and failed or nil) -- no Wi-Fi: another source won't help
        end
        done(novels)
    end)
end

-- opts (Populares del inicio): choose = function(browser) al tocar el título (cambiar fuente);
-- replaced = lista anterior, se cierra solo cuando la nueva ya cargó (si falla, queda la anterior).
-- If the popular list fails, the source picker opens after the error (option A, 2026-12-03).
function Online.showNovels(plugin, source, term, page, opts)
    opts = opts or {}
    local failed = not term and opts.choose and function() opts.choose(opts.replaced) end or nil
    fetchPage(plugin, source, term, page, function(novels)
        if #novels == 0 then
            -- search can have no matches; an empty popular list means the site changed
            if term then return UI.notify(plugin, _("Sin resultados")) end
            return UI.notify(plugin, (Health.explain(source.name, Health.EMPTY_POPULAR)), failed)
        end
        local next_page, busy = page + 1, false
        local function loadMore(browser)
            fetchPage(plugin, source, term, next_page, function(more)
                if browser:append(onlineItems(plugin, source, more)) == 0 then
                    browser:noMore()
                    return UI.notify(plugin, _("No hay más resultados"))
                end
                next_page = next_page + 1
            end)
        end
        if opts.replaced then opts.replaced:onClose() end
        Lists.showBrowser(plugin, term or source.name, onlineItems(plugin, source, novels), loadMore,
            term and (_("BÚSQUEDA") .. " · " .. source.name) or _("POPULARES"), nil,
            { noun = Lists.noun(source.kind), title_callback = opts.choose })
    end, failed)
end

function Online.showNovel(plugin, source, path)
    plugin:online(function()
        local root = Settings.libraryDir(plugin)
        local result, err, cancelled = plugin:fetch(_("Cargando novela…"), function()
            local novel, e = source.parseNovel(path)
            if not novel then return nil, e end
            local saved = Library.find(root, source.id, novel.id)
            local cover
            if not (saved and Library.exists(Library.coverPath(saved))) then
                cover = Cover.download(novel.cover, source.image_headers)
            end
            return { novel = novel, cover = cover }
        end)
        if cancelled then return end
        if not result then return UI.notify(plugin, (Health.explain(source.name, err, true))) end
        local novel = result.novel

        local entry = Library.find(root, source.id, novel.id)
        local meta = entry and entry.meta or {
            source = source.id, id = novel.id, path = novel.path,
            title = novel.name ~= "" and novel.name or _("Sin título"),
            author = "", status = "", genres = "", summary = "", cover_url = "",
            downloaded = 0, chapters = {},
        }
        meta.lang, meta.kind = source.lang, source.kind
        Library.apply(entry, meta, novel)
        if entry then Library.save(entry) end

        local ctx = { source = source, meta = meta, entry = entry }
        ctx.cover_file = plugin:cacheCover(meta, result.cover)
        Novel.showDetails(plugin, ctx)
    end)
end

return Online
