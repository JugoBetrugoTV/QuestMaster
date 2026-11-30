--[[
    QuestMaster - telling us what went wrong, and what was learned (2.67.0)
    ------------------------------------------------------------------------
    Two texts to copy, from Settings > Advanced (or /qm report, /qm export):

      Report a problem   version, client, language, where the player is, the look
                         in use, other addons and the errors seen. No name and no
                         realm: it is meant to be posted in public.
      Share what was     the places marked "Not here" and the quests the game
      learned            taught QuestMaster. For Tools\discovery_import.lua and
                         Tools\nothere_import.lua, nothing else reads it.

    Errors: only what QuestMaster's own protected calls catch (QM:NoteError), and
    BugGrabber's list where that addon is there. No error handler of ours is set:
    it would run for every error of the game and every other addon, and on WoW
    Forever that is asking for taint.

    Nothing is sent anywhere: the player decides what to paste.
]]

local addonName, QM = ...
local function Say(...) return (QM.Say or print)(...) end

QM.Support = QM.Support or {}
local S = QM.Support

S.MAX_ERRORS = 20
S.MAX_ADDONS = 40
S.MAX_LEARNED = 400
S.errors = S.errors or {}

-- 2.73.0, after Shortest Path Forever's SafeCall (cjber, GPL-3.0): with the error,
-- the first lines of its stack that name a file, so a pasted report says where it
-- happened - not only what. Lines without a file (the C side, "in function") are left out.
S.STACK_LINES = 4
function S.StackLines(stack)
    local lines = {}
    for line in tostring(stack or ""):gmatch("[^\n]+") do
        line = line:gsub("^%s+", ""):gsub("%s+$", "")
        if #lines < S.STACK_LINES and line:find("%.lua%S-:%d+") then
            lines[#lines + 1] = (line:gsub("|", "/"))
        end
    end
    return table.concat(lines, " < ")
end

-- An error QuestMaster caught: the last ones, each once with how often it came,
-- and where (stack: a traceback, when the catch had one)
function QM:NoteError(message, stack)
    local text = tostring(message or "?"):gsub("|", "/")
    local where = stack and S.StackLines(stack) or ""
    for _, entry in ipairs(S.errors) do
        if entry.text == text then
            entry.count = entry.count + 1
            if where ~= "" then entry.where = where end
            return
        end
    end
    S.errors[#S.errors + 1] = {text = text, count = 1, where = where ~= "" and where or nil}
    if #S.errors > S.MAX_ERRORS then table.remove(S.errors, 1) end
end

-- xpcall's message handler: runs at the error, before the stack unwinds, so the
-- stack is still the one that failed. Notes it and gives the message back.
function QM.TraceError(message)
    local stack = (debugstack and debugstack(2)) or (debug and debug.traceback and debug.traceback("", 2))
    QM:NoteError(message, stack)
    return message
end

local function Safe(fn, ...)
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return a, b, c, d end
    return nil
end

-- One part of the report: a part that fails says so and the rest still comes
local function Part(fn)
    local ok, err = pcall(fn)
    if not ok then Say("(this part failed: " .. (tostring(err):gsub("|", "/")) .. ")") end
end

local function Word(value)
    if value == nil then return "?" end
    if issecretvalue and issecretvalue(value) then return "?" end
    return (tostring(value):gsub("|", "/"))
end

local function LogCounts()
    local total, placed = 0, 0
    for questId in pairs(QM.activeQuests or {}) do
        total = total + 1
        local locations = QM.GetQuestObjectiveLocationsFixed and Safe(QM.GetQuestObjectiveLocationsFixed, QM, questId)
        if type(locations) == "table" and next(locations) then placed = placed + 1 end
    end
    return total, placed
end

local function OtherAddons()
    local list = {}
    local count = C_AddOns and C_AddOns.GetNumAddOns and C_AddOns.GetNumAddOns() or (GetNumAddOns and GetNumAddOns()) or 0
    local info = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if not (info and loaded) then return list end
    for i = 1, count do
        local name = Safe(info, i)
        if name and name ~= addonName and Safe(loaded, name) then list[#list + 1] = name end
    end
    table.sort(list)
    return list
end

-- BugGrabber's list, QuestMaster's errors only
local function GrabbedErrors()
    local grabber = _G.BugGrabber
    if not (type(grabber) == "table" and grabber.GetDB) then return nil end
    local list = {}
    for _, entry in ipairs(Safe(grabber.GetDB, grabber) or {}) do
        local message = type(entry) == "table" and tostring(entry.message or "")
        local stack = type(entry) == "table" and tostring(entry.stack or "")
        if message and (message:find("QuestMaster", 1, true) or stack:find("QuestMaster", 1, true)) then
            list[#list + 1] = message
        end
    end
    return list
end

function S:PrintProblemReport()
    Say("QuestMaster problem report")
    Part(function()
        local build, number, _, interface = "?", "?", nil, "?"
        if GetBuildInfo then build, number, _, interface = GetBuildInfo() end
        Say(string.format("version %s | game %s (%s) | interface %s | data %s", Word(QM.version), Word(build), Word(number),
            Word(interface), Word(QM.gameVersion)))
        Say(string.format("client %s | language %s", Word(GetLocale and GetLocale()), Word(QM.activeLocale)))
    end)
    Part(function()
        local _, race = nil, nil
        if UnitRace then _, race = UnitRace("player") end
        local _, class = nil, nil
        if UnitClass then _, class = UnitClass("player") end
        Say(string.format("character: level %s %s %s %s", Word(UnitLevel and UnitLevel("player")), Word(race), Word(class),
            Word(UnitFactionGroup and UnitFactionGroup("player"))))
    end)
    Part(function()
        local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local position = map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
        local x, y = nil, nil
        if position and position.GetXY then x, y = position:GetXY() end
        local info = map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
        Say(string.format("where: map %s %s at %s, %s", Word(map), Word(info and info.name),
            x and string.format("%.1f", x * 100) or "?", y and string.format("%.1f", y * 100) or "?"))
    end)
    Part(function()
        local total, placed = LogCounts()
        local arrow = QM.currentWaypoint
        Say(string.format("quests in the log %d, with places %d | arrow on %s | focus %s | learned %s",
            total, placed, Word(arrow and arrow.questId), Word(QM.FocusedQuest and QM:FocusedQuest()),
            Word(QM.Discovery and QM.Discovery.Count and QM.Discovery:Count())))
    end)
    Part(function()
        local p = QM.db and QM.db.profile or {}
        local t, m = p.tracker or {}, p.map or {}
        local g = p.guide or {}
        Say(string.format("look: design %s, skin %s, theme %s, font %s, symbols %s", Word(p.design), Word(p.skin), Word(p.theme),
            Word(p.font), Word(m.symbolStyle)))
        Say(string.format("switched on: tracker %s, guide %s, focus button %s, voice %s, controller %s", Word(t.enabled),
            Word(g.enabled), Word(t.focusButton), Word(QM.Voice and QM.Voice.Enabled and QM.Voice:Enabled()),
            Word(QM.Gamepad and QM.Gamepad.IsOn and QM.Gamepad.IsOn())))
    end)
    -- 2.70.0: the game's own tracker (CurseForge: it stayed on screen behind ours)
    Part(function()
        local function State(name)
            local frame = _G[name]
            if not frame then return name .. " none" end
            return string.format("%s shown %s alpha %s", name, Word(frame.IsShown and frame:IsShown()),
                Word(frame.GetAlpha and string.format("%.2f", frame:GetAlpha())))
        end
        local t = QM.db and QM.db.profile and QM.db.profile.tracker or {}
        Say(string.format("game's tracker: hidden by QuestMaster %s | %s | %s | %s", Word(t.hideBlizzardTracker),
            State("QuestWatchFrame"), State("WatchFrame"), State("ObjectiveTrackerFrame")))
    end)
    -- 2.79.4 (netguru2k): where the profile says the tracker is, where it is, and whether the
    -- game keeps a place of its own for it
    Part(function()
        local t = QM.db and QM.db.profile and QM.db.profile.tracker or {}
        local f = QM.TrackerFrame
        local now = "?"
        if f and f.GetLeft and f.GetTop and UIParent and UIParent.GetTop then
            local left, top, parentTop = f:GetLeft(), f:GetTop(), UIParent:GetTop()
            if left and top and parentTop then
                local scale = UIParent:GetEffectiveScale() / f:GetEffectiveScale()
                now = string.format("%.0f / %.0f", left, top - parentTop * scale)
            end
        end
        Say(string.format("tracker place: profile %s %s / %s | now %s | kept by the game %s | locked %s",
            Word(t.point), Word(t.x and string.format("%.0f", t.x)), Word(t.y and string.format("%.0f", t.y)), now,
            Word(f and f.IsUserPlaced and f:IsUserPlaced()), Word(QM.db and QM.db.profile and QM.db.profile.lockFrames)))
    end)
    Part(function()
        local list = OtherAddons()
        local more = #list - S.MAX_ADDONS
        for i = #list, S.MAX_ADDONS + 1, -1 do list[i] = nil end
        Say("other addons: " .. (#list > 0 and table.concat(list, ", ") or "none")
            .. (more > 0 and string.format(" and %d more", more) or ""))
    end)
    Part(function()
        Say(string.format("errors QuestMaster caught this session: %d", #S.errors))
        for _, entry in ipairs(S.errors) do
            Say(string.format("  x%d %s", entry.count, entry.text))
            if entry.where then Say("     at " .. entry.where) end
        end
        for questId, err in pairs(QM.pinErrors or {}) do Say(string.format("  map pins of quest %s: %s", Word(questId), Word(err))) end
        local pad = QM.Gamepad
        if pad and pad.lastBlocked then
            Say(string.format("  blocked by the game: %s (after: %s)", Word(pad.lastBlocked.fn), Word(pad.lastBlocked.action)))
        end
    end)
    Part(function()
        local grabbed = GrabbedErrors()
        if not grabbed then
            Say("BugSack / BugGrabber: not installed (it would add every error to this report)")
            return
        end
        Say(string.format("BugGrabber, QuestMaster's errors: %d", #grabbed))
        for i = #grabbed, math.max(1, #grabbed - 9), -1 do Say("  " .. Word(grabbed[i])) end
    end)
end

-- ============================================================================
-- What was learned
-- ============================================================================

local function Place(point)
    if type(point) ~= "table" or not point.mapId or not point.x or not point.y then return "" end
    return string.format("%d,%.2f,%.2f,%s", point.mapId, point.x * 100, point.y * 100, tostring(point.npcId or 0))
end

-- A line per quest the game taught us: L|id|in our data|title|level|start|hand-in
function S:LearnedLines()
    local lines = {}
    local store = QM.db and QM.db.global and QM.db.global.discovery and QM.db.global.discovery.quests
    if type(store) ~= "table" then return lines end
    local ids = {}
    for questId, entry in pairs(store) do
        if type(questId) == "number" and type(entry) == "table" and (entry.start or entry.turnIn or entry.objectivePoints) then
            ids[#ids + 1] = questId
        end
    end
    table.sort(ids)
    local known = QM.Discovery and QM.Discovery.IsInBundledDatabase
    for _, questId in ipairs(ids) do
        if #lines >= S.MAX_LEARNED then break end
        local entry = store[questId]
        local title = Word(entry.title)
        local level = Word(entry.level)
        local inData = known and Safe(known, QM.Discovery, questId) and "known" or "new"
        lines[#lines + 1] = string.format("L|%d|%s|%s|%s|%s|%s", questId, inData, title, level, Place(entry.start), Place(entry.turnIn))
    end
    return lines
end

-- Returns the text and how many entries it holds
function S:ExportData()
    local out = {}
    local notHereCount = 0
    if QM.Guide and QM.Guide.NotHereReport then
        local text, count = QM.Guide:NotHereReport()
        if text then out[#out + 1] = text end
        notHereCount = count or 0
    end
    local learned = self:LearnedLines()
    out[#out + 1] = string.format("learned: %d (id|in our data|title|level|start map,x,y,npc|hand-in map,x,y,npc)", #learned)
    for _, line in ipairs(learned) do out[#out + 1] = line end
    return table.concat(out, "\n"), notHereCount + #learned
end

function S:ShowProblemReport()
    if not QM.CaptureReport then return end
    local text, count = QM:CaptureReport(function() S:PrintProblemReport() end)
    if QM.ShowCopyText then QM.ShowCopyText("REPORT_PROBLEM", text, count) end
end

function S:ShowExport()
    local text, count = self:ExportData()
    if QM.ShowCopyText then QM.ShowCopyText("EXPORT_DATA", text, count) end
end
