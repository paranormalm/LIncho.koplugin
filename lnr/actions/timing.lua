-- Timing log (setting `timing_log`, off by default): how long each step takes on the device and how much RAM.
-- Off from start-up: nothing is wrapped. Turned on: every function of lnr/actions, data and screens is wrapped
-- once (count, time, Lua memory); named steps and slow calls write a line with RAM; a RAM sample every 60 s;
-- page turns; plugin warnings. Lines are buffered and written every few seconds (Kindle flash is slow).
-- Files in <koreader data>: lnreader-timing.log (+ .old), lnreader-timing.stats (JSON, survives restarts).
local DataStorage = require("datastorage")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local time = require("ui/time")

local Timing = {}

local unpack = table.unpack or unpack -- LuaJIT (5.1) has no table.pack/unpack
local function pack(...) return { n = select("#", ...), ... } end

Timing.PATH = DataStorage:getDataDir() .. "/lectorincho-timing.log"
Timing.STATS = DataStorage:getDataDir() .. "/lectorincho-timing.stats"
Timing.UPLOAD_BYTES = 140 * 1024 -- bpa.st refuses ~250 KB (its limit counts the highlighted page)
local MAX_BYTES = 512 * 1024 -- then the old log becomes .old and a new one starts
local STALE_S = 600 -- a "next chapter" start older than this is dropped (cancelled or failed)
local SLOW_MS = 300 -- any wrapped call this slow gets its own line
local SLOW_PAGE_MS = 1000
local HOT = 20000 -- after this many calls a function is only counted, not timed (keeps the Kindle fluid)
local FLUSH_S = 5
local SAMPLE_S = 60

local plugin_ref -- set by install
local header_done = false
local pending = {} -- open: { t, what }, next: { t }
local buffer = {}
local flush_scheduled = false
local stats -- name -> { n, ms, max, mem } ; mem = largest Lua growth in KB
local peak = { rss = 0, at = "" }
local pages = { n = 0, ms = 0, max = 0 }
local stats_dirty = false
local started = false
local sampling = false
local in_log = false

local main_pid
local function pid()
    local ok, ffi = pcall(require, "ffi")
    if not ok then return nil end
    pcall(ffi.cdef, "int getpid(void);")
    local pok, p = pcall(function() return ffi.C.getpid() end)
    return pok and tonumber(p) or nil
end
main_pid = pid()

function Timing.enabled()
    return plugin_ref ~= nil and plugin_ref.settings:readSetting("timing_log") == true
end

-- RAM in MB: rss = all of KOReader (book, images, Lua), lua = Lua heap only, free / total = whole Kindle.
function Timing.mem()
    local m = { lua = collectgarbage("count") / 1024 }
    local f = io.open("/proc/self/statm", "r")
    if f then
        local s = f:read("*l") or ""
        f:close()
        local res = tonumber(s:match("^%d+%s+(%d+)"))
        if res then m.rss = res * 4096 / 1048576 end
    end
    f = io.open("/proc/meminfo", "r")
    if f then
        local info = f:read("*a") or ""
        f:close()
        local free = tonumber(info:match("MemAvailable:%s*(%d+)"))
        local total = tonumber(info:match("MemTotal:%s*(%d+)"))
        if free then m.free = free / 1024 end
        if total then m.total = total / 1024 end
    end
    -- KOReader's page cache (decoded pages/images): part of rss, kept up to its budget
    local ok, used, max = pcall(function()
        local DocCache = package.loaded["document/doccache"]
        if not (DocCache and DocCache.cache and DocCache.cache.used_size) then return nil end
        return DocCache.cache:used_size() / 1048576, (DocCache.size or 0) / 1048576
    end)
    if ok and used then m.cache, m.cache_max = used, max end
    return m
end

local function memText(m)
    local parts = {}
    if m.rss then parts[#parts + 1] = string.format("KO %.0f MB", m.rss) end
    parts[#parts + 1] = string.format("Lua %.1f", m.lua)
    if m.cache then parts[#parts + 1] = string.format("caché %.0f/%.0f", m.cache, m.cache_max or 0) end
    if m.free then parts[#parts + 1] = string.format("libre %.0f", m.free) end
    return table.concat(parts, ", ")
end

local function header()
    local parts = { "--- LectorIncho " .. tostring(require("lnr/version")) }
    local ok, v = pcall(function() return require("version"):getCurrentRevision() end)
    if ok and v then parts[#parts + 1] = "KOReader " .. v end
    local dok, model = pcall(function() return require("device").model end)
    if dok and model then parts[#parts + 1] = tostring(model) end
    local m = Timing.mem()
    if m.free then parts[#parts + 1] = string.format("RAM libre %d MB de %d", math.floor(m.free), math.floor(m.total or 0)) end
    return table.concat(parts, ", ")
end

local function inChild()
    return main_pid ~= nil and pid() ~= main_pid
end

-- Writes the buffered lines. A subprocess (fork) never writes: it holds a copy of the parent's buffer.
function Timing.flush()
    flush_scheduled = false
    if #buffer == 0 or inChild() then return end
    local lines = buffer
    buffer = {}
    local ok, err = pcall(function()
        local size = tonumber((require("libs/libkoreader-lfs").attributes(Timing.PATH, "size")))
        if size and size > MAX_BYTES then
            os.remove(Timing.PATH .. ".old")
            os.rename(Timing.PATH, Timing.PATH .. ".old")
        end
        local f = io.open(Timing.PATH, "a")
        if not f then return end
        f:write(table.concat(lines, "\n"), "\n")
        f:close()
    end)
    if not ok and not in_log then
        in_log = true
        logger.warn("LNReader: timing log", err)
        in_log = false
    end
end

local function scheduleFlush()
    if flush_scheduled then return end
    if type(UIManager.scheduleIn) ~= "function" then return Timing.flush() end
    flush_scheduled = true
    UIManager:scheduleIn(FLUSH_S, Timing.flush)
end

-- Appends one line: date, step, seconds, optional detail, RAM.
function Timing.write(step, ms, detail)
    local ok, err = pcall(function()
        if not header_done then
            header_done = true
            buffer[#buffer + 1] = header()
        end
        local m = Timing.mem()
        if m.rss and m.rss > peak.rss then peak.rss, peak.at = m.rss, step end
        buffer[#buffer + 1] = string.format("%s  %-20s %6.2f s%s  | %s", os.date("%Y-%m-%d %H:%M:%S"), step, ms / 1000,
            detail and detail ~= "" and ("  " .. detail) or "", memText(m))
    end)
    if not ok and not in_log then
        in_log = true
        logger.warn("LNReader: timing log", err)
        in_log = false
    end
    scheduleFlush()
end

local function since_ms(t) return time.to_ms(time.since(t)) end

-- Stats ----------------------------------------------------------------------

local function loadStats()
    if stats then return end
    stats = {}
    local f = io.open(Timing.STATS, "r")
    if not f then return end
    local data = f:read("*a")
    f:close()
    local ok, saved = pcall(function() return require("json").decode(data) end)
    if ok and type(saved) == "table" then
        if type(saved.stats) == "table" then stats = saved.stats end
        if type(saved.pages) == "table" then pages = saved.pages end
        if type(saved.peak) == "table" and tonumber(saved.peak.rss) then peak = saved.peak end
    end
end

function Timing.saveStats()
    if not stats_dirty or inChild() or not stats then return end
    stats_dirty = false
    pcall(function()
        local data = require("json").encode({ stats = stats, pages = pages, peak = peak })
        local f = io.open(Timing.STATS .. ".tmp", "w")
        if not f then return end
        f:write(data)
        f:close()
        os.rename(Timing.STATS .. ".tmp", Timing.STATS)
    end)
end

local function record(name, ms, grow)
    local st = stats[name]
    if not st then st = { n = 0, ms = 0, max = 0, mem = 0 }; stats[name] = st end
    st.n = st.n + 1
    st.ms = st.ms + ms
    if ms > st.max then st.max = ms end
    if grow and grow > st.mem then st.mem = grow end
    stats_dirty = true
    return st
end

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

-- "abrir libro" split in parts: o = pending.open (t, screens, handoff, ready), done = after the first paint.
-- pantallas = our screens closing; cierre = KOReader closing the open book (+ its "Opening" message);
-- abrir = until the reader is ready; 1ª pág = until the first page is on screen.
-- Inside "cierre" (between UI.open's "screens" and "handoff"): time KOReader's own steps and each
-- reader module's close handlers (other plugins too: Zen-os, PanelsPlus, Statistics).
local function inSwitch()
    local o = Timing.enabled() and pending.open
    return o and o.parts and not o.handoff and o
end
local function timed(obj, key, label)
    local orig = obj and obj[key]
    if type(orig) ~= "function" then return end
    obj[key] = function(...)
        local o = inSwitch()
        if not o then return orig(...) end
        local t0 = time.now()
        local res = pack(orig(...))
        local l = type(label) == "function" and label(...) or label
        if l then o.parts[#o.parts + 1] = { l, time.to_ms(time.now() - t0) } end
        return unpack(res, 1, res.n)
    end
end
local function watchSwitch()
    local ReaderUI = require("apps/reader/readerui")
    timed(ReaderUI, "saveSettings", "guardar .sdr")
    timed(require("document/doccache"), "serialize", "guardar página")
    timed(ReaderUI, "closeDocument", "cerrar archivo")
    timed(UIManager, "broadcastEvent", function(_, ev)
        return ev and ev.handler == "onShowingReader" and "avisar abrir" or nil
    end)
    timed(UIManager, "forceRePaint", "pintar aviso")
    timed(require("pluginloader"), "finalize", "plugins finalize")
    timed(require("apps/filemanager/filemanager"), "onClose", "cerrar explorador")
    timed(UIManager, "close", function(_, w)
        return w and w == (plugin_ref and plugin_ref.ui) and "quitar pantalla" or nil
    end)
end
local watched = setmetatable({}, { __mode = "k" })
local function watchModules()
    local ui = plugin_ref and plugin_ref.ui
    if not ui or watched[ui] then return end
    watched[ui] = true
    -- every event each module gets (deep work inside a plugin counts for that plugin), and the totals
    local function byEvent(prefix)
        return function(_, ev) return prefix .. "." .. tostring(ev and ev.handler or "?"):gsub("^on", "") end
    end
    for _, m in ipairs(ui) do
        timed(m, "handleEvent", byEvent(m.name or "?"))
        if type(m.onClose) == "function" then timed(m, "onClose", (m.name or "?") .. ".Close") end
    end
    timed(ui, "handleEvent", byEvent("total"))
end

local function openDetail(o, done)
    local function gap(a, b) return (a and b) and time.to_ms(b - a) / 1000 or nil end
    local parts = {}
    local function add(label, s) if s then parts[#parts + 1] = string.format("%s %.2f", label, s) end end
    add("pantallas", gap(o.t, o.screens))
    add("cierre", gap(o.screens, o.handoff))
    add("abrir", gap(o.handoff or o.t, o.ready))
    add("1ª pág", gap(o.ready, done))
    if #parts == 0 then return o.what end
    -- "cierre" split (switchParts): KOReader steps and each slow plugin, in seconds
    local inner = {}
    for _, p in ipairs(o.parts or {}) do
        if p[2] >= 15 then inner[#inner + 1] = string.format("%s %.2f", p[1], p[2] / 1000) end
    end
    if #inner > 0 then parts[#parts + 1] = "cierre: " .. table.concat(inner, ", ") end
    return string.format("%s (%s s)", o.what or "", table.concat(parts, ", "))
end

-- After a book closes: is the memory given back? Line 1 = RAM when the close began; 5 s later the RAM
-- again; then a full Lua collection (frees images still held by Lua objects) and the RAM after it.
local AFTER_CLOSE_S = 5
local close_seq = 0
local function memAfterClose(before)
    close_seq = close_seq + 1
    local seq = close_seq
    UIManager:scheduleIn(AFTER_CLOSE_S, function()
        if seq ~= close_seq or not Timing.enabled() then return end -- another close came first
        local later = Timing.mem()
        local t = time.now()
        collectgarbage("collect")
        collectgarbage("collect") -- twice: the first only runs the finalizers
        local gc_ms = since_ms(t)
        local after = Timing.mem()
        local function mb(m) return m.rss and string.format("%.0f", m.rss) or "?" end
        local function cache(m) return m.cache and string.format("%.0f", m.cache) or "?" end
        Timing.write("memoria tras cerrar", gc_ms, string.format(
            "KO %s -> %s s después %s -> tras GC %s MB; caché %s -> %s -> %s MB; Lua %.1f -> %.1f -> %.1f",
            mb(before), AFTER_CLOSE_S, mb(later), mb(after), cache(before), cache(later), cache(after),
            before.lua, later.lua, after.lua))
    end)
end

-- Page turns (main.lua PageUpdate / PosUpdate): from the event to the page on screen.
local turning = false
function Timing.pageTurn()
    if turning or not Timing.enabled() then return end
    turning = true
    local t = time.now()
    UIManager:tickAfterNext(function()
        turning = false
        local ms = since_ms(t)
        pages.n = pages.n + 1
        pages.ms = pages.ms + ms
        if ms > pages.max then pages.max = ms end
        stats_dirty = true
        if ms >= SLOW_PAGE_MS then Timing.write("pasar página", ms) end
    end)
end

-- Wrapping ---------------------------------------------------------------------

local wrapped = setmetatable({}, { __mode = "k" }) -- module table -> { name = true }

-- Wraps mod[name]: stats for every call; `step` = always write a line (named step), else only slow calls.
-- Nested calls of a named step count once.
local function wrap(mod, modname, name, step, opts)
    local orig = mod[name]
    if type(orig) ~= "function" then return end
    wrapped[mod] = wrapped[mod] or {}
    if wrapped[mod][name] then return end
    wrapped[mod][name] = true
    local key = modname .. "." .. name
    local depth = 0
    mod[name] = function(...)
        if not Timing.enabled() or not stats then return orig(...) end
        local st = stats[key]
        if st and st.n >= HOT then st.n = st.n + 1; return orig(...) end
        if step and depth > 0 then return orig(...) end
        local t = time.now()
        local before = collectgarbage("count")
        depth = depth + 1
        local res = pack(pcall(orig, ...))
        depth = depth - 1
        if not res[1] then error(res[2], 0) end
        local ms = since_ms(t)
        record(key, ms, collectgarbage("count") - before)
        if step then
            local okd, detail = true, nil
            if opts and opts.detail then okd, detail = pcall(opts.detail, ...) end
            if not okd then detail = nil end
            if opts and opts.paint then afterPaint(step, t, detail) else Timing.write(step, ms, detail) end
        elseif ms >= SLOW_MS then
            Timing.write(key, ms, "lento")
        end
        return unpack(res, 2, res.n)
    end
end

local function lnrDir()
    local src = debug.getinfo(1, "S").source or ""
    return src:match("^@(.-lnr/)actions/timing%.lua$")
end

-- Every function of every lnr/actions, data and screens module (loaded now if needed).
local function wrapAll()
    local dir = lnrDir()
    local lfs = require("libs/libkoreader-lfs")
    for _i, sub in ipairs{ "actions", "data", "screens" } do
        local ok, iter, state = pcall(lfs.dir, dir and (dir .. sub) or "")
        if ok and iter then
            for file in iter, state do
                local name = file:match("^(.+)%.lua$")
                local modname = name and ("lnr/" .. sub .. "/" .. name)
                if modname and modname ~= "lnr/actions/timing" then
                    local rok, mod = pcall(require, modname)
                    if rok and type(mod) == "table" then
                        local short = sub .. "/" .. name
                        local names = {}
                        for k, v in pairs(mod) do
                            if type(k) == "string" and type(v) == "function" and k:sub(1, 2) ~= "__" then
                                names[#names + 1] = k
                            end
                        end
                        for _j, k in ipairs(names) do wrap(mod, short, k) end
                    end
                end
            end
        end
    end
end

-- Plugin warnings and errors also go to the log (written at once: the next thing may be a crash).
local function hookLogger()
    for _i, level in ipairs{ "warn", "err" } do
        local orig = logger[level]
        if type(orig) == "function" then
            logger[level] = function(...)
                orig(...)
                if in_log or not Timing.enabled() then return end
                local parts = {}
                for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
                local text = table.concat(parts, " ")
                if text:find("LNReader", 1, true) and not text:find("timing log", 1, true) then
                    in_log = true
                    Timing.write(level == "err" and "ERROR" or "aviso", 0, text:sub(1, 400))
                    Timing.flush()
                    in_log = false
                end
            end
        end
    end
end

local function sample()
    if not Timing.enabled() then sampling = false; return end
    local reader = plugin_ref and plugin_ref.ui and plugin_ref.ui.document and plugin_ref.ui.document.file
    Timing.write("ram", 0, reader and ("leyendo " .. base(reader)) or nil)
    Timing.saveStats()
    UIManager:scheduleIn(SAMPLE_S, sample)
end

-- Turns the measuring on (once per KOReader run): called by install when the setting is on,
-- and by the menu switch.
function Timing.start()
    if not Timing.enabled() then return end
    loadStats()
    if not sampling and type(UIManager.scheduleIn) == "function" then
        sampling = true
        UIManager:scheduleIn(SAMPLE_S, sample)
    end
    if started then return end
    started = true
    local ok, err = pcall(function()
        local Home = require("lnr/screens/home")
        local Shelf = require("lnr/screens/shelf")
        local Novel = require("lnr/screens/novel")
        local Download = require("lnr/actions/download")
        local Lifecycle = require("lnr/actions/lifecycle")
        local NextChapter = require("lnr/actions/nextchapter")
        local UI = require("lnr/screens/common")

        wrap(Home, "screens/home", "show", "pantalla inicio", { paint = true })
        wrap(Shelf, "screens/shelf", "showLibrary", "pantalla biblioteca", { paint = true })
        wrap(Novel, "screens/novel", "showDetails", "pantalla detalles", { paint = true,
            detail = function(_p, ctx) return ctx and ctx.meta and ctx.meta.title end })
        wrap(Novel, "screens/novel", "showChapters", "pantalla capítulos", { paint = true,
            detail = function(_p, ctx) return ctx and ctx.meta and ctx.meta.chapters
                and (#ctx.meta.chapters .. " cap.") end })
        wrap(Download, "actions/download", "build", "crear libro", {
            detail = function(_p, entry)
                local m = entry and entry.meta
                if not m then return nil end
                return string.format("%s (%d cap.)", m.title or "?", #(m.in_book or {}))
            end })
        wrap(Lifecycle, "actions/lifecycle", "onCloseDocument", "cerrar libro")
        -- RAM at the start of the close (the book is still open), then memAfterClose
        local closing = Lifecycle.onCloseDocument
        Lifecycle.onCloseDocument = function(p, ...)
            if Timing.enabled() and not (p and p.reloading_document) then
                local mok, m = pcall(Timing.mem)
                if mok then pcall(memAfterClose, m) end
            end
            return closing(p, ...)
        end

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
                if o then
                    o.ready = time.now()
                    UIManager:tickAfterNext(function()
                        local done = time.now()
                        Timing.write("abrir libro", time.to_ms(done - o.t), openDetail(o, done))
                    end)
                end
                if n then afterPaint("siguiente capítulo", n.t, o and o.what) end
            end
            return unpack(res, 1, res.n)
        end
    end)
    if not ok then logger.warn("LNReader: timing install", err) end
    -- apart, so one module that fails to load does not stop the rest
    ok, err = pcall(wrapAll)
    if not ok then logger.warn("LNReader: timing install (all)", err) end
    -- after wrapAll, so the marker itself is not wrapped and counted
    pcall(function()
        require("lnr/screens/common").phase = function(name)
            local o = Timing.enabled() and pending.open
            if o and (name == "screens" or name == "handoff") then o[name] = time.now() end
            if o and name == "screens" then
                o.parts = {}
                pcall(watchModules)
            end
        end
    end)
    pcall(watchSwitch)
    pcall(hookLogger)
    Timing.write("medición activa", 0)
end

function Timing.install(plugin)
    plugin_ref = plugin
    if Timing.enabled() then Timing.start() end
end

-- Reading back -------------------------------------------------------------------

local function readLines(path)
    local lines = {}
    local f = io.open(path, "r")
    if not f then return lines end
    for line in f:lines() do lines[#lines + 1] = line end
    f:close()
    return lines
end

-- Last lines, newest first, for the viewer in Ajustes.
function Timing.recent(max)
    Timing.flush()
    local lines = readLines(Timing.PATH)
    if #lines == 0 then return nil end
    local out = {}
    for i = #lines, math.max(1, #lines - (max or 300) + 1), -1 do out[#out + 1] = lines[i] end
    return table.concat(out, "\n")
end

local function tail(path, bytes)
    local f = io.open(path, "rb")
    if not f then return nil end
    local size = f:seek("end")
    f:seek("set", math.max(0, size - bytes))
    local data = f:read("*a")
    f:close()
    if size > bytes then data = data:gsub("^[^\n]*\n", "") end
    return data
end

local function top(by, n)
    local list = {}
    for name, st in pairs(stats or {}) do list[#list + 1] = { name = name, st = st } end
    table.sort(list, function(a, b) return by(a.st) > by(b.st) end)
    local out = {}
    for i = 1, math.min(n, #list) do
        local e = list[i]
        local st = e.st
        if by(st) <= 0 then break end
        local timed = math.min(st.n, HOT)
        out[#out + 1] = string.format("%-34s %7d  total %8.2f s  media %6.3f s  máx %6.2f s  +Lua %6.0f KB",
            e.name, st.n, st.ms / 1000, timed > 0 and st.ms / 1000 / timed or 0, st.max / 1000, st.mem)
    end
    return table.concat(out, "\n")
end

-- Summary (and with `max_bytes`, the newest log lines that fit), for "Ver resumen" and the upload.
function Timing.report(max_bytes)
    Timing.flush()
    loadStats()
    local m = Timing.mem()
    local out = {
        "=== Registro LectorIncho ===",
        header():gsub("^%-%-%- ", ""),
        os.date("Enviado %Y-%m-%d %H:%M:%S"),
        string.format("RAM ahora: %s, total %.0f MB. Pico de KOReader: %.0f MB (en \"%s\")",
            memText(m), m.total or 0, peak.rss or 0, peak.at or ""),
        pages.n > 0 and string.format("Páginas: %d pasadas, media %.2f s, máx %.2f s",
            pages.n, pages.ms / 1000 / pages.n, pages.max / 1000) or "Páginas: sin datos",
        "",
        "-- Más lentas (una vez) --", top(function(st) return st.max end, 15), "",
        "-- Más tiempo en total --", top(function(st) return st.ms end, 15), "",
        "-- Más memoria Lua de golpe --", top(function(st) return st.mem end, 10), "",
        "-- Más llamadas --", top(function(st) return st.n end, 10), "",
    }
    local crash = tail(DataStorage:getDataDir() .. "/crash.log", 6000)
    if crash and crash ~= "" then
        out[#out + 1] = "-- crash.log (final) --"
        out[#out + 1] = crash
        out[#out + 1] = ""
    end
    local text = table.concat(out, "\n")
    if not max_bytes then return text end
    -- the newest lines that fit, printed oldest first (.old before the current file)
    local lines = readLines(Timing.PATH .. ".old")
    for _i, l in ipairs(readLines(Timing.PATH)) do lines[#lines + 1] = l end
    local room = max_bytes - #text - 100
    local first = #lines + 1
    while first > 1 and room - #lines[first - 1] - 1 > 0 do
        first = first - 1
        room = room - #lines[first] - 1
    end
    local log = {}
    for i = first, #lines do log[#log + 1] = lines[i] end
    return text .. "\n-- Registro (" .. #log .. " líneas, de antiguo a nuevo) --\n" .. table.concat(log, "\n") .. "\n"
end

-- Runs in a subprocess (network). Returns { url, raw, code, expires } or nil, error.
function Timing.upload(text)
    local Http = require("lnr/data/http")
    local body = "raw=" .. Http.encode(text) .. "&lexer=text&expiry=1week"
    local res, err = Http.post("https://bpa.st/curl", 64 * 1024, body,
        { ["X-Requested-With"] = false, ["Content-Type"] = "application/x-www-form-urlencoded" })
    local url = res and res:match("Paste URL:%s*(%S+)")
    if url then
        return { url = url, raw = res:match("Raw URL:%s*(%S+)") or url, code = url:match("([^/]+)$"),
            expires = "1 semana" }
    end
    -- backup: paste.rs takes only small texts (about 30 KB)
    local small = #text > 24000 and text:sub(1, 24000) .. "\n[recortado]\n" or text
    local res2, err2 = Http.post("https://paste.rs/", 4096, small,
        { ["X-Requested-With"] = false, ["Content-Type"] = "text/plain; charset=utf-8" })
    local url2 = res2 and res2:match("(https://paste%.rs/%S+)")
    if url2 then
        return { url = url2, raw = url2, code = url2:match("([^/]+)$"), expires = "sin fecha", short = #text > 24000 }
    end
    return nil, "No se pudo enviar: " .. tostring(err or "bpa.st") .. " / " .. tostring(err2 or "paste.rs")
end

function Timing.clear()
    buffer = {}
    os.remove(Timing.PATH)
    os.remove(Timing.PATH .. ".old")
    os.remove(Timing.STATS)
    header_done = false
    stats = started and {} or nil
    pages = { n = 0, ms = 0, max = 0 }
    peak = { rss = 0, at = "" }
    stats_dirty = false
end

return Timing
