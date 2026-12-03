-- Registro de fuentes: para añadir una, agrega su módulo a MODULES.
-- El contrato está descrito en lnr/source.lua.
local logger = require("logger")
local Source = require("lnr/data/source")

local MODULES = {
    "sources/skynovels",
    "sources/novelastopcur",
    "sources/miraiknovels",
    "sources/anslid",
    "sources/noveltranslations",
    "sources/novelasmtl",
    "sources/nova", -- Cloudflare: needs cookies (lnr/data/http)
    "sources/weebcentral",
    "sources/zonatmo",
    "sources/leercapitulo",
    "sources/inmanga",
    "sources/zonatmoorg",
    "sources/lectortmo",
    "sources/madara_sites", -- several sites: the module returns a list
    "sources/mangathemesia_sites",
    "sources/mangadex", -- two sources (Spanish, English)
    "sources/manhwaweb",
    "sources/chikari", -- two sources (novels, manga)
}

local sources, by_id = {}, {}

local function add(module, impl)
    local source, reason = Source.wrap(impl)
    if source and not by_id[source.id] then
        sources[#sources + 1] = source
        by_id[source.id] = source
    else
        logger.warn("LNReader: fuente ignorada", module, reason or "id repetido")
    end
end

for _, module in ipairs(MODULES) do
    local ok, impl = pcall(require, module)
    if not ok then
        logger.warn("LNReader: fuente ignorada", module, impl)
    elseif type(impl) == "table" and impl.id == nil and impl[1] then
        for _, one in ipairs(impl) do add(module, one) end
    else
        add(module, impl)
    end
end

-- Rakuyomi bridge (lnr/data/rakuyomi): its sources go after ours, only while the bridge is on
-- and Rakuyomi is installed. sources.get still finds them when off, so saved manga keep their
-- source (it then answers "the bridge is off" instead of failing).
local Sites = require("lnr/data/sites")
local fixed = #sources
local rky = {} -- id -> wrapped source

local function rakuyomiSource(id, name)
    local Bridge = require("lnr/data/rakuyomi")
    local rid = Bridge.fromId(id)
    if not rid then return nil end
    name = name or rid
    local made = rky[id]
    if made and made.rk_name == name then return made end
    local ok, impl = pcall(function() return require("sources/rakuyomi").new(rid, name) end)
    local source = ok and Source.wrap(impl)
    if not source then logger.warn("LNReader: fuente de Rakuyomi ignorada", id); return nil end
    source.rk_name = name
    rky[id] = source
    return source
end

-- Rebuilds the Rakuyomi part of the list from the saved list (no network).
function sources.syncRakuyomi()
    for i = #sources, fixed + 1, -1 do sources[i] = nil end
    if not Sites.bridge() or not require("lnr/data/rakuyomi").installed() then return end
    for _i, item in ipairs(Sites.rakuyomiList()) do
        local source = type(item) == "table" and rakuyomiSource(item.id, item.name)
        if source and not by_id[source.id] then sources[#sources + 1] = source end
    end
end

function sources.get(id)
    if by_id[id] then return by_id[id] end
    if type(id) ~= "string" or id:sub(1, 4) ~= "rky-" then return nil end
    for _i, item in ipairs(Sites.rakuyomiList()) do
        if type(item) == "table" and item.id == id then return rakuyomiSource(id, item.name) end
    end
    return rakuyomiSource(id)
end

return sources
