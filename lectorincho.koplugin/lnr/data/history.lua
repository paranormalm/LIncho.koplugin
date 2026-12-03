-- Quita del historial de KOReader SOLO libros generados por el plugin.
local logger = require("logger")
local Library = require("lnr/data/library")

local History = {}

local function guard(fn)
    local ok, err = pcall(fn, require("readhistory"))
    if not ok then logger.warn("LNReader: historial", err) end
end

local function remove(ReadHistory, index)
    ReadHistory:removeItem(ReadHistory.hist[index], index) -- guarda y actualiza "lastfile"
end

-- path debe ser un libro ya verificado por quien llama (puede no existir ya).
function History.remove(path)
    guard(function(ReadHistory)
        local target = Library.canonical(path)
        for i = #ReadHistory.hist, 1, -1 do
            if ReadHistory.hist[i].file == target then remove(ReadHistory, i) end
        end
    end)
end

-- Limpia entradas antiguas (o que quedaron tras un cierre inesperado), salvo el libro abierto.
function History.sweep(root, keep)
    guard(function(ReadHistory)
        keep = keep and Library.canonical(keep)
        for i = #ReadHistory.hist, 1, -1 do
            local file = ReadHistory.hist[i].file
            if file ~= keep and Library.owner(root, file) then remove(ReadHistory, i) end
        end
    end)
end

-- Al cerrar, KOReader cambia la fecha de la PRIMERA entrada dando por hecho que es el libro
-- abierto (y falla si el historial está vacío). Nos aseguramos de que lo sea.
function History.ensureTop(path)
    guard(function(ReadHistory)
        local first = ReadHistory.hist[1]
        if not first or first.file ~= Library.canonical(path) then ReadHistory:addItem(path) end
    end)
end

return History
