-- Port de novelasmtl.ts (LNReader, v1.0.1). Contrato: lnr/data/source.lua.
-- Blog de Blogger (www.sinacortadores.com). El catálogo son unas páginas fijas (/p/...) con
-- enlaces a la página de cada novela; esa página enlaza sus capítulos (entradas /2024/10/x.html),
-- del más viejo al más nuevo. Todo se lee del feed JSON: Blogger limita las páginas HTML.
-- Algunas entradas traen varios capítulos juntos ("118 - 119 - 120"): son un solo capítulo aquí.
local Blogger = require("lnr/data/blogger")
local Text = require("lnr/data/text")

local SITE = "https://www.sinacortadores.com"
local NAME = "Novelas MTL: "
-- La primera es la lista completa; las otras traen unas pocas series que faltan en ella.
local INDEX_PAGES = {
    "/p/tabla-de-contenido.html",
    "/p/webtoon-manhwa.html",
    "/p/novelas-chinas-mtl.html",
    "/p/novelas-fanfic-mtl.html",
}

local NovelasMTL = {
    id = "novelasmtl",
    name = "Novelas MTL",
    lang = "es",
    delay = 1, -- Blogger limita las peticiones seguidas
}

local function plain(html)
    return (Text.decode((html or ""):gsub("<[^<>]*>", " ")):gsub("\194\160", " "):gsub("%s+", " ")
        :match("^ ?(.-) ?$"))
end

-- Minúsculas y sin tildes, para comparar.
local FOLD = { ["á"] = "a", ["é"] = "e", ["í"] = "i", ["ó"] = "o", ["ú"] = "u", ["ü"] = "u", ["ñ"] = "n",
    ["Á"] = "a", ["É"] = "e", ["Í"] = "i", ["Ó"] = "o", ["Ú"] = "u", ["Ü"] = "u", ["Ñ"] = "n" }
local function fold(s)
    return (s:lower():gsub("\195[\128-\191]", FOLD))
end

-- Ruta de un enlace de este blog ("/p/x.html"), o nil si es de otro sitio.
local function sitePath(href)
    href = Text.decode(href or "")
    local host, path = href:match("^https?://([^/]+)(/[^?#]*)")
    if not host then
        if href:match("^/[^/]") then return (href:match("^[^?#]*")) end
        return nil
    end
    host = host:lower()
    if host == "sinacortadores.com" or host == "www.sinacortadores.com" then return path end
    return nil
end

local function hostOf(href)
    return (Text.decode(href or ""):match("^https?://([^/:]+)") or ""):lower()
end

local function links(html)
    return (html or ""):gmatch('<a%s[^>]-href%s*=%s*"([^"]*)"[^>]*>(.-)</a>')
end

local function firstImage(html)
    for src in (html or ""):gmatch("<img%s[^>]-src%s*=%s*[\"']([^\"']+)[\"']") do
        local cover = Blogger.cover(Text.decode(src))
        if cover ~= "" then return cover end
    end
    return ""
end

-- Listas -----------------------------------------------------------------------

local function catalogue()
    local novels, by_path, loaded, failure = {}, {}, 0, nil
    for _, page in ipairs(INDEX_PAGES) do
        local post, err = Blogger.post(SITE, page)
        if post then
            loaded = loaded + 1
            for href, inner in links(post.content) do
                local path = sitePath(href)
                if path and path:match("^/p/[^/]+%.html$") then
                    local name, cover = plain(inner), firstImage(inner)
                    local known = by_path[path]
                    if known then
                        if known.cover == "" then known.cover = cover end
                        if known.name == "" then known.name = name end
                    else
                        known = { name = name, path = path, cover = cover }
                        by_path[path] = known
                        novels[#novels + 1] = known
                    end
                end
            end
        else
            failure = failure or err
        end
    end
    -- Si no carga ninguna, el sitio no responde: no es un catálogo vacío.
    if loaded == 0 then return nil, NAME .. tostring(failure) end
    local out = {}
    for _, novel in ipairs(novels) do
        if novel.name ~= "" then out[#out + 1] = novel end
    end
    if #out == 0 then return nil, NAME .. "no se encontraron novelas" end
    return out
end

function NovelasMTL.popularNovels(page)
    if page > 1 then return {} end -- el catálogo no tiene páginas
    return catalogue()
end

-- El buscador del blog solo encuentra capítulos: se filtra el catálogo por título.
function NovelasMTL.searchNovels(term, page)
    local tokens = {}
    for token in fold(term):gmatch("%S+") do tokens[#tokens + 1] = token end
    if #tokens == 0 or page > 1 then return {} end
    local all, err = catalogue()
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

-- "Título (Novela) Capítulo 1" -> "Capítulo 1"; "1 - 2 - 3" -> "Capítulos 1 - 2 - 3"; "5" -> "Capítulo 5".
local function chapterName(label)
    label = label:gsub("\226\128[\147\148]", "-")
    local at = label:find("%([Nn][Oo][Vv][Ee][Ll][Aa][^)]*%)")
    if at then label = label:sub(at):gsub("^%b()%s*", "") end
    label = label:gsub("[%s%-&,]+$", "")
    if label == "" then return "" end
    if label:match("^[%d%s%-%.,&]+$") then
        return (label:match("%d%s*[%-,&]%s*%d") and "Capítulos " or "Capítulo ") .. label
    end
    if label:match("^%d") then return "Capítulo " .. label end
    return label
end

local function chaptersOf(html)
    local out, seen = {}, {}
    for href, inner in links(html) do
        local path = sitePath(href)
        if path and path:match("^/%d%d%d%d/%d%d/[^/]+%.html$") and not seen[path] then
            local name = chapterName(plain(inner))
            if name ~= "" then
                seen[path] = true
                out[#out + 1] = { name = name, path = path, label = plain(inner) }
            end
        end
    end
    return out
end

-- Otro sitio al que se mudaron los capítulos (p. ej. anslid.com), si lo hay.
local function movedTo(html)
    for href in links(html) do
        local host = hostOf(href)
        if host ~= "" and not host:match("sinacortadores%.com$") and not host:match("google")
            and not host:match("blogger") and not host:match("blogspot") then
            return host
        end
    end
end

local function isSynopsisStart(line)
    local l = fold(line)
    return #line <= 45 and (l:match("^leer%s+sinopsis") or l:match("^sinopsis") or l:match("^synopsis")) ~= nil
        and not line:match("%.%s")
end

local function isListStart(line)
    local l = fold(line):gsub("%s*:$", "")
    return l == "todos los volumenes" or l == "volumenes completos" or l == "all volumes"
end

-- Sinopsis: entre su título y la lista de capítulos; sin título, los párrafos largos antes de la lista.
local function summaryOf(html, first_label)
    local lines = Blogger.paragraphs(html)
    local list_at
    for i, line in ipairs(lines) do
        if isListStart(line) then list_at = i break end
    end
    if not list_at and first_label and first_label ~= "" then
        local escaped = Text.escape(first_label)
        for i, line in ipairs(lines) do
            if line:sub(1, #escaped) == escaped then list_at = i break end
        end
    end
    local synopsis_at
    for i, line in ipairs(lines) do
        if isSynopsisStart(line) then synopsis_at = i break end
    end
    local out = {}
    local last = (list_at or #lines + 1) - 1
    if synopsis_at and (not list_at or synopsis_at < list_at) then
        for i = synopsis_at + 1, last do
            if not lines[i]:match("^[%s%-_=*%.]+$") then out[#out + 1] = lines[i] end
        end
    else
        for i = 1, last do
            if #lines[i] >= 80 then out[#out + 1] = lines[i] end
        end
    end
    return table.concat(out, "\n")
end

local function cleanTitle(title)
    title = title:match("^%[%s*(.-)%s*%]$") or title
    if fold(title):match("%s+espanol$") then title = title:match("^(.-)%s+%S+$") end
    return title ~= "" and title or "Sin título"
end

function NovelasMTL.parseNovel(path)
    local post, err = Blogger.post(SITE, path)
    if not post then return nil, NAME .. tostring(err) end
    local html = post.content:gsub("<[sS][cC][rR][iI][pP][tT].-</[sS][cC][rR][iI][pP][tT]%s*>", "")

    local found = chaptersOf(html)
    if #found == 0 then
        local host = movedTo(html)
        if host then
            return nil, NAME .. "los capítulos de esta novela ahora están en " .. host .. ".", true
        end
        return nil, NAME .. "esta novela no tiene capítulos disponibles.", true
    end
    local chapters = {}
    for i, ch in ipairs(found) do chapters[i] = { name = ch.name, path = ch.path } end

    return {
        id = path,
        path = path,
        name = cleanTitle(post.title),
        cover = firstImage(html),
        summary = summaryOf(html, found[1].label),
        chapters = chapters,
    }
end

-- Capítulo ---------------------------------------------------------------------

-- "Anterior - Índice - Siguiente" y variantes.
local function isNavigation(line)
    local l = fold(line):gsub("&amp;", "")
    for _, word in ipairs({ "anterior", "indice", "siguiente", "previous", "next", "index" }) do
        l = l:gsub(word, "")
    end
    return l ~= fold(line) and l:match("^[%s%-]*$") ~= nil
end

function NovelasMTL.parseChapter(path)
    local post, err = Blogger.post(SITE, path)
    if not post then return nil, NAME .. tostring(err) end
    local out = {}
    for _, line in ipairs(Blogger.chapterLines(post.content)) do
        local text = Text.plain(line)
        local l = fold(text)
        if not isNavigation((text:gsub("\226\128[\147\148]", "-"):gsub("&", "&amp;")))
            and not l:match("^si realmente te gust.- la novela") then
            out[#out + 1] = line
        end
    end
    if #Text.plain(table.concat(out, " ")) < 100 then
        return nil, NAME .. "el capítulo no tiene texto legible"
    end
    return table.concat(out, "\n")
end

return NovelasMTL
