-- Spanish manga sites on the MangaThemesia theme (shared code: sources/mangathemesia.lua).
-- One line per site. Never change an id: it names the saved manga.
local Themesia = require("sources/mangathemesia")

local SITES = {
    { id = "asialotus", name = "Asia Lotus", site = "https://asialotuss.com" },
    { id = "bymichiscan", name = "ByMichi Scan", site = "https://bymichiby.com" },
    { id = "cerberusseries", name = "Cerberus Series", site = "https://legionscans.com/wp" },
    { id = "nekoscans", name = "Neko Scans", site = "https://nekoproject.org" },
    { id = "rakuentranslations", name = "Rakuen Translations", site = "https://rakuentranslations.com" },
    { id = "uchuujinprojects", name = "Uchuujin Projects", site = "https://uchuujinmangas.com" },
    { id = "undertranslations", name = "Under Translations", site = "https://undertranslations.com" },
}

local out = {}
for i, opts in ipairs(SITES) do out[i] = Themesia.new(opts) end
return out
