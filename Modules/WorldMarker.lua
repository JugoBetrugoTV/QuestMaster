--[[
    QuestMaster World Marker and Blizzard quest sync
    ------------------------------------------------
    Two things that belong together, because both revolve around what the
    game "super-tracks" - the one quest or point its own UI navigates to.

    1. Sync with the Blizzard quest UI
       A quest chosen in QuestMaster (a click in the tracker, the guide, the
       automatic choice) becomes the game's super-tracked quest: the golden
       icon in Blizzard's objective tracker, Blizzard's own navigation.
       A quest clicked in Blizzard's tracker becomes QuestMaster's waypoint,
       as a choice the player made. A guard keeps the two from bouncing the
       change back and forth.

    2. A marker in the world
       The modern client places a frame on screen exactly where the navigation
       target is in the world (C_Navigation.GetFrame). QuestMaster hangs its own
       marker on that frame: a diamond with a light beam, the quest, the
       objective and the distance - in place of the game's plain diamond.
       When the game has no navigation target (a quest it cannot place, a
       quest giver for a quest not yet accepted, a coordinate from /qm way),
       QuestMaster puts a map waypoint on its own coordinates, so the marker
       stands where the arrow points.

    Both need the modern engine's APIs (C_SuperTrack, C_Navigation). WoW
    Forever has them; on clients without them this module does nothing.

    The technique - hang a frame on the navigation frame, hide the game's own
    marker while ours shows, scale it with the distance, switch to a compact
    marker near the target and an edge arrow off screen - was learned from
    studying WaypointUI; the code and the look are QuestMaster's own, drawn
    with QuestMaster's own artwork (Media\Icons).
]]

local addonName, QM = ...
-- Chat lines a report window can take instead (QM.Say, QM:CaptureReport in QuestMaster.lua);
-- without one they go to the chat as before
local function Say(...) return (QM.Say or print)(...) end
local L = QM.L

QM.WorldMarker = QM.WorldMarker or {}
local WM = QM.WorldMarker

local WHITE = "Interface\\Buttons\\WHITE8x8"
local TEX_TURNIN = "Interface\\GossipFrame\\ActiveQuestIcon"
local TEX_AVAILABLE = "Interface\\GossipFrame\\AvailableQuestIcon"

local function Settings()
    local arrow = QM.db and QM.db.profile and QM.db.profile.arrow
    return arrow or {}
end

function WM.Supported()
    return C_SuperTrack ~= nil and C_Navigation ~= nil and type(C_Navigation.GetFrame) == "function"
end

local function Try(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then
        -- A "secret" value (a fight, a tainted caller) cannot be compared or
        -- used in arithmetic: it counts as no answer
        if issecretvalue and (issecretvalue(a) or issecretvalue(b)) then return nil end
        return a, b
    end
    return nil
end

-- ============================================================================
-- Shortest Path Forever's journeys (2.74.0)
-- ============================================================================
-- While Shortest Path Forever (cjber) guides a journey - one QuestMaster handed it,
-- or one the player started there - it borrows the game's map waypoint and super
-- tracking for each leg (its Journey\JourneyGuide.lua), and ends the journey when
-- anyone else writes them. QuestMaster then keeps its hands off both: no map pin of
-- ours, no quest handed to the game, its leg points not taken for a waypoint of the
-- player's, and the game's diamond (which shows its leg) not hidden; our own marker
-- steps aside. QuestMaster's arrow keeps its own target. When the journey ends, our
-- point goes back down. Without that addon nothing here does anything.
function WM.JourneyActive()
    local spf = rawget(_G, "ShortestPathForever")
    local api = type(spf) == "table" and spf.API
    if type(api) ~= "table" or type(api.Active) ~= "function" then return false end
    local ok, active = pcall(api.Active)
    return ok and active == true
end

-- Is a journey being guided? Notices one begin and end. At the end the map decides:
-- our own point handed back - kept, or moved to where the arrow points now; a
-- waypoint of the player's there (the one from before the journey, or the one whose
-- placing ended it) - theirs, as any waypoint of theirs; nothing - ours goes down
-- (or, after a clear, nothing does). The quest tracking the journey hands back in
-- that moment is not taken for the player choosing a quest.
function WM:WatchJourney()
    if WM.JourneyActive() then
        if not self.inJourney then
            self.inJourney = true
            self.gameNavCheck, self.pendingCheck = nil, nil
        end
        return true
    end
    if not self.inJourney then return false end
    self.inJourney = false
    self.trackQuietUntil = (GetTime and GetTime() or 0) + 1
    self.lastKey, self.keepCount, self.lastKeep = nil, nil, nil
    local point = C_Map and C_Map.GetUserWaypoint and Try(C_Map.GetUserWaypoint)
    local pos = type(point) == "table" and point.position or nil
    if pos and not (type(pos.x) == "number" and type(pos.y) == "number") then pos = nil end
    local placed = self.placed
    local ours = pos ~= nil and self.ownUserWaypoint and placed ~= nil and point.uiMapID == placed.mapId
        and math.abs(placed.x - pos.x) <= 0.002 and math.abs(placed.y - pos.y) <= 0.002
    if not ours then self.ownUserWaypoint, self.placed = false, nil end
    if pos and not ours then
        self:OnUserWaypointChanged()
    elseif QM.waypointCleared and not QM.currentWaypoint then
        self:ForceClearUserWaypoint()
        self:ClearGameTarget()
    elseif QM.currentWaypoint then
        self:OnWaypointSet()
    end
    return false
end

-- ============================================================================
-- 1. Sync with the Blizzard quest UI
-- ============================================================================

WM.syncing = false

local function SuperTrackedQuest()
    local id = C_SuperTrack and Try(C_SuperTrack.GetSuperTrackedQuestID)
    if type(id) == "number" and id > 0 then return id end
    return nil
end

-- Make the game super-track this quest, if it is not already.
function WM:SuperTrackQuest(questId)
    if Settings().syncBlizzard == false or not (C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID) then
        return false
    end
    if not questId or questId <= 0 or not (QM.activeQuests and QM.activeQuests[questId]) then return false end
    if InCombatLockdown and InCombatLockdown() then
        self.afterFight = true
        return false
    end
    -- Shortest Path's journey holds the game's tracking
    if self:WatchJourney() then return false end
    if SuperTrackedQuest() == questId then return true end
    self.syncing = true
    Try(C_SuperTrack.SetSuperTrackedQuestID, questId)
    self.syncing = false
    self.lastOurQuest = questId
    return true
end

-- Map refreshes can also announce a tracked quest. With auto-selection off,
-- keep the Journal choice until the player replaces or clears it in QuestMaster.
local function KeepJournalGiver(wp)
    local auto = QM.db and QM.db.profile and QM.db.profile.auto
    return wp and wp.source == "journalGiver" and QM.manualWaypoint and auto and auto.waypoint == false
end

-- The game's super-tracked quest changed. When the player did that (in the
-- Blizzard tracker or on the map), QuestMaster follows.
function WM:OnSuperTrackingChanged()
    if self.syncing or Settings().syncBlizzard == false then return end
    -- 2.79.5 (Borner112): the way back to the corpse is the player's; and while
    -- the game leads to our own map point, the quest it still names is the
    -- one from before - neither is the player picking a quest. Followed, the
    -- quest took the arrow from the corpse.
    if QM.corpseWaypointSet then return end
    if C_SuperTrack and C_SuperTrack.IsSuperTrackingUserWaypoint
        and Try(C_SuperTrack.IsSuperTrackingUserWaypoint) then
        return
    end
    -- Right after a login or reload the game announces what it remembered
    -- from last time: that is not the player choosing a quest, and following
    -- it moved the arrow to another quest than the one it was on
    if self.quietUntil and GetTime and GetTime() < self.quietUntil then return end
    -- Nor is the tracking a journey of Shortest Path's hands back as it ends (WatchJourney)
    if self.trackQuietUntil and GetTime and GetTime() < self.trackQuietUntil then return end
    local questId = SuperTrackedQuest()
    if not questId or not (QM.activeQuests and QM.activeQuests[questId]) then return end
    local wp = QM.currentWaypoint
    if wp and (wp.questId == questId or KeepJournalGiver(wp)) then return end
    self.following = true
    if QM.SetWaypointForQuest then QM:SetWaypointForQuest(questId) end
    self.following = false
end

-- ============================================================================
-- 2. The marker's target: the game's navigation, or our own map waypoint
-- ============================================================================

local function CanUseUserWaypoint(mapId)
    if not (C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then return false end
    if C_Map.CanSetUserWaypointOnMap then
        return Try(C_Map.CanSetUserWaypointOnMap, mapId) and true or false
    end
    return true
end

-- Put the game's map waypoint on QuestMaster's own coordinates. Waypoints
-- are held as 0-1 map fractions (/qm way 45 67 is stored as 0.45, 0.67),
-- which is what the game's map point takes as well.
-- The same target = the same key (quest, objective, place)
function WM:WaypointKey(wp)
    if not wp then return nil end
    return table.concat({tostring(wp.questId), tostring(wp.objectiveIndex), tostring(wp.x),
        tostring(wp.y), tostring(wp.mapId)}, ":")
end

-- Is the game's waypoint pin on the map wanted for this target? Not when the
-- player switched it off (Settings > Navigation, and under the world map),
-- nor for a target whose pin the player took away with Ctrl+click: that is
-- not put back for the same target (report: "removing them requires heavy
-- CTRL + LMB spam, and it comes back with any action on the map").
function WM:PinWanted(wp)
    if Settings().mapWaypoint == false then return false end
    if self.dismissedKey and wp and self.dismissedKey == self:WaypointKey(wp) then return false end
    return true
end

-- The switch was turned: our own pin goes (or comes), the marker follows the
-- game's quest navigation instead where there is no pin
function WM:OnPinSettingChanged()
    self.dismissedKey = nil
    local wp = QM.currentWaypoint
    if Settings().mapWaypoint == false and self.ownUserWaypoint and not (wp and wp.custom) then
        self:ClearUserWaypoint()
    end
    self.lastKey = nil
    if wp then self:OnWaypointSet() end
end

-- 2.79.5: in a fight the game's map refreshes its own pins at once when its
-- waypoint or tracked quest changes, from inside our call - and refuses
-- "Button:SetPassThroughButtons()" in QuestMaster's name. The change waits
-- for the end of the fight (PLAYER_REGEN_ENABLED).
local function InFight()
    return InCombatLockdown and InCombatLockdown() and true or false
end

function WM:PlaceUserWaypoint(wp)
    if Settings().worldMarker == false then return false end
    if InFight() then
        self.afterFight = true
        return false
    end
    -- Shortest Path's leg is on the map now: writing ours would end its journey
    if WM.JourneyActive() then return false end
    if not self:PinWanted(wp) then return false end
    if not (wp and wp.x and wp.y and wp.mapId) or not CanUseUserWaypoint(wp.mapId) then return false end
    local last = self.placed
    if self.ownUserWaypoint and last and last.x == wp.x and last.y == wp.y and last.mapId == wp.mapId
        and self:NavigatesToOurPoint() ~= false then
        return true
    end
    self.placed = {x = wp.x, y = wp.y, mapId = wp.mapId}
    local point = Try(UiMapPoint.CreateFromCoordinates, wp.mapId, wp.x, wp.y)
    if not point then return false end
    self.syncing = true
    Try(C_Map.SetUserWaypoint, point)
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        Try(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    end
    self.syncing = false
    self.ownUserWaypoint = true
    return true
end

function WM:ClearUserWaypoint()
    if not self.ownUserWaypoint then return end
    -- The waypoint on the map is Shortest Path's leg now, not ours
    if WM.JourneyActive() then return end
    self.ownUserWaypoint = false
    self.placed = nil
    self.syncing = true
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        Try(C_SuperTrack.SetSuperTrackedUserWaypoint, false)
    end
    if C_Map and C_Map.ClearUserWaypoint then Try(C_Map.ClearUserWaypoint) end
    self.syncing = false
end

-- The player cleared the marker: the game's map waypoint goes too, whoever
-- put it there. ClearUserWaypoint only takes away a pin we placed ourselves;
-- one the game remembered from before a reload, or the player's own, stayed
-- on the map and in the world after a clear.
function WM:ForceClearUserWaypoint()
    -- Shortest Path's leg stays; the journey's end clears what is left (WatchJourney)
    if WM.JourneyActive() then return end
    self.ownUserWaypoint, self.placed, self.lastKey = false, nil, nil
    self.syncing = true
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        Try(C_SuperTrack.SetSuperTrackedUserWaypoint, false)
    end
    local has = C_Map and C_Map.HasUserWaypoint and Try(C_Map.HasUserWaypoint)
    if C_Map and C_Map.ClearUserWaypoint and has ~= false then Try(C_Map.ClearUserWaypoint) end
    self.syncing = false
end

-- The player cleared the marker: the game's own navigation is let go as
-- well, or the marker would go on leading to the quest it still tracks
function WM:ClearGameTarget()
    if not C_SuperTrack then return end
    if WM.JourneyActive() then return end
    self.syncing = true
    if C_SuperTrack.ClearAllSuperTracked then
        Try(C_SuperTrack.ClearAllSuperTracked)
    elseif C_SuperTrack.SetSuperTrackedQuestID then
        Try(C_SuperTrack.SetSuperTrackedQuestID, 0)
    end
    self.syncing = false
    self.lastOurQuest, self.lastKey = nil, nil
end

-- The player put a waypoint on the game's map themselves (a click on the
-- ground), or took it away. A waypoint of theirs is theirs: the arrow takes
-- it over as a "custom waypoint". It used to be put back to QuestMaster's own
-- point a moment later - KeepOwnTarget found the game leading somewhere else
-- (report: waypoints from the map "reverted after a few seconds", the
-- idea of the fix is Crutchie's). Not for our own placing (the same point),
-- and not in the first seconds after a login, when the game hands back
-- what it remembered.
function WM:OnUserWaypointChanged()
    if self.syncing or self.adopting then return end
    -- Shortest Path Forever moving its leg along: not the player's waypoint
    if self:WatchJourney() then return end
    if self.quietUntil and GetTime and GetTime() < self.quietUntil then return end
    local point = C_Map and C_Map.GetUserWaypoint and Try(C_Map.GetUserWaypoint)
    local pos = type(point) == "table" and point.position or nil
    if pos and type(point.uiMapID) == "number" and type(pos.x) == "number" and type(pos.y) == "number" then
        local placed = self.placed
        if self.ownUserWaypoint and placed and placed.mapId == point.uiMapID
            and math.abs(placed.x - pos.x) <= 0.002 and math.abs(placed.y - pos.y) <= 0.002 then
            return          -- ours
        end
        self.adopting = true
        QM:SetWaypoint(0, 0, pos.x, pos.y, point.uiMapID, L["CUSTOM_WAYPOINT"], true)
        self.adopting = false
        if QM.currentWaypoint then QM.currentWaypoint.custom = true end
        -- The game already leads there: that is the point now
        self.ownUserWaypoint = true
        self.placed = {x = pos.x, y = pos.y, mapId = point.uiMapID}
    else
        -- Taken away by the player: the arrow does not keep pointing at it
        local wp = QM.currentWaypoint
        if wp and wp.custom then
            self.ownUserWaypoint, self.placed, self.lastKey = false, nil, nil
            -- And it stays away: the arrow's own choice put a pin back a
            -- moment later (Crutchie)
            if QM.ClearMarker then QM:ClearMarker(true) else QM:ClearWaypoint() end
        elseif wp and self.ownUserWaypoint and self.placed then
            -- Our own pin, taken away by the player: it stays away for this
            -- target, and the marker uses the game's quest navigation where
            -- the quest is in the log
            self.dismissedKey = self:WaypointKey(wp)
            self.ownUserWaypoint, self.placed, self.lastKey = false, nil, nil
            if not self.hintShown and print then
                self.hintShown = true
                print(L["MSG_PREFIX"] .. " " .. L["MAP_WAYPOINT_HINT"])
            end
            self:OnWaypointSet()
        end
    end
end

-- QuestMaster's waypoint changed: tell the game.
function WM:OnWaypointSet()
    local wp = QM.currentWaypoint
    if not wp then return end
    -- During Shortest Path's journey the game is told when it ends (WatchJourney)
    if self:WatchJourney() then return end
    local key = self:WaypointKey(wp)
    -- A new target: a pin the player took away for the last one is not meant
    if self.dismissedKey and self.dismissedKey ~= key then self.dismissedKey = nil end
    -- The same target again (a second click on the quest): only when the
    -- game still leads there - otherwise put it back right away
    if key == self.lastKey and (self:NavigatesToOurPoint() ~= false
        or (self:UsesGameNavigation() and SuperTrackedQuest() == wp.questId)) then
        return
    end
    self.lastKey = key
    self.keepCount = nil
    local questId = wp.questId
    local inLog = questId and questId > 0 and QM.activeQuests and QM.activeQuests[questId]

    -- The player may prefer the game's own navigation for quests in the
    -- log: it knows the ground's height there, but leads to the game's
    -- quest area, which can be another place than the arrow's
    -- Only where the game's target turns out to be the arrow's as well: a
    -- second after handing the quest over, KeepOwnTarget compares the two
    -- distances and takes our own point back when they differ (player
    -- screenshot: the game's area 772 yd away, the arrow's objective 49 yd).
    self.gameNavRejected = self.gameNavRejected or {}
    if self:WantsGameNavigation(wp) and not self.gameNavRejected[key]
        and self:SuperTrackQuest(questId) then
        self:ClearUserWaypoint()
        -- The check whether the game leads to the arrow's point is for the
        -- case that we have a point of ours to go back to; with the pin
        -- switched off there is none, and the game's navigation is it
        -- 2.79.2 (as Waypoint UI): chosen in the settings, the game's navigation
        -- is followed as it is - its quest area has the real height; checked
        -- against our point (and dropped for it, flat on the ground) only when
        -- the game's navigation came by itself, for a hand-in
        if not Settings().blizzardQuestNav and self:PinWanted(wp)
            and not (self.gameNavCheck and self.gameNavCheck.key == key) then
            self.gameNavCheck = {key = key, at = GetTime and GetTime() or 0}
        end
        -- ... and where the game has no navigation for the quest at all (no
        -- frame a second later), our own point after all (CheckNavigation)
        if Settings().blizzardQuestNav and self:PinWanted(wp) then
            self.pendingCheck = {questId = questId, at = GetTime and GetTime() or 0}
        end
        return
    end
    self.gameNavCheck = nil

    -- Always our own point first: the marker then stands exactly where the
    -- arrow points. Handing a quest to the game's quest navigation made it
    -- lead to the game's quest area instead - another place than the arrow's
    -- objective, and another distance.
    if self:PlaceUserWaypoint(wp) then
        self.pendingCheck = nil
        return
    end
    -- This map takes no waypoint of ours (an instance, say): the game's
    -- navigation for the quest is better than nothing
    if inLog and wp.source ~= "journalGiver" then self:SuperTrackQuest(questId) end
end

-- Is the game navigating to the point QuestMaster put down? true / false,
-- nil when this client cannot say (then the marker trusts it, as before).
function WM:NavigatesToOurPoint()
    if not (self.ownUserWaypoint and self.placed) then return false end
    if not (C_SuperTrack and C_SuperTrack.IsSuperTrackingUserWaypoint) then return nil end
    if not Try(C_SuperTrack.IsSuperTrackingUserWaypoint) then return false end
    if C_Map and C_Map.GetUserWaypoint then
        local point = Try(C_Map.GetUserWaypoint)
        if type(point) ~= "table" then return false end
        local pos = point.position
        local x, y = pos and pos.x, pos and pos.y
        if point.uiMapID and point.uiMapID ~= self.placed.mapId then return false end
        if type(x) == "number" and type(y) == "number"
            and (math.abs(x - self.placed.x) > 0.002 or math.abs(y - self.placed.y) > 0.002) then
            return false
        end
    end
    return true
end

-- The game took the navigation over - its own area for the same quest after
-- a click in its tracker or on accepting, say - while the arrow still points
-- at QuestMaster's objective: the marker would stand somewhere else than the
-- arrow points. Put our point back. Not when the player chose the game's
-- navigation, nor when the game leads to something else entirely (another
-- quest is followed by OnSuperTrackingChanged; a corpse or a map pin is the
-- player's business).
local KEEP_INTERVAL = 0.5
-- The game's quest navigation, chosen in the settings, for this waypoint -
-- unless it was found to lead somewhere else than the arrow
-- The game's own navigation for this waypoint? Chosen in the settings - or
-- a hand-in: the map waypoint has no height, and the game set it on the
-- ground below an NPC standing a floor higher up; the game's quest
-- navigation knows where the NPC really stands. Only kept where it leads to
-- the arrow's point (CheckGameNavigation). Not for a quest giver whose
-- quest is not in the log yet: the game has no navigation for that.
function WM:WantsGameNavigation(wp)
    wp = wp or QM.currentWaypoint
    if not wp or wp.inArea or wp.source == "journalGiver" then return false end
    local questId = wp.questId
    if not (questId and questId > 0 and QM.activeQuests and QM.activeQuests[questId]) then return false end
    -- the game showed no navigation for this quest (CheckNavigation)
    if self.noGameNav and self.noGameNav[questId] then return false end
    if Settings().blizzardQuestNav then return true end
    -- No pin of ours on the map: the game's own quest navigation leads
    if not self:PinWanted(wp) then return true end
    return (wp.objectiveIndex or 0) == 0 and QM.IsQuestReady ~= nil and QM:IsQuestReady(questId) == true
end

function WM:UsesGameNavigation()
    if not self:WantsGameNavigation() then return false end
    -- Going round an objective's area, place after place: the game's quest
    -- navigation leads to the middle of its quest area - another place
    local wp = QM.currentWaypoint
    if wp and wp.inArea then return false end
    -- (chosen in the settings: never put aside for our point, 2.79.2)
    if Settings().blizzardQuestNav then return true end
    local rejected = self.lastKey and self.gameNavRejected and self.gameNavRejected[self.lastKey]
    return not rejected
end

-- A second after the quest went to the game's navigation: does it lead to
-- the arrow's target - the same place, not only a similar distance? Two
-- distances said nothing about the direction: 273 m against the arrow's
-- 322 m counted as "the same" and marker and arrow pointed two ways
-- (screenshots). The game's next waypoint for the quest must lie within a
-- few yards of the arrow's point; where the game does not say where it
-- leads, our own point is used.
WM.SAME_PLACE = 15   -- yards

function WM:GameLeadsToOurPoint(wp)
    if not (wp and wp.questId and wp.x and wp.mapId and QM.HBD) then return false end
    if not (C_QuestLog and C_QuestLog.GetNextWaypoint) then return false end
    local ok, mapId, x, y = pcall(C_QuestLog.GetNextWaypoint, wp.questId)
    if not ok or type(mapId) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then return false end
    local ax, ay, ai = QM.HBD:GetWorldCoordinatesFromZone(x, y, mapId)
    local bx, by, bi = QM.HBD:GetWorldCoordinatesFromZone(wp.x, wp.y, wp.mapId)
    if not (ax and bx) or ai ~= bi then return false end
    return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) <= self.SAME_PLACE
end

function WM:CheckGameNavigation()
    local check = self.gameNavCheck
    if not check then return false end
    if Settings().blizzardQuestNav then
        self.gameNavCheck = nil
        return false
    end
    local now = GetTime and GetTime() or 0
    if now - check.at < 1 then return false end
    self.gameNavCheck = nil
    local wp = QM.currentWaypoint
    if not (wp and wp.x and wp.mapId) then return false end
    if self:GameLeadsToOurPoint(wp) then return false end
    self.gameNavRejected = self.gameNavRejected or {}
    self.gameNavRejected[check.key] = true
    return self:PlaceUserWaypoint(wp)
end

function WM:KeepOwnTarget()
    -- Never pulled back while Shortest Path guides a journey; looked at here, four
    -- times a second, so its end is noticed even without an event
    if self:WatchJourney() then return false end
    local settings = Settings()
    if settings.worldMarker == false then return false end
    -- Our point no longer where the arrow points (the waypoint was changed
    -- without SetWaypoint): put it there
    local current = QM.currentWaypoint
    local placed = self.placed
    if current and placed and self.ownUserWaypoint and current.x and current.mapId
        and (current.x ~= placed.x or current.y ~= placed.y or current.mapId ~= placed.mapId) then
        self:OnWaypointSet()
        return true
    end
    if self:WantsGameNavigation() then
        if self:CheckGameNavigation() then return true end
        if self:UsesGameNavigation() then return false end
    end
    local now = GetTime and GetTime() or 0
    if self.lastKeep and now - self.lastKeep < KEEP_INTERVAL then return false end
    self.lastKeep = now

    local wp = QM.currentWaypoint
    if not (wp and wp.x and wp.y and wp.mapId) or not CanUseUserWaypoint(wp.mapId) then return false end
    if self:NavigatesToOurPoint() ~= false then return false end

    local tracked = SuperTrackedQuest()
    if tracked and tracked ~= wp.questId and not KeepJournalGiver(wp) then return false end
    if not tracked and C_SuperTrack and C_SuperTrack.IsSuperTrackingAnything
        and Try(C_SuperTrack.IsSuperTrackingAnything)
        and not Try(C_SuperTrack.IsSuperTrackingUserWaypoint) then
        return false
    end

    -- Never a tug of war: at most a few times in a row
    if self.keepWindowStart and now - self.keepWindowStart < 10 then
        self.keepCount = (self.keepCount or 0) + 1
        if self.keepCount > 4 then return false end
    else
        self.keepWindowStart, self.keepCount = now, 1
    end

    self.ownUserWaypoint, self.placed = false, nil
    return self:PlaceUserWaypoint(wp)
end

-- True when the marker would show another place than the arrow: QuestMaster's
-- own point should be navigated to (not the game's quest navigation by
-- choice, a map that takes our waypoint), and the game is not doing that.
function WM:Disagrees()
    -- While the game's navigation is being checked against the arrow, the
    -- marker waits rather than show the game's place for a second
    if self.gameNavCheck then return true end
    if self:UsesGameNavigation() then return false end
    local wp = QM.currentWaypoint
    if not (wp and wp.x and wp.y and wp.mapId) or not CanUseUserWaypoint(wp.mapId) then return false end
    return self:NavigatesToOurPoint() == false
end

-- /qm nav: what QuestMaster and the game each think the target is
function WM:PrintDiagnostics()
    local P = "|cFF00FF00QuestMaster:|r "
    local function S(v) if v == nil then return "|cFF888888nil|r" end return tostring(v) end
    local wp = QM.currentWaypoint
    Say(P .. "navigation")
    if wp then
        Say(string.format("  arrow: quest %s, objective %s, map %s, %.4f / %.4f, %s yd", S(wp.questId),
            S(wp.objectiveIndex), S(wp.mapId), wp.x or 0, wp.y or 0,
            S(QM.GetDistanceToPoint and wp.x and wp.mapId and math.floor(QM:GetDistanceToPoint(wp.x, wp.y, wp.mapId) or -1))))
        Say("  map takes our waypoint: " .. S(CanUseUserWaypoint(wp.mapId)))
    else
        Say("  arrow: no waypoint")
    end
    Say("  our point placed: " .. S(self.ownUserWaypoint) .. (self.placed and string.format(" (map %s, %.4f / %.4f)",
        S(self.placed.mapId), self.placed.x, self.placed.y) or ""))
    local point = C_Map and C_Map.GetUserWaypoint and Try(C_Map.GetUserWaypoint)
    if type(point) == "table" then
        local pos = point.position or {}
        Say(string.format("  game's map waypoint: map %s, %s / %s", S(point.uiMapID), S(pos.x), S(pos.y)))
    else
        Say("  game's map waypoint: none")
    end
    local st = C_SuperTrack
    Say("  game navigates to: user waypoint " .. S(st and st.IsSuperTrackingUserWaypoint and Try(st.IsSuperTrackingUserWaypoint))
        .. ", quest " .. S(SuperTrackedQuest())
        .. ", anything " .. S(st and st.IsSuperTrackingAnything and Try(st.IsSuperTrackingAnything)))
    Say("  game's distance: " .. S(C_Navigation and C_Navigation.GetDistance and Try(C_Navigation.GetDistance)))
    Say("  navigation frame: " .. S(self.navFrame ~= nil) .. ", stood still and taken again: " .. S(self.frozenCount or 0))
    Say("  same target: " .. S(self:NavigatesToOurPoint()) .. ", marker hidden for it: " .. S(self:Disagrees())
        .. ", game navigation chosen: " .. S(Settings().blizzardQuestNav and true or false)
        .. ", in use: " .. S(self:UsesGameNavigation()))
end

-- ============================================================================
-- 2.79.0 (mondsoldat): the game's navigation frame
-- ============================================================================
-- The marker stopped turning with the view now and then: it stood on a frame
-- the game no longer moves. Asked for every tick, C_Navigation.GetFrame could
-- hand back a frame the game had let go (after NAVIGATION_FRAME_DESTROYED, and
-- while the game tracks nothing); and after a clear QuestMaster hid the frame
-- itself, which the game does not show again. Now: the frame the game says it
-- made (NAVIGATION_FRAME_CREATED), none after it says it let it go, used only
-- while the game tracks something, never hidden by us - and one that does not
-- move while the player turns is asked for again and our point put down anew.

WM.FROZEN_TURN = 0.35      -- radians the player turned ...
WM.FROZEN_SECONDS = 1.0    -- ... over at least this long, the frame standing still
WM.FROZEN_COOLDOWN = 5     -- seconds before it is tried again

function WM:NavFrame()
    -- Let go by the game: none until it says it made one again (what
    -- GetFrame hands out meanwhile is the old one, which no longer moves)
    if self.navGone then
        self.navFrame = nil
        return nil
    end
    local nav = Try(C_Navigation.GetFrame)
    self.navFrame = nav
    if not nav then return nil end
    -- The game tracks nothing: its frame stays where it was and no longer moves
    if C_SuperTrack and C_SuperTrack.IsSuperTrackingAnything
        and not Try(C_SuperTrack.IsSuperTrackingAnything) then
        return nil
    end
    return nav
end

function WM:OnNavigationFrame(created)
    self.navGone = not created
    self.navFrame = created and Try(C_Navigation.GetFrame) or nil
    self.freeze = nil
    if self.marker then self.marker.anchoredTo = nil end
end

-- true when the frame stands still while the player turns: it is asked for
-- again and our point put down anew (the marker waits for that tick)
function WM:CheckFrozen(nav)
    if not (nav and nav.GetCenter and GetPlayerFacing) then return false end
    local facing = Try(GetPlayerFacing)
    local x, y = Try(nav.GetCenter, nav)
    if type(facing) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then
        self.freeze = nil
        return false
    end
    local now = GetTime and GetTime() or 0
    local s = self.freeze
    if not s or s.nav ~= nav or math.abs(x - s.x) > 0.5 or math.abs(y - s.y) > 0.5 then
        self.freeze = {nav = nav, x = x, y = y, facing = facing, at = now}
        return false
    end
    local turned = math.abs(facing - s.facing) % (2 * math.pi)
    if turned > math.pi then turned = 2 * math.pi - turned end
    if turned < self.FROZEN_TURN or now - s.at < self.FROZEN_SECONDS then return false end
    self.freeze = nil
    if self.frozenAt and now - self.frozenAt < self.FROZEN_COOLDOWN then return false end
    self.frozenAt = now
    self.frozenCount = (self.frozenCount or 0) + 1
    if self.marker then self.marker.anchoredTo = nil end
    -- our point again: the game makes its navigation afresh - the same place
    -- or quest set again would be "nothing new" to it, so it is let go first
    if QM.currentWaypoint then
        self.lastKey, self.placed = nil, nil
        if SuperTrackedQuest() and C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID then
            self.syncing = true
            Try(C_SuperTrack.SetSuperTrackedQuestID, 0)
            self.syncing = false
        end
        self:OnWaypointSet()
    end
    return true
end

function WM:CheckNavigation()
    local pending = self.pendingCheck
    if not pending then return end
    local now = GetTime and GetTime() or 0
    if now - pending.at < 1 then return end
    self.pendingCheck = nil
    local frame = Try(C_Navigation.GetFrame)
    local wp = QM.currentWaypoint
    if not frame and wp and wp.questId == pending.questId then
        -- 2.79.2: remembered for this quest - its next targets go to our point at once
        self.noGameNav = self.noGameNav or {}
        self.noGameNav[pending.questId] = true
        self:PlaceUserWaypoint(wp)
    end
end

-- ============================================================================
-- 3. The marker
-- ============================================================================

-- The waypoint the marker stands on: QuestMaster's, unless the game is
-- navigating somewhere else - then the marker describes the game's target,
-- never QuestMaster's words and distance at the game's place.
local function MarkerWaypoint()
    if WM:NavigatesToOurPoint() == false then return nil end
    return QM.currentWaypoint
end

-- How far to the target: the same number the arrow shows (QuestMaster's own
-- distance to its waypoint); the game's navigation distance when the game
-- leads somewhere else
local function Distance()
    local wp = MarkerWaypoint()
    if wp and wp.x and wp.mapId and QM.GetDistanceToPoint then
        local d = QM:GetDistanceToPoint(wp.x, wp.y, wp.mapId)
        if type(d) == "number" and d < 99999 then return d end
    end
    local d = C_Navigation and Try(C_Navigation.GetDistance)
    if type(d) == "number" and d > 0 then return d end
    return nil
end

-- The pictures of the light marker (Media\Icons\marker_*.tga), each one a
-- component of its own: where one is switched off here, that part is drawn as
-- it was before (the thin line, the small ring, the plain circle, the glow).
-- A test holds every name that is true to its file.
WM.ART = WM.ART or {beam = true, ground = true, pin = true, flare = true}
local BEAM_W, BEAM_H = 46, 220      -- the shaft: at most this tall, on screen
local GROUND_W, GROUND_H = 96, 48   -- the ring on the ground
local PIN = 52                      -- the head
local PIN_OPEN = 5                  -- the pin's opening lies this far above its centre
local FLARE = 118                   -- the halo

-- A design draws its marker pictures with more or less empty margin round the
-- motif (a skull 40 pixels wide on a 128 pixel square): it says how large to
-- make them (look keys markerPin, markerFlare, markerGround, markerBeam)
local function SizeFromDesign()
    local look = QM.UI and QM.UI.Look
    local function Look(key, default) if look then return look(key, default) end return default end
    PIN = Look("markerPin", 52)
    FLARE = Look("markerFlare", 118)
    local ground = Look("markerGround", nil)
    GROUND_W, GROUND_H = ground and ground[1] or 96, ground and ground[2] or 48
    local beam = Look("markerBeam", nil)
    BEAM_W, BEAM_H = beam and beam[1] or 46, beam and beam[2] or 220
    PIN_OPEN = Look("markerPinOpen", 5)
end

-- QuestMaster's own artwork (Media\Icons), where the UI kit is loaded
local function Icon(name)
    -- The active design's own symbol where it has one (Modules\Design.lua)
    if QM.UI and QM.UI.Art then return QM.UI.Art(name) end
    return QM.UI and QM.UI.Icon and QM.UI.Icon(name) or nil
end

-- What the marker says, and which symbol it carries: from QuestMaster's
-- waypoint when that is what the game navigates to, else the game's
-- super-tracked quest.
local function Content()
    local wp = MarkerWaypoint()
    local tracked = SuperTrackedQuest()
    local questId = (wp and wp.questId and wp.questId > 0) and wp.questId or tracked
    local quest = questId and QM.activeQuests and QM.activeQuests[questId]

    local title, detail, icon
    if wp and wp.source == "journalGiver" then
        return wp.description, nil, Icon("atlas_bang") or Icon("accept") or TEX_AVAILABLE
    end
    if quest then
        title = quest.title
        if quest.isComplete then
            detail = L["TURN_IN_RETURN"]
            if QM.GetTurnInText then
                local who = QM:GetTurnInText(questId)
                if who then detail = L["TURN_IN_TO"] .. " " .. who end
            end
            icon = Icon("atlas_ask") or Icon("turnin") or TEX_TURNIN
        else
            local index = wp and wp.questId == questId and wp.objectiveIndex or nil
            local obj = index and index > 0 and quest.objectives and quest.objectives[index]
            if not obj then
                for _, o in ipairs(quest.objectives or {}) do
                    if not o.finished then obj = o break end
                end
            end
            if obj then
                detail = obj.description or obj.text
                if obj.current and obj.required and obj.required > 1 then
                    detail = string.format("%s  %d/%d", detail or "", obj.current, obj.required)
                end
            end
            local kind = obj and QM.OBJECTIVE_KINDS and QM.OBJECTIVE_KINDS[obj.type]
            icon = Icon("atlas_" .. (kind or "explore")) or Icon("objective")
            -- Round the objective's area: the next place of it
            if wp and wp.inArea and detail then detail = L["ARROW_IN_AREA"] .. " · " .. detail end
        end
    elseif wp then
        title = wp.description
        icon = wp.fromGuide and (Icon("atlas_bang") or Icon("accept") or TEX_AVAILABLE)
            or Icon("atlas_explore") or Icon("go")
    elseif questId and C_QuestLog and C_QuestLog.GetTitleForQuestID then
        title = Try(C_QuestLog.GetTitleForQuestID, questId)
    end
    return title, detail, icon
end

-- How long it takes at the player's speed, as "1h 02m 05s", "4m 09s", "38s".
-- The speed is the one the player has now (smoothed, so a stop or a start
-- does not make the time jump); standing still, the running speed.
local function Speed(f)
    local current, run = 0, 0
    if GetUnitSpeed then current, run = GetUnitSpeed("player") end
    -- The client hands out a "secret" number at times (in a fight, while the
    -- addon is tainted): it cannot be compared - 273 errors in a player's
    -- report. Then the usual speed stands in.
    local function Plain(value)
        if issecretvalue and issecretvalue(value) then return 0 end
        return tonumber(value) or 0
    end
    current, run = Plain(current), Plain(run)
    local speed = (current > 0.5 and current) or (run > 0.5 and run) or 7
    f.etaSpeed = f.etaSpeed and (f.etaSpeed * 0.85 + speed * 0.15) or speed
    return f.etaSpeed
end

local function FormatEta(seconds)
    seconds = math.floor(seconds + 0.5)
    if seconds < 0 or seconds >= 36000 then return "" end      -- not beyond ten hours
    local h, m, s = math.floor(seconds / 3600), math.floor((seconds % 3600) / 60), seconds % 60
    if h > 0 then return string.format("%dh %02dm %02ds", h, m, s) end
    if m > 0 then return string.format("%dm %02ds", m, s) end
    return string.format("%ds", s)
end
WM.FormatEta = FormatEta

local function FormatDistance(yards)
    if not yards then return "" end
    if QM.FormatDistance then return QM:FormatDistance(yards, true) end
    return string.format("%d yd", yards)
end

-- A picture that follows the design: set now, and set again when a design is
-- chosen or left. The marker is made at login, before the design is on - it
-- kept the plain pictures and stayed a white pin.
local function Follow(texture, name)
    if QM.UI and QM.UI.SetArt then
        QM.UI.SetArt(texture, name)
    else
        texture:SetTexture(Icon(name))
    end
    return texture
end

-- A texture from the icon set, or a plain one without the kit
local function Art(parent, layer, sublevel, name, w, h)
    local t = parent:CreateTexture(nil, layer, nil, sublevel or 0)
    t:SetTexture(Icon(name) or WHITE)
    t:SetSize(w, h)
    return t
end

function WM:CreateMarker()
    if self.marker then return self.marker end
    SizeFromDesign()
    local f = CreateFrame("Frame", "QuestMasterWorldMarker", UIParent)
    f:SetSize(40, 40)
    f:SetFrameStrata("LOW")
    f:EnableMouse(false)

    -- Everything that grows and shrinks with the distance hangs on the body:
    -- far small, near large, like an object in the world rather than a
    -- sticker of one size that slides across the screen
    f.body = CreateFrame("Frame", nil, f)
    f.body:SetSize(40, 40)
    f.body:SetPoint("CENTER", f, "CENTER", 0, 0)

    -- Beam: a wide soft glow and a thin bright core, both fading upwards
    f.beam = {}
    local gradient = Icon("gradient")
    for i, spec in ipairs({{width = 16, alpha = 0.22}, {width = 2.5, alpha = 0.95}}) do
        local seg = f.body:CreateTexture(nil, "BACKGROUND", nil, i)
        seg:SetSize(spec.width, 96)
        seg:SetPoint("BOTTOM", f.body, "CENTER", 0, 2)
        if gradient then
            seg:SetTexture(gradient)
            seg:SetTexCoord(0, 1, 1, 0)     -- opaque at the ground
        else
            seg:SetTexture(WHITE)
        end
        seg.baseAlpha = spec.alpha
        f.beam[i] = seg
    end

    -- A map waypoint has no height of its own: far away the game can only
    -- guess it, and a ring "on the ground" would hang in the air. Then the
    -- beam fades out at its foot as well and there is no ground mark; close
    -- by, where the height is right, the beam reaches the ground ring.
    f.beamFoot = {}
    for i, spec in ipairs({{width = 16, alpha = 0.22}, {width = 2.5, alpha = 0.95}}) do
        local seg = f.body:CreateTexture(nil, "BACKGROUND", nil, i)
        seg:SetSize(spec.width, 20)
        seg:SetTexture(gradient or WHITE)   -- opaque at its top, where it meets the beam
        seg.baseAlpha = spec.alpha
        seg:Hide()
        f.beamFoot[i] = seg
    end

    -- Ground: a flat ring where the beam meets the ground, rippling out
    f.ground = Art(f.body, "BACKGROUND", 3, "ring", 28, 10)
    f.ground:SetPoint("CENTER", f.body, "CENTER", 0, 0)
    f.groundRipple = Art(f.body, "BACKGROUND", 4, "ring", 28, 10)
    f.groundRipple:SetPoint("CENTER", f.ground, "CENTER", 0, 0)
    f.groundRipple:Hide()

    -- Head at the top of the beam: glow, dark disc, ring, symbol
    f.head = CreateFrame("Frame", nil, f.body)
    f.head:SetSize(30, 30)
    f.glow = Art(f.head, "BACKGROUND", 0, "glow", 60, 60)
    f.glow:SetPoint("CENTER")
    f.core = Art(f.head, "BORDER", 0, "glow", 34, 34)
    f.core:SetPoint("CENTER")
    f.ring = Art(f.head, "ARTWORK", 0, "ring", 26, 26)
    f.ring:SetPoint("CENTER")
    f.ripple = Art(f.head, "ARTWORK", 1, "ring", 26, 26)
    f.ripple:SetPoint("CENTER")
    f.ripple:Hide()
    f.icon = f.head:CreateTexture(nil, "OVERLAY")
    f.icon:SetSize(14, 14)
    f.icon:SetPoint("CENTER")
    -- The arrival sparkle on its own frame: the marker itself fades out as
    -- the player arrives, and would take the sparkle with it
    f.sparkFrame = CreateFrame("Frame", nil, UIParent)
    f.sparkFrame:SetSize(52, 52)
    f.sparkFrame:SetFrameStrata("LOW")
    f.sparkFrame:SetPoint("CENTER", f.head, "CENTER", 0, 0)
    if f.sparkFrame.EnableMouse then f.sparkFrame:EnableMouse(false) end
    f.spark = Art(f.sparkFrame, "OVERLAY", 2, "spark", 52, 52)
    f.spark:SetPoint("CENTER")
    f.spark:Hide()

    -- 2.79.0: a light that runs up the shaft, again and again (the idea from
    -- WaypointUI's beam; QuestMaster's own picture and motion)
    f.beamLight = f.body:CreateTexture(nil, "BACKGROUND", nil, 4)
    f.beamLight:SetTexture(Icon("glow") or WHITE)
    f.beamLight:SetBlendMode("ADD")
    f.beamLight:SetSize(22, 34)
    f.beamLight:Hide()

    -- The light marker's pictures: each replaces one thing of the above
    local ART = WM.ART
    if ART.beam then
        f.beamArt = f.body:CreateTexture(nil, "BACKGROUND", nil, 2)
        Follow(f.beamArt, "marker_beam")
        f.beamArt:SetBlendMode("ADD")
        f.beamArt:SetSize(BEAM_W, BEAM_H)
        f.beamArt:SetPoint("BOTTOM", f.body, "CENTER", 0, 2)
        -- the old line and its foot are the shaft's core and root, no more
        for _, seg in ipairs(f.beam) do seg:Hide() end
        for _, seg in ipairs(f.beamFoot) do seg:Hide() end
    end
    if ART.ground then
        f.groundArt = f.body:CreateTexture(nil, "BACKGROUND", nil, 3)
        Follow(f.groundArt, "marker_ground")
        f.groundArt:SetBlendMode("ADD")
        f.groundArt:SetSize(GROUND_W, GROUND_H)
        f.groundArt:SetPoint("CENTER", f.body, "CENTER", 0, 0)
        f.ground:Hide()
        -- the wave that spreads from the ground is the same ring
        Follow(f.groundRipple, "marker_ground")
        f.groundRipple:SetBlendMode("ADD")
        f.groundRipple:SetSize(GROUND_W * 0.7, GROUND_H * 0.7)
    end
    if ART.pin then
        f.head:SetSize(PIN, PIN)
        f.pinArt = f.head:CreateTexture(nil, "ARTWORK", nil, 1)
        Follow(f.pinArt, "marker_pin")
        f.pinArt:SetSize(PIN, PIN)
        f.pinArt:SetPoint("CENTER", f.head, "CENTER", 0, 0)
        f.ring:Hide()
        -- what sat in the middle of the head sits in the pin's opening
        for _, region in ipairs({f.core, f.ripple, f.icon}) do
            region:ClearAllPoints()
            region:SetPoint("CENTER", f.head, "CENTER", 0, PIN_OPEN)
        end
        f.core:SetSize(PIN * 0.8, PIN * 0.8)
        f.icon:SetSize(14, 14)
    end
    if ART.flare then
        f.flareArt = f.head:CreateTexture(nil, "BACKGROUND", nil, 0)
        Follow(f.flareArt, "marker_flare")
        f.flareArt:SetBlendMode("ADD")
        f.flareArt:SetSize(FLARE, FLARE)
        f.flareArt:SetPoint("CENTER", f.head, "CENTER", 0, f.pinArt and PIN_OPEN or 0)
        f.glow:Hide()
    end

    local font = QM.GetFont and QM:GetFont() or "Fonts\\FRIZQT__.TTF"
    -- The quest and the objective on a dark rounded panel above the head
    f.label = CreateFrame("Frame", nil, f.body)
    f.label:SetSize(120, 34)
    if QM.UI and QM.UI.NineSlice and Icon("card") then
        f.labelBg = QM.UI.NineSlice(f.label, Icon("card"), 6, nil, nil, "BACKGROUND", 0)
    end
    f.title = f.label:CreateFontString(nil, "OVERLAY")
    f.title:SetFont(font, 13, "OUTLINE")
    f.title:SetTextColor(1, 1, 1)
    f.title:SetPoint("TOP", f.label, "TOP", 0, -5)
    f.detail = f.label:CreateFontString(nil, "OVERLAY")
    f.detail:SetFont(font, 10, "OUTLINE")
    f.detail:SetTextColor(0.82, 0.82, 0.85)
    f.detail:SetPoint("TOP", f.title, "BOTTOM", 0, -2)

    -- The distance on a dark pill under the ground mark
    f.distance = f.body:CreateFontString(nil, "OVERLAY")
    f.distance:SetFont(font, 11, "OUTLINE")
    f.distance:SetPoint("TOP", f.body, "CENTER", 0, -10)
    -- The time of arrival, under the distance (Settings > Navigation)
    f.eta = f.body:CreateFontString(nil, "OVERLAY")
    f.eta:SetFont(font, 10, "OUTLINE")
    f.eta:SetPoint("TOP", f.distance, "BOTTOM", 0, -2)
    f.eta:Hide()
    if QM.UI and QM.UI.ThreeSlice and Icon("pill") then
        f.distanceBg = QM.UI.ThreeSlice(f.body, Icon("pill"), "BACKGROUND", 5)
        f.distanceBg.mid:SetPoint("TOPLEFT", f.distance, "TOPLEFT", -1, 4)
        f.distanceBg.mid:SetPoint("BOTTOMRIGHT", f.distance, "BOTTOMRIGHT", 1, -4)
        f.distanceBg:SetCapWidth(9)
    end

    -- Off screen: an arrow at the edge of the screen, pointing the way
    f.edge = Art(f, "OVERLAY", 0, "navarrow", 26, 26)
    f.edge:SetPoint("CENTER", f, "CENTER", 0, 0)
    f.edge:Hide()

    f:Hide()
    self.marker = f
    self:Paint()
    return f
end

-- Colours follow the theme; a finished quest's marker is green
function WM:Paint(complete)
    local f = self.marker
    if not f then return end
    local c = (QM.currentTheme and QM.currentTheme.accent) or {0.95, 0.78, 0.25}
    -- A design has an accent of its own
    if QM.Design and QM.Design.Active and QM.Design:Active() and QM.UI and QM.UI.Accent then
        local r, g, b = QM.UI.Accent()
        c = {r, g, b}
    end
    if complete then c = {0.35, 0.85, 0.45} end
    for _, seg in ipairs(f.beam) do seg:SetVertexColor(c[1], c[2], c[3], seg.baseAlpha or 0.6) end
    for _, seg in ipairs(f.beamFoot) do seg:SetVertexColor(c[1], c[2], c[3], seg.baseAlpha or 0.6) end
    f.ground:SetVertexColor(c[1], c[2], c[3], 0.7)
    f.groundRipple:SetVertexColor(c[1], c[2], c[3], 1)
    f.glow:SetVertexColor(c[1], c[2], c[3], 0.45)
    -- No dark disc where the pin holds no symbol (a skull)
    local noIcon = QM.UI and QM.UI.Look and QM.UI.Look("markerNoIcon", false)
    f.icon:SetShown(not noIcon)
    f.core:SetVertexColor(0.02, 0.025, 0.035, noIcon and 0 or 0.85)
    f.ring:SetVertexColor(c[1], c[2], c[3], 1)
    f.ripple:SetVertexColor(c[1], c[2], c[3], 1)
    f.icon:SetVertexColor(c[1], c[2], c[3])
    f.spark:SetVertexColor(1, 0.94, 0.6)
    local lance = Icon("classic_lance")
    if lance then
        f.icon:SetVertexColor(1, 1, 1)
        f.icon:SetSize(26, 26)
        f.beamLight:SetTexture(Icon("star"))
        f.beamLight:SetSize(15, 23)
    else
        f.icon:SetSize(14, 14)
        f.beamLight:SetTexture(Icon("glow") or WHITE)
        f.beamLight:SetSize(22, 34)
    end
    f.edge:SetTexture(lance or Icon("navarrow"))
    if lance then
        f.edge:SetSize(32, 32)
        f.edge:SetVertexColor(1, 1, 1)
    else
        f.edge:SetSize(26, 26)
        f.edge:SetVertexColor(c[1], c[2], c[3])
    end
    -- A design that painted the marker in its own colour keeps it (the state
    -- of the quest is in the words and the distance)
    local keep = QM.UI and QM.UI.Look and QM.UI.Look("markerKeepColor", false)
    local mr, mg, mb = c[1], c[2], c[3]
    if keep then mr, mg, mb = 1, 1, 1 end
    if f.beamArt then f.beamArt:SetVertexColor(mr, mg, mb, 1) end
    if f.beamLight then f.beamLight:SetVertexColor(mr, mg, mb, 1) end
    if f.groundArt then f.groundArt:SetVertexColor(mr, mg, mb, 0.9) end
    if f.pinArt then
        if lance then f.pinArt:SetVertexColor(1, 1, 1, 1)
        else f.pinArt:SetVertexColor(mr, mg, mb, 1) end
    end
    if f.flareArt then f.flareArt:SetVertexColor(mr, mg, mb, 0.55) end
    f.distance:SetTextColor(c[1], c[2], c[3])
    if f.eta then f.eta:SetTextColor(c[1] * 0.85 + 0.12, c[2] * 0.85 + 0.12, c[3] * 0.85 + 0.12) end
    if f.labelBg then
        local tag = QM.UI and QM.UI.Look and QM.UI.Look("markerLabel", nil)
        local panel = QM.UI.IsAstral() and Icon("classic_panel")
        f.labelBg:SetCorner(panel and 9 or 6)
        if QM.GetFont then
            local font = panel and QM.GetHeaderFont and QM:GetHeaderFont() or QM:GetFont()
            f.title:SetFont(font, 13, panel and "" or "OUTLINE")
        end
        f.labelBg:SetTexture(panel or Icon("card"))
        if panel then f.labelBg:SetColor(1, 1, 1, 0.96)
        elseif tag then f.labelBg:SetColor(tag[1], tag[2], tag[3], tag[4])
        else f.labelBg:SetColor(0, 0, 0, 0.55) end
    end
    do
        -- The words on the tag: the design's ink, else as before
        local ink = QM.UI and QM.UI.Look and QM.UI.Look("markerLabelText", nil)
        if lance then
            f.title:SetTextColor(1, 0.84, 0.40)
            f.detail:SetTextColor(1, 0.92, 0.76)
        elseif ink and f.title then
            f.title:SetTextColor(ink[1], ink[2], ink[3])
            if f.detail then f.detail:SetTextColor(ink[1] * 0.85, ink[2] * 0.85, ink[3] * 0.85) end
        else
            f.title:SetTextColor(1, 1, 1)
            f.detail:SetTextColor(0.82, 0.82, 0.85)
        end
    end
    -- The distance's plate: the design's own where it has one (a light
    -- design: parchment and ink - the accent, dark teal on a dark plate, was
    -- not to be read)
    local plate = QM.UI and QM.UI.Look and QM.UI.Look("markerLabel", nil)
    local def = QM.Design and QM.Design.Def and QM.Design:Def()
    local lightDesign = def and def.light and true or false
    if f.distanceBg then
        f.distanceBg:SetTexture(Icon(lance and "classic_zone" or "pill"))
        if lance then f.distanceBg:SetColor(1, 1, 1, 0.96)
        elseif lightDesign and plate then f.distanceBg:SetColor(plate[1], plate[2], plate[3], plate[4])
        else f.distanceBg:SetColor(0, 0, 0, 0.6) end
    end
    if lightDesign then
        local ink = QM.UI.Look("markerLabelText", nil)
        if ink then f.distance:SetTextColor(ink[1], ink[2], ink[3]) end
    end
end

local NEAR = 35   -- yards: closer than this the beam gives way to a compact marker
local GROUND = 120  -- yards: closer than this the target's height is right - a ground mark

-- WoW's Lua has math.atan2; a newer Lua (the test tools) has atan(y, x)
local Atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

-- Some Classic clients leave the navigation frame just inside the viewport
-- without reporting a clamp. A beam there appears to land on the action bars.
-- Work in UIParent units, including when the game scales the navigation frame.
-- Only the edge indicator can move away from the original world projection.
local function PlaceMarker(f, nav, clamped)
    local x, y = Try(nav.GetCenter, nav)
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    if not (x and y and w and h and w > 0 and h > 0) then return nil end
    local ns = Try(nav.GetEffectiveScale, nav) or 1
    local us = UIParent:GetEffectiveScale() or 1
    x, y = x * ns / us, y * ns / us

    -- Leave space for several rows of action buttons plus distance and ETA.
    -- Hysteresis keeps a bobbing camera from flickering between the two modes.
    local bottom = math.min(h * 0.26, math.max(90, h * 0.14) + 52)
    local side = math.min(w * 0.20, math.max(56, GROUND_W * 0.6))
    local top = math.min(h * 0.33, (PIN + 78) * 1.15)
    local margin = f.atEdge and 8 or 0
    local edge = clamped or y < bottom + margin or y > h - top - margin
        or x < side + margin or x > w - side - margin
    if edge then
        local dx, dy = x - w / 2, y - h / 2
        -- Intersect the direction ray with the inset viewport. Independent
        -- x/y clamping would give a misleading bearing near the corners.
        local t = 1
        if dx ~= 0 then t = math.min(t, (w / 2 - side) / math.abs(dx)) end
        if dy < 0 then t = math.min(t, (h / 2 - bottom) / -dy)
        elseif dy > 0 then t = math.min(t, (h / 2 - top) / dy) end
        local ex, ey = dx * t, dy * t
        if not f.atEdge or math.abs(ex - f.edgeX) > 0.5 or math.abs(ey - f.edgeY) > 0.5 then
            f:ClearAllPoints()
            f:SetPoint("CENTER", UIParent, "CENTER", ex, ey)
            f.edgeX, f.edgeY = ex, ey
        end
        f.edge:SetRotation(Atan2(dy, dx) - math.pi / 2)
        f.anchoredTo = nil
    elseif f.anchoredTo ~= nav or f.atEdge then
        f:ClearAllPoints()
        f:SetPoint("CENTER", nav, "CENTER", 0, 0)
        f.anchoredTo = nav
    end
    f.atEdge = edge
    return edge, x, w, h - y
end

-- Every frame (throttled): follow the navigation frame, update the words
-- The marker is looked at twenty times a second. Setting a text, a texture
-- or an anchor makes the game lay the frame out again even when nothing
-- changed, so these only touch what did.
local function SetTextIfChanged(fontString, text)
    text = text or ""
    if fontString.qmText ~= text then
        fontString.qmText = text
        fontString:SetText(text)
        return true
    end
    return false
end

local function Opacity(value, default)
    value = tonumber(value)
    if not value then return default end
    return math.max(0, math.min(1, value))
end

local function ShowIfChanged(region, visible)
    if region:IsShown() ~= visible then region:SetShown(visible) end
end

function WM:UpdateMarker(dt)
    local settings = Settings()
    local f = self.marker
    if not f then return end

    -- Shortest Path's journey: the game's marker shows its leg, ours steps aside
    if self.inJourney then
        if f:IsShown() then f:Hide() end
        if QM.UI and QM.UI.StopRipple then
            QM.UI.StopRipple(f.ripple)
            QM.UI.StopRipple(f.groundRipple)
        end
        if self.hideBlizzard then self:ShowBlizzardMarker(true) end
        return
    end

    local nav = settings.worldMarker ~= false and self:NavFrame() or nil
    -- The player cleared the marker and the game tracks nothing: no target,
    -- whatever frame the game's navigation still hands out (the marker stayed
    -- standing in the world after a clear - Crutchie)
    -- (also when the quest was only untracked: the marker stood still on the screen where it was -
    -- jooba_ - the game's navigation frame outlives the target for a while)
    if nav and not QM.currentWaypoint then
        local anything = C_SuperTrack and C_SuperTrack.IsSuperTrackingAnything
            and Try(C_SuperTrack.IsSuperTrackingAnything)
        if not anything then
            -- Ours away, and the game's diamond and navigation frame too
            -- (Crutchie's Tweaks scrubs them the same way: they stayed up
            -- after a clear)
            if f:IsShown() then f:Hide() end
            if QM.UI and QM.UI.StopRipple then
                QM.UI.StopRipple(f.ripple)
                QM.UI.StopRipple(f.groundRipple)
            end
            self:HideGameMarkers(nav)
            return
        end
    end
    if not nav or (QM.db and QM.db.profile and QM.db.profile.enabled == false) then
        if f:IsShown() then f:Hide() end
        if QM.UI and QM.UI.StopRipple then
            QM.UI.StopRipple(f.ripple)
            QM.UI.StopRipple(f.groundRipple)
        end
        if self.hideBlizzard then self:ShowBlizzardMarker(true) end
        return
    end

    -- Never a second direction: while QuestMaster's own point should be in
    -- use but the game leads somewhere else (its own quest area, after a
    -- login or reload, or a client that will not navigate to our point), the
    -- marker stays away - and so does the game's diamond - rather than show
    -- another way than the arrow. KeepOwnTarget keeps trying to put our point
    -- back; /qm nav says what the game is doing.
    if self:Disagrees() then
        if f:IsShown() then f:Hide() end
        if QM.UI and QM.UI.StopRipple then
            QM.UI.StopRipple(f.ripple)
            QM.UI.StopRipple(f.groundRipple)
        end
        if settings.hideBlizzardMarker ~= false and not self.hideBlizzard then self:ShowBlizzardMarker(false) end
        return
    end

    -- A frame the game no longer moves: not shown on it (2.79.0)
    if self:CheckFrozen(nav) then
        if f:IsShown() then f:Hide() end
        return
    end

    local clamped, screenX, screenWidth, above = PlaceMarker(f, nav, Try(C_Navigation.WasClampedToScreen) or false)
    if clamped == nil then
        f:Hide()
        return
    end

    local title, detail, icon = Content()
    local wp = MarkerWaypoint()
    local quest = wp and wp.source ~= "journalGiver" and wp.questId and QM.activeQuests and QM.activeQuests[wp.questId]
    local complete = quest and quest.isComplete or false
    if complete ~= f.complete then
        f.complete = complete
        self:Paint(complete)
    end

    -- A new target: the marker fades in, and may sparkle again on arrival
    local key = wp or "game"
    if key ~= f.targetKey or (wp and (wp.x ~= f.targetX or wp.y ~= f.targetY)) then
        f.targetKey, f.arrivedFor = key, nil
        f.targetX, f.targetY = wp and wp.x, wp and wp.y
        if QM.UI and QM.UI.FadeIn then QM.UI.FadeIn(f.body, 0.25) end
        if QM.UI and QM.UI.IsAstral and QM.UI.IsAstral() and f.pinArt then
            QM.UI.Pop(f.pinArt, 1.16)
        end
    end

    local yards = Distance()
    local near = not clamped and yards ~= nil and yards < NEAR

    -- Size by distance, eased so it never jumps
    -- A little larger up close; far away still readable (it shrank to 0.6
    -- before, and the words were hard to read beyond a few hundred yards)
    local want = 1
    if yards then want = math.max(0.95, math.min(1.15, 1.15 - (yards / 500) * 0.2)) end
    if clamped then want = 0.95 end
    local animate = QM.UI and QM.UI.AnimationsOn and QM.UI.AnimationsOn()
    if animate and f.scaleNow and math.abs(want - f.scaleNow) > 0.001 then
        local blend = 1 - math.exp(-4.46 * (dt or 0.05))
        f.scaleNow = f.scaleNow + (want - f.scaleNow) * blend
    else
        f.scaleNow = want
    end
    if not f.lastScale or math.abs(f.lastScale - f.scaleNow) > 0.003 then
        f.body:SetScale(f.scaleNow)
        f.lastScale = f.scaleNow
    end

    -- Far: beam and head; near: the head just above the ground; off screen:
    -- only the arrow at the edge and the distance
    local grounded = yards ~= nil and yards < GROUND
    f.grounded = grounded
    local beamUp = not clamped and not near
    -- The pieces move only when the marker changes shape
    local shape = (near and 1 or 0) + (grounded and 2 or 0) + (clamped and 4 or 0)
    local reshaped = shape ~= f.shape
    if reshaped then
        f.shape = shape
        for i, seg in ipairs(f.beam) do
            seg:SetShown(beamUp and not f.beamArt)
            seg:ClearAllPoints()
            seg:SetPoint("BOTTOM", f.body, "CENTER", 0, grounded and 2 or 22)
            local foot = f.beamFoot[i]
            foot:SetShown(beamUp and not grounded and not f.beamArt)
            foot:ClearAllPoints()
            foot:SetPoint("TOP", seg, "BOTTOM", 0, 0)
        end
        if f.beamArt then
            f.beamArt:SetShown(beamUp)
            f.beamArt:ClearAllPoints()
            f.beamArt:SetPoint("BOTTOM", f.body, "CENTER", 0, grounded and 2 or 22)
        end
        f.ground:SetShown(not f.groundArt and not clamped and grounded)
        if f.groundArt then
            -- On the ground where the height is right; far away, where the
            -- game can only guess it, a smaller, fainter glow at the beam's
            -- foot instead of a ring that would hang in the air
            f.groundArt:SetShown(not clamped)
            f.groundArt:ClearAllPoints()
            f.groundArt:SetPoint("CENTER", f.body, "CENTER", 0, grounded and 0 or 22)
            f.groundArt:SetSize(grounded and GROUND_W or GROUND_W * 0.6, grounded and GROUND_H or GROUND_H * 0.6)
            f.groundArt:SetAlpha(grounded and 1 or 0.45)
        end
        f.head:SetShown(not clamped)
        if f.sparkFrame then f.sparkFrame:SetShown(not clamped) end
        f.head:ClearAllPoints()
        if f.pinArt then
            -- the pin's tip stands on the shaft
            if near then
                f.head:SetPoint("BOTTOM", f.body, "CENTER", 0, 8)
            elseif f.beamArt then
                f.head:SetPoint("BOTTOM", f.beamArt, "TOP", 0, -6)
            else
                f.head:SetPoint("BOTTOM", f.beam[2], "TOP", 0, -6)
            end
        elseif near then
            f.head:SetPoint("CENTER", f.body, "CENTER", 0, 24)
        elseif f.beamArt then
            f.head:SetPoint("CENTER", f.beamArt, "TOP", 0, 0)
        else
            f.head:SetPoint("CENTER", f.beam[2], "TOP", 0, 0)
        end
        f.edge:SetShown(clamped)
    end
    -- Words
    local hasDetail = not clamped and detail ~= nil and detail ~= ""
    local wordsChanged = SetTextIfChanged(f.title, title)
    wordsChanged = SetTextIfChanged(f.detail, detail) or wordsChanged
    ShowIfChanged(f.title, not clamped)
    ShowIfChanged(f.detail, hasDetail)
    local showLabel = not clamped and (title or "") ~= ""
    ShowIfChanged(f.label, showLabel)
    if showLabel then
        local scale = f.lastScale or 1
        local limit = math.floor(math.min(330, (screenWidth - 40) / scale))
        if wordsChanged or reshaped or limit ~= f.labelLimit then
            f.labelLimit = limit
            f.title:SetWordWrap(false)
            f.detail:SetWordWrap(false)
            f.title:SetWidth(0)
            f.detail:SetWidth(0)
            local w = math.max(f.title:GetStringWidth() or 60, hasDetail and (f.detail:GetStringWidth() or 0) or 0)
            f.labelWidth = math.min(math.ceil(w), limit) + 20
            if w > limit then f.title:SetWidth(limit); f.detail:SetWidth(limit) end
            f.label:SetSize(f.labelWidth, hasDetail and 36 or 24)
        end
        local half = f.labelWidth * scale / 2 + 6
        local offset = (math.max(half, math.min(screenWidth - half, screenX)) - screenX) / scale
        if f.labelOffset ~= offset then
            f.labelOffset = offset
            f.label:ClearAllPoints()
            f.label:SetPoint("BOTTOM", f.head, "TOP", offset, 4)
        end
    end
    local texture = icon or Icon("atlas_explore") or Icon("go")
    if f.iconTexture ~= texture then
        f.iconTexture = texture
        f.icon:SetTexture(texture)
    end

    -- Distance: under the ground mark, or under the edge arrow
    local distanceText = FormatDistance(yards)
    if SetTextIfChanged(f.distance, distanceText) and f.distanceBg then
        f.distanceBg:SetShown((distanceText or "") ~= "")
    end
    if reshaped then
        f.distance:ClearAllPoints()
        if clamped then
            f.distance:SetPoint("TOP", f.edge, "BOTTOM", 0, -3)
        elseif f.groundArt and grounded then
            f.distance:SetPoint("TOP", f.body, "CENTER", 0, -(GROUND_H / 2 + 6))
        else
            f.distance:SetPoint("TOP", f.body, "CENTER", 0, -10)
        end
    end

    -- The time it takes, where the player wants it
    local etaText = ""
    if settings.markerEta and yards and yards > 0 then etaText = FormatEta(yards / Speed(f)) end
    SetTextIfChanged(f.eta, etaText)
    ShowIfChanged(f.eta, etaText ~= "")

    -- The shaft is as tall as the screen above the target allows (it would
    -- take the head off the top), and breathes a little
    if f.beamArt then
        local room = BEAM_H
        if beamUp then
            local labelHeight = showLabel and (hasDetail and 36 or 24) or 0
            room = above / (f.lastScale or 1) - PIN - labelHeight - (grounded and 2 or 22) - 8
        end
        local h = math.max(12, math.min(BEAM_H, room))
        if not f.beamH or math.abs(h - f.beamH) > 3 then
            f.beamH = h
            f.beamArt:SetHeight(h)
        end
        f.pulse = (f.pulse or 0) + (dt or 0)
        local breathe = 1
        if beamUp and animate then
            breathe = 0.84 + 0.16 * math.sin(f.pulse * 1.7)
        end
        if f.breathe ~= breathe then
            f.breathe = breathe
            f.beamArt:SetAlpha(breathe)
        end
        -- One slow sweep around the floating crest, using the existing
        -- marker tick. A clamped target never leaves a stray shimmer.
        if f.flareArt then
            local moving = not clamped and animate and QM.UI.IsAstral and QM.UI.IsAstral()
            if moving or f.rotating then f.flareArt:SetRotation(moving and f.pulse * 0.38 or 0) end
            f.rotating = moving
        end
    end
    self:PaintBeamLight(f, beamUp, grounded, dt)

    -- Motion: a ring spreading from the head and from the ground
    if QM.UI and QM.UI.Ripple then
        if clamped then
            QM.UI.StopRipple(f.ripple)
            QM.UI.StopRipple(f.groundRipple)
        else
            QM.UI.Ripple(f.ripple)
            if grounded then QM.UI.Ripple(f.groundRipple) else QM.UI.StopRipple(f.groundRipple) end
        end
    end

    -- Arrived: a sparkle once, then fade out rather than sit on the target
    local arrive = tonumber(settings.arrivalDist) or 10
    if not clamped and yards and yards < arrive and f.arrivedFor ~= key then
        f.arrivedFor = key
        if QM.UI and QM.UI.Burst then QM.UI.Burst(f.spark) end
    end
    -- Far away as visible as the player wants (Settings > Navigation), fading
    -- to what they want on arrival (the idea: SushiCode's QuestMasterCompanion)
    local far = Opacity(settings.markerFarOpacity, 1)
    local arrival = Opacity(settings.markerArrivalOpacity, 0.15)
    local alpha = far
    if yards then
        if yards <= arrive then
            alpha = arrival
        elseif yards < arrive * 3 then
            alpha = arrival + (far - arrival) * ((yards - arrive) / (arrive * 2))
        end
    end
    -- Gone within a distance the player chose (jooba_: "it conflicts with seeing some things"),
    -- fading out over the last 10 yards above it rather than blinking off
    local hideWithin = tonumber(settings.markerHideWithin) or 0
    if hideWithin > 0 and yards then
        if yards <= hideWithin then
            alpha = 0
        elseif yards < hideWithin + 10 then
            alpha = alpha * ((yards - hideWithin) / 10)
        end
    end
    alpha = alpha * self:OverPlayer(f, nav, clamped)
    if f.lastOpacity ~= alpha then
        f.lastOpacity = alpha
        f:SetAlpha(alpha)
    end

    if not f:IsShown() then f:Show() end
    -- The first marker: that it shows the arrow's target
    if QM.ShowTip and not clamped then QM:ShowTip("marker", f.head) end
    local wantHidden = settings.hideBlizzardMarker ~= false
    if wantHidden ~= (self.hideBlizzard or false) then self:ShowBlizzardMarker(not wantHidden) end
end

-- 2.79.0: the light running up the shaft - from its foot to its top in a
-- little under two seconds, brightest halfway; only with the animations on
WM.LIGHT_PERIOD = 1.8
function WM:PaintBeamLight(f, beamUp, grounded, dt)
    local light = f.beamLight
    if not light then return end
    local on = beamUp and QM.UI and QM.UI.AnimationsOn and QM.UI.AnimationsOn()
    if not on then
        if light:IsShown() then light:Hide() end
        return
    end
    f.lightT = ((f.lightT or 0) + (dt or 0)) % self.LIGHT_PERIOD
    local share = f.lightT / self.LIGHT_PERIOD
    local height = f.beamH or BEAM_H
    local foot = grounded and 2 or 22
    light:SetPoint("CENTER", f.body, "CENTER", 0, foot + share * height)
    light:SetAlpha(math.sin(share * math.pi) * 0.85)
    if not light:IsShown() then light:Show() end
end

-- 2.79.0: over the player's own character (the middle of the screen, where
-- the camera looks at it) the marker is see-through, eased - it covered the
-- character when the target lay straight ahead (Settings > Navigation)
WM.OVER_PLAYER_REACH = 90     -- UI units from the middle of the screen
WM.OVER_PLAYER_ALPHA = 0.35
function WM:OverPlayer(f, nav, clamped)
    local want = 1
    if Settings().markerFadeOverPlayer ~= false and not clamped and nav and nav.GetCenter and UIParent.GetCenter then
        local nx, ny = Try(nav.GetCenter, nav)
        local cx, cy = UIParent:GetCenter()
        if nx and cx then
            local ns = nav.GetEffectiveScale and nav:GetEffectiveScale() or 1
            local us = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
            local dx, dy = (nx * ns - cx * us) / us, (ny * ns - cy * us) / us
            if dx * dx + dy * dy < self.OVER_PLAYER_REACH * self.OVER_PLAYER_REACH then want = self.OVER_PLAYER_ALPHA end
        end
    end
    f.overPlayer = f.overPlayer and (f.overPlayer + (want - f.overPlayer) * 0.25) or want
    return f.overPlayer
end

-- After a clear nothing is to be seen of the game's navigation either: its
-- diamond (kept hidden by the hook ShowBlizzardMarker sets) and the frame
-- C_Navigation hands out, which the game leaves standing a while.
function WM:HideGameMarkers(nav)
    if not self.hideBlizzard then self:ShowBlizzardMarker(false) end
    -- (2.79.0: the game's navigation frame itself is left alone - hidden by us,
    -- the game did not show it again and the marker stood still on it)
end

-- The game's own navigation diamond: hidden while ours shows (unless the
-- player prefers theirs).
function WM:ShowBlizzardMarker(show)
    local frame = _G.SuperTrackedFrame
    if not frame then return end
    self.hideBlizzard = not show
    -- The game sets its marker's transparency every frame, so it is hidden,
    -- and hidden again whenever the game shows it
    if not self.hookedBlizzard and hooksecurefunc then
        self.hookedBlizzard = true
        local function Keep(f) if WM.hideBlizzard and f:IsShown() then f:Hide() end end
        hooksecurefunc(frame, "Show", Keep)
        if frame.SetShown then hooksecurefunc(frame, "SetShown", Keep) end
    end
    if show then
        local anything = C_SuperTrack and C_SuperTrack.IsSuperTrackingAnything
            and Try(C_SuperTrack.IsSuperTrackingAnything)
        if anything then frame:Show() end
    else
        frame:Hide()
    end
end

-- ============================================================================
-- Wiring
-- ============================================================================

-- The sizes the design asks for, on the pictures that exist
function WM:ResizeArt()
    local f = self.marker
    if not f then return end
    SizeFromDesign()
    if f.beamArt then f.beamArt:SetSize(BEAM_W, BEAM_H) end
    if f.groundArt then f.groundArt:SetSize(GROUND_W, GROUND_H) end
    if f.groundRipple and f.groundArt then f.groundRipple:SetSize(GROUND_W * 0.7, GROUND_H * 0.7) end
    if f.pinArt then
        f.head:SetSize(PIN, PIN)
        f.pinArt:SetSize(PIN, PIN)
        for _, region in ipairs({f.core, f.ripple, f.icon}) do
            region:ClearAllPoints()
            region:SetPoint("CENTER", f.head, "CENTER", 0, PIN_OPEN)
        end
        f.core:SetSize(PIN * 0.8, PIN * 0.8)
    end
    if f.flareArt then
        f.flareArt:SetSize(FLARE, FLARE)
        f.flareArt:ClearAllPoints()
        f.flareArt:SetPoint("CENTER", f.head, "CENTER", 0, f.pinArt and PIN_OPEN or 0)
    end
    -- laid out again on the next tick
    f.shape, f.beamH = nil, nil
end

-- A design was chosen (or left): the marker takes its accent and its sizes
function QM:RefreshWorldMarkerTheme()
    if WM.marker then
        WM:ResizeArt()
        WM:Paint(WM.marker.complete)
    end
end

function QM:InitializeWorldMarker()
    if WM.frame or not WM.Supported() or type(CreateFrame) ~= "function" then return end

    WM:CreateMarker()
    WM.quietUntil = (GetTime and GetTime() or 0) + 8

    local frame = CreateFrame("Frame")
    for _, event in ipairs({"SUPER_TRACKING_CHANGED", "NAVIGATION_FRAME_CREATED",
                            "NAVIGATION_FRAME_DESTROYED", "USER_WAYPOINT_UPDATED", "PLAYER_ENTERING_WORLD",
                            "PLAYER_REGEN_ENABLED"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event)
        -- A journey of Shortest Path's begun or ended: noticed before anything is done
        WM:WatchJourney()
        if event == "NAVIGATION_FRAME_CREATED" or event == "NAVIGATION_FRAME_DESTROYED" then
            WM:OnNavigationFrame(event == "NAVIGATION_FRAME_CREATED")
        end
        if event == "SUPER_TRACKING_CHANGED" then
            WM:OnSuperTrackingChanged()
            WM.lastKeep = nil   -- look again on the next tick
        elseif event == "USER_WAYPOINT_UPDATED" then
            WM:OnUserWaypointChanged()
        elseif event == "PLAYER_REGEN_ENABLED" then
            -- what waited for the end of the fight (2.79.5)
            if WM.afterFight then
                WM.afterFight = nil
                WM.lastKey = nil
                WM:OnWaypointSet()
            end
        elseif event == "PLAYER_ENTERING_WORLD" then
            WM.quietUntil = (GetTime and GetTime() or 0) + 5
            -- After a login or reload the game still navigates to whatever
            -- it remembered (often its own area for a quest), and the arrow's
            -- waypoint may have come back before this module listened. Put
            -- our point down again once the world is there.
            local function Again()
                WM.lastKey, WM.keepCount, WM.ownUserWaypoint, WM.placed = nil, nil, false, nil
                -- Cleared before the reload: the game remembered a waypoint
                -- and a tracked quest all the same - they go, not come back
                if QM.waypointCleared and not QM.currentWaypoint then
                    WM:ForceClearUserWaypoint()
                    WM:ClearGameTarget()
                    return
                end
                WM:OnWaypointSet()
            end
            if C_Timer and C_Timer.After then C_Timer.After(2, Again) else Again() end
        end
        WM.marker.anchoredTo = nil
    end)

    local elapsed, slow = 0, 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.05 then return end
        local tick = elapsed
        slow = slow + tick
        elapsed = 0
        -- Keeping the game's target in line is not a 20 Hz job (it has its
        -- own interval inside); the marker's picture is
        if slow >= 0.25 then
            slow = 0
            WM:CheckNavigation()
            WM:KeepOwnTarget()
        end
        WM:UpdateMarker(math.min(tick, 0.2))
    end)
    WM.frame = frame

    -- QuestMaster's waypoint -> the game
    if hooksecurefunc then
        hooksecurefunc(QM, "SetWaypoint", function() WM:OnWaypointSet() end)
        if QM.SetNewWaypoint then
            hooksecurefunc(QM, "SetNewWaypoint", function() WM:OnWaypointSet() end)
        end
        if QM.ClearWaypoint then
            hooksecurefunc(QM, "ClearWaypoint", function()
                WM:ClearUserWaypoint()
                if QM.waypointCleared then
                    WM:ForceClearUserWaypoint()
                    WM:ClearGameTarget()
                end
            end)
        end
        -- A quest clicked in the tracker is super-tracked even when
        -- QuestMaster has no location for it (no waypoint is set then)
        if QM.SetWaypointForQuest then
            hooksecurefunc(QM, "SetWaypointForQuest", function(_, questId)
                if not WM.following and not WM.ownUserWaypoint then WM:SuperTrackQuest(questId) end
            end)
        end
    end
end
