--[[
    QuestMaster Diary (3.4.0)
    -------------------------
    What happens to the character, written down day by day: how long it played
    and from which level to which, each level reached and where, the zones seen
    for the first time, the quests handed in, who it grouped with and for how
    long, who it whispered with and traded with (names and how often - never
    what was said), each death and what killed it, the close calls, the group
    members who died, the dungeon runs (who came along, how long, the bosses,
    the wipes), the good loot and the first item of each quality.

    Shown as a book (the parchment of Media\Dialogue): the days on the left,
    the chosen day told on the right; a chapter "People" with a page for each
    person. Opened from the hub window (section Journal: Diary, People) and
    Settings > Journal.

    The idea is Social Diary's (github.com/social-diary/social_diary, GPL-3.0):
    a journal of what happens to a character. None of its code is used.

    Kept per character (db.char.diary): days {date = day}, people {name =
    person}, zones {name = first time}, firsts {quality = item}. Only on this
    computer. profile.diary: enabled, whispers, loot (each on).
]]

local addonName, QM = ...
local L = QM.L

local Diary = {}
QM.Diary = Diary

Diary.MAX_DAYS = 400            -- the oldest day goes when there are more
Diary.MAX_EVENTS = 250          -- per day
Diary.MAX_PEOPLE = 1500
Diary.CLOSE_CALL = 0.05         -- health share that counts as a close call
Diary.LOOT_QUALITY = 3          -- own loot worth a line: rare and better
Diary.GROUP_LOOT_QUALITY = 4    -- a group member's: epic and better
-- 3.10.0: what Modules\DiaryRecords.lua adds - a line for each new kind of event, paragraphs for
-- a day's and a person's page, and the chapter of the players seen
Diary.LINES = {}
Diary.DAY_EXTRAS = {}
Diary.PERSON_EXTRAS = {}

local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function Readable(v) if Secret(v) then return nil end return v end
local function Now() return (time and time()) or 0 end
local function Pass(ok, ...) if not ok then return nil end return ... end
local function Call(fn, ...) if type(fn) ~= "function" then return nil end return Pass(pcall(fn, ...)) end
local function G(name) return _G[name] end

local function Settings()
    local p = QM.db and QM.db.profile
    return p and p.diary or {}
end

function Diary:Enabled() return Settings().enabled ~= false end

-- A name without its realm
local function Short(name)
    name = Readable(name)
    if type(name) ~= "string" or name == "" then return nil end
    return (name:gsub("%-.*$", ""))
end
Diary.Short = Short

local function Zone() return Readable(Call(G("GetRealZoneText"))) or "" end
local function SubZone() return Readable(Call(G("GetSubZoneText"))) or "" end
local function Level() return tonumber(Call(G("UnitLevel"), "player")) or 1 end

-- ============================================================================
-- The record
-- ============================================================================

function Diary:Store()
    local char = QM.db and QM.db.char
    if not char then self.memory = self.memory or {} char = self.memory end
    local d = char.diary
    if type(d) ~= "table" then
        d = {version = 1, began = Now(), beganLevel = Level(), beganZone = Zone(), days = {}, people = {}, zones = {}, firsts = {}}
        char.diary = d
    end
    d.days, d.people, d.zones, d.firsts = d.days or {}, d.people or {}, d.zones or {}, d.firsts or {}
    return d
end

function Diary.DateOf(t)
    return (date and date("%Y-%m-%d", t or Now())) or "?"
end

-- Today's page, made when wanted; the oldest pages go past MAX_DAYS
function Diary:Day(t)
    local d = self:Store()
    local key = self.DateOf(t)
    local day = d.days[key]
    if not day then
        day = {date = key, first = t or Now(), last = t or Now(), played = 0, levelFrom = Level(), levelTo = Level(),
            quests = 0, zones = {}, together = {}, whispers = {}, events = {}}
        d.days[key] = day
        local keys = {}
        for k in pairs(d.days) do keys[#keys + 1] = k end
        if #keys > self.MAX_DAYS then
            table.sort(keys)
            for i = 1, #keys - self.MAX_DAYS do d.days[keys[i]] = nil end
        end
    end
    return day
end

-- One line of the day: its kind and what belongs to it
function Diary:Note(kind, fields)
    if not self:Enabled() then return nil end
    local day = self:Day()
    if #day.events >= self.MAX_EVENTS then return nil end
    local e = {k = kind, t = Now(), z = Zone(), l = Level()}
    for key, value in pairs(fields or {}) do e[key] = value end
    day.events[#day.events + 1] = e
    day.last = e.t
    day.levelTo = math.max(day.levelTo or 1, e.l or 1)
    -- 3.16.0: the story tells it too, in its place among the rest (Modules\DiaryMoments.lua)
    if self.Moments then pcall(self.Moments.OnNote, self.Moments, e) end
    return e
end

-- A person met: made the first time, kept up to date every time
function Diary:Person(name, unit)
    name = Short(name)
    if not name then return nil end
    local d = self:Store()
    local p = d.people[name]
    if not p then
        local count = 0
        for _ in pairs(d.people) do count = count + 1 end
        if count >= self.MAX_PEOPLE then return nil end
        p = {name = name, first = Now(), groups = 0, minutes = 0, whispers = 0, trades = 0, dungeons = 0, deaths = 0}
        d.people[name] = p
    end
    p.last = Now()
    if unit then
        local _, class = Call(G("UnitClass"), unit)
        local race = Call(G("UnitRace"), unit)
        local level = Call(G("UnitLevel"), unit)
        local guild = Call(G("GetGuildInfo"), unit)
        p.class = Readable(class) or p.class
        p.race = Readable(race) or p.race
        if type(level) == "number" and level > 0 then p.level = level end
        p.guild = Readable(guild) or p.guild
    end
    return p
end

-- ============================================================================
-- The time played, the zones
-- ============================================================================

-- Every minute (and at every event) the clock moves on: the day's played time and the zone's
function Diary:Tick()
    if not self:Enabled() then return end
    local now = Now()
    local day = self:Day(now)
    local last = self.lastTick
    self.lastTick = now
    if not last then return end
    local gap = now - last
    if gap <= 0 or gap > 300 then return end   -- away (or the computer asleep): not played
    day.played = (day.played or 0) + gap
    day.last = now
    local zone = Zone()
    if zone ~= "" then day.zones[zone] = (day.zones[zone] or 0) + gap end
    -- the group: time together
    for name in pairs(self.group or {}) do
        day.together[name] = (day.together[name] or 0) + gap
        local p = self:Store().people[name]
        if p then p.minutes = (p.minutes or 0) + gap / 60 end
    end
    if self.run then self.run.seconds = (self.run.seconds or 0) + gap end
end

function Diary:OnZone()
    local zone = Zone()
    if zone == "" then return end
    local d = self:Store()
    if not d.zones[zone] then
        d.zones[zone] = Now()
        self:Note("zone", {name = zone})
    end
    self:CheckInstance()
end

-- ============================================================================
-- Levels, quests, deaths, close calls
-- ============================================================================

function Diary:OnLevel(level)
    level = tonumber(level) or Level()
    local day = self:Day()
    day.levelTo = math.max(day.levelTo or 1, level)
    self:Note("level", {v = level, sub = SubZone()})
end

function Diary:OnQuestDone()
    if not self:Enabled() then return end
    local day = self:Day()
    day.quests = (day.quests or 0) + 1
end

-- The last one that hurt the player (the combat log): for a death or a close call
-- (every hit in a fight: three fields, no new table)
function Diary:OnHurt(source, guid)
    if type(source) ~= "string" or source == "" or Secret(source) then return end
    local foe = self.lastFoe
    if not foe then foe = {} self.lastFoe = foe end
    foe.name, foe.guid, foe.at = source, guid, Now()
end

local function FoeLevel(guid)
    -- the level is known only for a unit in sight: the target or the mouse
    for _, unit in ipairs({"target", "mouseover", "targettarget"}) do
        local ok, g = pcall(G("UnitGUID") or function() end, unit)
        if ok and g and g == guid then
            local level = Call(G("UnitLevel"), unit)
            local class = Call(G("UnitClassification"), unit)
            return level, class
        end
    end
    return nil
end

function Diary:OnDead()
    local foe = self.lastFoe
    local fresh = foe and (Now() - (foe.at or 0)) <= 15
    local level, class = nil, nil
    if fresh and foe.guid then level, class = FoeLevel(foe.guid) end
    self:Note("death", {by = fresh and foe.name or nil, lv = level, elite = class == "elite" or class == "rareelite" or class == "worldboss"})
    if self.Story then pcall(self.Story.OnDeath, self.Story, fresh and foe.name or nil) end
    self.closeCall = nil
    if self.run then self.run.myDeaths = (self.run.myDeaths or 0) + 1 end
end

-- The player's health: under CLOSE_CALL and alive is a close call (told once the fight is over)
function Diary:OnHealth()
    local hp, max = Call(G("UnitHealth"), "player"), Call(G("UnitHealthMax"), "player")
    -- (a hidden value cannot be compared: no close call then)
    if Secret(hp) or Secret(max) then return end
    if type(hp) ~= "number" or type(max) ~= "number" or max <= 0 or hp <= 0 then return end
    local share = hp / max
    if share < self.CLOSE_CALL then
        local foe = self.lastFoe
        if not self.closeCall or share < self.closeCall.share then
            self.closeCall = {share = share, by = foe and foe.name or nil}
        end
    end
end

function Diary:OnFightOver()
    local call = self.closeCall
    self.closeCall = nil
    local dead = Call(G("UnitIsDeadOrGhost"), "player")
    if call and not dead then
        self:Note("close", {by = call.by, pct = math.max(1, math.floor(call.share * 100 + 0.5))})
        if self.Story then pcall(self.Story.OnClose, self.Story, call.by, math.max(1, math.floor(call.share * 100 + 0.5))) end
    end
end

-- ============================================================================
-- The group
-- ============================================================================

-- Who is in the group now: name -> unit
function Diary:Members()
    local list = {}
    local raid = Call(G("IsInRaid"))
    local count = tonumber(Call(G("GetNumGroupMembers"))) or 0
    if raid then
        for i = 1, count do
            local unit = "raid" .. i
            local name = Short(Call(G("UnitName"), unit))
            if name and not Call(G("UnitIsUnit"), unit, "player") then list[name] = unit end
        end
    else
        for i = 1, 4 do
            local unit = "party" .. i
            local name = Short(Call(G("UnitName"), unit))
            if name then list[name] = unit end
        end
    end
    return list
end

function Diary:OnGroup()
    if not self:Enabled() then return end
    self:Tick()
    local now = self:Members()
    local before = self.group or {}
    for name, unit in pairs(now) do
        if not before[name] then
            -- 3.11.0: someone grouped with before, or marked, is with you again
            local known = self:Store().people[name]
            if known and self.Reunion and ((known.groups or 0) > 0 or known.tag) then
                pcall(self.Reunion, self, name, "group", known)
            end
            local p = self:Person(name, unit)
            if p then p.groups = (p.groups or 0) + 1 end
            self:Note("joined", {who = name})
            if self.run then self.run.members[name] = true end
        end
    end
    self.group = now
end

function Diary:InGroup(name) return name ~= nil and self.group ~= nil and self.group[name] ~= nil end

-- Someone of the group died (the combat log's UNIT_DIED)
function Diary:OnSomeoneDied(name)
    name = Short(name)
    if not (name and self:InGroup(name)) then return end
    local p = self:Store().people[name]
    if p then p.deaths = (p.deaths or 0) + 1 end
    self:Note("died", {who = name})
    if self.run then self.run.deaths = (self.run.deaths or 0) + 1 end
end

-- ============================================================================
-- Whispers and trades: names and how often, never what was said
-- ============================================================================

function Diary:OnWhisper(name)
    if not self:Enabled() or Settings().whispers == false then return end
    name = Short(name)
    if not name then return end
    local day = self:Day()
    day.whispers[name] = (day.whispers[name] or 0) + 1
    local p = self:Person(name)
    if p then p.whispers = (p.whispers or 0) + 1 end
    if self.Moments then pcall(self.Moments.OnWhisper, self.Moments, name) end
end

function Diary:OnTradeShow()
    self.tradeWith = Short(Call(G("UnitName"), "NPC"))
end

function Diary:OnTradeDone()
    local name = self.tradeWith
    self.tradeWith = nil
    if not name then return end
    local p = self:Person(name)
    if p then p.trades = (p.trades or 0) + 1 end
    self:Note("trade", {who = name})
end

-- ============================================================================
-- Dungeons and raids
-- ============================================================================

function Diary:CheckInstance()
    if not self:Enabled() then return end
    local inside, kind = Call(G("IsInInstance"))
    local name = Readable(Call(G("GetInstanceInfo")))
    if inside and (kind == "party" or kind == "raid") and name then
        if self.run and self.run.name == name then return end
        if self.run then self:EndRun() end
        local members = {}
        for n in pairs(self.group or self:Members()) do members[n] = true end
        self.run = {name = name, raid = kind == "raid", start = Now(), seconds = 0, members = members,
            bosses = {}, wipes = 0, deaths = 0, myDeaths = 0}
    elseif self.run then
        self:EndRun()
    end
end

function Diary:EndRun()
    local run = self.run
    self.run = nil
    if not run then return end
    local who = {}
    for name in pairs(run.members) do
        who[#who + 1] = name
        local p = self:Store().people[name]
        if p then p.dungeons = (p.dungeons or 0) + 1 end
    end
    table.sort(who)
    local d = self:Store()
    local first = not d.firsts.dungeon
    if first then d.firsts.dungeon = Now() end
    self:Note("dungeon", {first = first or nil, name = run.name, raid = run.raid or nil, who = who, min = math.floor((run.seconds or 0) / 60 + 0.5),
        bosses = run.bosses, wipes = run.wipes, deaths = run.deaths, myDeaths = run.myDeaths})
end

function Diary:OnEncounter(name, success)
    local run = self.run
    if not run then return end
    name = Readable(name)
    if self.Moments then pcall(self.Moments.OnBoss, self.Moments, name, success == 1 or success == true) end
    if success == 1 or success == true then
        if name then
            for _, b in ipairs(run.bosses) do if b == name then return end end
            run.bosses[#run.bosses + 1] = name
        end
    else
        run.wipes = (run.wipes or 0) + 1
    end
end

-- ============================================================================
-- Loot
-- ============================================================================

local QUALITY_COLOUR = {["9d9d9d"] = 0, ["ffffff"] = 1, ["1eff00"] = 2, ["0070dd"] = 3, ["a335ee"] = 4, ["ff8000"] = 5}

function Diary.QualityOf(link)
    if type(link) ~= "string" then return nil end
    local quality = select(3, Call(G("GetItemInfo"), link))
    if type(quality) == "number" then return quality end
    local hex = link:match("|c%x%x(%x%x%x%x%x%x)")
    return hex and QUALITY_COLOUR[hex:lower()] or nil
end

-- The game's loot line as a pattern ("You receive loot: %s." -> "^You receive loot: (.+)%.$")
local function Pattern(text)
    if type(text) ~= "string" or text == "" then return nil end
    local p = text:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
    p = p:gsub("%%%%s", "(.+)"):gsub("%%%%d", "%%d+")
    return "^" .. p .. "$"
end
Diary.Pattern = Pattern

local LINK = "(|c%x+|Hitem:.-|h.-|h|r)"

-- Who got which item from a loot line: "you" for the player, a name for another, nil for none
function Diary.LootOf(message)
    message = Readable(message)
    if type(message) ~= "string" then return nil end
    local link = message:match(LINK)
    if not link then return nil end
    for _, global in ipairs({"LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_SELF", "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF"}) do
        local p = Pattern(G(global))
        if p and message:match(p) then return "you", link end
    end
    for _, global in ipairs({"LOOT_ITEM_MULTIPLE", "LOOT_ITEM"}) do
        local p = Pattern(G(global))
        local who = p and message:match(p)
        if who then return Short(who), link end
    end
    return nil
end

function Diary:OnLoot(message)
    if not self:Enabled() or Settings().loot == false then return end
    local who, link = self.LootOf(message)
    if not who then return end
    local quality = self.QualityOf(link)
    if not quality then return end
    if who == "you" then
        local d = self:Store()
        local first = quality >= 2 and not d.firsts[quality]
        if first then d.firsts[quality] = {link = link, t = Now(), l = Level()} end
        if quality >= self.LOOT_QUALITY or first then
            self:Note("loot", {link = link, q = quality, first = first or nil})
            if self.run then self.run.loot = (self.run.loot or 0) + 1 end
        end
    elseif quality >= self.GROUP_LOOT_QUALITY and self:InGroup(who) then
        self:Note("loot", {link = link, q = quality, who = who})
    end
end

-- ============================================================================
-- The day told
-- ============================================================================

local function Duration(seconds)
    seconds = math.floor(tonumber(seconds) or 0)
    local h, m = math.floor(seconds / 3600), math.floor(seconds % 3600 / 60)
    if h > 0 then return string.format(L["DIARY_HM"], h, m) end
    return string.format(L["DIARY_M"], math.max(1, m))
end
Diary.Duration = Duration

local function Names(list, most)
    most = most or 4
    local shown = {}
    for i = 1, math.min(#list, most) do shown[#shown + 1] = list[i] end
    local text = table.concat(shown, ", ")
    if #list > most then text = text .. " " .. string.format(L["DIARY_AND_MORE"], #list - most) end
    return text
end

-- The keys of a table sorted by their values, largest first
local function ByMost(t)
    local keys = {}
    for k in pairs(t or {}) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) if t[a] ~= t[b] then return t[a] > t[b] end return a < b end)
    return keys
end

-- 3.13.0: who was there at a death, and the first of a kind (Modules\DiaryRecords.lua writes them)
function Diary.DeathExtra(e, text)
    if e.with and #e.with > 0 then text = text .. " " .. string.format(L["DIARY_DEATH_WITH"], table.concat(e.with, ", ")) end
    if e.near and e.near > 0 then text = text .. " " .. string.format(L["DIARY_DEATH_NEAR"], e.near) end
    if e.first then text = text .. " " .. L["DIARY_FIRST_MARK"] end
    return text
end

-- One event in words, or nil
function Diary:Line(e)
    local k = e.k
    if k == "level" then
        local where = (e.sub and e.sub ~= "" and e.sub ~= e.z) and (e.sub .. ", " .. tostring(e.z)) or tostring(e.z)
        return string.format(L["DIARY_LEVEL"], e.v or e.l or 0, where)
    elseif k == "zone" then
        return string.format(L["DIARY_ZONE"], tostring(e.name))
    elseif k == "death" then
        if e.by then
            local foe = e.by
            if e.lv and e.lv > 0 then foe = foe .. " (" .. string.format(L["DIARY_LV"], e.lv) .. (e.elite and (" " .. L["DIARY_ELITE"]) or "") .. ")" end
            return Diary.DeathExtra(e, string.format(L["DIARY_DEATH_BY"], foe, tostring(e.z)))
        end
        return Diary.DeathExtra(e, string.format(L["DIARY_DEATH"], tostring(e.z)))
    elseif k == "close" then
        if e.by then return string.format(L["DIARY_CLOSE_BY"], e.by, e.pct or 1) end
        return string.format(L["DIARY_CLOSE"], e.pct or 1)
    elseif k == "died" then
        return string.format(L["DIARY_DIED"], tostring(e.who))
    elseif k == "trade" then
        return string.format(L["DIARY_TRADE"], tostring(e.who))
    elseif k == "loot" then
        if e.who then return string.format(L["DIARY_LOOT_OTHER"], e.who, tostring(e.link)) end
        if e.first then
            -- 3.24.0: only uncommon to legendary have a line of their own - an heirloom (7) showed
            -- the text's name and no item (L never answers nil, so the "or" never caught it)
            local first = rawget(L, "DIARY_LOOT_FIRST_" .. tostring(e.q or 2))
            return string.format(first or L["DIARY_LOOT"], tostring(e.link))
        end
        return string.format(L["DIARY_LOOT"], tostring(e.link))
    elseif k == "dungeon" then
        local parts = {string.format(L["DIARY_DUNGEON"], tostring(e.name), Duration((e.min or 0) * 60))}
        if e.who and #e.who > 0 then parts[#parts + 1] = string.format(L["DIARY_DUNGEON_WITH"], Names(e.who, 5)) end
        if e.bosses and #e.bosses > 0 then parts[#parts + 1] = string.format(L["DIARY_DUNGEON_BOSSES"], Names(e.bosses, 6)) end
        if (e.wipes or 0) > 0 then parts[#parts + 1] = string.format(L["DIARY_DUNGEON_WIPES"], e.wipes) end
        if (e.deaths or 0) + (e.myDeaths or 0) > 0 then
            parts[#parts + 1] = string.format(L["DIARY_DUNGEON_DEATHS"], (e.deaths or 0) + (e.myDeaths or 0))
        end
        if e.first then parts[#parts + 1] = L["DIARY_FIRST_MARK"] end
        return table.concat(parts, " ")
    end
    local more = Diary.LINES[k]
    if more then
        local ok, line = pcall(more, e)
        if ok then return line end
    end
    return nil
end

-- The day as paragraphs: the summary, then what happened in order, then the people
function Diary:DayText(day)
    local out = {}
    local levels = (day.levelTo or 0) > (day.levelFrom or 0)
        and string.format(L["DIARY_DAY_LEVELS"], day.levelFrom, day.levelTo)
        or string.format(L["DIARY_DAY_LEVEL"], day.levelFrom or 1)
    out[#out + 1] = string.format(L["DIARY_DAY_PLAYED"], Duration(day.played), levels)
    local zones = ByMost(day.zones)
    if #zones > 0 then
        local list = {}
        for i = 1, math.min(3, #zones) do list[#list + 1] = zones[i] .. " (" .. Duration(day.zones[zones[i]]) .. ")" end
        out[#out + 1] = string.format(L["DIARY_DAY_ZONES"], table.concat(list, ", "))
    end
    if (day.quests or 0) > 0 then out[#out + 1] = string.format(L["DIARY_DAY_QUESTS"], day.quests) end
    -- 3.10.0: the day's sums of Modules\DiaryRecords.lua (quests by name, places found, skills, ...)
    for _, extra in ipairs(Diary.DAY_EXTRAS) do
        local ok, lines = pcall(extra, day)
        if ok and type(lines) == "table" then
            for _, line in ipairs(lines) do out[#out + 1] = line end
        end
    end
    for _, e in ipairs(day.events or {}) do
        local line = (e.k ~= "joined") and self:Line(e) or nil
        if line then out[#out + 1] = line end
    end
    local together = ByMost(day.together)
    if #together > 0 then
        local list = {}
        for i = 1, math.min(5, #together) do list[#list + 1] = together[i] .. " (" .. Duration(day.together[together[i]]) .. ")" end
        out[#out + 1] = string.format(L["DIARY_DAY_TOGETHER"], table.concat(list, ", "))
    end
    local whispers = ByMost(day.whispers)
    if #whispers > 0 then
        local list = {}
        for i = 1, math.min(5, #whispers) do list[#list + 1] = whispers[i] .. " (" .. day.whispers[whispers[i]] .. ")" end
        out[#out + 1] = string.format(L["DIARY_DAY_WHISPERS"], table.concat(list, ", "))
    end
    return out
end

-- The days, newest first
function Diary:Days()
    local list = {}
    for _, day in pairs(self:Store().days) do list[#list + 1] = day end
    table.sort(list, function(a, b) return tostring(a.date) > tostring(b.date) end)
    return list
end

-- The people, the most time together first
function Diary:People()
    local list = {}
    for _, p in pairs(self:Store().people) do list[#list + 1] = p end
    table.sort(list, function(a, b)
        local ma, mb = (a.minutes or 0) + (a.whispers or 0), (b.minutes or 0) + (b.whispers or 0)
        if ma ~= mb then return ma > mb end
        return tostring(a.name) < tostring(b.name)
    end)
    return list
end

function Diary:PersonText(p)
    local out = {}
    local who = {}
    if p.level then who[#who + 1] = string.format(L["DIARY_LV"], p.level) end
    if p.race then who[#who + 1] = p.race end
    if p.class then
        local names = G("LOCALIZED_CLASS_NAMES_MALE")
        who[#who + 1] = (type(names) == "table" and names[p.class]) or p.class
    end
    if #who > 0 then out[#out + 1] = table.concat(who, " ") .. (p.guild and (" <" .. p.guild .. ">") or "") end
    out[#out + 1] = string.format(L["DIARY_MET"], self.DateOf(p.first), self.DateOf(p.last))
    if (p.groups or 0) > 0 then out[#out + 1] = string.format(L["DIARY_P_GROUPS"], p.groups, Duration((p.minutes or 0) * 60)) end
    if (p.dungeons or 0) > 0 then out[#out + 1] = string.format(L["DIARY_P_DUNGEONS"], p.dungeons) end
    if (p.whispers or 0) > 0 then out[#out + 1] = string.format(L["DIARY_P_WHISPERS"], p.whispers) end
    if (p.trades or 0) > 0 then out[#out + 1] = string.format(L["DIARY_P_TRADES"], p.trades) end
    if (p.deaths or 0) > 0 then out[#out + 1] = string.format(L["DIARY_P_DEATHS"], p.deaths) end
    for _, extra in ipairs(Diary.PERSON_EXTRAS) do
        local ok, lines = pcall(extra, p)
        if ok and type(lines) == "table" then
            for _, line in ipairs(lines) do out[#out + 1] = line end
        end
    end
    return out
end

function Diary:Forget()
    local char = QM.db and QM.db.char
    if char then char.diary = nil else self.memory = nil end
    self.group, self.run = nil, nil
    if self.book and self.book:IsShown() then self:Paint() end
end

-- Settings > Journal "Forget the diary": asked first (it cannot be undone)
local FORGET_POPUP = "QUESTMASTER_DIARY_FORGET"
function Diary:ConfirmForget()
    if type(StaticPopupDialogs) ~= "table" or type(StaticPopup_Show) ~= "function" then return false end
    StaticPopupDialogs[FORGET_POPUP] = {
        text = L["DIARY_FORGET_CONFIRM"], button1 = L["DIARY_FORGET"], button2 = CANCEL or "Cancel",
        OnAccept = function() Diary:Forget() end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show(FORGET_POPUP)
    return true
end

-- ============================================================================
-- The book: two pages of parchment in a leather cover
-- ============================================================================

Diary.BOOK_W, Diary.BOOK_H = 880, 580
Diary.ROWS = 15
local INK, HEAD, SOFT = {0.20, 0.12, 0.05}, {0.45, 0.11, 0.04}, {0.38, 0.29, 0.19}
-- 3.5.0: the book in the one look: parchment pages and ink, or the dark design's pages and light writing
local DARK_INK, DARK_SOFT = {0.92, 0.90, 0.84}, {0.70, 0.68, 0.62}
-- 3.9.0: the dialogue window's look (the player's wish: the same parchment as while questing) -
-- the scroll by default, the dark card when that is chosen there
local function Paper()
    local D = QM.Dialogue
    if D and D.IsScroll then return D.IsScroll() end
    return true
end
local function DarkHead()
    if QM.UI and QM.UI.Accent then return {QM.UI.Accent()} end
    return {0.95, 0.78, 0.25}
end

local function ArtPath() return QM.Dialogue and QM.Dialogue.ART or nil end
local function Font() return QM.GetFont and QM:GetFont() or "Fonts\\FRIZQT__.TTF" end

local function Words(parent, size, colour, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(Font(), size, "")
    fs:SetTextColor(colour[1], colour[2], colour[3])
    fs:SetJustifyH(justify or "LEFT")
    fs:SetJustifyV("TOP")
    if fs.SetWordWrap then fs:SetWordWrap(true) end
    return fs
end

-- 3.7.0: a button of each look on one place - the leather one on parchment, QuestMaster's
-- plain one in the dark look (Diary:StyleBook shows one). Placed, sized and shown as one.
local function Button(parent, text, onClick)
    local D = QM.Dialogue
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(120, 30)
    local leather = (D and D.ArtButton) and D.ArtButton(holder) or CreateFrame("Button", nil, holder)
    local plain = (QM.UI and QM.UI.PlainButton) and QM.UI.PlainButton(holder) or CreateFrame("Button", nil, holder)
    for _, b in ipairs({leather, plain}) do
        b:SetAllPoints(holder)
        if b.SetText then b:SetText(text) end
        b:SetScript("OnClick", onClick)
    end
    plain:Hide()
    holder.leather, holder.plain = leather, plain
    function holder:Look(paper)
        if paper then self.plain:Hide(); self.leather:Show() else self.leather:Hide(); self.plain:Show() end
    end
    function holder:Click() local b = self.leather:IsShown() and self.leather or self.plain; local fn = b:GetScript("OnClick"); if fn then fn(b) end end
    return holder
end
Diary.Button = Button

-- A date as the language writes it
function Diary.DateText(key)
    local y, m, d = tostring(key or ""):match("^(%d+)%-(%d+)%-(%d+)$")
    if not y then return tostring(key) end
    return (L["DIARY_DATE"]:gsub("YYYY", y):gsub("MM", m):gsub("DD", d))
end

function Diary:MakeBook()
    if self.book or not CreateFrame then return self.book end
    local W, H = self.BOOK_W, self.BOOK_H
    local f = CreateFrame("Frame", "QuestMasterDiary", UIParent, _G.BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(W, H)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(s) s:StartMoving() end)
    f:SetScript("OnDragStop", function(s) s:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(s) end end)
    if UISpecialFrames then table.insert(UISpecialFrames, "QuestMasterDiary") end
    -- the cover: dark leather
    if f.SetBackdrop then
        f:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 2})
        f:SetBackdropColor(0.24, 0.13, 0.07, 1)
        f:SetBackdropBorderColor(0.12, 0.06, 0.03, 1)
    end
    -- the two pages and the fold between them
    local half = (W - 36) / 2
    f.left = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.left:SetPoint("TOPLEFT", 14, -14)
    f.left:SetSize(half, H - 28)
    f.right = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.right:SetPoint("TOPRIGHT", -14, -14)
    f.right:SetSize(half, H - 28)
    local art = ArtPath()
    for _, page in ipairs({f.left, f.right}) do
        if art then page:SetTexture(art .. "page") else page:SetColorTexture(0.93, 0.85, 0.66, 1) end
    end
    f.fold = f:CreateTexture(nil, "BACKGROUND", nil, 2)
    f.fold:SetPoint("TOP", 0, -14)
    f.fold:SetPoint("BOTTOM", 0, 14)
    f.fold:SetWidth(10)
    f.fold:SetColorTexture(0.12, 0.06, 0.03, 0.55)

    f.close = (QM.UI and QM.UI.CloseButton) and QM.UI.CloseButton(f) or CreateFrame("Button", nil, f)
    f.close:SetSize(22, 22)
    f.close:SetPoint("TOPRIGHT", -2, -2)
    f.close:SetScript("OnClick", function() f:Hide() end)

    -- left page: the character, how it began, the list
    local lx = 34
    f.name = Words(f, 20, HEAD)
    f.name:SetPoint("TOPLEFT", lx, -36)
    f.name:SetWidth(half - 40)
    f.who = Words(f, 11, SOFT)
    f.who:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -4)
    f.who:SetWidth(half - 40)
    f.began = Words(f, 11, INK)
    f.began:SetPoint("TOPLEFT", f.who, "BOTTOMLEFT", 0, -10)
    f.began:SetWidth(half - 40)
    f.tabDays = Button(f, L["DIARY_DAYS"], function() Diary.chapter = "days"; Diary:Paint() end)
    f.tabDays:SetPoint("TOPLEFT", lx, -128)
    f.tabPeople = Button(f, L["DIARY_PEOPLE"], function() Diary.chapter = "people"; Diary:Paint() end)
    f.tabPeople:SetPoint("LEFT", f.tabDays, "RIGHT", 8, 0)
    -- 3.10.0: the players seen nearby (Modules\DiaryRecords.lua)
    f.tabSeen = Button(f, L["DIARY_SEEN"], function() Diary.chapter = "seen"; Diary:Paint() end)
    f.tabSeen:SetPoint("LEFT", f.tabPeople, "RIGHT", 8, 0)
    -- 3.14.0: the story (Modules\DiaryStory.lua) - first; four tabs: narrower
    f.tabStory = Button(f, L["DIARY_STORY"], function() Diary.chapter = "story"; Diary:Paint() end)
    for _, tab in ipairs({f.tabStory, f.tabDays, f.tabPeople, f.tabSeen}) do tab:SetSize(90, 30) end
    f.tabStory:ClearAllPoints()
    f.tabStory:SetPoint("TOPLEFT", lx, -128)
    f.tabDays:ClearAllPoints()
    f.tabDays:SetPoint("LEFT", f.tabStory, "RIGHT", 6, 0)
    f.tabPeople:ClearAllPoints()
    f.tabPeople:SetPoint("LEFT", f.tabDays, "RIGHT", 6, 0)
    f.tabSeen:ClearAllPoints()
    f.tabSeen:SetPoint("LEFT", f.tabPeople, "RIGHT", 6, 0)
    -- the story's map, on the right page above the words
    if self.Story and self.Story.MakeMap then
        f.storyMap = self.Story:MakeMap(f)
        f.storyMap:SetPoint("TOPLEFT", half + 46, -84)
    end
    f.rows = {}
    for i = 1, self.ROWS do
        local row = CreateFrame("Button", nil, f)
        row:SetSize(half - 44, 22)
        row:SetPoint("TOPLEFT", lx, -168 - (i - 1) * 24)
        row.lit = row:CreateTexture(nil, "HIGHLIGHT")
        row.lit:SetAllPoints()
        row.mark = row:CreateTexture(nil, "BACKGROUND")
        row.mark:SetAllPoints()
        if art then
            row.lit:SetTexture(art .. "highlight")
            row.mark:SetTexture(art .. "highlight")
            row.mark:SetVertexColor(1, 0.8, 0.5, 1)
        else
            row.lit:SetColorTexture(0, 0, 0, 0.08)
            row.mark:SetColorTexture(0.45, 0.11, 0.04, 0.15)
        end
        row.mark:Hide()
        row.label = Words(row, 12, INK)
        row.label:SetPoint("LEFT", 4, 0)
        row.label:SetWidth(half - 190)
        if row.label.SetWordWrap then row.label:SetWordWrap(false) end
        row.right = Words(row, 10, SOFT, "RIGHT")
        row.right:SetPoint("RIGHT", -4, 0)
        row.right:SetWidth(150)
        row:SetScript("OnClick", function(s) if s.key then Diary:Select(s.key) end end)
        f.rows[i] = row
    end
    f.prevList = Button(f, "<", function() Diary.listPage = math.max(1, (Diary.listPage or 1) - 1); Diary:Paint() end)
    f.prevList:SetSize(40, 26)
    f.prevList:SetPoint("BOTTOMLEFT", lx, 30)
    f.nextList = Button(f, ">", function() Diary.listPage = (Diary.listPage or 1) + 1; Diary:Paint() end)
    f.nextList:SetSize(40, 26)
    f.nextList:SetPoint("LEFT", f.prevList, "RIGHT", 6, 0)
    f.listInfo = Words(f, 10, SOFT)
    f.listInfo:SetPoint("LEFT", f.nextList, "RIGHT", 10, 0)

    -- right page: the day or the person
    local rx = half + 46
    f.pageTitle = Words(f, 18, HEAD)
    f.pageTitle:SetPoint("TOPLEFT", rx, -36)
    f.pageTitle:SetWidth(half - 50)
    f.pageSub = Words(f, 11, SOFT)
    f.pageSub:SetPoint("TOPLEFT", f.pageTitle, "BOTTOMLEFT", 0, -4)
    f.pageSub:SetWidth(half - 50)
    f.scroll = CreateFrame("ScrollFrame", nil, f)
    f.scroll:SetPoint("TOPLEFT", rx, -90)
    f.scroll:SetSize(half - 56, H - 160)
    f.body = CreateFrame("Frame", nil, f.scroll)
    f.body:SetSize(half - 60, 10)
    f.scroll:SetScrollChild(f.body)
    f.scroll:EnableMouseWheel(true)
    f.scroll:SetScript("OnMouseWheel", function(s, delta)
        local max = math.max(0, (f.body:GetHeight() or 0) - (s:GetHeight() or 0))
        s:SetVerticalScroll(math.max(0, math.min(max, (s:GetVerticalScroll() or 0) - delta * 40)))
    end)
    f.text = Words(f.body, 13, INK)
    f.text:SetPoint("TOPLEFT")
    f.text:SetWidth(half - 64)
    if f.text.SetSpacing then f.text:SetSpacing(4) end
    -- links in the text (the loot) show their item
    if f.text.SetHyperlinksEnabled then pcall(f.text.SetHyperlinksEnabled, f.text, true) end
    f.newer = Button(f, L["DIARY_NEWER"], function() Diary:Step(-1) end)
    f.newer:SetPoint("BOTTOMLEFT", rx, 30)
    f.older = Button(f, L["DIARY_OLDER"], function() Diary:Step(1) end)
    f.older:SetPoint("BOTTOMRIGHT", -40, 30)
    -- 3.10.0: a note in your own words on the day or the person shown
    f.noteBtn = Button(f, L["DIARY_NOTE_WRITE"], function() Diary:AskNote() end)
    f.noteBtn:SetSize(110, 30)
    f.noteBtn:SetPoint("BOTTOM", f.right, "BOTTOM", 0, 16)
    -- 3.11.0: a mark on a person (friend, helper, foe, avoid), one click the next
    f.tagBtn = Button(f, L["DIARY_TAG"], function() Diary:NextTag() end)
    f.tagBtn:SetSize(110, 30)
    f.tagBtn:SetPoint("TOPRIGHT", -40, -36)
    -- 3.11.0: a search through the chapter's list
    if QM.UI and QM.UI.InputBox then
        f.search = QM.UI.InputBox(f, "book_field")
    else
        f.search = CreateFrame("EditBox", nil, f)
        if f.search.SetFont then f.search:SetFont(Font(), 12, "") end
    end
    f.search:SetSize(180, 20)
    f.search:SetPoint("BOTTOMLEFT", lx + 150, 33)
    if f.search.SetAutoFocus then f.search:SetAutoFocus(false) end
    f.search:SetScript("OnTextChanged", function(s, user)
        if user == false then return end
        Diary.search = s:GetText()
        Diary.listPage = 1
        Diary:Paint()
    end)
    f.search:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    f.search:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
    f.searchHint = f:CreateFontString(nil, "OVERLAY")
    f.searchHint:SetFont(Font(), 10, "")
    f.searchHint:SetPoint("BOTTOMLEFT", f.search, "TOPLEFT", 2, 2)
    f.searchHint:SetText(L["DIARY_SEARCH"])

    f:Hide()
    self.book = f
    return f
end

-- The list of the chapter: {key, label, right}
function Diary:List()
    local list = {}
    if self.chapter == "story" then
        if self.Story then return self.Story:List() end
        return list
    end
    if self.chapter == "seen" then
        if self.SeenList then return self:SeenList() end
        return list
    end
    if self.chapter == "people" then
        for _, p in ipairs(self:People()) do
            local right = (p.minutes or 0) > 0 and Duration((p.minutes or 0) * 60)
                or ((p.whispers or 0) > 0 and string.format(L["DIARY_P_WHISPERS_SHORT"], p.whispers) or "")
            local label = p.name
            if p.tag then label = label .. "  |cFF8A5A2B[" .. L["DIARY_TAG_" .. string.upper(p.tag)] .. "]|r" end
            list[#list + 1] = {key = "p:" .. p.name, label = label, right = right}
        end
    else
        for _, day in ipairs(self:Days()) do
            local levels = (day.levelTo or 0) > (day.levelFrom or 0)
                and string.format(L["DIARY_LV_RANGE"], day.levelFrom, day.levelTo) or string.format(L["DIARY_LV"], day.levelFrom or 1)
            list[#list + 1] = {key = "d:" .. day.date, label = self.DateText(day.date), right = levels .. "  " .. Duration(day.played)}
        end
    end
    return list
end

function Diary:Select(key)
    self.selected = key
    self:Paint()
end

-- 3.11.0: the chapter's list, only what the search finds (in the label, the right column,
-- the note and the mark)
function Diary:Searched(list)
    local search = type(self.search) == "string" and self.search:lower():gsub("^%s+", ""):gsub("%s+$", "") or ""
    if search == "" then return list end
    local out = {}
    for _, item in ipairs(list) do
        local holder = self:NoteHolder(item.key)
        local hay = (tostring(item.label or "") .. " " .. tostring(item.right or "") .. " "
            .. tostring(holder and holder.note or "") .. " "
            .. tostring(holder and holder.tag and L["DIARY_TAG_" .. string.upper(holder.tag)] or "")):lower()
        if hay:find(search, 1, true) then out[#out + 1] = item end
    end
    return out
end

-- 3.11.0: the marks a person can have, in their order
Diary.TAGS = {"friend", "helper", "foe", "avoid"}
function Diary:SetTag(key, tag)
    local holder = self:NoteHolder(key)
    if not holder or (key or ""):sub(1, 2) == "d:" then return false end
    holder.tag = tag
    if self.book and self.book:IsShown() then self:Paint() end
    if Diary.HubAgain then Diary.HubAgain() end
    return true
end
function Diary:NextTag()
    local key = self.selected
    local holder = self:NoteHolder(key)
    if not holder then return false end
    local nextTag = self.TAGS[1]
    for i, tag in ipairs(self.TAGS) do
        if holder.tag == tag then nextTag = self.TAGS[i + 1] break end
    end
    return self:SetTag(key, nextTag)
end

-- 3.10.0: the start of a chapter's keys
function Diary:Prefix()
    if self.chapter == "people" then return "p:" end
    if self.chapter == "seen" then return "s:" end
    if self.chapter == "story" then return "g:" end
    return "d:"
end

-- 3.10.0: a note in the player's own words, on a day, a person or a player seen
Diary.NOTE_MAX = 500
function Diary:NoteHolder(key)
    if type(key) ~= "string" then return nil end
    local d = self:Store()
    local kind, rest = key:sub(1, 2), key:sub(3)
    if kind == "d:" then return d.days[rest] end
    if kind == "p:" then return d.people[rest] end
    if kind == "s:" then return self.SeenOf and self:SeenOf(rest) or nil end
    if kind == "g:" then return self.Story and self.Story:Find(rest) or nil end
    return nil
end
function Diary:NoteOf(key)
    local holder = self:NoteHolder(key)
    return holder and holder.note or nil
end
function Diary:SetNote(key, text)
    local holder = self:NoteHolder(key)
    if not holder then return false end
    text = type(text) == "string" and text:gsub("^%s+", ""):gsub("%s+$", "") or ""
    if #text > self.NOTE_MAX then text = text:sub(1, self.NOTE_MAX) end
    holder.note = text ~= "" and text or nil
    if self.book and self.book:IsShown() then self:Paint() end
    if Diary.HubAgain then Diary.HubAgain() end
    return true
end
local NOTE_POPUP = "QUESTMASTER_DIARY_NOTE"
function Diary:AskNote()
    local key = self.selected
    if not key or type(StaticPopupDialogs) ~= "table" or type(StaticPopup_Show) ~= "function" then return false end
    StaticPopupDialogs[NOTE_POPUP] = {
        text = L["DIARY_NOTE_ASK"], button1 = OKAY or "OK", button2 = CANCEL or "Cancel",
        hasEditBox = true, maxLetters = self.NOTE_MAX, editBoxWidth = 320,
        OnShow = function(s)
            local box = s.editBox or s.EditBox
            if box then box:SetText(Diary:NoteOf(key) or ""); box:HighlightText() end
        end,
        OnAccept = function(s)
            local box = s.editBox or s.EditBox
            Diary:SetNote(key, box and box:GetText() or "")
        end,
        EditBoxOnEnterPressed = function(box)
            Diary:SetNote(key, box:GetText() or "")
            box:GetParent():Hide()
        end,
        EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show(NOTE_POPUP)
    return true
end

-- 3.18.0: what a page of the diary says - for the journal window (Modules\Hub.lua), which shows the diary now:
-- its title, the line under it, the paragraphs (the player's note and mark first) and, for a part of the story,
-- the sitting (its map). The book's own page (Diary:Paint) says the same.
function Diary:PageFor(key)
    local d = self:Store()
    local title, sub, paragraphs, sitting = L["DIARY_TITLE"], "", {}, nil
    if not key then
        paragraphs = {self.chapter == "people" and L["DIARY_NO_PEOPLE"]
            or (self.chapter == "seen" and L["DIARY_NO_SEEN"]) or L["DIARY_NO_DAYS"]}
        return title, sub, paragraphs, nil
    end
    local kind, rest = key:sub(1, 2), key:sub(3)
    if kind == "g:" and self.Story then
        sitting = self.Story:Find(rest)
        title = sitting and string.format(L["STORY_LIST_LABEL"], self.DateText(self.DateOf(sitting.t1)),
            self.Story.DayPart(sitting.t1)) or ""
        sub = sitting and string.format(L["DIARY_LV"], sitting.level or 1) or ""
        paragraphs = sitting and self.Story:Text(sitting) or {}
    elseif kind == "s:" then
        local s = self.SeenOf and self:SeenOf(rest)
        title = rest
        sub = s and s.guild and ("<" .. s.guild .. ">") or ""
        paragraphs = (s and self.SeenText) and self:SeenText(s) or {}
    elseif kind == "d:" then
        local day = d.days[rest]
        title = self.DateText(rest)
        sub = day and self.Duration(day.played) or ""
        paragraphs = day and self:DayText(day) or {}
    else
        local p = d.people[rest]
        title = rest
        sub = p and p.guild and ("<" .. p.guild .. ">") or ""
        paragraphs = p and self:PersonText(p) or {}
    end
    local holder = self:NoteHolder(key)
    if holder and holder.tag and kind ~= "d:" then
        table.insert(paragraphs, 1, string.format(L["DIARY_TAG_SHOWN"], L["DIARY_TAG_" .. string.upper(holder.tag)]))
    end
    local note = self:NoteOf(key)
    if note and note ~= "" then table.insert(paragraphs, 1, string.format(L["DIARY_NOTE_SHOWN"], note)) end
    return title, sub, paragraphs, sitting
end

-- What changed a page: the journal window shows it again
local function HubAgain()
    local Hub = QM.Hub
    if Hub and Hub.IsShown and Hub:IsShown() and Hub.Refresh then pcall(Hub.Refresh, Hub) end
end
Diary.HubAgain = HubAgain

-- The day (or person) before or after the one shown
function Diary:Step(dir)
    local list = self:List()
    for i, item in ipairs(list) do
        if item.key == self.selected then
            local other = list[i + dir]
            if other then
                self.selected = other.key
                self.listPage = math.floor((i + dir - 1) / self.ROWS) + 1
                self:Paint()
                return true
            end
            return false
        end
    end
    return false
end

-- The pages and the writing in the look
function Diary:StyleBook()
    local f = self.book
    if not f then return end
    local paper = Paper()
    local bound = QM.UI and QM.UI.IsAstral and QM.UI.IsAstral()
    if f.paper == paper and f.bound == bound then return end
    f.paper, f.bound = paper, bound
    if bound and not f.trim then
        f.trim = QM.UI.NineSlice(f, QM.UI.ArtRef("track_frame"), 20, nil, nil, "BORDER", 3)
    end
    if f.trim then f.trim:SetShown(bound) end
    local art = ArtPath()
    -- 3.7.0: the dark look's surface (the addon's own black)
    local sr, sg, sb = 0.035, 0.038, 0.048
    if QM.Dialogue and QM.Dialogue.Surface then sr, sg, sb = QM.Dialogue.Surface() end
    for _, page in ipairs({f.left, f.right}) do
        if paper and (art or bound) then
            page:SetTexture(bound and QM.UI.Icon("book_paper") or art .. "page")
            page:SetVertexColor(1, 1, 1, 1)
        else
            page:SetColorTexture(sr * 1.5 + 0.015, sg * 1.5 + 0.015, sb * 1.5 + 0.015, 1)
        end
    end
    -- the cover: leather round parchment, black round the dark pages (the addon's own dark)
    if f.SetBackdropColor then
        if paper then
            f:SetBackdropColor(0.24, 0.13, 0.07, 1)
            f:SetBackdropBorderColor(0.12, 0.06, 0.03, 1)
        else
            local ar, ag, ab = DarkHead()[1], DarkHead()[2], DarkHead()[3]
            f:SetBackdropColor(sr, sg, sb, 0.97)
            f:SetBackdropBorderColor(ar, ag, ab, 0.35)
        end
    end
    if f.fold then
        if bound then f.fold:SetTexture(QM.UI.Icon("book_spine"))
        elseif paper then f.fold:SetColorTexture(0.12, 0.06, 0.03, 0.55)
        else local h = DarkHead(); f.fold:SetColorTexture(h[1], h[2], h[3], 0.18) end
    end
    for _, row in ipairs(f.rows or {}) do
        if paper and art then
            row.lit:SetTexture(art .. "highlight")
            row.lit:SetVertexColor(1, 1, 1, 1)
            row.mark:SetTexture(art .. "highlight")
            row.mark:SetVertexColor(1, 0.8, 0.5, 1)
        else
            local h = DarkHead()
            row.lit:SetColorTexture(1, 1, 1, 0.06)
            row.mark:SetColorTexture(h[1], h[2], h[3], 0.16)
        end
    end
    for _, b in ipairs({f.tabStory, f.tabDays, f.tabPeople, f.tabSeen, f.noteBtn, f.tagBtn, f.prevList, f.nextList, f.newer, f.older}) do
        if b and b.Look then b:Look(paper) end
    end
    local ink, head, soft = INK, HEAD, SOFT
    if not paper then ink, head, soft = DARK_INK, DarkHead(), DARK_SOFT end
    for _, fs in ipairs({f.name, f.pageTitle}) do fs:SetTextColor(head[1], head[2], head[3]) end
    for _, fs in ipairs({f.who, f.pageSub, f.listInfo, f.searchHint}) do if fs then fs:SetTextColor(soft[1], soft[2], soft[3]) end end
    for _, fs in ipairs({f.began, f.text}) do fs:SetTextColor(ink[1], ink[2], ink[3]) end
    for _, row in ipairs(f.rows) do
        row.label:SetTextColor(ink[1], ink[2], ink[3])
        row.right:SetTextColor(soft[1], soft[2], soft[3])
    end
end

function Diary:Paint()
    local f = self.book
    if not f then return end
    self:StyleBook()
    local d = self:Store()
    f.name:SetText(Readable(Call(G("UnitName"), "player")) or "")
    local race = Call(G("UnitRace"), "player") or ""
    local class = Call(G("UnitClass"), "player") or ""
    f.who:SetText(string.format(L["DIARY_WHO"], Level(), tostring(race), tostring(class)))
    f.began:SetText(string.format(L["DIARY_BEGAN"], d.beganLevel or 1, tostring(d.beganZone or "?"), self.DateText(self.DateOf(d.began))))

    local list = self:Searched(self:List())
    local pages = math.max(1, math.ceil(#list / self.ROWS))
    self.listPage = math.max(1, math.min(self.listPage or 1, pages))
    local first = (self.listPage - 1) * self.ROWS
    if not self.selected or not self.selected:find("^" .. self:Prefix()) then
        self.selected = list[1] and list[1].key or nil
    end
    for i, row in ipairs(f.rows) do
        local item = list[first + i]
        if item then
            row.key = item.key
            row.label:SetText(item.label)
            row.right:SetText(item.right or "")
            row.mark:SetShown(item.key == self.selected)
            row:Show()
        else
            row.key = nil
            row:Hide()
        end
    end
    f.prevList:SetShown(pages > 1)
    f.nextList:SetShown(pages > 1)
    f.listInfo:SetText(pages > 1 and string.format("%d / %d", self.listPage, pages) or "")
    f.tabDays:SetAlpha((self.chapter or "days") == "days" and 1 or 0.6)
    f.tabPeople:SetAlpha(self.chapter == "people" and 1 or 0.6)
    if f.tabSeen then f.tabSeen:SetAlpha(self.chapter == "seen" and 1 or 0.6) end
    if f.tabStory then f.tabStory:SetAlpha(self.chapter == "story" and 1 or 0.6) end

    -- the right page
    local key = self.selected
    local paragraphs = {}
    local mapShown = false
    if not key then
        f.pageTitle:SetText(L["DIARY_TITLE"])
        f.pageSub:SetText("")
        paragraphs = {self.chapter == "people" and L["DIARY_NO_PEOPLE"]
            or (self.chapter == "seen" and L["DIARY_NO_SEEN"]) or L["DIARY_NO_DAYS"]}
    elseif key:sub(1, 2) == "g:" and self.Story then
        local sitting = self.Story:Find(key:sub(3))
        f.pageTitle:SetText(sitting and string.format(L["STORY_LIST_LABEL"], self.DateText(self.DateOf(sitting.t1)),
            self.Story.DayPart(sitting.t1)) or "")
        f.pageSub:SetText(sitting and string.format(L["DIARY_LV"], sitting.level or 1) or "")
        paragraphs = sitting and self.Story:Text(sitting) or {}
        mapShown = sitting and f.storyMap and self.Story:DrawMap(f.storyMap, sitting) or false
    elseif key:sub(1, 2) == "s:" then
        local s = self.SeenOf and self:SeenOf(key:sub(3))
        f.pageTitle:SetText(key:sub(3))
        f.pageSub:SetText(s and s.guild and ("<" .. s.guild .. ">") or "")
        paragraphs = (s and self.SeenText) and self:SeenText(s) or {}
    elseif key:sub(1, 2) == "d:" then
        local day = d.days[key:sub(3)]
        f.pageTitle:SetText(self.DateText(key:sub(3)))
        f.pageSub:SetText(day and Duration(day.played) or "")
        paragraphs = day and self:DayText(day) or {}
    else
        local p = d.people[key:sub(3)]
        f.pageTitle:SetText(key:sub(3))
        f.pageSub:SetText(p and p.guild and ("<" .. p.guild .. ">") or "")
        paragraphs = p and self:PersonText(p) or {}
    end
    -- 3.14.0: the story's map above the words, the words below it
    if f.storyMap and not mapShown then f.storyMap:Hide(); if f.storyMap.caption then f.storyMap.caption:SetText("") end end
    local half = (self.BOOK_W - 36) / 2
    f.scroll:ClearAllPoints()
    if mapShown then
        -- 3.22.0: under the map its caption and sums
        f.scroll:SetPoint("TOPLEFT", half + 46, -84 - (self.Story.MAP_H or 250) - 44)
        f.scroll:SetSize(half - 56, self.BOOK_H - 160 - (self.Story.MAP_H or 250) - 38)
    else
        f.scroll:SetPoint("TOPLEFT", half + 46, -90)
        f.scroll:SetSize(half - 56, self.BOOK_H - 160)
    end
    -- 3.10.0: the player's own note first
    local note = key and self:NoteOf(key)
    if note and note ~= "" then table.insert(paragraphs, 1, string.format(L["DIARY_NOTE_SHOWN"], note)) end
    if f.noteBtn then f.noteBtn:SetShown(key ~= nil) end
    -- 3.11.0: the mark, on a person's or a player's page
    if f.tagBtn then
        local holder = key and key:sub(1, 2) ~= "d:" and self:NoteHolder(key) or nil
        f.tagBtn:SetShown(holder ~= nil)
        -- (the title gives the button room)
        local half = (self.BOOK_W - 36) / 2
        f.pageTitle:SetWidth(holder and (half - 170) or (half - 50))
        local label = holder and holder.tag and L["DIARY_TAG_" .. string.upper(holder.tag)] or L["DIARY_TAG"]
        for _, b in ipairs({f.tagBtn.leather, f.tagBtn.plain}) do if b and b.SetText then b:SetText(label) end end
        if holder and holder.tag then
            table.insert(paragraphs, 1, string.format(L["DIARY_TAG_SHOWN"], L["DIARY_TAG_" .. string.upper(holder.tag)]))
        end
    end
    f.text:SetText(table.concat(paragraphs, "\n\n"))
    f.body:SetHeight(math.max(10, (f.text:GetStringHeight() or 10) + 10))
    f.scroll:SetVerticalScroll(0)
    local at
    for i, item in ipairs(list) do if item.key == key then at = i break end end
    f.newer:SetShown(at ~= nil and at > 1)
    f.older:SetShown(at ~= nil and at < #list)
    return true
end

-- Open the book: a day ("2026-11-15"), a person, or where it was
function Diary:Open(chapter, key)
    -- 3.18.0 (the author: "all in the journal window, not several windows"): the diary opens there
    local Hub = QM.Hub
    if Hub and Hub.ShowDiary then return Hub:ShowDiary(chapter, key) end
    local f = self:MakeBook()
    if not f then return false end
    self.chapter = chapter or self.chapter or "days"
    if key then self.selected = self:Prefix() .. key end
    pcall(self.Tick, self)
    self:Paint()
    f:Show()
    return true
end

function Diary:Toggle()
    -- 3.18.0: the journal window's diary pages, open or closed
    local Hub = QM.Hub
    if Hub and Hub.ShowDiary then
        if Hub:IsShown() and Hub.DIARY_PAGES and Hub.DIARY_PAGES[Hub.page or ""] then Hub.frame:Hide() return end
        return Hub:ShowDiary("story")
    end
    if self.book and self.book:IsShown() then self.book:Hide() return end
    self:Open()
end

-- ============================================================================
-- The game's events
-- ============================================================================

-- The combat log fires very often (a raid: thousands a second): no table, no pcall, two
-- comparisons for almost every line
local CombatLogInfo = G("CombatLogGetCurrentEventInfo")
function Diary:OnCombatLog()
    if not CombatLogInfo then return end
    local _, sub, _, sourceGUID, sourceName, _, _, destGUID, destName = CombatLogInfo()
    if sub == "UNIT_DIED" then
        if destName and not Secret(destName) then self:OnSomeoneDied(destName) end
        return
    end
    -- 3.10.0: a kill of the player or the group (a rare among them: Modules\DiaryRecords.lua)
    if sub == "PARTY_KILL" then
        if self.OnPartyKill then self:OnPartyKill(destGUID, destName) end
        return
    end
    if destGUID ~= self.me or sourceGUID == self.me then return end
    if sub == "SWING_DAMAGE" or sub == "SPELL_DAMAGE" or sub == "RANGE_DAMAGE" or sub == "SPELL_PERIODIC_DAMAGE" then
        self:OnHurt(sourceName, sourceGUID)
    end
end

local EVENTS = {
    PLAYER_ENTERING_WORLD = function(self)
        self.me = Call(G("UnitGUID"), "player")
        self.lastTick = nil
        self:Tick()
        -- a login or a reload in a group: who is there already is not met again
        if self.group == nil then self.group = self:Members() end
        self:OnZone()
    end,
    PLAYER_LOGOUT = function(self) self:Tick(); if self.run then self:EndRun() end end,
    ZONE_CHANGED_NEW_AREA = function(self) self:Tick(); self:OnZone() end,
    PLAYER_LEVEL_UP = function(self, level) self:Tick(); self:OnLevel(level) end,
    QUEST_TURNED_IN = function(self) self:OnQuestDone() end,
    PLAYER_DEAD = function(self) self:OnDead() end,
    UNIT_HEALTH = function(self, unit) if unit == "player" then self:OnHealth() end end,
    PLAYER_REGEN_ENABLED = function(self) self:OnFightOver() end,
    GROUP_ROSTER_UPDATE = function(self) self:OnGroup() end,
    CHAT_MSG_WHISPER = function(self, _, sender) self:OnWhisper(sender) end,
    CHAT_MSG_WHISPER_INFORM = function(self, _, target) self:OnWhisper(target) end,
    TRADE_SHOW = function(self) self:OnTradeShow() end,
    UI_INFO_MESSAGE = function(self, a, b)
        local text = type(b) == "string" and b or a
        if type(text) == "string" and text == G("ERR_TRADE_COMPLETE") then self:OnTradeDone() end
    end,
    ENCOUNTER_END = function(self, _, name, _, _, success) self:OnEncounter(name, success) end,
    BOSS_KILL = function(self, _, name) self:OnEncounter(name, 1) end,
    CHAT_MSG_LOOT = function(self, message) self:OnLoot(message) end,
    COMBAT_LOG_EVENT_UNFILTERED = function(self) self:OnCombatLog() end,
}
Diary.EVENTS = EVENTS

function Diary:OnEvent(event, ...)
    local fn = EVENTS[event]
    if fn and (self:Enabled() or event == "PLAYER_LOGOUT") then fn(self, ...) end
end

-- 3.6.1: the retail game from 12.0 (Midnight) forbids an addon the combat log - even asking
-- for it is reported as a forbidden action (a pcall does not hide that). There the diary does
-- without it: who died in the group and who brought you low are not written then.
function Diary.CombatLogAllowed()
    local info = G("GetBuildInfo")
    local version = info and select(4, Call(info))
    if type(version) ~= "number" then version = tonumber(QM.interfaceVersion) end
    if type(version) == "number" and version >= 120000 then return false end
    -- 3.12.2: WoW Forever runs on that engine with a version number of its own (16000): the same
    -- refusal there (a player's report from Forever: ADDON_ACTION_FORBIDDEN at login)
    if QM.isForever then return false end
    return CombatLogInfo ~= nil
end

function Diary:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local frame = CreateFrame("Frame")
    local combatLog = Diary.CombatLogAllowed()
    for event in pairs(EVENTS) do
        if event == "COMBAT_LOG_EVENT_UNFILTERED" and not combatLog then
            -- not asked for at all (see Diary.CombatLogAllowed)
        -- the player's health only (every unit's would fire for a whole raid)
        elseif event == "UNIT_HEALTH" and frame.RegisterUnitEvent then
            pcall(frame.RegisterUnitEvent, frame, event, "player")
        else
            pcall(frame.RegisterEvent, frame, event)
        end
    end
    frame:SetScript("OnEvent", function(_, event, ...) pcall(Diary.OnEvent, Diary, event, ...) end)
    if C_Timer and C_Timer.NewTicker then
        self.ticker = C_Timer.NewTicker(60, function() pcall(Diary.Tick, Diary) end)
    end
    self.frame = frame
end

Diary:Initialize()
