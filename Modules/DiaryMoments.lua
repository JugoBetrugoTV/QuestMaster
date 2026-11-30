--[[
    QuestMaster Diary - the moments (3.16.0)
    ----------------------------------------
    Everything the character does and sees, in the order it happens, so that the
    story (Modules\DiaryNarrator.lua) can tell it the way a person tells their day:
    who it talked to and what was asked of it, each objective, each fight (what it
    fought, with what, how it went, what it dropped), what it found, bought and sold,
    learned, discovered, the flights, the rests, what the creatures called out.

    Written into the scene of the story (Modules\DiaryStory.lua):
      scene.log    the moments, oldest first. One moment is a table {k = kind, t = time, ...}.
                   At most MAX_LOG a scene and MAX_SITTING a sitting; the oldest sittings
                   (LOG_SITTINGS kept) lose theirs and are told from what a scene sums up.
      scene.marks  where it happened, for the map: {k = kind, x, y, t, s = a word, n, d}.

    Kinds: talk accept turnin obj fight find shop learn explore flight hearth rest level
    death close boss enter dungeon_end say whisper trade joined died skill home standing
    achievement duel guild guildleft auction rare bg finale.

    Fights are told from the game's own messages and the player's own casts: no combat log
    (it is closed to addons on WoW Forever and the retail game from 12.0). So what a fight
    knows is what it was, for how long, how low the health fell, what was cast, what died
    (the experience lines), what dropped (the loot lines) - not the damage.

    Merged where they are the same thing again: fights against the same creature one after
    the other are one moment ("n" fights). Nothing the player typed or was told by another
    player is kept - only names, how often, and what a creature called out.

    The idea (everything the screen shows, written down) is the author's; the code is
    QuestMaster's own.
]]

local addonName, QM = ...
local L = QM.L
local Diary = QM.Diary
if not (Diary and Diary.Story) then return end
local S = Diary.Story

local M = {}
Diary.Moments = M

M.MAX_LOG = 90            -- moments in a scene
M.MAX_SITTING = 400       -- moments in a sitting
M.LOG_SITTINGS = 25       -- sittings that keep their moments
M.MAX_MARKS = 40          -- marks in a scene
M.TALK_AGAIN = 45         -- seconds: the same one again is not told again
M.FIGHT_MIN = 3           -- seconds: a shorter one without a kill is no fight
M.MERGE_GAP = 90          -- seconds: fights of one kind this close are one
M.LOOT_JOIN = 12          -- seconds: what is looted this soon after a fight is the fight's
M.TURN_JOIN = 5           -- seconds: the reward belongs to the hand-in
M.SAY_MAX = 4             -- what creatures called out, in a scene
M.ITEMS_MAX = 8
M.FIND_JOIN = 8

local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function Readable(v) if Secret(v) then return nil end return v end
local function Now() return (time and time()) or 0 end
local function Pass(ok, ...) if not ok then return nil end return ... end
local function Call(fn, ...) if type(fn) ~= "function" then return nil end return Pass(pcall(fn, ...)) end
local function G(name) return _G[name] end
local function On()
    if not Diary:Enabled() then return false end
    local d = QM.db and QM.db.profile and QM.db.profile.diary
    return not (d and (d.story == false or d.moments == false))
end
M.On = On

local function Name(unit)
    local n = Readable(Call(G("UnitName"), unit))
    if type(n) == "string" and n ~= "" then return n end
    return nil
end

-- A text cut to a length at a letter's border (UTF-8), one line
local function Clip(text, most)
    if type(text) ~= "string" or Secret(text) then return nil end
    text = (text:gsub("%c+", " "):gsub("^%s+", ""):gsub("%s+$", ""))
    if text == "" then return nil end
    if #text > most then
        local cut = most
        while cut > 0 do
            local b = text:byte(cut + 1)
            if b and b >= 128 and b < 192 then cut = cut - 1 else break end
        end
        text = text:sub(1, cut) .. "..."
    end
    return text
end
M.Clip = Clip

local function Round(v) return math.floor(v * 10000 + 0.5) / 10000 end

local function SpellName(id)
    if type(id) ~= "number" or Secret(id) then return nil end
    local CS = G("C_Spell")
    if CS and CS.GetSpellName then return Readable(Call(CS.GetSpellName, id)) end
    local info = Call(G("GetSpellInfo"), id)
    if type(info) == "table" then return Readable(info.name) end
    return Readable(info)
end

-- ----------------------------------------------------------------- the log
-- What may go first when a scene's log is full: the small talk
local LOW = {talk = true, say = true, rest = true, whisper = true, joined = true, died = true}

local function MakeRoom(log)
    for i = 1, #log do
        if LOW[log[i].k] then table.remove(log, i) return end
    end
    table.remove(log, 1)
end

-- The moments a sitting has so far (counted once, then kept up)
local function SittingCount(sitting)
    if sitting.moments then return sitting.moments end
    local n = 0
    for _, scene in ipairs(sitting.scenes or {}) do n = n + #(scene.log or {}) end
    sitting.moments = n
    return n
end

local IMPORTANT = {level = true, death = true, enter = true, dungeon_end = true, boss = true, achievement = true}

function M:Add(kind, fields)
    if not On() then return nil end
    local scene = S:Scene()
    local sitting = S.sitting
    if sitting and SittingCount(sitting) >= self.MAX_SITTING and not IMPORTANT[kind] then return nil end
    local log = scene.log
    if not log then log = {}; scene.log = log end
    if #log >= self.MAX_LOG then MakeRoom(log) elseif sitting then sitting.moments = (sitting.moments or 0) + 1 end
    local m = fields or {}
    m.k = kind
    m.t = m.t or Now()
    log[#log + 1] = m
    return m, scene
end

-- Where it happened: a mark on the scene (the map draws them)
function M:Mark(kind, label, extra)
    if not On() then return nil end
    local scene = S:Scene()
    local map, x, y = S.Position()
    if not x then x, y = scene.x, scene.y end
    if not x then return nil end
    local marks = scene.marks
    if not marks then marks = {}; scene.marks = marks end
    local mk = {k = kind, x = Round(x), y = Round(y), t = Now(), s = Clip(label, 40)}
    if map and scene.map and map ~= scene.map then mk.map = map end
    if extra then for key, v in pairs(extra) do mk[key] = v end end
    if #marks >= self.MAX_MARKS then table.remove(marks, 1) end
    marks[#marks + 1] = mk
    return mk
end

-- ----------------------------------------------------------------- who it talked to
local function Talking(role)
    local name = Name("npc") or Name("target")
    return name, role
end

function M:Talk(role)
    if not On() then return end
    local name = Talking(role)
    local now = Now()
    local last = self.talk
    -- the same person again soon is the same conversation (a greeting, then the quest)
    if last and last.name == name and now - last.t < self.TALK_AGAIN then
        last.t = now
        if role == "vendor" or role == "trainer" then last.role = role end
        return
    end
    self.talk = {name = name, role = role, t = now}
    if (role == "quest" or role == "gossip") and name then self:Add("talk", {a = name, r = role}) end
end

-- What a quest asks (the window's own words), kept until it is taken
function M:Detail()
    local title = Clip(Readable(Call(G("GetTitleText"))), 80)
    local goal = Clip(Readable(Call(G("GetObjectiveText"))), 160)
    self.detail = {title = title, goal = goal, t = Now()}
    self:Talk("quest")
end

function M:Giver()
    local talk = self.talk
    if talk and Now() - talk.t < 120 then return talk.name end
    return nil
end

-- 3.17.0: when and where a quest was taken, kept until it is handed in (the story says how long it took)
M.QTIMES_MAX = 150
function M:NoteTaken(title)
    local d = Diary:Store()
    local list = d.qtimes
    if not list then list = {}; d.qtimes = list end
    local count, oldest, oldestAt = 0, nil, nil
    for key, q in pairs(list) do
        count = count + 1
        if not oldestAt or (q.t or 0) < oldestAt then oldest, oldestAt = key, q.t or 0 end
    end
    if count >= self.QTIMES_MAX and oldest then list[oldest] = nil end
    list[title] = {t = Now(), a = S.scene and S.scene.area or nil}
end

function M:OnAccept(title)
    if not On() or type(title) ~= "string" or title == "" then return end
    self:NoteTaken(title)
    local detail = self.detail
    local goal = detail and detail.title == title and Now() - detail.t < 300 and detail.goal or nil
    local giver = self:Giver()
    self:Add("accept", {a = title, npc = giver, g = goal})
    self:Mark("accept", title)
end

function M:OnTurnIn(title)
    if not On() or type(title) ~= "string" or title == "" then return end
    local m = self:Add("turnin", {a = title, npc = self:Giver()})
    local taken = Diary:Store().qtimes
    local q = taken and taken[title]
    if m and q and q.t then
        m.took = Now() - q.t
        taken[title] = nil
    end
    self:Mark("turnin", title)
    if m then self:ApplyTurn(m) end
end

-- QUEST_TURNED_IN carries the reward: the experience and the coin. It may come before or after
-- the title is known; whichever is later puts the two together.
function M:ApplyTurn(m)
    local turned = self.turned
    if not (turned and Now() - turned.t <= self.TURN_JOIN) then return end
    if not m then
        local scene = S.scene
        local log = scene and scene.log
        local last = log and log[#log]
        if last and last.k == "turnin" and not last.xp and not last.coin and Now() - (last.t or 0) <= self.TURN_JOIN then m = last end
    end
    if not m then return end
    if turned.xp and turned.xp > 0 then m.xp = (m.xp or 0) + turned.xp end
    if turned.money and turned.money > 0 then m.coin = (m.coin or 0) + turned.money end
    self.turned = nil
end

-- ----------------------------------------------------------------- objectives
-- "Boar slain: 10/10": the game says it on the screen; only a finished objective is told
function M:OnInfo(a, b)
    if not On() then return end
    local text = type(b) == "string" and b or a
    if type(text) ~= "string" or Secret(text) then return end
    local what, cur, need = text:match("^(.-):%s*(%d+)%s*/%s*(%d+)")
    if not what then return end
    cur, need = tonumber(cur), tonumber(need)
    what = Clip(what, 80)
    if not (what and cur and need and cur == need and need > 0) then return end
    if self.lastObj == what and Now() - (self.lastObjAt or 0) < 20 then return end
    self.lastObj, self.lastObjAt = what, Now()
    self:Add("obj", {a = what, n = need})
end

-- ----------------------------------------------------------------- casts
-- What the player cast: the names, for a fight; the gathering spells, for what is found
local GATHER_IDS = {2366, 2575, 8613, 7620, 1804}
local gatherNames
local function Gathering(name)
    if not gatherNames then
        gatherNames = {}
        for _, id in ipairs(GATHER_IDS) do
            local n = SpellName(id)
            if n then gatherNames[n] = id == 7620 and 30 or 8 end
        end
    end
    return name and gatherNames[name] or nil
end

local hearthName
local function Hearth(name)
    if hearthName == nil then hearthName = SpellName(8690) or false end
    return hearthName and name == hearthName
end

function M:CountSpell(f, name)
    if not name then return end
    local n = f.spells[name]
    if not n then
        if #f.order >= 6 then return end
        f.order[#f.order + 1] = name
        f.spells[name] = 1
    else
        f.spells[name] = n + 1
    end
end

function M:OnCast(_, _, spellId)
    if not On() then return end
    local name = SpellName(spellId)
    if not name then return end
    local now = Now()
    local cast = self.cast
    if not cast then cast = {}; self.cast = cast end
    cast.name, cast.t = name, now
    if self.fight then self:CountSpell(self.fight, name) end
    local window = Gathering(name)
    if window then self.gather = {name = name, t = now, window = window} end
    if Hearth(name) and not self.fight then
        local home = Readable(Call(G("GetBindLocation")))
        self:Add("hearth", {a = home})
        self:Mark("hearth", home)
    end
end

-- ----------------------------------------------------------------- fights
local function AddItem(list, item)
    for _, have in ipairs(list) do
        if have[1] == item[1] then have[3] = (have[3] or 1) + (item[3] or 1) return end
    end
    if #list < M.ITEMS_MAX then list[#list + 1] = item end
end

function M:HostileTarget()
    -- (the answers may be hidden values in a fight on the newer game: then there is no target to name)
    if Readable(Call(G("UnitExists"), "target")) ~= true then return nil, false end
    if Readable(Call(G("UnitCanAttack"), "player", "target")) ~= true then return nil, false end
    return Name("target"), Readable(Call(G("UnitIsPlayer"), "target")) == true
end

function M:FightStart()
    if self.fight or not On() then return end
    local map, x, y = S.Position()
    local f = {t1 = Now(), map = map, x = x, y = y, kills = {}, spells = {}, order = {}, low = 100, xp = 0, money = 0}
    f.foe, f.pvp = self:HostileTarget()
    local cast = self.cast
    if cast and Now() - cast.t <= 3 then self:CountSpell(f, cast.name) end
    self.fight = f
end

function M:OnTarget()
    local f = self.fight
    if not f or f.foe then return end
    f.foe, f.pvp = self:HostileTarget()
end

function M:OnHealth()
    local f = self.fight
    if not f then return end
    local hp, max = Call(G("UnitHealth"), "player"), Call(G("UnitHealthMax"), "player")
    if Secret(hp) or Secret(max) or type(hp) ~= "number" or type(max) ~= "number" or max <= 0 or hp <= 0 then return end
    local share = math.floor(hp / max * 100 + 0.5)
    if share < f.low then f.low = share end
end

-- A creature died and gave experience (the game's own line): in a fight, the fight's kill
function M:OnKill(name, xp)
    if type(name) ~= "string" then return end
    local f = self.fight
    if f then
        f.kills[name] = (f.kills[name] or 0) + 1
        f.xp = f.xp + (tonumber(xp) or 0)
        return
    end
    -- just after a fight (a damage over time finished it): the fight's
    local last = self.lastFight
    if last and Now() - last.at <= 6 then
        local m = last.m
        m.kills = m.kills or {}
        m.kills[name] = (m.kills[name] or 0) + 1
        m.xp = (m.xp or 0) + (tonumber(xp) or 0)
    end
end

function M:OnDeath(by)
    if not On() then return end
    local f = self.fight
    self:Mark("death", by)
    self:NoteKiller(by)
    if f then
        f.dead, f.by = true, by
        return
    end
    self:Add("death", {by = by})
end

-- 3.17.0: who killed the character, kept until it is beaten (the story remembers: "the one that had killed me before")
M.KILLERS_MAX = 60
function M:NoteKiller(by)
    if type(by) ~= "string" or by == "" then return end
    local d = Diary:Store()
    local list = d.killers
    if not list then list = {}; d.killers = list end
    local count, oldest, oldestAt = 0, nil, nil
    for key, at in pairs(list) do
        count = count + 1
        if not oldestAt or at < oldestAt then oldest, oldestAt = key, at end
    end
    if count >= self.KILLERS_MAX and oldest then list[oldest] = nil end
    list[by] = Now()
end

-- The quest in the log a creature is hunted for: its name is in one of the quest's open objectives
function M:QuestFor(foe)
    if type(foe) ~= "string" or foe == "" then return nil end
    local quests = QM.activeQuests
    if type(quests) ~= "table" then return nil end
    local needle = foe:lower()
    for _, quest in pairs(quests) do
        if type(quest) == "table" and type(quest.title) == "string" and type(quest.objectives) == "table" then
            for _, obj in ipairs(quest.objectives) do
                if type(obj) == "table" and not obj.finished and type(obj.text) == "string"
                    and obj.text:lower():find(needle, 1, true) then
                    return quest.title
                end
            end
        end
    end
    return nil
end

function M:OnClose(by, pct)
    if not On() then return end
    if self.fight then return end
    local last = self.lastFight
    if last and Now() - last.at <= 5 and (last.m.low or 100) <= 10 then return end
    self:Add("close", {by = by, pct = pct})
end

local function Dominant(f)
    local best, most
    for name, n in pairs(f.kills) do
        if not most or n > most or (n == most and name < best) then best, most = name, n end
    end
    return best or f.foe
end

local function CopyKills(from)
    local out = {}
    for name, n in pairs(from) do out[name] = n end
    return out
end

function M:FightEnd()
    local f = self.fight
    if not f then return end
    self.fight = nil
    if not On() then return end
    local now = Now()
    local dur = math.max(1, now - f.t1)
    local hasKills = next(f.kills) ~= nil
    if dur < self.FIGHT_MIN and not hasKills and not f.dead then return end
    local foe = Dominant(f)
    if not foe and not f.dead then return end
    local scene = S:Scene()
    local log = scene.log
    local last = log and log[#log]
    local can = last and last.k == "fight" and not f.dead and (last.lost or 0) == 0 and not f.pvp and not last.pvp
        and last.foe == foe and (f.t1 - (last.e or last.t)) <= self.MERGE_GAP
    local m
    if can then
        m = last
        m.n = (m.n or 1) + 1
        m.dur = (m.dur or 0) + dur
        m.e = now
        m.low = math.min(m.low or 100, f.low)
        m.xp = (m.xp or 0) + f.xp
        if f.money > 0 then m.coin = (m.coin or 0) + f.money end
        if f.loot then
            m.loot = m.loot or {}
            for _, item in ipairs(f.loot) do AddItem(m.loot, item) end
        end
        m.kills = m.kills or {}
        for name, n in pairs(f.kills) do m.kills[name] = (m.kills[name] or 0) + n end
        m.sp = m.sp or {}
        for _, name in ipairs(f.order) do
            local seen = false
            for _, s in ipairs(m.sp) do if s == name then seen = true break end end
            if not seen and #m.sp < 4 then m.sp[#m.sp + 1] = name end
        end
    else
        local sp = {}
        for i = 1, math.min(4, #f.order) do sp[i] = f.order[i] end
        m = self:Add("fight", {t = f.t1, e = now, foe = foe, n = 1, dur = dur, low = f.low, xp = f.xp, q = self:QuestFor(foe),
            loot = f.loot, coin = f.money > 0 and f.money or nil,
            kills = hasKills and CopyKills(f.kills) or nil, sp = #sp > 0 and sp or nil, open = f.order[1],
            lost = f.dead and 1 or nil, by = f.by, pvp = f.pvp or nil,
            grp = (Call(G("IsInGroup")) == true) or nil})
    end
    if not m then return end
    -- the one that killed the character before, beaten now
    if not f.dead and foe then
        local killers = Diary:Store().killers
        if killers and killers[foe] then
            m.revenge = true
            killers[foe] = nil
        end
    end
    if not m.q then m.q = self:QuestFor(foe) end
    self.lastFight = {m = m, at = now}
    -- the mark: fights in one place run together into one stain
    local scene2 = S:Scene()
    local marks = scene2.marks
    local near
    if f.x then
        for i = #(marks or {}), 1, -1 do
            local mk = marks[i]
            if mk.k == "fight" and math.abs(mk.x - f.x) < 0.02 and math.abs(mk.y - f.y) < 0.02 and now - mk.t <= 300 then near = mk break end
        end
    end
    if near then
        near.d = (near.d or 0) + dur
        near.n = (near.n or 1) + 1
        near.t = now
    elseif f.x then
        marks = marks or {}
        scene2.marks = marks
        if #marks >= self.MAX_MARKS then table.remove(marks, 1) end
        marks[#marks + 1] = {k = "fight", x = Round(f.x), y = Round(f.y), t = now, d = dur, n = 1, s = Clip(foe, 40)}
    end
end

-- ----------------------------------------------------------------- loot, coin, finds
local function ItemOf(message)
    local who, link = Diary.LootOf(message)
    if who ~= "you" or not link then return nil end
    local name = link:match("%[(.-)%]")
    if not name then return nil end
    local count = tonumber(message:match("x(%d+)%.?%s*$")) or 1
    return {name, Diary.QualityOf(link) or 1, count}
end


function M:Find(fields)
    local scene = S:Scene()
    local log = scene.log
    local last = log and log[#log]
    local now = Now()
    local gather = self.gather
    local how
    if gather and now - gather.t <= (gather.window or 8) then how = gather.name end
    if last and last.k == "find" and now - (last.e or last.t) <= self.FIND_JOIN and last.how == how then
        if fields.money then last.coin = (last.coin or 0) + fields.money end
        if fields.item then
            last.items = last.items or {}
            AddItem(last.items, fields.item)
        end
        last.e = now
        return last
    end
    local m = self:Add("find", {how = how, coin = fields.money, items = fields.item and {fields.item} or nil, e = now})
    if m then self:Mark(how and "gather" or "find", how) end
    return m
end

function M:OnLoot(message)
    if not On() then return end
    local item = ItemOf(message)
    if not item then return end
    local now = Now()
    -- bought: the shop open
    if self.shop then AddItem(self.shop.bought, item) return end
    -- the reward of a quest just handed in
    local scene = S.scene
    local log = scene and scene.log
    local last = log and log[#log]
    if last and last.k == "turnin" and now - (last.t or 0) <= self.TURN_JOIN then
        last.items = last.items or {}
        AddItem(last.items, item)
        return
    end
    -- what a fight dropped
    local f = self.fight
    if f then f.loot = f.loot or {}; AddItem(f.loot, item) return end
    local lf = self.lastFight
    if lf and now - lf.at <= self.LOOT_JOIN then
        lf.m.loot = lf.m.loot or {}
        AddItem(lf.m.loot, item)
        return
    end
    -- the trainer's or the mailbox's own: not a find
    if self.trainer then return end
    self:Find({item = item})
end

function M:MoneyBaseline()
    local money = Call(G("GetMoney"))
    if type(money) == "number" and not Secret(money) then self.money = money end
end

function M:OnMoney()
    if not On() then return end
    local money = Call(G("GetMoney"))
    if type(money) ~= "number" or Secret(money) then return end
    local before = self.money
    self.money = money
    if not before then return end
    local delta = money - before
    if delta == 0 then return end
    local now = Now()
    if self.shop then
        if delta > 0 then self.shop.earned = self.shop.earned + delta else self.shop.spent = self.shop.spent - delta end
        return
    end
    if self.trainer then
        if delta < 0 then self.trainer.spent = self.trainer.spent - delta end
        return
    end
    if delta < 0 then return end
    -- a quest's reward comes with the hand-in's own figure
    local turned = self.turned
    if turned and now - turned.t <= self.TURN_JOIN then return end
    local scene = S.scene
    local log = scene and scene.log
    local last = log and log[#log]
    if last and last.k == "turnin" and now - (last.t or 0) <= self.TURN_JOIN then return end
    local f = self.fight
    if f then f.money = f.money + delta return end
    local lf = self.lastFight
    if lf and now - lf.at <= self.LOOT_JOIN then lf.m.coin = (lf.m.coin or 0) + delta return end
    self:Find({money = delta})
end

-- ----------------------------------------------------------------- vendors and trainers
function M:ShopOpen()
    if not On() then return end
    self:Talk("vendor")
    self.shop = {npc = Name("npc") or self:Giver(), t = Now(), spent = 0, earned = 0, bought = {}}
end

function M:ShopClose()
    local s = self.shop
    self.shop = nil
    if not s or not On() then return end
    if s.spent <= 0 and s.earned <= 0 and #s.bought == 0 then return end
    self:Add("shop", {npc = s.npc, spent = s.spent > 0 and s.spent or nil, earned = s.earned > 0 and s.earned or nil,
        items = #s.bought > 0 and s.bought or nil})
    self:Mark("shop", s.npc)
end

function M:TrainerOpen()
    if not On() then return end
    self:Talk("trainer")
    self.trainer = {npc = Name("npc") or self:Giver(), t = Now(), spent = 0, learned = {}}
end

function M:TrainerClose()
    local t = self.trainer
    self.trainer = nil
    if not t or not On() or #t.learned == 0 then return end
    self:Add("learn", {npc = t.npc, items = t.learned, cost = t.spent > 0 and t.spent or nil})
    self:Mark("learn", t.npc)
end

local LEARN = {"ERR_LEARN_SPELL_S", "ERR_LEARN_ABILITY_S", "ERR_LEARN_RECIPE_S", "ERR_LEARN_PASSIVE_S"}
local function Plain(text) return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")) end

function M:OnSystem(message)
    if not On() or type(message) ~= "string" or Secret(message) then return end
    local R = Diary.Records
    if not (R and R.Match) then return end
    for _, key in ipairs(LEARN) do
        local caps = R.Match(key, message)
        if caps and caps[1] then
            local spell = Plain(caps[1])
            if self.trainer then
                for _, have in ipairs(self.trainer.learned) do if have == spell then return end end
                if #self.trainer.learned < 8 then self.trainer.learned[#self.trainer.learned + 1] = spell end
                return
            end
            -- on its own (a level brings new ones): together with those just before
            local scene = S:Scene()
            local log = scene.log
            local last = log and log[#log]
            if last and last.k == "learn" and not last.npc and Now() - (last.e or last.t) <= 60 then
                for _, have in ipairs(last.items) do if have == spell then return end end
                if #last.items < 8 then last.items[#last.items + 1] = spell end
                last.e = Now()
                return
            end
            self:Add("learn", {items = {spell}, e = Now()})
            return
        end
    end
end

-- ----------------------------------------------------------------- the rest
function M:OnExplored(name)
    if not On() then return end
    self:Add("explore", {a = name})
    self:Mark("explore", name)
end

function M:OnFlight(to)
    if not On() then return end
    self:Add("flight", {to = to})
    self:Mark("flight", to)
    self.flying = true
end

-- The first look after the flight: where it came down
function M:OnLanded()
    if not self.flying then return end
    self.flying = nil
    local mk = self:Mark("land")
    return mk
end

function M:OnLevel(level)
    if not On() then return end
    self:Add("level", {v = tonumber(level)})
    self:Mark("level", tostring(level))
end

function M:OnEnter(name)
    if not On() then return end
    self:Add("enter", {a = name})
    self:Mark("dungeon", name)
end

function M:OnBoss(name, ok)
    if not On() then return end
    name = Readable(name)
    if type(name) ~= "string" or name == "" then return end
    -- the game says it twice (the encounter's end and the boss kill)
    if self.lastBoss == name and Now() - (self.lastBossAt or 0) < 30 then return end
    self.lastBoss, self.lastBossAt = name, Now()
    self:Add("boss", {a = name, ok = ok and true or false})
    if ok then self:Mark("boss", name) end
end

function M:OnWhisper(name)
    if not On() or type(name) ~= "string" then return end
    local scene = S:Scene()
    for _, m in ipairs(scene.log or {}) do
        if m.k == "whisper" and m.who == name then m.n = (m.n or 1) + 1 return end
    end
    self:Add("whisper", {who = name, n = 1})
end

function M:OnResting()
    if not On() then return end
    if Call(G("IsResting")) ~= true then return end
    local now = Now()
    if self.rested and now - self.rested < 600 then return end
    self.rested = now
    local place = Readable(Call(G("GetSubZoneText")))
    if type(place) ~= "string" or place == "" then place = Readable(Call(G("GetRealZoneText"))) end
    self:Add("rest", {a = place})
    self:Mark("rest", place)
end

function M:OnSay(kind, message, sender)
    if not On() then return end
    sender = Readable(sender)
    message = Clip(message, 110)
    if not (message and type(sender) == "string" and sender ~= "") then return end
    local scene = S:Scene()
    local count = 0
    for _, m in ipairs(scene.log or {}) do
        if m.k == "say" then
            count = count + 1
            if m.npc == sender and m.text == message then return end
        end
    end
    if count >= self.SAY_MAX then return end
    self:Add("say", {npc = sender, text = message, y = kind == "yell" or nil})
end

-- What the diary writes down as a line, told in the story as well
function M:OnNote(e)
    if not (On() and e) then return end
    local k = e.k
    if k == "trade" then self:Add("trade", {who = e.who})
    elseif k == "joined" then self:Add("joined", {who = e.who})
    elseif k == "died" then self:Add("died", {who = e.who})
    elseif k == "skill" then self:Add("skill", {a = e.name, v = e.v})
    elseif k == "home" then self:Add("home", {a = e.name}) self:Mark("home", e.name)
    elseif k == "standing" then self:Add("standing", {a = e.standing, b = e.faction})
    elseif k == "achievement" then self:Add("achievement", {a = e.name})
    elseif k == "duel" then self:Add("duel", {who = e.who, r = e.r})
    elseif k == "guild" then self:Add("guild", {a = e.name})
    elseif k == "guildleft" then self:Add("guildleft", {a = e.name})
    elseif k == "auction" then self:Add("auction", {a = e.item})
    elseif k == "finale" then self:Add("finale", {a = e.name, n = e.n})
    elseif k == "rare" then self:Add("rare", {a = e.name}) self:Mark("rare", e.name)
    elseif k == "bg" then self:Add("bg", {a = e.name, min = e.min, r = e.r})
    elseif k == "dungeon" then
        local bosses = {}
        for i, b in ipairs(e.bosses or {}) do if i <= 8 then bosses[i] = b end end
        local who = {}
        for i, w in ipairs(e.who or {}) do if i <= 8 then who[i] = w end end
        self:Add("dungeon_end", {a = e.name, min = e.min, bosses = #bosses > 0 and bosses or nil, wipes = e.wipes,
            deaths = e.myDeaths, who = #who > 0 and who or nil, raid = e.raid})
    end
end

-- ============================================================================
-- The game's events
-- ============================================================================

local EVENTS = {
    GOSSIP_SHOW = function() M:Talk("gossip") end,
    QUEST_GREETING = function() M:Talk("quest") end,
    QUEST_DETAIL = function() M:Detail() end,
    QUEST_PROGRESS = function() M:Talk("quest") end,
    QUEST_COMPLETE = function() M:Talk("quest") end,
    MERCHANT_SHOW = function() M:ShopOpen() end,
    MERCHANT_CLOSED = function() M:ShopClose() end,
    TRAINER_SHOW = function() M:TrainerOpen() end,
    TRAINER_CLOSED = function() M:TrainerClose() end,
    TAXIMAP_OPENED = function() M:Talk("flight") end,
    BANKFRAME_OPENED = function() M:Talk("bank") end,
    AUCTION_HOUSE_SHOW = function() M:Talk("auction") end,
    QUEST_TURNED_IN = function(_, xp, money)
        M.turned = {xp = tonumber(xp), money = tonumber(money), t = Now()}
        M:ApplyTurn()
    end,
    PLAYER_REGEN_DISABLED = function() M:FightStart() end,
    PLAYER_REGEN_ENABLED = function() M:FightEnd() end,
    PLAYER_TARGET_CHANGED = function() M:OnTarget() end,
    UNIT_HEALTH = function(unit) if unit == "player" then M:OnHealth() end end,
    UNIT_SPELLCAST_SUCCEEDED = function(...) M:OnCast(...) end,
    UNIT_SPELLCAST_CHANNEL_START = function(unit, _, spellId)
        if unit == "player" then M:OnCast(unit, nil, spellId) end
    end,
    PLAYER_MONEY = function() M:OnMoney() end,
    CHAT_MSG_LOOT = function(message) M:OnLoot(message) end,
    CHAT_MSG_SYSTEM = function(message) M:OnSystem(message) end,
    CHAT_MSG_COMBAT_XP_GAIN = function(message)
        local R = Diary.Records
        if not (S.Killed and R) then return end
        local name, xp = S.Killed(message)
        if not name then return end
        M:OnKill(name, xp)
    end,
    UI_INFO_MESSAGE = function(a, b) M:OnInfo(a, b) end,
    PLAYER_UPDATE_RESTING = function() M:OnResting() end,
    CHAT_MSG_MONSTER_SAY = function(message, sender) M:OnSay("say", message, sender) end,
    CHAT_MSG_MONSTER_YELL = function(message, sender) M:OnSay("yell", message, sender) end,
    PLAYER_ENTERING_WORLD = function() M:MoneyBaseline() end,
}
M.EVENTS = EVENTS

-- Events of the player's own units only (every unit's would fire for a whole raid)
local UNIT_EVENTS = {UNIT_HEALTH = true, UNIT_SPELLCAST_SUCCEEDED = true, UNIT_SPELLCAST_CHANNEL_START = true}

function M:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local frame = CreateFrame("Frame")
    for event in pairs(EVENTS) do
        if UNIT_EVENTS[event] and frame.RegisterUnitEvent then
            pcall(frame.RegisterUnitEvent, frame, event, "player")
        else
            pcall(frame.RegisterEvent, frame, event)
        end
    end
    frame:SetScript("OnEvent", function(_, event, ...)
        local fn = EVENTS[event]
        if fn then pcall(fn, ...) end
    end)
    self.frame = frame
end

M:Initialize()
