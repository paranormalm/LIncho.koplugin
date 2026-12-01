-- Back to LectorIncho after closing a book it opened (setting `return_to_app`, on by default).
-- KOReader has no "previous screen": every close (menu icon, Back, end-of-book screen) closes the
-- reader and then builds a new FileManager, whose LNReader instance calls `resume` on its first tick.
-- State lives in this module (one per process), so it survives the reader -> file browser switch;
-- a restart forgets it. Only books opened through `UI.open` are followed.
local logger = require("logger")

local Library = require("lnr/data/library")
local Settings = require("lnr/data/settings")

local GoBack = {}

local target  -- { from = "home"|"details"|"chapters", dir = novel folder }
local opening -- path passed to UI.open, until its ReaderReady
local book    -- path of the open book that `target` belongs to
local pending -- target to show once the file browser appears

-- Where the user is right now: the screen on top of the plugin's stack.
local function screenOnTop(plugin)
    if plugin.screen then return "details" end
    local top = plugin.menus and plugin.menus[#plugin.menus]
    if not top then return "home" end
    local mt = getmetatable(top)
    if mt == require("lnr/screens/chapters") then return "chapters" end
    if mt == require("lnr/screens/home") then return "home" end
    return "details" -- Library, search, Populares: the novel's Info screen
end

-- UI.open, before it closes the plugin screens.
function GoBack.opening(plugin, path)
    local ok, err = pcall(function()
        local canon = Library.canonical(path)
        -- from inside our book with no plugin screen open (manga next chapter): keep where we came from
        local open = require("lnr/screens/common").openDocumentFile()
        if target and book and open and Library.isSameFile(book, open)
            and not plugin.screen and #(plugin.menus or {}) == 0 then
            opening = canon
            return
        end
        local entry = Library.owner(Settings.libraryDir(plugin), path)
        target = entry and { from = screenOnTop(plugin), dir = entry.dir } or nil
        opening = target and canon or nil
    end)
    if not ok then logger.warn("LNReader: go back (open)", err) target, opening = nil, nil end
end

-- ReaderReady: a book we did not open (file browser, History, another plugin) drops the target.
function GoBack.ready(file)
    pending = nil
    local canon = file and Library.canonical(file)
    if canon and opening and Library.isSameFile(opening, canon) then
        book, opening = canon, nil
    elseif not (canon and book and Library.isSameFile(book, canon)) then -- a reload keeps it
        target, book, opening = nil, nil, nil
    end
end

-- CloseDocument (not for reloads: `reloading` true).
function GoBack.closed(file, reloading)
    if reloading or not (target and book and file) then return end
    if Library.isSameFile(book, Library.canonical(file)) then pending = target end
end

-- First tick of a new file browser (after housekeeping, so auto-deleted books are already gone).
function GoBack.resume(plugin)
    local t = pending
    pending = nil
    if not t then return end
    target, book, opening = nil, nil, nil
    if not Settings.returnsToApp(plugin) then return end
    local ok, err = pcall(function()
        require("lnr/screens/home").show(plugin) -- Back from Info/Capítulos lands here
        if t.from == "home" then return end
        local entry = Library.load(t.dir)
        if not entry or entry.broken then return end
        local ctx = { entry = entry, meta = entry.meta }
        local Novel = require("lnr/screens/novel")
        if t.from == "chapters" then
            Novel.showDetails(plugin, ctx) -- Capítulos replaces it and comes back to it
            Novel.showChapters(plugin, ctx)
        else
            Novel.showDetails(plugin, ctx)
        end
    end)
    if not ok then logger.warn("LNReader: go back", err) end
end

-- Tests only.
function GoBack._state() return { target = target, opening = opening, book = book, pending = pending } end

return GoBack
