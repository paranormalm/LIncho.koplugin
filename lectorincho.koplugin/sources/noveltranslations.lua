-- Port de noveltranslations18.ts (LNReader, v1.0.1). Contrato: lnr/data/source.lua.
-- Blog de Blogger. El catálogo es la etiqueta "Series" (una entrada por novela, con sinopsis
-- y a veces el índice de capítulos). Todo se lee del feed JSON: Blogger limita las páginas HTML.
-- Novelas sin índice: un script de la página lo llena con el feed de la etiqueta de la novela.
local Blogger = require("lnr/data/blogger")
local Text = require("lnr/data/text")

local SITE = "https://noveltranslations18.blogspot.com"
local NAME = "Novel Translations: "

local NovelTranslations = {
    id = "noveltranslations",
    name = "Novel Translations",
    lang = "es",
    delay = 1, -- Blogger limita las peticiones seguidas
}

local function plain(html)
    return (Text.decode((html or ""):gsub("<[^<>]*>", " ")):gsub("\194\160", " "):gsub("%s+", " ")
        :match("^ ?(.-) ?$"))
end

-- Minúsculas y sin tildes, para buscar.
local FOLD = { ["á"] = "a", ["é"] = "e", ["í"] = "i", ["ó"] = "o", ["ú"] = "u", ["ü"] = "u", ["ñ"] = "n",
    ["Á"] = "a", ["É"] = "e", ["Í"] = "i", ["Ó"] = "o", ["Ú"] = "u", ["Ü"] = "u", ["Ñ"] = "n" }
local function fold(s)
    return (s:lower():gsub("\195[\128-\191]", FOLD))
end

-- "Capitulo 1 a 25": solo enlazan un archivo de Google Drive.
local function isBatch(name)
    return name:match("%d+%s+[aA]%s+%d+") ~= nil
end

local function firstImage(html)
    for src in (html or ""):gmatch("<img%s[^>]-src%s*=%s*[\"']([^\"']+)[\"']") do
        local cover = Blogger.cover(Text.decode(src))
        if cover ~= "" then return cover end
    end
    return ""
end

-- Listas -----------------------------------------------------------------------

local function series()
    local items, err = Blogger.feed(SITE, "Series", "&max-results=" .. Blogger.PAGE)
    if not items then return nil, NAME .. tostring(err) end
    local out = {}
    for _, item in ipairs(items) do
        if item.title ~= "" then
            local cover = item.cover ~= "" and item.cover or firstImage(item.content)
            out[#out + 1] = { name = item.title, path = item.path, cover = cover }
        end
    end
    if #out == 0 then return nil, NAME .. "no se encontraron novelas" end
    return out
end

function NovelTranslations.popularNovels(page)
    if page > 1 then return {} end -- el catálogo cabe en una página
    return series()
end

-- El buscador del blog también encuentra capítulos: se filtra el catálogo por título.
function NovelTranslations.searchNovels(term, page)
    local tokens = {}
    for token in fold(term):gmatch("%S+") do tokens[#tokens + 1] = token end
    if #tokens == 0 or page > 1 then return {} end
    local all, err = series()
    if not all then return nil, err end
    local out = {}
    for _, novel in ipairs(all) do
        local name, ok = fold(novel.name), true
        for _, token in ipairs(tokens) do
            if not name:find(token, 1, true) then ok = false end
        end
        if ok then out[#out + 1] = novel end
    end
    return out
end

-- Novela -----------------------------------------------------------------------

-- Etiquetas que no son géneros, y las que dicen el estado.
local SKIP = { series = true, project = true, update = true, chapter = true, ["emisión"] = true }
local STATUS = { { "cancelled", "Cancelada" }, { "dropped", "Cancelada" }, { "completed", "Finalizada" },
    { "hiatus", "En pausa" }, { "ongoing", "En curso" }, { "emisión", "En curso" } }

local function statusOf(labels)
    local have = {}
    for _, l in ipairs(labels) do have[l:lower()] = true end
    for _, s in ipairs(STATUS) do
        if have[s[1]] then return s[2] end
    end
    return ""
end

local function genresOf(labels, title)
    local out = {}
    for _, l in ipairs(labels) do
        local low = l:lower()
        local status = false
        for _, s in ipairs(STATUS) do if s[1] == low then status = true end end
        if not (SKIP[low] or status or l == title or low:match("^score")) then out[#out + 1] = l end
    end
    return table.concat(out, ", ")
end

-- <div class="y6x11p">Author <span class="dt">X</span></div>, o <h3>Autor:</h3> <p>X</p>
local function authorOf(html)
    for label, value in html:gmatch('class="y6x11p">([^<]*)<span class="dt">(.-)</span>') do
        local l = fold(label)
        if l:match("^%s*autho?r") then
            value = plain(value)
            return value ~= "None" and value or ""
        end
    end
    return plain(html:match("<h3>%s*Autor:?%s*</h3>%s*<p%d?[^>]*>(.-)</p%d?>"))
end

local function summaryOf(html)
    local text = html:match('<p id="synopsis">(.-)</p>')
        or html:match("<h3>%s*Sinopsis:?%s*</h3>(.-)<div") or html:match("<h3>%s*Sinopsis:?%s*</h3>(.-)<h3")
        or ""
    local lines = Blogger.paragraphs(text)
    if lines[1] then lines[1] = lines[1]:gsub("^Sinopsis:%s*", "") end
    return table.concat(lines, "\n")
end

-- Capítulos del índice de la entrada (el más nuevo primero en el sitio).
local function indexChapters(html)
    local out, seen, links = {}, {}, 0
    for block in html:gmatch('<div class="index%-list">(.-)</div>') do
        for href, name in block:gmatch('<a%s[^>]-href="([^"]*)"[^>]*>(.-)</a>') do
            links = links + 1
            href = Text.decode(href)
            local path = href:match("^https?://noveltranslations18%.blogspot%.com/") and Blogger.path(href)
            name = plain(name)
            if path and name ~= "" and not isBatch(name) and not seen[path] then
                seen[path] = true
                out[#out + 1] = { name = name, path = path }
            end
        end
    end
    return out, links
end

-- Nombre de la etiqueta que usa el script de la página: clwd.run('X') o label = 'X'.
local function scriptLabel(html)
    local label = html:match("clwd%.run%(%s*'(.-)'%s*%)") or html:match("label%s*=%s*'(.-)'%s*[,;]")
    return label and Text.decode((label:gsub("\\'", "'")))
end

local function labelChapters(label, path)
    local items, err = Blogger.label(SITE, label)
    if not items then return nil, NAME .. tostring(err) end
    local out, seen = {}, {}
    for i = #items, 1, -1 do -- el feed va del más nuevo al más viejo
        local item = items[i]
        if item.path ~= path and item.title ~= "" and not isBatch(item.title) and not seen[item.path] then
            seen[item.path] = true
            out[#out + 1] = { name = item.title, path = item.path }
        end
    end
    return out
end

function NovelTranslations.parseNovel(path)
    local post, err = Blogger.post(SITE, path)
    if not post then return nil, NAME .. tostring(err) end
    local html = post.content

    local chapters, links = indexChapters(html)
    local reversed = {}
    for i = #chapters, 1, -1 do reversed[#reversed + 1] = chapters[i] end
    chapters = reversed
    if #chapters == 0 then
        local label = scriptLabel(html)
        if label then
            chapters, err = labelChapters(label, path)
            if not chapters then return nil, err end
        end
    end
    if #chapters == 0 then
        if links > 0 then
            return nil, NAME .. "esta novela solo tiene descargas (Google Drive), no capítulos para leer.", true
        end
        return nil, NAME .. "no se encontraron capítulos"
    end

    return {
        id = path,
        path = path,
        name = post.title,
        cover = post.cover ~= "" and post.cover or firstImage(html),
        author = authorOf(html),
        genres = genresOf(post.labels, post.title),
        status = statusOf(post.labels),
        summary = summaryOf(html),
        chapters = chapters,
    }
end

-- Capítulo ---------------------------------------------------------------------

function NovelTranslations.parseChapter(path)
    local post, err = Blogger.post(SITE, path)
    if not post then return nil, NAME .. tostring(err) end
    local lines = Blogger.chapterLines(post.content)
    if #Text.plain(table.concat(lines, " ")) < 100 then
        return nil, NAME .. "el capítulo no tiene texto legible"
    end
    return table.concat(lines, "\n")
end

return NovelTranslations
