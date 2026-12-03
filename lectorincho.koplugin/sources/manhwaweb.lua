-- ManhwaWeb (manhwaweb.com, manhwa/manga in Spanish). Contract: lnr/data/source.lua (kind = "manga").
-- JSON API at api.manhwaweb.com; pages are WebP on img*mw.xyz. "Populares" uses the site's
-- hidden "popularidad" sort (from the site's own script). Adult titles are listed (user's choice, 0.76.0).
-- Each upload ("version") of a chapter is one row; key "<real_id>-<number>_<version>".
-- Old titles' links still carry an older id that the API rejects: it is swapped for real_id.
local Http = require("lnr/data/http")
local Text = require("lnr/data/text")

local str = Text.str

local SITE = "https://manhwaweb.com"
local API = "https://api.manhwaweb.com"
local MAX_JSON = 8 * 1024 * 1024
local STATUS = { publicandose = "En curso", finalizado = "Completado", pausado = "En pausa" }

local ManhwaWeb = {
    id = "manhwaweb",
    name = "ManhwaWeb",
    lang = "es",
    kind = "manga",
    delay = 0.5,
    image_headers = { Referer = SITE .. "/" },
}

local function list(v) return type(v) == "table" and v or {} end
local function text(v) return type(v) == "string" and (v:gsub("%s+", " "):match("^ ?(.-) ?$")) or "" end
local function upper(s) return s:sub(1, 1):upper() .. s:sub(2) end

-- An unknown title or chapter answers 404 or plain text; gone = true then.
local function api(path)
    local body, err = Http.getBinary(API .. path, MAX_JSON,
        { Accept = "application/json", Referer = SITE .. "/" }, 60)
    if not body then return nil, err, str(err):match("404") ~= nil end
    local ok, data = pcall(require("json").decode, body)
    if not ok or type(data) ~= "table" then return nil, "Respuesta no válida (no es JSON)", body:sub(1, 1) ~= "{" end
    return data
end

local function titleOf(r) return text(r.name_esp) ~= "" and text(r.name_esp) or text(r.the_real_name) end

local function listing(term, page)
    local data, err = api("/manhwa/library?buscar=" .. Http.encode(term)
        .. "&order_item=popularidad&order_dir=desc&page=" .. (page - 1))
    if not data then return nil, err end
    local out = {}
    for _, r in ipairs(list(data.data)) do
        local id, name = type(r) == "table" and text(r.real_id) or "", type(r) == "table" and titleOf(r) or ""
        if id ~= "" and name ~= "" then
            out[#out + 1] = { name = name, path = "/manhwa/" .. id, cover = text(r._imagen) }
        end
    end
    return out
end

function ManhwaWeb.popularNovels(page) return listing("", page) end

function ManhwaWeb.searchNovels(term, page)
    term = str(term):match("^%s*(.-)%s*$")
    if term == "" then return {} end
    return listing(term, page)
end

local function names(people, out, seen)
    for _, p in ipairs(list(people)) do
        local name = type(p) == "table" and text(p.name) or ""
        if name ~= "" and not seen[name] then seen[name] = true; out[#out + 1] = name end
    end
    return out
end

local function numText(n) return (string.format("%.2f", n):gsub("0+$", ""):gsub("%.$", "")) end

function ManhwaWeb.parseNovel(path)
    local id = str(path):match("^/manhwa/([^/?#]+)$")
    if not id then return nil, "Dirección de manga no válida" end
    local d, err, gone = api("/manhwa/see/" .. Http.encode(id))
    if not d then
        if gone then return nil, "Este título ya no está en ManhwaWeb (búscalo de nuevo por su nombre).", true end
        return nil, err
    end
    local real = text(d.real_id)
    local name = titleOf(d)
    if real == "" or name == "" then return nil, "No se encontró el título del manga" end
    local old = text(d._id) ~= "" and text(d._id) or real
    local genres = {}
    if text(d._tipo) ~= "" then genres[1] = upper(text(d._tipo)) end
    for _, g in ipairs(list(d._categoris)) do
        for _, v in pairs(list(g)) do if text(v) ~= "" then genres[#genres + 1] = text(v) end end
    end
    local all = {}
    for _, c in ipairs(list(d.chapters)) do
        local n = type(c) == "table" and tonumber(c.chapter)
        for _, v in ipairs(n and list(c.versions) or {}) do
            local link = type(v) == "table" and text(v.link) or ""
            -- no date = not out yet
            if link ~= "" and tonumber(v.create) then
                local key = link:gsub("[?#].*$", ""):match("([^/]+)$") or ""
                if key:sub(1, #old + 1) == old .. "-" then key = real .. key:sub(#old + 1) end
                if key:sub(1, #real + 1) == real .. "-" then
                    all[#all + 1] = { n = n, key = key, group = table.concat(names(v.joint, {}, {}), ", "),
                        date = tonumber(v.create) }
                end
            end
        end
    end
    table.sort(all, function(a, b)
        if a.n ~= b.n then return a.n < b.n end
        return a.key < b.key
    end)
    local chapters = {}
    for i, ch in ipairs(all) do
        chapters[i] = { name = "Capítulo " .. numText(ch.n), path = "/leer/" .. ch.key, number = ch.n,
            group = ch.group ~= "" and ch.group or nil, date = ch.date }
    end
    if #chapters == 0 then return nil, "Este título aún no tiene capítulos en ManhwaWeb.", true end
    local people, seen = {}, {}
    names(d.autor, people, seen)
    names(d.artista, people, seen)
    return {
        id = real,
        path = "/manhwa/" .. real,
        name = name,
        author = table.concat(people, ", "),
        status = STATUS[text(d._status)] or (text(d._status) ~= "" and upper(text(d._status)) or nil),
        summary = type(d._sinopsis) == "string" and d._sinopsis:gsub("\r", ""):match("^%s*(.-)%s*$") or "",
        cover = text(d._imagen),
        genres = genres,
        chapters = chapters,
    }
end

function ManhwaWeb.parseChapter(path)
    local key = str(path):match("^/leer/([^/?#]+)$")
    if not key then return nil, "Dirección de capítulo no válida" end
    local data, err, gone = api("/chapters/see/" .. Http.encode(key))
    if not data then
        if gone then return nil, "Este capítulo ya no está en ManhwaWeb.", true end
        return nil, err
    end
    local pages = {}
    for _, url in ipairs(list(list(data.chapter).img)) do
        if text(url):match("^https?://") then pages[#pages + 1] = text(url) end
    end
    if #pages == 0 then return nil, "Este capítulo no tiene páginas en ManhwaWeb.", true end
    return pages
end

function ManhwaWeb.chapterId(path)
    return str(path):match("^/leer/([^/?#]+)$")
end

return ManhwaWeb
