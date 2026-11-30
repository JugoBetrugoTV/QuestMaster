--[[
    QuestMaster Settings - Voices tab (2.89.0)
    ------------------------------------------
    The quest text read aloud (Modules\Voice.lua): the voices come in the
    optional packs QuestMaster_Voices_*; Spoken or VoiceOver read instead.
    It was one card of 17 controls on the General tab until 2.89.0; the same
    controls now in four cards of a tab of their own (nothing left out):
      VOICE_CARD           on, and what is read when
      VOICE_PLAYBACK_CARD  how it plays: music, the NPCs' own voices, the channel,
                           what NPCs say when spoken to
      VOICE_BAR_CARD       the bar and the text on it
      PLACES_CARD          (2.90.0) the stories of zones and areas
      READABLES_CARD       (2.91.0) books, notes, letters and plaques
      BOSSES_CARD          (2.92.0) the bosses' stories
      VOICE_TOOLS_CARD     the packs, a test, stop, again, the check, the status
]]

local addonName, QM = ...
local _
local L = QM.L
local Kit = QM.OptionsUI
local COLORS, FONT_SIZES = Kit.COLORS, Kit.FONT_SIZES
local CreateCard, CreateToggle = Kit.Card, Kit.Toggle
local CreateDropdown, CreateButton = Kit.Dropdown, Kit.Button

function QM:CreateVoiceTab(content)
    local y = -8
    local card, cy
    local voiceNote
    local function V() return QM.db.profile.voice end
    local function VoiceNote()
        if voiceNote and QM.Voice then voiceNote:SetText(QM.Voice:StatusText() .. "\n" .. L["VOICE_PACKS_HINT"]) end
    end
    -- On unless the player switched it off (Voice:Enabled)
    local function VoiceOn() return V().enabled == true or not V().chosen end

    -- On, and what is read when
    card, y = CreateCard(content, y, L["VOICE_CARD"], "Interface\\Icons\\INV_Misc_Book_09")
    cy = -4
    cy = CreateToggle(card.content, cy, L["VOICE_ENABLE"], L["VOICE_ENABLE_DESC"],
        VoiceOn,
        function(v)
            if QM.Voice then QM.Voice:SetEnabled(v) else V().enabled, V().chosen = v, true end
            VoiceNote()
            if QM.UpdateTracker then QM:UpdateTracker() end
        end)
    cy = CreateToggle(card.content, cy, L["VOICE_AUTOPLAY"], L["VOICE_AUTOPLAY_DESC"],
        function() return V().autoplay ~= false end,
        function(v) V().autoplay = v end, VoiceOn)
    -- 2.52.0: a quest giver's list reads its first quest, no click needed
    cy = CreateToggle(card.content, cy, L["VOICE_ON_TALK"], L["VOICE_ON_TALK_DESC"],
        function() return V().readOnTalk ~= false end,
        function(v) V().readOnTalk = v end, VoiceOn)
    cy = CreateToggle(card.content, cy, L["VOICE_HAND_IN"], L["VOICE_HAND_IN_DESC"],
        function() return V().readHandIn ~= false end,
        function(v) V().readHandIn = v end, VoiceOn)
    cy = CreateToggle(card.content, cy, L["VOICE_KEEP_PLAYING"], L["VOICE_KEEP_PLAYING_DESC"],
        function() return V().keepPlaying ~= false end,
        function(v) V().keepPlaying = v end, VoiceOn)
    cy = CreateToggle(card.content, cy, L["VOICE_STOP_DECLINED"], L["VOICE_STOP_DECLINED_DESC"],
        function() return V().stopDeclined ~= false end,
        function(v) V().stopDeclined = v end, VoiceOn)

    -- How it plays
    card, y = CreateCard(content, y, L["VOICE_PLAYBACK_CARD"], "Interface\\Icons\\INV_Misc_Drum_01")
    cy = -4
    cy = CreateToggle(card.content, cy, L["VOICE_LOWER_MUSIC"], L["VOICE_LOWER_MUSIC_DESC"],
        function() return V().lowerMusic ~= false end,
        function(v)
            V().lowerMusic = v
            if not v and QM.Voice then QM.Voice:LowerMusic(false) end
        end, VoiceOn)
    cy = CreateToggle(card.content, cy, L["VOICE_MUTE_NPC"], L["VOICE_MUTE_NPC_DESC"],
        function() return V().muteNpcVoices ~= false end,
        function(v)
            V().muteNpcVoices = v
            if not v and QM.Voice then QM.Voice:MuteNpcVoices(false) end
        end, VoiceOn)
    local voiceChannels = {}
    for _, channel in ipairs(QM.SOUND_CHANNELS or {"Master"}) do
        voiceChannels[#voiceChannels + 1] = {value = channel, text = L["SOUND_CHANNEL_" .. channel:upper()]}
    end
    cy = CreateDropdown(card.content, cy, L["VOICE_CHANNEL"], voiceChannels,
        function() return V().channel or "Master" end,
        function(v) V().channel = v end)
    -- 2.50.0: what NPCs say when spoken to (QuestMaster_Voices_Gossip)
    local gossipModes = {}
    for _, mode in ipairs(QM.Voice and QM.Voice.GOSSIP_MODES or {"always", "questGivers", "once", "never"}) do
        gossipModes[#gossipModes + 1] = {value = mode, text = L["VOICE_GOSSIP_" .. mode:upper()]}
    end
    cy = CreateDropdown(card.content, cy, L["VOICE_GOSSIP"], gossipModes,
        function() return (QM.Voice and QM.Voice.GossipMode) and QM.Voice:GossipMode() or V().gossip or "questGivers" end,
        function(v)
            if QM.Voice and QM.Voice.SetGossipMode then QM.Voice:SetGossipMode(v) else V().gossip = v end
            VoiceNote()
        end, VoiceOn)

    -- The bar (2.49.0) and the text to read along on it (2.77.0)
    card, y = CreateCard(content, y, L["VOICE_BAR_CARD"], "Interface\\Icons\\INV_Misc_Note_01")
    cy = -4
    cy = CreateToggle(card.content, cy, L["VOICE_SHOW_BAR"], L["VOICE_SHOW_BAR_DESC"],
        function() return V().showBar ~= false end,
        function(v)
            V().showBar = v
            if QM.Voice then QM.Voice:RefreshBar() end
        end, VoiceOn)
    -- 3.15.0: the bar's look - as the dialogue window, or dark like the tracker
    cy = CreateDropdown(card.content, cy, L["VOICE_BAR_LOOK"], {
            {value = "auto", text = L["VOICE_BAR_LOOK_AUTO"]},
            {value = "dark", text = L["VOICE_BAR_LOOK_DARK"]},
            {value = "scroll", text = L["VOICE_BAR_LOOK_SCROLL"]},
        },
        function() local v = V().barLook return (v == "dark" or v == "scroll") and v or "auto" end,
        function(v) V().barLook = v; if QM.Voice then QM.Voice:RefreshBar() end end)
    -- 3.0.0: subtitles - the spoken words in full ink (word by word where the line has the times)
    cy = CreateToggle(card.content, cy, L["VOICE_FOLLOW_WORDS"], L["VOICE_FOLLOW_WORDS_DESC"],
        function() return V().followWords ~= false end,
        function(v) V().followWords = v; if QM.Voice and QM.Voice.RefreshBar then QM.Voice:RefreshBar() end end)
    -- 3.17.0 (user_4pkxjvgli68nh2y0: "I like to look at the NPC when they speak"): the speaker's head
    cy = CreateToggle(card.content, cy, L["VOICE_PORTRAIT"], L["VOICE_PORTRAIT_DESC"],
        function() return V().portrait ~= false end,
        function(v)
            V().portrait = v
            if QM.Voice then QM.Voice:RefreshBar() end
        end, function() return VoiceOn() and V().showBar ~= false end)
    cy = CreateToggle(card.content, cy, L["VOICE_SHOW_TEXT"], L["VOICE_SHOW_TEXT_DESC"],
        function() return V().showText ~= false end,
        function(v)
            V().showText = v
            if QM.Voice then QM.Voice:RefreshBar() end
        end, function() return VoiceOn() and V().showBar ~= false end)

    -- 2.90.0: the stories of zones and areas (Modules\Places.lua, the pack QuestMaster_Voices_ZoneLore)
    card, y = CreateCard(content, y, L["PLACES_CARD"], "Interface\\Icons\\INV_Misc_Map_01")
    cy = -4
    local function Pl() QM.db.profile.places = QM.db.profile.places or {} return QM.db.profile.places end
    local function PlacesOn() return Pl().enabled ~= false end
    local placesNote
    cy = CreateToggle(card.content, cy, L["PLACES_ON"], L["PLACES_ON_DESC"],
        function() return Pl().enabled ~= false end,
        function(v) Pl().enabled = v; if QM.Places then pcall(QM.Places.OnMapShown, QM.Places) end end)
    cy = CreateToggle(card.content, cy, L["PLACES_KNOWN"], L["PLACES_KNOWN_DESC"],
        function() return Pl().known == true end,
        function(v) Pl().known = v end, PlacesOn)
    cy = CreateToggle(card.content, cy, L["PLACES_MAP"], L["PLACES_MAP_DESC"],
        function() return Pl().mapPanel ~= false end,
        function(v) Pl().mapPanel = v; if QM.Places then pcall(QM.Places.OnMapShown, QM.Places) end end, PlacesOn)
    cy = CreateButton(card.content, cy, L["PLACES_READ_HERE"], function()
        if QM.Places and not QM.Places:ReadHere() then print(L["MSG_PREFIX"] .. " " .. L["PLACES_NONE_HERE"]) end
    end)
    cy = CreateButton(card.content, cy, L["PLACES_FORGET"], function()
        if QM.Places then QM.Places:ForgetHeard(); print(L["MSG_PREFIX"] .. " " .. L["PLACES_FORGOTTEN"]) end
    end)
    cy = CreateButton(card.content, cy, L["COMPENDIUM_OPEN"], function()
        if QM.Hub and QM.Hub.Show then QM.Hub:Show("storyPlaces") end
    end, L["COMPENDIUM_OPEN_DESC"])
    placesNote = card.content:CreateFontString(nil, "OVERLAY")
    placesNote:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    placesNote:SetPoint("TOPLEFT", 0, cy - 4)
    placesNote:SetWidth((card.contentWidth or 360) - 8)
    placesNote:SetJustifyH("LEFT")
    placesNote:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])
    placesNote:SetText((QM.Places and QM.Places:Installed()) and L["PLACES_STATUS_OK"] or L["PLACES_STATUS_MISSING"])

    -- 2.91.0: books, notes, letters and plaques (Modules\Readables.lua, the pack QuestMaster_Voices_BooksLetters)
    card, y = CreateCard(content, y, L["READABLES_CARD"], "Interface\\Icons\\INV_Misc_Book_09")
    cy = -4
    local function Rd() QM.db.profile.readables = QM.db.profile.readables or {} return QM.db.profile.readables end
    local function ReadablesOn() return Rd().enabled ~= false end
    local function RefreshBook() if QM.Readables then pcall(QM.Readables.RefreshButton, QM.Readables) end end
    cy = CreateToggle(card.content, cy, L["READABLES_ON"], L["READABLES_ON_DESC"],
        function() return Rd().enabled ~= false end,
        function(v) Rd().enabled = v; RefreshBook() end)
    cy = CreateToggle(card.content, cy, L["READABLES_AUTO"], L["READABLES_AUTO_DESC"],
        function() return Rd().auto ~= false end,
        function(v) Rd().auto = v end, ReadablesOn)
    cy = CreateToggle(card.content, cy, L["READABLES_WHOLE"], L["READABLES_WHOLE_DESC"],
        function() return Rd().wholeBook ~= false end,
        function(v) Rd().wholeBook = v end, ReadablesOn)
    cy = CreateToggle(card.content, cy, L["READABLES_ONCE"], L["READABLES_ONCE_DESC"],
        function() return Rd().once == true end,
        function(v) Rd().once = v end, ReadablesOn)
    cy = CreateToggle(card.content, cy, L["READABLES_STOP_CLOSE"], L["READABLES_STOP_CLOSE_DESC"],
        function() return Rd().stopOnClose == true end,
        function(v) Rd().stopOnClose = v end, ReadablesOn)
    cy = CreateToggle(card.content, cy, L["READABLES_SHOW_BUTTON"], L["READABLES_SHOW_BUTTON_DESC"],
        function() return Rd().button ~= false end,
        function(v) Rd().button = v; RefreshBook() end, ReadablesOn)
    cy = CreateButton(card.content, cy, L["READABLES_FORGET"], function()
        if QM.Readables then QM.Readables:ForgetRead(); print(L["MSG_PREFIX"] .. " " .. L["READABLES_FORGOTTEN"]) end
    end)
    cy = CreateButton(card.content, cy, L["COMPENDIUM_OPEN"], function()
        if QM.Hub and QM.Hub.Show then QM.Hub:Show("storyBooks") end
    end, L["COMPENDIUM_OPEN_DESC"])
    local readablesNote = card.content:CreateFontString(nil, "OVERLAY")
    readablesNote:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    readablesNote:SetPoint("TOPLEFT", 0, cy - 4)
    readablesNote:SetWidth((card.contentWidth or 360) - 8)
    readablesNote:SetJustifyH("LEFT")
    readablesNote:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])
    readablesNote:SetText((QM.Readables and QM.Readables:Installed()) and L["READABLES_STATUS_OK"] or L["READABLES_STATUS_MISSING"])

    -- 2.92.0: the bosses' stories (Modules\Bosses.lua, the pack QuestMaster_Voices_BossLegends)
    card, y = CreateCard(content, y, L["BOSSES_CARD"], "Interface\\Icons\\INV_Misc_Head_Dragon_01")
    cy = -4
    local function Bo() QM.db.profile.bosses = QM.db.profile.bosses or {} return QM.db.profile.bosses end
    local function BossesOn() return Bo().enabled ~= false end
    cy = CreateToggle(card.content, cy, L["BOSSES_ON"], L["BOSSES_ON_DESC"],
        function() return Bo().enabled ~= false end,
        function(v) Bo().enabled = v end)
    cy = CreateToggle(card.content, cy, L["BOSSES_WORLD"], L["BOSSES_WORLD_DESC"],
        function() return Bo().world ~= false end,
        function(v) Bo().world = v end, BossesOn)
    cy = CreateButton(card.content, cy, L["BOSSES_AGAIN"], function()
        if QM.Bosses and not QM.Bosses:TellLast() then print(L["MSG_PREFIX"] .. " " .. L["BOSSES_NONE"]) end
    end)
    cy = CreateButton(card.content, cy, L["BOSSES_FORGET"], function()
        if QM.Bosses then QM.Bosses:ForgetHeard(); print(L["MSG_PREFIX"] .. " " .. L["BOSSES_FORGOTTEN"]) end
    end)
    cy = CreateButton(card.content, cy, L["COMPENDIUM_OPEN"], function()
        if QM.Hub and QM.Hub.Show then QM.Hub:Show("storyBosses") end
    end, L["COMPENDIUM_OPEN_DESC"])
    local bossesNote = card.content:CreateFontString(nil, "OVERLAY")
    bossesNote:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    bossesNote:SetPoint("TOPLEFT", 0, cy - 4)
    bossesNote:SetWidth((card.contentWidth or 360) - 8)
    bossesNote:SetJustifyH("LEFT")
    bossesNote:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])
    bossesNote:SetText((QM.Bosses and QM.Bosses:Installed()) and L["BOSSES_STATUS_OK"] or L["BOSSES_STATUS_MISSING"])

    -- The packs, a test, the check, and how it stands
    card, y = CreateCard(content, y, L["VOICE_TOOLS_CARD"], "Interface\\Icons\\INV_Misc_Spyglass_02")
    cy = -4
    -- 2.56.0: where the packs are (also a click on the picture for them)
    cy = CreateButton(card.content, cy, L["VOICE_LINKS_BUTTON"], function()
        if QM.Community then QM.Community:ShowVoiceLinks() end
    end)
    cy = CreateButton(card.content, cy, L["VOICE_TEST"], function()
        if QM.Voice then QM.Voice:Test() end
        VoiceNote()
    end)
    cy = CreateButton(card.content, cy, L["VOICE_STOP"], function()
        if QM.Voice then QM.Voice:Stop() end
    end)
    cy = CreateButton(card.content, cy, L["VOICE_REPLAY"], function()
        if QM.Voice and not QM.Voice:Replay() then print(L["MSG_PREFIX"] .. " " .. L["VOICE_NOTHING"]) end
    end)
    cy = CreateButton(card.content, cy, L["VOICE_CHECK"], function()
        if QM.Voice then QM.ShowReport("VOICE_CHECK", QM.Voice.Report, QM.Voice) end
        VoiceNote()
    end)
    voiceNote = card.content:CreateFontString(nil, "OVERLAY")
    voiceNote:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    voiceNote:SetPoint("TOPLEFT", 0, cy - 4)
    voiceNote:SetWidth((card.contentWidth or 360) - 8)
    voiceNote:SetJustifyH("LEFT")
    voiceNote:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])
    VoiceNote()

    content:SetHeight(math.abs(y) + 20)
end
