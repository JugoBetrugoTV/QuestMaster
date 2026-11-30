--[[
    QuestMaster Settings - Group & chat tab
    ---------------------------------------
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

-- Group & chat: party sync, quest announcements, the level-up line
function QM:CreateSocialTab(content)
    local y = -8
    local card, cy

    -- Party Quest Sync Card
    card, y = CreateCard(content, y, L["PARTY_SYNC"], "Interface\\Icons\\Ability_Warrior_RallyingCry")
    cy = -4
    cy = CreateToggle(card.content, cy, L["ENABLE_PARTY_SYNC"], L["ENABLE_PARTY_SYNC_DESC"],
        function() return QM.db.profile.partySync and QM.db.profile.partySync.enabled end,
        function(v)
            if QM.db.profile.partySync then QM.db.profile.partySync.enabled = v end
            -- the party's marks beside the quest names come and go at once (2.33.3)
            if QM.UpdateTracker then QM:UpdateTracker() end
        end)
    local function SyncOn() return QM.db.profile.partySync ~= nil and QM.db.profile.partySync.enabled == true end
    -- 3.13.0: loot a member still needs (Modules\PartyLoot.lua)
    if QM.PartyLoot then
        cy = CreateToggle(card.content, cy, L["PARTY_LOOT_ON"], L["PARTY_LOOT_ON_DESC"],
            function() return QM.db.profile.partySync and QM.db.profile.partySync.lootNeeds ~= false end,
            function(v) if QM.db.profile.partySync then QM.db.profile.partySync.lootNeeds = v end end,
            SyncOn)
    end
    cy = CreateToggle(card.content, cy, L["PARTY_SHOW_PROGRESS"], L["PARTY_SHOW_PROGRESS_DESC"],
        function() return QM.db.profile.partySync and QM.db.profile.partySync.showInTracker end,
        function(v) if QM.db.profile.partySync then QM.db.profile.partySync.showInTracker = v end; if QM.UpdateTracker then QM:UpdateTracker() end end,
        SyncOn)
    cy = CreateToggle(card.content, cy, L["PARTY_SHOW_INDICATOR"], L["PARTY_SHOW_INDICATOR_DESC"],
        function() return QM.db.profile.partySync and QM.db.profile.partySync.showPartyIndicator end,
        function(v) if QM.db.profile.partySync then QM.db.profile.partySync.showPartyIndicator = v end; if QM.UpdateTracker then QM:UpdateTracker() end end,
        SyncOn)
    -- Was in the saved settings all along, with no switch and no effect
    cy = CreateToggle(card.content, cy, L["PARTY_SEND_PROGRESS"], L["PARTY_SEND_PROGRESS_DESC"],
        function() return QM.db.profile.partySync and QM.db.profile.partySync.broadcastProgress ~= false end,
        function(v) if QM.db.profile.partySync then QM.db.profile.partySync.broadcastProgress = v end end,
        SyncOn)
    cy = CreateToggle(card.content, cy, L["PARTY_SHARE_WAYPOINT"], L["PARTY_SHARE_WAYPOINT_DESC"],
        function() return QM.db.profile.partySync and QM.db.profile.partySync.shareWaypoint ~= false end,
        function(v)
            if QM.db.profile.partySync then QM.db.profile.partySync.shareWaypoint = v end
            if v and QM.BroadcastWaypoint then
                QM:BroadcastWaypoint(true)
            elseif not v and QM.StopSharingWaypoint then
                QM:StopSharingWaypoint()
            end
        end,
        SyncOn)


    -- 3.11.0: requests from other players (Modules\SocialAuto.lua), each off until chosen
    if QM.SocialAuto then
        card, y = CreateCard(content, y, L["SOCIAL_REQUESTS"], "Interface\\Icons\\Spell_Shadow_Twilight")
        cy = -4
        local function So() return QM.SocialAuto:Settings() end
        for _, key in ipairs({"summon", "resurrect", "invites", "duels"}) do
            local upper = string.upper(key)
            cy = CreateToggle(card.content, cy, L["SOCIAL_" .. upper], L["SOCIAL_" .. upper .. "_DESC"],
                function() return So()[key] == true end,
                function(v) So()[key] = v end)
        end
    end

    card, y = CreateCard(content, y, L["QUEST_ANNOUNCEMENTS"], "Interface\\Icons\\INV_Letter_15")
    cy = -4
    -- 3.15.2: the lines only you see (taken, objective done, ready, waypoint) - all at once
    cy = CreateToggle(card.content, cy, L["ANNOUNCE_OWN_CHAT"], L["ANNOUNCE_OWN_CHAT_DESC"],
        function() return QM.db.profile.announce.ownChat ~= false end,
        function(v) QM.db.profile.announce.ownChat = v end)
    cy = CreateToggle(card.content, cy, L["ANNOUNCE_ACCEPT"], L["ANNOUNCE_ACCEPT_DESC"],
        function() return QM.db.profile.announce.accept end,
        function(v) QM.db.profile.announce.accept = v end)
    cy = CreateDropdown(card.content, cy, L["ACCEPT_CHANNEL"],
        {
            {value = "PARTY", text = L["CHANNEL_PARTY"]},
            {value = "GUILD", text = L["CHANNEL_GUILD"]},
            {value = "NONE", text = L["CHANNEL_DISABLED"]},
        },
        function() return QM.db.profile.announce.acceptChannel or "PARTY" end,
        function(v) QM.db.profile.announce.acceptChannel = v end,
        function()
            local a = QM.db.profile.announce
            return a.accept == true or a.abandon == true or a.itemStarts == true
        end)
    -- A line in the own chat when an objective is done (announce.progress, read when an
    -- objective finishes): it had no place in the window (2.33.3)
    cy = CreateToggle(card.content, cy, L["ANNOUNCE_PROGRESS"], L["ANNOUNCE_PROGRESS_DESC"],
        function() return QM.db.profile.announce.progress == true end,
        function(v) QM.db.profile.announce.progress = v end)
    -- 2.81.0: ... and each objective reached to the group, as Questie does
    cy = CreateToggle(card.content, cy, L["ANNOUNCE_PROGRESS_GROUP"], L["ANNOUNCE_PROGRESS_GROUP_DESC"],
        function() return QM.db.profile.announce.progressGroup == true end,
        function(v) QM.db.profile.announce.progressGroup = v end)
    cy = CreateToggle(card.content, cy, L["ANNOUNCE_DONE"], L["ANNOUNCE_DONE_DESC"],
        function() return QM.db.profile.announce.complete end,
        function(v) QM.db.profile.announce.complete = v end)
    cy = CreateDropdown(card.content, cy, L["COMPLETE_CHANNEL"],
        {
            {value = "PARTY", text = L["CHANNEL_PARTY"]},
            {value = "GUILD", text = L["CHANNEL_GUILD"]},
            {value = "NONE", text = L["CHANNEL_DISABLED"]},
        },
        function() return QM.db.profile.announce.completeChannel or "PARTY" end,
        function(v) QM.db.profile.announce.completeChannel = v end,
        function() return QM.db.profile.announce.complete == true end)
    -- The handed-in quest as a link in the line (Questie does the same)
    -- 2.71.0: for every line about a quest (taken, handed in, abandoned, item), also in the own chat
    local function AnyQuestLine()
        local a = QM.db.profile.announce
        return a.accept == true or a.complete == true or a.abandon == true or a.itemStarts == true or a.progress == true
            or a.progressGroup == true
    end
    cy = CreateToggle(card.content, cy, L["ANNOUNCE_LINK"], L["ANNOUNCE_LINK_DESC"],
        function() return QM.db.profile.announce.completeLink ~= false end,
        function(v) QM.db.profile.announce.completeLink = v end,
        AnyQuestLine)
    -- "(via QuestMaster)" at the end of what goes to the group or the guild
    cy = CreateToggle(card.content, cy, L["ANNOUNCE_TAG"], L["ANNOUNCE_TAG_DESC"],
        function() return QM.db.profile.announce.questTag ~= false end,
        function(v) QM.db.profile.announce.questTag = v end,
        function()
            local a = QM.db.profile.announce
            return a.accept == true or a.complete == true or a.abandon == true or a.itemStarts == true
                or a.progressGroup == true
        end)
    -- Questie's: an abandoned quest, an item that starts one (both to the accept channel above)
    cy = CreateToggle(card.content, cy, L["ANNOUNCE_ABANDON"], L["ANNOUNCE_ABANDON_DESC"],
        function() return QM.db.profile.announce.abandon == true end,
        function(v) QM.db.profile.announce.abandon = v end)
    cy = CreateToggle(card.content, cy, L["ANNOUNCE_ITEM_STARTS"], L["ANNOUNCE_ITEM_STARTS_DESC"],
        function() return QM.db.profile.announce.itemStarts == true end,
        function(v) QM.db.profile.announce.itemStarts = v end)
    -- ... and a quest taken without its breadcrumb (QM:CheckBreadcrumb)
    cy = CreateToggle(card.content, cy, L["ANNOUNCE_BREADCRUMB"], L["ANNOUNCE_BREADCRUMB_DESC"],
        function() return QM.db.profile.announce.breadcrumb ~= false end,
        function(v) QM.db.profile.announce.breadcrumb = v end)
    cy = CreateToggle(card.content, cy, L["AUTO_ABANDON_BREADCRUMB"], L["AUTO_ABANDON_BREADCRUMB_DESC"],
        function() return QM.db.profile.auto.abandonBreadcrumbFollowup == true end,
        function(v) QM.db.profile.auto.abandonBreadcrumbFollowup = v end)

    card, y = CreateCard(content, y, L["LEVEL_UP_ANNOUNCEMENTS"], "Interface\\Icons\\Spell_Holy_ProclaimChampion")
    cy = -4
    -- Where the ding goes: one place (2.79.1, Modules/LevelAnnounce.lua) -
    -- automatic is the group's chat in a group, alone the emote
    local LA = QM.LevelAnnounce
    if LA then
        cy = CreateToggle(card.content, cy, L["ANNOUNCE_LEVEL_UP"], L["LEVELUP_DESC"],
            function() return LA:IsEnabled() end,
            function(v) LA:SetEnabled(v) end)
        local function DingOn() return LA:IsEnabled() == true end
        cy = CreateDropdown(card.content, cy, L["LEVELUP_WHERE"], {
                {value = "auto", text = L["LEVELUP_WHERE_AUTO"]},
                {value = "EMOTE", text = L["CHANNEL_EMOTE"]},
                {value = "GROUP", text = L["CHANNEL_PARTY"]},
                {value = "GUILD", text = L["CHANNEL_GUILD"]},
            },
            function() return LA:Where() end,
            function(v) LA:SetWhere(v) end,
            DingOn)
        local whereNote = card.content:CreateFontString(nil, "OVERLAY")
        whereNote:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        whereNote:SetPoint("TOPLEFT", 4, cy - 2)
        whereNote:SetWidth((card.contentWidth or 360) - 8)
        whereNote:SetJustifyH("LEFT")
        whereNote:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
        whereNote:SetText(L["LEVELUP_WHERE_DESC"])
        local noteH = whereNote.GetStringHeight and whereNote:GetStringHeight()
        cy = cy - math.max(28, (type(noteH) == "number" and noteH or 0) + 10)
        -- The line's own language: the addon's by default, or any other -
        -- the same list as the addon language above, without "automatic"
        local lineLanguages = {{value = "addon", text = L["LEVELUP_LANGUAGE_ADDON"]}}
        for _, option in ipairs(LanguageOptions()) do
            if option.value ~= "auto" then lineLanguages[#lineLanguages + 1] = option end
        end
        cy = CreateDropdown(card.content, cy, L["LEVELUP_LANGUAGE"], lineLanguages,
            function() return QM.db.profile.announce.levelUpLanguage or "addon" end,
            function(v) QM.db.profile.announce.levelUpLanguage = v end,
            DingOn)
        cy = CreateToggle(card.content, cy, L["LEVELUP_TIME"], L["LEVELUP_TIME_DESC"],
            function() return QM.db.profile.announce.levelUpTime ~= false end,
            function(v) QM.db.profile.announce.levelUpTime = v end,
            DingOn)
        cy = CreateToggle(card.content, cy, L["LEVELUP_TAG"], L["LEVELUP_TAG_DESC"],
            function() return QM.db.profile.announce.levelUpTag ~= false end,
            function(v) QM.db.profile.announce.levelUpTag = v end,
            DingOn)
        cy = CreateButton(card.content, cy, L["LEVELUP_PREVIEW"], function() LA:Preview() end)
        -- 2.79.9: the line once for real, marked as a test - does it arrive?
        if LA.SendTest then
            cy = CreateButton(card.content, cy, L["LEVELUP_SEND_TEST"], function() LA:SendTest() end,
                L["LEVELUP_SEND_TEST_DESC"])
        end
        -- Chat types the game refused (one line each, and a way to try again)
        local blocked = LA.BlockedList and LA:BlockedList() or {}
        if #blocked > 0 then
            local note = card.content:CreateFontString(nil, "OVERLAY")
            note:SetFont(QM:GetFont(), FONT_SIZES.small, "")
            note:SetPoint("TOPLEFT", 4, cy - 4)
            note:SetWidth((card.contentWidth or 360) - 8)
            note:SetJustifyH("LEFT")
            note:SetTextColor(1, 0.55, 0.2)
            note:SetText(string.format(L["LEVELUP_BLOCKED_NOTE"], table.concat(blocked, ", ")))
            cy = cy - 40
            cy = CreateButton(card.content, cy, L["LEVELUP_BLOCKED_RESET"], function()
                LA:ClearBlocked()
                if QM.SelectTab then QM:SelectTab(Kit.Frame() and Kit.Frame().currentTab or "social") end
            end)
        end
    end

    content:SetHeight(math.abs(y) + 20)
end
