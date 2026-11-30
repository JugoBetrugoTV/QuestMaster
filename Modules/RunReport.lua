--[[
    QuestMaster Run Report
    ----------------------
    Where the time of a levelling run went - for speedrunners, and for
    anyone who wants to know why a level took so long.

    Once a second the character is put into one of eight states, in this
    order (the first that fits counts):

        dead     dead or running back as a ghost
        flight   on a flight path
        combat   in combat
        npc      a quest, gossip, vendor, trainer, flight master, bank or
                 mail window is open
        afk      flagged away
        mount    moving, mounted
        walk     moving on foot (swimming too)
        idle     standing still, none of the above

    and that second is added to the character's current level - and, while a
    route plays (not a test run), to the route and to the step it is on. The
    slowest steps of a route are where a speedrunner loses time.

    Besides the clock: quests handed in and the XP they gave (QUEST_TURNED_IN),
    all XP gained (PLAYER_XP_UPDATE), deaths (PLAYER_DEAD).

    Data, in the character's level splits record (Modules/LevelSplits.lua),
    so that the run picked there to compare with is the run compared with
    here, and a character rolled again under the same name keeps its old
    report as the "previous" run:

        global.levelSplits.runs[key].report = {
            version = 1,
            levels = {[level] = {t = {[state] = seconds}, quests, questXP, xp, deaths}},
            routes = {["packageId/routeId"] = {name, time, steps = {[stepId] = seconds},
                      labels = {[stepId] = text}, index = {[stepId] = step number}}},
        }

    The time recorded is game time while the addon runs; a loading screen
    adds at most a few seconds. The level splits' /played stays the measure
    of how long a level took - this says what it was spent on.

    Shown in the hub (Statistics > Run report) and copied out as text for
    Discord. Settings > Statistics > Level splits switches the recording.
]]

local addonName, QM = ...
local L = QM.L

QM.RunReport = QM.RunReport or {}
local R = QM.RunReport

R.KINDS = {"combat", "walk", "mount", "flight", "npc", "dead", "afk", "idle"}
R.KIND_NAMES = {
    combat = "RUN_COMBAT", walk = "RUN_WALK", mount = "RUN_MOUNT", flight = "RUN_FLIGHT",
    npc = "RUN_NPC", dead = "RUN_DEAD", afk = "RUN_AFK", idle = "RUN_IDLE",
}

-- The most one tick may add: a loading screen or a stalled client is not
-- a minute of standing still.
R.MAX_STEP = 5
-- A level counts in a comparison only with this much of it recorded.
R.MIN_LEVEL_TIME = 60
-- The windows that mean "talking to someone"
R.NPC_FRAMES = {"QuestFrame", "GossipFrame", "MerchantFrame", "ClassTrainerFrame", "TaxiFrame",
    "BankFrame", "MailFrame", "AuctionFrame", "ImmersionFrame"}

-- ============================================================================
-- Settings and store
-- ============================================================================

local function Settings()
    return (QM.db and QM.db.profile and QM.db.profile.runReport) or {}
end

function R:IsEnabled() return Settings().enabled ~= false end

-- A run's report; created for this character's own run only
function R:Report(run)
    if run then return run.report end
    local Splits = QM.Splits
    local mine = Splits and Splits.Run and Splits:Run()
    if not mine then return nil end
    if type(mine.report) ~= "table" then mine.report = {version = 1, levels = {}, routes = {}} end
    mine.report.levels = mine.report.levels or {}
    mine.report.routes = mine.report.routes or {}
    return mine.report
end

-- The report of the run picked in the level splits, and its name
function R:CompareReport()
    local Splits = QM.Splits
    local run, key = Splits and Splits.CompareRun and Splits:CompareRun()
    if not (run and type(run.report) == "table") then return nil end
    return run.report, run.name or key
end

local function LevelEntry(report, level)
    local e = report.levels[level]
    if not e then
        e = {t = {}}
        report.levels[level] = e
    end
    e.t = e.t or {}
    return e
end

local function PlayerLevel()
    return (UnitLevel and UnitLevel("player")) or 1
end

-- ============================================================================
-- The clock
-- ============================================================================

-- 2.79.5: the game may hand a "secret" value back (WoW Forever: UnitIsAFK in a
-- fight); testing one is an error. Such a value counts as no.
local function Yes(fn, ...)
    if type(fn) ~= "function" then return false end
    local ok, value = pcall(fn, ...)
    if not ok or (issecretvalue and issecretvalue(value)) then return false end
    -- 3.12.2: the test itself in a pcall too (a player: "boolean test on a secret boolean value")
    local tested, yes = pcall(function() return value and true or false end)
    return tested and yes or false
end

function R:Classify()
    if Yes(UnitIsDeadOrGhost, "player") then return "dead" end
    if Yes(UnitOnTaxi, "player") then return "flight" end
    if Yes(UnitAffectingCombat, "player") then return "combat" end
    for _, name in ipairs(R.NPC_FRAMES) do
        local frame = _G[name]
        if type(frame) == "table" and frame.IsShown and frame:IsShown() then return "npc" end
    end
    if Yes(UnitIsAFK, "player") then return "afk" end
    local speed = 0
    if GetUnitSpeed then
        local ok, value = pcall(GetUnitSpeed, "player")
        if ok and not (issecretvalue and issecretvalue(value)) then speed = tonumber(value) or 0 end
    end
    if speed > 0 then
        if Yes(IsMounted) then return "mount" end
        return "walk"
    end
    return "idle"
end

local function Clean(text)
    text = tostring(text or "")
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|", "/")
    if #text > 80 then text = text:sub(1, 77) .. "..." end
    return text
end

-- The route and the step the time goes to (a test run is not a run)
function R:AddRouteTime(report, dt)
    local Engine = QM.Routes and QM.Routes.Engine
    local active = Engine and Engine.active
    if not (active and active.route) or active.paused or active.preview then return end
    local key = tostring(active.packageId) .. "/" .. tostring(active.routeId)
    local r = report.routes[key]
    if not r then
        r = {name = active.route.name, time = 0, steps = {}, labels = {}, index = {}}
        report.routes[key] = r
    end
    r.name = active.route.name or r.name
    r.time = (r.time or 0) + dt
    local step = active.route.steps and active.route.steps[active.index]
    if step and step.stepId then
        local id = tostring(step.stepId)
        r.steps[id] = (r.steps[id] or 0) + dt
        r.index[id] = active.index
        if not r.labels[id] then
            local ok, label = pcall(Engine.StepLabel, Engine, step)
            r.labels[id] = Clean(ok and label or id)
        end
    end
end

-- One tick: the seconds since the last one, to the state the character is in
function R:Tick(now)
    if not self:IsEnabled() then
        self.last = nil
        return false
    end
    now = now or (GetTime and GetTime()) or 0
    local last = self.last
    self.last = now
    if not last then return false end
    local dt = now - last
    if dt <= 0 then return false end
    dt = math.min(dt, R.MAX_STEP)
    local report = self:Report()
    if not report then return false end
    local kind = self:Classify()
    local e = LevelEntry(report, PlayerLevel())
    e.t[kind] = (e.t[kind] or 0) + dt
    self:AddRouteTime(report, dt)
    return kind
end

-- ============================================================================
-- Events
-- ============================================================================

function R:OnQuestTurnedIn(questId, xp)
    if not self:IsEnabled() then return end
    local report = self:Report()
    if not report then return end
    local e = LevelEntry(report, PlayerLevel())
    e.quests = (e.quests or 0) + 1
    e.questXP = (e.questXP or 0) + math.max(0, tonumber(xp) or 0)
end

-- XP gained since the last look, across a ding too
function R:OnXP()
    local level = PlayerLevel()
    local xp = UnitXP and UnitXP("player") or 0
    local max = UnitXPMax and UnitXPMax("player") or 0
    local before = self.xpSeen
    self.xpSeen = {level = level, xp = xp, max = max}
    if not (before and self:IsEnabled()) then return 0 end
    local gained
    if level == before.level then
        gained = xp - before.xp
    elseif level == before.level + 1 then
        gained = math.max(0, before.max - before.xp) + xp
    end
    if not gained or gained <= 0 then return 0 end
    local report = self:Report()
    if not report then return 0 end
    local e = LevelEntry(report, before.level)
    e.xp = (e.xp or 0) + gained
    return gained
end

function R:OnDeath()
    if not self:IsEnabled() then return end
    local report = self:Report()
    if not report then return end
    local e = LevelEntry(report, PlayerLevel())
    e.deaths = (e.deaths or 0) + 1
end

-- ============================================================================
-- Reading it
-- ============================================================================

-- The levels of a report, lowest first
function R:Levels(report)
    local list = {}
    for level in pairs(report and report.levels or {}) do list[#list + 1] = level end
    table.sort(list)
    return list
end

function R:LevelTime(entry)
    local sum = 0
    for _, v in pairs(entry and entry.t or {}) do sum = sum + v end
    return sum
end

-- Sums over the levels given (all when nil): {t = {kind = s}, time, quests, questXP, xp, deaths}
function R:Totals(report, levels)
    local out = {t = {}, time = 0, quests = 0, questXP = 0, xp = 0, deaths = 0}
    if not report then return out end
    levels = levels or self:Levels(report)
    for _, level in ipairs(levels) do
        local e = report.levels[level]
        if e then
            for kind, v in pairs(e.t or {}) do
                out.t[kind] = (out.t[kind] or 0) + v
                out.time = out.time + v
            end
            out.quests = out.quests + (e.quests or 0)
            out.questXP = out.questXP + (e.questXP or 0)
            out.xp = out.xp + (e.xp or 0)
            out.deaths = out.deaths + (e.deaths or 0)
        end
    end
    return out
end

-- The levels both runs have finished and recorded enough of: a fair comparison.
-- The level this character is on is not finished.
function R:CommonLevels(mine, theirs, current)
    local list = {}
    if not (mine and theirs) then return list end
    for _, level in ipairs(self:Levels(mine)) do
        if level ~= current and theirs.levels[level]
            and self:LevelTime(mine.levels[level]) >= R.MIN_LEVEL_TIME
            and self:LevelTime(theirs.levels[level]) >= R.MIN_LEVEL_TIME then
            list[#list + 1] = level
        end
    end
    return list
end

-- The state with the most time, and its share
function R:Biggest(totals)
    local best, most = nil, 0
    for _, kind in ipairs(R.KINDS) do
        local v = totals.t[kind] or 0
        if v > most then best, most = kind, v end
    end
    return best, totals.time > 0 and most / totals.time or 0
end

-- What to look at, most time first: against the run compared with where
-- there is one, else what stands out on its own. {key, args...} for L.
function R:Hints(mine, theirs, current)
    local hints = {}
    local common = self:CommonLevels(mine, theirs, current)
    if #common > 0 then
        local a, b = self:Totals(mine, common), self:Totals(theirs, common)
        local list = {}
        for _, kind in ipairs(R.KINDS) do
            local d = (a.t[kind] or 0) - (b.t[kind] or 0)
            if d >= 60 then list[#list + 1] = {kind = kind, d = d} end
        end
        table.sort(list, function(x, y) return x.d > y.d end)
        for i = 1, math.min(3, #list) do
            hints[#hints + 1] = {"RUN_HINT_SLOWER", list[i].kind, list[i].d, common[1], common[#common]}
        end
        if #list == 0 and a.time < b.time then
            hints[#hints + 1] = {"RUN_HINT_AHEAD", nil, b.time - a.time, common[1], common[#common]}
        end
    end
    local all = self:Totals(mine)
    if all.time >= 600 then
        local function Share(kind) return (all.t[kind] or 0) / all.time end
        if Share("dead") >= 0.05 then hints[#hints + 1] = {"RUN_HINT_DEATHS", "dead", all.t.dead, all.deaths} end
        if Share("idle") + Share("afk") >= 0.15 then
            hints[#hints + 1] = {"RUN_HINT_IDLE", "idle", (all.t.idle or 0) + (all.t.afk or 0)}
        end
        if Share("npc") >= 0.12 then hints[#hints + 1] = {"RUN_HINT_NPC", "npc", all.t.npc} end
        if all.xp > 0 and all.questXP / all.xp < 0.4 and Share("combat") >= 0.4 then
            hints[#hints + 1] = {"RUN_HINT_GRIND", "combat", all.t.combat}
        end
    end
    return hints
end

function R:HintText(hint)
    local key, kind, seconds = hint[1], hint[2], hint[3]
    local name = kind and (L[R.KIND_NAMES[kind]] or kind) or ""
    local Format = QM.Splits and QM.Splits.Format or tostring
    if key == "RUN_HINT_SLOWER" then
        return string.format(L[key], name, Format(seconds), hint[4] or 0, hint[5] or 0)
    elseif key == "RUN_HINT_AHEAD" then
        return string.format(L[key], Format(seconds), hint[4] or 0, hint[5] or 0)
    elseif key == "RUN_HINT_DEATHS" then
        return string.format(L[key], Format(seconds), hint[4] or 0)
    end
    return string.format(L[key], Format(seconds))
end

-- A route's slowest steps: {id, label, time, index}, slowest first
function R:SlowestSteps(route, count)
    local list = {}
    for id, seconds in pairs(route and route.steps or {}) do
        list[#list + 1] = {id = id, label = route.labels and route.labels[id] or id, time = seconds,
            index = route.index and route.index[id]}
    end
    table.sort(list, function(a, b)
        if a.time ~= b.time then return a.time > b.time end
        return tostring(a.id) < tostring(b.id)
    end)
    local out = {}
    for i = 1, math.min(count or 8, #list) do out[i] = list[i] end
    return out
end

-- The routes played, most time first
function R:Routes(report)
    local list = {}
    for key, r in pairs(report and report.routes or {}) do list[#list + 1] = {key = key, route = r} end
    table.sort(list, function(a, b) return (a.route.time or 0) > (b.route.time or 0) end)
    return list
end

-- ============================================================================
-- Text for Discord
-- ============================================================================

local function Pad(text, width)
    text = tostring(text or "")
    if #text >= width then return text .. " " end
    return text .. string.rep(" ", width - #text)
end

-- The report as plain text in a code block: no "|" anywhere (a WoW edit box
-- would read it as a code), short columns so that it fits in a chat message.
function R:ExportText()
    local report = self:Report()
    if not report then return "" end
    local Format = QM.Splits and QM.Splits.Format or tostring
    local name = UnitName and UnitName("player") or "?"
    local className = UnitClass and UnitClass("player") or ""
    local levels = self:Levels(report)
    local all = self:Totals(report)
    local lines = {"```"}
    lines[#lines + 1] = string.format(L["RUN_EXPORT_HEAD"], name, className or "",
        levels[1] or 0, levels[#levels] or 0)
    lines[#lines + 1] = string.format(L["RUN_EXPORT_SUM"], Format(all.time), all.quests, all.deaths)
    local cols = {"combat", "walk", "mount", "flight", "npc", "dead", "idle"}
    local head = Pad(L["SPLITS_LEVEL_SHORT"], 4) .. Pad(L["RUN_TIME"], 9)
    for _, kind in ipairs(cols) do head = head .. Pad(L[R.KIND_NAMES[kind]], 8) end
    lines[#lines + 1] = ""
    lines[#lines + 1] = head
    for _, level in ipairs(levels) do
        local e = report.levels[level]
        local total = self:LevelTime(e)
        if total > 0 then
            local line = Pad(level, 4) .. Pad(Format(total), 9)
            for _, kind in ipairs(cols) do
                local v = (e.t[kind] or 0) + (kind == "idle" and (e.t.afk or 0) or 0)
                line = line .. Pad(string.format("%d%%", math.floor(v / total * 100 + 0.5)), 8)
            end
            lines[#lines + 1] = line
        end
    end
    for _, entry in ipairs(self:Routes(report)) do
        lines[#lines + 1] = ""
        lines[#lines + 1] = string.format(L["RUN_EXPORT_ROUTE"], Clean(entry.route.name or entry.key), Format(entry.route.time))
        for _, step in ipairs(self:SlowestSteps(entry.route, 5)) do
            lines[#lines + 1] = "  " .. Pad(Format(step.time), 9) .. Clean(step.label)
        end
    end
    local theirs, theirName = self:CompareReport()
    local hints = self:Hints(report, theirs, PlayerLevel())
    if #hints > 0 then
        lines[#lines + 1] = ""
        if theirName then lines[#lines + 1] = string.format(L["HUB_SPLITS_VS"], Clean(theirName)) end
        for _, hint in ipairs(hints) do lines[#lines + 1] = "- " .. Clean(self:HintText(hint)) end
    end
    lines[#lines + 1] = "```"
    return table.concat(lines, "\n")
end

function R:ShowExport()
    local text = self:ExportText()
    local show = QM.Routes and QM.Routes.ShowTransferWindow
    if show then
        show({title = L["RUN_TITLE"], hint = L["RUN_EXPORT_HINT"], text = text, selectAll = true})
    end
    return text
end

-- ============================================================================
-- Wiring
-- ============================================================================

function QM:InitializeRunReport()
    if R.frame or type(CreateFrame) ~= "function" then return end
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"QUEST_TURNED_IN", "PLAYER_XP_UPDATE", "PLAYER_DEAD", "PLAYER_ENTERING_WORLD"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event, a1, a2)
        if event == "QUEST_TURNED_IN" then
            R:OnQuestTurnedIn(a1, a2)
        elseif event == "PLAYER_XP_UPDATE" then
            R:OnXP()
        elseif event == "PLAYER_DEAD" then
            R:OnDeath()
        elseif event == "PLAYER_ENTERING_WORLD" then
            -- the loading screen is not counted; the clock starts again here
            R.last = GetTime and GetTime() or nil
            if not R.xpSeen then R:OnXP() end
        end
    end)
    -- Once a second: cheap (a handful of unit queries), and nothing is drawn
    if C_Timer and C_Timer.NewTicker then
        R.ticker = C_Timer.NewTicker(1, function() R:Tick() end)
    end
    R.frame = frame
end
