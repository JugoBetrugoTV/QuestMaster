--[[
    QuestMaster Level Splits
    ------------------------
    How long each level took, in game time, and how that compares with
    another run - one of your other characters, or this character's previous
    life if it was deleted and rolled again under the same name.

    The clock is the server's /played, not the session clock. QuestMaster's
    older level timer counted wall-clock time between dings, so a night
    logged out counted as a night of levelling. /played answers with two
    numbers - total time, and time on this level - and the difference is the
    exact moment the current level began. Every answer therefore repairs the
    record for the current level on its own, whenever the addon was installed.

    Data, account-wide so that every character can be compared with every
    other:

        global.levelSplits.runs[key] = {
            name, realm, class,
            reached = { [level] = /played seconds when that level began },
            updated = time(),
        }

    key is "Name-Realm". A character that is found to be younger than its
    record (the same name rolled again) moves the old record aside as
    "Name-Realm (previous)" and starts fresh - which is exactly the run a
    player wants to race.

    The idea of splits against a comparison run, and the trick of reading
    the level start from /played, come from studying another levelling addon;
    the implementation is QuestMaster's own.
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function Themed(r, g, b, a)
    if QM.UI and QM.UI.Themed then return QM.UI.Themed(r, g, b, a) end
    return r, g, b, a
end
local L = QM.L

QM.Splits = QM.Splits or {}
local Splits = QM.Splits

-- How long after our own /played request its chat line is swallowed.
local SILENCE_SECONDS = 3
-- Never ask the server more often than this.
local REQUEST_INTERVAL = 10

-- ============================================================================
-- Settings and store
-- ============================================================================

local function Settings()
    return (QM.db and QM.db.profile and QM.db.profile.levelSplits) or {}
end

function Splits:Store()
    local global = QM.db and QM.db.global
    if not global then return nil end
    global.levelSplits = global.levelSplits or {version = 1, runs = {}}
    global.levelSplits.runs = global.levelSplits.runs or {}
    return global.levelSplits
end

function Splits:Key()
    local name = UnitName and UnitName("player") or "?"
    local realm = (GetRealmName and GetRealmName()) or ""
    return name .. "-" .. realm, name, realm
end

function Splits:Run(key)
    local store = self:Store()
    if not store then return nil end
    if key then return store.runs[key] end

    local myKey, name, realm = self:Key()
    local run = store.runs[myKey]
    if not run then
        run = {name = name, realm = realm, reached = {}}
        store.runs[myKey] = run
    end
    if UnitClass then
        local _, class = UnitClass("player")
        run.class = class or run.class
    end
    return run, myKey
end

-- ============================================================================
-- The /played answer - the heart of it
-- ============================================================================

-- total, thisLevel: the two /played numbers. level: the level they describe
-- (from PLAYER_LEVEL_UP when there was one - UnitLevel can still report the
-- old level at that moment). Pure data work: no frames, no events.
function Splits:OnTimePlayed(total, thisLevel, level)
    total, thisLevel = tonumber(total), tonumber(thisLevel)
    if not total or not thisLevel or thisLevel < 0 or thisLevel > total then return false end
    -- A level from the ding beats UnitLevel, which can lag behind it - and
    -- then this answer would overwrite the start of the level just finished.
    level = tonumber(level) or self.pendingLevel or (UnitLevel and UnitLevel("player"))
    if not level or level < 1 then return false end

    local run, key = self:Run()
    if not run then return false end

    local started = total - thisLevel

    -- A record that says an earlier or equal level began later than this
    -- character's whole life belongs to someone else with the same name.
    -- Keep it as the run to beat and start over.
    local stale = false
    for l, at in pairs(run.reached) do
        if (l <= level and at > total) or l > level then
            stale = true
            break
        end
    end
    if stale then
        local store = self:Store()
        local previous = {}
        for k, v in pairs(run) do previous[k] = v end
        previous.previous = true
        store.runs[key .. " (previous)"] = previous
        run.reached = {}
        -- the run report (Modules/RunReport.lua) goes with the old run
        run.report = nil
    end

    run.reached[level] = started
    if level == 1 then run.reached[1] = 0 end
    run.updated = time and time() or run.updated

    self.baseline = {
        total = total, thisLevel = thisLevel, level = level,
        at = GetTime and GetTime() or 0,
    }
    self.pendingLevel = nil

    if self.Refresh then self:Refresh() end
    return true
end

-- Seconds on the current level, live. nil until /played has answered once.
-- level: only answer for this level (callers asking about "the level that
-- just ended" must not get the new one).
function Splits:CurrentLevelTime(level)
    local b = self.baseline
    if not b then return nil end
    if level and level ~= b.level then return nil end
    local now = GetTime and GetTime() or b.at
    return b.thisLevel + math.max(0, now - b.at)
end

function Splits:TotalTime()
    local b = self.baseline
    if not b then return nil end
    local now = GetTime and GetTime() or b.at
    return b.total + math.max(0, now - b.at)
end

-- How long a finished level took in a run, or nil when either end is unknown.
function Splits:LevelDuration(run, level)
    local reached = run and run.reached
    if not reached then return nil end
    local a, b = reached[level], reached[level + 1]
    if a and b and b >= a then return b - a end
    return nil
end

-- Average over the finished levels this character has recorded.
function Splits:AverageLevelTime()
    local run = self:Run()
    if not run then return nil end
    local sum, n = 0, 0
    for level in pairs(run.reached) do
        local d = self:LevelDuration(run, level)
        if d and d > 60 then
            sum, n = sum + d, n + 1
        end
    end
    return n > 0 and (sum / n) or nil
end

-- ============================================================================
-- Comparison
-- ============================================================================

-- Every run except this character's current one, for the compare menu.
function Splits:OtherRuns()
    local store = self:Store()
    local list = {}
    if not store then return list end
    local myKey = self:Key()
    for key, run in pairs(store.runs) do
        if key ~= myKey and run.reached and next(run.reached) then
            local top = 0
            for l in pairs(run.reached) do if l > top then top = l end end
            list[#list + 1] = {key = key, run = run, top = top}
        end
    end
    table.sort(list, function(a, b)
        if a.top ~= b.top then return a.top > b.top end
        return a.key < b.key
    end)
    return list
end

function Splits:CompareRun()
    local key = Settings().compareTo
    if not key then return nil end
    local store = self:Store()
    return store and store.runs[key], key
end

-- Mine minus theirs, at the moment each reached `level`. Negative: ahead.
function Splits:Delta(level, compare)
    local run = self:Run()
    compare = compare or self:CompareRun()
    local mine = run and run.reached[level]
    local theirs = compare and compare.reached and compare.reached[level]
    if mine and theirs then return mine - theirs end
    return nil
end

-- Rows for the window: the last `count` levels reached, newest last.
-- Each row: {level, at (cumulative), duration, delta}.
function Splits:Rows(count)
    local run = self:Run()
    local rows = {}
    if not run then return rows end
    local levels = {}
    for l in pairs(run.reached) do if l > 1 then levels[#levels + 1] = l end end
    table.sort(levels)
    local compare = self:CompareRun()
    for i = math.max(1, #levels - (count or 8) + 1), #levels do
        local l = levels[i]
        rows[#rows + 1] = {
            level = l,
            at = run.reached[l],
            duration = self:LevelDuration(run, l - 1),
            delta = compare and self:Delta(l, compare) or nil,
        }
    end
    return rows
end

-- ============================================================================
-- Formatting
-- ============================================================================

function Splits.Format(seconds)
    if not seconds then return "-" end
    local s = math.floor(math.abs(seconds) + 0.5)
    local h, m, sec = math.floor(s / 3600), math.floor(s / 60) % 60, s % 60
    local text
    if h > 0 then
        text = string.format("%d:%02d:%02d", h, m, sec)
    else
        text = string.format("%d:%02d", m, sec)
    end
    return text
end

function Splits.FormatDelta(seconds)
    if not seconds then return "" end
    if seconds == 0 then return "|cFFAAAAAA=|r" end
    local sign = seconds < 0 and "-" or "+"
    local colour = seconds < 0 and "|cFF33DD33" or "|cFFFF5555"
    return colour .. sign .. Splits.Format(seconds) .. "|r"
end

-- ============================================================================
-- Asking the server
-- ============================================================================

-- Our own /played request must not print two lines to chat at every login
-- and every ding. The chat frame prints them through one Blizzard function;
-- this wraps it and stays silent for a moment after OUR request only. A
-- /played the player types is untouched, unless it lands in those three
-- seconds.
local function InstallSilencer()
    if Splits.silencerInstalled then return end
    Splits.silencerInstalled = true

    local function Wrap(owner, name)
        if type(owner) ~= "table" or type(owner[name]) ~= "function" then return end
        local original = owner[name]
        owner[name] = function(...)
            if Splits.silenceUntil and GetTime() < Splits.silenceUntil then return end
            return original(...)
        end
    end
    Wrap(_G, "ChatFrame_DisplayTimePlayed")
    Wrap(_G.ChatFrameUtil, "DisplayTimePlayed")
end

function Splits:Request()
    if Settings().enabled == false then return false end
    if type(_G.RequestTimePlayed) ~= "function" then return false end

    local now = GetTime()
    if self.lastRequest and now - self.lastRequest < REQUEST_INTERVAL then return false end
    self.lastRequest = now

    if Settings().silencePlayed ~= false then
        InstallSilencer()
        self.silenceUntil = now + SILENCE_SECONDS
    end
    pcall(_G.RequestTimePlayed)
    return true
end

-- ============================================================================
-- Window
-- ============================================================================

local ROW_HEIGHT = 14

function Splits:CreateWindow()
    if self.window or type(CreateFrame) ~= "function" then return self.window end
    local settings = Settings()

    local f = CreateFrame("Frame", "QuestMasterLevelSplits", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(250, 60)
    QM.UI.GuildCase(f, 10)
    QM.UI.GuildBand(f, 18, 3)
    QM.UI.GuildBadge(f, "guild_hour", 18, 6, 3)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(frame)
        if not (QM.db and QM.db.profile.lockFrames) then frame:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(frame)
        frame:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(frame) end
        local point, _, _, x, y = frame:GetPoint()
        settings.point, settings.x, settings.y = point, x, y
    end)
    f:SetPoint(settings.point or "CENTER", UIParent, settings.point or "CENTER", settings.x or 300, settings.y or 0)

    if f.SetBackdrop then
        f:SetBackdrop(QM.GetBackdrop and QM:GetBackdrop() or {
            bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1,
        })
        local r, g, b = 0.05, 0.055, 0.07
        if QM.SkinColor then r, g, b = QM:SkinColor("bgDark") end
        f:SetBackdropColor(r, g, b, 0.85)
        f:SetBackdropBorderColor(0.3, 0.3, 0.35, 0.8)
    end

    local font = QM.GetFont and QM:GetFont() or "Fonts\\FRIZQT__.TTF"

    f.title = f:CreateFontString(nil, "OVERLAY")
    f.title:SetFont(font, 11, "")
    f.title:SetPoint("TOPLEFT", 26, -6)
    f.title:SetTextColor(Themed(1, 0.82, 0))

    f.compare = f:CreateFontString(nil, "OVERLAY")
    f.compare:SetFont(font, 9, "")
    f.compare:SetPoint("TOPRIGHT", -12, -8)
    f.compare:SetPoint("LEFT", f.title, "RIGHT", 6, 0)
    f.compare:SetJustifyH("RIGHT")
    f.compare:SetWordWrap(false)
    f.compare:SetTextColor(0.6, 0.6, 0.6)

    f.rows = {}
    f.footer = {}
    for i = 1, 2 do
        local line = f:CreateFontString(nil, "OVERLAY")
        line:SetFont(font, 10, "")
        line:SetJustifyH("LEFT")
        f.footer[i] = line
    end

    f.elapsed = 0
    f:SetScript("OnUpdate", function(frame, dt)
        frame.elapsed = frame.elapsed + dt
        if frame.elapsed >= 1 then
            frame.elapsed = 0
            Splits:Refresh()
        end
    end)

    f:Hide()
    self.window = f
    return f
end

local function RowLine(f, i)
    local line = f.rows[i]
    if not line then
        local font = QM.GetFont and QM:GetFont() or "Fonts\\FRIZQT__.TTF"
        line = f:CreateFontString(nil, "OVERLAY")
        line:SetFont(font, 10, "")
        line:SetJustifyH("LEFT")
        f.rows[i] = line
    end
    return line
end

function Splits:Refresh()
    local f = self.window
    if not (f and f:IsShown()) then return end
    local settings = Settings()

    f.title:SetText(L["SPLITS_TITLE"])
    local compare, compareKey = self:CompareRun()
    f.compare:SetText(compare and ("vs " .. (compare.name or compareKey) .. (compare.previous and " *" or "")) or "")

    local rows = self:Rows(settings.rows or 8)
    local y = -22
    for i, row in ipairs(rows) do
        local line = RowLine(f, i)
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", 8, y)
        line:SetText(string.format("%s %d   %s   |cFF888888%s|r   %s", L["SPLITS_LEVEL_SHORT"], row.level,
            Splits.Format(row.at), row.duration and Splits.Format(row.duration) or "-", Splits.FormatDelta(row.delta)))
        line:Show()
        y = y - ROW_HEIGHT
    end
    for i = #rows + 1, #f.rows do f.rows[i]:Hide() end

    if #rows == 0 then
        local line = RowLine(f, 1)
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", 8, y)
        line:SetText("|cFF888888" .. L["SPLITS_EMPTY"] .. "|r")
        line:Show()
        y = y - ROW_HEIGHT
    end

    local level = self.baseline and self.baseline.level
    f.footer[1]:ClearAllPoints()
    f.footer[1]:SetPoint("TOPLEFT", 8, y - 4)
    f.footer[1]:SetText(level
        and string.format(L["SPLITS_CURRENT"], level, Splits.Format(self:CurrentLevelTime()))
        or ("|cFF888888" .. L["SPLITS_WAITING"] .. "|r"))
    f.footer[2]:ClearAllPoints()
    f.footer[2]:SetPoint("TOPLEFT", 8, y - 4 - ROW_HEIGHT)
    f.footer[2]:SetText(string.format(L["SPLITS_TOTAL"], Splits.Format(self:TotalTime())))

    f:SetHeight(math.abs(y) + 4 + ROW_HEIGHT * 2 + 8)
end

function Splits:SetShown(show)
    local f = self:CreateWindow()
    if not f then return end
    Settings().showWindow = show and true or false
    if show then
        f:Show()
        self:Refresh()
    else
        f:Hide()
    end
end

function Splits:Toggle()
    local f = self:CreateWindow()
    if f then self:SetShown(not f:IsShown()) end
end

-- ============================================================================
-- Wiring
-- ============================================================================

function QM:InitializeLevelSplits()
    if Splits.frame or type(CreateFrame) ~= "function" then return end

    local frame = CreateFrame("Frame")
    for _, event in ipairs({"PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "TIME_PLAYED_MSG"}) do
        pcall(frame.RegisterEvent, frame, event)
    end

    frame:SetScript("OnEvent", function(_, event, a1, a2)
        if event == "TIME_PLAYED_MSG" then
            if Settings().enabled ~= false then
                Splits:OnTimePlayed(a1, a2, Splits.pendingLevel)
            end
        elseif event == "PLAYER_LEVEL_UP" then
            Splits.pendingLevel = tonumber(a1)
            -- The server resets its level timer with the ding; give it a moment.
            Splits.lastRequest = nil
            C_Timer.After(1, function() Splits:Request() end)
        elseif event == "PLAYER_ENTERING_WORLD" then
            if not Splits.askedOnce then
                Splits.askedOnce = true
                -- Other addons ask at login too; wait until the rush is over.
                C_Timer.After(4, function() Splits:Request() end)
            end
            if Settings().showWindow then Splits:SetShown(true) end
        end
    end)
    Splits.frame = frame
end
