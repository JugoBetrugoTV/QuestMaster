--[[
    QuestMaster - recipes the player follows, in the tracker (2.63.0)
    ------------------------------------------------------------------
    The idea from Questie 12.4 (Modules\Tracker\TrackerRecipes.lua). The game's
    list of followed recipes and what each needs, against what is in the bags:

        Recipes:List() -> {{id =, name =, reagents = {{name =, collected =, needed =}}}}

    Only on clients that offer the calls: everywhere else the list is empty and
    nothing shows. Asks the game every time: nothing is stored.
]]

local addonName, QM = ...

local Recipes = {}
QM.TrackerRecipes = Recipes

local function Api()
    local T = C_TradeSkillUI
    if T and T.GetRecipesTracked and T.GetRecipeSchematic then return T end
    return nil
end

function Recipes:IsSupported() return Api() ~= nil end

local function ItemName(itemId)
    local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemId)
    if name then return name end
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemId) end
    return RETRIEVING_ITEM_INFO or ("#" .. tostring(itemId))
end

local function ItemCount(itemId)
    if ItemUtil and ItemUtil.GetCraftingReagentCount then
        local ok, count = pcall(ItemUtil.GetCraftingReagentCount, itemId)
        if ok and type(count) == "number" then return count end
    end
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    local ok, count = pcall(get, itemId, true)
    return ok and tonumber(count) or 0
end

-- One slot of a recipe: only what it must have, not what it may take
local function Reagent(slot)
    local first = type(slot.reagents) == "table" and slot.reagents[1]
    if not (slot.required and first) then return nil end
    local needed = tonumber(slot.quantityRequired) or 0
    if first.itemID then
        local collected = 0
        for _, option in ipairs(slot.reagents) do
            if option.itemID then collected = collected + ItemCount(option.itemID) end
        end
        return {name = ItemName(first.itemID), collected = collected, needed = needed}
    elseif first.currencyID and C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo then
        local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfo, first.currencyID)
        if ok and info and info.name then
            return {name = info.name, collected = tonumber(info.quantity) or 0, needed = needed}
        end
    end
    return nil
end

function Recipes:List()
    local out = {}
    local T = Api()
    if not T then return out end
    local ok, ids = pcall(T.GetRecipesTracked, false)
    if not ok or type(ids) ~= "table" then return out end
    for _, id in ipairs(ids) do
        local okRecipe, schematic = pcall(T.GetRecipeSchematic, id, false)
        if okRecipe and type(schematic) == "table" and schematic.name then
            local reagents = {}
            for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
                local reagent = Reagent(slot)
                if reagent then reagents[#reagents + 1] = reagent end
            end
            out[#out + 1] = {id = id, name = schematic.name, reagents = reagents}
        end
    end
    return out
end

-- What changes the lines. Registered only where recipes exist; an event this client does
-- not know is left out.
local function Valid(event)
    if C_EventUtils and C_EventUtils.IsEventValid then
        local ok, valid = pcall(C_EventUtils.IsEventValid, event)
        return ok and valid
    end
    return true
end

function Recipes:Watch()
    if self.frame or not self:IsSupported() or not CreateFrame then return end
    local frame = CreateFrame("Frame")
    self.frame = frame
    local waiting, had = false, false
    local function Redraw()
        waiting = false
        if QM.UpdateTracker then pcall(QM.UpdateTracker, QM) end
    end
    frame:SetScript("OnEvent", function()
        -- No recipe followed, now or before: a change in the bags is none of the tracker's
        local some = #Recipes:List() > 0
        if not some and not had then return end
        had = some
        if waiting then return end
        waiting = true
        if C_Timer then C_Timer.After(0.5, Redraw) else Redraw() end
    end)
    for _, event in ipairs({"TRACKED_RECIPE_UPDATE", "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED", "CURRENCY_DISPLAY_UPDATE"}) do
        if Valid(event) then pcall(frame.RegisterEvent, frame, event) end
    end
end

if CreateFrame then
    local boot = CreateFrame("Frame")
    boot:RegisterEvent("PLAYER_LOGIN")
    boot:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        Recipes:Watch()
    end)
end
