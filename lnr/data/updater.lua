-- Actualización del plugin desde GitHub Releases. Sin pantallas.
-- latest() y download() usan la red: llamarlas dentro de Download.fetch (subproceso).
local lfs = require("libs/libkoreader-lfs")
local util = require("util")

local Http = require("lnr/data/http")
local Library = require("lnr/data/library")

local Updater = {}

Updater.API = "https://api.github.com/repos/paranormalm/LIncho.koplugin/releases/latest"
Updater.PAGE = "https://github.com/paranormalm/LIncho.koplugin/releases/latest"
Updater.DOWNLOAD = "https://github.com/paranormalm/LIncho.koplugin/releases/download/"
Updater.ASSET = "lectorincho.koplugin.zip"
Updater.FOLDER = "lectorincho.koplugin"
local MAX_BYTES = 10 * 1024 * 1024
-- Archivos sin los que KOReader no podría cargar el plugin nuevo.
local REQUIRED = { "_meta.lua", "main.lua", "lnr/version.lua" }

local function parts(v)
    local t = {}
    for n in tostring(v or ""):gmatch("%d+") do t[#t + 1] = tonumber(n) end
    return t
end

-- ¿remote ("v0.17.0") es más nueva que current ("0.16.0")?
function Updater.isNewer(remote, current)
    local a, b = parts(remote), parts(current)
    for i = 1, math.max(#a, #b) do
        local x, y = a[i] or 0, b[i] or 0
        if x ~= y then return x > y end
    end
    return false
end

-- Plan B sin la API (que solo permite 60 consultas por hora por conexión): la página
-- /releases/latest redirige a /releases/tag/vX.Y.Z y el zip está en una dirección fija.
-- No trae las notas ni el tamaño.
function Updater.fromPage()
    local location, err = Http.location(Updater.PAGE)
    if not location then return nil, err end
    local tag = location:match("/releases/tag/([^/?#]+)")
    local version = tag and tag:match("%d+%.%d+%.%d+")
    if not version then return nil, "Todavía no hay versiones publicadas." end
    return { version = version, notes = "", url = Updater.DOWNLOAD .. tag .. "/" .. Updater.ASSET }
end

-- Devuelve { version, notes, url, size } o nil y un mensaje.
function Updater.latest()
    local data, err = Http.getJSON(Updater.API)
    if not data then
        if tostring(err):find("404", 1, true) then return nil, "Todavía no hay versiones publicadas." end
        local release = Updater.fromPage()
        if release then return release end
        if tostring(err):find("HTTP 403", 1, true) or tostring(err):find("HTTP 429", 1, true) then
            return nil, "GitHub limita las consultas desde tu conexión. Prueba de nuevo en una hora."
        end
        return nil, err
    end
    local version = tostring(data.tag_name or ""):match("%d+%.%d+%.%d+")
    if not version then return nil, "La última versión publicada no tiene número." end
    for _, asset in ipairs(type(data.assets) == "table" and data.assets or {}) do
        if asset.name == Updater.ASSET and asset.browser_download_url then
            return { version = version, notes = tostring(data.body or ""),
                url = asset.browser_download_url, size = tonumber(asset.size) }
        end
    end
    return nil, "La versión " .. version .. " no tiene " .. Updater.ASSET .. "."
end

-- Descarga el zip a zip_path. Devuelve su tamaño o nil y un mensaje.
function Updater.download(release, zip_path)
    local data, err = Http.download(release.url, MAX_BYTES)
    if not data then return nil, err end
    if release.size and #data ~= release.size then return nil, "Descarga incompleta." end
    local ok, werr = Library.writeFile(zip_path, data)
    if not ok then return nil, werr end
    return #data
end

local function isDir(p) return lfs.attributes(p, "mode") == "directory" end

local function purge(dir)
    if not isDir(dir) then return end
    for name in lfs.dir(dir) do
        if name ~= "." and name ~= ".." then
            local p = dir .. "/" .. name
            if isDir(p) then purge(p) else os.remove(p) end
        end
    end
    lfs.rmdir(dir)
end

-- Desempaqueta en <plugin>.new, comprueba y cambia carpetas. La anterior queda en <plugin>.old.
-- Ninguna de las dos termina en .koplugin, así que KOReader no las carga.
-- Si algo falla, la carpeta actual no se toca. Devuelve true o nil y un mensaje.
function Updater.install(zip_path, plugin_dir, version)
    plugin_dir = plugin_dir:gsub("/+$", "")
    local new, old = plugin_dir .. ".new", plugin_dir .. ".old"
    local function fail(msg) purge(new); return nil, msg end
    purge(new)

    local ok, Archiver = pcall(require, "ffi/archiver")
    if not ok or not Archiver then return nil, "Este KOReader no puede abrir archivos zip." end
    local arc = Archiver.Reader:new()
    if not arc:open(zip_path) then return nil, "El zip descargado está dañado." end

    local files, prefix = {}, Updater.FOLDER .. "/"
    for entry in arc:iterate() do
        if entry.path:sub(1, #prefix) == prefix and entry.mode == "file" then
            local rest = entry.path:sub(#prefix + 1)
            if rest:find("..", 1, true) or rest:sub(1, 1) == "/" then
                arc:close()
                return fail("El zip tiene rutas no válidas.")
            end
            files[#files + 1] = { entry.path, rest }
        end
    end
    if #files == 0 then arc:close(); return fail("El zip no contiene el plugin.") end

    util.makePath(new)
    for _, f in ipairs(files) do
        local dest = new .. "/" .. f[2]
        util.makePath(dest:match("^(.*)/"))
        if not arc:extractToPath(f[1], dest) then
            arc:close()
            return fail("No se pudo desempaquetar " .. f[2] .. ".")
        end
    end
    arc:close()

    for _, name in ipairs(REQUIRED) do
        if lfs.attributes(new .. "/" .. name, "mode") ~= "file" then return fail("Falta " .. name .. " en el zip.") end
    end
    local chunk = loadfile(new .. "/lnr/version.lua")
    local got = chunk and select(2, pcall(chunk))
    if got ~= version then return fail("El zip es de otra versión (" .. tostring(got) .. ").") end

    purge(old)
    if not os.rename(plugin_dir, old) then return fail("No se pudo apartar la versión actual.") end
    if not os.rename(new, plugin_dir) then
        os.rename(old, plugin_dir)
        return fail("No se pudo poner la versión nueva.")
    end
    os.remove(zip_path)
    return true
end

return Updater
