--[[
    QuestMaster Level-up Announcement
    ---------------------------------
    A line in chat when the character dings: the new level, how long the
    level just finished took, and the time played in total.

    The clock is the server's /played, through QM.Splits - so only time
    actually spent on this character counts; a night logged out does not.
    When /played has not answered yet (a ding seconds after login, or level
    times switched off) the time is left out rather than guessed.

    The player picks where it goes, any combination of:
        EMOTE - /me, everyone nearby sees "<Name> reached level 20! ..."
        GROUP - party chat, raid chat in a raid, instance chat in a
                dungeon finder group; skipped when not in a group
        GUILD - guild chat; skipped when not in a guild

    2.79.1: ONE place, as RXP has it (the author: it went to two places at
    once - emote and party - and alone with only "group" on, nowhere):
        levelUpWhere    "auto" (the group's chat in a group, alone the emote),
                        "EMOTE", "GROUP" or "GUILD" - made once from the
                        switches of before (emote and group: "auto")

    Settings (profile.announce):
        levelUpChat     master switch
        levelUpTargets  { EMOTE = bool, GROUP = bool, GUILD = bool }
                        (made from the old single levelUpChannel once)
        levelUpTime     include the times (default on)
        levelUpTag      add "(timed with QuestMaster)" (default on)
        levelUpLanguage language of the line: "addon" (the addon's own
                        language, default) or a locale code such as "enUS"
]]

local addonName, QM = ...
local L = QM.L

QM.LevelAnnounce = QM.LevelAnnounce or {}
local LA = QM.LevelAnnounce

LA.TARGETS = {"EMOTE", "GROUP", "GUILD"}

-- What the server accepts in one chat line
local MAX_LENGTH = 255

-- ============================================================================
-- Settings
-- ============================================================================

local function Announce()
    local profile = QM.db and QM.db.profile
    if not profile then return nil end
    profile.announce = profile.announce or {}
    return profile.announce
end

-- The channel switches. Profiles from before had one channel to choose;
-- that choice becomes the first switch set, once.
function LA:Targets()
    local a = Announce()
    if not a then return {} end
    if type(a.levelUpTargets) ~= "table" then
        local old = a.levelUpChannel
        a.levelUpTargets = {
            EMOTE = (old == nil or old == "EMOTE"),
            GROUP = (old == "PARTY"),
            GUILD = (old == "GUILD"),
        }
    end
    return a.levelUpTargets
end

function LA:IsEnabled()
    local a = Announce()
    return a and a.levelUpChat == true or false
end

function LA:SetEnabled(on)
    local a = Announce()
    if a then a.levelUpChat = on and true or false end
end

-- ----------------------------------------------------------------------------
-- 2.79.1: one place for the line
-- ----------------------------------------------------------------------------

LA.WHERE = {"auto", "EMOTE", "GROUP", "GUILD"}
local WHERE_OK = {auto = true, EMOTE = true, GROUP = true, GUILD = true}

-- The place chosen; from the switches of before the first time
function LA:Where()
    local a = Announce()
    if not a then return "auto" end
    local where = a.levelUpWhere
    if WHERE_OK[where] then return where end
    local t = self:Targets()
    local count = 0
    for _, target in ipairs(LA.TARGETS) do if t[target] then count = count + 1 end end
    if t.EMOTE and t.GROUP then
        where = "auto"          -- what both meant: the group, or those nearby
    elseif count == 1 then
        where = t.EMOTE and "EMOTE" or t.GROUP and "GROUP" or "GUILD"
    elseif t.GROUP then
        where = "GROUP"         -- group and guild: the group
    elseif t.EMOTE then
        where = "EMOTE"         -- emote and guild: the emote
    else
        where = "auto"
    end
    a.levelUpWhere = where
    return where
end

function LA:SetWhere(where)
    local a = Announce()
    if a and WHERE_OK[where] then a.levelUpWhere = where end
end

-- Where the line goes right now: "auto" is the group's chat in a group,
-- alone the emote; nil where it cannot go (group or guild chosen, none there)
function LA:TargetNow()
    local where = self:Where()
    if where == "auto" then return self:ChatType("GROUP") and "GROUP" or "EMOTE" end
    if self:ChatType(where) then return where end
    return nil
end

function LA:IsTargetOn(target)
    return self:Targets()[target] == true
end

function LA:SetTarget(target, on)
    self:Targets()[target] = on and true or false
end

local function Option(key)
    local a = Announce()
    return not (a and a[key] == false)
end

-- The language the line is written in: its own choice when one is set,
-- otherwise whatever the addon is shown in. Lets a German interface post
-- English lines on an international realm, or the other way round.
function LA:Language()
    local a = Announce()
    local code = a and a.levelUpLanguage
    if not code or code == "addon" or not (QM.locales and QM.locales[code]) then return nil end
    return code
end

-- A text of the line in that language; English where it has a gap.
local function T(key)
    local code = LA:Language()
    if code then
        local v = QM.locales[code][key]
        if v == nil and QM.locales.enUS then v = QM.locales.enUS[key] end
        if v ~= nil then return v end
    end
    return L[key]
end

-- ============================================================================
-- The times
-- ============================================================================

-- Rounded to whole minutes, with the hour/minute words of the line's language
-- (ui: of the addon's language instead, for lines only the player reads).
function LA.FormatTime(seconds, ui)
    if not seconds or seconds < 0 then return nil end
    local total = math.floor((seconds + 30) / 60)
    if total < 1 then total = 1 end
    local hours, mins = math.floor(total / 60), total % 60
    local T = ui and function(key) return L[key] end or T
    if hours > 0 and mins > 0 then
        return string.format(T("TIME_HOURS_MINS"), hours, mins)
    elseif hours > 0 then
        return string.format(T("TIME_HOURS"), hours)
    end
    return string.format(T("TIME_MINS"), mins)
end

-- /played seconds on the level that just ended, and in total. Both nil when
-- the server has not said - never the session clock, which would count time
-- logged out.
function LA:PlayedTimes(newLevel)
    local splits = QM.Splits
    if not (splits and splits.CurrentLevelTime and newLevel) then return nil end
    local levelTime = splits:CurrentLevelTime(newLevel - 1)
    local total = splits.TotalTime and splits:TotalTime()
    if not (levelTime and total) then return nil end
    return levelTime, total
end

-- ============================================================================
-- The message
-- ============================================================================

-- Chat lines cannot carry escape sequences: a stray "|" makes the server
-- refuse the whole line.
local function Clean(text)
    text = (text or ""):gsub("|", "")
    if #text > MAX_LENGTH then text = text:sub(1, MAX_LENGTH) end
    return text
end

-- emote: the emote wording ("reached level 20!", the game puts the name in
-- front) instead of the chat wording ("Level 20 reached!").
-- levelTime/total: seconds, or nil when unknown.
function LA:BuildMessage(newLevel, levelTime, total, emote)
    local text
    if Option("levelUpTime") and levelTime and total then
        text = string.format(T(emote and "LEVELUP_EMOTE_TIME" or "LEVELUP_CHAT_TIME"),
            newLevel, newLevel - 1, LA.FormatTime(levelTime), LA.FormatTime(total))
    else
        text = string.format(T(emote and "LEVELUP_EMOTE" or "LEVELUP_CHAT"), newLevel)
    end
    if Option("levelUpTag") then
        text = text .. " " .. T("LEVELUP_TAG_TEXT")
    end
    return Clean(text)
end

-- ============================================================================
-- Where it goes
-- ============================================================================

local function InGroup(category)
    if type(IsInGroup) ~= "function" then return false end
    local ok, result = pcall(IsInGroup, category)
    return ok and result or false
end

-- The chat type for a target right now, or nil when it cannot be sent there.
function LA:ChatType(target)
    if target == "EMOTE" then
        return "EMOTE"
    elseif target == "GROUP" then
        local instance = LE_PARTY_CATEGORY_INSTANCE
        local home = LE_PARTY_CATEGORY_HOME
        if instance and InGroup(instance) and not (home and InGroup(home)) then
            return "INSTANCE_CHAT"
        end
        if type(IsInRaid) == "function" and IsInRaid() then return "RAID" end
        if InGroup() then return "PARTY" end
        return nil
    elseif target == "GUILD" then
        if type(IsInGuild) == "function" and IsInGuild() then return "GUILD" end
        return nil
    end
    return nil
end

-- ============================================================================
-- What the game refuses
-- ============================================================================
-- A client can refuse a chat line from an addon (BugGrabber, a German client:
-- ADDON_ACTION_BLOCKED, "protected function 'UNKNOWN()'", from the pcall in
-- Send). Two answers, neither a guess:
--   - while the game is in a lockdown (combat, or the chat lockdown newer
--     clients have) the line waits and goes out when it is over
--   - when the game says it was blocked anyway, that chat type is left alone:
--     remembered per game build (a game update tries again), said once in
--     chat and in the settings, with a button to try again

local function BuildKey()
    if not GetBuildInfo then return "?" end
    local ok, version, build = pcall(GetBuildInfo)
    if not ok then return "?" end
    return tostring(version) .. "." .. tostring(build)
end

-- chat type -> true, for this game build
function LA:Blocked()
    local a = Announce()
    if not a then return {} end
    local record = a.levelUpBlocked
    local key = BuildKey()
    if type(record) ~= "table" or record.build ~= key or type(record.types) ~= "table" then
        record = {build = key, types = {}}
        a.levelUpBlocked = record
    end
    if type(record.clickRefused) ~= "table" then record.clickRefused = {} end
    return record.types
end

-- 2.72.0: chat type -> true when the game refused it even with the player's click (this build)
function LA:ClickRefused()
    self:Blocked()
    local a = Announce()
    return a and a.levelUpBlocked and a.levelUpBlocked.clickRefused or {}
end

-- (2.79.9: the ones refused even with a click as well - before they were skipped from then
-- on without a word in the settings)
function LA:BlockedList()
    local list, seen = {}, {}
    for chatType in pairs(self:Blocked()) do list[#list + 1] = chatType; seen[chatType] = true end
    for chatType in pairs(self:ClickRefused()) do
        if not seen[chatType] then list[#list + 1] = chatType end
    end
    table.sort(list)
    return list
end

function LA:ClearBlocked()
    local a = Announce()
    if a then a.levelUpBlocked = nil end
    self.toldBlocked = nil
end

-- 2.79.9 (the author: "it doesn't work at all" - Questie's group lines arrive): the line is
-- sent as Questie and QuestMaster's own quest lines send theirs, straight away. Before, a
-- chat lockdown the client reported held it back for the end of a fight - and when the
-- lockdown was not a fight's, it waited for an event that never came, or was dropped at it.
-- Only a fight holds it now (a lockdown is a fight on the clients that have one), and it
-- goes out when the fight is over; a line the game turned down with an error is tried again
-- every few seconds for a while.
local function InLockdown()
    return (InCombatLockdown and InCombatLockdown()) and true or false
end

local pending = {}
LA.RETRY_SECONDS = 3

function LA:NoteBlocked(chatType, byClick)
    self.toldBlocked = self.toldBlocked or {}
    if byClick then
        -- refused even with a click: that channel is left alone until the game is updated
        self:ClickRefused()[chatType] = true
        if not self.toldBlocked["click" .. chatType] then
            self.toldBlocked["click" .. chatType] = true
            print(string.format("%s %s", L["MSG_PREFIX"], string.format(L["LEVELUP_CLICK_REFUSED"], chatType)))
        end
        return
    end
    self:Blocked()[chatType] = true
    if not self.toldBlocked[chatType] then
        self.toldBlocked[chatType] = true
        print(string.format("%s %s", L["MSG_PREFIX"], string.format(L["LEVELUP_BLOCKED"], chatType)))
    end
end

-- Listens only while a line is being sent, and for the end of a lockdown
local function Watch()
    if LA.watch or type(CreateFrame) ~= "function" then return end
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "PLAYER_REGEN_ENABLED"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event, addon)
        if event == "PLAYER_REGEN_ENABLED" then
            LA:Flush()
        elseif addon == "QuestMaster" and LA.sending then
            LA:NoteBlocked(LA.sending, LA.sendingByClick)
        end
    end)
    LA.watch = frame
end

-- The game's sending function: SendChatMessage, as Questie calls it; C_ChatInfo's where a
-- client has only that one (2.79.9)
local function SendFunction()
    if type(SendChatMessage) == "function" then return SendChatMessage end
    if C_ChatInfo and type(C_ChatInfo.SendChatMessage) == "function" then return C_ChatInfo.SendChatMessage end
    return nil
end
LA.SendFunction = SendFunction

-- true when it went out; false and "error" when the game turned it down with an error
local function RawSend(text, chatType, byClick)
    local send = SendFunction()
    if not send then return false end
    Watch()
    LA.sending, LA.sendingByClick = chatType, byClick and true or nil
    local ok = pcall(send, text, chatType)
    LA.sending, LA.sendingByClick = nil, nil
    if not ok then return false, "error" end
    if byClick then return not LA:ClickRefused()[chatType] end
    return not LA:Blocked()[chatType]
end

-- A line held back (a fight, an error): tried again every few seconds, for as long as a
-- line waits for a click
local function Hold(text, chatType)
    pending[chatType] = {text = text, at = GetTime and GetTime() or 0}
    Watch()
    if not LA.retrying and C_Timer and C_Timer.NewTicker then
        LA.retrying = C_Timer.NewTicker(LA.RETRY_SECONDS, function() LA:Flush() end)
    end
end
LA.pending = pending

-- 2.72.0 (BugSack on WoW Forever: ADDON_ACTION_BLOCKED from the /me line at a level-up): the game
-- lets some chat types out only in answer to the player's own input. Such a line waits for the
-- next click in the game world (a hook on WorldFrame's OnMouseDown: the click is the player's,
-- the line goes out within it) - not tried by itself first on Forever's /me, which the game is
-- known to refuse. Lines older than LA.CLICK_WAIT seconds are dropped, not sent late.
LA.CLICK_WAIT = 300
LA.clickQueue = {}

function LA:NeedsClick(chatType)
    if self:Blocked()[chatType] then return true end
    return QM.isForever == true and chatType == "EMOTE"
end

function LA:SendClickQueue()
    if not next(self.clickQueue) or InLockdown() then return 0 end
    local now = GetTime and GetTime() or 0
    local sent = 0
    for chatType, entry in pairs(self.clickQueue) do
        self.clickQueue[chatType] = nil
        if now - entry.at <= self.CLICK_WAIT and not self:ClickRefused()[chatType] then
            if RawSend(entry.text, chatType, true) then sent = sent + 1 end
        end
    end
    return sent
end

function LA:QueueForClick(text, chatType)
    self.clickQueue[chatType] = {text = text, at = GetTime and GetTime() or 0}
    if not self.clickHooked and WorldFrame and WorldFrame.HookScript then
        self.clickHooked = true
        WorldFrame:HookScript("OnMouseDown", function() LA:SendClickQueue() end)
    end
    if not self.toldClick then
        self.toldClick = true
        print(string.format("%s %s", L["MSG_PREFIX"], string.format(L["LEVELUP_WAITS_FOR_CLICK"], chatType)))
    end
    return false
end

-- What became of a line, said in the player's own chat when it did not go out at once
-- (2.79.9: before, a line skipped or held back said nothing - "it doesn't work at all")
local function Say(key, chatType)
    print(string.format("%s %s", L["MSG_PREFIX"], string.format(L[key], chatType)))
end

local function Send(text, chatType)
    if LA:ClickRefused()[chatType] then
        Say("LEVELUP_SKIPPED_REFUSED", chatType)
        return false
    end
    if LA:NeedsClick(chatType) then return LA:QueueForClick(text, chatType) end
    if InLockdown() then
        Hold(text, chatType)
        Say("LEVELUP_HELD", chatType)
        return false
    end
    local ok, why = RawSend(text, chatType)
    if ok then return true end
    -- refused just now (the first time on this build): the same line waits for a click
    if LA:Blocked()[chatType] and not LA:ClickRefused()[chatType] then
        LA:QueueForClick(text, chatType)
    elseif why == "error" then
        Hold(text, chatType)
        Say("LEVELUP_HELD", chatType)
    end
    return false
end

-- The lines held back: out once the game lets them; dropped (and said) after LA.CLICK_WAIT
function LA:Flush()
    local now = GetTime and GetTime() or 0
    for chatType, entry in pairs(pending) do
        if type(entry) ~= "table" then entry = {text = entry, at = now} end
        if self:Blocked()[chatType] or self:ClickRefused()[chatType] then
            pending[chatType] = nil
            -- refused just now: the same line waits for a click
            if not self:ClickRefused()[chatType] then self:QueueForClick(entry.text, chatType) end
        elseif now - (entry.at or now) > self.CLICK_WAIT then
            pending[chatType] = nil
            Say("LEVELUP_DROPPED", chatType)
        elseif not InLockdown() then
            local ok = RawSend(entry.text, chatType)
            if ok then
                pending[chatType] = nil
            elseif self:Blocked()[chatType] then
                pending[chatType] = nil
                if not self:ClickRefused()[chatType] then self:QueueForClick(entry.text, chatType) end
            end
        end
    end
    if not next(pending) and self.retrying then
        if self.retrying.Cancel then self.retrying:Cancel() end
        self.retrying = nil
    end
end

-- Called from PLAYER_LEVEL_UP, before the level timer moves on.
-- Returns how many lines went out.
function LA:OnLevelUp(newLevel)
    newLevel = tonumber(newLevel)
    if not newLevel then return 0 end
    if not self:IsEnabled() then
        -- Once per account: that this exists, beside the tracker
        if QM.ShowTip and QM.TrackerFrame then QM:ShowTip("ding", QM.TrackerFrame) end
        return 0
    end
    local levelTime, total = self:PlayedTimes(newLevel)
    -- one line, in one place (2.79.1)
    local target = self:TargetNow()
    local chatType = target and self:ChatType(target)
    if not chatType then
        -- group or guild chosen, none there: said, not silent (2.79.9)
        print(string.format("%s %s", L["MSG_PREFIX"], string.format(L["LEVELUP_NOT_SENT"],
            L[self:Where() == "GUILD" and "CHANNEL_GUILD" or "CHANNEL_PARTY"])))
        return 0
    end
    local ok = Send(self:BuildMessage(newLevel, levelTime, total, target == "EMOTE"), chatType)
    return ok and 1 or 0
end

-- 2.79.9: the line once, now, marked as a test, where a level-up would post it - from the
-- settings' button, so in the player's own click (the game takes even the emote from that)
function LA:SendTest()
    local level = (UnitLevel and UnitLevel("player")) or 1
    local target = self:TargetNow()
    local chatType = target and self:ChatType(target)
    if not chatType then
        print(string.format("%s %s", L["MSG_PREFIX"], string.format(L["LEVELUP_NOT_THERE"],
            L[self:Where() == "GUILD" and "CHANNEL_GUILD" or "CHANNEL_PARTY"])))
        return false
    end
    local levelTime, total = self:PlayedTimes(level + 1)
    local text = Clean(T("LEVELUP_TEST_PREFIX") .. " " .. self:BuildMessage(level + 1, levelTime, total, target == "EMOTE"))
    local ok = RawSend(text, chatType, true)
    if not ok then Say("LEVELUP_TEST_FAILED", chatType) end
    return ok and true or false
end

-- What the next ding would post, in the player's own chat window only.
function LA:Preview()
    local level = (UnitLevel and UnitLevel("player")) or 1
    local newLevel = level + 1
    local splits = QM.Splits
    local levelTime = splits and splits.CurrentLevelTime and splits:CurrentLevelTime(level)
    local total = splits and splits.TotalTime and splits:TotalTime()
    local name = (UnitName and UnitName("player")) or "?"

    print(L["MSG_PREFIX"] .. " " .. L["LEVELUP_PREVIEW_HEAD"])
    -- the one line, where it would go right now (2.79.1)
    local target = self:TargetNow()
    local any = target ~= nil
    if target then
        local emote = target == "EMOTE"
        local text = self:BuildMessage(newLevel, levelTime, total, emote)
        local label = L[target == "EMOTE" and "CHANNEL_EMOTE" or target == "GROUP" and "CHANNEL_PARTY" or "CHANNEL_GUILD"]
        if emote then
            print(string.format("  |cFFAAAAAA[%s]|r |cFFFF8040%s %s|r", label, name, text))
        else
            print(string.format("  |cFFAAAAAA[%s]|r %s", label, text))
        end
    else
        -- group or guild chosen, and none there now
        print("  |cFF888888" .. string.format(L["LEVELUP_NOT_THERE"],
            L[self:Where() == "GUILD" and "CHANNEL_GUILD" or "CHANNEL_PARTY"]) .. "|r")
    end
    if not (levelTime and total) and Option("levelUpTime") then
        print("  |cFF888888" .. L["LEVELUP_NO_PLAYED"] .. "|r")
    end
    return any
end

-- /qm ding [on|off|emote|group|guild|test]
function LA:HandleCommand(arg)
    arg = (arg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local function State()
        print(L["MSG_PREFIX"] .. " " .. L["ANNOUNCE_LEVEL_UP"] .. ": "
            .. (self:IsEnabled() and L["ENABLED"] or L["DISABLED"])
            .. " (" .. self:Where():lower() .. ") - "
            .. L["LEVELUP_LANGUAGE"] .. ": " .. (self:Language() or L["LEVELUP_LANGUAGE_ADDON"]))
    end
    local lang = arg:match("^lang%s+(%S+)$")
    if lang then
        -- /qm ding lang deDE | addon (any case)
        local code
        if lang == "addon" then
            code = "addon"
        else
            for known in pairs(QM.locales or {}) do
                if known:lower() == lang then code = known end
            end
        end
        local a = Announce()
        if code and a then
            a.levelUpLanguage = code
            State()
        else
            print(L["MSG_PREFIX"] .. " " .. L["HELP_USAGE"] .. " /qm ding lang <enUS/deDE/frFR/.../addon>")
        end
    elseif arg == "on" or arg == "off" then
        self:SetEnabled(arg == "on")
        State()
    elseif arg == "emote" or arg == "group" or arg == "party" or arg == "guild" or arg == "auto" then
        -- one place (2.79.1)
        self:SetWhere(arg == "auto" and "auto" or (arg == "party") and "GROUP" or arg:upper())
        State()
    elseif arg == "" or arg == "test" or arg == "preview" then
        State()
        self:Preview()
    else
        print(L["MSG_PREFIX"] .. " " .. L["HELP_USAGE"] .. " /qm ding [on/off/auto/emote/group/guild/test/lang <code>]")
    end
end
