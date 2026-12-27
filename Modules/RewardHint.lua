--[[
    QuestMaster reward hint
    -----------------------
    Marks, on the game's own quest window, the reward that sells for the most
    at a vendor - a gold tint and a coin on its button - so that the choice
    between several rewards is a matter of one glance when the aim is gold.

    Asked for by a player (Nerdizio): "quest rewards with the highest
    monetary value marked with a frame or coin".

    What it shows and what it does not:
      - It only ever marks. It never picks the reward, never turns one in;
        the quest automation waits for the player's choice when there is
        more than one reward.
      - The value is the vendor price (11th return of GetItemInfo) times the
        number of items offered. An item the client has not cached yet has no
        price: nothing is marked until every reward is known (the client
        announces them with GET_ITEM_INFO_RECEIVED) - a guess would be worse
        than no hint.
      - With one reward, with no vendor value at all, or with rewards that
        all sell for the same, there is nothing to tell apart: no mark.

    Where it appears: the quest window at the NPC when a quest is offered and
    when it is handed in (the choice is only made at the hand-in, but seeing
    it earlier tells whether the quest is worth it). Setting: Settings >
    Automation > "Mark the most valuable reward" (on by default - it spends
    nothing and takes nothing).
]]

local addonName, QM = ...

QM.RewardHint = QM.RewardHint or {}
local Hint = QM.RewardHint

local COIN = "Interface\\AddOns\\QuestMaster\\Media\\Icons\\coin"
local GOLD = {1, 0.82, 0.2}
local MAX_ATTEMPTS = 12       -- how often an item that is not cached yet is asked for

local EVENTS = {
    "QUEST_DETAIL", "QUEST_COMPLETE", "QUEST_ITEM_UPDATE",
    "GET_ITEM_INFO_RECEIVED", "QUEST_FINISHED",
}

Hint.marked = {}              -- the buttons that carry a mark now
Hint.attempts = 0
Hint.pending = false

-- Which rewards are the best: prices[i] is the value of choice i, in copper
-- (nil = not known yet). Returns a set {[index] = true}, or nil with the
-- reason ("one", "unknown", "none", "equal").
function Hint.PickBest(prices, count)
    if type(count) ~= "number" or count < 2 then return nil, "one" end
    local best = 0
    for i = 1, count do
        local price = prices[i]
        if type(price) ~= "number" then return nil, "unknown" end
        if price > best then best = price end
    end
    if best <= 0 then return nil, "none" end
    local set, winners, equal = {}, 0, true
    for i = 1, count do
        if prices[i] == best then set[i] = true; winners = winners + 1 end
        if prices[i] ~= prices[1] then equal = false end
    end
    if equal then return nil, "equal" end
    return set
end

function Hint:Enabled()
    local auto = QM.db and QM.db.profile and QM.db.profile.auto
    return not (auto and auto.markBestReward == false)
end

-- Vendor value of the reward `index`, or nil while the client does not know it
local function RewardValue(index)
    if not (_G.GetQuestItemLink and _G.GetItemInfo) then return nil end
    local okLink, link = pcall(_G.GetQuestItemLink, "choice", index)
    if not okLink or not link then return nil end
    local ok, _, _, _, _, _, _, _, _, _, _, price = pcall(_G.GetItemInfo, link)
    if not ok or type(price) ~= "number" then return nil end
    local count = 1
    if _G.GetQuestItemInfo then
        local okInfo, _, _, number = pcall(_G.GetQuestItemInfo, "choice", index)
        if okInfo and type(number) == "number" and number > 0 then count = number end
    end
    return price * count
end

-- The button of the reward `index` on the game's quest window
local function RewardButton(index)
    return _G["QuestInfoRewardsFrameQuestInfoItem" .. index]
end

local function Marker(button)
    if button.questMasterBest then return button.questMasterBest end
    local mark = CreateFrame("Frame", nil, button)
    mark:SetAllPoints(button)
    if button.GetFrameLevel and mark.SetFrameLevel then mark:SetFrameLevel(button:GetFrameLevel() + 4) end

    mark.tint = mark:CreateTexture(nil, "BACKGROUND")
    mark.tint:SetPoint("TOPLEFT", button, "TOPLEFT", -2, 2)
    mark.tint:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 2, -2)
    mark.tint:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.14)

    -- The gold hairline round it
    mark.edges = {}
    for n = 1, 4 do
        local edge = mark:CreateTexture(nil, "BORDER")
        edge:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.85)
        mark.edges[n] = edge
    end
    mark.edges[1]:SetPoint("TOPLEFT", mark.tint, "TOPLEFT"); mark.edges[1]:SetPoint("TOPRIGHT", mark.tint, "TOPRIGHT"); mark.edges[1]:SetHeight(1)
    mark.edges[2]:SetPoint("BOTTOMLEFT", mark.tint, "BOTTOMLEFT"); mark.edges[2]:SetPoint("BOTTOMRIGHT", mark.tint, "BOTTOMRIGHT"); mark.edges[2]:SetHeight(1)
    mark.edges[3]:SetPoint("TOPLEFT", mark.tint, "TOPLEFT"); mark.edges[3]:SetPoint("BOTTOMLEFT", mark.tint, "BOTTOMLEFT"); mark.edges[3]:SetWidth(1)
    mark.edges[4]:SetPoint("TOPRIGHT", mark.tint, "TOPRIGHT"); mark.edges[4]:SetPoint("BOTTOMRIGHT", mark.tint, "BOTTOMRIGHT"); mark.edges[4]:SetWidth(1)

    mark.coin = mark:CreateTexture(nil, "OVERLAY")
    mark.coin:SetSize(14, 14)
    mark.coin:SetPoint("TOPRIGHT", button, "TOPRIGHT", -3, -3)
    mark.coin:SetTexture(COIN)
    mark.mount = mark:CreateTexture(nil, "BORDER", nil, 2)
    mark.mount:SetAllPoints(mark.tint)
    QM.UI.SetArt(mark.mount, "guild_slot")

    button.questMasterBest = mark
    return mark
end

function Hint:Clear()
    for button in pairs(self.marked) do
        if button.questMasterBest then button.questMasterBest:Hide() end
    end
    self.marked = {}
end

-- Reads the rewards and marks the best. Safe to call at any time.
function Hint:Refresh()
    self:Clear()
    self.pending = false
    if not self:Enabled() then return end
    if not (_G.GetNumQuestChoices and _G.QuestInfoRewardsFrame) then return end
    local okNum, count = pcall(_G.GetNumQuestChoices)
    if not okNum or type(count) ~= "number" or count < 2 then return end

    local prices = {}
    for i = 1, count do prices[i] = RewardValue(i) end
    local best, why = Hint.PickBest(prices, count)
    if why == "unknown" then
        -- The items are being loaded; the client says when they are there
        self.pending = self.attempts < MAX_ATTEMPTS
        self.attempts = self.attempts + 1
        return
    end
    if not best then return end

    for i in pairs(best) do
        local button = RewardButton(i)
        if button then
            local mark = Marker(button)
            mark.coin:SetTexture(QM.UI.Icon("medal_coin") or COIN)
            mark:Show()
            self.marked[button] = true
        end
    end
end

-- One frame later: the game fills its window in its own handler of the same
-- event, and that has to be through first
function Hint:Schedule()
    if self.scheduled then return end
    self.scheduled = true
    local function run()
        self.scheduled = false
        local ok = pcall(self.Refresh, self)
        if not ok then self:Clear() end
    end
    if _G.C_Timer and _G.C_Timer.After then _G.C_Timer.After(0, run) else run() end
end

local function OnEvent(_, event)
    if event == "QUEST_FINISHED" then
        Hint.attempts = 0
        Hint.pending = false
        Hint:Clear()
        return
    end
    if event == "GET_ITEM_INFO_RECEIVED" then
        if Hint.pending then Hint:Schedule() end
        return
    end
    if event == "QUEST_DETAIL" or event == "QUEST_COMPLETE" then Hint.attempts = 0 end
    Hint:Schedule()
end
Hint.OnEvent = OnEvent

function QM:InitializeRewardHint()
    if Hint.frame or type(CreateFrame) ~= "function" then return end
    local frame = CreateFrame("Frame")
    for _, event in ipairs(EVENTS) do pcall(frame.RegisterEvent, frame, event) end
    frame:SetScript("OnEvent", OnEvent)
    Hint.frame = frame

    -- The game's own function that lays out the rewards: marking right after
    -- it is the surest moment. Where it does not exist, the events do it.
    if _G.hooksecurefunc and type(_G.QuestInfo_ShowRewards) == "function" then
        pcall(_G.hooksecurefunc, "QuestInfo_ShowRewards", function() Hint:Schedule() end)
    end
end
