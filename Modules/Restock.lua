--[[
    QuestMaster - restock (2.87.0)
    ------------------------------
    The idea from Polestar (fitzforge/polestar, its restock); the code is
    QuestMaster's own.

    The player names items and how many to carry (drinks, food, arrows,
    reagents) - per character, db.char.restock[itemId] = {name, amount}. At a
    merchant who sells some of them for money, a "Restock" button under the
    merchant's window says what it would buy and what it costs; a click buys
    what is missing up to the amounts. Never by itself: only that click spends
    gold, and never more than the gold there is.

    Buying: one bundle at a time where the merchant sells bundles (20 arrows
    for one price), else up to a full stack per call (GetMerchantItemMaxStack);
    items with another cost than gold (tokens, honour) are left alone.

    Settings > Automation, card "Restock".
    Nothing here has been seen in a game client.
]]

local addonName, QM = ...
local L = QM.L

local R = {}
QM.Restock = R

R.MAX_CALLS = 40          -- purchases in one click at most

function R:List()
    local char = QM.db and QM.db.char
    if not char then self.memory = self.memory or {} return self.memory end
    char.restock = char.restock or {}
    return char.restock
end

local function ItemIdOf(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end
R.ItemIdOf = ItemIdOf

local function ItemName(id)
    local get = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    if not get then return nil end
    local ok, name = pcall(get, id)
    return ok and type(name) == "string" and name or nil
end

-- The bags' items by name (for a name typed in)
local function FindInBags(name)
    local lower = name:lower()
    local numSlots = (C_Container and C_Container.GetContainerNumSlots) or _G.GetContainerNumSlots
    local itemLink = (C_Container and C_Container.GetContainerItemLink) or _G.GetContainerItemLink
    if not (numSlots and itemLink) then return nil end
    for bag = 0, (_G.NUM_BAG_SLOTS or 4) do
        local okN, n = pcall(numSlots, bag)
        for slot = 1, (okN and tonumber(n) or 0) do
            local okL, link = pcall(itemLink, bag, slot)
            local label = okL and type(link) == "string" and link:match("%[(.-)%]")
            if label and label:lower() == lower then return ItemIdOf(link), label end
        end
    end
    return nil
end

-- The merchant's items by name
local function FindAtMerchant(name)
    local lower = name:lower()
    if not (_G.GetMerchantNumItems and _G.GetMerchantItemLink) then return nil end
    for i = 1, (_G.GetMerchantNumItems() or 0) do
        local link = _G.GetMerchantItemLink(i)
        local label = type(link) == "string" and link:match("%[(.-)%]")
        if label and label:lower() == lower then return ItemIdOf(link), label end
    end
    return nil
end

-- "Ice Cold Milk", an item link or an item ID -> id, name
function R.Resolve(text)
    text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    local id = ItemIdOf(text) or tonumber(text)
    if id then return id, (text:match("%[(.-)%]") or ItemName(id) or ("#" .. id)) end
    local found, label = FindInBags(text)
    if found then return found, label end
    found, label = FindAtMerchant(text)
    if found then return found, label end
    return nil
end

-- Add or change; amount 0 takes it off the list
function R:Set(text, amount)
    local id, name = R.Resolve(text)
    if not id then return false, "unknown" end
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then
        self:List()[id] = nil
        return true, name, 0
    end
    self:List()[id] = {name = name, amount = math.min(amount, 1000)}
    return true, name, math.min(amount, 1000)
end

function R:Clear()
    local char = QM.db and QM.db.char
    if char then char.restock = {} else self.memory = {} end
end

local function Count(id)
    local get = (C_Item and C_Item.GetItemCount) or _G.GetItemCount
    if not get then return 0 end
    local ok, n = pcall(get, id)
    return ok and tonumber(n) or 0
end

-- What this merchant would sell of the list: {index, id, name, bundles, perBundle, price, cost, need}
function R:Plan()
    local plan, total = {}, 0
    local list = self:List()
    if not (_G.GetMerchantNumItems and _G.GetMerchantItemLink and _G.GetMerchantItemInfo) or not next(list) then
        return plan, total
    end
    for i = 1, (_G.GetMerchantNumItems() or 0) do
        local id = ItemIdOf(_G.GetMerchantItemLink(i))
        local want = id and list[id]
        if want then
            local _, _, price, perBundle, available, _, extendedCost = _G.GetMerchantItemInfo(i)
            price, perBundle = tonumber(price) or 0, math.max(1, tonumber(perBundle) or 1)
            local need = want.amount - Count(id)
            if need > 0 and not extendedCost and price >= 0 then
                local bundles = math.ceil(need / perBundle)
                available = tonumber(available) or -1
                if available >= 0 then bundles = math.min(bundles, available) end
                if bundles > 0 then
                    local cost = bundles * price
                    plan[#plan + 1] = {index = i, id = id, name = want.name, bundles = bundles, perBundle = perBundle,
                        price = price, cost = cost, need = need}
                    total = total + cost
                end
            end
        end
    end
    return plan, total
end

-- The click: buys what the plan says, as far as the gold goes
function R:Buy()
    local plan = self:Plan()
    if #plan == 0 or not _G.BuyMerchantItem then return 0, 0 end
    local money = (_G.GetMoney and _G.GetMoney()) or 0
    local calls, bought, spent = 0, 0, 0
    for _, entry in ipairs(plan) do
        local maxStack = (_G.GetMerchantItemMaxStack and tonumber(_G.GetMerchantItemMaxStack(entry.index))) or 20
        local left = entry.bundles
        while left > 0 and calls < self.MAX_CALLS do
            local count
            if entry.perBundle > 1 then count = 1 else count = math.min(left, math.max(1, maxStack)) end
            local cost = count * entry.price
            if cost > money then
                count = entry.price > 0 and math.floor(money / entry.price) or count
                if count <= 0 then break end
                if entry.perBundle > 1 then count = 1 end
                cost = count * entry.price
                if cost > money then break end
            end
            pcall(_G.BuyMerchantItem, entry.index, count)
            calls = calls + 1
            money, spent = money - cost, spent + cost
            left = left - count
            bought = bought + count * entry.perBundle
        end
    end
    self:Update()
    return bought, spent
end

local function Money(copper)
    if _G.GetCoinTextureString then
        local ok, text = pcall(_G.GetCoinTextureString, copper)
        if ok and text then return text end
    end
    return tostring(copper) .. "c"
end
R.Money = Money

-- The button under the merchant's window
function R:MakeButton()
    if self.button or not (CreateFrame and _G.MerchantFrame) then return self.button end
    local UI = QM.UI
    local b = (UI and UI.PlainButton) and UI.PlainButton(_G.MerchantFrame) or CreateFrame("Button", nil, _G.MerchantFrame)
    b:SetSize(150, 22)
    b:SetPoint("TOPRIGHT", _G.MerchantFrame, "BOTTOMRIGHT", 0, -4)
    b:SetScript("OnClick", function()
        local bought, spent = R:Buy()
        if bought > 0 then
            print(L["MSG_PREFIX"] .. " " .. string.format(L["RESTOCK_BOUGHT"], bought, Money(spent)))
        end
    end)
    b:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L["RESTOCK"], 1, 1, 1)
        local plan, total = R:Plan()
        for _, e in ipairs(plan) do
            GameTooltip:AddDoubleLine(string.format("%s  x%d", tostring(e.name), e.bundles * e.perBundle), Money(e.cost), 0.9, 0.9, 0.9, 1, 1, 1)
        end
        GameTooltip:AddDoubleLine(L["RESTOCK_TOTAL"], Money(total), 1, 0.82, 0, 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b:Hide()
    self.button = b
    return b
end

function R:Update()
    local plan, total = self:Plan()
    if #plan == 0 then
        if self.button then self.button:Hide() end
        return false
    end
    local b = self:MakeButton()
    if not b then return false end
    b:SetText(string.format(L["RESTOCK_BUTTON"], #plan))
    b:Show()
    return true
end

function R:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"MERCHANT_SHOW", "MERCHANT_CLOSED", "MERCHANT_UPDATE", "BAG_UPDATE_DELAYED"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event)
        if event == "MERCHANT_CLOSED" then
            R.open = false
            if R.button then R.button:Hide() end
        elseif event == "MERCHANT_SHOW" then
            R.open = true
            pcall(R.Update, R)
        elseif R.open then
            pcall(R.Update, R)
        end
    end)
    self.frame = frame
end

-- The list, for the settings' "Show the list" (the report window)
function R:PrintList()
    local ids = {}
    for id in pairs(self:List()) do ids[#ids + 1] = id end
    table.sort(ids, function(a, b) return tostring(self:List()[a].name) < tostring(self:List()[b].name) end)
    if #ids == 0 then print(L["RESTOCK_EMPTY"]) return end
    for _, id in ipairs(ids) do
        local e = self:List()[id]
        print(string.format("%s  x%d  |cFFAAAAAA(%d)|r", tostring(e.name), e.amount, id))
    end
end

R:Initialize()
