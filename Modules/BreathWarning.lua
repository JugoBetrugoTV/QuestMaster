--[[
    QuestMaster - the breath warning (2.87.0)
    -----------------------------------------
    The idea from Polestar (fitzforge/polestar, its breath warning); the code is
    QuestMaster's own.

    Under water (the game's BREATH bar) or far out in deep water (its EXHAUSTION
    bar, fatigue): when WARN_AT seconds or less are left, the screen's edges pulse
    red, the raid warning sounds once and the game's icon in the taskbar flashes.
    Up for air, or the bar gone: the pulse stops, and the next time warns again.

    The game's mirror timers: MIRROR_TIMER_START (timer, value, maxValue, scale,
    paused, label) in milliseconds, MIRROR_TIMER_PAUSE, MIRROR_TIMER_STOP; the
    time left is worked out from the start (scale -1: it runs down).

    Settings > Statistics, the reminders' card: "Breath warning" (reminders.breathWarning).
    Nothing here has been seen in a game client.
]]

local addonName, QM = ...

local B = {}
QM.BreathWarning = B

B.WARN_AT = 10            -- seconds left
B.TICK = 0.25
B.TIMERS = {BREATH = true, EXHAUSTION = true}
B.timers = {}             -- name -> {value (s), scale, at (GetTime), paused}

local function Now() return GetTime and GetTime() or 0 end

function B:IsOn()
    local r = QM.db and QM.db.profile and QM.db.profile.reminders
    return not (r and r.breathWarning == false)
end

-- Seconds left on a running timer (nil: none)
function B:Left(name)
    local t = self.timers[name]
    if not t then return nil end
    if t.paused then return t.value end
    return t.value + (t.scale or -1) * (Now() - t.at)
end

-- The lowest time left of the bars that run down
function B:Lowest()
    local low
    for name in pairs(self.timers) do
        local left = self:Left(name)
        local t = self.timers[name]
        if left and (t.scale or -1) < 0 and (not low or left < low) then low = left end
    end
    return low
end

-- The edges: four strips of red, pulsing
function B:MakePulse()
    if self.pulse or not CreateFrame then return self.pulse end
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetAllPoints(UIParent)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:EnableMouse(false)
    local function Edge(a, b, horizontal, reverse)
        local t = f:CreateTexture(nil, "BACKGROUND")
        t:SetTexture("Interface\\Buttons\\WHITE8x8")
        t:SetVertexColor(0.9, 0.05, 0.05, 1)
        local outer, inner = reverse and 1 or 0, reverse and 0 or 1
        if horizontal then t:SetTexCoord(0, 1, outer, inner)
        else t:SetTexCoord(0, outer, 1, outer, 0, inner, 1, inner) end
        t:SetPoint(a)
        t:SetPoint(b)
        if horizontal then t:SetHeight(36) else t:SetWidth(36) end
        return t
    end
    f.edges = {Edge("TOPLEFT", "TOPRIGHT", true), Edge("BOTTOMLEFT", "BOTTOMRIGHT", true, true),
        Edge("TOPLEFT", "BOTTOMLEFT"), Edge("TOPRIGHT", "BOTTOMRIGHT", false, true)}
    f.phase = 0
    f:SetScript("OnUpdate", function(frame, elapsed)
        if not QM.UI.AnimationsOn() then
            if frame.phase ~= 0 then frame.phase = 0; frame:SetAlpha(0.50) end
            return
        end
        frame.phase = (frame.phase + (elapsed or 0) * 4) % (2 * math.pi)
        frame:SetAlpha(0.25 + 0.3 * (1 + math.sin(frame.phase)) / 2)
    end)
    f:Hide()
    self.pulse = f
    return f
end

function B:Warn()
    if self.warned then return false end
    self.warned = true
    local p = self:MakePulse()
    if p then
        local art = QM.UI.Icon("guild_warning") or "Interface\\Buttons\\WHITE8x8"
        for _, edge in ipairs(p.edges) do edge:SetTexture(art) end
        p:SetAlpha(0.50)
        p:Show()
    end
    if _G.PlaySound then pcall(_G.PlaySound, _G.SOUNDKIT and _G.SOUNDKIT.RAID_WARNING or 8959, "Master") end
    if _G.FlashClientIcon then pcall(_G.FlashClientIcon) end
    return true
end

function B:Calm()
    self.warned = false
    if self.pulse then self.pulse:Hide() end
end

-- Each tick while a bar runs: warn, or calm down
function B:Check()
    local low = self:Lowest()
    if not low then
        self:Calm()
        self:StopTicker()
        return false
    end
    if self:IsOn() and low <= self.WARN_AT then return self:Warn() end
    if low > self.WARN_AT and self.warned then self:Calm() end
    return false
end

function B:StartTicker()
    if self.ticker or not (C_Timer and C_Timer.NewTicker) then return end
    self.ticker = C_Timer.NewTicker(self.TICK, function() pcall(B.Check, B) end)
end

function B:StopTicker()
    if self.ticker then self.ticker:Cancel() end
    self.ticker = nil
end

function B:OnEvent(event, name, value, maxValue, scale, paused)
    if not self.TIMERS[name] then return end
    if event == "MIRROR_TIMER_START" then
        self.timers[name] = {value = (tonumber(value) or 0) / 1000, scale = tonumber(scale) or -1, at = Now(),
            paused = (tonumber(paused) or 0) > 0 or paused == true}
        self:StartTicker()
        self:Check()
    elseif event == "MIRROR_TIMER_PAUSE" then
        local t = self.timers[name]
        -- (the pause event gives whether it is paused as its second value)
        if t then
            t.value, t.at = self:Left(name) or t.value, Now()
            t.paused = (tonumber(value) or 0) > 0
        end
        self:Check()
    elseif event == "MIRROR_TIMER_STOP" then
        self.timers[name] = nil
        self:Check()
    end
end

function B:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"MIRROR_TIMER_START", "MIRROR_TIMER_PAUSE", "MIRROR_TIMER_STOP"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event, ...) pcall(B.OnEvent, B, event, ...) end)
    self.frame = frame
end

B:Initialize()
