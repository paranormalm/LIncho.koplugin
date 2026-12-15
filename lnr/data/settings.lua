-- Plugin settings: library location, post-read behavior, history hiding.
local _ = require("gettext")

local Settings = {}

local AFTER_READ = {
    { "off", _("No borrar") },
    { "ask", _("Preguntar al terminar el libro") },
    { "auto", _("Borrar automáticamente al terminar") },
}
Settings.AFTER_READ = AFTER_READ

function Settings.libraryDir(plugin)
    return plugin.settings:readSetting("library_dir")
        or plugin.settings:readSetting("download_dir") -- ajuste de la versión anterior
        or require("lnr/data/migrate").dataDir()
end

-- Books are always EPUB (0.85.0): TXT/HTML lost the chapter list (no read marks or last chapter).
-- An old saved "format" value is ignored; old .txt/.html books turn into EPUB on their next rebuild.
function Settings.format(_plugin)
    return "epub"
end

function Settings.afterRead(plugin)
    return plugin.settings:readSetting("after_read") or "off"
end

-- Free space (MB) a manga download should leave on the Kindle; below it we ask first. 0 = off.
Settings.MIN_FREE = { 0, 200, 500, 1000 }
function Settings.minFree(plugin)
    return tonumber(plugin.settings:readSetting("min_free")) or 200
end

-- Manga storage limit (GB): after a manga download, the oldest READ chapters are deleted
-- until the manga folders fit. 0 = off (the default).
Settings.MANGA_CAP = { 0, 1, 2, 4 }
function Settings.mangaCap(plugin)
    return tonumber(plugin.settings:readSetting("manga_cap")) or 0
end

-- Manga: chapters after the open one kept downloaded while reading (0 = off, the default).
Settings.PRELOAD_MAX = 10
function Settings.preloadManga(plugin)
    local n = math.floor(tonumber(plugin.settings:readSetting("preload_manga")) or 0)
    return math.max(0, math.min(Settings.PRELOAD_MAX, n))
end

-- "Leer" on Info with nothing downloaded: chapters to download before opening (0 = ask, old menu).
-- Separate for novels (default 10) and manga (default 1: big, slow chapters).
Settings.READ_CHAPTERS = { 1, 3, 5, 10, 20, 0 }
function Settings.readChapters(plugin, manga)
    local n = tonumber(plugin.settings:readSetting(manga and "read_chapters_manga" or "read_chapters"))
    return n or (manga and 1 or 10)
end

-- Chapters are always marked read on close, from the reading position (0.87.0: the on/off was
-- removed; off stopped "eliminar leídos", delete-after-reading and the manga limit from freeing space).
-- An old saved mark_read = false is ignored.
function Settings.marksRead(_plugin)
    return true
end

-- Manga: store big WebP pages as screen-sized JPGs while downloading (off by default).
function Settings.shrinksPages(plugin)
    return plugin.settings:readSetting("shrink_pages") == true
end

-- Manga: tall strips open in continuous view on a chapter's first open (on by default).
function Settings.scrollsStrips(plugin)
    return plugin.settings:readSetting("tall_scroll") ~= false
end

-- Manga: turning past a chapter's last page opens the next chapter (on by default).
function Settings.autoNextManga(plugin)
    return plugin.settings:readSetting("auto_next_manga") ~= false
end

-- Closing a book opened from LectorIncho goes back to its screen, not the file browser (on by default).
function Settings.returnsToApp(plugin)
    return plugin.settings:readSetting("return_to_app") ~= false
end

-- Covers on LectorIncho screens (on by default). Off: no list covers downloaded, none drawn.
-- The book's own cover (inside the file) is kept either way.
Settings.covers_on = true -- current value, set in main.lua init and by the App toggle
function Settings.loadsCovers(plugin)
    return plugin.settings:readSetting("load_covers") ~= false
end

-- Novels: pictures in new chapter downloads (on by default). Off: pictures are skipped; ones already
-- saved stay, and "Bajar imágenes que faltan" still gets them by hand. Manga is not affected.
function Settings.novelPictures(plugin)
    return plugin.settings:readSetting("novel_pictures") ~= false
end

-- "Limpiar texto del sitio" (novelas, apagado por defecto): al armar el libro se saltan las
-- líneas cortas que empiezan por una de estas frases (lista editable, clean_phrases). Las que acaban
-- en ":" o "..." quitan el párrafo aunque sea largo (Text.junkFilter).
Settings.CLEAN_PHRASES = {
    "Léelo en", "Lee este capítulo en", "Lee esta novela en", "Lee la novela en", "Lee más capítulos en",
    "Lee los capítulos en", "Para leer más capítulos", "Si te gusta esta novela", "Únete a nuestro Discord",
    "Únete al Discord", "Únete a nuestro servidor", "Discord:", "Síguenos en", "Apóyanos en", "Apóyame en",
    "Patreon:", "Ko-fi:", "Traducido por", "Traducción:", "Visita nuestra web", "Visítanos en",
    "Esta traducción pertenece a", "NOVA:", "N/T:", "Nota del traductor:", "Nota del editor:",
}

function Settings.cleansText(plugin)
    return plugin.settings:readSetting("clean_text") == true
end

function Settings.cleanPhrases(plugin)
    local list = plugin.settings:readSetting("clean_phrases")
    return type(list) == "table" and list or Settings.CLEAN_PHRASES
end

function Settings.hidesHistory(plugin)
    return plugin.settings:readSetting("hide_history") == true
end

-- Opción A: al tocar un libro en el historial KOReader, abrir pantalla de Info en lugar del lector.
-- Desactivado por defecto.
function Settings.openInInfoShortcut(plugin)
    return plugin.settings:readSetting("open_in_info_shortcut") == true
end

return Settings
