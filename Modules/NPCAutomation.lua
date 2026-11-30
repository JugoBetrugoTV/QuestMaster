--[[
    QuestMaster NPC Automation
    --------------------------
    The errands around questing: selling junk, repairing, clicking through a
    dialogue that has only one answer, training at the class trainer - and,
    when a route is playing, doing what its current step says at the innkeeper,
    the flight master and the trainer.

    Two kinds of automation, and the difference matters:

      global        sell junk, repair, skip gossip, train everything. Each is
                    its own switch and does the same thing at every NPC.
      route-aware   bind at an inn, fly somewhere, learn a spell. These act
                    ONLY when the active route's current step asks for exactly
                    that - this inn, this destination, this spell. Without a
                    route, or on a step that asks for something else, they do
                    nothing. A test run (preview) never triggers them: it must
                    not spend real gold on a flight nobody asked for.

    Everything is off by default, so an existing install behaves exactly as it
    did. Holding the automation modifier (Shift, see Automation settings)
    suppresses all of it for that interaction, like the quest automation.

    Nothing here moves the character or presses a protected button. Every
    action happens inside a window the player opened themselves - a merchant,
    a trainer, a flight map, an innkeeper's confirmation.

    The approach to several client differences was learned by reading how
    another levelling addon solves them - the ideas, not the code:

      - Modern-engine clients (WoW Forever is one) no longer have
        ConfirmBinder(); a bind is confirmed through C_PlayerInteractionManager.
      - Gossip options on the modern API carry no type, so a taxi, trainer or
        innkeeper option is recognised by its icon, and the innkeeper also by
        the client's own localised HOME text.
      - GetTrainerServiceInfo returns its values in a different order on the
        modern API; reading the old order there sees nothing as "available".
      - Each trainer purchase refreshes the list and shifts the indexes, so
        one service is bought per tick and the list re-read every time.
      - Junk is sold by picking it up and dropping it on the merchant, never
        by "using" it - using a grey weapon while the merchant closes would
        equip it.
]]

local addonName, QM = ...
local L = QM.L

QM.NPC = QM.NPC or {}
local NPC = QM.NPC

-- How often the trainer loop buys, and for how long it tries at most.
local TRAIN_INTERVAL = 0.3
local TRAIN_TIMEOUT = 15

-- Bags 0 (backpack) to 4.
local FIRST_BAG, LAST_BAG = 0, 4

-- Gossip option icons on the modern API. Blizzard texture file IDs - game
-- facts, observed working on WoW Forever by another addon; NOT yet verified
-- in-game by QuestMaster itself (see the in-game test list).
local ICON_TAXI = 132057
local ICON_TRAINER = 132058
local ICON_HEALER = 132054
local ICON_BINDER = {[132052] = true, [136458] = true}

-- ============================================================================
-- Settings, suppression, output
-- ============================================================================

local function Settings()
    return (QM.db and QM.db.profile and QM.db.profile.auto) or {}
end

-- The master switch, and the modifier key the player holds to say "not now".
local function Suppressed()
    if QM.db and QM.db.profile and QM.db.profile.enabled == false then return true end
    if QM.AutoModifierHeld and QM:AutoModifierHeld() then return true end
    return false
end
NPC.Suppressed = Suppressed

local function Say(text)
    print((L["MSG_PREFIX"] or "QuestMaster:") .. " " .. text)
end

local function Money(copper)
    copper = math.floor(tonumber(copper) or 0)
    if type(_G.GetCoinTextureString) == "function" then
        local ok, text = pcall(_G.GetCoinTextureString, copper)
        if ok and text then return text end
    end
    return string.format("%dg %ds %dc", math.floor(copper / 10000),
        math.floor(copper / 100) % 100, copper % 100)
end

local function PlayerMoney()
    if type(_G.GetMoney) ~= "function" then return nil end
    local ok, money = pcall(_G.GetMoney)
    return ok and money or nil
end

-- ============================================================================
-- The active route step, if automation may act on it
-- ============================================================================

-- The current step of the playing route, or nil when route-aware automation
-- must not act: switched off, no route, paused, or only a test run.
local function RouteStep()
    if not Settings().routeSteps then return nil end

    local Engine = QM.Routes and QM.Routes.Engine
    if not (Engine and Engine:IsActive()) then return nil end
    if Engine:IsPaused() then return nil end
    if Engine.active and Engine.active.preview then return nil end

    local step = Engine:CurrentStep()
    return step
end
NPC.RouteStep = RouteStep

-- Plain-text, case-insensitive containment either way round, so "Goldshire"
-- matches "Lion's Pride Inn, Goldshire" and the reverse.
local function SameName(a, b)
    if type(a) ~= "string" or type(b) ~= "string" or a == "" or b == "" then return false end
    a, b = a:lower(), b:lower()
    return a:find(b, 1, true) ~= nil or b:find(a, 1, true) ~= nil
end
NPC.SameName = SameName

-- ============================================================================
-- Bags
-- ============================================================================

local function NumSlots(bag)
    local fn = (C_Container and C_Container.GetContainerNumSlots) or _G.GetContainerNumSlots
    if not fn then return 0 end
    local ok, n = pcall(fn, bag)
    return (ok and tonumber(n)) or 0
end

-- One slot, in one shape whatever the client: {id, count, locked, quality, link}.
local function SlotInfo(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        if not ok or type(info) ~= "table" then return nil end
        return {
            id = info.itemID, count = info.stackCount or 1, locked = info.isLocked,
            quality = info.quality, link = info.hyperlink,
        }
    end

    if not _G.GetContainerItemInfo then return nil end
    local ok, texture, count, locked, quality, _, _, link = pcall(_G.GetContainerItemInfo, bag, slot)
    if not ok or not texture then return nil end

    local id
    if _G.GetContainerItemID then
        local okId, value = pcall(_G.GetContainerItemID, bag, slot)
        if okId then id = value end
    end
    return {id = id, count = count or 1, locked = locked, quality = quality, link = link}
end

-- Quality and vendor price from the item itself. The sell price is the 11th
-- return of GetItemInfo on every client that has it.
local function ItemFacts(item)
    local fn = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    if not fn then return nil, nil end
    local ok, _, _, quality, _, _, _, _, _, _, _, price = pcall(fn, item.link or item.id)
    if not ok then return nil, nil end
    return quality, price
end

-- ============================================================================
-- Merchant: sell junk, repair
-- ============================================================================

-- Is the merchant window open on its buy page? Selling while the buy-back page
-- is showing works, but it is not what anyone meant.
local function MerchantReady()
    local frame = _G.MerchantFrame
    if frame then
        if frame.IsShown and not frame:IsShown() then return false end
        if frame.selectedTab and frame.selectedTab ~= 1 then return false end
    end
    return true
end

-- Every grey item with a sale value, cheapest first - so that if the player
-- needs to buy something back, what they want is at the front of the list.
function NPC:FindJunk()
    local junk = {}
    -- 2.82.0: a grey item a quest in the log still needs stays (Modules\QuestItemGuard.lua)
    local guard = QM.QuestItemGuard
    local needed = (guard and guard.IsOn and guard:IsOn() and guard.NeededItems) and guard:NeededItems() or {}
    for bag = FIRST_BAG, LAST_BAG do
        for slot = 1, NumSlots(bag) do
            local item = SlotInfo(bag, slot)
            if item and not item.locked and (item.id or item.link) and not (item.id and needed[item.id]) then
                local quality, price = ItemFacts(item)
                quality = item.quality or quality
                if quality == 0 and type(price) == "number" and price > 0 then
                    junk[#junk + 1] = {bag = bag, slot = slot, value = price * (item.count or 1)}
                end
            end
        end
    end
    table.sort(junk, function(a, b) return a.value < b.value end)
    return junk
end

function NPC:SellJunk()
    if not MerchantReady() then return 0, 0 end

    local pickup = (C_Container and C_Container.PickupContainerItem) or _G.PickupContainerItem
    local sell = _G.PickupMerchantItem
    if not (pickup and sell) then return 0, 0 end

    local sold, value = 0, 0
    for _, item in ipairs(self:FindJunk()) do
        -- The window can close part way through. Stop then, rather than
        -- leaving an item on the cursor.
        if not MerchantReady() then break end

        pcall(pickup, item.bag, item.slot)
        pcall(sell)

        if _G.CursorHasItem and _G.CursorHasItem() and _G.ClearCursor then
            -- The merchant did not take it; put it back.
            _G.ClearCursor()
        else
            sold = sold + 1
            value = value + item.value
        end
    end
    return sold, value
end

function NPC:Repair()
    if not (_G.CanMerchantRepair and _G.GetRepairAllCost and _G.RepairAllItems) then return nil end

    local okCan, canRepair = pcall(_G.CanMerchantRepair)
    if not (okCan and canRepair) then return nil end

    local okCost, cost, needed = pcall(_G.GetRepairAllCost)
    if not okCost or not needed or type(cost) ~= "number" or cost <= 0 then return nil end

    local money = PlayerMoney()
    if money and money < cost then
        Say(string.format(L["NPC_REPAIR_POOR"], Money(cost)))
        return false
    end

    pcall(_G.RepairAllItems)
    Say(string.format(L["NPC_REPAIRED"], Money(cost)))
    return true, cost
end

function NPC:OnMerchantShow()
    if Suppressed() then return end
    local settings = Settings()

    if settings.repair then self:Repair() end

    if settings.sellJunk then
        local sold, value = self:SellJunk()
        if sold > 0 then
            Say(string.format(L["NPC_SOLD_JUNK"], sold, Money(value)))
        end
    end
end

-- ============================================================================
-- Gossip
-- ============================================================================

-- Every option, in one shape: {name, kind, icon, index, optionID, orderIndex}.
function NPC:GossipOptions()
    local options = {}

    if C_GossipInfo and C_GossipInfo.GetOptions then
        local ok, list = pcall(C_GossipInfo.GetOptions)
        if ok and type(list) == "table" then
            for i, option in ipairs(list) do
                options[#options + 1] = {
                    name = option.name, icon = option.icon, type = option.type,
                    index = i, optionID = option.gossipOptionID, orderIndex = option.orderIndex,
                }
            end
        end
        return options
    end

    if _G.GetGossipOptions then
        -- The old API returns text, type, text, type, ...
        local ok, flat = pcall(function() return {_G.GetGossipOptions()} end)
        if ok then
            for i = 1, #flat, 2 do
                options[#options + 1] = {name = flat[i], type = flat[i + 1], index = (i + 1) / 2}
            end
        end
    end
    return options
end

-- What an option is: "taxi", "trainer", "binder", "healer", "vendor",
-- "gossip", ... The old API says so; the modern one has to be read from the
-- icon. nil when nothing identifies it.
function NPC:OptionKind(option)
    if option.type then return option.type end

    local icon = option.icon
    if icon == ICON_TAXI then return "taxi" end
    if icon == ICON_TRAINER then return "trainer" end
    if icon == ICON_HEALER then return "healer" end
    if ICON_BINDER[icon] then
        -- The same icon is used for other things; the innkeeper's option also
        -- says "home" in the client's own language.
        local home = type(_G.HOME) == "string" and _G.HOME:lower() or "home"
        if type(option.name) == "string" and option.name:lower():find(home, 1, true) then
            return "binder"
        end
    end
    return nil
end

function NPC:SelectOption(option)
    if C_GossipInfo and C_GossipInfo.GetOptions then
        if option.optionID and C_GossipInfo.SelectOption then
            return pcall(C_GossipInfo.SelectOption, option.optionID, "", true)
        end
        if option.orderIndex and C_GossipInfo.SelectOptionByIndex then
            return pcall(C_GossipInfo.SelectOptionByIndex, option.orderIndex, "", true)
        end
        return false
    end
    if _G.SelectGossipOption then
        return pcall(_G.SelectGossipOption, option.index)
    end
    return false
end

-- Pick the option of one kind, if there is one. Returns true when it did.
function NPC:SelectKind(kind)
    for _, option in ipairs(self:GossipOptions()) do
        if self:OptionKind(option) == kind then
            return self:SelectOption(option) and true or false
        end
    end
    return false
end

local function GossipQuestCount()
    local n = 0
    if C_GossipInfo then
        for _, fn in ipairs({"GetNumAvailableQuests", "GetNumActiveQuests"}) do
            if C_GossipInfo[fn] then
                local ok, v = pcall(C_GossipInfo[fn])
                if ok and type(v) == "number" then n = n + v end
            end
        end
        if n == 0 and C_GossipInfo.GetAvailableQuests then
            local ok, list = pcall(C_GossipInfo.GetAvailableQuests)
            if ok and type(list) == "table" then n = n + #list end
            ok, list = pcall(C_GossipInfo.GetActiveQuests)
            if ok and type(list) == "table" then n = n + #list end
        end
        return n
    end
    for _, fn in ipairs({"GetNumGossipAvailableQuests", "GetNumGossipActiveQuests"}) do
        if _G[fn] then
            local ok, v = pcall(_G[fn])
            if ok and type(v) == "number" then n = n + v end
        end
    end
    return n
end

-- Kinds a single-option skip may click on its own. The innkeeper (rebinds
-- the hearthstone) and the spirit healer (resurrection sickness) are left
-- out: each needs a reason, and only a route step can give one. Both also
-- ask for confirmation, so even a misread option cannot commit on its own.
local SKIPPABLE_OLD_TYPES = {
    gossip = true, taxi = true, trainer = true, vendor = true,
    banker = true, tabard = true,
}

function NPC:TrySkipGossip()
    if Suppressed() then return false end
    if GossipQuestCount() > 0 then return false end   -- quest automation's job

    local frame = _G.GossipFrame
    if frame and frame.IsShown and not frame:IsShown() then return false end

    local options = self:GossipOptions()
    if #options ~= 1 then return false end

    local option = options[1]
    local kind = self:OptionKind(option)

    if kind == "binder" or kind == "healer" then return false end
    if option.type and not SKIPPABLE_OLD_TYPES[option.type] then return false end

    return self:SelectOption(option) and true or false
end

-- The route decides first: a flight step opens the taxi, a bind step the
-- innkeeper, a training step the trainer - even with more than one option on
-- offer, because the step says which one it wants.
function NPC:OnGossipShow()
    if Suppressed() then return end

    local step = RouteStep()
    if step and GossipQuestCount() == 0 then
        if step.kind == "FLIGHT" and step.destination then
            if self:SelectKind("taxi") then return end
        elseif (step.kind == "BIND" or step.kind == "HEARTH") and step.bindLocation then
            if self:SelectKind("binder") then return end
        elseif (step.kind == "TRAIN" or step.kind == "TRAINER") and step.spellId then
            if self:SelectKind("trainer") then return end
        end
    end

    if Settings().skipGossip then
        -- One frame later: the quest automation runs on the same event and
        -- must get to pick a quest first. If it did, the gossip window has
        -- moved on and this finds nothing to do.
        if C_Timer and C_Timer.After then
            C_Timer.After(0, function() NPC:TrySkipGossip() end)
        else
            self:TrySkipGossip()
        end
    end
end

-- ============================================================================
-- Innkeeper
-- ============================================================================

local function ConfirmBind()
    local PIM = C_PlayerInteractionManager
    local binder = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.Binder

    if PIM and PIM.ConfirmationInteraction and binder then
        -- Modern engine: confirm through the interaction manager, a frame
        -- later so the confirmation it answers has finished opening.
        local function Go()
            pcall(PIM.ConfirmationInteraction, binder)
            if PIM.ClearInteraction then pcall(PIM.ClearInteraction, binder) end
        end
        if C_Timer and C_Timer.After then C_Timer.After(0, Go) else Go() end
    elseif _G.ConfirmBinder then
        pcall(_G.ConfirmBinder)
    else
        return false
    end

    if _G.StaticPopup_Hide then pcall(_G.StaticPopup_Hide, "CONFIRM_BINDER") end
    return true
end

-- CONFIRM_BINDER carries the name of the place being bound to.
function NPC:OnConfirmBinder(area)
    if Suppressed() then return false end

    local step = RouteStep()
    if not step then return false end
    if not ((step.kind == "BIND" or step.kind == "HEARTH") and step.bindLocation) then return false end

    local here = area
    if (type(here) ~= "string" or here == "") and _G.GetSubZoneText then
        local ok, text = pcall(_G.GetSubZoneText)
        if ok then here = text end
    end

    if not SameName(here, step.bindLocation) then
        -- A different inn from the one the route asked for. Leave the
        -- decision to the player.
        return false
    end

    if ConfirmBind() then
        Say(string.format(L["NPC_BOUND"], tostring(step.bindLocation)))
        return true
    end
    return false
end

-- ============================================================================
-- Flight master
-- ============================================================================

function NPC:OnTaxiMapOpened()
    if Suppressed() then return false end

    local step = RouteStep()
    if not (step and step.kind == "FLIGHT" and step.destination) then return false end
    if not (_G.NumTaxiNodes and _G.TaxiNodeName and _G.TakeTaxiNode) then return false end

    local okCount, count = pcall(_G.NumTaxiNodes)
    if not okCount or type(count) ~= "number" then return false end

    for i = 1, count do
        local okName, name = pcall(_G.TaxiNodeName, i)
        local nodeType = "REACHABLE"
        if _G.TaxiNodeGetType then
            local okType, t = pcall(_G.TaxiNodeGetType, i)
            if okType and t then nodeType = t end
        end

        if okName and nodeType == "REACHABLE" and SameName(name, step.destination) then
            pcall(_G.TakeTaxiNode, i)
            Say(string.format(L["NPC_FLYING"], tostring(name)))

            -- The flight is observable once it has started. Confirm the step
            -- then, and only if it is still the step that asked for it.
            local stepId = step.stepId
            if C_Timer and C_Timer.After then
                C_Timer.After(1.5, function() NPC:ConfirmFlight(stepId) end)
            end
            return true
        end
    end

    Say(string.format(L["NPC_NO_DESTINATION"], tostring(step.destination)))
    return false
end

function NPC:ConfirmFlight(stepId)
    local Engine = QM.Routes and QM.Routes.Engine
    local step = Engine and Engine:CurrentStep()
    if not (step and step.stepId == stepId and step.kind == "FLIGHT") then return false end

    local onTaxi = _G.UnitOnTaxi and select(2, pcall(_G.UnitOnTaxi, "player"))
    if onTaxi then
        Engine:ConfirmCurrent()
        return true
    end
    return false
end

-- ============================================================================
-- Trainer
-- ============================================================================

-- One service, in one shape: {index, name, rank, category, cost}.
-- The two client families return GetTrainerServiceInfo in different orders:
--   old:    name, rank, category, ...
--   modern: name, category, iconID, ..., rank
-- The modern third value is a number; that is how the two are told apart.
function NPC:TrainerServices()
    local services = {}
    if not (_G.GetNumTrainerServices and _G.GetTrainerServiceInfo) then return services end

    local okCount, count = pcall(_G.GetNumTrainerServices)
    if not okCount or type(count) ~= "number" then return services end

    for i = 1, count do
        local ok, a, b, c, _, e = pcall(_G.GetTrainerServiceInfo, i)
        if ok and a then
            local name, rank, category
            if type(c) == "number" then
                name, category, rank = a, b, e
            else
                name, rank, category = a, b, c
            end

            local cost = 0
            if _G.GetTrainerServiceCost then
                local okCost, value = pcall(_G.GetTrainerServiceCost, i)
                if okCost and type(value) == "number" then cost = value end
            end

            services[#services + 1] = {index = i, name = name, rank = rank, category = category, cost = cost}
        end
    end
    return services
end

local function SpellNameAndRank(spellId)
    local name
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, spellId)
        if ok and type(info) == "table" then name = info.name end
    end
    if not name and _G.GetSpellInfo then
        local ok, value = pcall(_G.GetSpellInfo, spellId)
        if ok then name = value end
    end

    local rank
    local subtext = (C_Spell and C_Spell.GetSpellSubtext) or _G.GetSpellSubtext
    if subtext then
        local ok, value = pcall(subtext, spellId)
        if ok and type(value) == "string" and value ~= "" then rank = value end
    end
    return name, rank
end

-- A profession trainer sells recipes, and "train everything" there would buy
-- the whole list. When the client cannot say which kind this is, the answer
-- is "do not guess": treat it as a profession trainer.
local function IsClassTrainer()
    if not _G.IsTradeskillTrainer then return false end
    local ok, isProfession = pcall(_G.IsTradeskillTrainer)
    return ok and isProfession == false
end

-- Buy at most one service. Returns the service bought, or nil.
function NPC:TrainOnce()
    if Suppressed() or self.trainerClosed then return nil end

    local money = PlayerMoney() or 0
    local services = self:TrainerServices()

    local function Buy(service)
        if service.cost > money then return nil end
        local ok = pcall(_G.BuyTrainerService, service.index)
        if not ok then return nil end
        Say(string.format(L["NPC_TRAINED"], tostring(service.name),
            service.rank and (" (" .. service.rank .. ")") or "", Money(service.cost)))
        return service
    end

    if not _G.BuyTrainerService then return nil end

    -- The route's spell first: it is what the step is waiting for.
    local step = RouteStep()
    if step and (step.kind == "TRAIN" or step.kind == "TRAINER") and step.spellId then
        local wanted, wantedRank = SpellNameAndRank(step.spellId)
        if wanted then
            for _, service in ipairs(services) do
                if service.category == "available" and service.name == wanted
                    and (not wantedRank or not service.rank or service.rank == wantedRank) then
                    local bought = Buy(service)
                    if bought then return bought end
                end
            end
        end
    end

    if Settings().trainAll and IsClassTrainer() then
        for _, service in ipairs(services) do
            if service.category == "available" then
                local bought = Buy(service)
                if bought then return bought end
            end
        end
    end

    return nil
end

function NPC:StopTraining()
    if self.trainTicker and self.trainTicker.Cancel then
        pcall(self.trainTicker.Cancel, self.trainTicker)
    end
    self.trainTicker = nil
end

function NPC:OnTrainerShow()
    self.trainerClosed = false
    if Suppressed() then return end

    local wantsRoute = RouteStep() ~= nil
    if not (Settings().trainAll or wantsRoute) then return end

    self:StopTraining()

    if not (C_Timer and C_Timer.NewTicker) then
        self:TrainOnce()
        return
    end

    local started = (_G.GetTime and _G.GetTime()) or 0
    self.trainTicker = C_Timer.NewTicker(TRAIN_INTERVAL, function()
        local now = (_G.GetTime and _G.GetTime()) or started
        if NPC.trainerClosed or (now - started) > TRAIN_TIMEOUT or not NPC:TrainOnce() then
            NPC:StopTraining()
        end
    end)
end

function NPC:OnTrainerClosed()
    self.trainerClosed = true
    self:StopTraining()
end

-- ============================================================================
-- Wiring
-- ============================================================================

-- Registered defensively, like the route engine's events: an event the
-- client does not know is an error at registration on WoW Forever.
local EVENTS = {
    MERCHANT_SHOW = function() NPC:OnMerchantShow() end,
    GOSSIP_SHOW = function() NPC:OnGossipShow() end,
    TRAINER_SHOW = function() NPC:OnTrainerShow() end,
    TRAINER_CLOSED = function() NPC:OnTrainerClosed() end,
    TAXIMAP_OPENED = function() NPC:OnTaxiMapOpened() end,
    CONFIRM_BINDER = function(_, area) NPC:OnConfirmBinder(area) end,
}

NPC.registered = {}

function QM:InitializeNPCAutomation()
    if NPC.frame or type(CreateFrame) ~= "function" then return end

    local frame = CreateFrame("Frame")
    for event in pairs(EVENTS) do
        if pcall(frame.RegisterEvent, frame, event) then
            NPC.registered[#NPC.registered + 1] = event
        end
    end

    frame:SetScript("OnEvent", function(_, event, ...)
        local handler = EVENTS[event]
        if handler then
            local ok, err = pcall(handler, event, ...)
            if not ok and QM.db and QM.db.profile and QM.db.profile.debug then
                Say("NPC automation: " .. tostring(err))
            end
        end
    end)

    NPC.frame = frame
end
