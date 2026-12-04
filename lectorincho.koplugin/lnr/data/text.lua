local util = require("util")

local Text = {}

-- Acepta solo strings y números: los null de JSON llegan como valores especiales.
function Text.str(v, default)
    if type(v) == "string" then return v end
    if type(v) == "number" then return string.format("%.0f", v) end
    return default or ""
end

function Text.list(v)
    return type(v) == "table" and v or {}
end

-- util.htmlEntitiesToUtf8 no cubre las letras acentuadas.
local ENTITIES = {
    aacute = "á", eacute = "é", iacute = "í", oacute = "ó", uacute = "ú", ntilde = "ñ", uuml = "ü",
    Aacute = "Á", Eacute = "É", Iacute = "Í", Oacute = "Ó", Uacute = "Ú", Ntilde = "Ñ", Uuml = "Ü",
    iexcl = "¡", iquest = "¿", hellip = "…", ndash = "–", mdash = "—", laquo = "«", raquo = "»",
    lt = "<", gt = ">", quot = '"',
    ldquo = "“", rdquo = "”", lsquo = "‘", rsquo = "’", middot = "·",
    nbsp = "\194\160",
}

-- Decodifica entidades HTML (&aacute; y compañía).
function Text.decode(s)
    s = s:gsub("&(%a+);", function(name) return ENTITIES[name] end)
    -- htmlEntitiesToUtf8 runs ~13 passes over its text: give it one entity at a time (much faster)
    return (s:gsub("&#?%w+;", util.htmlEntitiesToUtf8))
end

-- Convierte texto con algo de HTML en párrafos de texto plano.
function Text.paragraphs(raw)
    local s = Text.str(raw):gsub("\r", "")
    s = s:gsub("<!%-%-.-%-%->", "")
    s = s:gsub("<[sS][cC][rR][iI][pP][tT][^>]*>.-</[sS][cC][rR][iI][pP][tT]%s*>", "")
    s = s:gsub("<[sS][tT][yY][lL][eE][^>]*>.-</[sS][tT][yY][lL][eE]%s*>", "")
    s = s:gsub("</[hH][1-6]%s*>", "\n"):gsub("</[lL][iI]%s*>", "\n")
    s = s:gsub("<[bB][rR]%s*/?>", "\n")
    s = s:gsub("</[pP]%s*>", "\n"):gsub("</[dD][iI][vV]%s*>", "\n")
    s = s:gsub("<[/!]?%a[^<>]*>", "")
    s = Text.decode(s)
    s = s:gsub("[%z\1-\8\11\12\14-\31]", "")
    local out = {}
    for raw in s:gmatch("[^\n]+") do
        local line = raw:match("^%s*(.*%S)") -- trims both ends; nil if blank (no slow backtracking)
        if line then out[#out + 1] = line end
    end
    return out
end

function Text.escape(s)
    return (s:gsub("[&<>\"]", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;" }))
end

-- Texto con formato -----------------------------------------------------------------
-- Marcas internas (bytes de control que no aparecen en el texto) para negrita, cursiva,
-- separador e imagen, mientras se quitan las etiquetas.
local B1, B0, I1, I0, HR, IMG = "\1", "\2", "\3", "\4", "\5", "\6"
local BOX1, BOX0 = "\7", "\8" -- inicio / fin de una ventana de estado (recuadro)
local ESC_STAR, ESC_UNDER = "\16", "\17"

-- Letras "de adorno" (𝑆𝑶ｌ…) que algunos sitios usan para firmar el capítulo y que el
-- Kindle muestra como "??". Una línea con varias es la firma, no el texto.
local function fancyCount(line)
    local n = select(2, line:gsub("\240\157[\144-\159]", ""))
        + select(2, line:gsub("\239\188[\161-\186]", ""))
        + select(2, line:gsub("\239\189[\129-\154]", ""))
        + select(2, line:gsub("\237[\160-\191]", "")) -- medio carácter suelto (JSON roto)
    return n
end

-- Limpiar texto del sitio ------------------------------------------------------------
-- Minúsculas y sin tildes, para comparar frases ("Léelo EN" = "leelo en").
local ACCENTS = { ["á"] = "a", ["é"] = "e", ["í"] = "i", ["ó"] = "o", ["ú"] = "u", ["ü"] = "u", ["ñ"] = "n",
    ["Á"] = "a", ["É"] = "e", ["Í"] = "i", ["Ó"] = "o", ["Ú"] = "u", ["Ü"] = "u", ["Ñ"] = "n" }
local function foldText(s)
    s = s:gsub("\195[\128-\191]", ACCENTS)
    return s:lower()
end
local JUNK_MAX = 150 -- solo líneas cortas: un párrafo de la historia nunca se borra

-- phrases = lista del ajuste -> function(line) que dice si la línea es basura del sitio: una línea
-- corta que EMPIEZA por una de las frases (sin importar mayúsculas ni tildes, ni signos delante),
-- o que es solo una dirección web. Una frase que acaba en ":" o en "..."/"…" ("NOVA:", "Nota del
-- traductor...") quita el párrafo entero aunque sea largo (notas del traductor).
function Text.junkFilter(phrases)
    local list = {}
    for _, p in ipairs(phrases or {}) do
        p = foldText(Text.str(p)):match("^%s*(.-)%s*$")
        local long = false
        local cut = p:gsub("%.%.%.$", ""):gsub("\226\128\166$", "")
        if cut ~= p then p, long = cut:match("^(.-)%s*$"), true
        elseif p:sub(-1) == ":" then long = true end
        if p ~= "" then list[#list + 1] = { text = p, long = long } end
    end
    return function(line)
        local plain = line:gsub("[\1-\8]", ""):match("^%s*(.-)%s*$")
        if #plain == 0 then return false end
        local short = #plain <= JUNK_MAX
        local f = foldText(plain)
        local bare = f:gsub("^https?://", "")
        if short and not bare:find("[%s\128-\255]") and not bare:find("..", 1, true)
            and bare:match("^%w[%w%-%.]*%.%a%a+") then
            return true -- "novelasligeras.net", "www.sitio.com/novela"
        end
        f = f:gsub("^[^%w]+", "") -- "¡Únete…", "— Léelo…", "* Patreon…"
        for _, p in ipairs(list) do
            if (short or p.long) and f:sub(1, #p.text) == p.text then return true end
        end
        return false
    end
end

-- *x* o _x_ como cursiva, sin tocar palabras_con_guiones ni "2 * 3".
-- Is the character that touches a mark a letter or digit? Accented Latin letters (á, ñ, ü…)
-- count; Spanish punctuation (“ ” ¿ ¡ — …) does not, so "“*Error*”" and "_¿Qué?_" work.
local function wordAt(line, pos, back)
    local b = line:byte(pos)
    if not b then return false end
    if b < 128 then return string.char(b):find("%w") ~= nil end
    if back then
        while pos > 1 and b >= 128 and b < 192 do pos = pos - 1; b = line:byte(pos) end
    end
    return b >= 195 and b <= 201
end

-- *x* or _x_ as italics, without touching palabras_con_guiones or "2 * 3". Pairs marks left to
-- right: an opening mark (letter after it, none before) takes the next mark that can close.
local function emphasis(line, mark, open, close)
    local spots = {}
    for at in line:gmatch("()" .. mark) do spots[#spots + 1] = at end
    if #spots < 2 then return line end
    local function canOpen(at)
        local nxt = line:sub(at + 1, at + 1)
        return nxt ~= "" and not nxt:find("%s") and not wordAt(line, at - 1, true)
    end
    local function canClose(at)
        local prev = line:sub(at - 1, at - 1)
        return at > 1 and not prev:find("%s") and not wordAt(line, at + 1)
    end
    local swap, k = {}, 1
    while k < #spots do
        local a = spots[k]
        local paired
        if canOpen(a) then
            for m = k + 1, #spots do
                if spots[m] > a + 1 and canClose(spots[m]) then paired = m break end
            end
        end
        if paired then
            swap[a], swap[spots[paired]] = open, close
            k = paired + 1
        else
            k = k + 1
        end
    end
    return (line:gsub("()" .. mark, function(at) return swap[at] end))
end

local function markdown(s)
    s = s:gsub("\\%*", ESC_STAR):gsub("\\_", ESC_UNDER)
    s = s:gsub("!%[[^%]\n]*%]%(%s*(%S-)%s*%)", function(url) return "\n" .. IMG .. url .. "\n" end)
    s = s:gsub("%[([^%]\n]+)%]%([^)\n]*%)", "%1")
    local out = {}
    for line in (s .. "\n"):gmatch("([^\n]*)\n") do
        local bare = line:gsub("%s", "")
        if #bare >= 3 and (bare:match("^%-+$") or bare:match("^_+$") or bare:match("^%*+$")) then
            line = HR
        else
            line = line:gsub("^%s*#+%s+(.-)%s*#*%s*$", B1 .. "%1" .. B0)
            line = line:gsub("%*%*(.-%S)%*%*", B1 .. "%1" .. B0):gsub("__(.-%S)__", B1 .. "%1" .. B0)
            line = emphasis(line, "%*", I1, I0)
            line = emphasis(line, "_", I1, I0)
        end
        out[#out + 1] = line
    end
    -- "\[" "\]" "\#"…: escapes de Markdown; se ve el signo, no la barra
    local s2 = table.concat(out, "\n"):gsub("\\([%[%]%(%)#!%.%-%+>{}|~`])", "%1")
    return (s2:gsub(ESC_STAR, "*"):gsub(ESC_UNDER, "_"))
end

-- Pasa las marcas a <b>/<i> bien anidadas: cierra lo que quedó abierto, ignora cierres sueltos.
local TAG = { [B1] = "b", [B0] = "b", [I1] = "i", [I0] = "i" }
local function inline(t)
    local stack, out, pos = {}, {}, 1
    for at, m in t:gmatch("()([\1-\4])") do
        out[#out + 1] = t:sub(pos, at - 1)
        pos = at + 1
        local tag, opening = TAG[m], (m == B1 or m == I1)
        local depth
        for k = #stack, 1, -1 do if stack[k] == tag then depth = k break end end
        if opening and not depth then
            stack[#stack + 1] = tag
            out[#out + 1] = "<" .. tag .. ">"
        elseif not opening and depth then
            for k = #stack, depth, -1 do out[#out + 1] = "</" .. stack[k] .. ">" end
            for k = depth + 1, #stack do out[#out + 1] = "<" .. stack[k] .. ">" end
            table.remove(stack, depth)
        end
    end
    out[#out + 1] = t:sub(pos)
    for k = #stack, 1, -1 do out[#out + 1] = "</" .. stack[k] .. ">" end
    local s = table.concat(out)
    local n
    repeat s, n = s:gsub("<(%a)></%1>", "") until n == 0
    return s
end

local BREAK = { p = true, div = true, li = true, tr = true, blockquote = true, ul = true, ol = true, table = true }

-- Línea hecha solo de marcas ("* * *", "=====", "~~~", "----"): es un separador.
local function isSeparator(line)
    local bare = line:gsub("[\1-\4%s]", "")
    return #bare >= 3 and bare:match("^[%*%-_=~]+$") ~= nil
end

-- ¿Un <div> marcado por el sitio como ventana de estado? (Anslid: orv_window, orv_system;
-- nuestro texto guardado: class="box").
local function isBoxDiv(attrs)
    local class = (attrs:match('class%s*=%s*"([^"]*)"') or attrs:match("class%s*=%s*'([^']*)'") or ""):lower()
    for word in class:gmatch("%S+") do
        if word == "box" or word:find("window", 1, true) or word:find("system", 1, true)
            or word:find("status", 1, true) then return true end
    end
    return false
end

-- Adivina ventanas en capítulos sin marcas (SkyNovels, capítulos viejos): tramos de líneas
-- cortas enteras entre [ ], más las líneas cortas "Etiqueta: valor" que siguen a una de ellas.
-- No cuenta notas del traductor "[N/T …]". Solo agrupa: nada se quita ni cambia de sitio.
local NOTE_START = { "[n/t", "[n.t", "[t/n", "[tn:", "[nt:", "[nota", "[note" }
-- Los mensajes del sistema son una sola frase sin pregunta; lo que habla un personaje entre [ ]
-- suele tener "?" o varias frases, y se queda como texto normal.
local function bracketLine(plain)
    if #plain > 130 or not plain:match("^%[.*%][%.!]?$") then return false end
    local inner = plain:match("^%[(.*)%]")
    if inner:find("?", 1, true) or inner:find("[%.!]%s+%S") then return false end
    local low = plain:lower()
    for _, p in ipairs(NOTE_START) do
        if low:sub(1, #p) == p then return false end
    end
    return true
end

-- "Dificultad: F": etiqueta corta (hasta 4 palabras) sin comillas ni raya de diálogo delante.
local function labelLine(plain)
    if #plain > 80 or plain:find("^[\"'%-%[¡¿]") or plain:find("^\226\128") or plain:find("^\194\171") then
        return false
    end
    local label = plain:match("^([^:]+):%s*%S")
    return label ~= nil and #label <= 30 and select(2, label:gsub("%S+", "")) <= 4
end

function Text.guessBoxes(blocks)
    for _, b in ipairs(blocks) do
        if b.kind == "box" then return blocks end -- el sitio ya marca sus ventanas
    end
    local out, box = {}, nil
    for _, b in ipairs(blocks) do
        local plain = b.kind == "p" and Text.plain(b.html):match("^%s*(.-)%s*$")
        if plain and bracketLine(plain) then
            if not box then box = { kind = "box", items = {} }; out[#out + 1] = box end
            box.items[#box.items + 1] = b.html
        elseif plain and box and labelLine(plain) then
            box.items[#box.items + 1] = b.html
        else
            box = nil
            out[#out + 1] = b
        end
    end
    return out
end

-- Capítulo (HTML, o Markdown si `md`) en bloques: { kind = "p", html = "<b>…</b> texto" },
-- { kind = "hr" }, { kind = "img", src = url } o { kind = "box", items = { html, … } } (ventana
-- de estado; si el primer item va todo en negrita es su título). El html ya está escapado y solo
-- lleva <b> e <i>. Quita la firma con letras de adorno y los caracteres invisibles de marca de agua.
-- `noguess`: solo los recuadros que marca el sitio (para guardar; la adivinanza se hace al armar).
-- `junk`: function(line) de Text.junkFilter; esas líneas se saltan (ajuste "Limpiar texto del sitio").
function Text.rich(raw, md, noguess, junk)
    local s = Text.str(raw):gsub("\r", ""):gsub("[\1-\8\16\17]", "")
    s = s:gsub("<!%-%-.-%-%->", "")
    s = s:gsub("<[sS][cC][rR][iI][pP][tT][^>]*>.-</[sS][cC][rR][iI][pP][tT]%s*>", "")
    s = s:gsub("<[sS][tT][yY][lL][eE][^>]*>.-</[sS][tT][yY][lL][eE]%s*>", "")
    local divs, inBox = {}, 0
    s = s:gsub("<(/?)(%a%w*)([^<>]*)>", function(slash, tag, attrs)
        tag = tag:lower()
        if tag == "div" and not attrs:find("/%s*$") then
            if slash == "" then
                local box = inBox == 0 and isBoxDiv(attrs)
                divs[#divs + 1] = box
                if box then inBox = 1 return "\n" .. BOX1 .. "\n" end
                return ""
            end
            local box = table.remove(divs)
            if box then inBox = 0 return "\n" .. BOX0 .. "\n" end
            return "\n"
        end
        if tag == "b" or tag == "strong" then return slash == "" and B1 or B0 end
        if tag:match("^h%d$") then return slash == "" and ("\n" .. B1) or (B0 .. "\n") end
        if tag == "i" or tag == "em" then return slash == "" and I1 or I0 end
        if tag == "hr" then return "\n" .. HR .. "\n" end
        if tag == "img" and slash == "" then
            local src = attrs:match('src%s*=%s*"([^"]*)"') or attrs:match("src%s*=%s*'([^']*)'")
            return src and ("\n" .. IMG .. src .. "\n") or ""
        end
        if tag == "br" or (slash ~= "" and BREAK[tag]) then return "\n" end
        return ""
    end)
    s = s:gsub("<[/!]?%a[^<>]*>", "")
    s = Text.decode(s)
    s = s:gsub("[%z\11\12\14\15\18-\31]", "")
    s = s:gsub("\194\160", " "):gsub("\226\128[\139-\143]", ""):gsub("\226\129\160", ""):gsub("\239\187\191", "")
    if md then s = markdown(s) end

    local blocks, box, open, from = {}, nil, false, 1
    for raw_line in s:gmatch("[^\n]+") do
        local line = raw_line:match("^%s*(.*%S)")
        if line == BOX1 then open, box, from = true, nil, #blocks + 1
        elseif line == BOX0 then open, box = false, nil
        else
            line = line and line:gsub("[\7\8]", ""):match("^%s*(.*%S)")
            if line == HR or (line and isSeparator(line)) then
                box = nil -- una raya o imagen dentro de la ventana la corta en dos, sin mover nada
                if #blocks > 0 and blocks[#blocks].kind ~= "hr" then blocks[#blocks + 1] = { kind = "hr" } end
            elseif line and line:sub(1, 1) == IMG then
                box = nil
                local src = line:sub(2):match("^%s*(%S+)")
                if src and src:match("^https?://") then blocks[#blocks + 1] = { kind = "img", src = src } end
            elseif line and fancyCount(line) < 3 and not (junk and not open and junk(line)) then
                local html = inline(Text.escape(line))
                if html:gsub("<[^>]*>", ""):find("%S") then
                    if open then
                        if not box then box = { kind = "box", items = {} }; blocks[#blocks + 1] = box end
                        box.items[#box.items + 1] = html
                    else
                        blocks[#blocks + 1] = { kind = "p", html = html }
                    end
                end
            end
        end
    end
    if open then -- ventana sin cierre (HTML cortado): su texto vuelve a ser párrafos normales
        local fixed = {}
        for k = from, #blocks do
            local b = blocks[k]
            if b.kind == "box" then
                for _, h in ipairs(b.items) do fixed[#fixed + 1] = { kind = "p", html = h } end
            else fixed[#fixed + 1] = b end
            blocks[k] = nil
        end
        for _, b in ipairs(fixed) do blocks[#blocks + 1] = b end
    end
    while #blocks > 0 and blocks[#blocks].kind == "hr" do blocks[#blocks] = nil end
    if not noguess then blocks = Text.guessBoxes(blocks) end
    return blocks
end

-- Para guardar el capítulo: líneas HTML con solo <b>/<i> (lo demás escapado), <hr/> e <img>.
-- `noimg`: sin imágenes (sitios cuyas imágenes son solo la portada repetida o anuncios).
function Text.richLines(raw, noimg)
    local out = {}
    for _, b in ipairs(Text.rich(raw, false, true)) do
        if b.kind == "p" then out[#out + 1] = b.html
        elseif b.kind == "box" then
            out[#out + 1] = '<div class="box">'
            for _, h in ipairs(b.items) do out[#out + 1] = h end
            out[#out + 1] = "</div>"
        elseif b.kind == "hr" then
            if #out > 0 and out[#out] ~= "<hr/>" then out[#out + 1] = "<hr/>" end
        elseif not noimg then out[#out + 1] = '<img src="' .. Text.escape(b.src) .. '"/>' end
    end
    return out
end

-- Texto sin etiquetas de un bloque "p".
function Text.plain(html)
    return Text.decode((html:gsub("<[^>]*>", "")))
end

return Text