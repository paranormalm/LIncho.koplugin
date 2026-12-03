-- Spanish manga sites on the Madara theme (shared code: sources/madara.lua).
-- One line per site. Never change an id: it names the saved manga.
-- sub: folder of the manga pages when not "manga"; archive: list from the plain archive (custom look).
local Madara = require("sources/madara")

local SITES = {
    { id = "dragontranslation", name = "Dragon Translation", site = "https://dragontranslation.org", archive = true },
    { id = "houseofotakus", name = "House of Otakus", site = "https://houseofotakusv2.xyz" },
    { id = "inmortalscan", name = "Inmortal Scan", site = "https://scan-inmortal.com", sub = "mg" },
    { id = "inventariooculto", name = "Inventario Oculto", site = "https://inventariooculto.com" },
    { id = "kazokuden", name = "Kazokuden", site = "https://www.kazokuden.com" },
    { id = "marmota", name = "Marmota", site = "https://marmota.me", sub = "comic" },
    { id = "ragnarokscanlation", name = "Ragnarok Scanlation", site = "https://ragnarokscanlation.org", sub = "series" },
    { id = "taurusfansub", name = "Taurus Fansub", site = "https://lectortaurus.com" },
    { id = "yurionline", name = "Yuri Online", site = "https://yuri-online.com" },
}

local out = {}
for i, opts in ipairs(SITES) do out[i] = Madara.new(opts) end
return out
