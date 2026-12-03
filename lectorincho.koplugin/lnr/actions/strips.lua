-- Tall webtoon strips: on a manga chapter's FIRST open (no .sdr yet), switch to continuous view and
-- zoom to page width (KOReader's default is continuous, but a fit-page zoom still shows a thin strip).
-- KOReader then keeps the mode in the chapter's .sdr, so a mode the user picks is never touched again. On close, a tall chapter's mode is remembered per manga
-- (`meta.strip_view = "page"` = the user went back to pages: stop switching for that manga).
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")

local Settings = require("lnr/data/settings")

local Strips = {}

Strips.RATIO = 3 -- height / width above this = a tall strip
local FLAG = "lnreader_tall" -- in the chapter's .sdr: we found tall pages on its first open

-- Pages to measure: page 2 (page 1 is often a cover) and the middle one. Any tall one = tall.
function Strips.isTall(doc)
    local total = doc:getPageCount() or 0
    if total < 1 then return false end
    local seen = {}
    for _i, page in ipairs({ math.min(2, total), math.max(1, math.ceil(total / 2)) }) do
        if not seen[page] then
            seen[page] = true
            local dim = doc:getNativePageDimensions(page)
            if dim and dim.w and dim.w > 0 and dim.h / dim.w > Strips.RATIO then return true end
        end
    end
    return false
end

-- Continuous view at a zoom that does not shrink the strip to the screen height?
local function wide(ui)
    local zooming = ui.zooming
    local paged = zooming and zooming.paged_modes and zooming.paged_modes[zooming.zoom_mode]
    return ui.view and ui.view.page_scroll and not paged
end

-- ReaderReady of one of our manga chapters (`chapter` from Library.owner).
function Strips.onReaderReady(plugin, entry, chapter)
    if not chapter or not Settings.scrollsStrips(plugin) then return end
    local ui = plugin.ui
    local doc = ui.document
    if not ui.paging or not doc or not doc.is_new then return end
    if not Strips.isTall(doc) then return end
    ui.doc_settings:saveSetting(FLAG, true)
    if entry.meta.strip_view == "page" or wide(ui) then return end
    UIManager:nextTick(function()
        local ok, err = pcall(function()
            if plugin.ui ~= ui or ui.document ~= doc then return end -- closed meanwhile
            local zooming = ui.zooming
            -- page-fit zooms make KOReader warn about continuous view: use page width instead
            if zooming and zooming.paged_modes and zooming.paged_modes[zooming.zoom_mode] then
                ui:handleEvent(Event:new("SetZoomMode", "pagewidth"))
            end
            if not ui.view.page_scroll then
                doc.configurable.page_scroll = 1 -- saved as kopt_page_scroll in the .sdr
                ui:handleEvent(Event:new("SetScrollMode", true))
            end
            UIManager:setDirty(ui, "full")
            UIManager:show(InfoMessage:new{
                text = _("Modo continuo (tira larga). Puedes cambiarlo en el menú."),
                timeout = 3,
            })
        end)
        if not ok then logger.warn("LNReader: continuous view for tall pages", err) end
    end)
end

-- Close of one of our manga chapters, before the metadata is saved (Progress.noteOpened saves it).
function Strips.onClose(plugin, entry, chapter)
    local ui = plugin.ui
    if not chapter or not ui.doc_settings or not ui.doc_settings:isTrue(FLAG) then return end
    entry.meta.strip_view = (not wide(ui)) and "page" or nil
end

return Strips
