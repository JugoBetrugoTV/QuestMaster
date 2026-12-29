--[[
    QuestMaster - before the dungeon (2.84.0)
    -----------------------------------------
    The idea from Polestar (fitzforge/polestar, its dungeon heads-up and
    pick-up guide); the code is QuestMaster's own, on the dungeon journal's
    data (Modules\DungeonJournal.lua).

    Near a dungeon's entrance, with quests of that dungeon still to be picked up
    outside - open for this character now, not done, not in the log, given by
    someone with a known place - a card says so before the player goes in: the
    quests, who gives them and how far, "To the nearest giver" (the arrow) and
    "Dungeon journal". A line in the chat with it. Once per dungeon per
    session; not in a fight, not inside an instance.

    Settings > Statistics, the mentor's card: "Quests before a dungeon"
    (reminders.dungeonPickup).
    Nothing here has been seen in a game client.
]]

local addonName, QM = ...
local L = QM.L

local P = {}
QM.DungeonPickup = P

P.NEAR_YARDS = 350        -- this close to an entrance counts as "about to go in"
P.CHECK_SECONDS = 5
P.FIRST_CHECK = 20        -- after the login: the journal's index is built then, not during it
P.SHOW_LINES = 5
P.told = {}

function P:IsOn()
    local r = QM.db and QM.db.profile and QM.db.profile.reminders
    return not (r and r.dungeonPickup == false)
end

local function Journal() return QM.DungeonJournal end

-- The nearest of a list of places, and how far (nil: none on this continent)
local function Nearest(places)
    local best, bestDist
    for _, place in ipairs(places or {}) do
        if place.x and place.y and place.mapId and QM.GetDistanceToPoint then
            local dist = QM:GetDistanceToPoint(place.x, place.y, place.mapId)
            if dist and (not bestDist or dist < bestDist) then best, bestDist = place, dist end
        end
    end
    return best, bestDist
end
P.Nearest = Nearest

-- The quests of a dungeon to pick up outside: {id, title, level, place, dist}, nearest
-- giver first; and how many more open up later (level, a quest before them)
function P:PickupList(dungeon)
    local list, later = {}, 0
    local D, DB = Journal(), QM.DB
    if not (D and D.Quests and dungeon) then return list, later end
    for _, q in ipairs((D:Quests(dungeon))) do
        if q.state == "open" then
            local places = DB and DB.GetQuestStartLocations and DB:GetQuestStartLocations(q.id)
            local place, dist = Nearest(type(places) == "table" and places or nil)
            if not place and type(places) == "table" then place = places[1] end
            -- no known giver outside (inside the dungeon, or an item it drops): nothing to pick up first
            if place and place.x and place.mapId then
                list[#list + 1] = {id = q.id, title = q.title, level = q.level, place = place, dist = dist}
            end
        elseif q.state == "level" or q.state == "prerequisite" then
            later = later + 1
        end
    end
    table.sort(list, function(a, b)
        if (a.dist or math.huge) ~= (b.dist or math.huge) then return (a.dist or math.huge) < (b.dist or math.huge) end
        return tostring(a.title) < tostring(b.title)
    end)
    return list, later
end

-- The dungeon whose entrance is within NEAR_YARDS
function P:NearDungeon()
    local D = Journal()
    if not (D and D.List) then return nil end
    local best, bestDist
    for _, dungeon in ipairs(D:List() or {}) do
        local _, dist = Nearest(dungeon.places)
        if dist and dist <= self.NEAR_YARDS and (not bestDist or dist < bestDist) then best, bestDist = dungeon, dist end
    end
    return best, bestDist
end

local function Busy()
    if _G.InCombatLockdown and _G.InCombatLockdown() then return true end
    if _G.IsInInstance then
        local inside = _G.IsInInstance()
        if inside then return true end
    end
    return false
end

function P:Check()
    if not self:IsOn() or Busy() then return false end
    local dungeon = self:NearDungeon()
    if not dungeon then return false end
    local key = dungeon.areaId or dungeon.name
    if self.told[key] then return false end
    self.told[key] = true
    local list, later = self:PickupList(dungeon)
    if #list == 0 then return false end
    self:Tell(dungeon, list, later)
    return true
end

-- ----------------------------------------------------------------------------
-- Telling it
-- ----------------------------------------------------------------------------

function P:Line(entry)
    local level = entry.level and entry.level > 0 and ("[" .. entry.level .. "] ") or ""
    local far = entry.dist and QM.FormatDistance and ("  |cFFAAAAAA" .. QM:FormatDistance(entry.dist) .. "|r") or ""
    return level .. tostring(entry.title) .. far
end

function P:Tell(dungeon, list, later)
    self.shownDungeon, self.shownList = dungeon, list
    local names = {}
    for i = 1, math.min(3, #list) do names[#names + 1] = list[i].title end
    local more = #list - #names
    print(L["MSG_PREFIX"] .. " " .. string.format(L["DPU_CHAT"], dungeon.name, #list, table.concat(names, ", ")
        .. (more > 0 and (" +" .. more) or "")))
    pcall(self.ShowCard, self, dungeon, list, later)
end

function P:GoToNearest()
    local first = self.shownList and self.shownList[1]
    local D = Journal()
    if not (first and D and D.GoToQuest) then return false end
    return D:GoToQuest(first.id, first.title) and true or false
end

function P:MakeCard()
    if self.card or not CreateFrame then return self.card end
    local UI = QM.UI
    local f = CreateFrame("Frame", "QuestMasterDungeonPickup", UIParent, _G.BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(320, 150)
    f:SetClampedToScreen(true)
    f:SetFrameStrata("HIGH")
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(frame)
        frame:StopMovingOrSizing()
        if QM.NotUserPlaced then QM.NotUserPlaced(frame) end
    end)
    QM.UI.GuildCase(f, 13)
    QM.UI.GuildBand(f, 27)
    QM.UI.GuildBadge(f, "guild_crypt", 26, 10, 5)
    if f.SetBackdrop then
        f:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1})
        f:SetBackdropColor(0.05, 0.05, 0.07, 0.94)
        f:SetBackdropBorderColor(0.55, 0.45, 0.85, 1)
    end
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", 40, -11)
    f.title:SetPoint("RIGHT", -28, 0)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)
    f.body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.body:SetPoint("TOPLEFT", 12, -37)
    f.body:SetPoint("RIGHT", -12, 0)
    f.body:SetJustifyH("LEFT")
    f.body:SetJustifyV("TOP")
    f.close = (UI and UI.CloseButton) and UI.CloseButton(f) or CreateFrame("Button", nil, f)
    f.close:SetPoint("TOPRIGHT", -2, -2)
    f.close:SetScript("OnClick", function() P:HideCard() end)
    f.go = (UI and UI.PlainButton) and UI.PlainButton(f) or CreateFrame("Button", nil, f)
    f.go:SetSize(150, 22)
    f.go:SetPoint("BOTTOMLEFT", 10, 8)
    f.go:SetText(L["DPU_NEAREST"])
    f.go:SetScript("OnClick", function() P:GoToNearest(); P:HideCard() end)
    f.journal = (UI and UI.PlainButton) and UI.PlainButton(f) or CreateFrame("Button", nil, f)
    f.journal:SetSize(140, 22)
    f.journal:SetPoint("BOTTOMRIGHT", -10, 8)
    f.journal:SetText(L["DPU_JOURNAL"])
    f.journal:SetScript("OnClick", function()
        if QM.Hub and QM.Hub.Show then QM.Hub:Show("dungeons") end
        P:HideCard()
    end)
    QM.UI.Notice(f, 240, true)
    f:Hide()
    self.card = f
    return f
end

function P:ShowCard(dungeon, list, later)
    local f = self:MakeCard()
    if not f then return false end
    f.title:SetText(string.format(L["DPU_TITLE"], dungeon.name))
    local lines = {string.format(L["DPU_COUNT"], #list)}
    for i = 1, math.min(self.SHOW_LINES, #list) do lines[#lines + 1] = "\226\128\162 " .. self:Line(list[i]) end
    if #list > self.SHOW_LINES then lines[#lines + 1] = "+" .. (#list - self.SHOW_LINES) end
    if later and later > 0 then lines[#lines + 1] = "|cFF888888" .. string.format(L["DPU_LATER"], later) .. "|r" end
    f.body:SetText(table.concat(lines, "\n"))
    f:SetHeight(78 + math.max(13 * #lines, f.body:GetStringHeight() or 0))
    f:Show()
    return true
end

function P:HideCard()
    if self.card then self.card:Hide() end
end

-- ----------------------------------------------------------------------------
-- Start
-- ----------------------------------------------------------------------------

function P:Initialize()
    if self.started or not (C_Timer and C_Timer.After and C_Timer.NewTicker) then return end
    self.started = true
    C_Timer.After(self.FIRST_CHECK, function()
        P.ticker = C_Timer.NewTicker(P.CHECK_SECONDS, function() pcall(P.Check, P) end)
    end)
end

P:Initialize()
