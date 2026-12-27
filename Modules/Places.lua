--[[
    QuestMaster - places read aloud (2.90.0)
    ----------------------------------------
    The story of a zone or an area, read when the character discovers it, and
    beside the world map to read and hear at any time. The voices and the texts
    are in the optional pack QuestMaster_Voices_ZoneLore (Tools\build_places_pack.py,
    from Spoken Audio: Places and Spoken Places by Rusty Key): the stories are
    warcraft.wiki.gg's (CC BY-SA 4.0, attribution: warcraft.wiki.gg contributors),
    the narration Spoken's. The pack is loaded the first time a story is wanted.

    Taken from Spoken Places (MIT, Copyright (c) 2026 Rusty Key - the text is in
    Licenses\Spoken-MIT.txt): the rules, rewritten here -
      * the trigger is the game's own discovery message ("Discovered Durotar"),
        its pattern built from the client's own ERR_ZONE_EXPLORED(_XP), so it
        works in every language
      * an area's key: its name lower case, apostrophes dropped, a leading
        "the " dropped, the rest of the punctuation one space (NormaliseAreaKey);
        a non-English client's name through the pack's alias tables first
      * an area the client puts in another zone than its story's (storyOf)

    Played through QuestMaster's own voice queue (Modules\Voice.lua): one at a
    time, the text on the voice bar; never in a fight (held until it ends), not
    while dead. Spoken Places installed: it reads the places, QuestMaster stays
    quiet (nothing read twice).

    Settings > Voice, card "Places" (profile.places).

    2.99.0: the panel beside the map in the dialogue window's look (Settings >
    Appearance > Dialogue window > Look): the parchment scroll by default -
    rollers, parchment, dark ink, leather buttons (Modules\Dialogue.lua) -, the
    dark card when that is chosen. P:Style places everything for the look.
    Nothing here has been seen in a game client.
]]

local addonName, QM = ...
local L = QM.L

local P = {}
QM.Places = P

P.PACK = "QuestMaster_Voices_ZoneLore"
P.SOUNDS = "Interface\\AddOns\\QuestMaster_Voices_ZoneLore\\Sounds\\"
P.held = {}

local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) == true end

function P:Settings()
    local p = QM.db and QM.db.profile
    return (p and p.places) or {}
end

function P:IsOn() return self:Settings().enabled ~= false end

-- Spoken Places reads them itself: QuestMaster stays quiet
function P:OtherReader()
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or _G.IsAddOnLoaded
    if not loaded then return false end
    local ok, on = pcall(loaded, "Spoken_Places")
    return ok and on and true or false
end

-- ----------------------------------------------------------------------------
-- The pack
-- ----------------------------------------------------------------------------

function P:Pack()
    local packs = _G.QuestMasterVoicePacks
    return packs and packs.Places or nil
end

function P:LoadPack()
    if self:Pack() then return true end
    if self.loadTried then return false end
    self.loadTried = true
    local load = (C_AddOns and C_AddOns.LoadAddOn) or _G.LoadAddOn
    if load then pcall(load, self.PACK) end
    return self:Pack() ~= nil
end

function P:Installed()
    if self:Pack() then return true end
    local info = (C_AddOns and C_AddOns.GetAddOnInfo) or _G.GetAddOnInfo
    if not info then return false end
    local ok, name, _, _, loadable, reason = pcall(info, self.PACK)
    return ok and name ~= nil and (loadable or reason == "DEMAND_LOADED") and true or false
end

-- ----------------------------------------------------------------------------
-- Names and keys (Spoken Places' rules)
-- ----------------------------------------------------------------------------

function P.NormaliseKey(name)
    if type(name) ~= "string" then return nil end
    local key = name:lower():gsub("'", ""):gsub("^the%s+", ""):gsub("[^a-z0-9]+", " ")
    key = key:gsub("^%s+", ""):gsub("%s+$", "")
    if key == "" then return nil end
    return key
end

-- The story's key for a name the client reports on map `mapId`
function P:KeyOf(name, mapId)
    if type(name) ~= "string" or name == "" then return nil end
    local aliases = _G.QuestMasterPlacesAliases
    if aliases then
        local shared = aliases.byZone and aliases.byZone[name]
        if shared then
            if mapId and shared[mapId] then return shared[mapId] end
            for _, key in pairs(shared) do return key end
        end
        local flat = aliases.flat and aliases.flat[name]
        if flat then return flat end
    end
    local key = self.NormaliseKey(name)
    local areas = _G.QuestMasterPlacesAreas
    return (areas and areas.foreverNames and key and areas.foreverNames[key]) or key
end

-- The zone a story of the area `key` is kept under, seen from the client's zone `mapId`
function P:StoryZone(mapId, key)
    local areas = _G.QuestMasterPlacesAreas
    local moved = areas and areas.storyOf and areas.storyOf[mapId]
    return (moved and key and moved[key]) or mapId
end

-- The zone with a story at or above a map (a cave's map, a dungeon's: its zone)
function P:ZoneOf(mapId)
    local pack = self:Pack()
    if not (pack and mapId) then return nil end
    local id, hops = mapId, 0
    while id and id ~= 0 and hops < 6 do
        if pack.zones[id] or (pack.areas and pack.areas[id]) then return id end
        local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
        id = info and info.parentMapID
        hops = hops + 1
    end
    return nil
end

-- {name, text} of a story, in the client's language, else English
function P:Text(mapId, key)
    local texts = _G.QuestMasterPlacesTexts
    if not texts then return nil end
    local locale = GetLocale and GetLocale() or "enUS"
    for _, code in ipairs({locale, "enUS"}) do
        local t = texts[code]
        local entry = t and (key and (t.areas[mapId] and t.areas[mapId][key]) or (not key and t.zones[mapId]))
        if entry then return entry[1], entry[2] end
    end
    return nil
end

-- The line of a story: {file, length} or nil
function P:Line(mapId, key)
    local pack = self:Pack()
    if not pack then return nil end
    if key then return pack.areas[mapId] and pack.areas[mapId][key] end
    return pack.zones[mapId]
end

-- ----------------------------------------------------------------------------
-- Reading one
-- ----------------------------------------------------------------------------

local function HeardKey(mapId, key) return key and (mapId .. "/" .. key) or tostring(mapId) end

function P:Heard()
    local char = QM.db and QM.db.char
    if not char then self.memory = self.memory or {} return self.memory end
    char.placesHeard = char.placesHeard or {}
    return char.placesHeard
end

function P:HasHeard(mapId, key) return self:Heard()[HeardKey(mapId, key)] == true end

function P:ForgetHeard()
    -- 3.1.0: the compendium keeps what was heard (Modules\Compendium.lua)
    if QM.Compendium and QM.Compendium.Keep then pcall(QM.Compendium.Keep, QM.Compendium, "places") end
    local char = QM.db and QM.db.char
    if char then char.placesHeard = {} else self.memory = {} end
end

local function Busy()
    if _G.InCombatLockdown and _G.InCombatLockdown() then return "fight" end
    if _G.UnitAffectingCombat and _G.UnitAffectingCombat("player") then return "fight" end
    if _G.UnitIsDeadOrGhost and _G.UnitIsDeadOrGhost("player") then return "dead" end
    return nil
end

-- Read a story now (or after what speaks). byPlayer: a click - also in a fight, and
-- also a story heard before. Returns true when it is read or waits its turn.
function P:Read(mapId, key, byPlayer)
    if not (mapId and self:LoadPack()) then return false end
    local line = self:Line(mapId, key)
    if not line then return false end
    if not byPlayer then
        local why = Busy()
        if why then
            self.held[#self.held + 1] = {mapId = mapId, key = key}
            return true
        end
    end
    local name, text = self:Text(mapId, key)
    local Voice = QM.Voice
    if not (Voice and Voice.Say) then return false end
    self:Heard()[HeardKey(mapId, key)] = true
    return Voice:Say({
        path = self.SOUNDS .. line[1] .. ".mp3", length = line[2], file = "place:" .. line[1],
        kind = "place", speaker = L["PLACES_NARRATOR"], title = name, text = text,
    }, true) and true or false
end

-- After a fight: what was held
function P:ReadHeld()
    if Busy() then return 0 end
    local held = self.held
    self.held = {}
    for _, item in ipairs(held) do self:Read(item.mapId, item.key) end
    return #held
end

-- ----------------------------------------------------------------------------
-- Discovered (the game's own message), and places known before (a setting)
-- ----------------------------------------------------------------------------

local patterns
local function Patterns()
    if patterns then return patterns end
    patterns = {}
    -- the one with the experience first: the plain one's "(.+)." would take its whole tail as the name
    for _, global in ipairs({"ERR_ZONE_EXPLORED_XP", "ERR_ZONE_EXPLORED"}) do
        local text = _G[global]
        if type(text) == "string" and text ~= "" then
            local escaped = text:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1"):gsub("%%%%d", "%%d+")
            patterns[#patterns + 1] = "^" .. escaped:gsub("%%%%s", "(.+)") .. "$"
        end
    end
    return patterns
end
P.Patterns = function() patterns = nil return Patterns() end

-- The area's name in a discovery message, or nil
function P.AreaFromMessage(message)
    if type(message) ~= "string" or Secret(message) then return nil end
    for _, pattern in ipairs(Patterns()) do
        local name = message:match(pattern)
        if name then return name end
    end
    return nil
end

local function PlayerZone()
    local mapId = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if Secret(mapId) then return nil end
    return P:ZoneOf(mapId)
end

local function ZoneName(mapId)
    local info = mapId and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapId)
    return info and info.name or nil
end

-- A place by its name in the zone the player is in: the zone itself, or one of its areas
function P:Resolve(name)
    local zone = PlayerZone()
    if not (zone and name) then return nil end
    if self.NormaliseKey(name) == self.NormaliseKey(ZoneName(zone)) then return zone, nil end
    local key = self:KeyOf(name, zone)
    local storyZone = self:StoryZone(zone, key)
    if key and self:Line(storyZone, key) then return storyZone, key end
    return nil
end

function P:OnDiscovered(name)
    if not (self:IsOn() and not self:OtherReader() and self:LoadPack()) then return false end
    local mapId, key = self:Resolve(name)
    if not mapId or self:HasHeard(mapId, key) then return false end
    return self:Read(mapId, key)
end

-- The zone change: with "places known before" on, where the player is, once
function P:OnZoneChanged()
    if not (self:IsOn() and self:Settings().known == true and not self:OtherReader()) then return false end
    if not self:LoadPack() or Busy() == "dead" then return false end
    local zone = PlayerZone()
    if not zone then return false end
    local sub = _G.GetSubZoneText and _G.GetSubZoneText()
    if Secret(sub) then sub = nil end
    if sub and sub ~= "" then
        local key = self:KeyOf(sub, zone)
        local storyZone = self:StoryZone(zone, key)
        if key and self:Line(storyZone, key) and not self:HasHeard(storyZone, key) then
            return self:Read(storyZone, key)
        end
    end
    if self:Line(zone) and not self:HasHeard(zone) then return self:Read(zone) end
    return false
end

-- Where the player is: the area's story if there is one, else the zone's (a click)
function P:ReadHere()
    if not self:LoadPack() then return false end
    local zone = PlayerZone()
    if not zone then return false end
    local sub = _G.GetSubZoneText and _G.GetSubZoneText()
    if not Secret(sub) and sub and sub ~= "" then
        local key = self:KeyOf(sub, zone)
        local storyZone = self:StoryZone(zone, key)
        if key and self:Line(storyZone, key) then return self:Read(storyZone, key, true) end
    end
    return self:Read(zone, nil, true)
end

-- ----------------------------------------------------------------------------
-- Beside the world map: the shown zone's story and its areas
-- ----------------------------------------------------------------------------

P.PANEL_W = 300

function P:Areas(mapId)
    local pack = self:Pack()
    local list = {}
    for key in pairs(pack and pack.areas[mapId] or {}) do
        local name = self:Text(mapId, key)
        list[#list + 1] = {key = key, name = name or key}
    end
    table.sort(list, function(a, b) return tostring(a.name) < tostring(b.name) end)
    return list
end

function P:MakePanel()
    if self.panel or not (CreateFrame and _G.WorldMapFrame) then return self.panel end
    local UI = QM.UI
    local f = CreateFrame("Frame", "QuestMasterPlacesPanel", _G.WorldMapFrame, _G.BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(self.PANEL_W, 420)
    f:SetFrameStrata("HIGH")
    QM.UI.WindowTrim(f, 10)
    f.banner = QM.UI.GuildBand(f, 27)
    f.badge = QM.UI.GuildBadge(f, "guild_road", 25, 9, 5)
    if f.SetBackdrop then
        f:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1})
        f:SetBackdropColor(0.07, 0.06, 0.05, 0.94)
        f:SetBackdropBorderColor(0.6, 0.5, 0.3, 1)
    end
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetJustifyH("LEFT")
    f.close = (UI and UI.CloseButton) and UI.CloseButton(f) or CreateFrame("Button", nil, f)
    f.close:SetScript("OnClick", function() f:Hide(); P.closedFor = P.shownMap end)
    -- a pair of buttons for each look (P:Style shows one): QuestMaster's plain ones, the scroll's leather ones
    local D = QM.Dialogue
    local function Plain() return (UI and UI.PlainButton) and UI.PlainButton(f) or CreateFrame("Button", nil, f) end
    local function Leather() return (D and D.ArtButton) and D.ArtButton(f) or Plain() end
    f.buttons = {dark = {play = Plain(), back = Plain()}, scroll = {play = Leather(), back = Leather()}}
    for _, pair in pairs(f.buttons) do
        pair.play:SetText(L["PLACES_PLAY"])
        pair.play:SetScript("OnClick", function() P:Read(P.shownMap, P.shownKey, true) end)
        pair.back:SetText(L["PLACES_ZONE"])
        pair.back:SetScript("OnClick", function() P:ShowStory(P.shownMap, nil) end)
    end
    f.play, f.back = f.buttons.dark.play, f.buttons.dark.back
    -- the story, scrolled
    local scroll = CreateFrame("ScrollFrame", nil, f)
    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(self.PANEL_W - 24, 10)
    scroll:SetScrollChild(body)
    f.text = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.text:SetPoint("TOPLEFT")
    f.text:SetWidth(self.PANEL_W - 30)
    f.text:SetJustifyH("LEFT")
    f.text:SetJustifyV("TOP")
    f.scroll, f.body = scroll, body
    if UI and UI.AttachScrollBar then pcall(UI.AttachScrollBar, scroll, {width = 4, gap = 3}) end
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(frame, delta)
        local max = math.max(0, (body:GetHeight() or 0) - (frame:GetHeight() or 0))
        frame:SetVerticalScroll(math.max(0, math.min(max, (frame:GetVerticalScroll() or 0) - delta * 30)))
    end)
    -- the zone's areas: a list of names to pick from
    f.areasTitle = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.areasTitle:SetText(L["PLACES_AREAS"])
    f.areaButtons, f.areaPage, f.more = {}, 1, false
    f.credit = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.credit:SetJustifyH("LEFT")
    f.credit:SetText(L["PLACES_CREDIT"])
    f:Hide()
    self.panel = f
    self:Style(f)
    return f
end

-- ----------------------------------------------------------------------------
-- 2.99.0: the look - the dialogue window's (the parchment scroll, or the dark card)
-- ----------------------------------------------------------------------------

-- Where things go: the scroll keeps clear of its rollers and its worn edges
P.LAYOUTS = {
    dark = {left = 12, right = 12, top = 12, bottom = 0, buttonH = 22},
    scroll = {left = 26, right = 28, top = 40, bottom = 30, buttonH = 30},
}
P.INK = {
    scroll = {title = {0.45, 0.11, 0.04}, text = {0.20, 0.12, 0.05}, small = {0.45, 0.11, 0.04},
        area = {0.20, 0.12, 0.05}, credit = {0.38, 0.29, 0.19}},
}

function P:IsScroll()
    local D = QM.Dialogue
    if D and D.IsScroll then return D.IsScroll() end
    return false
end

function P:Layout()
    return self.LAYOUTS[self:IsScroll() and "scroll" or "dark"]
end

function P:Style(f)
    f = f or self.panel
    if not f then return false end
    local scroll = self:IsScroll()
    local look = self:Layout()
    local ART = QM.Dialogue and QM.Dialogue.ART
    -- the scroll's parts are kept here, not on the frame
    local art = self.art
    if scroll and ART and not art then
        -- the rollers keep their shape at the panel's width; the parchment between them stretches
        local cap = self.PANEL_W * 128 / 512
        art = {}
        art.top = f:CreateTexture(nil, "BACKGROUND", nil, 1)
        art.top:SetTexture(ART .. "scroll_top")
        art.top:SetPoint("TOPLEFT"); art.top:SetPoint("TOPRIGHT"); art.top:SetHeight(cap)
        art.bottom = f:CreateTexture(nil, "BACKGROUND", nil, 1)
        art.bottom:SetTexture(ART .. "scroll_bottom")
        art.bottom:SetPoint("BOTTOMLEFT"); art.bottom:SetPoint("BOTTOMRIGHT"); art.bottom:SetHeight(cap)
        art.middle = f:CreateTexture(nil, "BACKGROUND", nil, 0)
        art.middle:SetTexture(ART .. "scroll_middle")
        art.middle:SetPoint("TOPLEFT", art.top, "BOTTOMLEFT")
        art.middle:SetPoint("BOTTOMRIGHT", art.bottom, "TOPRIGHT")
        self.art = art
    end
    f.qmTrim:SetShown(not scroll)
    f.banner:SetShown(not scroll)
    f.badge:SetShown(not scroll)
    if art then for _, part in pairs(art) do part:SetShown(scroll) end end
    if f.SetBackdropColor then
        f:SetBackdropColor(0.07, 0.06, 0.05, scroll and 0 or 0.94)
        f:SetBackdropBorderColor(0.6, 0.5, 0.3, scroll and 0 or 1)
    end

    -- the buttons of the look
    local name = scroll and "scroll" or "dark"
    for lookName, pair in pairs(f.buttons) do
        for _, b in pairs(pair) do
            if lookName ~= name then b:Hide() end
            b:SetSize(scroll and 116 or 120, look.buttonH)
        end
    end
    f.play, f.back = f.buttons[name].play, f.buttons[name].back

    -- where things go
    f.title:ClearAllPoints()
    local indent = not scroll and QM.UI.IsAstral() and 27 or 0
    f.title:SetPoint("TOPLEFT", look.left + indent, -look.top)
    f.title:SetPoint("RIGHT", -(look.right + 18), 0)
    f.close:ClearAllPoints()
    f.close:SetPoint("TOPRIGHT", -(look.right - 8), -(look.top - 8))
    f.play:ClearAllPoints()
    f.play:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", -indent, -8)
    f.back:ClearAllPoints()
    f.back:SetPoint("LEFT", f.play, "RIGHT", 8, 0)
    f.scroll:ClearAllPoints()
    f.scroll:SetPoint("TOPLEFT", f.play, "BOTTOMLEFT", 0, -10)
    f.scroll:SetPoint("BOTTOMRIGHT", -look.right, 130 + look.bottom)
    local width = self.PANEL_W - look.left - look.right - 6
    f.body:SetWidth(width)
    f.text:SetWidth(width)
    f.areasTitle:ClearAllPoints()
    f.areasTitle:SetPoint("BOTTOMLEFT", look.left, 112 + look.bottom)
    f.credit:ClearAllPoints()
    f.credit:SetPoint("BOTTOMLEFT", look.left, 6 + look.bottom)
    f.credit:SetPoint("RIGHT", -look.right, 0)
    for i, b in ipairs(f.areaButtons) do
        b:ClearAllPoints()
        b:SetPoint("BOTTOMLEFT", look.left, 112 + look.bottom - i * 19)
    end
    if f.more then
        f.more:ClearAllPoints()
        f.more:SetPoint("BOTTOMRIGHT", -look.right, 112 + look.bottom - self.AREA_ROWS * 19 - 2)
    end

    -- ink on parchment; the game's own colours on the card
    local ink = self.INK.scroll
    local function Colour(fs, c, fallback)
        if not (fs and fs.SetTextColor) then return end
        if scroll then fs:SetTextColor(c[1], c[2], c[3]) else fs:SetTextColor(fallback[1], fallback[2], fallback[3]) end
    end
    Colour(f.title, ink.title, {1, 0.82, 0})
    Colour(f.text, ink.text, {1, 1, 1})
    Colour(f.areasTitle, ink.small, {1, 0.82, 0})
    Colour(f.credit, ink.credit, {0.5, 0.5, 0.5})
    for _, b in ipairs(f.areaButtons) do Colour(b.label, ink.area, {1, 1, 1}) end
    if f.more and f.more.label then Colour(f.more.label, ink.small, {1, 0.82, 0}) end
    self.styledScroll = scroll
    return true
end

-- The area buttons: up to AREA_ROWS names, the shown one marked
P.AREA_ROWS = 4
function P:PaintAreas(mapId)
    local f = self.panel
    local list = self:Areas(mapId)
    f.areaPage = math.max(1, math.min(f.areaPage or 1, math.max(1, math.ceil(#list / self.AREA_ROWS))))
    local first = (f.areaPage - 1) * self.AREA_ROWS
    for i = 1, self.AREA_ROWS do
        local b = f.areaButtons[i]
        if not b then
            b = CreateFrame("Button", nil, f)
            local look = self:Layout()
            b:SetSize(self.PANEL_W - look.left - look.right, 18)
            b:SetPoint("BOTTOMLEFT", look.left, 112 + look.bottom - i * 19)
            b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            if self:IsScroll() then b.label:SetTextColor(0.20, 0.12, 0.05) end
            b.label:SetPoint("LEFT", 5, 0)
            local lit = b:CreateTexture(nil, "HIGHLIGHT")
            QM.UI.SetArt(lit, "folio_tab")
            lit:SetAlpha(0.38)
            lit:SetAllPoints()
            b.label:SetJustifyH("LEFT")
            b:SetScript("OnClick", function(btn) if btn.key then P:ShowStory(P.shownMap, btn.key) end end)
            f.areaButtons[i] = b
        end
        local area = list[first + i]
        if area then
            b.key = area.key
            -- on parchment a dark red mark and a dark blue star (gold and light blue are not seen there)
            local scroll = self:IsScroll()
            local mark = (area.key == self.shownKey) and (scroll and "|cFF8C1C08> |r" or "|cFFFFD200> |r") or ""
            local heard = self:HasHeard(mapId, area.key) and "" or (scroll and " |cFF1F4FA0*|r" or " |cFF66CCFF*|r")
            b.label:SetText(mark .. tostring(area.name) .. heard)
            b:Show()
        else
            b.key = nil
            b:Hide()
        end
    end
    f.areasTitle:SetShown(#list > 0)
    if #list > self.AREA_ROWS and not f.more then
        f.more = CreateFrame("Button", nil, f)
        f.more:SetSize(60, 16)
        local look = self:Layout()
        f.more:SetPoint("BOTTOMRIGHT", -look.right, 112 + look.bottom - self.AREA_ROWS * 19 - 2)
        f.more.label = f.more:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        if self:IsScroll() then f.more.label:SetTextColor(0.45, 0.11, 0.04) end
        f.more.label:SetPoint("RIGHT")
        f.more:SetScript("OnClick", function()
            f.areaPage = (f.areaPage or 1) + 1
            if (f.areaPage - 1) * P.AREA_ROWS >= #P:Areas(P.shownMap) then f.areaPage = 1 end
            P:PaintAreas(P.shownMap)
        end)
    end
    if f.more then
        f.more:SetShown(#list > self.AREA_ROWS)
        f.more.label:SetText(string.format("%d/%d  >", f.areaPage, math.max(1, math.ceil(#list / self.AREA_ROWS))))
    end
    return #list
end

function P:ShowStory(mapId, key)
    local f = self:MakePanel()
    if not (f and mapId) then return false end
    local name, text = self:Text(mapId, key)
    if not text then return false end
    if self.styledScroll ~= self:IsScroll() then self:Style(f) end
    self.shownMap, self.shownKey = mapId, key
    f.title:SetText(name or ZoneName(mapId) or "?")
    f.text:SetText(text)
    f.body:SetHeight(math.max(10, (f.text:GetStringHeight() or 10) + 6))
    f.scroll:SetVerticalScroll(0)
    f.back:SetShown(key ~= nil)
    f.play:SetShown(self:Line(mapId, key) ~= nil)
    self:PaintAreas(mapId)
    -- beside the map, or inside its right edge where the screen ends
    f:ClearAllPoints()
    local map = _G.WorldMapFrame
    local right = map.GetRight and map:GetRight()
    local screen = _G.UIParent and _G.UIParent.GetRight and _G.UIParent:GetRight()
    if right and screen and right + self.PANEL_W + 8 <= screen then
        f:SetPoint("TOPLEFT", map, "TOPRIGHT", 4, 0)
    else
        f:SetPoint("TOPRIGHT", map, "TOPRIGHT", -8, -60)
    end
    f:SetHeight(math.max(360, math.min(520, (map.GetHeight and map:GetHeight()) or 420)))
    f:Show()
    return true
end

-- The world map shows another map: its zone's story, if the setting and the pack say so
function P:OnMapShown()
    local map = _G.WorldMapFrame
    if not (map and map.IsShown and map:IsShown()) then return false end
    if not (self:IsOn() and self:Settings().mapPanel ~= false and self:LoadPack()) then
        if self.panel then self.panel:Hide() end
        return false
    end
    local mapId = map.GetMapID and map:GetMapID()
    local zone = mapId and self.ZoneOf and self:ZoneOf(mapId)
    if not zone or zone ~= mapId or self.closedFor == zone then
        if self.panel then self.panel:Hide() end
        return false
    end
    if self.shownMap ~= zone or not (self.panel and self.panel:IsShown()) then
        if self.panel then self.panel.areaPage = 1 end
        return self:ShowStory(zone, nil)
    end
    return true
end

-- ----------------------------------------------------------------------------
-- Start
-- ----------------------------------------------------------------------------

local DISCOVERY_EVENTS = {CHAT_MSG_SYSTEM = true, CHAT_MSG_COMBAT_XP_GAIN = true, UI_INFO_MESSAGE = true,
    UI_ERROR_MESSAGE = true}

function P:OnEvent(event, ...)
    if DISCOVERY_EVENTS[event] then
        for i = 1, select("#", ...) do
            local value = select(i, ...)
            if type(value) == "string" then
                local name = self.AreaFromMessage(value)
                if name then self:OnDiscovered(name) end
                return
            end
        end
    elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_UNGHOST" or event == "PLAYER_ALIVE" then
        self:ReadHeld()
    elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_NEW_AREA" or event == "ZONE_CHANGED_INDOORS" then
        self:OnZoneChanged()
    end
end

function P:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"CHAT_MSG_SYSTEM", "CHAT_MSG_COMBAT_XP_GAIN", "UI_INFO_MESSAGE", "UI_ERROR_MESSAGE",
            "PLAYER_REGEN_ENABLED", "PLAYER_UNGHOST", "PLAYER_ALIVE", "ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA",
            "ZONE_CHANGED_INDOORS"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event, ...) pcall(P.OnEvent, P, event, ...) end)
    self.frame = frame
    local map = _G.WorldMapFrame
    if map and map.HookScript then
        map:HookScript("OnShow", function() P.closedFor = nil; pcall(P.OnMapShown, P) end)
        map:HookScript("OnHide", function() if P.panel then P.panel:Hide() end end)
        if map.SetMapID and hooksecurefunc then hooksecurefunc(map, "SetMapID", function() pcall(P.OnMapShown, P) end) end
        if map.OnMapChanged and hooksecurefunc then hooksecurefunc(map, "OnMapChanged", function() pcall(P.OnMapShown, P) end) end
    end
end

P:Initialize()
