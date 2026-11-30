--[[
    QuestMaster - books, letters and plaques read aloud (2.91.0)
    ------------------------------------------------------------
    A book, a note, a letter or a plaque the character opens is read aloud, page
    after page, while the pages are turned. The voices and the book data are in
    the optional pack QuestMaster_Voices_BooksLetters (Tools\build_readables_pack.py,
    from Spoken Audio: Readables and Spoken Readables by Rusty Key, MIT); the book
    text is Blizzard's. The pack is loaded the first time a book is opened.

    Taken from Spoken Readables (MIT, Copyright (c) 2026 Rusty Key - the text is
    in Licenses\Spoken-MIT.txt), ported to QuestMaster:
      * the checksum of a page and how its text is normalised first - these must
        agree with the pack's exporter byte for byte (Sum, Normalise, Unmark)
      * which page is on screen: title + number + checksum, the checksum alone,
        the words around the player's name/class tokens, the item or object that
        opened it, the title + number + most of the words; else nothing
      * what opened the book: a used bag item, an object under the mouse, the
        interact key's object, the item behind the "npc" unit
      * mail is never read (another player's letter in a narrator's voice)

    Played through QuestMaster's own voice queue (Modules\Voice.lua): a book is one
    line in it, each page putting the next at the head as it ends (onEnd), so Skip
    skips the rest of the book. Turning to a page that is coming changes nothing;
    turning back reads again from there. Spoken Readables installed: it reads the
    books, QuestMaster stays quiet.

    Settings > Voice, card "Books and letters" (profile.readables).
    Nothing here has been seen in a game client.
]]

local addonName, QM = ...
local L = QM.L

local R = {}
QM.Readables = R

R.PACK = "QuestMaster_Voices_BooksLetters"
R.SOUNDS = "Interface\\AddOns\\QuestMaster_Voices_BooksLetters\\Sounds\\"
R.FRESH = 10        -- seconds a use or a hover still counts as what opened the book
R.SAME_WORDS = 0.6  -- the share of words two texts must share to be one page
R.NEAR_EXACT = 0.9  -- close enough that the next-page arrow is not asked

local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function Plain(v) if Secret(v) then return nil end return v end

function R:Settings()
    local p = QM.db and QM.db.profile
    return (p and p.readables) or {}
end

function R:IsOn() return self:Settings().enabled ~= false end

-- Spoken Readables reads them itself: QuestMaster stays quiet
function R:OtherReader()
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or _G.IsAddOnLoaded
    if not loaded then return false end
    local ok, on = pcall(loaded, "Spoken_Readables")
    return ok and on and true or false
end

-- ----------------------------------------------------------------------------
-- The pack
-- ----------------------------------------------------------------------------

function R:Pack()
    local packs = _G.QuestMasterVoicePacks
    return packs and packs.Readables or nil
end

function R:Data() return _G.QuestMasterReadablesData end

function R:LoadPack()
    if self:Pack() and self:Data() then return true end
    if self.loadTried then return false end
    self.loadTried = true
    local load = (C_AddOns and C_AddOns.LoadAddOn) or _G.LoadAddOn
    if load then pcall(load, self.PACK) end
    return self:Pack() ~= nil and self:Data() ~= nil
end

function R:Installed()
    if self:Pack() then return true end
    local info = (C_AddOns and C_AddOns.GetAddOnInfo) or _G.GetAddOnInfo
    if not info then return false end
    local ok, name, _, _, loadable, reason = pcall(info, self.PACK)
    return ok and name ~= nil and (loadable or reason == "DEMAND_LOADED") and true or false
end

-- ----------------------------------------------------------------------------
-- The checksum (Spoken Readables' Checksum.lua: must match the exporter exactly)
-- ----------------------------------------------------------------------------

local MODULUS, FACTOR = 2147483647, 31

local function Sum(text)
    local sum = #text % MODULUS
    for i = 1, #text do
        sum = (sum * FACTOR + text:byte(i)) % MODULUS
    end
    return sum
end
R.Sum = Sum

local MARKUP = {html = true, body = true, p = true, br = true, img = true, a = true, span = true, b = true,
    h1 = true, h2 = true, h3 = true, h4 = true, h5 = true, h6 = true}
local ENTITIES = {amp = "&", quot = "\"", apos = "'", nbsp = " "}

local function IsMarkup(name) return MARKUP[name:lower()] == true end

local function Sub(text, pattern, with) return (text:gsub(pattern, with)) end

local function Unmark(text)
    text = Sub(text, "[ \t\n\r\f\v]+", " ")
    text = Sub(text, "<(/?)([%w_]+)[^>]*>", function(slash, name)
        if not IsMarkup(name) then return nil end
        name = name:lower()
        if (slash == "" and name == "br") or (slash == "/" and (name == "p" or name:find("^h%d$"))) then
            return "\n"
        end
        return ""
    end)
    text = Sub(text, "&(%a+);", function(name) return ENTITIES[name] end)
    text = Sub(text, " +", " ")
    text = Sub(text, " \n", "\n")
    text = Sub(text, "\n ", "\n")
    text = Sub(text, "^ ", "")
    text = Sub(text, " $", "")
    while text:find("\n\n\n") do text = Sub(text, "\n\n\n", "\n\n") end
    text = Sub(text, "^\n+", "")
    text = Sub(text, "\n+$", "")
    return text
end

local function IsSigned(text)
    for _, name in text:gmatch("<(/?)([%w_]+)[^>]*>") do
        if IsMarkup(name) then return true end
    end
    return false
end

-- The form the exporter hashes. keepMarkup: before a signed page's HTML is laid out
function R.Normalise(text, keepMarkup)
    text = Sub(text, "\r\n", "\n")
    text = Sub(text, "\r", "\n")
    text = Sub(text, "%$[Bb]", "\n")
    text = Sub(text, "[ \t]+\n", "\n")
    text = Sub(text, "[ \t]+$", "")
    while text:find("\n\n\n") do text = Sub(text, "\n\n\n", "\n\n") end
    text = Sub(text, "^%s+", "")
    text = Sub(text, "%s+$", "")
    if not keepMarkup and IsSigned(text) then text = Unmark(text) end
    return text
end

function R.ChecksumOf(text)
    if type(text) ~= "string" then return 0 end
    return Sum(R.Normalise(text))
end

-- A signed page's checksum over its HTML; nil for any other page
function R.MarkedChecksumOf(text)
    if type(text) ~= "string" then return nil end
    local marked, plain = R.Normalise(text, true), R.Normalise(text)
    return marked ~= plain and Sum(marked) or nil
end

-- ----------------------------------------------------------------------------
-- Which page is on screen (Spoken Readables' Reader.lua)
-- ----------------------------------------------------------------------------

-- Mail: a creator (a player's name), or the mailbox open
function R:IsMail()
    if _G.ItemTextGetCreator and Plain(_G.ItemTextGetCreator()) then return true end
    local mail = _G.MailFrame
    return (mail and mail.IsShown and mail:IsShown()) and true or false
end

local function Find(data, title, number, checksum)
    local byTitle = title and data.index and data.index[title]
    local byNumber = byTitle and byTitle[number]
    local found = byNumber and byNumber[checksum]
    if found then return found end
    return data.loose and data.loose[checksum]
end

local PLAYER_TOKEN = "%$[nNcCrR]"
local GENDER_TOKEN = "%$[gG]([^:;]*):([^;]*);"

local function Unmarked(text) return (text:gsub("%$[Bb]", " ")):lower() end
local function Flat(text) return (Unmarked(text):gsub("[^%w\128-\255]", "")) end

-- The pages that hold a token, as the words between the tokens, once per side of a $g
function R:TokenPages()
    if self.tokenPages then return self.tokenPages end
    local pages = {}
    local data = self:Data()
    for pageId, place in pairs(data and data.pages or {}) do
        local text = place.text
        if type(text) == "string" and (text:find(PLAYER_TOKEN) or text:find(GENDER_TOKEN)) then
            for side = 1, 2 do
                local said = text:gsub(GENDER_TOKEN, function(male, female) return side == 1 and male or female end)
                local pieces = {}
                for piece in (said .. "$N"):gmatch("(.-)" .. PLAYER_TOKEN) do pieces[#pieces + 1] = Flat(piece) end
                pages[#pages + 1] = {id = pageId, pieces = pieces}
            end
        end
    end
    self.tokenPages = pages
    return pages
end

local function Fits(flat, pieces)
    local first, last = pieces[1], pieces[#pieces]
    if #pieces == 1 then return flat == first end
    if flat:sub(1, #first) ~= first then return false end
    local pos = #first + 1
    for i = 2, #pieces - 1 do
        local _, finish = flat:find(pieces[i], pos, true)
        if not finish then return false end
        pos = finish + 1
    end
    return #flat - #last + 1 >= pos and (last == "" or flat:sub(-#last) == last)
end

-- The one page whose text, its tokens filled in, is the text on screen; nil for none or several
function R:TokenPageOf(text)
    local flat, found = Flat(text), nil
    for _, page in ipairs(self:TokenPages()) do
        if Fits(flat, page.pieces) then
            if found and found ~= page.id then return nil end
            found = page.id
        end
    end
    return found
end

local function PageAt(data, bookId, number)
    local book = data.books and data.books[bookId]
    for _, pageId in ipairs(book and book.pages or {}) do
        local place = data.pages[pageId]
        if place and place.number == number then return pageId end
    end
end

local function Words(text)
    local words, count = {}, 0
    for word in Unmarked(text):gmatch("[%w\128-\255]+") do
        if not words[word] then words[word], count = true, count + 1 end
    end
    return words, count
end

local function Overlap(a, aCount, b, bCount)
    if aCount == 0 or bCount == 0 then return 0 end
    local shared = 0
    for word in pairs(a) do if b[word] then shared = shared + 1 end end
    return shared / math.max(aCount, bCount)
end

local function Score(data, pageId, screen, screenCount)
    local place = data.pages[pageId]
    if not place or type(place.text) ~= "string" then return 0 end
    return Overlap(screen, screenCount, Words(place.text))
end

local function Closest(data, pageIds, screen, screenCount, fits)
    local best, bestScore
    for _, pageId in pairs(pageIds or {}) do
        local score = Score(data, pageId, screen, screenCount)
        if score >= R.SAME_WORDS and (not fits or fits(pageId, score)) and (not best or score > bestScore
            or (score == bestScore and pageId < best)) then
            best, bestScore = pageId, score
        end
    end
    return best
end

-- The page at `number` of the book what opened the frame holds. Not where the title
-- on screen is another known book's: the candidate was touched before, not clicked.
function R:OwnerPageOf(title, number, text)
    local data = self:Data()
    local owners = data and data.owners
    if not owners then return nil end
    local screen, screenCount = Words(text)
    for _, opener in ipairs(self.openedBy or {}) do
        local bookId = owners[opener.kind] and owners[opener.kind][opener.id]
        local book = bookId and data.books[bookId]
        local pageId = book and PageAt(data, bookId, number)
        if pageId and (not title or title == book.title or not (data.index and data.index[title])) then
            if Score(data, pageId, screen, screenCount) < self.SAME_WORDS then
                return Closest(data, book.pages, screen, screenCount) or pageId
            end
            return pageId
        end
    end
end

-- The page with this title and number whose words are mostly the ones on screen
-- (or the numbers either side, for a server whose chain skips or adds a page)
function R:TitlePageOf(title, number, text)
    local data = self:Data()
    local byTitle = title and data and data.index and data.index[title]
    if not byTitle then return nil end
    local hasNext = _G.ItemTextHasNextPage and Plain(_G.ItemTextHasNextPage())
    local screen, screenCount = Words(text)
    local function At(at)
        return Closest(data, byTitle[at], screen, screenCount, function(pageId, score)
            local book = data.books[data.pages[pageId].book]
            return book and (hasNext == nil or hasNext == (at < #book.pages) or score >= self.NEAR_EXACT)
        end)
    end
    return At(number) or At(number - 1) or At(number + 1)
end

-- The page id the client is showing, or nil
function R:PageOnScreen()
    local data = self:Data()
    if not data or self:IsMail() then return nil end
    local text = _G.ItemTextGetText and Plain(_G.ItemTextGetText())
    if type(text) ~= "string" or text == "" then return nil end
    local title = _G.ItemTextGetItem and Plain(_G.ItemTextGetItem())
    local number = (_G.ItemTextGetPage and Plain(_G.ItemTextGetPage())) or 1
    for _, checksum in ipairs({self.ChecksumOf(text), self.MarkedChecksumOf(text)}) do
        local found = Find(data, title, number, checksum)
        if found then return found, text, title end
    end
    local found = self:TokenPageOf(text) or self:OwnerPageOf(title, number, text) or self:TitlePageOf(title, number, text)
    return found, text, title
end

-- ----------------------------------------------------------------------------
-- What opened the book (Spoken Readables' Opener.lua)
-- ----------------------------------------------------------------------------

function R.ObjectEntryOf(guid)
    guid = Plain(guid)
    local entry = type(guid) == "string" and guid:match("^GameObject%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    return entry and tonumber(entry) or nil
end

function R.ItemIdOfGuid(guid)
    guid = Plain(guid)
    if type(guid) ~= "string" or not guid:match("^Item%-") then return nil end
    local getId = (_G.C_Item and _G.C_Item.GetItemIDByGUID) or _G.GetItemIDByGUID
    if not getId then return nil end
    local ok, itemId = pcall(getId, guid)
    itemId = ok and Plain(itemId) or nil
    return type(itemId) == "number" and itemId or nil
end

local function Now() return GetTime and GetTime() or 0 end

function R:NoteOpener(kind, id)
    id = Plain(id)
    if type(id) ~= "number" then return end
    self.openers = self.openers or {}
    self.openers[kind] = {kind = kind, id = id, at = Now()}
end

function R:NoteSoftInteract(guid)
    local entry = self.ObjectEntryOf(guid)
    self.softObject = entry and {kind = "object", id = entry} or nil
end

-- The frame opens: the fresh candidates, the latest first
function R:OnTextBegin()
    local now, fresh = Now(), {}
    for _, opener in pairs(self.openers or {}) do
        if now - opener.at <= self.FRESH then fresh[#fresh + 1] = opener end
    end
    table.sort(fresh, function(a, b) return a.at > b.at end)
    if self.softObject then fresh[#fresh + 1] = self.softObject end
    local itemId = _G.UnitGUID and self.ItemIdOfGuid(_G.UnitGUID("npc"))
    if itemId then
        local already = false
        for _, opener in ipairs(fresh) do
            if opener.kind == "item" and opener.id == itemId then already = true break end
        end
        if not already then table.insert(fresh, 1, {kind = "item", id = itemId, at = now}) end
    end
    self.openers = nil
    self.openedBy = fresh
end

function R:SetupOpeners()
    if self.openersSetUp then return end
    self.openersSetUp = true
    local container = _G.C_Container
    if container and container.UseContainerItem and container.GetContainerItemID and hooksecurefunc then
        hooksecurefunc(container, "UseContainerItem", function(bag, slot)
            pcall(R.NoteOpener, R, "item", container.GetContainerItemID(bag, slot))
        end)
    elseif _G.UseContainerItem and _G.GetContainerItemLink and hooksecurefunc then
        hooksecurefunc("UseContainerItem", function(bag, slot)
            local link = _G.GetContainerItemLink and _G.GetContainerItemLink(bag, slot)
            local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
            pcall(R.NoteOpener, R, "item", id)
        end)
    end
    local processor = _G.TooltipDataProcessor
    local object = _G.Enum and _G.Enum.TooltipDataType and _G.Enum.TooltipDataType.Object
    if processor and processor.AddTooltipPostCall and object then
        processor.AddTooltipPostCall(object, function(_, data)
            pcall(R.NoteOpener, R, "object", R.ObjectEntryOf(data and data.guid))
        end)
    end
end

-- ----------------------------------------------------------------------------
-- Reading a book
-- ----------------------------------------------------------------------------

function R:Place(pageId)
    local data = self:Data()
    local place = data and pageId and data.pages[pageId]
    if not place then return nil, nil end
    return place.book, place.number
end

function R:PagesFrom(pageId)
    local data = self:Data()
    local bookId = self:Place(pageId)
    local book = bookId and data.books[bookId]
    local rest, found = {}, false
    for _, id in ipairs(book and book.pages or {}) do
        if id == pageId then found = true end
        if found then rest[#rest + 1] = id end
    end
    return rest
end

function R:Clip(pageId)
    local pack = self:Pack()
    return pack and pack.pages and pack.pages[pageId] or nil
end

-- The words the narrator says: the player's name and class "adventurer", the race "traveler"
local SAID = {n = "adventurer", c = "adventurer", r = "traveler"}
function R.SaidTokens(text)
    text = text:gsub(GENDER_TOKEN, function(male) return (male:gsub("^%s*(.-)%s*$", "%1")) end)
    return (text:gsub("()%$([nNcCrR])(%a?)", function(at, token, glued)
        if glued ~= "" then return nil end
        local word = SAID[token:lower()]
        local before = text:sub(1, at - 1)
        if before:find("^[%s\"']*$") or before:find("[%.!?\n][%s\"']*$") then
            word = word:sub(1, 1):upper() .. word:sub(2)
        end
        return word
    end))
end

-- What the bar shows of a page: on an English client the book's words, else the page as shown
local function Caption(self, pageId, screenText)
    local data = self:Data()
    local place = data and data.pages[pageId]
    local english = (GetLocale and GetLocale() or "enUS"):sub(1, 2) == "en"
    local text = place and place.text
    if english and type(text) == "string" and text ~= "" then
        text = self.SaidTokens(text):gsub("%$[Bb]", "\n")
        return text
    end
    if type(screenText) == "string" and screenText ~= "" then
        return (screenText:gsub("\r\n?", "\n"):gsub("%$[Bb]", "\n"):gsub("<[^>]+>", " "):gsub("[ \t]+", " "))
    end
    return text
end

function R:Entry(pageId, rest, title, screenText)
    local clip = self:Clip(pageId)
    if not clip then return nil end
    local data = self:Data()
    local bookId = self:Place(pageId)
    local book = bookId and data.books[bookId]
    return {
        path = self.SOUNDS .. clip[1] .. ".mp3", length = clip[2], file = "readable:" .. pageId,
        kind = "readable", pageId = pageId, book = bookId, rest = rest or {},
        speaker = L["READABLES_NARRATOR"], title = title or (book and book.title), text = Caption(self, pageId, screenText),
        onEnd = function(entry) R:Continue(entry) end,
    }
end

-- A page ended on its own: the next page with a clip goes to the head of the queue
function R:Continue(entry)
    local Voice = QM.Voice
    local rest = entry.rest or {}
    while #rest > 0 do
        local id = table.remove(rest, 1)
        local nextEntry = self:Entry(id, rest, entry.title)
        if nextEntry then
            if Voice and Voice.Continue then Voice:Continue(nextEntry) end
            return nextEntry
        end
    end
    return nil
end

-- Every entry of the voice queue that is a page, the one speaking first
local function Pages()
    local Voice, list = QM.Voice, {}
    if not Voice then return list end
    if Voice.current and Voice.current.kind == "readable" then list[#list + 1] = Voice.current end
    for _, waiting in ipairs(Voice.queue or {}) do
        if waiting.kind == "readable" then list[#list + 1] = waiting end
    end
    return list
end

-- The page is speaking, waiting, or still to come in its book's reading
function R:IsComing(pageId)
    for _, entry in ipairs(Pages()) do
        if entry.pageId == pageId then return true end
        for _, id in ipairs(entry.rest or {}) do if id == pageId then return true end end
    end
    return false
end

function R:IsNarrating(bookId)
    if not bookId then return false end
    for _, entry in ipairs(Pages()) do if entry.book == bookId then return true end end
    return false
end

-- Stop a book's reading and nothing else (a quest line may be waiting too)
function R:StopBook(bookId)
    local Voice = QM.Voice
    if not (Voice and bookId) then return end
    local kept = {}
    for _, waiting in ipairs(Voice.queue or {}) do
        if not (waiting.kind == "readable" and waiting.book == bookId) then kept[#kept + 1] = waiting end
    end
    Voice.queue = kept
    if Voice.current and Voice.current.kind == "readable" and Voice.current.book == bookId then
        Voice:Skip()
    elseif Voice.Changed then
        Voice:Changed()
    end
end

function R:ReadBooks()
    local char = QM.db and QM.db.char
    if not char then self.memory = self.memory or {} return self.memory end
    char.readablesRead = char.readablesRead or {}
    return char.readablesRead
end

function R:HasRead(bookId) return bookId ~= nil and self:ReadBooks()[bookId] == true end

function R:ForgetRead()
    -- 3.1.0: the compendium keeps what was read (Modules\Compendium.lua)
    if QM.Compendium and QM.Compendium.Keep then pcall(QM.Compendium.Keep, QM.Compendium, "books") end
    local char = QM.db and QM.db.char
    if char then char.readablesRead = {} else self.memory = {} end
end

-- Read from this page on (the rest of the book with "whole book" on). Returns the pages queued.
function R:ReadFrom(pageId, title, screenText)
    local Voice = QM.Voice
    if not (Voice and Voice.Say and pageId and self:LoadPack()) then return 0 end
    local pages = self:PagesFrom(pageId)
    if #pages == 0 then pages = {pageId} end
    local whole = self:Settings().wholeBook ~= false
    local first, rest, count = nil, {}, 0
    for i, id in ipairs(pages) do
        if i > 1 and not whole then break end
        if self:Clip(id) then
            count = count + 1
            if first then rest[#rest + 1] = id else first = id end
        end
    end
    if not first then return 0 end
    local entry = self:Entry(first, rest, title, first == pageId and screenText or nil)
    if not (entry and Voice:Say(entry, true)) then return 0 end
    self:ReadBooks()[entry.book or first] = true
    return count
end

-- The page on screen changed: keep the reading pointed at it
function R:SyncTo(pageId, title, screenText)
    if not pageId or self:IsComing(pageId) then return 0 end
    local bookId = self:Place(pageId)
    if self:IsNarrating(bookId) then self:StopBook(bookId) end
    return self:ReadFrom(pageId, title, screenText)
end

-- ITEM_TEXT_READY: a page is there (on open and on every turn)
function R:OnTextReady()
    if self:IsOn() and not self:OtherReader() and not self:Installed() then
        -- 2.93.0: nothing to read it with: the tip for the pack, once per account (never for mail)
        -- 2.98.0: beside QuestMaster's dialogue window when it shows the book (the game's frame is tucked away)
        local beside = _G.ItemTextFrame
        local Dialogue = QM.Dialogue
        local d = QM.db and QM.db.profile and QM.db.profile.dialogue
        if Dialogue and Dialogue:Enabled() and not (d and d.books == false) and Dialogue.frame then beside = Dialogue.frame end
        if QM.ShowTip and beside and not self:IsMail() then pcall(QM.ShowTip, QM, "books", beside) end
    end
    if not self:IsOn() or self:OtherReader() or not self:LoadPack() then self:RefreshButton() return 0 end
    local pageId, text, title = self:PageOnScreen()
    self.lastPage, self.lastText, self.lastTitle = pageId, text, title
    local queued = 0
    local s = self:Settings()
    if pageId and s.auto ~= false then
        local bookId = self:Place(pageId)
        if not (s.once == true and self:HasRead(bookId) and not self:IsNarrating(bookId)) then
            queued = self:SyncTo(pageId, title, text)
        end
    end
    self:RefreshButton()
    return queued
end

function R:OnTextClosed()
    local bookId = self:Place(self.lastPage)
    self.lastPage, self.lastText, self.lastTitle = nil, nil, nil
    self.openedBy = nil
    if bookId and self:Settings().stopOnClose == true then self:StopBook(bookId) end
end

-- The button on the book: read this page (and on), or stop the book
function R:ToggleCurrent()
    local bookId = self:Place(self.lastPage)
    if bookId and self:IsNarrating(bookId) then
        self:StopBook(bookId)
    elseif self.lastPage then
        self:SyncTo(self.lastPage, self.lastTitle, self.lastText)
    end
    self:RefreshButton()
end

-- ----------------------------------------------------------------------------
-- The button on the book frame
-- ----------------------------------------------------------------------------

local PLAY_ART, STOP_ART = "Interface\\AddOns\\QuestMaster\\Media\\Icons\\play", "Interface\\AddOns\\QuestMaster\\Media\\Icons\\stop"

function R:MakeButton()
    if self.button then return self.button end
    local frame = _G.ItemTextFrame
    if not (frame and CreateFrame) then return nil end
    local UI = QM.UI
    local b
    if UI and UI.HeaderButton then
        b = UI.HeaderButton(frame, PLAY_ART, L["READABLES_BUTTON"], L["READABLES_BUTTON_DESC"], function() R:ToggleCurrent() end)
    else
        b = CreateFrame("Button", nil, frame)
        b:SetSize(18, 18)
        b.tex = b:CreateTexture(nil, "ARTWORK")
        b.tex:SetAllPoints()
        b.tex:SetTexture(PLAY_ART)
        b:SetScript("OnClick", function() R:ToggleCurrent() end)
    end
    b:SetSize(22, 22)
    b:SetFrameLevel((frame.GetFrameLevel and frame:GetFrameLevel() or 1) + 10)
    local close = frame.CloseButton or _G.ItemTextCloseButton
    b:ClearAllPoints()
    if close and close.GetObjectType then
        b:SetPoint("RIGHT", close, "LEFT", -4, 0)
    else
        b:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -30, -4)
    end
    self.button = b
    return b
end

function R:RefreshButton()
    local wanted = self:IsOn() and self:Settings().button ~= false and not self:OtherReader()
        and self.lastPage ~= nil and self:Clip(self.lastPage) ~= nil
    local b = wanted and self:MakeButton() or self.button
    if not b then return end
    if not wanted then b:Hide() return end
    local speaking = self:IsNarrating(self:Place(self.lastPage))
    if b.tex then b.tex:SetTexture(speaking and STOP_ART or PLAY_ART) end
    b:Show()
end

-- ----------------------------------------------------------------------------
-- Start
-- ----------------------------------------------------------------------------

function R:OnEvent(event, ...)
    if event == "ITEM_TEXT_BEGIN" then
        self:OnTextBegin()
    elseif event == "ITEM_TEXT_READY" then
        self:OnTextReady()
    elseif event == "ITEM_TEXT_CLOSED" then
        self:OnTextClosed()
    elseif event == "PLAYER_SOFT_INTERACT_CHANGED" then
        self:NoteSoftInteract(select(2, ...))
    elseif event == "PLAYER_ENTERING_WORLD" then
        self:SetupOpeners()
    end
end

function R:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"ITEM_TEXT_BEGIN", "ITEM_TEXT_READY", "ITEM_TEXT_CLOSED", "PLAYER_SOFT_INTERACT_CHANGED",
            "PLAYER_ENTERING_WORLD"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event, ...) pcall(R.OnEvent, R, event, ...) end)
    self.frame = frame
end

R:Initialize()
