--[[
    QuestMaster Diary - the story (3.14.0)
    --------------------------------------
    The character's days told as a story, scene by scene, in more detail than
    any list: where it went and how long it stayed, which quests it took and
    handed in there, what it fought and how many, the close calls and the
    deaths, the levels, the flights, the dungeons - and on the page beside it
    the map of the zone with the way it walked and where it stopped.

    Recorded (db.char.diary.story):
      sittings  one each time the character plays (a new one after 20 minutes
                away, at a new level, at a new day): {id, t1, t2, level, scenes,
                trail}. At most MAX_SITTINGS; the trails (the way walked) of the
                last TRAIL_SITTINGS only.
      scene     a stretch in one area: {t1, t2, zone, area, map, x, y (where it
                stayed), acc, done (quest titles), kills {name = count}, deaths,
                close {by, pct}, flew (to), dungeon, levels}.
      trail     the way, per map: {[mapId] = {x1, y1, x2, y2, ...}} (0..1, a
                point every TRAIL_STEP of the map's size at most, MAX_POINTS).

    Kills come from the game's own experience lines ("Great Tarantula dies,
    you gain 45 experience."), read with the game's text in any language - so
    it works where the combat log is closed to addons (WoW Forever).

    The idea is Social Diary's (github.com/social-diary/social_diary, GPL-3.0,
    its journey pages); none of its code is used.
]]

local addonName, QM = ...
local L = QM.L
local Diary = QM.Diary
if not Diary then return end

local S = {}
Diary.Story = S

S.MAX_SITTINGS = 300
S.TRAIL_SITTINGS = 40
S.MAX_SCENES = 80           -- per sitting
S.MAX_POINTS = 1200         -- per map and sitting (x and y: twice the numbers)
S.TRAIL_STEP = 0.004        -- of the map's width or height between two points
S.SAMPLE = 5                -- seconds between looks at the position
S.AWAY = 20 * 60            -- away this long: a new sitting
S.SCENE_MIN = 45            -- an area left sooner than this is no scene of its own

local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function Readable(v) if Secret(v) then return nil end return v end
local function Now() return (time and time()) or 0 end
local function Pass(ok, ...) if not ok then return nil end return ... end
local function Call(fn, ...) if type(fn) ~= "function" then return nil end return Pass(pcall(fn, ...)) end
local function G(name) return _G[name] end
local function On() return Diary:Enabled() and (QM.db and QM.db.profile and QM.db.profile.diary and QM.db.profile.diary.story ~= false) end
local function Level() return tonumber(Call(G("UnitLevel"), "player")) or 1 end
local function Zone() return Readable(Call(G("GetRealZoneText"))) or "" end
local function Area()
    local sub = Readable(Call(G("GetSubZoneText"))) or ""
    if sub == "" then return Zone() end
    return sub
end

function S:Store()
    local d = Diary:Store()
    d.story = d.story or {sittings = {}}
    d.story.sittings = d.story.sittings or {}
    return d.story
end

-- ----------------------------------------------------------------- where the character is
function S.Position()
    local CM = G("C_Map")
    if not (CM and CM.GetBestMapForUnit and CM.GetPlayerMapPosition) then return nil end
    local map = Call(CM.GetBestMapForUnit, "player")
    if Secret(map) or type(map) ~= "number" then return nil end
    local pos = Call(CM.GetPlayerMapPosition, map, "player")
    if not pos or Secret(pos) then return nil end
    local x, y
    if pos.GetXY then x, y = Call(pos.GetXY, pos) else x, y = pos.x, pos.y end
    if type(x) ~= "number" or type(y) ~= "number" or Secret(x) or (x == 0 and y == 0) then return nil end
    -- 3.22.0: where the game names only the continent, the zone the character stands in on it
    local zone = S.ZoneAt and S.ZoneAt(map, x, y)
    if zone then
        local zpos = Call(CM.GetPlayerMapPosition, zone, "player")
        local zx, zy
        if zpos and not Secret(zpos) then
            if zpos.GetXY then zx, zy = Call(zpos.GetXY, zpos) else zx, zy = zpos.x, zpos.y end
        end
        if type(zx) == "number" and type(zy) == "number" and not Secret(zx) and not (zx == 0 and zy == 0) then
            return zone, zx, zy
        end
    end
    return map, x, y
end

-- ----------------------------------------------------------------- sittings and scenes
function S:Current() return self.sitting end

function S:NewSitting(now)
    local store = self:Store()
    local sitting = {id = now, t1 = now, t2 = now, level = Level(), scenes = {}, trail = {}}
    table.insert(store.sittings, sitting)
    while #store.sittings > self.MAX_SITTINGS do table.remove(store.sittings, 1) end
    -- the way walked is kept for the last ones only
    for i = 1, #store.sittings - self.TRAIL_SITTINGS do store.sittings[i].trail = nil end
    -- 3.16.0: and the moments, with the marks that go with them, for the last ones
    local keep = Diary.Moments and Diary.Moments.LOG_SITTINGS or 25
    for i = 1, #store.sittings - keep do
        local old = store.sittings[i]
        if old.moments then
            old.moments = nil
            for _, scene in ipairs(old.scenes or {}) do scene.log, scene.marks = nil, nil end
        end
    end
    self.sitting, self.scene = sitting, nil
    return sitting
end

-- The sitting to write into: the last one while the character has not been away long and is at its level
function S:Sitting()
    local now = Now()
    local s = self.sitting
    if s and (now - (s.t2 or 0)) <= self.AWAY and s.level == Level()
        and Diary.DateOf(s.t1) == Diary.DateOf(now) then
        s.t2 = now
        return s
    end
    if not s then
        -- after a reload: the last one stored, when it still goes on
        local store = self:Store()
        local last = store.sittings[#store.sittings]
        if last and (now - (last.t2 or 0)) <= self.AWAY and last.level == Level() and Diary.DateOf(last.t1) == Diary.DateOf(now) then
            self.sitting = last
            self.scene = last.scenes[#last.scenes]
            last.t2 = now
            return last
        end
    end
    return self:NewSitting(now)
end

function S:NewScene(sitting, now)
    local map, x, y = S.Position()
    local scene = {t1 = now, t2 = now, zone = Zone(), area = Area(), map = map, x = x, y = y, n = x and 1 or 0,
        acc = {}, done = {}, kills = {}}
    if #sitting.scenes >= self.MAX_SCENES then table.remove(sitting.scenes, 1) end
    sitting.scenes[#sitting.scenes + 1] = scene
    self.scene = scene
    return scene
end

-- The scene to write into: a new one when the character is in another area (and stayed in the last
-- long enough to tell it); a short visit is folded into the next
function S:Scene()
    local sitting = self:Sitting()
    local now = Now()
    local scene = self.scene
    if scene and sitting.scenes[#sitting.scenes] ~= scene then scene = nil end
    local area = Area()
    if not scene then return self:NewScene(sitting, now) end
    if scene.area ~= area and not scene.flew and not scene.dungeon then
        if now - scene.t1 < self.SCENE_MIN and #scene.acc == 0 and #scene.done == 0 and next(scene.kills) == nil then
            -- a passing through: this scene is the new area's
            scene.area, scene.zone = area, Zone()
        else
            return self:NewScene(sitting, now)
        end
    elseif scene.flew or scene.dungeon then
        if scene.area ~= area or scene.flewDone then return self:NewScene(sitting, now) end
    end
    scene.t2 = now
    return scene
end

local function Add(list, value, most)
    for _, v in ipairs(list) do if v == value then return end end
    if #list < (most or 30) then list[#list + 1] = value end
end

-- ----------------------------------------------------------------- the moments
-- 3.16.0: each of these is also a moment (Modules\DiaryMoments.lua), told in order
local function Moments(name, ...)
    local M = Diary.Moments
    if M and M[name] then pcall(M[name], M, ...) end
end

function S:OnQuestAccepted(title)
    if not On() then return end
    title = Readable(title)
    if type(title) == "string" and title ~= "" then
        Add(self:Scene().acc, title)
        Moments("OnAccept", title)
    end
end
function S:OnQuestDone(title)
    if not On() then return end
    title = Readable(title)
    if type(title) == "string" and title ~= "" then
        Add(self:Scene().done, title)
        Moments("OnTurnIn", title)
    end
end
function S:OnKill(name)
    if not On() then return end
    name = Readable(name)
    if type(name) ~= "string" or name == "" then return end
    local kills = self:Scene().kills
    kills[name] = (kills[name] or 0) + 1
end
function S:OnLevel(level)
    if not On() then return end
    local scene = self:Scene()
    scene.levels = scene.levels or {}
    Add(scene.levels, tonumber(level) or Level(), 10)
    Moments("OnLevel", level)
end
function S:OnClose(by, pct)
    if not On() then return end
    local scene = self:Scene()
    if not scene.close or (pct or 100) < (scene.close.pct or 100) then scene.close = {by = by, pct = pct} end
    Moments("OnClose", by, pct)
end
function S:OnDeath(by)
    if not On() then return end
    local scene = self:Scene()
    scene.deaths = (scene.deaths or 0) + 1
    if by then scene.deathBy = by end
    Moments("OnDeath", by)
end
function S:OnFlight(to)
    if not On() then return end
    local scene = self:Scene()
    scene.flewTo = to
    Moments("OnFlight", to)
end
function S:OnDungeon(name)
    if not On() then return end
    local sitting = self:Sitting()
    local scene = self:NewScene(sitting, Now())
    scene.dungeon = name
    Moments("OnEnter", name)
end

-- ----------------------------------------------------------------- the way
function S:Sample()
    if not On() then return end
    if Call(G("UnitOnTaxi"), "player") then
        local scene = self.scene
        if scene and scene.flewTo then scene.flew = true end
        return
    end
    -- 3.16.0: the first look after a flight: where it came down
    if Diary.Moments and Diary.Moments.flying then Moments("OnLanded") end
    local map, x, y = S.Position()
    if not map then return end
    local scene = self:Scene()
    -- where it stayed: the mean of its points in its area
    if scene.map == map and scene.x then
        scene.n = (scene.n or 1) + 1
        scene.x = scene.x + (x - scene.x) / scene.n
        scene.y = scene.y + (y - scene.y) / scene.n
    elseif not scene.x then
        scene.map, scene.x, scene.y, scene.n = map, x, y, 1
    end
    local sitting = self.sitting
    if not sitting or not sitting.trail then return end
    local pts = sitting.trail[map]
    if not pts then pts = {}; sitting.trail[map] = pts end
    local n = #pts
    if n >= 2 then
        local dx, dy = x - pts[n - 1], y - pts[n]
        if math.abs(dx) < self.TRAIL_STEP and math.abs(dy) < self.TRAIL_STEP then return end
    end
    if n >= self.MAX_POINTS * 2 then return end
    pts[n + 1] = math.floor(x * 10000 + 0.5) / 10000
    pts[n + 2] = math.floor(y * 10000 + 0.5) / 10000
end

-- ----------------------------------------------------------------- the game's experience lines
local xpMatchers
local function Killed(message)
    if type(message) ~= "string" or Secret(message) then return nil end
    if not xpMatchers then
        xpMatchers = {}
        local R = Diary.Records
        for _, name in ipairs({"COMBATLOG_XPGAIN_FIRSTPERSON", "COMBATLOG_XPGAIN_EXHAUSTION1", "COMBATLOG_XPGAIN_EXHAUSTION2",
            "COMBATLOG_XPGAIN_FIRSTPERSON_GROUP", "COMBATLOG_XPGAIN_EXHAUSTION1_GROUP", "COMBATLOG_XPGAIN_EXHAUSTION2_GROUP",
            "COMBATLOG_XPGAIN_FIRSTPERSON_RAID", "COMBATLOG_XPGAIN_EXHAUSTION1_RAID", "COMBATLOG_XPGAIN_EXHAUSTION2_RAID"}) do
            local m = R and R.Matcher and R.Matcher(G(name))
            if m then xpMatchers[#xpMatchers + 1] = m end
        end
    end
    for _, m in ipairs(xpMatchers) do
        local caps = m(message)
        -- (3.16.0: and the experience, the line's second figure)
        if caps and caps[1] then return caps[1], tonumber((tostring(caps[2] or ""):gsub("[^%d]", ""))) end
    end
    return nil
end
S.Killed = Killed

-- ============================================================================
-- The story in words
-- ============================================================================

local function Duration(seconds) return Diary.Duration(seconds) end
local function Names(list, most)
    most = most or 4
    local shown = {}
    for i = 1, math.min(#list, most) do shown[#shown + 1] = string.format(L["STORY_QUOTED"], list[i]) end
    local text = table.concat(shown, ", ")
    if #list > most then text = text .. " " .. string.format(L["DIARY_AND_MORE"], #list - most) end
    return text
end
local function KillWords(kills, most)
    local list = {}
    for name, count in pairs(kills or {}) do list[#list + 1] = {name, count} end
    table.sort(list, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
    local words, total = {}, 0
    for i, k in ipairs(list) do
        total = total + k[2]
        if i <= (most or 4) then words[#words + 1] = string.format(L["STORY_KILL_N"], k[2], k[1]) end
    end
    if #list > (most or 4) then words[#words + 1] = string.format(L["STORY_KILL_MORE"], #list - (most or 4)) end
    return table.concat(words, ", "), total, list
end

-- The part of the day a time is in ("morning", "midday", ...)
function S.DayPart(t)
    local hour = tonumber(date and date("%H", t) or 12) or 12
    if hour < 5 then return L["STORY_NIGHT"] end
    if hour < 11 then return L["STORY_MORNING"] end
    if hour < 14 then return L["STORY_MIDDAY"] end
    if hour < 18 then return L["STORY_AFTERNOON"] end
    if hour < 22 then return L["STORY_EVENING"] end
    return L["STORY_NIGHT"]
end
local function Clock(t) return (date and date("%H:%M", t)) or "" end

-- One scene as sentences
function S:SceneText(scene, first, previous)
    -- 3.16.0: with its moments, told as a diary tells it (Modules\DiaryNarrator.lua)
    local N = Diary.Narrator
    if N and N.Has(scene) and (not QM.db or not QM.db.profile.diary or QM.db.profile.diary.moments ~= false) then
        local ok, text = pcall(N.Scene, N, scene, first, previous)
        if ok and text and text ~= "" then return text end
    end
    local out = {}
    local dur = (scene.t2 or 0) - (scene.t1 or 0)
    local place = (scene.area ~= scene.zone and scene.zone ~= "") and string.format(L["STORY_PLACE"], scene.area, scene.zone) or scene.area
    if scene.dungeon then
        out[#out + 1] = string.format(L["STORY_DUNGEON"], Clock(scene.t1), tostring(scene.dungeon), Duration(dur))
    elseif first then
        out[#out + 1] = string.format(L["STORY_BEGAN"], Clock(scene.t1), tostring(place))
    elseif previous and previous.flewTo then
        out[#out + 1] = string.format(L["STORY_LANDED"], Clock(scene.t1), tostring(place))
    elseif previous and previous.zone ~= scene.zone then
        out[#out + 1] = string.format(L["STORY_NEW_ZONE"], tostring(scene.zone), tostring(scene.area))
    else
        out[#out + 1] = string.format(L["STORY_ON_TO"], tostring(place))
    end
    local busy = #scene.acc > 0 or #scene.done > 0 or next(scene.kills) ~= nil
    if not scene.dungeon then
        if busy and dur >= 60 then
            local what = (#scene.acc + #scene.done > 0) and L["STORY_DOING_QUESTS"] or L["STORY_DOING_FIGHTS"]
            out[#out + 1] = string.format(L["STORY_STAYED_DOING"], Duration(dur), what, tostring(scene.area))
        elseif dur >= 120 then
            out[#out + 1] = string.format(L["STORY_STAYED"], Duration(dur))
        end
    end
    if #scene.acc > 0 then out[#out + 1] = string.format(L["STORY_ACCEPTED"], Names(scene.acc, 5)) end
    if #scene.done > 0 then out[#out + 1] = string.format(L["STORY_HANDED_IN"], Names(scene.done, 5)) end
    local kills, total, list = KillWords(scene.kills, 4)
    if total > 0 then
        if #list == 1 and list[1][2] == 1 then out[#out + 1] = string.format(L["STORY_KILLED_ONE"], list[1][1])
        else out[#out + 1] = string.format(L["STORY_KILLED"], kills, total) end
    end
    for _, level in ipairs(scene.levels or {}) do out[#out + 1] = string.format(L["STORY_LEVEL"], level) end
    if scene.close then
        if scene.close.by then out[#out + 1] = string.format(L["STORY_CLOSE_BY"], scene.close.by, scene.close.pct or 1)
        else out[#out + 1] = string.format(L["STORY_CLOSE"], scene.close.pct or 1) end
    end
    if (scene.deaths or 0) > 0 then
        if scene.deathBy then out[#out + 1] = string.format(L["STORY_DIED_BY"], scene.deathBy)
        else out[#out + 1] = L["STORY_DIED"] end
        if scene.deaths > 1 then out[#out + 1] = string.format(L["STORY_DIED_TIMES"], scene.deaths) end
    end
    if scene.flewTo then out[#out + 1] = string.format(L["STORY_FLEW"], tostring(scene.flewTo)) end
    return table.concat(out, " ")
end

-- 3.16.0: the places it stayed at, numbered in the order of the story: the numbers on the map are
-- the numbers in front of the paragraphs. A scene is a stop when it has a place and lasted a minute.
S.STOP_SECONDS = 60
function S.Stops(sitting)
    local number, list = {}, {}
    for _, scene in ipairs(sitting.scenes or {}) do
        if scene.x and ((scene.t2 or 0) - (scene.t1 or 0)) >= S.STOP_SECONDS then
            list[#list + 1] = scene
            number[scene] = #list
        end
    end
    return number, list
end

-- A sitting as paragraphs: a line on when, then a paragraph for each scene
function S:Text(sitting)
    local out = {}
    local dur = (sitting.t2 or 0) - (sitting.t1 or 0)
    out[#out + 1] = string.format(L["STORY_HEAD"], Diary.DateText(Diary.DateOf(sitting.t1)), Clock(sitting.t1), Clock(sitting.t2),
        Duration(dur), sitting.level or 1)
    local previous
    local number = S.Stops(sitting)
    for i, scene in ipairs(sitting.scenes or {}) do
        local text = self:SceneText(scene, i == 1, previous)
        if text ~= "" then
            if number[scene] then text = number[scene] .. " \194\183 " .. text end
            out[#out + 1] = text
        end
        previous = scene
    end
    if #(sitting.scenes or {}) == 0 then out[#out + 1] = L["STORY_EMPTY"] end
    -- (3.16.0) and the sitting summed up in a line
    local N = Diary.Narrator
    if N and #(sitting.scenes or {}) > 0 then
        local ok, text = pcall(N.Summary, N, sitting)
        if ok and text then out[#out + 1] = text end
    end
    return out
end

-- The chapter's list: the newest first, "Level 20 · 16 Nov, midday"
function S:List()
    local list = {}
    local store = self:Store()
    for i = #store.sittings, 1, -1 do
        local s = store.sittings[i]
        list[#list + 1] = {key = "g:" .. tostring(s.id),
            label = string.format(L["STORY_LIST_LABEL"], Diary.DateText(Diary.DateOf(s.t1)), S.DayPart(s.t1)),
            right = string.format(L["DIARY_LV"], s.level or 1) .. "  " .. Duration((s.t2 or 0) - (s.t1 or 0))}
    end
    return list
end

function S:Find(id)
    id = tonumber(id)
    for _, s in ipairs(self:Store().sittings) do if s.id == id then return s end end
    return nil
end

-- The map shown first beside a sitting: the one it spent the most on
function S.MainMap(sitting)
    return S.Maps(sitting)[1]
end

-- ============================================================================
-- The map on the page (Modules\DiaryMap.lua draws it): its size, and what it is made of
-- ============================================================================

S.MAP_W, S.MAP_H = 380, 230   -- 3.22.0: 230 high (was 250), the caption and the sums under it

-- 3.22.0 (the author: "the map is wrong"): where the game knew only the continent (a city on some
-- clients, a road between two zones), the day was drawn on the whole continent and its few hundred
-- pixels blown up eight times. Such a map is shown as the zone the day was in now - the zone at
-- the middle of what it covered on the continent, its points carried over by where the zone lies
-- on it - and from now on the zone is what is written down (S.Position).
S.ZONE_TYPE = 3   -- Enum.UIMapType: 0 the cosmos, 1 the world, 2 a continent, 3 and more a zone, a dungeon...

function S.MapType(map)
    local CM = G("C_Map")
    local info = type(map) == "number" and CM and CM.GetMapInfo and Call(CM.GetMapInfo, map)
    return info and tonumber(info.mapType) or nil
end

-- The zone inside a wide map at x, y and where it lies on it: zone, x1, x2, y1, y2 (nil: none)
function S.ZoneAt(map, x, y)
    local CM = G("C_Map")
    if not (CM and CM.GetMapInfoAtPosition and CM.GetMapRectOnMap) then return nil end
    if type(x) ~= "number" or type(y) ~= "number" then return nil end
    local kind = S.MapType(map)
    if not kind or kind >= S.ZONE_TYPE then return nil end
    local info = Call(CM.GetMapInfoAtPosition, map, x, y)
    local zone = info and info.mapID
    if type(zone) ~= "number" or zone == map then return nil end
    local zkind = tonumber(info.mapType) or S.MapType(zone)
    if zkind and zkind < S.ZONE_TYPE then return nil end
    local x1, x2, y1, y2 = Call(CM.GetMapRectOnMap, zone, map)
    if type(x1) ~= "number" or type(x2) ~= "number" or type(y1) ~= "number" or type(y2) ~= "number"
        or x2 <= x1 or y2 <= y1 then return nil end
    return zone, x1, x2, y1, y2
end

-- What a sitting covered on one map as it was written down: x1, y1, x2, y2, any
local function RawBounds(sitting, map)
    local x1, y1, x2, y2 = 1, 1, 0, 0
    local any = false
    local function Take(x, y)
        if type(x) ~= "number" or type(y) ~= "number" then return end
        any = true
        x1, x2 = math.min(x1, x), math.max(x2, x)
        y1, y2 = math.min(y1, y), math.max(y2, y)
    end
    local pts = sitting.trail and sitting.trail[map] or {}
    for i = 1, #pts - 1, 2 do Take(pts[i], pts[i + 1]) end
    for _, scene in ipairs(sitting.scenes or {}) do
        if scene.map == map and scene.x then Take(scene.x, scene.y) end
        for _, mk in ipairs(scene.marks or {}) do
            if (mk.map or scene.map) == map then Take(mk.x, mk.y) end
        end
    end
    return x1, y1, x2, y2, any
end

-- The map a recorded one is drawn on: {map = itself}, or for a continent the day stayed in one zone
-- of, {map = zone, x1, y1, w, h} (the zone's place on it). Kept per sitting (not saved); the one
-- still being written is looked at anew each time it is drawn (S.FreshArt).
local artOf = setmetatable({}, {__mode = "k"})
function S.FreshArt(sitting)
    if sitting ~= nil and sitting == S.sitting then artOf[sitting] = nil end
end
function S.ArtOf(sitting, map)
    local byMap = artOf[sitting]
    if not byMap then byMap = {}; artOf[sitting] = byMap end
    local art = byMap[map]
    if art then return art end
    art = {map = map}
    local x1, y1, x2, y2, any = RawBounds(sitting, map)
    if any then
        local zone, zx1, zx2, zy1, zy2 = S.ZoneAt(map, (x1 + x2) / 2, (y1 + y2) / 2)
        -- only when the day fits that zone (a flight across the continent stays on the continent)
        if zone and (x2 - x1) <= (zx2 - zx1) * 1.5 and (y2 - y1) <= (zy2 - zy1) * 1.5 then
            art = {map = zone, x1 = zx1, y1 = zy1, w = zx2 - zx1, h = zy2 - zy1}
        end
    end
    byMap[map] = art
    return art
end

-- Where a point written down on `map` lies on the map drawn, `drawn` (nil: not on it)
function S.Place(sitting, map, drawn, x, y)
    if type(x) ~= "number" or type(y) ~= "number" or map == nil then return nil end
    local art = S.ArtOf(sitting, map)
    if art.map ~= drawn then return nil end
    if not art.w then return x, y end
    return (x - art.x1) / art.w, (y - art.y1) / art.h
end

-- The maps a sitting was on, the one it spent most on first (the trail's points, the stops, the marks);
-- 3.22.0: the maps they are drawn on, a zone before a continent
function S.Maps(sitting)
    local weight = {}
    local function Add(map, w)
        if map == nil then return end
        local drawn = S.ArtOf(sitting, map).map
        weight[drawn] = (weight[drawn] or 0) + w
    end
    for map, pts in pairs(sitting.trail or {}) do Add(map, #pts / 2) end
    for _, scene in ipairs(sitting.scenes or {}) do
        if scene.map then Add(scene.map, 1 + ((scene.t2 or 0) - (scene.t1 or 0)) / 60) end
        for _, mk in ipairs(scene.marks or {}) do Add(mk.map or scene.map, 0.5) end
    end
    local list, wide = {}, {}
    for map in pairs(weight) do
        local kind = S.MapType(map)
        wide[map] = kind ~= nil and kind < S.ZONE_TYPE
        list[#list + 1] = map
    end
    table.sort(list, function(x, y)
        if wide[x] ~= wide[y] then return not wide[x] end
        if weight[x] ~= weight[y] then return weight[x] > weight[y] end
        return x < y
    end)
    return list
end

-- The part of the map drawn the way, the stops and the marks lie in, a little more: x1, y1, x2, y2 in 0..1
function S.Bounds(sitting, drawn)
    local x1, y1, x2, y2 = 1, 1, 0, 0
    local any = false
    local function Take(map, x, y)
        local px, py = S.Place(sitting, map, drawn, x, y)
        if not px or px < -0.02 or px > 1.02 or py < -0.02 or py > 1.02 then return end
        any = true
        x1, x2 = math.min(x1, px), math.max(x2, px)
        y1, y2 = math.min(y1, py), math.max(y2, py)
    end
    for map, pts in pairs(sitting.trail or {}) do
        for i = 1, #pts - 1, 2 do Take(map, pts[i], pts[i + 1]) end
    end
    for _, scene in ipairs(sitting.scenes or {}) do
        if scene.x then Take(scene.map, scene.x, scene.y) end
        for _, mk in ipairs(scene.marks or {}) do Take(mk.map or scene.map, mk.x, mk.y) end
    end
    if not any then return 0, 0, 1, 1 end
    local pad = 0.06
    return math.max(0, x1 - pad), math.max(0, y1 - pad), math.min(1, x2 + pad), math.min(1, y2 + pad)
end

-- ============================================================================
-- The game's events
-- ============================================================================

local EVENTS = {
    PLAYER_ENTERING_WORLD = function()
        if not On() then return end
        S:Sitting()
        local inside, kind = Call(G("IsInInstance"))
        if inside and (kind == "party" or kind == "raid") then
            local name = Readable(Call(G("GetInstanceInfo")))
            if name and not (S.scene and S.scene.dungeon == name) then S:OnDungeon(name) end
        end
    end,
    ZONE_CHANGED = function() if On() then S:Scene() end end,
    ZONE_CHANGED_INDOORS = function() if On() then S:Scene() end end,
    ZONE_CHANGED_NEW_AREA = function()
        if not On() then return end
        local scene = S.scene
        if scene and scene.flewTo and scene.flew then scene.flewDone = true end
        S:Scene()
    end,
    CHAT_MSG_COMBAT_XP_GAIN = function(message)
        local name = Killed(message)
        if name then S:OnKill(name) end
    end,
    PLAYER_LEVEL_UP = function(level)
        -- the level is the sitting's: the new level begins a new chapter after this one is told
        S:OnLevel(level)
        if C_Timer and C_Timer.After then C_Timer.After(1, function() if On() then S:NewSitting(Now()) end end) end
    end,
}
S.EVENTS = EVENTS

function S:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local frame = CreateFrame("Frame")
    for event in pairs(EVENTS) do pcall(frame.RegisterEvent, frame, event) end
    frame:SetScript("OnEvent", function(_, event, ...)
        local fn = EVENTS[event]
        if fn then pcall(fn, ...) end
    end)
    if C_Timer and C_Timer.NewTicker then
        self.ticker = C_Timer.NewTicker(self.SAMPLE, function() pcall(S.Sample, S) end)
    end
    self.frame = frame
end

S:Initialize()
