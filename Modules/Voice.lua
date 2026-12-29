--[[
    QuestMaster Voice
    -----------------
    Reads the quest text aloud as the quest window opens: the giver's voice
    when the quest is offered, again when it is handed in. On unless the
    player switched it off (Settings > General > Quests read aloud).

    The voices are not in QuestMaster: they are in the optional packs
    QuestMaster_Voices_Shared, _Alliance and _Horde (Tools\build_voice_packs.py
    makes them from Spoken's quest audio, MIT, Copyright (c) 2026 Rusty Key).
    Each pack is load-on-demand and fills QuestMasterVoicePacks[name] with
    pack.lengths (line -> seconds), pack.giver and pack.sex (the giver's own
    voice where a quest has several). A line is "<questID>-accept" or
    "<questID>-complete"; "m-"/"f-" before it is the version for a male or
    female player, where the text speaks to the player as one.

    Spoken or VoiceOver installed: they read the quests themselves, and this
    player stays quiet so nothing is read twice (the tracker's play button
    goes to them, Modules\TrackerExtras.lua).

    One line at a time; a line that comes while one speaks waits its turn
    (at a hub a hand-in and the next quest). The music is turned down while
    a line speaks and put back after - also at the next login, if the game
    was closed in the middle of one.

    2.49.0: a small bar while a line speaks or a quest window with a voice
    is open (who speaks, which quest, how far; play/stop, skip, again); the
    game's own NPC voices are muted while a line speaks (they talked over
    it); a quest offered and not taken stops being read a moment after its
    window closes; the tracker's play button only on quests with a voice.

    2.50.0: what NPCs say when spoken to (the gossip window, a quest giver's
    greeting), from the pack QuestMaster_Voices_Gossip. The text on screen
    names the line (pack.texts, in the client's language); how often a
    greeting is read is Settings > General > Voice "NPC talk". Such a line
    gives way to anything said after it.

    2.51.0: a pack installed and the voice never switched in the settings:
    it switches on by itself, once, and says so in the chat (it was off
    with the packs installed, and nothing read).

    2.52.0: a quest giver read as soon as it is spoken to: its list (the
    gossip window, the quest greeting) reads the first quest it offers that
    has a voice, no click needed (Settings "Read when spoken to"). Such a
    line gives way like NPC talk until the quest's own window opens; it then
    is that window's line and goes on.

    2.77.0: the text along with the voice, small, on the bar (Settings > General
    > Voice "Read along"): the quest window's text (the hand-in's at a hand-in),
    the quest log's for the tracker's play button, the NPC's words for its talk.
    A few sentences at a time; the next ones as the voice gets to them.

    2.54.0: on from the start. profile.voice.enabled keeps what it meant
    (its default stays false, so what is saved stays true): the player's
    choice counts once profile.voice.chosen is set, until then it is on.
    Without a pack nothing is read and nothing shows.
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function Themed(r, g, b, a)
    if QM.UI and QM.UI.Themed then return QM.UI.Themed(r, g, b, a) end
    return r, g, b, a
end
local L = QM.L

local Voice = {}
QM.Voice = Voice

-- The faction's own pack first, then the one both factions share
Voice.PACKS = {"QuestMaster_Voices_Alliance", "QuestMaster_Voices_Horde", "QuestMaster_Voices_Shared",
    "QuestMaster_Voices_Gossip"}
Voice.GOSSIP_PACK = "QuestMaster_Voices_Gossip"
local FACTION_OF = {QuestMaster_Voices_Alliance = "Alliance", QuestMaster_Voices_Horde = "Horde"}
Voice.MUSIC_SHARE = 0.3   -- the music's share of its volume while a line speaks
Voice.GAP = 0.4           -- seconds of quiet after a line, before the next
Voice.QUEUE_MAX = 3       -- lines waiting at most; the oldest goes first
Voice.FADE_MS = 300

Voice.queue = {}
Voice.current = nil
Voice.last = nil
Voice.state = {}          -- pack name -> "loaded" or why it did not load
Voice.accepted = {}       -- quest ID -> true once taken this session (QUEST_ACCEPTED)
Voice.window = nil        -- the open quest window's line, while it has one
Voice.DECLINE_WAIT = 2    -- seconds after a window closes before an offer not taken goes quiet

local function Secret(value) return issecretvalue ~= nil and issecretvalue(value) == true end

local function S()
    local profile = QM.db and QM.db.profile
    if not profile then return {} end
    profile.voice = profile.voice or {}
    return profile.voice
end

local function G()
    local global = QM.db and QM.db.global
    if not global then return {} end
    global.voice = global.voice or {}
    return global.voice
end

local function After(seconds, fn)
    if C_Timer and C_Timer.After then C_Timer.After(seconds, fn) end
end

local function AddOnLoaded(name)
    local fn = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if not fn then return false end
    local ok, loaded = pcall(fn, name)
    return ok and loaded and true or false
end

local function Say(text) print(L["MSG_PREFIX"] .. " " .. text) end

function Voice:Enabled()
    local s = S()
    return s.enabled == true or not s.chosen
end

-- Spoken (or the addon VoiceOver) reads quests itself: its name, or nil
function Voice:OtherReader()
    if AddOnLoaded("Spoken_Quests") then return "Spoken" end
    if type(VoiceOver) == "table" or AddOnLoaded("AI_VoiceOver") then return "VoiceOver" end
    return nil
end

-- ============================================================================
-- The packs
-- ============================================================================

-- A pack is in the AddOns folder and on in the addon list (not loaded yet:
-- they load on demand)
function Voice:PackInstalled()
    local info = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
    for _, name in ipairs(self.PACKS) do
        if (QuestMasterVoicePacks or {})[name] or AddOnLoaded(name) then return true end
        if info then
            local ok, _, _, _, loadable, reason = pcall(info, name)
            if ok and (loadable or reason == "DEMAND_LOADED") then return true end
        end
    end
    return false
end

-- Loads the packs for the player's faction, once a session
function Voice:LoadPacks()
    if self.loadTried then return end
    self.loadTried = true
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local load = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
    local loaded = QuestMasterVoicePacks or {}
    for _, name in ipairs(self.PACKS) do
        local side = FACTION_OF[name]
        if side and (faction == "Alliance" or faction == "Horde") and side ~= faction then
            self.state[name] = "other faction"
        elseif name == self.GOSSIP_PACK and S().gossip == "never" and not loaded[name] then
            -- ~20 MB of texts for nothing; picking another "NPC talk" loads it
            self.state[name] = "off"
        elseif loaded[name] or AddOnLoaded(name) then
            self.state[name] = "loaded"
        elseif not load then
            self.state[name] = "MISSING"
        else
            local ok, done, reason = pcall(load, name)
            if ok and done then
                self.state[name] = "loaded"
            else
                self.state[name] = ok and tostring(reason or "MISSING") or "error"
            end
        end
    end
    self.lineCount = nil
end

-- The packs in the game, in PACKS' order
function Voice:Packs()
    local list, all = {}, QuestMasterVoicePacks
    if type(all) ~= "table" then return list end
    for _, name in ipairs(self.PACKS) do
        local pack = all[name]
        if type(pack) == "table" and type(pack.lengths) == "table" then list[#list + 1] = pack end
    end
    return list
end

function Voice:LineCount()
    if not self.lineCount then
        local n = 0
        for _, pack in ipairs(self:Packs()) do
            for _ in pairs(pack.lengths) do n = n + 1 end
        end
        self.lineCount = n
    end
    return self.lineCount
end

-- On, nothing else reading, and a pack there
function Voice:Ready()
    if not self:Enabled() or self:OtherReader() then return false end
    self:LoadPacks()
    return #self:Packs() > 0
end

local function PlayerPrefix()
    local sex = UnitSex and UnitSex("player")
    if sex == 2 then return "m-" elseif sex == 3 then return "f-" end
    return nil
end

-- The file of a line: the giver's own voice (by its sex, else by its ID)
-- before the line's, the player's sex's version before the plain one.
-- Returns {path, length, file, pack} or nil.
function Voice:Find(line, npcId, npcSex)
    local packs = self:Packs()
    local own
    if npcId then
        for _, pack in ipairs(packs) do
            local bySex = npcSex and pack.sex and pack.sex[line] and pack.sex[line][npcId]
            own = own or (bySex and bySex[npcSex])
                or (pack.giver and pack.giver[line] and pack.giver[line][npcId])
        end
    end
    local prefix = PlayerPrefix()
    local names = {}
    if own and own ~= line then names[#names + 1] = own end
    names[#names + 1] = line
    for _, name in ipairs(names) do
        for _, pack in ipairs(packs) do
            for _, file in ipairs(prefix and {prefix .. name, name} or {name}) do
                local length = pack.lengths[file]
                if length then
                    return {path = "Interface\\AddOns\\" .. pack.name .. "\\sounds\\" .. file .. ".ogg",
                        length = tonumber(length) or 0, file = file, pack = pack.name}
                end
            end
        end
    end
    return nil
end

-- ============================================================================
-- Playing
-- ============================================================================

-- The music down while a line speaks; the volume it had is kept account-wide
-- until it is back, so a game closed mid-line gets it back at the next login
function Voice:LowerMusic(on)
    if not (GetCVar and SetCVar) then return end
    local g = G()
    if on then
        if S().lowerMusic == false or g.musicRestore then return end
        local volume = tonumber(GetCVar("Sound_MusicVolume"))
        if not volume or volume <= 0 then return end
        g.musicRestore = volume
        SetCVar("Sound_MusicVolume", tostring(volume * self.MUSIC_SHARE))
    elseif g.musicRestore then
        SetCVar("Sound_MusicVolume", tostring(g.musicRestore))
        g.musicRestore = nil
    end
end

-- The game's own NPC voices (the Dialog channel) off while a line speaks:
-- their greetings and barks talked over it. Not when the line itself plays
-- on Dialog, and not when the player has them off already. Kept account-wide
-- like the music, so a game closed mid-line has them back at the next login.
function Voice:MuteNpcVoices(on)
    if not (GetCVar and SetCVar) then return end
    local g = G()
    if on then
        if S().muteNpcVoices == false or g.dialogRestore or (S().channel or "Master") == "Dialog" then return end
        if tostring(GetCVar("Sound_EnableDialog")) ~= "1" then return end
        g.dialogRestore = true
        SetCVar("Sound_EnableDialog", "0")
    elseif g.dialogRestore then
        SetCVar("Sound_EnableDialog", "1")
        g.dialogRestore = nil
    end
end

-- Everything the game plays itself turned down (on) or back (off)
function Voice:QuietGame(on)
    self:LowerMusic(on)
    self:MuteNpcVoices(on)
end

function Voice:Changed()
    if QM.UpdateTracker then pcall(QM.UpdateTracker, QM) end
    self:RefreshBar()
    -- 2.91.0: the play/stop button on an open book
    if QM.Readables and QM.Readables.RefreshButton then pcall(QM.Readables.RefreshButton, QM.Readables) end
end

function Voice:Start(entry)
    local channel = S().channel or "Master"
    local ok, willPlay, handle = pcall(PlaySoundFile, entry.path, channel)
    if not (ok and willPlay) then
        if not self.toldRefused then
            self.toldRefused = true
            Say(L["VOICE_NOT_PLAYED"])
        end
        return false
    end
    entry.handle, entry.started = handle, GetTime and GetTime() or 0
    self.current, self.last = entry, entry
    -- 3.11.0: kept in the list of what was heard lately (a replay of it is not new)
    if not entry.again then pcall(self.Remember, self, entry) end
    if entry.kind == "gossip" then self:MarkHeard(entry.npcKey, entry.line) end
    self:QuietGame(true)
    local token = {}
    self.token = token
    After((entry.length or 0) + self.GAP, function()
        if self.token == token then
            -- 2.91.0: a line that ended by itself says so first (a book's next page, Modules\Readables.lua)
            if entry.onEnd then pcall(entry.onEnd, entry) end
            self:Finished()
        end
    end)
    self:Changed()
    return true
end

-- A line ended: the next one waiting, else the music back
function Voice:Finished()
    self.current, self.token = nil, nil
    while #self.queue > 0 do
        if self:Start(table.remove(self.queue, 1)) then return end
    end
    self:QuietGame(false)
    self:Changed()
end

local function Silence(entry)
    if entry and entry.handle and StopSound then pcall(StopSound, entry.handle, Voice.FADE_MS) end
end

-- NPC talk, and (2.52.0) a quest read from the NPC's list until its own window opens
local function IsTalk(entry) return entry ~= nil and (entry.kind == "gossip" or entry.fromList == true) end

-- The lines an NPC's window had waiting (2.50.0, OnGossip) go
function Voice:DropWaitingTalk()
    local kept = {}
    for _, waiting in ipairs(self.queue) do
        if not IsTalk(waiting) then kept[#kept + 1] = waiting end
    end
    self.queue = kept
end

-- What an NPC says when spoken to gives way to anything said after it: the
-- next page, the quest it leads to. The ones waiting go, the one speaking ends.
function Voice:EndTalk()
    self:DropWaitingTalk()
    if IsTalk(self.current) then
        Silence(self.current)
        self.current, self.token = nil, nil
        return true
    end
    return false
end

-- Now, or after the line speaking; the same line twice is once. behindTalk:
-- after the NPC's talk, which goes on (the quest a greeting leads to)
function Voice:Say(entry, behindTalk)
    if self.current and self.current.file == entry.file then return true end
    for _, waiting in ipairs(self.queue) do
        if waiting.file == entry.file then return true end
    end
    local ended = not behindTalk and self:EndTalk()
    if self.current then
        if #self.queue >= self.QUEUE_MAX then table.remove(self.queue, 1) end
        self.queue[#self.queue + 1] = entry
        self:Changed()
        return true
    end
    if self:Start(entry) then return true end
    if ended then
        self:QuietGame(false)
        self:Changed()
    end
    return false
end

-- 2.91.0: a line at the head of the queue, next after the one speaking (a book's
-- next page as the page before ends: the book stays one line)
function Voice:Continue(entry)
    table.insert(self.queue, 1, entry)
end

-- Everything quiet: the line speaking and the ones waiting
function Voice:Stop()
    self.queue = {}
    Silence(self.current)
    self.current, self.token = nil, nil
    self:QuietGame(false)
    self:Changed()
end

-- The line speaking ends, the next one starts
function Voice:Skip()
    Silence(self.current)
    self.token = nil
    self:Finished()
end

function Voice:Replay()
    local last = self.last
    if not last then return false end
    self:Stop()
    return self:Start({path = last.path, length = last.length, file = last.file, pack = last.pack,
        questId = last.questId, kind = last.kind, speaker = last.speaker, title = last.title,
        line = last.line, npcKey = last.npcKey, text = last.text})
end

function Voice:IsSpeaking() return self.current ~= nil end

-- ============================================================================
-- 3.11.0: what was heard lately - every line spoken, the newest first, to read
-- and play again (the hub's "Heard lately"). The idea is Spoken's transcript
-- (rusty-key/spoken-wow, MIT); the code is QuestMaster's own.
-- ============================================================================

Voice.HEARD_MAX = 200
Voice.HEARD_TEXT = 1200       -- letters of a line's words kept

function Voice:HeardStore()
    local char = QM.db and QM.db.char
    if not char then self.heardMemory = self.heardMemory or {} return self.heardMemory end
    char.voiceHeard = char.voiceHeard or {}
    return char.voiceHeard
end

function Voice:Remember(entry)
    if type(entry) ~= "table" or not entry.path then return false end
    local list = self:HeardStore()
    local text = type(entry.text) == "string" and entry.text or nil
    if text and #text > self.HEARD_TEXT then text = text:sub(1, self.HEARD_TEXT) .. "..." end
    -- the same line again at once (a page turned back): not twice in a row
    local top = list[1]
    if top and top.file == entry.file and top.path == entry.path then
        top.t = time and time() or top.t
        return true
    end
    table.insert(list, 1, {t = time and time() or 0, path = entry.path, length = entry.length, file = entry.file,
        pack = entry.pack, kind = entry.kind, questId = entry.questId, speaker = entry.speaker,
        title = entry.title, text = text, npcId = entry.npcId})
    while #list > self.HEARD_MAX do table.remove(list) end
    return true
end

-- The list, filtered by words in who spoke, the title or the line (a search)
function Voice:Heard(search)
    local list = self:HeardStore()
    search = type(search) == "string" and search:lower():gsub("^%s+", ""):gsub("%s+$", "") or ""
    if search == "" then return list end
    local out = {}
    for _, item in ipairs(list) do
        local hay = (tostring(item.speaker or "") .. " " .. tostring(item.title or "") .. " " .. tostring(item.text or "")):lower()
        if hay:find(search, 1, true) then out[#out + 1] = item end
    end
    return out
end

-- Play a line heard before (now, in place of what speaks)
function Voice:PlayHeard(item)
    if type(item) ~= "table" or not item.path then return false end
    self:Stop()
    return self:Start({path = item.path, length = item.length, file = item.file, pack = item.pack, questId = item.questId,
        kind = item.kind, speaker = item.speaker, title = item.title, text = item.text, npcId = item.npcId, again = true})
end

function Voice:ForgetHeard()
    local char = QM.db and QM.db.char
    if char then char.voiceHeard = {} else self.heardMemory = {} end
end

-- The key binding: stop what speaks, else say the last line again
function Voice:StopOrReplay()
    if self.current then self:Stop() return end
    if not self:Replay() then Say(L["VOICE_NOTHING"]) end
end

-- A quest's line. now: at once, in place of what speaks. extra: who speaks
-- and the quest's title for the bar, fromWindow for an offer that may be
-- left (OnWindowClosed)
function Voice:PlayQuest(questId, kind, npcId, npcSex, now, extra)
    local found = self:Find(tostring(questId) .. "-" .. kind, npcId, npcSex)
    if not found then return false end
    found.questId, found.kind = questId, kind
    for key, value in pairs(extra or {}) do found[key] = value end
    if not found.title then
        local quest = QM.activeQuests and QM.activeQuests[questId]
        found.title = quest and quest.title or nil
    end
    -- the tracker's play button: the quest log's text (the offer's story)
    if not found.text and kind == "accept" and QM.GetQuestFullText then
        local ok, text = pcall(QM.GetQuestFullText, QM, questId)
        found.text = ok and Voice.Clean(text) or nil   -- (Clean is further down)
    end
    if now then
        self:Stop()
        return self:Start(found)
    end
    return self:Say(found)
end

function Voice:IsPlayingQuest(questId)
    if self.current and self.current.questId == questId then return true end
    for _, waiting in ipairs(self.queue) do
        if waiting.questId == questId then return true end
    end
    return false
end

-- The tracker's play button: the quest's text, or quiet while it reads
function Voice:ToggleQuest(questId)
    if not self:Ready() then return false end
    if self:IsPlayingQuest(questId) then
        self:Stop()
        return false
    end
    if self:PlayQuest(questId, "accept", nil, nil, true) then return true end
    Say(L["VOICE_NO_LINE"])
    return false
end

-- ============================================================================
-- The quest window (QuestMaster.lua calls these before the automation, which
-- may close the window at once)
-- ============================================================================

local function Giver()
    for _, unit in ipairs({"questnpc", "npc"}) do
        local guid = UnitGUID and UnitGUID(unit)
        if type(guid) == "string" and not Secret(guid) then
            local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
            if kind == "Creature" or kind == "Vehicle" or kind == "GameObject" then
                local sex = kind ~= "GameObject" and UnitSex and UnitSex(unit) or nil
                if Secret(sex) then sex = nil end
                return tonumber(id), (sex == 2 or sex == 3) and sex or nil
            end
        end
    end
    return nil
end

local function Readable(value)
    if Secret(value) or type(value) ~= "string" or value == "" then return nil end
    return value
end

-- 2.77.0: a text to read along: on one line, nil when there are no words
local function Clean(value)
    value = Readable(value)
    if not value then return nil end
    -- (the spaces named: %s may take bytes inside Chinese signs, by the locale)
    value = value:gsub("[ \t\r\n]+", " "):gsub("^ ", ""):gsub(" $", "")
    return value ~= "" and value or nil
end
Voice.Clean = Clean

-- The window's own text: the offer's story, or what the giver says at the hand-in
local function QuestWindowText(kind)
    local fn = kind == "complete" and GetRewardText or GetQuestText
    if type(fn) ~= "function" then return nil end
    local ok, text = pcall(fn)
    return ok and Clean(text) or nil
end

function Voice:OnQuestWindow(kind)
    local s = S()
    -- the gossip page this window came from is not read any more (OnGossip)
    self.gossipGen = (self.gossipGen or 0) + 1
    if not self:Enabled() then return end
    if kind == "complete" and s.readHandIn == false then return end
    if not self:Ready() then
        -- 2.55.0: nothing to read it with: the picture for the voices, once
        -- 2.96.0: beside QuestMaster's dialogue window when that shows the quest (the game's frame is tucked away)
        local beside = QuestFrame
        local Dialogue = QM.Dialogue
        if Dialogue and Dialogue:Enabled() and Dialogue.frame then beside = Dialogue.frame end
        if QM.ShowTip and beside and not self:OtherReader() then QM:ShowTip("voices", beside) end
        return
    end
    local questId = GetQuestID and GetQuestID()
    if Secret(questId) or type(questId) ~= "number" or questId <= 0 then return end
    -- the quest read from the NPC's list (ReadOffer) is this window's line now
    local lines = {self.current}
    for _, waiting in ipairs(self.queue) do lines[#lines + 1] = waiting end
    local text = QuestWindowText(kind)
    for _, entry in ipairs(lines) do
        if entry.fromList and entry.questId == questId and entry.kind == kind then
            entry.fromList, entry.closed = nil, nil
            entry.text = entry.text or text
        end
    end
    local npcId, npcSex = Giver()
    local extra = {speaker = Readable(UnitName and UnitName("questnpc")) or Readable(UnitName and UnitName("npc")),
        title = Readable(GetTitleText and GetTitleText()), fromWindow = true, text = text, npcId = npcId}
    -- The bar offers the line while the window is open, also with "start on its own" off
    self.window = self:Find(tostring(questId) .. "-" .. kind, npcId, npcSex) and
        {questId = questId, kind = kind, npcId = npcId, npcSex = npcSex, extra = extra} or nil
    if s.autoplay ~= false then
        self:PlayQuest(questId, kind, npcId, npcSex, false, extra)
    end
    self:RefreshBar()
end

function Voice:OnQuestDetail() self:OnQuestWindow("accept") end
function Voice:OnQuestComplete() self:OnQuestWindow("complete") end

-- The bar's play button: the open window's line, at once
function Voice:PlayWindow()
    local w = self.window
    if not w then return false end
    if w.gossip then
        local entry = {}
        for key, value in pairs(w.gossip) do entry[key] = value end
        entry.handle, entry.started = nil, nil
        self:Stop()
        return self:Start(entry)
    end
    local extra = {}
    for key, value in pairs(w.extra or {}) do extra[key] = value end
    return self:PlayQuest(w.questId, w.kind, w.npcId, w.npcSex, true, extra)
end

-- QUEST_ACCEPTED: an offer taken is read to its end
function Voice:OnQuestAccepted(questId)
    if type(questId) == "number" then self.accepted[questId] = true end
end

-- An offer read from its window, the window closed, the quest not taken
function Voice:Declined(entry)
    return entry.kind == "accept" and entry.fromWindow and entry.closed
        and not self.accepted[entry.questId]
        and not (QM.activeQuests and QM.activeQuests[entry.questId]) or false
end

-- A moment after a window closed: the offers not taken go quiet (taken ones
-- have had time for QUEST_ACCEPTED; the automation takes them at once)
function Voice:DropDeclined()
    if S().stopDeclined == false then return end
    local kept = {}
    for _, entry in ipairs(self.queue) do
        if not self:Declined(entry) then kept[#kept + 1] = entry end
    end
    self.queue = kept
    if self.current and self:Declined(self.current) then
        self:Skip()
    else
        self:Changed()
    end
end

function Voice:OnWindowClosed()
    self.window = nil
    -- a quest giver's greeting is read in the quest window (OnGossip)
    self.gossipGen = (self.gossipGen or 0) + 1
    self:DropWaitingTalk()
    local busy = self.current or #self.queue > 0
    if busy and S().keepPlaying == false then
        self:Stop()
        return
    end
    if busy then
        -- the lines from the windows open until now are from closed windows
        if self.current and self.current.fromWindow then self.current.closed = true end
        for _, entry in ipairs(self.queue) do
            if entry.fromWindow then entry.closed = true end
        end
        if S().stopDeclined ~= false then After(self.DECLINE_WAIT, function() self:DropDeclined() end) end
    end
    self:RefreshBar()
end

-- Whether a pack has the quest's text (the tracker's play button only then)
function Voice:HasLine(questId)
    return questId ~= nil and self:Find(tostring(questId) .. "-accept") ~= nil
end

-- ============================================================================
-- 2.50.0: what NPCs say when spoken to. The gossip window (GOSSIP_SHOW) and
-- a quest giver's greeting (QUEST_GREETING) are read from the pack
-- QuestMaster_Voices_Gossip. Its files are named for the line; the text on
-- screen says which (pack.texts, the client's language). Matched as Spoken
-- does (Spoken_Quests\DataModules.lua, MIT, Rusty Key): the text itself,
-- else the line sharing the most words with it - 0.7 of them at least, as a
-- reworded line scores 0.8 and another line of the same NPC under 0.6.
-- ============================================================================

Voice.GOSSIP_MATCH = 0.7
Voice.GOSSIP_DELAY = 0.1  -- the window's text settles a moment after it opens
-- Settings > General > Voice "NPC talk": every time, a quest giver's once
-- (Spoken's default: they are visited again and again), each once, never
Voice.GOSSIP_MODES = {"always", "questGivers", "once", "never"}
Voice.gossipGen = 0       -- one up per window; a read waiting for an older one is dropped
Voice.gossipWords = {}    -- "npc:68" -> the lines' words, made the first time it speaks

function Voice:GossipPack()
    local pack = QuestMasterVoicePacks and QuestMasterVoicePacks[self.GOSSIP_PACK]
    if type(pack) == "table" and type(pack.lengths) == "table" then return pack end
    return nil
end

function Voice:GossipMode()
    local mode = S().gossip
    for _, known in ipairs(self.GOSSIP_MODES) do
        if mode == known then return mode end
    end
    return "questGivers"
end

-- Who the window is: "npc" or "object", its ID, its sex (2 male, 3 female)
local function Speaker()
    local guid = UnitGUID and UnitGUID("npc")
    if type(guid) ~= "string" or Secret(guid) then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    if kind == "Creature" or kind == "Vehicle" then
        local sex = UnitSex and UnitSex("npc")
        if Secret(sex) then sex = nil end
        return "npc", tonumber(id), (sex == 2 or sex == 3) and sex or nil
    elseif kind == "GameObject" then
        return "object", tonumber(id), nil
    end
    return nil
end

-- The texts keep the server's tokens ($N, $C, $R, $g...;); filled in for
-- this player before they are compared (Spoken's Utils:FillPlayerTokens)
local function FillTokens(text)
    local name = UnitName and UnitName("player") or ""
    local class = UnitClass and UnitClass("player") or ""
    local race = UnitRace and UnitRace("player") or ""
    local female = UnitSex and UnitSex("player") == 3
    local lower = not (GetLocale and GetLocale() == "deDE")
    local function Cased(word, token) return (lower and (token == "c" or token == "r")) and word:lower() or word end
    text = text:gsub("%$[gG]([^:;]*):([^;]*);", function(male, fem)
        return ((female and fem or male):gsub("^%s+", ""):gsub("%s+$", ""))
    end)
    text = text:gsub("%$[bB]", "\n")
    text = text:gsub("%$[nN]", function() return name end)
    text = text:gsub("%$([cC])", function(token) return Cased(class, token) end)
    text = text:gsub("%$([rR])", function(token) return Cased(race, token) end)
    return text
end

-- Chinese and Korean: each pair of neighbouring characters is a word
local function CodePoint3(char)
    local a = char:byte(1)
    if #char == 3 and a >= 224 and a <= 239 then
        return (a - 224) * 4096 + (char:byte(2) - 128) * 64 + (char:byte(3) - 128)
    end
end
local function IsPaired(cp)
    return cp and ((cp >= 12352 and cp <= 12543) or (cp >= 13312 and cp <= 19903) or (cp >= 19968 and cp <= 40959)
        or (cp >= 63744 and cp <= 64255) or (cp >= 44032 and cp <= 55203))
end
local function IsWidePunctuation(cp)
    return cp and ((cp >= 8192 and cp <= 8303) or (cp >= 12288 and cp <= 12351) or (cp >= 65281 and cp <= 65295)
        or (cp >= 65306 and cp <= 65312) or (cp >= 65339 and cp <= 65344) or (cp >= 65371 and cp <= 65381))
end
local function CharacterPairs(text)
    local words, word, run = {}, "", {}
    local function EndWord()
        if word ~= "" then words[#words + 1] = word; word = "" end
    end
    local function EndRun()
        if #run == 1 then words[#words + 1] = run[1] end
        for i = 2, #run do words[#words + 1] = run[i - 1] .. run[i] end
        run = {}
    end
    for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local cp = CodePoint3(char)
        if IsPaired(cp) then
            EndWord()
            run[#run + 1] = char
        else
            EndRun()
            if char == " " or char == "\t" or char == "\n" or char == "\r" or IsWidePunctuation(cp) then
                EndWord()
            else
                word = word .. char
            end
        end
    end
    EndWord()
    EndRun()
    return words
end

-- A text's words as a set: lower case, ASCII punctuation as spaces (spelled
-- out: %p may take the bytes of other alphabets where the C library is not
-- in the "C" locale)
function Voice.Words(text)
    text = text:gsub("[A-Z]", string.lower):gsub("\226\128\153", "'"):gsub("\194\160", " "):gsub("\226\128\175", " ")
        :gsub("[!-/:-@%[-`{-~]", " ")
    local list
    if text:find("[\227-\239]") then
        list = CharacterPairs(text)
    else
        list = {}
        for word in text:gmatch("%S+") do list[#list + 1] = word end
    end
    local set, n = {}, 0
    for _, word in ipairs(list) do
        if not set[word] then set[word] = true; n = n + 1 end
    end
    return set, n
end

-- The words two texts share, of all the words either has (0..1)
function Voice.Likeness(a, na, b, nb)
    local shared = 0
    for word in pairs(a) do if b[word] then shared = shared + 1 end end
    local union = na + nb - shared
    return union > 0 and shared / union or 0
end

-- The file of the text a window shows: its exact text, else the closest
-- line; where the client's language has no texts for this NPC, its one line
function Voice:GossipFile(kind, id, text)
    local pack = self:GossipPack()
    if not (pack and kind and id) then return nil end
    local lines = pack.texts and pack.texts[kind] and pack.texts[kind][id]
    if lines then
        if not text then return nil end
        if lines[text] then return lines[text] end
        local key = kind .. ":" .. id
        local cached = self.gossipWords[key]
        if not cached then
            cached = {}
            for line, file in pairs(lines) do
                local set, n = Voice.Words(FillTokens(line))
                cached[#cached + 1] = {set = set, n = n, file = file}
            end
            self.gossipWords[key] = cached
        end
        local shown, ns = Voice.Words(text)
        local best, score = nil, -1
        for _, line in ipairs(cached) do
            local s = Voice.Likeness(shown, ns, line.set, line.n)
            if s > score then best, score = line.file, s end
        end
        return score >= self.GOSSIP_MATCH and best or nil
    end
    local only = pack.only and pack.only[kind]
    return only and only[id] or nil
end

-- Whether the pack has anything this NPC says
function Voice:HasGossip(kind, id)
    local pack = self:GossipPack()
    if not (pack and kind and id) then return false end
    return (pack.texts and pack.texts[kind] and pack.texts[kind][id]) ~= nil
        or (pack.only and pack.only[kind] and pack.only[kind][id]) ~= nil
end

-- The sound of a line: the NPC's voice as it is drawn, the line, a line
-- named "<line>-<voice>" also as the line, each with the same line recorded
-- under other names after it; the player's sex's version before the plain one
function Voice:FindGossip(file, npcId, npcSex)
    local pack = self:GossipPack()
    if not (pack and file) then return nil end
    local names = {}
    local bySex = npcId and npcSex and pack.sex and pack.sex[npcId] and pack.sex[npcId][npcSex]
    local own = bySex and bySex[file]
    if own and own ~= file then names[#names + 1] = own end
    names[#names + 1] = file
    local hash = file:match("^(" .. string.rep("%x", 32) .. ")%-")
    if hash then names[#names + 1] = hash end
    local all = {}
    for _, name in ipairs(names) do
        all[#all + 1] = name
        for _, alias in ipairs(pack.aliases and pack.aliases[name] or {}) do all[#all + 1] = alias end
    end
    local prefix = PlayerPrefix()
    for _, name in ipairs(all) do
        for _, f in ipairs(prefix and {prefix .. name, name} or {name}) do
            local length = pack.lengths[f]
            if length then
                return {path = "Interface\\AddOns\\" .. pack.name .. "\\sounds\\" .. f .. ".ogg",
                    length = tonumber(length) or 0, file = f, pack = pack.name}
            end
        end
    end
    return nil
end

-- The lines this character has heard, per NPC (for "once")
local function Heard()
    local char = QM.db and QM.db.char
    if not char then return {} end
    char.voiceHeard = char.voiceHeard or {}
    return char.voiceHeard
end

function Voice:MarkHeard(npcKey, line)
    if not (npcKey and line) then return end
    local heard = Heard()
    heard[npcKey] = heard[npcKey] or {}
    heard[npcKey][line] = true
end

function Voice:HasHeard(npcKey, line)
    local heard = npcKey and Heard()[npcKey]
    return type(heard) == "table" and heard[line] == true
end

local function OffersQuests(greeting)
    if greeting then return true end
    local active, available = 0, 0
    if C_GossipInfo and C_GossipInfo.GetNumActiveQuests then
        active = C_GossipInfo.GetNumActiveQuests() or 0
        available = C_GossipInfo.GetNumAvailableQuests and C_GossipInfo.GetNumAvailableQuests() or 0
    else
        active = GetNumGossipActiveQuests and GetNumGossipActiveQuests() or 0
        available = GetNumGossipAvailableQuests and GetNumGossipAvailableQuests() or 0
    end
    return active > 0 or available > 0
end

-- Whether a greeting reads itself. A page reached by picking one of the
-- NPC's options always does: "once" holds back the greeting it opens with.
function Voice:GossipWanted(npcKey, line, greeting, picked)
    local mode = self:GossipMode()
    if mode == "never" then return false end
    if picked or mode == "always" then return true end
    local heard = self:HasHeard(npcKey, line)
    if mode == "once" then return not heard end
    return not (heard and OffersQuests(greeting))
end

local function WindowText(greeting)
    if greeting then return Readable(GetGreetingText and GetGreetingText()) end
    local fn = GetGossipText or (C_GossipInfo and C_GossipInfo.GetText)
    return Readable(fn and fn())
end

-- GOSSIP_SHOW (greeting false) and QUEST_GREETING (true). The NPC's own
-- greeting starts as the window opens: where a line is coming the game's NPC
-- voices are muted at once, not mid-word. The line is read a moment later.
function Voice:OnGossip(greeting)
    self.gossipGen = (self.gossipGen or 0) + 1
    local picked = self.optionPicked
    self.optionPicked = nil
    if not self:Ready() then return end
    local kind, id, sex = Speaker()
    local talks = self:GossipMode() ~= "never" and self:HasGossip(kind, id)
    -- 2.52.0: a quest giver's list reads its first quest with a voice
    local offer = self:FirstOffer(greeting, kind, id, sex)
    if not (talks or offer) then return end
    if S().autoplay ~= false then
        local early = talks and self:GossipFile(kind, id, WindowText(greeting))
        if offer or (early and self:GossipWanted(kind .. ":" .. id, early, greeting, picked)) then
            self:MuteNpcVoices(true)
        end
    end
    local gen = self.gossipGen
    local function Read()
        if self.gossipGen ~= gen then
            if not self.current then self:MuteNpcVoices(false) end
            return
        end
        if talks then self:ReadGossip(kind, id, sex, greeting, picked) end
        if offer then self:ReadOffer(offer) end
        if not self.current then self:MuteNpcVoices(false) end
        self:RefreshBar()
    end
    if C_Timer and C_Timer.After then After(self.GOSSIP_DELAY, Read) else Read() end
end

function Voice:OnGossipShow() self:OnGossip(false) end
function Voice:OnQuestGreeting() self:OnGossip(true) end

function Voice:ReadGossip(kind, id, sex, greeting, picked)
    local line = self:GossipFile(kind, id, WindowText(greeting))
    local found = line and self:FindGossip(line, kind == "npc" and id or nil, sex)
    if found then
        found.kind, found.line, found.npcKey = "gossip", line, kind .. ":" .. id
        found.npcId = kind == "npc" and tonumber(id) or nil   -- (3.17.0: for the portrait)
        found.speaker = Readable(UnitName and UnitName("npc"))
        found.title = L["VOICE_GOSSIP_LINE"]
        found.text = Clean(WindowText(greeting))
        -- the bar offers it while the window is open, also with "start on its own" off
        self.window = {gossip = found}
        if S().autoplay ~= false and self:GossipWanted(found.npcKey, line, greeting, picked) then
            self:Say(found)
        end
    end
end

-- 2.52.0: the quests a quest giver's list offers, in its order:
-- {questId, title}. The gossip list names them; the quest greeting has their
-- titles only, looked up among the quests the NPC starts (QM.DB).
local function Starts(kind, id)
    local DB = QM.DB
    if not (DB and id) then return nil end
    local data, keys
    if kind == "npc" then data, keys = DB.npcData, DB.npcKeys
    elseif kind == "object" then data, keys = DB.objectData, DB.objectKeys end
    local entry = data and keys and keys.questStarts and data[id]
    local starts = entry and entry[keys.questStarts]
    return type(starts) == "table" and starts or nil
end

local function ByTitle(kind, id, title)
    local OL, DB = QM.OfferLearning, QM.DB
    local norm = OL and OL.Norm and OL.Norm(title)
    if not (norm and OL.TitlesOf and DB and DB.questData) then return nil end
    for _, questId in ipairs(Starts(kind, id) or {}) do
        local data = DB.questData[questId]
        if data then
            local ok, names = pcall(OL.TitlesOf, DB, questId, data)
            for _, name in ipairs(ok and names or {}) do
                if name == norm then return questId end
            end
        end
    end
    return nil
end

function Voice:Offers(greeting, kind, id)
    local list = {}
    if greeting then
        if not (GetNumAvailableQuests and GetAvailableTitle) then return list end
        local ok, n = pcall(GetNumAvailableQuests)
        for i = 1, (ok and type(n) == "number") and n or 0 do
            local okTitle, title = pcall(GetAvailableTitle, i)
            title = okTitle and Readable(title) or nil
            local questId = title and ByTitle(kind, id, title)
            if questId then list[#list + 1] = {questId = questId, title = title} end
        end
    elseif C_GossipInfo and C_GossipInfo.GetAvailableQuests then
        local ok, quests = pcall(C_GossipInfo.GetAvailableQuests)
        for _, quest in ipairs(ok and type(quests) == "table" and quests or {}) do
            local questId = type(quest) == "table" and quest.questID
            if type(questId) == "number" and not Secret(questId) and questId > 0 then
                list[#list + 1] = {questId = questId, title = Readable(quest.title)}
            end
        end
    end
    return list
end

-- The first offer not taken yet that a pack has a voice for (the giver's
-- own as in the quest window, so that window finds the same line)
function Voice:FirstOffer(greeting, kind, id, sex)
    if S().readOnTalk == false or not id then return nil end
    for _, offer in ipairs(self:Offers(greeting, kind, id)) do
        if not (QM.activeQuests and QM.activeQuests[offer.questId])
            and self:Find(tostring(offer.questId) .. "-accept", id, sex) then
            offer.npcId, offer.npcSex = id, sex
            offer.speaker = Readable(UnitName and UnitName("npc"))
            return offer
        end
    end
    return nil
end

-- The offer read: after the NPC's greeting, giving way to anything after it
function Voice:ReadOffer(offer)
    local found = self:Find(tostring(offer.questId) .. "-accept", offer.npcId, offer.npcSex)
    if not found then return end
    local extra = {speaker = offer.speaker, title = offer.title, fromWindow = true, fromList = true, npcId = offer.npcId}
    found.questId, found.kind = offer.questId, "accept"
    for key, value in pairs(extra) do found[key] = value end
    -- the bar offers it while the list is open, also with "start on its own" off
    if not self.window then
        self.window = {questId = offer.questId, kind = "accept", npcId = offer.npcId, npcSex = offer.npcSex,
            extra = extra, fromList = true}
    end
    if S().autoplay ~= false then self:Say(found, true) end
end

-- GOSSIP_CLOSED: a line speaking goes on, as the quest lines do (Settings
-- "Keep reading"); one waiting is not read any more
function Voice:OnGossipClosed()
    self.gossipGen = (self.gossipGen or 0) + 1
    self.optionPicked = nil
    if self.window and (self.window.gossip or self.window.fromList) then self.window = nil end
    self:DropWaitingTalk()
    if IsTalk(self.current) and S().keepPlaying == false then
        self:Skip()
        return
    end
    -- a quest read from the list, the list gone without it taken: quiet in a
    -- moment (its own window opening keeps it, OnQuestWindow)
    if self.current and self.current.fromList then
        self.current.closed = true
        if S().stopDeclined ~= false then After(self.DECLINE_WAIT, function() self:DropDeclined() end) end
    end
    if not self.current then self:MuteNpcVoices(false) end
    self:Changed()
end

-- One of the NPC's options picked: the page it opens reads itself
function Voice:OnOptionPicked()
    self.optionPicked = true
end

function Voice:HookGossipOptions()
    if self.hooked or not hooksecurefunc then return end
    self.hooked = true
    local function Picked() Voice:OnOptionPicked() end
    if C_GossipInfo and C_GossipInfo.SelectOption then pcall(hooksecurefunc, C_GossipInfo, "SelectOption", Picked) end
    if SelectGossipOption then pcall(hooksecurefunc, "SelectGossipOption", Picked) end
end

function Voice:SetGossipMode(mode)
    S().gossip = mode
    if mode ~= "never" and not self:GossipPack() and self:Enabled() then
        self.loadTried = nil
        self:LoadPacks()
    end
    if mode == "never" then
        self:EndTalk()
        if not self.current then self:QuietGame(false) end
        if self.window and self.window.gossip then self.window = nil end
        self:Changed()
    end
end

-- ============================================================================
-- The bar: who speaks, which quest, how far; play or stop, skip, again.
-- Shown while a line speaks and while a quest window with a voice is open
-- (Settings > General > Voice "Show the bar"); dragged where it is wanted
-- unless the windows are locked.
-- ============================================================================

local BAR_W, BAR_H = 300, 44
local bar

-- ----------------------------------------------------------------------------
-- 2.77.0: reading along. The text in pages of a few sentences, small, under
-- the head of the bar; the page the voice is at, by how far the line is (a
-- page's share of the line is its share of the text).
-- ----------------------------------------------------------------------------

local TEXT_SIZE, TEXT_TOP, TEXT_FOOT, TEXT_LINE = 10, 40, 12, 12
-- How much a page holds: a Latin letter is 1, a Chinese or Korean sign 2
-- (about twice as wide); four short lines of the bar
local PAGE_UNITS, PAGE_SENTENCES, LINE_UNITS, MAX_LINES = 190, 3, 52, 5
local UTF8_CHAR = "[%z\1-\127\194-\244][\128-\191]*"

local function Units(text)
    local n = 0
    for char in text:gmatch(UTF8_CHAR) do n = n + ((char:byte(1) or 0) >= 224 and 2 or 1) end
    return n
end
Voice.Units = Units

-- The text's sentences, in order; joined with spaces they give the text back
local function Sentences(text)
    -- (signs of more than one byte each on their own: in a [set] their bytes
    -- would match inside other letters)
    local marked = text:gsub("([%.!%?]+[\"'%)%]]*) ", "%1\0"):gsub("(\226\128\166) ", "%1\0")
    marked = marked:gsub("(\227\128\130)", "%1\0"):gsub("(\239\188\129)", "%1\0"):gsub("(\239\188\159)", "%1\0")
    local list = {}
    for piece in marked:gmatch("[^%z]+") do
        piece = piece:gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")
        if piece ~= "" then list[#list + 1] = piece end
    end
    return list
end

-- A sentence longer than a page: between words, else (no spaces) between signs
local function Cut(sentence, into)
    local part = ""
    local function Close() if part ~= "" then into[#into + 1] = part end part = "" end
    for word in sentence:gmatch("[^ \t\r\n]+") do
        if Units(word) > PAGE_UNITS then
            Close()
            for char in word:gmatch(UTF8_CHAR) do
                if Units(part .. char) > PAGE_UNITS then Close() end
                part = part .. char
            end
        else
            local longer = part == "" and word or (part .. " " .. word)
            if Units(longer) > PAGE_UNITS then
                Close()
                part = word
            else
                part = longer
            end
        end
    end
    Close()
end

-- The pages: whole sentences, at most PAGE_SENTENCES and PAGE_UNITS each
function Voice.Pages(text)
    local pages, page, count = {}, "", 0
    local function Close()
        if page ~= "" then pages[#pages + 1] = page end
        page, count = "", 0
    end
    for _, sentence in ipairs(Sentences(text or "")) do
        local parts = {}
        if Units(sentence) > PAGE_UNITS then Cut(sentence, parts) else parts[1] = sentence end
        for _, part in ipairs(parts) do
            local joined = page == "" and part or (page .. " " .. part)
            if count >= PAGE_SENTENCES or Units(joined) > PAGE_UNITS then
                Close()
                joined = part
            end
            page, count = joined, count + 1
        end
    end
    Close()
    return pages
end

-- Which page at this share of the line (0..1)
function Voice.PageAt(pages, share)
    local total = 0
    for _, page in ipairs(pages) do total = total + Units(page) end
    if total <= 0 then return 1 end
    local at, sum = (share or 0) * total, 0
    for i, page in ipairs(pages) do
        sum = sum + Units(page)
        if at < sum then return i end
    end
    return #pages
end

-- ----------------------------------------------------------------------------
-- 3.0.0: subtitles - the words already spoken in full ink, the rest paler.
-- Where the line knows when each word starts (the bosses' stories: entry.times,
-- "0 .64 .84 ..."), word by word; else by how far the line is, as the pages.
-- ----------------------------------------------------------------------------

-- A page's words, each with whether a space goes before it; a long run of
-- Chinese or Korean signs (no spaces) one sign at a time
function Voice.Tokens(page)
    local list = {}
    -- (spaces as the rest of the bar counts them: %s would also take a byte of a UTF-8 sign)
    for space, word in tostring(page or ""):gmatch("([ \t\r\n]*)([^ \t\r\n]+)") do
        if Units(word) > 12 and word:find("[\227-\237]") then
            local first = true
            for char in word:gmatch(UTF8_CHAR) do
                list[#list + 1] = {text = char, space = first and space ~= "" and #list > 0}
                first = false
            end
        else
            list[#list + 1] = {text = word, space = #list > 0}
        end
    end
    return list
end

local function Join(tokens, from, to)
    local out = {}
    for i = from, to do
        local t = tokens[i]
        if t then out[#out + 1] = ((i > from and t.space) and " " or "") .. t.text end
    end
    return table.concat(out)
end

-- How many words are spoken at this second of a line with word times, or nil without
function Voice.WordsSpoken(entry, elapsed)
    if type(entry) ~= "table" or type(entry.times) ~= "string" or entry.times == "" then return nil end
    local list = entry.timeList
    if not list then
        list = {}
        for t in entry.times:gmatch("[%d%.]+") do list[#list + 1] = tonumber(t) or 0 end
        entry.timeList = list
    end
    local n = 0
    for i, t in ipairs(list) do
        if t <= (elapsed or 0) then n = i else break end
    end
    return n
end

-- The page with the k-th word (1 for none), and how many of that page's words are spoken
function Voice.PageOfWord(pageTokens, k)
    local before = 0
    for i, tokens in ipairs(pageTokens) do
        if k <= before + #tokens then return i, math.max(0, k - before) end
        before = before + #tokens
    end
    local last = #pageTokens
    return math.max(1, last), last > 0 and #pageTokens[last] or 0
end

-- The words of a page spoken at this share of the whole text (units, as Voice.PageAt counts)
function Voice.SpokenInPage(pages, pageTokens, page, share)
    local total, before = 0, 0
    for i, p in ipairs(pages) do
        local u = Units(p)
        total = total + u
        if i < page then before = before + u end
    end
    local at = (share or 0) * total - before
    local n, sum = 0, 0
    for i, t in ipairs(pageTokens[page] or {}) do
        sum = sum + Units(t.text) + ((i > 1 and t.space) and 1 or 0)
        if sum <= at then n = i else break end
    end
    return n
end

-- The page's text with the spoken words in full ink and the rest paler
function Voice.Highlight(tokens, spoken, said, coming)
    if not tokens or #tokens == 0 then return "" end
    spoken = math.max(0, math.min(#tokens, spoken or 0))
    local out = ""
    if spoken > 0 then out = "|cFF" .. said .. Join(tokens, 1, spoken) .. "|r" end
    if spoken < #tokens then
        local rest = Join(tokens, spoken + 1, #tokens)
        if spoken > 0 and tokens[spoken + 1].space then rest = " " .. rest end
        out = out .. "|cFF" .. coming .. rest .. "|r"
    end
    return out
end

local function Icon(name) return QM.UI and QM.UI.Icon and QM.UI.Icon(name) or nil end
local function Now() return GetTime and GetTime() or 0 end

function Voice:BarWanted()
    if S().showBar == false then return false end
    -- 2.90.0: a place's story (Modules\Places.lua) has its own switch, not the quest voices'
    if self.current and self.current.kind == "place" then return true end
    -- 2.91.0: and a book's (Modules\Readables.lua)
    if self.current and self.current.kind == "readable" then return true end
    -- 2.92.0: and a boss's story (Modules\Bosses.lua)
    if self.current and self.current.kind == "boss" then return true end
    if not self:Enabled() or self:OtherReader() then return false end
    return self.current ~= nil or self.window ~= nil
end

function Voice:PlaceBar()
    if not bar then return end
    local pos = S().bar
    bar:ClearAllPoints()
    if type(pos) == "table" and pos.point then
        bar:SetPoint(pos.point, UIParent, pos.point, pos.x or 0, pos.y or 0)
    else
        bar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 230)
    end
end

local function BarButton(parent, icon, fallback, title, onClick)
    local UI = QM.UI
    local b
    if UI and UI.HeaderButton then
        b = UI.HeaderButton(parent, icon or fallback, title, nil, onClick)
    else
        b = CreateFrame("Button", nil, parent)
        b:SetSize(18, 18)
        b.tex = b:CreateTexture(nil, "ARTWORK")
        b.tex:SetAllPoints()
        b.tex:SetTexture(icon or fallback)
        b:SetScript("OnClick", onClick)
    end
    return b
end

local PLAY_ART, STOP_ART = "Interface\\AddOns\\QuestMaster\\Media\\Icons\\play", "Interface\\AddOns\\QuestMaster\\Media\\Icons\\stop"

local function BuildBar()
    if bar then return bar end
    if not (CreateFrame and UIParent) then return nil end
    bar = CreateFrame("Frame", "QuestMasterVoiceBar", UIParent)
    bar:SetSize(BAR_W, BAR_H)
    bar:SetFrameStrata("MEDIUM")
    bar:SetClampedToScreen(true)
    bar:SetMovable(true)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function(self)
        if QM.db and QM.db.profile and QM.db.profile.lockFrames then return end
        self:StartMoving()
    end)
    bar:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(self) end
        local point, _, _, x, y = self:GetPoint(1)
        S().bar = {point = point, x = x, y = y}
    end)
    bar:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(L["VOICE_CARD"], 1, 0.82, 0.27)
        GameTooltip:AddLine(L["VOICE_BAR_HINT"], 0.8, 0.82, 0.86, true)
        GameTooltip:Show()
    end)
    bar:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local UI = QM.UI
    if UI and UI.NineSlice and UI.Icon then
        local r, g, b = 0.035, 0.038, 0.048
        if QM.SkinColor then r, g, b = QM:SkinColor("bgDarkest") end
        bar.surface = UI.NineSlice(bar, UI.Icon("card"), 8, nil, nil, "BACKGROUND", 0)
        bar.surface:SetColor(r, g, b, 0.92)
        bar.outline = UI.NineSlice(bar, UI.Icon("border"), 8, nil, nil, "BORDER", 0)
        bar.outline:SetColor(Themed(0.95, 0.78, 0.25, 0.45))
    end

    -- the head: who speaks, which quest, the buttons - where they always were;
    -- the text to read along goes under it (2.77.0)
    UI.GuildCase(bar, 10)
    bar.head = CreateFrame("Frame", nil, bar)
    bar.head:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
    bar.head:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
    bar.head:SetHeight(BAR_H)

    bar.icon = bar:CreateTexture(nil, "ARTWORK")
    bar.icon:SetSize(20, 20)
    bar.icon:SetPoint("LEFT", bar.head, "LEFT", 9, 1)
    bar.icon:SetTexture(Icon("type_talk"))
    if Icon("type_talk") then bar.icon:SetVertexColor(Themed(0.95, 0.78, 0.25)) end
    -- 3.13.0: the speaker's face in its place while it is the one you talk to (the idea is Spoken's)
    bar.face = bar:CreateTexture(nil, "ARTWORK", nil, 1)
    bar.face:SetSize(24, 24)
    bar.face:SetPoint("CENTER", bar.icon, "CENTER")
    bar.face:Hide()
    -- 3.17.0 (user_4pkxjvgli68nh2y0: "get the portraits of the NPCs speaking ... I like to look at the NPC when
    -- they speak"): the speaker's face in a frame over the bar's left end.
    -- 3.17.1 (BearKlon82, user_avy21sv1l0h67zb1: the client crashed at quest givers, with the voice on): the 3D
    -- model is gone. A shown model draws a 3D scene every frame, and WoW Forever's client has hung on that
    -- (Spoken, MIT, says so in its own code and never shows one); SetUnit on an NPC's model was the riskier
    -- still. The face is the game's flat portrait of the unit (SetPortraitTexture), as the small one since 3.13.0.
    local portrait = CreateFrame("Frame", nil, bar)
    portrait:SetSize(Voice.PORTRAIT, Voice.PORTRAIT)
    portrait:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 10, -10)
    -- 3.18.0: round, as Spoken draws its faces - a gold ring, the dark under it, the face in it
    portrait.ring = portrait:CreateTexture(nil, "BACKGROUND", nil, 0)
    portrait.ring:SetAllPoints()
    portrait.ring:SetColorTexture(Themed(0.95, 0.78, 0.25, 0.9))
    portrait.bg = portrait:CreateTexture(nil, "BACKGROUND", nil, 1)
    portrait.bg:SetPoint("TOPLEFT", 2, -2)
    portrait.bg:SetPoint("BOTTOMRIGHT", -2, 2)
    portrait.bg:SetColorTexture(0.035, 0.038, 0.048, 0.96)
    portrait.flat = portrait:CreateTexture(nil, "ARTWORK")
    portrait.flat:SetPoint("TOPLEFT", 3, -3)
    portrait.flat:SetPoint("BOTTOMRIGHT", -3, 3)
    for _, t in ipairs({portrait.ring, portrait.bg, portrait.flat}) do
        if t.SetMask then pcall(t.SetMask, t, Voice.ROUND_MASK) end
    end
    portrait.mount = portrait:CreateTexture(nil, "OVERLAY")
    portrait.mount:SetPoint("TOPLEFT", -5, 5)
    portrait.mount:SetPoint("BOTTOMRIGHT", 5, -5)
    UI.SetArt(portrait.mount, "guild_portrait")
    portrait:Hide()
    bar.portrait = portrait

    bar.again = BarButton(bar, Icon("undo"), Icon("rebuild"), L["VOICE_REPLAY"],
        function() Voice:Replay() end)
    bar.again:SetPoint("RIGHT", bar.head, "RIGHT", -6, 1)
    bar.skip = BarButton(bar, Icon("skip"), PLAY_ART, L["VOICE_SKIP"], function() Voice:Skip() end)
    bar.skip:SetPoint("RIGHT", bar.again, "LEFT", -2, 0)
    bar.main = BarButton(bar, PLAY_ART, PLAY_ART, L["VOICE_PLAY_STOP"], function() Voice:BarMain() end)
    bar.main:SetPoint("RIGHT", bar.skip, "LEFT", -2, 0)

    bar.name = bar:CreateFontString(nil, "OVERLAY")
    bar.name:SetFont(QM:GetFont(), 11, "")
    bar.name:SetPoint("TOPLEFT", bar.icon, "TOPRIGHT", 8, 3)
    bar.name:SetPoint("RIGHT", bar.main, "LEFT", -6, 0)
    bar.name:SetJustifyH("LEFT")
    bar.name:SetWordWrap(false)
    bar.name:SetTextColor(Themed(1, 0.82, 0.27))

    bar.title = bar:CreateFontString(nil, "OVERLAY")
    bar.title:SetFont(QM:GetFont(), 9, "")
    bar.title:SetPoint("TOPLEFT", bar.name, "BOTTOMLEFT", 0, -3)
    bar.title:SetPoint("RIGHT", bar.main, "LEFT", -6, 0)
    bar.title:SetJustifyH("LEFT")
    bar.title:SetWordWrap(false)
    bar.title:SetTextColor(0.8, 0.82, 0.86)

    bar.text = bar:CreateFontString(nil, "OVERLAY")
    bar.text:SetFont(QM:GetFont(), TEXT_SIZE, "")
    bar.text:SetPoint("TOPLEFT", bar, "TOPLEFT", 12, -TEXT_TOP)
    bar.text:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -12, -TEXT_TOP)
    bar.text:SetJustifyH("LEFT")
    bar.text:SetJustifyV("TOP")
    bar.text:SetWordWrap(true)
    if bar.text.SetMaxLines then pcall(bar.text.SetMaxLines, bar.text, MAX_LINES) end
    bar.text:SetTextColor(0.88, 0.86, 0.80)
    bar.text:Hide()
    -- (2.79.5, GingerZ: a first line without a text left this unset - an error every tick)
    bar.pages = {}

    -- how far the line is: a thin line along the foot
    bar.track = bar:CreateTexture(nil, "ARTWORK")
    bar.track:SetColorTexture(1, 1, 1, 0.1)
    bar.track:SetHeight(2)
    bar.track:SetPoint("BOTTOMLEFT", 10, 5)
    bar.track:SetPoint("BOTTOMRIGHT", -10, 5)
    bar.fill = bar:CreateTexture(nil, "OVERLAY")
    bar.fill:SetColorTexture(Themed(0.95, 0.78, 0.25, 0.85))
    bar.fill:SetHeight(2)
    bar.fill:SetPoint("BOTTOMLEFT", bar.track, "BOTTOMLEFT", 0, 0)
    bar.fill:SetWidth(1)

    local wait = 0
    bar:SetScript("OnUpdate", function(_, elapsed)
        wait = wait - (elapsed or 0)
        if wait > 0 then return end
        wait = 0.1
        Voice:PaintProgress()
        Voice:PaintText()
    end)
    bar:Hide()
    Voice:PlaceBar()
    return bar
end
Voice.BuildBar = BuildBar

-- The bar's first button: stop what speaks, else the open window's line,
-- else the last line again
function Voice:BarMain()
    if self.current then
        self:Stop()
    elseif not self:PlayWindow() then
        self:Replay()
    end
end

-- The share of the line spoken, 0..1
function Voice:Progress()
    local entry = self.current
    if not (entry and entry.started and (entry.length or 0) > 0) then return 0 end
    return math.max(0, math.min(1, (Now() - entry.started) / entry.length))
end

function Voice:PaintProgress()
    if not (bar and bar.track and bar.fill) then return end
    local width = (bar.track.GetWidth and bar.track:GetWidth()) or (BAR_W - 20)
    if not width or width <= 0 then width = BAR_W - 20 end
    local share = self:Progress()
    local pixels = math.max(1, math.floor(width * share + 0.5))
    if pixels ~= bar.fillPixels then
        bar.fillPixels = pixels
        bar.fill:SetWidth(pixels)
    end
    if (share > 0) ~= bar.fill:IsShown() then bar.fill:SetShown(share > 0) end
end

-- The line the bar is about: the one speaking, else the open window's
function Voice:BarEntry()
    return self.current or (self.window and (self.window.gossip or self.window.extra)) or {}
end

function Voice:TextWanted()
    return S().showText ~= false
end

-- A page's height on the bar: as the game sets it, else by its length
local function PageHeight(page)
    bar.text:SetText(page)
    local h = bar.text.GetStringHeight and bar.text:GetStringHeight()
    if type(h) == "number" and h > 0 then return math.min(h, MAX_LINES * TEXT_LINE) end
    return math.min(MAX_LINES, math.ceil(Units(page) / LINE_UNITS)) * TEXT_LINE
end

-- The text under the head: laid out once per line (the bar as high as its
-- longest page, so it does not jump page by page), the page turned as the voice goes
function Voice:PaintText()
    if not (bar and bar.text) then return end
    local text = self:TextWanted() and self:BarEntry().text or nil
    if text ~= bar.textOf then
        bar.textOf = text
        bar.pages = text and Voice.Pages(text) or {}
        bar.tokens = {}
        for i, page in ipairs(bar.pages) do bar.tokens[i] = Voice.Tokens(page) end
        bar.page, bar.shownText = nil, nil
        if #bar.pages > 0 then
            local highest = 0
            for _, page in ipairs(bar.pages) do highest = math.max(highest, PageHeight(page)) end
            bar.text:SetHeight(highest)
            bar:SetHeight(TEXT_TOP + highest + TEXT_FOOT)
            bar.text:Show()
        else
            bar.text:SetText("")
            bar.text:Hide()
            bar:SetHeight(BAR_H)
        end
    end
    if not bar.pages or #bar.pages == 0 then return end
    local speaking = self.current and self.current.text == text
    local at, spoken = 1, nil
    if speaking then
        local entry = self.current
        local words = Voice.WordsSpoken(entry, entry.started and (Now() - entry.started) or 0)
        if words then
            -- 3.0.0: the word the voice is at, from its time
            at, spoken = Voice.PageOfWord(bar.tokens or {}, words)
        else
            at = Voice.PageAt(bar.pages, self:Progress())
            spoken = Voice.SpokenInPage(bar.pages, bar.tokens or {}, at, self:Progress())
        end
    end
    -- the words spoken in full ink, the rest paler (Settings > Voice "Follow the words")
    local shown
    if spoken and S().followWords ~= false and bar.tokens and bar.tokens[at] then
        local ink = self:BarInk()
        shown = Voice.Highlight(bar.tokens[at], spoken, ink.said, ink.coming)
    else
        shown = bar.pages[at]
    end
    if at ~= bar.page or shown ~= bar.shownText then
        bar.page, bar.shownText = at, shown
        bar.text:SetText(shown)
    end
end

-- ----------------------------------------------------------------------------
-- 3.0.0: the bar in the story windows' look - on parchment (the dialogue
-- window's "Parchment scroll", the default), or the dark card
-- ----------------------------------------------------------------------------

-- 3.9.0: the dialogue window's look again (the player's wish: as before) - the parchment
-- slip by default, the dark bar with the dark card
local function Scroll()
    -- 3.15.0: the bar's own look when chosen (a player: the parchment is hard to read on an OLED screen)
    local look = S().barLook
    if look == "dark" then return false end
    if look == "scroll" then return true end
    local D = QM.Dialogue
    return D and D.IsScroll and D.IsScroll() or false
end

Voice.INK = {
    scroll = {name = {0.45, 0.11, 0.04}, title = {0.32, 0.21, 0.10}, text = {0.20, 0.12, 0.05},
        said = "331F0D", coming = "8C7860", track = {0.30, 0.20, 0.10, 0.25}, fill = {0.55, 0.12, 0.05, 0.9},
        icon = {0.45, 0.11, 0.04}},
    dark = {said = "E6E2D6", coming = "807C74"},
}

function Voice:BarInk()
    return self.INK[Scroll() and "scroll" or "dark"]
end

function Voice:StyleBar()
    if not bar then return false end
    local scroll = Scroll()
    local classic = QM.UI.IsAstral()
    if bar.styledScroll == scroll and bar.styledClassic == classic then return false end
    bar.styledClassic = classic
    bar.styledScroll = scroll
    local ART = QM.Dialogue and QM.Dialogue.ART
    if scroll and ART and not rawget(bar, "parchment") then
        -- the book page: worn all round, so it reads as a slip of parchment
        bar.parchment = bar:CreateTexture(nil, "BACKGROUND", nil, -1)
        bar.parchment:SetTexture(ART .. "page")
        bar.parchment:SetAllPoints()
    end
    local function Shown(part, on) if part then if on then part:Show() else part:Hide() end end end
    Shown(rawget(bar, "parchment"), scroll)
    Shown(bar.qmCase, not scroll)
    Shown(rawget(bar, "surface"), not scroll)
    Shown(rawget(bar, "outline"), not scroll)
    local ink = self.INK.scroll
    if scroll then
        bar.name:SetTextColor(ink.name[1], ink.name[2], ink.name[3])
        bar.title:SetTextColor(ink.title[1], ink.title[2], ink.title[3])
        bar.text:SetTextColor(ink.text[1], ink.text[2], ink.text[3])
        bar.track:SetColorTexture(ink.track[1], ink.track[2], ink.track[3], ink.track[4])
        bar.fill:SetColorTexture(ink.fill[1], ink.fill[2], ink.fill[3], ink.fill[4])
        if Icon("type_talk") then bar.icon:SetVertexColor(ink.icon[1], ink.icon[2], ink.icon[3]) end
    else
        bar.name:SetTextColor(Themed(1, 0.82, 0.27))
        bar.title:SetTextColor(0.8, 0.82, 0.86)
        bar.text:SetTextColor(0.88, 0.86, 0.80)
        bar.track:SetColorTexture(1, 1, 1, 0.1)
        bar.fill:SetColorTexture(Themed(0.95, 0.78, 0.25, 0.85))
        if Icon("type_talk") then bar.icon:SetVertexColor(Themed(0.95, 0.78, 0.25)) end
    end
    bar.icon:SetTexture(Icon("guild_voice") or Icon("type_talk"))
    if classic then
        bar.icon:SetVertexColor(1, 1, 1)
        bar.fill:SetTexture(Icon("xp_fill"))
        if scroll then bar.fill:SetVertexColor(0.65, 0.25, 0.10)
        else bar.fill:SetVertexColor(1, 0.77, 0.32) end
    else
        bar.fill:SetVertexColor(1, 1, 1)
    end
    bar.shownText = nil   -- the words again in the look's ink
    return true
end

-- 3.13.0: the speaker's face (the one talked to, while they are), else the speech symbol. Kept for
-- the line it was made for when the talk's window closes.
Voice.PORTRAIT = 64
Voice.ROUND_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- 3.18.0 (the author, after Spoken: its faces are the game's still pictures, also when a line is heard again): a
-- creature's look from its number alone. A DressUpModel nobody sees - no parent, never shown, so no 3D scene is
-- drawn - is given the creature and asked which appearance it has; the still is drawn from that
-- (SetPortraitTextureFromCreatureDisplayID). A creature the client does not know yet answers after a moment
-- (asked again while the line is on the bar, DISPLAY_WAIT seconds at most); the answer is kept for the session.
Voice.displays = {}
Voice.DISPLAY_WAIT = 5
function Voice:CreatureDisplay(npcId)
    if type(npcId) ~= "number" then return nil end
    local known = self.displays[npcId]
    if known then return known end
    if not SetPortraitTextureFromCreatureDisplayID then return nil end
    local probe = self.probe
    if probe == nil then
        local ok, model = pcall(CreateFrame, "DressUpModel")
        probe = (ok and model and model.SetCreature and model.GetDisplayInfo) and model or false
        if probe then probe:Hide() end
        self.probe = probe
    end
    if not probe then return nil end
    local now = GetTime and GetTime() or 0
    if probe.creature ~= npcId then
        -- what it held before is no answer for this one
        local okBefore, before = pcall(probe.GetDisplayInfo, probe)
        probe.before = okBefore and before or nil
        if probe.ClearModel then pcall(probe.ClearModel, probe) end
        if not pcall(probe.SetCreature, probe, npcId) then return nil end
        probe.creature, probe.since = npcId, now
        return nil
    end
    if now - (probe.since or now) > self.DISPLAY_WAIT then return nil end
    local ok, display = pcall(probe.GetDisplayInfo, probe)
    if not ok or Secret(display) or type(display) ~= "number" or display <= 0 then return nil end
    if display == probe.before and now - (probe.since or now) < 1 then return nil end
    self.displays[npcId] = display
    return display
end

-- Still waiting for a creature's look: the bar asks again in a moment while the line is on it
function Voice:WaitForFace(entry)
    local probe = self.probe
    if not (probe and entry and entry.npcId and probe.creature == entry.npcId) then return end
    local now = GetTime and GetTime() or 0
    if now - (probe.since or now) > self.DISPLAY_WAIT or self.faceWaiting then return end
    if not (C_Timer and C_Timer.After) then return end
    self.faceWaiting = true
    C_Timer.After(0.25, function()
        Voice.faceWaiting = nil
        if Voice:BarEntry() == entry then Voice:RefreshBar() end
    end)
end

-- 3.17.0: the big portrait for this line, from the unit while the window is open (the one talked to, when
-- it is the speaker); kept for its line when the window closes. true when a portrait is shown.
-- 3.17.1: the flat picture only - never a 3D model (see the bar's frame above).
function Voice:PaintPortrait(entry, unit)
    local p = bar and bar.portrait
    if not p then return false end
    if S().portrait == false then p:Hide(); p.entry = nil; return false end
    if not (unit and SetPortraitTexture) then
        if p.entry == entry and p.entry ~= nil then return true end
        -- 3.18.0: no one to look at (the window closed, a line heard again): the creature's still from its number
        local display = entry and self.CreatureDisplay and self:CreatureDisplay(entry.npcId)
        if display then
            SetPortraitTextureFromCreatureDisplayID(p.flat, display)
            p.flat:Show()
            p.entry = entry
            p:Show()
            return true
        end
        if self.WaitForFace then self:WaitForFace(entry) end
        p:Hide(); p.entry = nil
        return false
    end
    if p.entry == entry and p:IsShown() then return true end
    SetPortraitTexture(p.flat, unit)
    p.flat:Show()
    p.entry = entry
    p:Show()
    return true
end

function Voice:PaintFace(entry)
    if not (bar and bar.face) then return false end
    local speaker = entry and entry.speaker
    local unit
    for _, u in ipairs({"npc", "questnpc"}) do
        local exists = UnitExists and UnitExists(u)
        local name = exists and UnitName and UnitName(u)
        if name and not Secret(name) and speaker and name == speaker then unit = u break end
    end
    if unit and SetPortraitTexture then
        SetPortraitTexture(bar.face, unit)
        bar.faceFor = entry
    elseif bar.faceFor ~= entry then
        bar.faceFor = nil
    end
    -- 3.17.0: the big portrait takes the small face's place, when there is one to show
    local big = self:PaintPortrait(entry, unit)
    local face = bar.faceFor ~= nil and not big
    bar.face:SetShown(face)
    bar.icon:SetShown(not face)
    return face or big
end

function Voice:RefreshBar()
    if not self:BarWanted() then
        if bar then bar:Hide() end
        return
    end
    if not BuildBar() then return end
    self:StyleBar()
    local entry = self:BarEntry()
    bar.name:SetText(entry.speaker or L["VOICE_CARD"])
    pcall(self.PaintFace, self, entry)
    local title = entry.title or ""
    if #self.queue > 0 then title = title .. "  " .. string.format(L["VOICE_WAITING"], #self.queue) end
    bar.title:SetText(title)
    if bar.main.tex then bar.main.tex:SetTexture(self.current and STOP_ART or PLAY_ART) end
    if #self.queue > 0 then bar.skip:Show() else bar.skip:Hide() end
    if self.last then bar.again:Show() else bar.again:Hide() end
    local changed = not bar:IsShown() or bar.shownEntry ~= entry
    bar.shownEntry = entry
    bar:Show()
    if changed then QM.UI.GuildFlash(bar, bar.icon) end
    self:PaintProgress()
    self:PaintText()
end

-- ============================================================================
-- Login, logout, the settings and /qm voice
-- ============================================================================

function Voice:Initialize()
    -- the music the last session left turned down
    self:QuietGame(false)
    -- the packs there for the first time: where it is switched off, once
    local s = S()
    if s.enabled ~= true and not s.chosen and not s.told and not self:OtherReader() and self:PackInstalled() then
        s.told = true
        Say(L["VOICE_SWITCHED_ON"])
    end
    if self:Enabled() and not self:OtherReader() then self:LoadPacks() end
    self:HookGossipOptions()
end

function Voice:OnLogout()
    self:QuietGame(false)
end

function Voice:SetEnabled(on)
    S().enabled = on and true or false
    S().chosen = true
    if on then
        self.loadTried = nil
        self:LoadPacks()
    else
        self:Stop()
    end
end

-- One line for the settings card: what the player has
function Voice:StatusText()
    local other = self:OtherReader()
    if other then return string.format(L["VOICE_STATUS_OTHER"], other) end
    if not self:Enabled() then return L["VOICE_STATUS_OFF"] end
    self:LoadPacks()
    local packs = self:Packs()
    if #packs == 0 then return L["VOICE_STATUS_NO_PACKS"] end
    local names = {}
    for _, pack in ipairs(packs) do names[#names + 1] = pack.group or pack.name end
    return string.format(L["VOICE_STATUS_READY"], self:LineCount(), table.concat(names, ", "))
end

-- A line from the quests in the log, else any the packs have
function Voice:Test()
    if not self:Ready() then
        Say(self:StatusText())
        return false
    end
    for id in pairs(QM.activeQuests or {}) do
        if self:PlayQuest(id, "accept", nil, nil, true) then return true end
    end
    for _, pack in ipairs(self:Packs()) do
        for file, length in pairs(pack.lengths) do
            self:Stop()
            return self:Start({path = "Interface\\AddOns\\" .. pack.name .. "\\sounds\\" .. file .. ".ogg",
                length = tonumber(length) or 0, file = file, pack = pack.name})
        end
    end
    return false
end

-- Settings > General > Voice "Check": what is there, line by line
function Voice:Report()
    self:LoadPacks()
    Say(self:StatusText())
    for _, name in ipairs(self.PACKS) do
        local pack = QuestMasterVoicePacks and QuestMasterVoicePacks[name]
        local n = 0
        if pack and pack.lengths then for _ in pairs(pack.lengths) do n = n + 1 end end
        Say(string.format("%s: %s%s", name, tostring(self.state[name] or "-"),
            pack and string.format(" (%d, %s)", n, tostring(pack.source or pack.version or "")) or ""))
    end
    -- 2.93.0: the packs of stories (they load themselves when wanted)
    local function Has(module)
        local ok, on = pcall(function() return module and module:Installed() end)
        return L[(ok and on) and "VOICE_REPORT_PACK_ON" or "VOICE_REPORT_PACK_OFF"]
    end
    Say(string.format(L["VOICE_REPORT_STORIES"], Has(QM.Places), Has(QM.Readables), Has(QM.Bosses)))
    local channel = S().channel or "Master"
    local function CVar(name) return GetCVar and tostring(GetCVar(name)) or "?" end
    Say(string.format(L["VOICE_REPORT_SOUND"], channel, CVar("Sound_EnableAllSound"), CVar("Sound_MasterVolume"),
        CVar("Sound_" .. (channel == "Master" and "Master" or channel) .. "Volume")))
end

function Voice:Command(word)
    word = tostring(word or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if word == "stop" then self:Stop()
    elseif word == "skip" then self:Skip()
    elseif word == "replay" or word == "again" then
        if not self:Replay() then Say(L["VOICE_NOTHING"]) end
    elseif word == "test" then self:Test()
    elseif word == "on" or word == "off" then
        self:SetEnabled(word == "on")
        Say(L["VOICE_ENABLE"] .. ": " .. (word == "on" and L["ENABLED"] or L["DISABLED"]))
    elseif word == "" or word == "status" or word == "check" then self:Report()
    else
        Say("/qm voice [on | off | stop | skip | replay | test | check]")
    end
end
