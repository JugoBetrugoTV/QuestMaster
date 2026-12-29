-- Run from the repository root with Lua 5.1. No WoW installation required.
local QM = {QL = {}}
local function loadModule(path)
    assert(loadfile(path .. ".lua"))("QuestMaster", QM)
end

function LibStub() return {NewAddon = function() return {} end} end
SOUNDKIT, StaticPopupDialogs = {}, {}
date, time = os.date, os.time
loadModule("Locales/enUS")
loadModule("Locales/deDE")
QM.L = setmetatable(QM.locales.deDE, {__index = QM.locales.enUS})
loadModule("QuestMaster")
loadModule("Modules/UIKit")
loadModule("Modules/Design")
QM.HBD = {
    distance = 100,
    GetPlayerWorldPosition = function(self) if not self.invalid then return 1, 2, 1 end end,
    GetWorldCoordinatesFromZone = function() return 3, 4, 1 end,
    GetWorldVector = function(self) return 1, self.distance end,
}
loadModule("Modules/Arrow")
loadModule("Modules/QuestTracker")
loadModule("Modules/Hub")
loadModule("Modules/Options")
loadModule("Modules/Dashboard")

do
    local active = {skin = "modern", design = "journal", theme = "teal"}
    local other = {skin = "classic", designs = {journal = {width = 320}}}
    QM.db = {profile = active, profiles = {Main = active, Alt = other}, global = {}}
    QM.ApplyAstralBeta(QM.db, "3.31.0")
    assert(active.skin == "modern" and active.design == "journal")
    QM.ApplyAstralBeta(QM.db, "3.31.0-beta.3")
    QM:ApplySkin(active.skin)
    assert(QM.UI.IsAstral() and active.theme == "teal")
    assert(other.skin == "astral" and other.designs.journal.width == 320)
    active.skin, active.design = "classic", "journal"
    QM.ApplyAstralBeta(QM.db, "3.31.0-beta.4")
    assert(active.skin == "classic" and active.design == "journal")
end

QM.db = {profile = {questHistory = {maxEntries = -1}}, char = {}}
QM:AddToQuestHistory(1, "bad limit", 1, 0, 0)
assert(#QM:GetQuestHistory() == 0)
QM.db.profile.questHistory.maxEntries = 600
for i = 1, 501 do
    QM:AddToQuestHistory(i, "Test [" .. i .. "]", i, 100, i)
    QM:GetQuestHistory()[1].timestamp = i
end
local matches, total = QM.Hub.HistoryList(" TEST [42] ")
assert(#matches == 1 and matches[1].id == 42 and total == 500)
assert(QM:FilteredQuestHistory("", "duration", false)[1].id == 2)
assert(QM:FilteredQuestHistory("", "level", true)[1].id == 501)
assert(QM:GetQuestHistory()[1].id == 501)
QM:ApplyTheme("teal")
assert(QM.OptionsUI.COLORS.gold[1] == QM.currentTheme.accent[1])
assert(QM.OptionsUI.COLORS.gold ~= QM.currentTheme.accent)
local palette = QM.UI.Palette()
QM:ApplySkin("classic")
assert(palette.bgCard[1] == QM.SKINS.classic.bgCard[1])
QM:ApplySkin("modern")
assert(palette.bgCard[1] == QM.SKINS.modern.bgCard[1])
assert(palette.bgCard ~= QM.SKINS.modern.bgCard)

-- Frame double tracks allocations, visibility and input callbacks.
function wipe(t) for k in pairs(t) do t[k] = nil end end
local allocations = 0
local widget = {}
local function noop() end
local meta = {__index = function(_, k)
    if widget[k] then return widget[k] end
    if k:match("^Set") or k:match("^Enable") or k:match("^Register") then return noop end
end}
function CreateFrame(kind, name, parent)
    allocations = allocations + 1
    local f = setmetatable({kind = kind, parent = parent, scripts = {}, visible = true}, meta)
    if parent and parent.capture then table.insert(parent.capture, f) end
    return f
end
function widget:CreateTexture() return CreateFrame("Texture", nil, self) end
function widget:CreateFontString() return CreateFrame("FontString", nil, self) end
function widget:SetScript(k, f) self.scripts[k] = f end
function widget:GetScript(k) return self.scripts[k] end
function widget:HookScript(k, f)
    local old = self.scripts[k]
    self.scripts[k] = function(...) if old then old(...) end f(...) end
end
widget.GetNormalTexture, widget.GetPushedTexture, widget.GetHighlightTexture = noop, noop, noop
function widget:GetFrameLevel() return 1 end
function widget:GetStringHeight() return 12 end
function widget:GetParent() return self.parent end
function widget:UnregisterAllEvents() end
function widget:SetRotation(angle) self.angle = angle end
function widget:SetTexture(path) self.path = path end
function widget:SetText(text) self.caption = text end
function widget:GetText() return self.caption or "" end
function widget:SetSize(w,h) self.w,self.h = w,h end
function widget:SetWidth(w) self.w = w end
function widget:SetHeight(h) self.h = h end
function widget:GetWidth() return self.w or 480 end
function widget:GetHeight() return self.h or 360 end
function widget:GetVerticalScrollRange() return self.range or 0 end
function widget:GetVerticalScroll() return self.scroll or 0 end
function widget:SetVerticalScroll(v) self.scroll = v end
function widget:Show() self.visible = true end
function widget:IsShown() return self.visible end
function widget:SetShown(v) self.visible = v end
function widget:Hide()
    if self.visible and self.scripts.OnHide then self.scripts.OnHide(self) end
    self.visible = false
end
function widget:ClearFocus() self.focus = false end
function widget:SetPoint(point, target, edge, x, y)
    self.points = self.points or {}
    self.points[point] = {target, edge, x, y}
end
function widget:ClearAllPoints() self.points = {} end
function QM:GetFont() return "font" end
local clock = 10
function GetTime() return clock end
QM.sessionStartTime = 1
function QM:GetQuestStats() return {} end
function QM:GetTopQuestZones() return {{name = "Test", count = 1}} end
assert(QM:GetStatsSummary().questsPerHour == 0)
function QM:ZoneProgressList() return {{name = "Test", done = 0, total = 5}} end
UIParent, UISpecialFrames, tinsert = CreateFrame("Frame"), {}, table.insert

-- Skin selection does not override an illustrated design or custom arrow.
local profile = QM.db.profile
profile.arrow, profile.tracker, profile.guide = {}, {}, {}
profile.theme = "teal"
local sky = QM.UI.Horizon(UIParent, 40)
assert(not sky.path)
QM.Design:SelectSkin("astral")
assert(QM.UI.IsAstral() and sky.path:match("Astral.*horizon$"))
assert(QM.UI.Look("cardPad", 3) == 4)
assert(QM.UI.Palette().bgDark[1] == QM.SKINS.astral.bgDark[1])
assert(QM.ArrowTexture():match("Astral.*classic_lance$"))
profile.arrow.style = "classic"
assert(not QM.ArrowTexture():find("Astral"))
profile.arrow.style = nil
for _, name in ipairs({
    "accept", "arrival", "badge_collect", "badge_kill", "badge_use", "bearing",
    "bookmark", "border", "brush", "card", "chapter_rule", "close",
    "control", "days", "destination", "dial", "done", "flag",
    "flare", "focus_off", "focus_on", "folio", "go", "grip",
    "classic_kill", "classic_collect", "classic_use", "classic_explore", "classic_talk", "classic_escort", "classic_done",
    "folio_general", "folio_appearance", "folio_voice", "folio_tracker", "folio_guide", "folio_routes",
    "folio_auto", "folio_map", "folio_journal", "folio_stats", "folio_advanced", "folio_lens",
    "folio_story", "folio_days", "folio_people", "folio_seen", "folio_turn", "folio_gem",
    "folio_tab", "folio_oak", "folio_rule", "folio_spine", "folio_corner", "folio_curl",
    "guild_laurel", "guild_crypt", "guild_hunt", "guild_quill", "guild_shield", "guild_wing",
    "guild_hour", "guild_voice", "guild_road", "guild_satchel", "guild_portrait",
    "guild_slot", "guild_case", "guild_band", "guild_spark", "guild_warning",
    "classic_lance", "classic_crystal", "classic_crest", "classic_counter", "classic_scroll", "classic_light",
    "classic_voice", "classic_tool", "classic_disclosure",
    "classic_panel", "classic_field", "classic_thumb", "classic_check", "classic_ribbon",
    "book_forge", "book_crossing", "book_tab", "book_case", "book_field", "book_button",
    "book_box", "book_check", "book_clasp", "book_ribbon", "book_spine", "book_rule",
    "book_paper", "book_corner", "book_curl",
    "track_dusk", "track_frame", "track_chapter", "track_medal", "track_level", "track_focus",
    "track_ready", "track_rose", "track_vellum", "track_spark", "track_groove",
    "classic_hide", "classic_frame", "classic_title", "classic_zone",
    "classic_paper", "classic_button", "classic_seal", "classic_fold",
    "horizon", "info", "knob", "launcher", "level_ring", "logo",
    "atlas_ask", "atlas_bang", "atlas_daily", "atlas_crest", "atlas_ring", "atlas_focus",
    "atlas_collect", "atlas_kill", "atlas_use", "atlas_explore", "atlas_party", "atlas_trail",
    "mark_elite", "mark_rare",
    "map_halo", "mark_axe", "mark_bag", "mark_gear", "marker_beam", "marker_flare",
    "marker_ground", "marker_pin", "medal_ankh", "medal_anvil", "medal_apple", "medal_arrow",
    "medal_ask", "medal_bang", "medal_book", "medal_coin", "medal_collect", "medal_crate",
    "medal_crest", "medal_door", "medal_envelope", "medal_explore", "medal_flask", "medal_gavel",
    "medal_horseshoe", "medal_kill", "medal_mug", "medal_ring", "medal_stone", "medal_sword",
    "medal_use", "medal_wing", "minus", "navarrow", "navigate", "note",
    "party", "pass", "pill", "play", "plus", "quest_area", "quest_ask",
    "quest_bang", "quest_panel", "quests", "rebuild", "rested", "search",
    "section_band", "seen", "selection", "settings", "skip", "sort",
    "star", "starmap", "story", "svc_book", "switch_track", "time",
    "turnin", "type_talk", "undo", "window_bg", "window_frame", "xp",
    "xp_fill", "xp_trough", "zone",
}) do
    local path = QM.UI.Icon(name):gsub("\\", "/"):gsub("^Interface/AddOns/QuestMaster/", "")
    assert(io.open(path .. ".tga", "rb")):close()
end
for _, id in ipairs(QM.Design.ORDER) do
    profile.design = id
    QM:ApplySkin("astral")
    assert(not QM.UI.IsAstral() and not sky.path)
    assert(QM.UI.Look("cardPad", 3) == (QM.Design:ActiveLook().cardPad or 3))
    assert(QM.UI.Icon("logo") == QM.UI.ICONS.logo)
end
profile.design = "none"
QM:ApplySkin("astral")
assert(sky.path and QM.UI.IsAstral())
QM.TrackerFrame = {IsProtected = function() return true end}
InCombatLockdown = function() return true end
QM.Design:SelectSkin("modern")
assert(QM.activeSkin == "astral" and QM.Design.waiter)
InCombatLockdown = function() return false end
QM.TrackerFrame = nil
local waiter = QM.Design.waiter
waiter.scripts.OnEvent(waiter)
assert(QM.activeSkin == "modern" and not sky.path and not QM.Design.waiter)
assert(profile.theme == "teal" and QM.UI.Look("cardPad", 3) == 3)
QM.Design:SelectSkin("astral")

-- Build the real hub pages at minimum, default and expanded widths.
function widget:GetStringWidth() return #tostring(self:GetText()) * 6 end
profile.animations = false
local card = QM.OptionsUI.Card(UIParent, -8, QM.L.SETTINGS)
local enabled = false
local function read() return enabled end
local function write(v) enabled = v end
card.content.capture = {}
local bottom = QM.OptionsUI.Toggle(card.content, -4, QM.L.SETTINGS, "", read, write)
assert(bottom < -4 and card.surface.path:match("book_case$"))
assert(card.band.path:match("track_chapter$"))
card.head.scripts.OnEnter(card.head)
card.head.scripts.OnLeave(card.head)
do
    local row = card.content.capture[1]
    local sound = PlaySound
    PlaySound = noop
    assert(row.track.box.path:match("book_box$"))
    assert(row.check.path:match("book_check$") and not row.check:IsShown())
    row.Click()
    assert(enabled and row.check:IsShown())
    row.track.scripts.OnMouseUp()
    assert(not enabled and not row.check:IsShown())
    PlaySound = sound
    local _, button = QM.OptionsUI.Button(card.content, bottom, "Apply", noop)
    assert(button.classicAction.path:match("book_button$"))
    button.scripts.OnMouseDown()
    assert(button.classicDown)
    button.scripts.OnLeave()
    assert(not button.classicDown)
    function widget:SetValue(value) self.value = value end
    function widget:GetValue() return self.value end
    card.content.capture = {}
    local y = QM.OptionsUI.Slider(card.content, bottom, "Size", 0, 100, 1, function() return 50 end, noop)
    assert(card.content.capture[1].rail.path:match("track_groove$"))
    assert(card.content.capture[1].thumb.gem.path:match("book_clasp$"))
    card.content.capture = {}
    QM.OptionsUI.Dropdown(card.content, y, "Choice", {{value = false, text = "Off"}}, read, write)
    local dropdown = card.content.capture[1].dropdown
    assert(dropdown.field.path:match("book_field$") and dropdown.arrow.path:match("folio_turn$"))
    dropdown.scripts.OnMouseUp()
    assert(dropdown.arrow.angle > 0)
    dropdown.scripts.OnHide()
    assert(dropdown.arrow.angle < 0)
end
card:SetFolded(true)
assert(not card.content:IsShown() and card.chevron[2]:IsShown())
card:SetFolded(false)
assert(card.content:IsShown() and not card.chevron[2]:IsShown())
local hub = QM.Hub:Show("stats")
assert(hub.trim.path:match("track_frame$") and hub.surface.path:match("classic_hide$"))
assert(hub.titleBand.path:match("book_crossing$") and hub.searchBox.field.path:match("book_field$"))
for _, width in ipairs({QM.Hub.MIN_W, QM.Hub.WIDTH, 1300}) do
    hub:SetWidth(width)
    QM.Hub:Show("stats")
    assert(hub.pool.tile.used == 8)
    assert(hub.pool.tile.list[1]:GetWidth() >= 150)
    QM.Hub:Show("zones")
    assert(not hub.pool.barrow.list[1].bar.fill:IsShown())
    QM.Hub:Show("history")
    assert(hub.sortPick:IsShown() and hub.searchBox:IsShown())
    hub.sortPick.scripts.OnEnter(hub.sortPick)
    hub.sortPick.scripts.OnLeave(hub.sortPick)
end
-- Exercise the diary layout and map controls without a live C_Map API.
do
    local diary = QM.Diary
    local keys = {story = "g:", days = "d:", people = "p:", seen = "s:"}
    QM.Diary = {
        Tick = noop, NoteHolder = noop, NOTE_MAX = 500, notes = {},
        NoteOf = function(self, key) return self.notes[key] end,
        SetNote = function(self, key, text) self.notes[key] = text; return true end,
        List = function(self)
            local key = keys[self.chapter]
            return {{key = key.."1", label = "First"}, {key = key.."2", label = "Second"}}
        end,
        Searched = function(self, list)
            if self.search == "none" then return {} end
            return self.search == "second" and {list[2]} or list
        end,
        PageFor = function(self, key)
            return key and string.rep("Title ", 12) or "", "Details", {key or "", "|cFF8A5A2BNote|r"}, self.chapter == "story" and {} or nil
        end,
        Story = {},
    }
    loadModule("Modules/DiaryMap")
    function QM.Diary.Story:DrawMap(map, sitting)
        map.sitting = sitting
        map:Show()
        return true
    end
    function widget:SetMaxLines(n) self.lineLimit = n end
    for _, width in ipairs({780, 940, 1450}) do
        hub:SetWidth(width)
        for page, chapter in pairs(QM.Hub.DIARY_PAGES) do
            hub.searchBox:SetText("")
            QM.Hub:Show(page)
            local d = hub.diaryCard
            assert(d.banner:IsShown() and d.note:IsShown() and d.title:GetWidth() >= 260)
            assert(d.watermark.path:match("track_rose$"))
            if width == 780 then assert(d.title.lineLimit == 2 and d.banner:GetHeight() == 100) end
            if width == 1450 then assert(d.title.lineLimit == 1 and d.watermark:IsShown() == (chapter ~= "story")) end
            assert(hub.bookmark.path:match("book_tab$") and hub.bookmark:IsShown())
            assert(hub.bookmark.mid.points.TOPLEFT[1] == hub.pool.diaryRow.list[1])
            assert(hub.pool.diaryRow.list[1].pin.path:match("book_ribbon$"))
            assert(d.surface.path:match("book_paper$") and d.letterhead.path:match("track_chapter$"))
            assert(d.text:GetText():find("|cFF65320FNote|r", 1, true))
            assert(d.note.classicAction.path:match("book_button$"))
            assert(d.spine.path:match("book_spine$") and d.rule.path:match("book_rule$"))
            assert(d.chapterIcon.path:match("folio_" .. chapter .. "$"))
            assert(hub.nav[page].icon.path == d.chapterIcon.path)
            assert(d.footer.count:GetText() == "1 / 2" and not d.footer.prev.target)
            d.footer.nextPage.scripts.OnClick()
            assert(d.footer.count:GetText() == "2 / 2" and not d.footer.nextPage.target)
            assert(d.shownKey == keys[chapter].."2")
            d.footer.prev.scripts.OnClick()
            assert(d.shownKey == keys[chapter].."1")
            assert(d.map.zoomIn.bg.path:match("book_button$"))
            assert(d.tag:IsShown() == (chapter == "people" or chapter == "seen"))
            assert(d.map:IsShown() == (chapter == "story"))
            if d.map:IsShown() then
                assert(d.map:GetParent() == d.body and d.body:GetHeight() > d.map.mapH)
                assert(d.map.mapH < hub:GetHeight() - 230)
                d.map.view = nil
                d.map.zoomIn.scripts.OnClick()
                assert(d.map.view.zoom == 1.4)
                d.map.zoomOut.scripts.OnClick()
                assert(math.abs(d.map.view.zoom - 1) < 0.001)
            end
            d.scroll.range = 100
            d.scroll:SetVerticalScroll(50)
            hub.searchBox:SetText("second")
            QM.Hub:Refresh()
            assert(d.shownKey == keys[chapter].."2" and d.scroll:GetVerticalScroll() == 0)
            assert(d.footer.count:GetText() == "1 / 1" and not d.footer.prev.target and not d.footer.nextPage.target)
            d.scroll:SetVerticalScroll(12)
            QM.Hub:Refresh()
            assert(d.scroll:GetVerticalScroll() == 12)
            hub.searchBox:SetText("none")
            QM.Hub:Refresh()
            assert(not d.shownKey and not d.note:IsShown() and not d.tag:IsShown())
            assert(not d.footer:IsShown() and not hub.bookmark:IsShown())
        end
    end
    hub.searchBox:SetText("")
    QM.Hub:Show("people")
    local d = hub.diaryCard
    d.note.scripts.OnClick()
    local editor = hub.noteEditor
    assert(editor.sheet.path:match("book_paper$"))
    assert(editor:IsShown() and editor.entry == "p:1")
    editor.edit:SetText("Grüße aus Sturmwind")
    hub.searchBox:SetText("second")
    QM.Hub:Refresh()
    editor.save.scripts.OnClick()
    assert(not editor:IsShown() and QM.Diary.notes["p:1"] == "Grüße aus Sturmwind" and not QM.Diary.notes["p:2"])
    d.note.scripts.OnClick()
    assert(hub.noteEditor == editor and editor.entry == "p:2" and editor.edit:GetText() == "")
    editor.edit:SetText("Discard")
    editor.edit.scripts.OnEscapePressed()
    assert(not editor:IsShown() and not QM.Diary.notes["p:2"])
    hub.searchBox:SetText("")
    local limit = QM.Hub.DIARY_ROWS
    QM.Hub.DIARY_ROWS = 1
    QM.Hub:Refresh()
    assert(hub.pool.diaryRow.list[1].diaryKey == "p:2")
    d.footer.prev.scripts.OnClick()
    assert(hub.pool.diaryRow.list[1].diaryKey == "p:1")
    local total = allocations
    for _ = 1, 5 do d.footer.nextPage.scripts.OnClick(); d.footer.prev.scripts.OnClick() end
    assert(allocations == total, "turning pages allocated new frames")
    QM.Hub.DIARY_ROWS = limit
    -- Direct entry selection and the footer share a single directional
    -- animation. Filtering and repeated selection must not replay it.
    function widget:CreateAnimationGroup()
        local g = CreateFrame("AnimationGroup")
        function g:CreateAnimation(kind) return CreateFrame(kind) end
        function g:Play() self.played = (self.played or 0) + 1 end
        function g:Stop() if self.scripts.OnStop then self.scripts.OnStop() end end
        return g
    end
    QM.Hub:Refresh()
    profile.animations = true
    local rows = hub.pool.diaryRow.list
    local mark = hub.bookmark
    rows[2].scripts.OnClick(rows[2])
    local curl = d.curl
    assert(curl:IsShown() and curl.points.TOP[3] > 0 and curl.motion.played == 1)
    assert(mark == hub.bookmark and mark.mid.points.TOPLEFT[1] == rows[2])
    rows[2].scripts.OnClick(rows[2])
    assert(curl.motion.played == 1)
    rows[1].scripts.OnClick(rows[1])
    assert(curl.points.TOP[3] < 0 and curl.motion.played == 2)
    local warmed = allocations
    for _ = 1, 8 do d.footer.nextPage.scripts.OnClick(); d.footer.prev.scripts.OnClick() end
    assert(allocations == warmed and curl.motion.played == 18)
    hub.searchBox:SetText("second")
    QM.Hub:Refresh()
    assert(not curl:IsShown() and curl.motion.played == 18 and not d.trackerSpark:IsShown())
    hub.searchBox:SetText("")
    QM.Hub:Refresh()
    d.footer.prev.scripts.OnClick()
    assert(curl:IsShown())
    profile.animations = false
    QM.Hub:Refresh()
    assert(not curl:IsShown() and not d.trackerSpark:IsShown())
    widget.CreateAnimationGroup = nil
    QM:ApplySkin("modern")
    hub = QM.Hub.frame
    hub.searchBox:SetText("")
    QM.Hub:Show("people")
    assert(hub.diaryCard.text:GetText():find("|cFF8A5A2BNote|r", 1, true))
    assert(not hub.diaryCard.note.classicAction and not hub.searchBox.field.path)
    assert(not hub.diaryCard.footer and not hub.diaryCard.spine)
    assert(not hub.diaryCard.banner:IsShown() and not hub.trim:IsShown())
    QM:ApplySkin("astral")
    hub = QM.Hub.frame
    QM.Hub:Refresh()
    assert(hub.diaryCard.banner:IsShown() and hub.trim:IsShown())
    QM.Diary = diary
end
hub:Hide()

QM:InitializeDashboard()
local view = QM.DashboardFrame
assert(view.qmTrim.path:match("classic_frame$"))
local function tab(id)
    QM:SelectDashboardTab(id)
    return view.content.pages[id]
end
tab("overview")
local zones = tab("zones")
assert(not zones.rows[2].bar.fill:IsShown())
local history = tab("history")
assert(#history.rows == 51)
history.next.scripts.OnClick()
assert(history.offset == 50 and history.rows[2].title.caption == "Test [451]")
local before = allocations
local box = history.search
box.focus = true
for _, text in ipairs({"Test", "Test [", "Test [42]", "nothing"}) do
    box:SetText(text)
    box.scripts.OnTextChanged(box)
    assert(box.focus and history.search == box and history.offset == 0)
end
assert(not history.rows[2]:IsShown() and history.count.caption == QM.L.SEARCH_NO_RESULT)
for i = 1, 10 do tab("zones") tab("overview") tab("history") end
assert(allocations == before, "redraw created additional UI objects")

-- Exercise the real settings index and popup without building the game settings window.
local settings, settingsIndex = {searchBox = CreateFrame("EditBox")}
for i = 1, 50 do
    local name = debug.getupvalue(QM.BuildSettingsIndex, i)
    if name == "SettingsFrame" then settingsIndex = i; debug.setupvalue(QM.BuildSettingsIndex, i, settings) break end
end
QM.activeLocale = "deDE"
local items = {}
for i = 1, 20 do items[i] = {label = "Test", desc = "abc", tab = "general"} end
items[21] = {label = QM.L.SEARCH, card = "Test [1]", tab = "general"}
QM.indexBuild = {locale = "deDE", items = items, names = {}, failed = {}, next = 99}
assert(#QM:SearchSettings("search [1]") == 1)
QM:ShowSettingsSearch("test")
local popup = settings.searchPopup
assert(popup.rows[1].item == items[1] and popup.rows[1].glyph.path:match("folio_general$"))
popup.scripts.OnMouseWheel(popup, -1)
assert(popup.rows[1].item == items[10])
popup:Page(1)
assert(popup.rows[3].item == items[21] and not popup.rows[4]:IsShown())
QM:ShowSettingsSearch("none")
assert(not popup.rows[1].item and not popup.rows[1].glyph:IsShown() and popup.rows[1].label.caption == QM.L.SEARCH_NO_RESULT)
QM:ShowSettingsSearch("")
assert(not popup:IsShown())
debug.setupvalue(QM.BuildSettingsIndex, settingsIndex, nil)
local arrow = CreateFrame("Frame")
arrow.arrow, arrow.shadow, arrow.eta = arrow:CreateTexture(), arrow:CreateTexture(), arrow:CreateFontString()
arrow.targetOrientation, arrow.hasTarget = 1.7, true
for i = 1, 50 do
    if debug.getupvalue(QM.UpdateETA, i) == "ArrowFrame" then
        debug.setupvalue(QM.UpdateETA, i, arrow)
        break
    end
end
QM.db.profile.animations = false
QM:AnimateArrow(0.1)
assert(arrow.displayOrientation == 1.7 and not arrow.animTime)
QM:UpdateETA(0, 0, 100)
clock = 11
QM:UpdateETA(10, 0, 90)
assert(arrow.eta:GetText():find("9", 1, true))
clock = 13
QM:UpdateETA(10, 0, 90)
assert(arrow.eta:GetText():find(QM.L.MOVE_TO_CALCULATE, 1, true))
QM:ResetETATracking()
assert(arrow.eta:GetText() == "" and not arrow.etaData)
-- Expanded Astral panel with the XP bar and current level time already visible.
do
    local rate = 0
    function UnitXPMax() return 23200 end
    function UnitXP() return 21894 end
    local stats = {
        GetStatsSummary = function() return {} end,
        GetXPPerHour = function() return rate end,
        GetCurrentLevelTime = function() return 19080 end,
        GetAverageLevelTime = function() end,
        FormatLevelTime = function() return "5h 18m" end,
        FormatPlayTime = function() return "21s" end,
        FormatTimeToLevel = function() return "12m" end,
        ReadyTurnIns = function() return 7, 2400 end,
        LogQuestXP = function() return 3200 end,
    }
    local chips = {{stat = "level", text = "5h 18m", short = "5h 18m"}}
    local rows = QM.InfoPanelRows(stats, chips, false, true)
    assert(#rows == 3 and rows[1][1] == QM.L.SESSION_XP and rows[2][2] == "21s")
    assert(#QM.InfoPanelRows(stats) == 9) -- full stage and legacy data
    assert(#QM.InfoPanelRows(stats, {}, false, false) == 7) -- no bar or chips
    rate = 6000
    chips[2] = {stat = "rate"}
    assert(#QM.InfoPanelRows(stats, chips, false, true) == 3)
    rows = QM.InfoPanelRows(stats, chips, true, true)
    assert(#rows == 4 and rows[1][2] == "12m") -- short chip omits the ETA
end
-- Real German labels at three widths. A resize must also restore hidden text.
do
    loadModule("Modules/Guide")
    loadModule("Modules/TrackerStage")
    local parent = CreateFrame("Frame")
    local block = {headerHit = CreateFrame("Button"), filters = {}}
    for i = 1, 3 do
        local chip = CreateFrame("Button")
        chip:SetWidth(90)
        block.filters[i] = chip
    end
    local function layout(w)
        return QM.Guide.LayoutFilters(block, w, 110, 0, 24, 18, 30)
    end
    assert(layout(480) == 30 and block.headerHit:GetWidth() == 188)
    assert(layout(340) == 52)
    assert(layout(230) == 74)
    local guide = QM.Guide
    QM.Guide = {
        CountSkipped = function() return 0 end,
        CurrentStep = function() return {} end,
        ShowsNotHere = function() return true end,
    }
    local actions = QM.Stage.MakeActionRow(parent)
    actions.alwaysBack = true
    for _, width in ipairs({640, 300, 220, 640}) do
        parent:SetWidth(width)
        QM.Stage.RefreshActionRow(actions, 12)
        assert(actions.frame:GetWidth() <= width - 8)
        assert((actions.buttons[1].text:GetText() ~= "") == (width >= 300))
        assert((actions.buttons[2].text:GetText() ~= "") == (width == 640))
    end
    QM.Guide = guide
end
-- Only changed data should play a flare. Recycled cards must be able to
-- cancel it, and the next event must reuse the texture and group.
do
    local owner = CreateFrame("Frame")
    local anchor = owner:CreateTexture()
    local calls = 0
    local function group()
        calls = calls + 1
        local g = CreateFrame("AnimationGroup")
        function g:CreateAnimation(kind) return CreateFrame(kind) end
        function g:Stop() if self.scripts.OnStop then self.scripts.OnStop() end end
        function g:Play() self.played = (self.played or 0) + 1 end
        return g
    end
    widget.CreateAnimationGroup = group
    profile.animations = false
    QM.UI.AstralFlare(owner, anchor)
    assert(not owner.astralLight)
    profile.animations = true
    QM.UI.AstralFlare(owner, anchor)
    local light = owner.astralLight
    assert(light:IsShown() and light.path:match("Astral.*flare$"))
    local motion = light.qmMotion.flare
    motion.scripts.OnFinished()
    assert(not light:IsShown())
    QM.UI.AstralFlare(owner, anchor, -46)
    assert(light.points.CENTER[3] == -46)
    assert(calls == 1 and motion.played == 2 and light:IsShown())
    QM.UI.AstralFlare(owner, nil)
    assert(not light:IsShown())
    QM.UI.AstralFlare(owner, anchor)
    profile.animations = false
    QM.UI.AstralFlare(owner, anchor)
    assert(not light:IsShown() and motion.played == 3)
    QM.UI.ClassicGleam(owner)
    assert(not owner.classicLight)
    profile.animations = true
    QM.UI.ClassicGleam(owner)
    local gleam = owner.classicLight.qmMotion.gleam
    assert(owner.classicLight:IsShown())
    gleam.scripts.OnFinished()
    assert(not owner.classicLight:IsShown())
    owner:SetWidth(180)
    QM.UI.ClassicGleam(owner)
    assert(gleam.played == 2 and owner.classicLight.points.CENTER[3] == -72)
    owner:SetWidth(36)
    QM.UI.ClassicGleam(owner)
    assert(not owner.classicLight:IsShown())
    local page = CreateFrame("Frame")
    page.scroll = CreateFrame("ScrollFrame", nil, page)
    QM.UI.TurnPage(page, 1, 340)
    local turn = page.curl.motion
    assert(page.curl:IsShown() and turn.played == 1)
    assert(page.curl.path:match("book_curl$") and page.curl:GetWidth() == 74)
    assert(page.curl.points.TOP[3] > 0)
    QM.UI.TurnPage(page, -1, 600)
    assert(page.curl.motion == turn and turn.played == 2)
    assert(page.curl:GetWidth() == 124 and page.curl.points.TOP[3] < 0)
    turn.scripts.OnFinished()
    assert(not page.curl:IsShown())
    QM.UI.TurnPage(page, 1, 360)
    profile.animations = false
    QM.UI.TurnPage(page, 1, 360)
    assert(not page.curl:IsShown() and turn.played == 3)
    local knob = CreateFrame("Frame")
    profile.animations = true
    QM.UI.SlideSwitch(knob, 22)
    local first = knob.switchMotion
    QM.UI.SlideSwitch(knob, -22)
    assert(first ~= knob.switchMotion)
    QM.UI.SlideSwitch(knob, 22)
    assert(first == knob.switchMotion and first.played == 2)
    profile.animations = false
    QM.UI.SlideSwitch(knob, -22)
    assert(first.played == 2)
    widget.CreateAnimationGroup = nil
    QM.UI.AstralFlare(CreateFrame("Frame"), anchor)
    QM:ApplySkin("modern")
    assert(QM.UI.Art("quest_panel") == QM.UI.Icon("card") and not QM.UI.Icon("flare"))
    QM:ApplySkin("astral")
    assert(QM.UI.Art("destination"):match("Astral.*destination$"))
end
-- A second paint should touch no texture until a property changes.
do
    for _, slice in ipairs({QM.UI.NineSlice(UIParent, "test", 8), QM.UI.ThreeSlice(UIParent, "test")}) do
        local writes = 0
        local function count() writes = writes + 1 end
        for _, tex in ipairs(slice.parts) do
            tex.SetTexture, tex.SetVertexColor, tex.SetShown, tex.SetAlpha = count, count, count, count
        end
        local function paint()
            slice:SetTexture("test")
            slice:SetColor(1, 0.6, 0.5, 0.9)
            slice:SetAlpha(0.7)
            slice:Show()
        end
        paint()
        writes = 0
        for i = 1, 100 do paint() end
        assert(writes == 0)
        slice:SetTexture("next")
        slice:SetColor(1, 0.6, 0.5, 1)
        slice:SetAlpha(1)
        slice:Hide()
        assert(writes == 4 * #slice.parts)
    end
    profile.animations = true
    local north = 2 * math.pi
    local step = QM.UI.BearingStep(north - 0.1, 0.1, 0.01, 10)
    assert(step > north - 0.1 and step < north)
    assert(QM.UI.BearingStep(north - 0.0001, 0, 0.01, 10) == 0)
    profile.animations = false
    assert(QM.UI.BearingStep(2, 1, 0.01, 10) == 1)
end

-- Navigation transitions and live crystal rotation, without game map data.
do
    profile.arrow.style, profile.arrow.enabled, profile.enabled = "modern", true, true
    C_Timer = {After = noop}
    QM:InitializeArrow()
    arrow = QM.ArrowFrame
    QM:UpdateArrowSettings()
    assert(arrow.astral and arrow.arrow.path:match("classic_lance$") and arrow.checkmark.path:match("arrival$"))
    QM.currentWaypoint = {mapId = 1, x = 0.4, y = 0.5, description = "Westfall"}
    function GetPlayerFacing() return 0.2 end
    QM:DrawArrow(0.1)
    QM:AnimateArrow(0.1)
    assert(arrow.crystal.path:match("classic_crystal$") and arrow.crystal.points.CENTER[1] == arrow.arrow)
    assert(arrow.crystal:IsShown() and arrow.crystal.angle == arrow.arrow.angle)
    assert(math.abs(arrow.arrow.angle - 0.8) < 0.001)
    local oldObjective, oldZone = profile.arrow.showObjective, profile.arrow.showZone
    profile.arrow.showObjective, profile.arrow.showZone = false, false
    QM:DrawArrow(0.1)
    assert(not arrow.objective:IsShown())
    profile.arrow.showObjective = true
    QM.currentWaypoint.description = "Goldshire"
    QM:DrawArrow(0.1)
    assert(arrow.objective:IsShown() and arrow.objective:GetText() == "Goldshire")
    profile.arrow.showObjective, profile.arrow.showZone = oldObjective, oldZone
    QM.HBD.distance = 4
    QM:DrawArrow(0.1)
    assert(arrow.checkmark:IsShown() and not arrow.crystal:IsShown())
    QM.HBD.invalid = true
    QM:DrawArrow(0.1)
    assert(not arrow.checkmark:IsShown() and not arrow.arrow:IsShown())
    QM.HBD.invalid, QM.HBD.distance = false, 100
    profile.arrow.style = "classic"
    QM:UpdateArrowSettings()
    QM:DrawArrow(0.1)
    assert(not arrow.arrow.path:match("classic_lance$") and not arrow.crystal:IsShown() and arrow.arrow:IsShown())
    QM.currentWaypoint = nil
end

-- Reuse minimap pins across objective types and user-selected styles.
do
    QM.HBDPins = {RemoveMinimapIcon = noop, RemoveWorldMapIcon = noop}
    loadModule("Modules/MapPins")
    profile.map = {enableMinimap = true, minimapAvailable = false}
    local pin = QM:GetMinimapPin()
    QM:PaintMiniObjective(pin, 42, "item")
    assert(pin.icon.path:match("Astral.*atlas_collect$") and pin.ring:IsShown())
    QM:ReleaseMinimapPin(pin)
    assert(QM:GetMinimapPin() == pin and not pin.ring:IsShown())
    profile.map.symbolStyle = "drawn"
    QM:PaintMiniObjective(pin, 42, "monster")
    assert(pin.icon.path:match("Astral.*mark_axe$") and not pin.ring:IsShown())
    profile.map.symbolStyle = "wow"
    QM:PaintMiniObjective(pin, 42, "kill")
    assert(pin.icon.path:match("Skull$") and not pin.ring:IsShown())
    profile.map.markStyle = "disc"
    QM:PaintMiniObjective(pin, 42, "item")
    assert(pin.icon.path:match("disc_loot$"))
    QM:ReleaseMinimapPin(pin)
    profile.map.markStyle, profile.map.symbolStyle = "auto", "medal"
    function QM:MapQuests() return {[42] = {objectives = {{type="item"}, {type="kill"}}}} end
    function QM:GetQuestObjectiveLocationsFixed()
        return {{{x=0.1,y=0.1,mapId=1}}, {{x=0.2,y=0.1,mapId=1}, {x=0.6,y=0.1,mapId=1}}}
    end
    function QM:GetDistanceToPoint() return 100 end
    function QM:PlaceWithinMapFilter() return true end
    local drawn = {}
    function QM:PlaceMinimapPin(_, p) drawn[#drawn + 1] = p end
    function widget:CreateAnimationGroup()
        local g = CreateFrame("AnimationGroup")
        function g:CreateAnimation(kind) return CreateFrame(kind) end
        function g:IsPlaying() return self.playing end
        function g:Play() self.playing = true end
        function g:Stop() self.playing = false end
        return g
    end
    profile.animations = true
    QM.currentWaypoint = {questId = 42, objectiveIndex = 2, x = 0.601, y = 0.1, mapId = 1}
    QM:UpdateMinimapPins()
    assert(drawn[2].pinData.x == 0.6)
    assert(#drawn == 2 and not drawn[1].focusHalo and drawn[2].focusHalo:IsShown())
    QM.currentWaypoint.objectiveIndex = 1
    QM:RefreshMinimapFocus()
    assert(drawn[1].focusHalo:IsShown() and not drawn[2].focusHalo:IsShown())
    profile.animations = false
    QM:RefreshMapMotion()
    assert(not drawn[1].focusHalo:IsShown())
    assert(not drawn[2].focusHalo:IsShown())
    local world = QM:GetWorldMapPin()
    assert(world.glow.path:match("Astral.*map_halo$"))
    assert(drawn[1].focusArt:IsShown() and world.elite.path:match("mark_elite$"))
    assert(QM:MedalArt("medal_ask"):match("atlas_ask$"))
    -- A second location of the same objective must not leave two halos.
    local pins
    for i = 1, 10 do
        local key, value = debug.getupvalue(QM.RefreshWorldFocus, i)
        if key == "activeWorldPins" then pins = value; break end
    end
    local other = QM:GetWorldMapPin()
    world.pinData = {questId=42, objectiveIndex=1, mapId=1, x=0.1, y=0.1}
    other.pinData = {questId=42, objectiveIndex=1, mapId=1, x=0.6, y=0.1}
    pins[1], pins[2] = world, other
    profile.animations = true
    QM:RefreshWorldFocus()
    assert(other.focusArt:IsShown() and other.focusHalo:IsShown() and not world.focusArt)
    QM.currentWaypoint.x = 0.1
    QM:RefreshWorldFocus()
    assert(not other.focusArt:IsShown() and world.focusArt:IsShown())
    profile.animations = false
    QM:RefreshMapMotion()
    assert(world.focusArt:IsShown() and not world.focusHalo:IsShown())
    QM.currentWaypoint.mapId = 2
    QM:RefreshWorldFocus()
    assert(not QM.focusedWorldPin and not world.focusArt:IsShown())
    QM.currentWaypoint.mapId = 1
    QM:RefreshWorldFocus()
    wipe(pins)
    QM:ReleaseWorldMapPin(other)
    QM:ReleaseWorldMapPin(world)
    assert(not world.focusArt:IsShown() and not QM.focusedWorldPin)
    QM:ClearMinimapPins()
    assert(not QM.focusedMinimapPin)
end
do
    loadModule("Modules/TargetLine")
    local tl = QM.TargetLine
    local oldMap, oldMini, oldHbd = WorldMapFrame, Minimap, QM.HBD
    local canvas = CreateFrame("Frame")
    Minimap, WorldMapFrame = CreateFrame("Frame"), CreateFrame("Frame")
    function WorldMapFrame:GetCanvas() return canvas end
    function WorldMapFrame:GetMapID() return 1 end
    function tl:PlayerWorld() return 50, 50, 1 end
    function tl:TargetWorld() return 300, 50, 1 end
    QM.HBD = {
        GetWorldCoordinatesFromZone = function() return 100, 100, 1 end,
        GetZoneCoordinatesFromWorld = function(_, x, y) return x / 500, y / 500 end,
    }
    QM.HBDPins.AddMinimapIconWorld = noop
    local layer = tl:EnsureLayer()
    function layer:GetScale() return 1 end
    profile.animations = true
    tl:UpdateMap()
    tl:UpdateMinimap()
    assert(tl.miniShine and tl.mapShine and tl.mapShine.path:match("atlas_trail$"))
    local total = allocations
    profile.animations = false
    tl:UpdateMap()
    tl:UpdateMinimap()
    assert(not tl.mapShine and not tl.miniShine and allocations == total)
    local places, length = tl.Along(0, 0, 30, 40, 10, 10, 30, 5)
    assert(length == 50 and #places == 3 and places[3][1] == 18 and places[3][2] == 24)
    assert(#tl.Along(0, 0, 0, 0, 0, 10) == 0)
    assert(#tl.Along(0, 0, 10, 0, 0, 0) == 0)
    local x, target = 50, 300
    function tl:PlayerWorld() return x, 50, 1 end
    function tl:TargetWorld() return target, 50, 1 end
    tl:UpdateMinimap()
    local count, before = tl:MinimapDotCount(), allocations
    local updates, removals = 0, 0
    function QM.HBDPins:AddMinimapIconWorld() updates = updates + 1 end
    function QM.HBDPins:RemoveMinimapIcon() removals = removals + 1 end
    x = 52
    tl:UpdateMinimap()
    assert(count > 0 and updates == count and removals == 0 and allocations == before)
    target = 80
    tl:UpdateMinimap()
    local shorter = tl:MinimapDotCount()
    assert(shorter > 0 and shorter < count and removals == count - shorter)
    target = nil
    tl:UpdateMinimap()
    assert(tl:MinimapDotCount() == 0 and removals == count)
    QM.HBDPins.AddMinimapIconWorld, QM.HBDPins.RemoveMinimapIcon = noop, noop
    tl:ReleaseMap()
    tl:ReleaseMinimap()
    WorldMapFrame, Minimap, QM.HBD = oldMap, oldMini, oldHbd
    QM.TargetLine = nil
end
do
    loadModule("Modules/Coordinates")
    local oldMap, oldAPI, oldSettings = WorldMapFrame, C_Map, profile.coordinates
    WorldMapFrame = CreateFrame("Frame")
    WorldMapFrame.capture = {}
    function WorldMapFrame:IsVisible() return true end
    C_Map = {
        GetBestMapForUnit = function() return 1 end,
        GetPlayerMapPosition = function() return {GetXY = function() return 0.1, 0.2 end} end,
    }
    profile.coordinates = {showOnMap = true}
    QM:InitializeMapCoordinates()
    local readout = WorldMapFrame.capture[1]
    assert(readout.band.path:match("folio_oak$") and readout.compass:IsShown())
    assert(readout.text:GetText():find("10.0, 20.0", 1, true))
    C_Map.GetBestMapForUnit = noop
    QM:UpdateMapCoordinates()
    assert(not readout:IsShown())
    WorldMapFrame, C_Map, profile.coordinates = oldMap, oldAPI, oldSettings
end
do
    loadModule("Modules/WorldMarker")
    local m = QM.WorldMarker:CreateMarker()
    assert(m.beamArt.path:match("Astral.*marker_beam$") and m.flareArt.path:match("Astral.*marker_flare$"))
    assert(m.labelBg.path:match("Astral.*classic_panel$"))
    -- A 2048 x 857 viewport with the destination at (571, 23), as on
    -- an ultrawide Classic client. The game reports no native clamp.
    local wm, nav = QM.WorldMarker, CreateFrame("Frame")
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    local x, y, yards, native = 571, 23, 143, false
    UIParent:SetSize(2048, 857)
    function UIParent:GetEffectiveScale() return 0.75 end
    function nav:GetEffectiveScale() return 1.5 end
    function nav:GetCenter() return x / 2, y / 2 end
    function m:SetPoint(_, anchor, _, dx, dy)
        self.anchor, self.dx, self.dy = anchor, dx, dy
    end
    local oldNav, oldTrack = C_Navigation, C_SuperTrack
    C_Navigation = {
        GetFrame = function() return nav end,
        GetDistance = function() return yards end,
        WasClampedToScreen = function() return native end,
    }
    C_SuperTrack = {IsSuperTrackingAnything = function() return true end}
    QM.currentWaypoint = {description = "Aufstand im Verlies"}
    wm.placed, wm.ownUserWaypoint = QM.currentWaypoint, true
    wm:UpdateMarker(0.05)
    assert(m.anchor == UIParent and m.edge:IsShown() and m.distance:GetText() ~= "")
    assert(m.dy + 857/2 > 160 and m.dx < 0 and not m.label:IsShown())
    assert(not m.beamArt:IsShown() and not m.groundArt:IsShown() and not m.head:IsShown())
    assert(math.abs(m.dx/m.dy - (571-1024)/(23-857/2)) < 0.001)
    assert(m.edge.path:match("classic_lance$") and not m.sparkFrame:IsShown())
    y = 174
    wm:UpdateMarker(0.05)
    assert(m.edge:IsShown())  -- No flicker just inside the margin.
    y = 410
    wm:UpdateMarker(0.05)
    assert(m.anchor == nav and m.label:IsShown() and m.beamArt:IsShown() and not m.edge:IsShown())
    assert(m.beamH == 112 and m.sparkFrame:IsShown())
    profile.animations = true
    wm:UpdateMarker(0.05)
    assert(m.icon.path:match("atlas_explore$") and m.flareArt.angle ~= 0)
    assert(m.distanceBg.path:match("classic_zone$"))
    profile.animations = false
    wm:UpdateMarker(0.05)
    assert(m.flareArt.angle == 0)
    x, y = 72, 685
    wm:UpdateMarker(0.05)
    assert(m.labelOffset > 0 and m.beamH < 100 and not m.edge:IsShown())
    x, y = 1900, 840
    wm:UpdateMarker(0.05)
    assert(m.edge:IsShown() and not m.groundArt:IsShown())
    x, y, native = 1600, 400, true
    wm:UpdateMarker(0.05)
    assert(m.edge:IsShown() and not m.head:IsShown())
    native, yards = false, 24
    wm:UpdateMarker(0.05)
    assert(m.head:IsShown() and m.groundArt:IsShown() and not m.beamArt:IsShown())
    assert(m.anchor == nav and m.labelOffset == 0)
    UIParent:SetSize(w, h)
    UIParent.GetEffectiveScale = nil
    C_Navigation, C_SuperTrack = oldNav, oldTrack
    QM.currentWaypoint, wm.placed, wm.ownUserWaypoint = nil, nil, nil
    m:Hide()
    QM:ApplySkin("modern")
    QM:RefreshWorldMarkerTheme()
    assert(m.edge.path == QM.UI.Icon("navarrow") and m.edge:GetWidth() == 26)
    assert(m.labelBg.path == QM.UI.Icon("card") and m.labelBg.color[4] == 0.55)
    QM:ApplySkin("astral")
    local button = CreateFrame("Button")
    button.icon = button:CreateTexture()
    QM.LDB = {NewDataObject = function(_, _, data) return data end}
    QM.LDBIcon = {
        Register = function(_, _, data) button.data = data end,
        GetMinimapButton = function() return button end,
    }
    loadModule("Modules/MinimapButton")
    QM:InitializeMinimapButton()
    assert(button.data.icon:match("Astral.*launcher$"))
    button.scripts.OnEnter(button)
    assert(not button.qmGlint or not button.qmGlint:IsShown())
    profile.animations = true
    button.scripts.OnEnter(button)
    assert(button.qmGlint:IsShown())
    profile.animations = false
    QM:ApplySkin("modern")
    assert(button.data.icon == QM.UI.Icon("logo") and not button.qmGlint:IsShown())
end
-- Render the tracker and guide together using the same profile that had
-- its old statistics open. Track both scroll edges through relayouts.
do
    widget.GetLeft, widget.GetTop = noop, noop
    QM.GetHeaderFont = QM.GetFont
    QM:ApplySkin("astral")
    profile.animations = false
    profile.tracker = {width = 560, height = 680, fontSize = 14, infoExpanded = true, sessionStats = true}
    profile.guide = {enabled = true}
    local guide = QM.Guide
    local destination = "Meister Mathias Shaw"
    function guide:DisplayLines()
        return {
            {kind = "stop", title = destination, right = "185 m", icon = "stop"},
            {kind = "action", title = "Die Bruderschaft der Defias", level = 18},
            {kind = "next", title = "Kopf von Bazil Thredd"},
            {kind = "next", title = "Lesezeichen"},
            {kind = "unplaced", text = "+16"},
            {kind = "party", text = "Party"},
        }, 1, 12
    end
    function guide:CurrentStep() return {} end
    function guide:CountSkipped() return 0 end
    function guide.ShowsNotHere() return true end
    local parent = CreateFrame("Frame")
    parent:SetWidth(560)
    function UnitLevel() return 20 end
    local height = guide:RenderInTracker(parent, 0)
    local block = guide.trackerBlock
    assert(block.rollers[1]:IsShown() and block.rollers[2].path:match("classic_scroll$"))
    assert(height < 165 and block.heroSlice.path:match("Astral.*track_vellum$"))
    assert(block.rows[1].icon.path:match("classic_seal$") and block.heroSlice.shown)
    assert(block.actions.buttons[1].art.path:match("classic_button$"))
    assert(block.actions.buttons[2].art.path:match("classic_tool$"))
    assert(block.actions.buttons[1]:GetHeight() <= 26)
    assert(block.rose:IsShown() and block.rose.path:match("track_rose$"))
    assert(not block.trackerSpark)
    profile.animations = true
    local probe = block.measure
    destination = string.rep("Aufseher Thelwater ", 5)
    guide:RenderInTracker(parent, 0)
    assert(block.actions.frame.points.TOP and not block.actions.frame.points.RIGHT)
    local spark = block.trackerSpark
    assert(spark and spark:IsShown() and spark.path:match("track_spark$"))
    spark.qmMotion.tracker.scripts.OnFinished()
    guide:RenderInTracker(parent, 0)
    assert(not spark:IsShown())
    destination = "Aufseher Thelwater"
    guide:RenderInTracker(parent, 0)
    assert(probe == block.measure and block.actions.frame.points.RIGHT)
    assert(block.trackerSpark == spark and spark:IsShown())
    profile.animations = false
    assert(block.chevron.box:IsShown() and not block.chevron.b:IsShown())
    profile.tracker.windowStyle = "minimal"
    guide:RenderInTracker(parent, 0)
    assert(not block.rollers[1]:IsShown() and not spark:IsShown() and not block.rose:IsShown())
    assert(not block.heroSlice.shown and not block.rows[1].icon.path:find("classic_seal"))
    profile.tracker.windowStyle = nil
    guide:RenderInTracker(parent, 0)
    assert(block.heroSlice.shown and block.heroSlice.corner == 14)
    assert(block.preview:IsShown() and block.preview.label:GetText():find("Bazil"))
    assert(block.rows[3].kind == "party" and block.actions.frame.points.RIGHT)
    local update = QM.UpdateTracker
    QM.UpdateTracker = function() guide:RenderInTracker(parent, 0) end
    block.preview.scripts.OnClick(block.preview)
    assert(block:GetHeight() > height and block.rows[3].kind == "next")
    assert(block.rows[6].kind == "party")
    parent:SetWidth(200)
    block.preview.scripts.OnClick(block.preview)
    assert(not block.rows[4]:IsShown() and block.actions.frame.points.TOP)
    assert(block.actions.frame:GetWidth() < 190 and not block.rose:IsShown())
    parent:SetWidth(560)
    guide:RenderInTracker(parent, 0)
    assert(block.actions.frame.points.RIGHT and block.rows[1].points.TOPRIGHT[1] < -80)
    QM.UpdateTracker = update

    loadModule("Modules/TrackerRails")
    QM.UpdateTrackerVisibility = noop
    local xp = {xp = 21894, max = 23200, level = 20, ready = 2400, rested = 0, levelUp = true}
    function QM:InfoBarXP() return xp end
    function QM:LogQuestXP() return 2400 end
    function QM:InfoBarChips() return {{text = "Trainer", warn = true}, {text = "5h"}} end
    function QM:InfoPanelRows() return {{"XP", "0"}} end
    QM:InitializeTracker()
    QM:UpdateTrackerLayout()
    local f = QM.TrackerFrame
    local info, scroll = f.infoBar, f.scrollFrame
    assert(f.header.moreBtn:IsShown() and not f.header.turnInBtn:IsShown())
    local function inMenu(label)
        for _, item in ipairs(QM.Rails:MenuItems()) do
            if item.text == label then return true end
        end
    end
    assert(inMenu(QM.L.RAIL_TURNIN))
    QM:UpdateTrackerLayout(180)
    assert(f.header.icon.path:match("classic_seal$"))
    local sky = f.header.dusk
    assert(sky:IsShown() and sky.path:match("track_dusk$") and sky.opacity < 0.5)
    local cropped = sky.share
    assert(inMenu(QM.L.RAIL_VIEW) and f.header.moreBtn:IsShown())
    QM:UpdateTrackerLayout(560)
    assert(f.header.icon.path:match("classic_crest$"))
    assert(f.header.dusk == sky and sky.share > cropped and sky.opacity == 1)
    assert(f.header.sortBtn:IsShown() and not inMenu(QM.L.RAIL_VIEW))
    assert(info.docked and not info.detailsVisible and info.barFill:GetHeight() == 6)
    assert(info.xpTrough:IsShown() and info.xpTrough.path:match("track_groove$"))
    assert(info.barTicks[9]:IsShown())
    profile.tracker.windowStyle = "minimal"
    QM:UpdateInfoBar()
    assert(not info.xpTrough:IsShown() and not info.barTicks[9]:IsShown())
    profile.tracker.windowStyle = nil
    QM:UpdateInfoBar()
    assert(info.xpTrough:IsShown() and info.barTicks[9]:IsShown())
    assert(scroll.points.TOPLEFT[1] == f.body and scroll.points.BOTTOMRIGHT[1] == info)
    assert(info.chips[1].hit:IsShown() and not info.chips[2])
    info.toggle.scripts.OnClick()
    assert(info.detailsVisible and info.chips[2].hit:IsShown())
    assert(profile.tracker.infoExpanded)
    profile.guide.actionBar = "foot"
    QM.Stage:PlainBar()
    assert(info.points.BOTTOMLEFT[1] == QM.Stage.bar and scroll.points.BOTTOMRIGHT[1] == info)
    xp = nil
    QM:UpdateInfoBar()
    assert(not info.barFill:IsShown() and info.toggle:IsShown())
    assert(not info.xpTrough:IsShown() and not info.barTicks[9]:IsShown())
    info.toggle.scripts.OnClick()
    assert(not info.detailsVisible and profile.tracker.infoExpanded)
    profile.tracker.sessionStats = false
    QM.InfoBarChips = function() return {} end
    QM:UpdateInfoBar()
    assert(not info:IsShown() and scroll.points.BOTTOMRIGHT[1] == QM.Stage.bar)
    profile.guide.actionBar = "guide"
    QM.Stage:PlainBar()
    assert(scroll.points.BOTTOMRIGHT[1] == f.body)
    profile.tracker.enabled = true
    profile.tracker.showQuestLevel = true
    profile.tracker.groupByZone = true
    profile.tracker.showDistance = false
    profile.questTimer = {}
    QM.currentWaypoint = {questId = 42}
    local quest = {id = 42, zone = "Westfall", title = "Die Volksmiliz", level = 14, objectives = {}}
    local other = {id = 43, zone = "Sturmwind", level = 15, title = "Ein bescheidener Anfang",
        objectives = {{current = 2, required = 15, text = "Items"}}}
    QM.activeQuests = {[42] = quest, [43] = other}
    function QM:GetIncompleteQuests() return {quest, other} end
    function QM:GetCompletedQuests() return {} end
    function geterrorhandler() return error end
    function widget:IsProtected() return false end
    QM:UpdateTracker()
    local rows = QM:TrackerQuestRows()
    assert(#rows == 2 and rows[2].card.progress.short)
    local card = rows[1].card
    assert(card.tracked and card.strip:IsShown() and not card.outline.shown)
    assert(f.frameArt.shown and f.frameArt.path:match("track_frame$"))
    assert(card.surface.path:match("track_focus$"))
    assert(f.surface.path:match("classic_hide$") and f.header.dusk:IsShown())
    assert(rows[1].rowIcon.path:match("classic_talk$"))
    assert(rows[1].levelText:GetText() == "14" and rows[1].status.path:match("track_level$") and not rows[1].kindDisc:IsShown())
    assert(card.rule:IsShown() and rows[2].collapseBtn.chevron.arrow:IsShown())
    assert(rows[2].collapseBtn.chevron.collapsed and not rows[1].collapseBtn.chevron.collapsed)
    assert(rows[1].status:GetWidth() == rows[2].status:GetWidth())
    assert(rows[2].count:GetText() == "2/15")
    -- Retarget without rebuilding the list. The old row must lose its strip.
    local accordion, fold, signature = profile.tracker.accordion, profile.tracker.foldOthers, f.textSignature
    profile.tracker.accordion, profile.tracker.foldOthers, f.textSignature = false, false, nil
    QM.currentWaypoint = {questId = 43}
    QM:RefreshTrackerHighlight()
    assert(not card.strip:IsShown() and not card.surface.path:match("track_focus$"))
    assert(rows[2].card.strip:IsShown() and rows[2].card.surface.path:match("track_focus$"))
    QM.currentWaypoint = {questId = 42}
    QM:RefreshTrackerHighlight()
    profile.tracker.accordion, profile.tracker.foldOthers, f.textSignature = accordion, fold, signature
    other.isComplete = true
    QM:UpdateTracker()
    assert(rows[2].card.surface.path:match("track_ready$") and not rows[2].card.progress:IsShown())
    other.isComplete = nil
    QM:UpdateTracker()
    assert(not rows[2].card.surface.path:match("track_ready$"))
    profile.tracker.windowStyle = "minimal"
    QM:UpdateTracker()
    assert(not f.header.dusk:IsShown() and not card.surface.path:match("track_focus$"))
    assert(rows[1].levelText:GetText() == "[14]")
    profile.tracker.windowStyle = nil
    profile.tracker.showBorder = false
    QM:UpdateTracker()
    assert(not f.frameArt.shown)
    profile.tracker.showBorder = true
    QM.currentWaypoint = nil
    QM:UpdateTracker()
    assert(not rows[2].card.progress:IsShown())
    assert(not card.tracked and not card.strip:IsShown() and card.surface.color[4] == 0)
    QM:ApplySkin("modern")
    QM:UpdateInfoBar()
    QM:UpdateTracker()
    assert(not info.docked and card.strip:IsShown() and not block.preview:IsShown())
    assert(not block.rollers[2]:IsShown())
    assert(block.heroSlice.shown and card.surface.path == QM.UI.Art("quest_panel"))
    assert(not block.chevron.box:IsShown() and block.chevron.b:IsShown())
    assert(not f.frameArt.shown and not f.header.dusk:IsShown() and rows[1].levelText:GetText() == "14")
    assert(not card.rule:IsShown() and not rows[1].collapseBtn.chevron.arrow:IsShown())
    assert(rows[2].collapseBtn.chevron.b:IsShown())
    assert(block.actions.buttons[1].art.path == QM.UI.Icon("pill"))
end
do
    function widget:GetChildren() end
    function widget:GetRegions() end
    function widget:GetPoint() return "CENTER" end
    QM:ApplySkin("astral")
    local settings = QM:CreateSettingsPanel()
    assert(settings.trim.path:match("track_frame$"))
    assert(settings.surface.path:match("classic_hide$"))
    assert(settings.tabs.general.surface.path:match("book_tab$"))
    assert(settings.titleBand.path:match("book_forge$"))
    assert(settings.spine.path:match("book_spine$") and settings.searchBox.glass.path:match("folio_lens$"))
    local n = 0
    for id, tab in pairs(settings.tabs) do
        assert(tab.icon.path:match("folio_" .. id .. "$"))
        tab.scripts.OnEnter(tab)
        tab.scripts.OnLeave(tab)
        n = n + 1
    end
    assert(n == 11)
    settings:SetWidth(600)
    settings:LayoutSidebar(560)
    assert(settings.header.crest.path:match("classic_seal$"))
    settings:SetWidth(1100)
    settings:LayoutSidebar(800)
    assert(settings.header.crest.path:match("classic_crest$"))
    profile.animations = true
    QM:SelectTab("tracker")
    local tab = settings.tabs.tracker
    assert(tab.trackerSpark:IsShown() and tab.indicator.path:match("book_ribbon$"))
    QM:SelectTab("general")
    assert(not tab.trackerSpark:IsShown())
    profile.animations = false
    QM:SelectTab("tracker")
    assert(not tab.trackerSpark:IsShown())
    assert(settings.tabs.tracker.indicator:IsShown() and not settings.tabs.general.indicator:IsShown())
    QM.Routes = QM.Routes or {}
    QM.Routes.Library = {OnChanged = noop}
    QM.Routes.Codec = {ForEditBox = function(text) return text end}
    loadModule("Modules/Routes/Options")
    local transfer = QM.Routes.ShowTransferWindow({text = "Test"})
    assert(transfer.leather.path:match("classic_hide$") and transfer.closeButton.plate.path:match("book_button$"))
    assert(transfer.qmTrim.path:match("track_frame$"))
    assert(transfer.edit:GetText() == "Test" and not transfer.confirmButton:IsShown())
    transfer:Hide()
    QM:ApplySkin("modern")
    assert(not transfer.leather.path and not transfer.closeButton.plate.path)
    QM:RebuildSettingsWindow()
    assert(not QM.OptionsUI.Frame().titleBand and not view.qmTrim.path)
    loadModule("Modules/TrackerExtras")
    local voice = QM.TrackerExtras.VoiceButton(CreateFrame("Frame"))
    function QM:VoiceOverPlaying() return false end
    QM.TrackerExtras.PaintVoiceButton(voice, 42)
    assert(voice.icon.path == QM.UI.Icon("play"))
    QM:ApplySkin("astral")
    QM.TrackerExtras.PaintVoiceButton(voice, 42)
    assert(voice.icon.path:match("classic_voice$"))
    function QM:VoiceOverPlaying() return true end
    QM.TrackerExtras.PaintVoiceButton(voice, 42)
    assert(voice.icon.path == QM.UI.Icon("stop"))
end
-- Shared Classic artwork on the smaller windows. Keep the same instances
-- through a skin change, including the scroll and dark dialogue layouts.
do
    profile.animations = true
    local UI = QM.UI
    local f = CreateFrame("Frame")
    local badge = UI.GuildBadge(f, "guild_road", 24, 4)
    local band = UI.GuildBand(f, 26)
    local case = UI.GuildCase(f)
    assert(case == UI.GuildCase(f) and case.path:match("guild_case$"))
    f.scripts.OnShow()
    local total = allocations
    local motion = f.qmSpark.qmMotion.reflection
    assert(motion:IsPlaying() and f.qmSpark:IsShown())
    f.scripts.OnShow()
    assert(allocations == total and motion:IsPlaying())
    profile.animations = false
    f.scripts.OnShow()
    assert(not motion:IsPlaying() and not f.qmSpark:IsShown())
    QM:ApplySkin("modern")
    assert(not case.path and not band.path and not badge.path and not f.qmSpark.path)
    QM:ApplySkin("astral")
    assert(case.path and band.path and badge.path)

    local a, b, c = CreateFrame("Frame"), CreateFrame("Frame"), CreateFrame("Frame")
    a:SetHeight(62)
    b:SetHeight(106)
    UI.Notice(a, 140)
    UI.Notice(b, 140, true)
    UI.Notice(c, 110)
    a.scripts.OnShow()
    b.scripts.OnShow()
    c.scripts.OnShow()
    assert(a.points.TOP[4] == -140 and b.points.TOP[4] == -210 and c.points.TOP[4] == -324)
    b:SetHeight(150)
    b.scripts.OnSizeChanged()
    assert(c.points.TOP[4] == -368)
    b.scripts.OnDragStart()
    assert(c.points.TOP[4] == -210)
    a:Hide()
    assert(c.points.TOP[4] == -110 and b.points.TOP[4] == -210)
    c:Hide()

    for _, name in ipairs({"Achievements", "WhileHere", "DungeonPickup", "QuestCleanup", "RareAlert",
            "FlightTimes", "LevelSplits", "BreathWarning", "Voice", "Dialogue", "Places", "QuestgiverIcons",
            "ZoneLevels", "Community", "Onboarding", "QuestBagMarks", "Nameplates", "QuestPopup", "Routes/Guide"}) do
        loadModule("Modules/" .. name)
    end
    QM.Achievements:Toast({id = "test", name = "Meilenstein", points = 10})
    local toast = QM.Achievements.toast
    assert(toast.icon.path:match("guild_laurel$") and not toast.qmSpark)
    assert(QM.RareAlert:MakeCard().qmCase.path)
    assert(QM.DungeonPickup:ShowCard({name = "Das Verlies"}, {}, 0))
    assert(QM.DungeonPickup.card.qmCase.path)
    assert(QM.QuestCleanup:Build().qmCase.path and QM.Splits:CreateWindow().qmCase.path)
    assert(QM.WhileHere:Build().qmCase.path)
    assert(QM.BreathWarning:Warn() and QM.BreathWarning.pulse.edges[1].path:match("guild_warning$"))
    QM.BreathWarning:Calm()
    assert(not QM.BreathWarning.pulse:IsShown())
    function QM.FlightTimes:StatusText() return string.rep("Sturmwind ", 12) end
    QM.FlightTimes:ShowStatus()
    assert(QM.FlightTimes.statusFrame:GetWidth() > 320)
    QM.FlightTimes:HideStatus()

    QM.Routes.HowTo:Show(1)
    QM.Routes.HowTo:Select(13)
    local oldItem = GetContainerItemID
    GetContainerItemID = function() return 7 end
    local button = CreateFrame("Button")
    QM.QuestBagMarks:Paint(button, 1, 1, {[7]=true})
    assert(QM.QuestBagMarks.marks[button].path:match("guild_satchel$"))
    QM.QuestBagMarks:Paint(button, 1, 1, {})
    assert(not QM.QuestBagMarks.marks[button]:IsShown())
    GetContainerItemID = oldItem
    local oldMap, oldAPI, oldEnum = WorldMapFrame, C_Map, Enum
    WorldMapFrame = CreateFrame("Frame")
    local canvas = CreateFrame("Frame")
    function WorldMapFrame:GetCanvas() return canvas end
    function WorldMapFrame:GetMapID() return 1 end
    C_Map = {GetMapInfo = function() return {mapType = 2} end}
    Enum = {UIMapType = {Continent = 2}}
    function QM.ZoneLevels:Places()
        return {{band = {low=10, high=20}, x=0.2, y=0.3, name="Westfall"}}
    end
    assert(QM.ZoneLevels:Draw() == 1)
    local label = QM.ZoneLevels.labels[1]
    assert(label.plate:IsShown())
    WorldMapFrame:Hide()
    assert(QM.ZoneLevels:Draw() == 0 and not label.plate:IsShown())
    local places = QM.Places:MakePanel()
    WorldMapFrame, C_Map, Enum = oldMap, oldAPI, oldEnum

    local d = QM.Dialogue
    profile.dialogue = {style = "dark"}
    local dialog = d:MakeFrame()
    d:Layout(dialog, true, "gossip")
    assert(dialog.ring.path:match("guild_portrait$") and dialog.ring:IsShown())
    assert(d:SymbolArt({kind = "active", complete = true}):match("atlas_ask$"))
    assert(d:SymbolArt({repeatable = true}):match("atlas_daily$"))
    local rewards = {{name = "Klinge", texture = "item", quality = 1}}
    d.page = {rewards = {}}
    d:Items(0, 0, rewards, true)
    assert(dialog.items[1].slot.path:match("guild_slot$"))
    QM.Places:Style(places)
    assert(places.banner:IsShown())
    QM.Voice.current = {kind = "place", speaker = "Test", title = "Westfall"}
    QM.Voice:RefreshBar()
    profile.dialogue.style = "scroll"
    QM.Voice:RefreshBar()
    d:Layout(dialog, true, "gossip")
    d.choice = 1
    d:Items(0, 0, rewards, true)
    assert(dialog.items[1].slot.path:match("slot_chosen$"))
    d.choice = nil
    d:Items(0, 0, rewards, true)
    assert(dialog.items[1].slot.path:match("guild_slot$"))
    assert(not dialog.ring:IsShown() and dialog.frameRing.path:match("guild_portrait$"))
    QM.Places:Style(places)
    assert(not places.banner:IsShown())
    QM:ShowQuestNoteDialog(123, "Westfall")
    assert(QM.noteDialog.qmCase.path and QM.noteDialog.title:GetText():find(QM.L.ADD_NOTE, 1, true))
    QM.Community:Build()
    QM.Community:Render()
    assert(QM.Community.frame.heroIcon.path:match("guild_shield$"))
    widget.GetRight, widget.GetBottom = noop, noop
    local toc = assert(io.open("QuestMaster.toc", "r"))
    local version = assert(toc:read("*a"):match("## Version: ([^%s]+)"))
    if version:match("^%d+%.%d+%.%d+$") then assert(version == QM.Onboarding.NEWS_ID) end
    toc:close()
    QM.Onboarding:Build()
    for i, page in ipairs(QM.Onboarding.PAGES) do
        QM.Onboarding.index = i
        QM.Onboarding:Render()
        assert(QM.Onboarding.frame.icon.path:match("Astral"), page.id)
    end
    QM.Onboarding.index = 2
    QM.Onboarding:Render()
    assert(QM.Onboarding.frame.icon.path:match("folio_tracker$"))
    QM:ApplySkin("modern")
    d:Layout(dialog, true, "gossip")
    assert(not dialog.frameRing.path:match("guild_portrait$"))
    assert(not toast.qmCase.path and not places.banner.path)
end
dofile(".github/tests/journal_waypoint.lua")
print("UI regression checks passed")
