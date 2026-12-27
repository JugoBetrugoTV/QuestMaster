--[[
    QuestMaster Flight Times
    ------------------------
    How long a flight takes, measured on this account's own flights, and what
    that is used for: the time left while flying, the expected time on the
    flight master's map, and the expected time next to a FLIGHT step of a
    route.

    Nothing is looked up or worked out from distances. The game is asked and
    the clock is read:

      - the choice:    TakeTaxiNode(index) is hooked; the node's own name
                       (TaxiNodeName) is where the flight goes, and the node
                       the map marks as CURRENT (TaxiNodeGetType) is where it
                       starts
      - the flight:    PLAYER_CONTROL_LOST right after that choice, confirmed
                       by UnitOnTaxi("player"), starts the clock;
                       PLAYER_CONTROL_GAINED with UnitOnTaxi false stops it
      - not a flight:  leaving early (TaxiRequestEarlyLanding), a flight that
                       continues after a stop, a clock that is not plausible

    A flight that was not seen from its start - a reload in the air - is not
    recorded: half a flight would make every later estimate wrong.

    Data, account-wide (flight paths are the same for every character):

        global.flightTimes.legs[key] = {
            from, to,          -- the flight master's node names
            seconds,           -- smoothed over the last flights
            count,             -- how many flights it rests on (at most 5)
            at = time(),
        }

    key is "from>to", lower case. The names are what this client reported, so
    a player who switches the game's language starts a second record - the
    right outcome, since the names no longer match.

    The idea (measure the first flight, then count down) is QuestMaster's own,
    from the Discovery approach: the game supplies the facts, nothing is
    shipped as data.
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function Themed(r, g, b, a)
    if QM.UI and QM.UI.Themed then return QM.UI.Themed(r, g, b, a) end
    return r, g, b, a
end
local L = QM.L

QM.FlightTimes = QM.FlightTimes or {}
local Flights = QM.FlightTimes

-- A flight shorter or longer than this was not a flight (a load, a glitch)
local MIN_SECONDS = 5
local MAX_SECONDS = 30 * 60

-- The control loss that belongs to a flight comes within this long of the
-- choice; a later one is something else (a fear, a cinematic)
local CHOICE_WINDOW = 15

-- How long after landing before the flight counts as finished: a stop on the
-- way hands control back for a moment and takes it again
local LANDING_GRACE = 2

-- Smoothing: the estimate rests on at most this many flights
local SMOOTH = 5

-- ============================================================================
-- Settings and store
-- ============================================================================

local function Settings()
    return (QM.db and QM.db.profile and QM.db.profile.flightTimes) or {}
end

function Flights:Store()
    local global = QM.db and QM.db.global
    if not global then return nil end
    global.flightTimes = global.flightTimes or {version = 1, legs = {}}
    global.flightTimes.legs = global.flightTimes.legs or {}
    return global.flightTimes
end

local function Key(from, to)
    return tostring(from or ""):lower() .. ">" .. tostring(to or ""):lower()
end

local function Now()
    return (GetTime and GetTime()) or 0
end

-- m:ss, or h:mm:ss from an hour on
function Flights.Format(seconds)
    seconds = math.max(0, math.floor((tonumber(seconds) or 0) + 0.5))
    local h = math.floor(seconds / 3600)
    local m = math.floor((seconds % 3600) / 60)
    local s = seconds % 60
    if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
    return string.format("%d:%02d", m, s)
end

-- ============================================================================
-- Reading the game
-- ============================================================================

local function OnTaxi()
    if not _G.UnitOnTaxi then return nil end
    local ok, value = pcall(_G.UnitOnTaxi, "player")
    if not ok then return nil end
    return value and true or false
end

local function NodeName(index)
    if not (_G.TaxiNodeName and type(index) == "number") then return nil end
    local ok, name = pcall(_G.TaxiNodeName, index)
    if ok and type(name) == "string" and name ~= "" then return name end
    return nil
end

-- The flight master the player stands at: the node the map marks CURRENT
function Flights:CurrentNode()
    if not (_G.NumTaxiNodes and _G.TaxiNodeGetType) then return nil end
    local ok, count = pcall(_G.NumTaxiNodes)
    if not ok or type(count) ~= "number" then return nil end
    for index = 1, count do
        local okType, nodeType = pcall(_G.TaxiNodeGetType, index)
        if okType and nodeType == "CURRENT" then return NodeName(index) end
    end
    return nil
end

-- ============================================================================
-- Records
-- ============================================================================

-- One measured flight. Pure data work, no frames: returns the leg.
function Flights:Record(from, to, seconds)
    seconds = tonumber(seconds)
    if type(to) ~= "string" or to == "" or not seconds then return nil end
    if seconds < MIN_SECONDS or seconds > MAX_SECONDS then return nil end

    local store = self:Store()
    if not store then return nil end

    local key = Key(from, to)
    local leg = store.legs[key]
    if not leg then
        leg = {from = from or "", to = to, seconds = seconds, count = 1}
        store.legs[key] = leg
    else
        local count = math.min(leg.count or 1, SMOOTH)
        leg.seconds = ((leg.seconds or seconds) * count + seconds) / (count + 1)
        leg.count = math.min(count + 1, SMOOTH)
    end
    leg.at = time and time() or 0
    return leg
end

local function Same(a, b)
    a, b = tostring(a or ""):lower(), tostring(b or ""):lower()
    if a == "" or b == "" then return false end
    return a == b or a:find(b, 1, true) ~= nil or b:find(a, 1, true) ~= nil
end

-- How long a flight to `destination` takes, from what was measured. A step of
-- a route names only the destination (matched the way the flight automation
-- matches it: case-insensitive, either name inside the other), so the flight
-- from `from` is preferred and, failing that, the most recent one there.
-- Returns seconds, leg - or nil, which is the honest answer before the first
-- flight.
function Flights:Estimate(destination, from)
    local store = self:Store()
    if not store or Settings().enabled == false then return nil end

    local best, bestScore
    for _, leg in pairs(store.legs) do
        if Same(leg.to, destination) then
            local score = (from and Same(leg.from, from)) and 2 or 1
            if not best or score > bestScore
                or (score == bestScore and (leg.at or 0) > (best.at or 0)) then
                best, bestScore = leg, score
            end
        end
    end
    if not best then return nil end
    return best.seconds, best
end

-- Every measured leg, by name: for /qm flights
function Flights:List()
    local out = {}
    local store = self:Store()
    if not store then return out end
    for _, leg in pairs(store.legs) do out[#out + 1] = leg end
    table.sort(out, function(a, b)
        if (a.from or "") ~= (b.from or "") then return (a.from or "") < (b.from or "") end
        return (a.to or "") < (b.to or "")
    end)
    return out
end

-- ============================================================================
-- Watching a flight
-- ============================================================================

-- The player picked a destination on the flight master's map
function Flights:OnTakeNode(index)
    if Settings().enabled == false then return end
    local to = NodeName(index)
    if not to then return end
    self.choice = {from = self:CurrentNode() or self.lastNode, to = to, at = Now()}
end

function Flights:OnMapOpened()
    self.lastNode = self:CurrentNode() or self.lastNode
end

function Flights:OnEarlyLanding()
    if self.flight then self.flight.early = true end
end

function Flights:OnControlLost()
    if Settings().enabled == false then return end

    -- A stop on the way: the flight goes on, the clock keeps running
    if self.flight then
        self.flight.landedAt = nil
        return
    end

    local choice = self.choice
    if not choice or Now() - choice.at > CHOICE_WINDOW then return end

    self.choice = nil
    local flight = {from = choice.from, to = choice.to, start = Now()}
    self.flight = flight
    -- 2.95.0: the journey's flight step, at the flight master (Modules\Routes\Journey.lua)
    if QM.Routes and QM.Routes.Journey then
        pcall(function() QM.Routes.Journey:OnFlight(choice.to) end)
    end
    -- 3.10.0: and the diary's (Modules\DiaryRecords.lua)
    if QM.Diary and QM.Diary.OnFlight then pcall(QM.Diary.OnFlight, QM.Diary, choice.to) end
    self:ShowStatus()

    -- Confirm it is a flight: a control loss with nobody on a taxi is not
    -- one. Where the client cannot say, the flight stands.
    if C_Timer and C_Timer.After then
        C_Timer.After(3, function()
            if Flights.flight == flight and OnTaxi() == false then
                Flights.flight = nil
                Flights:HideStatus()
            end
        end)
    end
end

-- The flight is over: the status goes, and the time is kept unless the player
-- left early or it was not a flight
function Flights:Land(flight)
    if Flights.flight ~= flight or not flight.landedAt then return end
    Flights.flight = nil
    Flights:HideStatus()
    if flight.early then return end
    Flights:Record(flight.from, flight.to, flight.landedAt - flight.start)
    -- one more flight for the achievements (Modules/Achievements.lua)
    if QM.Achievements and QM.Achievements.NoteFlight then
        pcall(QM.Achievements.NoteFlight, QM.Achievements, flight.landedAt - flight.start)
    end
end

function Flights:OnControlGained()
    local flight = self.flight
    if not flight then return end
    -- WoW Forever: the game may still say "on a taxi" at the moment control comes
    -- back. That is no reason to forget the landing - the status line watches
    -- for it (CheckLanded), the clock must not run on after the flight.
    if OnTaxi() == true then return end

    flight.landedAt = Now()

    if C_Timer and C_Timer.After then
        C_Timer.After(LANDING_GRACE, function() Flights:Land(flight) end)
    else
        Flights:Land(flight)
    end
end

-- Called every half second while the status shows: a flight that has ended
-- without the control event telling us (the game said "still on the taxi"
-- when control came back, or the event did not come) ends here. The player is
-- off the taxi and in control for LANDED_TICKS rounds in a row. A stop on the
-- way does not count: the game keeps saying "on a taxi" there.
local LANDED_TICKS = 3
function Flights:CheckLanded()
    local flight = self.flight
    if not flight then return end
    local now = Now()
    -- Nothing flies for half an hour
    if now - flight.start > MAX_SECONDS then
        flight.landedAt = nil
        flight.early = true
        flight.landedAt = now
        self:Land(flight)
        return
    end
    if flight.landedAt then return end              -- the event has it, a landing is on its way
    if now - flight.start < MIN_SECONDS then return end
    local control = true
    if _G.HasFullControl then
        local ok, value = pcall(_G.HasFullControl)
        if ok then control = value and true or false end
    end
    if OnTaxi() == false and control then
        flight.offTaxi = (flight.offTaxi or 0) + 1
        flight.offSince = flight.offSince or now
        if flight.offTaxi >= LANDED_TICKS then
            flight.landedAt = flight.offSince
            self:Land(flight)
        end
    else
        flight.offTaxi, flight.offSince = nil, nil
    end
end

-- ============================================================================
-- The status line while flying
-- ============================================================================

function Flights:StatusText()
    local flight = self.flight
    if not flight then return nil end

    local elapsed = Now() - flight.start
    local expected = self:Estimate(flight.to, flight.from)
    if expected then
        return string.format(L["FLIGHT_STATUS_LEFT"], flight.to,
            Flights.Format(math.max(0, expected - elapsed)))
    end
    return string.format(L["FLIGHT_STATUS_MEASURING"], flight.to, Flights.Format(elapsed))
end

local function StatusFrame()
    if Flights.statusFrame then return Flights.statusFrame end
    if type(CreateFrame) ~= "function" or not UIParent then return nil end

    local frame = CreateFrame("Frame", "QuestMasterFlightTime", UIParent)
    frame:SetSize(320, 34)
    QM.UI.GuildCase(frame, 9)
    QM.UI.GuildBadge(frame, "guild_wing", 24, 8)
    frame:SetClampedToScreen(true)
    frame:SetFrameStrata("MEDIUM")
    frame.text = frame:CreateFontString(nil, "OVERLAY")
    frame.text:SetFont(QM:GetFont(), 13, "OUTLINE")
    frame.text:SetPoint("CENTER", 11, 0)
    frame.text:SetTextColor(Themed(1, 0.82, 0.27))
    QM.UI.Notice(frame, 130)
    frame:Hide()

    Flights.statusFrame = frame
    return frame
end

-- Reserve a little space for changing digits. Resize only when needed.
local function UpdateStatus(frame, text)
    frame.text:SetText(text or "")
    local width = math.max(320, math.ceil((frame.text:GetStringWidth() or 0) + 60))
    if width > frame:GetWidth() or not frame:IsShown() then frame:SetWidth(width) end
end

function Flights:ShowStatus()
    if Settings().show == false then return end
    local frame = StatusFrame()
    if not frame then return end

    UpdateStatus(frame, self:StatusText())
    frame:Show()

    if not self.ticker and C_Timer and C_Timer.NewTicker then
        self.ticker = C_Timer.NewTicker(0.5, function()
            -- Over? (the landing event may not have come)
            Flights:CheckLanded()
            if not Flights.flight then
                Flights:HideStatus()
                return
            end
            local f = StatusFrame()
            if f then UpdateStatus(f, Flights:StatusText()) end
        end)
    end
end

function Flights:HideStatus()
    if self.ticker and self.ticker.Cancel then pcall(self.ticker.Cancel, self.ticker) end
    self.ticker = nil
    if self.statusFrame then self.statusFrame:Hide() end
end

-- ============================================================================
-- The flight master's map
-- ============================================================================

-- One line under a destination: how long it took the last times. Added after
-- the game has written its own tooltip, never in place of it.
function Flights:AnnotateTooltip(nodeName)
    if Settings().enabled == false or not nodeName then return end
    local seconds = self:Estimate(nodeName, self:CurrentNode() or self.lastNode)
    if not seconds or not GameTooltip then return end
    GameTooltip:AddLine(string.format(L["FLIGHT_TIME_TOOLTIP"], Flights.Format(seconds)), 0.7, 0.8, 1)
    GameTooltip:Show()
end

-- ============================================================================
-- Wiring
-- ============================================================================

local EVENTS = {
    TAXIMAP_OPENED = function() Flights:OnMapOpened() end,
    PLAYER_CONTROL_LOST = function() Flights:OnControlLost() end,
    PLAYER_CONTROL_GAINED = function() Flights:OnControlGained() end,
}

Flights.registered = {}

function QM:InitializeFlightTimes()
    if Flights.frame or type(CreateFrame) ~= "function" then return end

    local frame = CreateFrame("Frame")
    -- Registered defensively, like the route engine's events: an event the
    -- client does not know is an error at registration on WoW Forever
    for event in pairs(EVENTS) do
        if pcall(frame.RegisterEvent, frame, event) then
            Flights.registered[#Flights.registered + 1] = event
        end
    end
    frame:SetScript("OnEvent", function(_, event, ...)
        local handler = EVENTS[event]
        if handler then
            local ok, err = pcall(handler, ...)
            if not ok and QM.db and QM.db.profile and QM.db.profile.debug then
                print("QuestMaster flight times: " .. tostring(err))
            end
        end
    end)
    Flights.frame = frame

    -- Secure hooks only: they run after the game's own function and cannot
    -- taint it. Each one is attached only where the client has the function.
    if type(hooksecurefunc) ~= "function" then return end

    if type(_G.TakeTaxiNode) == "function" then
        pcall(hooksecurefunc, "TakeTaxiNode", function(index) Flights:OnTakeNode(index) end)
    end
    if type(_G.TaxiRequestEarlyLanding) == "function" then
        pcall(hooksecurefunc, "TaxiRequestEarlyLanding", function() Flights:OnEarlyLanding() end)
    end

    -- The classic flight map: one button per node, the node's number is the
    -- button's id
    if type(_G.TaxiNodeOnButtonEnter) == "function" then
        pcall(hooksecurefunc, "TaxiNodeOnButtonEnter", function(button)
            local ok, index = pcall(button.GetID, button)
            if ok then Flights:AnnotateTooltip(NodeName(index)) end
        end)
    end

    -- The newer flight map: pins that carry their node's data
    local pin = _G.FlightMap_FlightPointPinMixin
    if type(pin) == "table" and type(pin.OnMouseEnter) == "function" then
        pcall(hooksecurefunc, pin, "OnMouseEnter", function(self)
            local data = type(self) == "table" and self.taxiNodeData
            if type(data) == "table" and type(data.name) == "string" then
                Flights:AnnotateTooltip(data.name)
            end
        end)
    end
end
