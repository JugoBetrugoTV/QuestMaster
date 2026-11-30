--[[
    QuestMaster Mentor
    ------------------
    What to do next besides questing: the class trainer has new spells,
    talent points are waiting, the bags are full, the gear needs a repair,
    and how far the gold for the mount is.

    Bags and repair were the reminders of before (QM:CheckReminders); the
    mentor adds three tips to the same list, so that they appear where those
    did - as chips on the tracker's info bar, a click on each doing the
    obvious thing - and the hub has a page with all five at once
    (Statistics > Mentor).

      train    The class trainer's window is read when it opens and after
               every purchase (TRAINER_SHOW, TRAINER_UPDATE): the spells to
               learn now and what they cost, and the level the next new
               spell asks for. The tip comes when that level is reached, or
               while spells are left unlearned. A character never seen at
               its trainer is told to go once. Not on Mists of Pandaria,
               where spells come by themselves.
      talents  Unspent talent points.
      gear     Upgrades in the bags (Modules/Gear.lua, 2.37.0).
      mount    From three levels before the mount level until the character
               has been seen mounted: the gold saved against the goal. The
               level and the gold differ per client and per server, so both
               are settings; the defaults are estimates.

    Each tip can be hidden until the next level (the hub's page), and each
    has its switch in Settings > Statistics > Mentor.

    Data per character: db.char.mentor = {trainer = {visited, next, nextCost,
    left, leftCost}, hasMount, hidden = {[kind] = level}}.
]]

local addonName, QM = ...
local L = QM.L

QM.Mentor = QM.Mentor or {}
local M = QM.Mentor

-- {level, gold} of the first mount per client. Estimates: the server decides.
M.MOUNT_DEFAULTS = {
    Classic = {40, 100}, Forever = {40, 100}, TBC = {40, 100},
    Wrath = {20, 4}, Cata = {20, 4}, MoP = {20, 4},
}
-- The mount tip shows this many levels early: time to save
M.MOUNT_LEAD = 3

-- ============================================================================
-- Settings and store
-- ============================================================================

local function Reminders()
    return (QM.db and QM.db.profile and QM.db.profile.reminders) or {}
end

function M:Store()
    local char = QM.db and QM.db.char
    if not char then return {hidden = {}} end
    char.mentor = char.mentor or {}
    char.mentor.hidden = char.mentor.hidden or {}
    return char.mentor
end

function M:MountGoal()
    local d = M.MOUNT_DEFAULTS[QM.gameVersion or ""] or M.MOUNT_DEFAULTS.Classic
    local r = Reminders()
    return tonumber(r.mountLevel) or d[1], tonumber(r.mountGold) or d[2]
end

local function PlayerLevel() return (UnitLevel and UnitLevel("player")) or 1 end
local function PlayerMoney() return (GetMoney and GetMoney()) or 0 end

-- ============================================================================
-- The class trainer
-- ============================================================================

function M:IsClassTrainer()
    if not IsTradeskillTrainer then return false end
    local ok, isProfession = pcall(IsTradeskillTrainer)
    return ok and isProfession == false
end

-- The trainer's list: {category, cost, level}. The client families order
-- GetTrainerServiceInfo differently (Modules/NPCAutomation.lua): a number in
-- third place is the modern order.
function M:Services()
    local list = {}
    if not (GetNumTrainerServices and GetTrainerServiceInfo) then return list end
    local ok, count = pcall(GetNumTrainerServices)
    if not ok or type(count) ~= "number" then return list end
    for i = 1, count do
        local okInfo, a, b, c = pcall(GetTrainerServiceInfo, i)
        if okInfo and a then
            local category = (type(c) == "number") and b or c
            local cost, level = 0, nil
            if GetTrainerServiceCost then
                local okCost, value = pcall(GetTrainerServiceCost, i)
                if okCost and type(value) == "number" then cost = value end
            end
            if GetTrainerServiceLevelReq then
                local okLevel, value = pcall(GetTrainerServiceLevelReq, i)
                if okLevel and type(value) == "number" then level = value end
            end
            list[#list + 1] = {category = category, cost = cost, level = level}
        end
    end
    return list
end

-- What the window says, kept for the tips
function M:ReadTrainer()
    if not self:IsClassTrainer() then return false end
    local level = PlayerLevel()
    local nextLevel, nextCost, left, leftCost = nil, 0, 0, 0
    for _, s in ipairs(self:Services()) do
        if s.category == "available" then
            left, leftCost = left + 1, leftCost + s.cost
        elseif s.category == "unavailable" and s.level and s.level > level then
            if not nextLevel or s.level < nextLevel then
                nextLevel, nextCost = s.level, s.cost
            elseif s.level == nextLevel then
                nextCost = nextCost + s.cost
            end
        end
    end
    self:Store().trainer = {visited = level, next = nextLevel, nextCost = nextCost, left = left, leftCost = leftCost}
    return true
end

-- ============================================================================
-- What the client says
-- ============================================================================

function M:UnspentTalents()
    for _, fn in ipairs({"GetNumUnspentTalents", "GetUnspentTalentPoints"}) do
        if type(_G[fn]) == "function" then
            local ok, n = pcall(_G[fn])
            if ok and type(n) == "number" then return n end
        end
    end
    if UnitCharacterPoints then
        local ok, n = pcall(UnitCharacterPoints, "player")
        if ok and type(n) == "number" then return n end
    end
    return 0
end

function M:HasMount()
    local store = self:Store()
    if store.hasMount then return true end
    if IsMounted and IsMounted() then store.hasMount = true end
    if not store.hasMount and GetNumCompanions then
        local ok, n = pcall(GetNumCompanions, "MOUNT")
        if ok and type(n) == "number" and n > 0 then store.hasMount = true end
    end
    return store.hasMount == true
end

function M:OpenTalents()
    for _, fn in ipairs({"ToggleTalentFrame", "PlayerTalentFrame_Toggle"}) do
        if type(_G[fn]) == "function" then
            pcall(_G[fn])
            return true
        end
    end
    return false
end

-- ============================================================================
-- The tips
-- ============================================================================

-- Gold, silver, copper as the client writes money
function M.Money(copper)
    copper = math.floor(tonumber(copper) or 0)
    if GetCoinTextureString then
        local ok, text = pcall(GetCoinTextureString, copper)
        if ok and type(text) == "string" then return text end
    end
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    if g > 0 then return string.format("%dg %ds", g, s) end
    if s > 0 then return string.format("%ds %dc", s, c) end
    return string.format("%dc", c)
end

-- The training tip, or nil: {kind, left, cost, level, firstVisit}
function M:TrainTip(level)
    if QM.isMoP then return nil end
    local t = self:Store().trainer
    if not t then
        if level >= 2 then return {kind = "train", firstVisit = true} end
        return nil
    end
    if t.next and level >= t.next then return {kind = "train", level = t.next, cost = t.nextCost} end
    if (t.left or 0) > 0 then return {kind = "train", left = t.left, cost = t.leftCost} end
    return nil
end

function M:MountTip(level, money)
    if self:HasMount() then return nil end
    local need, gold = self:MountGoal()
    if level < need - M.MOUNT_LEAD then return nil end
    local copper = gold * 10000
    return {kind = "mount", level = need, have = money, need = copper,
        ready = level >= need and money >= copper}
end

-- The mentor's tips in the reminders' shape: {type, text, priority, ...}
function M:Tips()
    local r = Reminders()
    local tips = {}
    if r.enabled == false then return tips end
    local level, money = PlayerLevel(), PlayerMoney()
    local hidden = self:Store().hidden

    local function Add(tip, text, priority)
        if hidden[tip.kind] == level then return end
        tip.type, tip.text, tip.priority, tip.mentor = tip.kind, text, priority, true
        tips[#tips + 1] = tip
    end

    if r.train ~= false then
        local tip = self:TrainTip(level)
        if tip then Add(tip, "|cFFFFD100" .. L["MENTOR_CHIP_TRAIN"] .. "|r", 3) end
    end
    if r.talents ~= false then
        local n = self:UnspentTalents()
        if n > 0 then Add({kind = "talents", points = n}, string.format("|cFFFFD100" .. L["MENTOR_CHIP_TALENTS"] .. "|r", n), 3) end
    end
    if r.gear ~= false and QM.Gear then
        local tip = QM.Gear:Tip()
        if tip then Add(tip, string.format("|cFFFFD100" .. L["MENTOR_CHIP_GEAR"] .. "|r", tip.count), 3) end
    end
    if r.mount ~= false then
        local tip = self:MountTip(level, money)
        if tip then
            local text = tip.ready and ("|cFF55DD55" .. L["MENTOR_CHIP_MOUNT_READY"] .. "|r")
                or string.format("|cFFFFD100" .. L["MENTOR_CHIP_MOUNT"] .. "|r", math.floor(tip.have / 10000), math.floor(tip.need / 10000))
            Add(tip, text, tip.ready and 2 or 4)
        end
    end
    return tips
end

-- Hidden until the next level
function M:Hide(kind)
    self:Store().hidden[kind] = PlayerLevel()
    self:Changed()
end

-- What a tip's click does
function M:Act(kind)
    if kind == "train" and QM.Townsfolk then return QM.Townsfolk:GoToNearest("classtrainer") end
    if kind == "talents" then return self:OpenTalents() end
    if kind == "mount" and QM.Hub then return QM.Hub:Show("mentor") end
    if kind == "gear" and QM.Hub then return QM.Hub:Show("gear") end
    return false
end

-- ============================================================================
-- The hub's page: every topic with where it stands
-- ============================================================================

-- {kind, title, text, attention, action, actionLabel, progress}
function M:Topics()
    local level, money = PlayerLevel(), PlayerMoney()
    local r = Reminders()
    local topics = {}

    -- Training
    local t = self:Store().trainer
    local train = self:TrainTip(level)
    local text
    if QM.isMoP then text = L["MENTOR_TRAIN_AUTO"]
    elseif train and train.firstVisit then text = L["MENTOR_TRAIN_FIRST"]
    elseif train and train.left then text = string.format(L["MENTOR_TRAIN_LEFT"], train.left, M.Money(train.cost))
    elseif train then text = string.format(L["MENTOR_TRAIN_NOW"], train.level, M.Money(train.cost))
    elseif t and t.next then text = string.format(L["MENTOR_TRAIN_NEXT"], t.next, M.Money(t.nextCost))
    else text = L["MENTOR_TRAIN_DONE"] end
    topics[#topics + 1] = {kind = "train", title = L["MENTOR_TRAIN"], text = text, attention = train ~= nil,
        action = (not QM.isMoP) and function() M:Act("train") end or nil, actionLabel = L["MENTOR_GO_TRAINER"]}

    -- Talents
    local points = self:UnspentTalents()
    topics[#topics + 1] = {kind = "talents", title = L["MENTOR_TALENTS"],
        text = points > 0 and string.format(L["MENTOR_TALENTS_LEFT"], points) or L["MENTOR_TALENTS_DONE"],
        attention = points > 0, action = function() M:OpenTalents() end, actionLabel = L["MENTOR_OPEN_TALENTS"]}

    -- Gear (Modules/Gear.lua)
    if QM.Gear then topics[#topics + 1] = QM.Gear:Topic() end

    -- Bags
    local free, total = 0, 0
    if QM.GetBagSpaceInfo then free, total = QM:GetBagSpaceInfo() end
    topics[#topics + 1] = {kind = "bags", title = L["BAG_SPACE"],
        text = string.format(L["MENTOR_BAGS"], free or 0, total or 0),
        attention = (free or 0) <= (r.bagsThreshold or 4),
        action = function() if QM.GoToNearestVendor then QM:GoToNearestVendor() end end, actionLabel = L["MENTOR_GO_VENDOR"]}

    -- Repair
    local dura = 100
    if QM.GetDurabilityInfo then dura = QM:GetDurabilityInfo() or 100 end
    topics[#topics + 1] = {kind = "repair", title = L["DURABILITY"],
        text = string.format(L["MENTOR_REPAIR"], dura),
        attention = dura <= (r.repairThreshold or 25),
        action = function() if QM.Townsfolk then QM.Townsfolk:GoToNearest("repair") end end, actionLabel = L["MENTOR_GO_REPAIR"]}

    -- Mount
    local need, gold = self:MountGoal()
    local has = self:HasMount()
    local mount = {kind = "mount", title = L["MENTOR_MOUNT"]}
    if has then
        mount.text = L["MENTOR_MOUNT_HAVE"]
    else
        local copper = gold * 10000
        mount.text = string.format(L["MENTOR_MOUNT_GOAL"], need, M.Money(copper), M.Money(math.min(money, copper)))
        mount.progress = math.min(1, money / math.max(1, copper))
        mount.attention = level >= need - M.MOUNT_LEAD
        mount.action = function()
            M:Store().hasMount = true
            M:Changed()
        end
        mount.actionLabel = L["MENTOR_MOUNT_GOT"]
    end
    topics[#topics + 1] = mount

    -- what needs doing first, the rest in their order
    for i, topic in ipairs(topics) do topic.order = i end
    table.sort(topics, function(a, b)
        if (a.attention == true) ~= (b.attention == true) then return a.attention == true end
        return a.order < b.order
    end)
    return topics
end

-- ============================================================================
-- Wiring
-- ============================================================================

function M:Changed()
    if QM.UpdateInfoBar then pcall(QM.UpdateInfoBar, QM) end
    if QM.Hub and QM.Hub.page == "mentor" and QM.Hub.IsShown and QM.Hub:IsShown() then QM.Hub:Refresh() end
end

function QM:InitializeMentor()
    if M.frame or type(CreateFrame) ~= "function" then return end
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"TRAINER_SHOW", "TRAINER_UPDATE", "PLAYER_LEVEL_UP", "PLAYER_MONEY",
        "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE", "PLAYER_MOUNT_DISPLAY_CHANGED", "COMPANION_LEARNED"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event)
        if event == "TRAINER_SHOW" or event == "TRAINER_UPDATE" then M:ReadTrainer() end
        if event == "PLAYER_MOUNT_DISPLAY_CHANGED" or event == "COMPANION_LEARNED" then M:HasMount() end
        -- the level arrives a moment after PLAYER_LEVEL_UP in UnitLevel
        if event == "PLAYER_LEVEL_UP" and C_Timer and C_Timer.After then
            C_Timer.After(1, function() M:Changed() end)
        end
        M:Changed()
    end)
    M.frame = frame
end
