--[[
    QuestMaster Settings - Automation tab
    -------------------------------------
    One tab of the settings window. The window, the search, the per-tab reset
    and the widgets are in Modules\Options.lua, which hands the widgets out as
    QM.OptionsUI; this file only builds the tab's cards (in its own file since
    2.18.0 - it was part of Options.lua). Nothing here keeps state.
]]

local addonName, QM = ...
-- Throwaway values stay in this file: writing the global "_" taints
local _
local L = QM.L
local Kit = QM.OptionsUI
local COLORS, FONT_SIZES = Kit.COLORS, Kit.FONT_SIZES
local CreateCard, CreateToggle, CreateSlider = Kit.Card, Kit.Toggle, Kit.Slider
local CreateDropdown, CreateButton, CreateInput = Kit.Dropdown, Kit.Button, Kit.Input
local LanguageOptions, RegisterThemedElement = Kit.LanguageOptions, Kit.RegisterThemedElement

function QM:CreateAutomationTab(content)
    local y = -8
    local card, cy

    card, y = CreateCard(content, y, L["QUEST_AUTOMATION"], "Interface\\Icons\\Spell_Nature_TimeStop")
    cy = -4
    cy = CreateToggle(card.content, cy, L["AUTO_ACCEPT"], L["AUTO_ACCEPT_DESC"],
        function() return QM.db.profile.auto.acceptQuests end,
        function(v) QM.db.profile.auto.acceptQuests = v end)
    cy = CreateToggle(card.content, cy, L["AUTO_ACCEPT_TRIVIAL"], L["AUTO_ACCEPT_TRIVIAL_DESC"],
        function() return QM.db.profile.auto.acceptTrivial == true end,
        function(v) QM.db.profile.auto.acceptTrivial = v end)
    cy = CreateToggle(card.content, cy, L["AUTO_COMPLETE"], L["AUTO_COMPLETE_DESC"],
        function() return QM.db.profile.auto.completeQuests end,
        function(v) QM.db.profile.auto.completeQuests = v end)
    -- Marks, never picks (Nerdizio's idea): the coin goes on the best seller
    cy = CreateToggle(card.content, cy, L["REWARD_BEST"], L["REWARD_BEST_DESC"],
        function() return QM.db.profile.auto.markBestReward ~= false end,
        function(v)
            QM.db.profile.auto.markBestReward = v
            if QM.RewardHint then QM.RewardHint:Schedule() end
        end)
    -- The key that holds the automation back for one quest (auto.modifier): it was
    -- always Shift, the setting had no place in the window (2.33.3)
    cy = CreateDropdown(card.content, cy, L["AUTO_MODIFIER"], {
            {value = "shift", text = SHIFT_KEY or "Shift"},
            {value = "ctrl", text = CTRL_KEY or "Ctrl"},
            {value = "alt", text = ALT_KEY or "Alt"},
            {value = "none", text = L["NONE"]},
        },
        function() return QM.db.profile.auto.modifier or "shift" end,
        function(v) QM.db.profile.auto.modifier = v end)
    cy = CreateToggle(card.content, cy, L["AUTO_SHARE"], L["AUTO_SHARE_DESC"],
        function() return QM.db.profile.auto.shareQuests end,
        function(v) QM.db.profile.auto.shareQuests = v end)
    -- Questie's rejectSharedInBattleground
    cy = CreateToggle(card.content, cy, L["AUTO_REJECT_BG_SHARE"], L["AUTO_REJECT_BG_SHARE_DESC"],
        function() return QM.db.profile.auto.rejectSharedInBattleground == true end,
        function(v) QM.db.profile.auto.rejectSharedInBattleground = v end)

    card, y = CreateCard(content, y, L["NPC_AUTOMATION"], "Interface\\Icons\\INV_Misc_Coin_02")
    cy = -4
    cy = CreateToggle(card.content, cy, L["NPC_SELL_JUNK"], L["NPC_SELL_JUNK_DESC"],
        function() return QM.db.profile.auto.sellJunk end,
        function(v) QM.db.profile.auto.sellJunk = v end)
    -- 2.82.0: quest items kept safe (Modules\QuestItemGuard.lua)
    cy = CreateToggle(card.content, cy, L["QIG_SETTING"], L["QIG_SETTING_DESC"],
        function() return QM.db.profile.auto.questItemGuard ~= false end,
        function(v) QM.db.profile.auto.questItemGuard = v end)
    -- 2.86.0: ... and marked in the bags (Modules\QuestBagMarks.lua)
    cy = CreateToggle(card.content, cy, L["QBM_SETTING"], L["QBM_SETTING_DESC"],
        function() return QM.db.profile.auto.questItemMarks ~= false end,
        function(v) QM.db.profile.auto.questItemMarks = v; if QM.QuestBagMarks then QM.QuestBagMarks:Refresh() end end)
    cy = CreateToggle(card.content, cy, L["NPC_REPAIR"], L["NPC_REPAIR_DESC"],
        function() return QM.db.profile.auto.repair end,
        function(v) QM.db.profile.auto.repair = v end)
    cy = CreateToggle(card.content, cy, L["NPC_SKIP_GOSSIP"], L["NPC_SKIP_GOSSIP_DESC"],
        function() return QM.db.profile.auto.skipGossip end,
        function(v) QM.db.profile.auto.skipGossip = v end)
    cy = CreateToggle(card.content, cy, L["NPC_TRAIN_ALL"], L["NPC_TRAIN_ALL_DESC"],
        function() return QM.db.profile.auto.trainAll end,
        function(v) QM.db.profile.auto.trainAll = v end)
    cy = CreateToggle(card.content, cy, L["NPC_ROUTE_STEPS"], L["NPC_ROUTE_STEPS_DESC"],
        function() return QM.db.profile.auto.routeSteps end,
        function(v) QM.db.profile.auto.routeSteps = v end)

    -- 2.87.0: restock - what to carry, topped up by a click at the merchant (Modules\Restock.lua)
    -- (inputs beside their labels: a height of its own, as the quest search's card)
    card, y = CreateCard(content, y, L["RESTOCK"], "Interface\\Icons\\INV_Drink_04", 4 + 2 * 28 + 3 * 36 + 8)
    cy = -4
    local restockItem, restockAmount
    restockItem, cy = CreateInput(card.content, cy, L["RESTOCK_ITEM"], 170, nil, nil, nil)
    restockAmount, cy = CreateInput(card.content, cy, L["RESTOCK_AMOUNT"], 60, nil, nil, nil)
    cy = CreateButton(card.content, cy, L["RESTOCK_ADD"], function()
        if not QM.Restock then return end
        local ok, name, amount = QM.Restock:Set(restockItem and restockItem:GetText(), restockAmount and restockAmount:GetText())
        if not ok then
            print(L["MSG_PREFIX"] .. " " .. L["RESTOCK_UNKNOWN"])
        elseif amount == 0 then
            print(L["MSG_PREFIX"] .. " " .. string.format(L["RESTOCK_REMOVED"], tostring(name)))
        else
            print(L["MSG_PREFIX"] .. " " .. string.format(L["RESTOCK_ADDED"], tostring(name), amount))
        end
    end, L["RESTOCK_ADD_DESC"])
    cy = CreateButton(card.content, cy, L["RESTOCK_SHOW"], function()
        if QM.Restock and QM.ShowReport then QM.ShowReport("RESTOCK", function() QM.Restock:PrintList() end) end
    end)
    cy = CreateButton(card.content, cy, L["RESTOCK_CLEAR"], function()
        if QM.Restock then QM.Restock:Clear(); print(L["MSG_PREFIX"] .. " " .. L["RESTOCK_CLEARED"]) end
    end)

    -- Targeting: two toggles and the source dropdown.
    card, y = CreateCard(content, y, L["TARGETING"], "Interface\\Icons\\Ability_Hunter_SniperShot")
    cy = -4
    cy = CreateToggle(card.content, cy, L["TARGETING_MACRO"], L["TARGETING_MACRO_DESC"],
        function() return QM.db.profile.targeting.macro end,
        function(v)
            QM.db.profile.targeting.macro = v
            if v and QM.Targeting then QM.Targeting:Schedule() end
        end)
    cy = CreateToggle(card.content, cy, L["TARGETING_MARKERS"],
        (QM.Targeting and not QM.Targeting.CanMark()) and L["TARGETING_MARKERS_UNAVAILABLE"] or L["TARGETING_MARKERS_DESC"],
        function() return QM.db.profile.targeting.markers end,
        function(v)
            QM.db.profile.targeting.markers = v
            if v and QM.Targeting then QM.Targeting:Schedule() end
        end)
    cy = CreateDropdown(card.content, cy, L["TARGETING_SOURCE"], {
            {value = "auto", text = L["TARGETING_SOURCE_AUTO"]},
            {value = "route", text = L["TARGETING_SOURCE_ROUTE"]},
            {value = "quests", text = L["TARGETING_SOURCE_QUESTS"]},
        },
        function() return QM.db.profile.targeting.source or "auto" end,
        function(v)
            QM.db.profile.targeting.source = v
            if QM.Targeting then QM.Targeting:Schedule() end
        end)
    -- What the macro holds right now, and why (was only /qm targets)
    cy = CreateButton(card.content, cy, L["TARGETING_SHOW"], function()
        QM.ShowReport("TARGETING_SHOW", function() QM:PrintTargets() end)
    end)

    content:SetHeight(math.abs(y) + 20)
end
