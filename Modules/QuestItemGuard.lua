--[[
    QuestMaster - quest items kept safe (2.82.0)
    --------------------------------------------
    The idea from Polestar (fitzforge/polestar, its sell and delete warnings);
    the code is QuestMaster's own.

    An item a quest in the log still needs - one it asks for, the one it hands
    out to use, one it requires to be handed in, and (3.28.0) one QuestieDB
    relates to it otherwise (the item data's related quests, field 15: a keg to
    deliver, a gem to fill):
      sold      at a vendor, the bags are counted when the window opens and after
                each change; an item that went and stands in the vendor's
                buyback list brings a question: buy it back? Yes buys it back
                (a click of the player's, never by itself)
      deleted   the game's own "delete this item?" says which quest needs it
                (a line added to its text - the delete itself stays the game's)
      junk      selling junk (Modules\NPCAutomation.lua) leaves it in the bags

    Settings > Automation, "Protect quest items" (auto.questItemGuard).
    Nothing here has been seen in a game client.
]]

local addonName, QM = ...
local L = QM.L

local G = {}
QM.QuestItemGuard = G

G.POPUP = "QUESTMASTER_QUEST_BUYBACK"
G.DELAY = 0.3          -- the buyback list follows the bag change
G.DELETE_DIALOGS = {DELETE_ITEM = true, DELETE_GOOD_ITEM = true, DELETE_QUEST_ITEM = true,
    DELETE_GOOD_QUEST_ITEM = true}
G.FIRST_BAG, G.LAST_BAG = 0, 4

function G:IsOn()
    local auto = QM.db and QM.db.profile and QM.db.profile.auto
    return not (auto and auto.questItemGuard == false)
end

-- ----------------------------------------------------------------------------
-- Which items the quests in the log need
-- ----------------------------------------------------------------------------

local function AddItem(map, itemId, questId, title)
    itemId = tonumber(itemId)
    if not itemId or itemId <= 0 then return end
    local list = map[itemId]
    if not list then list = {}; map[itemId] = list end
    for _, entry in ipairs(list) do
        if entry.questId == questId then return end
    end
    list[#list + 1] = {questId = questId, title = title}
end

-- questId -> {itemId, ...} from the items' related quests (item field 15), built once
function G:RelatedItems()
    if self.related then return self.related end
    local index = {}
    local items = QM.DB and QM.DB.items
    if type(items) ~= "table" then return index end
    for itemId, row in pairs(items) do
        local quests = type(row) == "table" and row[15]
        if type(quests) == "table" then
            for _, questId in ipairs(quests) do
                local list = index[questId]
                if not list then list = {}; index[questId] = list end
                list[#list + 1] = itemId
            end
        end
    end
    self.related = index
    return index
end

-- itemId -> {{questId, title}, ...}
function G:NeededItems()
    local map = {}
    local DB = QM.DB
    if not (DB and DB.GetQuest) then return map end
    for questId, quest in pairs(QM.activeQuests or {}) do
        local q = DB:GetQuest(questId)
        if q then
            local title = (QM.ShownTitle and QM:ShownTitle(questId, quest.title)) or quest.title or q.title
                or ("#" .. tostring(questId))
            local goals = type(q.objectives) == "table" and q.objectives or {}
            for _, entry in ipairs(type(goals[3]) == "table" and goals[3] or {}) do
                AddItem(map, type(entry) == "table" and entry[1] or entry, questId, title)
            end
            AddItem(map, q.startItem, questId, title)
            for _, id in ipairs(type(q.requiredItems) == "table" and q.requiredItems or {}) do
                AddItem(map, id, questId, title)
            end
            for _, id in ipairs(self:RelatedItems()[questId] or {}) do
                AddItem(map, id, questId, title)
            end
        end
    end
    return map
end

-- The quests that need this item (nil when none)
function G:NeededBy(itemId)
    itemId = tonumber(itemId)
    if not itemId then return nil end
    local list = self:NeededItems()[itemId]
    return list and #list > 0 and list or nil
end

local function Titles(list)
    local names = {}
    for _, entry in ipairs(list or {}) do names[#names + 1] = tostring(entry.title) end
    table.sort(names)   -- (the log's order is the table's: the same item named the same way each time)
    return table.concat(names, ", ")
end
G.Titles = Titles

-- ----------------------------------------------------------------------------
-- The bags
-- ----------------------------------------------------------------------------

local function NumSlots(bag)
    local fn = (C_Container and C_Container.GetContainerNumSlots) or _G.GetContainerNumSlots
    if not fn then return 0 end
    local ok, n = pcall(fn, bag)
    return (ok and tonumber(n)) or 0
end

local function SlotItem(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        if ok and type(info) == "table" then return info.itemID, info.stackCount or 1 end
        return nil
    end
    local id
    if _G.GetContainerItemID then
        local ok, value = pcall(_G.GetContainerItemID, bag, slot)
        if ok then id = value end
    end
    if not id then return nil end
    local count = 1
    if _G.GetContainerItemInfo then
        local ok, _, n = pcall(_G.GetContainerItemInfo, bag, slot)
        if ok and tonumber(n) then count = tonumber(n) end
    end
    return id, count
end

-- How many of each needed item the bags hold
function G:CountNeeded(needed)
    needed = needed or self:NeededItems()
    local counts = {}
    for bag = self.FIRST_BAG, (_G.NUM_BAG_SLOTS or self.LAST_BAG) do
        for slot = 1, NumSlots(bag) do
            local id, count = SlotItem(bag, slot)
            if id and needed[id] then counts[id] = (counts[id] or 0) + (count or 1) end
        end
    end
    return counts
end

-- ----------------------------------------------------------------------------
-- Sold: buy it back?
-- ----------------------------------------------------------------------------

local function ItemIdOf(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- The newest buyback entry of this item: index, link, price
function G:BuybackOf(itemId)
    if not (_G.GetNumBuybackItems and _G.GetBuybackItemLink and _G.GetBuybackItemInfo) then return nil end
    for i = (_G.GetNumBuybackItems() or 0), 1, -1 do
        local link = _G.GetBuybackItemLink(i)
        if ItemIdOf(link) == itemId then
            local _, _, price = _G.GetBuybackItemInfo(i)
            return i, link, tonumber(price) or 0
        end
    end
    return nil
end

local function Money(copper)
    if _G.GetCoinTextureString then
        local ok, text = pcall(_G.GetCoinTextureString, copper)
        if ok and text then return text end
    end
    return tostring(copper) .. "c"
end

-- Buy it back: from the question's Yes, a click
function G:BuyBack(itemId)
    local index, _, price = self:BuybackOf(itemId)
    if not index then
        print(L["MSG_PREFIX"] .. " " .. L["QIG_GONE"])
        return false
    end
    if (_G.GetMoney and _G.GetMoney() or 0) < price then
        print(L["MSG_PREFIX"] .. " " .. L["QIG_NO_MONEY"])
        return false
    end
    if not _G.BuybackItem then return false end
    _G.BuybackItem(index)
    return true
end

local function GamepadOn()
    return QM.Gamepad and QM.Gamepad.IsOn and QM.Gamepad.IsOn() and true or false
end

function G:AskBuyBack(itemId, quests)
    local index, link, price = self:BuybackOf(itemId)
    if not index then return false end
    local text = string.format(L["QIG_BUYBACK"], link or "?", Titles(quests), Money(price))
    -- In the game's gamepad mode its dialogs belong to its focus: a line only
    if GamepadOn() or not (_G.StaticPopupDialogs and _G.StaticPopup_Show) then
        print(L["MSG_PREFIX"] .. " " .. string.format(L["QIG_SOLD_CHAT"], link or "?", Titles(quests)))
        return true
    end
    _G.StaticPopupDialogs[self.POPUP] = _G.StaticPopupDialogs[self.POPUP] or {
        text = "%s",
        button1 = _G.YES or "Yes",
        button2 = _G.NO or "No",
        OnAccept = function(_, data) G:BuyBack(data) end,
        timeout = 0,
        whileDead = false,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    _G.StaticPopup_Show(self.POPUP, text, nil, itemId)
    return true
end

-- After a bag change at the vendor: did a needed item go?
function G:CheckSold()
    if not (self.merchantOpen and self.before and self:IsOn()) then return false end
    local needed = self:NeededItems()
    local now = self:CountNeeded(needed)
    local before = self.before
    self.before = now
    for itemId, n in pairs(before) do
        if (now[itemId] or 0) < n and needed[itemId] then
            return self:AskBuyBack(itemId, needed[itemId])
        end
    end
    return false
end

function G:OnMerchantShow()
    self.merchantOpen = true
    self.before = self:IsOn() and self:CountNeeded() or nil
end

function G:OnMerchantClosed()
    self.merchantOpen, self.before, self.pending = false, nil, false
    if _G.StaticPopup_Hide then pcall(_G.StaticPopup_Hide, self.POPUP) end
end

function G:OnBagsChanged()
    if self.pending or not (self.merchantOpen and self.before) then return end
    self.pending = true
    local function Run()
        G.pending = false
        pcall(G.CheckSold, G)
    end
    if C_Timer and C_Timer.After then C_Timer.After(self.DELAY, Run) else Run() end
end

-- ----------------------------------------------------------------------------
-- Deleted: the game's question says which quest needs it
-- ----------------------------------------------------------------------------

local function CursorItemId()
    if not _G.GetCursorInfo then return nil end
    local kind, id = _G.GetCursorInfo()
    if kind == "item" and type(id) == "number" then return id end
    return nil
end

local function DialogText(dialog)
    local text = dialog and (dialog.text or dialog.Text)
    if not text and dialog and dialog.GetName and dialog:GetName() then text = _G[dialog:GetName() .. "Text"] end
    return text
end

-- Only the dialog's text and height are changed (by the widget's own calls): the game's
-- own resize keeps fields of its own on the dialog and is not called from here
function G:OnStaticPopupShow(which)
    if not (self.DELETE_DIALOGS[which] and self:IsOn()) then return false end
    local itemId = CursorItemId()
    local quests = itemId and self:NeededBy(itemId)
    if not quests then return false end
    local dialog = _G.StaticPopup_FindVisible and _G.StaticPopup_FindVisible(which)
    local text = DialogText(dialog)
    if not (text and text.GetText and text.SetText) then return false end
    local before = text.GetStringHeight and text:GetStringHeight() or 0
    local height = dialog.GetHeight and dialog:GetHeight() or 0
    text:SetText((text:GetText() or "") .. "\n\n|cffffd100" .. L["QIG_NEEDED_FOR"] .. " " .. Titles(quests) .. "|r")
    local after = text.GetStringHeight and text:GetStringHeight() or before
    if dialog.SetHeight and after > before then dialog:SetHeight(height + (after - before)) end
    return true
end

-- ----------------------------------------------------------------------------
-- Start
-- ----------------------------------------------------------------------------

function G:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("MERCHANT_SHOW")
    frame:RegisterEvent("MERCHANT_CLOSED")
    frame:RegisterEvent("BAG_UPDATE_DELAYED")
    frame:SetScript("OnEvent", function(_, event)
        if event == "MERCHANT_SHOW" then
            pcall(G.OnMerchantShow, G)
        elseif event == "MERCHANT_CLOSED" then
            pcall(G.OnMerchantClosed, G)
        else
            G:OnBagsChanged()
        end
    end)
    self.frame = frame
    if hooksecurefunc and _G.StaticPopup_Show then
        hooksecurefunc("StaticPopup_Show", function(which) pcall(G.OnStaticPopupShow, G, which) end)
    end
end

G:Initialize()
