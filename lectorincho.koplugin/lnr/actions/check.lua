-- Library-wide check for new chapters. Novels are never changed: only the count of new
-- chapters is kept in settings (`new_chapters`) for the library's filter and sort.
local _ = require("gettext")

local Busy = require("lnr/screens/busy")
local Download = require("lnr/actions/download")
local Health = require("lnr/data/health")
local Groups = require("lnr/data/groups")
local Library = require("lnr/data/library")
local Quick = require("lnr/actions/quick")
local Settings = require("lnr/data/settings")
local UI = require("lnr/screens/common")
local sources = require("sources/init")

local Check = {}

-- Chapter keys the novel already knows (same rule as Library.apply).
function Check.known(meta)
    local known = {}
    for _i, ch in ipairs(meta.chapters or {}) do known[Library.chapterKey(ch)] = true end
    return known
end

-- How many chapters from the source are not known yet. With meta, repeats that the
-- manga's group filter would hide do not count (lnr/data/groups).
function Check.count(known, chapters, meta)
    if meta then return Groups.newCount(meta, chapters, known, Library.chapterKey) end
    local new = 0
    for _i, ch in ipairs(chapters or {}) do
        if not known[Library.chapterKey(ch)] then new = new + 1 end
    end
    return new
end

-- Saved counts: { [Library.key(meta)] = { n = new, known = #meta.chapters at check time,
-- plus = true when a quick check saw only the newest (there may be more) } }.
-- A count only holds while the novel's chapter list has the same length (updated = stale).
function Check.newCount(plugin, meta, saved)
    saved = saved or plugin.settings:readSetting("new_chapters") or {}
    local rec = saved[Library.key(meta)]
    local known = meta.chapters and #meta.chapters or (meta.counts and meta.counts.chapters) -- light entry
    if type(rec) == "table" and rec.known == known then return tonumber(rec.n) or 0 end
    return 0
end

-- Series marked finished (setting `finished_series`, { [Library.key(meta)] = true }): the check
-- skips them. Kept in settings, so no screen holding an older metadata copy can undo it.
function Check.isFinished(plugin, meta, saved)
    saved = saved or plugin.settings:readSetting("finished_series") or {}
    return saved[Library.key(meta)] == true
end

function Check.setFinished(plugin, meta, value)
    local saved = plugin.settings:readSetting("finished_series") or {}
    saved[Library.key(meta)] = value and true or nil
    plugin.settings:saveSetting("finished_series", saved)
    plugin.settings:flush()
end

-- Drops one title's saved count (its group filter changed: the old number may be wrong).
-- It shows 0 until the next check.
function Check.forget(plugin, meta)
    local saved = plugin.settings:readSetting("new_chapters")
    if type(saved) ~= "table" or saved[Library.key(meta)] == nil then return end
    saved[Library.key(meta)] = nil
    plugin.settings:saveSetting("new_chapters", saved)
    plugin.settings:flush()
end

-- Stores the counts of the novels that were checked; others keep their old count.
function Check.remember(plugin, results)
    local saved = plugin.settings:readSetting("new_chapters") or {}
    for key, rec in pairs(results) do saved[key] = rec or nil end
    plugin.settings:saveSetting("new_chapters", saved)
    plugin.settings:flush()
end

-- Checks every saved novel not marked finished, one subprocess each (so it
-- can be cancelled between novels).
-- on_done(report): report = { checked, total, skipped, cancelled, found = { {entry, new} }, failed = { {entry, err} } }
function Check.run(plugin, on_done)
    local all = {}
    for _i, entry in ipairs(Library.shelf(Settings.libraryDir(plugin))) do
        if not entry.broken then all[#all + 1] = entry end
    end
    if #all == 0 then return UI.notify(plugin, _("La biblioteca está vacía.")) end
    local entries = {}
    local finished = plugin.settings:readSetting("finished_series") or {}
    for _i, entry in ipairs(all) do
        if not Check.isFinished(plugin, entry.meta, finished) then entries[#entries + 1] = entry end
    end
    if #entries == 0 then return UI.notify(plugin, _("Todas las series están marcadas como terminadas.")) end
    Download.online(plugin, function()
        local report = { checked = 0, total = #entries, skipped = #all - #entries, found = {}, failed = {} }
        local results = {}
        local card = Busy.show(_("Buscando capítulos nuevos"), "", 0)
        for n, entry in ipairs(entries) do
            local source = sources.get(entry.meta.source)
            -- one full novel at a time, not kept in memory (entry stays light for the report)
            local full = source and Library.load(entry.dir, true)
            if not source then
                report.failed[#report.failed + 1] = { entry = entry, err = Health.NOTICE .. _("fuente no instalada") }
            elseif not full then
                report.failed[#report.failed + 1] = { entry = entry, err = Health.NOTICE .. _("no se pudo leer la novela") }
            else
                local meta = full.meta
                local known = Check.known(meta)
                card:update(string.format("%d/%d · %s", n, #entries, entry.meta.title), (n - 1) / #entries)
                local result, err, cancelled = Download.fetch(plugin, card, function()
                    require("socket").sleep(source.delay)
                    if source.latestChapters then
                        -- quick check: only the newest chapters, 1 request (lnr/actions/quick)
                        local latest, e = source.latestChapters(entry.meta.path)
                        if not latest then return nil, e end
                        local _new, gap = Quick.split(meta, latest)
                        return { new = Check.count(known, latest, meta), plus = gap or nil }
                    end
                    local novel, e = source.parseNovel(entry.meta.path)
                    if not novel then return nil, e end
                    if #novel.chapters == 0 then return nil, _("la fuente no devolvió capítulos") end
                    return { new = Check.count(known, novel.chapters, meta) }
                end)
                if cancelled then
                    report.cancelled = true
                    break
                end
                if not result then
                    report.failed[#report.failed + 1] = { entry = entry, err = tostring(err) }
                else
                    if result.new > 0 then
                        report.found[#report.found + 1] = { entry = entry, new = result.new, plus = result.plus }
                    end
                    results[Library.key(entry.meta)] = result.new > 0
                        and { n = result.new, known = #meta.chapters, plus = result.plus } or false
                end
            end
            report.checked = n
        end
        card:close()
        Check.remember(plugin, results)
        on_done(report)
    end)
end

return Check
