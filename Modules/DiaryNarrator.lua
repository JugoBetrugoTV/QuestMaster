--[[
    QuestMaster Diary - the narrator (3.16.0)
    -----------------------------------------
    Tells what the moments (Modules\DiaryMoments.lua) hold the way a person writes
    their day into a diary: in the first person, in order, one paragraph for each
    place, what was asked of them, what they fought and how it went, what they found,
    bought, learned - in sentences that change from one time to the next, not a list.

    How the words are made:
      * every kind of moment has a few phrasings (NARR_<KIND>_1 ... _n, VARIANTS says how
        many); which one is chosen by a number made from the scene's time and the moment's
        place in it, so the same day is always told the same way, and the next day another
      * the phrasings of one kind take the same things in the same order in every language
        (the texts are made with string.format, no positions) - a language builds its
        sentence around that order
      * a phrase may hold {m|f}: the first for a male character, the second for a female
        one (a language whose past tense has a gender: "{|e}" in French, "{л|ла}" in Russian)
      * moments that go together are told together: three quests from the same person
        are one sentence, fights against the same creature one after the other are one
      * nothing is made up: every sentence is a moment, or a figure of one

    Older sittings (before 3.16.0, or those that lost their moments to make room) are told
    by DiaryStory's own, shorter words.
]]

local addonName, QM = ...
local L = QM.L
local Diary = QM.Diary
if not (Diary and Diary.Story) then return end
local S = Diary.Story

local N = {}
Diary.Narrator = N

-- How many phrasings a key has (a key not here has one)
N.VARIANTS = {
    NARR_BEGAN = 2, NARR_LANDED = 2, NARR_NEW_ZONE = 2, NARR_ON_TO = 3,
    NARR_TALK = 2, NARR_ACCEPT = 3, NARR_ACCEPT_ALONE = 2, NARR_TURNIN = 3, NARR_TURNIN_ALONE = 2,
    NARR_OBJ = 2, NARR_FIGHT_EASY = 3, NARR_FIGHT_HARD = 2, NARR_FIGHT_MANY = 2, NARR_FIGHT_PACK = 2,
    NARR_FIGHT_DROP = 2, NARR_FIND = 2, NARR_LEARN = 2, NARR_EXPLORE = 2, NARR_FLIGHT = 2,
    NARR_REST = 2, NARR_LEVEL = 2,
}

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a = pcall(fn, ...)
    if ok then return a end
    return nil
end
local function G(name) return _G[name] end

-- ----------------------------------------------------------------- small helpers
-- {m|f}: the character's own form
function N.Gender(text, female)
    if type(text) ~= "string" or not text:find("{", 1, true) then return text end
    return (text:gsub("{([^{}|]*)|([^{}|]*)}", function(m, f) if female then return f end return m end))
end

local function Female() return Call(G("UnitSex"), "player") == 3 end

-- A phrasing of a key: the n-th, chosen by the seed
local function Phrase(key, seed)
    local n = N.VARIANTS[key] or 1
    local i = (math.floor(seed or 0) % n) + 1
    return L[key .. "_" .. i] or L[key .. "_1"] or key
end
N.Phrase = Phrase

local function F(key, seed, ...)
    local ok, text = pcall(string.format, Phrase(key, seed), ...)
    if not ok then return Phrase(key, seed) end
    -- a figure that ends in a full stop ("5 min.") at the end of a sentence: one stop
    return (text:gsub("([^%.])%.%.$", "%1."))
end

-- What stands between two sentences: a space, but not in Chinese
local function Gap() if L["NARR_SPACED"] == "0" then return "" end return " " end

local function Quoted(text) return string.format(L["STORY_QUOTED"], tostring(text)) end

-- "a, b and c"
local function Join(list)
    local n = #list
    if n == 0 then return "" end
    if n == 1 then return list[1] end
    local comma, last = L["NARR_COMMA"], L["NARR_AND"]
    local out = table.concat(list, comma, 1, n - 1)
    return out .. last .. list[n]
end
N.Join = Join

local function Quotes(list, most)
    most = most or 6
    local shown = {}
    for i = 1, math.min(#list, most) do shown[#shown + 1] = Quoted(list[i]) end
    local text = Join(shown)
    if #list > most then text = text .. " " .. string.format(L["DIARY_AND_MORE"], #list - most) end
    return text
end

local function Items(list)
    local shown = {}
    list = list or {}
    for i = 1, math.min(#list, 6) do
        local item = list[i]
        if (item[3] or 1) > 1 then shown[#shown + 1] = string.format(L["NARR_ITEM_N"], item[1], item[3])
        else shown[#shown + 1] = item[1] end
    end
    local text = Join(shown)
    if #list > 6 then text = text .. " " .. string.format(L["DIARY_AND_MORE"], #list - 6) end
    return text
end

local function Names(list)
    local shown = {}
    for i, name in ipairs(list or {}) do shown[i] = tostring(name) end
    return Join(shown)
end

local function Coin(copper)
    copper = math.floor(tonumber(copper) or 0)
    local text = G("GetCoinText") and Call(G("GetCoinText"), copper, " ")
    if type(text) == "string" and text ~= "" then return (text:gsub("|T.-|t", ""):gsub("%s+$", "")) end
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
    return table.concat(parts, " ")
end
N.Coin = Coin

local function Duration(seconds) return Diary.Duration(seconds) end
local function Clock(t) return (date and date("%H:%M", t)) or "" end

local function Copy(m)
    local c = {}
    for k, v in pairs(m) do c[k] = v end
    return c
end

-- What a number of creatures were: "Boar 5, Wolf 2" with how many in all
local function KillList(kills)
    local list, total = {}, 0
    for name, count in pairs(kills or {}) do list[#list + 1] = {name, count}; total = total + count end
    table.sort(list, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
    local words = {}
    for i, k in ipairs(list) do
        if i > 4 then words[#words + 1] = string.format(L["STORY_KILL_MORE"], #list - 4) break end
        words[#words + 1] = string.format(L["STORY_KILL_N"], k[2], k[1])
    end
    return Join(words), total, list
end

-- ----------------------------------------------------------------- the beats
-- What belongs together is told together; a copy, never the stored moment
function N:Beats(log)
    local beats = {}
    local i = 1
    while i <= #log do
        local m = log[i]
        local k = m.k
        local last = beats[#beats]
        if k == "talk" then
            -- not when what the conversation was for follows (a task, a shop, a lesson)
            local nxt = log[i + 1]
            local covered = nxt and nxt.npc == m.a and (nxt.t or 0) - (m.t or 0) < 90
                and (nxt.k == "accept" or nxt.k == "turnin" or nxt.k == "shop" or nxt.k == "learn")
            if not covered then beats[#beats + 1] = Copy(m) end
        elseif k == "accept" and last and last.k == "accept" and last.npc == m.npc and (m.t or 0) - (last.t or 0) < 120 then
            last.titles = last.titles or {last.a}
            last.titles[#last.titles + 1] = m.a
        elseif k == "turnin" and last and last.k == "turnin" and last.npc == m.npc and (m.t or 0) - (last.t or 0) < 120 then
            last.titles = last.titles or {last.a}
            last.titles[#last.titles + 1] = m.a
            last.xp = (last.xp or 0) + (m.xp or 0)
            last.coin = (last.coin or 0) + (m.coin or 0)
            if m.items then
                last.items = last.items or {}
                for _, item in ipairs(m.items) do last.items[#last.items + 1] = Copy(item) end
            end
        elseif k == "obj" and last and last.k == "obj" then
            last.whats = last.whats or {last.a}
            last.whats[#last.whats + 1] = m.a
        else
            beats[#beats + 1] = Copy(m)
        end
        i = i + 1
    end
    return beats
end

-- A fight: how it went, with what, and what it dropped
function N:Fight(m, seed)
    local out = {}
    local foe = m.foe
    local killsText, total, list = KillList(m.kills)
    local n = m.n or 1
    local low = m.low or 100
    local dur = m.dur or 0
    local mine = N.cur
    if (m.lost or 0) > 0 then
        local by = m.by or foe
        if by then out[#out + 1] = F("NARR_FIGHT_LOST", seed, by) else out[#out + 1] = Phrase("NARR_FIGHT_LOST_ALONE", seed) end
        if total > 0 then out[#out + 1] = F("NARR_FIGHT_PACK", seed + 1, killsText, total) end
    elseif n > 1 and foe then
        out[#out + 1] = F("NARR_FIGHT_MANY", seed, foe, n, math.max(total, n), Duration(dur))
    elseif #list >= 2 then
        out[#out + 1] = F("NARR_FIGHT_PACK", seed, killsText, total)
    else
        local name = foe or (list[1] and list[1][1])
        if not name then return nil end
        if low < 30 then out[#out + 1] = F("NARR_FIGHT_CLOSE", seed, name, low)
        elseif low < 80 then out[#out + 1] = F("NARR_FIGHT_HARD", seed, name, low)
        else out[#out + 1] = F("NARR_FIGHT_EASY", seed, name) end
    end
    -- the one that had killed the character before
    if m.revenge and (m.lost or 0) == 0 then out[#out + 1] = Phrase("NARR_REVENGE", seed) end
    -- the task it was for, said once in a scene
    if m.q and mine and not mine.forShown[m.q] then
        mine.forShown[m.q] = true
        out[#out + 1] = F("NARR_FIGHT_FOR", seed, Quoted(m.q))
    end
    local spells = m.sp or {}
    if #spells == 1 then out[#out + 1] = F("NARR_FIGHT_OPEN", seed, Quoted(spells[1]))
    elseif #spells >= 2 then out[#out + 1] = F("NARR_FIGHT_SPELLS", seed, Quotes(spells, 3)) end
    if n == 1 and dur >= 25 then out[#out + 1] = F("NARR_FIGHT_LONG", seed, Duration(dur)) end
    if m.loot and #m.loot > 0 then out[#out + 1] = F("NARR_FIGHT_DROP", seed, Items(m.loot)) end
    if (m.coin or 0) > 0 then out[#out + 1] = F("NARR_FIGHT_COIN", seed, Coin(m.coin)) end
    return table.concat(out, Gap())
end

-- One beat as sentences
function N:Beat(b, seed)
    local k = b.k
    if k == "talk" then return F("NARR_TALK", seed, b.a)
    elseif k == "accept" then
        local text
        if b.titles then
            text = b.npc and F("NARR_ACCEPT_MANY", seed, b.npc, #b.titles, Quotes(b.titles, 5))
                or F("NARR_ACCEPT_MANY_ALONE", seed, #b.titles, Quotes(b.titles, 5))
        elseif b.npc then text = F("NARR_ACCEPT", seed, b.npc, Quoted(b.a))
        else text = F("NARR_ACCEPT_ALONE", seed, Quoted(b.a)) end
        if b.g and not b.titles then text = text .. Gap() .. F("NARR_GOAL", seed, b.g) end
        return text
    elseif k == "turnin" then
        local out = {}
        if b.titles then
            out[1] = b.npc and F("NARR_TURNIN_MANY", seed, #b.titles, b.npc, Quotes(b.titles, 5))
                or F("NARR_TURNIN_MANY_ALONE", seed, #b.titles, Quotes(b.titles, 5))
        elseif b.npc then out[1] = F("NARR_TURNIN", seed, Quoted(b.a), b.npc)
        else out[1] = F("NARR_TURNIN_ALONE", seed, Quoted(b.a)) end
        if not b.titles and (b.took or 0) >= 300 then out[#out + 1] = F("NARR_TURNIN_TOOK", seed, Duration(b.took)) end
        if (b.xp or 0) > 0 then out[#out + 1] = F("NARR_REWARD_XP", seed, b.xp) end
        if b.items and #b.items > 0 then out[#out + 1] = F("NARR_REWARD", seed, Items(b.items)) end
        if (b.coin or 0) > 0 then out[#out + 1] = F("NARR_REWARD_COIN", seed, Coin(b.coin)) end
        return table.concat(out, Gap())
    elseif k == "obj" then
        if b.whats then return F("NARR_OBJ_MANY", seed, Quotes(b.whats, 4)) end
        return F("NARR_OBJ", seed, Quoted(b.a))
    elseif k == "fight" then return self:Fight(b, seed)
    elseif k == "find" then
        local out = {}
        if b.items and #b.items > 0 then
            out[#out + 1] = b.how and F("NARR_FIND_HOW", seed, Quoted(b.how), Items(b.items)) or F("NARR_FIND", seed, Items(b.items))
        end
        if (b.coin or 0) > 0 then out[#out + 1] = F("NARR_FIND_COIN", seed, Coin(b.coin)) end
        return table.concat(out, Gap())
    elseif k == "shop" then
        local npc = b.npc or L["NARR_A_VENDOR"]
        local out = {}
        if b.earned and b.spent then out[1] = F("NARR_SHOP_BOTH", seed, npc, Coin(b.earned), Coin(b.spent))
        elseif b.earned then out[1] = F("NARR_SHOP_SOLD", seed, npc, Coin(b.earned))
        elseif b.spent then out[1] = F("NARR_SHOP_SPENT", seed, npc, Coin(b.spent)) end
        if b.items and #b.items > 0 then out[#out + 1] = F("NARR_SHOP_ITEMS", seed, Items(b.items)) end
        return table.concat(out, Gap())
    elseif k == "learn" then
        local list = Names(b.items)
        local out = {}
        out[1] = b.npc and F("NARR_LEARN", seed, b.npc, list) or F("NARR_LEARN_ALONE", seed, list)
        if (b.cost or 0) > 0 then out[2] = F("NARR_LEARN_COST", seed, Coin(b.cost)) end
        return table.concat(out, Gap())
    elseif k == "skill" then return F("NARR_SKILL", seed, b.a, b.v or 0)
    elseif k == "explore" then return F("NARR_EXPLORE", seed, b.a)
    elseif k == "flight" then return F("NARR_FLIGHT", seed, b.to)
    elseif k == "hearth" then
        if b.a then return F("NARR_HEARTH", seed, b.a) end
        return Phrase("NARR_HEARTH_ALONE", seed)
    elseif k == "rest" then return F("NARR_REST", seed, b.a or "")
    elseif k == "level" then return F("NARR_LEVEL", seed, b.v or 0)
    elseif k == "death" then
        if b.by then return F("NARR_DEATH", seed, b.by) end
        return Phrase("NARR_DEATH_ALONE", seed)
    elseif k == "close" then
        if b.by then return F("NARR_CLOSE", seed, b.by, b.pct or 1) end
        return F("NARR_CLOSE_ALONE", seed, b.pct or 1)
    elseif k == "boss" then return F(b.ok and "NARR_BOSS_WON" or "NARR_BOSS_LOST", seed, b.a)
    elseif k == "dungeon_end" then
        local out = {F("NARR_DUNGEON_END", seed, b.a, Duration((b.min or 0) * 60))}
        if b.bosses and #b.bosses > 0 then out[#out + 1] = F("NARR_DUNGEON_BOSSES", seed, Names(b.bosses)) end
        if (b.wipes or 0) > 0 then out[#out + 1] = F("NARR_DUNGEON_WIPES", seed, b.wipes) end
        if b.who and #b.who > 0 then out[#out + 1] = F("NARR_DUNGEON_WITH", seed, Names(b.who)) end
        return table.concat(out, Gap())
    elseif k == "bg" then
        local out = {F("NARR_BG", seed, b.a, Duration((b.min or 0) * 60))}
        if b.r == "won" then out[#out + 1] = Phrase("NARR_BG_WON", seed)
        elseif b.r == "lost" then out[#out + 1] = Phrase("NARR_BG_LOST", seed) end
        return table.concat(out, Gap())
    elseif k == "trade" then return F("NARR_TRADE", seed, b.who)
    elseif k == "joined" then return F("NARR_JOINED", seed, b.who)
    elseif k == "died" then return F("NARR_DIED", seed, b.who)
    elseif k == "whisper" then return F("NARR_WHISPER", seed, b.who)
    elseif k == "duel" then
        local key = ({won = "NARR_DUEL_WON", lost = "NARR_DUEL_LOST", fled = "NARR_DUEL_FLED", they_fled = "NARR_DUEL_THEY_FLED"})[b.r]
        return key and F(key, seed, b.who) or nil
    elseif k == "guild" then return F("NARR_GUILD", seed, b.a)
    elseif k == "guildleft" then return F("NARR_GUILD_LEFT", seed, b.a)
    elseif k == "standing" then return F("NARR_STANDING", seed, b.a, b.b)
    elseif k == "achievement" then return F("NARR_ACHIEVEMENT", seed, b.a)
    elseif k == "auction" then return F("NARR_AUCTION", seed, b.a)
    elseif k == "home" then return F("NARR_HOME", seed, b.a)
    elseif k == "rare" then return F("NARR_RARE", seed, b.a)
    elseif k == "finale" then return F("NARR_FINALE", seed, Quoted(b.a), b.n or 0)
    elseif k == "say" then return F(b.y and "NARR_YELL" or "NARR_SAY", seed, b.npc, Quoted(b.text))
    end
    return nil
end

-- ----------------------------------------------------------------- the scene and the sitting
-- How the scene begins: where it was, how it got there
function N:Opening(scene, first, previous, seed)
    local dur = (scene.t2 or 0) - (scene.t1 or 0)
    local place = (scene.area ~= scene.zone and scene.zone ~= "") and string.format(L["STORY_PLACE"], scene.area, scene.zone) or scene.area
    if scene.dungeon then return F("NARR_DUNGEON", seed, Clock(scene.t1), tostring(scene.dungeon)) end
    if first then return F("NARR_BEGAN", seed, Clock(scene.t1), tostring(place)) end
    if previous and previous.flewTo then return F("NARR_LANDED", seed, Clock(scene.t1), tostring(place)) end
    if previous and previous.zone ~= scene.zone then return F("NARR_NEW_ZONE", seed, tostring(scene.zone), tostring(scene.area)) end
    return F("NARR_ON_TO", seed, tostring(place))
end

function N:Scene(scene, first, previous)
    local seed = (scene.t1 or 0) % 997
    local out = {self:Opening(scene, first, previous, seed)}
    local beats = self:Beats(scene.log or {})
    local accounted = {}
    N.cur = {forShown = {}}
    for i, b in ipairs(beats) do
        local ok, text = pcall(self.Beat, self, b, seed + i * 31)
        if ok and text and text ~= "" then out[#out + 1] = text end
        if b.k == "fight" then
            for name, n in pairs(b.kills or {}) do accounted[name] = (accounted[name] or 0) + n end
        end
    end
    -- creatures that fell without a fight of their own (a pet, a damage over time): the rest
    local extra, any = {}, false
    for name, n in pairs(scene.kills or {}) do
        local more = n - (accounted[name] or 0)
        if more > 0 then extra[name] = more; any = true end
    end
    if any then
        local text, total = KillList(extra)
        out[#out + 1] = F("NARR_FIGHT_PACK", seed + 7, text, total)
    end
    local dur = (scene.t2 or 0) - (scene.t1 or 0)
    if dur >= 180 and #beats == 0 then out[#out + 1] = F("NARR_STAYED", seed, Duration(dur)) end
    -- a place where a lot was fought: the sum
    local total = 0
    for _, n in pairs(accounted) do total = total + n end
    if total >= 10 then out[#out + 1] = F("NARR_SCENE_TALLY", seed, total) end
    N.cur = nil
    return N.Gender(table.concat(out, Gap()), Female())
end

-- The sentence that sums a sitting up
function N:Summary(sitting)
    local taken, done, killed = 0, 0, 0
    for _, scene in ipairs(sitting.scenes or {}) do
        taken = taken + #(scene.acc or {})
        done = done + #(scene.done or {})
        for _, n in pairs(scene.kills or {}) do killed = killed + n end
    end
    if taken + done + killed == 0 then return nil end
    local out = {F("NARR_SUMMARY", 0, taken, done, killed)}
    -- the best find and the closest call of the stretch
    local best, bestQ, closest
    local function Look(items)
        for _, item in ipairs(items or {}) do
            if (item[2] or 0) >= 2 and (not bestQ or item[2] > bestQ) then best, bestQ = item[1], item[2] end
        end
    end
    for _, scene in ipairs(sitting.scenes or {}) do
        for _, m in ipairs(scene.log or {}) do
            if m.k == "fight" then
                Look(m.loot)
                if (m.low or 100) <= 20 and (not closest or m.low < closest) then closest = m.low end
            elseif m.k == "find" or m.k == "turnin" then
                Look(m.items)
            elseif m.k == "close" and (not closest or (m.pct or 100) < closest) then
                closest = m.pct
            end
        end
    end
    if best then out[#out + 1] = F("NARR_BEST", 0, best) end
    if closest then out[#out + 1] = F("NARR_CLOSEST", 0, closest) end
    return N.Gender(table.concat(out, Gap()), Female())
end

-- Does the scene have moments to tell?
function N.Has(scene)
    return scene and scene.log and #scene.log > 0
end
