-- One-time move from the old "lnreader" names to "lectorincho" (0.97.0). No screens.
-- Moves: settings/lnreader.lua, koreader/lnreader/ (library + cookies), cache/lnreader/,
-- the timing log, and the plugin folder lnreader.koplugin -> lectorincho.koplugin.
-- Every step is a single rename (atomic on one disk) and only when the new name is free.
-- If the library cannot be moved it stays where it is and the setting points to it.
local DataStorage = require("datastorage")
local lfs = require("libs/libkoreader-lfs")
local ffiUtil = require("ffi/util")
local logger = require("logger")
local util = require("util")

local Migrate = {}

Migrate.OLD, Migrate.NEW = "lnreader", "lectorincho"

local function exists(p) return lfs.attributes(p, "mode") ~= nil end
local function isDir(p) return lfs.attributes(p, "mode") == "directory" end

local function isEmptyDir(p)
    if not isDir(p) then return false end
    for name in lfs.dir(p) do
        if name ~= "." and name ~= ".." then return false end
    end
    return true
end

-- Renames old to new only when old exists and new is free (an empty folder counts as free).
local function move(old, new)
    if not exists(old) then return false end
    if isEmptyDir(new) then lfs.rmdir(new) end
    if exists(new) then return false end
    local parent = new:match("^(.*)/[^/]+$")
    if parent and not isDir(parent) then util.makePath(parent) end
    local ok, err = os.rename(old, new)
    if not ok then logger.warn("LectorIncho: could not move", old, err) end
    return ok and true or false
end

local function replacePrefix(s, old, new)
    if type(s) == "string" and s:sub(1, #old) == old then return new .. s:sub(#old + 1) end
    return s
end

local data_dir_root, data_dir_new -- cached once the new folder is known to exist (it never goes away)
-- Folder for our data (library default, cookies): the new one, unless only the old one exists yet.
function Migrate.dataDir()
    local root = DataStorage:getFullDataDir()
    if data_dir_new and data_dir_root == root then return data_dir_new end
    local new, old = root .. "/" .. Migrate.NEW, root .. "/" .. Migrate.OLD
    if isDir(new) then data_dir_root, data_dir_new = root, new return new end
    return isDir(old) and old or new
end

-- Before the settings file is opened (any screen).
function Migrate.settingsFile()
    local dir = DataStorage:getSettingsDir()
    local old, new = dir .. "/" .. Migrate.OLD .. ".lua", dir .. "/" .. Migrate.NEW .. ".lua"
    if exists(new) or not exists(old) then return end
    if move(old, new) then move(old .. ".old", new .. ".old") end
end

-- Paths saved as table keys (updated_books, pending_finished): rewrite the old folder prefix.
local function rekey(settings, key, old, new)
    local t = settings:readSetting(key)
    if type(t) ~= "table" then return end
    local out, changed = {}, false
    for k, v in pairs(t) do
        local nk = replacePrefix(k, old, new)
        if nk ~= k then changed = true end
        out[nk] = v
    end
    if changed then settings:saveSetting(key, out) end
end

-- KOReader's own records that hold full book paths (what its file browser does on a folder rename).
local function updateKOReader(ui, old, new)
    local olds, news = old .. "/", new .. "/"
    pcall(function() require("readhistory"):updateItemsByPath(olds, news) end)
    pcall(function() require("readcollection"):updateItemsByPath(olds, news) end)
    pcall(function()
        if ui and ui.folder_shortcuts then ui.folder_shortcuts:updateItemsByPath(old, new) end
    end)
    for _, key in ipairs({ "lastfile", "lastdir", "home_dir" }) do
        local v = G_reader_settings:readSetting(key)
        local nv = v == old and new or replacePrefix(v, olds, news)
        if nv ~= v then G_reader_settings:saveSetting(key, nv) end
    end
    -- .sdr kept in koreader/docsettings/<book path> ("dir" location): move that folder too.
    -- ("doc" .sdr sit next to the books and move with them; "hash" ones do not depend on the path.)
    local ds = DataStorage:getDocSettingsDir()
    move(ds .. old, ds .. new)
end

-- Library folder. Only when it is the default one (not a folder the user picked).
local function moveLibrary(plugin)
    local root = DataStorage:getFullDataDir()
    local old, new = root .. "/" .. Migrate.OLD, root .. "/" .. Migrate.NEW
    if not isDir(old) then return false end
    local s = plugin.settings
    local real_old = ffiUtil.realpath(old) or old
    local custom
    for _, key in ipairs({ "library_dir", "download_dir" }) do
        local v = s:readSetting(key)
        if v then
            local rv = ffiUtil.realpath(v) or v
            if rv == real_old or v == old then s:delSetting(key) else custom = true end
        end
    end
    if custom then
        -- user picked another library folder: only cookies live here
        if move(old .. "/cookies", new .. "/cookies") then lfs.rmdir(old) end
        s:flush()
        return false
    end
    if not move(old, new) then
        s:saveSetting("library_dir", old) -- keep using it: nothing is lost
        s:flush()
        return false
    end
    local real_new = ffiUtil.realpath(new) or new
    for _, key in ipairs({ "updated_books", "pending_finished" }) do
        rekey(s, key, real_old .. "/", real_new .. "/")
        if real_old ~= old then rekey(s, key, old .. "/", new .. "/") end
    end
    s:flush()
    updateKOReader(plugin.ui, old, new)
    if real_old ~= old then updateKOReader(plugin.ui, real_old, real_new) end
    pcall(function() require("lnr/data/library").forget() end)
    return true
end

-- Plugin folder. Returns true when KOReader must restart (files moved under the running plugin).
local function movePlugin(plugin)
    if type(plugin.path) ~= "string" then return false end
    local dir, base = plugin.path:gsub("/+$", ""):match("^(.*)/([^/]+)$")
    if not dir then return false end
    local old, new = dir .. "/" .. Migrate.OLD .. ".koplugin", dir .. "/" .. Migrate.NEW .. ".koplugin"
    if base == Migrate.OLD .. ".koplugin" then
        -- updated by an old version: the new files are still in the old folder
        if not move(old, new) then return false end
        local from, to = old .. "/", new .. "/"
        local parts = {}
        for p in (package.path .. ";"):gmatch("([^;]*);") do parts[#parts + 1] = replacePrefix(p, from, to) end
        package.path = table.concat(parts, ";")
        plugin.path = new
        return true
    elseif base == Migrate.NEW .. ".koplugin" and isDir(old) then
        -- both folders present: KOReader would load both. Park the old one where it is not loaded.
        local aside = old .. ".old"
        if exists(aside) then pcall(ffiUtil.purgeDir, aside) end
        return move(old, aside)
    end
    return false
end

-- From the file browser only (no book open), once per KOReader start.
local done = false
function Migrate.run(plugin)
    if done then return false end
    if plugin.ui and plugin.ui.document then return false end
    local ok_reader, ReaderUI = pcall(require, "apps/reader/readerui")
    if ok_reader and ReaderUI and ReaderUI.instance then return false end
    done = true
    local restart = false
    local ok, err = pcall(moveLibrary, plugin)
    if not ok then logger.warn("LectorIncho: library move", err) end
    pcall(function()
        local data = DataStorage:getDataDir()
        local old_cache = data .. "/cache/" .. Migrate.OLD
        if not move(old_cache, data .. "/cache/" .. Migrate.NEW) and isDir(old_cache) then
            ffiUtil.purgeDir(old_cache) -- only temporary files (covers, pictures, preload state)
        end
        move(data .. "/" .. Migrate.OLD .. "-timing.log", data .. "/" .. Migrate.NEW .. "-timing.log")
        move(data .. "/" .. Migrate.OLD .. "-timing.stats", data .. "/" .. Migrate.NEW .. "-timing.stats")
    end)
    local ok2, res = pcall(movePlugin, plugin)
    if ok2 then restart = res else logger.warn("LectorIncho: plugin folder move", res) end
    return restart
end

return Migrate
