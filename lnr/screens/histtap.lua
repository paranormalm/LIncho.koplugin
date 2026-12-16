-- History tap shortcut (setting `open_in_info_shortcut`, off by default).
-- Wraps KOReader's FileManagerHistory.onMenuSelect (History list taps only; the plugin's own
-- "Leer"/"Continuar" go through UI.open and never pass here). A plugin NOVEL opens its Info screen;
-- manga, other books and the book already open keep KOReader's normal tap. Reads only: no .sdr or progress.
local HistTap = {}

local current -- last plugin instance (one per FileManager/ReaderUI); the hook is installed once

-- Returns the novel entry to show, or nil = let KOReader open the file.
function HistTap.target(plugin, file)
    local Settings = require("lnr/data/settings")
    if not plugin or not plugin.settings or not Settings.openInInfoShortcut(plugin) then return nil end
    local doc = plugin.ui and plugin.ui.document
    if doc and doc.file and require("lnr/data/library").isSameFile(doc.file, file) then return nil end
    local Library = require("lnr/data/library")
    local root = Settings.libraryDir(plugin)
    local entry = root and Library.owner(root, file)
    if not entry or Library.isManga(entry.meta) then return nil end
    return entry
end

function HistTap.install(plugin)
    current = plugin
    local ok, FMH = pcall(require, "apps/filemanager/filemanagerhistory")
    if not ok or type(FMH) ~= "table" or FMH._lnr_histtap then return end
    local orig = FMH.onMenuSelect
    if type(orig) ~= "function" then return end
    FMH._lnr_histtap = true
    -- `self` is the History list (BookList): it has close_callback
    FMH.onMenuSelect = function(self, item)
        local okt, entry = pcall(HistTap.target, current, item and item.file)
        if not (okt and entry) then return orig(self, item) end
        if self.close_callback then self.close_callback() end
        require("lnr/screens/novel").showDetails(current, { entry = entry, meta = entry.meta })
        return true
    end
end

return HistTap
