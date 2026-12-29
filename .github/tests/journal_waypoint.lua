-- Simulate the refresh and tracking notifications that can accompany a map
-- cycle. Keep the client stubs separate from the UI rendering tests.
local env = setmetatable({}, {__index = _G})
env._G = env
env.C_Timer = false
env.LibStub = function() return {NewAddon = function() return {} end} end
env.SOUNDKIT, env.StaticPopupDialogs = {}, {}
env.date, env.time = os.date, os.time
env.CreateFrame = function() return {SetScript = function() end, RegisterEvent = function() end} end
env.InputUtil = {IsGamepadUIEnabled = function() return true end}
env.C_QuestLog = {IsOnQuest = function(id) return id == 42 end}
env.C_SuperTrack = {GetSuperTrackedQuestID = function() return 42 end}
env.print = function() end
local QM = {QL = {}}
local function loadModule(path)
    setfenv(assert(loadfile(path .. ".lua")), env)("QuestMaster", QM)
end
loadModule("Locales/enUS")
QM.L = QM.locales.enUS
loadModule("QuestMaster")
loadModule("Modules/Arrow")
loadModule("Modules/Journal")
loadModule("Modules/Gamepad")
loadModule("Modules/WorldMarker")
assert(QM.Gamepad.Detected())

QM.db = {char = {}, profile = {auto = {waypoint = false}, arrow = {syncBlizzard = true}}}
QM.activeQuests = {[42] = {id = 42, title = "Nearby", objectives = {{text = "Collect"}}}}
QM.DB = {}
function QM.DB:GetQuestStartLocations(id)
    if id == 99 then return {{x = .7, y = .8, mapId = 1}} end
end
function QM.DB:GetQuest() return {title = "Distant quest"} end
function QM:UpdateArrow() end
function QM:SetNewWaypoint(wp) self.currentWaypoint = wp end
function QM:GetPlayerPosition() return .1, .2, 1 end
function QM:GetQuestObjectiveLocationsFixed() return {{{x = .11, y = .22, mapId = 1}}} end
function QM:GetDistanceToPoint() return 10 end
function QM:SetWaypointForQuest(id) self:SetWaypoint(id, 1, .11, .22, 1, "Collect", true) end

local function checkGiver()
    local wp = QM.currentWaypoint
    assert(QM.manualWaypoint and wp and wp.questId == 99 and wp.mapId == 1
        and wp.x == .7 and wp.y == .8, "Journal giver replaced by " .. tostring(wp and wp.questId))
end
assert(QM.Journal:PointAtGiver(99))
assert(not QM.Journal:PointAtGiver(100))
QM:UpdateArrowTarget()
checkGiver()
QM.WorldMarker:OnSuperTrackingChanged()
checkGiver()
QM:SaveWaypoint()
QM:ClearWaypoint()
QM:RestoreWaypoint()
QM:AutoSelectBestWaypoint(true)
checkGiver()

-- An active quest may also have a different giver, objective and turn-in.
QM.activeQuests[99] = {id = 99, title = "Distant quest", isComplete = true}
QM.db.profile.arrow.blizzardQuestNav = true
assert(not QM.WorldMarker:WantsGameNavigation())
QM.db.profile.guide = {enabled = true}
QM.Guide = {
    Rebuild = function() end, TargetStep = function() return true end,
    SetWaypointToCurrent = function() error("Guide replaced the giver") end,
}
local queued
env.C_Timer = {After = function(_, callback) queued = callback end}
QM:ClearWaypoint()
QM:NavigateAfterQuestEvent()
assert(QM.Journal:PointAtGiver(99))
queued()
checkGiver()
QM.Guide, QM.activeQuests[99] = nil, nil
QM:ClearWaypoint()
QM:UpdateArrowTarget()
assert(not QM.currentWaypoint, "a refresh ignored disabled auto-selection")
assert(QM.Journal:PointAtGiver(99))
QM.db.profile.auto.waypoint = true
QM:AutoSelectBestWaypoint()
checkGiver()
QM:ClearWaypoint()
QM:AutoSelectBestWaypoint()
assert(QM.currentWaypoint.questId == 42 and not QM.manualWaypoint)
assert(QM.Journal:PointAtGiver(99))
QM.db.profile.auto.waypoint = false
QM:SetWaypointForQuest(42)
assert(QM.currentWaypoint.questId == 42 and QM.WorldMarker:WantsGameNavigation())
QM:ClearWaypoint()
QM.WorldMarker:OnSuperTrackingChanged()
assert(QM.currentWaypoint.questId == 42 and QM.manualWaypoint)
