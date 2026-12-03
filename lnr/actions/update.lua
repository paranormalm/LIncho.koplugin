-- "Buscar actualizaciones": avisa de una versión nueva y la instala con un toque.
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local UIManager = require("ui/uimanager")
local util = require("util")
local _ = require("gettext")

local Busy = require("lnr/screens/busy")
local Download = require("lnr/actions/download")
local Updater = require("lnr/data/updater")
local UI = require("lnr/screens/common")
local VERSION = require("lnr/version")

local Update = {}

local MAX_NOTES = 800 -- caracteres del changelog en el aviso

function Update.install(plugin, release)
    Download.online(plugin, function()
        local dir = DataStorage:getFullDataDir() .. "/cache/lectorincho"
        local zip = dir .. "/update.zip"
        util.makePath(dir)
        local size, err, cancelled = Download.fetch(plugin, _("Descargando la versión ") .. release.version .. "…",
            function() return Updater.download(release, zip) end)
        if not size then
            os.remove(zip); os.remove(zip .. ".tmp")
            if cancelled then return end
            return UI.notify(plugin, _("No se pudo descargar la actualización:\n") .. tostring(err))
        end
        local wait = Busy.show(nil, _("Instalando…"), nil, false)
        local ok, ierr = Updater.install(zip, plugin.path, release.version)
        wait:close()
        if not ok then
            os.remove(zip)
            return UI.notify(plugin, _("No se pudo instalar la actualización:\n") .. tostring(ierr)
                .. "\n\n" .. _("Sigues con la versión ") .. VERSION .. ".")
        end
        -- Los archivos nuevos solo se usan tras reiniciar; mientras, no mezclar versiones.
        UIManager:askForRestart(_("LectorIncho ") .. release.version .. _(" instalado.\nReinicia KOReader ahora para usarlo."))
    end)
end

function Update.check(plugin)
    Download.online(plugin, function()
        local release, err, cancelled = Download.fetch(plugin, _("Buscando actualizaciones…"), Updater.latest)
        if cancelled then return end
        if not release then
            return UI.notify(plugin, _("No se pudo buscar actualizaciones:\n") .. tostring(err))
        end
        if not Updater.isNewer(release.version, VERSION) then
            return UI.notify(plugin, _("Ya tienes la última versión (") .. VERSION .. ").")
        end
        local notes = release.notes:gsub("\r", "")
        if #notes > MAX_NOTES then notes = notes:sub(1, MAX_NOTES):gsub("[\128-\191]*$", "") .. "…" end
        UIManager:show(ConfirmBox:new{
            text = _("Versión nueva: ") .. release.version .. _(" (tienes ") .. VERSION .. ")"
                .. (notes ~= "" and ("\n\n" .. notes) or ""),
            ok_text = _("Actualizar"),
            ok_callback = function() Update.install(plugin, release) end,
        })
    end)
end

return Update
