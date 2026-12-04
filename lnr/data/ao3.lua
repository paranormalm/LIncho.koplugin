-- AO3 (archiveofourown.org): account, session and page fetching for sources/ao3.
-- No UI. Runs in the subprocess (network) except Ao3.user/Ao3.forget (main process).
--   * Login like the Z-Library plugin: user + password saved in settings (Sites.account), the
--     session cookies in <data>/lectorincho/cookies/ao3-session.txt (one "a=1; b=2" line).
--     Pages are fetched with the session; when AO3 sends a members-only work to its login page,
--     we log in again once with the saved password and retry.
--   * AO3 refuses fast clients (HTTP 429 after ~5 quick requests, 2026-12): one request every
--     GAP seconds, shared by every subprocess through a stamp file.
--   * A whole work is one page (?view_full_work=true); it is cached CACHE_SECONDS in a temp file,
--     so a work's chapter list and all its chapters cost one request.
local Http = require("lnr/data/http")
local Sites = require("lnr/data/sites")

local Ao3 = {}

Ao3.SITE = "https://archiveofourown.org"
Ao3.KEY = "ao3" -- account key in Sites
Ao3.GAP = 5
Ao3.CACHE_SECONDS = 600
local MAX_HTML = 12 * 1024 * 1024
local TMP = (os.getenv("TMPDIR") or "/tmp")
Ao3.STAMP = TMP .. "/lectorincho-ao3-last"
Ao3.CACHE = TMP .. "/lectorincho-ao3-work.html"
Ao3.RESTRICTED = "Esta obra es solo para usuarios de AO3. Inicia sesión en Ajustes > Fuentes > Novelas > AO3 > Cuenta."
Ao3.WRONG = "AO3 no aceptó el usuario o la contraseña."

function Ao3.sessionFile()
    local ok, Migrate = pcall(require, "lnr/data/migrate")
    if not ok then return nil end
    return Migrate.dataDir() .. "/cookies/ao3-session.txt"
end

local function readAll(path)
    local f = path and io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

local function writeAll(path, data)
    if not path then return false end
    local f = io.open(path, "wb")
    if not f then
        os.execute('mkdir -p "' .. path:match("^(.*)/[^/]*$") .. '"')
        f = io.open(path, "wb")
    end
    if not f then return false end
    f:write(data)
    f:close()
    return true
end

function Ao3.session()
    local s = readAll(Ao3.sessionFile())
    s = s and s:match("^%s*(.-)%s*$")
    return s ~= "" and s or nil
end

function Ao3.user()
    return (Sites.account(Ao3.KEY))
end

-- Log out: forget the password and the session (main process).
function Ao3.forget()
    Sites.setAccount(Ao3.KEY, nil)
    local path = Ao3.sessionFile()
    if path then os.remove(path) end
end

local function now()
    local ok, socket = pcall(require, "socket")
    return ok and socket.gettime and socket.gettime() or os.time()
end

-- Waits until GAP seconds passed since the last AO3 request of any subprocess.
function Ao3.wait()
    local last = tonumber(readAll(Ao3.STAMP) or "") or 0
    local gap = Ao3.GAP - (now() - last)
    if gap > 0 and gap <= Ao3.GAP then require("socket").sleep(gap) end
    writeAll(Ao3.STAMP, tostring(now()))
end

-- "name=value" pairs from a Set-Cookie header (LuaSocket joins several with ", ").
local function setCookies(raw, into)
    raw = tostring(raw or ""):gsub("[Ee]xpires=[^;]*", "")
    for part in raw:gmatch("[^,]+") do
        local name, value = part:match("^%s*([^=;%s]+)=([^;]*)")
        if name and not name:lower():match("^path$") then into[name] = value end
    end
    return into
end

local function cookieLine(jar)
    local names, out = {}, {}
    for k in pairs(jar) do names[#names + 1] = k end
    table.sort(names)
    for _i, k in ipairs(names) do
        if jar[k] ~= "" and jar[k] ~= "deleted" then out[#out + 1] = k .. "=" .. jar[k] end
    end
    return table.concat(out, "; ")
end

-- One raw request (no redirects followed). Returns body, code, headers or nil, message.
function Ao3.raw(method, url, body, headers)
    local http, socketutil, ltn12 = require("socket.http"), require("socketutil"), require("ltn12")
    local socket = require("socket")
    local chunks = {}
    local h = {}
    for k, v in pairs(headers or {}) do h[k] = v end
    if body then
        h["Content-Type"] = "application/x-www-form-urlencoded"
        h["Content-Length"] = tostring(#body)
    end
    socketutil:set_timeout(socketutil.LARGE_BLOCK_TIMEOUT, Http.LIST_TOTAL)
    local code, rh, status = socket.skip(1, http.request{
        url = url, method = method, headers = h, redirect = false,
        source = body and ltn12.source.string(body) or nil,
        sink = socketutil.table_sink(chunks),
    })
    socketutil:reset_timeout()
    if rh == nil then return nil, "Error de red: " .. tostring(status or code) end
    return table.concat(chunks), code, rh
end

local function enc(s)
    return (tostring(s):gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end))
end

local function form(t)
    local out = {}
    for _i, kv in ipairs(t) do out[#out + 1] = enc(kv[1]) .. "=" .. enc(kv[2]) end
    return table.concat(out, "&")
end

-- Logs in and saves the session. Returns true, or nil, message, rejected (true = wrong user/password).
function Ao3.login(user, pass)
    Ao3.wait()
    local page, code, headers = Ao3.raw("GET", Ao3.SITE .. "/users/login")
    if not page then return nil, code end
    if code ~= 200 then return nil, "HTTP " .. tostring(code) end
    local jar = setCookies(headers["set-cookie"], {})
    local form_html = page:match('<form[^>]-id="new_user"(.-)</form>') or page
    local token = form_html:match('name="authenticity_token"%s+value="([^"]+)"')
        or form_html:match('value="([^"]+)"%s+name="authenticity_token"')
    if not token then return nil, "AO3 cambió su página de inicio de sesión" end
    Ao3.wait()
    local body = form{ { "authenticity_token", token }, { "user[login]", user }, { "user[password]", pass },
        { "user[remember_me]", "1" }, { "commit", "Log in" } }
    local answer, pcode, pheaders = Ao3.raw("POST", Ao3.SITE .. "/users/login", body,
        { Cookie = cookieLine(jar), Referer = Ao3.SITE .. "/users/login", Origin = Ao3.SITE })
    if not answer then return nil, pcode end
    setCookies(pheaders["set-cookie"], jar)
    local where = tostring(pheaders.location or "")
    local ok = (pcode == 302 or pcode == 303) and not where:find("/users/login", 1, true)
        and not where:find("auth_error", 1, true)
    if not ok then
        if pcode == 429 or pcode >= 500 then return nil, "HTTP " .. tostring(pcode) end
        return nil, Ao3.WRONG, true
    end
    if not writeAll(Ao3.sessionFile(), cookieLine(jar)) then
        return nil, "No se pudo guardar la sesión de AO3"
    end
    return true
end

-- AO3 sends members-only works (when logged out or the session expired) to its login page.
function Ao3.isLoginPage(html)
    return html:find('id="new_user"', 1, true) ~= nil
end

-- A page with the saved session; logs in again (once) when AO3 asks for it.
-- Returns html, or nil, message, notice.
function Ao3.get(path)
    local url = path:match("^https?://") and path or Ao3.SITE .. path
    local function fetch()
        Ao3.wait()
        local session = Ao3.session()
        return Http.getBinary(url, MAX_HTML, session and { Cookie = session } or nil, Http.LIST_TOTAL)
    end
    local html, err = fetch()
    if not html then return nil, err end
    if not Ao3.isLoginPage(html) then return html end
    local user, pass = Sites.account(Ao3.KEY)
    if not user then return nil, Ao3.RESTRICTED, true end
    local ok, lerr, rejected = Ao3.login(user, pass)
    if not ok then return nil, rejected and (Ao3.WRONG .. " Revisa la cuenta en Ajustes.") or lerr, rejected end
    html, err = fetch()
    if not html then return nil, err end
    if Ao3.isLoginPage(html) then return nil, Ao3.RESTRICTED, true end
    return html
end

-- A whole work (every chapter on one page), cached for a few minutes across subprocesses.
function Ao3.work(id)
    local cached = readAll(Ao3.CACHE)
    if cached then
        local stamp, cid, html = cached:match("^(%d+) (%d+)\n(.*)$")
        if cid == id and os.time() - (tonumber(stamp) or 0) < Ao3.CACHE_SECONDS then return html end
    end
    local html, err, notice = Ao3.get("/works/" .. id .. "?view_full_work=true&view_adult=true")
    if not html then return nil, err, notice end
    writeAll(Ao3.CACHE, os.time() .. " " .. id .. "\n" .. html)
    return html
end

return Ao3
