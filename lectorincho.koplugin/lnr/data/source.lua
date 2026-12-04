--[[
Contrato de una fuente. Cada módulo de sources/ devuelve una tabla así:

  id    string  obligatorio. Solo letras, números, "_" y "-". No cambiarlo nunca:
                identifica las novelas ya guardadas.
  name  string  obligatorio. Nombre visible.
  lang  string  obligatorio. Código de idioma ("es", "en"); va dentro del EPUB.
  kind  string  opcional: "novel" (por defecto) o "manga". Se guarda en metadata.json.
  markdown bool opcional: el texto de los capítulos viene en Markdown (SkyNovels).

  popularNovels(page)      -> { {name, path, cover?}, ... }
  searchNovels(term, page) -> { {name, path, cover?}, ... }
  parseNovel(path)         -> { id?, path?, name?, author?, status?, summary?, cover?,
                                genres? (string o lista), chapters? = { {name?, path, volume?, group?, number?, date?}, ... } }
                              date: opcional, fecha de subida (texto o número; ver lnr/data/dates).
                              group/number: opcionales (manga); grupo de traducción y número,
                              para el filtro de grupos (lnr/data/groups).
                              volume: texto opcional; capítulos seguidos con el mismo volume
                              forman un volumen (los libros no lo parten si cabe).
  latestChapters(path)     opcional, -> { {name?, path, ...}, ... }: solo los últimos capítulos
                              que muestra la página de la serie (como chapters de parseNovel,
                              del más antiguo al más nuevo), con 1 petición. Se usa para
                              "¿hay nuevos?" (revisión de la biblioteca, Continuar, Siguiente).
                              Sin ella se usa parseNovel. Lista vacía = fallo.
  parseChapter(path)       -> string: texto plano (cada salto de línea es un párrafo)
                              o HTML sencillo
                              manga: lista { url, ... } con las imágenes de las páginas
                              en orden (URL absolutas). Cada capítulo se guarda como un .cbz.

  chapterId(path)  opcional: devuelve el identificador estable de un capítulo a partir de
                   su path, sin usar la red. Úsalo si el path puede cambiar (p. ej. lleva
                   el título). Sin él, el capítulo se identifica por su path.

  site     string opcional: dirección por defecto ("https://sitio.com", sin "/" final).
           Si está, el usuario puede cambiarla en Ajustes > Fuentes: la fuente debe leer
           su dirección con Sites.base(id, site) (lnr/data/sites) en cada llamada,
           y guardar paths relativos al sitio (nunca la dirección completa).

  image_headers  tabla opcional con cabeceras para descargar portadas y páginas (p. ej. Referer),
                 o una función que la devuelve (si depende de la dirección actual)
  fetchChapterFile(path, dest)  opcional, solo manga: escribe el .cbz del capítulo en dest
                 (true, o nil, "mensaje"); si está, se usa en lugar de parseChapter (Rakuyomi).
  rakuyomi       true en las fuentes del puente con Rakuyomi (sources/rakuyomi).
  suwayomi       true en las fuentes de un servidor Suwayomi (sources/suwayomi).
  account        texto opcional: la fuente tiene cuenta (AO3: "ao3"); Ajustes muestra "Cuenta".

  delay          número opcional: segundos de espera antes de cada capítulo (0.3);
                 en manga también el mínimo entre dos imágenes

Reglas:
  * page empieza en 1; una lista vacía significa "no hay más".
  * Ante un fallo: devolver nil, "mensaje". Un fallo de red o HTTP debe llevar el texto
    de lnr/data/http ("Error de red…", "HTTP 404"); cualquier otro fallo se muestra como
    "el sitio cambió" (ver lnr/data/health).
  * Si el fallo es de una novela concreta y no del sitio (p. ej. sus capítulos están en
    otra web), devolver nil, "mensaje", true: se muestra tal cual.
  * path es opaco para el plugin, pero estable y único (capítulos: único en su novela).
  * cover es una URL absoluta o "". id por defecto es path.
  * Se ejecutan en un subproceso: sin interfaz ni estado que deba conservarse.

El resto del plugin solo ve las fuentes envueltas por Source.wrap, que valida y
normaliza todo: los campos de texto siempre son strings y las listas siempre tablas.
]]

local Health = require("lnr/data/health")
local Sites = require("lnr/data/sites")
local Text = require("lnr/data/text")
local Dates = require("lnr/data/dates")

local str, list = Text.str, Text.list

local Source = {}

local function call(fn, ...)
    local result, err, notice = fn(...)
    if not result then
        err = err or "La fuente no devolvió datos"
        if notice then err = Health.NOTICE .. tostring(err) end
        return nil, err
    end
    return result
end

local function novelItems(result)
    if type(result) ~= "table" then return nil, "La fuente devolvió una lista no válida" end
    local out = {}
    for _, item in ipairs(result) do
        if type(item) == "table" and str(item.path) ~= "" then
            out[#out + 1] = {
                name = str(item.name) ~= "" and str(item.name) or "Sin título",
                path = str(item.path),
                cover = str(item.cover),
            }
        end
    end
    return out
end

local function chapterItems(result, chapterId)
    local out, seen = {}, {}
    for _, ch in ipairs(list(result)) do
        local path = type(ch) == "table" and str(ch.path) or ""
        local id = path ~= "" and chapterId and str(chapterId(path)) or ""
        local key = id ~= "" and ("id:" .. id) or path
        if path ~= "" and not seen[key] then
            seen[key] = true
            local name = str(ch.name)
            out[#out + 1] = {
                name = name ~= "" and name or ("Capítulo " .. (#out + 1)),
                path = path,
                id = id ~= "" and id or nil,
                volume = str(ch.volume) ~= "" and str(ch.volume) or nil,
                group = str(ch.group) ~= "" and str(ch.group) or nil, -- translation group (manga)
                number = tonumber(ch.number), -- chapter number, for one-per-number (lnr/data/groups)
                date = Dates.parse(ch.date), -- upload date, seconds (lnr/data/dates)
            }
        end
    end
    return out
end

local function genreText(genres)
    if type(genres) ~= "table" then return str(genres) end
    local out = {}
    for _, genre in ipairs(genres) do
        if str(genre) ~= "" then out[#out + 1] = str(genre) end
    end
    return table.concat(out, ", ")
end

local function novelDetails(result, requested_path, chapterId)
    if type(result) ~= "table" then return nil, "La fuente devolvió una novela no válida" end
    local path = str(result.path) ~= "" and str(result.path) or str(requested_path)
    local id = str(result.id) ~= "" and str(result.id) or path
    if id == "" then return nil, "La novela no tiene identificador" end
    return {
        id = id,
        path = path,
        name = str(result.name),
        author = str(result.author),
        status = str(result.status),
        summary = str(result.summary),
        cover = str(result.cover),
        genres = genreText(result.genres),
        chapters = chapterItems(result.chapters, chapterId),
    }
end

-- Devuelve la fuente validada, o nil y el motivo del rechazo.
function Source.wrap(impl)
    if type(impl) ~= "table" then return nil, "el módulo no devuelve una tabla" end
    if type(impl.id) ~= "string" or not impl.id:match("^[%w_%-]+$") then return nil, "id no válido" end
    for _, field in ipairs{ "name", "lang" } do
        if type(impl[field]) ~= "string" or impl[field] == "" then return nil, "falta " .. field end
    end
    for _, method in ipairs{ "popularNovels", "searchNovels", "parseNovel", "parseChapter" } do
        if type(impl[method]) ~= "function" then return nil, "falta la función " .. method end
    end

    local chapterId = type(impl.chapterId) == "function" and impl.chapterId or nil
    local kind = impl.kind == "manga" and "manga" or "novel"

    local site = type(impl.site) == "string" and impl.site ~= "" and impl.site or nil
    local headers = impl.image_headers

    return setmetatable({
        id = impl.id,
        site = site,
        -- Current address (nil if the source has no editable address).
        address = function() return site and Sites.base(impl.id, site) end,
        chapterId = chapterId,
        name = impl.name,
        lang = impl.lang,
        markdown = impl.markdown == true or nil, -- chapter text in Markdown (SkyNovels)
        kind = kind,
        delay = type(impl.delay) == "number" and impl.delay or 0.3,
        rakuyomi = impl.rakuyomi == true or nil,
        suwayomi = impl.suwayomi == true or nil,
        account = type(impl.account) == "string" and impl.account or nil,
        fetchChapterFile = kind == "manga" and type(impl.fetchChapterFile) == "function" and function(path, dest)
            local ok, err = call(impl.fetchChapterFile, path, dest)
            if not ok then return nil, err end
            return true
        end or nil,

        popularNovels = function(page)
            local result, err = call(impl.popularNovels, page)
            if not result then return nil, err end
            return novelItems(result)
        end,
        searchNovels = function(term, page)
            local result, err = call(impl.searchNovels, term, page)
            if not result then return nil, err end
            return novelItems(result)
        end,
        parseNovel = function(path)
            local result, err = call(impl.parseNovel, path)
            if not result then return nil, err end
            return novelDetails(result, path, chapterId)
        end,
        -- optional: the latest chapters only (quick check), or nil when the source has none
        latestChapters = type(impl.latestChapters) == "function" and function(path)
            local result, err = call(impl.latestChapters, path)
            if not result then return nil, err end
            local chapters = chapterItems(result, chapterId)
            if #chapters == 0 then return nil, "La fuente no devolvió capítulos" end
            return chapters
        end or nil,
        parseChapter = function(path)
            local result, err = call(impl.parseChapter, path)
            if not result then return nil, err end
            if kind == "manga" then
                local pages = {}
                for _, url in ipairs(list(result)) do
                    if str(url):match("^https?://") then pages[#pages + 1] = str(url) end
                end
                if #pages == 0 then return nil, "El capítulo vino vacío" end
                return pages
            end
            if type(result) ~= "string" or result == "" then return nil, "El capítulo vino vacío" end
            return result
        end,
    }, { __index = function(_t, key)
        if key ~= "image_headers" then return nil end
        local value = headers
        if type(value) == "function" then value = value() end
        return type(value) == "table" and value or nil
    end })
end

return Source
