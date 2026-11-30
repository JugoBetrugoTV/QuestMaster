--[[
    QuestMaster - every character of the account (2.88.0)
    ------------------------------------------------------
    The idea from Polestar (fitzforge/polestar, its Characters page); the code is
    QuestMaster's own.

    Each character keeps a small snapshot of itself for the others to read
    (db.global.characters["Name - Realm"]): class, race, level, how far into it,
    rested XP, gold, where it was, when it was last played. Written while it
    plays (a level, money, XP, a zone, the logout) - only on this computer, in
    QuestMaster's saved variables.

    "Show my characters" (Settings > Statistics): one line each, the one played
    now first, then by last played.

    Settings > Statistics, card "My characters" (characters.enabled: off keeps
    nothing new; "Forget them" empties the list).
    Nothing here has been seen in a game client.
]]

local addonName, QM = ...
local L = QM.L

local C = {}
QM.Characters = C

local function Now() return (time and time()) or 0 end

function C:IsOn()
    local c = QM.db and QM.db.profile and QM.db.profile.characters
    return not (c and c.enabled == false)
end

function C:Store()
    local g = QM.db and QM.db.global
    if not g then self.memory = self.memory or {} return self.memory end
    g.characters = g.characters or {}
    return g.characters
end

function C:Key()
    local name = UnitName and UnitName("player")
    local realm = GetRealmName and GetRealmName()
    if type(name) ~= "string" or name == "" then return nil end
    return name .. " - " .. tostring(realm or "?")
end

-- This character now
function C:Snapshot()
    local _, class = nil, nil
    if UnitClass then _, class = UnitClass("player") end
    local _, race = nil, nil
    if UnitRace then _, race = UnitRace("player") end
    local xp, xpMax = UnitXP and UnitXP("player") or 0, UnitXPMax and UnitXPMax("player") or 0
    local rested = GetXPExhaustion and GetXPExhaustion() or 0
    local zone = (GetRealZoneText and GetRealZoneText()) or (GetZoneText and GetZoneText()) or nil
    return {
        class = class, race = race, faction = UnitFactionGroup and UnitFactionGroup("player") or nil,
        level = UnitLevel and UnitLevel("player") or nil, xp = tonumber(xp) or 0, xpMax = tonumber(xpMax) or 0,
        rested = tonumber(rested) or 0, money = GetMoney and GetMoney() or 0, zone = zone, seen = Now(),
    }
end

function C:Save()
    if not self:IsOn() then return false end
    local key = self:Key()
    if not key then return false end
    self:Store()[key] = self:Snapshot()
    return true
end

function C:Forget()
    local g = QM.db and QM.db.global
    if g then g.characters = {} else self.memory = {} end
end

-- The list: the one played now first, then the last played
function C:List()
    local now = self:Key()
    local list = {}
    for key, snap in pairs(self:Store()) do list[#list + 1] = {key = key, snap = snap, current = key == now} end
    table.sort(list, function(a, b)
        if a.current ~= b.current then return a.current end
        return (a.snap.seen or 0) > (b.snap.seen or 0)
    end)
    return list
end

local function Gold(copper)
    copper = tonumber(copper) or 0
    return string.format("%dg %ds", math.floor(copper / 10000), math.floor(copper / 100) % 100)
end
C.Gold = Gold

local function Ago(seconds)
    seconds = math.max(0, tonumber(seconds) or 0)
    if seconds < 3600 then return string.format(L["CHARS_MINUTES_AGO"], math.floor(seconds / 60)) end
    if seconds < 86400 then return string.format(L["CHARS_HOURS_AGO"], math.floor(seconds / 3600)) end
    return string.format(L["CHARS_DAYS_AGO"], math.floor(seconds / 86400))
end
C.Ago = Ago

function C:Line(entry, now)
    local s = entry.snap
    local colour = _G.RAID_CLASS_COLORS and s.class and _G.RAID_CLASS_COLORS[s.class]
    local hex = colour and colour.colorStr or "ffffffff"
    local into = (s.xpMax and s.xpMax > 0) and math.floor(s.xp / s.xpMax * 100) or 0
    local rested = (s.xpMax and s.xpMax > 0) and math.floor((s.rested or 0) / s.xpMax * 100) or 0
    local when = entry.current and L["CHARS_NOW"] or Ago((now or Now()) - (s.seen or 0))
    return string.format("|c%s%s|r  %s %d (%d%%)  %s %d%%  %s  %s  |cFFAAAAAA%s|r",
        hex, entry.key, L["CHARS_LEVEL"], s.level or 0, into, L["CHARS_RESTED"], rested, Gold(s.money),
        tostring(s.zone or "?"), when)
end

function C:PrintList()
    self:Save()
    local list = self:List()
    if #list == 0 then print(L["CHARS_NONE"]) return end
    local now, total = Now(), 0
    for _, entry in ipairs(list) do
        print(self:Line(entry, now))
        total = total + (tonumber(entry.snap.money) or 0)
    end
    print(string.format(L["CHARS_TOTAL_GOLD"], Gold(total)))
end

function C:Show()
    if QM.ShowReport then QM.ShowReport("CHARS_TITLE", function() C:PrintList() end) else self:PrintList() end
end

function C:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "PLAYER_MONEY", "ZONE_CHANGED_NEW_AREA",
            "PLAYER_LOGOUT", "PLAYER_UPDATE_RESTING"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    -- (XP changes often: kept at the other moments and the logout)
    frame:SetScript("OnEvent", function() pcall(C.Save, C) end)
    self.frame = frame
end

C:Initialize()
