-- Port de skynovels.ts (LNReader, v1.1.0). Mismas URLs y mismo formato de rutas.
-- Cumple el contrato descrito en lnr/source.lua.
local Http = require("lnr/data/http")
local Text = require("lnr/data/text")

local API = "https://api.skynovels.net/api/"
local str, list = Text.str, Text.list

-- Para textos que se muestran tal cual (títulos, nombres): la API a veces trae &aacute; etc.
local function plain(v)
    return Text.decode(str(v))
end

local SkyNovels = {
    id = "skynovels",
    name = "SkyNovels",
    lang = "es",
    delay = 0.3,
    markdown = true, -- el texto de los capítulos viene en Markdown (**negrita**, _cursiva_)
}

local function coverURL(image)
    if image == "" then return "" end
    return API .. "get-image/" .. image:gsub(" ", "%%20") .. "/novels/false"
end

local function novelList(url)
    local body, err = Http.getJSON(url)
    if not body then return nil, err end
    if type(body.novels) ~= "table" then return nil, "La respuesta no trae 'novels'" end
    local out = {}
    for _, n in ipairs(body.novels) do
        if str(n.id) ~= "" then
            out[#out + 1] = {
                name = plain(n.nvl_title),
                path = "novelas/" .. str(n.id) .. "/" .. str(n.nvl_name) .. "/",
                cover = coverURL(str(n.image)),
            }
        end
    end
    return out
end

function SkyNovels.popularNovels(page)
    return novelList(API .. "novels?page=" .. page .. "&order=rating")
end

function SkyNovels.searchNovels(term, page)
    return novelList(API .. "novels?page=" .. page .. "&q=" .. Http.encode(term:lower()))
end

function SkyNovels.parseNovel(path)
    local id = path:match("^[^/]+/([^/]+)")
    if not id then return nil, "Ruta de novela no válida" end
    local body, err = Http.getJSON(API .. "novel/" .. id .. "/reading?&q")
    if not body then return nil, err end
    local item = list(body.novel)[1]
    if type(item) ~= "table" then return nil, "Novela no encontrada" end

    local genres = {}
    for _, g in ipairs(list(item.genres)) do genres[#genres + 1] = plain(g.genre_name) end

    local chapters = {}
    for v, volume in ipairs(list(item.volumes)) do
        for _, ch in ipairs(list(volume.chapters)) do
            if str(ch.id) ~= "" then
                chapters[#chapters + 1] = {
                    name = plain(ch.chp_index_title),
                    path = path .. str(ch.id) .. "/" .. str(ch.chp_name),
                    volume = tostring(v), -- solo agrupa: el nombre del volumen no se usa
                }
            end
        end
    end

    return {
        id = id,
        cover = coverURL(str(item.image)),
        path = path,
        name = plain(item.nvl_title),
        author = plain(item.nvl_writer),
        status = plain(item.nvl_status),
        summary = str(item.nvl_content),
        genres = table.concat(genres, ", "),
        chapters = chapters,
    }
end

-- El path lleva títulos que pueden cambiar; el número del capítulo no.
function SkyNovels.chapterId(path)
    return path:match("^[^/]+/[^/]+/[^/]+/([^/]+)")
end

function SkyNovels.parseChapter(path)
    local id = SkyNovels.chapterId(path)
    if not id then return nil, "Ruta de capítulo no válida" end
    local body, err = Http.getJSON(API .. "novel-chapter/" .. id)
    if not body then return nil, err end
    local item = list(body.chapter)[1]
    local content = type(item) == "table" and str(item.chp_content) or ""
    if content == "" then return nil, "El capítulo vino vacío" end
    return content
end

return SkyNovels
