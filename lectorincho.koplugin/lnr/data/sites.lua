-- Per-source settings: on/off, include in search, site address.
-- Saved in the plugin settings under "sources": { [id] = { off?, no_search?, site? } }.
-- Nothing here touches saved books: the library keeps only paths on the site, so a new
-- address applies to old books too. Rakuyomi bridge: "rakuyomi_bridge" (bool, off by default) and
-- "rakuyomi_sources" (last list read from Rakuyomi: { {id, rid, name}, ... }).
-- Suwayomi: "suwayomi_url" (server address; empty = off) and "suwayomi_sources" ({ {id, sid, name, lang}, ... }).
-- Sources call Sites.base in the subprocess: it is a fork, so it sees the parent's settings.
local Sites = {}

local settings -- LuaSettings of the plugin (nil in tests: every source on, default address)

function Sites.attach(luasettings)
    settings = luasettings
end

local function all()
    local saved = settings and settings:readSetting("sources")
    return type(saved) == "table" and saved or {}
end

local function get(id)
    local entry = all()[id]
    return type(entry) == "table" and entry or {}
end

local function put(id, field, value)
    if not settings then return end
    local saved = all()
    local entry = type(saved[id]) == "table" and saved[id] or {}
    entry[field] = value
    saved[id] = next(entry) and entry or nil
    settings:saveSetting("sources", saved)
    settings:flush()
end

-- "weebcentral.org/" -> "https://weebcentral.org"; nil if it doesn't look like an address.
function Sites.normalize(text)
    text = tostring(text or ""):match("^%s*(.-)%s*$"):gsub("/+$", "")
    if not text:match("^%a[%w+.%-]*://") then text = "https://" .. text end
    if not text:match("^https?://[%w%-]+%.[%w%.%-]+[^%s]*$") then return nil end
    return text
end

-- Address to use for a source: the user's, or the default given by the source.
function Sites.base(id, default)
    local site = get(id).site
    return type(site) == "string" and site ~= "" and site or default
end

function Sites.custom(id)
    return type(get(id).site) == "string"
end

function Sites.setBase(id, site, default)
    if site == default then site = nil end
    put(id, "site", site)
end

function Sites.enabled(id)
    return get(id).off ~= true
end

function Sites.setEnabled(id, on)
    put(id, "off", (not on) or nil)
end

function Sites.inSearch(id)
    return Sites.enabled(id) and get(id).no_search ~= true
end

function Sites.setInSearch(id, on)
    put(id, "no_search", (not on) or nil)
end

-- The sources that are on, in order (for the picker, menus and searches).
function Sites.enabledList(sources)
    local out = {}
    for _i, source in ipairs(sources) do
        if Sites.enabled(source.id) then out[#out + 1] = source end
    end
    return out
end

function Sites.bridge()
    return settings ~= nil and settings:readSetting("rakuyomi_bridge") == true
end

function Sites.setBridge(on)
    if not settings then return end
    settings:saveSetting("rakuyomi_bridge", on and true or false)
    settings:flush()
end

function Sites.rakuyomiList()
    local list = settings and settings:readSetting("rakuyomi_sources")
    return type(list) == "table" and list or {}
end

function Sites.setRakuyomiList(list)
    if not settings then return end
    settings:saveSetting("rakuyomi_sources", list)
    settings:flush()
end

function Sites.suwayomi()
    local url = settings and settings:readSetting("suwayomi_url")
    return type(url) == "string" and url ~= "" and url or nil
end

function Sites.setSuwayomi(url)
    if not settings then return end
    settings:saveSetting("suwayomi_url", url or "")
    settings:flush()
end

function Sites.suwayomiList()
    local list = settings and settings:readSetting("suwayomi_sources")
    return type(list) == "table" and list or {}
end

function Sites.setSuwayomiList(list)
    if not settings then return end
    settings:saveSetting("suwayomi_sources", list)
    settings:flush()
end

-- Site accounts (AO3): "accounts" = { [key] = { user, pass } }. The password is plain text in the
-- settings file (as in the Z-Library plugin): only for re-login when the site forgets the session.
function Sites.account(key)
    local all = settings and settings:readSetting("accounts")
    local one = type(all) == "table" and all[key]
    if type(one) ~= "table" or type(one.user) ~= "string" or one.user == "" then return nil end
    return one.user, type(one.pass) == "string" and one.pass or ""
end

function Sites.setAccount(key, user, pass)
    if not settings then return end
    local all = settings:readSetting("accounts")
    if type(all) ~= "table" then all = {} end
    all[key] = user and { user = user, pass = pass or "" } or nil
    settings:saveSetting("accounts", all)
    settings:flush()
end

return Sites
