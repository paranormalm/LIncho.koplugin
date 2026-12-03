-- Document lifecycle: ready, close, preserve-session, startup housekeeping.
local ConfirmBox = require("ui/widget/confirmbox")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")

local Delete = require("lnr/actions/delete")
local History = require("lnr/data/history")
local Library = require("lnr/data/library")
local Preload = require("lnr/actions/preload")
local Progress = require("lnr/data/progress")
local Settings = require("lnr/data/settings")
local Strips = require("lnr/actions/strips")
local UI = require("lnr/screens/common")

local Lifecycle = {}

-- Chapters left by "next chapter at the end": closing them asks nothing (path -> true).
Lifecycle.quiet = {}

function Lifecycle.onReaderReady(plugin)
    local ok, err = pcall(function()
        local file = plugin.ui.document.file
        local entry, chapter = Library.owner(Settings.libraryDir(plugin), file)
        local pok, perr = pcall(Preload.opened, plugin, entry, chapter) -- manga: keep next chapters ready
        if not pok then logger.warn("LNReader: preload", perr) end
        if not entry then return end
        local sok, serr = pcall(Strips.onReaderReady, plugin, entry, chapter)
        if not sok then logger.warn("LNReader: tall strips", serr) end
        local lok, lerr = pcall(require("lnr/actions/nextchapter").land, plugin, chapter) -- after strips: previous chapter: first/last page
        if not lok then logger.warn("LNReader: previous chapter page", lerr) end
        if not chapter then Progress.unfinishOpened(plugin) end -- novel book, not a manga chapter
        -- para "Continuar leyendo" en la pantalla de inicio
        plugin.settings:saveSetting("last_novel", { source = entry.meta.source, id = entry.meta.id })
        plugin.settings:flush()
        plugin:setPending(Library.canonical(file), nil)
        Progress.setUpdated(plugin, file, nil)
        if Settings.hidesHistory(plugin) then History.ensureTop(file) end
        require("lnr/actions/continue").onReaderReady(plugin) -- "Continuar leyendo": go to the new chapter
    end)
    if not ok then logger.warn("LNReader: onReaderReady", err) end
end

function Lifecycle.onPreserveCurrentSession(plugin)
    plugin.reloading_document = true
end

-- A manga chapter closed: drop its decoded pages from KOReader's page cache (DocCache) at once.
-- KOReader keeps every rendered page until that cache is full (its budget is ~40 % of the RAM free
-- when KOReader started: on a 512 MB Kindle ~140 MB), also after the book is closed, and the next
-- chapter never uses them: that is the RAM that grows while reading manga and is not given back.
-- Each page is freed by the cache itself (its eviction frees the bitmap), no Lua GC needed.
-- KOReader saved the last shown page to its disk cache before this event: reopening the chapter
-- still shows it at once. Returns how many entries went (for the log / tests).
function Lifecycle.dropPages(file)
    local lru = require("document/doccache").cache
    if not (file and lru and lru.pairs and lru.delete) then return 0 end
    local needle = "|" .. file .. "|" -- every DocCache key of a document holds "|<its path>|"
    local keys = {}
    for key in lru:pairs() do -- collect first: deleting while walking the list breaks it
        if type(key) == "string" and key:find(needle, 1, true) then keys[#keys + 1] = key end
    end
    for _i, key in ipairs(keys) do lru:delete(key) end
    return #keys
end

function Lifecycle.onCloseDocument(plugin)
    if not plugin.reloading_document then pcall(Preload.closed) end
    local ok, err = pcall(function()
        local file = plugin.ui.document and plugin.ui.document.file
        local entry, chapter = nil, nil
        if file then entry, chapter = Library.owner(Settings.libraryDir(plugin), file) end
        if not entry then return end
        local path = Library.canonical(file)
        -- en este punto KOReader ya actualizó el historial: es seguro quitar la entrada
        if Settings.hidesHistory(plugin) then History.remove(path) end
        if plugin.reloading_document then return end
        if chapter then -- manga chapter (not a novel book, not a reload: those reuse their pages)
            local dok, derr = pcall(Lifecycle.dropPages, file)
            if not dok then logger.warn("LNReader: drop cached pages", derr) end
        end
        pcall(Strips.onClose, plugin, entry, chapter) -- saved by noteOpened below
        -- "leído hace…" y el último capítulo abierto (no cambia las marcas de leído)
        local noted, nerr = pcall(Progress.noteOpened, plugin, entry, chapter)
        if not noted then logger.warn("LNReader: last read time", nerr) end
        local mode = Settings.afterRead(plugin)
        if mode == "off" then return end
        local quiet = Lifecycle.quiet[path]
        Lifecycle.quiet[path] = nil
        if quiet and mode == "ask" then return plugin:setPending(path, nil) end -- kept, no question
        -- solo un libro terminado (cerrado en su última página) se borra o se pregunta
        if not Progress.isAtEnd(plugin) then return plugin:setPending(path, nil) end
        if mode == "auto" then plugin:setPending(path, true) end

        -- Diferido: después de este evento KOReader todavía guarda el .sdr.
        UIManager:scheduleIn(1, function()
            local done, e = pcall(function()
                local open = UI.openDocumentFile()
                if open and Library.isSameFile(open, path) then return plugin:setPending(path, nil) end
                if mode == "ask" then
                    UIManager:show(ConfirmBox:new{
                        text = chapter
                            and (_("Terminaste este capítulo. ¿Borrarlo junto con su progreso?\n\n")
                                .. entry.meta.title .. " · " .. chapter.name)
                            or (_("Terminaste este libro. ¿Borrarlo junto con su progreso?\nEl siguiente libro tendrá solo capítulos sin leer.\n\n")
                                .. entry.meta.title),
                        ok_text = _("Borrar"),
                        cancel_text = _("Conservar"),
                        ok_callback = function() Delete.finishedBook(plugin, path) end,
                    })
                elseif (plugin.settings:readSetting("pending_finished") or {})[path] then
                    plugin:setPending(path, nil)
                    Delete.finishedBook(plugin, path)
                end
            end)
            if not done then logger.warn("LNReader: borrado tras cerrar", e) end
        end)
    end)
    if not ok then logger.warn("LNReader: onCloseDocument", err) end
end

-- One-time cleanup (0.73.0): the novel background download was removed. Its staging folder only held
-- copies of chapters not yet added (they can be downloaded again); library books and .sdr are not touched.
function Lifecycle.dropPrefetch(plugin)
    if plugin.settings:readSetting("prefetch") ~= nil then
        plugin.settings:delSetting("prefetch")
        plugin.settings:flush()
    end
    local dir = require("datastorage"):getDataDir() .. "/cache/lectorincho/prefetch"
    if require("libs/libkoreader-lfs").attributes(dir, "mode") == "directory" then
        local ok, err = pcall(require("ffi/util").purgeDir, dir)
        if not ok then logger.warn("LNReader: old background download folder", err) end
    end
end

-- Al arrancar cada pantalla: borrados que quedaron pendientes y limpieza del historial.
function Lifecycle.housekeeping(plugin, current)
    local ok, err = pcall(function()
        current = UI.openDocumentFile() or current
        if current then current = Library.canonical(current) end
        local paths = {}
        for path in pairs(plugin.settings:readSetting("pending_finished") or {}) do paths[#paths + 1] = path end
        for _i, path in ipairs(paths) do
            plugin:setPending(path, nil)
            if path ~= current and Settings.afterRead(plugin) == "auto" then
                Delete.finishedBook(plugin, path)
            end
        end
        if Settings.hidesHistory(plugin) then History.sweep(Settings.libraryDir(plugin), current) end
        Preload.housekeeping() -- a manga preload cut off by a crash: its unfinished file
        Lifecycle.dropPrefetch(plugin)
    end)
    if not ok then logger.warn("LNReader: limpieza al arrancar", err) end
end

return Lifecycle