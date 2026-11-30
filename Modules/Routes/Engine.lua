--[[
    QuestMaster Routes - Engine
    ---------------------------
    Playing a route: where the player is in it, what the current step is, and
    when it is finished.

    Three rules run through every function here.

    1. Three states, not two. Every condition answers true, false or nil, and
       nil means "the client could not tell us". A step whose completion is
       unknown stays where it is and keeps waiting. Nothing here ever turns a
       missing answer into a finished step.

    2. Accepted, ready and turned in are three different things. A quest in the
       log is accepted. A quest whose objectives are all finished is ready to
       hand in. A quest that has actually been handed in is turned in. An
       ACCEPT step is satisfied by the first, a TURNIN step only by the third -
       and never by the second, which is the mistake that walks a player past
       the NPC they came for.

    3. Nothing runs that does not have to. There is no per-frame scan of the
       step list: the engine reacts to quest log events, and a position ticker
       exists only while a step is actually waiting on a position - it is
       started when such a step becomes current and stopped the moment it does
       not, or the route is paused or stopped.

    Repeatable quests are the exception the completed flag cannot cover: a
    daily or repeatable quest is not flagged completed after a turn-in, so a
    TURNIN step for one would never finish. The engine therefore also records
    the turn-in as it happens (QUEST_TURNED_IN reaches OnQuestTurnedIn below),
    which is proof regardless of what the flag says afterwards.
]]

local addonName, QM = ...
-- Chat lines a report window can take instead (QM.Say, QM:CaptureReport in QuestMaster.lua);
-- without one they go to the chat as before
local function Say(...) return (QM.Say or print)(...) end
local L = QM.L

QM.Routes = QM.Routes or {}
local Routes = QM.Routes
local Schema = Routes.Schema
local Library = Routes.Library
local Progress = Routes.Progress

local Engine = {}
Routes.Engine = Engine

local STATUS = Schema.STATUS

-- How often the position ticker looks, while it exists at all. A quarter of a
-- second is far below what anyone can react to and far above what the client
-- notices; the point of the number is that the ticker is usually not running.
local POSITION_INTERVAL = 0.25

-- A burst of quest log events (accepting a quest fires several) collapses into
-- one re-evaluation this many seconds later.
local EVENT_THROTTLE = 0.2

-- How far ahead of the current step the engine looks when deciding what to
-- show and whether a branch applies. A route is walked, not searched: there is
-- no reason to evaluate step 400 while standing on step 3.
local LOOKAHEAD = 12

-- ============================================================================
-- Active route
-- ============================================================================
-- Exactly one route plays at a time. `Engine.active` is the whole of the
-- runtime state; everything durable lives in Progress.

Engine.active = nil     -- {package, route, packageId, routeId, contentVersion, index, paused}
Engine.lastError = nil

local positionTicker = nil
local pendingEvaluate = false

local function Settings()
    return (QM.db and QM.db.profile and QM.db.profile.routes) or {}
end

-- ============================================================================
-- Condition evaluators
-- ============================================================================
-- Each returns true, false or nil. nil is not a failure - it is an honest
-- "this client did not answer", and the callers below treat it as such.

-- How this character is played: {group, hardcore, selfFound}. Per character,
-- from Settings -> Routes -> Playstyle. Hardcore "auto" asks the client where
-- it has a hardcore rule (C_GameRules on Classic Era hardcore realms) and
-- otherwise means "not hardcore".
function Routes.GetPlaystyle()
    local saved = (QM.db and QM.db.char and QM.db.char.playstyle) or {}
    local hardcore = saved.hardcore
    if hardcore == nil or hardcore == "auto" then
        hardcore = false
        if C_GameRules and C_GameRules.IsHardcoreActive then
            local ok, active = pcall(C_GameRules.IsHardcoreActive)
            hardcore = ok and active == true
        end
    end
    return {
        group = saved.group ~= false,
        hardcore = hardcore == true,
        selfFound = saved.selfFound == true,
    }
end

local Eval = {}
Engine.Eval = Eval

function Eval.EvalLevel(cond)
    local level = UnitLevel and UnitLevel("player")
    if type(level) ~= "number" or level <= 0 then return nil end
    if cond.min and level < cond.min then return false end
    if cond.max and level > cond.max then return false end
    return true
end

function Eval.EvalQuestInLog(cond)
    -- The game's word first: the scan below runs a moment after the quest was
    -- taken, and a route stood on its accept step until then (found by
    -- SushiCode, QuestMasterCompanion)
    if C_QuestLog and C_QuestLog.IsOnQuest and type(cond.questId) == "number" then
        local ok, onQuest = pcall(C_QuestLog.IsOnQuest, cond.questId)
        if ok and onQuest == true then return true end
    end
    -- activeQuests is rebuilt by QM:UpdateAllQuests from the quest log. If the
    -- scan has never run there is nothing to read, and saying "not in the log"
    -- then would be a guess.
    if not QM.activeQuests then return nil end
    if QM.activeQuests[cond.questId] then return true end

    -- The table exists and does not hold it. That is an answer, as long as the
    -- scan has actually run at least once.
    if QM._routesLogScanned then return false end
    return nil
end

-- The game's own word that the quest failed. In the log: what the scan
-- recorded from the log (isFailed), confirmed or not by C_QuestLog.IsFailed.
-- Not in the log: not failed - a quest that is not there cannot be.
function Eval.EvalQuestFailed(cond)
    if C_QuestLog and C_QuestLog.IsFailed and type(cond.questId) == "number" then
        local ok, failed = pcall(C_QuestLog.IsFailed, cond.questId)
        if ok and failed == true then return true end
    end
    if not QM.activeQuests then return nil end
    local quest = QM.activeQuests[cond.questId]
    if quest then
        return (quest.isFailed or quest.isComplete == -1) and true or false
    end
    if QM._routesLogScanned then return false end
    return nil
end

function Eval.EvalQuestReady(cond)
    if not QM.activeQuests then return nil end

    local quest = QM.activeQuests[cond.questId]
    if quest then
        if quest.isComplete == 1 or quest.isComplete == true then return true end
        if quest.isComplete == -1 or quest.isFailed then return false end   -- failed, not ready
        -- An unfinished quest in the log is a definite "not ready"
        return false
    end

    -- Not in the log. Ask the client directly before concluding anything: a
    -- quest can be complete and out of the log only by having been turned in.
    if C_QuestLog and C_QuestLog.IsComplete then
        local ok, complete = pcall(C_QuestLog.IsComplete, cond.questId)
        if ok and complete then return true end
    end

    if QM._routesLogScanned then return false end
    return nil
end

-- Has this quest actually been handed in?
--
-- Two sources, and the order matters. The engine's own record of a turn-in it
-- watched happen is proof and outranks everything, because it is the only
-- source that works for repeatable quests. The client's completed flag comes
-- second. Where neither can answer, the answer is nil.
-- Is this quest one that can be done again?
--
-- Two sources, both conservative. The author's flag on the step is the one
-- that works before the quest is ever in the log, which is when it matters.
-- The client's own `frequency` (2 = daily, 3 = weekly on the Classic line) is
-- a second opinion that only exists while the quest IS in the log - useful for
-- a route that did not mark it, useless for the case that actually goes wrong.
local function IsRepeatable(questId, context)
    local step = context and context.step
    if step and step.repeatable then return true end

    local quest = QM.activeQuests and QM.activeQuests[questId]
    if quest and type(quest.frequency) == "number" and quest.frequency > 1 then
        return true
    end

    return false
end
Engine.IsRepeatable = IsRepeatable

function Eval.EvalQuestTurnedIn(cond, context)
    local active = Engine.active
    if active and active.turnedIn and active.turnedIn[cond.questId] then
        return true
    end

    -- A repeatable quest's completed flag says nothing useful: it reports a
    -- turn-in from some previous run, and the quest can be - and must be -
    -- done again. Only a turn-in this engine watched counts, and there has
    -- not been one, or the check above would have caught it.
    if IsRepeatable(cond.questId, context) then
        return false
    end

    local flagged
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        local ok, value = pcall(C_QuestLog.IsQuestFlaggedCompleted, cond.questId)
        if ok then flagged = value end
    elseif _G.IsQuestFlaggedCompleted then
        local ok, value = pcall(_G.IsQuestFlaggedCompleted, cond.questId)
        if ok then flagged = value end
    end

    if flagged == true then return true end

    if flagged == false then
        -- The flag says no. For a repeatable quest that is not the same as
        -- "never handed in" - the flag is cleared again - so the only honest
        -- answer for one is "no, not since we started watching".
        return false
    end

    -- No such API on this client.
    return nil
end

function Eval.EvalQuestObjective(cond, context)
    if not QM.activeQuests then return nil end

    local quest = QM.activeQuests[cond.questId]
    if not quest then
        -- Out of the log: either never accepted or already turned in. A
        -- turned-in quest has all its objectives behind it. The context is
        -- passed on so a repeatable step is judged as repeatable here too.
        local turnedIn = Eval.EvalQuestTurnedIn({questId = cond.questId}, context)
        if turnedIn == true then return true end
        if QM._routesLogScanned and turnedIn == false then return false end
        return nil
    end

    if quest.isComplete == 1 or quest.isComplete == true then return true end

    local objective = quest.objectives and quest.objectives[cond.index]
    if not objective then
        -- The quest is here but has no objective by that number. The route
        -- refers to something this client does not have - say unknown rather
        -- than pretend either way.
        return nil
    end

    return objective.finished and true or false
end

function Eval.EvalStepDone(cond, context)
    local active = context and context.active or Engine.active
    if not active then return nil end

    local status = active.store:GetStepStatus(active.packageId, active.routeId,
        active.contentVersion, cond.stepId)
    if status == STATUS.DONE or status == STATUS.SKIPPED then return true end

    -- Not recorded. Evaluate it directly, but only one level deep: a stepDone
    -- that tests a step that itself tests a stepDone would otherwise walk the
    -- whole route for a single question.
    if context and context.depth and context.depth > 0 then return nil end

    local step = active.stepById and active.stepById[cond.stepId]
    if not step then return nil end

    local computed = Engine:EvaluateStep(step, {active = active, depth = 1})
    if computed == STATUS.DONE or computed == STATUS.SKIPPED then return true end
    if computed == STATUS.UNKNOWN then return nil end
    return false
end

function Eval.EvalNearPoint(cond, context)
    local step = context and context.step
    local map = cond.map or (step and step.map)
    local x = cond.x or (step and step.x)
    local y = cond.y or (step and step.y)
    if not (map and x and y) then return nil end

    -- Route data is 0-100, the distance helper works in 0-1 like HereBeDragons.
    local distance = QM.GetDistanceToPoint and QM:GetDistanceToPoint(x / 100, y / 100, map)
    if not distance then return nil end

    local radius = cond.radius or (Settings().arriveDistance) or 20
    return distance <= radius
end

function Eval.EvalOnMap(cond)
    local mapId = select(3, QM:GetPlayerPosition())
    if not mapId then return nil end
    return mapId == cond.map
end

function Eval.EvalFaction(cond)
    if not UnitFactionGroup then return nil end
    local ok, faction = pcall(UnitFactionGroup, "player")
    if not ok or not faction then return nil end
    return faction == cond.value
end

function Eval.EvalRace(cond)
    if not UnitRace then return nil end
    local ok, _, raceFile = pcall(UnitRace, "player")
    if not ok or not raceFile then return nil end
    return raceFile == cond.value
end

-- The playstyle the player chose for this character. A preference, not a
-- measurement: a player who has said nothing is answered with the defaults
-- (group content yes, hardcore only if the client says so, not self-found)
-- rather than "unknown" - otherwise every step gated on it would wait
-- forever for a question nobody is going to answer.
function Eval.EvalPlaystyle(cond)
    local style = Routes.GetPlaystyle and Routes.GetPlaystyle() or {}
    local value = cond.value
    if value == "group" then return style.group ~= false end
    if value == "solo" then return style.group == false end
    if value == "hardcore" then return style.hardcore == true end
    if value == "softcore" then return style.hardcore ~= true end
    if value == "selffound" then return style.selfFound == true end
    return nil
end

function Eval.EvalClass(cond)
    if not UnitClass then return nil end
    local ok, _, classFile = pcall(UnitClass, "player")
    if not ok or not classFile then return nil end
    return classFile == cond.value
end

function Eval.EvalHasItem(cond)
    local count
    if C_Item and C_Item.GetItemCount then
        local ok, value = pcall(C_Item.GetItemCount, cond.itemId)
        if ok then count = value end
    end
    if count == nil and _G.GetItemCount then
        local ok, value = pcall(_G.GetItemCount, cond.itemId)
        if ok then count = value end
    end
    if type(count) ~= "number" then return nil end
    return count >= (cond.count or 1)
end

function Eval.EvalQuestNotInLog(cond)
    local inLog = Eval.EvalQuestInLog(cond)
    if inLog == nil then return nil end
    return not inLog
end

-- Does the player know this spell?
--
-- IsPlayerSpell answers for the spells in the spellbook; IsSpellKnown also
-- covers pet and profession spells. Both are probed rather than assumed, and
-- a client with neither gives an honest nil.
function Eval.EvalSpellKnown(cond)
    local known
    if _G.IsPlayerSpell then
        local ok, value = pcall(_G.IsPlayerSpell, cond.spellId)
        if ok then known = value end
    end
    if known ~= true and _G.IsSpellKnown then
        local ok, value = pcall(_G.IsSpellKnown, cond.spellId)
        if ok and value then known = true end
    end
    if known == nil then return nil end
    return known and true or false
end

-- A skill line's current level. The Classic line exposes this by walking the
-- skill list, which is short - there is no lookup by name.
function Eval.EvalSkillLevel(cond)
    if not (_G.GetNumSkillLines and _G.GetSkillLineInfo) then return nil end

    local ok, count = pcall(_G.GetNumSkillLines)
    if not ok or type(count) ~= "number" then return nil end

    local wanted = tostring(cond.skill or ""):lower()

    for i = 1, count do
        local okLine, name, isHeader, _, rank = pcall(_G.GetSkillLineInfo, i)
        if okLine and name and not isHeader then
            if tostring(name):lower() == wanted then
                return (tonumber(rank) or 0) >= cond.level
            end
        end
    end

    -- The skill is not on the list at all, which for a profession means it
    -- has not been learned. That is a definite "no", not an unknown.
    return false
end

function Eval.EvalEquipped(cond)
    if not _G.GetInventoryItemID then return nil end

    -- 1..19 covers every equipment slot on the Classic line.
    local answered = false
    for slot = 1, 19 do
        local ok, itemId = pcall(_G.GetInventoryItemID, "player", slot)
        if ok then
            answered = true
            if itemId == cond.itemId then return true end
        end
    end

    if not answered then return nil end
    return false
end

function Eval.EvalMoney(cond)
    if not _G.GetMoney then return nil end
    local ok, copper = pcall(_G.GetMoney)
    if not ok or type(copper) ~= "number" then return nil end
    return copper >= cond.copper
end

-- Standing with a faction: 1 hated .. 4 neutral .. 8 exalted.
function Eval.EvalReputation(cond)
    local standing

    if _G.GetFactionInfoByID then
        local ok, _, _, value = pcall(_G.GetFactionInfoByID, cond.factionId)
        if ok and type(value) == "number" then standing = value end
    end
    if standing == nil and C_Reputation and C_Reputation.GetFactionDataByID then
        local ok, data = pcall(C_Reputation.GetFactionDataByID, cond.factionId)
        if ok and type(data) == "table" and type(data.reaction) == "number" then
            standing = data.reaction
        end
    end

    if standing == nil then return nil end
    return standing >= cond.standing
end

-- Where the hearthstone is set. Compared case-insensitively, because the
-- client returns the inn's own localised name and an author types it by hand.
function Eval.EvalBoundAt(cond)
    if not _G.GetBindLocation then return nil end

    local ok, where = pcall(_G.GetBindLocation)
    if not ok or type(where) ~= "string" or where == "" then return nil end

    return where:lower() == tostring(cond.value or ""):lower()
end

-- ----------------------------------------------------------------------------
-- What happened since a step became the current one (merchantVisited, repairVisited,
-- moneyGained, moneySpent). One record per step: the money at that moment and whether
-- a vendor's window was opened since. Made when the current step is first asked about;
-- a step that is not the current one has none and is not done. Session only.
-- ----------------------------------------------------------------------------

local function Money()
    if not _G.GetMoney then return nil end
    local ok, copper = pcall(_G.GetMoney)
    if ok and type(copper) == "number" then return copper end
    return nil
end

function Engine:StepBaseline(step, active, create)
    active = active or self.active
    if not (active and step and step.stepId and active.route) then return nil end
    active.baselines = active.baselines or {}
    local baseline = active.baselines[step.stepId]
    if baseline or not create then return baseline end
    if active.route.steps[active.index] ~= step then return nil end
    baseline = {money = Money(), merchant = false, repair = false}
    active.baselines[step.stepId] = baseline
    return baseline
end

-- A vendor's window opened: the current step has seen one (and one that repairs)
function Engine:OnMerchantShown()
    local active = self.active
    if not (active and active.route) then return end
    local step = active.route.steps[active.index]
    local baseline = step and self:StepBaseline(step, active, true)
    if not baseline then return end
    baseline.merchant = true
    if _G.CanMerchantRepair then
        local ok, can = pcall(_G.CanMerchantRepair)
        if ok and can then baseline.repair = true end
    end
end

function Eval.EvalMerchantVisited(cond, context)
    local baseline = Engine:StepBaseline(context and context.step, context and context.active, true)
    if not baseline then return false end
    return baseline.merchant == true
end

function Eval.EvalRepairVisited(cond, context)
    local baseline = Engine:StepBaseline(context and context.step, context and context.active, true)
    if not baseline then return false end
    return baseline.repair == true
end

function Eval.EvalMoneyGained(cond, context)
    local baseline = Engine:StepBaseline(context and context.step, context and context.active, true)
    if not baseline then return false end
    local now = Money()
    if not (now and baseline.money) then return nil end
    return now - baseline.money >= cond.copper
end

function Eval.EvalMoneySpent(cond, context)
    local baseline = Engine:StepBaseline(context and context.step, context and context.active, true)
    if not baseline then return false end
    local now = Money()
    if not (now and baseline.money) then return nil end
    return baseline.money - now >= cond.copper
end

-- Free slots in the backpack and the bags, not counting special bags (bagType 0 is a plain one)
function Eval.EvalFreeBagSlots(cond)
    local get = (C_Container and C_Container.GetContainerNumFreeSlots) or _G.GetContainerNumFreeSlots
    if not get then return nil end
    local free, answered = 0, false
    for bag = 0, (_G.NUM_BAG_SLOTS or 4) do
        local ok, slots, bagType = pcall(get, bag)
        if ok and type(slots) == "number" then
            answered = true
            if (bagType or 0) == 0 then free = free + slots end
        end
    end
    if not answered then return nil end
    return free >= cond.count
end

function Eval.EvalNotHasItem(cond)
    local has = Eval.EvalHasItem({itemId = cond.itemId, count = 1})
    if has == nil then return nil end
    return not has
end

function Eval.EvalManual(cond, context)
    local active = context and context.active or Engine.active
    local step = context and context.step
    if not (active and step) then return nil end
    return active.store:IsManuallyConfirmed(active.packageId, active.routeId,
        active.contentVersion, step.stepId)
end

-- Evaluate one condition. An unknown type cannot happen in a validated
-- package, but a package registered by a future build could carry one, so it
-- answers nil rather than erroring.
local function EvalCondition(cond, context)
    local def = Schema.CONDITION_TYPES[cond and cond.type]
    if not def then return nil end

    local fn = Eval[def.evaluator]
    if not fn then return nil end

    local ok, result = pcall(fn, cond, context)
    if not ok then return nil end
    if result == nil then return nil end
    return result and true or false
end
Engine.EvalCondition = EvalCondition

-- All of a list must hold. Returns true, false or nil:
--   false   at least one is provably not met
--   nil     none is provably unmet, but at least one could not be answered
--   true    every one holds
-- An empty list is true - "no conditions" means "nothing in the way".
local function EvalAll(list, context)
    if not list or #list == 0 then return true end

    local unknown = false
    for _, cond in ipairs(list) do
        local result = EvalCondition(cond, context)
        if result == false then return false end
        if result == nil then unknown = true end
    end

    if unknown then return nil end
    return true
end
Engine.EvalAll = EvalAll

-- ============================================================================
-- Step status
-- ============================================================================

-- The completion test for a step: its own completeWhen if it has one,
-- otherwise the default for its kind. Built once per step and cached on the
-- active route, because it is asked for on every quest log event.
local function CompletionFor(step)
    if step.completeWhen and #step.completeWhen > 0 then
        return step.completeWhen
    end

    local kind = step.kind
    if kind == "ACCEPT" then
        -- In the log now, or turned in already. The second half is what keeps
        -- a route from sending someone back to a giver for a quest they have
        -- long since finished.
        return {{type = "questInLog", questId = step.questId}}, {{type = "questTurnedIn", questId = step.questId}}
    elseif kind == "TURNIN" then
        return {{type = "questTurnedIn", questId = step.questId}}
    elseif kind == "OBJECTIVE" then
        if step.objective then
            return {{type = "questObjective", questId = step.questId, index = step.objective}}
        end
        return {{type = "questReady", questId = step.questId}}, {{type = "questTurnedIn", questId = step.questId}}
    elseif kind == "TRAVEL" then
        return {{type = "nearPoint"}}

    elseif kind == "BUY" or kind == "COLLECT" then
        return {{type = "hasItem", itemId = step.itemId, count = step.count or 1}}

    elseif kind == "EQUIP" then
        return {{type = "equipped", itemId = step.itemId}}

    elseif kind == "TRAIN" then
        return {{type = "spellKnown", spellId = step.spellId}}

    elseif kind == "SKILL" then
        return {{type = "skillLevel", skill = step.skill, level = step.skillLevel}}

    elseif kind == "BIND" then
        return {{type = "boundAt", value = step.bindLocation}}

    elseif kind == "GRIND" then
        return {{type = "level", min = step.level}}

    elseif kind == "ABANDON" then
        -- Out of the log. The alternative covers the player handing it in
        -- instead of dropping it: the route wanted it gone, and it is gone.
        return {{type = "questNotInLog", questId = step.questId}},
               {{type = "questTurnedIn", questId = step.questId}}

    elseif kind == "REPUTATION" then
        return {{type = "reputation", factionId = step.factionId, standing = step.standing}}
    end

    -- A guided manual kind, or one whose detection field the author left out.
    -- Validation refuses the second case, so in practice this is the first:
    -- NOTE, VENDOR, TRAINER, REPAIR, USE, TARGET, GOSSIP, FLIGHT, FLIGHTPATH,
    -- HEARTH, DEATHSKIP, DUNGEON.
    --
    -- VENDOR, TRAINER and HEARTH each have an optional field that turns them
    -- into something observable, because an author who has bothered to say
    -- WHICH item, spell or inn should not then have to confirm by hand.
    if kind == "VENDOR" and step.itemId then
        return {{type = "hasItem", itemId = step.itemId, count = step.count or 1}}
    elseif kind == "TRAINER" and step.spellId then
        return {{type = "spellKnown", spellId = step.spellId}}
    elseif kind == "HEARTH" and step.bindLocation then
        return {{type = "boundAt", value = step.bindLocation}}
    end

    return {{type = "manual"}}
end

local function CachedCompletion(active, step)
    local cache = active and active.completion
    if not cache then return CompletionFor(step) end

    local entry = cache[step.stepId]
    if not entry then
        local primary, alternative = CompletionFor(step)
        entry = {primary = primary, alternative = alternative}
        cache[step.stepId] = entry
    end
    return entry.primary, entry.alternative
end

-- ============================================================================
-- Steps the engine passes over by itself
-- ============================================================================
-- Two switches (Settings -> Routes), both off by default, both only ever about
-- a quest the player does NOT have:
--
--   skipOverleveled    the quest is grey for the player - the game's own band
--                      (the one the tracker and the map pins colour grey)
--   skipMissingPrereq  a quest it needs done first is not done, not in the
--                      log and not still to come in this route
--
-- Nothing is written down. A pass-over is worked out again every time, so
-- switching a setting off brings the steps back, and a step that cannot be
-- judged - no level, no database record, a completed flag the client will not
-- give - is not passed over: unknown is never done, and never skipped either.
-- The tracker counts them and /qm route skipped lists them.

local QUEST_STEP = {ACCEPT = true, OBJECTIVE = true, TURNIN = true}

-- The database's record of a quest, nil where it has none.
local function QuestRecord(questId)
    local DB = QM.DB
    local data = DB and DB.questData
    return data and data[questId] or nil
end

-- The quest's level: the game's answer first, the database's where the game
-- has none (it knows the levels of the quests it holds). nil = unknown, which
-- also covers the -1 of a quest that scales.
local function QuestLevelOf(questId)
    if C_QuestLog and C_QuestLog.GetQuestDifficultyLevel then
        local ok, level = pcall(C_QuestLog.GetQuestDifficultyLevel, questId)
        if ok and type(level) == "number" and level > 0 then return level end
    end
    local record = QuestRecord(questId)
    local keys = QM.DB and QM.DB.questKeys
    local level = record and keys and record[keys.questLevel]
    if type(level) == "number" and level > 0 then return level end
    return nil
end

-- Grey, as QM:GetQuestDifficultyColor draws it: more than the green range
-- below the player. true / false / nil (no level to compare).
local function IsGrey(level)
    local player = UnitLevel and UnitLevel("player")
    if type(player) ~= "number" or player <= 0 or type(level) ~= "number" then return nil end
    local range = QM.QL and QM.QL.GetQuestGreenRange and QM.QL.GetQuestGreenRange()
    if type(range) ~= "number" then range = 8 end
    return (level - player) < -range
end
Engine.IsGrey = IsGrey
Engine.QuestLevelOf = QuestLevelOf

-- questId -> the indices of this route's quest steps, built once per route.
local function QuestSteps(active)
    if active.questSteps then return active.questSteps end
    local map = {}
    for index, step in ipairs(active.route.steps) do
        local questId = step.questId
        if QUEST_STEP[step.kind] and type(questId) == "number" then
            local list = map[questId]
            if not list then list = {}; map[questId] = list end
            list[#list + 1] = index
        end
    end
    active.questSteps = map
    return map
end

-- quest -> the route's quests that name it as a prerequisite, built once.
local function Dependents(active)
    if active.dependents then return active.dependents end
    local map = {}
    active.dependents = map
    if not QM.PrerequisiteStatus then return map end
    for questId in pairs(QuestSteps(active)) do
        local _, ids = QM:PrerequisiteStatus(QuestRecord(questId), function() return false end)
        for _, pre in ipairs(ids) do
            local list = map[pre]
            if not list then list = {}; map[pre] = list end
            list[#list + 1] = questId
        end
    end
    return map
end

-- A grey quest is still worth taking when a quest the route wants leads from
-- it: skipping the first would lock the second out.
local function LeadsToWantedQuest(active, questId)
    for _, other in ipairs(Dependents(active)[questId] or {}) do
        if IsGrey(QuestLevelOf(other)) ~= true
            and Eval.EvalQuestTurnedIn({questId = other}, nil) ~= true then
            return true
        end
    end
    return false
end

-- Can the player still get this prerequisite: it is in the log, or a step of
-- this route for it is where the player is or ahead.
local function Obtainable(active, questId)
    if QM.activeQuests and QM.activeQuests[questId] then return true end
    for _, index in ipairs(QuestSteps(active)[questId] or {}) do
        if index >= active.index then return true end
    end
    return false
end

local function MissingPrerequisite(active, questId)
    if not QM.PrerequisiteStatus then return false end
    local record = QuestRecord(questId)
    if not record then return false end

    local status, missing, mode = QM:PrerequisiteStatus(record, function(id)
        return Eval.EvalQuestTurnedIn({questId = id}, nil)
    end)
    if status ~= "missing" then return false end

    if mode == "any" then
        -- One of them is enough, so the quest is out of reach only when
        -- none of the alternatives can still happen
        for _, id in ipairs(missing) do
            if Obtainable(active, id) then return false end
        end
        return true
    end
    for _, id in ipairs(missing) do
        if not Obtainable(active, id) then return true end
    end
    return false
end

-- Why this step is passed over, or nil. "overlevel" or "prerequisite".
function Engine:AutoSkipReason(step, active)
    local settings = Settings()
    if not (settings.skipOverleveled or settings.skipMissingPrereq) then return nil end
    if not QUEST_STEP[step.kind] then return nil end

    local questId = step.questId
    if type(questId) ~= "number" then return nil end

    -- The author's own completion test stands, and so does a repeatable quest
    if step.completeWhen and #step.completeWhen > 0 then return nil end
    if step.repeatable then return nil end

    -- What the player holds is only known once the log has been read; a quest
    -- the player has is never passed over, and neither is one handed in (that
    -- step is simply done) or one the client cannot say anything about
    if not (QM.activeQuests and QM._routesLogScanned) then return nil end
    if QM.activeQuests[questId] then return nil end
    if Eval.EvalQuestTurnedIn({questId = questId}, {step = step, active = active}) ~= false then
        return nil
    end

    if settings.skipOverleveled
        and IsGrey(QuestLevelOf(questId)) == true
        and not LeadsToWantedQuest(active, questId) then
        return "overlevel"
    end

    if settings.skipMissingPrereq and MissingPrerequisite(active, questId) then
        return "prerequisite"
    end

    return nil
end

-- The steps passed over by themselves in this session: {stepId, reason, index}
function Engine:PassedSteps()
    local active = self.active
    return active and active.passed or {}
end

-- ============================================================================
-- Quests the route is done with
-- ============================================================================

-- Quests in the log the playing route has no more use for, for the player to
-- abandon - the engine never does that itself.
--   "failed"  the game says the quest failed: it has to be abandoned and taken
--             again, whatever the route says
--   "behind"  the route has steps for it and every one is behind the player
-- A quest that can be handed in is never listed, and neither is one the route
-- does not mention at all: the route cannot know what that quest is for.
-- Returns {questId, title, level, reason}, failed first, then by title.
function Engine:OrphanedQuests()
    local active = self.active
    local out = {}
    if not (active and QM.activeQuests) then return out end

    local steps = QuestSteps(active)

    for questId, quest in pairs(QM.activeQuests) do
        local state = QM.GetQuestState and QM:GetQuestState(questId) or "active"
        local reason

        if state == "failed" then
            reason = "failed"
        elseif state ~= "ready" then
            local list = steps[questId]
            if list then
                local ahead = false
                for _, index in ipairs(list) do
                    if index >= active.index then ahead = true break end
                end
                if not ahead then reason = "behind" end
            end
        end

        if reason then
            out[#out + 1] = {questId = questId, title = quest.title,
                level = quest.level, reason = reason}
        end
    end

    table.sort(out, function(a, b)
        if a.reason ~= b.reason then return a.reason == "failed" end
        local at, bt = tostring(a.title or a.questId), tostring(b.title or b.questId)
        if at ~= bt then return at < bt end
        return a.questId < b.questId
    end)
    return out
end

-- What state is this step in, right now?
--
-- Order matters: a recorded decision (done, skipped) outranks anything we
-- could compute, because it is what the player already settled. A manual
-- confirmation is checked next. Only then do the conditions get asked.
function Engine:EvaluateStep(step, context)
    if not step then return STATUS.UNKNOWN end

    -- CurrentStep returns the step and its index, so EvaluateStep(CurrentStep())
    -- hands the index in as the context. That reads correctly and is wrong, so
    -- anything that is not a context is treated as none rather than indexed.
    if type(context) ~= "table" then context = {} end
    local active = context.active or self.active
    if not active then return STATUS.UNKNOWN end

    context.active = active
    context.step = step
    context.depth = context.depth or 0

    local recorded = active.store:GetStepStatus(active.packageId, active.routeId,
        active.contentVersion, step.stepId)
    if recorded == STATUS.DONE then return STATUS.DONE end
    if recorded == STATUS.SKIPPED then return STATUS.SKIPPED end

    -- Passed over by one of the switches: computed, not recorded
    local reason = self:AutoSkipReason(step, active)
    if reason then
        active.autoSkipped = active.autoSkipped or {}
        active.autoSkipped[step.stepId] = reason
        return STATUS.SKIPPED
    elseif active.autoSkipped then
        active.autoSkipped[step.stepId] = nil
    end

    -- Requirements first. A step whose requirement is provably unmet is
    -- blocked - not done, not skipped: it is shown, greyed, with the reason.
    local requires = EvalAll(step.requires, context)
    if requires == false then return STATUS.BLOCKED end

    local primary, alternative = CachedCompletion(active, step)

    local complete = EvalAll(primary, context)
    if complete == true then return STATUS.DONE end

    -- Some steps have a second way to be finished: a quest that was already
    -- turned in satisfies its own ACCEPT step, so a returning character is not
    -- sent back to the giver. The alternative can only ever add a yes. A "no"
    -- from it says nothing about the primary test - the two ask different
    -- questions - so it must not be allowed to turn the primary's "we could
    -- not tell" into "not done yet".
    if alternative and EvalAll(alternative, context) == true then
        return STATUS.DONE
    end

    if complete == nil then return STATUS.UNKNOWN end

    -- Not complete, and we could tell. If the requirement itself was unknown,
    -- say so rather than claiming the step is ready to work on.
    if requires == nil then return STATUS.UNKNOWN end
    return STATUS.PENDING
end

-- A step counts as behind us when it is done or skipped. Unknown and blocked
-- do NOT: unknown means we could not tell, and walking past a step we could
-- not evaluate is exactly the failure this engine is built to avoid. Blocked
-- steps are passed over only when they are optional, because a blocked
-- mandatory step is where the route genuinely stops.
local function IsBehindUs(status, step)
    if status == STATUS.DONE or status == STATUS.SKIPPED then return true end
    if status == STATUS.BLOCKED and step and step.optional then return true end
    return false
end

-- ============================================================================
-- Branching
-- ============================================================================
-- A branch is a jump to another step of the same route when a typed condition
-- holds. Validation has already proved the target exists, so this cannot send
-- the player nowhere. An unknown condition never takes a branch: staying on
-- the written path is the conservative answer.

local function BranchTarget(active, step)
    if not step.branch then return nil end

    for _, branch in ipairs(step.branch) do
        if EvalAll(branch.when, {active = active, step = step}) == true then
            local index = active.indexById and active.indexById[branch.target]
            if index then return index, branch.target end
        end
    end
    return nil
end

-- ============================================================================
-- Walking the route
-- ============================================================================

-- Move the pointer forward over everything that is behind us, taking any
-- branch that applies. Returns true when the current step changed.
--
-- Bounded by the number of steps: a branch that jumps backwards cannot spin
-- here forever, it just stops being followed once every step has been visited
-- once in this pass.
function Engine:Advance()
    local active = self.active
    if not active then return false end

    local steps = active.route.steps
    local before = active.index
    local visited = {}
    local newlyPassed = 0
    local finished = {}   -- steps finished in this pass (RestedXP's "announce step completion")

    while true do
        local index = active.index
        local step = steps[index]
        if not step then break end

        if visited[index] then
            -- A branch sent us somewhere we have already been in this pass.
            -- Stop rather than loop; the route is playable, just circular.
            break
        end
        visited[index] = true

        local status = self:EvaluateStep(step)
        active.status[step.stepId] = status

        -- A step one of the switches passed over: remembered for this
        -- session (not saved) so the player can see what was left out
        local why = status == STATUS.SKIPPED and active.autoSkipped
            and active.autoSkipped[step.stepId] or nil
        if why then
            active.passed = active.passed or {}
            active.passedIds = active.passedIds or {}
            if not active.passedIds[step.stepId] then
                active.passedIds[step.stepId] = true
                active.passed[#active.passed + 1] = {stepId = step.stepId, reason = why, index = index}
                newlyPassed = newlyPassed + 1
            end
        end

        if IsBehindUs(status, step) then
            -- Write it down, once. A step can be finished in two ways: the
            -- position ticker notices it (OnStepFinished records it), or the
            -- conditions simply say so while walking past it here. Only the
            -- first used to be recorded, which left the second kind
            -- un-persisted - and three things then quietly went wrong: the
            -- progress counts under-reported, and, worse, a content update
            -- carried over only the recorded steps, so everything the player
            -- had finished this way was silently dropped on the way to the
            -- new version.
            --
            -- Only DONE is recorded. SKIPPED was written when the player
            -- chose it, and a BLOCKED optional step is being stepped over,
            -- not finished - calling that "done" would be a lie that survives
            -- into the next version.
            if status == STATUS.DONE then
                active.store:SetStepStatus(active.packageId, active.routeId,
                    active.contentVersion, step.stepId, STATUS.DONE)
                finished[#finished + 1] = step
            end

            local target = BranchTarget(active, step)
            active.index = target or (index + 1)
        else
            break
        end
    end

    if active.index > #steps then
        active.index = #steps + 1
    end

    -- Settings > Routes: the group hears what was finished - one line per pass
    if #finished > 0 and not active.preview then self:AnnounceSteps(finished) end

    -- One line per pass, not one per step: a chain of grey quests would
    -- otherwise fill the chat. A test run stays quiet.
    if newlyPassed > 0 and not active.preview then
        print(string.format("%s %s", L["MSG_PREFIX"],
            string.format(L["ROUTE_PASSED_OVER"], newlyPassed)))
    end

    if active.index ~= before then
        active.store:SetIndex(active.packageId, active.routeId, active.contentVersion, active.index)
        return true
    end
    return false
end

function Engine:CurrentStep()
    local active = self.active
    if not active then return nil end
    return active.route.steps[active.index], active.index
end

-- The steps the tracker shows: the current one and the next few that are not
-- already behind us. Evaluated on demand, never in a loop over the whole route.
function Engine:UpcomingSteps(count)
    local active = self.active
    if not active then return {} end

    count = math.max(1, math.min(count or 4, LOOKAHEAD))
    local steps = active.route.steps
    local out = {}

    local index = active.index
    while index <= #steps and #out < count do
        local step = steps[index]
        local status = active.status[step.stepId]
        if status == nil then
            status = self:EvaluateStep(step)
            active.status[step.stepId] = status
        end
        if not IsBehindUs(status, step) then
            out[#out + 1] = {step = step, index = index, status = status}
        end
        index = index + 1
    end

    return out
end

function Engine:IsFinished()
    local active = self.active
    return active ~= nil and active.index > #active.route.steps
end

-- ============================================================================
-- The position ticker
-- ============================================================================
-- It exists only while the current step is actually waiting on a position, and
-- it is torn down the moment that stops being true. A paused or stopped route
-- has no ticker at all.

local function StepWatchesPosition(active, step)
    if not step then return false end
    if step.kind == "TRAVEL" then return true end

    local primary, alternative = CachedCompletion(active, step)
    for _, list in ipairs({primary, alternative}) do
        if list then
            for _, cond in ipairs(list) do
                if cond.type == "nearPoint" or cond.type == "onMap" then return true end
            end
        end
    end
    for _, cond in ipairs(step.requires or {}) do
        if cond.type == "nearPoint" or cond.type == "onMap" then return true end
    end
    return false
end

function Engine:StopPositionWatch()
    if positionTicker then
        if positionTicker.Cancel then pcall(positionTicker.Cancel, positionTicker) end
        positionTicker = nil
    end
end

function Engine:UpdatePositionWatch()
    local active = self.active
    local step = active and not active.paused and self:CurrentStep() or nil

    if not (step and StepWatchesPosition(active, step)) then
        self:StopPositionWatch()
        return
    end

    if positionTicker then return end
    if not (C_Timer and C_Timer.NewTicker) then return end

    positionTicker = C_Timer.NewTicker(POSITION_INTERVAL, function()
        local current = Engine.active
        if not current or current.paused then
            Engine:StopPositionWatch()
            return
        end

        local watched = Engine:CurrentStep()
        if not (watched and StepWatchesPosition(current, watched)) then
            Engine:StopPositionWatch()
            return
        end

        -- One step, not the route. This is the whole reason the ticker is
        -- affordable at all.
        local status = Engine:EvaluateStep(watched)
        current.status[watched.stepId] = status

        if IsBehindUs(status, watched) then
            Engine:OnStepFinished(watched)
        end
    end)
end

-- ============================================================================
-- Reacting to the game
-- ============================================================================

-- Re-evaluate the current step and move on if it is done. Cheap: it looks at
-- the current step and, if that one moved, at the ones after it.
function Engine:Evaluate()
    local active = self.active
    if not active or active.paused then return false end

    local step = self:CurrentStep()
    if step then
        active.status[step.stepId] = self:EvaluateStep(step)
    end

    local moved = self:Advance()
    self:UpdatePositionWatch()

    if moved then
        self:OnCurrentChanged()
    end
    return moved
end

-- Collapse a burst of events into one evaluation.
function Engine:ScheduleEvaluate()
    if not self.active or self.active.paused then return end
    if pendingEvaluate then return end

    if not (C_Timer and C_Timer.After) then
        self:Evaluate()
        return
    end

    pendingEvaluate = true
    C_Timer.After(EVENT_THROTTLE, function()
        pendingEvaluate = false
        Engine:Evaluate()
        Engine:Refresh()
    end)
end

function Engine:OnQuestLogChanged()
    QM._routesLogScanned = true
    if not self.active then return end
    -- Anything a quest log event could have changed is recomputed from the
    -- quest log, so the cached per-step answers are stale by definition.
    wipe(self.active.status)
    self:ScheduleEvaluate()
end

-- A turn-in actually happening is the only reliable proof for a repeatable
-- quest, whose completed flag is cleared again afterwards.
function Engine:OnQuestTurnedIn(questId)
    local active = self.active
    if not active or not questId then return end

    active.turnedIn[questId] = true
    wipe(active.status)
    self:ScheduleEvaluate()
end

-- A quest left the log. That is either a turn-in - which QUEST_TURNED_IN has
-- already told us about - or the player abandoned it.
--
-- Abandoning matters because accepting a quest records its ACCEPT step as
-- done, permanently. Without this, abandoning would leave that record in
-- place and strand the player on an objective step for a quest they no longer
-- have: the objective can never finish, and the accept step that would send
-- them back to the giver is behind them and marked done.
--
-- So the recorded answers for that quest's steps are cleared and the route is
-- walked back to whichever of them comes first. Only steps of this quest, and
-- only the ones the game decides - a step the player skipped or confirmed by
-- hand was their decision, and abandoning a quest does not undo a decision.
function Engine:OnQuestRemoved(questId)
    local active = self.active
    if not active or not questId then return end

    -- Turned in, not abandoned. Nothing to undo.
    if active.turnedIn[questId] then return end

    -- The client may also still report it as completed, which is the same
    -- case arriving a different way.
    if Eval.EvalQuestTurnedIn({questId = questId}, nil) == true then return end

    local earliest = nil

    for index, step in ipairs(active.route.steps) do
        if step.questId == questId
            and (step.kind == "ACCEPT" or step.kind == "OBJECTIVE") then

            -- Leave the player's own decisions alone.
            local manual = active.store:IsManuallyConfirmed(active.packageId,
                active.routeId, active.contentVersion, step.stepId)
            local recorded = active.store:GetStepStatus(active.packageId,
                active.routeId, active.contentVersion, step.stepId)

            if recorded == STATUS.DONE and not manual then
                active.store:SetStepStatus(active.packageId, active.routeId,
                    active.contentVersion, step.stepId, nil)
                if not earliest or index < earliest then earliest = index end
            end
        end
    end

    if not earliest then return end

    wipe(active.status)

    -- Step back onto the first step that is no longer answered, but never
    -- forward: if the player is already behind it, they stay where they are.
    if earliest < active.index then
        active.index = earliest
        active.store:SetIndex(active.packageId, active.routeId,
            active.contentVersion, earliest)
    end

    self:ScheduleEvaluate()
    self:UpdatePositionWatch()
    self:OnCurrentChanged()
end

function Engine:OnZoneChanged()
    if not self.active then return end
    self:UpdatePositionWatch()
    self:ScheduleEvaluate()
end

-- Levelling changes what `level` conditions answer, and it is the only thing
-- that does so without a quest log event. The cached per-step answers are
-- dropped so the lookahead rows re-colour too, not just the current step.
--
-- Item conditions (`hasItem`) are deliberately NOT watched: bag updates fire
-- constantly and re-evaluating on each one would be exactly the kind of
-- always-on work this engine avoids. They are re-checked on the next quest,
-- zone or level event, which in practice is the next thing that happens.
function Engine:OnLevelChanged()
    if not self.active then return end
    wipe(self.active.status)
    self:ScheduleEvaluate()
end

-- ============================================================================
-- The rest of the world
-- ============================================================================
-- The self-detecting step kinds read the bags, the equipment, the spellbook,
-- the skill list, reputation, the bind point and money. None of those changes
-- fire a quest log event, so without this a Buy step would sit there after the
-- items were bought until the next time the quest log happened to update.
--
-- Registered defensively: an event name the client does not know is an error
-- at registration, not a silent no-op - another addon on the WoW Forever beta
-- crashed exactly that way on LEARNED_SPELL_IN_TAB. SPELLS_CHANGED is used for
-- the spellbook instead, because it exists on every client this addon runs on.
local WORLD_EVENTS = {
    "BAG_UPDATE_DELAYED",       -- BUY, COLLECT, VENDOR with an item, hasItem
    "PLAYER_EQUIPMENT_CHANGED", -- EQUIP, equipped
    "SPELLS_CHANGED",           -- TRAIN, TRAINER with a spell, spellKnown
    "SKILL_LINES_CHANGED",      -- SKILL, skillLevel
    "UPDATE_FACTION",           -- REPUTATION, reputation
    "HEARTHSTONE_BOUND",        -- BIND, HEARTH with an inn, boundAt
    "PLAYER_MONEY",             -- money, moneyGained, moneySpent
    "MERCHANT_SHOW",            -- merchantVisited, repairVisited
}

Engine.registeredWorldEvents = {}

-- Any of them: drop the cached answers and re-check, collapsed into one pass.
-- With no route active this returns before doing anything, which is what keeps
-- a frequent event like BAG_UPDATE_DELAYED free when routes are not in use.
function Engine:OnWorldChanged()
    if not self.active or self.active.paused then return end
    wipe(self.active.status)
    self:ScheduleEvaluate()
end

function Engine:InitializeWorldEvents()
    if self.worldFrame or type(CreateFrame) ~= "function" then return end

    local frame = CreateFrame("Frame")
    for _, event in ipairs(WORLD_EVENTS) do
        if pcall(frame.RegisterEvent, frame, event) then
            self.registeredWorldEvents[#self.registeredWorldEvents + 1] = event
        end
    end
    frame:SetScript("OnEvent", function(_, event)
        if event == "MERCHANT_SHOW" then Engine:OnMerchantShown() end
        Engine:OnWorldChanged()
    end)
    self.worldFrame = frame
end

-- QUEST_ACCEPTED is proof that an accept step is done, without waiting for
-- the quest log scan to list the quest. A moment later, so the other quest
-- events have run; anything else just has the route look again.
Engine.ACCEPT_EVENT_DELAY = 0.1
function Engine:OnQuestAccepted(questId)
    if not (self.active and type(questId) == "number") then return end
    local function Check()
        local active = self.active
        if not active then return end
        local step = self:CurrentStep()
        if step and step.kind == "ACCEPT" and tonumber(step.questId) == questId then
            self:OnStepFinished(step)
        else
            self:ScheduleEvaluate()
        end
    end
    if C_Timer and C_Timer.After then C_Timer.After(self.ACCEPT_EVENT_DELAY, Check) else Check() end
end

-- RestedXP's "announce step completion": a finished step of the route told to the group, one line
-- for all that one look finished ("3 steps done, the last: ..."), at most one line every few seconds
Engine.ANNOUNCE_GAP = 5
function Engine:AnnounceSteps(finished)
    if not Settings().announceSteps or not QM.AnnounceToChannel then return false end
    if not (IsInGroup and IsInGroup()) then return false end
    local now = GetTime and GetTime() or 0
    if self.lastStepAnnounce and now - self.lastStepAnnounce < self.ANNOUNCE_GAP then return false end
    local last = finished[#finished]
    -- plain words: the chat refuses colour codes and pictures that are not links
    local label = tostring(self:StepLabel(last) or "")
        :gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
    if label == "" then return false end
    local text = #finished > 1 and string.format(L["ROUTE_STEPS_DONE_ANNOUNCE"], #finished, label)
        or string.format(L["ROUTE_STEP_DONE_ANNOUNCE"], label)
    self.lastStepAnnounce = now
    return QM:AnnounceToChannel("QuestMaster: " .. text, "PARTY")
end

function Engine:OnStepFinished(step)
    local active = self.active
    if not active then return end

    -- Record it, so the answer survives a reload and does not have to be
    -- recomputed from a client that may not be able to answer next time.
    active.store:SetStepStatus(active.packageId, active.routeId, active.contentVersion,
        step.stepId, STATUS.DONE)

    self:Advance()
    self:UpdatePositionWatch()
    self:OnCurrentChanged()
end

function Engine:OnCurrentChanged()
    local active = self.active
    if not active then return end

    if Settings().autoWaypoint ~= false then
        self:SetWaypointToCurrent(true)
    end

    if self:IsFinished() and not active.announcedFinish then
        active.announcedFinish = true
        print(string.format("%s %s", L["MSG_PREFIX"],
            string.format(L["ROUTE_FINISHED"], active.route.name or active.routeId)))
    end

    self:Refresh()
end

-- Redraw whatever shows the route. The tracker owns its own drawing; this only
-- asks for it.
function Engine:Refresh()
    if QM.UpdateTracker then
        pcall(QM.UpdateTracker, QM)
    end
end

-- ============================================================================
-- Waypoint
-- ============================================================================

function Engine:SetWaypointToCurrent(silent)
    local step, index = self:CurrentStep()
    if not step then return false end

    -- A step with no point of its own borrows the nearest thing QuestMaster
    -- already knows about its quest, so a quest step still gets an arrow even
    -- when the author did not write coordinates.
    local map, x, y = step.map, step.x, step.y

    if not (map and x and y) and step.questId then
        local location
        if step.kind == "TURNIN" and QM.GetQuestTurnInLocation then
            location = QM:GetQuestTurnInLocation(step.questId)
        elseif step.kind == "ACCEPT" then
            -- Where the quest is picked up. It asked for the quest's objectives
            -- - which a quest not yet in the log does not have - and the step
            -- got no arrow (found by SushiCode, QuestMasterCompanion).
            location = self:AcceptLocation(step.questId)
        end
        if not location and step.kind ~= "ACCEPT" and QM.GetQuestObjectiveLocationsFixed then
            local all = QM:GetQuestObjectiveLocationsFixed(step.questId)
            local list = all and (all[step.objective or 1] or all[1])
            location = list and list[1]
        end
        if not location and step.kind == "ACCEPT" and QM.GetQuestObjectiveLocationsFixed then
            -- Nothing known about where it starts: as before, what is known of the quest
            local all = QM:GetQuestObjectiveLocationsFixed(step.questId)
            local list = all and (all[step.objective or 1] or all[1])
            location = list and list[1]
        end
        if location and location.mapId then
            -- These are already the 0-1 values the waypoint wants.
            local ok = QM:SetWaypoint(step.questId, step.objective or 0,
                location.x, location.y, location.mapId, self:StepLabel(step), true)
            self:TagRouteWaypoint(step, ok)
            return ok
        end
        -- Nowhere to point: the last step's arrow does not stay as if it still led
        self:DropStaleRouteWaypoint(step)
        return false
    end

    if not (map and x and y) then
        self:DropStaleRouteWaypoint(step)
        return false
    end
    if not QM.SetWaypoint then return false end

    local ok = QM:SetWaypoint(step.questId, step.objective or 0,
        x / 100, y / 100, map, self:StepLabel(step), true)
    self:TagRouteWaypoint(step, ok)

    if ok and not silent then
        print(string.format("%s %s", L["MSG_PREFIX"], self:StepLabel(step)))
    end
    return ok
end

-- Where a quest can be picked up: the place on the player's map, else the
-- nearest. A follow-up quest that only appeared with the last hand-in may not
-- be known yet: Discovery is asked once for this map and its quest lines.
local ACCEPT_ASK_INTERVAL = 2
local acceptAsked = {}
function Engine:AcceptLocation(questId)
    if not QM.GetQuestStartLocations then return nil end
    local starts = QM:GetQuestStartLocations(questId)
    if not (type(starts) == "table" and #starts > 0) and QM.Discovery and QM.GetPlayerPosition then
        local now = GetTime and GetTime() or 0
        if not acceptAsked[questId] or now - acceptAsked[questId] >= ACCEPT_ASK_INTERVAL then
            acceptAsked[questId] = now
            local mapId = select(3, QM:GetPlayerPosition())
            if mapId then
                if QM.Discovery.ScanMap then pcall(QM.Discovery.ScanMap, QM.Discovery, mapId, true) end
                if QM.Discovery.ScanQuestLines then pcall(QM.Discovery.ScanQuestLines, QM.Discovery, mapId, true) end
                if QM.InvalidateQuestLocationCache then QM:InvalidateQuestLocationCache(questId) end
                starts = QM:GetQuestStartLocations(questId)
            end
        end
    end
    if not (type(starts) == "table" and #starts > 0) then return nil end
    local playerMap = QM.GetPlayerPosition and select(3, QM:GetPlayerPosition())
    local best, bestDist, bestHere
    for _, loc in ipairs(starts) do
        if loc.mapId and loc.x and loc.y then
            local here = playerMap ~= nil and loc.mapId == playerMap
            local dist = QM.GetDistanceToPoint and QM:GetDistanceToPoint(loc.x, loc.y, loc.mapId) or math.huge
            if not best or (here and not bestHere) or (here == bestHere and dist < bestDist) then
                best, bestDist, bestHere = loc, dist, here
            end
        end
    end
    return best
end

-- The waypoint belongs to this route step: the arrow keeps it while the
-- route plays (QM:ManualWaypointHolds)
function Engine:TagRouteWaypoint(step, ok)
    if ok and QM.currentWaypoint then
        QM.currentWaypoint.fromRoute = true
        QM.currentWaypoint.routeStepId = step.stepId
    end
end

-- A new step with no place of its own to point at: the arrow of the step
-- before is not left standing
function Engine:DropStaleRouteWaypoint(step)
    local wp = QM.currentWaypoint
    if wp and wp.fromRoute and wp.routeStepId ~= step.stepId and QM.ClearWaypoint then
        QM:ClearWaypoint()
    end
end

-- The one line that describes a step, used by the tracker, the arrow and chat.
function Engine:StepLabel(step)
    if not step then return "" end

    if step.text and step.text ~= "" then return step.text end

    local kindDef = Schema.STEP_KINDS[step.kind]
    local label = kindDef and L[kindDef.labelKey] or step.kind

    if step.questId then
        local title
        if QM.activeQuests and QM.activeQuests[step.questId] then
            title = QM.activeQuests[step.questId].title
        end
        if not title and QM.DB and QM.DB.GetQuest then
            local ok, quest = pcall(QM.DB.GetQuest, QM.DB, step.questId)
            if ok and quest then title = quest.name or quest.title end
        end
        return label .. ": " .. (title or ("#" .. step.questId))
    end

    return label
end

-- ============================================================================
-- Control
-- ============================================================================

-- Start (or resume) a route. Returns ok, error.
-- opts (all optional):
--   contentVersion  play this exact version rather than whatever is current.
--                   A route that is already playing stays on the version it
--                   started on when a newer one is imported (see Transfer).
--   store           where progress is read and written. Defaults to the real
--                   per-character store; a preview hands in a sandbox with the
--                   same interface, which is the whole of what makes a test run
--                   unable to touch a player's progress.
--   preview         true for a test run: nothing is remembered across a reload
--                   and the tracker labels it.
function Engine:Start(packageId, routeId, opts)
    opts = type(opts) == "table" and opts or {}

    local route, pkg = Library:GetRoute(packageId, routeId, opts.contentVersion)
    if not route then
        self.lastError = "no such route"
        return false, self.lastError
    end

    -- Switching routes stops the old one cleanly first, so its ticker and its
    -- waypoint do not outlive it.
    if self.active and (self.active.packageId ~= packageId or self.active.routeId ~= routeId
        or self.active.preview ~= (opts.preview == true)) then
        self:Stop(true)
    end

    local indexById, stepById = {}, {}
    for i, step in ipairs(route.steps) do
        indexById[step.stepId] = i
        stepById[step.stepId] = step
    end

    local store = opts.store or Progress

    self.active = {
        package = pkg,
        route = route,
        packageId = packageId,
        routeId = routeId,
        contentVersion = pkg.contentVersion,
        store = store,
        preview = opts.preview == true,
        index = store:GetIndex(packageId, routeId, pkg.contentVersion),
        indexById = indexById,
        stepById = stepById,
        status = {},
        completion = {},
        turnedIn = {},
        paused = false,
    }

    if self.active.index < 1 or self.active.index > #route.steps + 1 then
        self.active.index = 1
    end

    -- Remember it so the route comes back after a reload, in the same place and
    -- on the same content version. A preview is deliberately not remembered:
    -- it is a test run, and it must not be what greets someone at next login.
    local settings = Settings()
    if not self.active.preview then
        settings.activePackageId = packageId
        settings.activeRouteId = routeId
        settings.activeContentVersion = pkg.contentVersion
    end

    QM._routesLogScanned = QM._routesLogScanned or (QM.activeQuests and next(QM.activeQuests) ~= nil) or false

    self:Advance()
    self:UpdatePositionWatch()
    self:OnCurrentChanged()

    return true
end

function Engine:Pause()
    if not self.active or self.active.paused then return false end
    self.active.paused = true
    self:StopPositionWatch()
    self:Refresh()
    return true
end

function Engine:Resume()
    if not self.active or not self.active.paused then return false end
    self.active.paused = false
    wipe(self.active.status)
    self:Evaluate()
    self:Refresh()
    return true
end

function Engine:IsPaused()
    return self.active ~= nil and self.active.paused == true
end

-- Stop playing. Progress is kept - stopping is not resetting, and a route
-- picked up again next week resumes where it was.
function Engine:Stop(quiet)
    if not self.active then return false end

    self:StopPositionWatch()
    self.active = nil

    local settings = Settings()
    settings.activePackageId = nil
    settings.activeRouteId = nil
    settings.activeContentVersion = nil

    if not quiet then
        self:Refresh()
    end
    return true
end

function Engine:IsActive()
    return self.active ~= nil
end

-- ============================================================================
-- Step decisions the player makes
-- ============================================================================

-- Skip the current step. Optional steps and steps the player simply does not
-- want are the same action.
function Engine:SkipCurrent()
    local active = self.active
    if not active then return nil end

    local step = self:CurrentStep()
    if not step then return nil end

    active.store:SetStepStatus(active.packageId, active.routeId, active.contentVersion,
        step.stepId, STATUS.SKIPPED)
    active.status[step.stepId] = STATUS.SKIPPED
    active.lastDecision = {stepId = step.stepId, action = "skip"}

    self:Advance()
    self:UpdatePositionWatch()
    self:OnCurrentChanged()
    return step
end

-- Confirm a manual step by hand.
function Engine:ConfirmCurrent()
    local active = self.active
    if not active then return nil end

    local step = self:CurrentStep()
    if not step then return nil end

    active.store:SetManualConfirmed(active.packageId, active.routeId, active.contentVersion,
        step.stepId, true)
    active.status[step.stepId] = STATUS.DONE
    active.lastDecision = {stepId = step.stepId, action = "confirm"}

    self:Advance()
    self:UpdatePositionWatch()
    self:OnCurrentChanged()
    return step
end

-- Take back the last skip or confirmation, and step back onto it.
--
-- Only decisions the player made are undoable. A step the game finished is not
-- a decision and there is nothing to take back - the quest is still turned in.
function Engine:UndoLastDecision()
    local active = self.active
    if not active or not active.lastDecision then return nil end

    local decision = active.lastDecision
    local step = active.stepById[decision.stepId]
    if not step then
        active.lastDecision = nil
        return nil
    end

    if decision.action == "confirm" then
        active.store:SetManualConfirmed(active.packageId, active.routeId, active.contentVersion,
            decision.stepId, false)
    else
        active.store:SetStepStatus(active.packageId, active.routeId, active.contentVersion,
            decision.stepId, nil)
    end

    active.status[decision.stepId] = nil
    active.lastDecision = nil

    local index = active.indexById[decision.stepId]
    if index then
        active.index = index
        active.store:SetIndex(active.packageId, active.routeId, active.contentVersion, index)
    end

    -- Do not advance here: the point of an undo is to stand on that step again.
    self:UpdatePositionWatch()
    self:OnCurrentChanged()
    return step
end

function Engine:HasUndo()
    return self.active ~= nil and self.active.lastDecision ~= nil
end

-- Jump to a step by index, for the click handler in the tracker.
function Engine:GoTo(index)
    local active = self.active
    if not active then return false end

    index = math.max(1, math.min(math.floor(tonumber(index) or 1), #active.route.steps))
    active.index = index
    active.store:SetIndex(active.packageId, active.routeId, active.contentVersion, index)
    self:UpdatePositionWatch()
    self:OnCurrentChanged()
    return true
end

-- Start this content version over.
function Engine:ResetProgress()
    local active = self.active
    if not active then return false end

    active.store:Reset(active.packageId, active.routeId, active.contentVersion)
    wipe(active.status)
    active.turnedIn = {}
    active.lastDecision = nil
    active.announcedFinish = false
    active.passed, active.passedIds, active.autoSkipped = nil, nil, nil
    active.index = 1

    self:Advance()
    self:UpdatePositionWatch()
    self:OnCurrentChanged()
    return true
end

-- ============================================================================
-- Reporting
-- ============================================================================

function Engine:Summary()
    local active = self.active
    if not active then return nil end

    local summary = active.store:Summary(active.packageId, active.routeId,
        active.contentVersion, #active.route.steps)
    summary.name = active.route.name
    summary.packageName = active.package.name
    summary.paused = active.paused
    summary.index = active.index
    summary.finished = self:IsFinished()
    summary.synthetic = active.package.synthetic == true
    return summary
end

-- ============================================================================
-- Entry point
-- ============================================================================
-- Called from OnInitialize, after the database exists and before any frame is
-- drawn. Everything here is safe to run twice.

function QM:InitializeRoutes()
    -- Move both stores forward first. Both migrations are repeatable and
    -- neither deletes anything it merely fails to understand, so a client that
    -- died halfway through one simply finishes it here next time.
    local Progress = QM.Routes.Progress
    Routes.Library:Migrate()
    Progress:Migrate()

    -- Bag, equipment, spell, skill, faction, bind and money changes.
    Engine:InitializeWorldEvents()

    -- A test run stages the draft it is playing into the library under a
    -- scratch id. A session that ended during one - a crash, a disconnect,
    -- an alt-F4 - left that package sitting in the player's library looking
    -- like something they had imported. Clear it before anything reads the
    -- library, every session.
    if Routes.Preview then
        Routes.Preview:ClearScratch()
    end

    -- Resume whatever was playing. A route that cannot be resumed - the
    -- package was removed, or an update renamed the route - is dropped
    -- quietly: the addon has to keep working without it, which is the whole
    -- point of the route being optional.
    local settings = Settings()
    if settings.activePackageId and settings.activeRouteId then
        -- Resume on the version this character was actually playing, not on
        -- whichever version is newest. An update that arrived while they were
        -- logged out must not silently move them onto different steps; the
        -- Routes tab offers the update, and Transfer carries progress across.
        local ok = Engine:Start(settings.activePackageId, settings.activeRouteId,
            {contentVersion = settings.activeContentVersion})

        if not ok and settings.activeContentVersion then
            -- That exact version is no longer in the library. Fall back to
            -- whatever is there rather than dropping the route: progress is
            -- filed per version, so the player keeps both records either way.
            ok = Engine:Start(settings.activePackageId, settings.activeRouteId)
        end

        if not ok then
            settings.activePackageId = nil
            settings.activeRouteId = nil
            settings.activeContentVersion = nil
        end
    end
end

-- ============================================================================
-- Diagnostics
-- ============================================================================
-- /qm route status. Says what is loaded, what is playing and - the part that
-- matters on a client nobody has tested this on yet - which of the questions
-- the engine asks this client can actually answer.

function Engine:PrintStatus()
    local P = L["MSG_PREFIX"] .. " "

    Say("|cFFFFD700--- " .. L["ROUTE_LIBRARY"] .. " ---|r")
    local packages = Library:All()
    if #packages == 0 then
        Say(P .. L["ROUTE_LIBRARY_EMPTY"])
    end
    for _, entry in ipairs(packages) do
        Say(string.format("  %s%s|r  v%d  %s  |cFF888888%s|r",
            entry.package.synthetic and "|cFFFF8800" or "|cFFFFFFFF",
            entry.package.name or entry.packageId,
            entry.package.contentVersion or 0,
            entry.builtin and "|cFF888888(bundled)|r" or "",
            entry.packageId))
    end

    Say("|cFFFFD700--- " .. L["ROUTE_ACTIVE"] .. " ---|r")
    local summary = self:Summary()
    if not summary then
        Say(P .. L["ROUTE_NONE_ACTIVE"])
    else
        Say(string.format("  %s  %d/%d  %s", summary.name or "?",
            math.min(summary.index, summary.total), summary.total,
            summary.paused and "|cFF888888(" .. L["ROUTE_PAUSED"] .. ")|r" or ""))
        local step = self:CurrentStep()
        if step then
            Say(string.format("  %s: %s |cFF888888[%s]|r",
                L["ROUTE_CURRENT_STEP"], self:StepLabel(step),
                tostring(self:EvaluateStep(step))))
        end
    end

    -- Which conditions this client can answer at all. Every one of these is
    -- asked, not assumed: that is the difference between knowing a route works
    -- here and hoping it does.
    Say("|cFFFFD700--- " .. L["ROUTE_CLIENT_CHECKS"] .. " ---|r")
    local probes = {
        {"level", {type = "level", min = 1}},
        {"questInLog", {type = "questInLog", questId = 2}},
        {"questReady", {type = "questReady", questId = 2}},
        {"questTurnedIn", {type = "questTurnedIn", questId = 2}},
        {"questFailed", {type = "questFailed", questId = 2}},
        {"onMap", {type = "onMap", map = 1}},
        {"nearPoint", {type = "nearPoint", map = 1, x = 50, y = 50, radius = 10}},
        {"faction", {type = "faction", value = "Alliance"}},
        {"race", {type = "race", value = "Human"}},
        {"class", {type = "class", value = "WARRIOR"}},
        {"hasItem", {type = "hasItem", itemId = 6948}},
    }
    for _, probe in ipairs(probes) do
        local result = EvalCondition(probe[2], {active = self.active})
        local text, color
        if result == nil then
            text, color = L["ROUTE_CHECK_UNKNOWN"], "|cFF59A6F2"
        else
            text, color = L["ROUTE_CHECK_ANSWERS"], "|cFF55DD55"
        end
        Say(string.format("  %-16s %s%s|r", probe[1], color, text))
    end
end
