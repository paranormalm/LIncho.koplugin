-- Timing log (setting `timing_log`, off by default): how long the slow steps take on the device.
-- Wraps module functions once at start-up; when off, each wrapper only checks the flag.
-- Lines go to <koreader data>/lnreader-timing.log (outside the library, so storage scans ignore it).
local DataStorage = require("datastorage")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local time = require("ui/time")

local Timing = {}

local unpack = table.unpack or unpack -- LuaJIT (5.1) has no table.pack/unpack
local function pack(...) return { n = select("#", ...), ... } end

Timing.PATH = DataStorage:getDataDir() .. "/lnreader-timing.log"
local MAX_BYTES = 256 * 1024 -- then the old log becomes .old and a new one starts
local STALE_S = 600 -- a "next chapter" start older than this is dropped (cancelled or failed)

local plugin_ref -- set by install
local header_done = false
local pending = {} -- open: { t, what }, next: { t }

function Timing.enabled()
    return plugin_ref ~= nil and plugin_ref.settings:readSetting("timing_log") == true
end

local function header()
    local parts = { "--- LectorIncho " .. tostring(require("lnr/version")) }
    local ok, v = pcall(function() return require("version"):getCurrentRevision() end)
    if ok and v then parts[#parts + 1] = "KOReader " .. v end
    local dok, model = pcall(function() return require("device").model end)
    if dok and model then parts[#parts + 1] = tostring(model) end
    local f = io.open("/proc/meminfo", "r")
    if f then
        local info = f:read("*a") or ""
        f:close()
        local kb = info:match("MemAvailable:%s*(%d+)")
        if kb then parts[#parts + 1] = string.format("RAM libre %d MB", math.floor(tonumber(kb) / 1024)) end
    end
    return table.concat(parts, ", ")
end

-- Appends one line: date, step, seconds, optional detail.
function Timing.write(step, ms, detail)
    local ok, err = pcall(function()
        local size = require("libs/libkoreader-lfs").attributes(Timing.PATH, "size")
        if size and size > MAX_BYTES then
            os.remove(Timing.PATH .. ".old")
            os.rename(Timing.PATH, Timing.PATH .. ".old")
        end
        local f = io.open(Timing.PATH, "a")
        if not f then return end
        if not header_done then
            header_done = true
            f:write(header(), "\n")
        end
        f:write(string.format("%s  %-20s %6.2f s%s\n", os.date("%Y-%m-%d %H:%M:%S"), step, ms / 1000,
            detail and detail ~= "" and ("  " .. detail) or ""))
        f:close()
    end)
    if not ok then logger.warn("LNReader: timing log", err) end
end

local function since_ms(t) return time.to_ms(time.since(t)) end

-- One downloaded chapter. t = time.now() before its subprocess; r = the subprocess result, whose
-- `net` (chapter request(s)), `extra` (pictures or manga pages) and `wait` (site pause) are seconds.
-- "resto" = subprocess start/stop + waiting for KOReader to notice it ended + saving.
function Timing.chapter(t, label, r)
    if not Timing.enabled() then return end
    local total = since_ms(t)
    local net, extra, wait = (r and r.net) or 0, (r and r.extra) or 0, (r and r.wait) or 0
    local rest = total / 1000 - net - extra - wait
    Timing.write("bajar capítulo", total, string.format("%s: red %.2f s, %s %.2f s, pausa %.2f s, resto %.2f s",
        label, net, r and r.extra_name or "extra", extra, wait, rest))
end

-- The whole download: n chapters saved, started at t.
function Timing.batch(t, n)
    if not Timing.enabled() or n == 0 then return end
    local total = since_ms(t)
    Timing.write("descarga total", total, string.format("%d cap., %.2f s por capítulo", n, total / 1000 / n))
end

-- Logs after the screen has been painted: tickAfterNext runs after the next repaint.
local function afterPaint(step, t, detail)
    UIManager:tickAfterNext(function() Timing.write(step, since_ms(t), detail) end)
end

local function base(path)
    return path and tostring(path):match("([^/]+)$") or ""
end

-- Wraps mod[name]: times each call (nested calls of the same function count once).
local function wrap(mod, name, step, opts)
    local orig = mod[name]
    if type(orig) ~= "function" then return end
    local depth = 0
    mod[name] = function(...)
        if depth > 0 or not Timing.enabled() then return orig(...) end
        local t = time.now()
        depth = depth + 1
        local res = pack(pcall(orig, ...))
        depth = depth - 1
        if not res[1] then error(res[2], 0) end
        local okd, detail = true, nil
        if opts and opts.detail then okd, detail = pcall(opts.detail, ...) end
        if not okd then detail = nil end
        if opts and opts.paint then afterPaint(step, t, detail) else Timing.write(step, since_ms(t), detail) end
        return unpack(res, 2, res.n)
    end
end

function Timing.install(plugin)
    plugin_ref = plugin
    if Timing.installed then return end
    Timing.installed = true
    local ok, err = pcall(function()
        local Home = require("lnr/screens/home")
        local Shelf = require("lnr/screens/shelf")
        local Novel = require("lnr/screens/novel")
        local Download = require("lnr/actions/download")
        local Lifecycle = require("lnr/actions/lifecycle")
        local NextChapter = require("lnr/actions/nextchapter")
        local UI = require("lnr/screens/common")

        wrap(Home, "show", "pantalla inicio", { paint = true })
        wrap(Shelf, "showLibrary", "pantalla biblioteca", { paint = true })
        wrap(Novel, "showDetails", "pantalla detalles", { paint = true,
            detail = function(_p, ctx) return ctx and ctx.meta and ctx.meta.title end })
        wrap(Novel, "showChapters", "pantalla capítulos", { paint = true,
            detail = function(_p, ctx) return ctx and ctx.meta and ctx.meta.chapters
                and (#ctx.meta.chapters .. " cap.") end })
        wrap(Download, "build", "crear libro", {
            detail = function(_p, entry)
                local m = entry and entry.meta
                if not m then return nil end
                return string.format("%s (%d cap.)", m.title or "?", #(m.in_book or {}))
            end })
        wrap(Lifecycle, "onCloseDocument", "cerrar libro")

        -- "Siguiente capítulo": from the action to the new chapter on screen (download included).
        local run = NextChapter.run
        NextChapter.run = function(...)
            if Timing.enabled() then pending.next = { t = time.now() } end
            return run(...)
        end
        -- Opening a book: from our open call to its first page on screen.
        local open = UI.open
        UI.open = function(p, path, ...)
            if Timing.enabled() then
                pending.open = { t = time.now(), what = base(path) }
                local nxt = pending.next
                if nxt and time.to_s(time.since(nxt.t)) > STALE_S then pending.next = nil end
            end
            return open(p, path, ...)
        end
        local ready = Lifecycle.onReaderReady
        Lifecycle.onReaderReady = function(...)
            local res = pack(ready(...))
            if Timing.enabled() then
                local o, n = pending.open, pending.next
                pending.open, pending.next = nil, nil
                if n and time.to_s(time.since(n.t)) > STALE_S then n = nil end
                if o then afterPaint("abrir libro", o.t, o.what) end
                if n then afterPaint("siguiente capítulo", n.t, o and o.what) end
            end
            return unpack(res, 1, res.n)
        end
    end)
    if not ok then logger.warn("LNReader: timing install", err) end
end

-- Last lines, newest first, for the viewer in Ajustes.
function Timing.recent(max)
    local f = io.open(Timing.PATH, "r")
    if not f then return nil end
    local lines = {}
    for line in f:lines() do lines[#lines + 1] = line end
    f:close()
    local out = {}
    for i = #lines, math.max(1, #lines - (max or 300) + 1), -1 do out[#out + 1] = lines[i] end
    return table.concat(out, "\n")
end

function Timing.clear()
    os.remove(Timing.PATH)
    os.remove(Timing.PATH .. ".old")
    header_done = false
end

return Timing
