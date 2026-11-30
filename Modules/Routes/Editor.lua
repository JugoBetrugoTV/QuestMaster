--[[
    QuestMaster Routes - Editor model
    ---------------------------------
    Everything the route editor does to a draft, with no frames in it.

    The Route Studio (Studio.lua) draws this and nothing else. Keeping the two apart is
    not tidiness: it is what lets the editor be tested outside the game, which
    is the only place most of these operations can be tested at all.

    Three rules the editor enforces, which the format alone cannot:

    1. **Only drafts are edited.** A package in the library is content somebody
       shipped; a package someone imported is content somebody else shipped.
       Editing either in place would mean a player's "version 3" is not the
       author's "version 3". Asking to edit one makes a draft copy first
       (Adopt), and the copy is what gets edited.

    2. **Step ids are never reused.** Removing step 7 does not free the id `s7`,
       because a `s7` in somebody's saved progress has to keep meaning the same
       step. The counter only ever goes up, and it is stored on the route.

    3. **A step is validated where it is written.** The editor asks the same
       validator the publisher does (Schema.ValidateStepAlone), so a step that
       looks fine in the editor cannot fail at publish time.
]]

local addonName, QM = ...
local L = QM.L

QM.Routes = QM.Routes or {}
local Routes = QM.Routes
local Schema = Routes.Schema
local Library = Routes.Library
local Codec = Routes.Codec

local Editor = {}
Routes.Editor = Editor

-- ============================================================================
-- Which client features the editor may offer
-- ============================================================================
-- "Positionsübernahme und Kartenauswahl nur mit nachgewiesener API-Unterstützung"
-- - so these are probed, once, by actually calling them, and the buttons they
-- back are hidden rather than greyed when the answer is no. Manual entry of a
-- map id and coordinates is always available and never depends on any of this.

local capabilities = nil

local function Probe()
    if capabilities then return capabilities end

    capabilities = {position = false, mapName = false, mapList = false}

    -- Position capture: does this client actually hand back a position?
    local x, y, mapId = QM:GetPlayerPosition(true)
    capabilities.position = (type(x) == "number" and type(y) == "number" and type(mapId) == "number")

    -- Map names: C_Map.GetMapInfo exists on the Classic line, but probe the
    -- call rather than the symbol - a beta client can have the function and
    -- return nothing useful.
    if C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, mapId or 1429)
        capabilities.mapName = (ok and type(info) == "table" and type(info.name) == "string")
    end

    -- A list to choose from: QuestMaster's own zone table, which is shipped
    -- data rather than a client call, so it is there either way.
    capabilities.mapList = (QM.DB and type(QM.DB.areaIdToUiMapId) == "table"
        and next(QM.DB.areaIdToUiMapId) ~= nil) and true or false

    return capabilities
end

function Editor:Capabilities()
    return Probe()
end

-- Re-probe, for /qm route status after a client update.
function Editor:ForgetCapabilities()
    capabilities = nil
end

-- The maps the editor can offer by name. Falls back to the plain id when the
-- client will not name it, which is still perfectly usable.
function Editor:MapChoices()
    local caps = Probe()
    local seen, out = {}, {}

    if caps.mapList then
        for _, uiMapId in pairs(QM.DB.areaIdToUiMapId) do
            if type(uiMapId) == "number" and uiMapId > 0 and not seen[uiMapId] then
                seen[uiMapId] = true

                local name
                if caps.mapName then
                    local ok, info = pcall(C_Map.GetMapInfo, uiMapId)
                    if ok and type(info) == "table" then name = info.name end
                end

                out[#out + 1] = {mapId = uiMapId, name = name or ("Map " .. uiMapId)}
            end
        end
    end

    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- ============================================================================
-- Finding a draft
-- ============================================================================

local function DraftStore(create)
    if not (QM.db and QM.db.global) then return nil end
    if type(QM.db.global.routeDrafts) ~= "table" then
        if not create then return nil end
        QM.db.global.routeDrafts = {version = 1, packages = {}}
    end
    local store = QM.db.global.routeDrafts
    if type(store.packages) ~= "table" then store.packages = {} end
    return store
end
Editor.DraftStore = DraftStore

function Editor:GetDraft(packageId)
    local store = DraftStore(false)
    return store and store.packages[packageId] or nil
end

function Editor:GetRoute(packageId, routeId)
    local draft = self:GetDraft(packageId)
    if not draft then return nil end
    for _, route in ipairs(draft.routes) do
        if route.routeId == routeId then return route, draft end
    end
    return nil
end

function Editor:GetStep(packageId, routeId, stepId)
    local route = self:GetRoute(packageId, routeId)
    if not route then return nil end
    for i, step in ipairs(route.steps) do
        if step.stepId == stepId then return step, i, route end
    end
    return nil
end

-- ============================================================================
-- Routes inside a draft
-- ============================================================================

function Editor:CreateRoute(packageId, routeId, name)
    local draft = self:GetDraft(packageId)
    if not draft then return nil, L["ROUTE_ERR_NO_DRAFT"] end

    if not Schema.IsValidId(routeId) then
        return nil, string.format(L["ROUTE_ERR_BAD_ID"], tostring(routeId))
    end
    for _, route in ipairs(draft.routes) do
        if route.routeId == routeId then
            return nil, string.format(L["ROUTE_ERR_ID_TAKEN"], routeId)
        end
    end
    if #draft.routes >= Schema.LIMITS.maxRoutesPerPackage then
        return nil, string.format(L["ROUTE_ERR_TOO_MANY_ROUTES"], Schema.LIMITS.maxRoutesPerPackage)
    end

    local level = (UnitLevel and UnitLevel("player")) or 1

    local route = {
        routeId = routeId,
        name = name or routeId,
        levelMin = level,
        levelMax = math.min(255, level + 10),
        steps = {},
        nextStepNumber = 1,
    }
    draft.routes[#draft.routes + 1] = route
    return route
end

-- A copy of an existing route, under a new id. Every step keeps its own id
-- inside the copy - ids only have to be unique within a route, and keeping
-- them makes the copy diff cleanly against the original.
function Editor:DuplicateRoute(packageId, routeId, newRouteId, newName)
    local source, draft = self:GetRoute(packageId, routeId)
    if not source then return nil, L["ROUTE_ERR_NO_ROUTE"] end

    if not Schema.IsValidId(newRouteId) then
        return nil, string.format(L["ROUTE_ERR_BAD_ID"], tostring(newRouteId))
    end
    for _, route in ipairs(draft.routes) do
        if route.routeId == newRouteId then
            return nil, string.format(L["ROUTE_ERR_ID_TAKEN"], newRouteId)
        end
    end
    if #draft.routes >= Schema.LIMITS.maxRoutesPerPackage then
        return nil, string.format(L["ROUTE_ERR_TOO_MANY_ROUTES"], Schema.LIMITS.maxRoutesPerPackage)
    end

    local copy = Editor.DeepCopy(source)
    copy.routeId = newRouteId
    copy.name = newName or ((source.name or routeId) .. " (copy)")

    draft.routes[#draft.routes + 1] = copy
    return copy
end

function Editor:DeleteRoute(packageId, routeId)
    local draft = self:GetDraft(packageId)
    if not draft then return false end

    for i, route in ipairs(draft.routes) do
        if route.routeId == routeId then
            table.remove(draft.routes, i)
            return true
        end
    end
    return false
end

-- A plain recursive copy. Route data holds nothing but tables, numbers,
-- strings and booleans - the validator guarantees it - so there is nothing
-- here about metatables or functions.
function Editor.DeepCopy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = Editor.DeepCopy(v) end
    return out
end

-- ============================================================================
-- Steps
-- ============================================================================

-- Ids are handed out from a counter stored on the route, so removing a step
-- never frees its id. Older drafts have no counter; derive one from the
-- highest id present, which is the same answer.
local function NextStepId(route)
    local number = tonumber(route.nextStepNumber)
    if not number then
        number = 1
        for _, step in ipairs(route.steps) do
            local used = tonumber(tostring(step.stepId):match("^s(%d+)$"))
            if used and used >= number then number = used + 1 end
        end
    end

    route.nextStepNumber = number + 1
    return string.format("s%d", number)
end
Editor.NextStepId = NextStepId

-- Add a step. `position` inserts before that index; nil appends.
function Editor:AddStep(packageId, routeId, fields, position)
    local route = self:GetRoute(packageId, routeId)
    if not route then return nil, L["ROUTE_ERR_NO_ROUTE"] end

    if #route.steps >= Schema.LIMITS.maxStepsPerRoute then
        return nil, string.format(L["ROUTE_ERR_TOO_MANY_STEPS"], Schema.LIMITS.maxStepsPerRoute)
    end

    fields = fields or {}
    if not Schema.STEP_KINDS[fields.kind] then
        return nil, string.format(L["ROUTE_ERR_BAD_KIND"], tostring(fields.kind))
    end

    local step = {stepId = NextStepId(route)}
    for key, value in pairs(fields) do
        if key ~= "stepId" then step[key] = value end
    end

    if type(position) == "number" and position >= 1 and position <= #route.steps then
        table.insert(route.steps, math.floor(position), step)
    else
        route.steps[#route.steps + 1] = step
    end

    return step
end

function Editor:DuplicateStep(packageId, routeId, stepId)
    local step, index, route = self:GetStep(packageId, routeId, stepId)
    if not step then return nil, L["ROUTE_ERR_NO_STEP"] end

    if #route.steps >= Schema.LIMITS.maxStepsPerRoute then
        return nil, string.format(L["ROUTE_ERR_TOO_MANY_STEPS"], Schema.LIMITS.maxStepsPerRoute)
    end

    local copy = Editor.DeepCopy(step)
    copy.stepId = NextStepId(route)
    table.insert(route.steps, index + 1, copy)
    return copy
end

function Editor:RemoveStep(packageId, routeId, stepId)
    local step, index, route = self:GetStep(packageId, routeId, stepId)
    if not step then return false end

    table.remove(route.steps, index)

    -- Anything that referred to it now points at nothing. Rather than leave a
    -- dangling reference for the publisher to reject, the references are
    -- removed and reported, so the author sees what the deletion cost.
    local broken = {}
    for _, other in ipairs(route.steps) do
        for _, listName in ipairs({"requires", "completeWhen"}) do
            local list = other[listName]
            if list then
                for i = #list, 1, -1 do
                    local cond = list[i]
                    if type(cond) == "table" and cond.type == "stepDone" and cond.stepId == stepId then
                        table.remove(list, i)
                        broken[#broken + 1] = other.stepId
                    end
                end
                if #list == 0 then other[listName] = nil end
            end
        end

        if other.branch then
            for i = #other.branch, 1, -1 do
                if other.branch[i].target == stepId then
                    table.remove(other.branch, i)
                    broken[#broken + 1] = other.stepId
                end
            end
            if #other.branch == 0 then other.branch = nil end
        end
    end

    return true, broken
end

-- Move a step by `delta` places. Returns the new index.
function Editor:MoveStep(packageId, routeId, stepId, delta)
    local step, index, route = self:GetStep(packageId, routeId, stepId)
    if not step then return nil end

    local target = index + (tonumber(delta) or 0)
    if target < 1 or target > #route.steps or target == index then return nil end

    table.remove(route.steps, index)
    table.insert(route.steps, target, step)
    return target
end

-- Move a step to an absolute position, for drag-free reordering by number.
function Editor:MoveStepTo(packageId, routeId, stepId, target)
    local step, index, route = self:GetStep(packageId, routeId, stepId)
    if not step then return nil end

    target = math.max(1, math.min(math.floor(tonumber(target) or index), #route.steps))
    if target == index then return index end

    table.remove(route.steps, index)
    table.insert(route.steps, target, step)
    return target
end

-- Steps to the place of another, in the order they had: what a drag in the
-- Studio does, with one step chosen or several. `target` is the index of the
-- row they are dropped on; dropped below themselves they end on that row,
-- above it they start there. Returns the new index of the first, or nil
-- when nothing moved.
function Editor:MoveStepsTo(packageId, routeId, stepIds, target)
    local route = self:GetRoute(packageId, routeId)
    if not route or type(stepIds) ~= "table" then return nil end
    local chosen = {}
    for _, id in ipairs(stepIds) do chosen[id] = true end
    local block, rest, first, last = {}, {}, nil, nil
    for i, step in ipairs(route.steps) do
        if chosen[step.stepId] then
            block[#block + 1] = step
            first, last = first or i, i
        else
            rest[#rest + 1] = step
        end
    end
    target = math.floor(tonumber(target) or 0)
    if #block == 0 or target < 1 or target > #route.steps or (target >= first and target <= last) then
        return nil
    end
    local at = target > last and (target - #block + 1) or target
    for i, step in ipairs(block) do table.insert(rest, at + i - 1, step) end
    route.steps = rest
    return at
end

-- ============================================================================
-- Editing one step's fields
-- ============================================================================
-- Every write goes through here, so there is one place that knows what a field
-- is allowed to be. The UI passes text from an edit box; this is what turns it
-- into a number, a nil or a refusal.

local STEP_FIELDS = {
    kind      = {kind = "enum"},
    map       = {kind = "number", min = 1, max = 999999, integer = true},
    x         = {kind = "number", min = 0, max = 100},
    y         = {kind = "number", min = 0, max = 100},
    questId   = {kind = "number", min = 1, max = 99999999, integer = true},
    objective = {kind = "number", min = 1, max = 32, integer = true},
    text       = {kind = "string", maxLength = Schema.LIMITS.maxTextLength},
    optional   = {kind = "boolean"},
    repeatable = {kind = "boolean"},
}

-- The extended fields are described once, in Schema.STEP_EXTRA_FIELDS, and
-- folded in here rather than written out a second time. A second list would
-- drift, and the way it would drift is that the editor would offer a field the
-- validator has never heard of.
for name, spec in pairs(Schema.STEP_EXTRA_FIELDS) do
    STEP_FIELDS[name] = {
        kind = spec.kind,
        min = spec.min, max = spec.max,
        maxLength = spec.maxLength,
        integer = spec.integer,
        extra = true,
    }
end

Editor.STEP_FIELDS = STEP_FIELDS

-- Which extended fields are worth showing for a given kind. A form that
-- offered all eleven on every step would bury the two that matter.
--
-- `required` lists what validation will insist on, so the form can mark it.
local KIND_FIELDS = {
    BUY        = {required = {"itemId"}, optional = {"count", "npcId"}},
    COLLECT    = {required = {"itemId"}, optional = {"count"}},
    EQUIP      = {required = {"itemId"}},
    TRAIN      = {required = {"spellId"}, optional = {"npcId"}},
    SKILL      = {required = {"skill", "skillLevel"}},
    BIND       = {required = {"bindLocation"}, optional = {"npcId"}},
    GRIND      = {required = {"level"}},
    REPUTATION = {required = {"factionId", "standing"}},
    -- Manual kinds where the detail is only there to make the line useful.
    VENDOR     = {optional = {"itemId", "count", "npcId"}},
    TRAINER    = {optional = {"spellId", "npcId"}},
    HEARTH     = {optional = {"bindLocation"}},
    USE        = {optional = {"itemId", "count"}},
    TARGET     = {optional = {"npcId", "count"}},
    GOSSIP     = {optional = {"gossip", "npcId"}},
    REPAIR     = {optional = {"npcId"}},
    FLIGHTPATH = {optional = {"npcId"}},
    FLIGHT     = {optional = {"destination", "npcId"}},
    DUNGEON    = {optional = {"level"}},
}

-- Returns two lists: the fields this kind requires, and the ones it may carry.
function Editor:FieldsForKind(kind)
    local entry = KIND_FIELDS[kind]
    if not entry then return {}, {} end
    return entry.required or {}, entry.optional or {}
end

-- Turn whatever the UI has into the stored type, or say why not.
-- An empty string clears the field, which is how a form removes a value.
local function Coerce(field, value)
    if value == nil then return nil, nil, true end

    if field.kind == "string" then
        if type(value) ~= "string" then value = tostring(value) end
        value = value:gsub("^%s+", ""):gsub("%s+$", "")
        if value == "" then return nil, nil, true end
        if #value > field.maxLength then
            return nil, string.format(L["ROUTE_ERR_TOO_LONG"], field.maxLength)
        end
        return value, nil, true
    end

    if field.kind == "boolean" then
        if type(value) == "boolean" then return value or nil, nil, true end
        return nil, nil, true
    end

    if field.kind == "enum" then
        if not Schema.STEP_KINDS[value] then
            return nil, string.format(L["ROUTE_ERR_BAD_KIND"], tostring(value))
        end
        return value, nil, true
    end

    -- number
    if type(value) == "string" then
        value = value:gsub("^%s+", ""):gsub("%s+$", "")
        if value == "" then return nil, nil, true end
        -- A comma is what a German keyboard produces for a decimal point, and
        -- refusing "45,2" over that would be a silly thing to do to an author.
        value = value:gsub(",", ".")
        value = tonumber(value)
        if not value then return nil, L["ROUTE_ERR_NOT_A_NUMBER"] end
    elseif type(value) ~= "number" then
        return nil, L["ROUTE_ERR_NOT_A_NUMBER"]
    end

    if value ~= value then return nil, L["ROUTE_ERR_NOT_A_NUMBER"] end
    if field.integer then value = math.floor(value) end
    if field.min and value < field.min then
        return nil, string.format(L["ROUTE_ERR_OUT_OF_RANGE"], field.min, field.max)
    end
    if field.max and value > field.max then
        return nil, string.format(L["ROUTE_ERR_OUT_OF_RANGE"], field.min, field.max)
    end

    -- Coordinates are stored at the precision the format keeps, here rather
    -- than at export, so what is shown and what ships are the same numbers.
    if field.max == 100 and field.min == 0 then
        value = math.floor(value * 100 + 0.5) / 100
    end

    return value, nil, true
end
Editor.Coerce = Coerce

-- Returns ok, error.
function Editor:SetStepField(packageId, routeId, stepId, fieldName, value)
    local step = self:GetStep(packageId, routeId, stepId)
    if not step then return false, L["ROUTE_ERR_NO_STEP"] end

    local field = STEP_FIELDS[fieldName]
    if not field then return false, L["ROUTE_ERR_NO_FIELD"] end

    local coerced, err = Coerce(field, value)
    if err then return false, err end

    step[fieldName] = coerced

    -- x and y are one thing. Clearing one clears the other, because a step
    -- with half a position is the one shape the validator refuses and the one
    -- an author cannot see in a form.
    if (fieldName == "x" or fieldName == "y") and coerced == nil then
        step.x, step.y = nil, nil
    end

    -- `repeatable` only means anything on a quest step, and the validator says
    -- so. Changing the kind to something without a quest would otherwise leave
    -- a flag behind that makes the step refuse to publish, with an error about
    -- a field the author cannot see in the form any more.
    if fieldName == "kind" then
        local kindDef = Schema.STEP_KINDS[coerced]
        if kindDef and not kindDef.needsQuest then
            step.repeatable = nil
        end

        -- Same reasoning for the extended fields: a BUY step turned into a
        -- NOTE keeps an itemId the form no longer shows and the validator no
        -- longer expects. Anything the new kind neither needs nor offers is
        -- dropped, so what is stored is what the author can see.
        local required, optional = self:FieldsForKind(coerced)
        local keep = {}
        for _, name in ipairs(required) do keep[name] = true end
        for _, name in ipairs(optional) do keep[name] = true end

        for name in pairs(Schema.STEP_EXTRA_FIELDS) do
            if not keep[name] then step[name] = nil end
        end
    end

    return true
end

-- Take the position from where the character is standing. Only offered when
-- the client actually answers; manual entry is always there regardless.
function Editor:CapturePosition(packageId, routeId, stepId)
    if not Probe().position then return false, L["ROUTE_ERR_NO_POSITION_API"] end

    local step = self:GetStep(packageId, routeId, stepId)
    if not step then return false, L["ROUTE_ERR_NO_STEP"] end

    local x, y, mapId = QM:GetPlayerPosition(true)
    if not (x and y and mapId) then return false, L["ROUTE_ERR_NO_POSITION"] end

    -- 0-1 from the client, 0-100 in route data. The one conversion.
    step.map = mapId
    step.x = math.floor(x * 10000 + 0.5) / 100
    step.y = math.floor(y * 10000 + 0.5) / 100
    return true, nil, step
end

function Editor:ClearPosition(packageId, routeId, stepId)
    local step = self:GetStep(packageId, routeId, stepId)
    if not step then return false end
    step.map, step.x, step.y = nil, nil, nil
    return true
end

-- ============================================================================
-- Conditions on a step
-- ============================================================================

-- Which list a condition lives in. Two names, so the UI cannot pass a typo -
-- and "branch:<n>", what branch n of the step waits for (2.16.0, the Studio).
local LISTS = {requires = true, completeWhen = true}

-- The list itself (made when `create`), and what tidies it away once empty. A
-- branch keeps its list: without conditions it is taken by every player, which
-- is what the data then says, and what the Studio then shows.
local function ResolveList(step, listName, create)
    if LISTS[listName] then
        if create and not step[listName] then step[listName] = {} end
        return step[listName], function()
            if step[listName] and #step[listName] == 0 then step[listName] = nil end
        end
    end
    local n = type(listName) == "string" and tonumber(listName:match("^branch:(%d+)$"))
    local branch = n and type(step.branch) == "table" and step.branch[n]
    if type(branch) ~= "table" then return nil end
    if create and type(branch.when) ~= "table" then branch.when = {} end
    return branch.when, function() end
end
Editor.ResolveList = ResolveList

function Editor:AddCondition(packageId, routeId, stepId, listName, conditionType)
    local step = self:GetStep(packageId, routeId, stepId)
    if not step then return nil, LISTS[listName] and L["ROUTE_ERR_NO_STEP"] or L["ROUTE_ERR_NO_FIELD"] end

    local def = Schema.CONDITION_TYPES[conditionType]
    if not def then return nil, string.format(L["ROUTE_ERR_BAD_CONDITION"], tostring(conditionType)) end

    local list = ResolveList(step, listName, true)
    if not list then return nil, L["ROUTE_ERR_NO_FIELD"] end
    if #list >= Schema.LIMITS.maxConditionsPerStep then
        return nil, string.format(L["ROUTE_ERR_TOO_MANY_CONDITIONS"], Schema.LIMITS.maxConditionsPerStep)
    end

    local cond = {type = conditionType}

    -- Start a new condition with something usable rather than an empty shell
    -- the validator will immediately reject.
    if conditionType == "level" then cond.min = (UnitLevel and UnitLevel("player")) or 1 end
    if conditionType == "questInLog" or conditionType == "questReady" or conditionType == "questFailed"
        or conditionType == "questTurnedIn" or conditionType == "questObjective" then
        cond.questId = step.questId or 1
        if conditionType == "questObjective" then cond.index = step.objective or 1 end
    end
    if conditionType == "nearPoint" then cond.radius = 20 end
    if conditionType == "onMap" then cond.map = step.map or 1 end
    if conditionType == "hasItem" then cond.itemId = 1; cond.count = 1 end
    -- 2.15.0: what counts since the step began, and the bags
    if conditionType == "moneyGained" or conditionType == "moneySpent" then cond.copper = 1 end
    if conditionType == "freeBagSlots" then cond.count = 4 end
    if conditionType == "notHasItem" then cond.itemId = step.itemId or 1 end
    if conditionType == "faction" then
        cond.value = (UnitFactionGroup and select(1, UnitFactionGroup("player"))) or "Alliance"
    end
    if conditionType == "race" then
        cond.value = (UnitRace and select(2, UnitRace("player"))) or "Human"
    end
    if conditionType == "class" then
        cond.value = (UnitClass and select(2, UnitClass("player"))) or "WARRIOR"
    end
    if conditionType == "stepDone" then
        -- Default to the step before this one, which is what is nearly always
        -- meant, and is at least a reference that resolves.
        local _, index, route = self:GetStep(packageId, routeId, stepId)
        local previous = index and index > 1 and route.steps[index - 1]
        cond.stepId = previous and previous.stepId or stepId
    end

    list[#list + 1] = cond
    return cond, nil, #list
end

function Editor:SetConditionField(packageId, routeId, stepId, listName, conditionIndex, fieldName, value)
    local step = self:GetStep(packageId, routeId, stepId)
    if not step then return false, LISTS[listName] and L["ROUTE_ERR_NO_STEP"] or L["ROUTE_ERR_NO_FIELD"] end

    local list = ResolveList(step, listName, false)
    if not list and not LISTS[listName] then return false, L["ROUTE_ERR_NO_FIELD"] end
    local cond = list and list[conditionIndex]
    if not cond then return false, L["ROUTE_ERR_NO_CONDITION"] end

    local def = Schema.CONDITION_TYPES[cond.type]
    local spec = def and def.fields[fieldName]
    if not spec then return false, L["ROUTE_ERR_NO_FIELD"] end

    -- The schema describes the field; reuse that description rather than
    -- keeping a second one here that can drift out of step with it.
    local coerced, err = Coerce({
        kind = spec.kind,
        min = spec.min, max = spec.max,
        maxLength = spec.maxLength or Schema.LIMITS.maxIdLength,
        integer = (spec.kind == "number" and fieldName ~= "x" and fieldName ~= "y"),
    }, value)
    if err then return false, err end

    if coerced == nil and spec.required then
        return false, string.format(L["ROUTE_ERR_FIELD_REQUIRED"], fieldName)
    end

    -- A field with a fixed list of values takes only those
    if coerced ~= nil and spec.oneOf then
        local allowed = false
        for _, option in ipairs(spec.oneOf) do
            if option == coerced then allowed = true break end
        end
        if not allowed then
            return false, string.format(L["ROUTE_ERR_ONE_OF"], fieldName, table.concat(spec.oneOf, ", "))
        end
    end

    cond[fieldName] = coerced
    return true
end

function Editor:RemoveCondition(packageId, routeId, stepId, listName, conditionIndex)
    local step = self:GetStep(packageId, routeId, stepId)
    if not step then return false end
    local list, tidy = ResolveList(step, listName, false)
    if not (list and list[conditionIndex]) then return false end

    table.remove(list, conditionIndex)
    tidy()
    return true
end

-- ============================================================================
-- Branches: a jump to another step of the route when their conditions hold
-- ============================================================================
-- In the data since the start (Schema, Codec, Engine), with no place to write
-- them until the Studio (2.16.0). A new one points at the step after the next
-- and waits for the player's level, so it is never a jump everybody takes by
-- accident; the Studio shows both, to be changed.

local function BranchTargetOk(route, step, target)
    if not Schema.IsValidId(target) or target == step.stepId then return false end
    for _, other in ipairs(route.steps) do
        if other.stepId == target then return true end
    end
    return false
end

function Editor:AddBranch(packageId, routeId, stepId, target)
    local step, index, route = self:GetStep(packageId, routeId, stepId)
    if not step then return nil, L["ROUTE_ERR_NO_STEP"] end
    if step.branch and #step.branch >= Schema.LIMITS.maxBranchesPerStep then
        return nil, string.format(L["ROUTE_ERR_TOO_MANY_CONDITIONS"], Schema.LIMITS.maxBranchesPerStep)
    end
    if target == nil then
        local later = route.steps[index + 2] or route.steps[index + 1] or route.steps[index - 1]
        target = later and later.stepId
    end
    if not BranchTargetOk(route, step, target) then return nil, L["ROUTE_ERR_NO_STEP"] end
    step.branch = step.branch or {}
    local branch = {target = target,
        when = {{type = "level", min = (UnitLevel and UnitLevel("player")) or 1}}}
    step.branch[#step.branch + 1] = branch
    return branch, nil, #step.branch
end

function Editor:SetBranchTarget(packageId, routeId, stepId, branchIndex, target)
    local step, _, route = self:GetStep(packageId, routeId, stepId)
    local branch = step and step.branch and step.branch[branchIndex]
    if not branch then return false, L["ROUTE_ERR_NO_STEP"] end
    if not BranchTargetOk(route, step, target) then return false, L["ROUTE_ERR_NO_STEP"] end
    branch.target = target
    return true
end

function Editor:RemoveBranch(packageId, routeId, stepId, branchIndex)
    local step = self:GetStep(packageId, routeId, stepId)
    if not (step and step.branch and step.branch[branchIndex]) then return false end
    table.remove(step.branch, branchIndex)
    if #step.branch == 0 then step.branch = nil end
    return true
end

-- ============================================================================
-- Validation, per step
-- ============================================================================

-- Errors for one step, in the editor, while it is being written. Same
-- validator the publisher uses.
function Editor:ValidateStep(packageId, routeId, stepId)
    local step, _, route = self:GetStep(packageId, routeId, stepId)
    if not step then return false, {L["ROUTE_ERR_NO_STEP"]} end

    local allIds, otherIds = {}, {}
    for _, other in ipairs(route.steps) do
        allIds[other.stepId] = true
        if other ~= step then otherIds[other.stepId] = true end
    end

    return Schema.ValidateStepAlone(step, otherIds, allIds)
end

-- Errors for every step of a route, keyed by stepId, so the list can mark the
-- ones that need attention without validating each on its own.
function Editor:ValidateRoute(packageId, routeId)
    local route = self:GetRoute(packageId, routeId)
    if not route then return {}, 0 end

    local allIds = {}
    for _, step in ipairs(route.steps) do allIds[step.stepId] = true end

    local byStep, count = {}, 0
    for _, step in ipairs(route.steps) do
        local otherIds = {}
        for id in pairs(allIds) do
            if id ~= step.stepId then otherIds[id] = true end
        end

        local ok, errors = Schema.ValidateStepAlone(step, otherIds, allIds)
        if not ok then
            byStep[step.stepId] = errors
            count = count + 1
        end
    end

    return byStep, count
end

-- ============================================================================
-- Package metadata
-- ============================================================================

local PACKAGE_FIELDS = {
    name      = {kind = "string", maxLength = Schema.LIMITS.maxNameLength},
    author    = {kind = "string", maxLength = Schema.LIMITS.maxNameLength},
    publisher = {kind = "string", maxLength = Schema.LIMITS.maxNameLength},
    language  = {kind = "string", maxLength = 8},
    productId = {kind = "id"},
    authorId  = {kind = "id"},
    origin    = {kind = "string", maxLength = Schema.LIMITS.maxNameLength},
    synthetic = {kind = "boolean"},
}
Editor.PACKAGE_FIELDS = PACKAGE_FIELDS

function Editor:SetPackageField(packageId, fieldName, value)
    local draft = self:GetDraft(packageId)
    if not draft then return false, L["ROUTE_ERR_NO_DRAFT"] end

    local field = PACKAGE_FIELDS[fieldName]
    if not field then return false, L["ROUTE_ERR_NO_FIELD"] end

    if field.kind == "id" then
        if value == nil or value == "" then
            draft[fieldName] = nil
            return true
        end
        if not Schema.IsValidId(value) then
            return false, string.format(L["ROUTE_ERR_BAD_ID"], tostring(value))
        end
        draft[fieldName] = value
        return true
    end

    local coerced, err = Coerce(field, value)
    if err then return false, err end

    draft[fieldName] = coerced
    return true
end

local ROUTE_FIELDS = {
    name        = {kind = "string", maxLength = Schema.LIMITS.maxNameLength},
    description = {kind = "string", maxLength = Schema.LIMITS.maxNameLength},
    faction     = {kind = "string", maxLength = 16},
    levelMin    = {kind = "number", min = 1, max = 255, integer = true},
    levelMax    = {kind = "number", min = 1, max = 255, integer = true},
}
Editor.ROUTE_FIELDS = ROUTE_FIELDS

function Editor:SetRouteField(packageId, routeId, fieldName, value)
    local route = self:GetRoute(packageId, routeId)
    if not route then return false, L["ROUTE_ERR_NO_ROUTE"] end

    local field = ROUTE_FIELDS[fieldName]
    if not field then return false, L["ROUTE_ERR_NO_FIELD"] end

    local coerced, err = Coerce(field, value)
    if err then return false, err end

    route[fieldName] = coerced

    -- Keep the level range the right way round rather than refusing the edit:
    -- an author typing a new range types one end first, and rejecting that
    -- half-typed state would make the field impossible to change.
    if fieldName == "levelMin" and coerced and route.levelMax and coerced > route.levelMax then
        route.levelMax = coerced
    elseif fieldName == "levelMax" and coerced and route.levelMin and coerced < route.levelMin then
        route.levelMin = coerced
    end

    return true
end

-- ============================================================================
-- Drafts: create, copy, publish
-- ============================================================================

function Editor:CreateDraft(packageId, name)
    if not Schema.IsValidId(packageId) then
        return nil, string.format(L["ROUTE_ERR_BAD_ID"], tostring(packageId))
    end

    local store = DraftStore(true)
    if not store then return nil, L["ROUTE_ERR_NO_DB"] end

    if store.packages[packageId] then
        return nil, string.format(L["ROUTE_ERR_ID_TAKEN"], packageId)
    end

    store.packages[packageId] = {
        schemaVersion = Schema.SCHEMA_VERSION,
        packageId = packageId,
        contentVersion = 1,
        name = name or packageId,
        author = (UnitName and UnitName("player")) or "unknown",
        language = QM.activeLocale or "enUS",
        -- Everything starts marked as a demo. The flag comes off deliberately,
        -- once the route has actually been walked - until then it must not be
        -- able to pass for finished content, and it is labelled everywhere.
        synthetic = true,
        client = {
            flavor = QM.gameVersion,
            interfaceMin = QM.interfaceVersion,
        },
        routes = {},
    }

    return store.packages[packageId]
end

function Editor:DeleteDraft(packageId)
    local store = DraftStore(false)
    if not (store and store.packages[packageId]) then return false end

    if Routes.Author and Routes.Author.current
        and Routes.Author.current.packageId == packageId then
        Routes.Author:StopRecording()
    end

    store.packages[packageId] = nil
    return true
end

-- Copy a package out of the library into a draft, so it can be edited.
--
-- This is rule 1 in practice. Editing an installed package in place would
-- mean two people have different content under the same id and version; taking
-- a copy makes the divergence visible instead. The copy gets a new id by
-- default, because it is a different thing now.
function Editor:AdoptForEditing(packageId, newPackageId, contentVersion)
    local pkg = Library:GetVersion(packageId, contentVersion)
    if not pkg then return nil, L["ROUTE_ERR_NO_PACKAGE"] end

    newPackageId = newPackageId or (packageId .. ".edit")
    if not Schema.IsValidId(newPackageId) then
        return nil, string.format(L["ROUTE_ERR_BAD_ID"], tostring(newPackageId))
    end

    local store = DraftStore(true)
    if not store then return nil, L["ROUTE_ERR_NO_DB"] end
    if store.packages[newPackageId] then
        return nil, string.format(L["ROUTE_ERR_ID_TAKEN"], newPackageId)
    end

    -- Through the codec, so the copy is provably a package and shares no table
    -- with the installed one. Editing the draft must not reach into a package
    -- somebody may be playing right now.
    local text = Codec.Encode(pkg)
    local copy = text and Codec.Decode(text)
    if not copy then return nil, L["ROUTE_ERR_COPY_FAILED"] end

    copy.packageId = newPackageId

    -- Say what this is a fork of, precisely. The source's own `origin` is
    -- free text somebody typed about where *their* content came from; keeping
    -- it here would claim their provenance for a copy that is about to diverge
    -- from it. Naming the package and version this was taken from is the one
    -- thing that is actually true of the copy.
    copy.origin = string.format("forked from %s v%d",
        pkg.packageId, pkg.contentVersion or 0)
    copy.forkedFrom = nil   -- not a schema field; nothing carries it

    -- A copy of somebody else's content is not a published thing until its new
    -- owner says so. Back to version 1, and marked as a demo again.
    copy.contentVersion = 1
    copy.synthetic = true

    store.packages[newPackageId] = copy
    return copy
end

-- Validate a draft exactly as publishing would, without changing anything.
-- Returns ok, errors, warnings, text, stepErrors.
function Editor:Check(packageId)
    local draft = self:GetDraft(packageId)
    if not draft then return false, {L["ROUTE_ERR_NO_DRAFT"]} end

    -- Per-step errors first, so the editor can mark the offending rows even
    -- when the package-level failure is something else entirely.
    local stepErrors = {}
    for _, route in ipairs(draft.routes) do
        local byStep = self:ValidateRoute(packageId, route.routeId)
        for stepId, errors in pairs(byStep) do
            stepErrors[route.routeId] = stepErrors[route.routeId] or {}
            stepErrors[route.routeId][stepId] = errors
        end
    end

    -- Then the round trip a customer will put it through: a draft that cannot
    -- survive encoding and decoding fails here, in front of its author.
    local text, encodeError = Codec.Encode(draft)
    if not text then return false, {tostring(encodeError)}, {}, nil, stepErrors end

    local decoded, decodeErrors = Codec.Decode(text)
    if not decoded then return false, decodeErrors, {}, nil, stepErrors end

    local ok, errors, warnings = Schema.ValidatePackage(decoded)
    return ok, errors, warnings, text, stepErrors
end

-- Publish a draft into the library so it can be played and exported.
--
-- Publishing always moves the content version forward past whatever is already
-- installed under that id. A player who tested version 3 and an author who
-- edited version 3 must not both call the result version 3.
function Editor:Publish(packageId)
    local draft = self:GetDraft(packageId)
    if not draft then return false, {L["ROUTE_ERR_NO_DRAFT"]} end

    local installed = Library:Get(packageId)
    if installed and installed.contentVersion then
        if (draft.contentVersion or 1) <= installed.contentVersion then
            draft.contentVersion = installed.contentVersion + 1
        end
    end

    -- A build id, so a support conversation can name exactly this export.
    -- Metadata, not proof of anything (see the handoff document).
    draft.buildId = string.format("b%d", time())

    local ok, errors, warnings, text, stepErrors = self:Check(packageId)
    if not ok then return false, errors, warnings, stepErrors end

    local stored, pkg, storeErrors = Library:Store(Codec.Decode(text), "draft")
    if not stored then return false, storeErrors, warnings, stepErrors end

    return true, {}, warnings, nil, pkg
end

-- ============================================================================
-- Quest lookup for the step forms
-- ============================================================================
-- Uses QuestMaster's existing database, so the editor offers the quests the
-- addon can actually navigate to, rather than a list typed from elsewhere.

-- ============================================================================
-- For the Route Studio (Modules\Routes\Studio.lua)
-- ============================================================================

-- Money as gold, silver and copper (three boxes) and back
function Editor.MoneyParts(copper)
    copper = math.max(0, math.floor(tonumber(copper) or 0))
    return math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
end

function Editor.MoneyFromParts(gold, silver, copper)
    local function N(v) return math.max(0, math.floor(tonumber(v) or 0)) end
    return N(gold) * 10000 + N(silver) * 100 + N(copper)
end

-- Undo: the route's steps as they were, and back (Alenya's Guides Writer has undo; so does the Studio)
function Editor:Snapshot(packageId, routeId)
    local route = self:GetRoute(packageId, routeId)
    if not route then return nil end
    return {steps = Editor.DeepCopy(route.steps), nextStepNumber = route.nextStepNumber}
end

function Editor:Restore(packageId, routeId, snapshot)
    local route = self:GetRoute(packageId, routeId)
    if not (route and type(snapshot) == "table" and type(snapshot.steps) == "table") then return false end
    route.steps = Editor.DeepCopy(snapshot.steps)
    route.nextStepNumber = snapshot.nextStepNumber
    return true
end

-- Copy and paste a step: what is copied is the step without its id (a pasted one gets a new one)
function Editor:CopyStep(packageId, routeId, stepId)
    local step = self:GetStep(packageId, routeId, stepId)
    if not step then return nil end
    local copy = Editor.DeepCopy(step)
    copy.stepId = nil
    return copy
end

function Editor:PasteStep(packageId, routeId, copied, position)
    if type(copied) ~= "table" then return nil, L["ROUTE_ERR_NO_STEP"] end
    return self:AddStep(packageId, routeId, Editor.DeepCopy(copied), position)
end

-- Steps everyone writes, ready to insert (Guidelime's vendor / repair / hearth / fly steps,
-- a player's "sell your junk, then go on"). Texts in the author's language; `needs` names the
-- field the author still has to fill in, which the Studio points at.
Editor.TEMPLATES = {
    {key = "sell", label = "STUDIO_TPL_SELL", steps = {
        {kind = "VENDOR", text = "STUDIO_TPL_SELL_TEXT", completeWhen = {{type = "moneyGained", copper = 1}}}}},
    {key = "repair", label = "STUDIO_TPL_REPAIR", steps = {
        {kind = "REPAIR", text = "STUDIO_TPL_REPAIR_TEXT", completeWhen = {{type = "repairVisited"}}}}},
    {key = "vendor", label = "STUDIO_TPL_VENDOR", steps = {
        {kind = "VENDOR", text = "STUDIO_TPL_VENDOR_TEXT", completeWhen = {{type = "merchantVisited"}}}}},
    {key = "buy", label = "STUDIO_TPL_BUY", needs = "itemId", steps = {
        {kind = "BUY", text = "STUDIO_TPL_BUY_TEXT", count = 1}}},
    {key = "bags", label = "STUDIO_TPL_BAGS", steps = {
        {kind = "NOTE", text = "STUDIO_TPL_BAGS_TEXT", completeWhen = {{type = "freeBagSlots", count = 4}}}}},
    {key = "train", label = "STUDIO_TPL_TRAIN", steps = {
        {kind = "TRAINER", text = "STUDIO_TPL_TRAIN_TEXT"}}},
    {key = "bind", label = "STUDIO_TPL_BIND", needs = "bindLocation", steps = {
        {kind = "BIND", text = "STUDIO_TPL_BIND_TEXT"}}},
    {key = "hearth", label = "STUDIO_TPL_HEARTH", steps = {
        {kind = "HEARTH", text = "STUDIO_TPL_HEARTH_TEXT"}}},
    {key = "fly", label = "STUDIO_TPL_FLY", steps = {
        {kind = "FLIGHT", text = "STUDIO_TPL_FLY_TEXT"}}},
}

-- Insert a template's steps before `position` (nil: at the end). Returns the steps made.
function Editor:InsertTemplate(packageId, routeId, key, position)
    local template
    for _, t in ipairs(Editor.TEMPLATES) do if t.key == key then template = t break end end
    if not template then return nil, L["ROUTE_ERR_NO_STEP"] end
    local made = {}
    for i, spec in ipairs(template.steps) do
        local fields = Editor.DeepCopy(spec)
        if fields.text then fields.text = L[fields.text] end
        local step, err = self:AddStep(packageId, routeId, fields, position and (position + i - 1) or nil)
        if not step then return made, err end
        made[#made + 1] = step
    end
    return made
end

-- Items and NPCs by name (the bundled database), the NPC in the target, the item on the cursor
function Editor:SearchItems(term, limit)
    if not (QM.DB and QM.DB.SearchItems) then return {} end
    local ok, results = pcall(QM.DB.SearchItems, QM.DB, term, limit)
    return ok and results or {}
end

function Editor:SearchNPCs(term, limit)
    if not (QM.DB and QM.DB.SearchNPCs) then return {} end
    local ok, results = pcall(QM.DB.SearchNPCs, QM.DB, term, limit)
    return ok and results or {}
end

function Editor.TargetNpcId()
    if not (UnitExists and UnitExists("target")) or (UnitIsPlayer and UnitIsPlayer("target")) then return nil end
    local guid = UnitGUID and UnitGUID("target")
    if type(guid) ~= "string" then return nil end
    -- in an instance the newest clients hand the GUID out unreadable: splitting it errors there
    local ok, kind, _, _, _, _, id = pcall(strsplit, "-", guid)
    if not ok or (kind ~= "Creature" and kind ~= "Vehicle") then return nil end
    return tonumber(id)
end

function Editor.CursorItemId()
    if not GetCursorInfo then return nil end
    local kind, id = GetCursorInfo()
    if kind == "item" and type(id) == "number" then return id end
    return nil
end

function Editor:SearchQuests(term, limit)
    if type(term) ~= "string" or term == "" then return {} end
    if not QM.SearchQuests then return {} end

    local ok, results = pcall(QM.SearchQuests, QM, term, {maxResults = limit or 20})
    if not ok or type(results) ~= "table" then return {} end
    return results
end

-- The name of a quest, for showing next to an id an author typed. nil means
-- the bundled database does not have it - which is not an error: WoW Forever
-- has its own quests, and a route may legitimately reference one.
function Editor:QuestName(questId)
    if type(questId) ~= "number" then return nil end

    if QM.activeQuests and QM.activeQuests[questId] then
        return QM.activeQuests[questId].title
    end
    if QM.DB and QM.DB.GetQuest then
        local ok, quest = pcall(QM.DB.GetQuest, QM.DB, questId)
        if ok and quest then return quest.name end
    end
    return nil
end
