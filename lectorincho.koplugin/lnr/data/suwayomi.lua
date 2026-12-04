-- Suwayomi server (github.com/Suwayomi/Suwayomi-Server): Mihon/Tachiyomi extensions running on a PC.
-- We only use its HTTP API (REST /api/v1 + one GraphQL call); nothing is copied from it.
-- The address is the user's (Ajustes > Fuentes > Suwayomi); "user:pass@" in it = basic login
-- (LuaSocket sends it). Every failure becomes a plain message (shown as is), never a crash.
-- Network calls run in our download subprocess, except the source list (Settings).
local _ = require("gettext")

local Sites = require("lnr/data/sites")

local Suwayomi = {}

Suwayomi.PREFIX = "swy-"
Suwayomi.LIBRARY = "swy-library"

Suwayomi.OFF = _("Suwayomi está apagado (Ajustes > Fuentes > Suwayomi).")
Suwayomi.CHANGED = _("Suwayomi no respondió como se esperaba (¿cambió de versión?).")

function Suwayomi.offline(base)
    return string.format(_("No se pudo conectar con Suwayomi (%s). ¿Está encendido y en la misma red Wi-Fi?"),
        tostring(base or ""):gsub("^https?://", ""):gsub("^[^@/]*@", ""))
end

-- "192.168.1.10:4567/" -> "http://192.168.1.10:4567"; nil if it doesn't look like an address.
function Suwayomi.normalize(text)
    text = tostring(text or ""):match("^%s*(.-)%s*$"):gsub("/+$", "")
    if text == "" then return nil end
    if not text:match("^%a[%w+.%-]*://") then text = "http://" .. text end
    if not text:match("^https?://[^%s/]+[^%s]*$") then return nil end
    return text
end

-- Address shown to people (no login).
function Suwayomi.shown(base)
    return (tostring(base or ""):gsub("^https?://", ""):gsub("^[^@/]*@", ""))
end

function Suwayomi.toId(sid)
    return Suwayomi.PREFIX .. tostring(sid):gsub("[^%w%-]", function(c) return string.format("_%02x", c:byte()) end)
end

function Suwayomi.fromId(id)
    local rest = type(id) == "string" and id:sub(1, #Suwayomi.PREFIX) == Suwayomi.PREFIX and id:sub(#Suwayomi.PREFIX + 1)
    if not rest or rest == "" or id == Suwayomi.LIBRARY then return nil end
    return (rest:gsub("_(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

-- Turns an Http error into our message. Network = offline; 401 = login; others as is.
local function explain(base, err)
    err = tostring(err or "")
    if err:find("Error de red", 1, true) then return Suwayomi.offline(base) end
    if err:find("401", 1, true) then return _("Suwayomi pide usuario y contraseña: escribe la dirección como usuario:clave@ip:puerto") end
    return "Suwayomi: " .. err
end

-- GET <base>/api/v1<path>. Returns the decoded JSON, or nil and a plain message.
-- base: optional (Settings tests a new address before saving it).
function Suwayomi.get(path, base)
    base = base or Sites.suwayomi()
    if not base then return nil, Suwayomi.OFF end
    local data, err = require("lnr/data/http").getJSON(base .. "/api/v1" .. path)
    if type(data) ~= "table" then return nil, explain(base, err) end
    return data
end

-- One GraphQL call. Returns its "data" table, or nil and a plain message.
function Suwayomi.graphql(query, base)
    base = base or Sites.suwayomi()
    if not base then return nil, Suwayomi.OFF end
    local text, err = require("lnr/data/http").post(base .. "/api/graphql", 4 * 1024 * 1024,
        require("json").encode({ query = query }),
        { ["Content-Type"] = "application/json", ["Accept"] = "application/json", ["X-Requested-With"] = false })
    if not text then return nil, explain(base, err) end
    local ok, answer = pcall(require("json").decode, text)
    if not ok or type(answer) ~= "table" then return nil, Suwayomi.CHANGED end
    if type(answer.errors) == "table" and answer.errors[1] then
        local first = answer.errors[1]
        return nil, "Suwayomi: " .. tostring(type(first) == "table" and first.message or first)
    end
    if type(answer.data) ~= "table" then return nil, Suwayomi.CHANGED end
    return answer.data
end

-- Installed Suwayomi sources as { {id = <our id>, sid, name, lang}, ... }.
function Suwayomi.fetchSources(base)
    local list, err = Suwayomi.get("/source/list", base)
    if not list then return nil, err end
    local out = {}
    for _i, s in ipairs(list) do
        local sid = type(s) == "table" and s.id ~= nil and tostring(s.id) or ""
        if sid ~= "" then
            local name = type(s.displayName) == "string" and s.displayName ~= "" and s.displayName
                or type(s.name) == "string" and s.name or sid
            if sid == "0" then name = _("Archivos locales") end
            local lang = type(s.lang) == "string" and s.lang:match("^%a%a$") and s.lang or "es"
            out[#out + 1] = { id = Suwayomi.toId(sid), sid = sid, name = name, lang = lang }
        end
    end
    return out
end

-- Reads the source list from the server and saves it (and the address, once it answered).
function Suwayomi.refresh(base)
    base = base or Sites.suwayomi()
    local list, err = Suwayomi.fetchSources(base)
    if not list then return nil, err end
    if base ~= Sites.suwayomi() then Sites.setSuwayomi(base) end
    Sites.setSuwayomiList(list)
    return list
end

return Suwayomi
