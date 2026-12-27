--[[
    QuestMaster Quest Tooltips
    --------------------------
    What your quests want from the thing under the mouse, in its tooltip:

      a mob      - killed for a quest ("Darkhound  2/5"), or dropping an item
                   a quest needs ("Darkhound Blood  2/5", marked as a drop)
      an NPC     - the quests it offers you right now, and the ones of yours
                   it takes back
      an item    - the quests that need it, with progress, and the quest it
                   starts

    Everything is matched by ID from the bundled database (creature, item and
    quest IDs), so it works in every client language; the words and numbers
    shown are the quest log's own. The lookup is built from the quest log and
    rebuilt only when that changes - a tooltip costs a few table reads.

    Replaces the tooltip code that lived in QuestMaster.lua: it matched items
    by name with a Lua pattern, called every item "Quest Item" in English and
    added a line saying drop rates vary.
]]

local addonName, QM = ...
local L = QM.L

QM.QuestTooltips = QM.QuestTooltips or {}
local TT = QM.QuestTooltips

-- In instances the newest clients hand some unit values out as "secret": an
-- addon may pass them on but not read them, and trying taints and errors
-- (report: "attempt to perform string conversion on a secret string
-- value"). Such a value counts as unknown.
local function Secret(value) return issecretvalue ~= nil and issecretvalue(value) == true end
local function Readable(value) if Secret(value) then return nil end return value end

local ICON_OFFER = "|TInterface\\GossipFrame\\AvailableQuestIcon:0|t"
local ICON_HANDIN = "|TInterface\\GossipFrame\\ActiveQuestIcon:0|t"

local function QuestBadge(handin)
    if QM.UI and QM.UI.IsAstral and QM.UI.IsAstral() then
        return QM.UI.InlineIcon(handin and "atlas_ask" or "atlas_bang", 15)
    end
    return handin and ICON_HANDIN or ICON_OFFER
end

local function Settings()
    local p = QM.db and QM.db.profile
    return (p and p.tooltips) or {}
end

-- ============================================================================
-- Lookup: built from the quest log, rebuilt when it changes
-- ============================================================================

function TT:Invalidate() self.lookup = nil end

-- objective index in the quest log for a database goal: creatures first,
-- then objects, then items - the order the log lists them in
function TT:Build()
    if self.lookup then return self.lookup end
    local lookup = {kill = {}, drop = {}, item = {}, handIn = {}}
    local DB = QM.DB
    if not (DB and DB.GetQuest) then return lookup end

    local function Add(map, id, entry)
        map[id] = map[id] or {}
        table.insert(map[id], entry)
    end

    for questId, quest in pairs(QM.activeQuests or {}) do
        local dbQuest = DB:GetQuest(questId)
        local goals = dbQuest and dbQuest.objectives
        if goals and not quest.isComplete then
            -- The line the map gives a creature or item; the database's order
            -- only when nothing is known
            local function LineOf(kind, id, fallback)
                return (QM.ObjectiveLineOf and QM:ObjectiveLineOf(questId, kind, id)) or fallback
            end
            local index = 0
            for _, entry in ipairs(goals[1] or {}) do
                index = index + 1
                if entry[1] then Add(lookup.kill, entry[1], {questId = questId, objIndex = LineOf("npc", entry[1], index)}) end
            end
            -- The kill credit's creatures (several for one line)
            if QM.KillCreditTargets then
                for _, target in ipairs(QM:KillCreditTargets(quest, goals)) do
                    Add(lookup.kill, target[1], {questId = questId, objIndex = LineOf("npc", target[1], target[2])})
                end
            end
            for _ in ipairs(goals[2] or {}) do index = index + 1 end
            for _, entry in ipairs(goals[3] or {}) do
                index = index + 1
                local itemId = entry[1]
                if itemId then
                    local line = LineOf("item", itemId, index)
                    Add(lookup.item, itemId, {questId = questId, objIndex = line})
                    local item = DB.GetItem and DB:GetItem(itemId)
                    for _, npcId in ipairs(item and item.droppedBy or {}) do
                        Add(lookup.drop, npcId, {questId = questId, objIndex = line, itemId = itemId})
                    end
                end
            end
        end
        -- Who takes it back
        for _, npcId in ipairs(dbQuest and dbQuest.enders and dbQuest.enders.npcs or {}) do
            Add(lookup.handIn, npcId, {questId = questId})
        end
    end
    self.lookup = lookup
    return lookup
end

-- ============================================================================
-- Lines
-- ============================================================================

local function Progress(obj)
    if obj and obj.current and obj.required and obj.required > 1 then
        local done = obj.current >= obj.required
        return string.format("  %s%d/%d|r", done and "|cFF5FD07A" or "|cFFFFD700", obj.current, obj.required)
    end
    return ""
end

local function ObjectiveText(obj)
    local text = obj and (obj.description or obj.text) or ""
    return (text:gsub(":%s*%d+%s*/%s*%d+%s*$", ""))
end

-- A drop chance as people say it: 34%, 4.5%, 0.3%
function TT.FormatRate(rate)
    if rate >= 9.95 then return string.format("%d%%", math.floor(rate + 0.5)) end
    if rate >= 0.95 then return (string.format("%.1f", rate):gsub("%.0$", "")) .. "%" end
    return (string.format("%.2f", rate):gsub("0$", "")) .. "%"
end

-- Lines for a creature or NPC, as {text, r, g, b}
function TT:UnitLines(npcId)
    local lines, seen = {}, {}
    if not npcId then return lines end
    local lookup = self:Build()
    local quests = QM.activeQuests or {}
    local showObjectives = Settings().showObjectives ~= false

    -- "drops 34%": the chance from the drop table, where it knows one
    local function DropText(entry)
        local rate = QM.DB and QM.DB.GetDropRate and QM.DB:GetDropRate(entry.itemId, npcId)
        if not rate then return L["TT_DROPS"] end
        return L["TT_DROPS"] .. " " .. TT.FormatRate(rate)
    end

    -- the quests whose title we write: the game's own rows for them can go (TT:GameRow)
    lines.covered = {}
    local function Objective(entry, isDrop)
        local quest = quests[entry.questId]
        local obj = quest and quest.objectives and quest.objectives[entry.objIndex]
        local key = entry.questId .. ":" .. entry.objIndex
        if not obj or obj.finished or seen[key] then return end
        seen[key] = true
        if not seen["q" .. entry.questId] then
            seen["q" .. entry.questId] = true
            lines.questEnd = lines.questEnd or {}
            lines[#lines + 1] = {(QM.WithQuestId and QM:WithQuestId(quest.title or "?", entry.questId)) or quest.title or "?", 1, 0.82, 0}
            lines.covered[entry.questId] = true
        end
        if showObjectives then
            local text = "  " .. ObjectiveText(obj) .. Progress(obj)
            if isDrop then text = text .. "  |cFF888888(" .. DropText(entry) .. ")|r" end
            lines[#lines + 1] = {text, 0.9, 0.9, 0.9}
        end
        lines.questEnd[entry.questId] = #lines
    end
    for _, entry in ipairs(lookup.kill[npcId] or {}) do Objective(entry, false) end
    for _, entry in ipairs(lookup.drop[npcId] or {}) do Objective(entry, true) end

    if Settings().showGivers ~= false then
        -- Yours to hand in here
        for _, entry in ipairs(lookup.handIn[npcId] or {}) do
            local quest = quests[entry.questId]
            if quest and not seen["h" .. entry.questId] then
                seen["h" .. entry.questId] = true
                local colour = quest.isComplete and "|cFF5FD07A" or "|cFF9A9AA2"
                lines[#lines + 1] = {QuestBadge(true) .. " " .. L["TT_HANDIN"] .. " " .. colour .. (quest.title or "?") .. "|r", 1, 1, 1}
            end
        end
        -- What it offers you now
        local DB = QM.DB
        local npc = DB and DB.GetNPC and DB:GetNPC(npcId)
        local raw = DB and (DB.questData or DB.quests)
        if npc and npc.questsGiven and QM.CanAcceptQuest and raw then
            local level = (QM.PlayerLevel and QM:PlayerLevel()) or (UnitLevel and UnitLevel("player")) or 1
            local _, race = UnitRace and UnitRace("player")
            local _, class = UnitClass and UnitClass("player")
            local faction = UnitFactionGroup and UnitFactionGroup("player")
            for _, questId in ipairs(npc.questsGiven) do
                local data = raw[questId]
                if data and not quests[questId] and not (QM.IsQuestCompleted and QM:IsQuestCompleted(questId))
                    and not (QM.IsQuestHidden and QM:IsQuestHidden(questId))
                    and QM:CanAcceptQuest(data, level, faction, race, class) then
                    local info = DB:GetQuest(questId)
                    local title = info and (info.title or info.name) or ("#" .. questId)
                    local qLevel = info and (info.questLevel or info.level)
                    local repeats = QM.QuestRepeatText and QM:QuestRepeatText(questId)
                    if QM.WithQuestId then title = QM:WithQuestId(title, questId) or title end
                    lines[#lines + 1] = {QuestBadge(false) .. " " .. L["TT_OFFERS"] .. " |cFFFFFFFF" .. title .. "|r"
                        .. (qLevel and string.format(" |cFF888888(%d)|r", qLevel) or "")
                        .. (repeats and ("  |cFF73BFFF" .. repeats .. "|r") or ""), 1, 1, 1}
                    -- where it leads (Questie's "next in chain")
                    local chain = QM.NextInChainText and QM:NextInChainText(questId)
                    if chain then lines[#lines + 1] = {"     |cFF888888" .. chain .. "|r", 1, 1, 1} end
                end
            end
        end
    end
    return lines
end

-- Lines for an item
function TT:ItemLines(itemId)
    local lines = {}
    if not itemId then return lines end
    local lookup = self:Build()
    local quests = QM.activeQuests or {}
    for _, entry in ipairs(lookup.item[itemId] or {}) do
        local quest = quests[entry.questId]
        local obj = quest and quest.objectives and quest.objectives[entry.objIndex]
        if quest then
            lines[#lines + 1] = {(quest.title or "?") .. Progress(obj), 1, 0.82, 0}
        end
    end
    local DB = QM.DB
    local item = DB and DB.GetItem and DB:GetItem(itemId)
    local starts = item and item.startQuest
    if type(starts) == "table" then starts = starts[1] end
    if starts and not quests[starts] and not (QM.IsQuestCompleted and QM:IsQuestCompleted(starts)) then
        local info = DB:GetQuest(starts)
        local title = info and (info.title or info.name) or ("#" .. starts)
        lines[#lines + 1] = {QuestBadge(false) .. " " .. L["TT_STARTS"] .. " |cFFFFFFFF" .. title .. "|r", 1, 1, 1}
    end
    return lines
end

-- ============================================================================
-- Tooltip hooks
-- ============================================================================

local function NpcIdFromGUID(guid)
    if Secret(guid) or type(guid) ~= "string" then return nil end
    local unitType, _, _, _, _, npcId = strsplit("-", guid)
    if unitType ~= "Creature" and unitType ~= "Vehicle" then return nil end
    return tonumber(npcId)
end

-- line: {text, r, g, b} or, with right = "...", a two-column line
local function AddLines(tooltip, lines)
    if #lines == 0 then return false end
    for _, line in ipairs(lines) do
        if line.right then
            tooltip:AddDoubleLine(line[1], line.right, line[2], line[3], line[4], 1, 1, 1)
        else
            tooltip:AddLine(line[1], line[2], line[3], line[4])
        end
    end
    tooltip:Show()
    return true
end

-- Settings > Advanced > IDs in tooltips (Questie: enableTooltipsNPCID, ...ItemID, ...ObjectID)
function TT.IdLine(kind, id)
    local s = Settings()
    local on = (kind == "npc" and s.showNpcIds) or (kind == "item" and s.showItemIds) or (kind == "object" and s.showObjectIds)
        or (kind == "spell" and s.showSpellIds)
    if not (on and id) then return nil end
    local label = ({npc = "TT_NPC_ID", item = "TT_ITEM_ID", object = "TT_OBJECT_ID", spell = "TT_SPELL_ID"})[kind]
    return {L[label], 0.55, 0.55, 0.6, right = tostring(id)}
end

-- ----------------------------------------------------------------------------
-- 2.67.0: the group's progress, group members without QuestMaster too (the idea from
-- Questie 12.6, Tooltips\Forever.lua). The game writes it into its own quest rows: a
-- QuestTitle row, a QuestPlayer row per member, that member's QuestObjective rows. Those
-- rows are left out for a quest we write ourselves (TT:GameRow), which took the group's
-- progress with them: it is written back here, under that quest.
-- ----------------------------------------------------------------------------

local function PublicTable(value)
    if type(value) ~= "table" or Secret(value) then return false end
    return not (issecrettable and issecrettable(value))
end

-- The unit of a group member by GUID: the row has the name without its realm
local function GroupMember(guid)
    if Secret(guid) or type(guid) ~= "string" or not GetNumSubgroupMembers then return nil end
    if UnitGUID and guid == Readable(UnitGUID("player")) then return nil end
    for index = 1, GetNumSubgroupMembers() do
        local unit = "party" .. index
        if Readable(UnitGUID(unit)) == guid then return unit end
    end
    return nil
end

-- {[questId] = {{unit =, objectives = {{text =, done =}}}, ...}}; nil when anything in the
-- rows may not be read: the game's own rows are all there is then
function TT.GroupProgress(rows)
    local types = Enum and Enum.TooltipDataLineType
    if not (types and PublicTable(rows)) then return nil end
    local progress, member, questId = {}, nil, nil
    for _, row in ipairs(rows) do
        if not PublicTable(row) or Secret(row.type) then return nil end
        if row.type == types.QuestTitle then
            questId, member = row.id, nil
            if Secret(questId) then return nil end
        elseif row.type == types.QuestPlayer then
            member = nil
            local unit = GroupMember(row.guid)
            if unit and type(questId) == "number" then
                member = {unit = unit, objectives = {}}
                progress[questId] = progress[questId] or {}
                table.insert(progress[questId], member)
            end
        elseif row.type == types.QuestObjective and member then
            local text, got, needed = row.leftText, row.numFulfilled, row.numRequired
            if Secret(text) or Secret(got) or Secret(needed) then return nil end
            if type(text) == "string" then
                table.insert(member.objectives, {text = text,
                    done = type(got) == "number" and type(needed) == "number" and needed > 0 and got >= needed})
            end
        end
    end
    return progress
end

local function MemberName(unit)
    local name = UnitName and Readable((UnitName(unit)))
    if not name then return nil end
    local _, class = nil, nil
    if UnitClass then _, class = UnitClass(unit) end
    local colour = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[Readable(class) or ""]
    if colour and colour.colorStr then return "|c" .. colour.colorStr .. name .. "|r" end
    return name
end

-- Under each quest of ours the group's lines; returns how many were added
function TT:AddGroupProgress(lines, tooltip, data)
    if Settings().partyProgress == false or not (lines.covered and lines.questEnd) then return 0 end
    -- the game's rows are still there with these off: they say it themselves
    if Settings().replaceGameRows == false or Settings().showObjectives == false then return 0 end
    if GetNumGroupMembers and (Readable(GetNumGroupMembers()) or 0) > 5 then return 0 end
    -- only where the game's rows are really left out
    local covered = self:CoveredByUs(tooltip)
    if not covered then return 0 end
    local source = data
    if not PublicTable(source) then
        local info = Readable(tooltip.processingInfo)
        source = PublicTable(info) and Readable(info.tooltipData) or nil
    end
    if not PublicTable(source) then return 0 end
    local progress = TT.GroupProgress(Readable(source.lines))
    if not progress then return 0 end
    -- from the last quest up: what is put in does not move what is still to come
    local order = {}
    for questId in pairs(progress) do
        if covered[questId] and lines.questEnd[questId] then order[#order + 1] = questId end
    end
    table.sort(order, function(a, b) return lines.questEnd[a] > lines.questEnd[b] end)
    local added = 0
    for _, questId in ipairs(order) do
        local at = lines.questEnd[questId]
        local block = {}
        for _, member in ipairs(progress[questId]) do
            local name = MemberName(member.unit)
            if name then
                for _, objective in ipairs(member.objectives) do
                    local r, g, b = 0.7, 0.72, 0.76
                    if objective.done then r, g, b = 0.37, 0.82, 0.48 end
                    block[#block + 1] = {"  " .. name .. ": " .. objective.text, r, g, b}
                end
            end
        end
        for n = #block, 1, -1 do table.insert(lines, at + 1, block[n]) end
        added = added + #block
    end
    return added
end

function TT:OnUnit(tooltip, data)
    if Settings().enabled == false or not tooltip.GetUnit then return end
    local _, unit = tooltip:GetUnit()
    if not unit or Secret(unit) or Readable(UnitIsPlayer and UnitIsPlayer(unit)) then return end
    local npcId = NpcIdFromGUID(Readable(UnitGUID(unit)))
    local lines = self:UnitLines(npcId)
    pcall(self.AddGroupProgress, self, lines, tooltip, data)
    local idLine = TT.IdLine("npc", npcId)
    if idLine then lines[#lines + 1] = idLine end
    return AddLines(tooltip, lines)
end

function TT:OnItem(tooltip)
    if not tooltip.GetItem then return end
    -- the gear help's upgrade line has its own switch (Modules/Gear.lua)
    if QM.Gear then pcall(QM.Gear.OnTooltip, QM.Gear, tooltip) end
    if Settings().enabled == false then return end
    local _, link = tooltip:GetItem()
    link = Readable(link)
    local itemId = type(link) == "string" and tonumber(link:match("item:(%d+)"))
    local lines = self:ItemLines(itemId)
    local idLine = TT.IdLine("item", itemId)
    if idLine then lines[#lines + 1] = idLine end
    return AddLines(tooltip, lines)
end

-- A world object (a chest, a book): its tooltip has the name only, so the ID is found by the
-- name, as Questie does - one when the name is the database's only object of that name, the first
-- and how many there are otherwise
function TT:OnObject(tooltip, data)
    if Settings().enabled == false or not Settings().showObjectIds then return end
    if tooltip ~= GameTooltip or (tooltip.IsForbidden and tooltip:IsForbidden()) then return end
    data = Readable(data)
    local lines = type(data) == "table" and Readable(data.lines)
    local first = type(lines) == "table" and Readable(lines[1])
    local name = type(first) == "table" and Readable(first.leftText)
    if type(name) ~= "string" or name == "" then return end
    local DB = QM.DB
    local ids = DB and DB.ObjectIdsByName and DB:ObjectIdsByName(name)
    if not (ids and ids[1]) then return end
    local text = #ids > 1 and string.format("%d (%d)", ids[1], #ids) or tostring(ids[1])
    tooltip:AddDoubleLine(L["TT_OBJECT_ID"], text, 0.55, 0.55, 0.6, 1, 1, 1)
    tooltip:Show()
end

-- A spell's ID (Questie's enableTooltipsSpellID). On WoW Forever the ID may
-- be secret: then it is only handed to the tooltip, never read (as Questie)
function TT:OnSpell(tooltip, spellId)
    if Settings().enabled == false or not Settings().showSpellIds then return end
    if not tooltip or (tooltip.IsForbidden and tooltip:IsForbidden()) then return end
    if issecretvalue and issecretvalue(spellId) then
        pcall(tooltip.AddDoubleLine, tooltip, L["TT_SPELL_ID"], spellId, 0.55, 0.55, 0.6, 1, 1, 1)
    elseif type(spellId) == "number" then
        tooltip:AddDoubleLine(L["TT_SPELL_ID"], tostring(spellId), 0.55, 0.55, 0.6, 1, 1, 1)
    else
        return
    end
    tooltip:Show()
end

-- ============================================================================
-- The game's own quest rows (MoP Classic, WoW Forever)
-- ============================================================================
-- These clients write a quest's title and objectives into a unit's tooltip
-- themselves, and ours came under them: every quest twice. As Questie does,
-- the game's row goes where ours says the same - a title row of a quest we
-- write, and the rows under it. Where the data is secret (in instances, the
-- game hands addons nothing readable) or the quest is not one of ours, the
-- game's rows stay as they are. Settings > General > Tooltips can keep them.
local gameRows = {}   -- for the tooltip being built: the unit's covered quests, the last title's answer

local function GameRowsWanted(tooltip)
    if tooltip ~= GameTooltip or (tooltip.IsForbidden and tooltip:IsForbidden()) then return false end
    local s = Settings()
    return s.enabled ~= false and s.replaceGameRows ~= false and s.showObjectives ~= false
end

-- The quests our lines cover for the unit this tooltip is about; nil when it cannot be told
function TT:CoveredByUs(tooltip)
    if gameRows.covered ~= nil then return gameRows.covered or nil end
    gameRows.covered = false
    if IsInInstance and Readable(IsInInstance()) then return nil end
    local info = Readable(tooltip.processingInfo)
    local data = type(info) == "table" and Readable(info.tooltipData)
    if type(data) ~= "table" then return nil end
    local kind = Readable(data.type)
    if not (Enum and Enum.TooltipDataType and kind == Enum.TooltipDataType.Unit) then return nil end
    local npcId = NpcIdFromGUID(Readable(data.guid))
    if not npcId then return nil end
    local lines = self:UnitLines(npcId)
    gameRows.covered = lines.covered or false
    return gameRows.covered or nil
end

-- true: the game's row is left out (ours says it)
function TT:GameRow(tooltip, lineData, rowType)
    if not GameRowsWanted(tooltip) then return nil end
    if rowType == "QuestTitle" then
        gameRows.hide = false
        local covered = self:CoveredByUs(tooltip)
        local id = type(lineData) == "table" and Readable(lineData.id)
        if covered and type(id) == "number" and covered[id] then gameRows.hide = true end
        return gameRows.hide or nil
    end
    -- an objective or a group member's progress: as its title
    return gameRows.hide or nil
end

function TT:InstallGameRows()
    if self.gameRowsInstalled then return end
    if not (TooltipDataProcessor and TooltipDataProcessor.AddLinePreCall and Enum and Enum.TooltipDataLineType) then return end
    self.gameRowsInstalled = true
    if GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipCleared", function() wipe(gameRows) end)
    end
    for _, rowType in ipairs({"QuestTitle", "QuestObjective", "QuestPlayer"}) do
        local lineType = Enum.TooltipDataLineType[rowType]
        if lineType then
            TooltipDataProcessor.AddLinePreCall(lineType, function(tooltip, lineData)
                local ok, hide = pcall(TT.GameRow, TT, tooltip, lineData, rowType)
                if ok and hide then return true end
            end)
        end
    end
end

-- A quest link clicked in the chat (Questie: QuestLinks\Link.lua): under the game's own lines,
-- what QuestMaster knows of the quest - how it stands, its level, who gives it and who takes it,
-- the quests before and after it, its text (the journal's details, Modules\Journal.lua)
function TT:OnQuestLink(tooltip, link)
    if Settings().questLinks == false or type(link) ~= "string" then return false end
    local questId = tonumber(link:match("^quest:(%d+)"))
    if not (questId and QM.Journal and QM.Journal.Details) then return false end
    local ok, title, lines = pcall(QM.Journal.Details, QM.Journal, questId)
    if not (ok and type(lines) == "table" and #lines > 0) then return false end
    tooltip:AddLine(" ")
    for _, line in ipairs(lines) do tooltip:AddLine(line, 1, 1, 1, true) end
    tooltip:Show()
    return true
end

-- Installed once, whatever the setting: switching tooltips on later then
-- works without a reload (the hooks check the setting each time)
function TT:Install()
    if self.installed then return end
    self.installed = true
    self:InstallGameRows()
    if ItemRefTooltip and hooksecurefunc and ItemRefTooltip.SetHyperlink then
        hooksecurefunc(ItemRefTooltip, "SetHyperlink", function(tooltip, link) pcall(TT.OnQuestLink, TT, tooltip, link) end)
    end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip, data)
            if tooltip == GameTooltip then TT:OnUnit(tooltip, data) end
        end)
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip)
            if tooltip == GameTooltip or tooltip == ItemRefTooltip then TT:OnItem(tooltip) end
        end)
        if Enum.TooltipDataType.Object then
            TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Object, function(tooltip, data)
                pcall(TT.OnObject, TT, tooltip, data)
            end)
        end
        if Enum.TooltipDataType.Spell then
            TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Spell, function(tooltip, data)
                if (tooltip == GameTooltip or tooltip == ItemRefTooltip) and type(data) == "table"
                    and not (issecrettable and issecrettable(data)) then
                    pcall(TT.OnSpell, TT, tooltip, data.id)
                end
            end)
        end
        return
    end
    -- Clients that still have the old script types: ask before hooking
    local function Hook(frame, scriptType, handler)
        if not frame or (frame.HasScript and not frame:HasScript(scriptType)) then return end
        pcall(frame.HookScript, frame, scriptType, handler)
    end
    Hook(GameTooltip, "OnTooltipSetUnit", function(tooltip) TT:OnUnit(tooltip) end)
    Hook(GameTooltip, "OnTooltipSetItem", function(tooltip) TT:OnItem(tooltip) end)
    Hook(ItemRefTooltip, "OnTooltipSetItem", function(tooltip) TT:OnItem(tooltip) end)
    local function Spell(tooltip)
        if not tooltip.GetSpell then return end
        local _, spellId = tooltip:GetSpell()
        pcall(TT.OnSpell, TT, tooltip, spellId)
    end
    Hook(GameTooltip, "OnTooltipSetSpell", Spell)
    Hook(ItemRefTooltip, "OnTooltipSetSpell", Spell)
end

function QM:InitializeQuestTooltips()
    TT:Install()
    -- The quest log changed: the lookup is built again on the next tooltip
    if hooksecurefunc and QM.RebuildNameplateLookup then
        hooksecurefunc(QM, "RebuildNameplateLookup", function() TT:Invalidate() end)
    end
    if type(CreateFrame) == "function" then
        local frame = CreateFrame("Frame")
        -- Not on every QUEST_LOG_UPDATE: that fires many times a second, and a
        -- change in the log reaches the hook above once the scan sees it
        for _, event in ipairs({"QUEST_ACCEPTED", "QUEST_REMOVED", "PLAYER_LEVEL_UP"}) do
            pcall(frame.RegisterEvent, frame, event)
        end
        frame:SetScript("OnEvent", function() TT:Invalidate() end)
        TT.frame = frame
    end
end
