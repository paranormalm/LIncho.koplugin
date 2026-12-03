-- Quick check for new chapters (sources with `latestChapters`): one request for the newest
-- chapters only, instead of the full list. Known chapters are never removed or reordered:
-- unknown ones are appended at the end. Never pass a quick list to Library.apply (it would
-- drop every known chapter missing from it).
local ConfirmBox = require("ui/widget/confirmbox")
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local Download = require("lnr/actions/download")
local Health = require("lnr/data/health")
local Library = require("lnr/data/library")

local Quick = {}

-- Of a quick list: the unknown chapters (in order) and `gap`: none of the list is known, so
-- more new chapters may sit between the last known one and the list.
function Quick.split(meta, latest)
    local known = {}
    for _i, ch in ipairs(meta.chapters or {}) do known[Library.chapterKey(ch)] = true end
    local new, any = {}, false
    for _i, ch in ipairs(latest or {}) do
        if known[Library.chapterKey(ch)] then any = true else new[#new + 1] = ch end
    end
    return new, #new > 0 and not any
end

-- Adds `new` chapters (from Quick.split) at the end of meta.chapters. Returns how many.
function Quick.append(meta, new)
    meta.chapters = meta.chapters or {}
    for _i, ch in ipairs(new) do
        meta.chapters[#meta.chapters + 1] = {
            name = ch.name, path = ch.path, id = ch.id, volume = ch.volume, group = ch.group, number = ch.number,
            date = ch.date,
        }
    end
    return #new
end

-- Inside Download.online: asks the source for new chapters and saves them in the novel.
-- `full`: always the whole list (parseNovel), as before. Returns
--   "ok", changed | "gap", count (nothing saved) | "cancelled" | "error", message.
function Quick.update(plugin, card, ctx, full)
    local source, entry, meta = ctx.source, ctx.entry, ctx.meta
    local quick = not full and source.latestChapters ~= nil
    local result, err, cancelled = Download.fetch(plugin, card, function()
        if quick then
            local latest, e = source.latestChapters(meta.path)
            if not latest then return nil, e end
            return { latest = latest }
        end
        local novel, e = source.parseNovel(meta.path)
        if not novel then return nil, e end
        return { novel = novel }
    end)
    if cancelled then return "cancelled" end
    if not result then return "error", (Health.explain(source.name, err, true)) end
    if result.novel then
        if #result.novel.chapters == 0 then return "ok", false end
        meta.lang, meta.kind = source.lang, source.kind
        Library.apply(entry, meta, result.novel)
    else
        local new, gap = Quick.split(meta, result.latest)
        if gap then return "gap", #new end
        if #new == 0 then return "ok", false end
        meta.lang, meta.kind = source.lang, source.kind
        Quick.append(meta, new)
    end
    local saved, serr = Library.save(entry)
    if not saved then return "error", _("No se pudo guardar: ") .. tostring(serr) end
    return "ok", true
end

-- Gap message: "↻ Actualizar" runs `refresh` (full list, then the original action).
function Quick.askRefresh(count, refresh, on_cancel)
    UIManager:show(ConfirmBox:new{
        text = string.format(_("Hay más de %d capítulos nuevos en la fuente.\nLa revisión rápida no los ve todos."), count),
        ok_text = _("↻ Actualizar"),
        cancel_text = _("Cerrar"),
        ok_callback = refresh,
        cancel_callback = on_cancel,
    })
end

return Quick
