-- Plain-words explanation of source errors (no internet / site down / site changed),
-- and the probe behind "Probar fuentes". No UI and no state: probe() runs in a subprocess.
local _ = require("gettext")

local Health = {}

-- Start of a message about one novel, not about the site (e.g. its chapters are elsewhere).
-- Source.wrap adds it when a source returns nil, msg, true. Health.strip removes it.
Health.NOTICE = "\31"

local DOWN_CODES = { [403] = true, [408] = true, [429] = true }

function Health.strip(err)
    err = tostring(err or "")
    if err:sub(1, 1) == Health.NOTICE then return err:sub(2) end
    return err
end

local function isOnline()
    local ok, NetworkMgr = pcall(require, "ui/network/manager")
    if not ok then return true end
    local ran, online = pcall(NetworkMgr.isOnline, NetworkMgr)
    return not ran or online ~= false
end

-- "offline" | "down" | "blocked" | "changed" | "notice". online: optional, looked up only for network errors.
function Health.kind(err, online)
    err = tostring(err or "")
    if err:sub(1, 1) == Health.NOTICE then return "notice" end
    if err:find("Error de red", 1, true) then
        if online == nil then online = isOnline() end
        return online and "down" or "offline"
    end
    if err:find("HTTP %d%d%d Cloudflare") then return "blocked" end
    local code = tonumber(err:match("HTTP (%d%d%d)"))
    if code and (code >= 500 or DOWN_CODES[code]) then return "down" end
    return "changed"
end

local LABELS = {
    ok = _("funciona"), offline = _("sin internet"), down = _("no responde"),
    blocked = _("bloqueada"), changed = _("cambió"), notice = _("aviso"),
}

function Health.label(kind) return LABELS[kind] or kind end

-- Text for the user. single = the error is about one novel or chapter (adds a hint).
-- Returns text, kind.
function Health.explain(name, err, single, online)
    local kind = Health.kind(err, online)
    local detail = Health.strip(err)
    if kind == "notice" then return detail, kind end
    local text
    if kind == "offline" then
        text = _("Sin conexión a internet.\nRevisa el Wi-Fi y vuelve a intentarlo.")
    elseif kind == "blocked" then
        text = string.format(_("%s bloquea al plugin: Cloudflare pide comprobar que eres un navegador.\n"
            .. "Suele ser temporal: inténtalo más tarde. Si sigue, se pueden copiar sus cookies del navegador (como con NOVA)."), name)
    elseif kind == "down" and err:find("HTTP 429", 1, true) then
        text = string.format(_("%s pide esperar: demasiadas peticiones seguidas.\nInténtalo en unos minutos."), name)
    elseif kind == "down" then
        text = string.format(_("%s no responde.\nEl sitio puede estar caído o lento: inténtalo más tarde."), name)
    else
        text = string.format(_("%s cambió y el plugin ya no lo entiende.\nBusca una actualización del plugin."), name)
        if single then
            text = text .. "\n" .. _("Si solo pasa con esta novela, puede que el sitio la haya quitado.")
        end
    end
    if detail ~= "" then text = text .. "\n\n(" .. detail .. ")" end
    return text, kind
end

Health.EMPTY_POPULAR = "la lista de populares vino vacía"

-- Tries popular list -> a novel -> its first chapter. Runs in a subprocess.
-- Returns { ok = true } or { step = "list" | "novel" | "chapter", err = message }.
function Health.probe(source)
    local sleep = require("socket").sleep
    local novels, err = source.popularNovels(1)
    if not novels then return { step = "list", err = err } end
    if #novels == 0 then return { step = "list", err = Health.EMPTY_POPULAR } end
    local last
    -- a novel may legitimately have no chapters here (notice): try a few
    for i = 1, math.min(3, #novels) do
        sleep(source.delay)
        local novel, e = source.parseNovel(novels[i].path)
        if novel and #novel.chapters > 0 then
            sleep(source.delay)
            local text, ce = source.parseChapter(novel.chapters[1].path)
            if text then return { ok = true } end
            return { step = "chapter", err = ce }
        end
        last = e or _("la novela no trae capítulos")
        if Health.kind(last, true) ~= "notice" then return { step = "novel", err = last } end
    end
    -- every novel tried had no readable chapters: treat as a site change
    return { step = "novel", err = Health.strip(last) }
end

return Health
