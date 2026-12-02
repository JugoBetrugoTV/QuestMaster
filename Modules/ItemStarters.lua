--[[
    QuestMaster - quests an item starts, on the world map (3.29.0)

    The map knew the quests NPCs and objects give. A quest only an item starts - a letter a
    creature drops, a parchment in a chest - was nowhere on it. Settings > Map > "Quests an item
    starts" (off until switched on) puts one mark per quest on a zone's map, at one of the places
    of what has the item; its tooltip says the item and who drops it.

    The idea is Questie's (its loot bag for item quest starters); the code is QuestMaster's own.
    The world map only: the guide, the minimap and the overview maps stay as they were.

    Licensed under the GNU General Public License v3.0 or later (see LICENSE)
]]

local _, QM = ...
local L = QM.L

local Starters = {}
QM.ItemStarters = Starters

-- An item more creatures than this drop has no place worth a mark (a world drop)
Starters.MAX_SOURCES = 10
-- Names in the tooltip
Starters.MAX_NAMES = 4

function Starters:Enabled()
    local map = QM.db and QM.db.profile and QM.db.profile.map
    return map ~= nil and map.itemStarters == true
end

local function Filled(list) return type(list) == "table" and #list > 0 end

-- {{id = questId, items = {itemId, ...}}, ...}: the quests nothing but an item starts; built once
function Starters:Index()
    if self.index then return self.index end
    local DB = QM.DB
    local keys = DB and DB.questKeys
    local quests = DB and DB.questData
    if not (keys and type(quests) == "table" and next(quests)) then return {} end
    local index = {}
    for questId, row in pairs(quests) do
        local starts = type(row) == "table" and row[keys.startedBy]
        if type(starts) == "table" and Filled(starts[3]) and not Filled(starts[1]) and not Filled(starts[2]) then
            index[#index + 1] = {id = questId, items = starts[3]}
        end
    end
    table.sort(index, function(a, b) return a.id < b.id end)
    self.index = index
    return index
end

-- What has the items: {{npc = id, item = id} or {object = id, item = id}, ...}; nil: a world drop
function Starters:Sources(items)
    local DB = QM.DB
    local keys = DB.itemKeys
    local out = {}
    for _, itemId in ipairs(items) do
        local row = DB.items and DB.items[itemId]
        if row then
            for _, npcId in ipairs(type(row[keys.npcDrops]) == "table" and row[keys.npcDrops] or {}) do
                if not (DB.blacklist and DB.blacklist.npcs and DB.blacklist.npcs[npcId]) then
                    out[#out + 1] = {npc = npcId, item = itemId}
                end
            end
            for _, objectId in ipairs(type(row[keys.objectDrops]) == "table" and row[keys.objectDrops] or {}) do
                out[#out + 1] = {object = objectId, item = itemId}
            end
        end
    end
    if #out > self.MAX_SOURCES then return nil end
    return out
end

-- The places of one source on a map, added to the list; true when there are any
local function AddPlaces(places, source, mapId)
    local DB = QM.DB
    local spawns
    if source.npc then
        local row = DB.npcData and DB.npcData[source.npc]
        spawns = row and row[DB.npcKeys.spawns]
        if DB.NpcSpawns then spawns = DB:NpcSpawns(source.npc, spawns) end
    else
        local row = DB.objectData and DB.objectData[source.object]
        spawns = row and row[DB.objectKeys.spawns]
    end
    if type(spawns) ~= "table" then return false end
    local any = false
    for zoneId, coords in pairs(spawns) do
        if DB:GetZoneMapId(zoneId) == mapId then
            for _, c in ipairs(coords) do
                -- (-1, -1 stands for "somewhere in this dungeon")
                if c[1] and c[2] and c[1] > 0 and c[2] > 0 and (not DB.PhaseVisible or DB:PhaseVisible(c[3])) then
                    local x, y = DB:MapPoint(zoneId, c[1], c[2])
                    if x and y then
                        places[#places + 1] = {x = x, y = y}
                        any = true
                    end
                end
            end
        end
    end
    return any
end

-- One of the places: the one nearest to the middle of them all (a real place, never a point
-- between two camps)
function Starters.Middle(places)
    local n = #places
    if n == 0 then return nil end
    local sx, sy = 0, 0
    for _, p in ipairs(places) do sx, sy = sx + p.x, sy + p.y end
    sx, sy = sx / n, sy / n
    local best, bestD
    for _, p in ipairs(places) do
        local d = (p.x - sx) ^ 2 + (p.y - sy) ^ 2
        if not bestD or d < bestD then best, bestD = p, d end
    end
    return best
end

-- The marks of one zone's map, in the shape QM:ScanAvailableQuestsForMap gives
function Starters:ForMap(mapId)
    local results = {}
    local DB = QM.DB
    if not (mapId and DB and DB.questData and DB.itemKeys and DB.npcKeys and DB.objectKeys) then return results end
    local keys = DB.questKeys
    local level = QM.PlayerLevel and QM:PlayerLevel() or UnitLevel("player")
    local faction = UnitFactionGroup("player")
    local race = select(2, UnitRace("player"))
    local class = select(2, UnitClass("player"))
    local hideSkipped = QM.Guide ~= nil and not (QM.db.profile.map and QM.db.profile.map.hideSkipped == false)
    for _, entry in ipairs(self:Index()) do
        local questId = entry.id
        local row = DB.questData[questId]
        if row and not QM:IsQuestCompleted(questId) and not QM:IsQuestActive(questId)
                and not (QM.IsQuestHidden and QM:IsQuestHidden(questId))
                and not (hideSkipped and QM.Guide:IsSkipped(questId)) then
            local places, here = {}, {}
            for _, source in ipairs(self:Sources(entry.items) or {}) do
                if AddPlaces(places, source, mapId) then here[#here + 1] = source end
            end
            local place = self.Middle(places)
            -- the quest's own conditions last: they cost the most
            if place and QM:CanAcceptQuest(row, level, faction, race, class)
                    and QM:QuestExistsOnClient(questId) == true then
                results[#results + 1] = {
                    questId = questId, x = place.x, y = place.y, mapId = mapId,
                    title = (DB.QuestTitle and DB:QuestTitle(questId, row[keys.name])) or row[keys.name] or "?",
                    level = row[keys.questLevel] or 1,
                    starter = {item = here[1].item, sources = here, places = #places},
                }
            end
        end
    end
    return results
end

-- The item, and who has it. Names in the client's language (English ones on an English client only)
function Starters:AddTooltip(starter, tooltip)
    local DB = QM.DB
    local locale = GetLocale and GetLocale()
    local english = locale == "enUS" or locale == "enGB"
    local row = DB.items and DB.items[starter.item]
    local name = row and DB:ItemName(starter.item, row[DB.itemKeys.name])
    if name then tooltip:AddLine(string.format(L["ITEM_STARTER_ITEM"], name), 0.95, 0.85, 0.55, true) end
    local names, seen, more = {}, {}, 0
    for _, source in ipairs(starter.sources) do
        local who
        if source.npc then
            who = QM.Targeting and QM.Targeting.NameFor and QM.Targeting:NameFor(source.npc)
        else
            local object = DB.objectData and DB.objectData[source.object]
            who = DB:ObjectName(source.object, english and object and object[DB.objectKeys.name] or nil)
        end
        if who and not seen[who] then
            seen[who] = true
            if #names < self.MAX_NAMES then names[#names + 1] = who else more = more + 1 end
        end
    end
    if #names > 0 then
        local text = table.concat(names, ", ") .. (more > 0 and (" +" .. more) or "")
        tooltip:AddLine(string.format(L["ITEM_STARTER_FROM"], text), 0.85, 0.85, 0.88, true)
    end
    if starter.places > 1 then
        tooltip:AddLine(string.format(L["ITEM_STARTER_PLACES"], starter.places), 0.6, 0.6, 0.65, true)
    end
end
