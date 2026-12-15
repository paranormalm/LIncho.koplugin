-- Biblioteca local: una carpeta por novela dentro del directorio elegido.
--   <biblioteca>/<Título> [fuente-id]/
--       metadata.json   cover.jpg   <Título>.epub   chapters/<md5>.txt
-- Manga (meta.kind == "manga"): no generated book; one .cbz per chapter in the same folder,
-- with a readable name kept in ch.file ("0005 Chapter 5.cbz").
local JSON = require("json")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local md5 = require("ffi/sha2").md5
local util = require("util")

local Text = require("lnr/data/text")

local str, list = Text.str, Text.list
local META = "metadata.json"
local BACKUP = META .. ".bak"
local SUMMARY = "summary.json" -- derived, see Library.shelf

local Library = {}

local decoded = {} -- metadata.json files already read: see readMeta

-- Versión del formato de metadata.json. Súbela solo si hay que convertir datos guardados.
--   (sin número) capítulos que podían identificarse por su path
--   2            capítulos migrados a su identificador estable
Library.SCHEMA = 2

-- Copia superficial: los campos que esta versión no conoce se conservan al guardar.
local function copy(t)
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
end

local function exists(path)
    return path ~= nil and lfs.attributes(path, "mode") == "file"
end
Library.exists = exists

function Library.read(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local data = f:read("*a")
    f:close()
    return data
end

-- Escritura atómica y forzada a disco: ni archivos a medias ni pérdidas al cortarse la energía.
function Library.writeFile(path, data)
    decoded[Library.canonical(path)] = nil -- even if the write fails half way
    local tmp = path .. ".tmp"
    local f, err = io.open(tmp, "wb")
    if not f then return false, err end
    local ok, werr = f:write(data)
    if ok then ffiUtil.fsyncOpenedFile(f) end
    local closed, cerr = f:close()
    if ok and closed then ok, werr = os.rename(tmp, path) else ok, werr = false, werr or cerr end
    if ok then ffiUtil.fsyncDirectory(path) else os.remove(tmp) end
    return ok and true or false, werr
end

-- Los nombres guardados en metadata.json son relativos a la carpeta de la novela.
local function fileName(v)
    v = str(v)
    if v == "" or v == "." or v == ".." or v:find("[/\\]") then return nil end
    return v
end

-- What identifies a chapter: the source's own id when it has one, else its path.
function Library.chapterKey(chapter)
    return chapter.id and ("id:" .. chapter.id) or chapter.path
end

local function textFile(dir, key)
    return dir .. "/chapters/" .. md5(key) .. ".txt"
end

-- Reads the saved chapter list. Chapters saved by older versions were identified by path:
-- when the source can give an id, their text file is renamed and duplicates are merged.
-- Renaming is only checked once (current == false, or the id has just been derived).
-- Also returns whether the migration is complete.
local function loadChapters(dir, source_id, saved, current)
    local source = require("sources/init").get(source_id)
    local chapters, by_key, complete = {}, {}, source ~= nil
    for _, ch in ipairs(list(saved)) do
        if type(ch) == "table" and str(ch.path) ~= "" then
            local id, derived = str(ch.id), false
            if id == "" and source and source.chapterId then
                id = source.chapterId(ch.path) or ""
                derived = id ~= ""
            end
            local chapter = copy(ch)
            chapter.name, chapter.path = str(ch.name, "Capítulo"), ch.path
            chapter.id = id ~= "" and id or nil
            chapter.read = ch.read == true or nil
            chapter.opened = tonumber(ch.opened) -- last time the chapter was open (not "finished")
            chapter.file = fileName(ch.file) -- manga: its .cbz in the novel folder
            local key = Library.chapterKey(chapter)
            if chapter.id and (derived or not current) then
                local old, new = textFile(dir, chapter.path), textFile(dir, key)
                if exists(old) and not exists(new) then
                    local ok, err = os.rename(old, new)
                    if not ok then
                        complete = false -- se reintentará en la próxima lectura
                        logger.warn("LNReader: chapter not migrated", old, err)
                    end
                end
            end
            if by_key[key] then
                local kept = by_key[key]
                kept.read = kept.read or chapter.read
                if (chapter.opened or 0) > (kept.opened or 0) then kept.opened = chapter.opened end
                kept.file = kept.file or chapter.file
            else
                by_key[key] = chapter
                chapters[#chapters + 1] = chapter
            end
        end
    end
    return chapters, complete
end

-- Decoded metadata.json files kept in memory, so screens don't decode every novel again.
-- An entry is used only while the file keeps its date and size; our own writes drop it
-- (writeFile), and Library.forget() empties it all (when a book opens, to free memory).
-- Callers always get fresh copies (see load), never these tables. (Declared near the top.)

function Library.forget()
    decoded = {}
end

local function stamp(path)
    local info = lfs.attributes(path)
    if type(info) ~= "table" or info.mode ~= "file" then return nil end
    return tostring(info.modification) .. "|" .. tostring(info.size)
end

-- Devuelve la tabla y el texto de un metadata válido, o nil.
-- The table may be the shared one in memory: read it, never change it.
-- nocache: decode without keeping it (whole-library passes must not hold every novel).
local function readMeta(path, nocache)
    local now, key = stamp(path), Library.canonical(path) -- one key per file, however it is spelled
    local hit = decoded[key]
    if hit and now and hit.stamp == now then return hit.data, hit.raw end
    decoded[key] = nil
    local raw = Library.read(path)
    if not raw then return nil end
    local ok, data = pcall(JSON.decode, raw)
    if not ok or type(data) ~= "table" or str(data.source) == "" or str(data.id) == "" then
        logger.warn("LNReader: metadata no válido", path)
        return nil
    end
    if now and not nocache then decoded[key] = { stamp = now, data = data, raw = raw } end
    return data, raw
end

-- Full copy of the tables inside a metadata value (lists like in_book, unknown fields).
local function deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = deepCopy(x) end
    return out
end

local function load(dir, nocache)
    local data, raw = readMeta(dir .. "/" .. META, nocache)
    if not data then
        data, raw = readMeta(dir .. "/" .. BACKUP, nocache)
        if not data then return nil end
        logger.warn("LNReader: metadata recuperado de la copia", dir)
        Library.writeFile(dir .. "/" .. META, raw)
    elseif not exists(dir .. "/" .. BACKUP) then
        Library.writeFile(dir .. "/" .. BACKUP, raw) -- novelas guardadas por versiones anteriores
    end
    local version = tonumber(data.schema) or 1
    local current = version >= Library.SCHEMA
    local chapters, complete = loadChapters(dir, str(data.source), data.chapters, current)
    local meta = {}
    for k, v in pairs(data) do
        if k ~= "chapters" then meta[k] = deepCopy(v) end -- chapters are copied by loadChapters
    end
    meta.source = str(data.source)
    meta.id = str(data.id)
    meta.path = str(data.path)
    meta.title = str(data.title, "Sin título")
    meta.lang = str(data.lang)
    meta.kind = str(data.kind) == "manga" and "manga" or "novel"
    meta.author = str(data.author)
    meta.status = str(data.status)
    meta.genres = str(data.genres)
    meta.summary = str(data.summary)
    meta.cover_url = str(data.cover_url)
    meta.cover = fileName(data.cover)
    meta.book = fileName(data.book)
    meta.downloaded = tonumber(data.downloaded) or 0
    meta.chapters = chapters
    meta.in_book = type(meta.in_book) == "table" and meta.in_book or nil
    meta.schema = current and version or (complete and Library.SCHEMA or nil)
    local entry = { dir = dir, meta = meta }
    if not current and complete then
        -- se anota una sola vez que ya está migrada
        local ok, err = Library.save(entry)
        if not ok then logger.warn("LNReader: no se guardó la migración", dir, err) end
    end
    return entry
end

-- Full novel (every chapter) from its folder, or nil. nocache: don't keep it in memory.
function Library.load(dir, nocache)
    return load(dir, nocache)
end

-- Per-novel summary (summary.json, next to metadata.json): what list screens need, so they
-- don't decode every chapter list. Derived only: written after each save, valid only while
-- metadata.json keeps the date and size it was made from; otherwise metadata.json is read.
local SUMMARY_VERSION = 1

local function summarize(entry)
    local meta = entry.meta
    local read = 0
    for _, ch in ipairs(meta.chapters) do
        if ch.read then read = read + 1 end
    end
    return {
        v = SUMMARY_VERSION, stamp = stamp(entry.dir .. "/" .. META),
        source = meta.source, id = meta.id, path = meta.path, title = meta.title, kind = meta.kind,
        cover = meta.cover, book = meta.book, downloaded = meta.downloaded, last_read = tonumber(meta.last_read),
        counts = { read = read, total = require("lnr/data/groups").count(meta), chapters = #meta.chapters },
    }
end

-- Not fsynced: if it is lost or cut, the next list rebuilds it from metadata.json.
local function writeSummary(entry)
    local ok, err = pcall(function()
        local s = summarize(entry)
        if not s.stamp then return end
        local path = entry.dir .. "/" .. SUMMARY
        local f = assert(io.open(path .. ".tmp", "wb"))
        local written = f:write(JSON.encode(s))
        f:close()
        if not written or not os.rename(path .. ".tmp", path) then os.remove(path .. ".tmp") end
    end)
    if not ok then logger.warn("LNReader: summary not written", entry.dir, err) end
end

-- Light entry { dir, meta, light = true } from summary.json, or nil when missing or stale.
-- Its meta has no chapters: Library.save refuses it; use Library.load(dir) to change a novel.
local function readSummary(dir)
    local raw = Library.read(dir .. "/" .. SUMMARY)
    if not raw then return nil end
    local ok, s = pcall(JSON.decode, raw)
    if not ok or type(s) ~= "table" or s.v ~= SUMMARY_VERSION or type(s.counts) ~= "table"
        or s.stamp ~= stamp(dir .. "/" .. META) or str(s.source) == "" or str(s.id) == "" then
        return nil
    end
    local c = s.counts
    local meta = {
        source = str(s.source), id = str(s.id), path = str(s.path), title = str(s.title, "Sin título"),
        kind = str(s.kind) == "manga" and "manga" or "novel",
        cover = fileName(s.cover), book = fileName(s.book), downloaded = tonumber(s.downloaded) or 0,
        last_read = tonumber(s.last_read),
        counts = { read = tonumber(c.read) or 0, total = tonumber(c.total) or 0, chapters = tonumber(c.chapters) or 0 },
    }
    return { dir = dir, meta = meta, light = true }
end

-- Every novel as a light entry (summary.json; rebuilt from metadata.json when stale, one
-- novel at a time, nothing kept in memory). A folder whose metadata.json and copy are both
-- unreadable comes back as { dir, broken = true, meta = { title = folder name } }.
function Library.shelf(root)
    local entries = {}
    if lfs.attributes(root, "mode") ~= "directory" then return entries end
    local ok, err = pcall(function()
        for name in lfs.dir(root) do
            local dir = root .. "/" .. name
            if name ~= "." and name ~= ".." and lfs.attributes(dir, "mode") == "directory" then
                local entry = readSummary(dir)
                if not entry then
                    local full = load(dir, true)
                    if full then
                        writeSummary(full)
                        entry = readSummary(dir) or full
                    elseif exists(dir .. "/" .. META) or exists(dir .. "/" .. BACKUP) then
                        logger.warn("LNReader: metadata.json y su copia dañados", dir)
                        entry = { dir = dir, broken = true, meta = { title = name, source = "", id = name,
                            path = "", kind = "novel", downloaded = 0, counts = { read = 0, total = 0, chapters = 0 } } }
                    end
                end
                if entry then entries[#entries + 1] = entry end
            end
        end
    end)
    if not ok then logger.warn("LNReader: no se pudo leer la biblioteca", err) end
    table.sort(entries, function(a, b) return a.meta.title:lower() < b.meta.title:lower() end)
    return entries
end

-- Full copy of every novel. Heavy with many long novels: screens use Library.shelf.
function Library.list(root)
    local entries = {}
    if lfs.attributes(root, "mode") ~= "directory" then return entries end
    local ok, err = pcall(function()
        for name in lfs.dir(root) do
            if name ~= "." and name ~= ".." then
                local entry = load(root .. "/" .. name)
                if entry then entries[#entries + 1] = entry end
            end
        end
    end)
    if not ok then logger.warn("LNReader: no se pudo leer la biblioteca", err) end
    table.sort(entries, function(a, b) return a.meta.title:lower() < b.meta.title:lower() end)
    return entries
end

-- Novelas guardadas de una fuente, indexadas por su path (para marcarlas en las listas).
function Library.savedByPath(root, source_id)
    local saved = {}
    for _, entry in ipairs(Library.shelf(root)) do
        if not entry.broken and entry.meta.source == source_id then saved[entry.meta.path] = entry end
    end
    return saved
end

-- La carpeta termina en " [fuente-id]": se lee solo esa novela, no toda la biblioteca.
-- Las carpetas renombradas a mano (sin ese final) se revisan como segunda opción.
function Library.find(root, source_id, novel_id)
    if type(source_id) ~= "string" or type(novel_id) ~= "string" then return nil end
    if lfs.attributes(root, "mode") ~= "directory" then return nil end
    local suffix = " [" .. Library.key({ source = source_id, id = novel_id }) .. "]"
    local expected, renamed = {}, {}
    local ok, err = pcall(function()
        for name in lfs.dir(root) do
            if name ~= "." and name ~= ".." then
                if name:sub(-#suffix) == suffix then
                    expected[#expected + 1] = name
                elseif not name:match(" %[[%w_]+%-[%w_%-]+%]$") then
                    renamed[#renamed + 1] = name
                end
            end
        end
    end)
    if not ok then logger.warn("LNReader: no se pudo leer la biblioteca", err) end
    for _, names in ipairs{ expected, renamed } do
        for _, name in ipairs(names) do
            local entry = load(root .. "/" .. name)
            if entry and entry.meta.source == source_id and entry.meta.id == novel_id then return entry end
        end
    end
end

function Library.safeName(title, dir)
    local name = util.getSafeFilename((title:gsub("%.", " ")), dir, 80)
    return name ~= "" and name or "novela"
end

function Library.save(entry)
    -- a light entry (Library.shelf) has no chapters: saving it would wipe them
    if entry.light or entry.broken or type(entry.meta.chapters) ~= "table" then
        return false, "no se puede guardar un resumen"
    end
    local ok, data = pcall(JSON.encode, entry.meta)
    if not ok then return false, data end
    local saved, err = Library.writeFile(entry.dir .. "/" .. META, data)
    if not saved then return false, err end
    -- la copia se escribe después: siempre queda al menos uno de los dos entero
    local copied, cerr = Library.writeFile(entry.dir .. "/" .. BACKUP, data)
    if not copied then logger.warn("LNReader: no se guardó la copia de metadata", cerr) end
    writeSummary(entry)
    return true
end

-- Identificador apto para nombres de archivo. Los id simples (números) se usan tal cual;
-- los demás (URL, rutas) se resumen con md5 para que no choquen ni sean demasiado largos.
function Library.key(meta)
    local id = meta.id
    if #id > 60 or id:find("[^%w_%-]") then id = md5(id) end
    return meta.source .. "-" .. id
end

-- Archivos presentes en la carpeta de una novela y en su subcarpeta chapters.
local function snapshot(dir)
    local files = {}
    for _, sub in ipairs{ "", "chapters/" } do
        local path = dir .. "/" .. sub
        if lfs.attributes(path, "mode") == "directory" then
            for name in lfs.dir(path) do
                if lfs.attributes(path .. name, "mode") == "file" then files[sub .. name] = true end
            end
        end
    end
    return files
end

function Library.create(root, meta)
    local dir = root .. "/" .. Library.safeName(meta.title, root) .. " [" .. Library.key(meta) .. "]"
    local entry = {
        dir = dir,
        meta = meta,
        -- lo que ya había, para que discard() no borre nada ajeno a este intento
        before = {
            dir = lfs.attributes(dir, "mode") == "directory",
            chapters = lfs.attributes(dir .. "/chapters", "mode") == "directory",
            files = snapshot(dir),
        },
    }
    util.makePath(dir .. "/chapters")
    meta.schema = Library.SCHEMA
    local ok, err = Library.save(entry)
    if not ok then
        Library.discard(entry)
        return nil, err
    end
    return entry
end

-- Deshace una novela recién creada cuya primera descarga falló (incluidos los .tmp).
function Library.discard(entry)
    local before = entry.before
    if not before then return end
    for name in pairs(snapshot(entry.dir)) do
        -- metadata.json se quita siempre: si existía, este intento lo sobrescribió
        if name == META or name == META .. ".tmp" or name == BACKUP or name == BACKUP .. ".tmp"
            or name == SUMMARY or name == SUMMARY .. ".tmp" or not before.files[name] then
            os.remove(entry.dir .. "/" .. name)
        end
    end
    if not before.chapters then lfs.rmdir(entry.dir .. "/chapters") end
    if not before.dir then lfs.rmdir(entry.dir) end
    entry.meta.cover, entry.meta.book, entry.meta.downloaded = nil, nil, 0
    entry.meta.in_book = nil
end

-- Vuelca en meta los datos recién obtenidos de la fuente.
-- Un valor vacío no pisa uno bueno, y los capítulos descargados nunca se pierden.
-- Devuelve cuántos capítulos son nuevos.
function Library.apply(entry, meta, novel)
    for key, value in pairs{
        path = novel.path, title = novel.name, author = novel.author, status = novel.status,
        genres = novel.genres, summary = novel.summary, cover_url = novel.cover,
    } do
        if str(value) ~= "" then meta[key] = str(value) end
    end

    local fresh = list(novel.chapters)
    if #fresh == 0 then return 0 end
    local key = Library.chapterKey
    local old, known, result, present = meta.chapters, {}, {}, {}
    for _, ch in ipairs(old) do known[key(ch)] = ch end
    local added, new_keys = 0, {}
    for _, ch in ipairs(fresh) do
        local before = known[key(ch)]
        local merged = before and copy(before) or {}
        merged.name, merged.path, merged.id, merged.volume = ch.name, ch.path, ch.id, ch.volume
        merged.group, merged.number = ch.group, ch.number
        merged.date = ch.date or merged.date -- upload date; a list without dates keeps the old one
        result[#result + 1] = merged
        present[key(ch)] = true
        if not before then
            added = added + 1
            new_keys[#new_keys + 1] = key(ch)
        end
    end
    -- capítulos que ya no están en la fuente pero sí en el Kindle: se conservan en su sitio
    local previous
    local has = entry and Library.downloaded(entry) -- one folder read, not one check per missing chapter
    for _, ch in ipairs(old) do
        if not present[key(ch)] and has and has(ch) then
            local at = 1
            for i, r in ipairs(result) do
                if key(r) == previous then at = i + 1 end
            end
            table.insert(result, at, ch)
            present[key(ch)] = true
        end
        if present[key(ch)] then previous = key(ch) end
    end
    meta.chapters = result
    return added, new_keys
end

function Library.isManga(meta)
    return type(meta) == "table" and meta.kind == "manga"
end

-- Novel: its text file. Manga: its .cbz, or nil if it was never downloaded.
function Library.chapterFile(entry, chapter)
    if Library.isManga(entry.meta) then return chapter.file and (entry.dir .. "/" .. chapter.file) end
    return textFile(entry.dir, Library.chapterKey(chapter))
end

-- Name for a new manga chapter .cbz: "<position> <chapter name>.cbz", so the file browser
-- and KOReader's history show it in reading order. Never one that is already taken.
function Library.mangaFileName(entry, index, chapter)
    local base = string.format("%04d %s", index, chapter.name):gsub("[%c/\\]", " ")
    base = util.getSafeFilename((base:gsub("%.", " ")), entry.dir, 80)
    local name = base .. ".cbz"
    if exists(entry.dir .. "/" .. name) or exists(entry.dir .. "/" .. name .. ".tmp") then
        name = base .. " " .. md5(Library.chapterKey(chapter)):sub(1, 6) .. ".cbz"
    end
    return name
end

-- Novel: folder with the chapter's pictures (it may not exist). Manga: nil.
function Library.pictureDir(entry, chapter)
    if Library.isManga(entry.meta) then return nil end
    return (textFile(entry.dir, Library.chapterKey(chapter)):gsub("%.txt$", ".img"))
end

function Library.hasChapter(entry, chapter)
    return exists(Library.chapterFile(entry, chapter))
end

-- Same answer as hasChapter for many chapters, with one folder read instead of one check each.
-- It is a snapshot: make a new one after chapter files are written or deleted.
function Library.downloaded(entry)
    local names = {}
    if Library.isManga(entry.meta) then
        local ok = pcall(function()
            for name in lfs.dir(entry.dir) do names[name] = true end
        end)
        if not ok then return function(chapter) return Library.hasChapter(entry, chapter) end end
        return function(chapter) return chapter.file ~= nil and names[chapter.file] == true end
    end
    local ok = pcall(function()
        local dir = entry.dir .. "/chapters"
        if lfs.attributes(dir, "mode") ~= "directory" then return end
        for name in lfs.dir(dir) do names[name] = true end
    end)
    if not ok then return function(chapter) return Library.hasChapter(entry, chapter) end end
    return function(chapter) return names[md5(Library.chapterKey(chapter)) .. ".txt"] == true end
end

function Library.saveChapter(entry, chapter, content)
    util.makePath(entry.dir .. "/chapters")
    return Library.writeFile(Library.chapterFile(entry, chapter), content)
end

function Library.bookPath(entry)
    return entry.meta.book and (entry.dir .. "/" .. entry.meta.book)
end

function Library.coverPath(entry)
    return entry.meta.cover and (entry.dir .. "/" .. entry.meta.cover)
end

-- Borra un libro junto con su progreso, historial y colecciones, como el explorador de KOReader.
function Library.removeBook(path)
    -- Con "metadatos por hash", DocSettings necesita leer el archivo antes de borrarlo
    -- (guarda el hash en memoria) para encontrar después su carpeta .sdr.
    pcall(function() require("docsettings"):hasSidecarFile(path) end)
    if exists(path) then
        local ok, err = os.remove(path)
        if not ok then return false, err end
    end
    for _, cleanup in ipairs{
        function() require("ui/widget/booklist").resetBookInfoCache(path) end,
        function() require("docsettings").updateLocation(path) end,
        function() require("readhistory"):fileDeleted(path) end,
        function() require("readcollection"):removeItem(path) end,
        function() -- caché de portadas del explorador (plugin CoverBrowser)
            require("ui/uimanager"):broadcastEvent(require("ui/event"):new("InvalidateMetadataCache", path))
        end,
    } do
        local done, e = pcall(cleanup)
        if not done then logger.warn("LNReader: limpieza incompleta", e) end
    end
    return true
end

-- Borra el texto descargado de esos capítulos. La novela sigue en la biblioteca.
-- Manga: borra cada .cbz con su progreso (.sdr) y olvida su nombre.
function Library.deleteChapters(entry, chapters)
    for _, chapter in ipairs(chapters) do
        local file = Library.chapterFile(entry, chapter)
        if file and Library.isManga(entry.meta) then
            local ok, err = Library.removeBook(file)
            if not ok then return false, err end
            chapter.file = nil
        elseif file and exists(file) then
            local ok, err = os.remove(file)
            if not ok then return false, err end
        end
        local pictures = Library.pictureDir(entry, chapter)
        if pictures then require("lnr/data/pictures").remove(pictures) end
    end
    return true
end

-- Solo borra lo que el plugin creó; si hay otros archivos en la carpeta, se quedan.
function Library.delete(entry)
    local book = Library.bookPath(entry)
    if book then
        local ok, err = Library.removeBook(book)
        if not ok then return false, err end
    end
    local chapters = entry.dir .. "/chapters"
    if lfs.attributes(chapters, "mode") == "directory" then
        for name in lfs.dir(chapters) do
            if name:match("^%x+%.txt$") or name:match("^%x+%.txt%.tmp$") then
                os.remove(chapters .. "/" .. name)
            elseif name:match("^%x+%.img$") then
                require("lnr/data/pictures").remove(chapters .. "/" .. name)
            end
        end
        lfs.rmdir(chapters)
    end
    -- manga: each chapter .cbz with its progress, and any half-written one
    for _, chapter in ipairs(Library.isManga(entry.meta) and entry.meta.chapters or {}) do
        local file = Library.chapterFile(entry, chapter)
        if file then
            local ok, err = Library.removeBook(file)
            if not ok then return false, err end
        end
    end
    if Library.isManga(entry.meta) then
        for name in lfs.dir(entry.dir) do
            if name:match("%.cbz%.tmp$") then os.remove(entry.dir .. "/" .. name) end
        end
    end
    local cover = Library.coverPath(entry)
    if cover then os.remove(cover) end
    -- temporales que pudo dejar un cierre inesperado
    if book then os.remove(book .. ".tmp") end
    if cover then os.remove(cover .. ".tmp") end
    os.remove(entry.dir .. "/" .. META .. ".tmp")
    os.remove(entry.dir .. "/" .. SUMMARY .. ".tmp")
    os.remove(entry.dir .. "/" .. SUMMARY)
    -- la copia se borra primero, o la novela "reaparecería" desde ella
    os.remove(entry.dir .. "/" .. BACKUP .. ".tmp")
    os.remove(entry.dir .. "/" .. BACKUP)
    local ok, err = os.remove(entry.dir .. "/" .. META)
    if not ok then return false, err end
    lfs.rmdir(entry.dir)
    return true
end

-- Ruta canónica aunque el archivo ya no exista.
function Library.canonical(path)
    local dir, name = path:match("^(.*)/([^/]+)$")
    if not dir then return path end
    return (ffiUtil.realpath(dir) or dir) .. "/" .. name
end

-- Comprobación de propiedad: devuelve la novela solo si path es EXACTAMENTE el libro que
-- consta en su metadata.json, en una carpeta que es hija directa de la biblioteca.
-- Manga: path es el .cbz de uno de sus capítulos; devuelve también ese capítulo.
function Library.owner(root, path)
    if type(path) ~= "string" then return nil end
    local dir, name = Library.canonical(path):match("^(.*)/([^/]+)$")
    local real_root = ffiUtil.realpath(root)
    if not dir or not real_root or dir:match("^(.*)/[^/]+$") ~= real_root then return nil end
    local entry = load(dir)
    if not entry then return nil end
    if Library.isManga(entry.meta) then
        -- manga: any of its chapter files; also returns that chapter
        for _, chapter in ipairs(entry.meta.chapters) do
            if chapter.file == name then return entry, chapter end
        end
        return nil
    end
    if entry.meta.book == name then return entry end
end

function Library.isSameFile(a, b)
    if not a or not b then return false end
    return (ffiUtil.realpath(a) or a) == (ffiUtil.realpath(b) or b)
end

return Library
