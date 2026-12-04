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
    "sources/mangapill",
    "sources/mangapark", -- mangapark.cc (copy site)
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
    "sources/ao3", -- two sources (Spanish, English); login in lnr/data/ao3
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

-- Suwayomi server (lnr/data/suwayomi): "Biblioteca" + one source per installed extension source,
-- only while an address is set. sources.get still finds them when off (they answer "off").
local swy = {} -- id -> wrapped source

local function suwayomiSource(id, name, lang)
    local Bridge = require("lnr/data/suwayomi")
    local sid = Bridge.fromId(id)
    if not sid and id ~= Bridge.LIBRARY then return nil end
    name = name or sid or ""
    local made = swy[id]
    if made and made.sw_name == name then return made end
    local ok, impl = pcall(function() return require("sources/suwayomi").new(sid, name, lang) end)
    local source = ok and Source.wrap(impl)
    if not source then logger.warn("LNReader: fuente de Suwayomi ignorada", id); return nil end
    source.sw_name = name
    swy[id] = source
    return source
end

-- Rebuilds the Rakuyomi and Suwayomi part of the list from the saved lists (no network).
function sources.syncRakuyomi()
    for i = #sources, fixed + 1, -1 do sources[i] = nil end
    if Sites.bridge() and require("lnr/data/rakuyomi").installed() then
        for _i, item in ipairs(Sites.rakuyomiList()) do
            local source = type(item) == "table" and rakuyomiSource(item.id, item.name)
            if source and not by_id[source.id] then sources[#sources + 1] = source end
        end
    end
    if Sites.suwayomi() then
        local library = suwayomiSource(require("lnr/data/suwayomi").LIBRARY)
        if library then sources[#sources + 1] = library end
        for _i, item in ipairs(Sites.suwayomiList()) do
            local source = type(item) == "table" and suwayomiSource(item.id, item.name, item.lang)
            if source and not by_id[source.id] then sources[#sources + 1] = source end
        end
    end
end
sources.syncBridges = sources.syncRakuyomi

function sources.get(id)
    if by_id[id] then return by_id[id] end
    if type(id) == "string" and id:sub(1, 4) == "swy-" then
        for _i, item in ipairs(Sites.suwayomiList()) do
            if type(item) == "table" and item.id == id then return suwayomiSource(id, item.name, item.lang) end
        end
        return suwayomiSource(id)
    end
    if type(id) ~= "string" or id:sub(1, 4) ~= "rky-" then return nil end
    for _i, item in ipairs(Sites.rakuyomiList()) do
        if type(item) == "table" and item.id == id then return rakuyomiSource(id, item.name) end
    end
    return rakuyomiSource(id)
end

return sources
