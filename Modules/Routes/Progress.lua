--[[
    QuestMaster Routes - Progress
    -----------------------------
    Where this character stands in each route.

    Three things are kept apart on purpose:

      the character   progress is per character, in QM.db.char. Two characters
                      walking the same route have nothing to do with each other.
      the route       keyed by packageId/routeId, so two routes out of the same
                      package never share a position.
      the content     keyed again by the package's contentVersion. When an
                      author publishes a revision, the old progress is not
                      rewritten, guessed at or thrown away - the new version
                      starts its own record, and going back to the old version
                      finds the old position intact.

    That last one is the reason this file exists rather than a field on the
    route. A step list that changed under a stored index is how a route resumes
    at the wrong step, and the stepIds it stores would otherwise have to be
    reconciled with a list that may have renamed, split or removed them. Filing
    by content version makes the question not come up.

    What is stored per step is a status, never a boolean. A skipped step and a
    step that was never reached are different, and both are different from a
    step that was confirmed by hand.
]]

local addonName, QM = ...

QM.Routes = QM.Routes or {}
local Routes = QM.Routes
local Schema = Routes.Schema

local Progress = {}
Routes.Progress = Progress

local STORE_VERSION = 1
local STATUS = Schema.STATUS

-- How many content versions of one route to keep. Enough that a player who
-- updates a package, dislikes the change and goes back still finds their place;
-- not so many that a package revised weekly for a year fills the file.
local KEEP_VERSIONS = 3

-- ============================================================================
-- Storage
-- ============================================================================

local function Store(create)
    if not (QM.db and QM.db.char) then return nil end

    local char = QM.db.char
    if type(char.routeProgress) ~= "table" then
        if not create then return nil end
        char.routeProgress = {version = STORE_VERSION, routes = {}}
    end

    local store = char.routeProgress
    if type(store.routes) ~= "table" then store.routes = {} end
    return store
end

-- Repeatable and conservative, like the library's. It never drops a record
-- because the package it belongs to is currently missing: a package can be
-- removed and imported again, and throwing the progress away in between would
-- punish exactly that.
function Progress:Migrate()
    local store = Store(false)
    if not store then return false, 0 end

    local touched = 0
    local version = tonumber(store.version) or 0

    if version < 1 then
        store.version = 1
        touched = touched + 1
    end

    for key, record in pairs(store.routes) do
        if type(record) ~= "table" or type(key) ~= "string" then
            store.routes[key] = nil
            touched = touched + 1
        else
            if type(record.versions) ~= "table" then
                record.versions = {}
                touched = touched + 1
            end
            -- A status that is not one of the four is a value from a build
            -- that is not this one. Reset it to unknown rather than trusting
            -- it: unknown makes the engine look again, which is always safe.
            for _, entry in pairs(record.versions) do
                if type(entry) == "table" and type(entry.steps) == "table" then
                    for stepId, status in pairs(entry.steps) do
                        if status ~= STATUS.DONE and status ~= STATUS.SKIPPED then
                            entry.steps[stepId] = nil
                            touched = touched + 1
                        end
                    end
                end
            end
        end
    end

    store.version = STORE_VERSION
    return true, touched
end

-- ============================================================================
-- Records
-- ============================================================================

-- The record for one route, and inside it the entry for one content version.
-- `create` decides whether a missing one is made or nil comes back.
local function Entry(packageId, routeId, contentVersion, create)
    local store = Store(create)
    if not store then return nil end

    local key = Schema.RouteKey(packageId, routeId)
    local record = store.routes[key]
    if not record then
        if not create then return nil end
        record = {versions = {}}
        store.routes[key] = record
    end

    local versionKey = tostring(contentVersion or 0)
    local entry = record.versions[versionKey]
    if not entry then
        if not create then return nil end
        entry = {
            contentVersion = contentVersion,
            steps = {},          -- stepId -> "done" | "skipped"
            manual = {},         -- stepId -> true, confirmations the player gave
            index = 1,           -- how far the engine had walked
            startedAt = time(),
            touchedAt = time(),
        }
        record.versions[versionKey] = entry

        -- Keep the file from growing without bound. The version currently
        -- being written is never a candidate, and the oldest goes first.
        local keys = {}
        for k in pairs(record.versions) do keys[#keys + 1] = k end
        if #keys > KEEP_VERSIONS then
            table.sort(keys, function(a, b)
                local ea, eb = record.versions[a], record.versions[b]
                return (ea.touchedAt or 0) < (eb.touchedAt or 0)
            end)
            for i = 1, #keys - KEEP_VERSIONS do
                if keys[i] ~= versionKey then
                    record.versions[keys[i]] = nil
                end
            end
        end
    end

    if create then entry.touchedAt = time() end
    return entry, record
end
Progress.Entry = Entry

-- ============================================================================
-- Reading and writing one step
-- ============================================================================

-- What the player has recorded for this step: "done", "skipped", or nil when
-- nothing has been recorded. nil is not "not done" - it is "we have not
-- written anything here", and the engine decides what that means by looking at
-- the step's own conditions.
function Progress:GetStepStatus(packageId, routeId, contentVersion, stepId)
    local entry = Entry(packageId, routeId, contentVersion, false)
    if not entry then return nil end
    return entry.steps[stepId]
end

function Progress:SetStepStatus(packageId, routeId, contentVersion, stepId, status)
    if status ~= nil and status ~= STATUS.DONE and status ~= STATUS.SKIPPED then
        -- Only the two decided states are ever stored. blocked and unknown are
        -- answers about right now, not facts about the past, so writing them
        -- down would freeze a momentary answer into a permanent one.
        return false
    end

    local entry = Entry(packageId, routeId, contentVersion, true)
    if not entry then return false end

    entry.steps[stepId] = status
    return true
end

-- A manual confirmation is recorded separately from the status, because the
-- two answer different questions: "did the player say they did this" and "is
-- this step finished". A step can be confirmed by hand and still be shown as
-- done by its conditions; taking the confirmation back must not erase the
-- other answer.
function Progress:IsManuallyConfirmed(packageId, routeId, contentVersion, stepId)
    local entry = Entry(packageId, routeId, contentVersion, false)
    if not entry then return false end
    return entry.manual[stepId] == true
end

function Progress:SetManualConfirmed(packageId, routeId, contentVersion, stepId, confirmed)
    local entry = Entry(packageId, routeId, contentVersion, true)
    if not entry then return false end

    entry.manual[stepId] = confirmed and true or nil
    if confirmed then
        entry.steps[stepId] = STATUS.DONE
    elseif entry.steps[stepId] == STATUS.DONE then
        -- Taking back a confirmation only clears a "done" that the
        -- confirmation itself produced. The engine re-evaluates from here.
        entry.steps[stepId] = nil
    end
    return true
end

-- ============================================================================
-- Route-level bookkeeping
-- ============================================================================

function Progress:GetIndex(packageId, routeId, contentVersion)
    local entry = Entry(packageId, routeId, contentVersion, false)
    return entry and entry.index or 1
end

function Progress:SetIndex(packageId, routeId, contentVersion, index)
    local entry = Entry(packageId, routeId, contentVersion, true)
    if not entry then return false end
    entry.index = math.max(1, math.floor(tonumber(index) or 1))
    return true
end

-- Counts for the settings list and the tracker header.
function Progress:Summary(packageId, routeId, contentVersion, totalSteps)
    local entry = Entry(packageId, routeId, contentVersion, false)
    if not entry then
        return {done = 0, skipped = 0, total = totalSteps or 0, index = 1, started = false}
    end

    local done, skipped = 0, 0
    for _, status in pairs(entry.steps) do
        if status == STATUS.DONE then done = done + 1
        elseif status == STATUS.SKIPPED then skipped = skipped + 1 end
    end

    return {
        done = done,
        skipped = skipped,
        total = totalSteps or 0,
        index = entry.index or 1,
        started = true,
        startedAt = entry.startedAt,
        touchedAt = entry.touchedAt,
    }
end

-- Start over on this content version. The other versions of the same route are
-- untouched - this resets one attempt, not the character's history.
function Progress:Reset(packageId, routeId, contentVersion)
    local store = Store(false)
    if not store then return false end

    local key = Schema.RouteKey(packageId, routeId)
    local record = store.routes[key]
    if not record then return false end

    record.versions[tostring(contentVersion or 0)] = nil
    return true
end

-- Remove every version of one route.
function Progress:Forget(packageId, routeId)
    local store = Store(false)
    if not store then return false end
    store.routes[Schema.RouteKey(packageId, routeId)] = nil
    return true
end

-- Which routes this character has any progress on, newest first. Used by the
-- settings list to show "continue" next to the route someone was last on.
function Progress:Started()
    local store = Store(false)
    if not store then return {} end

    local out = {}
    for key, record in pairs(store.routes) do
        local newest, newestVersion
        for versionKey, entry in pairs(record.versions or {}) do
            if type(entry) == "table" and (not newest or (entry.touchedAt or 0) > (newest.touchedAt or 0)) then
                newest, newestVersion = entry, tonumber(versionKey)
            end
        end
        if newest then
            local packageId, routeId = key:match("^(.-)/(.+)$")
            out[#out + 1] = {
                key = key,
                packageId = packageId,
                routeId = routeId,
                contentVersion = newestVersion,
                touchedAt = newest.touchedAt or 0,
                index = newest.index or 1,
            }
        end
    end

    table.sort(out, function(a, b) return a.touchedAt > b.touchedAt end)
    return out
end

-- ============================================================================
-- Carrying progress from one content version to the next
-- ============================================================================
-- When an author publishes a revision, progress is not moved automatically.
-- It is offered, and this is what the offer is built on.
--
-- Two rules, and the second is the one that matters.
--
--   1. Steps are matched by stepId, never by position. A list index means
--      nothing across an edit: inserting one step at the top would shift every
--      answer by one and mark the wrong steps done, silently, for everybody.
--
--   2. A matched stepId is only carried over when the step still MEANS the
--      same thing. An author can reuse an id for something else - deliberately
--      or by mistake - and "step s7 is done" is worthless if s7 used to be
--      "turn in Ragefire" and is now "buy bags". Kind, questId and objective
--      index must all agree; anything else is reported as a conflict and left
--      for the player to redo.
--
-- Returns a plan. Nothing is written until ApplyMigration is called with it,
-- so the preview a player is shown is exactly what will happen.

-- Does this step still mean what it meant? Text, coordinates and conditions
-- may change freely - an author fixing a coordinate or rewording a hint has
-- not changed what the step is - but what the step IS may not.
local function SameMeaning(a, b)
    if not (a and b) then return false end
    if a.kind ~= b.kind then return false end
    if a.questId ~= b.questId then return false end
    if a.objective ~= b.objective then return false end
    return true
end
Progress.SameMeaning = SameMeaning

-- Build the plan for moving progress from one version of a route to another.
--
--   fromVersion / toVersion   the two content versions
--   fromSteps  / toSteps      the two step lists
--
-- The plan lists what would carry over, what would be dropped and why.
function Progress:PlanMigration(packageId, routeId, fromVersion, toVersion, fromSteps, toSteps)
    local plan = {
        packageId = packageId,
        routeId = routeId,
        fromVersion = fromVersion,
        toVersion = toVersion,
        carried = {},     -- {stepId, status}
        conflicts = {},   -- {stepId, reason}
        index = 1,
        hasProgress = false,
    }

    local entry = Entry(packageId, routeId, fromVersion, false)
    if not entry then return plan end

    local fromById, toById = {}, {}
    for _, step in ipairs(fromSteps or {}) do fromById[step.stepId] = step end
    for _, step in ipairs(toSteps or {}) do toById[step.stepId] = step end

    for stepId, status in pairs(entry.steps) do
        if status == STATUS.DONE or status == STATUS.SKIPPED then
            plan.hasProgress = true

            local oldStep, newStep = fromById[stepId], toById[stepId]
            if not newStep then
                plan.conflicts[#plan.conflicts + 1] =
                    {stepId = stepId, reason = "removed", status = status}
            elseif not SameMeaning(oldStep, newStep) then
                plan.conflicts[#plan.conflicts + 1] =
                    {stepId = stepId, reason = "changed", status = status}
            else
                plan.carried[#plan.carried + 1] = {
                    stepId = stepId,
                    status = status,
                    manual = entry.manual[stepId] == true,
                }
            end
        end
    end

    -- Sort, so the same plan always reads the same way.
    table.sort(plan.carried, function(a, b) return a.stepId < b.stepId end)
    table.sort(plan.conflicts, function(a, b) return a.stepId < b.stepId end)

    -- Where to stand afterwards: the first step of the new list that is not
    -- being carried over as finished. Derived from the steps, not from the old
    -- index, for the same reason the matching is by id.
    local carriedIds = {}
    for _, item in ipairs(plan.carried) do carriedIds[item.stepId] = true end

    plan.index = 1
    for i, step in ipairs(toSteps or {}) do
        if not carriedIds[step.stepId] then
            plan.index = i
            break
        end
        plan.index = i + 1
    end

    return plan
end

-- Write a plan. Idempotent: applying the same plan twice is the same as once.
--
-- The old version's record is left untouched, so a player who dislikes the new
-- version can go back to the old one and find their place exactly as it was.
function Progress:ApplyMigration(plan)
    if type(plan) ~= "table" then return false end

    local target = Entry(plan.packageId, plan.routeId, plan.toVersion, true)
    if not target then return false end

    for _, item in ipairs(plan.carried or {}) do
        target.steps[item.stepId] = item.status
        if item.manual then
            target.manual[item.stepId] = true
        end
    end

    target.index = math.max(1, math.floor(tonumber(plan.index) or 1))
    target.migratedFrom = plan.fromVersion
    return true
end

-- Start the new version from scratch instead, leaving the old record alone.
-- Offered next to the migration, because "I would rather run it again" is a
-- legitimate answer to an update and must not require deleting anything.
function Progress:StartFresh(packageId, routeId, contentVersion)
    self:Reset(packageId, routeId, contentVersion)
    local entry = Entry(packageId, routeId, contentVersion, true)
    return entry ~= nil
end
