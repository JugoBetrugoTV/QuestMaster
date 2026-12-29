--[[
    QuestMaster - two things Questie does
    -------------------------------------
    Reward bonus (Questie: Database/QuestXP/QuestieXP.lua and
    Modules/QuestieReputation.lua, _GetBuffMultiplier): the experience and
    reputation a quest gives with a buff on.
      experience   Joyous Journeys (377749) half again, the Darkmoon Faire
                   (46668) and Hallow's End (Unburdened 95987, Grim Visage
                   24705) a tenth each; Season of Discovery's Discoverer's
                   Delight (436412) one and a half times below level 50, half
                   from 50 on
      reputation   the Darkmoon Faire and Hallow's End, a tenth each
      Titan Reforged: Joyous Journeys doubles both (as Questie there)
    WoW Forever hides auras in a fight and inside instances: nothing is
    counted there, as Questie does. A human's Diplomacy and Forever's Diplomat
    are Journal.RepMultiplier's (Modules/Journal.lua).
    Settings > General > Tooltips, "Count bonus buffs" (tooltips.buffBonus).

    Wowhead link (Questie: Modules/Tracker/LinePool/TrackerMenu.lua): the
    tracker's quest menu offers the quest's Wowhead page to copy - WoW
    Forever's under wowhead.com/forever, the other versions' under
    classic, tbc, wotlk, cata or mop-classic, in the client's language.
    Settings > Tracker, "Wowhead link in the quest menu" (tracker.wowheadLink).
]]

local addonName, QM = ...
local L = QM.L

QM.RewardBonus = QM.RewardBonus or {}
local RB = QM.RewardBonus

RB.XP = {[377749] = 0.5, [46668] = 0.1, [95987] = 0.1, [24705] = 0.1}
RB.REP = {[46668] = 0.1, [95987] = 0.1, [24705] = 0.1}
RB.DISCOVERERS_DELIGHT = 436412
RB.JOYOUS_JOURNEYS = 377749
RB.KEEP = 1     -- seconds the buffs read are kept

local function Readable(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

function RB.Enabled()
    local tips = QM.db and QM.db.profile and QM.db.profile.tooltips
    return not (tips and tips.buffBonus == false)
end

-- The spell of the i-th helpful aura: a number, false (there, not readable) or nil (no more)
local function SpellAt(i)
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        local ok, data = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok or type(data) ~= "table" then return nil end
        return Readable(data.spellId) or false
    elseif UnitAura then
        local ok, name, _, _, _, _, _, _, _, _, spellId = pcall(UnitAura, "player", i, "HELPFUL")
        if not ok or name == nil then return nil end
        return Readable(spellId) or false
    end
    return nil
end

-- The player's buffs as a set of spell IDs, or nil where they cannot be read
function RB.Buffs()
    if QM.isForever then
        if InCombatLockdown and InCombatLockdown() then return nil end
        if IsInInstance then
            local ok, inside = pcall(IsInInstance)
            if not ok or Readable(inside) == nil or inside then return nil end
        end
    end
    local now = GetTime and GetTime() or 0
    if RB.cache and RB.cacheTime and now - RB.cacheTime < RB.KEEP then return RB.cache end
    local set = {}
    for i = 1, 40 do
        local spellId = SpellAt(i)
        if spellId == nil then break end
        if spellId then set[spellId] = true end
    end
    RB.cache, RB.cacheTime = set, now
    return set
end

-- The bonus on top of the base ("xp" or "rep"): 0.1 for a tenth more
function RB.Bonus(kind)
    if not RB.Enabled() then return 0 end
    local buffs = RB.Buffs()
    if not buffs then return 0 end
    local bonus = 0
    for spellId, add in pairs(kind == "rep" and RB.REP or RB.XP) do
        if buffs[spellId] and not (QM.isTitan and spellId == RB.JOYOUS_JOURNEYS) then bonus = bonus + add end
    end
    -- Titan Reforged: Joyous Journeys is a whole again, experience and reputation
    if QM.isTitan and buffs[RB.JOYOUS_JOURNEYS] then bonus = bonus + 1 end
    if kind ~= "rep" and QM.isSoD and buffs[RB.DISCOVERERS_DELIGHT] then
        local level = (UnitLevel and UnitLevel("player")) or 1
        bonus = bonus + (level < 50 and 1.5 or 0.5)
    end
    return bonus
end

function QM:QuestBuffBonus(kind)
    return RB.Bonus(kind)
end

-- ============================================================================
-- Wowhead link
-- ============================================================================

function QM:WowheadLinkShown()
    local tracker = self.db and self.db.profile and self.db.profile.tracker
    return not (tracker and tracker.wowheadLink == false)
end

-- The page of a quest (kind "quest"), an NPC ("npc") or an item ("item") on
-- the Wowhead site of this client, in its language (as Questie builds it)
function QM:WowheadURL(id, kind)
    local lang = string.sub((GetLocale and GetLocale()) or "enUS", 1, 2)
    if lang == "en" then lang = "" elseif lang == "zh" then lang = "cn/" else lang = lang .. "/" end
    local site = (self.isForever and "forever/") or (self.isMoP and "mop-classic/") or (self.isCata and "cata/")
        or (self.isWrath and "wotlk/") or (self.isTBC and "tbc/") or "classic/"
    return "https://www.wowhead.com/" .. site .. lang .. (kind or "quest") .. "=" .. tostring(id)
end

local frame
local generation = 0

-- QuestMaster's font, set before any text (a font string without one refuses it)
local function Font(fs, size)
    fs:SetFont((QM.GetFont and QM:GetFont()) or "Fonts\\FRIZQT__.TTF", size, "")
end

local function Build()
    if frame then return frame end
    local P = QM.UI and QM.UI.Palette and QM.UI.Palette(true) or {}
    local bg, edge, gold = P.bgDarkest or {0.035, 0.038, 0.048}, P.border or {0.3, 0.27, 0.22}, P.gold or {0.95, 0.78, 0.25}
    frame = CreateFrame("Frame", "QuestMasterWowheadLink", UIParent, "BackdropTemplate")
    frame:SetSize(420, 112)
    frame:SetPoint("CENTER", 0, 120)
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    QM.UI.GuildCase(frame)
    QM.UI.GuildBand(frame, 26)
    frame:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1, insets = {left = 1, right = 1, top = 1, bottom = 1}})
    frame:SetBackdropColor(bg[1], bg[2], bg[3], 0.98)
    frame:SetBackdropBorderColor(edge[1], edge[2], edge[3], 0.9)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "QuestMasterWowheadLink") end

    frame.title = frame:CreateFontString(nil, "OVERLAY")
    frame.title:SetFont((QM.GetFont and QM:GetFont()) or "Fonts\\FRIZQT__.TTF", 12, "")
    Font(frame.title, 13)
    frame.title:SetPoint("TOPLEFT", 14, -12)
    frame.title:SetPoint("TOPRIGHT", -14, -12)
    frame.title:SetJustifyH("LEFT")
    frame.title:SetWordWrap(false)
    frame.title:SetTextColor(gold[1], gold[2], gold[3])

    frame.edit = QM.UI.InputBox(frame)
    frame.edit:SetHeight(22)
    frame.edit:SetPoint("TOPLEFT", 20, -36)
    frame.edit:SetPoint("TOPRIGHT", -16, -36)
    frame.edit:SetAutoFocus(false)
    frame.edit:SetScript("OnEscapePressed", function() frame:Hide() end)
    -- Read only: whatever is typed, the link comes back
    frame.edit:SetScript("OnTextChanged", function(self, userInput)
        if userInput and frame.url then self:SetText(frame.url); self:HighlightText() end
    end)
    frame.edit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    -- Ctrl+C: copied, the window goes (a later one is not closed by an old timer)
    frame.edit:SetScript("OnKeyDown", function(_, key)
        if key == "C" and IsControlKeyDown and IsControlKeyDown() then
            local mine = generation
            if C_Timer and C_Timer.After then
                C_Timer.After(0.1, function() if generation == mine then frame:Hide() end end)
            end
        end
    end)

    frame.hint = frame:CreateFontString(nil, "OVERLAY")
    frame.hint:SetFont((QM.GetFont and QM:GetFont()) or "Fonts\\FRIZQT__.TTF", 10, "")
    Font(frame.hint, 11)
    frame.hint:SetPoint("TOPLEFT", frame.edit, "BOTTOMLEFT", -4, -6)
    frame.hint:SetText(L["WOWHEAD_LINK_HINT"])

    frame.close = QM.UI.PlainButton(frame)
    frame.close:SetSize(96, 22)
    frame.close:SetPoint("BOTTOMRIGHT", -12, 10)
    frame.close:SetText(L["CLOSE"])
    frame.close:SetScript("OnClick", function() frame:Hide() end)
    if QM.UI and QM.UI.MakeResizable then
        QM.UI.MakeResizable(frame, {key = "wowheadLink", minW = 420, minH = 112, maxH = 240})
    end
    return frame
end

-- Show the link of a quest, ready to copy
function QM:ShowWowheadLink(questId, title)
    if not questId then return nil end
    local url = self:WowheadURL(questId, "quest")
    local f = Build()
    generation = generation + 1
    f.url = url
    f.title:SetText(L["WOWHEAD_LINK"] .. (title and title ~= "" and (": " .. title) or ""))
    f.edit:SetText(url)
    f:Show()
    -- Focusing from addon code while the controller's SmartNavigation is shown
    -- taints the game's controller bindings (Questie): then a click selects it
    if not (self.isForever and SmartNavigation and SmartNavigation.IsShown and SmartNavigation:IsShown()) then
        f.edit:SetFocus()
        f.edit:HighlightText()
    end
    return url, f
end
