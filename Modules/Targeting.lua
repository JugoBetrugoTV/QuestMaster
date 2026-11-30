--[[
    QuestMaster Targeting
    ---------------------
    A macro that targets what you are supposed to be killing or talking to,
    and (on the clients that allow it) a raid marker on it.

    Where the targets come from:

      route step    while a route plays: the TARGET step's creature, the
                    creatures of an OBJECTIVE step's quest, the quest giver of
                    an ACCEPT step, the recipient of a TURNIN step.
      quests        otherwise: the creatures of every unfinished kill
                    objective in the quest log, the current zone's first.

    /targetexact needs the name in the CLIENT'S language, and the bundled
    database only has English names. So a name comes from, in order:

      1. names learned from units the player has seen - nameplate, target,
         mouseover - matched by creature ID, cached per client language;
      2. the kill objectives in the quest log itself, which the client writes
         in its own language ("Kobold Vermin slain: 3/10");
      3. the database name - on an English client only.

    A creature with no name in the client's language is left out rather than
    guessed.

    The macro ("QM Targets", per character) is created once and then only
    edited - never outside the player's control - and only out of combat:
    macros cannot be edited in combat, so a change made then waits for it to
    end. Nothing here targets on its own; the player presses the macro.

    Raid markers: on Classic-line clients the addon may mark a unit the
    player targets or mouses over - skull on an enemy, star on a quest NPC -
    when solo, leading or assisting, and only if the unit has no marker.
    WoW Forever and the newest clients forbid addons to set markers, so the
    feature does nothing there.

    The approach - macro kept out of combat, the 255-character limit, the
    "dead target" fallback, markers only on unmarked units - was learned from
    another levelling addon; the implementation is QuestMaster's own.
]]

local addonName, QM = ...
local L = QM.L

QM.Targeting = QM.Targeting or {}
local T = QM.Targeting

T.MACRO_NAME = "QM Targets"
T.MACRO_ICON = "INV_MISC_QUESTIONMARK"
local MACRO_LIMIT = 255
local UPDATE_DELAY = 1

local MARK_SKULL, MARK_STAR = 8, 1
-- In instances the newest clients hand some unit values out as "secret": an
-- addon may pass them on but not read them, and trying taints and errors
-- (CurseForge: "attempt to perform string conversion on a secret string
-- value"). Such a value counts as unknown.
local function Secret(value) return issecretvalue ~= nil and issecretvalue(value) == true end
local function Readable(value) if Secret(value) then return nil end return value end

local function Settings()
    return (QM.db and QM.db.profile and QM.db.profile.targeting) or {}
end

-- ============================================================================
-- Names
-- ============================================================================

local function ClientLocale()
    return (GetLocale and GetLocale()) or "enUS"
end

local function IsEnglishClient()
    local locale = ClientLocale()
    return locale == "enUS" or locale == "enGB"
end

function T:NameCache()
    local global = QM.db and QM.db.global
    if not global then return {} end
    global.npcNames = global.npcNames or {}
    local locale = ClientLocale()
    global.npcNames[locale] = global.npcNames[locale] or {}
    return global.npcNames[locale]
end

function T.NpcIdFromGUID(guid)
    if Secret(guid) or type(guid) ~= "string" then return nil end
    local unitType, _, _, _, _, npcId = strsplit("-", guid)
    if unitType ~= "Creature" and unitType ~= "Vehicle" then return nil end
    return tonumber(npcId)
end

-- Remember what this creature is called in this client's language.
function T:LearnUnit(unit)
    if Secret(unit) or not Readable(UnitExists and UnitExists(unit))
        or Readable(UnitIsPlayer and UnitIsPlayer(unit)) then return nil end
    local npcId = T.NpcIdFromGUID(Readable(UnitGUID and UnitGUID(unit)))
    local name = Readable(UnitName and UnitName(unit))
    if not npcId or type(name) ~= "string" or name == "" or name == _G.UNKNOWNOBJECT then return nil end
    local cache = self:NameCache()
    if cache[npcId] ~= name then cache[npcId] = name end
    return npcId, name
end

-- The name of a creature in this client's language, or nil.
function T:NameFor(npcId)
    if not npcId then return nil end
    local learned = self:NameCache()[npcId]
    if learned then return learned end
    if IsEnglishClient() and QM.DB and QM.DB.GetNPC then
        local ok, npc = pcall(QM.DB.GetNPC, QM.DB, npcId)
        if ok and type(npc) == "table" and type(npc.name) == "string" then return npc.name end
    end
    -- The language pack of this client: its name, never the English fallback
    -- (/targetexact would not find an English name on a German client)
    if QM.DB and QM.DB.NPCName and QM.DB.l10nLocale == ClientLocale() then
        local name = QM.DB:NPCName(npcId, nil)
        if type(name) == "string" and name ~= "" then return name end
    end
    return nil
end

-- "Kobold Vermin slain: 3/10" -> "Kobold Vermin", in whatever language the
-- client uses: the pattern is built from the client's own format string.
local killPattern
local function KillPattern()
    if killPattern ~= nil then return killPattern or nil end
    local fmt = _G.QUEST_MONSTERS_KILLED
    -- "%s" or a positional "%1$s"
    if type(fmt) ~= "string" or not fmt:find("%%%d?%$?s") then
        killPattern = false
        return nil
    end
    -- Placeholders out of the way first ("%s", "%d", "%1$s"...), then escape
    -- everything magic, then put captures where the placeholders were.
    local p = fmt:gsub("%%%d?%$?s", "\1"):gsub("%%%d?%$?d", "\2")
    p = p:gsub("([%%%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("\1", "(.+)"):gsub("\2", "%%d+")
    killPattern = "^" .. p .. "$"
    return killPattern
end
T.KillPattern = function() killPattern = nil; return KillPattern() end

-- The localised word after the name in the kill format (" slain"), or nil.
local function KillWord()
    local fmt = _G.QUEST_MONSTERS_KILLED
    if type(fmt) ~= "string" then return nil end
    local word = fmt:match("%%%d?%$?s(.-):")
    return (word and word ~= "") and word or nil
end

-- The creature name in a kill objective, in the client's language, or nil.
-- finishedToo: also for objectives already done (to know what to leave out).
function T.NameFromObjective(objective, finishedToo)
    if type(objective) ~= "table" then return nil end
    if objective.finished and not finishedToo then return nil end
    if objective.type ~= "monster" then return nil end
    local text = objective.text
    if type(text) ~= "string" then return nil end

    local pattern = KillPattern()
    local name = pattern and text:match(pattern)
    if not name and type(objective.description) == "string" then
        -- Count-first text ("3/10 Kobold Vermin slain"): the parsed
        -- description, minus the client's own kill word. Without that word
        -- there is no telling where the name ends - leave it out.
        local word = KillWord()
        local description = objective.description
        if word and #description > #word and description:sub(-#word) == word then
            name = description:sub(1, -#word - 1)
        end
    end
    if name then name = name:gsub("^%s+", ""):gsub("%s+$", "") end
    return (name and name ~= "") and name or nil
end

-- ============================================================================
-- What to target
-- ============================================================================

-- Adds to `list` (names in priority order) and `ids` (npcId -> kind).
local function Adder(list, seen, ids)
    return function(name, npcId, kind)
        if npcId then ids[npcId] = kind or "enemy" end
        if name and not seen[name] then
            seen[name] = true
            list[#list + 1] = {name = name, kind = kind or "enemy", npcId = npcId}
        end
    end
end

local function QuestCreatures(questId, add, T_)
    local quest = QM.activeQuests and QM.activeQuests[questId]
    if quest and quest.isComplete then return end

    -- Names straight from the log, in the client's language. Finished ones
    -- are remembered so the database pass below does not add them back.
    local done = {}
    if quest and quest.objectives then
        for _, objective in ipairs(quest.objectives) do
            if objective.finished then
                local name = T.NameFromObjective(objective, true)
                if name then done[name] = true end
            else
                local name = T.NameFromObjective(objective)
                if name then add(name, nil, "enemy") end
            end
        end
    end

    -- Creature IDs from the database, for markers and learned names. The
    -- database lists creatures in its own order, not the quest log's, so a
    -- creature is matched to "finished" by name, not by position.
    if QM.DB and QM.DB.GetQuest then
        local ok, dbQuest = pcall(QM.DB.GetQuest, QM.DB, questId)
        local goals = ok and dbQuest and dbQuest.objectives
        if type(goals) == "table" and type(goals[1]) == "table" then
            for _, entry in ipairs(goals[1]) do
                local npcId = type(entry) == "table" and entry[1]
                if type(npcId) == "number" then
                    local name = T_:NameFor(npcId)
                    if not (name and done[name]) then
                        add(name, npcId, "enemy")
                    end
                end
            end
        end
        -- The kill credit's creatures (several for one line, 2.39.2) while
        -- their line is open: "Kodo Roundup" had none to target
        if type(goals) == "table" and type(goals[5]) == "table" then
            local finished = {}
            local targets = quest and QM.KillCreditTargets and QM:KillCreditTargets(quest, goals)
            for _, target in ipairs(targets or {}) do
                local objective = quest.objectives[target[2]]
                if objective and objective.finished then finished[target[1]] = true end
            end
            for _, credit in ipairs(goals[5]) do
                local list = type(credit) == "table" and type(credit[1]) == "table" and credit[1] or {}
                for _, npcId in ipairs(list) do
                    if type(npcId) == "number" and not finished[npcId] then
                        add(T_:NameFor(npcId), npcId, "enemy")
                    end
                end
            end
        end
    end
end

local function QuestNpcs(questId, which, add, T_)
    if not (QM.DB and QM.DB.GetQuest) then return end
    local ok, dbQuest = pcall(QM.DB.GetQuest, QM.DB, questId)
    local group = ok and dbQuest and dbQuest[which]
    local npcs = type(group) == "table" and group.npcs
    if type(npcs) ~= "table" then return end
    for _, npcId in ipairs(npcs) do
        if type(npcId) == "number" then add(T_:NameFor(npcId), npcId, "friendly") end
    end
end

-- The route step when one is playing (and the source allows it).
local function RouteStep()
    local Engine = QM.Routes and QM.Routes.Engine
    if not (Engine and Engine.IsActive and Engine:IsActive()) then return nil end
    if Engine.IsPaused and Engine:IsPaused() then return nil end
    return Engine:CurrentStep()
end

-- Returns list (names, most important first) and ids (npcId -> kind).
function T:BuildTargets()
    local list, seen, ids = {}, {}, {}
    local add = Adder(list, seen, ids)
    local source = Settings().source or "auto"

    local step = (source ~= "quests") and RouteStep() or nil
    if step then
        local kind = step.kind
        if kind == "TARGET" and step.npcId then
            add(self:NameFor(step.npcId), step.npcId, "enemy")
        elseif (kind == "OBJECTIVE" or kind == "GRIND") and step.questId then
            QuestCreatures(step.questId, add, self)
        elseif kind == "ACCEPT" and step.questId then
            QuestNpcs(step.questId, "starters", add, self)
        elseif kind == "TURNIN" and step.questId then
            QuestNpcs(step.questId, "enders", add, self)
        end
        -- A step's own npcId: who to kill on a fighting step, who to talk
        -- to on every other.
        if step.npcId and kind ~= "TARGET" then
            local enemy = (kind == "OBJECTIVE" or kind == "GRIND")
            add(self:NameFor(step.npcId), step.npcId, enemy and "enemy" or "friendly")
        end
        return list, ids
    end

    if source == "route" then return list, ids end

    -- Every unfinished quest; the current zone's first.
    local zone = GetRealZoneText and GetRealZoneText() or ""
    local first, rest = {}, {}
    for questId, quest in pairs(QM.activeQuests or {}) do
        if not quest.isComplete then
            local bucket = (quest.zone == zone) and first or rest
            bucket[#bucket + 1] = questId
        end
    end
    table.sort(first); table.sort(rest)
    for _, questId in ipairs(first) do QuestCreatures(questId, add, self) end
    for _, questId in ipairs(rest) do QuestCreatures(questId, add, self) end
    return list, ids
end

-- ============================================================================
-- The macro
-- ============================================================================

-- The macro text for a target list: the most important name LAST, because
-- the last /targetexact that finds something wins. Fits the macro limit by
-- dropping the least important names.
function T.MacroBody(list)
    local tail = "\n/targetlasttarget [dead]"
    if #list == 0 then
        return "/run print(\"QuestMaster: " .. (L["TARGETING_NONE"] or "no targets") .. "\")"
    end
    local lines = {}
    for i = #list, 1, -1 do
        lines[#lines + 1] = "/targetexact " .. list[i].name
    end
    local body = table.concat(lines, "\n") .. tail
    while #body > MACRO_LIMIT and #lines > 1 do
        table.remove(lines, 1)   -- the least important sits first
        body = table.concat(lines, "\n") .. tail
    end
    if #body > MACRO_LIMIT then body = body:sub(1, MACRO_LIMIT) end
    return body
end

local function MaxCharacterMacros()
    return tonumber(_G.MAX_CHARACTER_MACROS) or 18
end

function T:ApplyMacro(body)
    if not (GetMacroIndexByName and EditMacro and CreateMacro) then return false, "api" end
    if InCombatLockdown and InCombatLockdown() then
        self.pendingBody = body
        return false, "combat"
    end

    local index = GetMacroIndexByName(self.MACRO_NAME)
    if not index or index == 0 then
        local _, perCharacter = 0, 0
        if GetNumMacros then _, perCharacter = GetNumMacros() end
        if (perCharacter or 0) >= MaxCharacterMacros() then
            if not self.warnedFull then
                self.warnedFull = true
                print((L["MSG_PREFIX"] or "QuestMaster:") .. " " .. L["TARGETING_MACROS_FULL"])
            end
            return false, "full"
        end
        local ok = pcall(CreateMacro, self.MACRO_NAME, self.MACRO_ICON, body, true)
        if not ok then return false, "create" end
        if not Settings().announced then
            Settings().announced = true
            print((L["MSG_PREFIX"] or "QuestMaster:") .. " " .. string.format(L["TARGETING_CREATED"], self.MACRO_NAME))
        end
    else
        if body == self.lastBody then return true, "same" end
        local ok = pcall(EditMacro, index, self.MACRO_NAME, nil, body)
        if not ok then return false, "edit" end
    end
    self.lastBody = body
    self.pendingBody = nil
    return true
end

function T:Update()
    self.scheduled = false
    local list, ids = self:BuildTargets()
    self.targetIds = ids
    self.targetNames = {}
    for _, entry in ipairs(list) do self.targetNames[entry.name] = entry.kind end
    self.current = list

    if Settings().macro then
        self:ApplyMacro(self.MacroBody(list))
    end
    return list
end

function T:Schedule()
    if self.scheduled then return end
    if not (Settings().macro or Settings().markers) then return end
    self.scheduled = true
    if C_Timer and C_Timer.After then
        C_Timer.After(UPDATE_DELAY, function() T:Update() end)
    else
        self:Update()
    end
end

-- ============================================================================
-- Raid markers
-- ============================================================================

-- Clients where addons may set raid markers: the Classic line, not WoW
-- Forever and not the newest engine.
function T.CanMark()
    if QM.isForever or QM.gameVersion == "Forever" then return false end
    if (tonumber(QM.interfaceVersion) or 0) >= 120000 then return false end
    return type(SetRaidTarget) == "function" and type(GetRaidTargetIndex) == "function"
end

local function MayMarkInGroup()
    if not (IsInGroup and IsInGroup()) then return true end
    if UnitIsGroupLeader and UnitIsGroupLeader("player") then return true end
    if UnitIsGroupAssistant and UnitIsGroupAssistant("player") then return true end
    return false
end

function T:MaybeMark(unit)
    if not Settings().markers or not T.CanMark() then return false end
    if Secret(unit) or not Readable(UnitExists and UnitExists(unit)) then return false end
    if Readable(UnitIsPlayer and UnitIsPlayer(unit)) then return false end
    if Readable(UnitIsDead and UnitIsDead(unit)) then return false end
    if not MayMarkInGroup() then return false end

    local npcId = T.NpcIdFromGUID(Readable(UnitGUID and UnitGUID(unit)))
    local name = Readable(UnitName and UnitName(unit))
    local kind = (npcId and self.targetIds and self.targetIds[npcId])
        or (name and self.targetNames and self.targetNames[name])
    if not kind then return false end

    local ok, current = pcall(GetRaidTargetIndex, unit)
    if not ok or current then return false end   -- somebody's marker: leave it

    local mark = (kind == "friendly") and MARK_STAR or MARK_SKULL
    return (pcall(SetRaidTarget, unit, mark))
end

-- ============================================================================
-- Wiring
-- ============================================================================

function QM:InitializeTargeting()
    if T.frame or type(CreateFrame) ~= "function" then return end

    local frame = CreateFrame("Frame")
    for _, event in ipairs({"PLAYER_REGEN_ENABLED", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT",
                            "NAME_PLATE_UNIT_ADDED", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD"}) do
        pcall(frame.RegisterEvent, frame, event)
    end

    frame:SetScript("OnEvent", function(_, event, unit)
        if event == "PLAYER_REGEN_ENABLED" then
            if T.pendingBody and Settings().macro then T:ApplyMacro(T.pendingBody) end
        elseif event == "PLAYER_TARGET_CHANGED" then
            local learned = T:LearnUnit("target")
            T:MaybeMark("target")
            if learned and T.targetIds and T.targetIds[learned] then T:Schedule() end
        elseif event == "UPDATE_MOUSEOVER_UNIT" then
            local learned = T:LearnUnit("mouseover")
            T:MaybeMark("mouseover")
            if learned and T.targetIds and T.targetIds[learned] then T:Schedule() end
        elseif event == "NAME_PLATE_UNIT_ADDED" then
            local learned = unit and T:LearnUnit(unit)
            if learned and T.targetIds and T.targetIds[learned] then T:Schedule() end
        else
            T:Schedule()
        end
    end)
    T.frame = frame

    -- The two moments the list changes: the quest log was re-read, the route
    -- moved on.
    if hooksecurefunc then
        hooksecurefunc(QM, "UpdateAllQuests", function()
            if QM.questLogChanged ~= false then T:Schedule() end
        end)
        local Engine = QM.Routes and QM.Routes.Engine
        if Engine and Engine.OnCurrentChanged then
            hooksecurefunc(Engine, "OnCurrentChanged", function() T:Schedule() end)
        end
    end
end
