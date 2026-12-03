-- Bridge to the Rakuyomi plugin (github.com/hanatsumi/rakuyomi, AGPL). We never copy its code:
-- we only run its own helper program `uds_http_request`, which sends one HTTP request to the
-- server Rakuyomi starts at /tmp/rakuyomi.sock when KOReader loads it. Unofficial API: every
-- failure becomes a plain message (returned as a notice), never a crash.
-- Network-like calls run in our download subprocess, except the short source list (Settings).
local lfs = require("libs/libkoreader-lfs")
local _ = require("gettext")

local Sites = require("lnr/data/sites")

local Bridge = {}

Bridge.SOCKET = "/tmp/rakuyomi.sock"
Bridge.PREFIX = "rky-"
Bridge.CACHE = (os.getenv("TMPDIR") or "/tmp") .. "/lectorincho-rakuyomi-search.json"

Bridge.NOT_INSTALLED = _("Rakuyomi no está instalado.")
Bridge.OFF = _("El puente con Rakuyomi está apagado (Ajustes > Fuentes > Rakuyomi).")
Bridge.NOT_RUNNING = _("Rakuyomi no está en marcha. Actívalo en KOReader (Herramientas > Plugins) y reinicia KOReader.")
Bridge.CHANGED = _("Rakuyomi no respondió como se esperaba (¿cambió de versión?).")

-- Folders where rakuyomi.koplugin may live: next to this plugin, or in the user plugins folder.
function Bridge.candidates()
    local out = {}
    local me = debug.getinfo(1, "S").source:match("^@(.*)/lnr/data/[^/]*$")
    if me then out[#out + 1] = (me:match("^(.*)/[^/]+$") or ".") .. "/rakuyomi.koplugin" end
    local ok, DataStorage = pcall(require, "datastorage")
    if ok and DataStorage.getDataDir then out[#out + 1] = DataStorage:getDataDir() .. "/plugins/rakuyomi.koplugin" end
    out[#out + 1] = "./plugins/rakuyomi.koplugin"
    return out
end

function Bridge.helper()
    for _i, dir in ipairs(Bridge.candidates()) do
        local path = dir .. "/uds_http_request"
        if lfs.attributes(path, "mode") == "file" then return path end
    end
end

function Bridge.installed()
    return Bridge.helper() ~= nil
end

-- "es.site" <-> "rky-es_2esite" (our ids allow only letters, digits, "_" and "-")
function Bridge.toId(rid)
    return Bridge.PREFIX .. tostring(rid):gsub("[^%w%-]", function(c) return string.format("_%02x", c:byte()) end)
end

function Bridge.fromId(id)
    local rest = type(id) == "string" and id:sub(1, #Bridge.PREFIX) == Bridge.PREFIX and id:sub(#Bridge.PREFIX + 1)
    if not rest or rest == "" then return nil end
    return (rest:gsub("_(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

function Bridge.encode(s)
    return (tostring(s):gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end))
end

function Bridge.decode(s)
    return (tostring(s):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function jsonString(s)
    return '"' .. tostring(s):gsub('[%c"\\]', function(c)
        if c == '"' or c == "\\" then return "\\" .. c end
        return string.format("\\u%04x", c:byte())
    end) .. '"'
end

local function quote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

-- Runs the helper once. Returns its decoded answer { type?, message?, status?, body? } or nil, err.
-- Tests replace this function.
function Bridge.exec(req)
    local helper = Bridge.helper()
    if not helper then return nil, Bridge.NOT_INSTALLED end
    local file = os.tmpname()
    local f = io.open(file, "w")
    if not f then return nil, Bridge.CHANGED end
    -- written by hand: headers must be a JSON object even when empty
    f:write("{", '"socket_path":', jsonString(Bridge.SOCKET), ',"path":', jsonString(req.path),
        ',"method":', jsonString(req.method or "GET"), ',"headers":{},"body":"",',
        '"timeout_seconds":', tostring(math.floor(req.timeout or 60)), "}")
    f:close()
    local pipe = io.popen(quote(helper) .. " < " .. quote(file) .. " 2>/dev/null", "r")
    local out = pipe and pipe:read("*a") or ""
    if pipe then pipe:close() end
    os.remove(file)
    local ok, answer = pcall(require("json").decode, out)
    if not ok or type(answer) ~= "table" then return nil, Bridge.CHANGED end
    return answer
end

-- One request to Rakuyomi. Returns the decoded JSON body, or nil and a plain message.
-- opts: method, query (table), timeout (seconds)
function Bridge.request(path, opts)
    opts = opts or {}
    if not Bridge.installed() then return nil, Bridge.NOT_INSTALLED end
    if not lfs.attributes(Bridge.SOCKET, "mode") then return nil, Bridge.NOT_RUNNING end
    local query = {}
    for k, v in pairs(opts.query or {}) do query[#query + 1] = k .. "=" .. Bridge.encode(v) end
    table.sort(query)
    if #query > 0 then path = path .. "?" .. table.concat(query, "&") end
    local ok, answer, err = pcall(Bridge.exec, { path = path, method = opts.method, timeout = opts.timeout })
    if not ok then return nil, Bridge.CHANGED end
    if not answer then return nil, err or Bridge.CHANGED end
    if answer.type == "ERROR" then
        local msg = tostring(answer.message or "")
        if msg:lower():find("connect") or msg:lower():find("no such file") then return nil, Bridge.NOT_RUNNING end
        return nil, "Rakuyomi: " .. msg
    end
    local status = tonumber(answer.status)
    local body_ok, body = pcall(require("json").decode, answer.body or "")
    if not status then return nil, Bridge.CHANGED end
    if status < 200 or status > 299 then
        local msg = body_ok and type(body) == "table" and body.message
        if status == 404 and not msg then return nil, Bridge.CHANGED end
        return nil, "Rakuyomi: " .. tostring(msg or ("HTTP " .. status))
    end
    if not body_ok then return nil, Bridge.CHANGED end
    return body
end

-- Installed Rakuyomi sources as { {id = <our id>, rid = <its id>, name}, ... } (fast: local server).
function Bridge.fetchSources()
    local list, err = Bridge.request("/installed-sources", { timeout = 10 })
    if type(list) ~= "table" then return nil, err or Bridge.CHANGED end
    local out = {}
    for _i, s in ipairs(list) do
        if type(s) == "table" and type(s.id) == "string" and s.id ~= "" then
            local name = type(s.name) == "string" and s.name ~= "" and s.name or s.id
            out[#out + 1] = { id = Bridge.toId(s.id), rid = s.id, name = name }
        end
    end
    return out
end

-- Asks Rakuyomi for its sources and saves the list (shown next start without asking again).
function Bridge.refresh()
    local list, err = Bridge.fetchSources()
    if not list then return nil, err end
    Sites.setRakuyomiList(list)
    return list
end

-- Search covers every Rakuyomi source at once: one answer is kept for 2 minutes so a search
-- across several of them asks once. The file is shared by the subprocesses.
function Bridge.search(term)
    local JSON = require("json")
    local f = io.open(Bridge.CACHE, "r")
    if f then
        local ok, saved = pcall(JSON.decode, f:read("*a") or "")
        f:close()
        if ok and type(saved) == "table" and saved.term == term and type(saved.items) == "table"
                and tonumber(saved.time) and os.time() - saved.time < 120 then
            return saved.items
        end
    end
    local items, err = Bridge.request("/mangas", { query = { q = term }, timeout = 40 })
    if type(items) ~= "table" then return nil, err or Bridge.CHANGED end
    f = io.open(Bridge.CACHE, "w")
    if f then
        local ok, text = pcall(JSON.encode, { term = term, time = os.time(), items = items })
        if ok then f:write(text) end
        f:close()
    end
    return items
end

-- Moves a file; across drives it copies then deletes the original. Returns true or nil, err.
function Bridge.move(from, to)
    if os.rename(from, to) then return true end
    local src = io.open(from, "rb")
    if not src then return nil, _("No se encontró el archivo de Rakuyomi") end
    local dst = io.open(to, "wb")
    if not dst then src:close(); return nil, _("No se pudo escribir el capítulo") end
    local ok = true
    while true do
        local block = src:read(1024 * 1024)
        if not block then break end
        if not dst:write(block) then ok = false; break end
    end
    src:close()
    if ok then ok = dst:flush() and true or false end
    dst:close()
    if not ok then os.remove(to); return nil, _("No se pudo escribir el capítulo (¿falta espacio?)") end
    os.remove(from)
    return true
end

return Bridge
