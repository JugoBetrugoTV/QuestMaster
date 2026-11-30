--[[
    QuestMaster Routes - Preview
    ----------------------------
    A test run: play a route exactly as a customer would, without any of it
    being remembered.

    An author has to be able to walk their own route before shipping it, and a
    customer has to be able to look at a route before committing to it. Neither
    should cost them their real progress, and neither should be a second,
    simplified renderer that can disagree with the real one - a preview that is
    not the real engine proves nothing.

    So the preview is the real engine, the real tracker block and the real
    waypoints, with exactly one thing swapped: where progress is read and
    written. The sandbox below has the same interface as Progress.lua and lives
    in memory. It is never written to the saved variables, so a test run cannot
    touch a player's progress even if the client crashes mid-run.

    Starting a preview puts the real route aside and brings it back afterwards,
    on the same content version and at the same step.
]]

local addonName, QM = ...
local L = QM.L

QM.Routes = QM.Routes or {}
local Routes = QM.Routes
local Schema = Routes.Schema
local Engine = Routes.Engine

local Preview = {}
Routes.Preview = Preview

local STATUS = Schema.STATUS

-- ============================================================================
-- The sandbox store
-- ============================================================================
-- Same shape as Progress.lua, in memory. Engine holds it as `active.store` and
-- does not know the difference, which is the point.

local Sandbox = {}
Sandbox.__index = Sandbox

local function NewSandbox()
    return setmetatable({records = {}}, Sandbox)
end
Preview.NewSandbox = NewSandbox

function Sandbox:Record(packageId, routeId, contentVersion, create)
    local key = Schema.RouteKey(packageId, routeId) .. "@" .. tostring(contentVersion)
    local record = self.records[key]
    if not record and create then
        record = {steps = {}, manual = {}, index = 1}
        self.records[key] = record
    end
    return record
end

function Sandbox:GetStepStatus(packageId, routeId, contentVersion, stepId)
    local record = self:Record(packageId, routeId, contentVersion, false)
    return record and record.steps[stepId] or nil
end

function Sandbox:SetStepStatus(packageId, routeId, contentVersion, stepId, status)
    -- The same restriction the real store has: only settled answers are
    -- recorded, so the preview cannot behave differently from the real thing
    -- by being more permissive.
    if status ~= nil and status ~= STATUS.DONE and status ~= STATUS.SKIPPED then
        return false
    end
    local record = self:Record(packageId, routeId, contentVersion, true)
    record.steps[stepId] = status
    return true
end

function Sandbox:IsManuallyConfirmed(packageId, routeId, contentVersion, stepId)
    local record = self:Record(packageId, routeId, contentVersion, false)
    return (record and record.manual[stepId]) == true
end

function Sandbox:SetManualConfirmed(packageId, routeId, contentVersion, stepId, confirmed)
    local record = self:Record(packageId, routeId, contentVersion, true)
    record.manual[stepId] = confirmed and true or nil
    if confirmed then
        record.steps[stepId] = STATUS.DONE
    elseif record.steps[stepId] == STATUS.DONE then
        record.steps[stepId] = nil
    end
    return true
end

function Sandbox:GetIndex(packageId, routeId, contentVersion)
    local record = self:Record(packageId, routeId, contentVersion, false)
    return record and record.index or 1
end

function Sandbox:SetIndex(packageId, routeId, contentVersion, index)
    local record = self:Record(packageId, routeId, contentVersion, true)
    record.index = math.max(1, math.floor(tonumber(index) or 1))
    return true
end

function Sandbox:Summary(packageId, routeId, contentVersion, totalSteps)
    local record = self:Record(packageId, routeId, contentVersion, false)
    if not record then
        return {done = 0, skipped = 0, total = totalSteps or 0, index = 1, started = false}
    end

    local done, skipped = 0, 0
    for _, status in pairs(record.steps) do
        if status == STATUS.DONE then done = done + 1
        elseif status == STATUS.SKIPPED then skipped = skipped + 1 end
    end

    return {
        done = done, skipped = skipped, total = totalSteps or 0,
        index = record.index or 1, started = true,
    }
end

function Sandbox:Reset(packageId, routeId, contentVersion)
    local key = Schema.RouteKey(packageId, routeId) .. "@" .. tostring(contentVersion)
    self.records[key] = nil
    return true
end

-- Never called on a sandbox in practice, but the interface has to be complete
-- or a future Engine call would fall through to nil.
function Sandbox:Migrate() return true, 0 end
function Sandbox:Forget() return true end
function Sandbox:PlanMigration() return {carried = {}, conflicts = {}, index = 1} end
function Sandbox:ApplyMigration() return true end
function Sandbox:StartFresh() return true end

-- ============================================================================
-- Running a preview
-- ============================================================================

Preview.sandbox = nil
Preview.restore = nil     -- the real route that was playing, to bring back

-- Previewing a draft needs the draft to be somewhere the engine can start it
-- from, and the engine starts routes from the library. Publishing it would
-- change what a customer has, so it goes in under this id instead and comes
-- straight back out.
--
-- The id lives here rather than in the editor window because the *library* is
-- saved variables: a client that crashed mid-preview used to leave the scratch
-- package sitting in the player's library forever, looking like a route they
-- had imported. Preview owns it, every path that ends a preview clears it, and
-- QM:InitializeRoutes clears any that an earlier session left behind.
Preview.SCRATCH_ID = "qm.preview.scratch"

-- Put a package under the scratch id for the duration of a test run.
function Preview:StageScratch(package)
    if type(package) ~= "table" then return false end

    local ok = Routes.Library:Store(package, "preview")
    if not ok then return false end

    self.staged = true
    return true
end

-- Remove it. Safe to call at any time, including when nothing is staged.
function Preview:ClearScratch()
    self.staged = nil
    if Routes.Library:Get(self.SCRATCH_ID) then
        Routes.Library:Remove(self.SCRATCH_ID)
        return true
    end
    return false
end

function Preview:IsActive()
    return Engine.active ~= nil and Engine.active.preview == true
end

-- Start a test run of one route. `contentVersion` may pin an older kept
-- version or a draft's version.
function Preview:Start(packageId, routeId, contentVersion)
    -- Remember the real route so it can be put back exactly as it was.
    -- Recorded before anything stops it, and only when it is not itself a
    -- preview, so previewing twice does not lose the original.
    if Engine.active and not Engine.active.preview then
        self.restore = {
            packageId = Engine.active.packageId,
            routeId = Engine.active.routeId,
            contentVersion = Engine.active.contentVersion,
        }
    end

    self.sandbox = NewSandbox()

    local ok, err = Engine:Start(packageId, routeId, {
        store = self.sandbox,
        preview = true,
        contentVersion = contentVersion,
    })

    if not ok then
        self.sandbox = nil
        -- A preview that would not start must not have cost the real route,
        -- nor leave a scratch package behind.
        self:ClearScratch()
        self:RestoreReal()
        return false, err
    end

    return true
end

-- Put the real route back, if there was one.
function Preview:RestoreReal()
    local restore = self.restore
    self.restore = nil
    if not restore then return false end

    return Engine:Start(restore.packageId, restore.routeId,
        {contentVersion = restore.contentVersion}) and true or false
end

-- End the test run. Nothing it did is kept.
function Preview:Stop()
    if not self:IsActive() then
        -- Stop must be safe to call at any time, and must still tidy up: a
        -- stale sandbox or a scratch package from a session that ended badly
        -- is exactly what this is for.
        self.sandbox = nil
        self:ClearScratch()
        return false
    end

    Engine:Stop(true)
    self.sandbox = nil

    -- Clear the scratch package before restoring, so the library the real
    -- route is looked up in no longer contains it.
    self:ClearScratch()

    if not self:RestoreReal() then
        -- No real route to come back to: make sure nothing is left drawn.
        Engine:Refresh()
    end

    return true
end

-- What the test run has done so far, for the line shown above the buttons.
function Preview:Summary()
    if not self:IsActive() then return nil end

    local summary = Engine:Summary()
    if summary then summary.preview = true end
    return summary
end
