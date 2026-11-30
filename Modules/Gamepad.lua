--[[
    QuestMaster Controller Support
    ------------------------------
    What the game's own gamepad mode needs from an addon: it reaches windows
    only through a virtual cursor, so every small thing a player has to hit is
    hard to hit. Controller buttons themselves go on key bindings
    (Modules\KeyBindings.lua); this module is the rest.

    - Pad.IsOn()        the game's gamepad mode is on
    - Pad.Friendly()    the controller-friendly sizes are in force: the
                        player's switch (Settings > General > Controller),
                        or the gamepad mode when the switch is left alone
    - Pad.Reach(frame, pad)
                        hit area of a small button / pin: `pad` pixels more
                        on every side while the friendly sizes are in force

    Only calls the game documents are used: C_GamePad.IsEnabled(), the
    GamePadEnable setting and the GAME_PAD_ACTIVE_CHANGED / GAME_PAD_CONNECTED
    / GAME_PAD_DISCONNECTED events (each registered in a pcall - an event a
    client does not know is not an error). No library: there is none for this
    - ConsolePort is an addon of its own, with no interface for other addons.

    profile.gamepad.friendly: nil = follow the gamepad mode, true / false =
    the player's choice.
]]

local addonName, QM = ...
-- Chat lines a report window can take instead (QM.Say, QM:CaptureReport in QuestMaster.lua);
-- without one they go to the chat as before
local function Say(...) return (QM.Say or print)(...) end

local Pad = {}
QM.Gamepad = Pad

-- ----------------------------------------------------------------------------
-- Is the gamepad mode on, and are the friendly sizes in force
-- ----------------------------------------------------------------------------

-- Whether the game's gamepad mode is in use, and which sizes and rules follow from it.
--
-- profile.gamepad.mode: nil / "auto" = decided from what the game says, "on" and "off" = the
-- player's word. The automatic answer needs all of: the game's gamepad setting on (C_GamePad.
-- IsEnabled, the GamePadEnable cvar), a controller device listed (C_GamePad.GetAllDeviceIDs) and the
-- controller being the active input (GAME_PAD_ACTIVE_CHANGED, isActive). The setting can be on
-- with a pad that is only in Steam's hands or switched off, which is a device the game lists and
-- nobody uses (oldmarinegunny: "not using the gamepad mode", an Xbox pad "not powered on, only
-- used in Steam", and still told the game refuses to open its windows).
-- A client that cannot list devices is taken as it was: the setting and the active flag decide.
local function Mode()
    local g = QM.db and QM.db.profile and QM.db.profile.gamepad
    local m = g and g.mode
    if m == "on" or m == "off" then return m end
    return "auto"
end
Pad.Mode = Mode

local function Enabled()
    if C_GamePad and C_GamePad.IsEnabled then
        local ok, on = pcall(C_GamePad.IsEnabled)
        if ok and on then return true end
    end
    if GetCVar then
        local ok, value = pcall(GetCVar, "GamePadEnable")
        if ok and value == "1" then return true end
    end
    return false
end

local function Devices()
    if C_GamePad and C_GamePad.GetAllDeviceIDs then
        local ok, ids = pcall(C_GamePad.GetAllDeviceIDs)
        if ok and type(ids) == "table" then return ids end
    end
    return nil
end

local function HasDevice()
    local ids = Devices()
    if ids then return #ids > 0 end
    return true
end

-- true while the controller is the input in use, false while the keyboard and mouse are, nil
-- until the game has said (GAME_PAD_ACTIVE_CHANGED)
Pad.active = nil

-- What the game says, without the player's word
function Pad.Detected()
    -- WoW Forever says it outright: its gamepad UI is on or not (InputUtil.IsGamepadUIEnabled, the
    -- call Questie asks before it opens the quest log). Where that exists it decides.
    if InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" then
        local ok, on = pcall(InputUtil.IsGamepadUIEnabled)
        if ok and on ~= nil then return on and true or false end
    end
    return Enabled() and HasDevice() and Pad.active == true
end

function Pad.IsOn()
    local mode = Mode()
    if mode == "off" then return false end
    if mode == "on" then return true end
    return Pad.Detected()
end

function Pad.Friendly()
    local profile = QM.db and QM.db.profile
    local choice = profile and profile.gamepad and profile.gamepad.friendly
    if choice == true or choice == false then return choice end
    return Pad.IsOn()
end

-- Whether QuestMaster may open the game's own windows (the map, the quest
-- log) from its menus. In the gamepad mode of the Forever alpha the game's
-- window code itself calls a function addons are forbidden to call
-- (SetPreferredGamepadInteractTarget, ADDON_ACTION_FORBIDDEN - seen in
-- AlteredIgor's report: ShowUIPanel -> the gamepad action bar's
-- UpdateInteractIcons), so an addon opening the map or the log gets the
-- error whatever it does. So: not while the gamepad mode is in use, and not on a game build where
-- it was refused once (learned, below) while a controller is there - unless the player allows it
-- (profile.gamepad.openWindows) to try again, or says the mode is off.
local function Build()
    local ok, version, build = pcall(GetBuildInfo)
    if not ok then return "?" end
    return tostring(version) .. "." .. tostring(build)
end

function Pad.Refused()
    local g = QM.db and QM.db.global
    return g ~= nil and g.gamepadRefused == Build()
end

function Pad.NoteRefused()
    local g = QM.db and QM.db.global
    if g then g.gamepadRefused = Build() end
end

-- A window is about to be opened: a refusal in the next moment is about it
function Pad.BeginOpen()
    Pad.openingUntil = (GetTime and GetTime() or 0) + 2
end

function Pad.CanOpenWindows()
    local profile = QM.db and QM.db.profile
    if profile and profile.gamepad and profile.gamepad.openWindows == true then return true end
    if Mode() == "off" then return true end
    if Pad.Refused() and Enabled() and HasDevice() then return false end
    return not Pad.IsOn()
end

-- ----------------------------------------------------------------------------
-- Hit areas
-- ----------------------------------------------------------------------------

-- frame -> {pad, and the insets the frame had when it was registered}
local reach = setmetatable({}, {__mode = "k"})

local function Apply(frame, data)
    local pad = Pad.Friendly() and data.pad or 0
    frame:SetHitRectInsets(data.l - pad, data.r - pad, data.t - pad, data.b - pad)
end

function Pad.Reach(frame, pad)
    if not (frame and frame.SetHitRectInsets and frame.GetHitRectInsets) then return end
    if reach[frame] then
        reach[frame].pad = pad or reach[frame].pad
        Apply(frame, reach[frame])
        return
    end
    local l, r, t, b = frame:GetHitRectInsets()
    local data = {pad = pad or 6, l = l or 0, r = r or 0, t = t or 0, b = b or 0}
    reach[frame] = data
    Apply(frame, data)
end

-- Every registered frame again: the mode or the player's switch changed
function Pad.Refresh()
    for frame, data in pairs(reach) do Apply(frame, data) end
end

-- ----------------------------------------------------------------------------
-- The mode changes while playing (a controller is plugged in, the setting is
-- switched)
-- ----------------------------------------------------------------------------

local watcher = CreateFrame("Frame")
for _, event in ipairs({"GAME_PAD_ACTIVE_CHANGED", "GAME_PAD_CONNECTED",
        "GAME_PAD_DISCONNECTED", "CVAR_UPDATE", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN"}) do
    pcall(watcher.RegisterEvent, watcher, event)
end

-- The game says QuestMaster called something it does not allow an addon to
-- call: the name of it, with the menu line or action that made the call, is
-- put in the chat window once a minute - the line a player can report
-- ("UI action blocked" says nothing about what).
local blockedAt = {}
local function Blocked(event, addonName, functionName)
    if addonName ~= "QuestMaster" then return end
    -- The level-up line names and handles its own refusals (LevelAnnounce)
    if QM.LevelAnnounce and QM.LevelAnnounce.sending then return end
    local key = tostring(functionName)
    local now = GetTime and GetTime() or 0
    -- A window being opened (or the gamepad's own interact call) refused: on this game build it
    -- will be again, so the menus stop trying while a controller is there
    if key:lower():find("gamepad", 1, true) or (Pad.openingUntil and now < Pad.openingUntil) then
        Pad.NoteRefused()
    end
    -- Said once per call and session, counted after that (a line every minute for the same call
    -- was a nuisance: a player's "Game blocked: Button:SetPassThroughButtons()")
    Pad.blockedCount = Pad.blockedCount or {}
    Pad.blockedCount[key] = (Pad.blockedCount[key] or 0) + 1
    if blockedAt[key] then
        Pad.lastBlocked = {fn = key, action = Pad.lastAction, event = event}
        return
    end
    -- 3.12.1: known and harmless - the world map's quest pins, refreshed by the game in a fight after
    -- QuestMaster changed the quest log (an abandoned quest, a waypoint). The map works; the pin keeps
    -- its old click-through for that fight. Counted for the support report, no chat line asking for a
    -- report (a player reported it after "Abandon Quest").
    if key:find("SetPassThroughButtons", 1, true) and not (QM.db and QM.db.profile and QM.db.profile.debug) then
        blockedAt[key] = now
        Pad.lastBlocked = {fn = key, action = Pad.lastAction, event = event}
        return
    end
    blockedAt[key] = now
    Pad.lastBlocked = {fn = key, action = Pad.lastAction, event = event}
    -- 2.79.3: a reload refused - the settings are saved; the player's own /reload does it
    if key:find("Reload", 1, true) then
        print(string.format("%s %s", QM.L["MSG_PREFIX"] or "QuestMaster:", QM.L["RELOAD_BLOCKED"] or key))
        return
    end
    print(string.format("%s %s", QM.L["MSG_PREFIX"] or "QuestMaster:",
        string.format(QM.L["MSG_ACTION_BLOCKED"] or "The game blocked a call: %s (%s)",
            key, tostring(Pad.lastAction or "?"))))
end

local function OnEvent(_, event, a1, a2)
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        Blocked(event, a1, a2)
        return
    end
    if event == "GAME_PAD_ACTIVE_CHANGED" then
        Pad.active = a1 and true or false
    elseif event == "GAME_PAD_DISCONNECTED" and not HasDevice() then
        Pad.active = false
    end
    if event == "CVAR_UPDATE" and not tostring(a1 or ""):lower():find("gamepad", 1, true) then
        return
    end
    Pad.Refresh()
    if QM.Gamepad.OnChanged then QM.Gamepad.OnChanged() end
end
watcher:SetScript("OnEvent", OnEvent)
Pad.HandleEvent = OnEvent

-- ----------------------------------------------------------------------------
-- What the game says, in the chat (Settings > General > Controller > the check button,
-- /qm pad): the lines a player can report
-- ----------------------------------------------------------------------------

function Pad.Report()
    local L = QM.L
    local function YesNo(v) return v and L["YES"] or L["NO"] end
    local modeText = ({auto = L["PAD_MODE_AUTO"], on = L["PAD_MODE_ON"], off = L["PAD_MODE_OFF"]})[Mode()]
    local cvar = GetCVar and select(2, pcall(GetCVar, "GamePadEnable")) or "?"
    local ids = Devices()
    local active = Pad.active == nil and "?" or YesNo(Pad.active)
    if InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" then
        local ok, on = pcall(InputUtil.IsGamepadUIEnabled)
        if ok then active = active .. " | gamepad UI: " .. YesNo(on) end
    end
    Say(string.format(L["PAD_REPORT"], tostring(modeText), YesNo(C_GamePad and C_GamePad.IsEnabled and select(2, pcall(C_GamePad.IsEnabled))),
        tostring(cvar), ids and tostring(#ids) or "?", active, YesNo(Pad.Refused()), YesNo(Pad.IsOn()),
        YesNo(Pad.CanOpenWindows())))
    for _, id in ipairs(ids or {}) do
        local name, power = "?", "?"
        if C_GamePad and C_GamePad.GetDeviceMappedState then
            local ok, state = pcall(C_GamePad.GetDeviceMappedState, id)
            if ok and type(state) == "table" and state.name then name = state.name end
        end
        if C_GamePad and C_GamePad.GetPowerLevel then
            local ok, level = pcall(C_GamePad.GetPowerLevel, id)
            if ok and level ~= nil then power = tostring(level) end
        end
        Say(string.format(L["PAD_REPORT_DEVICE"], tostring(id), tostring(name), power))
    end
    if Pad.lastBlocked then
        local times = Pad.blockedCount and Pad.blockedCount[Pad.lastBlocked.fn] or 1
        Say("  " .. tostring(Pad.lastBlocked.fn) .. " (" .. tostring(Pad.lastBlocked.action or "?") .. ") x" .. times)
    end
end
