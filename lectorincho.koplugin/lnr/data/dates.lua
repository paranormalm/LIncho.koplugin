-- Chapter upload dates: sources give text or numbers, we keep seconds (UTC) in metadata.json.
-- parse(): ISO "2024-09-07T17:04:15Z", "2021-04-25 00:00:00", unix seconds or ms,
-- "noviembre 27, 2026", "27 nov 2026", "27/11/2026", "hace 2 días", "3 days ago". Anything else -> nil.
-- show(): short text for the chapter list.
local _ = require("gettext")

local Dates = {}

local MONTHS = {
    ene = 1, jan = 1, feb = 2, mar = 3, abr = 4, apr = 4, may = 5, jun = 6, jul = 7,
    ago = 8, aug = 8, sep = 9, set = 9, oct = 10, nov = 11, dic = 12, dec = 12,
}
local SHORT = { "ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic" }

-- days since 1970-01-01 for a calendar date (no time zone involved)
local function days(y, m, d)
    if m <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local mp = (m + 9) % 12
    local doy = math.floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end

local function valid(y, m, d)
    return y and m and d and y >= 1990 and y <= 2100 and m >= 1 and m <= 12 and d >= 1 and d <= 31
end

-- a date without a time is kept at midday UTC, so it shows the same day in any time zone
local function utc(y, m, d, hh, mm, ss)
    return days(y, m, d) * 86400 + (hh or 12) * 3600 + (mm or 0) * 60 + (ss or 0)
end

local UNITS = {
    seg = 1, sec = 1, min = 60, hor = 3600, hou = 3600, h = 3600, dia = 86400, day = 86400,
    d = 86400, sem = 604800, wee = 604800, mes = 2592000, mon = 2592000, ano = 31536000, yea = 31536000,
}

local function relative(s, now)
    s = s:gsub("í", "i"):gsub("ñ", "n")
    local n, unit = s:match("(%d+)%s*(%a+)")
    if not n then
        unit = s:match("^hace%s+una?%s+(%a+)") or s:match("^an?%s+(%a+)%s+ago")
        n = unit and 1
    end
    if not unit then return nil end
    local step = UNITS[unit] or UNITS[unit:sub(1, 3)]
    if not step then return nil end
    return (now or os.time()) - tonumber(n) * step
end

function Dates.parse(value, now)
    if type(value) == "number" then
        if value > 1e11 then value = value / 1000 end -- milliseconds
        return value > 631152000 and math.floor(value) or nil -- after 1990
    end
    if type(value) ~= "string" then return nil end
    local s = value:lower():gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then return nil end
    -- ISO / database style, with optional time and zone
    local y, m, d, rest = s:match("^(%d%d%d%d)-(%d%d)-(%d%d)(.*)$")
    if y then
        y, m, d = tonumber(y), tonumber(m), tonumber(d)
        if not valid(y, m, d) then return nil end
        local hh, mi, ss = rest:match("^[t ](%d%d):(%d%d):?(%d*)")
        local sign, zh, zm = rest:match("([+-])(%d%d):?(%d%d)$")
        if hh and not sign and not rest:find("z") and tonumber(hh) + tonumber(mi) + (tonumber(ss) or 0) == 0 then
            hh = nil -- "2021-04-25 00:00:00": only a day
        end
        local t = utc(y, m, d, tonumber(hh), tonumber(mi), tonumber(ss))
        if sign and hh then
            local offset = tonumber(zh) * 3600 + tonumber(zm) * 60
            t = sign == "+" and t - offset or t + offset
        end
        return t
    end
    if s:match("^%d+$") then return Dates.parse(tonumber(s), now) end
    -- 27/11/2026
    d, m, y = s:match("^(%d%d?)[/.-](%d%d?)[/.-](%d%d%d%d)")
    if d then
        d, m, y = tonumber(d), tonumber(m), tonumber(y)
        return valid(y, m, d) and utc(y, m, d) or nil
    end
    -- "noviembre 27, 2026" / "november 27, 2026" / "27 de noviembre de 2026" / "27 nov 2026"
    local name
    name, d, y = s:match("^(%a+)%.?%s+(%d%d?),?%s+(%d%d%d%d)")
    if not name then d, name, y = s:gsub("%s+de%s+", " "):match("^(%d%d?)%s+(%a+)%.?,?%s+(%d%d%d%d)") end
    if name then
        m, d, y = MONTHS[name:sub(1, 3)], tonumber(d), tonumber(y)
        return valid(y, m, d) and utc(y, m, d) or nil
    end
    if s:find("hace") or s:find("ago") then return relative(s, now) end
    return nil
end

-- "hoy", "ayer", "hace 5 días", "24 nov" (this year), "3 oct 2025"
function Dates.show(time, now)
    time = tonumber(time)
    if not time then return nil end
    now = now or os.time()
    local today, day = os.date("*t", now), os.date("*t", time)
    local diff = days(today.year, today.month, today.day) - days(day.year, day.month, day.day)
    if diff <= 0 then return _("hoy") end
    if diff == 1 then return _("ayer") end
    if diff < 14 then return string.format(_("hace %d días"), diff) end
    local text = day.day .. " " .. SHORT[day.month]
    if day.year ~= today.year then text = text .. " " .. day.year end
    return text
end

return Dates
