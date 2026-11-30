--[[
    QuestMaster World Events and hidden quests
    ------------------------------------------
    Which quests to leave out of the guide, the "!" pins and the "offers"
    lines in tooltips:

      - quests that are not in the game, were removed, or can never be taken
        (Database\<flavor>\Corrections.lua, from Questie's blacklists);
        on Hardcore realms also the Hardcore list (battleground quests...)
      - world event quests while their event is not running: Winter Veil,
        Hallow's End, Midsummer, the Lunar Festival, the Darkmoon Faire...
      - the Isle of Quel'Danas' quests its realm's step does not offer
        (TBC: the step chosen; from Wrath on: the last one)

    The calendar (Database\<flavor>\Events.lua) holds fixed dates per event
    and the Lunar Festival per year; the Darkmoon Faire's week is worked out
    here (Classic: the week from the first Monday after the first Friday,
    Elwynn in odd months and Mulgore in even ones; TBC rotates through three
    places; Mists asks the game's calendar). Dates are realm time.

    Ported from Questie's QuestieEvent (GPL-3.0, Database/Corrections/Holidays)
    - QuestMaster's own code.
]]

local addonName, QM = ...

QM.Events = QM.Events or {}
local Events = QM.Events

local RECHECK = 600   -- seconds between looks at the calendar

-- Monday of the Faire's week by what weekday the 1st of the month is
-- (1 = Sunday ... 7 = Saturday)
local DMF_START_DAY = {[1] = 9, [2] = 8, [3] = 7, [4] = 6, [5] = 5, [6] = 4, [7] = 10}
local DMF_CALENDAR_TEXTURES = {[235446] = true, [235447] = true, [235448] = true}
local ANNOUNCE_ALLIANCE, ANNOUNCE_HORDE = 7905, 7926

local function DB() return QM.DB end

-- ============================================================================
-- Time
-- ============================================================================

-- Realm time where the client says it, the computer's otherwise
function Events:Now()
    if self.nowOverride then return self.nowOverride end
    if C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime then
        local ok, t = pcall(C_DateAndTime.GetCurrentCalendarTime)
        if ok and type(t) == "table" and t.month then
            return {year = t.year, month = t.month, day = t.monthDay, hour = t.hour, minute = t.minute}
        end
    end
    local t = date("*t")
    return {year = t.year, month = t.month, day = t.day, hour = t.hour, minute = t.min}
end

local function Parse(dm)
    if not dm then return nil end
    local d, m = dm:match("^(%d+)/(%d+)$")
    return tonumber(d), tonumber(m)
end

-- Is `now` inside the range? A range may run over New Year.
function Events.Within(now, startDate, endDate, startHour, startMinute, endHour, endMinute)
    local sd, sm = Parse(startDate)
    local ed, em = Parse(endDate)
    if not (sd and sm and ed and em) then return true end
    local current = now.month * 1000000 + now.day * 10000 + now.hour * 100 + now.minute
    local first = sm * 1000000 + sd * 10000 + (startHour or 0) * 100 + (startMinute or 0)
    local last = em * 1000000 + ed * 10000 + (endHour or 23) * 100 + (endMinute or 59)
    if first <= last then return current >= first and current <= last end
    return current >= first or current <= last
end

local function TimeOf(hhmm)
    if not hhmm then return nil end
    local h, m = hhmm:match("^(%d+):(%d+)$")
    return tonumber(h), tonumber(m)
end

-- ============================================================================
-- Darkmoon Faire
-- ============================================================================

local function FirstWeekday(year, month)
    local t = time({year = year, month = month, day = 1, hour = 12})
    return date("*t", t).wday
end

-- Where the Faire is now: "elwynn", "mulgore", "terokkar" or nil
-- WoW Forever: the Faire only when the game's own calendar shows it today.
-- Questie switched the Faire off on Forever (12.1: "Disable Darkmoon Faire in
-- Forever for now") - the Classic weeks did not hold there; the calendar knows.
-- Where it stands is then the Classic rule.
local function CalendarHasFaire(now)
    if not (C_Calendar and C_Calendar.GetNumDayEvents and C_Calendar.GetHolidayInfo) then return false end
    local ok, count = pcall(C_Calendar.GetNumDayEvents, 0, now.day)
    for i = 1, (ok and type(count) == "number" and count or 0) do
        local okInfo, info = pcall(C_Calendar.GetHolidayInfo, 0, now.day, i)
        if okInfo and type(info) == "table" and DMF_CALENDAR_TEXTURES[info.texture] then return true end
    end
    return false
end
Events.CalendarHasFaire = CalendarHasFaire

function Events:DarkmoonFaire(now)
    if QM.isForever then
        if not CalendarHasFaire(now) then return nil end
        return (now.month % 2 == 1) and "elwynn" or "mulgore"
    end
    local flavor = DB() and DB().dataFlavor
    if flavor == "MoP" then
        -- Darkmoon Island: the game's calendar knows
        if C_Calendar and C_Calendar.GetNumDayEvents and C_Calendar.GetHolidayInfo then
            local ok, count = pcall(C_Calendar.GetNumDayEvents, 0, now.day)
            for i = 1, (ok and count or 0) do
                local info = select(2, pcall(C_Calendar.GetHolidayInfo, 0, now.day, i))
                if type(info) == "table" and DMF_CALENDAR_TEXTURES[info.texture] then return "island" end
            end
        end
        return nil
    elseif flavor ~= "Classic" and flavor ~= "TBC" then
        return nil
    end
    local start = DMF_START_DAY[FirstWeekday(now.year, now.month)]
    if not start then return nil end
    local finish = start + 7
    if now.day == start and now.hour < 3 then return nil end      -- opens Monday 03:00
    if now.day == finish and now.hour >= 3 then return nil end    -- closes the next Monday 03:00
    if now.day < start or now.day > finish then return nil end
    if flavor == "TBC" then
        local r = now.month % 3
        return r == 1 and "mulgore" or (r == 2 and "elwynn" or "terokkar")
    end
    return (now.month % 2 == 1) and "elwynn" or "mulgore"
end

-- ============================================================================
-- Which event quests run now
-- ============================================================================

function Events:Refresh()
    local data = DB() and DB().events
    local active, eventQuest, running = {}, {}, {}
    self.active, self.eventQuest, self.running = active, eventQuest, running
    self.checkedAt = GetTime and GetTime() or 0
    if not data then return active end

    local now = self:Now()
    for name, range in pairs(data.dates or {}) do
        if Events.Within(now, range.startDate, range.endDate, range.startHour, range.startMinute,
            range.endHour, range.endMinute) then
            running[name] = true
        end
    end
    local lunar = data.lunar and data.lunar[string.format("%02d", now.year % 100)]
    if lunar and Events.Within(now, lunar.startDate, lunar.endDate, lunar.startHour, lunar.startMinute,
        lunar.endHour, lunar.endMinute) then
        running["Lunar Festival"] = true
    end
    local faire = self:DarkmoonFaire(now)
    if faire then running["Darkmoon Faire"] = true end
    self.faire = faire

    for _, q in ipairs(data.quests or {}) do
        local name, questId = q[1], q[2]
        eventQuest[questId] = name
        if running[name] then
            local sh, sm = TimeOf(q[5])
            local eh, em = TimeOf(q[6])
            if Events.Within(now, q[3], q[4], sh, sm, eh, em) then active[questId] = true end
        end
    end
    -- The Faire's announcement: only the side whose land it is in (both in Terokkar)
    if faire and faire ~= "island" then
        active[ANNOUNCE_ALLIANCE] = (faire == "elwynn" or faire == "terokkar") or nil
        active[ANNOUNCE_HORDE] = (faire == "mulgore" or faire == "terokkar") or nil
        eventQuest[ANNOUNCE_ALLIANCE] = eventQuest[ANNOUNCE_ALLIANCE] or "Darkmoon Faire"
        eventQuest[ANNOUNCE_HORDE] = eventQuest[ANNOUNCE_HORDE] or "Darkmoon Faire"
    end
    return active
end

local function Fresh()
    local now = GetTime and GetTime() or 0
    if not Events.active or not Events.checkedAt or now - Events.checkedAt > RECHECK then Events:Refresh() end
end

function Events:IsEventQuest(questId) Fresh(); return self.eventQuest[questId] ~= nil end
function Events:IsActiveQuest(questId) Fresh(); return self.active[questId] == true end
function Events:IsRunning(name) Fresh(); return self.running[name] == true end
function Events:EventName(questId) Fresh(); return self.eventQuest[questId] end

-- ============================================================================
-- Hidden quests
-- ============================================================================

local function Hardcore()
    local playstyle = QM.db and QM.db.char and QM.db.char.playstyle
    local choice = playstyle and playstyle.hardcore
    if choice == true or choice == false then return choice end
    if C_GameRules and C_GameRules.IsHardcoreActive then
        local ok, on = pcall(C_GameRules.IsHardcoreActive)
        return ok and on == true
    end
    return false
end

-- Season of Discovery's rune quests (Database\SoD\Corrections.lua, Questie's
-- list): left out unless the player shows them, as in Questie ("Show Runes", off)
local function RunesShown()
    local map = QM.db and QM.db.profile and QM.db.profile.map
    return map and map.sodRuneQuests == true or false
end

-- ============================================================================
-- The Isle of Quel'Danas
-- ============================================================================

-- TBC's Sunwell patch opened the island step by step, and the quests it
-- offers depend on the realm's step. Questie's IsleOfQuelDanas.lua (GPL-3.0)
-- lists, for each of its nine steps, the quests NOT offered then. TBC: the
-- step chosen in Settings > Map, per realm (none chosen: every quest, as
-- before); taking a quest of a later step moves the choice on. From Wrath on
-- the island is finished: the last step, its passing quests gone.
Events.QUEL_DANAS = {
    {11513, 11514, 11520, 11521, 11523, 11525, 11526, 11532, 11533, 11534, 11535, 11536, 11537, 11538, 11539, 11540, 11541, 11542, 11543, 11544, 11545, 11546, 11547, 11548, 11549}, -- 1: Phase 1
    {11496, 11514, 11524, 11534, 11520, 11521, 11533, 11535, 11536, 11537, 11539, 11540, 11541, 11542, 11543, 11544, 11545, 11546, 11547, 11548, 11549}, -- 2: Phase 2
    {11496, 11513, 11517, 11524, 11520, 11521, 11533, 11535, 11536, 11537, 11539, 11540, 11541, 11542, 11543, 11544, 11545, 11546, 11548, 11549}, -- 3: Phase 2.1 Shatt Portal done
    {11496, 11513, 11517, 11524, 11532, 11538, 11520, 11521, 11536, 11540, 11541, 11543, 11544, 11545, 11546, 11548, 11549}, -- 4: Phase 3
    {11496, 11513, 11517, 11524, 11532, 11535, 11538, 11520, 11521, 11540, 11541, 11543, 11545, 11546, 11548, 11549}, -- 5: Phase 3.1 Anvil and Forge done
    {11496, 11513, 11517, 11524, 11532, 11535, 11538, 11539, 11542, 11521, 11546, 11548}, -- 6: Phase 4
    {11496, 11513, 11517, 11520, 11524, 11532, 11535, 11538, 11539, 11542, 11548}, -- 7: Phase 4.1 - Alchemy Lab done
    {11496, 11513, 11517, 11524, 11532, 11535, 11538, 11539, 11542, 11545, 11521, 11546}, -- 8: Phase 4.2 - Monument of the Fallen done
    {11496, 11513, 11517, 11520, 11524, 11532, 11535, 11538, 11539, 11542, 11545}, -- 9: Phase 5 - Both buildings done
}
Events.QUEL_DANAS_STEPS = #Events.QUEL_DANAS
local quelDanasSets = {}
for step, list in ipairs(Events.QUEL_DANAS) do
    local set = {}
    for _, questId in ipairs(list) do set[questId] = true end
    quelDanasSets[step] = set
end

local function RealmName() return (GetRealmName and GetRealmName()) or "?" end

-- The step the island's quests follow: 1 to 9, or nil (every quest)
function Events:QuelDanasStep()
    local flavor = DB() and DB().dataFlavor
    if flavor == "Wrath" or flavor == "MoP" then return self.QUEL_DANAS_STEPS end
    if flavor ~= "TBC" then return nil end
    local chosen = QM.db and QM.db.global and QM.db.global.quelDanasStep
    local step = type(chosen) == "table" and chosen[RealmName()] or nil
    if type(step) == "number" and quelDanasSets[step] then return step end
    return nil
end

function Events:SetQuelDanasStep(step)
    local global = QM.db and QM.db.global
    if not global then return end
    if type(global.quelDanasStep) ~= "table" then global.quelDanasStep = {} end
    global.quelDanasStep[RealmName()] = quelDanasSets[step] and step or nil
    if QM.InvalidateAvailableQuestCache then QM:InvalidateAvailableQuestCache() end
    if QM.UpdateMapPins then QM:UpdateMapPins() end
    if QM.Guide and QM.Guide.Rebuild then QM.Guide:Rebuild(true) end
end

-- Not offered at the island's step
function Events:QuelDanasHides(questId)
    local step = self:QuelDanasStep()
    return step ~= nil and quelDanasSets[step][questId] == true
end

-- Are the island's changing quests in this game's data at all? TBC's leaves
-- them out until the realms reach the Sunwell patch; only then is the step
-- worth choosing (Settings > Map).
function Events:QuelDanasOpen()
    local data = DB()
    if not (data and data.questData) then return false end
    local list = data.blacklist and data.blacklist.quests or {}
    for _, set in ipairs(quelDanasSets) do
        for questId in pairs(set) do
            if data.questData[questId] and not list[questId] then return true end
        end
    end
    return false
end

-- A quest the chosen step does not offer was taken: the realm is further on
-- (Questie's CheckForActivePhase) - the first later step that offers it
function Events:FollowQuelDanas(questId)
    if (DB() and DB().dataFlavor) ~= "TBC" then return nil end
    local step = self:QuelDanasStep()
    if not (step and quelDanasSets[step][questId]) then return nil end
    for later = step + 1, self.QUEL_DANAS_STEPS do
        if not quelDanasSets[later][questId] then
            self:SetQuelDanasStep(later)
            local L = QM.L
            if L and print then
                print((L["MSG_PREFIX"] or "QuestMaster") .. " " .. string.format(L["QUEL_DANAS_FOLLOWED"], L["QUEL_DANAS_" .. later]))
            end
            return later
        end
    end
    return nil
end

-- Not to be offered: not in the game, an event that is not running, a
-- Hardcore-only exclusion, a rune quest the player keeps hidden, or an
-- island quest of another step. A quest already in the log is never hidden.
function QM:IsQuestHidden(questId)
    if not questId then return false end
    if self.activeQuests and self.activeQuests[questId] then return false end
    if Events:IsEventQuest(questId) then return not Events:IsActiveQuest(questId) end
    if Events:QuelDanasHides(questId) then return true end
    local list = DB() and DB().blacklist
    if not list then return false end
    if list.quests[questId] then return true end
    if list.runes and list.runes[questId] and not RunesShown() then return true end
    if list.hardcore[questId] and Hardcore() then return true end
    return false
end

-- What the quest really is, where the client says it wrong:
-- "elite", "dungeon", "raid", "pvp", "heroic", "legendary", ... or nil
local TAGS = {[1] = "elite", [41] = "pvp", [62] = "raid", [81] = "dungeon", [82] = "event", [83] = "legendary",
    [84] = "escort", [85] = "heroic", [88] = "raid", [89] = "raid", [98] = "scenario", [102] = "account",
    [294] = "celestial"}
function QM:GetQuestTag(questId)
    local tags = DB() and DB().questTags
    local id = tags and tags[questId]
    return id and TAGS[id] or nil, id
end

function QM:InitializeEvents()
    Events:Refresh()
end
