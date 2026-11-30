--[[
    QuestMaster Routes - Author (recording)
    ---------------------------------------
    Building a route by playing it.

    A commissioned route author should never open a Lua file. What they do
    instead is walk the route with recording on: standing somewhere adds a
    travel step, accepting a quest adds an accept step, finishing its
    objectives adds the objective steps, handing it in adds the turn-in - each
    one captured from what actually happened, with the coordinates the player
    was standing on, not coordinates typed from a wiki.

    This file is only the recording. Creating, editing, reordering, validating
    and publishing all live in Editor.lua, and the functions below that look
    like they do those things simply call it. There is one implementation of
    each operation, because a recorder that added steps its own way would
    eventually add them differently from the editor - different ids, different
    defaults - and the difference would only show up in somebody's saved
    progress months later.

    What this deliberately does not do: invent content. It records what the
    author did. A step it cannot observe - buy bags, train, take the flight
    path - is added as a guided manual step at the position the author was
    standing, because that is the honest way to ship one.
]]

local addonName, QM = ...
local L = QM.L

QM.Routes = QM.Routes or {}
local Routes = QM.Routes
local Schema = Routes.Schema
local Editor = Routes.Editor
local Library = Routes.Library
local Codec = Routes.Codec

local Author = {}
Routes.Author = Author

-- Two travel steps closer together than this are the same place: without it,
-- a recording made while running produces one step per second.
local MIN_TRAVEL_DISTANCE = 30   -- yards

Author.recording = false
Author.current = nil    -- {packageId, routeId}
local lastPoint = nil   -- where the last travel step was recorded

-- ============================================================================
-- Drafts - all of this is Editor's, and is here so callers have one namespace
-- ============================================================================

function Author:GetDraft(packageId)
    return Editor:GetDraft(packageId)
end

function Author:AllDrafts()
    local store = Editor.DraftStore(false)
    if not store then return {} end

    local ids = {}
    for packageId in pairs(store.packages) do ids[#ids + 1] = packageId end
    table.sort(ids)

    local out = {}
    for _, packageId in ipairs(ids) do
        out[#out + 1] = store.packages[packageId]
    end
    return out
end

-- Unlike Editor:CreateDraft, asking twice for the same id returns what is
-- already there rather than refusing. The recorder's caller wants "make sure
-- this exists"; the editor's caller is creating something new and wants to be
-- told the id is taken.
function Author:CreateDraft(packageId, name)
    local existing = Editor:GetDraft(packageId)
    if existing then return existing end

    return Editor:CreateDraft(packageId, name)
end

function Author:DeleteDraft(packageId)
    return Editor:DeleteDraft(packageId)
end

function Author:CreateRoute(packageId, routeId, name)
    local existing = Editor:GetRoute(packageId, routeId)
    if existing then return existing end

    return Editor:CreateRoute(packageId, routeId, name)
end

function Author:GetRoute(packageId, routeId)
    return Editor:GetRoute(packageId, routeId)
end

function Author:AddStep(packageId, routeId, fields)
    return Editor:AddStep(packageId, routeId, fields)
end

function Author:RemoveStep(packageId, routeId, stepId)
    return Editor:RemoveStep(packageId, routeId, stepId)
end

function Author:MoveStep(packageId, routeId, stepId, delta)
    return Editor:MoveStep(packageId, routeId, stepId, delta) ~= nil
end

function Author:SetPackageField(packageId, field, value)
    return Editor:SetPackageField(packageId, field, value)
end

function Author:SetRouteField(packageId, routeId, field, value)
    return Editor:SetRouteField(packageId, routeId, field, value)
end

function Author:Check(packageId)
    return Editor:Check(packageId)
end

function Author:Publish(packageId)
    return Editor:Publish(packageId)
end

function Author:Adopt(packageId, newPackageId)
    return Editor:AdoptForEditing(packageId, newPackageId)
end

-- The text an author hands to NEXUS. A draft is exported from the draft store;
-- anything else is exported from the library.
function Author:Export(packageId)
    local draft = Editor:GetDraft(packageId)
    if draft then return Codec.Encode(draft) end
    return Library:Export(packageId)
end

-- ============================================================================
-- Recording
-- ============================================================================

function Author:StartRecording(packageId, routeId)
    local route = Editor:GetRoute(packageId, routeId)
    if not route then return false, L["ROUTE_ERR_NO_ROUTE"] end

    self.recording = true
    self.current = {packageId = packageId, routeId = routeId}
    lastPoint = nil
    return true
end

function Author:StopRecording()
    self.recording = false
    self.current = nil
    lastPoint = nil
    return true
end

function Author:IsRecording(packageId, routeId)
    if not self.recording or not self.current then return false end
    if packageId and self.current.packageId ~= packageId then return false end
    if routeId and self.current.routeId ~= routeId then return false end
    return true
end

-- Where the player is, in the 0-100 the route format uses.
function Author:PlayerPoint()
    local x, y, mapId = QM:GetPlayerPosition(true)
    if not (x and y and mapId) then return nil end
    return mapId, math.floor(x * 10000 + 0.5) / 100, math.floor(y * 10000 + 0.5) / 100
end

-- Record where the player is standing as a travel step.
function Author:RecordHere(text)
    if not self.current then return nil, L["ROUTE_ERR_NOT_RECORDING"] end

    local mapId, x, y = self:PlayerPoint()
    if not mapId then return nil, L["ROUTE_ERR_NO_POSITION"] end

    -- Do not pile up steps on the same spot.
    if lastPoint and lastPoint.map == mapId then
        local distance = QM:GetDistanceToPoint(lastPoint.x / 100, lastPoint.y / 100, lastPoint.map)
        if distance and distance < MIN_TRAVEL_DISTANCE then
            return nil, L["ROUTE_ERR_TOO_CLOSE"]
        end
    end

    local step, err = Editor:AddStep(self.current.packageId, self.current.routeId, {
        kind = "TRAVEL",
        map = mapId, x = x, y = y,
        text = text,
    })

    if step then lastPoint = {map = mapId, x = x, y = y} end
    return step, err
end

-- Add one guided manual step at the current position. This is how a vendor,
-- trainer, flight master or hearthstone step gets into a route: the author
-- stands where it happens and writes the one line that says what to do.
function Author:RecordManual(kind, text)
    if not self.current then return nil, L["ROUTE_ERR_NOT_RECORDING"] end
    if not Schema.STEP_KINDS[kind] then
        return nil, string.format(L["ROUTE_ERR_BAD_KIND"], tostring(kind))
    end

    local mapId, x, y = self:PlayerPoint()

    return Editor:AddStep(self.current.packageId, self.current.routeId, {
        kind = kind,
        map = mapId, x = x, y = y,
        text = text,
    })
end

-- ------------------------------------------------------------------------
-- What the game tells us while recording
-- ------------------------------------------------------------------------

function Author:OnQuestAccepted(questId, title)
    if not self.recording or not questId then return end

    local mapId, x, y = self:PlayerPoint()

    Editor:AddStep(self.current.packageId, self.current.routeId, {
        kind = "ACCEPT",
        questId = questId,
        map = mapId, x = x, y = y,
        text = title and (L["ROUTE_STEP_ACCEPT"] .. ": " .. title) or nil,
    })
    if mapId then lastPoint = {map = mapId, x = x, y = y} end
end

-- An objective finishing is recorded where it finished, which is where the
-- mobs or the object are. That is the coordinate a route needs and the one
-- least likely to be right in any other database.
function Author:OnObjectiveFinished(questId, objectiveIndex, text)
    if not self.recording or not questId then return end

    local route = Editor:GetRoute(self.current.packageId, self.current.routeId)
    if not route then return end

    -- Do not record the same objective twice if the quest log repeats itself.
    for _, step in ipairs(route.steps) do
        if step.kind == "OBJECTIVE" and step.questId == questId
            and step.objective == objectiveIndex then
            return
        end
    end

    local mapId, x, y = self:PlayerPoint()

    Editor:AddStep(self.current.packageId, self.current.routeId, {
        kind = "OBJECTIVE",
        questId = questId,
        objective = objectiveIndex,
        map = mapId, x = x, y = y,
        text = text,
    })
end

function Author:OnQuestTurnedIn(questId, title)
    if not self.recording or not questId then return end

    local mapId, x, y = self:PlayerPoint()

    Editor:AddStep(self.current.packageId, self.current.routeId, {
        kind = "TURNIN",
        questId = questId,
        map = mapId, x = x, y = y,
        text = title and (L["ROUTE_STEP_TURNIN"] .. ": " .. title) or nil,
    })
    if mapId then lastPoint = {map = mapId, x = x, y = y} end
end
