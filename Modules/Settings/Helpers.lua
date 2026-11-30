--[[
    QuestMaster Settings - Helpers tab (2.89.0)
    -------------------------------------------
    What helps along the way, in one place: the Statistics tab had become a
    collection of everything (2.89.0, the author: "improve the settings'
    layout - without losing a function"). Moved here as they were, nothing
    left out:
      REMINDERS       bags, repairs, breath, corpse or spirit healer
      MENTOR_TITLE    the codex, the dungeon journal, quests before a dungeon,
                      trainer, talents, mount
      TALENT_PLAN     the player's own talent plan
      GEAR_TITLE      the gear help
      INSTANCE_TITLE  five instances an hour, the lockouts
      CHARS_TITLE     every character of the account
]]

local addonName, QM = ...
local _
local L = QM.L
local Kit = QM.OptionsUI
local COLORS, FONT_SIZES = Kit.COLORS, Kit.FONT_SIZES
local CreateCard, CreateToggle, CreateSlider = Kit.Card, Kit.Toggle, Kit.Slider
local CreateDropdown, CreateButton, CreateInput = Kit.Dropdown, Kit.Button, Kit.Input

function QM:CreateHelpersTab(content)
    local y = -8
    local card, cy

    card, y = CreateCard(content, y, L["REMINDERS"], "Interface\\Icons\\INV_Misc_Bell_01")
    cy = -4
    cy = CreateToggle(card.content, cy, L["ENABLE_REMINDERS"], L["ENABLE_REMINDERS_DESC"],
        function() return QM.db.profile.reminders and QM.db.profile.reminders.enabled end,
        function(v) if QM.db.profile.reminders then QM.db.profile.reminders.enabled = v end; if QM.UpdateInfoBar then QM:UpdateInfoBar() end end)
    cy = CreateToggle(card.content, cy, L["BAG_SPACE_WARNING"], L["BAG_SPACE_WARNING_DESC"],
        function() return QM.db.profile.reminders and QM.db.profile.reminders.bagsFull end,
        function(v) if QM.db.profile.reminders then QM.db.profile.reminders.bagsFull = v end; if QM.UpdateInfoBar then QM:UpdateInfoBar() end end)
    cy = CreateSlider(card.content, cy, L["BAG_THRESHOLD"], 1, 10, 1,
        function() return QM.db.profile.reminders and QM.db.profile.reminders.bagsThreshold or 4 end,
        function(v) if QM.db.profile.reminders then QM.db.profile.reminders.bagsThreshold = v end end,
        function(v) return string.format("%d %s", v, L["SLOTS"]) end)
    cy = CreateToggle(card.content, cy, L["REPAIR_WARNING"], L["REPAIR_WARNING_DESC"],
        function() return QM.db.profile.reminders and QM.db.profile.reminders.repairNeeded end,
        function(v) if QM.db.profile.reminders then QM.db.profile.reminders.repairNeeded = v end; if QM.UpdateInfoBar then QM:UpdateInfoBar() end end)
    cy = CreateSlider(card.content, cy, L["REPAIR_THRESHOLD"], 5, 75, 5,
        function() return QM.db.profile.reminders and QM.db.profile.reminders.repairThreshold or 25 end,
        function(v) if QM.db.profile.reminders then QM.db.profile.reminders.repairThreshold = v end; if QM.UpdateInfoBar then QM:UpdateInfoBar() end end,
        function(v) return string.format("%d%%", v) end)
    -- 2.86.0: under water, and as a ghost (Modules\BreathWarning.lua, Modules\DeathHelper.lua)
    cy = CreateToggle(card.content, cy, L["BREATH_SETTING"], L["BREATH_SETTING_DESC"],
        function() return not (QM.db.profile.reminders and QM.db.profile.reminders.breathWarning == false) end,
        function(v) if QM.db.profile.reminders then QM.db.profile.reminders.breathWarning = v end end)
    cy = CreateToggle(card.content, cy, L["DEATH_SETTING"], L["DEATH_SETTING_DESC"],
        function() return not (QM.db.profile.reminders and QM.db.profile.reminders.deathAdvice == false) end,
        function(v) if QM.db.profile.reminders then QM.db.profile.reminders.deathAdvice = v end end)

    -- The mentor (Modules/Mentor.lua, 2.36.0): three more tips in the same list
    card, y = CreateCard(content, y, L["MENTOR_TITLE"], "Interface\\Icons\\INV_Misc_Book_11")
    cy = -4
    local function Remind() return QM.db.profile.reminders or {} end
    cy = CreateButton(card.content, cy, L["CODEX_OPEN"], function() if QM.Hub then QM.Hub:Show("codex") end end)
    cy = CreateButton(card.content, cy, L["DUNGEON_OPEN"], function() if QM.Hub then QM.Hub:Show("dungeons") end end)
    -- 2.84.0: near a dungeon's entrance, its quests still to pick up (Modules\DungeonPickup.lua)
    cy = CreateToggle(card.content, cy, L["DPU_SETTING"], L["DPU_SETTING_DESC"],
        function() return Remind().dungeonPickup ~= false end,
        function(v) if QM.db.profile.reminders then QM.db.profile.reminders.dungeonPickup = v end end)
    local function Redraw() if QM.Mentor then QM.Mentor:Changed() elseif QM.UpdateInfoBar then QM:UpdateInfoBar() end end
    cy = CreateToggle(card.content, cy, L["MENTOR_TRAIN"], L["MENTOR_TRAIN_DESC"],
        function() return Remind().train ~= false end,
        function(v) if QM.db.profile.reminders then QM.db.profile.reminders.train = v end; Redraw() end)
    cy = CreateToggle(card.content, cy, L["MENTOR_TALENTS"], L["MENTOR_TALENTS_DESC"],
        function() return Remind().talents ~= false end,
        function(v) if QM.db.profile.reminders then QM.db.profile.reminders.talents = v end; Redraw() end)
    cy = CreateToggle(card.content, cy, L["MENTOR_MOUNT"], L["MENTOR_MOUNT_DESC"],
        function() return Remind().mount ~= false end,
        function(v) if QM.db.profile.reminders then QM.db.profile.reminders.mount = v end; Redraw() end)
    cy = CreateSlider(card.content, cy, L["MENTOR_MOUNT_LEVEL"], 10, 80, 1,
        function() return Remind().mountLevel or (QM.Mentor and (QM.Mentor:MountGoal())) or 40 end,
        function(v) if QM.db.profile.reminders then QM.db.profile.reminders.mountLevel = v end; Redraw() end,
        function(v) return string.format("%s %d", L["SPLITS_LEVEL_SHORT"], v) end)
    cy = CreateSlider(card.content, cy, L["MENTOR_MOUNT_GOLD"], 1, 1000, 1,
        function() return Remind().mountGold or (QM.Mentor and select(2, QM.Mentor:MountGoal())) or 100 end,
        function(v) if QM.db.profile.reminders then QM.db.profile.reminders.mountGold = v end; Redraw() end,
        function(v) return string.format("%dg", v) end)
    cy = CreateButton(card.content, cy, L["MENTOR_OPEN"], function() QM:OpenStatisticsPage("mentor") end)

    -- 2.85.0: the player's own talent plan (Modules\TalentPlan.lua) - recorded, shared, marked
    card, y = CreateCard(content, y, L["TALENT_PLAN"], "Interface\\Icons\\INV_Misc_Book_09")
    cy = -4
    local function TPS() QM.db.profile.talentPlan = QM.db.profile.talentPlan or {} return QM.db.profile.talentPlan end
    local function Plan() return QM.TalentPlan end
    cy = CreateToggle(card.content, cy, L["TALENT_PLAN_RECORD"], L["TALENT_PLAN_RECORD_DESC"],
        function() return Plan() ~= nil and Plan():IsRecording() end,
        function(v)
            if not Plan() then return end
            if v then
                if not Plan():StartRecording() then print(L["MSG_PREFIX"] .. " " .. L["TALENT_PLAN_NO_TREE"]) end
            else
                Plan():StopRecording()
            end
        end)
    cy = CreateToggle(card.content, cy, L["TALENT_PLAN_MARKS"], L["TALENT_PLAN_MARKS_DESC"],
        function() return TPS().marks ~= false end,
        function(v) TPS().marks = v; if Plan() then Plan():Refresh() end end)
    cy = CreateToggle(card.content, cy, L["TALENT_PLAN_LINE"], L["TALENT_PLAN_LINE_DESC"],
        function() return TPS().line ~= false end,
        function(v) TPS().line = v end)
    cy = CreateButton(card.content, cy, L["TALENT_PLAN_COPY"], function()
        local text = Plan() and Plan():Export()
        if not text then print(L["MSG_PREFIX"] .. " " .. L["TALENT_PLAN_EMPTY"]) return end
        if QM.ShowCopyText then QM.ShowCopyText("TALENT_PLAN", text, #Plan():Plan().picks) end
    end)
    cy = CreateButton(card.content, cy, L["TALENT_PLAN_PASTE"], function()
        if not (Plan() and QM.ShowPasteText) then return end
        QM.ShowPasteText("TALENT_PLAN_PASTE", "TALENT_PLAN_PASTE_HINT", function(text)
            local ok, result = Plan():Import(text)
            if ok then return true, string.format(L["TALENT_PLAN_PASTED"], result) end
            -- another class's plan, a newer format, or not a plan at all
            local why = (result == "class" or result == "version") and string.upper(result) or "FORMAT"
            return false, L["TALENT_PLAN_BAD_" .. why]
        end)
    end)
    cy = CreateButton(card.content, cy, L["TALENT_PLAN_CLEAR"], function()
        if Plan() then Plan():Clear(); print(L["MSG_PREFIX"] .. " " .. L["TALENT_PLAN_CLEARED"]) end
    end)

    -- Gear help (Modules/Gear.lua, 2.37.0): upgrades by stat weights
    card, y = CreateCard(content, y, L["GEAR_TITLE"], "Interface\\Icons\\INV_Chest_Chain_05")
    cy = -4
    local function GearProfile()
        QM.db.profile.gear = QM.db.profile.gear or {}
        return QM.db.profile.gear
    end
    cy = CreateToggle(card.content, cy, L["GEAR_TOOLTIP"], L["GEAR_TOOLTIP_DESC"],
        function() return GearProfile().tooltip ~= false end,
        function(v) GearProfile().tooltip = v; if QM.Gear then QM.Gear.lineCache = nil end end)
    cy = CreateToggle(card.content, cy, L["GEAR_CHIP"], L["GEAR_CHIP_DESC"],
        function() return Remind().gear ~= false end,
        function(v) if QM.db.profile.reminders then QM.db.profile.reminders.gear = v end; Redraw() end)
    if QM.Gear then
        local roles = {{value = "", text = L["GEAR_ROLE_AUTO"]}}
        for _, spec in ipairs(QM.Gear:Roles()) do
            roles[#roles + 1] = {value = spec[1], text = QM.Gear:RoleName(spec[1])}
        end
        cy = CreateDropdown(card.content, cy, L["GEAR_ROLE"], roles,
            function() return QM.Gear:Store().role or "" end,
            function(v) QM.Gear:SetRole(v ~= "" and v or nil) end)
        cy = CreateButton(card.content, cy, L["GEAR_RESET"], function() QM.Gear:ResetWeights() end)
    end
    cy = CreateButton(card.content, cy, L["GEAR_OPEN"], function() QM:OpenStatisticsPage("gear") end)

    -- 2.87.0: five instances an hour, and the raid lockouts (Modules\InstanceLog.lua)
    card, y = CreateCard(content, y, L["INSTANCE_TITLE"], "Interface\\Icons\\INV_Misc_Key_03")
    cy = -4
    cy = CreateToggle(card.content, cy, L["INSTANCE_SETTING"], L["INSTANCE_SETTING_DESC"],
        function() return not (QM.db.profile.reminders and QM.db.profile.reminders.instanceCount == false) end,
        function(v) if QM.db.profile.reminders then QM.db.profile.reminders.instanceCount = v end end)
    cy = CreateButton(card.content, cy, L["INSTANCE_SHOW"], function()
        if QM.InstanceLog then QM.InstanceLog:ShowReport() end
    end)

    -- 2.88.0: every character of the account (Modules\Characters.lua)
    card, y = CreateCard(content, y, L["CHARS_TITLE"], "Interface\\Icons\\INV_Misc_GroupNeedMore")
    cy = -4
    local function Chars() QM.db.profile.characters = QM.db.profile.characters or {} return QM.db.profile.characters end
    cy = CreateToggle(card.content, cy, L["CHARS_SETTING"], L["CHARS_SETTING_DESC"],
        function() return Chars().enabled ~= false end,
        function(v) Chars().enabled = v; if v and QM.Characters then QM.Characters:Save() end end)
    cy = CreateButton(card.content, cy, L["CHARS_SHOW"], function()
        if QM.Characters then QM.Characters:Show() end
    end)
    cy = CreateButton(card.content, cy, L["CHARS_FORGET"], function()
        if QM.Characters then QM.Characters:Forget(); print(L["MSG_PREFIX"] .. " " .. L["CHARS_FORGOTTEN"]) end
    end)

    content:SetHeight(math.abs(y) + 20)
end
