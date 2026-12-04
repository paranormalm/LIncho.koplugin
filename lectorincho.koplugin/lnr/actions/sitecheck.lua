-- "Probar fuentes": tests each site (popular list -> a novel -> a chapter). Read-only.
local _ = require("gettext")

local Busy = require("lnr/screens/busy")
local Download = require("lnr/actions/download")
local Health = require("lnr/data/health")
local sources = require("sources/init")

local SiteCheck = {}

local STEPS = { list = _("la lista"), novel = _("la novela"), chapter = _("el capítulo") }

-- One subprocess per site, so it can be cancelled between sites.
-- on_done(report): report = { cancelled?, rows = { {name, kind, text} } }
-- only: test just this source (from its own menu), even if it is turned off.
function SiteCheck.run(plugin, on_done, only)
    Download.online(plugin, function()
        local report = { rows = {} }
        local card = Busy.show(_("Probando fuentes"), "", 0)
        local list = {} -- sources turned off are skipped; Rakuyomi and Suwayomi ones too
        if only then
            list[1] = only
        else
            for _i, s in ipairs(require("lnr/data/sites").enabledList(sources)) do
                if not s.rakuyomi and not s.suwayomi then list[#list + 1] = s end
            end
        end
        for n, source in ipairs(list) do
            card:update(string.format("%d/%d · %s", n, #list, source.name), (n - 1) / #list)
            local result, err, cancelled = Download.fetch(plugin, card, function()
                return Health.probe(source)
            end)
            if cancelled then
                report.cancelled = true
                break
            end
            local row = { name = source.name }
            if result and result.ok then
                row.kind, row.text = "ok", _("Funciona: lista, novela y capítulo.")
            else
                local step = result and result.step
                local text, kind = Health.explain(source.name, result and result.err or err)
                row.kind = kind
                row.text = step and (_("Falló al cargar ") .. STEPS[step] .. ".\n" .. text) or text
            end
            report.rows[#report.rows + 1] = row
            -- without internet the other sites would fail the same way
            if row.kind == "offline" then break end
        end
        card:close()
        on_done(report)
    end)
end

return SiteCheck
