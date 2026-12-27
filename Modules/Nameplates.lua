--[[
    QuestMaster Nameplate Module
    ----------------------------
    Puts a quest icon and the current progress (e.g. "3/8") above the nameplate
    of any creature that counts toward one of your tracked objectives.

    The npcId -> objective lookup is rebuilt only when the quest log changes,
    so the per-nameplate work is a single table lookup.
]]

local addonName, QM = ...
local L = QM.L

local NameplateFrame = nil

-- npcId -> { {questId = , objIndex = }, ... }
local npcToObjectives = {}

-- unit token -> our icon frame
local activeIcons = {}
local iconPool = {}

local ICON_SIZE = 16
local ICON_TEXTURE = "Interface\\GossipFrame\\ActiveQuestIcon"

-- ============================================================================
-- Lookup building
-- ============================================================================

-- The creatures of the database's kill credit (several creatures, one line
-- in the quest log) with the line each counts for: the line that names it,
-- else the creature lines in order after the database's own creatures.
-- Returns {{npcId, objIndex}, ...}.
function QM:KillCreditTargets(quest, goals)
    local out = {}
    local credits = type(goals) == "table" and goals[5]
    if type(credits) ~= "table" or type(quest) ~= "table" or type(quest.objectives) ~= "table" then return out end
    local creatureLines = {}
    for i, obj in ipairs(quest.objectives) do
        if obj.type == "monster" or obj.type == "kill" then creatureLines[#creatureLines + 1] = i end
    end
    if #creatureLines == 0 and #quest.objectives == 1 then creatureLines[1] = 1 end
    local before = type(goals[1]) == "table" and #goals[1] or 0
    for k, credit in ipairs(credits) do
        local ids = type(credit) == "table" and credit[1]
        if type(ids) == "table" then
            local index
            local names = {}
            if type(credit[3]) == "string" then names[#names + 1] = credit[3] end
            for _, npcId in ipairs(ids) do
                local npc = self.DB and self.DB.GetNPC and self.DB:GetNPC(npcId)
                if npc and type(npc.name) == "string" then names[#names + 1] = npc.name end
            end
            for _, i in ipairs(creatureLines) do
                local text = type(quest.objectives[i].text) == "string" and quest.objectives[i].text:lower()
                for _, name in ipairs(names) do
                    if text and #name >= 3 and text:find(name:lower(), 1, true) then index = i break end
                end
                if index then break end
            end
            index = index or creatureLines[math.min(before + k, #creatureLines)]
            if index then
                for _, npcId in ipairs(ids) do out[#out + 1] = {npcId, index} end
            end
        end
    end
    return out
end

-- Map every creature that satisfies a tracked objective to that objective.
-- Called when quests change, not per nameplate.
-- Built regardless of the nameplate setting: tooltips use the same lookup.
function QM:RebuildNameplateLookup()
    wipe(npcToObjectives)

    if not QM.DB or not self.activeQuests then return end

    for questId, quest in pairs(self.activeQuests) do
        if not quest.isComplete then
            local dbQuest = QM.DB:GetQuest(questId)
            local goals = dbQuest and dbQuest.objectives
            -- goals[1] holds the creature objectives: { {creatureId, name}, ... }
            if goals and goals[1] then
                for objIndex, entry in ipairs(goals[1]) do
                    local creatureId = entry and entry[1]
                    if creatureId then
                        if not npcToObjectives[creatureId] then
                            npcToObjectives[creatureId] = {}
                        end
                        -- The line the map gives it; the database's order only
                        -- when nothing is known
                        table.insert(npcToObjectives[creatureId], {
                            questId = questId,
                            objIndex = (self.ObjectiveLineOf and self:ObjectiveLineOf(questId, "npc", creatureId))
                                or objIndex,
                        })
                    end
                end
            end
            for _, target in ipairs(self:KillCreditTargets(quest, goals)) do
                local creatureId = target[1]
                npcToObjectives[creatureId] = npcToObjectives[creatureId] or {}
                table.insert(npcToObjectives[creatureId], {questId = questId,
                    objIndex = (self.ObjectiveLineOf and self:ObjectiveLineOf(questId, "npc", creatureId)) or target[2]})
            end
        end
    end
end

-- Objectives this creature counts toward, as {questId, objIndex} entries.
-- Shared with the tooltip code so both match by creature ID instead of by name.
function QM:GetObjectivesForNpc(npcId)
    return npcId and npcToObjectives[npcId] or nil
end

-- ============================================================================
-- Icon pool
-- ============================================================================

local function AcquireIcon()
    for _, icon in ipairs(iconPool) do
        if not icon.inUse then
            icon.inUse = true
            return icon
        end
    end

    local icon = CreateFrame("Frame", nil, UIParent)
    icon:SetSize(ICON_SIZE + 22, ICON_SIZE)
    icon:SetFrameStrata("HIGH")

    icon.texture = icon:CreateTexture(nil, "OVERLAY")
    icon.texture:SetSize(ICON_SIZE, ICON_SIZE)
    icon.texture:SetPoint("LEFT")
    icon.texture:SetTexture(ICON_TEXTURE)

    icon.text = icon:CreateFontString(nil, "OVERLAY")
    icon.text:SetFont(QM:GetFont(), 11, "OUTLINE")
    icon.text:SetPoint("LEFT", icon.texture, "RIGHT", 2, 0)
    icon.text:SetTextColor(1, 0.82, 0)

    icon.inUse = true
    table.insert(iconPool, icon)
    return icon
end

local function ReleaseIcon(icon)
    if not icon then return end
    icon.inUse = false
    icon:Hide()
    icon:ClearAllPoints()
    icon:SetParent(UIParent)
end

-- ============================================================================
-- Nameplate handling
-- ============================================================================

-- In instances the newest clients hand some unit values out as "secret": an
-- addon may pass them on but not read them, and trying taints and errors
-- (report: "attempt to perform string conversion on a secret string
-- value"). Such a value counts as unknown.
local function Secret(value) return issecretvalue ~= nil and issecretvalue(value) == true end
local function Readable(value) if Secret(value) then return nil end return value end

local function GetNpcIdFromGUID(guid)
    if Secret(guid) or type(guid) ~= "string" then return nil end
    -- Creature-0-<server>-<instance>-<zone>-<npcId>-<spawn>
    local unitType, _, _, _, _, npcId = strsplit("-", guid)
    if unitType ~= "Creature" and unitType ~= "Vehicle" then return nil end
    return tonumber(npcId)
end

-- The picture before the count: the drawing of what the quest asks (kill, collect,
-- use, explore - the same as in the tracker, DrShadowFaux), or the game's "!" where
-- that is switched off or the drawing is not there
local CATEGORY_OF = {monster = "cat_kill", item = "cat_collect", object = "cat_use", event = "cat_use"}
local function MarkTexture(obj)
    local np = QM.db and QM.db.profile and QM.db.profile.nameplates
    if np and np.categoryIcons == false then return ICON_TEXTURE end
    local name = CATEGORY_OF[obj and obj.type] or "cat_explore"
    if QM.UI and QM.UI.IsAstral and QM.UI.IsAstral() then
        return QM.UI.Icon("atlas_" .. name:sub(5)) or ICON_TEXTURE
    end
    local art = QM.UI and QM.UI.Art and QM.UI.Art(name)
    return art or ICON_TEXTURE
end

-- 3.17.1 (user_pt3das9h27rpwzxi, Riverglades on WoW Forever: "the counter above the enemy nameplate stopped
-- appearing"): a quest the database does not know (WoW Forever's own zones) has no creatures in it, so no
-- plate was ever matched. Then the creature's own name (the client's, in its language) is looked for in the
-- open creature objectives of the quest log ("Riverglade Snapjaw slain: 3/10").
local function NameProgress(unit)
    local name = unit and Readable(UnitName(unit))
    if type(name) ~= "string" or #name < 3 then return nil end
    local needle = name:lower()
    for _, quest in pairs(QM.activeQuests or {}) do
        if type(quest) == "table" and not quest.isComplete and type(quest.objectives) == "table" then
            for _, obj in ipairs(quest.objectives) do
                if type(obj) == "table" and not obj.finished and type(obj.text) == "string"
                    and (obj.type == "monster" or obj.type == nil) and obj.current and obj.required
                    and obj.text:lower():find(needle, 1, true) then
                    return string.format("%d/%d", obj.current, obj.required), quest.title, obj
                end
            end
        end
    end
    return nil
end
QM.NameplateNameProgress = NameProgress

-- Best progress line for this creature: prefer an unfinished objective
local function GetObjectiveProgress(npcId, unit)
    local entries = npcToObjectives[npcId]
    if not entries then return NameProgress(unit) end

    for _, entry in ipairs(entries) do
        local quest = QM.activeQuests and QM.activeQuests[entry.questId]
        if quest and quest.objectives then
            local obj = quest.objectives[entry.objIndex]
            if obj and not obj.finished then
                if obj.current and obj.required then
                    return string.format("%d/%d", obj.current, obj.required), quest.title, obj
                end
                return "", quest.title, obj
            end
        end
    end

    return nil
end

function QM:NameplateUnitAdded(unit)
    if not unit or Secret(unit) then return end
    if not QM.db or not QM.db.profile.nameplates or not QM.db.profile.nameplates.enabled then
        return
    end

    local npcId = GetNpcIdFromGUID(UnitGUID(unit))
    if not npcId then return end

    local progress, questTitle, objective = GetObjectiveProgress(npcId, unit)
    if not progress then return end

    local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit(unit)
    if not plate then return end

    local icon = AcquireIcon()
    icon:SetParent(plate)
    icon:ClearAllPoints()
    local np = QM.db.profile.nameplates
    local scale = np.scale or 1.0
    icon:SetScale(scale)
    -- the offsets are in the icon's own scale: divided, the size setting sizes
    -- the icon and the offset setting moves it, each on its own
    icon:SetPoint("BOTTOM", plate, "TOP", (np.offsetX or 0) / scale, (np.offsetY or 4) / scale)
    icon.texture:SetTexture(MarkTexture(objective))
    icon.text:SetText(progress)
    icon.questTitle = questTitle
    icon:Show()

    activeIcons[unit] = icon
end

function QM:NameplateUnitRemoved(unit)
    if not unit then return end
    local icon = activeIcons[unit]
    if icon then
        ReleaseIcon(icon)
        activeIcons[unit] = nil
    end
end

-- Refresh the text on visible nameplates after progress changes
function QM:UpdateNameplateProgress()
    for unit, icon in pairs(activeIcons) do
        local npcId = GetNpcIdFromGUID(UnitGUID(unit))
        local progress = npcId and GetObjectiveProgress(npcId, unit)
        if progress then
            icon.text:SetText(progress)
        else
            ReleaseIcon(icon)
            activeIcons[unit] = nil
        end
    end
end

function QM:ClearAllNameplateIcons()
    for unit, icon in pairs(activeIcons) do
        ReleaseIcon(icon)
        activeIcons[unit] = nil
    end
end

-- Called when the setting is toggled
function QM:UpdateNameplateVisibility()
    if not QM.db.profile.nameplates or not QM.db.profile.nameplates.enabled then
        self:ClearAllNameplateIcons()
        return
    end
    self:RebuildNameplateLookup()
end

-- ============================================================================
-- Initialization
-- ============================================================================

function QM:InitializeNameplates()
    if NameplateFrame then return end

    -- Nameplate events only exist where the API does
    if not C_NamePlate or not C_NamePlate.GetNamePlateForUnit then
        return
    end

    NameplateFrame = CreateFrame("Frame")
    NameplateFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
    NameplateFrame:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
    NameplateFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
    NameplateFrame:SetScript("OnEvent", function(_, event, unit)
        if event == "NAME_PLATE_UNIT_ADDED" then
            QM:NameplateUnitAdded(unit)
        elseif event == "NAME_PLATE_UNIT_REMOVED" then
            QM:NameplateUnitRemoved(unit)
        elseif event == "PLAYER_TARGET_CHANGED" then
            QM:UpdateTargetQuestIcon()
        end
    end)

    self:RebuildNameplateLookup()
end

-- ============================================================================
-- Target frame icon
-- The same marker on the target portrait, for players who run without
-- nameplates or want confirmation on the current target.
-- ============================================================================

local targetIcon = nil

local function EnsureTargetIcon()
    if targetIcon or not TargetFrame then return targetIcon end

    targetIcon = CreateFrame("Frame", nil, TargetFrame)
    targetIcon:SetSize(ICON_SIZE + 22, ICON_SIZE)
    targetIcon:SetFrameStrata("HIGH")
    targetIcon:SetPoint("BOTTOMLEFT", TargetFrame, "TOPLEFT", 20, -6)

    targetIcon.texture = targetIcon:CreateTexture(nil, "OVERLAY")
    targetIcon.texture:SetSize(ICON_SIZE, ICON_SIZE)
    targetIcon.texture:SetPoint("LEFT")
    targetIcon.texture:SetTexture(ICON_TEXTURE)

    targetIcon.text = targetIcon:CreateFontString(nil, "OVERLAY")
    targetIcon.text:SetFont(QM:GetFont(), 11, "OUTLINE")
    targetIcon.text:SetPoint("LEFT", targetIcon.texture, "RIGHT", 2, 0)
    targetIcon.text:SetTextColor(1, 0.82, 0)

    targetIcon:Hide()
    return targetIcon
end

function QM:UpdateTargetQuestIcon()
    local np = QM.db and QM.db.profile and QM.db.profile.nameplates
    if not np or not np.showOnTarget then
        if targetIcon then targetIcon:Hide() end
        return
    end

    local icon = EnsureTargetIcon()
    if not icon then return end

    if not UnitExists("target") then
        icon:Hide()
        return
    end

    local npcId = GetNpcIdFromGUID(UnitGUID("target"))
    local progress, _, objective
    if npcId then progress, _, objective = GetObjectiveProgress(npcId, "target") end
    if not progress then
        icon:Hide()
        return
    end
    icon.texture:SetTexture(MarkTexture(objective))

    local scale = np.scale or 1.0
    icon:SetScale(scale)
    -- anchored 20 / -6 from the target frame's corner: in the icon's own scale
    icon:ClearAllPoints()
    icon:SetPoint("BOTTOMLEFT", TargetFrame, "TOPLEFT", 20 / scale, -6 / scale)
    icon.text:SetText(progress)
    icon:Show()
end
