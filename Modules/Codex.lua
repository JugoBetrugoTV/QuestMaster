--[[
    QuestMaster - the class codex (2.64.0)
    --------------------------------------
    What a class needs, on one page of the hub (Modules/Hub.lua). As far as it
    can, it asks instead of knowing, because WoW Forever's classes are not the
    Classic ones:

      stats     the order of Modules/Gear.lua's weights, which the player can
                change there; nothing of its own
      talents   the game's trees and points. The tree suggested for a role
                (TREES) is the one starting value of QuestMaster's here, says
                so on the page, and can be changed
      trainers  the nearest class trainer and weapon master (Modules/Townsfolk.lua),
                what that master teaches for the class (WEAPONS)
      spells    what the class trainer's window said at the last visit: names,
                levels and costs come from the game, in its language
      notes     the player's own, per class

    Data: db.char.codex = {spells = {[name|rank] = {...}}, visited = level, tree = {[role] = n}},
    db.global.codex.notes = {[class] = text}. Nothing from RestedXP.
]]

local addonName, QM = ...

QM.Codex = QM.Codex or {}
local C = QM.Codex

-- The tree to begin with, per class and role, in the game's order of the trees
-- (Classic's). A suggestion for levelling, not a build.
C.TREES = {
    WARRIOR = {melee = 2, tank = 3},
    PALADIN = {melee = 3, tank = 2, healer = 1},
    HUNTER = {ranged = 1},
    ROGUE = {melee = 2},
    PRIEST = {caster = 3, healer = 2},
    SHAMAN = {melee = 2, caster = 1, healer = 3},
    MAGE = {caster = 3},
    WARLOCK = {caster = 1},
    DRUID = {caster = 1, melee = 2, tank = 2, healer = 3},
}

-- The weapons a class can learn. Only used to pick from a weapon master's list.
local ALL_MELEE = {"One-Handed Axes", "Two-Handed Axes", "One-Handed Maces", "Two-Handed Maces",
    "One-Handed Swords", "Two-Handed Swords", "Polearms"}
local function Set(...)
    local out = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if type(v) == "table" then for _, name in ipairs(v) do out[name] = true end else out[v] = true end
    end
    return out
end
C.WEAPONS = {
    WARRIOR = Set(ALL_MELEE, "Bows", "Guns", "Crossbows", "Staves", "Fist Weapons", "Daggers", "Thrown"),
    PALADIN = Set(ALL_MELEE),
    HUNTER = Set("One-Handed Axes", "Two-Handed Axes", "One-Handed Swords", "Two-Handed Swords", "Polearms",
        "Staves", "Fist Weapons", "Daggers", "Bows", "Guns", "Crossbows", "Thrown"),
    ROGUE = Set("One-Handed Maces", "One-Handed Swords", "Fist Weapons", "Daggers", "Bows", "Guns", "Crossbows", "Thrown"),
    PRIEST = Set("One-Handed Maces", "Staves", "Daggers"),
    SHAMAN = Set("One-Handed Axes", "Two-Handed Axes", "One-Handed Maces", "Two-Handed Maces", "Staves", "Fist Weapons", "Daggers"),
    MAGE = Set("One-Handed Swords", "Staves", "Daggers"),
    WARLOCK = Set("One-Handed Swords", "Staves", "Daggers"),
    DRUID = Set("One-Handed Maces", "Two-Handed Maces", "Staves", "Fist Weapons", "Daggers"),
}

-- The game's own word for a weapon kind (item class 2), in the client's language
local SUBCLASS = {["One-Handed Axes"] = 0, ["Two-Handed Axes"] = 1, ["Bows"] = 2, ["Guns"] = 3,
    ["One-Handed Maces"] = 4, ["Two-Handed Maces"] = 5, ["Polearms"] = 6, ["One-Handed Swords"] = 7,
    ["Two-Handed Swords"] = 8, ["Staves"] = 10, ["Fist Weapons"] = 13, ["Daggers"] = 15, ["Thrown"] = 16, ["Crossbows"] = 18}

function C.WeaponName(english)
    local sub = SUBCLASS[english]
    local get = (C_Item and C_Item.GetItemSubClassInfo) or GetItemSubClassInfo
    if sub and get then
        local ok, name = pcall(get, 2, sub)
        if ok and type(name) == "string" and name ~= "" then return name end
    end
    return english
end

local function ClassToken()
    if not UnitClass then return "WARRIOR" end
    local _, token = UnitClass("player")
    return token or "WARRIOR"
end

function C:Store()
    local char = QM.db and QM.db.char
    if not char then return {spells = {}, tree = {}} end
    char.codex = char.codex or {}
    char.codex.spells = char.codex.spells or {}
    char.codex.tree = char.codex.tree or {}
    return char.codex
end

-- ============================================================================
-- Stats: the gear weights, biggest first
-- ============================================================================

function C:StatOrder(role, limit)
    local G = QM.Gear
    if not (G and G.Weights and G.STATS) then return {} end
    local weights = G:Weights(role) or {}
    local list = {}
    for _, stat in ipairs(G.STATS) do
        local value = tonumber(weights[stat]) or 0
        if value > 0 then list[#list + 1] = {stat = stat, value = value, order = #list} end
    end
    table.sort(list, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.order < b.order
    end)
    for i = #list, (limit or 8) + 1, -1 do list[i] = nil end
    return list
end

-- ============================================================================
-- Talents
-- ============================================================================

-- {{name =, points =}, ...} as the game says; empty where it has no such trees.
-- GetTalentTabInfo has the name first, or after an ID (Modules/Gear.lua: the points).
function C:Trees()
    local list = {}
    if not (GetNumTalentTabs and GetTalentTabInfo) then return list end
    local okCount, count = pcall(GetNumTalentTabs)
    if not okCount or type(count) ~= "number" then return list end
    for i = 1, count do
        local ok, a, b, c, d, e = pcall(GetTalentTabInfo, i)
        if ok then
            local name = (type(a) == "string" and a) or (type(b) == "string" and b) or nil
            local points = (type(c) == "number" and c) or (type(e) == "number" and e) or 0
            if name then list[#list + 1] = {name = name, points = points} end
        end
    end
    return list
end

-- The tree for a role: the player's pick, else the starting value
function C:SuggestedTree(role, class)
    local pick = self:Store().tree[role]
    if pick then return pick, true end
    local byRole = C.TREES[class or ClassToken()]
    return byRole and byRole[role] or 1, false
end

function C:CycleTree(role)
    local count = #self:Trees()
    if count == 0 then return end
    local now = self:SuggestedTree(role)
    self:Store().tree[role] = now % count + 1
    self:Changed()
end

-- ============================================================================
-- Trainers
-- ============================================================================

function C:Near(key)
    local Town = QM.Townsfolk
    if not (Town and Town.Nearest) then return nil end
    local ok, point, dist = pcall(Town.Nearest, Town, key)
    if not ok or not point then return nil end
    local text = dist and QM.FormatDistance and QM:FormatDistance(dist, true) or nil
    return {name = point.name, distance = text, id = point.id}
end

-- What the weapon master teaches for this class, in the client's words
function C:WeaponSkills(npcId, class)
    local Town = QM.Townsfolk
    local list = {}
    local skills = npcId and Town and Town.WEAPON_MASTERS and Town.WEAPON_MASTERS[npcId]
    local wanted = C.WEAPONS[class or ClassToken()]
    for _, english in ipairs(skills or {}) do
        if not wanted or wanted[english] then list[#list + 1] = C.WeaponName(english) end
    end
    return list
end

function C:GoTo(key)
    local Town = QM.Townsfolk
    return Town and Town.GoToNearest and Town:GoToNearest(key) or false
end

-- ============================================================================
-- Spells: what the class trainer's window said
-- ============================================================================

-- Asked at the trainer, once a list is on screen. What the window's filter hides
-- this time is not forgotten: entries are only added or brought up to date.
function C:ReadTrainer()
    local M = QM.Mentor
    if not (M and M.IsClassTrainer and M:IsClassTrainer()) then return false end
    if not (GetNumTrainerServices and GetTrainerServiceInfo) then return false end
    local okCount, count = pcall(GetNumTrainerServices)
    if not okCount or type(count) ~= "number" then return false end
    local store = self:Store()
    local seen = 0
    for i = 1, count do
        local ok, name, b, c = pcall(GetTrainerServiceInfo, i)
        if ok and type(name) == "string" and name ~= "" then
            -- a number in third place is the modern order (Modules/Mentor.lua)
            local category, rank
            if type(c) == "number" then category = b else category, rank = c, b end
            if category ~= "header" then
                local cost, level = 0, nil
                if GetTrainerServiceCost then
                    local okCost, value = pcall(GetTrainerServiceCost, i)
                    if okCost and type(value) == "number" then cost = value end
                end
                if GetTrainerServiceLevelReq then
                    local okLevel, value = pcall(GetTrainerServiceLevelReq, i)
                    if okLevel and type(value) == "number" then level = value end
                end
                if type(rank) ~= "string" then rank = "" end
                store.spells[name .. "|" .. rank] = {name = name, rank = rank, category = category, cost = cost, level = level}
                seen = seen + 1
            end
        end
    end
    if seen > 0 then
        store.visited = UnitLevel and UnitLevel("player") or store.visited
        self:Changed()
    end
    return seen > 0
end

-- What is still to learn: first what can be had now, then by level
function C:Spells(limit)
    local level = UnitLevel and UnitLevel("player") or 1
    local list = {}
    for _, spell in pairs(self:Store().spells) do
        if spell.category ~= "used" then
            spell.ready = (spell.level or 1) <= level
            list[#list + 1] = spell
        end
    end
    table.sort(list, function(a, b)
        local la, lb = a.level or 1, b.level or 1
        if la ~= lb then return la < lb end
        if a.name ~= b.name then return a.name < b.name end
        return (a.rank or "") < (b.rank or "")
    end)
    local total = #list
    for i = #list, (limit or 30) + 1, -1 do list[i] = nil end
    return list, total
end

function C:KnownAny()
    return next(self:Store().spells) ~= nil
end

-- ============================================================================
-- Notes
-- ============================================================================

function C:Note(class)
    local global = QM.db and QM.db.global
    local notes = global and global.codex and global.codex.notes
    return notes and notes[class or ClassToken()] or ""
end

function C:SetNote(text, class)
    local global = QM.db and QM.db.global
    if not global then return end
    global.codex = global.codex or {}
    global.codex.notes = global.codex.notes or {}
    if text == "" then text = nil end
    global.codex.notes[class or ClassToken()] = text
end

function C:Changed()
    if QM.Hub and QM.Hub.page == "codex" and QM.Hub.IsShown and QM.Hub:IsShown() then QM.Hub:Refresh() end
end

if CreateFrame then
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("TRAINER_SHOW")
    frame:RegisterEvent("TRAINER_UPDATE")
    frame:SetScript("OnEvent", function() pcall(C.ReadTrainer, C) end)
end
