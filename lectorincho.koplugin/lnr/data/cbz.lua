-- One manga chapter as a .cbz: a zip of its pages, named 001.jpg, 002.png... in reading order.
-- BLOCKING: runs inside the download subprocess. Images are stored as they come (no recompression),
-- except big WebP pages when the 'shrink_pages' setting is on.
local ffiUtil = require("ffi/util")
local Cover = require("lnr/data/cover")
local Http = require("lnr/data/http")
local Shrink = require("lnr/data/shrink")

local Cbz = {}

Cbz.MAX_IMAGE = 20 * 1024 * 1024 -- one page; long webtoon strips can be big
Cbz.IMAGE_TIMEOUT = 90 -- seconds for one page on slow Wi-Fi

-- Why `data` is not a page we can store (nil if it is one). Formats KOReader cannot show and
-- web pages (an anti-bot check) get their own message.
local function notImage(data, i)
    local head = type(data) == "string" and data:sub(1, 64) or ""
    local brand = head:sub(5, 8) == "ftyp" and head:sub(9, 12) or nil
    if brand == "avif" or brand == "avis" then
        return string.format("La página %d está en formato AVIF, que KOReader no puede mostrar", i)
    elseif brand == "heic" or brand == "heix" or brand == "mif1" then
        return string.format("La página %d está en formato HEIC, que KOReader no puede mostrar", i)
    elseif head:match("^%s*<") then
        return string.format("La página %d no es una imagen: el sitio devolvió una página web (¿control anti-bots?)", i)
    end
    return string.format("La página %d no es una imagen", i)
end

-- True if the image's own end mark is there (a page cut off mid-download shows only in part).
-- Lenient: a few trailing bytes after the mark are fine.
function Cbz.complete(data, ext)
    local tail = data:sub(-1024)
    if ext == "jpg" then return tail:find("\255\217", 1, true) ~= nil end
    if ext == "png" then return tail:find("IEND", 1, true) ~= nil end
    if ext == "gif" then return tail:find(";", 1, true) ~= nil end
    if ext == "webp" then
        local a, b, c, d = data:byte(5, 8)
        return a ~= nil and #data >= a + b * 256 + c * 65536 + d * 16777216 + 8
    end
    return true
end

-- Downloads every page of `pages` (URLs) into a zip at `path`.
-- delay: minimum seconds between two requests. Returns the page count, or nil and a message
-- (network messages keep the lnr/data/http text, so lnr/data/health can explain them).
-- A failed, non-image or cut-off page is tried once more after a pause (a cut-off page that
-- comes cut again is kept: part of a page beats no chapter). On failure, nothing is left at `path`.
-- progress: optional function(done, total), called after each page.
-- shrink: true = big WebP pages are stored as screen-sized JPGs (lnr/data/shrink).
function Cbz.write(path, pages, headers, delay, progress, shrink)
    local socket = require("socket")
    local clock = socket.gettime or os.time
    if #pages == 0 then return nil, "No se encontraron las páginas del capítulo" end
    local Archiver = require("ffi/archiver")
    local zip = Archiver.Writer:new{}
    if not zip:open(path, "zip") then return nil, "No se pudo crear el archivo CBZ" end
    zip:setZipCompression("store")

    local last = 0
    local function get(url)
        local wait = (delay or 0) - (clock() - last)
        if wait > 0 then socket.sleep(wait) end
        last = clock()
        return Http.getBinary(url, Cbz.MAX_IMAGE, headers, Cbz.IMAGE_TIMEOUT)
    end

    local function fail(err)
        zip:close()
        os.remove(path)
        return nil, err
    end

    for i, url in ipairs(pages) do
        local data, err = get(url)
        local ext = Cover.detect(data)
        if not (ext and Cbz.complete(data, ext)) then
            socket.sleep(3) -- a short Wi-Fi or site hiccup
            local again, err2 = get(url)
            local ext2 = Cover.detect(again)
            if ext2 or not ext then data, err, ext = again, err2, ext2 end
        end
        if not data then return fail(err) end
        if not ext then return fail(notImage(data, i)) end
        if shrink then
            local jpg = Shrink.page(data, ext, path .. ".page")
            if jpg then data, ext = jpg, "jpg" end
        end
        if not zip:addFileFromMemory(string.format("%03d.%s", i, ext), data, os.time()) then
            return fail("No se pudo escribir el archivo CBZ (¿falta espacio?)")
        end
        if progress then pcall(progress, i, #pages) end
    end
    zip:close()

    -- on disk before the caller renames it into place (power loss on a Kindle)
    local f = io.open(path, "r+b")
    if not f then return nil, "No se pudo escribir el archivo CBZ" end
    ffiUtil.fsyncOpenedFile(f)
    f:close()
    return #pages
end

return Cbz
