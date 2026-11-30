--[[
    QuestMaster - the bosses' stories read aloud (2.92.0)
    -----------------------------------------------------
    A dungeon's or raid's boss defeated: its story is read, once per character.
    A world boss (Kazzak, Azuregos, the dragons of Nightmare...) starts no
    encounter: it is watched once targeted or seen on a nameplate, and its story
    read when it dies. The voices, the stories and the boss tables are in the
    optional pack QuestMaster_Voices_BossLegends (Tools\build_bosses_pack.py, from
    Spoken Audio: Bosses and Spoken Bosses by Rusty Key): the stories are
    warcraft.wiki.gg's (CC BY-SA 4.0), the tables MIT, the names Blizzard's.

    Taken from Spoken Bosses (MIT, Copyright (c) 2026 Rusty Key - the text is in
    Licenses\Spoken-MIT.txt), the rules rewritten here:
      * a boss is known by the encounter ids the game gives (ENCOUNTER_END with
        success 1; BOSS_KILL, which Forever sends for a won dungeon fight)
      * a world boss by its creature id; its death read from a unit the client
        reports it on (UNIT_HEALTH, and a poll once a second), a watch ends after
        half an hour unseen or when the player leaves the zone

    Played through QuestMaster's own voice queue (Modules\Voice.lua), behind an
    NPC's talk; never in a fight (held until it ends). Spoken Bosses installed:
    it tells the stories, QuestMaster stays quiet.

    Settings > Voice, card "Bosses" (profile.bosses).
    Nothing here has been seen in a game client.
]]

local addonName, QM = ...
local L = QM.L

local B = {}
QM.Bosses = B

B.PACK = "QuestMaster_Voices_BossLegends"
B.SOUNDS = "Interface\\AddOns\\QuestMaster_Voices_BossLegends\\Sounds\\"
B.POLL = 1           -- seconds between looks for a watched world boss
B.WATCH = 1800       -- a watch ends this long after the boss was last seen
B.held = {}
B.watched = {}

local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function Plain(v) if Secret(v) then return nil end return v end
local function Now() return GetTime and GetTime() or 0 end

function B:Settings()
    local p = QM.db and QM.db.profile
    return (p and p.bosses) or {}
end

function B:IsOn() return self:Settings().enabled ~= false end

-- Spoken Bosses tells them itself: QuestMaster stays quiet
function B:OtherReader()
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or _G.IsAddOnLoaded
    if not loaded then return false end
    local ok, on = pcall(loaded, "Spoken_Bosses")
    return ok and on and true or false
end

-- ----------------------------------------------------------------------------
-- The pack
-- ----------------------------------------------------------------------------

function B:Pack()
    local packs = _G.QuestMasterVoicePacks
    return packs and packs.Bosses or nil
end

function B:Data() return _G.QuestMasterBossesData end

function B:LoadPack()
    if self:Pack() and self:Data() then return true end
    if self.loadTried then return false end
    self.loadTried = true
    local load = (C_AddOns and C_AddOns.LoadAddOn) or _G.LoadAddOn
    if load then pcall(load, self.PACK) end
    self.byEncounter, self.byCreature = nil, nil
    return self:Pack() ~= nil and self:Data() ~= nil
end

function B:Installed()
    if self:Pack() then return true end
    local info = (C_AddOns and C_AddOns.GetAddOnInfo) or _G.GetAddOnInfo
    if not info then return false end
    local ok, name, _, _, loadable, reason = pcall(info, self.PACK)
    return ok and name ~= nil and (loadable or reason == "DEMAND_LOADED") and true or false
end

-- ----------------------------------------------------------------------------
-- The tables
-- ----------------------------------------------------------------------------

-- [encounter id] = {{map, key}, ...}: a fight against two bosses at once is one encounter of both
function B:Encounters()
    if self.byEncounter then return self.byEncounter end
    local list = {}
    local data = self:Data()
    for map, bosses in pairs(data and data.maps or {}) do
        for _, boss in ipairs(bosses) do
            for _, id in ipairs(boss.ids or {}) do
                list[id] = list[id] or {}
                list[id][#list[id] + 1] = {map = map, key = boss.key}
            end
        end
    end
    self.byEncounter = list
    return list
end

function B:BossesOfEncounter(id) return (id and self:Encounters()[id]) or {} end

-- [creature id] = {map, key} of the world bosses
function B:WorldBosses()
    if self.byCreature then return self.byCreature end
    local list = {}
    local data = self:Data()
    for map in pairs(data and data.world or {}) do
        for key, creature in pairs(data.creatures and data.creatures[map] or {}) do
            list[creature] = {map = map, key = key}
        end
    end
    self.byCreature = list
    return list
end

local function Locale() return GetLocale and GetLocale() or "enUS" end

function B:Boss(map, key)
    local data = self:Data()
    for _, boss in ipairs(data and data.maps and data.maps[map] or {}) do
        if boss.key == key then return boss end
    end
    return nil
end

-- The boss's name in the client's language, else English
function B:Name(map, key)
    local boss = self:Boss(map, key)
    local names = boss and boss.names
    return names and (names[Locale()] or names.enUS) or key
end

-- The dungeon's (or a world boss's zone's) name
function B:PlaceName(map)
    local data = self:Data()
    local dungeon = data and data.dungeons and data.dungeons[map]
    local names = dungeon and dungeon.names
    if names then return names[Locale()] or names.enUS end
    local world = data and data.world and data.world[map]
    local info = world and world.zone and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(world.zone)
    return info and info.name or nil
end

-- The story in the client's language, else English
function B:Text(map, key)
    local texts = _G.QuestMasterBossesTexts
    if not texts then return nil end
    for _, code in ipairs({Locale(), "enUS"}) do
        local t = texts[code]
        local text = t and t[map] and t[map][key]
        if text then return text end
    end
    return nil
end

-- {file, length, word times} or nil
function B:Clip(map, key)
    local pack = self:Pack()
    return pack and pack.bosses and pack.bosses[map] and pack.bosses[map][key] or nil
end

-- ----------------------------------------------------------------------------
-- Telling a story
-- ----------------------------------------------------------------------------

local function HeardKey(map, key) return map .. ":" .. key end

function B:Heard()
    local char = QM.db and QM.db.char
    if not char then self.memory = self.memory or {} return self.memory end
    char.bossesHeard = char.bossesHeard or {}
    return char.bossesHeard
end

function B:HasHeard(map, key) return self:Heard()[HeardKey(map, key)] == true end

function B:ForgetHeard()
    -- 3.1.0: the compendium keeps what was heard (Modules\Compendium.lua)
    if QM.Compendium and QM.Compendium.Keep then pcall(QM.Compendium.Keep, QM.Compendium, "bosses") end
    local char = QM.db and QM.db.char
    if char then char.bossesHeard = {} else self.memory = {} end
end

local function Busy()
    if _G.InCombatLockdown and _G.InCombatLockdown() then return "fight" end
    if _G.UnitAffectingCombat and _G.UnitAffectingCombat("player") then return "fight" end
    if _G.UnitIsDeadOrGhost and _G.UnitIsDeadOrGhost("player") then return "dead" end
    return nil
end

-- Tell a boss's story now (or after what speaks). byPlayer: asked for - in a fight
-- too, and a story heard before. Returns true when it is told or waits its turn.
function B:Tell(map, key, byPlayer)
    if not (map and key and self:LoadPack()) then return false end
    local clip = self:Clip(map, key)
    if not clip then return false end
    if not byPlayer then
        if self:HasHeard(map, key) then return false end
        if Busy() then
            for _, held in ipairs(self.held) do
                if held.map == map and held.key == key then return true end
            end
            self.held[#self.held + 1] = {map = map, key = key}
            return true
        end
    end
    local Voice = QM.Voice
    if not (Voice and Voice.Say) then return false end
    self:Heard()[HeardKey(map, key)] = true
    self.last = {map = map, key = key}
    return Voice:Say({
        path = self.SOUNDS .. clip[1] .. ".mp3", length = clip[2], times = clip[3],
        file = "boss:" .. map .. ":" .. key, kind = "boss", map = map, bossKey = key,
        speaker = self:PlaceName(map) or L["BOSSES_NARRATOR"], title = self:Name(map, key), text = self:Text(map, key),
    }, true) and true or false
end

-- After a fight: what was held
function B:TellHeld()
    if Busy() then return 0 end
    local held = self.held
    self.held = {}
    for _, item in ipairs(held) do self:Tell(item.map, item.key) end
    return #held
end

-- The last story told again (a click)
function B:TellLast()
    if not self.last then return false end
    return self:Tell(self.last.map, self.last.key, true)
end

-- An encounter was won: its bosses' stories
function B:EncounterWon(encounterId)
    if not (self:IsOn() and not self:OtherReader() and self:LoadPack()) then return 0 end
    local told = 0
    for _, boss in ipairs(self:BossesOfEncounter(Plain(encounterId))) do
        if self:Tell(boss.map, boss.key) then told = told + 1 end
    end
    return told
end

-- ----------------------------------------------------------------------------
-- World bosses: watched from when they are seen until they die
-- ----------------------------------------------------------------------------

function B.CreatureId(guid)
    guid = Plain(guid)
    if type(guid) ~= "string" then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
    return nil
end

-- true dead, false alive, nil hidden
local function Dead(unit)
    local dead = _G.UnitIsDead and _G.UnitIsDead(unit)
    if Secret(dead) then return nil end
    return dead and true or false
end

local function Zone()
    local zone = _G.GetRealZoneText and Plain(_G.GetRealZoneText())
    if zone and zone ~= "" then return zone end
    return nil
end

local function Reported(unit)
    return unit == "target" or unit == "softenemy" or unit == "mouseover" or unit == "focus"
        or (type(unit) == "string" and (unit:find("^nameplate") or unit:find("^boss%d"))) and true or false
end
B.Reported = Reported

function B:Unwatch(guid)
    self.watched[guid] = nil
    if not next(self.watched) and self.frame and self.frame.UnregisterEvent then
        pcall(self.frame.UnregisterEvent, self.frame, "UNIT_HEALTH")
    end
end

-- A unit may be a watched boss: dead, its story
function B:CheckUnit(unit)
    local guid = unit and _G.UnitGUID and Plain(_G.UnitGUID(unit))
    local entry = guid and self.watched[guid]
    if not entry or Dead(unit) ~= true then return false end
    self:Unwatch(guid)
    return self:Tell(entry.boss.map, entry.boss.key)
end

function B:Poll()
    self.polling = false
    local now, zone = Now(), Zone()
    for guid, entry in pairs(self.watched) do
        if now - entry.since > self.WATCH or (zone and entry.zone and zone ~= entry.zone) then
            self:Unwatch(guid)
        else
            local unit = _G.UnitTokenFromGUID and _G.UnitTokenFromGUID(guid)
            if unit then
                entry.since = now
                pcall(self.CheckUnit, self, unit)
            end
        end
    end
    if next(self.watched) and C_Timer and C_Timer.After then
        self.polling = true
        C_Timer.After(self.POLL, function() B:Poll() end)
    end
end

-- A unit seen (the target, a nameplate): a world boss alive and not told yet is watched
function B:UnitSeen(unit)
    if not (self:IsOn() and self:Settings().world ~= false and not self:OtherReader()) then return false end
    unit = unit or "target"
    local guid = _G.UnitGUID and Plain(_G.UnitGUID(unit))
    if not guid or self.watched[guid] then return false end
    local id = self.CreatureId(guid)
    if not id or not self:LoadPack() then return false end
    local boss = self:WorldBosses()[id]
    if not boss or Dead(unit) ~= false or self:HasHeard(boss.map, boss.key) then return false end
    self.watched[guid] = {boss = boss, since = Now(), zone = Zone()}
    if self.frame then pcall(self.frame.RegisterEvent, self.frame, "UNIT_HEALTH") end
    if not self.polling and C_Timer and C_Timer.After then
        self.polling = true
        C_Timer.After(self.POLL, function() B:Poll() end)
    end
    return true
end

-- ----------------------------------------------------------------------------
-- Start
-- ----------------------------------------------------------------------------

function B:OnEvent(event, ...)
    if event == "ENCOUNTER_END" then
        local id, _, _, _, success = ...
        if Plain(success) == 1 then self:EncounterWon(id) end
    elseif event == "BOSS_KILL" then
        self:EncounterWon((...))
    elseif event == "PLAYER_TARGET_CHANGED" then
        self:UnitSeen("target")
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        self:UnitSeen((...))
    elseif event == "UNIT_HEALTH" then
        local unit = ...
        if Reported(unit) then self:CheckUnit(unit) end
    elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_UNGHOST" or event == "PLAYER_ALIVE" then
        self:TellHeld()
    end
end

function B:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"ENCOUNTER_END", "BOSS_KILL", "PLAYER_TARGET_CHANGED", "NAME_PLATE_UNIT_ADDED",
            "PLAYER_REGEN_ENABLED", "PLAYER_UNGHOST", "PLAYER_ALIVE"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event, ...) pcall(B.OnEvent, B, event, ...) end)
    self.frame = frame
end

B:Initialize()
