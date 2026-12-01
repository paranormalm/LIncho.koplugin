-- Escribe los capítulos como .epub, .html o .txt
local ffiUtil = require("ffi/util")
local Pictures = require("lnr/data/pictures")
local Text = require("lnr/data/text")

local Book = {}

local CSS = "h2 { text-align: center; margin-bottom: 0.2em; } p { text-indent: 1.2em; margin: 0 0 0.3em 0; }"
    .. " p.vol { text-indent: 0; text-align: center; font-size: 0.85em; margin-bottom: 1em; }"
    .. " p.sep { text-indent: 0; text-align: center; margin: 0.8em 0; }"
    .. " div.pic { text-align: center; margin: 0.6em 0; } div.pic img { max-width: 100%; }"
    .. " div.box { border: 1px solid black; padding: 0.3em 0.6em; margin: 0.7em 0.4em; font-size: 0.9em;"
    .. " page-break-inside: avoid; } div.box p { text-indent: 0; margin: 0 0 0.15em 0; }"
    .. " div.box p.t { text-align: center; font-weight: bold; margin-bottom: 0.3em; }"

local function fold(s)
    return (s:lower():gsub("[%s%p]+", " "):match("^%s*(.-)%s*$"))
end

-- Título y bloques del capítulo. Si el texto empieza con su propio título en negrita
-- ("**Capítulo 2: Situación**"), ese es el encabezado; si repite el nombre de la lista, se quita.
local function boldOnly(b)
    local inner = b and b.kind == "p" and b.html:match("^<b>(.*)</b>$")
    if inner and not inner:find("</b>", 1, true) then return inner end
end

local VOLUME_WORDS = { volumen = true, volume = true, vol = true, libro = true, book = true, tomo = true, arco = true }

-- "Volumen 1 Payaso" en negrita justo antes del título del capítulo (SkyNovels, primer capítulo
-- de cada volumen): se quita de ahí y se devuelve para la línea pequeña bajo el título.
local function volumeLine(blocks)
    local inner, nxt = boldOnly(blocks[1]), boldOnly(blocks[2])
    if not (inner and nxt) then return nil end
    local plain = Text.plain(inner)
    local word = plain:match("^%s*(%a+)%.?%s+%d")
    if not (word and VOLUME_WORDS[word:lower()] and #plain <= 80 and Text.plain(nxt):find("%d")) then return nil end
    table.remove(blocks, 1)
    return (inner:gsub("</?i>", ""))
end

-- Título, bloques y nombre del volumen (o nil) del capítulo.
local function chapterParts(ch, md)
    local blocks = Text.rich(ch.content or ch.load(), md)
    local title = Text.escape(ch.name)
    local volname = volumeLine(blocks)
    local first = blocks[1]
    if first and first.kind == "p" then
        local inner = first.html:match("^<b>(.*)</b>$")
        local plain = Text.plain(first.html)
        if inner and not inner:find("</b>", 1, true) and #plain <= 120 and plain:find("%d") then
            title = inner:gsub("</?i>", "")
            table.remove(blocks, 1)
        elseif fold(plain) == fold(ch.name) then
            table.remove(blocks, 1)
        end
    end
    while blocks[1] and blocks[1].kind == "hr" do table.remove(blocks, 1) end
    return title, blocks, volname
end

-- picture(n, file): where the book keeps the chapter's n-th picture (nil = left out).
local function chapterBody(ch, md, picture)
    local title, blocks, volname = chapterParts(ch, md)
    local files = picture and Pictures.files(ch.pictures) or {}
    local seen, count = {}, 0
    local out = { "<h2>" .. title .. "</h2>" }
    local volume = tostring(ch.volume or "")
    if volname then out[#out + 1] = '<p class="vol">' .. volname .. "</p>"
    elseif volume:match("^%d+$") then out[#out + 1] = '<p class="vol">Volumen ' .. volume .. "</p>" end
    for _, b in ipairs(blocks) do
        if b.kind == "p" then out[#out + 1] = "<p>" .. b.html .. "</p>"
        elseif b.kind == "hr" then out[#out + 1] = '<p class="sep">* * *</p>'
        elseif b.kind == "box" then
            -- ventana de estado: recuadro; un primer renglón todo en negrita es su título
            out[#out + 1] = '<div class="box">'
            for k, h in ipairs(b.items) do
                local inner = k == 1 and #b.items > 1 and h:match("^<b>(.*)</b>$")
                if inner and not inner:find("</b>", 1, true) then out[#out + 1] = '<p class="t">' .. inner .. "</p>"
                else out[#out + 1] = "<p>" .. h .. "</p>" end
            end
            out[#out + 1] = "</div>"
        elseif b.kind == "img" then
            if not seen[b.src] then count = count + 1; seen[b.src] = count end
            local n = seen[b.src]
            local href = files[n] and picture(n, files[n])
            if href then out[#out + 1] = '<div class="pic"><img src="' .. Text.escape(href) .. '" alt=""/></div>' end
        end
    end
    return table.concat(out, "\n")
end

local function chapterText(ch, md)
    local title, blocks, volname = chapterParts(ch, md)
    local out = { Text.plain(title) }
    if volname then out[#out + 1] = Text.plain(volname) end
    for _, b in ipairs(blocks) do
        if b.kind == "p" then out[#out + 1] = Text.plain(b.html)
        elseif b.kind == "hr" then out[#out + 1] = "* * *"
        elseif b.kind == "box" then -- TXT: sin recuadro; las líneas de la ventana van juntas
            local lines = {}
            for _, h in ipairs(b.items) do lines[#lines + 1] = Text.plain(h) end
            out[#out + 1] = table.concat(lines, "\n")
        end
    end
    return table.concat(out, "\n\n")
end

local function xhtml(title, body)
    return '<?xml version="1.0" encoding="utf-8"?>\n'
        .. '<html xmlns="http://www.w3.org/1999/xhtml">\n<head><meta charset="utf-8"/><title>'
        .. Text.escape(title) .. "</title><style>" .. CSS .. "</style></head>\n<body>\n"
        .. body .. "\n</body>\n</html>\n"
end

local function writeEpub(path, meta, chapters)
    local Archiver = require("ffi/archiver")
    local epub = Archiver.Writer:new{}
    if not epub:open(path, "epub") then
        return false, "No se pudo crear el EPUB"
    end
    local ok = true
    local function add(name, data)
        ok = epub:addFileFromMemory(name, data, os.time()) and ok
    end

    epub:setZipCompression("store")
    add("mimetype", "application/epub+zip")
    epub:setZipCompression("deflate")
    add("META-INF/container.xml", [[<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
<rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>]])

    local manifest, spine, nav, pictures = {}, {}, {}, {}
    for i, ch in ipairs(chapters) do
        local file = string.format("c%04d.xhtml", i)
        local function picture(n, pic)
            local f = io.open(pic.path, "rb")
            local data = f and f:read("*a")
            if f then f:close() end
            if not data or data == "" then return nil end
            local href = string.format("img/c%04d_%d.%s", i, n, pic.ext)
            epub:setZipCompression("store") -- ya vienen comprimidas
            local added = epub:addFileFromMemory("OEBPS/" .. href, data, os.time())
            epub:setZipCompression("deflate")
            if not added then return nil end
            pictures[#pictures + 1] = string.format('<item id="p%d_%d" href="%s" media-type="%s"/>',
                i, n, href, Pictures.MIME[pic.ext])
            return href
        end
        add("OEBPS/" .. file, xhtml(ch.name, chapterBody(ch, meta.markdown, picture)))
        manifest[i] = string.format('<item id="c%d" href="%s" media-type="application/xhtml+xml"/>', i, file)
        spine[i] = string.format('<itemref idref="c%d"/>', i)
        nav[i] = string.format('<navPoint id="n%d" playOrder="%d"><navLabel><text>%s</text></navLabel><content src="%s"/></navPoint>',
            i, i, Text.escape(ch.name), file)
    end
    -- La portada es opcional: sin ella el EPUB se genera igual.
    local cover_meta = ""
    if meta.cover then
        local name = "cover." .. meta.cover.ext
        if epub:addFileFromMemory("OEBPS/" .. name, meta.cover.data, os.time()) then
            manifest[#manifest + 1] = string.format('<item id="cover-image" href="%s" media-type="%s"/>', name, meta.cover.mime)
            cover_meta = '<meta name="cover" content="cover-image"/>'
        end
    end
    local title = Text.escape(meta.title)
    local id = Text.escape(meta.id)

    add("OEBPS/content.opf", table.concat({
        '<?xml version="1.0" encoding="utf-8"?>',
        '<package xmlns="http://www.idpf.org/2007/opf" unique-identifier="bookid" version="2.0">',
        '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">',
        '<dc:identifier id="bookid">' .. id .. "</dc:identifier>",
        "<dc:title>" .. title .. "</dc:title>",
        "<dc:creator>" .. Text.escape(meta.author or "") .. "</dc:creator>",
        "<dc:language>" .. Text.escape(meta.language or "und") .. "</dc:language>",
        cover_meta,
        "</metadata>",
        "<manifest>",
        '<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>',
        table.concat(manifest, "\n"),
        table.concat(pictures, "\n"),
        "</manifest>",
        '<spine toc="ncx">', table.concat(spine, "\n"), "</spine>",
        "</package>",
    }, "\n"))
    add("OEBPS/toc.ncx", table.concat({
        '<?xml version="1.0" encoding="utf-8"?>',
        '<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">',
        '<head><meta name="dtb:uid" content="' .. id .. '"/></head>',
        "<docTitle><text>" .. title .. "</text></docTitle>",
        "<navMap>", table.concat(nav, "\n"), "</navMap>",
        "</ncx>",
    }, "\n"))
    epub:close()
    if not ok then return false, "Fallo al escribir dentro del EPUB" end
    return true
end

local function writePlain(path, meta, chapters, format)
    local parts = {}
    for i, ch in ipairs(chapters) do
        if format == "html" then
            -- the .html sits in the novel folder: pictures are linked from chapters/<md5>.img/
            parts[i] = chapterBody(ch, meta.markdown, function(_n, pic)
                return pic.path:match("chapters/[^/]+/[^/]+$")
            end)
        else
            parts[i] = chapterText(ch, meta.markdown)
        end
    end
    local data = table.concat(parts, "\n\n")
    if format == "html" then data = xhtml(meta.title, data) end
    local f, err = io.open(path, "wb")
    if not f then return false, err end
    local ok, werr = f:write(data)
    local closed, cerr = f:close()
    if not ok or not closed then return false, werr or cerr end
    return true
end

Book.chapterBody = chapterBody -- para las pruebas
Book.chapterText = chapterText

-- Escribe a un temporal y renombra, para no dejar archivos a medias.
function Book.write(path, format, meta, chapters)
    local tmp = path .. ".tmp"
    local ok, err
    if format == "epub" then
        ok, err = writeEpub(tmp, meta, chapters)
    else
        ok, err = writePlain(tmp, meta, chapters, format)
    end
    if ok then
        local f = io.open(tmp, "r+b")
        if f then
            ffiUtil.fsyncOpenedFile(f)
            f:close()
        end
        ok, err = os.rename(tmp, path)
    end
    if ok then ffiUtil.fsyncDirectory(path) else os.remove(tmp) end
    return ok, err
end

return Book
