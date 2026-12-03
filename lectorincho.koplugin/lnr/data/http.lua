-- Cliente HTTP/JSON mínimo. Es bloqueante: llamarlo desde un subproceso (ver main.lua).
local JSON = require("json")
local http = require("socket.http")
local logger = require("logger")
local socket = require("socket")
local socketutil = require("socketutil")

local Http = {}

-- Total seconds for big text answers (full chapter lists, JSON, updates). KOReader's LARGE total is 30 s,
-- too short for long series (Weeb Central, 899 chapters: ~20 s on PC). Never used for pages or pictures.
Http.LIST_TOTAL = 60

-- Cloudflare sites: cookies copied by hand from a desktop browser.
-- <data dir>/lectorincho/cookies/cookies.txt  = "Get cookies.txt LOCALLY" export (Netscape format)
-- <data dir>/lectorincho/cookies/user-agent.txt = that browser's User-Agent (one line)
-- Cloudflare only accepts cf_clearance with the same User-Agent and IP as the browser.
local cookie_jar -- { {domain, sub, path, name, value}, ... }, ua; loaded once per process
local cookie_ua

local function cookieDir()
    local ok, Migrate = pcall(require, "lnr/data/migrate") -- needs KOReader's datastorage
    if not ok then return nil end
    return Migrate.dataDir() .. "/cookies"
end

local function loadCookies()
    if cookie_jar then return end
    cookie_jar = {}
    local dir = cookieDir()
    if not dir then return end
    local f = io.open(dir .. "/cookies.txt", "r")
    if f then
        for line in f:lines() do
            line = line:gsub("^#HttpOnly_", ""):gsub("\r$", "")
            if line ~= "" and line:sub(1, 1) ~= "#" then
                local domain, sub, path, _secure, _exp, name, value =
                    line:match("^([^\t]+)\t([^\t]+)\t([^\t]+)\t([^\t]+)\t([^\t]+)\t([^\t]+)\t?(.*)$")
                if domain then
                    cookie_jar[#cookie_jar + 1] = { domain = domain:lower():gsub("^%.", ""),
                        sub = sub == "TRUE" or domain:sub(1, 1) == ".", path = path, name = name, value = value }
                end
            end
        end
        f:close()
    end
    f = io.open(dir .. "/user-agent.txt", "r")
    if f then
        cookie_ua = (f:read("*l") or ""):match("^%s*(.-)%s*$")
        if cookie_ua == "" then cookie_ua = nil end
        f:close()
    end
end

-- Adds Cookie (and the browser User-Agent) when the cookies file has cookies for this host.
local function withCookies(url, headers)
    loadCookies()
    if #cookie_jar == 0 then return headers end
    local host, path = url:match("^https?://([^/:?#]+)[^/?#]*([^?#]*)")
    if not host then return headers end
    host = host:lower()
    if path == "" then path = "/" end
    local parts = {}
    for _, c in ipairs(cookie_jar) do
        local match = host == c.domain or (c.sub and host:sub(-#c.domain - 1) == "." .. c.domain)
        if match and path:sub(1, #c.path) == c.path then parts[#parts + 1] = c.name .. "=" .. c.value end
    end
    if #parts == 0 then return headers end
    local out = {}
    for k, v in pairs(headers or {}) do out[k] = v end
    out["Cookie"] = table.concat(parts, "; ")
    if cookie_ua then out["User-Agent"] = cookie_ua end
    return out
end

-- "HTTP 403", or "HTTP 403 Cloudflare" when Cloudflare answered with its browser check
-- (sources compare "HTTP 404" exactly: only blocked answers get the extra word).
local function httpError(code, headers)
    local cf = type(headers) == "table" and tostring(headers["cf-mitigated"] or ""):lower() == "challenge"
    return "HTTP " .. tostring(code) .. (cf and " Cloudflare" or "")
end

function Http.encode(s)
    return (s:gsub("[^%w%-_%.~]", function(c)
        return string.format("%%%02X", c:byte())
    end))
end

-- Devuelve la tabla decodificada, o nil y un mensaje de error.
function Http.getJSON(url)
    local chunks = {}
    socketutil:set_timeout(socketutil.LARGE_BLOCK_TIMEOUT, Http.LIST_TOTAL)
    local code, headers, status = socket.skip(1, http.request{
        url = url,
        method = "GET",
        headers = withCookies(url, {
            ["Accept"] = "application/json",
            ["Cache-Control"] = "no-cache",
        }),
        sink = socketutil.table_sink(chunks),
    })
    socketutil:reset_timeout()

    if headers == nil then
        logger.warn("LNReader: error de red", url, status or code)
        return nil, "Error de red: " .. tostring(status or code)
    end
    if code ~= 200 then
        logger.warn("LNReader: HTTP", code, url)
        return nil, "El servidor respondió " .. httpError(code, headers)
    end
    local body = table.concat(chunks)
    local ok, data = pcall(JSON.decode, body)
    if not ok or type(data) ~= "table" then
        logger.warn("LNReader: JSON inválido", url, body:sub(1, 200))
        return nil, "Respuesta no válida (no es JSON)"
    end
    return data
end

-- Descarga binaria (portadas, páginas de manga) con límite de tamaño.
-- total: segundos máximos (20 por defecto: una portada no debe retrasar la carga de la novela).
function Http.getBinary(url, max_bytes, headers_in, total)
    local chunks, size = {}, 0
    socketutil:set_timeout(socketutil.FILE_BLOCK_TIMEOUT, total or 20)
    local sink = socketutil.table_sink(chunks)
    local code, headers, status = socket.skip(1, http.request{
        url = url,
        method = "GET",
        headers = withCookies(url, headers_in),
        sink = function(chunk, err)
            if chunk then
                size = size + #chunk
                if size > max_bytes then return nil, "archivo demasiado grande" end
            end
            return sink(chunk, err)
        end,
    })
    socketutil:reset_timeout()
    if headers == nil then return nil, "Error de red: " .. tostring(status or code) end
    if code ~= 200 then return nil, httpError(code, headers) end
    return table.concat(chunks)
end

-- POST (p. ej. la lista de capítulos de los sitios Madara). Devuelve el texto.
-- body: opcional, formulario ya codificado (a=1&b=2); headers_in: cabeceras extra.
function Http.post(url, max_bytes, body, headers_in)
    local chunks, size = {}, 0
    body = body or ""
    local h = { ["Content-Length"] = tostring(#body), ["X-Requested-With"] = "XMLHttpRequest" }
    if body ~= "" then h["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8" end
    for k, v in pairs(headers_in or {}) do h[k] = v or nil end -- false removes a default header
    socketutil:set_timeout(socketutil.LARGE_BLOCK_TIMEOUT, Http.LIST_TOTAL)
    local sink = socketutil.table_sink(chunks)
    local code, headers, status = socket.skip(1, http.request{
        url = url,
        method = "POST",
        headers = withCookies(url, h),
        source = body ~= "" and require("ltn12").source.string(body) or nil,
        sink = function(chunk, err)
            if chunk then
                size = size + #chunk
                if size > max_bytes then return nil, "archivo demasiado grande" end
            end
            return sink(chunk, err)
        end,
    })
    socketutil:reset_timeout()
    if headers == nil then return nil, "Error de red: " .. tostring(status or code) end
    if code ~= 200 and code ~= 201 then return nil, httpError(code, headers) end -- 201: paste.rs
    return table.concat(chunks)
end

-- Adónde redirige una dirección (cabecera Location), sin seguirla. nil y mensaje si no redirige.
function Http.location(url)
    socketutil:set_timeout(socketutil.FILE_BLOCK_TIMEOUT, 20)
    local code, headers, status = socket.skip(1, http.request{
        url = url,
        method = "HEAD",
        headers = withCookies(url),
        redirect = false,
    })
    socketutil:reset_timeout()
    if headers == nil then return nil, "Error de red: " .. tostring(status or code) end
    if headers.location and code >= 300 and code < 400 then return headers.location end
    return nil, httpError(code, headers)
end

-- Descarga grande (actualizaciones). Sigue redirecciones a mano: GitHub manda a otro servidor.
function Http.download(url, max_bytes)
    for _ = 1, 5 do
        local chunks, size = {}, 0
        socketutil:set_timeout(socketutil.LARGE_BLOCK_TIMEOUT, Http.LIST_TOTAL)
        local sink = socketutil.table_sink(chunks)
        local code, headers, status = socket.skip(1, http.request{
            url = url,
            method = "GET",
            headers = withCookies(url),
            redirect = false,
            sink = function(chunk, err)
                if chunk then
                    size = size + #chunk
                    if size > max_bytes then return nil, "archivo demasiado grande" end
                end
                return sink(chunk, err)
            end,
        })
        socketutil:reset_timeout()
        if headers == nil then return nil, "Error de red: " .. tostring(status or code) end
        local location = headers.location
        if (code == 301 or code == 302 or code == 303 or code == 307 or code == 308) and location then
            url = location
        elseif code ~= 200 then
            return nil, httpError(code, headers)
        else
            return table.concat(chunks)
        end
    end
    return nil, "Demasiadas redirecciones"
end

return Http
