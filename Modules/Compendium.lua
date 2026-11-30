--[[
    QuestMaster Compendium (3.1.0)
    ------------------------------
    Every story this character has heard, to read and hear again: the places
    (Modules\Places.lua), the books, letters and plaques (Modules\Readables.lua)
    and the bosses (Modules\Bosses.lua). Only what was heard or read - nothing
    of a place not yet discovered or a boss not yet met is given away.

    Where it shows: the hub window (Modules\Hub.lua), section "Stories", a page
    for each kind with how much of it was heard; a story opens on the dialogue
    window's parchment (Modules\Dialogue.lua, D:ShowStory) - also when the
    dialogue window itself is off - with "Hear it again".

    What was heard is the three modules' (db.char.placesHeard, readablesRead,
    bossesHeard); the compendium keeps a copy of it (db.char.compendium), so
    "Forget the heard stories" (which makes them play again when discovered)
    does not empty it. The stories come from the packs, which load themselves
    when asked; without a pack its page says so.
]]

local addonName, QM = ...
local L = QM.L

local C = {}
QM.Compendium = C

C.KINDS = {"places", "books", "bosses"}
C.MODULE = {places = "Places", books = "Readables", bosses = "Bosses"}
C.ICON = {places = "zone", books = "svc_book", bosses = "dungeon"}

local function Module(kind) return QM[C.MODULE[kind] or ""] end

-- The module's own record of what was heard
local function HeardOf(kind)
    local M = Module(kind)
    if not M then return {} end
    local fn = kind == "books" and M.ReadBooks or M.Heard
    local ok, t = pcall(fn, M)
    return ok and type(t) == "table" and t or {}
end

-- The copy kept here (per character)
function C:Store(kind)
    local char = QM.db and QM.db.char
    if not char then
        self.memory = self.memory or {}
        self.memory[kind] = self.memory[kind] or {}
        return self.memory[kind]
    end
    char.compendium = char.compendium or {}
    char.compendium[kind] = char.compendium[kind] or {}
    return char.compendium[kind]
end

-- What the module has heard into the copy (before it is forgotten, and whenever the page is drawn)
function C:Keep(kind)
    local store = self:Store(kind)
    local n = 0
    for key, yes in pairs(HeardOf(kind)) do
        if yes and not store[key] then store[key] = true; n = n + 1 end
    end
    return n
end

-- Everything heard of a kind: the module's record and the copy
function C:Heard(kind)
    self:Keep(kind)
    return self:Store(kind)
end

-- The pack of a kind is there (loading it when it is not yet)
function C:HasPack(kind)
    local M = Module(kind)
    if not (M and M.LoadPack) then return false end
    local ok, loaded = pcall(M.LoadPack, M)
    return ok and loaded and true or false
end

-- By where (a zone with its areas, a dungeon with its bosses), the place itself first, then by name
local function Sorted(list)
    table.sort(list, function(a, b)
        local ga, gb = tostring(a.group or a.sub or ""), tostring(b.group or b.sub or "")
        if ga ~= gb then return ga < gb end
        if (a.order or 1) ~= (b.order or 1) then return (a.order or 1) < (b.order or 1) end
        return tostring(a.title or "") < tostring(b.title or "")
    end)
    return list
end

-- A place's heard-key: "1436" (a zone) or "1436/jangolode mine" (an area)
function C.PlaceOf(heardKey)
    local map, key = tostring(heardKey):match("^(%d+)/(.+)$")
    if map then return tonumber(map), key end
    return tonumber(heardKey), nil
end

-- A boss's heard-key: "36:edwin vancleef"
function C.BossOf(heardKey)
    local map, key = tostring(heardKey):match("^(%d+):(.+)$")
    return tonumber(map), key
end

-- A book's text: its pages' words, as the narrator says them
function C:BookText(book)
    local R = QM.Readables
    local data = R and R.Data and R:Data()
    local parts = {}
    for _, id in ipairs(book and book.pages or {}) do
        local page = data and data.pages and data.pages[id]
        local text = page and page.text
        if type(text) == "string" and text ~= "" then
            if R.SaidTokens then text = R.SaidTokens(text) end
            parts[#parts + 1] = (text:gsub("%$[Bb]", "\n"))
        end
    end
    return table.concat(parts, "\n\n")
end

-- What was heard of a kind: {kind, title, sub, text, icon, paper, play}, sorted; nil without the pack
function C:Entries(kind)
    if not self:HasPack(kind) then return nil end
    local list = {}
    if kind == "places" then
        local P = QM.Places
        for heardKey, yes in pairs(self:Heard(kind)) do
            local map, key = C.PlaceOf(heardKey)
            if yes and map then
                local name, text = P:Text(map, key)
                if text then
                    local zone = key and P:Text(map) or nil
                    list[#list + 1] = {kind = kind, title = name or tostring(key or map), sub = zone or L["COMPENDIUM_ZONE"],
                        group = zone or name, order = key and 1 or 0, text = text, icon = C.ICON.places,
                        play = function() return P:Read(map, key, true) end}
                end
            end
        end
    elseif kind == "books" then
        local R = QM.Readables
        local data = R:Data()
        for bookId, yes in pairs(self:Heard(kind)) do
            local book = yes and data and data.books and data.books[bookId]
            if book then
                local first = book.pages and book.pages[1]
                list[#list + 1] = {kind = kind, title = book.title or "?",
                    sub = string.format(L["COMPENDIUM_PAGES"], #(book.pages or {})),
                    text = self:BookText(book), icon = C.ICON.books, paper = "book",
                    play = function() return first and R:ReadFrom(first, book.title) or false end}
            end
        end
    elseif kind == "bosses" then
        local B = QM.Bosses
        for heardKey, yes in pairs(self:Heard(kind)) do
            local map, key = C.BossOf(heardKey)
            local text = yes and map and B:Text(map, key)
            if text then
                list[#list + 1] = {kind = kind, title = B:Name(map, key) or key, sub = B:PlaceName(map) or "",
                    text = text, icon = C.ICON.bosses,
                    play = function() return B:Tell(map, key, true) end}
            end
        end
    end
    return Sorted(list)
end

-- How many of a kind there are in its pack: zones and areas, books, bosses
function C:Total(kind)
    if not self:HasPack(kind) then return 0 end
    local n = 0
    if kind == "places" then
        local pack = QM.Places:Pack()
        for _ in pairs(pack and pack.zones or {}) do n = n + 1 end
        for _, areas in pairs(pack and pack.areas or {}) do for _ in pairs(areas) do n = n + 1 end end
    elseif kind == "books" then
        local data = QM.Readables:Data()
        for _ in pairs(data and data.books or {}) do n = n + 1 end
    elseif kind == "bosses" then
        local data = QM.Bosses:Data()
        for _, bosses in pairs(data and data.maps or {}) do n = n + #bosses end
    end
    return n
end

-- A story on the dialogue window's parchment
function C:Open(entry)
    local D = QM.Dialogue
    if not (entry and D and D.ShowStory) then return false end
    return D:ShowStory(entry)
end
