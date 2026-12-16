-- Entradas del menú de KOReader y ajustes del plugin.
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local _ = require("gettext")

local History = require("lnr/data/history")
local Health = require("lnr/data/health")
local Library = require("lnr/data/library")
local Lists = require("lnr/screens/lists")
local Settings = require("lnr/data/settings")
local Sites = require("lnr/data/sites")
local Shelf = require("lnr/screens/shelf")
local UI = require("lnr/screens/common")
local VERSION = require("lnr/version")
local UIManager = require("ui/uimanager")
-- "paranormalm/lnreader.koplugin": the same project the updater reads its releases from.
local REPO = require("lnr/data/updater").PAGE:match("github%.com/([^/]+/[^/]+)")
local sources = require("sources/init")

local Menu = {}

-- Changing the folder never moves books: the old ones (and their progress) stay where they were.
-- So: refuse the plugin folder (wiped by updates), and confirm with both counts before switching.
function Menu.askLibraryDir(plugin)
    local current = Settings.libraryDir(plugin)
    UI.ask(plugin, _("Carpeta de la biblioteca (ruta completa)"), current, function(dir)
        dir = dir:gsub("/+$", "")
        if dir == current then return end
        local inside = plugin.path and (dir .. "/"):sub(1, #plugin.path + 1) == plugin.path .. "/"
        if dir:sub(1, 1) ~= "/" or inside then
            return UI.notify(plugin, _("No se pudo usar esa carpeta"))
        end
        util.makePath(dir)
        if lfs.attributes(dir, "mode") ~= "directory" then
            return UI.notify(plugin, _("No se pudo usar esa carpeta"))
        end
        local old_n, new_n = #Library.shelf(current), #Library.shelf(dir)
        local function apply()
            plugin.settings:saveSetting("library_dir", dir)
            plugin.settings:flush()
            plugin:libraryChanged()
        end
        if old_n == 0 then return apply() end
        UIManager:show(require("ui/widget/confirmbox"):new{
            text = string.format(_("Tus %d novelas y mangas NO se mueven: se quedan en la carpeta vieja, con su progreso, y dejarás de verlos hasta que vuelvas a ella.\n\nEn la carpeta nueva hay %d.\n\n¿Cambiar de carpeta?"), old_n, new_n),
            ok_text = _("Cambiar"), cancel_text = _("Cancelar"),
            ok_callback = apply,
        })
    end)
end

-- Result of "Probar fuentes": one row per site; tap for the explanation.
function Menu.showSourceReport(plugin, report)
    local rows = {}
    for _i, row in ipairs(report.rows) do
        rows[#rows + 1] = { text = row.name, mandatory = Health.label(row.kind), callback = function()
            UI.notify(plugin, row.name .. "\n\n" .. row.text)
        end }
    end
    if #rows == 0 then return UI.notify(plugin, _("Prueba cancelada")) end
    local title = _("Prueba de fuentes")
    if report.cancelled then title = title .. " · " .. _("cancelada") end
    Lists.showList(plugin, title, rows)
end

function Menu.checkSources(plugin)
    require("lnr/actions/sitecheck").run(plugin, function(report) Menu.showSourceReport(plugin, report) end)
end

-- One source: on/off, include in search, address (only sources with `site`).
-- Nothing here deletes books: turning off only hides the source from the picker and menus.
-- AO3 account (lnr/data/ao3), like the Z-Library plugin: checked once with AO3; a wrong password
-- is not saved; if AO3 can't be reached the account is saved unchecked. Both AO3 sources share it.
local function ao3Login(plugin, user)
    local Ao3 = require("lnr/data/ao3")
    local MultiInputDialog = require("ui/widget/multiinputdialog")
    local dialog
    dialog = MultiInputDialog:new{
        title = _("Cuenta de AO3"),
        fields = {
            { text = user or "", hint = _("Usuario o correo") },
            { text = "", hint = _("Contraseña"), text_type = "password" },
        },
        buttons = {{
            { text = _("Cancelar"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Iniciar sesión"), is_enter_default = true, callback = function()
                local fields = dialog:getFields()
                local name = tostring(fields[1] or ""):match("^%s*(.-)%s*$")
                local pass = tostring(fields[2] or "")
                if name == "" or pass == "" then return UI.notify(plugin, _("Escribe el usuario y la contraseña")) end
                UIManager:close(dialog)
                local Download = require("lnr/actions/download")
                Download.online(plugin, function()
                    local res, err, cancelled = Download.fetch(plugin, _("Iniciando sesión en AO3…"), function()
                        local ok, e, rejected = Ao3.login(name, pass)
                        return { ok = ok == true, err = e, rejected = rejected == true }
                    end)
                    if cancelled then return end
                    if res and res.ok then
                        Sites.setAccount(Ao3.KEY, name, pass)
                        return UI.notify(plugin, _("Sesión iniciada en AO3 como ") .. name)
                    end
                    if res and res.rejected then return UI.notify(plugin, _("AO3 no aceptó el usuario o la contraseña. No se guardó nada.")) end
                    Sites.setAccount(Ao3.KEY, name, pass)
                    UI.notify(plugin, _("AO3 no respondió, así que no se pudo comprobar la cuenta. Se guardó y se usará al abrir una obra solo para usuarios.")
                        .. "\n\n" .. Health.strip(tostring(res and res.err or err)))
                end)
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

local function ao3AccountItem(plugin)
    local Ao3 = require("lnr/data/ao3")
    return {
        text_func = function() return _("Cuenta: ") .. (Ao3.user() or _("sin cuenta")) end,
        keep_menu_open = true,
        help_text = _("Para leer obras de AO3 solo para usuarios. La contraseña se guarda en el Kindle (en Ajustes de KOReader) para volver a entrar cuando AO3 cierre la sesión."),
        callback = function()
            local user = Ao3.user()
            if not user then return ao3Login(plugin) end
            local dialog
            dialog = require("ui/widget/buttondialog"):new{
                title = _("Cuenta de AO3: ") .. user,
                buttons = {{
                    { text = _("Cancelar"), callback = function() UIManager:close(dialog) end },
                    { text = _("Cambiar"), callback = function()
                        UIManager:close(dialog)
                        ao3Login(plugin, user)
                    end },
                    { text = _("Cerrar sesión"), callback = function()
                        UIManager:close(dialog)
                        Ao3.forget()
                        UI.notify(plugin, _("Sesión de AO3 cerrada. Se borró la contraseña guardada."))
                    end },
                }},
            }
            UIManager:show(dialog)
        end,
    }
end

local function sourceItems(plugin, source, on_change)
    local items = {
        {
            text = _("Activa"),
            keep_menu_open = true, stay = true,
            checked_func = function() return Sites.enabled(source.id) end,
            callback = function()
                local on = not Sites.enabled(source.id)
                if not on and #Sites.enabledList(sources) <= 1 then
                    UI.notify(plugin, _("Debe quedar al menos una fuente activa"))
                    return true
                end
                Sites.setEnabled(source.id, on)
                if on_change then on_change() end
            end,
        },
        {
            text = _("Incluir en búsqueda"),
            keep_menu_open = true, stay = true,
            checked_func = function() return Sites.inSearch(source.id) end,
            enabled_func = function() return Sites.enabled(source.id) end,
            callback = function()
                if not Sites.enabled(source.id) then return end
                Sites.setInSearch(source.id, not Sites.inSearch(source.id))
            end,
        },
    }
    local test = {
        text = _("Probar esta fuente"),
        keep_menu_open = true,
        help_text = _("Carga la lista, una novela y un capítulo de esta fuente. No guarda nada."),
        callback = function()
            require("lnr/actions/sitecheck").run(plugin, function(report)
                local row = report.rows[1]
                if not row then return UI.notify(plugin, _("Prueba cancelada")) end
                UI.notify(plugin, row.name .. "\n\n" .. row.text)
            end, source)
        end,
    }
    if source.account == "ao3" then items[#items + 1] = ao3AccountItem(plugin) end
    if not source.site then
        items[#items + 1] = test
        return items
    end
    items[#items + 1] = {
        text_func = function() return _("Dirección: ") .. source.address():gsub("^https?://", "") end,
        keep_menu_open = true,
        callback = function()
            UI.ask(plugin, _("Dirección del sitio"), source.address(), function(text)
                local site = Sites.normalize(text)
                if not site then return UI.notify(plugin, _("Esa dirección no es válida")) end
                Sites.setBase(source.id, site, source.site)
                UI.notify(plugin, _("Dirección guardada. Las obras guardadas la usarán al actualizar."))
            end)
        end,
    }
    items[#items + 1] = {
        text = _("Restaurar dirección"),
        keep_menu_open = true,
        enabled_func = function() return Sites.custom(source.id) end,
        callback = function()
            Sites.setBase(source.id, nil, source.site)
            UI.notify(plugin, _("Dirección original: ") .. source.site)
        end,
    }
    items[#items + 1] = test
    return items
end

-- Rakuyomi group: only when the Rakuyomi plugin is installed. Turning the bridge off only hides
-- its sources: manga already moved into our library, progress and .sdr files stay.
local function rakuyomiItems(plugin, on_change)
    local Bridge = require("lnr/data/rakuyomi")
    if not Bridge.installed() then return {} end
    local function refresh(prefix)
        -- Rakuyomi answers on the UI thread (up to its timeout): show a card so the Kindle doesn't look frozen.
        local card = require("lnr/screens/busy").show(nil, _("Buscando fuentes de Rakuyomi…"), nil, false)
        local ok, list, err = pcall(Bridge.refresh)
        card:close()
        if not ok then list, err = nil, list end
        sources.syncRakuyomi()
        if on_change then on_change() end
        if not list then return UI.notify(plugin, prefix .. "\n\n" .. tostring(err)) end
        UI.notify(plugin, string.format(_("%d fuentes de Rakuyomi. Cierra y vuelve a abrir Ajustes para verlas."), #list))
    end
    local items = {
        {
            text = _("Usar fuentes de Rakuyomi"),
            keep_menu_open = true, stay = true,
            checked_func = function() return Sites.bridge() end,
            mandatory_func = function() return Sites.bridge() and "✓" or _("apagado") end,
            callback = function()
                if Sites.bridge() then
                    local others = 0
                    for _j, s in ipairs(Sites.enabledList(sources)) do
                        if not s.rakuyomi then others = others + 1 end
                    end
                    if others == 0 then
                        UI.notify(plugin, _("Debe quedar al menos una fuente activa"))
                        return true
                    end
                    Sites.setBridge(false)
                    sources.syncRakuyomi()
                    if on_change then on_change() end
                    UI.notify(plugin, _("Puente apagado. Los capítulos ya descargados se quedan en tu biblioteca."))
                    return true
                end
                Sites.setBridge(true)
                refresh(_("Puente activado, pero Rakuyomi no respondió:"))
                return true
            end,
        },
        {
            text = _("Actualizar lista de Rakuyomi"),
            keep_menu_open = true,
            enabled_func = function() return Sites.bridge() end,
            callback = function()
                if not Sites.bridge() then return end
                refresh(_("No se pudo leer la lista:"))
                return true
            end,
        },
    }
    for _i, source in ipairs(sources) do
        if source.rakuyomi then
            items[#items + 1] = {
                text = source.name,
                mandatory_func = function() return Sites.enabled(source.id) and "✓" or _("apagada") end,
                sub_item_table = sourceItems(plugin, source, on_change),
            }
        end
    end
    return items
end

-- Suwayomi group: the server address (empty = off) and its sources. Turning it off only hides
-- them: manga already downloaded, progress and .sdr files stay.
local function suwayomiItems(plugin, on_change)
    local Bridge = require("lnr/data/suwayomi")
    -- Suwayomi answers over Wi-Fi on the UI thread (up to its timeout): show a card so the Kindle doesn't look frozen.
    local function fetchList(address)
        local card = require("lnr/screens/busy").show(nil, _("Buscando fuentes de Suwayomi…"), nil, false)
        local ok, list, err = pcall(Bridge.refresh, address)
        card:close()
        if not ok then return nil, list end
        return list, err
    end
    local function done(list, err, prefix)
        sources.syncRakuyomi()
        if on_change then on_change() end
        if not list then return UI.notify(plugin, prefix .. "\n\n" .. tostring(err)) end
        UI.notify(plugin, string.format(_("%d fuentes de Suwayomi. Cierra y vuelve a abrir Ajustes para verlas."), #list))
    end
    local items = {
        {
            text_func = function()
                local b = Sites.suwayomi()
                return _("Servidor: ") .. (b and Bridge.shown(b) or _("ninguno"))
            end,
            keep_menu_open = true,
            help_text = _("Dirección del PC con Suwayomi en tu Wi-Fi, por ejemplo 192.168.1.10:4567 (no sirve 127.0.0.1). Con usuario: usuario:clave@192.168.1.10:4567. Déjala vacía para apagarlo."),
            callback = function()
                UI.ask(plugin, _("Dirección de Suwayomi"), Sites.suwayomi() or "", function(text)
                    if tostring(text or ""):match("^%s*$") then
                        if Sites.suwayomi() then
                            local others = 0
                            for _j, s in ipairs(Sites.enabledList(sources)) do
                                if not s.suwayomi then others = others + 1 end
                            end
                            if others == 0 then return UI.notify(plugin, _("Debe quedar al menos una fuente activa")) end
                        end
                        Sites.setSuwayomi(nil)
                        sources.syncRakuyomi()
                        if on_change then on_change() end
                        return UI.notify(plugin, _("Suwayomi apagado. Los capítulos ya descargados se quedan en tu biblioteca."))
                    end
                    local b = Bridge.normalize(text)
                    if not b then return UI.notify(plugin, _("Esa dirección no es válida")) end
                    require("lnr/actions/download").online(plugin, function()
                        local list, err = fetchList(b)
                        done(list, err, _("Suwayomi no respondió (no se guardó la dirección):"))
                    end)
                end)
            end,
        },
        {
            text = _("Actualizar lista de Suwayomi"),
            keep_menu_open = true,
            enabled_func = function() return Sites.suwayomi() ~= nil end,
            callback = function()
                if not Sites.suwayomi() then return end
                require("lnr/actions/download").online(plugin, function()
                    local list, err = fetchList()
                    done(list, err, _("No se pudo leer la lista:"))
                end)
                return true
            end,
        },
    }
    for _i, source in ipairs(sources) do
        if source.suwayomi then
            items[#items + 1] = {
                text = source.name,
                mandatory_func = function() return Sites.enabled(source.id) and "✓" or _("apagada") end,
                sub_item_table = sourceItems(plugin, source, on_change),
            }
        end
    end
    return items
end

-- "Fuentes": one box per kind (Novelas, Manga), then Rakuyomi (only if installed) and "Probar fuentes".
local function kindItems(plugin, kind, on_change)
    local items = {}
    for _i, source in ipairs(sources) do
        if source.kind == kind and not source.rakuyomi and not source.suwayomi then
            items[#items + 1] = {
                text = source.name,
                mandatory_func = function() return Sites.enabled(source.id) and "✓" or _("apagada") end,
                sub_item_table = sourceItems(plugin, source, on_change),
            }
        end
    end
    return items
end

local function kindCount(kind)
    local on, all = 0, 0
    for _i, source in ipairs(sources) do
        if source.kind == kind and not source.rakuyomi and not source.suwayomi then
            all = all + 1
            if Sites.enabled(source.id) then on = on + 1 end
        end
    end
    return string.format(_("%d de %d"), on, all)
end

local function sourcesMenu(plugin, on_change)
    local items = {
        { text = _("Novelas"), sub_item_table = kindItems(plugin, "novel", on_change),
            mandatory_func = function() return kindCount("novel") end },
        { text = _("Manga"), sub_item_table = kindItems(plugin, "manga", on_change),
            mandatory_func = function() return kindCount("manga") end },
    }
    local raku = rakuyomiItems(plugin, on_change)
    if #raku > 0 then
        items[#items + 1] = { text = _("Rakuyomi"), sub_item_table = raku,
            mandatory_func = function() return Sites.bridge() and _("Sí") or _("No") end }
    end
    items[#items + 1] = { text = _("Suwayomi"), sub_item_table = suwayomiItems(plugin, on_change),
        mandatory_func = function() return Sites.suwayomi() and _("Sí") or _("No") end }
    return items
end

-- Short value shown next to each setting (right side in the KOReader menu, after "·" on Home).
local AFTER_SHORT = { off = _("No borrar"), ask = _("Preguntar"), auto = _("Borrar") }

local function sourcesCount()
    return string.format(_("%d de %d"), #Sites.enabledList(sources), #sources)
end

local function shortDir(dir)
    local last = dir:match("([^/]+)/*$") or dir
    return last == dir and dir or ("…/" .. last)
end

-- On/off setting: stays open after a tap (KOReader menu and Home).
local function toggle(plugin, text, key, is_on, help, after)
    return {
        text = text, help_text = help,
        keep_menu_open = true, stay = true,
        checked_func = function() return is_on(plugin) end,
        callback = function()
            local on = not is_on(plugin)
            plugin.settings:saveSetting(key, on)
            plugin.settings:flush()
            if after then after(on) end
        end,
    }
end

-- Pick one of several values: a submenu with checkmarks.
local function choice(plugin, text, key, options, current, short, help, after)
    local sub = {}
    for i, option in ipairs(options) do
        sub[i] = {
            text = option[2],
            checked_func = function() return current(plugin) == option[1] end,
            callback = function()
                plugin.settings:saveSetting(key, option[1])
                if after then after() end
                plugin.settings:flush()
            end,
        }
    end
    return { text = text, help_text = help, sub_item_table = sub,
        mandatory_func = function() return short(current(plugin)) end }
end

-- Novelas / Manga > "Capítulos al pulsar Leer" (Info "Leer" with nothing downloaded).
local function readChaptersItem(plugin, manga)
    local recommended = manga and 3 or 10
    local options = {}
    for i, n in ipairs(Settings.READ_CHAPTERS) do
        options[i] = { n, n == 0 and _("Preguntar")
            or string.format(n == recommended and _("%d (recomendado)") or "%d", n) }
    end
    return choice(plugin, _("Capítulos al pulsar Leer"), manga and "read_chapters_manga" or "read_chapters",
        options, function(p) return Settings.readChapters(p, manga) end,
        function(n) return n == 0 and _("Preguntar") or tostring(n) end,
        manga and _("Al pulsar Leer en un manga sin nada descargado, se descargan estos capítulos y se abre el primero sin leer. Cada capítulo de manga tarda y ocupa bastante. «Preguntar» muestra el menú de antes.")
            or _("Al pulsar Leer en una novela sin nada descargado, se descargan estos capítulos y se abre el libro. «Preguntar» muestra el menú de antes."))
end

-- Ajustes > Novelas: settings used only for novels.
-- Novelas > "Frases a quitar…": la lista de "Limpiar texto del sitio", una frase por línea,
-- en un cuadro de texto a pantalla completa. Restablecer = volver a la lista de fábrica.
local function phrasesItem(plugin)
    return {
        text = _("Frases a quitar…"),
        keep_menu_open = true,
        mandatory_func = function() return tostring(#Settings.cleanPhrases(plugin)) end,
        help_text = _("Una frase por línea. Se quita cada línea corta del capítulo que empiece por una de ellas (da igual mayúsculas y tildes). Si la frase acaba en «:» o en «...» (por ejemplo «NOVA:»), se quita el párrafo entero aunque sea largo, como las notas del traductor. Las líneas que son solo una dirección web también se quitan."),
        callback = function(after)
            local dialog
            local function done(list)
                UIManager:close(dialog)
                if list then plugin.settings:saveSetting("clean_phrases", list)
                else plugin.settings:delSetting("clean_phrases") end
                plugin.settings:flush()
                if type(after) == "function" then after()
                elseif type(after) == "table" and after.updateItems then after:updateItems() end
            end
            dialog = require("ui/widget/inputdialog"):new{
                title = _("Frases a quitar"),
                input = table.concat(Settings.cleanPhrases(plugin), "\n"),
                fullscreen = true, allow_newline = true,
                buttons = {{
                    { text = _("Cancelar"), id = "close", callback = function() UIManager:close(dialog) end },
                    { text = _("Restablecer"), callback = function() done(nil) end },
                    { text = _("Guardar"), callback = function()
                        local list = {}
                        for line in dialog:getInputText():gmatch("[^\n]+") do
                            line = line:match("^%s*(.-)%s*$")
                            if line ~= "" then list[#list + 1] = line end
                        end
                        done(list)
                    end },
                }},
            }
            UIManager:show(dialog)
            dialog:onShowKeyboard()
        end,
    }
end

local function novelItems(plugin)
    return {
        readChaptersItem(plugin, false),
        toggle(plugin, _("Imágenes en capítulos"), "novel_pictures", Settings.novelPictures,
            _("Apagado: los capítulos nuevos se bajan sin imágenes (más rápido, libros más pequeños). Las imágenes ya guardadas se quedan, y «Bajar imágenes que faltan» las trae a mano. No afecta al manga.")),
        toggle(plugin, _("Limpiar texto del sitio"), "clean_text", Settings.cleansText,
            _("Quita de los capítulos las líneas de publicidad del sitio («Léelo en…», Discord, Patreon, direcciones web). Se aplica al armar el libro: los capítulos guardados no cambian, y un libro ya hecho se limpia la próxima vez que se rehace (al llegar capítulos nuevos).")),
        phrasesItem(plugin),
    }
end

-- Ajustes > Lectura: shared by novels and manga.
local function readingItems(plugin)
    return {
        choice(plugin, _("Al terminar un libro"), "after_read", Settings.AFTER_READ, Settings.afterRead,
            function(v) return AFTER_SHORT[v] or "" end, nil,
            function() plugin.settings:saveSetting("pending_finished", {}) end),
        toggle(plugin, _("Al cerrar, volver a LectorIncho"), "return_to_app", Settings.returnsToApp,
            _("Al cerrar un libro abierto desde LectorIncho, vuelves a la pantalla de la que venías (Inicio, Info o Capítulos) en vez del explorador de archivos. Los libros abiertos desde el explorador no cambian.")),
        toggle(plugin, _("Ocultar del historial de KOReader"), "hide_history", Settings.hidesHistory, nil,
            function(hide)
                if not hide then return end
                local open = UI.openDocumentFile()
                if open and Library.owner(Settings.libraryDir(plugin), open) then History.ensureTop(open) end
                History.sweep(Settings.libraryDir(plugin), open)
            end),
        toggle(plugin, _("Tocar novela en historial abre Info"), "open_in_info_shortcut", Settings.openInInfoShortcut,
            _("Al tocar una novela de LectorIncho en el historial de KOReader se abre su pantalla de Info en vez del libro. Manga y otros libros se abren normal.")),
    }
end

-- Manga > "Capítulos a precargar" (0-10, step 1): a number picker; 0 = off.
local function preloadItem(plugin)
    local function short()
        local n = Settings.preloadManga(plugin)
        return n == 0 and _("No") or tostring(n)
    end
    return {
        text = _("Capítulos a precargar"),
        mandatory_func = short,
        keep_menu_open = true,
        help_text = _("Mientras lees un capítulo de manga, los siguientes se descargan solos en segundo plano, uno a uno (solo con Wi-Fi ya conectado). Respeta «Espacio mínimo libre» y «Límite de manga». Al cerrar el capítulo se detiene. 0 = apagado."),
        callback = function(after)
            UIManager:show(require("ui/widget/spinwidget"):new{
                title_text = _("Capítulos a precargar"),
                info_text = _("0 = apagado"),
                value = Settings.preloadManga(plugin),
                value_min = 0, value_max = Settings.PRELOAD_MAX,
                value_step = 1, value_hold_step = 1, precision = "%d",
                default_value = 0,
                ok_text = _("Guardar"), cancel_text = _("Cancelar"),
                callback = function(spin)
                    plugin.settings:saveSetting("preload_manga", spin.value)
                    plugin.settings:flush()
                    if type(after) == "function" then after()
                    elseif type(after) == "table" and after.updateItems then after:updateItems() end
                end,
            })
        end,
    }
end

local function mangaItems(plugin)
    return {
        toggle(plugin, _("Aligerar páginas grandes"), "shrink_pages", Settings.shrinksPages,
            _("Al descargar manga, las páginas WebP grandes se guardan como JPG del tamaño de la pantalla. Pasan más rápido en el Kindle; la descarga tarda un poco más. No cambia los capítulos ya descargados.")),
        toggle(plugin, _("Tiras largas en modo continuo"), "tall_scroll", Settings.scrollsStrips,
            _("La primera vez que abres un capítulo con páginas muy altas (webtoon), se lee en modo continuo y a lo ancho. Si lo vuelves a modo página, ese manga se queda en modo página.")),
        toggle(plugin, _("Pasar al siguiente capítulo al terminar"), "auto_next_manga", Settings.autoNextManga,
            _("Al pasar la última página de un capítulo, se abre el siguiente. Si no está descargado, se descarga primero (necesita Wi-Fi). Con «Al terminar» en «Preguntar», el capítulo terminado se conserva sin preguntar.")),
        preloadItem(plugin),
        readChaptersItem(plugin, true),
    }
end

-- Ajustes > Almacenamiento > "Espacio mínimo libre" (manga downloads ask below it).
function Menu.minFreeItem(plugin)
    local options = {}
    for i, mb in ipairs(Settings.MIN_FREE) do
        options[i] = { mb, mb == 0 and _("Sin aviso") or (mb >= 1000 and "1 GB" or (mb .. " MB")) }
    end
    return choice(plugin, _("Espacio mínimo libre"), "min_free", options, Settings.minFree,
        function(mb) return mb == 0 and _("No") or (mb >= 1000 and "1 GB" or (mb .. " MB")) end,
        _("Antes de descargar manga, si al Kindle le quedaría menos espacio libre que esto, se pregunta primero."))
end

-- Ajustes > Almacenamiento > "Límite de manga" (auto-delete of read chapters).
function Menu.mangaCapItem(plugin)
    local options = {}
    for i, gb in ipairs(Settings.MANGA_CAP) do
        options[i] = { gb, gb == 0 and _("Sin límite") or (gb .. " GB") }
    end
    return choice(plugin, _("Límite de manga"), "manga_cap", options, Settings.mangaCap,
        function(gb) return gb == 0 and _("No") or (gb .. " GB") end,
        _("Al terminar una descarga de manga, si los mangas ocupan más que esto, se borran solos los capítulos LEÍDOS más antiguos (con su progreso). Nunca se borran capítulos sin leer ni el que está abierto. Si solo quedan sin leer, solo avisa."))
end

-- Ajustes > App: library folder, updates, version.
local function timingItems(plugin)
    local Timing = require("lnr/actions/timing")
    return {
        toggle(plugin, _("Guardar tiempos"), "timing_log", function(p) return p.settings:readSetting("timing_log") == true end,
            _("Mide tiempos y memoria de todo el plugin. Encendido va un poco más lento; apagado no cuesta nada (al apagarlo, reinicia KOReader para quitarlo del todo). Archivo: koreader/lectorincho-timing.log"),
            function(on) if on then Timing.start() end end),
        { text = _("Enviar registro"), keep_menu_open = true,
            help_text = _("Sube el resumen y lo último del registro a bpa.st (caduca en 1 semana; quien tenga el enlace puede leerlo) y muestra un código para dárselo a Claude."),
            callback = function() Menu.sendTimingLog(plugin) end },
        { text = _("Ver resumen"), keep_menu_open = true, callback = function()
            UIManager:show(require("ui/widget/textviewer"):new{
                title = _("Resumen de tiempos y memoria"), text = Timing.report(),
            })
        end },
        { text = _("Borrar registro"), keep_menu_open = true, callback = function()
            Timing.clear()
            UI.notify(plugin, _("Registro borrado."))
        end },
    }
end

-- Uploads the timing report (network in a subprocess) and shows the code to pass on.
function Menu.sendTimingLog(plugin)
    local Timing = require("lnr/actions/timing")
    plugin:online(function()
        local text = Timing.report(Timing.UPLOAD_BYTES)
        local res, err, cancelled = plugin:fetch(_("Enviando registro…"), function() return Timing.upload(text) end)
        if cancelled then return end
        if not res then return UI.notify(plugin, err or _("No se pudo enviar el registro.")) end
        local msg = string.format(_("Registro enviado.\n\nCódigo: %s\nDale este código a Claude.\n\n%s\nCaduca: %s"),
            res.code or "?", res.url, res.expires or "?")
        if res.short then msg = msg .. _("\n(Solo el principio: el sitio grande no respondió)") end
        local dialog
        dialog = require("ui/widget/buttondialog"):new{
            title = msg,
            buttons = { {
                { text = _("Ver QR"), callback = function()
                    UIManager:close(dialog)
                    local ok, QR = pcall(require, "ui/widget/qrmessage")
                    if not ok then return UI.notify(plugin, res.url) end
                    local Screen = require("device").screen
                    local side = math.floor(math.min(Screen:getWidth(), Screen:getHeight()) * 0.6)
                    UIManager:show(QR:new{ text = res.url, width = side, height = side })
                end },
                { text = _("Cerrar"), callback = function() UIManager:close(dialog) end },
            } },
        }
        UIManager:show(dialog)
    end)
end

local function appItems(plugin)
    return {
        {
            text = _("Carpeta de la biblioteca"),
            mandatory_func = function() return shortDir(Settings.libraryDir(plugin)) end,
            keep_menu_open = true,
            callback = function() Menu.askLibraryDir(plugin) end,
        },
        toggle(plugin, _("Cargar portadas"), "load_covers", Settings.loadsCovers,
            _("Apagado: las listas no descargan ni dibujan portadas (más rápido con Wi-Fi lento y menos destellos). La portada dentro del libro se mantiene."),
            function(on) Settings.covers_on = on end),
        { text = _("Rehacer libros de novelas"), keep_menu_open = true,
            help_text = _("Vuelve a generar el libro de cada novela con los capítulos ya guardados, para aplicar la limpieza de texto actual. No descarga nada y conserva la posición de lectura. Se salta el libro abierto."),
            callback = function() require("lnr/actions/rebuild").ask(plugin) end },
        { text = _("Buscar actualizaciones"), callback = function()
            require("lnr/actions/update").check(plugin)
        end },
        {
            text = "github.com/" .. REPO,
            keep_menu_open = true,
            help_text = _("Toca para ver un código QR y abrir la página del proyecto en el móvil."),
            callback = function()
                local ok, QR = pcall(require, "ui/widget/qrmessage")
                if not ok then return UI.notify(plugin, "https://github.com/" .. REPO) end
                local Screen = require("device").screen
                local side = math.floor(math.min(Screen:getWidth(), Screen:getHeight()) * 0.6)
                UIManager:show(QR:new{ text = "https://github.com/" .. REPO, width = side, height = side })
            end,
        },
        { text = _("Registro de tiempos"), sub_item_table = timingItems(plugin),
            help_text = _("Para medir la fluidez: guarda cuánto tarda cada paso y cuánta memoria usa, y lo envía con un código.") },
        { text = _("Versión ") .. VERSION, enabled_func = function() return false end },
    }
end

local function freeSpace(plugin)
    local Storage = require("lnr/data/storage")
    local free = Storage.free(Settings.libraryDir(plugin))
    return free and string.format(_("%s libres"), Storage.format(free)) or _("Espacio y limpieza")
end

-- Ajustes del plugin, por categorías: los usan el menú de KOReader y la pantalla de inicio.
-- New settings go into the right category (or a new one here), never at the top level.
-- on_change: called after a source is turned on or off (Home redraws its source name).
function Menu.settingsItems(plugin, on_change)
    local fuentes = sourcesMenu(plugin, on_change)
    fuentes[#fuentes + 1] = { text = _("Probar fuentes"), callback = function() Menu.checkSources(plugin) end }
    -- icon and detail_func: only the settings screen (tiles) uses them; the KOReader menu ignores them.
    return {
        { text = _("Novelas"), icon = "novel", sub_item_table = novelItems(plugin),
            detail_func = function() return _("Descargas") end },
        { text = _("Manga"), icon = "manga", sub_item_table = mangaItems(plugin),
            detail_func = function() return _("Páginas y tiras") end },
        { text = _("Lectura"), icon = "bookmark", sub_item_table = readingItems(plugin),
            detail_func = function() return _("Al terminar, leídos") end },
        { text = _("Fuentes"), icon = "sources", sub_item_table = fuentes, mandatory_func = sourcesCount,
            detail_func = function() return string.format(_("%s activas"), sourcesCount()) end },
        { text = _("Almacenamiento"), icon = "storage", keep_menu_open = true,
            help_text = _("Espacio que ocupa cada novela y manga, espacio libre, limpieza de restos, aviso de poco espacio y límite de manga."),
            detail_func = function() return freeSpace(plugin) end,
            callback = function(back)
                require("lnr/screens/storage").show(plugin, type(back) == "function" and back or nil)
            end },
        { text = _("App"), icon = "app", sub_item_table = appItems(plugin), about = true,
            detail_func = function() return _("Versión ") .. VERSION end },
    }
end

function Menu.build(plugin)
    -- One short level (the home screen's Configuración tile has the settings and sources).
    local items = {
        { text = _("Abrir LectorIncho"), callback = function() require("lnr/screens/home").show(plugin) end },
        { text = _("Mi Biblioteca"), callback = function() Shelf.showLibrary(plugin) end },
        { text = _("Buscar novelas o manga"), callback = function() require("lnr/screens/home").search(plugin) end },
        { text = _("Buscar capítulos nuevos"), callback = function() Shelf.checkNew(plugin) end },
    }
    return {
        lnreader = {
            text = _("LectorIncho (novelas)"),
            sorting_hint = "search",
            sub_item_table = items,
        },
    }
end

return Menu
