-- Detalles de una novela y su lista de capítulos.
local ButtonDialog = require("ui/widget/buttondialog")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")

local Chapters = require("lnr/screens/chapters")
local Details = require("lnr/screens/details")
local Download = require("lnr/actions/download")
local Groups = require("lnr/data/groups")
local Library = require("lnr/data/library")
local Lists = require("lnr/screens/lists")
local Progress = require("lnr/data/progress")
local Settings = require("lnr/data/settings")
local Text = require("lnr/data/text")
local UI = require("lnr/screens/common")

local Novel = {}

local function safeSummary(raw)
    local ok, text = pcall(function() return table.concat(Text.paragraphs(raw), "\n\n") end)
    if ok and text ~= "" then return text end
    return _("Sin resumen disponible.")
end

-- Guarda la novela en la biblioteca sin descargar capítulos.
local function addToLibrary(plugin, ctx)
    local ran, entry, err = pcall(Library.create, Settings.libraryDir(plugin), ctx.meta)
    if not ran or not entry then
        return nil, ran and err or entry
    end
    Download.storeCover(plugin, entry, ctx.cover_file)
    local saved, serr = Library.save(entry)
    if not saved then return nil, serr end
    ctx.entry = entry
    return entry
end

function Novel.showDetails(plugin, ctx)
    if ctx.entry and ctx.entry.light then -- from a list (Library.shelf): read the whole novel now
        local full = Library.load(ctx.entry.dir)
        if not full then return UI.notify(plugin, _("No se pudo leer la novela.")) end
        ctx.entry, ctx.meta = full, full.meta
    end
    local meta, entry = ctx.meta, ctx.entry
    local function reopen(close)
        close()
        Novel.showDetails(plugin, ctx)
    end

    local library
    if entry then
        library = { icon = "bookmark", text = _("En biblioteca"), callback = function(close)
            plugin:confirmDelete(ctx, close)
        end }
    else
        library = { icon = "bookmark", text = _("Guardar"), callback = function(close)
            local added, err = addToLibrary(plugin, ctx)
            if not added then return UI.notify(plugin, _("No se pudo guardar: ") .. tostring(err)) end
            plugin:libraryChanged()
            reopen(close)
        end }
    end
    local read = { icon = "continue", text = _("Leer"), primary = true, callback = function(close)
        local current = ctx.entry
        if current and (current.meta.downloaded > 0 or Library.exists(Library.bookPath(current))) then
            return UI.read(plugin, ctx, close)
        end
        -- sin nada descargado: bajar los N siguientes (ajuste) y abrir; 0 = el menú de antes
        local n = Settings.readChapters(plugin, Library.isManga(meta))
        if n == 0 then return plugin:askRange(ctx, function() reopen(close) end) end
        local pending = current and plugin:pending(ctx) or Groups.visible(meta)
        if #pending == 0 then return UI.notify(plugin, _("No quedan capítulos sin descargar tras el último")) end
        local indices = {}
        for i = 1, math.min(n, #pending) do indices[i] = pending[i] end
        -- like plugin:download, but the flag is set only once the download really starts
        -- (cancelling the free-space question must not leave it for a later download)
        require("lnr/screens/storage").checkSpace(plugin, ctx, indices, function()
            ctx.read_now = true
            Download.run(plugin, ctx, indices, function() reopen(close) end)
        end)
    end }
    local chapters = { icon = "chapters", text = _("Capítulos"), callback = function()
        Novel.showChapters(plugin, ctx)
    end }

    local fields = {}
    local function field(label, value)
        if value and value ~= "" then fields[#fields + 1] = { label, value } end
    end
    field(_("Autor"), meta.author)
    field(_("Estado"), meta.status)
    field(_("Capítulos"), tostring(Groups.count(meta)))

    local downloads, ready
    if entry then
        downloads = meta.downloaded .. " " .. (meta.downloaded == 1 and _("descargado") or _("descargados"))
        local done = Progress.readCount(meta)
        if done > 0 then
            downloads = downloads .. " · " .. done .. " " .. (done == 1 and _("leído") or _("leídos"))
        end
        ready = meta.downloaded > 0 or Library.exists(Library.bookPath(entry))
    end
    local note = ready and _("Listo para leer") or _("Toca Leer para elegir capítulos")
    local ago = entry and Progress.ago(meta.last_read)
    if ago then
        note = _("Leído") .. " " .. ago
        local _ch, number = Progress.lastChapter(meta)
        if number then note = note .. " · " .. _("cap.") .. " " .. number end
    end
    local genres = meta.genres and meta.genres ~= "" and meta.genres:gsub("%s*,%s*", " · ") or nil

    local cover = entry and Library.coverPath(entry)
    if not (cover and Library.exists(cover)) then cover = ctx.cover_file end

    -- rótulo sobre el título: tipo y fuente ("MANGA · Weeb Central")
    local kicker = Library.isManga(meta) and _("MANGA") or _("NOVELA")
    local site = ctx.source and ctx.source.name or meta.source
    if site and site ~= "" then kicker = kicker .. " · " .. site end

    ctx.screen = Details.open{
        title = meta.title,
        kicker = kicker,
        fields = fields,
        downloads = downloads,
        genres = genres,
        note = note,
        summary = safeSummary(meta.summary),
        cover_path = cover,
        actions = { library, read, chapters },
        title_hold = function()
            require("lnr/screens/online").titleMenu(plugin, meta.title, ctx.source and ctx.source.kind or Lists.kind(meta))
        end,
    }
    plugin.screen = ctx.screen
end

function Novel.chapterItems(plugin, ctx)
    local items, downloaded = {}, false
    local has = ctx.entry and Library.downloaded(ctx.entry)
    for pos, i in ipairs(Groups.visible(ctx.meta)) do
        local ch = ctx.meta.chapters[i]
        local done = has and has(ch)
        downloaded = downloaded or done
        local marks = {}
        if done then marks[#marks + 1] = "↓" end
        if ch.read then marks[#marks + 1] = "✓" end
        items[pos] = {
            text = pos .. ". " .. ch.name,
            mandatory = #marks > 0 and table.concat(marks, " ") or nil,
            callback = function() plugin:download(ctx, { i }) end,
            hold_callback = function() Novel.chapterMenu(plugin, ctx, i) end,
        }
    end

    -- acciones sobre varios capítulos, arriba de la lista
    local actions = {}
    if ctx.entry then
        actions[#actions + 1] = { text = _("↻ Actualizar capítulos"), callback = function()
            plugin:update(ctx)
        end }
    end
    if #ctx.meta.chapters > 0 then
        actions[#actions + 1] = { text = _("↓ Descargar rango…"), callback = function() plugin:askRange(ctx) end }
    end
    if downloaded and ctx.entry and not Library.isManga(ctx.meta) then
        actions[#actions + 1] = { text = _("▣ Bajar imágenes que faltan"), callback = function()
            require("lnr/actions/repictures").run(plugin, ctx)
        end }
    end
    if ctx.entry and #ctx.meta.chapters > 0 then
        actions[#actions + 1] = { text = _("✓ Marcar capítulos…"), callback = function() Novel.askMark(plugin, ctx) end }
    end
    if downloaded then
        actions[#actions + 1] = {
            text = _("✕ Eliminar capítulos descargados…"),
            callback = function() plugin:askDeleteChapters(ctx) end,
        }
    end
    for i, action in ipairs(actions) do table.insert(items, i, action) end
    return items
end

-- Marca a mano capítulos (posiciones en meta.chapters) como leídos o no, guarda y repinta.
-- Solo los de la lista: los repetidos ocultos por el filtro de grupos no cambian.
function Novel.mark(plugin, ctx, indices, read)
    if not ctx.entry then return UI.notify(plugin, _("Guarda la novela para marcar capítulos")) end
    local changed = 0
    for _i, i in ipairs(indices) do changed = changed + Progress.setRead(ctx.meta, i, i, read) end
    if changed == 0 then return end
    local ok, err = Library.save(ctx.entry)
    if not ok then
        logger.warn("LNReader: marcas no guardadas", err)
        return UI.notify(plugin, _("No se pudo guardar"))
    end
    plugin:libraryChanged(ctx)
end

-- Pulsación larga sobre un capítulo: leído / no leído, leídos hasta aquí, eliminar.
function Novel.chapterMenu(plugin, ctx, i)
    local ch = ctx.meta.chapters[i]
    if not ch then return end
    if not ctx.entry then return UI.notify(plugin, _("Guarda la novela para marcar capítulos")) end
    local visible = Groups.visible(ctx.meta)
    local pos = Groups.positions(visible)[i] or i
    local dialog
    local function item(label, fn)
        return { { text = label, callback = function() UIManager:close(dialog) fn() end } }
    end
    local buttons = {
        item(ch.read and _("Marcar como no leído") or _("Marcar como leído"), function()
            Novel.mark(plugin, ctx, { i }, not ch.read)
        end),
    }
    if pos > 1 then
        buttons[#buttons + 1] = item(string.format(_("Marcar leídos del 1 al %d"), pos), function()
            local list = {}
            for p = 1, pos do list[p] = visible[p] end
            Novel.mark(plugin, ctx, list, true)
        end)
    end
    if Library.hasChapter(ctx.entry, ch) then
        buttons[#buttons + 1] = item(_("Eliminar descargado"), function()
            plugin:confirmDeleteChapters(ctx, { ch }, ch.name)
        end)
    end
    buttons[#buttons + 1] = { { text = _("Cancelar"), callback = function() UIManager:close(dialog) end } }
    dialog = ButtonDialog:new{ title = pos .. ". " .. ch.name, buttons = buttons }
    UIManager:show(dialog)
end

-- Pulsación larga sobre un volumen: descargar lo que falta, marcar leído / no leído, eliminar descargados.
-- first, last = posiciones entre los capítulos visibles (las que numera la pantalla).
function Novel.volumeMenu(plugin, ctx, first, last, name)
    local visible = Groups.visible(ctx.meta)
    local has = ctx.entry and Library.downloaded(ctx.entry)
    local all, missing, saved, unread = {}, {}, {}, 0
    for p = first, last do
        local i = visible[p]
        local ch = i and ctx.meta.chapters[i]
        if ch then
            all[#all + 1] = i
            if has and has(ch) then saved[#saved + 1] = ch else missing[#missing + 1] = i end
            if not ch.read then unread = unread + 1 end
        end
    end
    if #all == 0 then return end
    name = name or _("Sin volumen")
    local dialog
    local function item(label, fn)
        return { { text = label, callback = function() UIManager:close(dialog) fn() end } }
    end
    local buttons = {}
    if #missing > 0 then
        -- como "Elegir rango…": como mucho MAX_BATCH por vez; otra pulsación larga sigue
        local max = plugin.MAX_BATCH or 100
        local batch, label = missing, string.format(_("Descargar volumen (%d sin descargar)"), #missing)
        if #missing > max then
            batch = {}
            for k = 1, max do batch[k] = missing[k] end
            label = string.format(_("Descargar %d de %d sin descargar"), max, #missing)
        end
        buttons[#buttons + 1] = item(label, function() plugin:download(ctx, batch) end)
    end
    if ctx.entry then
        buttons[#buttons + 1] = item(unread > 0 and _("Marcar volumen como leído") or _("Marcar volumen como no leído"),
            function() Novel.mark(plugin, ctx, all, unread > 0) end)
        if #saved > 0 then
            buttons[#buttons + 1] = item(string.format(_("Eliminar descargados del volumen (%d)"), #saved),
                function() plugin:confirmDeleteChapters(ctx, saved, name) end)
        end
    end
    buttons[#buttons + 1] = { { text = _("Cancelar"), callback = function() UIManager:close(dialog) end } }
    dialog = ButtonDialog:new{ title = name .. " · " .. #all .. " " .. _("capítulos"), buttons = buttons }
    UIManager:show(dialog)
    return dialog
end

-- Botón "Marcar": un rango, luego leídos o sin leer.
function Novel.askMark(plugin, ctx)
    local visible = Groups.visible(ctx.meta)
    local total = #visible
    if total == 0 or not ctx.entry then return end
    local _ch, last = Progress.lastChapter(ctx.meta)
    last = last and Groups.positions(visible)[last]
    local function apply(read)
        return function(input)
            local a, b = UI.parseRange(input, total)
            if not a then return UI.notify(plugin, _("Rango no válido")) end
            local list = {}
            for p = a, b do list[#list + 1] = visible[p] end
            Novel.mark(plugin, ctx, list, read)
        end
    end
    UI.askWith(plugin, _("Marcar capítulos (ej. 1-20), total: ") .. total, "1-" .. (last or total), {
        { text = _("Sin leer"), callback = apply(false) },
        { text = _("Leídos"), callback = apply(true) },
    })
end

-- Filtro de grupos de traducción (manga con 2+ grupos). Se cambia un borrador; "Listo" lo
-- guarda en meta.groups. Nada se borra: solo cambia qué capítulos se listan y cuentan.
function Novel.askGroups(plugin, ctx, draft)
    local names = Groups.names(ctx.meta)
    if #names < 2 then return end
    if not draft then
        local saved = type(ctx.meta.groups) == "table" and ctx.meta.groups or {}
        local c = Groups.choice(ctx.meta, names)
        draft = { mode = c and c.mode or "all", prefer = saved.prefer, only = {} }
        for k, v in pairs(type(saved.only) == "table" and saved.only or {}) do draft.only[k] = v end
        local known = false
        for _i, g in ipairs(names) do known = known or g.name == draft.prefer end
        if not known then draft.prefer = names[1].name end
    end
    local dialog
    local function again()
        UIManager:close(dialog)
        Novel.askGroups(plugin, ctx, draft)
    end
    local function mode(id, label)
        return { { text = (draft.mode == id and "◉ " or "○ ") .. label, callback = function()
            draft.mode = id
            again()
        end } }
    end
    local buttons = {
        mode("best", _("Uno por número (grupo ★ primero)")),
        mode("only", _("Solo los grupos marcados")),
        mode("all", _("Todos (con repetidos)")),
    }
    for _i, g in ipairs(names) do
        local mark = ""
        if draft.mode == "best" then
            mark = draft.prefer == g.name and "★ " or "☆ "
        elseif draft.mode == "only" then
            mark = draft.only[g.name] and "☑ " or "☐ "
        end
        buttons[#buttons + 1] = { {
            text = mark .. g.name .. " (" .. g.n .. ")",
            enabled = draft.mode ~= "all",
            callback = function()
                if draft.mode == "best" then
                    draft.prefer = g.name
                else
                    draft.only[g.name] = (not draft.only[g.name]) or nil
                end
                again()
            end,
        } }
    end
    buttons[#buttons + 1] = {
        { text = _("Cancelar"), callback = function() UIManager:close(dialog) end },
        { text = _("Listo"), callback = function()
            if draft.mode == "only" and not next(draft.only) then
                return UI.notify(plugin, _("Marca al menos un grupo"))
            end
            UIManager:close(dialog)
            ctx.meta.groups = { mode = draft.mode, prefer = draft.prefer, only = draft.only }
            if ctx.entry then
                local ok, err = Library.save(ctx.entry)
                if not ok then
                    logger.warn("LNReader: grupos no guardados", err)
                    return UI.notify(plugin, _("No se pudo guardar"))
                end
            end
            require("lnr/actions/check").forget(plugin, ctx.meta) -- "Con nuevos" counted with the old filter
            plugin:libraryChanged(ctx)
        end },
    }
    dialog = ButtonDialog:new{
        title = _("Grupos de traducción") .. "\n" .. _("Lo descargado o leído siempre se ve."),
        buttons = buttons,
        rows_per_page = #buttons > 14 and 13 or nil,
    }
    UIManager:show(dialog)
end

local function chapterData(ctx)
    local rows = {}
    local _ch, last = Progress.lastChapter(ctx.meta)
    local has = ctx.entry and Library.downloaded(ctx.entry)
    local first_unread, current
    -- filas = capítulos visibles con el filtro de grupos; la fila sabe su posición real (at)
    local visible = Groups.visible(ctx.meta)
    for pos, i in ipairs(visible) do
        local ch = ctx.meta.chapters[i]
        rows[pos] = {
            at = i,
            name = ch.name,
            read = ch.read and true or false,
            opened = ch.opened ~= nil,
            date = ch.date, -- raw time: the chapter screen formats it only for rows it draws
            downloaded = has and has(ch) or false,
            volume = ch.volume,
        }
        if i == last then current = pos end
        if not first_unread and not ch.read then first_unread = pos end
    end
    -- capítulo "actual": el último abierto, si no el primero sin leer
    return { rows = rows, saved = ctx.entry ~= nil, current = current or first_unread,
        groups = Groups.label(ctx.meta, #ctx.meta.chapters - #visible) }
end

local function chapterActions(plugin, ctx)
    -- la pantalla numera las filas visibles; aquí se pasa a la posición en meta.chapters
    local function at(pos) return Groups.visible(ctx.meta)[pos] end
    return {
        open = function(pos) local i = at(pos) if i then plugin:download(ctx, { i }) end end,
        hold = function(pos) local i = at(pos) if i then Novel.chapterMenu(plugin, ctx, i) end end,
        volume = function(first, last, name) Novel.volumeMenu(plugin, ctx, first, last, name) end,
        groups = function() Novel.askGroups(plugin, ctx) end,
        update = function() plugin:update(ctx) end,
        range = function() plugin:askRange(ctx) end,
        mark = function() Novel.askMark(plugin, ctx) end,
        delete = function() plugin:askDeleteChapters(ctx) end,
    }
end

function Novel.showChapters(plugin, ctx)
    -- una novela guardada sin capítulos entra igual: ahí está "Actualizar"
    if #ctx.meta.chapters == 0 and not ctx.entry then return UI.notify(plugin, _("No hay capítulos")) end
    if ctx.screen then UIManager:close(ctx.screen) end
    ctx.screen, plugin.screen = nil, nil

    local ok, screen = pcall(Chapters.new, Chapters, {
        plugin = plugin,
        title = ctx.meta.title,
        data = function() return chapterData(ctx) end,
        actions = chapterActions(plugin, ctx),
        on_exit = function() ctx.chapter_menu = nil end,
    })
    if ok then
        plugin.menus[#plugin.menus + 1] = screen
        UIManager:show(screen)
    else
        -- si la pantalla propia fallara, la lista simple de KOReader
        logger.warn("LNReader: pantalla de capítulos no disponible", screen)
        screen = Lists.showList(plugin, ctx.meta.title, Novel.chapterItems(plugin, ctx))
    end
    ctx.chapter_menu = screen
    screen.close_callback = function()
        ctx.chapter_menu = nil
        Novel.showDetails(plugin, ctx)
    end
end

-- Repinta la lista de capítulos abierta (si la hay) sin cambiar de página.
function Novel.refreshChapters(plugin, ctx)
    local screen = ctx and ctx.chapter_menu
    if not screen then return end
    if screen.switchItemTable then
        screen:switchItemTable(nil, Novel.chapterItems(plugin, ctx), -1)
    else
        screen:reload()
    end
end

return Novel
