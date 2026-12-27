--[[
    QuestMaster - the rare alert (2.83.0)
    -------------------------------------
    The idea from Polestar (fitzforge/polestar, its Rares module); the code is
    QuestMaster's own.

    A rare creature near the player - seen by the game's own rare markers on the
    minimap (vignettes, where the client has them: WoW Forever), a name plate,
    the target or the creature under the mouse - brings a small card: its name,
    level and kind, how far, and "Set waypoint" (QuestMaster's arrow to it).
    A sound and a line in the chat with it, each a switch. The same rare is
    told once in RARE_REPEAT seconds; a dead one, one in a dungeon, or a
    player is not. Targeting it from the card would need a protected button:
    the card does not try.

    Settings > Map, card "Rare alert" (profile.rareAlert).
    Nothing here has been seen in a game client.
]]

local addonName, QM = ...
local L = QM.L

local R = {}
QM.RareAlert = R

R.RARE_REPEAT = 300      -- seconds before the same rare is told again
R.SHOW_SECONDS = 15      -- the card closes itself after this (not while the mouse is on it)
R.CLASSES = {rare = true, rareelite = true}
R.recent = {}

-- ----------------------------------------------------------------------------
-- Settings
-- ----------------------------------------------------------------------------

function R:Settings()
    local p = QM.db and QM.db.profile
    return (p and p.rareAlert) or {}
end

function R:IsOn() return self:Settings().enabled ~= false end

local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) end

-- "Creature-0-1-2-3-<npcId>-<spawn>" -> npcId
function R.NpcIdOf(guid)
    if type(guid) ~= "string" or Secret(guid) then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    return tonumber(id)
end

-- ----------------------------------------------------------------------------
-- The decision: alert, or not
-- ----------------------------------------------------------------------------

-- sighting = {npcId, name, level, elite, dead, player, x, y, mapId, source}
function R:Decide(s, now)
    if not (s and self:IsOn()) then return false, "off" end
    if s.player then return false, "player" end
    if s.dead then return false, "dead" end
    if type(s.name) ~= "string" or s.name == "" then return false, "no name" end
    if _G.IsInInstance then
        local inside = _G.IsInInstance()
        if inside then return false, "instance" end
    end
    local key = s.npcId and ("npc:" .. s.npcId) or ("name:" .. s.name)
    local last = self.recent[key]
    if last and now - last < self.RARE_REPEAT then return false, "recent" end
    return true, key
end

function R:Sighting(s)
    local now = GetTime and GetTime() or 0
    local ok, key = self:Decide(s, now)
    if not ok then return false, key end
    self.recent[key] = now
    self:Alert(s)
    return true
end

-- ----------------------------------------------------------------------------
-- Seeing one
-- ----------------------------------------------------------------------------

local function PlayerPlace()
    if QM.GetPlayerPosition then
        local x, y, mapId = QM:GetPlayerPosition(true)
        if x and y and mapId then return x, y, mapId end
    end
    return nil
end

-- A unit (name plate, target, mouse-over)
function R:FromUnit(unit, source)
    if not (unit and _G.UnitExists and _G.UnitExists(unit)) then return nil end
    local class = _G.UnitClassification and _G.UnitClassification(unit)
    if Secret(class) or not self.CLASSES[class] then return nil end
    local name = _G.UnitName and _G.UnitName(unit)
    if Secret(name) then return nil end
    local level = _G.UnitLevel and _G.UnitLevel(unit)
    if Secret(level) then level = nil end
    local dead = _G.UnitIsDead and _G.UnitIsDead(unit)
    if Secret(dead) then dead = nil end
    local player = _G.UnitIsPlayer and _G.UnitIsPlayer(unit)
    if Secret(player) then player = nil end
    local x, y, mapId = PlayerPlace()
    return {npcId = self.NpcIdOf(_G.UnitGUID and _G.UnitGUID(unit)), name = name, level = level,
        elite = class == "rareelite", dead = dead and true or false, player = player and true or false,
        x = x, y = y, mapId = mapId, source = source}
end

function R:CheckUnit(unit, source)
    if not self:IsOn() then return false end
    local s = self:FromUnit(unit, source)
    if not s then return false end
    return self:Sighting(s)
end

-- The game's rare markers (vignettes): a creature behind one is a rare
function R:FromVignette(vignetteGUID)
    local V = C_VignetteInfo
    if not (V and V.GetVignetteInfo) then return nil end
    local ok, info = pcall(V.GetVignetteInfo, vignetteGUID)
    if not ok or type(info) ~= "table" then return nil end
    local npcId = self.NpcIdOf(info.objectGUID)
    if not npcId then return nil end   -- a treasure, or nothing readable
    local name = info.name
    if Secret(name) then return nil end
    local s = {npcId = npcId, name = name, dead = info.isDead and true or false, source = "vignette"}
    local px, py, mapId = PlayerPlace()
    if mapId and V.GetVignettePosition then
        local okPos, pos = pcall(V.GetVignettePosition, vignetteGUID, mapId)
        if okPos and pos and pos.GetXY then
            s.x, s.y = pos:GetXY()
            s.mapId = mapId
        end
    end
    if not s.x then s.x, s.y, s.mapId = px, py, mapId end
    -- its level from the database, where it knows the creature
    if QM.GetNPCLevel then
        local okLevel, level = pcall(QM.GetNPCLevel, QM, npcId)
        if okLevel and type(level) == "number" then s.level = level end
    end
    if QM.IsNPCElite then
        local okElite, elite = pcall(QM.IsNPCElite, QM, npcId)
        s.elite = okElite and elite and true or false
    end
    return s
end

function R:CheckVignette(vignetteGUID)
    if not (self:IsOn() and self:Settings().vignettes ~= false) then return false end
    local s = self:FromVignette(vignetteGUID)
    if not s then return false end
    return self:Sighting(s)
end

function R:ScanVignettes()
    local V = C_VignetteInfo
    if not (V and V.GetVignettes and self:IsOn() and self:Settings().vignettes ~= false) then return 0 end
    local ok, list = pcall(V.GetVignettes)
    local told = 0
    for _, guid in ipairs(ok and type(list) == "table" and list or {}) do
        if self:CheckVignette(guid) then told = told + 1 end
    end
    return told
end

-- ----------------------------------------------------------------------------
-- Telling it
-- ----------------------------------------------------------------------------

function R:Facts(s)
    local kind = s.elite and L["RARE_ELITE"] or L["RARE_KIND"]
    if s.level and s.level > 0 then return string.format(L["RARE_FACTS"], s.level, kind) end
    return kind
end

function R:DistanceText(s)
    if not (s.x and s.mapId and QM.GetDistanceToPoint and QM.FormatDistance) then return nil end
    local yards = QM:GetDistanceToPoint(s.x, s.y, s.mapId)
    if not yards then return nil end
    return QM:FormatDistance(yards)
end

function R:SetWaypoint(s)
    if not (s and s.x and s.y and s.mapId and QM.SetWaypoint) then return false end
    return QM:SetWaypoint(nil, 0, s.x, s.y, s.mapId, string.format(L["RARE_WAYPOINT"], s.name), true) and true or false
end

function R:Alert(s)
    local settings = self:Settings()
    self.last = s
    if settings.chat ~= false then
        local far = self:DistanceText(s)
        print(L["MSG_PREFIX"] .. " " .. string.format(L["RARE_CHAT"], s.name, self:Facts(s))
            .. (far and ("  |cFFAAAAAA" .. far .. "|r") or ""))
    end
    if settings.sound ~= false and _G.PlaySound then
        local kit = _G.SOUNDKIT and _G.SOUNDKIT.RAID_WARNING or 8959
        pcall(_G.PlaySound, kit, "Master")
    end
    if settings.card ~= false then pcall(self.ShowCard, self, s) end
end

-- The card: name, facts, distance, "Set waypoint", a close button
function R:MakeCard()
    if self.card or not CreateFrame then return self.card end
    local f = CreateFrame("Frame", "QuestMasterRareCard", UIParent, _G.BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(314, 106)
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
    QM.UI.GuildCase(f, 14)
    if f.SetBackdrop then
        f:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1})
        f:SetBackdropColor(0.06, 0.05, 0.03, 0.94)
        f:SetBackdropBorderColor(0.85, 0.68, 0.25, 1)
    end
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(40, 40)
    f.icon:SetPoint("TOPLEFT", 12, -14)
    f.icon:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, -1)
    f.title:SetPoint("RIGHT", -26, 0)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)
    f.facts = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.facts:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
    f.facts:SetPoint("RIGHT", -10, 0)
    f.facts:SetJustifyH("LEFT")
    if f.facts.SetMaxLines then f.facts:SetMaxLines(2) end
    -- QuestMaster's own controls (Modules\UIKit.lua), not the game's templates
    local UI = QM.UI
    f.close = (UI and UI.CloseButton) and UI.CloseButton(f) or CreateFrame("Button", nil, f)
    f.close:SetPoint("TOPRIGHT", -2, -2)
    f.close:SetScript("OnClick", function() R:HideCard() end)
    f.way = (UI and UI.PlainButton) and UI.PlainButton(f) or CreateFrame("Button", nil, f)
    f.way:SetSize(130, 22)
    f.way:SetPoint("BOTTOMRIGHT", -10, 8)
    f.way:SetText(L["RARE_SET_WAYPOINT"])
    f.way:SetScript("OnClick", function()
        if R.shown then R:SetWaypoint(R.shown) end
        R:HideCard()
    end)
    f:SetScript("OnUpdate", function(frame, elapsed)
        if frame:IsMouseOver() then return end
        frame.left = (frame.left or 0) - (elapsed or 0)
        if frame.left <= 0 then R:HideCard() end
    end)
    QM.UI.Notice(f, 140, true)
    f:Hide()
    self.card = f
    return f
end

function R:ShowCard(s)
    local f = self:MakeCard()
    if not f then return false end
    self.shown = s
    f.icon:SetTexture(QM.UI.Icon("guild_hunt") or "Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
    f.title:SetText(s.name)
    local far = self:DistanceText(s)
    f.facts:SetText(self:Facts(s) .. (far and ("  \194\183  " .. far) or ""))
    if s.x and s.mapId then f.way:Enable() else f.way:Disable() end
    f.left = self.SHOW_SECONDS
    f:Show()
    QM.UI.GuildFlash(f, f.icon)
    return true
end

function R:HideCard()
    if self.card then self.card:Hide() end
    self.shown = nil
end

-- ----------------------------------------------------------------------------
-- Start
-- ----------------------------------------------------------------------------

function R:OnEvent(event, arg1, arg2)
    if event == "NAME_PLATE_UNIT_ADDED" then
        if self:Settings().nameplates ~= false then self:CheckUnit(arg1, "nameplate") end
    elseif event == "PLAYER_TARGET_CHANGED" then
        self:CheckUnit("target", "target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        self:CheckUnit("mouseover", "mouseover")
    elseif event == "VIGNETTE_MINIMAP_UPDATED" then
        if arg2 ~= false then self:CheckVignette(arg1) end
    elseif event == "VIGNETTES_UPDATED" or event == "PLAYER_ENTERING_WORLD" then
        self:ScanVignettes()
    end
end

function R:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"NAME_PLATE_UNIT_ADDED", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT",
            "VIGNETTE_MINIMAP_UPDATED", "VIGNETTES_UPDATED", "PLAYER_ENTERING_WORLD"}) do
        -- (a client without the event refuses it: the others still count)
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event, a, b) pcall(R.OnEvent, R, event, a, b) end)
    self.frame = frame
end

R:Initialize()
