--[[
    QuestMaster - loot a group member still needs (3.13.0)
    ------------------------------------------------------
    When a loot window or a loot roll holds an item a group member's quest
    still asks for (their quests through party sync, the item through the
    quest database), a line in the chat: "[Boar Ribs]: Ana still needs it
    (Shiny Bauble)". Only words on the screen - nothing is passed, rolled or
    said in the group's chat. Once for each item and loot.

    Settings > Group & chat (partySync.lootNeeds, on; needs party sync).

    The idea is Polestar's (github.com/fitzforge/polestar, its party loot
    hint); the code is QuestMaster's own.
]]

local addonName, QM = ...
local L = QM.L

local Loot = {}
QM.PartyLoot = Loot

local function Pass(ok, ...) if not ok then return nil end return ... end
local function Call(fn, ...) if type(fn) ~= "function" then return nil end return Pass(pcall(fn, ...)) end
local function G(name) return _G[name] end

function Loot:Enabled()
    local p = QM.db and QM.db.profile and QM.db.profile.partySync
    return p ~= nil and p.enabled ~= false and p.lootNeeds ~= false
end

-- The item IDs a quest asks for, from the database ({id} or {id, text} entries, nested lists)
function Loot.QuestItems(questId)
    local DB = QM.DB
    if not (DB and DB.GetQuest) then return {} end
    local quest = Call(DB.GetQuest, DB, questId)
    local out = {}
    local function Add(value)
        if type(value) == "number" and value > 0 then out[value] = true
        elseif type(value) == "table" then
            if type(value[1]) == "number" and type(value[2]) ~= "number" then out[value[1]] = true
            else for _, v in ipairs(value) do Add(v) end end
        end
    end
    if type(quest) == "table" then
        if type(quest.objectives) == "table" then Add(quest.objectives[3]) end
        -- (the same fields the tracker's quest items are read from: QuestItemFromDatabase)
        Add(quest.requiredItems)
    end
    return out
end

-- Who in the group still needs an item: {{name, title}}, by name
function Loot:Needs(itemId)
    local list = {}
    if not itemId then return list end
    for name, data in pairs(QM.partyQuests or {}) do
        for questId, quest in pairs(type(data) == "table" and data.quests or {}) do
            if type(quest) == "table" and not quest.isComplete and Loot.QuestItems(questId)[itemId] then
                local title = quest.title or (QM.DB and QM.DB.QuestTitle and Call(QM.DB.QuestTitle, QM.DB, questId)) or tostring(questId)
                list[#list + 1] = {name = name, title = title}
                break
            end
        end
    end
    table.sort(list, function(a, b) return tostring(a.name) < tostring(b.name) end)
    return list
end

local function ItemId(link)
    if type(link) ~= "string" then return nil end
    return tonumber(link:match("item:(%d+)"))
end

-- One item: a line for each who needs it
function Loot:Tell(link)
    local itemId = ItemId(link)
    if not itemId then return 0 end
    local said = 0
    for _, need in ipairs(self:Needs(itemId)) do
        print((L["MSG_PREFIX"] or "QuestMaster:") .. " " .. string.format(L["PARTY_LOOT_NEEDS"], link, need.name, need.title))
        said = said + 1
    end
    return said
end

function Loot:OnLoot()
    if not self:Enabled() or (tonumber(Call(G("GetNumGroupMembers"))) or 0) == 0 then return 0 end
    local said, seen = 0, {}
    for slot = 1, tonumber(Call(G("GetNumLootItems"))) or 0 do
        local link = Call(G("GetLootSlotLink"), slot)
        local id = ItemId(link)
        if id and not seen[id] then
            seen[id] = true
            said = said + self:Tell(link)
        end
    end
    return said
end

function Loot:OnRoll(rollId)
    if not self:Enabled() then return 0 end
    return self:Tell(Call(G("GetLootRollItemLink"), rollId))
end

function Loot:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local watch = CreateFrame("Frame")
    pcall(watch.RegisterEvent, watch, "LOOT_OPENED")
    pcall(watch.RegisterEvent, watch, "START_LOOT_ROLL")
    watch:SetScript("OnEvent", function(_, event, a1)
        if event == "LOOT_OPENED" then pcall(Loot.OnLoot, Loot) else pcall(Loot.OnRoll, Loot, a1) end
    end)
end

Loot:Initialize()
