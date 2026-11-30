--[[
    QuestMaster Diary - everything else (3.10.0)
    --------------------------------------------
    What Modules\Diary.lua did not write down yet, so the diary keeps really
    everything that happens to the character:

      the quests handed in by name, the places discovered, the flights, the
      hearthstone's new home, profession skill-ups (and the steps 75, 150,
      ...), spells and recipes learned, gold earned and spent, reputation won
      or lost (and each new standing), honourable kills, achievements, duels
      (won, lost, fled), the guild joined or left, the rares killed,
      battlegrounds (how long, won or lost), auctions sold, logins - and every
      player seen nearby (name plate, target, mouse-over): when first and
      last, how often, level, class, race, guild, friend or foe. The players
      seen get a chapter of their own in the book.

    Never what anybody said. The game's own messages ("Your skill in Mining
    has increased to 52.") are read with patterns made from the game's own
    texts, so every language works. Only on this computer.

    The idea is Social Diary's (github.com/social-diary/social_diary,
    GPL-3.0): none of its code is used.
]]

local addonName, QM = ...
local L = QM.L
local Diary = QM.Diary
if not Diary then return end

local R = {}
Diary.Records = R

R.MAX_SEEN = 2000          -- players seen kept (the longest unseen go first)
R.SEEN_AGAIN = 3600        -- the same player counts once an hour
R.MAX_LIST = 60            -- names of quests, places, spells per day
R.SKILL_STEPS = {75, 150, 225, 300, 375, 450, 525, 600}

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
local function On() return Diary:Enabled() end
local function Short(name) return Diary.Short(name) end

-- ============================================================================
-- The game's messages: a pattern from its own text ("%s", "%d", "%2$s")
-- ============================================================================

-- Returns a function text -> {captures in the text's argument order} or nil
function R.Matcher(fmt)
    if type(fmt) ~= "string" or fmt == "" then return nil end
    local pattern, order, n, i = "^", {}, 0, 1
    while i <= #fmt do
        local c = fmt:sub(i, i)
        if c == "%" then
            local s, e, pos, spec = fmt:find("^%%(%d)%$([sd])", i)
            if not s then s, e, spec = fmt:find("^%%([sd])", i) end
            if s then
                n = n + 1
                order[n] = tonumber(pos) or n
                pattern = pattern .. (spec == "d" and "([%-]?[%d%.,]+)" or "(.-)")
                i = e + 1
            elseif fmt:sub(i + 1, i + 1) == "%" then
                pattern = pattern .. "%%"
                i = i + 2
            else
                pattern = pattern .. "%%"
                i = i + 1
            end
        else
            if c:find("[%^%$%(%)%.%[%]%*%+%-%?]") then c = "%" .. c end
            pattern = pattern .. c
            i = i + 1
        end
    end
    pattern = pattern .. "$"
    return function(text)
        if type(text) ~= "string" or Secret(text) then return nil end
        local caps = {text:match(pattern)}
        if #caps == 0 or caps[1] == nil then return nil end
        local out = {}
        for k = 1, n do out[order[k] or k] = caps[k] end
        return out
    end
end

local function Number(text)
    if type(text) ~= "string" then return tonumber(text) end
    return tonumber((text:gsub("[^%d%-]", "")))
end

-- The matchers, made once from the game's texts (a text the game lacks: none)
local matchers
local function M(name)
    if not matchers then matchers = {} end
    local m = matchers[name]
    if m == nil then
        m = R.Matcher(G(name)) or false
        matchers[name] = m
    end
    return m or nil
end
local function Match(name, text)
    local m = M(name)
    return m and m(text) or nil
end
R.Match = Match

-- ============================================================================
-- The day's sums
-- ============================================================================

local function Day() return Diary:Day() end
local function List(day, key, value)
    day[key] = day[key] or {}
    local list = day[key]
    for _, v in ipairs(list) do if v == value then return false end end
    if #list >= R.MAX_LIST then return false end
    list[#list + 1] = value
    return true
end

-- A quest handed in, by name (QuestMaster.lua's QUEST_TURNED_IN gives the title)
function Diary:OnQuestTitle(questId, title)
    if not On() then return end
    title = Readable(title)
    if type(title) ~= "string" or title == "" then return end
    List(Day(), "questNames", title)
    -- 3.14.0: and the story's scene
    if Diary.Story then pcall(Diary.Story.OnQuestDone, Diary.Story, title) end
    -- 3.13.0: the end of a long chain (the idea is Social Diary's quest finales)
    local n = R.ChainLength(questId)
    if n >= R.FINALE_MIN then Diary:Note("finale", {name = title, n = n}) end
end

-- 3.13.0: how many quests led to this one, it the last of them; 0 when another follows it
R.FINALE_MIN = 3
function R.ChainLength(questId)
    local DB = QM.DB
    if not (DB and DB.questData and DB.questKeys and questId) then return 0 end
    local keys = DB.questKeys
    local data = DB.questData[questId]
    if type(data) ~= "table" then return 0 end
    local nextQuest = keys.nextQuestInChain and data[keys.nextQuestInChain]
    if type(nextQuest) == "number" and nextQuest > 0 then return 0 end
    local count, at, seen = 1, questId, {[questId] = true}
    while count < 40 do
        local d = DB.questData[at]
        local pre = d and keys.preQuestSingle and d[keys.preQuestSingle]
        if type(pre) == "table" then pre = pre[1] end
        if type(pre) ~= "number" or pre <= 0 or seen[pre] then break end
        seen[pre] = true
        count, at = count + 1, pre
    end
    return count
end

-- 3.13.0: the way through the day - every area entered, in order (the idea is Social Diary's route)
R.PATH_MAX = 80
function R:OnArea()
    if not On() then return end
    local zone = Readable(Call(G("GetRealZoneText"))) or ""
    local sub = Readable(Call(G("GetSubZoneText"))) or ""
    local place = (sub ~= "" and sub ~= zone) and sub or zone
    if place == "" then return end
    local day = Day()
    day.path = day.path or {}
    if day.path[#day.path] == place then return end
    if #day.path >= R.PATH_MAX then return end
    day.path[#day.path + 1] = place
end

-- A flight taken (Modules\FlightTimes.lua)
function Diary:OnFlight(to)
    if not On() then return end
    to = Readable(to)
    if type(to) ~= "string" or to == "" then return end
    local day = Day()
    day.flights = (day.flights or 0) + 1
    self:Note("flight", {to = to})
    if Diary.Story then pcall(Diary.Story.OnFlight, Diary.Story, to) end
end

-- ----------------------------------------------------------------- money
function R:MoneyBaseline()
    local money = Call(G("GetMoney"))
    if type(money) == "number" and not Secret(money) then self.money = money end
end
function R:OnMoney()
    if not On() then return end
    local money = Call(G("GetMoney"))
    if type(money) ~= "number" or Secret(money) then return end
    local before = self.money
    self.money = money
    if not before then return end
    local delta = money - before
    if delta == 0 then return end
    local day = Day()
    if delta > 0 then day.moneyIn = (day.moneyIn or 0) + delta
    else day.moneyOut = (day.moneyOut or 0) - delta end
end

-- ----------------------------------------------------------------- the game's messages
local EXPLORED_AGAIN = 10
function R:Explored(name)
    name = Readable(name)
    if type(name) ~= "string" or name == "" then return end
    -- the same place comes as a chat line and as the yellow line on the screen
    if self.lastExplored == name and Now() - (self.lastExploredAt or 0) < EXPLORED_AGAIN then return end
    self.lastExplored, self.lastExploredAt = name, Now()
    List(Day(), "explored", name)
    if Diary.Moments then pcall(Diary.Moments.OnExplored, Diary.Moments, name) end
end

function R:OnSkill(message)
    if not On() then return end
    local caps = Match("ERR_SKILL_UP_SI", message)
    if not caps then return end
    local skill, value = Readable(caps[1]), Number(caps[2])
    if not skill or not value then return end
    local day = Day()
    day.skills = day.skills or {}
    local s = day.skills[skill]
    if not s then s = {from = value - 1, to = value}; day.skills[skill] = s end
    s.to = math.max(s.to or value, value)
    for _, step in ipairs(R.SKILL_STEPS) do
        if value == step then Diary:Note("skill", {name = skill, v = value}) end
    end
end

local LEARN = {"ERR_LEARN_SPELL_S", "ERR_LEARN_ABILITY_S", "ERR_LEARN_RECIPE_S", "ERR_LEARN_PASSIVE_S"}
function R:OnSystem(message)
    if not On() then return end
    if type(message) ~= "string" or Secret(message) then return end
    for _, name in ipairs(LEARN) do
        local caps = Match(name, message)
        if caps and caps[1] then
            List(Day(), "learned", (caps[1]:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")))
            return
        end
    end
    -- duels: "%1$s has defeated %2$s in a duel" / "%2$s has fled from %1$s in a duel"
    local caps = Match("DUEL_WINNER_KNOCKOUT", message)
    local fled = false
    if not caps then caps = Match("DUEL_WINNER_RETREAT", message); fled = caps ~= nil end
    if caps then
        local me = Short(Readable(Call(G("UnitName"), "player")))
        local winner, loser = Short(caps[1]), Short(caps[2])
        if me and (winner == me or loser == me) then
            local other = winner == me and loser or winner
            local result = winner == me and (fled and "they_fled" or "won") or (fled and "fled" or "lost")
            self:Duel(other, result)
        end
        return
    end
    caps = Match("ERR_DEATHBIND_SUCCESS_S", message)
    if caps and caps[1] then Diary:Note("home", {name = Readable(caps[1])}) return end
    caps = Match("ERR_ZONE_EXPLORED_XP", message) or Match("ERR_ZONE_EXPLORED", message)
    if caps and caps[1] then self:Explored(caps[1]) return end
    caps = Match("ERR_AUCTION_SOLD_S", message)
    if caps and caps[1] then Diary:Note("auction", {item = Readable(caps[1])}) return end
end

function R:OnInfoMessage(a, b)
    if not On() then return end
    local text = type(b) == "string" and b or a
    if type(text) ~= "string" or Secret(text) then return end
    local caps = Match("ERR_ZONE_EXPLORED_XP", text) or Match("ERR_ZONE_EXPLORED", text)
    if caps and caps[1] then self:Explored(caps[1]) end
end

function R:Duel(other, result)
    if not other then return end
    local d = Diary:Store()
    local p = d.people[other] or Diary:Person(other)
    if p then
        if result == "won" or result == "they_fled" then p.duelsWon = (p.duelsWon or 0) + 1
        else p.duelsLost = (p.duelsLost or 0) + 1 end
    end
    local e = Diary:Note("duel", {who = other, r = result})
    if result == "won" or result == "they_fled" then R:MarkFirst("duelWon", e) end
end

function R:OnFaction(message)
    if not On() then return end
    if type(message) ~= "string" or Secret(message) then return end
    local day = Day()
    day.rep = day.rep or {}
    local caps = Match("FACTION_STANDING_INCREASED", message)
    if caps then
        local faction, amount = Readable(caps[1]), Number(caps[2])
        if faction and amount then day.rep[faction] = (day.rep[faction] or 0) + amount end
        return
    end
    caps = Match("FACTION_STANDING_DECREASED", message)
    if caps then
        local faction, amount = Readable(caps[1]), Number(caps[2])
        if faction and amount then day.rep[faction] = (day.rep[faction] or 0) - amount end
        return
    end
    -- "You are now %s with %s."
    caps = Match("FACTION_STANDING_CHANGED", message)
    if caps and caps[1] and caps[2] then
        Diary:Note("standing", {standing = Readable(caps[1]), faction = Readable(caps[2])})
    end
end

function R:OnHonor()
    if not On() then return end
    local day = Day()
    day.hk = (day.hk or 0) + 1
end

function R:OnAchievement(id)
    if not On() then return end
    local _, name = Call(G("GetAchievementInfo"), id)
    name = Readable(name)
    if type(name) == "string" and name ~= "" then Diary:Note("achievement", {name = name}) end
end

-- ----------------------------------------------------------------- the guild
function R:GuildBaseline()
    self.guild = Readable(Call(G("GetGuildInfo"), "player")) or false
end
function R:OnGuild()
    if not On() then return end
    local guild = Readable(Call(G("GetGuildInfo"), "player")) or false
    if self.guild == nil then self.guild = guild return end
    if guild == self.guild then return end
    -- (the game answers "no guild" for a moment at times: only a guild that stays counts)
    local before = self.guild
    self.guild = guild
    if guild then Diary:Note("guild", {name = guild})
    elseif before then Diary:Note("guildleft", {name = before}) end
end

-- ============================================================================
-- Players seen nearby, and rares
-- ============================================================================

local function SeenStore()
    local d = Diary:Store()
    d.seen = d.seen or {}
    return d.seen
end
function Diary:SeenOf(name) return SeenStore()[name] end

R.recent = {}            -- name -> when last counted (this session)
R.rares = {}             -- GUID -> {name, kind} of rares met this session

local RARE = {rare = true, rareelite = true, worldboss = true}

function R:OnUnit(unit)
    if not On() then return end
    -- a rare: remembered for its kill
    local guid = Readable(Call(G("UnitGUID"), unit))
    if guid and not Call(G("UnitIsPlayer"), unit) then
        local kind = Readable(Call(G("UnitClassification"), unit))
        if kind and RARE[kind] and not self.rares[guid] then
            local name = Readable(Call(G("UnitName"), unit))
            if name then self.rares[guid] = {name = name, kind = kind} end
        end
        return
    end
    if Settings().seen == false then return end
    if not Call(G("UnitIsPlayer"), unit) or Call(G("UnitIsUnit"), unit, "player") then return end
    local name, realm = Call(G("UnitName"), unit)
    name, realm = Readable(name), Readable(realm)
    if type(name) ~= "string" or name == "" or name == (UNKNOWNOBJECT or "Unknown") then return end
    local now = Now()
    local last = self.recent[name]
    if last and now - last < R.SEEN_AGAIN then return end
    self.recent[name] = now
    -- 3.11.0: someone known (grouped with before, or marked) is near again
    local known = Diary:Store().people[name]
    local seenBefore = SeenStore()[name]
    if (known and ((known.groups or 0) > 0 or known.tag)) or (seenBefore and seenBefore.tag) then
        pcall(Diary.Reunion, Diary, name, "near", known or seenBefore)
    end
    self:Seen(name, unit, now)
end

function R:Seen(name, unit, now)
    local seen = SeenStore()
    local s = seen[name]
    if not s then
        s = {first = now, count = 0}
        seen[name] = s
        self:Trim(seen)
    end
    s.last, s.count = now, (s.count or 0) + 1
    local _, class = Call(G("UnitClass"), unit)
    local race = Call(G("UnitRace"), unit)
    local level = Call(G("UnitLevel"), unit)
    local guild = Call(G("GetGuildInfo"), unit)
    s.class = Readable(class) or s.class
    s.race = Readable(race) or s.race
    level = Readable(level)
    if type(level) == "number" and level > 0 then s.level = level end
    s.guild = Readable(guild) or s.guild
    local mine, theirs = Call(G("UnitFactionGroup"), "player"), Call(G("UnitFactionGroup"), unit)
    mine, theirs = Readable(mine), Readable(theirs)
    if mine and theirs then s.foe = (mine ~= theirs) or nil end
    s.zone = Readable(Call(G("GetRealZoneText"))) or s.zone
    local day = Day()
    day.seen = (day.seen or 0) + 1
    if s.foe then day.seenFoes = (day.seenFoes or 0) + 1 end
    if s.count == 1 then day.seenNew = (day.seenNew or 0) + 1 end
end

-- Past R.MAX_SEEN: the longest unseen go (a little more at once, not one at every new name)
function R:Trim(seen)
    local count = 0
    for _ in pairs(seen) do count = count + 1 end
    if count <= R.MAX_SEEN then return end
    local list = {}
    for name, s in pairs(seen) do
        if not s.note then list[#list + 1] = {name = name, last = s.last or 0} end
    end
    table.sort(list, function(a, b) return a.last < b.last end)
    for i = 1, math.min(#list, count - math.floor(R.MAX_SEEN * 0.9)) do seen[list[i].name] = nil end
end

-- ============================================================================
-- 3.11.0: again - a person grouped with before, or marked, is with you or near
-- again: a line in the chat (a foe or one to avoid in the warning colour), once
-- in REUNION_AGAIN for each. Settings > Journal "Tell when you meet someone
-- again" (diary.reunions, on). The idea is Social Diary's reunions.
-- ============================================================================

R.REUNION_AGAIN = 6 * 3600
R.told = {}
function Diary:Reunion(name, how, who)
    if not On() or Settings().reunions == false or type(who) ~= "table" then return false end
    local now = Now()
    if R.told[name] and now - R.told[name] < R.REUNION_AGAIN then return false end
    R.told[name] = now
    local text
    local tag = who.tag
    if tag == "foe" or tag == "avoid" then
        text = "|cFFFF7A3A" .. string.format(L["DIARY_REUNION_WARN"], name, L["DIARY_TAG_" .. string.upper(tag)]) .. "|r"
    else
        local when = who.last and Diary.DateText(Diary.DateOf(who.last)) or "?"
        local key = how == "group" and "DIARY_REUNION_GROUP" or "DIARY_REUNION_NEAR"
        text = string.format(L[key], name, when)
        if tag then text = text .. " (" .. L["DIARY_TAG_" .. string.upper(tag)] .. ")" end
    end
    print((L["MSG_PREFIX"] or "QuestMaster:") .. " " .. text)
    return true
end

-- 3.13.0: who was there when the character died (the group, and how many others were near) -
-- the idea is Social Diary's witnesses
function R:OnDeath()
    if not On() then return end
    local day = Day()
    local e
    for i = #day.events, 1, -1 do
        if day.events[i].k == "death" then e = day.events[i] break end
    end
    if not e or e.with then return end
    local with = {}
    for name in pairs(Diary.group or {}) do with[#with + 1] = name end
    table.sort(with)
    if #with > 0 then e.with = with end
    local near, now = 0, Now()
    for _, at in pairs(R.recent) do if now - at <= 120 then near = near + 1 end end
    if near > 0 then e.near = near end
    -- the first death of the character
    local d = Diary:Store()
    if not d.firsts.death then d.firsts.death = now; e.first = true end
end

-- 3.13.0: firsts - the first dungeon, the first duel won (marked on their line)
function R:MarkFirst(kind, e)
    if not e then return end
    local d = Diary:Store()
    if d.firsts[kind] then return end
    d.firsts[kind] = Now()
    e.first = true
end

-- The combat log's kill (Modules\Diary.lua): a rare met before
function Diary:OnPartyKill(guid, name)
    if not On() then return end
    local rare = R.rares[guid]
    if not rare then return end
    R.rares[guid] = nil
    self:Note("rare", {name = rare.name or Readable(name), kind = rare.kind})
end

-- ============================================================================
-- Battlegrounds
-- ============================================================================

function R:CheckBattleground()
    if not On() then return end
    local inside, kind = Call(G("IsInInstance"))
    if inside and kind == "pvp" then
        if not self.bg then
            self.bg = {name = Readable(Call(G("GetInstanceInfo"))) or Readable(Call(G("GetRealZoneText"))) or "?", start = Now()}
        end
    elseif self.bg then
        local bg = self.bg
        self.bg = nil
        Diary:Note("bg", {name = bg.name, min = math.floor((Now() - (bg.start or Now())) / 60 + 0.5), r = bg.result})
    end
end

function R:OnScore()
    if not self.bg then return end
    local winner = Call(G("GetBattlefieldWinner"))
    if type(winner) ~= "number" then return end
    local faction = Readable(Call(G("UnitFactionGroup"), "player"))
    local mine = (faction == "Horde") and 0 or 1
    self.bg.result = (winner == mine) and "won" or "lost"
end

-- ============================================================================
-- The words
-- ============================================================================

local function Coins(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g, s, c = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
    return table.concat(parts, " ")
end
R.Coins = Coins

local function Names(list, most)
    most = most or 8
    local shown = {}
    for i = 1, math.min(#list, most) do shown[#shown + 1] = list[i] end
    local text = table.concat(shown, ", ")
    if #list > most then text = text .. " " .. string.format(L["DIARY_AND_MORE"], #list - most) end
    return text
end

local LINES = Diary.LINES
LINES.flight = function(e) return string.format(L["DIARY_FLIGHT"], tostring(e.to)) end
LINES.home = function(e) return string.format(L["DIARY_HOME"], tostring(e.name)) end
LINES.skill = function(e) return string.format(L["DIARY_SKILL_STEP"], tostring(e.name), e.v or 0) end
LINES.standing = function(e) return string.format(L["DIARY_STANDING"], tostring(e.standing), tostring(e.faction)) end
LINES.achievement = function(e) return string.format(L["DIARY_ACHIEVEMENT"], tostring(e.name)) end
LINES.guild = function(e) return string.format(L["DIARY_GUILD_JOINED"], tostring(e.name)) end
LINES.guildleft = function(e) return string.format(L["DIARY_GUILD_LEFT"], tostring(e.name)) end
LINES.rare = function(e) return string.format(L["DIARY_RARE"], tostring(e.name), tostring(e.z)) end
LINES.auction = function(e) return string.format(L["DIARY_AUCTION"], tostring(e.item)) end
LINES.duel = function(e)
    local key = ({won = "DIARY_DUEL_WON", lost = "DIARY_DUEL_LOST", fled = "DIARY_DUEL_FLED", they_fled = "DIARY_DUEL_THEY_FLED"})[e.r]
    return string.format(L[key or "DIARY_DUEL_LOST"], tostring(e.who))
end
LINES.finale = function(e) return string.format(L["DIARY_FINALE"], tostring(e.name), e.n or 0) end
LINES.bg = function(e)
    local key = (e.r == "won" and "DIARY_BG_WON") or (e.r == "lost" and "DIARY_BG_LOST") or "DIARY_BG"
    return string.format(L[key], tostring(e.name), Diary.Duration((e.min or 0) * 60))
end

table.insert(Diary.DAY_EXTRAS, function(day)
    local out = {}
    if day.questNames and #day.questNames > 0 then out[#out + 1] = string.format(L["DIARY_DAY_QUEST_NAMES"], Names(day.questNames, 8)) end
    if day.explored and #day.explored > 0 then out[#out + 1] = string.format(L["DIARY_DAY_EXPLORED"], Names(day.explored, 8)) end
    if day.skills then
        local list = {}
        for name, s in pairs(day.skills) do list[#list + 1] = string.format("%s %d > %d", name, s.from or 0, s.to or 0) end
        table.sort(list)
        if #list > 0 then out[#out + 1] = string.format(L["DIARY_DAY_SKILLS"], table.concat(list, ", ")) end
    end
    if day.learned and #day.learned > 0 then out[#out + 1] = string.format(L["DIARY_DAY_LEARNED"], Names(day.learned, 8)) end
    if day.rep then
        local list = {}
        for faction, amount in pairs(day.rep) do
            if amount ~= 0 then list[#list + 1] = {faction, amount} end
        end
        table.sort(list, function(a, b) return math.abs(a[2]) > math.abs(b[2]) end)
        local words = {}
        for i = 1, math.min(5, #list) do words[#words + 1] = string.format("%s %s%d", list[i][1], list[i][2] > 0 and "+" or "", list[i][2]) end
        if #words > 0 then out[#out + 1] = string.format(L["DIARY_DAY_REP"], table.concat(words, ", ")) end
    end
    if (day.moneyIn or 0) > 0 or (day.moneyOut or 0) > 0 then
        out[#out + 1] = string.format(L["DIARY_DAY_MONEY"], Coins(day.moneyIn or 0), Coins(day.moneyOut or 0))
    end
    if (day.hk or 0) > 0 then out[#out + 1] = string.format(L["DIARY_DAY_HK"], day.hk) end
    if (day.flights or 0) > 0 then out[#out + 1] = string.format(L["DIARY_DAY_FLIGHTS"], day.flights) end
    if (day.seen or 0) > 0 then
        out[#out + 1] = string.format(L["DIARY_DAY_SEEN"], day.seen, day.seenNew or 0, day.seenFoes or 0)
    end
    -- 3.13.0: the way through the day
    if day.path and #day.path > 1 then
        local shown = {}
        for i = 1, math.min(#day.path, 12) do shown[#shown + 1] = day.path[i] end
        local text = table.concat(shown, " > ")
        if #day.path > 12 then text = text .. " " .. string.format(L["DIARY_AND_MORE"], #day.path - 12) end
        out[#out + 1] = string.format(L["DIARY_DAY_PATH"], text)
    end
    return out
end)

table.insert(Diary.PERSON_EXTRAS, function(p)
    local out = {}
    if (p.duelsWon or 0) + (p.duelsLost or 0) > 0 then
        out[#out + 1] = string.format(L["DIARY_P_DUELS"], p.duelsWon or 0, p.duelsLost or 0)
    end
    local s = SeenStore()[p.name]
    if s and (s.count or 0) > 0 then out[#out + 1] = string.format(L["DIARY_P_SEEN"], s.count, Diary.DateOf(s.first), Diary.DateOf(s.last)) end
    return out
end)

-- The chapter of the players seen: the last seen first
function Diary:SeenList()
    local list = {}
    for name, s in pairs(SeenStore()) do list[#list + 1] = {name = name, s = s} end
    table.sort(list, function(a, b)
        if (a.s.last or 0) ~= (b.s.last or 0) then return (a.s.last or 0) > (b.s.last or 0) end
        return a.name < b.name
    end)
    local out = {}
    for _, item in ipairs(list) do
        local right = (item.s.level and string.format(L["DIARY_LV"], item.s.level) or "")
            .. ((item.s.count or 0) > 1 and ("  " .. string.format(L["DIARY_SEEN_TIMES"], item.s.count)) or "")
        local label = item.s.foe and ("|cFFC0392B" .. item.name .. "|r") or item.name
        if item.s.tag then label = label .. "  |cFF8A5A2B[" .. L["DIARY_TAG_" .. string.upper(item.s.tag)] .. "]|r" end
        out[#out + 1] = {key = "s:" .. item.name, label = label, right = right}
    end
    return out
end

function Diary:SeenText(s)
    local out = {}
    local who = {}
    if s.level then who[#who + 1] = string.format(L["DIARY_LV"], s.level) end
    if s.race then who[#who + 1] = s.race end
    if s.class then
        local names = G("LOCALIZED_CLASS_NAMES_MALE")
        who[#who + 1] = (type(names) == "table" and names[s.class]) or s.class
    end
    if #who > 0 then out[#out + 1] = table.concat(who, " ") .. (s.guild and (" <" .. s.guild .. ">") or "") end
    out[#out + 1] = string.format(L["DIARY_SEEN_FIRST_LAST"], self.DateOf(s.first), self.DateOf(s.last), s.count or 1)
    if s.zone then out[#out + 1] = string.format(L["DIARY_SEEN_WHERE"], s.zone) end
    if s.foe then out[#out + 1] = L["DIARY_SEEN_FOE"] end
    return out
end

-- ============================================================================
-- The game's events
-- ============================================================================

local EVENTS = {
    PLAYER_ENTERING_WORLD = function(isLogin)
        R:MoneyBaseline()
        R:GuildBaseline()
        R:CheckBattleground()
        if isLogin and On() then local day = Day(); day.logins = (day.logins or 0) + 1 end
    end,
    ZONE_CHANGED_NEW_AREA = function() R:CheckBattleground(); R:OnArea() end,
    PLAYER_MONEY = function() R:OnMoney() end,
    ZONE_CHANGED = function() R:OnArea() end,
    ZONE_CHANGED_INDOORS = function() R:OnArea() end,
    PLAYER_DEAD = function() R:OnDeath() end,
    CHAT_MSG_SKILL = function(message) R:OnSkill(message) end,
    CHAT_MSG_SYSTEM = function(message) R:OnSystem(message) end,
    UI_INFO_MESSAGE = function(a, b) R:OnInfoMessage(a, b) end,
    CHAT_MSG_COMBAT_FACTION_CHANGE = function(message) R:OnFaction(message) end,
    CHAT_MSG_COMBAT_HONOR_GAIN = function() R:OnHonor() end,
    ACHIEVEMENT_EARNED = function(id) R:OnAchievement(id) end,
    PLAYER_GUILD_UPDATE = function() R:OnGuild() end,
    NAME_PLATE_UNIT_ADDED = function(unit) R:OnUnit(unit) end,
    PLAYER_TARGET_CHANGED = function() R:OnUnit("target") end,
    UPDATE_MOUSEOVER_UNIT = function() R:OnUnit("mouseover") end,
    UPDATE_BATTLEFIELD_SCORE = function() R:OnScore() end,
}
R.EVENTS = EVENTS

function R:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local frame = CreateFrame("Frame")
    for event in pairs(EVENTS) do pcall(frame.RegisterEvent, frame, event) end
    frame:SetScript("OnEvent", function(_, event, ...)
        local fn = EVENTS[event]
        if fn then pcall(fn, ...) end
    end)
    self.frame = frame
end

R:Initialize()
