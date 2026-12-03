-- Port de novelastopcur.ts (LNReader, v1.0.1). Contrato: lnr/source.lua.
-- El sitio es un blog de Blogger: un catálogo en una sola página, cada novela es una página
-- estática (/p/...) con sinopsis y enlaces, y cada capítulo una entrada (/AAAA/MM/...).
local Http = require("lnr/data/http")
local Text = require("lnr/data/text")

local str = Text.str

local SITE = "https://animeshoy12.blogspot.com"
local CATALOGUE = "/p/lista-de-novelas.html"
local MAX_HTML = 4 * 1024 * 1024
local SUMMARY_LIMIT = 3000

local Topcur = {
    id = "novelastopcur",
    name = "Novelas Topcur",
    lang = "es",
    delay = 1, -- Blogger limita las peticiones seguidas
}

-- Texto ----------------------------------------------------------------------

-- Minúsculas y sin tildes. Cada letra acentuada pasa a UNA letra, así que el número de
-- caracteres no cambia (permite recortar el original).
local FOLD = {
    ["á"] = "a", ["é"] = "e", ["í"] = "i", ["ó"] = "o", ["ú"] = "u", ["ü"] = "u", ["ñ"] = "n",
    ["Á"] = "a", ["É"] = "e", ["Í"] = "i", ["Ó"] = "o", ["Ú"] = "u", ["Ü"] = "u", ["Ñ"] = "n",
}
local UPPER_TO_LOWER = { ["Á"] = "á", ["É"] = "é", ["Í"] = "í", ["Ó"] = "ó", ["Ú"] = "ú", ["Ü"] = "ü", ["Ñ"] = "ñ" }
local LOWER_TO_UPPER = {}
for upper, lower in pairs(UPPER_TO_LOWER) do LOWER_TO_UPPER[lower] = upper end

local CHAR = "[%z\1-\127\194-\244][\128-\191]*" -- un carácter UTF-8

local function fold(s)
    return (s:lower():gsub("\195[\128-\191]", FOLD))
end

local function length(s)
    local _, n = s:gsub(CHAR, "")
    return n
end

-- Posición en bytes del final del carácter número n.
local function byteEnd(s, n)
    local count = 0
    for last in s:gmatch(CHAR .. "()") do
        if count == n then break end
        count = count + 1
        if count == n then return last - 1 end
    end
    return n == 0 and 0 or #s
end

local function clean(s)
    return (s:gsub("\194\160", " "):gsub("%s+", " "):match("^ ?(.-) ?$"))
end

local decode = Text.decode

-- HTML -----------------------------------------------------------------------

local function anyCase(word)
    return (word:gsub("%a", function(c) return "[" .. c:lower() .. c:upper() .. "]" end))
end

local function removeElements(html, names)
    html = html:gsub("<!%-%-.-%-%->", "")
    for _, name in ipairs(names) do
        html = html:gsub("<" .. anyCase(name) .. "%f[^%a].-</" .. anyCase(name) .. "%s*>", "")
    end
    return html
end

local BLOCK = { br = true, div = true, p = true, li = true, ul = true, ol = true, tr = true,
    table = true, blockquote = true, hr = true, h1 = true, h2 = true, h3 = true, h4 = true,
    h5 = true, h6 = true }

-- Líneas de texto plano de un fragmento: una por bloque o salto de línea.
local function lines(html)
    local s = removeElements(html, { "script", "style", "noscript", "iframe", "ins", "form" })
    s = s:gsub("[\r\n\t]+", " ")
    s = s:gsub("<[/!]?(%a%w*)[^<>]*>", function(tag) return BLOCK[tag:lower()] and "\n" or "" end)
    s = decode(s)
    local out = {}
    for raw in s:gmatch("[^\n]+") do
        local line = clean(raw)
        if line ~= "" then out[#out + 1] = line end
    end
    return out
end

local function attribute(attrs, name)
    local prefix = "%s" .. anyCase(name) .. "%s*=%s*"
    local value = attrs:match(prefix .. '"([^"]*)"') or attrs:match(prefix .. "'([^']*)'")
    return value and decode(value)
end

-- Todos los enlaces: { href, inner, start }
local function links(html)
    local out = {}
    for start, attrs, inner in html:gmatch("()<[aA](%s[^>]*)>(.-)</[aA]%s*>") do
        out[#out + 1] = { href = attribute(attrs, "href"), inner = inner, start = start }
    end
    return out
end

local function linkText(inner)
    return clean(table.concat(lines(inner), " "))
end

local function firstImage(html)
    for attrs in html:gmatch("<[iI][mM][gG](%s[^>]*)>") do
        local src = attribute(attrs, "src")
        if src and src ~= "" then return src end
    end
end

-- Ruta relativa al sitio, o nil si el enlace apunta a otra parte.
local function sitePath(href)
    if not href or href == "" or href:sub(1, 1) == "#" then return nil end
    if href:sub(1, 2) == "//" then href = "https:" .. href end
    local scheme, host, path = href:match("^(%a[%w+.%-]*)://([^/?#]*)([^?#]*)")
    if scheme then
        if not scheme:lower():match("^https?$") then return nil end
        if not host:lower():match("^animeshoy12%.blogspot%.") then return nil end
        return path ~= "" and path or "/"
    end
    if href:match("^%a[%w+.%-]*:") then return nil end
    path = href:match("^[^?#]*")
    return path:sub(1, 1) == "/" and path or "/" .. path
end

local function isNovelPath(path)
    return path ~= nil and path:match("^/p/[^/]+%.html$") ~= nil
end

local function isChapterPath(path)
    return path ~= nil and path:match("^/%d%d%d%d/%d%d/[^/]+%.html$") ~= nil
end

-- Contenido del <div class="post-body">, contando los div anidados.
local function postBody(html)
    html = removeElements(html, { "script", "style" })
    local from
    for attrs, after in html:gmatch("<[dD][iI][vV](%s[^>]*)>()") do
        local class = " " .. (attribute(attrs, "class") or "") .. " "
        if class:find(" post-body ", 1, true) then
            from = after
            break
        end
    end
    if not from then return nil end
    local depth = 1
    for start, slash in html:gmatch("()<(/?)[dD][iI][vV]%f[^%a]") do
        if start >= from then
            depth = depth + (slash == "/" and -1 or 1)
            if depth == 0 then return html:sub(from, start - 1) end
        end
    end
    return html:sub(from)
end

-- Red ------------------------------------------------------------------------

-- El feed debe corresponder a la ruta pedida (si trae enlace para comprobarlo).
local function entryMatches(entry, path)
    for _, link in ipairs(Text.list(entry.link)) do
        if type(link) == "table" and link.rel == "alternate" then
            return str(link.href):match("^https?://[^/]+([^?#]*)") == path
        end
    end
    return true
end

-- Devuelve { title, body }. Usa el feed JSON de Blogger y, si no sirve, la página HTML.
local function document(path)
    local kind = path:sub(1, 3) == "/p/" and "pages" or "posts"
    local data = Http.getJSON(SITE .. "/feeds/" .. kind .. "/default?alt=json&path=" .. Http.encode(path))
    local feed = data and type(data.feed) == "table" and data.feed or {}
    local entry = type(feed.entry) == "table" and feed.entry[1]
    if type(entry) == "table" and type(entry.content) == "table" and entryMatches(entry, path) then
        local content = str(entry.content["$t"])
        if content ~= "" then
            local title = type(entry.title) == "table" and str(entry.title["$t"]) or ""
            return { title = clean(title), body = content }
        end
    end

    local html, err = Http.getBinary(SITE .. path, MAX_HTML)
    if not html then return nil, "Novelas Topcur: " .. tostring(err) end
    local body = postBody(html)
    if not body then return nil, "Novelas Topcur: la página no tiene contenido" end
    local title = ""
    for attrs, inner in html:gmatch("<[hH][13](%s[^>]*)>(.-)</[hH][13]>") do
        if (attribute(attrs, "class") or ""):find("post-title", 1, true) then
            title = linkText(inner)
            break
        end
    end
    if title == "" then
        title = linkText(html:match("<title[^>]*>(.-)</title>") or ""):gsub("^[^:]-:%s*", "")
    end
    return { title = title, body = body }
end

-- Títulos y portadas ---------------------------------------------------------

-- "Nano Machine Novela Español" -> "Nano Machine"
local function cleanTitle(text)
    local t = clean(text):gsub("^%d+%s*%.%s*", "")
    local padded = " " .. t
    local folded = fold(padded)
    local at = folded:match("()%s+novela%s+espanol%s*$") or folded:match("()%s+novela%s*$")
    if at then t = clean(padded:sub(1, byteEnd(padded, length(folded:sub(1, at - 1))))) end
    local _, e = fold(t):find("^lista de capitulos mga")
    if e then t = "Martial God Asura" .. t:sub(byteEnd(t, length(fold(t):sub(1, e))) + 1) end
    return clean(t)
end

local function isUpperCase(s)
    if s:find("%l") then return false end
    for pair in s:gmatch("\195[\128-\191]") do
        if LOWER_TO_UPPER[pair] then return false end
    end
    return true
end

-- "NANO MACHINE" -> "Nano Machine"; los títulos con mayúsculas y minúsculas no se tocan.
local function titleCase(text)
    if length(text) < 5 or not isUpperCase(text) then return text end
    local lower = text:lower():gsub("\195[\128-\191]", UPPER_TO_LOWER)
    return (lower:gsub("%S+", function(word)
        local first = word:match("^" .. CHAR)
        return (LOWER_TO_UPPER[first] or first:upper()) .. word:sub(#first + 1)
    end))
end

-- Blogger sirve las portadas en cualquier tamaño: se pide una más nítida.
local function coverURL(src)
    if not src or src == "" or src:match("^data:") or src:lower():find("notavailable", 1, true) then
        return ""
    end
    if src:sub(1, 2) == "//" then src = "https:" .. src end
    if not src:match("^https?://") then src = SITE .. (src:sub(1, 1) == "/" and "" or "/") .. src end
    src = src:gsub("=[ws]%d+[%w%-]*$", "=s400")
    src = src:gsub("/s%d+[%w%-]*/", "/s400/"):gsub("/w%d+%-h%d+[%w%-]*/", "/s400/")
    return src
end

-- Catálogo -------------------------------------------------------------------

local function catalogue()
    local doc, err = document(CATALOGUE)
    if not doc then return nil, err end
    local order, entries = {}, {}
    for _, link in ipairs(links(doc.body)) do
        local path = sitePath(link.href)
        if isNovelPath(path) and path ~= CATALOGUE then
            local entry = entries[path]
            if not entry then
                entry = { parts = {}, seen = {} }
                entries[path] = entry
                order[#order + 1] = path
            end
            local text = cleanTitle(linkText(link.inner))
            if text ~= "" and not entry.seen[text] then
                entry.seen[text] = true
                entry.parts[#entry.parts + 1] = text
            end
            entry.cover = entry.cover or firstImage(link.inner)
        end
    end
    local novels = {}
    for _, path in ipairs(order) do
        local name = cleanTitle(table.concat(entries[path].parts, " "))
        if name ~= "" then
            novels[#novels + 1] = { name = name, path = path, cover = coverURL(entries[path].cover) }
        end
    end
    if #novels == 0 then return nil, "Novelas Topcur: no se encontraron novelas en el catálogo" end
    return novels
end

function Topcur.popularNovels(page)
    if page > 1 then return {} end -- el catálogo no tiene páginas
    return catalogue()
end

-- El buscador del blog solo encuentra capítulos sueltos: se filtra el catálogo.
function Topcur.searchNovels(term, page)
    local tokens = {}
    for token in fold(term):gmatch("%S+") do tokens[#tokens + 1] = token end
    if #tokens == 0 or page > 1 then return {} end
    local novels, err = catalogue()
    if not novels then return nil, err end
    local out = {}
    for _, novel in ipairs(novels) do
        local name, all = fold(novel.name), true
        for _, token in ipairs(tokens) do
            if not name:find(token, 1, true) then all = false end
        end
        if all then out[#out + 1] = novel end
    end
    return out
end

-- Novela ---------------------------------------------------------------------

local function isChapterText(text)
    local f = fold(text)
    if f:find("%d") then return true end
    for _, word in ipairs{ "prologo", "epilogo", "extra", "especial", "prefacio" } do
        if f:find(word, 1, true) then return true end
    end
    return false
end

-- Texto anterior a la palabra "Capítulo" (suele ser el nombre de la novela repetido).
local function chapterPrefix(name)
    local f = fold(name)
    local at = f:find("%f[%w]capitulo")
    if not at then return "", 0 end
    local bytes = byteEnd(name, length(f:sub(1, at - 1)))
    return clean(name:sub(1, bytes)), bytes
end

local function stripSeparators(line)
    return (line:gsub("–", ""):gsub("—", ""):gsub("·", ""):gsub("[%s%-_=%.|~%*]", ""))
end

-- Si la línea abre la sinopsis, devuelve el texto que venga a continuación.
local function synopsisStart(line)
    local f = fold(line)
    local s, e = f:find("sinopsis", 1, true)
    if not s then return nil end
    local before = f:sub(1, s - 1):gsub("–", "-")
    local valid = before == "" or before:match("^leer%s+$")
        or (length(before) <= 50 and not before:find(":")
            and (before:match("%-%s*$") or before:match("%-%s*leer%s+$")))
    if not valid then return nil end
    local after = f:match("^%s*%d*%s*:?%s*()", e + 1)
    return line:sub(byteEnd(line, length(f:sub(1, after - 1))) + 1)
end

local function endsSynopsis(line)
    local f = fold(line)
    for _, pattern in ipairs{ "^titulos?%f[%W]", "^otros%s+titulos", "^nota%f[%W]", "^todos%s+los%s+vol",
        "^volumen%f[%W]", "^volumenes%f[%W]", "^volumen$", "^sinopsis%s*%d", "^del mismo autor",
        "^generos?%s*:", "^autor%s*:", "^estado%s*:", "^tipo%s*:", "^nota$", "^titulos?$" } do
        if f:find(pattern) then return true end
    end
    return stripSeparators(line) == ""
end

local LABELS = { autor = "autor", estado = "estado", genero = "genero", generos = "genero", tipo = "tipo" }

local function label(line)
    local key, value = line:match("^([^:]+):(.*)$")
    if not key then return nil end
    local name = LABELS[clean(fold(key))]
    if name then return name, clean(value) end
end

local function status(text)
    local f = fold(text or "")
    local function has(...)
        for _, word in ipairs{ ... } do
            if f:find(word, 1, true) then return true end
        end
    end
    -- antes que "activ": "inactiva" lo contiene
    if has("inactiv") then return "Inactiva" end
    if has("finaliz", "complet", "termin") then return "Finalizada" end
    if has("paus", "hiatus") then return "En pausa" end
    if has("cancel", "abandon") then return "Cancelada" end
    if has("activ", "en curso", "emision", "publicando") then return "En curso" end
    return ""
end

local function catalogueCover(path)
    local ok, novels = pcall(catalogue)
    for _, novel in ipairs(ok and novels or {}) do
        if novel.path == path then return novel.cover end
    end
    return ""
end

function Topcur.parseNovel(path)
    local doc, err = document(path)
    if not doc then return nil, err end

    local listed, seen, elsewhere, hosts, headerEnd = {}, {}, {}, {}, nil
    for _, link in ipairs(links(doc.body)) do
        local href = link.href or ""
        if not headerEnd and href:find("/%d%d%d%d/%d%d/") then headerEnd = link.start end
        local target = sitePath(href)
        if target then
            if isChapterPath(target) and not seen[target] then
                local name = linkText(link.inner)
                if name ~= "" and isChapterText(name) then
                    seen[target] = true
                    listed[#listed + 1] = { name = name, path = target }
                end
            end
        else
            -- novelas recientes guardan los capítulos en otros sitios
            local host, remote = href:match("^https?://([^/?#]+)([^?#]*)")
            if host and not host:lower():match("^animeshoy12%.blogspot%.")
                and (remote:match("^/novela/") or remote:match("^/%d%d%d%d/%d%d/")) then
                host = host:lower():gsub("^www%.", "")
                if not elsewhere[host] then
                    elsewhere[host] = true
                    hosts[#hosts + 1] = host
                end
            end
        end
    end
    local external = table.concat(hosts, ", ")
    if #listed == 0 then
        if external ~= "" then
            return nil, "Novelas Topcur: los capítulos de esta novela están en " .. external .. ", no en este blog.", true
        end
        return nil, "Novelas Topcur: no se encontraron capítulos"
    end

    -- Quita el prefijo que comparte la mayoría ("Nano Machine (Novela) Capitulo 1").
    local counts, common, best = {}, nil, 0
    for _, ch in ipairs(listed) do
        local prefix = chapterPrefix(ch.name)
        if prefix ~= "" then
            counts[prefix] = (counts[prefix] or 0) + 1
            if counts[prefix] > best then common, best = prefix, counts[prefix] end
        end
    end
    for _, ch in ipairs(listed) do
        local prefix, bytes = chapterPrefix(ch.name)
        if best * 2 >= #listed and prefix == common then ch.name = clean(ch.name:sub(bytes + 1)) end
        if ch.name:match("^%d+%.?%d*$") then ch.name = "Capítulo " .. ch.name end
    end

    -- Todo lo anterior al primer enlace de capítulo es la descripción.
    local header = lines(headerEnd and doc.body:sub(1, headerEnd - 1) or doc.body)
    local labels = {}
    for i, line in ipairs(header) do
        local key, value = label(line)
        if key then
            if value == "" and header[i + 1] and not label(header[i + 1]) then value = header[i + 1] end
            if value ~= "" and not labels[key] then labels[key] = value end
        end
    end

    local parts = {}
    for i, line in ipairs(header) do
        local first = synopsisStart(line)
        if first then
            if first ~= "" then parts[#parts + 1] = first end
            for j = i + 1, #header do
                if endsSynopsis(header[j]) then break end
                parts[#parts + 1] = header[j]
            end
            break
        end
    end
    local summary = table.concat(parts, "\n")
    if #summary > SUMMARY_LIMIT then
        summary = summary:sub(1, SUMMARY_LIMIT):gsub("[\194-\244][\128-\191]*$", "")
    end
    if external ~= "" then
        summary = summary .. (summary ~= "" and "\n\n" or "")
            .. "Nota: los capítulos que faltan están en " .. external .. "."
    end

    local cover = coverURL(firstImage(doc.body))
    if cover == "" then cover = catalogueCover(path) end

    return {
        id = path:match("^/p/(.-)%.html$") or path,
        path = path,
        name = titleCase(cleanTitle(doc.title)),
        cover = cover,
        author = labels.autor,
        genres = labels.genero,
        status = status(labels.estado),
        summary = Text.escape(summary), -- el plugin lo trata como HTML sencillo
        chapters = listed,
    }
end

-- Capítulo -------------------------------------------------------------------

-- "Anterior - Índice - Siguiente"
local function isNavigation(line)
    local words = 0
    for word in fold(line):gsub("–", " "):gsub("—", " "):gsub("[%-|]", " "):gmatch("%S+") do
        if word ~= "anterior" and word ~= "indice" and word ~= "siguiente" then return false end
        words = words + 1
    end
    return words > 0
end

-- Líneas de donaciones y de "compartan la novela" del autor del blog.
local function isPromotion(line)
    local f = fold(line)
    if f:find("patreon", 1, true) or f:find("esponsor", 1, true) or f:find("anslid", 1, true) then
        return true
    end
    -- las de compartir van en mayúsculas; así no se borra diálogo de la historia
    if not isUpperCase(line) then return false end
    for _, pattern in ipairs{
        "compartan%s+novela", "compartan%s+la%s+novela", "compartan%s+pagina", "compartan%s+la%s+pagina",
        "compartanl?o?%s+la%s+novela", "compartirl?o?%s+la%s+novela", "compartir%s+la%s+pagina",
        "compart%a*%s+%S*%s*%S*%s*ayudaria mucho", "mas capitulos%s+gratis", "mas capitulos%s+en%f[%W]",
        "mas capitulos%s*[:%(]", "^mas capitulos$", "gratis y premium", "muchas gracias por todo" } do
        if f:find(pattern) then return true end
    end
    return false
end

local function isTrailing(line)
    local rest = fold(stripSeparators(line))
    return rest == "" or rest == "tambien" or rest == "tambien:"
end

function Topcur.parseChapter(path)
    local doc, err = document(path)
    if not doc then return nil, err end
    -- líneas con solo <b>/<i> y <hr/>, ya escapadas ("<Habilidad>" no es una etiqueta); sin
    -- imágenes: aquí son la portada repetida o anuncios. Los filtros miran el texto sin etiquetas.
    local body = removeElements(doc.body, { "script", "style", "noscript", "iframe", "ins", "form" })
    local out = {}
    for _, line in ipairs(Text.richLines((body:gsub("[\r\n\t]+", " ")), true)) do
        local text = clean(Text.plain(line))
        if not (length(text) < 250 and (isNavigation(text) or isPromotion(text))) then
            out[#out + 1] = line
        end
    end
    while #out > 0 and isTrailing(clean(Text.plain(out[#out]))) do out[#out] = nil end
    if length(Text.plain(table.concat(out, " "))) < 100 then
        return nil, "Novelas Topcur: el capítulo no tiene texto legible"
    end
    return table.concat(out, "\n")
end

return Topcur
