--[[
    QuestMaster Dialogue (2.96.0)
    -----------------------------
    QuestMaster's own window for talking to NPCs: the gossip, a quest giver's
    greeting, a quest offered, a quest's progress and its hand-in - one calm
    window in QuestMaster's look instead of the game's two frames.

    The idea of a dialogue window like this comes from DialogueUI (Raenore,
    Peterodox, all rights reserved). None of its code, art, sounds or fonts is
    used, and its code was not read: this is written from what such a window is
    for, on QuestMaster's own parts.

    What it adds over the game's frames, from what QuestMaster already knows:
      - the text appears as it is read (typewriter; Space shows it at once)
      - every choice has a number: 1-9 picks it; Space does the main thing
        (accept, continue, hand in - or the first choice), Escape the other
        (decline, goodbye), Tab goes through the rewards to choose
      - quests in a list: the quest's own symbol, its level in the difficulty
        colour, the WoW Forever mark, and "Route" on the one the route wants
      - rewards: the one that sells for the most (RewardHint), an item that is
        an upgrade by the gear weights (Gear) with its gain
      - the quest's voice: play and stop in the header (Voice)

    How the game's frames are kept: they still open - the game ends the talk
    when they close - but are made invisible and too small to click (scale and
    alpha, put back the moment this window is off or cannot show a page). If
    anything here fails, the game's frame is put back for that talk.

    Not in a fight's way: keys are only taken out of combat (taking them is
    blocked in combat), and in combat every key goes on to the game.

    Settings > Appearance > Dialogue window (off until switched on).

    3.2.0 - a controller: A takes the choice under the cursor (else the main
    thing), B ends the talk, X the voice, Y the next reward; the d-pad moves
    the cursor over the choices or the rewards and turns a book's pages, the
    shoulders scroll. Through OnGamePadButtonDown (a controller's buttons never
    reach OnKeyDown): a button used is not passed on, every other one is, and
    in a fight none is taken.

    2.98.0 - the parchment scroll: QuestMaster's own painted art (Media\Dialogue)
    as the default look, the dark card as the other; and books, letters, notes
    and plaques in the window too (ITEM_TEXT_READY): page by page, Space turns,
    Backspace goes back, the book's voice (Readables) in the header.

    2.97.0 - the scene, each off until chosen: the rest of the screen fades
    while the talk lasts (UIParent's alpha; the window is not its child and
    has its own tooltip), the camera comes closer to the character and goes
    back when it ends. Only out of combat; a fight brings the screen back at
    once, and so does every way a talk can end.
]]

local addonName, QM = ...
local L = QM.L

local D = {}
QM.Dialogue = D

D.WIDTH = 440
D.HEIGHT = 540
D.TYPE_SPEED = 90          -- characters a second
D.TYPE_FADE = 24           -- characters the gradient is wide
D.MAX_OPTIONS = 12

-- In instances the newest clients hand some values out as "secret"
local function Secret(value) return issecretvalue ~= nil and issecretvalue(value) == true end
local function Readable(value) if Secret(value) then return nil end return value end

local function Settings()
    local p = QM.db and QM.db.profile
    return p and p.dialogue or {}
end

function D:Enabled()
    return Settings().enabled == true
end

-- Every answer passed on (GetItemInfo's price is the 11th), nothing when it failed
local function Pass(ok, ...)
    if not ok then return nil end
    return ...
end
local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    return Pass(pcall(fn, ...))
end

local function G(name) return _G[name] end

-- ============================================================================
-- What the game says: one page at a time
-- ============================================================================
-- A page: {kind, npc, title, text, objectives, options, rewards, required,
-- money, completable, questId}. kind: gossip, greeting, detail, progress,
-- complete. Read with the game's own functions; nothing is changed here.

local function NpcName(unit)
    return Readable(Call(G("UnitName"), unit)) or Readable(Call(G("UnitName"), "npc"))
end

-- The difficulty colour of a level, as the game draws it
function D.LevelColor(level)
    if type(level) ~= "number" or level <= 0 then return 0.75, 0.75, 0.75 end
    local c = Call(G("GetQuestDifficultyColor"), level)
    if type(c) == "table" and c.r then return c.r, c.g, c.b end
    return 1, 0.82, 0
end

local function RouteQuest()
    local Engine = QM.Routes and QM.Routes.Engine
    local step = Engine and Engine.CurrentStep and Call(Engine.CurrentStep, Engine)
    return type(step) == "table" and step.questId or nil
end

-- One quest in a list: the symbol for what it is
function D.QuestSymbol(entry)
    if entry.kind == "active" then
        return entry.complete and "gossip_complete" or "gossip_incomplete"
    end
    if entry.repeatable then return "gossip_repeatable_available" end
    return "gossip_available"
end

function D:ReadGossip()
    local page = {kind = "gossip", npc = NpcName("npc"), options = {}}
    local C = C_GossipInfo
    if not (C and C.GetText) then return nil end
    page.text = Readable(Call(C.GetText)) or ""
    local route = RouteQuest()
    for _, q in ipairs(Call(C.GetActiveQuests) or {}) do
        page.options[#page.options + 1] = {kind = "active", label = q.title, level = q.questLevel,
            questId = q.questID, complete = q.isComplete == true or q.isComplete == 1, route = route ~= nil and q.questID == route,
            select = function() Call(C.SelectActiveQuest, q.questID) end}
    end
    for _, q in ipairs(Call(C.GetAvailableQuests) or {}) do
        page.options[#page.options + 1] = {kind = "available", label = q.title, level = q.questLevel,
            questId = q.questID, trivial = q.isTrivial == true, repeatable = q.repeatable == true or q.frequency == 1
            or q.frequency == 2, route = route ~= nil and q.questID == route,
            select = function() Call(C.SelectAvailableQuest, q.questID) end}
    end
    -- the gossip options, as Modules\NPCAutomation.lua reads them on every client
    local NPC = QM.NPC
    local list = NPC and NPC.GossipOptions and Call(NPC.GossipOptions, NPC) or {}
    for _, option in ipairs(list) do
        page.options[#page.options + 1] = {kind = "option", label = option.name, icon = option.icon,
            select = function() if NPC.SelectOption then NPC:SelectOption(option) end end}
    end
    for _, o in ipairs(page.options) do o.label = Readable(o.label) or "?" end
    return page
end

function D:ReadGreeting()
    if not G("GetNumAvailableQuests") then return nil end
    local page = {kind = "greeting", npc = NpcName("questnpc"), options = {},
        text = Readable(Call(G("GetGreetingText"))) or ""}
    local route = RouteQuest()
    for i = 1, Call(G("GetNumActiveQuests")) or 0 do
        local title, complete = Call(G("GetActiveTitle"), i)
        -- (3.12.1: the older clients answer 1 for a quest to hand in, not true - every one showed as open)
        if complete == nil and G("IsActiveQuestComplete") then complete = Call(G("IsActiveQuestComplete"), i) end
        page.options[#page.options + 1] = {kind = "active", label = Readable(title) or "?", complete = complete == true or complete == 1,
            level = Call(G("GetActiveLevel"), i), select = function() Call(G("SelectActiveQuest"), i) end}
    end
    for i = 1, Call(G("GetNumAvailableQuests")) or 0 do
        local trivial = Call(G("IsAvailableQuestTrivial"), i)
        page.options[#page.options + 1] = {kind = "available", label = Readable(Call(G("GetAvailableTitle"), i)) or "?",
            level = Call(G("GetAvailableLevel"), i), trivial = trivial == true,
            select = function() Call(G("SelectAvailableQuest"), i) end}
    end
    for _, o in ipairs(page.options) do
        if route and o.questId == route then o.route = true end
    end
    return page
end

-- The rewards of the quest shown: to choose from, given anyway, money, experience
function D:ReadRewards()
    local rewards = {choices = {}, items = {}}
    local function Item(kind, i)
        local name, texture, count, quality, usable = Call(G("GetQuestItemInfo"), kind, i)
        local link = Call(G("GetQuestItemLink"), kind, i)
        return {kind = kind, index = i, name = Readable(name) or "?", texture = texture, count = count or 1,
            quality = quality, usable = usable ~= false, link = link}
    end
    for i = 1, Call(G("GetNumQuestChoices")) or 0 do rewards.choices[i] = Item("choice", i) end
    for i = 1, Call(G("GetNumQuestRewards")) or 0 do rewards.items[i] = Item("reward", i) end
    rewards.money = Call(G("GetRewardMoney")) or 0
    rewards.xp = Call(G("GetRewardXP")) or 0

    -- the reward that sells for the most (Modules\RewardHint.lua)
    local Hint = QM.RewardHint
    if #rewards.choices > 1 and Hint and Hint.PickBest then
        local prices = {}
        for i, item in ipairs(rewards.choices) do
            local price = item.link and select(11, Call(G("GetItemInfo"), item.link))
            prices[i] = type(price) == "number" and price * (item.count or 1) or nil
        end
        rewards.best = Hint.PickBest(prices, #rewards.choices)
    end
    -- an upgrade by the gear weights (Modules\Gear.lua)
    local Gear = QM.Gear
    if Gear and Gear.Compare and Gear.IsUpgrade then
        for _, list in ipairs({rewards.choices, rewards.items}) do
            for _, item in ipairs(list) do
                if item.link then
                    local result = Call(Gear.Compare, Gear, item.link)
                    if result and Gear.IsUpgrade(result) then
                        item.upgrade = Gear.Percent and Gear.Percent(result) or 0
                    end
                end
            end
        end
    end
    return rewards
end

local function QuestId()
    local id = Call(G("GetQuestID"))
    return type(id) == "number" and id > 0 and id or nil
end

function D:ReadDetail()
    if not G("GetTitleText") then return nil end
    return {kind = "detail", npc = NpcName("questnpc"), questId = QuestId(),
        title = Readable(Call(G("GetTitleText"))) or "", text = Readable(Call(G("GetQuestText"))) or "",
        objectives = Readable(Call(G("GetObjectiveText"))) or "", rewards = self:ReadRewards()}
end

function D:ReadProgress()
    if not G("GetTitleText") then return nil end
    local page = {kind = "progress", npc = NpcName("questnpc"), questId = QuestId(),
        title = Readable(Call(G("GetTitleText"))) or "", text = Readable(Call(G("GetProgressText"))) or "",
        completable = Call(G("IsQuestCompletable")) == true, required = {},
        money = Call(G("GetQuestMoneyToGet")) or 0}
    for i = 1, Call(G("GetNumQuestItems")) or 0 do
        local name, texture, count = Call(G("GetQuestItemInfo"), "required", i)
        page.required[i] = {kind = "required", index = i, name = Readable(name) or "?", texture = texture, count = count or 1,
            link = Call(G("GetQuestItemLink"), "required", i)}
    end
    return page
end

function D:ReadComplete()
    if not G("GetTitleText") then return nil end
    return {kind = "complete", npc = NpcName("questnpc"), questId = QuestId(),
        title = Readable(Call(G("GetTitleText"))) or "", text = Readable(Call(G("GetRewardText"))) or "",
        rewards = self:ReadRewards()}
end

-- ------------------------------------------------------------------------
-- 2.98.0: books, letters, notes and plaques (ITEM_TEXT_READY)
-- ------------------------------------------------------------------------

-- A book's text as words: some pages are a small web page (<HTML><BODY><P>...),
-- which a plain text line cannot draw; paragraphs become line breaks
function D.PlainBookText(text)
    if type(text) ~= "string" then return "" end
    if not text:find("<%s*[Hh][Tt][Mm][Ll]") and not text:find("<%s*[Pp][%s>]") then return text end
    text = text:gsub("<%s*[Bb][Rr]%s*/?%s*>", "\n")
    text = text:gsub("<%s*/%s*[Pp]%s*>", "\n\n"):gsub("<%s*/%s*[Hh]%d%s*>", "\n\n")
    text = text:gsub("<[^>]*>", "")
    text = text:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", "\""):gsub("&amp;", "&")
    text = text:gsub("[ \t]+\n", "\n"):gsub("\n\n\n+", "\n\n")
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

function D:ReadBook()
    if not G("ItemTextGetText") then return nil end
    local number = tonumber(Call(G("ItemTextGetPage"))) or 1
    local page = {kind = "book", npc = Readable(Call(G("ItemTextGetItem"))) or "",
        text = self.PlainBookText(Readable(Call(G("ItemTextGetText"))) or ""),
        number = number, hasNext = Call(G("ItemTextHasNextPage")) == true, hasPrev = number > 1}
    local from = Readable(Call(G("ItemTextGetCreator")))
    if type(from) == "string" and from ~= "" then
        page.title = string.format(L["DIALOGUE_LETTER_FROM"], from)
        page.letter = true
    else
        page.title = string.format(L["DIALOGUE_PAGE"], number)
    end
    return page
end

-- ============================================================================
-- What the keys and buttons do
-- ============================================================================

-- The reward chosen on a hand-in: what was clicked, or the only one
function D:Choice(page)
    local count = page and page.rewards and #page.rewards.choices or 0
    if count == 0 then return 0 end
    if count == 1 then return 1 end
    return self.choice
end

-- The main thing of a page: its words and whether it can be done now
function D:Primary(page)
    if not page then return nil end
    if page.kind == "detail" then return L["DIALOGUE_ACCEPT"], true end
    if page.kind == "progress" then return L["DIALOGUE_CONTINUE"], page.completable end
    if page.kind == "complete" then return L["DIALOGUE_COMPLETE"], self:Choice(page) ~= nil end
    if page.kind == "book" then return page.hasNext and L["DIALOGUE_NEXT_PAGE"] or L["DIALOGUE_CLOSE"], true end
    -- 3.1.0: a story from the compendium - hear it again
    if page.kind == "story" then return L["COMPENDIUM_PLAY"], page.play ~= nil end
    if page.options and page.options[1] then return nil, true end
    return nil, false
end

function D:Secondary(page)
    if not page then return nil end
    if page.kind == "detail" then return L["DIALOGUE_DECLINE"] end
    if page.kind == "story" then return L["DIALOGUE_CLOSE"] end
    -- a book: a page back when there is one (Escape still closes it); on a one-page book the
    -- main button closes it already
    if page.kind == "book" then
        if page.hasPrev then return L["DIALOGUE_PREV_PAGE"] end
        return page.hasNext and L["DIALOGUE_CLOSE"] or nil
    end
    return L["DIALOGUE_GOODBYE"]
end

-- A book: back a page
function D:PreviousPage()
    local page = self.page
    if not (page and page.kind == "book" and page.hasPrev) then return false end
    Call(G("ItemTextPrevPage"))
    return true
end

function D:DoPrimary()
    local page = self.page
    if not page then return false end
    if page.kind == "detail" then
        Call(G("AcceptQuest"))
    elseif page.kind == "progress" then
        if not page.completable then return false end
        Call(G("CompleteQuest"))
    elseif page.kind == "complete" then
        local choice = self:Choice(page)
        if not choice then
            self:AskForChoice()
            return false
        end
        Call(G("GetQuestReward"), choice)
    elseif page.kind == "story" then
        if page.play then pcall(page.play) end
        return true
    elseif page.kind == "book" then
        if page.hasNext then
            Call(G("ItemTextNextPage"))
        else
            Call(G("CloseItemText"))
            self:Close()
        end
    elseif page.options and page.options[1] then
        page.options[1].select()
    else
        return false
    end
    return true
end

-- The talk ends here: decline, goodbye, close the book (Escape, the cross, a right click)
function D:Leave()
    local page = self.page
    if not page then return false end
    if page.preview or page.kind == "story" then
        -- a preview or a story from the compendium: nothing of the game to end
        self.page = nil
        if self.frame then self.frame:Hide() end
        return true
    end
    if page.kind == "detail" then
        Call(G("DeclineQuest"))
    elseif page.kind == "gossip" then
        if C_GossipInfo and C_GossipInfo.CloseGossip then Call(C_GossipInfo.CloseGossip) else Call(G("CloseGossip")) end
    elseif page.kind == "book" then
        Call(G("CloseItemText"))
    else
        Call(G("CloseQuest"))
    end
    self:Close()
    return true
end

-- The other button: a book's page back, else the talk ends
function D:DoSecondary()
    local page = self.page
    if page and page.kind == "book" and page.hasPrev and not page.preview then return self:PreviousPage() end
    return self:Leave()
end

function D:DoOption(n)
    local page = self.page
    if not page then return false end
    if page.kind == "complete" and page.rewards and #page.rewards.choices > 1 then
        if page.rewards.choices[n] then self:Choose(n) return true end
        return false
    end
    local option = page.options and page.options[n]
    if not option then return false end
    option.select()
    return true
end

function D:Choose(n)
    self.choice = n
    if self.frame and self.frame:IsShown() then self:Render(self.page, true) end
end

-- Tab: the next reward to choose
function D:NextChoice()
    local page = self.page
    local count = page and page.rewards and #page.rewards.choices or 0
    if count < 2 then return false end
    self:Choose(((self.choice or 0) % count) + 1)
    return true
end

-- 3.2.0: is a controller in use (Modules\Gamepad.lua)
function D:PadOn()
    local Pad = QM.Gamepad
    if not (Pad and Pad.IsOn) then return false end
    local ok, on = pcall(Pad.IsOn)
    return ok and on == true
end

-- The cursor over a page's choices (a gossip, a greeting) - 1..n, or nil
function D:MoveCursor(step)
    local page = self.page
    if not page then return false end
    if page.kind == "complete" and page.rewards and #page.rewards.choices > 1 then
        return step > 0 and self:NextChoice() or self:PrevChoice()
    end
    local count = math.min(#(page.options or {}), self.MAX_OPTIONS)
    if count == 0 then return self:ScrollBy(step * 60) end
    local at = (self.cursor or 0) + step
    if at < 1 then at = count elseif at > count then at = 1 end
    self.cursor = at
    if self.frame and self.frame:IsShown() then self:Render(page, true) end
    return true
end

-- The page's words up or down
function D:ScrollBy(pixels)
    local f = self.frame
    if not (f and f.scroll) then return false end
    local max = math.max(0, (f.body:GetHeight() or 0) - (f.scroll:GetHeight() or 0))
    f.scroll:SetVerticalScroll(math.max(0, math.min(max, (f.scroll:GetVerticalScroll() or 0) + pixels)))
    return true
end

-- Shift-Tab, the d-pad left: the reward before
function D:PrevChoice()
    local page = self.page
    local count = page and page.rewards and #page.rewards.choices or 0
    if count < 2 then return false end
    local at = (self.choice or 1) - 1
    if at < 1 then at = count end
    self:Choose(at)
    return true
end

-- What a controller's button does here; true when it was used
function D:Pad(button)
    local page = self.page
    if not (page and Settings().pad ~= false) then return false end
    if button == "PAD1" then
        if self.typing then self:FinishTyping() return true end
        local option = self.cursor and page.options and page.options[self.cursor]
        if option then option.select() return true end
        return self:DoPrimary() or true
    elseif button == "PAD2" then
        return self:Leave()
    elseif button == "PAD3" then
        if self.frame and self.frame.voice and self.frame.voice:IsShown() then self:ToggleVoice() return true end
        return false
    elseif button == "PAD4" then
        return self:NextChoice()
    elseif button == "PADDDOWN" then
        return self:MoveCursor(1)
    elseif button == "PADDUP" then
        return self:MoveCursor(-1)
    elseif button == "PADDRIGHT" then
        if page.kind == "book" then
            if page.hasNext then Call(G("ItemTextNextPage")) return true end
            return false
        end
        return self:NextChoice()
    elseif button == "PADDLEFT" then
        if page.kind == "book" then return self:PreviousPage() end
        return self:PrevChoice()
    elseif button == "PADRSHOULDER" then
        return self:ScrollBy(80)
    elseif button == "PADLSHOULDER" then
        return self:ScrollBy(-80)
    end
    return false
end

-- What a key does here; true when it was used (the game does not get it then)
function D:Key(key)
    if not (self.page and Settings().keys ~= false) then return false end
    if key == "SPACE" then
        if self.typing then self:FinishTyping() return true end
        return self:DoPrimary() or true
    elseif key == "ESCAPE" then
        return self:Leave()
    elseif key == "BACKSPACE" then
        return self:PreviousPage()
    elseif key == "TAB" then
        return self:NextChoice()
    end
    local n = tonumber(key)
    if n and n >= 1 and n <= 9 then return self:DoOption(n) end
    return false
end

-- ============================================================================
-- The game's frames: there, but not seen
-- ============================================================================

D.tucked = {}
local TUCK_SCALE = 0.01

function D:Tuck(frame)
    if not (frame and frame.SetScale) or self.tucked[frame] then return end
    self.tucked[frame] = {scale = frame:GetScale(), alpha = frame:GetAlpha()}
    frame:SetScale(TUCK_SCALE)
    frame:SetAlpha(0)
end

function D:Untuck(frame)
    local saved = frame and self.tucked[frame]
    if not saved then return end
    self.tucked[frame] = nil
    pcall(frame.SetScale, frame, saved.scale or 1)
    pcall(frame.SetAlpha, frame, saved.alpha or 1)
end

function D:UntuckAll()
    for frame in pairs(self.tucked) do self:Untuck(frame) end
end

local function GameFrame(kind)
    if kind == "gossip" then return G("GossipFrame") end
    if kind == "book" then return G("ItemTextFrame") end
    return G("QuestFrame")
end

-- ============================================================================
-- The window
-- ============================================================================

local function UIkit() return QM.UI end
local function Icon(name) return UIkit() and UIkit().Icon and UIkit().Icon(name) or nil end
local function Accent()
    if UIkit() and UIkit().Accent then return UIkit().Accent() end
    return 0.95, 0.78, 0.25
end
local function Font() return QM.GetFont and QM:GetFont() or "Fonts\\FRIZQT__.TTF" end

local function Text(parent, size, r, g, b, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFont(Font(), size, "")
    fs:SetTextColor(r or 1, g or 1, b or 1)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    if fs.SetWordWrap then fs:SetWordWrap(true) end
    return fs
end

local function Place(f)
    f:ClearAllPoints()
    local s = Settings()
    if type(s.point) == "table" and s.point[1] then
        f:SetPoint(s.point[1], UIParent, s.point[2] or s.point[1], s.point[3] or 0, s.point[4] or 0)
        return
    end
    local side = s.side or "right"
    if side == "left" then
        f:SetPoint("LEFT", UIParent, "LEFT", 80, 20)
    elseif side == "center" then
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    else
        f:SetPoint("RIGHT", UIParent, "RIGHT", -80, 20)
    end
end

-- ------------------------------------------------------------------------
-- 2.98.0: two looks - the parchment scroll (the default) and the dark card
-- ------------------------------------------------------------------------
-- The scroll's art is QuestMaster's own (Media\Dialogue, painted for it in
-- 2026): three parts that fit together (the parchment is x 64-952 of 1024 in
-- each), a book page, buttons, slots, the quest symbols. The dark card is the
-- window of 2.96.0, in QuestMaster's colours.

local ART = "Interface\\AddOns\\" .. addonName .. "\\Media\\Dialogue\\"
D.ART = ART

-- 3.5.0: the one look of every window (Settings > Appearance > Design, Modules\Design.lua): a light
-- design is the parchment scroll, the dark look and the dark designs the card. (Without the design
-- module, the window's own setting of 2.98.0.)
function D:Look()
    return D.IsScroll() and "scroll" or "dark"
end

-- The card's surface: the dark design's own colour, else the skin's
function D.Surface()
    local Design = QM.Design
    if Design and Design.Surface then return Design:Surface() end
    if QM.SkinColor then return QM:SkinColor("bgDarkest") end
    return 0.035, 0.038, 0.048
end

D.LOOKS = {
    scroll = {
        width = 460, height = 600,
        ink = {0.20, 0.12, 0.05}, head = {0.45, 0.11, 0.04}, soft = {0.30, 0.21, 0.12},
        name = {1, 0.88, 0.62}, sub = {0.32, 0.21, 0.10}, key = {0.45, 0.32, 0.18},
        trivial = {0.50, 0.44, 0.38}, button = {1, 0.92, 0.76}, note = {0.62, 0.10, 0.04},
        money = {0.32, 0.20, 0.04}, tag = {0.12, 0.42, 0.10}, upgrade = {0.10, 0.45, 0.08},
        levelDim = 0.6,                         -- the difficulty colours, darker on parchment
        left = 48, right = 52, top = 162, bottom = 104, buttonY = 46, buttonW = 168, buttonH = 42,
    },
    dark = {
        width = 440, height = 540,
        ink = {0.93, 0.92, 0.88}, soft = {0.85, 0.85, 0.82}, sub = {0.72, 0.73, 0.78}, key = {0.55, 0.56, 0.6},
        trivial = {0.6, 0.6, 0.6}, button = {0.92, 0.92, 0.94}, note = {1, 0.82, 0}, money = {1, 0.9, 0.6},
        tag = {0.55, 0.85, 0.55}, upgrade = {0.4, 0.95, 0.4},
        levelDim = 1,
        left = 18, right = 24, top = 82, bottom = 58, buttonY = 16, buttonW = 170, buttonH = 30,
    },
}

local function LookOf() return D.LOOKS[D:Look()] end
-- a colour of the look; the accent where the look has none of its own
local function Paint(c) if c then return c[1], c[2], c[3] end return Accent() end

-- A quest's symbol in a list: the scroll's painted ones, else QuestMaster's icons
local SCROLL_SYMBOL = {gossip_available = "quest_new", gossip_complete = "quest_done",
    gossip_incomplete = "quest_open", gossip_repeatable_available = "quest_repeat"}
function D:SymbolArt(option)
    local name = D.QuestSymbol(option)
    if QM.UI.IsAstral() then
        if name == "gossip_complete" then return Icon("atlas_ask") end
        if name == "gossip_available" then return Icon("atlas_bang") end
        if name == "gossip_repeatable_available" then return Icon("atlas_daily") end
    end
    if self:Look() == "scroll" and SCROLL_SYMBOL[name] then return ART .. SCROLL_SYMBOL[name] end
    return Icon(name)
end

-- A button of the scroll: red leather with a bronze rim
local function ArtButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetNormalTexture(ART .. "button")
    b:SetPushedTexture(ART .. "button_hover")
    b:SetHighlightTexture(ART .. "button_hover")
    b:SetDisabledTexture(ART .. "button_disabled")
    local words = b:CreateFontString(nil, "OVERLAY")
    words:SetFont(Font(), 12, "")
    words:SetTextColor(Paint(D.LOOKS.scroll.button))
    words:SetPoint("CENTER", 0, 1)
    b:SetFontString(words)
    if b.SetPushedTextOffset then b:SetPushedTextOffset(1, -1) end
    b:HookScript("OnDisable", function() words:SetAlpha(0.5) end)
    b:HookScript("OnEnable", function() words:SetAlpha(1) end)
    return b
end
-- 2.99.0: the same buttons on the other story windows (Modules\Places.lua)
D.ArtButton = ArtButton

-- 3.9.0: the design's light look (the parchment design): every story window on parchment then
function D.DesignLight()
    local Design = QM.Design
    if Design and Design.IsLight then return Design:IsLight() end
    return false
end

-- 2.99.0: the look every story window follows (the places beside the map too). 3.9.0: the
-- scroll by default again (the player's wish: it is the nicer one while questing) - on the
-- parchment design always, else unless the dark card is chosen (Settings > Appearance)
function D.IsScroll()
    if D.DesignLight() then return true end
    local d = QM.db and QM.db.profile and QM.db.profile.dialogue
    return not (d and d.style == "dark")
end

function D:MakeFrame()
    if self.frame or not CreateFrame then return self.frame end
    local UI = UIkit()
    -- 2.97.0: not a child of UIParent, so it stays when the rest of the screen fades (D:HideScreen);
    -- its scale follows UIParent's by hand (D:Render)
    local f = CreateFrame("Frame", "QuestMasterDialogue", nil)
    f:SetSize(self.WIDTH, self.HEIGHT)
    -- its own tooltip: the game's lives under UIParent and fades with it
    f.tip = CreateFrame("GameTooltip", "QuestMasterDialogueTooltip", f, "GameTooltipTemplate")
    if f.tip.SetFrameStrata then f.tip:SetFrameStrata("TOOLTIP") end
    -- 3.14.1: HIGH again - in 3.12.1's MEDIUM the action bars beside it lay over its rewards, and a
    -- click on a reward used the action button under it (a player: "keeps clicking through and
    -- choosing a bag item"). Tooltips are TOOLTIP, above it either way; the game's own stay seen
    -- over the faded screen (D:KeepTooltips).
    f:SetFrameStrata("HIGH")
    f:SetFrameLevel(50)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(s) s:StartMoving() end)
    f:SetScript("OnDragStop", function(s)
        s:StopMovingOrSizing()
        if QM.NotUserPlaced then QM.NotUserPlaced(s) end
        local p, _, rp, x, y = s:GetPoint(1)
        local set = QM.db and QM.db.profile and QM.db.profile.dialogue
        if set and p then set.point = {p, rp, x, y} end
    end)
    -- a right click closes, as the talk ends
    f:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then D:Leave() end end)

    -- The dark card (2.96.0)
    local r, g, b = D.Surface()
    f.dark = {}
    if UI and UI.NineSlice and Icon("card") then
        f.surface = UI.NineSlice(f, Icon("card"), 12, nil, nil, "BACKGROUND", 0)
        f.surface:SetColor(r, g, b, 0.97)
        if UI.WindowSurface then UI.WindowSurface(f.surface, r, g, b, 0.97, nil, "card") end
        f.outline = UI.NineSlice(f, Icon("border"), 12, nil, nil, "BORDER", 0)
        f.outline:SetColor(1, 1, 1, QM.SkinOutline and QM:SkinOutline(0.12) or 0.12)
        f.dark[#f.dark + 1] = f.outline
    else
        f.surface = f:CreateTexture(nil, "BACKGROUND")
        f.surface:SetAllPoints()
        f.surface:SetColorTexture(r, g, b, 0.95)
    end
    f.dark[#f.dark + 1] = f.surface
    f.dark[#f.dark + 1] = QM.UI.WindowTrim(f, 14)
    f.dark[#f.dark + 1] = UI.Horizon(f, 80, 0.38)
    f.dark[#f.dark + 1] = UI.GuildBand(f, 64, 6)
    local ar, ag, ab = Accent()
    f.ring = f:CreateTexture(nil, "OVERLAY")
    if Icon("medal_ring") then
        f.ring:SetTexture(Icon("medal_ring"))
        f.ring:SetVertexColor(ar, ag, ab, 1)
    end
    f.line = f:CreateTexture(nil, "ARTWORK")
    f.line:SetHeight(1)
    f.line:SetColorTexture(ar, ag, ab, 0.45)
    f.dark[#f.dark + 1] = f.ring
    f.dark[#f.dark + 1] = f.line

    -- The scroll (2.98.0): the rollers and the parchment between, or a book's page
    f.art = {}
    f.top = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.top:SetTexture(ART .. "scroll_top")
    f.bottom = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.bottom:SetTexture(ART .. "scroll_bottom")
    f.middle = f:CreateTexture(nil, "BACKGROUND", nil, 0)
    f.middle:SetTexture(ART .. "scroll_middle")
    f.page = f:CreateTexture(nil, "BACKGROUND", nil, 0)
    f.page:SetTexture(ART .. "page")
    f.page:SetPoint("TOPLEFT", 6, -6)
    f.page:SetPoint("BOTTOMRIGHT", -6, 6)
    f.plate = f:CreateTexture(nil, "ARTWORK")
    f.plate:SetTexture(ART .. "nameplate")
    f.frameRing = f:CreateTexture(nil, "OVERLAY")
    f.frameRing:SetTexture(ART .. "portrait")
    f.divider = f:CreateTexture(nil, "ARTWORK")
    f.divider:SetTexture(ART .. "divider")
    f.seal = f:CreateTexture(nil, "OVERLAY", nil, 2)
    f.seal:SetTexture(ART .. "seal")
    for _, t in ipairs({f.top, f.bottom, f.middle, f.page, f.plate, f.frameRing, f.divider}) do f.art[#f.art + 1] = t end

    -- Header: the portrait, who speaks, what about; the voice; the cross
    f.portrait = f:CreateTexture(nil, "ARTWORK")
    f.npc = Text(f, 16, ar, ag, ab)
    f.npc:SetHeight(20)
    if f.npc.SetWordWrap then f.npc:SetWordWrap(false) end
    f.sub = Text(f, 11, 0.72, 0.73, 0.78)
    f.sub:SetHeight(16)
    if f.sub.SetWordWrap then f.sub:SetWordWrap(false) end

    f.close = UI and UI.CloseButton and UI.CloseButton(f) or CreateFrame("Button", nil, f)
    f.close:SetSize(22, 22)
    f.close:SetScript("OnClick", function() D:Leave() end)

    f.voice = CreateFrame("Button", nil, f)
    f.voice:SetSize(22, 22)
    f.voice.icon = f.voice:CreateTexture(nil, "ARTWORK")
    f.voice.icon:SetAllPoints()
    f.voice:SetScript("OnClick", function() D:ToggleVoice() end)
    f.voice:SetScript("OnEnter", function(s)
        local tip = D:Tip()
        if not tip then return end
        tip:SetOwner(s, "ANCHOR_LEFT")
        tip:SetText(L["DIALOGUE_VOICE"])
        tip:Show()
    end)
    f.voice:SetScript("OnLeave", function() local tip = D:Tip() if tip then tip:Hide() end end)

    -- 3.15.0: the window's own switches, where the player sees them (players did not find them in
    -- the settings: "where do I disable that?" - the faded screen, the camera, the window itself)
    f.options = CreateFrame("Button", nil, f)
    f.options:SetSize(20, 20)
    f.options.icon = f.options:CreateTexture(nil, "ARTWORK")
    f.options.icon:SetAllPoints()
    f.options.icon:SetTexture(Icon("settings"))
    f.options:SetScript("OnClick", function(s) D:ShowOptions(s) end)
    f.options:SetScript("OnEnter", function(s)
        local tip = D:Tip()
        if not tip then return end
        tip:SetOwner(s, "ANCHOR_LEFT")
        tip:SetText(L["DIALOGUE_OPTIONS"])
        tip:AddLine(L["DIALOGUE_OPTIONS_DESC"], 0.85, 0.85, 0.88, true)
        tip:Show()
    end)
    f.options:SetScript("OnLeave", function() local tip = D:Tip() if tip then tip:Hide() end end)

    -- The body scrolls between the header and the buttons
    f.scroll = CreateFrame("ScrollFrame", nil, f)
    f.body = CreateFrame("Frame", nil, f.scroll)
    f.body:SetSize(self.WIDTH - 42, 10)
    f.scroll:SetScrollChild(f.body)
    f.scroll:EnableMouseWheel(true)
    f.scroll:SetScript("OnMouseWheel", function(s, delta)
        local max = math.max(0, f.body:GetHeight() - s:GetHeight())
        local v = math.min(max, math.max(0, s:GetVerticalScroll() - delta * 40))
        s:SetVerticalScroll(v)
    end)
    if UI and UI.AttachScrollBar then pcall(UI.AttachScrollBar, f.scroll, {width = 4, gap = 6}) end

    f.text = Text(f.body, Settings().fontSize or 13, 0.93, 0.92, 0.88)
    f.text:SetPoint("TOPLEFT", 0, 0)
    if f.text.SetSpacing then f.text:SetSpacing(3) end

    f.rows = {}
    f.items = {}
    f.labels = {}

    -- The buttons: the main thing on the right, the other on the left, each with its key;
    -- a pair for each look (D:Layout picks one)
    local function Keyed(btn)
        btn.key = Text(btn, 9, 0.6, 0.6, 0.64)
        btn.key:SetPoint("BOTTOM", btn, "TOP", 0, 2)
        btn.key:SetJustifyH("CENTER")
        return btn
    end
    local function Plain() return UI and UI.PlainButton and UI.PlainButton(f) or CreateFrame("Button", nil, f) end
    f.buttons = {
        dark = {primary = Keyed(Plain()), secondary = Keyed(Plain())},
        scroll = {primary = Keyed(ArtButton(f)), secondary = Keyed(ArtButton(f))},
    }
    for _, pair in pairs(f.buttons) do
        pair.primary:SetScript("OnClick", function() D:DoPrimary() end)
        pair.secondary:SetScript("OnClick", function() D:DoSecondary() end)
    end
    -- a word above the buttons ("choose a reward first"): the game's error line fades with the UI
    f.note = Text(f, 11, 1, 0.82, 0)
    f.note:SetJustifyH("CENTER")
    f.note:SetHeight(14)

    -- Keys: only out of combat (taking them is blocked in a fight); what is not used goes on
    self:Keyboard(f)
    f:SetScript("OnKeyDown", function(s, key)
        if InCombatLockdown and InCombatLockdown() then return end
        local used = false
        local ok, result = pcall(D.Key, D, key)
        if ok then used = result == true end
        if s.SetPropagateKeyboardInput then s:SetPropagateKeyboardInput(not used) end
    end)
    f:SetScript("OnKeyUp", function(s)
        if InCombatLockdown and InCombatLockdown() then return end
        if s.SetPropagateKeyboardInput then s:SetPropagateKeyboardInput(true) end
    end)
    -- 3.2.0: a controller's buttons never reach OnKeyDown. The answer passes a button on
    -- (true) or keeps it (false); in a fight every button goes on to the game.
    if f.EnableGamePadButton then
        pcall(f.EnableGamePadButton, f, true)
        pcall(f.SetScript, f, "OnGamePadButtonDown", function(_, button)
            if InCombatLockdown and InCombatLockdown() then return true end
            local ok, used = pcall(D.Pad, D, button)
            return not (ok and used == true)
        end)
    end
    f:SetScript("OnUpdate", function(_, elapsed) D:OnUpdate(elapsed) end)
    f:SetScript("OnHide", function() D.typing = nil end)

    f:Hide()
    self.frame = f
    self:Layout(f, true)
    return f
end

-- Where everything goes in a look; done again when the look or the page's kind
-- (a book is a page, not a scroll) changes
function D:Layout(f, force, kind)
    local name = self:Look()
    local book = kind == "book"
    -- (the design too: two dark designs differ in their surface)
    local design = QM.Design and QM.Design.Active and QM.Design:Active() or "none"
    local key = name .. (book and ":book" or "") .. ":" .. tostring(design) .. ":" .. tostring(QM.activeSkin)
    if f.layout == key and not force then return end
    f.layout = key
    local look = self.LOOKS[name]
    local scroll = name == "scroll"
    local W, H = look.width, look.height
    f:SetSize(W, H)

    for _, part in ipairs(f.dark) do part:SetShown(not scroll) end
    local rim = Icon("guild_portrait")
    if rim then
        f.ring:SetTexture(rim)
        f.ring:SetVertexColor(1, 1, 1)
    else
        f.ring:SetTexture(Icon("medal_ring"))
        f.ring:SetVertexColor(Accent())
    end
    f.frameRing:SetTexture(rim or ART .. "portrait")
    -- the dark design's own surface (leather, night, charred wood)
    if not scroll and f.surface and f.surface.SetColor then
        local sr, sg, sb = D.Surface()
        f.surface:SetColor(sr, sg, sb, 0.97)
    end
    for _, part in ipairs(f.art) do part:SetShown(scroll) end
    f.seal:Hide()

    -- the scroll's parts at the window's width: the rollers keep their shape
    local capH = W * 128 / 512
    f.top:ClearAllPoints(); f.top:SetPoint("TOPLEFT"); f.top:SetPoint("TOPRIGHT"); f.top:SetHeight(capH)
    f.bottom:ClearAllPoints(); f.bottom:SetPoint("BOTTOMLEFT"); f.bottom:SetPoint("BOTTOMRIGHT"); f.bottom:SetHeight(capH)
    f.middle:ClearAllPoints()
    f.middle:SetPoint("TOPLEFT", f.top, "BOTTOMLEFT")
    f.middle:SetPoint("BOTTOMRIGHT", f.bottom, "TOPRIGHT")
    if scroll then
        f.top:SetShown(not book); f.bottom:SetShown(not book); f.middle:SetShown(not book)
        f.page:SetShown(book)
    end

    f.portrait:ClearAllPoints(); f.npc:ClearAllPoints(); f.sub:ClearAllPoints()
    f.close:ClearAllPoints(); f.voice:ClearAllPoints(); f.scroll:ClearAllPoints(); f.note:ClearAllPoints()
    if scroll then
        f.portrait:SetSize(54, 54)
        f.portrait:SetPoint("TOPLEFT", 54, -56)
        f.frameRing:ClearAllPoints(); f.frameRing:SetSize(rim and 64 or 80, rim and 64 or 80); f.frameRing:SetPoint("CENTER", f.portrait)
        f.seal:ClearAllPoints(); f.seal:SetSize(64, 64); f.seal:SetPoint("CENTER", f.portrait)
        f.plate:ClearAllPoints(); f.plate:SetSize(244, 61)
        f.plate:SetPoint("TOPLEFT", f.portrait, "TOPRIGHT", 14, 4)
        f.npc:SetPoint("LEFT", f.plate, "LEFT", 26, 1)
        f.npc:SetPoint("RIGHT", f.plate, "RIGHT", -26, 1)
        f.npc:SetJustifyH("CENTER")
        f.npc:SetFont(Font(), 14, "")
        f.sub:SetPoint("TOPLEFT", f.plate, "BOTTOMLEFT", 14, -2)
        f.sub:SetPoint("RIGHT", f, "RIGHT", -look.right, 0)
        f.close:SetPoint("TOPRIGHT", -46, -58)
        f.divider:ClearAllPoints(); f.divider:SetSize(304, 19); f.divider:SetPoint("TOP", 0, -138)
    else
        f.portrait:SetSize(48, 48)
        f.portrait:SetPoint("TOPLEFT", 16, -14)
        f.ring:ClearAllPoints(); f.ring:SetSize(56, 56); f.ring:SetPoint("CENTER", f.portrait)
        f.npc:SetPoint("TOPLEFT", f.portrait, "TOPRIGHT", 12, -4)
        f.npc:SetPoint("RIGHT", -70, 0)
        f.npc:SetJustifyH("LEFT")
        f.npc:SetFont(Font(), 16, "")
        f.sub:SetPoint("TOPLEFT", f.npc, "BOTTOMLEFT", 0, -3)
        f.sub:SetPoint("RIGHT", -70, 0)
        f.close:SetPoint("TOPRIGHT", -10, -10)
        f.line:ClearAllPoints(); f.line:SetPoint("TOPLEFT", 16, -72); f.line:SetPoint("TOPRIGHT", -16, -72)
    end
    f.npc:SetTextColor(Paint(look.name))
    f.sub:SetTextColor(Paint(look.sub))
    f.voice:SetPoint("RIGHT", f.close, "LEFT", -6, 0)
    if f.options then
        f.options:ClearAllPoints()
        f.options:SetPoint("RIGHT", f.voice, "LEFT", -6, 0)
        f.options.icon:SetVertexColor(Paint(look.key))
    end

    f.scroll:SetPoint("TOPLEFT", look.left, -look.top)
    f.scroll:SetPoint("BOTTOMRIGHT", -look.right, look.bottom)
    f.bodyW = W - look.left - look.right - 6
    f.body:SetWidth(f.bodyW)
    f.text:SetWidth(f.bodyW)
    f.text:SetTextColor(Paint(look.ink))

    for lookName, pair in pairs(f.buttons) do
        local on = lookName == name
        for _, btn in pairs(pair) do
            btn:SetShown(on)
            btn:SetSize(look.buttonW, look.buttonH)
            btn.key:SetTextColor(Paint(look.key))
        end
    end
    local pair = f.buttons[name]
    pair.primary:ClearAllPoints(); pair.primary:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -look.right, look.buttonY)
    pair.secondary:ClearAllPoints(); pair.secondary:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", look.left, look.buttonY)
    f.primary, f.secondary = pair.primary, pair.secondary
    f.note:SetPoint("BOTTOMLEFT", look.left, look.buttonY + look.buttonH + 16)
    f.note:SetPoint("BOTTOMRIGHT", -look.right, look.buttonY + look.buttonH + 16)
    f.note:SetTextColor(Paint(look.note))
    -- what was pooled was coloured for the other look
    for _, list in ipairs({f.rows, f.items, f.labels}) do for _, region in ipairs(list) do region.look = nil end end
end

-- The keyboard for the window: switched on once, never in a fight (the first
-- talk in a fight waits for the next one out of it)
function D:Keyboard(f)
    if not f or f.keyboardOn or (InCombatLockdown and InCombatLockdown()) then return end
    if f.EnableKeyboard then pcall(f.EnableKeyboard, f, true) end
    if f.SetPropagateKeyboardInput then pcall(f.SetPropagateKeyboardInput, f, true) end
    f.keyboardOn = true
end

-- ------------------------------------------------------------------------
-- The text, as it is read
-- ------------------------------------------------------------------------

function D:StartTyping(fs, text)
    self.typing = nil
    fs:SetText(text or "")
    if Settings().typewriter == false or not fs.SetAlphaGradient then return end
    local length = #(text or "")
    if length == 0 then return end
    self.typing = {fs = fs, at = 0, length = length}
    fs:SetAlphaGradient(0, self.TYPE_FADE)
end

function D:FinishTyping()
    local t = self.typing
    self.typing = nil
    if t and t.fs and t.fs.SetAlphaGradient then t.fs:SetAlphaGradient(t.length + self.TYPE_FADE, self.TYPE_FADE) end
end

function D:OnUpdate(elapsed)
    local t = self.typing
    if not t then return end
    t.at = t.at + elapsed * self.TYPE_SPEED
    if t.at >= t.length + self.TYPE_FADE then
        self:FinishTyping()
        return
    end
    t.fs:SetAlphaGradient(math.floor(t.at), self.TYPE_FADE)
end

-- ------------------------------------------------------------------------
-- Rows: a choice, an item, a heading
-- ------------------------------------------------------------------------

local function Pool(list, n, make)
    local item = list[n]
    if not item then
        item = make()
        list[n] = item
    end
    item:Show()
    return item
end

function D:Heading(n, y, words)
    local f = self.frame
    local fs = Pool(f.labels, n, function() return Text(f.body, 12, Accent()) end)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", 0, y)
    fs:SetWidth(f.bodyW or (self.WIDTH - 46))
    fs:SetFont(Font(), 12, "")
    fs:SetTextColor(Paint(LookOf().head))
    fs:SetText(words)
    return y - (fs:GetStringHeight() or 14) - 6
end

function D:Paragraph(n, y, words, color)
    local f = self.frame
    local fs = Pool(f.labels, n, function() return Text(f.body, 12, 0.85, 0.85, 0.82) end)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", 0, y)
    fs:SetWidth(f.bodyW or (self.WIDTH - 46))
    fs:SetFont(Font(), (Settings().fontSize or 13) - 1, "")
    fs:SetTextColor(Paint(color or LookOf().soft))
    fs:SetText(words)
    return y - (fs:GetStringHeight() or 14) - 10
end

local function OptionRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(26)
    row:HookScript("OnEnter", function() QM.UI.GuildFlash(row, row.icon) end)
    row.lit = row:CreateTexture(nil, "HIGHLIGHT")
    row.lit:SetAllPoints()
    -- 3.2.0: where a controller's cursor is
    row.focus = row:CreateTexture(nil, "BACKGROUND")
    row.focus:SetAllPoints()
    row.focus:Hide()
    row.key = Text(row, 10, 0.55, 0.56, 0.6)
    row.key:SetPoint("LEFT", 2, 0)
    row.key:SetWidth(16)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    -- 3.12.1: bigger - at 18 the painted symbols were hardly seen on the parchment
    row.icon:SetSize(24, 24)
    row.icon:SetPoint("LEFT", 17, 0)
    row.label = Text(row, 13, 0.95, 0.93, 0.86)
    row.label:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.label:SetPoint("RIGHT", -60, 0)
    if row.label.SetWordWrap then row.label:SetWordWrap(false) end
    row.tag = Text(row, 11, 0.55, 0.85, 0.55)
    row.tag:SetPoint("RIGHT", -4, 0)
    row.tag:SetJustifyH("RIGHT")
    return row
end

-- A level in its difficulty colour; darker on parchment, so it can be read there
function D.LevelText(level, dim)
    local lr, lg, lb = D.LevelColor(level)
    dim = dim or 1
    return string.format("|cFF%02x%02x%02x[%d]|r", math.floor(lr * dim * 255), math.floor(lg * dim * 255),
        math.floor(lb * dim * 255), level)
end

function D:Option(n, y, option)
    local f = self.frame
    local look = LookOf()
    local row = Pool(f.rows, n, function() return OptionRow(f.body) end)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, y)
    row:SetPoint("RIGHT", f.body, "RIGHT", 0, 0)
    if self:Look() == "scroll" then
        row.lit:SetTexture(ART .. "highlight")
        row.lit:SetVertexColor(1, 1, 1, 1)
        row.focus:SetTexture(ART .. "highlight")
        row.focus:SetVertexColor(1, 0.85, 0.55, 1)
    else
        if QM.UI.IsAstral() then
            row.lit:SetTexture(Icon("folio_tab"))
            row.lit:SetVertexColor(1, 0.87, 0.60, 0.7)
        else
            row.lit:SetColorTexture(1, 1, 1, 0.06)
            row.lit:SetVertexColor(1, 1, 1, 1)
        end
        local ar, ag, ab = Accent()
        row.focus:SetColorTexture(ar, ag, ab, 0.16)
        row.focus:SetVertexColor(1, 1, 1, 1)
    end
    row.focus:SetShown(self.cursor == n)
    row.key:SetText(n <= 9 and tostring(n) or "")
    row.key:SetTextColor(Paint(look.key))
    local icon = option.icon
    if option.kind ~= "option" then icon = self:SymbolArt(option) end
    row.icon:SetTexture(icon)
    local label = option.label or "?"
    if option.level and option.level > 0 then label = D.LevelText(option.level, look.levelDim) .. " " .. label end
    if option.questId and QM.ForeverMark then label = label .. (QM:ForeverMark(option.questId, 12) or "") end
    row.label:SetText(label)
    row.label:SetTextColor(Paint(option.trivial and look.trivial or look.ink))
    -- 3.12.1: and in words what it is - to hand in, under way, new (a player: "you don't know if a quest
    -- is to be handed in, or accepted"); the route's own mark first
    local tag, tagColor = "", look.tag
    if option.route then tag = L["DIALOGUE_ROUTE"]
    elseif option.kind == "active" then
        if option.complete then tag, tagColor = L["DIALOGUE_TAG_READY"], look.upgrade
        else tag, tagColor = L["DIALOGUE_TAG_OPEN"], look.trivial end
    elseif option.kind == "available" then
        tag = option.repeatable and L["DIALOGUE_TAG_REPEAT"] or L["DIALOGUE_TAG_NEW"]
    end
    row.tag:SetText(tag)
    row.tag:SetTextColor(Paint(tagColor))
    row:SetScript("OnClick", function() option.select() end)
    return y - 28
end

local function ItemButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(196, 40)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(1, 1, 1, 0.04)
    b.pick = b:CreateTexture(nil, "BORDER")
    b.pick:SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.slot = b:CreateTexture(nil, "OVERLAY")
    b.count = Text(b, 10, 1, 1, 1, "OVERLAY")
    b.count:SetPoint("BOTTOMRIGHT", b.icon, "BOTTOMRIGHT", -1, 2)
    b.count:SetJustifyH("RIGHT")
    b.name = Text(b, 11, 1, 1, 1)
    b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 6, -1)
    b.name:SetPoint("RIGHT", -4, 0)
    b.name:SetHeight(26)
    b.arrow = b:CreateTexture(nil, "ARTWORK")
    b.arrow:SetSize(12, 12)
    b.arrow:SetTexture(ART .. "upgrade")
    b.note = Text(b, 9, 0.4, 0.95, 0.4)
    b.coin = b:CreateTexture(nil, "OVERLAY")
    b.coin:SetSize(14, 14)
    b.coin:SetPoint("TOPRIGHT", -2, -2)
    b.key = Text(b, 9, 0.55, 0.56, 0.6)
    b:SetScript("OnLeave", function() local tip = D:Tip() if tip then tip:Hide() end end)
    return b
end

-- The name of an item on the look: its quality's colour, on parchment darker (a white one in ink)
local function ItemColor(quality, look, scroll)
    local r, g, b = 1, 1, 1
    if quality and GetItemQualityColor then
        local cr, cg, cb = Call(GetItemQualityColor, quality)
        if cr then r, g, b = cr, cg, cb end
    end
    if not scroll then return r, g, b end
    if not quality or quality <= 1 then return Paint(look.ink) end
    return r * 0.62, g * 0.62, b * 0.62
end

-- Items in two columns; returns the y below them
function D:Items(start, y, list, choose)
    local f = self.frame
    local look = LookOf()
    local scroll = self:Look() == "scroll"
    local n = start
    local rows = 0
    local width = math.floor(((f.bodyW or 400) - 6) / 2)
    local height = scroll and 50 or 40
    for i, item in ipairs(list) do
        n = n + 1
        local b = Pool(f.items, n, function() return ItemButton(f.body) end)
        b:ClearAllPoints()
        b:SetSize(width, height)
        local col = (i - 1) % 2
        local row = math.floor((i - 1) / 2)
        b:SetPoint("TOPLEFT", col * (width + 6), y - row * (height + 4))
        rows = row + 1
        local picked = choose and self.choice == i
        b.icon:ClearAllPoints()
        b.slot:ClearAllPoints()
        if scroll then
            -- the bronze slot over the icon, a glow round the chosen one
            b.bg:Hide()
            b.pick:SetColorTexture(0, 0, 0, 0)
            b.slot:SetTexture(ART .. (picked and "slot_chosen" or "slot"))
            b.slot:SetSize(50, 50)
            -- room left of it for the number (the scrolling body clips what lies outside it)
            b.slot:SetPoint("LEFT", 12, 0)
            b.slot:Show()
            b.icon:SetSize(30, 30)
            b.icon:SetPoint("CENTER", b.slot, "CENTER", 0, 0)
        else
            b.bg:Show()
            local ar, ag, ab = Accent()
            b.pick:SetColorTexture(ar, ag, ab, picked and 0.28 or 0)
            b.slot:Hide()
            b.icon:SetSize(34, 34)
            b.icon:SetPoint("LEFT", 3, 0)
        end
        if QM.UI.IsAstral() and not (scroll and picked) then
            b.slot:ClearAllPoints()
            b.slot:SetTexture(Icon("guild_slot"))
            b.slot:SetSize(scroll and 35 or 38, scroll and 35 or 38)
            if scroll then
                -- The parchment layout anchors the icon to its slot.
                b.slot:SetPoint("LEFT", 19, 0)
            else
                b.slot:SetPoint("CENTER", b.icon, "CENTER")
            end
            b.slot:Show()
        end
        if picked and not b.wasPicked then QM.UI.GuildFlash(b, b.icon) end
        b.wasPicked = picked
        b.icon:SetTexture(item.texture)
        b.count:SetText((item.count or 1) > 1 and tostring(item.count) or "")
        b.name:SetText(item.name)
        b.name:SetTextColor(ItemColor(item.quality, look, scroll))
        if item.usable == false then b.icon:SetVertexColor(1, 0.3, 0.3) else b.icon:SetVertexColor(1, 1, 1) end
        b.arrow:ClearAllPoints()
        b.arrow:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMRIGHT", scroll and 16 or 6, scroll and -6 or 1)
        b.arrow:SetShown(item.upgrade ~= nil)
        b.note:ClearAllPoints()
        b.note:SetPoint("LEFT", b.arrow, "RIGHT", 3, 0)
        b.note:SetText(item.upgrade and string.format(L["DIALOGUE_UPGRADE"], item.upgrade) or "")
        b.note:SetTextColor(Paint(look.upgrade))
        local best = choose and self.page.rewards and self.page.rewards.best and self.page.rewards.best[i]
        if best and Icon("coin") then b.coin:SetTexture(Icon("coin")) b.coin:Show() else b.coin:Hide() end
        b.key:SetText(choose and i <= 9 and tostring(i) or "")
        b.key:SetTextColor(Paint(look.key))
        -- the number: left of the bronze slot on the scroll, in the corner on the card
        b.key:ClearAllPoints()
        if scroll then b.key:SetPoint("TOPRIGHT", b.slot, "TOPLEFT", 1, -4) else b.key:SetPoint("TOPLEFT", 2, -1) end
        b:EnableMouse(true)
        if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        b:SetScript("OnClick", function()
            -- Shift: the link in the chat, Ctrl: try it on - as the game's own reward buttons
            local modified = G("IsModifiedClick") and Call(G("IsModifiedClick"))
            if modified and item.link and G("HandleModifiedItemClick") then
                Call(G("HandleModifiedItemClick"), item.link)
                return
            end
            if choose then D:Choose(i) end
        end)
        b:SetScript("OnEnter", function(s)
            -- 3.14.1: the game's tooltip, so its comparison with what is worn comes too (a player: "no
            -- comparisons to gear you are wearing"); it stays seen over the faded screen
            local tip = G("GameTooltip") or D:Tip()
            if not tip then return end
            tip:SetOwner(s, "ANCHOR_RIGHT")
            if tip.SetQuestItem and item.kind then
                pcall(tip.SetQuestItem, tip, item.kind, item.index)
            elseif item.link then
                pcall(tip.SetHyperlink, tip, item.link)
            end
            tip:Show()
            if tip == G("GameTooltip") and G("GameTooltip_ShowCompareItem") then
                pcall(G("GameTooltip_ShowCompareItem"), tip)
            end
        end)
        b:SetScript("OnLeave", function()
            local game = G("GameTooltip")
            if game then game:Hide() end
            for _, name in ipairs({"ShoppingTooltip1", "ShoppingTooltip2"}) do
                local shop = G(name)
                if shop and shop.Hide then shop:Hide() end
            end
            local tip = D:Tip()
            if tip then tip:Hide() end
        end)
    end
    return n, y - rows * (height + 4) - 6
end

local function Money(copper)
    if type(copper) ~= "number" or copper <= 0 then return nil end
    if GetCoinTextureString then return GetCoinTextureString(copper) end
    return string.format("%dg %ds %dc", math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

-- The voice for the page: a quest's (Voice) or a book's (Readables) - is there one, is it speaking
function D:VoiceState(page)
    if page.kind == "story" then return false end
    if page.kind == "book" then
        local R = QM.Readables
        if not (R and R.IsOn and Call(R.IsOn, R) and R.lastPage and R.Clip and Call(R.Clip, R, R.lastPage)) then return false end
        return true, Call(R.IsNarrating, R, Call(R.Place, R, R.lastPage)) == true
    end
    if page.kind == "gossip" or page.kind == "greeting" then return false end
    local Voice = QM.Voice
    if not (Voice and Voice.Enabled and Call(Voice.Enabled, Voice)) then return false end
    return true, page.questId ~= nil and Voice.IsPlayingQuest and Call(Voice.IsPlayingQuest, Voice, page.questId) == true
end

-- ------------------------------------------------------------------------
-- A page on the window
-- ------------------------------------------------------------------------

function D:Render(page, keepText)
    local f = self:MakeFrame()
    if not f then return false end
    for _, list in ipairs({f.rows, f.items, f.labels}) do
        for _, region in ipairs(list) do region:Hide() end
    end
    local s = Settings()
    self:Layout(f, false, page.paper or page.kind)
    local look = LookOf()
    local scroll = self:Look() == "scroll"
    self:Keyboard(f)
    -- UIParent's scale by hand (the window is not its child), times the chosen size
    local uiScale = UIParent and UIParent.GetScale and UIParent:GetScale() or 1
    f:SetScale(uiScale * math.max(0.6, math.min(1.6, tonumber(s.scale) or 1)))
    f.note:SetText("")
    f.text:SetFont(Font(), s.fontSize or 13, "")
    f.text:SetTextColor(Paint(look.ink))

    -- header
    f.npc:SetText(page.npc or "")
    local sub = page.title
    if not sub or sub == "" then sub = L["DIALOGUE_KIND_" .. string.upper(page.kind)] end
    f.sub:SetText(sub or "")
    local hasPortrait = false
    if page.kind == "story" then
        -- 3.1.0: the kind's symbol (a place, a book, a dungeon)
        f.portrait:SetTexture(Icon(page.icon or "codex"))
        f.seal:Hide(); f.portrait:Show()
        if scroll then f.frameRing:Show() end
        hasPortrait = true
    elseif page.kind == "book" then
        -- a letter has its seal, a book its symbol
        f.portrait:SetTexture(Icon("svc_book"))
        if scroll and page.letter then f.seal:Show(); f.frameRing:Hide(); f.portrait:Hide()
        else f.seal:Hide(); f.portrait:Show(); if scroll then f.frameRing:Show() end end
        hasPortrait = true
    else
        f.seal:Hide()
        f.portrait:Show()
        if scroll then f.frameRing:Show() end
        if SetPortraitTexture then
            hasPortrait = pcall(SetPortraitTexture, f.portrait, page.kind == "gossip" and "npc" or "questnpc")
        end
    end
    if not hasPortrait then f.portrait:SetTexture(Icon("guild_shield") or Icon("logo")) end
    if not keepText then QM.UI.GuildFlash(f, f.seal:IsShown() and f.seal or f.portrait) end
    local hasVoice, playing = self:VoiceState(page)
    if hasVoice then
        f.voice.icon:SetTexture(Icon(playing and "stop" or "play"))
        f.voice:Show()
    else
        f.voice:Hide()
    end

    -- body
    local y = 0
    if not keepText then self:StartTyping(f.text, page.text or "") end
    y = y - (f.text:GetStringHeight() or 0) - 14
    local labels, items = 0, 0
    if page.kind == "detail" and page.objectives ~= "" then
        labels = labels + 1; y = self:Heading(labels, y, L["DIALOGUE_OBJECTIVES"])
        labels = labels + 1; y = self:Paragraph(labels, y, page.objectives)
    end
    if page.kind == "progress" and (#page.required > 0 or page.money > 0) then
        labels = labels + 1; y = self:Heading(labels, y, L["DIALOGUE_REQUIRED"])
        items, y = self:Items(items, y, page.required, false)
        if page.money > 0 then labels = labels + 1; y = self:Paragraph(labels, y, Money(page.money)) end
    end
    local rewards = page.rewards
    if rewards then
        if #rewards.choices > 0 then
            labels = labels + 1
            y = self:Heading(labels, y, #rewards.choices > 1 and L["DIALOGUE_CHOOSE"] or L["DIALOGUE_REWARD"])
            items, y = self:Items(items, y, rewards.choices, #rewards.choices > 1)
        end
        if #rewards.items > 0 then
            labels = labels + 1
            y = self:Heading(labels, y, #rewards.choices > 0 and L["DIALOGUE_ALSO"] or L["DIALOGUE_REWARD"])
            items, y = self:Items(items, y, rewards.items, false)
        end
        local extra = {}
        if Money(rewards.money) then extra[#extra + 1] = Money(rewards.money) end
        if rewards.xp and rewards.xp > 0 then extra[#extra + 1] = string.format(L["DIALOGUE_XP"], rewards.xp) end
        if #extra > 0 then
            if #rewards.choices == 0 and #rewards.items == 0 then
                labels = labels + 1; y = self:Heading(labels, y, L["DIALOGUE_REWARD"])
            end
            labels = labels + 1; y = self:Paragraph(labels, y, table.concat(extra, "    "), look.money)
        end
    end
    if page.options then
        for n, option in ipairs(page.options) do
            if n > self.MAX_OPTIONS then break end
            y = self:Option(n, y, option)
        end
    end
    f.body:SetHeight(math.max(10, -y + 8))
    if not keepText then f.scroll:SetVerticalScroll(0) end

    -- buttons
    local words, can = self:Primary(page)
    if words then
        f.primary:SetText(words)
        f.primary:Show()
        if can then f.primary:Enable() else f.primary:Disable() end
        f.primary.key:SetText(s.keys ~= false and L[self:PadOn() and "DIALOGUE_PAD_A" or "DIALOGUE_KEY_SPACE"] or "")
    else
        f.primary:Hide()
    end
    local other = self:Secondary(page)
    if other then
        f.secondary:SetText(other)
        f.secondary:Show()
        local back = page.kind == "book" and page.hasPrev
        local hint = back and (self:PadOn() and "DIALOGUE_PAD_LEFT" or "DIALOGUE_KEY_BACK")
            or (self:PadOn() and "DIALOGUE_PAD_B" or "DIALOGUE_KEY_ESC")
        f.secondary.key:SetText(s.keys ~= false and L[hint] or "")
    else
        f.secondary:Hide()
    end

    Place(f)
    f:Show()
    return true
end

function D:AskForChoice()
    if self.frame and self.frame.note then self.frame.note:SetText(L["DIALOGUE_PICK_REWARD"]) end
    if UIErrorsFrame and UIErrorsFrame.AddMessage then
        UIErrorsFrame:AddMessage(L["DIALOGUE_PICK_REWARD"], 1, 0.82, 0)
    end
end

function D:ToggleVoice()
    local Voice, R = QM.Voice, QM.Readables
    if self.page and self.page.kind == "book" then
        if R and R.ToggleCurrent then pcall(R.ToggleCurrent, R) end
    elseif Voice and Voice.StopOrReplay then
        pcall(Voice.StopOrReplay, Voice)
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.2, function() if D.page and D.frame and D.frame:IsShown() then D:Render(D.page, true) end end)
    end
end

-- The tooltip for the window's items: its own, so it is seen while the screen is faded
function D:Tip()
    return (self.frame and self.frame.tip) or G("GameTooltip")
end

-- ============================================================================
-- 2.97.0: the scene - the rest of the screen fades, the camera comes closer
-- ============================================================================
-- Both off until chosen, both only out of combat, both put back the moment the
-- talk ends, the window is switched off or a fight begins. The fade is the
-- screen's alpha (UIParent:SetAlpha - never Hide, which a fight would block);
-- the window, not a child of UIParent, stays. The camera: zoomed in by the
-- difference and out by the same when the talk is over.

D.FADE_TIME = 0.35
D.CAMERA_DISTANCE = 4      -- yards from the character the camera comes to
D.CAMERA_MARGIN = 1        -- closer than this already: left alone

local function Locked() return InCombatLockdown and InCombatLockdown() end

local function Fader()
    if D.fader or not CreateFrame then return D.fader end
    local f = CreateFrame("Frame")
    f:Hide()
    f:SetScript("OnUpdate", function(s, elapsed)
        local fade = D.fade
        if not fade or not UIParent then s:Hide() return end
        fade.t = fade.t + elapsed
        local k = math.min(1, fade.t / D.FADE_TIME)
        UIParent:SetAlpha(fade.from + (fade.to - fade.from) * k)
        if k >= 1 then D.fade = nil; s:Hide() end
    end)
    D.fader = f
    return f
end

-- To the alpha wanted, softly (at once without a frame to drive it)
function D:FadeScreen(to, now)
    if not (UIParent and UIParent.SetAlpha) then return end
    local from = UIParent.GetAlpha and UIParent:GetAlpha() or 1
    local f = not now and Fader()
    if not f then
        self.fade = nil
        UIParent:SetAlpha(to)
        return
    end
    self.fade = {from = from, to = to, t = 0}
    f:Show()
end

-- 3.1.1: the screen's own alpha - never taken in the middle of one of our fades. (The author:
-- walking away while the NPC talked left the interface half seen: a new talk began while the
-- last one's fade back was still running, took that half as the screen's own, and gave it back.)
function D:ScreenBase()
    if not self.fade and UIParent and UIParent.GetAlpha then
        local a = UIParent:GetAlpha()
        if type(a) == "number" and a > 0.05 then self.baseAlpha = a end
    end
    return self.baseAlpha or 1
end

function D:HideScreen()
    if Settings().hideUI ~= true or self.screenHidden or Locked() then return false end
    if not (UIParent and UIParent.GetAlpha) then return false end
    self.screenHidden = {alpha = self:ScreenBase()}
    self:KeepTooltips(true)
    self:FadeScreen(0)
    return true
end

-- 3.12.1: the game's tooltips are children of the screen that fades: while it is faded they
-- would fade with it. They ignore that for the talk, and take it back after.
D.TOOLTIPS = {"GameTooltip", "ItemRefTooltip", "ShoppingTooltip1", "ShoppingTooltip2"}
function D:KeepTooltips(on)
    self.keptTooltips = self.keptTooltips or {}
    for _, name in ipairs(D.TOOLTIPS) do
        local tip = G(name)
        if tip and tip.SetIgnoreParentAlpha then
            if on then
                if self.keptTooltips[name] == nil then
                    self.keptTooltips[name] = tip.IsIgnoringParentAlpha and tip:IsIgnoringParentAlpha() or false
                end
                pcall(tip.SetIgnoreParentAlpha, tip, true)
            elseif self.keptTooltips[name] ~= nil then
                pcall(tip.SetIgnoreParentAlpha, tip, self.keptTooltips[name])
                self.keptTooltips[name] = nil
            end
        end
    end
end

-- After a talk has ended and its fade has had its time: the screen as it was, whatever
-- happened on the way (a safety net - nothing should be left faded)
function D:CheckScreen()
    if self.page or self.screenHidden or self.fade or not (UIParent and UIParent.GetAlpha) then return false end
    local base = self.baseAlpha or 1
    if UIParent:GetAlpha() < base - 0.01 then
        UIParent:SetAlpha(base)
        return true
    end
    return false
end

function D:ShowScreen(now)
    local hidden = self.screenHidden
    if not hidden then return false end
    self.screenHidden = nil
    self:KeepTooltips(false)
    self:FadeScreen(hidden.alpha or 1, now)
    return true
end

local function InInstance()
    local inside, kind = Call(G("IsInInstance"))
    return inside == true and kind ~= "none"
end

-- 3.3.0: the cinematic shot (the author: "both characters seen, the quest giver and the player").
-- Over the shoulder: the camera a little closer and to one side of the character, who faces the
-- NPC while they talk - the character on one side of the picture, the NPC beside, the window on
-- the other side. The side is the game's own camera setting test_cameraOverShoulder (the action
-- camera's), the value it had is put back after the talk; a client without it: only closer.
D.CINEMATIC_DISTANCE = 4
D.SHOULDER = 1.2
D.SHOULDER_CVAR = "test_cameraOverShoulder"
-- 3.12.4: a real shot (the author: "the cinematic mode is no more than Alt+Z, the camera stays the
-- same"): the game's action camera turns to the one spoken to and looks at them, closer, from beside
-- the character - set for the talk, every value put back after. {cvar, value; side: times the side}
D.CINEMATIC_CVARS = {
    {"test_cameraOverShoulder", 1.2, side = true},
    {"test_cameraTargetFocusInteractEnable", 1},
    {"test_cameraTargetFocusInteractStrengthYaw", 1},
    {"test_cameraTargetFocusInteractStrengthPitch", 0.6},
    -- 3.12.5: tilted down towards the two, as a film would show them
    {"test_cameraDynamicPitch", 1},
    {"test_cameraDynamicPitchBaseFovPad", 0.45},
}

-- 3.12.5: "Test the camera" (Settings > Appearance > Dialogue window): the shot for a few seconds,
-- and in the chat what the game made of it - the zoom before, wanted and after, each setting wanted
-- and read back. The game shows none of this; it is how a player can say what their client does.
D.CAMERA_TEST_SECONDS = 4
function D:CameraTest()
    local function Say(text) print((L["MSG_PREFIX"] or "QuestMaster:") .. " " .. text) end
    if self.camera then Say(L["DIALOGUE_CAMERA_TEST_BUSY"]) return false end
    local before = Call(G("GetCameraZoom"))
    local wasOn = Settings().camera
    Settings().camera = true
    local started = self:CameraIn()
    Settings().camera = wasOn
    if not started then
        Say(string.format(L["DIALOGUE_CAMERA_TEST_NONE"], tostring(before), tostring(Locked() and true or false),
            tostring(InInstance())))
        return false
    end
    local camera = self.camera
    local wanted = tonumber(Settings().cameraDistance) or (self:CameraStyle() == "cinematic" and self.CINEMATIC_DISTANCE or self.CAMERA_DISTANCE)
    local function Report()
        Say(string.format(L["DIALOGUE_CAMERA_TEST_ZOOM"], tostring(before), tostring(wanted), tostring(Call(G("GetCameraZoom")))))
        local side = Settings().side == "left" and -1 or 1
        for _, set in ipairs(self.CINEMATIC_CVARS) do
            local value = set.side and (set[2] * side) or set[2]
            Say(string.format("  %s: %s > %s", set[1], tostring(value), tostring(Call(G("GetCVar"), set[1]))))
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(1.5, Report)
        C_Timer.After(self.CAMERA_TEST_SECONDS, function() if D.camera == camera then D:CameraOut() end end)
    else
        Report()
        self:CameraOut()
    end
    return true
end

-- 3.14.2: "none" - the camera is left as it is (the author: "an option where the camera does not change at all")
-- 3.15.0: the switches in a small menu at the window's gear
function D:ShowOptions(anchor)
    if not QM.ShowContextMenu then return false end
    local function Items()
        local set = Settings()
        local style = self:CameraStyle()
        local cameraOn = set.camera == true and style ~= "none"
        return {
            {text = L["DIALOGUE_OPTIONS"], isTitle = true},
            {text = L["DIALOGUE_HIDE_UI"], checked = set.hideUI == true, keepOpen = true, func = function()
                set.hideUI = not (set.hideUI == true)
                if set.hideUI then pcall(D.HideScreen, D) else pcall(D.ShowScreen, D, true) end
            end},
            {text = L["DIALOGUE_CAMERA_CINEMATIC"], checked = cameraOn and style == "cinematic", keepOpen = true, func = function()
                set.camera, set.cameraStyle = true, "cinematic"
                pcall(D.CameraIn, D)
            end},
            {text = L["DIALOGUE_CAMERA_CLOSE"], checked = cameraOn and style == "close", keepOpen = true, func = function()
                pcall(D.CameraOut, D)
                set.camera, set.cameraStyle = true, "close"
                pcall(D.CameraIn, D)
            end},
            {text = L["DIALOGUE_CAMERA_NONE"], checked = not cameraOn, keepOpen = true, func = function()
                set.cameraStyle = "none"
                pcall(D.CameraOut, D)
            end},
            {text = L["DIALOGUE_USE_GAME_WINDOW"], isDanger = true, func = function()
                set.enabled = false
                pcall(D.Apply, D)
                print((L["MSG_PREFIX"] or "QuestMaster:") .. " " .. L["DIALOGUE_GAME_WINDOW_SAID"])
            end},
            {text = L["SETTINGS"], func = function()
                if not (_G.SettingsFrame and _G.SettingsFrame:IsShown()) and QM.ToggleSettings then QM:ToggleSettings() end
                if QM.SelectTab then QM:SelectTab("appearance") end
            end},
        }
    end
    QM:ShowContextMenu(Items, anchor)
    -- the menu is the screen's child: it stays seen while the screen is faded
    local menu = QM.contextMenu
    if menu and menu.SetIgnoreParentAlpha then pcall(menu.SetIgnoreParentAlpha, menu, true) end
    return true
end

-- 3.15.0: the first talk with the screen faded or the camera moved says once where to switch it off
function D:FirstHint()
    local set = Settings()
    if set.hinted or not (self.screenHidden or self.camera) then return false end
    set.hinted = true
    print((L["MSG_PREFIX"] or "QuestMaster:") .. " " .. L["DIALOGUE_FIRST_HINT"])
    return true
end

function D:CameraStyle()
    local style = Settings().cameraStyle
    if style == "close" or style == "none" then return style end
    return "cinematic"
end

-- The game's warning about a test setting, if it shows one: it is ours and put back after.
-- 3.12.4: it flashed up for a moment at every talk (the author's screenshot). Now closed in the very
-- call that opens it (a hook on StaticPopup_Show), so it is never drawn - and only while QuestMaster
-- itself sets the camera (D.quietUntil), never a warning for a setting the player made.
D.QUIET_SECONDS = 1.5
local function Now() return (G("GetTime") and Call(G("GetTime"))) or 0 end
local function QuietWarning()
    if StaticPopup_Hide then pcall(StaticPopup_Hide, "EXPERIMENTAL_CVAR_WARNING") end
end
function D:WatchWarning()
    if self.warningHooked or not (hooksecurefunc and G("StaticPopup_Show")) then return end
    self.warningHooked = true
    hooksecurefunc("StaticPopup_Show", function(which)
        if which == "EXPERIMENTAL_CVAR_WARNING" and (D.quietUntil or 0) > Now() then QuietWarning() end
    end)
end
-- Our camera settings, the warning kept quiet for them
function D:SetCameraCVar(name, value)
    self:WatchWarning()
    self.quietUntil = Now() + self.QUIET_SECONDS
    Call(G("SetCVar"), name, tostring(value))
    QuietWarning()
end

function D:CameraIn()
    if Settings().camera ~= true or self.camera or Locked() or InInstance() then return false end
    if self:CameraStyle() == "none" then return false end
    local now = Call(G("GetCameraZoom"))
    if type(now) ~= "number" then return false end
    local cinematic = self:CameraStyle() == "cinematic"
    local target = tonumber(Settings().cameraDistance) or (cinematic and self.CINEMATIC_DISTANCE or self.CAMERA_DISTANCE)
    local camera = {}
    if now > target + self.CAMERA_MARGIN then
        camera.from = now
        Call(G("CameraZoomIn"), now - target)
        -- 3.12.5: once more a moment later, should the game have taken only a part of it
        if C_Timer and C_Timer.After then
            C_Timer.After(0.4, function()
                if D.camera ~= camera then return end
                local later = Call(G("GetCameraZoom"))
                if type(later) == "number" and later > target + D.CAMERA_MARGIN then Call(G("CameraZoomIn"), later - target) end
            end)
        end
    end
    if cinematic then
        -- the window on the right: the camera right of the character, so both stand left of it
        local side = Settings().side == "left" and -1 or 1
        camera.cvars = {}
        for _, set in ipairs(self.CINEMATIC_CVARS) do
            local old = Call(G("GetCVar"), set[1])
            if old ~= nil then
                camera.cvars[#camera.cvars + 1] = {set[1], old}
                self:SetCameraCVar(set[1], set.side and (set[2] * side) or set[2])
            end
        end
        if #camera.cvars == 0 then camera.cvars = nil end
    end
    if camera.from == nil and camera.cvars == nil then return false end
    self.camera = camera
    return true
end

function D:CameraOut()
    local camera = self.camera
    if not camera then return false end
    self.camera = nil
    if camera.from then
        local now = Call(G("GetCameraZoom"))
        if type(now) == "number" and camera.from > now then Call(G("CameraZoomOut"), camera.from - now) end
    end
    for _, set in ipairs(camera.cvars or {}) do
        self:SetCameraCVar(set[1], set[2])
    end
    return true
end

-- The talk is over (or cannot go on like this): all as it was
function D:EndScene(now)
    self:ShowScreen(now)
    self:CameraOut()
end

-- ============================================================================
-- Talks begin and end
-- ============================================================================

local READERS = {
    GOSSIP_SHOW = "ReadGossip", QUEST_GREETING = "ReadGreeting", QUEST_DETAIL = "ReadDetail",
    QUEST_PROGRESS = "ReadProgress", QUEST_COMPLETE = "ReadComplete",
    ITEM_TEXT_READY = "ReadBook",        -- 2.98.0: books, letters, notes, plaques
}

function D:Show(event)
    local reader = READERS[event]
    if not reader then return false end
    if not self:Enabled() then
        -- offered once, at a quest offered, while it is off
        if event == "QUEST_DETAIL" and QM.ShowTip and G("QuestFrame") then pcall(QM.ShowTip, QM, "dialogue", G("QuestFrame")) end
        return false
    end
    -- books in the window too unless chosen otherwise (the game's book frame then)
    if reader == "ReadBook" and Settings().books == false then return false end
    local ok, page = pcall(self[reader], self)
    if not (ok and page) then
        -- the game's own frame then - under a faded screen it would not be seen
        self:UntuckAll()
        pcall(self.EndScene, self, true)
        return false
    end
    if page.kind ~= "complete" or not (self.page and self.page.kind == "complete") then self.choice = nil end
    -- 3.2.0: with a controller the cursor starts on the first choice
    self.cursor = (self:PadOn() and page.options and #page.options > 0) and 1 or nil
    self.page = page
    self.closing = nil
    local shown, err = pcall(self.Render, self, page)
    if not (shown and err) then
        -- the game's own frame then, for this talk
        self.page = nil
        if self.frame then self.frame:Hide() end
        self:UntuckAll()
        pcall(self.EndScene, self, true)
        return false
    end
    self:Tuck(GameFrame(page.kind))
    -- 2.97.0: the scene, when chosen (a book has no one to come closer to)
    pcall(self.HideScreen, self)
    if page.kind ~= "book" then pcall(self.CameraIn, self) end
    pcall(self.FirstHint, self)
    -- 3.14.1: a page within the scene's grace: the scene goes on
    self.sceneEnding = nil
    -- a book's voice: QuestMaster's reader takes the same page a moment later
    if page.kind == "book" and C_Timer and C_Timer.After then
        C_Timer.After(0.2, function() if D.page == page and D.frame and D.frame:IsShown() then pcall(D.Render, D, page, true) end end)
    end
    return true
end

-- The game closes a frame between two pages of one talk (the gossip, then the
-- quest): the window waits a moment before it goes
D.SCENE_GRACE = 0.8      -- 3.14.1: seconds the scene waits for the talk's next page
function D:Close()
    self.closing = true
    local function Done()
        if not D.closing then return end
        D.closing = nil
        D.page = nil
        D.typing = nil
        if D.frame then D.frame:Hide() end
        D:UntuckAll()
        -- 3.14.1: the screen and the camera a moment later - the next page of the same talk (a hand-in's
        -- reward after its progress) can take longer than the window's wait, and the camera went out and
        -- in again (a player: "keeps zooming in and out on quest hand ins")
        local token = {}
        D.sceneEnding = token
        local function End()
            if D.sceneEnding ~= token or D.page then return end
            D.sceneEnding = nil
            pcall(D.EndScene, D)
            -- 3.1.1: and once the fade back has had its time, the screen as it was
            if C_Timer and C_Timer.After then
                C_Timer.After(D.FADE_TIME + 0.3, function() pcall(D.CheckScreen, D) end)
            end
        end
        if C_Timer and C_Timer.After then C_Timer.After(D.SCENE_GRACE, End) else End() end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0.15, Done) else Done() end
end

function D:OnEvent(event)
    if event == "GOSSIP_CLOSED" or event == "QUEST_FINISHED" then
        -- (a book has its own end; a story from the compendium is no talk)
        if self.page and self.page.kind ~= "book" and self.page.kind ~= "story" then self:Close() end
        return
    end
    if event == "ITEM_TEXT_CLOSED" then
        if self.page and self.page.kind == "book" then self:Close() end
        return
    end
    if event == "QUEST_ITEM_UPDATE" then
        if self.page and self.page.rewards and self.frame and self.frame:IsShown() then
            local reader = self.page.kind == "detail" and "ReadDetail" or (self.page.kind == "complete" and "ReadComplete")
            if reader then
                local ok, page = pcall(self[reader], self)
                if ok and page then self.page = page; pcall(self.Render, self, page, true) end
            end
        end
        return
    end
    if event == "PLAYER_REGEN_DISABLED" then
        -- every key goes to the game in a fight: handed back here while the game still allows it (keys
        -- are handed back on every release anyway; a blocked call would only be an error)
        local locked = InCombatLockdown and InCombatLockdown()
        if not locked and self.frame and self.frame.SetPropagateKeyboardInput then
            pcall(self.frame.SetPropagateKeyboardInput, self.frame, true)
        end
        -- the screen at once: a fight is no time for a faded screen (the camera stays: it is the player's now)
        pcall(self.ShowScreen, self, true)
        return
    end
    if event == "PLAYER_LOGOUT" then
        pcall(self.EndScene, self, true)
        return
    end
    self:Show(event)
end

-- Switched on or off in the settings
function D:Apply()
    if not self:Enabled() then
        self.page = nil
        if self.frame then self.frame:Hide() end
        self:UntuckAll()
        pcall(self.EndScene, self, true)
    elseif Settings().hideUI ~= true then
        pcall(self.ShowScreen, self, true)
    end
    if Settings().camera ~= true then pcall(self.CameraOut, self) end
end

-- 3.1.0: a story from the compendium (Modules\Compendium.lua) on the window - also while the
-- window is off for the game's talks: it only shows the words, its button plays them again
function D:ShowStory(entry)
    if type(entry) ~= "table" then return false end
    local page = {kind = "story", npc = entry.title or "", title = entry.sub or "", text = entry.text or "",
        icon = entry.icon, paper = entry.paper, play = entry.play}
    self.page = page
    self.choice = nil
    local ok, shown = pcall(self.Render, self, page)
    return ok and shown == true
end

-- A page to look at without an NPC (Settings > Appearance > Dialogue window > Preview)
function D:Preview()
    local page = {kind = "detail", npc = L["DIALOGUE_PREVIEW_NPC"], title = L["DIALOGUE_PREVIEW_TITLE"],
        text = L["DIALOGUE_PREVIEW_TEXT"], objectives = L["DIALOGUE_PREVIEW_GOAL"],
        rewards = {choices = {}, items = {}, money = 4500, xp = 1250}, preview = true}
    self.page = page
    self.choice = nil
    local ok = pcall(self.Render, self, page)
    if ok and self.frame then
        -- a preview does nothing at all: its buttons only close it
        self.previewing = true
    end
    return ok
end

local realPrimary = D.DoPrimary
function D:DoPrimary()
    if self.page and self.page.preview then self.page = nil; if self.frame then self.frame:Hide() end return true end
    return realPrimary(self)
end

if CreateFrame then
    local events = CreateFrame("Frame")
    for _, event in ipairs({"GOSSIP_SHOW", "GOSSIP_CLOSED", "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS",
        "QUEST_COMPLETE", "QUEST_FINISHED", "QUEST_ITEM_UPDATE", "PLAYER_REGEN_DISABLED", "PLAYER_LOGOUT",
        "ITEM_TEXT_READY", "ITEM_TEXT_CLOSED"}) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event) pcall(D.OnEvent, D, event) end)
end
