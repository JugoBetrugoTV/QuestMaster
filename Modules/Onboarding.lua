--[[
    QuestMaster onboarding
    ----------------------
    The tour: everything QuestMaster does, in twenty-two short chapters - the
    tracker and its info bar, the journal, the guide, routes, Discovery
    (WoW Forever's new quests, learned while playing), the voices, the arrow
    and the world marker, map and minimap, tooltips and drop chances, the
    mentor, automation, the group, statistics, achievements, key bindings and
    the controller, profiles. A quick setup on the first page (all ten
    languages, guide, world marker, voices, animations).

    Each chapter: a header with a big symbol, the chapter's name and a line
    on what it is for, then up to four feature tiles (the news page has the list of changes instead)
    and, on most, a few quick settings - the same switches as in the settings window,
    set right there (Tour.OPTIONS).
    A progress line runs
    along the top, the dots at the foot and the list of chapters at the top
    jump to any chapter, and a page
    lights up the part of the screen it talks about with a gold frame. Some
    chapters have a button to try it at once (open the journal, show the
    info bar's details, open the settings).

    When it shows: on every login of a character that has not finished or
    skipped this version of the tour - so each new character gets it, and
    one that logs out half way through sees it again, at the chapter it had
    reached. "Skip the tour" ends
    it for this character; the cross and Escape only close it for now. The
    last page (and Settings > General) switch it off for new characters
    altogether. "/qm tour" shows it again any time.
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function AccentCode() return QM.UI and QM.UI.AccentCode and QM.UI.AccentCode() or "|cFFFFD700" end
local L = QM.L

QM.Onboarding = QM.Onboarding or {}
local Tour = QM.Onboarding

-- 3: per character, fourteen chapters, every feature
-- 4: the Discovery chapter (WoW Forever's new quests). A page with
--    `since = N` is new in version N: a character that has seen an older
--    version is shown the new pages only, not the whole tour again.
-- 5: the looks (designs) and the marks on the map (every place, axe / bag /
--    gear, a colour for each quest); quick settings on the chapters
-- 6: (3.8.0) the dialogue window, the stories heard, the diary and the journey
--    recorder - four chapters together before the keys, so a character that saw
--    version 5 gets them, the keys, the profiles, the news and the end
local TOUR_VERSION = 6
-- The news page: what is new in this update, shown at every login and reload
-- until the player ticks "do not show this again" (and inside the tour for a
-- character that gets all of it). It names the version of the update it
-- describes, which must be the addon's own (a test holds the two together) -
-- so an update that does not renew the page does not get past the tests.
-- Each update: rewrite the page's texts
-- (T3_NEWS_*), thank every other addon or project whose findings it uses,
-- and set the new id.
Tour.NEWS_ID = "3.35.1"

-- The changes of this version, for the news page: {kind, text key}. "new" is
-- a green plus, "fix" an orange star. Renewed with every update, like the
-- page's tiles (the texts are CL_<n> in the locale files).
Tour.CHANGES = {
    {"fix", "CL_337"},
    {"new", "CL_336"},
    {"fix", "CL_335"},
    {"new", "CL_334"},
    {"fix", "CL_333"},
    {"new", "CL_332"},
    {"new", "CL_331"},
    {"new", "CL_328"},
    {"new", "CL_329"},
    {"new", "CL_330"},
    {"new", "CL_327"},
    {"new", "CL_326"},
    {"new", "CL_325"},
    {"new", "CL_324"},
    {"new", "CL_323"},
    {"new", "CL_322"},
    {"new", "CL_321"},
    {"new", "CL_320"},
    {"new", "CL_319"},
    {"new", "CL_317"},
    {"fix", "CL_318"},
    {"new", "CL_316"},
    {"fix", "CL_315"},
    {"new", "CL_314"},
    {"new", "CL_313"},
    {"new", "CL_312"},
    {"new", "CL_311"},
    {"new", "CL_310"},
    {"new", "CL_309"},
    {"fix", "CL_308"},
    {"new", "CL_307"},
    {"new", "CL_306"},
    {"fix", "CL_305"},
    {"new", "CL_304"},
    {"new", "CL_303"},
    {"new", "CL_301"},
    {"new", "CL_302"},
    {"new", "CL_300"},
    {"fix", "CL_299"},
    {"new", "CL_298"},
    {"new", "CL_295"},
    {"new", "CL_296"},
    {"new", "CL_297"},
    {"fix", "CL_294"},
    {"fix", "CL_293"},
    {"fix", "CL_292"},
    {"fix", "CL_290"},
    {"new", "CL_291"},
    {"fix", "CL_288"},
    {"fix", "CL_289"},
    {"new", "CL_285"},
    {"new", "CL_286"},
    {"fix", "CL_287"},
    {"new", "CL_282"},
    {"new", "CL_283"},
    {"new", "CL_284"},
    {"new", "CL_280"},
    {"fix", "CL_281"},
    {"fix", "CL_279"},
    {"new", "CL_277"},
    {"new", "CL_278"},
    {"new", "CL_276"},
    {"new", "CL_274"},
    {"new", "CL_273"},
    {"fix", "CL_275"},
    {"fix", "CL_271"},
    {"fix", "CL_272"},
    {"new", "CL_270"},
    {"new", "CL_269"},
    {"new", "CL_268"},
    {"new", "CL_267"},
    {"new", "CL_266"},
    {"fix", "CL_265"},
    {"new", "CL_264"},
    {"new", "CL_263"},
    {"new", "CL_262"},
    {"new", "CL_261"},
    {"new", "CL_260"},
    {"new", "CL_259"},
    {"new", "CL_258"},
    {"new", "CL_256"},
    {"fix", "CL_257"},
    {"fix", "CL_255"},
    {"new", "CL_254"},
    {"new", "CL_253"},
    {"new", "CL_252"},
    {"new", "CL_251"},
    {"new", "CL_250"},
    {"new", "CL_249"},
    {"new", "CL_248"},
    {"new", "CL_247"},
    {"new", "CL_246"},
    {"new", "CL_245"},
    {"new", "CL_244"},
    {"new", "CL_243"},
    {"new", "CL_242"},
    {"fix", "CL_241"},
    {"new", "CL_240"},
    {"new", "CL_239"},
    {"fix", "CL_238"},
    {"fix", "CL_237"},
    {"fix", "CL_236"},
    {"new", "CL_235"},
    {"fix", "CL_231"},
    {"fix", "CL_232"},
    {"fix", "CL_233"},
    {"fix", "CL_234"},
    {"fix", "CL_230"},
    {"fix", "CL_229"},
    {"fix", "CL_228"},
    {"fix", "CL_227"},
    {"fix", "CL_226"},
    {"fix", "CL_225"},
    {"new", "CL_224"},
    {"fix", "CL_223"},
    {"fix", "CL_222"},
    {"new", "CL_221"},
    {"fix", "CL_220"},
    {"fix", "CL_219"},
    {"new", "CL_218"},
    {"new", "CL_217"},
    {"fix", "CL_215"},
    {"new", "CL_216"},
    {"fix", "CL_214"},
    {"fix", "CL_213"},
    {"fix", "CL_212"},
    {"new", "CL_211"},
    {"new", "CL_210"},
    {"new", "CL_209"},
    {"new", "CL_208"},
    {"new", "CL_207"},
    {"fix", "CL_206"},
    {"new", "CL_205"},
    {"fix", "CL_204"},
    {"new", "CL_203"},
    {"fix", "CL_202"},
    {"new", "CL_201"},
    {"new", "CL_200"},
    {"fix", "CL_199"},
    {"fix", "CL_198"},
    {"new", "CL_197"},
    {"fix", "CL_196"},
    {"new", "CL_195"},
    {"fix", "CL_194"},
    {"new", "CL_193"},
    {"new", "CL_192"},
    {"new", "CL_191"},
    {"fix", "CL_190"},
    {"new", "CL_189"},
    {"new", "CL_188"},
    {"new", "CL_187"},
    {"new", "CL_186"},
    {"new", "CL_185"},
    {"fix", "CL_184"},
    {"new", "CL_183"},
    {"fix", "CL_182"},
    {"new", "CL_181"},
    {"new", "CL_180"},
    {"new", "CL_179"},
    {"new", "CL_178"},
    {"new", "CL_177"},
    {"new", "CL_176"},
    {"fix", "CL_175"},
    {"new", "CL_174"},
    {"new", "CL_173"},
    {"new", "CL_172"},
    {"new", "CL_171"},
    {"new", "CL_170"},
    {"fix", "CL_169"},
    {"fix", "CL_168"},
    {"new", "CL_167"},
    {"new", "CL_166"},
    {"new", "CL_165"},
    {"new", "CL_164"},
    {"new", "CL_163"},
    {"new", "CL_162"},
    {"fix", "CL_161"},
    {"fix", "CL_160"},
    {"fix", "CL_159"},
    {"new", "CL_158"},
    {"new", "CL_157"},
    {"new", "CL_156"},
    {"fix", "CL_155"},
    {"new", "CL_154"},
    {"new", "CL_153"},
    {"new", "CL_152"},
    {"new", "CL_151"},
    {"new", "CL_150"},
    {"fix", "CL_149"},
    {"fix", "CL_148"},
    {"new", "CL_147"},
    {"new", "CL_146"},
    {"new", "CL_145"},
    {"new", "CL_144"},
    {"new", "CL_143"},
    {"new", "CL_142"},
    {"new", "CL_141"},
    {"new", "CL_140"},
    {"new", "CL_139"},
    {"new", "CL_138"},
    {"new", "CL_137"},
    {"new", "CL_133"},
    {"new", "CL_134"},
    {"new", "CL_135"},
    {"new", "CL_136"},
    {"new", "CL_132"},
    {"new", "CL_129"},
    {"new", "CL_130"},
    {"fix", "CL_131"},
    {"new", "CL_127"},
    {"new", "CL_128"},
    {"new", "CL_125"},
    {"fix", "CL_126"},
    {"new", "CL_123"},
    {"new", "CL_124"},
    {"new", "CL_122"},
    {"fix", "CL_121"},
    {"new", "CL_119"},
    {"new", "CL_120"},
    {"fix", "CL_118"},
    {"fix", "CL_117"},
    {"new", "CL_115"},
    {"new", "CL_116"},
    {"new", "CL_113"},
    {"new", "CL_114"},
    {"new", "CL_111"},
    {"new", "CL_112"},
    {"new", "CL_109"},
    {"new", "CL_110"},
    {"fix", "CL_108"},
    {"fix", "CL_107"},
    {"fix", "CL_106"},
    {"fix", "CL_105"},
    {"fix", "CL_104"},
    {"fix", "CL_103"},
    {"fix", "CL_102"},
    {"new", "CL_101"},
    {"new", "CL_100"},
    {"fix", "CL_99"},
    {"fix", "CL_98"},
    {"new", "CL_97"},
    {"new", "CL_96"},
    {"new", "CL_95"},
    {"new", "CL_94"},
    {"new", "CL_93"},
    {"new", "CL_92"},
    {"new", "CL_91"},
    {"new", "CL_88"},
    {"new", "CL_87"},
    {"new", "CL_86"},
    {"new", "CL_85"},
    {"fix", "CL_84"},
    {"new", "CL_83"},
    {"fix", "CL_82"},
    {"fix", "CL_81"},
    {"new", "CL_80"},
    {"fix", "CL_79"},
    {"new", "CL_78"},
    {"fix", "CL_77"},
    {"fix", "CL_76"},
    {"fix", "CL_75"},
    {"fix", "CL_74"},
    {"fix", "CL_72"},
    {"new", "CL_73"},
    {"new", "CL_70"},
    {"new", "CL_71"},
    {"fix", "CL_68"},
    {"new", "CL_69"},
    {"fix", "CL_66"},
    {"new", "CL_67"},
    {"fix", "CL_60"},
    {"new", "CL_61"},
    {"new", "CL_62"},
    {"new", "CL_64"},
    {"new", "CL_63"},
    {"fix", "CL_65"},
    {"new", "CL_57"},
    {"new", "CL_56"},
    {"fix", "CL_59"},
    {"fix", "CL_58"},
    {"new", "CL_55"},
    {"fix", "CL_54"},
    {"new", "CL_53"},
    {"new", "CL_52"},
    {"fix", "CL_51"},
    {"fix", "CL_50"},
    {"fix", "CL_49"},
    {"fix", "CL_48"},
    {"fix", "CL_47"},
    {"new", "CL_46"},
    {"new", "CL_45"},
    {"new", "CL_44"},
    {"new", "CL_43"},
    {"new", "CL_42"},
    {"new", "CL_41"},
    {"new", "CL_40"},
    {"new", "CL_39"},
    {"new", "CL_38"},
    {"fix", "CL_37"},
    {"fix", "CL_36"},
    {"new", "CL_35"},
    {"new", "CL_34"},
    {"fix", "CL_33"},
    {"new", "CL_32"},
    {"fix", "CL_31"},
    {"new", "CL_30"},
    {"new", "CL_29"},
    {"fix", "CL_28"},
    {"new", "CL_27"},
    {"new", "CL_26"},
    {"new", "CL_25"},
    {"new", "CL_24"},
    {"fix", "CL_23"},
    {"fix", "CL_22"},
    {"new", "CL_21"},
    {"new", "CL_20"},
    {"fix", "CL_19"},
}
-- 2.65.0: every page in the same window, what does not fit scrolls. The window used
-- to take the height of each page and shrink as a whole on a small screen.
local WIDTH, HEIGHT = 580, 660
local MIN_HEIGHT = 460
local HEADER = 136          -- the header band, from the top
-- The footer, from the bottom: the buttons on one line, the chapter dots on
-- a line of their own above them (on one line the dots ran into "Back" and
-- "Next", the more so in languages with longer words)
local FOOTER = 84
local FOOTER_NEWS = 46      -- the news alone: no dots, only the button
local BUTTON_ROW = 14       -- the buttons' bottom edge
local DOT_ROW = 54          -- the dots' bottom edge
local DOT_STEP = 15         -- dot to dot: room for the wider current one
local PAD = 24
local CREDITS_VIEW = 78     -- the thanks show this much before they scroll
local CHANGES_VIEW = 216    -- the changes of this version, before they scroll
local CHANGES_VIEW_SHORT = 130  -- the same under the picture for the voices
local PROMO_WIDTH = 340     -- the picture for the voices (2 : 1), its words beside it

local function UI() return QM.UI end
local function Icon(name) return QM.UI and QM.UI.Icon and QM.UI.Icon(name) or nil end

local function Gold()
    local c = QM.currentTheme and QM.currentTheme.accent
    if c then return c[1], c[2], c[3] end
    return 0.95, 0.78, 0.25
end

-- Account-wide: tips, and whether new characters get the tour
local function Store()
    local global = QM.db and QM.db.global
    if not global then return {} end
    global.onboarding = global.onboarding or {}
    return global.onboarding
end

-- Per character: whether this one has finished or skipped the tour
local function CharStore()
    local char = QM.db and QM.db.char
    if not char then return {} end
    char.onboarding = char.onboarding or {}
    return char.onboarding
end

-- ============================================================================
-- Quick settings on a chapter
-- ============================================================================
-- The most important switches of what the chapter is about, the same as in
-- the settings window (they read and write the same values and do what the
-- window's do), so a new player sets QuestMaster up while reading about it.
-- {"toggle", label key, get, set}
-- {"slider", label key, min, max, step, get, set, format}
-- {"dropdown", label key, choices (a function), get, set}

local function Profile() return QM.db.profile end
local function TrackerSettings() return (QM.TrackerSettings and QM:TrackerSettings()) or Profile().tracker end
local function Percent(v) return string.format("%.0f%%", v * 100) end
local function Whole(v) return string.format("%d", v) end
local function Redraw(name) if QM[name] then QM[name](QM) end end

-- The voices: the same as Settings > General (Voice:Enabled knows "on until the
-- player says otherwise"); also a switch of the first page
local function VoiceSettings()
    local profile = Profile()
    profile.voice = profile.voice or {}
    return profile.voice
end
local function VoiceOn()
    if QM.Voice and QM.Voice.Enabled then return QM.Voice:Enabled() end
    local voice = VoiceSettings()
    return voice.enabled == true or not voice.chosen
end
local function SetVoiceOn(v)
    if QM.Voice and QM.Voice.SetEnabled then
        QM.Voice:SetEnabled(v)
    else
        local voice = VoiceSettings()
        voice.enabled, voice.chosen = v, true
    end
    Redraw("UpdateTracker")
end
local function Reminders()
    local profile = Profile()
    profile.reminders = profile.reminders or {}
    return profile.reminders
end
local function MentorChanged()
    if QM.Mentor and QM.Mentor.Changed then QM.Mentor:Changed() else Redraw("UpdateInfoBar") end
end
local function OpenSettingsAt(tab)
    if not (_G.SettingsFrame and _G.SettingsFrame:IsShown()) and QM.ToggleSettings then QM:ToggleSettings() end
    if QM.SelectTab then QM:SelectTab(tab) end
end

-- 3.8.0: the dialogue window's, the diary's and the journey's settings (as in their cards)
local function DialogueSettings()
    local profile = Profile()
    profile.dialogue = profile.dialogue or {}
    return profile.dialogue
end
local function DialogueApply() if QM.Dialogue and QM.Dialogue.Apply then QM.Dialogue:Apply() end end
local function DiarySettings()
    local profile = Profile()
    profile.diary = profile.diary or {}
    return profile.diary
end

local function DesignChoices()
    local choices = {{value = "", text = L["DESIGN_DEFAULT"]}}
    local D = QM.Design
    for _, id in ipairs(D and D.ORDER or {}) do
        local def = D.LIST and D.LIST[id]
        if def then choices[#choices + 1] = {value = id, text = L[def.name]} end
    end
    return choices
end

-- 3.17.2: the tracker's layout, chosen when the player meets it (Modules\TrackerRails.lua)
local function LayoutChoices()
    -- 3.21.0: the menus in the header first (the default)
    return {{value = "menus", text = L["TRACKER_LAYOUT_MENUS"]}, {value = "rails", text = L["TRACKER_LAYOUT_RAILS"]},
        {value = "classic", text = L["TRACKER_LAYOUT_CLASSIC"]}}
end

Tour.OPTIONS = {
    tracker = {
        {"dropdown", "TRACKER_LAYOUT", LayoutChoices,
            function() return QM.Rails and QM.Rails:Layout() or "menus" end,
            function(v) if QM.Rails then QM.Rails:SetLayout(v) end end},
        {"toggle", "LOCK_FRAMES", function() return Profile().lockFrames end,
            function(v) Profile().lockFrames = v; Redraw("UpdateLockIcon") end},
        {"slider", "FONT_SIZE", 8, 30, 1, function() return TrackerSettings().fontSize or 9 end,
            function(v) TrackerSettings().fontSize = v; Redraw("UpdateTracker") end, Whole},
        {"toggle", "TRACKER_ACCORDION", function() return TrackerSettings().accordion ~= false end,
            function(v) TrackerSettings().accordion = v; Redraw("UpdateTracker") end},
        {"toggle", "FOLD_OTHERS", function() return TrackerSettings().foldOthers == true end,
            function(v) TrackerSettings().foldOthers = v; Redraw("UpdateTracker") end},
        {"toggle", "FOCUS_LAYOUT", function()
                if QM.FocusLayoutOn then return QM:FocusLayoutOn() end
                return TrackerSettings().focusLayout == true
            end,
            function(v)
                if QM.SetFocusLayout then QM:SetFocusLayout(v) else TrackerSettings().focusLayout = v end
                Redraw("UpdateTracker")
            end},
    },
    looks = {
        {"dropdown", "DESIGN_TITLE", DesignChoices,
            function() return QM.Design and QM.Design:Active() or "" end,
            function(v) if QM.Design then QM.Design:Select(v ~= "" and v or nil) end end},
        {"toggle", "STAGE_LAYOUT", function() return TrackerSettings().stageLayout ~= false end,
            function(v)
                TrackerSettings().stageLayout = v
                Redraw("UpdateTracker")
                if QM.Design and QM.Design.Refresh then QM.Design:Refresh() end
            end},
        -- big buttons (in the guide, 2.43.0) or the small ones in its header
        {"toggle", "GUIDE_ACTION_BAR", function()
                local v = Profile().guide.actionBar
                return v ~= false and v ~= "header"
            end,
            function(v) Profile().guide.actionBar = v and "guide" or "header"; Redraw("UpdateTracker") end},
        {"toggle", "QUEST_TEXT", function() return TrackerSettings().showQuestText == true end,
            function(v) TrackerSettings().showQuestText = v; Redraw("UpdateTracker") end},
    },
    guide = {
        {"toggle", "GUIDE_AUTO_WAYPOINT", function() return Profile().guide.autoWaypoint end,
            function(v)
                Profile().guide.autoWaypoint = v
                if v and QM.Guide and QM.Guide.SetWaypointToCurrent then QM.Guide:SetWaypointToCurrent(true) end
            end},
        {"toggle", "GUIDE_HIDE_TRIVIAL", function() return Profile().guide.hideTrivial end,
            function(v)
                Profile().guide.hideTrivial = v
                if QM.Guide and QM.Guide.Rebuild then QM.Guide:Rebuild(true) end
            end},
    },
    voices = {
        {"toggle", "VOICE_ENABLE", VoiceOn, SetVoiceOn},
        {"toggle", "VOICE_ON_TALK", function() return VoiceSettings().readOnTalk ~= false end,
            function(v) VoiceSettings().readOnTalk = v end},
        {"toggle", "VOICE_AUTOPLAY", function() return VoiceSettings().autoplay ~= false end,
            function(v) VoiceSettings().autoplay = v end},
    },
    mentor = {
        {"toggle", "MENTOR_TRAIN", function() return Reminders().train ~= false end,
            function(v) Reminders().train = v; MentorChanged() end},
        {"toggle", "MENTOR_TALENTS", function() return Reminders().talents ~= false end,
            function(v) Reminders().talents = v; MentorChanged() end},
        {"toggle", "MENTOR_MOUNT", function() return Reminders().mount ~= false end,
            function(v) Reminders().mount = v; MentorChanged() end},
        {"toggle", "GEAR_TOOLTIP", function() return not (Profile().gear and Profile().gear.tooltip == false) end,
            function(v)
                Profile().gear = Profile().gear or {}
                Profile().gear.tooltip = v
                if QM.Gear then QM.Gear.lineCache = nil end
            end},
    },
    achievements = {
        {"toggle", "ACH_ANNOUNCE", function() return not (Profile().achievements and Profile().achievements.announce == false) end,
            function(v)
                Profile().achievements = Profile().achievements or {}
                Profile().achievements.announce = v
            end},
    },
    arrow = {
        {"toggle", "ENABLE_ARROW", function() return Profile().arrow.enabled end,
            function(v) Profile().arrow.enabled = v; Redraw("UpdateArrowVisibility") end},
        {"toggle", "WORLD_MARKER_SHOW", function() return Profile().arrow.worldMarker ~= false end,
            function(v) Profile().arrow.worldMarker = v end},
        {"slider", "ARROW_SIZE", 0.5, 2.5, 0.1, function() return Profile().arrow.scale or 1.0 end,
            function(v) Profile().arrow.scale = v; Redraw("UpdateArrowSettings") end, Percent},
        {"dropdown", "DISTANCE_UNIT",
            function() return {{value = "yards", text = L["UNIT_YARDS"]}, {value = "meters", text = L["UNIT_METERS"]}} end,
            function() return Profile().arrow.distanceUnit == "meters" and "meters" or "yards" end,
            function(v) if QM.SetDistanceUnit then QM:SetDistanceUnit(v) else Profile().arrow.distanceUnit = v end end},
    },
    map = {
        {"toggle", "AVAILABLE_QUESTS", function() return Profile().map.showAvailablePins ~= false end,
            function(v) Profile().map.showAvailablePins = v; Redraw("UpdateMapPins") end},
        {"toggle", "TURNIN_PINS", function() return Profile().map.showTurnInPins ~= false end,
            function(v) Profile().map.showTurnInPins = v; Redraw("UpdateMapPins") end},
        {"toggle", "ENABLE_MINIMAP_PINS", function() return Profile().map.enableMinimap ~= false end,
            function(v) Profile().map.enableMinimap = v; Redraw("UpdateMinimapPins") end},
    },
    marks = {
        {"toggle", "OBJECTIVE_PINS", function() return Profile().map.showObjectivePins ~= false end,
            function(v) Profile().map.showObjectivePins = v; Redraw("UpdateMapPins") end},
        {"toggle", "ALL_SPAWNS", function() return Profile().map.allSpawnPoints ~= false end,
            function(v) Profile().map.allSpawnPoints = v; Redraw("UpdateMapPins") end},
        {"toggle", "MAP_QUEST_COLORS", function() return Profile().map.questColors ~= false end,
            function(v) Profile().map.questColors = v; Redraw("UpdateMapPins") end},
        {"dropdown", "MAP_SYMBOL_STYLE",
            function()
                return {{value = "medal", text = L["MAP_STYLE_MEDAL"]}, {value = "wow", text = L["MAP_STYLE_WOW"]},
                    {value = "drawn", text = L["MAP_STYLE_DRAWN"]}}
            end,
            function()
                local style = Profile().map.symbolStyle
                return (style == "wow" or style == "drawn") and style or "medal"
            end,
            function(v)
                Profile().map.symbolStyle = v
                Redraw("InvalidateAvailableQuestCache")
                Redraw("UpdateMapPins")
                if QM.Townsfolk and QM.Townsfolk.Refresh then QM.Townsfolk:Refresh() end
            end},
        -- 2.94.0: pfQuest's discs for the objective marks
        {"dropdown", "MAP_MARK_STYLE",
            function()
                return {{value = "auto", text = L["MAP_MARK_STYLE_AUTO"]}, {value = "disc", text = L["MAP_MARK_STYLE_DISC"]}}
            end,
            function() return Profile().map.markStyle == "disc" and "disc" or "auto" end,
            function(v)
                Profile().map.markStyle = v
                Redraw("UpdateMapPins")
                Redraw("UpdateMinimapPins")
            end},
        {"slider", "PIN_SIZE", 0.5, 2.0, 0.1, function() return Profile().map.pinScale or 1.0 end,
            function(v) Profile().map.pinScale = v; Redraw("UpdateMapPinSettings") end, Percent},
    },
    auto = {
        {"toggle", "AUTO_ACCEPT", function() return Profile().auto.acceptQuests end,
            function(v) Profile().auto.acceptQuests = v end},
        {"toggle", "AUTO_COMPLETE", function() return Profile().auto.completeQuests end,
            function(v) Profile().auto.completeQuests = v end},
        {"toggle", "NPC_SELL_JUNK", function() return Profile().auto.sellJunk end,
            function(v) Profile().auto.sellJunk = v end},
    },
    -- 3.8.0
    dialogue = {
        {"toggle", "DIALOGUE_ON", function() return DialogueSettings().enabled == true end,
            function(v) DialogueSettings().enabled = v; DialogueApply() end},
        {"toggle", "DIALOGUE_HIDE_UI", function() return DialogueSettings().hideUI == true end,
            function(v) DialogueSettings().hideUI = v; DialogueApply() end},
        {"toggle", "DIALOGUE_CAMERA", function() return DialogueSettings().camera == true end,
            function(v) DialogueSettings().camera = v; DialogueApply() end},
        {"dropdown", "DIALOGUE_CAMERA_STYLE",
            function()
                return {{value = "cinematic", text = L["DIALOGUE_CAMERA_CINEMATIC"]}, {value = "close", text = L["DIALOGUE_CAMERA_CLOSE"]},
                    {value = "none", text = L["DIALOGUE_CAMERA_NONE"]}}
            end,
            function()
                local style = DialogueSettings().cameraStyle
                return (style == "close" or style == "none") and style or "cinematic"
            end,
            function(v) DialogueSettings().cameraStyle = v; DialogueApply() end},
        {"toggle", "DIALOGUE_TYPEWRITER", function() return DialogueSettings().typewriter ~= false end,
            function(v) DialogueSettings().typewriter = v; DialogueApply() end},
    },
    stories = {
        {"toggle", "DIALOGUE_BOOKS", function() return DialogueSettings().books ~= false end,
            function(v) DialogueSettings().books = v; DialogueApply() end},
        {"toggle", "VOICE_FOLLOW_WORDS", function() return VoiceSettings().followWords ~= false end,
            function(v)
                VoiceSettings().followWords = v
                if QM.Voice and QM.Voice.RefreshBar then QM.Voice:RefreshBar() end
            end},
    },
    diary = {
        {"toggle", "DIARY_ON", function() return DiarySettings().enabled ~= false end,
            function(v) DiarySettings().enabled = v; Redraw("UpdateInfoBar") end},
        {"toggle", "DIARY_WHISPERS", function() return DiarySettings().whispers ~= false end,
            function(v) DiarySettings().whispers = v end},
        {"toggle", "DIARY_LOOT_ON", function() return DiarySettings().loot ~= false end,
            function(v) DiarySettings().loot = v end},
        {"toggle", "TRACKER_DIARY_CHIP", function() return TrackerSettings().showDiaryChip ~= false end,
            function(v) TrackerSettings().showDiaryChip = v; Redraw("UpdateInfoBar") end},
    },
    journey = {
        {"toggle", "JOURNEY_ON",
            function()
                local J = QM.Routes and QM.Routes.Journey
                if J and J.Enabled then return J:Enabled() end
                return not (Profile().routes and Profile().routes.journey == false)
            end,
            function(v)
                Profile().routes = Profile().routes or {}
                Profile().routes.journey = v
            end},
    },
    group = {
        {"toggle", "ENABLE_PARTY_SYNC",
            function() return Profile().partySync and Profile().partySync.enabled end,
            function(v)
                if Profile().partySync then Profile().partySync.enabled = v end
                Redraw("UpdateTracker")   -- the party's marks beside the names (2.34.1)
            end},
        {"toggle", "ANNOUNCE_DONE", function() return Profile().announce.complete end,
            function(v) Profile().announce.complete = v end},
    },
}

-- ============================================================================
-- The chapters
-- ============================================================================
-- id, icon, chapter (a key for the small caps above the title; none on the
-- first and last page), title, text, tiles {icon, key} - the key names the
-- tile's title, key .. "_D" its line - what to light up, an optional button
-- to try it, setup (the first page) and final (the last).

local function TrackerTarget() return QM.TrackerFrame end
local function InfoBarTarget()
    local bar = QM.TrackerFrame and QM.TrackerFrame.infoBar
    if bar and bar.IsShown and bar:IsShown() then return bar end
    return QM.TrackerFrame
end
local function GuideTarget()
    local block = _G.QuestMasterGuideBlock
    if block and block.IsShown and block:IsShown() then return block end
    return nil
end
local function ArrowTarget() return QM.ArrowFrame end
-- 3.8.0: the tracker's header buttons for the diary and the stories, where they are shown
local function HeaderButtonTarget(key)
    return function()
        local header = QM.TrackerFrame and QM.TrackerFrame.header
        local button = header and header[key]
        if button and button.IsShown and button:IsShown() then return button end
        -- 3.21.0: in the menus layout they are in the header's "More"
        local more = header and header.moreBtn
        if more and more.IsShown and more:IsShown() then return more end
        return QM.TrackerFrame
    end
end
local function MinimapTarget() return _G.Minimap end

local function Tiles(page, icons)
    local tiles = {}
    for i, icon in ipairs(icons) do tiles[i] = {icon, "T3_" .. page .. "_" .. i} end
    return tiles
end

Tour.PAGES = {
    {id = "welcome", icon = "logo", title = "T3_WELCOME_TITLE", text = "T3_WELCOME_TEXT", setup = true, promo = true},
    {id = "tracker", icon = "quests", chapter = "TAB_TRACKER", target = TrackerTarget,
        title = "T3_TRACKER_TITLE", text = "T3_TRACKER_TEXT", options = "tracker",
        tiles = Tiles("TRACKER", {"navigate", "sort", "chain", "quests"})},
    {id = "looks", icon = "settings", chapter = "DESIGN_TITLE", since = 5, options = "looks",
        title = "T3_LOOKS_TITLE", text = "T3_LOOKS_TEXT",
        tiles = Tiles("LOOKS", {"quests", "zone", "navigate", "note"})},
    {id = "infobar", icon = "xp", chapter = "INFO_BAR", target = InfoBarTarget,
        title = "T3_INFOBAR_TITLE", text = "T3_INFOBAR_TEXT",
        tiles = Tiles("INFOBAR", {"xp", "turnin", "time", "settings"}),
        action = {text = "INFO_EXPANDED", run = function() if QM.ToggleInfoDetails then QM:ToggleInfoDetails() end end}},
    {id = "journal", icon = "note", chapter = "JOURNAL",
        title = "T3_JOURNAL_TITLE", text = "T3_JOURNAL_TEXT",
        tiles = Tiles("JOURNAL", {"quests", "zone", "search", "time"}),
        action = {text = "JOURNAL", run = function() if QM.Journal then QM.Journal:Toggle() end end}},
    {id = "guide", icon = "go", chapter = "TAB_GUIDE", target = GuideTarget, options = "guide",
        title = "T3_GUIDE_TITLE", text = "T3_GUIDE_TEXT",
        tiles = Tiles("GUIDE", {"go", "skip", "zone", "info"})},
    {id = "routes", icon = "chain", chapter = "TAB_ROUTES",
        title = "T3_ROUTES_TITLE", text = "T3_ROUTES_TEXT",
        tiles = Tiles("ROUTES", {"share", "go", "note", "undo"})},
    {id = "discovery", icon = "spark", chapter = "DISCOVERY_TITLE", since = 4,
        title = "T3_DISCOVERY_TITLE", text = "T3_DISCOVERY_TEXT",
        tiles = Tiles("DISCOVERY", {"search", "navarrow", "party", "lock"}),
        action = {text = "DISCOVERY_TITLE", run = function()
            -- The settings, at the guide tab with the "Learned quests" card
            if not (_G.SettingsFrame and _G.SettingsFrame:IsShown()) and QM.ToggleSettings then QM:ToggleSettings() end
            if QM.SelectTab then QM:SelectTab("guide") end
        end}},
    -- 2.58.0: four chapters on what the tour left out. No `since` and no new
    -- TOUR_VERSION: nobody who has seen the tour is sent through it again.
    {id = "voices", icon = "note", chapter = "VOICE_CARD", options = "voices",
        title = "T3_VOICES_TITLE", text = "T3_VOICES_TEXT",
        tiles = Tiles("VOICES", {"spark", "accept", "party", "settings"}),
        action = {text = "VOICE_LINKS_BUTTON", run = function()
            if QM.Community and QM.Community.ShowVoiceLinks then QM.Community:ShowVoiceLinks() end
        end}},
    {id = "arrow", icon = "navarrow", chapter = "TAB_ARROW", target = ArrowTarget, options = "arrow",
        title = "T3_ARROW_TITLE", text = "T3_ARROW_TEXT",
        tiles = Tiles("ARROW", {"navarrow", "flag", "go", "settings"})},
    {id = "map", icon = "zone", chapter = "TAB_MAP", target = MinimapTarget, options = "map",
        title = "T3_MAP_TITLE", text = "T3_MAP_TEXT",
        tiles = Tiles("MAP", {"accept", "objective", "flag", "navigate"})},
    {id = "marks", icon = "objective", chapter = "TAB_MAP", since = 5, options = "marks",
        title = "T3_MARKS_TITLE", text = "T3_MARKS_TEXT",
        tiles = Tiles("MARKS", {"objective", "flag", "navarrow", "search"}),
        action = {text = "TAB_MAP", run = function()
            if not (_G.SettingsFrame and _G.SettingsFrame:IsShown()) and QM.ToggleSettings then QM:ToggleSettings() end
            if QM.SelectTab then QM:SelectTab("map") end
        end}},
    {id = "tooltips", icon = "info", chapter = "TOOLTIPS",
        title = "T3_TOOLTIPS_TITLE", text = "T3_TOOLTIPS_TEXT",
        tiles = Tiles("TOOLTIPS", {"objective", "spark", "accept", "quests"})},
    {id = "mentor", icon = "help", chapter = "MENTOR_TITLE", options = "mentor",
        title = "T3_MENTOR_TITLE", text = "T3_MENTOR_TEXT",
        tiles = Tiles("MENTOR", {"go", "navigate", "flag", "spark"}),
        action = {text = "TAB_STATISTICS", run = function() OpenSettingsAt("stats") end}},
    {id = "auto", icon = "turnin", chapter = "TAB_AUTOMATION", options = "auto",
        title = "T3_AUTO_TITLE", text = "T3_AUTO_TEXT",
        tiles = Tiles("AUTO", {"accept", "lock", "turnin", "objective"})},
    {id = "group", icon = "party", chapter = "TAB_SOCIAL", options = "group",
        title = "T3_GROUP_TITLE", text = "T3_GROUP_TEXT",
        tiles = Tiles("GROUP", {"party", "go", "share", "time"})},
    {id = "stats", icon = "time", chapter = "TAB_STATISTICS",
        title = "T3_STATS_TITLE", text = "T3_STATS_TEXT",
        tiles = Tiles("STATS", {"xp", "time", "info", "zone"})},
    {id = "achievements", icon = "done", chapter = "ACH_ENABLED", options = "achievements",
        title = "T3_ACHIEVEMENTS_TITLE", text = "T3_ACHIEVEMENTS_TEXT",
        tiles = Tiles("ACHIEVEMENTS", {"done", "info", "time", "note"}),
        action = {text = "HUB_OPEN", run = function()
            if QM.Hub and QM.Hub.Show then QM.Hub:Show("achievements") end
        end}},
    -- 3.8.0 (version 6): what came new since - together, so a character that saw the tour
    -- before is shown these four and the few chapters after them
    {id = "dialogue", icon = "gossip_available", chapter = "DIALOGUE_CARD", since = 6, options = "dialogue",
        title = "T3_DIALOGUE_TITLE", text = "T3_DIALOGUE_TEXT",
        tiles = Tiles("DIALOGUE", {"gossip_available", "navarrow", "svc_book", "settings"}),
        action = {text = "DIALOGUE_PREVIEW", run = function()
            if QM.Dialogue and QM.Dialogue.Preview then QM.Dialogue:Preview() end
        end}},
    {id = "stories", icon = "svc_book", chapter = "HUB_SECTION_STORIES", since = 6, options = "stories",
        target = HeaderButtonTarget("storiesBtn"),
        title = "T3_STORIES_TITLE", text = "T3_STORIES_TEXT",
        tiles = Tiles("STORIES", {"zone", "svc_book", "dungeon", "search"}),
        action = {text = "HUB_SECTION_STORIES", run = function()
            if QM.OpenStoriesFromTracker then QM:OpenStoriesFromTracker() end
        end}},
    {id = "diary", icon = "note", chapter = "DIARY_TITLE", since = 6, options = "diary",
        target = HeaderButtonTarget("diaryBtn"),
        title = "T3_DIARY_TITLE", text = "T3_DIARY_TEXT",
        tiles = Tiles("DIARY", {"party", "dungeon", "spark", "note"}),
        action = {text = "DIARY_OPEN", run = function()
            if QM.OpenDiaryFromTracker then QM:OpenDiaryFromTracker()
            elseif QM.Diary then QM.Diary:Open() end
        end}},
    {id = "journey", icon = "chain", chapter = "JOURNEY_TITLE", since = 6, options = "journey",
        title = "T3_JOURNEY_TITLE", text = "T3_JOURNEY_TEXT",
        tiles = Tiles("JOURNEY", {"go", "chain", "share", "undo"}),
        action = {text = "TAB_ADVANCED", run = function() OpenSettingsAt("advanced") end}},
    {id = "keys", icon = "settings", chapter = "TOUR_KEYS_TITLE",
        title = "T3_KEYS_TITLE", text = "T3_KEYS_TEXT",
        tiles = Tiles("KEYS", {"navigate", "quests", "go", "help"})},
    {id = "profiles", icon = "party", chapter = "PROFILES",
        title = "T3_PROFILES_TITLE", text = "T3_PROFILES_TEXT",
        tiles = Tiles("PROFILES", {"party", "quests", "undo", "share"}),
        action = {text = "TAB_ADVANCED", run = function() OpenSettingsAt("advanced") end}},
    {id = "news", icon = "spark", chapter = "TOUR_NEWS", news = true, promo = true,
        -- The page is the changelog: what this version changed, one line each,
        -- and the thanks. (It had six tiles that told the same at more length.)
        title = "T3_NEWS_TITLE", text = "T3_NEWS_TEXT", credits = "T3_NEWS_CREDITS", helpers = true,
        changes = true},
    {id = "done", icon = "done", title = "T3_DONE_TITLE", text = "T3_DONE_TEXT", final = true,
        tiles = Tiles("DONE", {"settings", "help", "info", "party"}),
        action = {text = "SETTINGS", run = function() if QM.ToggleSettings then QM:ToggleSettings() end end}},
}

-- ============================================================================
-- The gold frame around what a page talks about
-- ============================================================================

function Tour:Spotlight(target)
    local spot = self.spot
    if not spot then
        spot = CreateFrame("Frame", "QuestMasterTourSpotlight", UIParent)
        -- 2.58.0: over the rest of the screen but under the tour's own window
        -- (level 120): it used to lie across the tour where the two overlap
        spot:SetFrameStrata("HIGH")
        spot:SetFrameLevel(100)
        if spot.EnableMouse then spot:EnableMouse(false) end
        if UI() and UI().NineSlice then
            spot.halo = UI().NineSlice(spot, Icon("shadow"), 26, nil, nil, "BACKGROUND", 0)
            spot.edge = UI().NineSlice(spot, Icon("border"), 8, nil, nil, "ARTWORK", 0)
        end
        spot:Hide()
        self.spot = spot
    end
    if not (target and target.IsShown and target:IsShown()) then
        spot:Hide()
        if UI() and UI().StopBreathe then UI().StopBreathe(spot) end
        return
    end
    spot:ClearAllPoints()
    spot:SetPoint("TOPLEFT", target, "TOPLEFT", -7, 7)
    spot:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 7, -7)
    local r, g, b = Gold()
    if spot.halo then spot.halo:SetColor(r, g, b, 0.55) end
    if spot.edge then spot.edge:SetColor(r, g, b, 0.95) end
    spot:Show()
    spot.target = target
    if UI() and UI().Breathe then UI().Breathe(spot, 0.45) end
end

-- ============================================================================
-- Pieces
-- ============================================================================

-- Every text of the tour, with its size: a language in another script
-- (Russian, Chinese, Korean) needs another font, and Render puts it on all
-- of them - otherwise the tour went on in boxes after a switch
local fontStrings = {}

local function FontString(parent, size, r, g, b)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(QM:GetFont(), size, "")
    fs:SetTextColor(r or 1, g or 1, b or 1)
    fontStrings[#fontStrings + 1] = {fs, size}
    return fs
end

local function ApplyFonts()
    local font = QM:GetFont()
    if Tour.font == font then return end
    Tour.font = font
    for _, entry in ipairs(fontStrings) do
        -- A language button keeps the font of its own language
        if not entry[1].ownFont then entry[1]:SetFont(font, entry[2], "") end
    end
end

-- A pill button: "primary" gold, otherwise a quiet one. Sized to its text.
local function PillButton(parent, primary, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(96, 26)
    if UI() and UI().ThreeSlice and Icon("pill") then
        b.pill = UI().ThreeSlice(b, Icon("pill"), "BACKGROUND")
        b.pill.mid:SetPoint("TOPLEFT", b, "TOPLEFT", 13, 0)
        b.pill.mid:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -13, 0)
        b.pill:SetCapWidth(13)
    end
    b.text = FontString(b, 11)
    b.text:SetPoint("CENTER")
    local function Paint(hover)
        local r, g, bl = Gold()
        if b.pill and QM.UI.IsAstral() then
            b.pill:SetTexture(Icon((primary or b.selected) and "classic_button" or "classic_tool"))
            local light = hover and 1 or 0.87
            b.pill:SetColor(light, light, light, 1)
            b.text:SetTextColor(1, hover and 0.95 or 0.85, 0.49)
            return
        end
        if b.pill then b.pill:SetTexture(Icon("pill")) end
        if primary then
            if b.pill then b.pill:SetColor(r, g, bl, hover and 1 or 0.9) end
            b.text:SetTextColor(0.08, 0.07, 0.04)
        elseif b.selected then
            -- The language in use, say: a gold tint, gold words
            if b.pill then b.pill:SetColor(r, g, bl, hover and 0.42 or 0.3) end
            b.text:SetTextColor(r, g, bl)
        else
            if b.pill then b.pill:SetColor(1, 1, 1, hover and 0.15 or 0.08) end
            if hover then b.text:SetTextColor(r, g, bl) else b.text:SetTextColor(0.86, 0.87, 0.9) end
        end
    end
    function b:SetLabel(text, minWidth)
        self.text:SetText(text or "")
        self:SetWidth(math.max(minWidth or (primary and 108 or 88), math.ceil((self.text:GetStringWidth() or 60) + 36)))
    end
    function b:SetSelected(on)
        self.selected = on and true or nil
        Paint(false)
    end
    b.Paint = Paint
    Paint(false)
    b:SetScript("OnEnter", function() Paint(true); QM.UI.ClassicGleam(b) end)
    b:SetScript("OnLeave", function() Paint(false) end)
    b:SetScript("OnClick", onClick)
    return b
end

-- A feature tile: a ring with the symbol, a short title, one or two lines
local function Tile(f, n)
    local tile = f.tiles[n]
    if tile then return tile end
    tile = CreateFrame("Frame", nil, f.body)
    if UI() and UI().NineSlice then
        tile.surface = UI().NineSlice(tile, Icon("card"), 8, nil, nil, "BACKGROUND", 0)
        tile.surface:SetColor(1, 1, 1, 0.035)
        tile.outline = UI().NineSlice(tile, Icon("border"), 8, nil, nil, "BORDER", 0)
        tile.outline:SetColor(1, 1, 1, 0.06)
    end
    local inlay = QM.UI.NineSlice(tile, QM.UI.ArtRef("classic_panel"), 9, nil, nil, "BACKGROUND", 1)
    inlay:SetAlpha(0.65)
    tile:HookScript("OnEnter", function(s) QM.UI.GuildFlash(s, s.ring) end)
    tile.ring = tile:CreateTexture(nil, "ARTWORK")
    tile.ring:SetTexture(Icon("ring"))
    tile.ring:SetSize(30, 30)
    tile.ring:SetPoint("TOPLEFT", 12, -12)
    tile.icon = tile:CreateTexture(nil, "ARTWORK", nil, 1)
    tile.icon:SetSize(15, 15)
    tile.icon:SetPoint("CENTER", tile.ring, "CENTER")
    tile.title = FontString(tile, 12, 0.96, 0.96, 0.98)
    tile.title:SetPoint("TOPLEFT", tile.ring, "TOPRIGHT", 11, -1)
    tile.title:SetJustifyH("LEFT")
    tile.title:SetWordWrap(true)     -- 2.58.0: a long one was cut off
    tile.text = FontString(tile, 10.5, 0.68, 0.69, 0.74)
    tile.text:SetPoint("TOPLEFT", tile.title, "BOTTOMLEFT", 0, -4)
    tile.text:SetJustifyH("LEFT")
    tile.text:SetWordWrap(true)
    tile.text:SetSpacing(2)
    if tile.EnableMouse then tile:EnableMouse(true) end
    tile:SetScript("OnEnter", function(s)
        local r, g, b = Gold()
        if s.surface then s.surface:SetColor(1, 1, 1, 0.07) end
        if s.outline then s.outline:SetColor(r, g, b, 0.45) end
    end)
    tile:SetScript("OnLeave", function(s)
        if s.surface then s.surface:SetColor(1, 1, 1, 0.035) end
        if s.outline then s.outline:SetColor(1, 1, 1, 0.06) end
    end)
    f.tiles[n] = tile
    return tile
end

-- ============================================================================
-- The window
-- ============================================================================

function Tour:Build()
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "QuestMasterTour", UIParent)
    f:SetSize(WIDTH, HEIGHT)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    -- 2.65.0: under QuestMaster's other windows (their layer is DIALOG): what a chapter's
    -- button opens came up behind the tour, and the two lay across each other
    f:SetFrameStrata("HIGH")
    f:SetFrameLevel(120)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(s) s:StartMoving() end)
    f:SetScript("OnDragStop", function(s)
        s:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(s) end
        s.movedByPlayer = true
    end)

    -- Glass with a soft shadow, like the tracker
    if UI() and UI().NineSlice then
        f.surface = UI().NineSlice(f, Icon("card"), 12, nil, nil, "BACKGROUND", 0)
        local r, g, b = 0.035, 0.038, 0.048
        if QM.SkinColor then r, g, b = QM:SkinColor("bgDarkest") end
        f.surface:SetColor(r * 0.86, g * 0.86, b * 0.86, 0.975)
        f.outline = UI().NineSlice(f, Icon("border"), 12, nil, nil, "BORDER", 0)
        f.outline:SetColor(1, 1, 1, 0.1)
        local shadow = CreateFrame("Frame", nil, f)
        shadow:SetPoint("TOPLEFT", f, "TOPLEFT", -22, 22)
        shadow:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 22, -22)
        shadow:SetFrameLevel(math.max(0, f:GetFrameLevel() - 1))
        if shadow.EnableMouse then shadow:EnableMouse(false) end
        f.shadow = UI().NineSlice(shadow, Icon("shadow"), 36, nil, nil, "BACKGROUND", 0)
        f.shadow:SetColor(0, 0, 0, 0.65)
    end

    -- The header band: a gold wash fading down, under everything
    f.wash = f:CreateTexture(nil, "BACKGROUND", nil, 2)
    f.wash:SetTexture(Icon("gradient"))
    f.wash:SetPoint("TOPLEFT", 2, -2)
    f.wash:SetPoint("TOPRIGHT", -2, -2)
    f.wash:SetHeight(HEADER)
    QM.UI.WindowTrim(f, 14)
    QM.UI.Horizon(f, HEADER - 4, 0.42)
    QM.UI.GuildBand(f, 29, 5)

    -- The progress line along the top edge
    f.track = f:CreateTexture(nil, "ARTWORK")
    f.track:SetHeight(2)
    f.track:SetPoint("TOPLEFT", 14, -1)
    f.track:SetPoint("TOPRIGHT", -14, -1)
    f.track:SetColorTexture(1, 1, 1, 0.06)
    f.fill = f:CreateTexture(nil, "ARTWORK", nil, 1)
    f.fill:SetHeight(2)
    f.fill:SetPoint("TOPLEFT", f.track, "TOPLEFT", 0, 0)
    f.fill:SetWidth(1)
    f.fill.current, f.fill.target = 1, 1
    f:SetScript("OnUpdate", function(s, dt)
        local fill = s.fill
        if math.abs(fill.target - fill.current) < 0.5 then
            if fill.current ~= fill.target then fill.current = fill.target; fill:SetWidth(fill.target) end
            return
        end
        fill.current = fill.current + (fill.target - fill.current) * math.min(1, (dt or 0.016) * 10)
        fill:SetWidth(math.max(1, fill.current))
    end)

    -- Top row: the logo, "QuestMaster", the version; the cross
    f.logo = f:CreateTexture(nil, "ARTWORK")
    f.logo:SetSize(18, 18)
    f.logo:SetPoint("TOPLEFT", PAD - 4, -14)
    QM.UI.SetArt(f.logo, "logo")
    f.brand = FontString(f, 12)
    f.brand:SetPoint("LEFT", f.logo, "RIGHT", 7, 0)
    f.version = FontString(f, 10, 0.5, 0.51, 0.56)
    f.version:SetPoint("LEFT", f.brand, "RIGHT", 7, 0)

    f.close = CreateFrame("Button", nil, f)
    f.close:SetSize(24, 24)
    f.close:SetPoint("TOPRIGHT", -12, -10)
    for n = 1, 2 do
        local bar = f.close:CreateTexture(nil, "ARTWORK")
        bar:SetSize(11, 1.6)
        bar:SetPoint("CENTER")
        bar:SetColorTexture(0.6, 0.6, 0.64, 1)
        bar:SetRotation(math.rad(n == 1 and 45 or -45))
        f.close[n] = bar
    end
    f.close:SetScript("OnClick", function() Tour:Close() end)
    f.close:SetScript("OnEnter", function(s)
        for n = 1, 2 do s[n]:SetColorTexture(1, 1, 1, 1) end
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine(L["T3_LATER"], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.close:SetScript("OnLeave", function(s)
        for n = 1, 2 do s[n]:SetColorTexture(0.6, 0.6, 0.64, 1) end
        GameTooltip:Hide()
    end)
    -- 2.58.0: every chapter by name (Tour:ToggleContents)
    f.contentsButton = PillButton(f, false, function() Tour:ToggleContents() end)
    f.contentsButton:SetHeight(22)
    f.contentsButton:SetPoint("RIGHT", f.close, "LEFT", -4, 0)

    -- The hero: a big symbol in a glowing ring, the chapter, title and line
    f.hero = CreateFrame("Frame", nil, f)
    f.hero:SetPoint("TOPLEFT", PAD, -44)
    f.hero:SetPoint("TOPRIGHT", -PAD, -44)
    f.hero:SetHeight(HEADER - 44)
    f.glow = f.hero:CreateTexture(nil, "BACKGROUND")
    f.glow:SetTexture(Icon("glow"))
    f.glow:SetSize(120, 120)
    f.ring = f.hero:CreateTexture(nil, "ARTWORK")
    f.ring:SetTexture(Icon("ring"))
    f.ring:SetSize(56, 56)
    f.ring:SetPoint("TOPLEFT", 0, -2)
    f.glow:SetPoint("CENTER", f.ring, "CENTER")
    f.icon = f.hero:CreateTexture(nil, "ARTWORK", nil, 1)
    f.icon:SetSize(28, 28)
    f.icon:SetPoint("CENTER", f.ring, "CENTER")
    f.chapter = FontString(f.hero, 10)
    f.chapter:SetPoint("TOPLEFT", f.ring, "TOPRIGHT", 16, -2)
    f.title = FontString(f.hero, 19)
    f.title:SetPoint("TOPLEFT", f.chapter, "BOTTOMLEFT", 0, -5)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(true)        -- 2.58.0: a long one was cut off
    f.text = FontString(f.hero, 11, 0.74, 0.75, 0.8)
    f.text:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -7)
    f.text:SetJustifyH("LEFT")
    f.text:SetSpacing(2)

    f.rule = f:CreateTexture(nil, "ARTWORK")
    f.rule:SetTexture(Icon("divider"))
    f.rule:SetHeight(8)
    f.rule:SetPoint("TOPLEFT", 14, -HEADER)
    f.rule:SetPoint("TOPRIGHT", -14, -HEADER)
    f.rule:SetVertexColor(1, 1, 1, 0.14)

    -- The body: the tiles, the setup, the button to try it. It scrolls between
    -- the header and the footer (2.65.0), which stay where they are.
    f.view = CreateFrame("ScrollFrame", nil, f)
    f.view:SetPoint("TOPLEFT", PAD, -(HEADER + 14))
    f.view:SetPoint("BOTTOMRIGHT", -PAD, FOOTER + 8)
    f.body = CreateFrame("Frame", nil, f.view)
    f.body:SetSize(WIDTH - 2 * PAD, 10)
    f.view:SetScrollChild(f.body)
    f.body.contentWidth = WIDTH - 2 * PAD
    if UI() and UI().AttachScrollBar then
        f.viewBar = UI().AttachScrollBar(f.view, {width = 4, gap = 6, color = {Gold()}})
    end
    f.tiles = {}
    f.action = PillButton(f.body, false, function()
        local page = Tour.PAGES[Tour.index or 1]
        if page and page.action and page.action.run then page.action.run() end
    end)
    f.action:SetPoint("BOTTOMLEFT", f.body, "BOTTOMLEFT", 0, 0)
    f.action:Hide()

    -- Footer: the dots on their own line; skip on the left, back and next
    f.footRule = f:CreateTexture(nil, "ARTWORK")
    f.footRule:SetHeight(1)
    f.footRule:SetPoint("BOTTOMLEFT", 14, FOOTER)
    f.footRule:SetPoint("BOTTOMRIGHT", -14, FOOTER)
    f.footRule:SetColorTexture(1, 1, 1, 0.06)

    f.skip = CreateFrame("Button", nil, f)
    f.skip:SetSize(120, 22)
    f.skip:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, BUTTON_ROW + 2)
    f.skip.text = FontString(f.skip, 10.5, 0.55, 0.56, 0.6)
    f.skip.text:SetPoint("LEFT")
    f.skip:SetScript("OnClick", function() Tour:Finish(true) end)
    f.skip:SetScript("OnEnter", function(s)
        local r, g, b = Gold()
        s.text:SetTextColor(r, g, b)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine(L["T3_SKIP_HINT"], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.skip:SetScript("OnLeave", function(s) s.text:SetTextColor(0.55, 0.56, 0.6); GameTooltip:Hide() end)

    f.dots = {}
    local count = #Tour.PAGES
    local dotsWidth = (count - 1) * DOT_STEP
    for i = 1, count do
        local holder = CreateFrame("Button", nil, f)
        holder:SetSize(DOT_STEP, 16)
        holder:SetPoint("BOTTOM", f, "BOTTOM", -dotsWidth / 2 + (i - 1) * DOT_STEP, DOT_ROW)
        if UI() and UI().ThreeSlice and Icon("pill") then
            holder.pill = UI().ThreeSlice(holder, Icon("pill"), "ARTWORK")
            holder.pill.mid:SetPoint("CENTER", holder, "CENTER")
            holder.pill.mid:SetSize(0.01, 6)
            holder.pill:SetCapWidth(3)
        end
        holder.index = i
        holder:SetScript("OnClick", function(s) Tour:Go(s.index) end)
        holder:SetScript("OnEnter", function(s)
            local page = Tour.PAGES[s.index]
            GameTooltip:SetOwner(s, "ANCHOR_TOP")
            GameTooltip:AddLine(page and L[page.title] or "", 1, 1, 1)
            GameTooltip:Show()
        end)
        holder:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.dots[i] = holder
    end

    f.next = PillButton(f, true, function() Tour:Next() end)
    f.next:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD + 4, BUTTON_ROW)
    f.back = PillButton(f, false, function() Tour:Back() end)
    f.back:SetPoint("RIGHT", f.next, "LEFT", -8, 0)

    -- Escape closes it, like any window - for now, not for good
    if UISpecialFrames then table.insert(UISpecialFrames, "QuestMasterTour") end
    f:SetScript("OnHide", function()
        if Tour.spot then Tour.spot:Hide() end
        -- an open list of a choice goes with the window
        if QM.OptionsUI and QM.OptionsUI.CloseMenus then QM.OptionsUI.CloseMenus() end
        if Tour.active then Tour:Close(true) end
        -- The community box waits for the tour and the news page
        if QM.Community and QM.Community.TourHidden then QM.Community:TourHidden() end
    end)
    -- Wider with the grip (2.30.0); its height is what the page needs. 2.58.0:
    -- drawn when the grip is let go (drawing while it moved set the height back
    -- under the mouse and started the page's fade again and again), and the
    -- page uses a width saved from last time (it stayed narrow in a wide window)
    if QM.UI and QM.UI.MakeResizable then
        QM.UI.MakeResizable(f, {key = "tour", minW = WIDTH, minH = MIN_HEIGHT, live = false, onSize = function(frame, w, h)
            frame.body.contentWidth = math.max(WIDTH, math.floor((w or WIDTH) + 0.5)) - 2 * PAD
            frame.chosenHeight = h or frame.chosenHeight
            if Tour.frame and Tour.frame:IsShown() then Tour:Render() end
        end})
        f.body.contentWidth = math.max(WIDTH, math.floor((f:GetWidth() or WIDTH) + 0.5)) - 2 * PAD
        -- the height given with the grip last time; else the window's own
        local sizes = QM.db and QM.db.global and QM.db.global.windowSizes
        local saved = sizes and sizes.tour
        f.chosenHeight = type(saved) == "table" and tonumber(saved[2]) or nil
    end

    f:Hide()
    self.frame = f
    return f
end

-- ============================================================================
-- The first page: quick setup; the last: new characters
-- ============================================================================

-- 2.58.0: what a holder's switches showed when they were made. A switch reads
-- its value once, so one changed elsewhere (the settings window, the same switch
-- on another page) was shown wrong: such a holder is made anew.
local function Snapshot(getters)
    local values = {}
    for n, get in ipairs(getters) do
        local ok, value = pcall(get)
        values[n] = ok and tostring(value) or "?"
    end
    return table.concat(values, ",")
end

local function SetupSwitches()
    local p = QM.db.profile
    return {
        -- 3.20.0: simple mode first - only the quests (it changes the switches below: redraw)
        {"SIMPLE_MODE_ON",
            function() return QM.SimpleMode ~= nil and QM.SimpleMode:IsOn() end,
            function(v) if QM.SimpleMode then QM.SimpleMode:Set(v) end end,
            redraw = true},
        {"TOUR_SETUP_GUIDE",
            function() return p.guide and p.guide.enabled and p.guide.attachToTracker ~= false end,
            function(v)
                p.guide = p.guide or {}
                p.guide.enabled = v
                if v then p.guide.attachToTracker = true end
                if QM.UpdateTracker then QM:UpdateTracker() end
            end},
        {"TOUR_SETUP_MARKER",
            function() return p.arrow and p.arrow.worldMarker ~= false end,
            function(v) if p.arrow then p.arrow.worldMarker = v end end},
        {"VOICE_ENABLE", VoiceOn, SetVoiceOn},
        {"TOUR_SETUP_ANIMATIONS",
            function() return p.animations ~= false end,
            function(v) p.animations = v end},
    }
end

function Tour:BuildSetup(f)
    local holder = f.setup
    local switches = SetupSwitches()
    local getters = {}
    for n, switch in ipairs(switches) do getters[n] = switch[2] end
    local state = Snapshot(getters)
    if holder and holder.builtFor == QM.activeLocale and holder.state == state
        and holder.contentWidth == f.body.contentWidth then holder:Show() return holder end
    if holder then holder:Hide() f.setup = nil end
    holder = CreateFrame("Frame", nil, f.body)
    holder:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, 0)
    holder:SetPoint("RIGHT", f.body, "RIGHT", 0, 0)
    holder:SetHeight(200)
    holder.contentWidth = f.body.contentWidth
    holder.builtFor = QM.activeLocale
    holder.state = state
    f.setup = holder

    -- Language: every one QuestMaster speaks, as buttons, each named in its
    -- own language and script (in Latin letters where the client has no
    -- font for that script, as in the settings); the one in use is gold
    holder.langs = {}
    local maxWidth = f.body.contentWidth or (WIDTH - 2 * PAD)
    local x, row = 0, 0
    for _, entry in ipairs(QM.SUPPORTED_LOCALES or {{code = "enUS", label = "English"}, {code = "deDE", label = "Deutsch"}}) do
        if entry.code ~= "auto" then
            local code = entry.code
            local b = PillButton(holder, false, function() Tour:SetLanguage(code) end)
            local label = entry.label
            if QM.LOCALE_FONTS and QM.LOCALE_FONTS[code] then
                if QM.CanDisplayLocale and QM:CanDisplayLocale(code) and QM.GetFontForLocale then
                    b.text:SetFont(QM:GetFontForLocale(code), 11, "")
                    b.text.ownFont = true
                else
                    label = entry.latin or entry.label
                end
            end
            b:SetHeight(24)
            b:SetLabel(label, 64)
            local width = b:GetWidth()
            if x > 0 and x + width > maxWidth then x, row = 0, row + 1 end
            b:SetPoint("TOPLEFT", holder, "TOPLEFT", x, -row * 30)
            x = x + width + 6
            b.code = code
            holder.langs[#holder.langs + 1] = b
            holder[code] = b
        end
    end
    holder.en, holder.de = holder.enUS, holder.deDE
    holder.languageRows = row + 1

    local W = QM.OptionsUI
    local cy = -(holder.languageRows * 30 + 10)
    if W and W.Toggle then
        for _, switch in ipairs(switches) do
            cy = W.Toggle(holder, cy, L[switch[1]], nil, switch[2], function(v)
                switch[3](v)
                holder.state = Snapshot(getters)   -- it shows this already
                -- one that changes the others: the page made anew with their values
                if switch.redraw then
                    holder.state = ""
                    if Tour.frame and Tour.frame:IsShown() then Tour:Render() end
                end
            end)
        end
    end
    holder.contentHeight = -cy
    holder:Show()
    return holder
end

function Tour:BuildFinal(f, y)
    local holder = f.final
    local state = Snapshot({function() return Tour:ShowsOnNewCharacters() end})
    -- 2.58.0: in the language of the moment, with the value of the moment
    if holder and (holder.builtFor ~= QM.activeLocale or holder.state ~= state
        or holder.contentWidth ~= f.body.contentWidth) then
        holder:Hide()
        holder = nil
    end
    if not holder then
        holder = CreateFrame("Frame", nil, f.body)
        holder:SetHeight(44)
        holder.contentWidth = f.body.contentWidth
        holder.builtFor, holder.state = QM.activeLocale, state
        local W = QM.OptionsUI
        if W and W.Toggle then
            W.Toggle(holder, 0, L["T3_NEW_CHARS"], nil,
                function() return Tour:ShowsOnNewCharacters() end,
                function(v)
                    Tour:SetShowOnNewCharacters(v)
                    holder.state = Snapshot({function() return Tour:ShowsOnNewCharacters() end})
                end)
        end
        f.final = holder
    end
    holder:ClearAllPoints()
    holder:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, y)
    holder:SetPoint("RIGHT", f.body, "RIGHT", 0, 0)
    holder:Show()
    return holder
end

-- The news page's switch: "do not show this again"
function Tour:BuildNewsSwitch(f, y)
    local holder = f.newsSwitch
    local state = Snapshot({function() return Tour:ShowsNewsAtLogin() end})
    if holder and (holder.builtFor ~= QM.activeLocale or holder.state ~= state
        or holder.contentWidth ~= f.body.contentWidth) then
        holder:Hide()
        holder = nil
    end
    if not holder then
        holder = CreateFrame("Frame", nil, f.body)
        holder:SetHeight(44)
        holder.contentWidth = f.body.contentWidth
        holder.builtFor, holder.state = QM.activeLocale, state
        local W = QM.OptionsUI
        if W and W.Toggle then
            W.Toggle(holder, 0, L["T3_NEWS_OFF"], nil,
                function() return not Tour:ShowsNewsAtLogin() end,
                function(v)
                    Tour:SetShowNewsAtLogin(not v)
                    holder.state = Snapshot({function() return Tour:ShowsNewsAtLogin() end})
                end)
        end
        f.newsSwitch = holder
    end
    holder:ClearAllPoints()
    holder:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, y)
    holder:SetPoint("RIGHT", f.body, "RIGHT", 0, 0)
    holder:Show()
    return holder
end

-- The quick settings of a page, under its tiles: a caption and the controls,
-- made once per page and language (the labels are drawn in the language they
-- were made in). Returns the y below them.
function Tour:BuildOptions(f, page, y)
    local specs = Tour.OPTIONS[page.options]
    local W = QM.OptionsUI
    f.optionHolders = f.optionHolders or {}
    for id, holder in pairs(f.optionHolders) do
        if id ~= page.id then holder:Hide() end
    end
    if not (specs and W and W.Toggle and W.Slider and W.Dropdown) then return y end

    local getters = {}
    for n, spec in ipairs(specs) do
        getters[n] = (spec[1] == "toggle" and spec[3]) or (spec[1] == "slider" and spec[6]) or spec[4]
    end
    local state = Snapshot(getters)
    local holder = f.optionHolders[page.id]
    if holder and (holder.builtFor ~= QM.activeLocale or holder.state ~= state
        or holder.contentWidth ~= f.body.contentWidth) then
        holder:Hide()
        holder = nil
    end
    if not holder then
        holder = CreateFrame("Frame", nil, f.body)
        holder.contentWidth = f.body.contentWidth
        holder.builtFor = QM.activeLocale
        holder.state = state
        holder.caption = FontString(holder, 10, 0.62, 0.63, 0.68)
        holder.caption:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
        holder.caption:SetText(string.upper(L["T3_SET_HERE"]))
        local cy = -16
        -- A control's own change is no reason to make it anew: it shows it already
        local made = holder
        local function Told(set)
            return function(v)
                set(v)
                made.state = Snapshot(getters)
            end
        end
        for _, spec in ipairs(specs) do
            local kind = spec[1]
            local ok, result = pcall(function()
                if kind == "toggle" then
                    return W.Toggle(holder, cy, L[spec[2]], nil, spec[3], Told(spec[4]))
                elseif kind == "slider" then
                    return W.Slider(holder, cy, L[spec[2]], spec[3], spec[4], spec[5], spec[6], Told(spec[7]), spec[8])
                else
                    return W.Dropdown(holder, cy, L[spec[2]], spec[3](), spec[4], Told(spec[5]))
                end
            end)
            if ok and type(result) == "number" then cy = result end
        end
        holder:SetHeight(-cy + 4)
        f.optionHolders[page.id] = holder
    end
    holder:ClearAllPoints()
    holder:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, y)
    holder:SetPoint("RIGHT", f.body, "RIGHT", 0, 0)
    holder:Show()
    return y - (holder:GetHeight() or 0) - 6
end

-- 2.65.0: the window has one height, the one given with the grip or its own, never
-- more than the screen has. A page longer than that scrolls: nothing shrinks and
-- nothing reaches into the buttons.
--
-- 2.58.0: the foot of the window stays where it is, so "Next" stays under the
-- mouse; only where the window would leave the screen does the foot come down.
local function FitHeight(f)
    local height = math.floor(math.max(MIN_HEIGHT, f.chosenHeight or HEIGHT))
    local left = f.GetLeft and f:GetLeft()
    local bottom = f.GetBottom and f:GetBottom()
    local before = (f.GetScale and f:GetScale()) or 1
    local screen = UIParent and UIParent.GetHeight and UIParent:GetHeight()
    if type(screen) == "number" and screen > 0 then height = math.min(height, math.floor(screen * 0.92)) end
    f:SetHeight(height)
    local scale = 1
    f:SetScale(scale)
    if type(left) == "number" and type(bottom) == "number" then
        local x, y = left * before / scale, bottom * before / scale
        if type(screen) == "number" and screen > 0 then
            y = math.max(0, math.min(y, screen / scale - height))
        end
        f:ClearAllPoints()
        f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, y)
    end
    f.pageHeight = height
end

function Tour:SetLanguage(code)
    if QM.SetLanguage then QM:SetLanguage(code) end
    -- The page is drawn again in the new language
    self:Render()
end

-- Which language button is gold: the one chosen, or the one in use when
-- the choice is "automatic"
function Tour:MarkLanguage()
    local holder = self.frame and self.frame.setup
    if not (holder and holder.langs) then return end
    local chosen = QM.db and QM.db.profile and QM.db.profile.language
    if not chosen or chosen == "auto" then chosen = QM.activeLocale end
    for _, b in ipairs(holder.langs) do b:SetSelected(b.code == chosen) end
end

-- ============================================================================
-- Drawing a page
-- ============================================================================

local COLUMNS, GAP = 2, 12

-- 2.55.0: the picture for the voices at the top of the body (Modules\Community
-- .lua), its words beside it: where the body goes on
function Tour:RenderPromo(f, page, y)
    local community = QM.Community
    if not (page.promo and community and community.PromoEnabled and community:PromoEnabled()) then
        if f.promo then
            f.promo:Hide()
            f.promoNote:Hide()
        end
        return y
    end
    if not f.promo then
        f.promo = community:PromoPicture(f.body)
        f.promoNote = FontString(f.body, 10, 0.74, 0.75, 0.8)
        f.promoNote:SetJustifyH("LEFT")
        f.promoNote:SetSpacing(2)
    end
    f.promo:ClearAllPoints()
    f.promo:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, y)
    local height = f.promo:Fit(PROMO_WIDTH)
    f.promoNote:ClearAllPoints()
    f.promoNote:SetPoint("TOPLEFT", f.promo, "TOPRIGHT", 12, -2)
    f.promoNote:SetWidth(f.body.contentWidth - PROMO_WIDTH - 12)
    f.promoNote:SetText(L["VOICE_PROMO_NOTE"])
    f.promoNote:Show()
    -- 2.65.0: its words beside it can be the taller of the two (they ran into the tiles)
    return y - math.max(height, math.ceil(f.promoNote:GetStringHeight() or 0) + 2) - 10
end

-- 2.58.0: every chapter by name, over the page, in two columns (the dots only
-- name one under the mouse)
local CONTENTS_ROW, CONTENTS_PAD = 24, 12

function Tour:BuildContents(f)
    if f.contents then return f.contents end
    local panel = CreateFrame("Frame", nil, f)
    panel:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -38)
    panel:SetFrameLevel(f:GetFrameLevel() + 40)
    if panel.EnableMouse then panel:EnableMouse(true) end
    if UI() and UI().NineSlice then
        QM.UI.WindowTrim(panel, 10)
        panel.surface = UI().NineSlice(panel, Icon("card"), 8, nil, nil, "BACKGROUND", 0)
        local r, g, b = 0.035, 0.038, 0.048
        if QM.SkinColor then r, g, b = QM:SkinColor("bgDarkest") end
        panel.surface:SetColor(r, g, b, 0.99)
        panel.outline = UI().NineSlice(panel, Icon("border"), 8, nil, nil, "BORDER", 0)
    end
    panel.rows = {}
    for n in ipairs(Tour.PAGES) do
        local row = CreateFrame("Button", nil, panel)
        row:SetHeight(CONTENTS_ROW)
        row.index = n
        row.text = FontString(row, 11)
        row.text:SetPoint("LEFT", row, "LEFT", 6, 0)
        row.text:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row:SetScript("OnClick", function(s) Tour:Go(s.index) end)
        row:SetScript("OnEnter", function(s)
            local r, g, b = Gold()
            s.text:SetTextColor(r, g, b)
            local chapter = Tour.PAGES[s.index]
            GameTooltip:SetOwner(s, "ANCHOR_TOP")
            GameTooltip:AddLine(chapter and L[chapter.title] or "", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function(s)
            s:Paint()
            GameTooltip:Hide()
        end)
        function row:Paint()
            if self.index == Tour.index then
                local r, g, b = Gold()
                self.text:SetTextColor(r, g, b)
            else
                self.text:SetTextColor(0.86, 0.87, 0.9)
            end
        end
        panel.rows[n] = row
    end
    panel:Hide()
    f.contents = panel
    return panel
end

-- Returns whether the list is open now
function Tour:ToggleContents()
    local f = self.frame
    if not f or self.newsOnly then return false end
    local panel = self:BuildContents(f)
    if panel:IsShown() then
        panel:Hide()
        return false
    end
    local width = f.body.contentWidth
    local count = #Tour.PAGES
    local perColumn = math.ceil(count / 2)
    local colWidth = (width - 2 * CONTENTS_PAD) / 2
    panel:SetSize(width, 2 * CONTENTS_PAD + perColumn * CONTENTS_ROW)
    if panel.outline then
        local r, g, b = Gold()
        panel.outline:SetColor(r, g, b, 0.4)
    end
    for n, row in ipairs(panel.rows) do
        local col = n <= perColumn and 0 or 1
        local line = n <= perColumn and n - 1 or n - perColumn - 1
        row:SetWidth(colWidth)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", panel, "TOPLEFT", CONTENTS_PAD + col * colWidth, -(CONTENTS_PAD + line * CONTENTS_ROW))
        row.text:SetText(string.format("|cFF7A7A82%d|r  %s", n, L[Tour.PAGES[n].title]))
        row:Paint()
    end
    panel:Show()
    return true
end

local chapterArt = {
    welcome = "guild_shield", tracker = "folio_tracker", looks = "folio_appearance",
    infobar = "folio_stats", journal = "folio_journal", guide = "folio_guide",
    routes = "guild_road", discovery = "folio_seen", voices = "guild_voice",
    arrow = "classic_lance", map = "folio_map", marks = "atlas_explore",
    tooltips = "folio_lens", mentor = "folio_people", auto = "folio_auto",
    group = "atlas_party", stats = "guild_hour", achievements = "guild_laurel",
    dialogue = "classic_talk", stories = "folio_story", diary = "guild_quill",
    journey = "guild_wing", keys = "folio_advanced", profiles = "folio_general",
    news = "folio_days", done = "classic_done",
}

function Tour:Render()
    local f = self.frame
    local page = Tour.PAGES[self.index or 1]
    if not (f and page) then return end
    local r, g, b = Gold()
    local count = #Tour.PAGES
    ApplyFonts()
    if f.contents then f.contents:Hide() end
    f.contentsButton:SetShown(not self.newsOnly)
    f.contentsButton:SetLabel(L["T3_CONTENTS"], 70)
    f.contentsButton:Paint(false)

    f.brand:SetText("Quest|cFFFFFFFFMaster|r")
    f.brand:SetTextColor(r, g, b)
    f.version:SetText(QM.version and ("v" .. QM.version) or "")
    if f.surface and f.outline then f.outline:SetColor(r, g, b, 0.22) end
    f.wash:SetVertexColor(r, g, b, 0.11)
    f.fill:SetColorTexture(r, g, b, 0.95)
    f.fill.target = math.max(1, ((f:GetWidth() or WIDTH) - 28) * (self.newsOnly and 1 or self.index / count))
    if not (UI() and UI().AnimationsOn and UI().AnimationsOn()) then
        f.fill.current = f.fill.target
        f.fill:SetWidth(f.fill.target)
    end

    -- The hero
    local chapter = QM.UI.IsAstral() and chapterArt[page.id]
    local size = chapter and 52 or 28
    f.icon:SetSize(size, size)
    f.icon:SetTexture(Icon(chapter or page.icon))
    if chapter or page.icon == "logo" then f.icon:SetVertexColor(1, 1, 1) else f.icon:SetVertexColor(r, g, b) end
    f.ring:SetShown(not chapter)
    f.ring:SetVertexColor(r, g, b, 0.55)
    if f.lastPage ~= page.id then
        f.lastPage = page.id
        if chapter then QM.UI.FadeIn(f.icon, 0.18, 5) end
        QM.UI.GuildFlash(f.hero, f.icon)
    end
    f.glow:SetVertexColor(r, g, b, 0.4)
    local step = string.format("%d / %d", self.index, count)
    if self.newsOnly then step = "" end
    if page.chapter and self.newsOnly then
        f.chapter:SetText(string.upper(L[page.chapter]))
    elseif page.chapter then
        f.chapter:SetText(string.upper(L[page.chapter]) .. "   |cFF7A7A82" .. step .. "|r")
    else
        f.chapter:SetText("|cFF7A7A82" .. step .. "|r")
    end
    f.chapter:SetTextColor(r, g, b)
    -- 2.65.0: the words' own width, set before they are measured. From the anchors
    -- alone a window just shown can report one line, and the tiles lay over the text.
    local bodyWidth = f.body.contentWidth
    local wordsWidth = math.max(120, bodyWidth - 56 - 16)     -- less the ring and its gap
    f.title:SetWidth(wordsWidth)
    f.text:SetWidth(wordsWidth)
    f.title:SetText(L[page.title])
    f.text:SetText(page.text and L[page.text] or "")

    -- The header grows with a long line (some languages need three or four
    -- lines where English needs two); the body moves down with it
    local textHeight = page.text and (f.text:GetStringHeight() or 0) or 0
    local titleHeight = math.max(24, math.ceil(f.title:GetStringHeight() or 24))
    local header = math.max(HEADER, 44 + 2 + 12 + 5 + titleHeight + 7 + textHeight + 12)
    -- 2.58.0: the news alone has no dots, and no empty row where they would be
    local foot = self.newsOnly and FOOTER_NEWS or FOOTER
    f.rule:ClearAllPoints()
    f.rule:SetPoint("TOPLEFT", 14, -header)
    f.rule:SetPoint("TOPRIGHT", -14, -header)
    f.view:ClearAllPoints()
    f.view:SetPoint("TOPLEFT", PAD, -(header + 14))
    f.view:SetPoint("BOTTOMRIGHT", -PAD, foot + 8)
    FitHeight(f)
    local viewHeight = math.max(60, f.pageHeight - (header + 14) - (foot + 8))
    -- A new page starts at its top; the same one drawn again stays where it was
    if f.shownPage ~= page.id then
        f.shownPage = page.id
        if UI() and UI().SetScroll then UI().SetScroll(f.view, 0) else f.view:SetVerticalScroll(0) end
    end
    f.footRule:ClearAllPoints()
    f.footRule:SetPoint("BOTTOMLEFT", 14, foot)
    f.footRule:SetPoint("BOTTOMRIGHT", -14, foot)
    f.wash:SetHeight(header)
    f.headerHeight = header

    -- The body: setup, or the tiles in two columns, rows as tall as their
    -- taller tile
    local y = self:RenderPromo(f, page, 0)
    if page.setup then
        local holder = self:BuildSetup(f)
        self:MarkLanguage()
        holder:ClearAllPoints()
        holder:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, y)
        holder:SetPoint("RIGHT", f.body, "RIGHT", 0, 0)
        y = y - (holder.contentHeight or 0)
    elseif f.setup then
        f.setup:Hide()
    end
    local used = 0
    if page.tiles then
        local colWidth = (f.body.contentWidth - (COLUMNS - 1) * GAP) / COLUMNS
        local rowHeight = 0
        for n, spec in ipairs(page.tiles) do
            local tile = Tile(f, n)
            local col = (n - 1) % COLUMNS
            if col == 0 and n > 1 then y = y - rowHeight - GAP; rowHeight = 0 end
            tile.ring:SetVertexColor(r, g, b, 0.5)
            tile.icon:SetTexture(Icon(spec[1]))
            tile.icon:SetVertexColor(r, g, b)
            tile:SetWidth(colWidth)
            -- The words' own width: the tile less the ring (12 + 30 + 11)
            -- and the right edge (12). Set before the text, measured after.
            local wordsWidth = math.max(60, colWidth - 12 - 30 - 11 - 12)
            tile.title:SetWidth(wordsWidth)
            tile.title:SetText(L[spec[2]])
            tile.text:SetWidth(wordsWidth)
            tile.text:SetText(L[spec[2] .. "_D"])
            -- top 13, title, gap 4, the text, bottom 14 - and a little over
            local h = math.max(64, 13 + math.max(14, math.ceil(tile.title:GetStringHeight() or 14)) + 4
                + math.ceil(tile.text:GetStringHeight() or 26) + 14 + 4)
            tile:SetHeight(h)
            rowHeight = math.max(rowHeight, h)
            tile:ClearAllPoints()
            tile:SetPoint("TOPLEFT", f.body, "TOPLEFT", col * (colWidth + GAP), y)
            tile:Show()
            if UI() and UI().FadeIn then UI().FadeIn(tile, 0.25, 10, (n - 1) * 0.05) end
            used = n
        end
        -- Same height for both tiles of a row
        for n = 1, used do
            local first = n - (n - 1) % COLUMNS
            local h = 0
            for m = first, math.min(used, first + COLUMNS - 1) do h = math.max(h, f.tiles[m]:GetHeight() or 0) end
            f.tiles[n]:SetHeight(h)
        end
        y = y - rowHeight - GAP
    end
    for n = used + 1, #f.tiles do f.tiles[n]:Hide() end

    -- The quick settings of this chapter
    if page.options then
        y = self:BuildOptions(f, page, y)
    elseif f.optionHolders then
        for _, holder in pairs(f.optionHolders) do holder:Hide() end
    end

    -- What changed in this version: a list in a view of its own, right on
    -- the page the player sees at the start of the game
    if page.changes then
        if not f.changesScroll then
            f.changesScroll = CreateFrame("ScrollFrame", nil, f.body)
            f.changesChild = CreateFrame("Frame", nil, f.changesScroll)
            f.changesScroll:SetScrollChild(f.changesChild)
            f.changes = FontString(f.changesChild, 10, 0.84, 0.85, 0.88)
            f.changes:SetJustifyH("LEFT")
            f.changes:SetSpacing(2)
            f.changes:SetPoint("TOPLEFT", f.changesChild, "TOPLEFT", 0, 0)
            if UI() and UI().AttachScrollBar then
                f.changesBar = UI().AttachScrollBar(f.changesScroll, {width = 3, gap = 4, color = {Gold()}})
            end
        end
        local width = f.body.contentWidth - 10
        f.changes:SetWidth(width)
        local gr, gg, gb = Gold()
        local head = string.format("|cFF%02X%02X%02X%s|r", math.floor(gr * 255 + 0.5), math.floor(gg * 255 + 0.5),
            math.floor(gb * 255 + 0.5), string.format(L["T3_CL_HEAD"], Tour.NEWS_ID))
        local lines = {head}
        for _, item in ipairs(Tour.CHANGES) do
            local mark = item[1] == "fix" and "|cFFFF9A3C*|r" or "|cFF5FD17A+|r"
            lines[#lines + 1] = mark .. "  " .. (L[item[2]] or "")
        end
        f.changes:SetText(table.concat(lines, "\n"))
        local listHeight = math.ceil(f.changes:GetStringHeight() or 14)
        local view = math.min(listHeight, f.promo and f.promo:IsShown() and CHANGES_VIEW_SHORT or CHANGES_VIEW)
        f.changesChild:SetSize(width, listHeight)
        f.changesScroll:ClearAllPoints()
        f.changesScroll:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, y - 2)
        f.changesScroll:SetSize(width, view)
        f.changesScroll:SetVerticalScroll(0)
        f.changesScroll:Show()
        if f.changesBar and f.changesBar.Refresh then f.changesBar:Refresh() end
        y = y - 2 - view - 10
        -- The player has seen this version's changes: that is remembered, so
        -- that the page comes once more for a version it has not shown
        Store().changelogSeen = Tour.NEWS_ID
    elseif f.changesScroll then
        f.changesScroll:Hide()
    end

    -- Whose findings the page builds on: smaller, in a view of its own that
    -- scrolls (the list grows with every helper, the window does not)
    if page.credits then
        if not f.creditsScroll then
            f.creditsScroll = CreateFrame("ScrollFrame", nil, f.body)
            f.creditsChild = CreateFrame("Frame", nil, f.creditsScroll)
            f.creditsScroll:SetScrollChild(f.creditsChild)
            f.credits = FontString(f.creditsChild, 9.5, 0.62, 0.63, 0.68)
            f.credits:SetJustifyH("LEFT")
            f.credits:SetSpacing(1)
            f.credits:SetPoint("TOPLEFT", f.creditsChild, "TOPLEFT", 0, 0)
            if UI() and UI().AttachScrollBar then
                f.creditsBar = UI().AttachScrollBar(f.creditsScroll, {width = 3, gap = 4, color = {Gold()}})
            end
        end
        local width = f.body.contentWidth - 10
        f.credits:SetWidth(width)
        -- The thanks: a line, then everyone who helped and what they did
        local thanks = L[page.credits]
        if page.helpers then
            for _, helper in ipairs(QM.HELPERS or {}) do
                thanks = thanks .. "\n" .. AccentCode() .. helper.name .. "|r  " .. (L[helper.what] or "")
            end
        end
        f.credits:SetText(thanks)
        local listHeight = math.ceil(f.credits:GetStringHeight() or 14)
        local view = math.min(listHeight, CREDITS_VIEW)
        f.creditsChild:SetSize(width, listHeight)
        f.creditsScroll:ClearAllPoints()
        f.creditsScroll:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, y - 2)
        f.creditsScroll:SetSize(width, view)
        f.creditsScroll:SetVerticalScroll(0)
        f.creditsScroll:Show()
        if f.creditsBar and f.creditsBar.Refresh then f.creditsBar:Refresh() end
        y = y - 2 - view - 8
    elseif f.creditsScroll then
        f.creditsScroll:Hide()
    end

    -- The switch under the thanks (the news page only)
    if page.news then
        self:BuildNewsSwitch(f, y)
        y = y - 44
    elseif f.newsSwitch then
        f.newsSwitch:Hide()
    end

    if page.final then
        self:BuildFinal(f, y)
        y = y - 44
    elseif f.final then
        f.final:Hide()
    end

    -- As tall as all of it, the try-it button included; at least the whole view, so
    -- that the button sits at its foot
    f.body:SetSize(bodyWidth, math.max(viewHeight, (-y) + (page.action and 34 or 0)))
    if f.viewBar and f.viewBar.Refresh then f.viewBar:Refresh() end

    -- The button to try it
    if page.action then
        f.action:SetLabel(L[page.action.text])
        f.action:Paint(false)
        f.action:Show()
    else
        f.action:Hide()
    end

    -- Footer
    for i, dot in ipairs(f.dots) do
        if dot.pill then
            if i == self.index then
                dot.pill.mid:SetSize(10, 6)
                dot.pill:SetColor(r, g, b, 1)
            elseif i < self.index then
                dot.pill.mid:SetSize(0.01, 6)
                dot.pill:SetColor(r, g, b, 0.45)
            else
                dot.pill.mid:SetSize(0.01, 6)
                dot.pill:SetColor(1, 1, 1, 0.18)
            end
        end
    end
    f.skip.text:SetText(L["TOUR_SKIP"])
    f.skip:SetWidth(math.ceil((f.skip.text:GetStringWidth() or 100) + 6))
    f.skip:SetShown(not self.newsOnly)
    for _, dot in ipairs(f.dots) do dot:SetShown(not self.newsOnly) end
    f.back:SetShown(self.index > 1 and not self.newsOnly)
    f.back:SetLabel(L["TOUR_BACK"])
    local last = self.index == count or self.newsOnly
    f.next:SetLabel(last and L["TOUR_FINISH"] or (self.index == 1 and L["TOUR_START"] or L["TOUR_NEXT"]))
    f.next:Paint(false)

    local target = page.target and page.target() or nil
    self:KeepOffTarget(target)
    self:Spotlight(target)
    if UI() and UI().FadeIn then
        UI().FadeIn(f.hero, 0.22, 12)
    end
end

-- 2.65.0: the window does not lie over what the chapter shows. It goes beside it, on
-- the side with the room, unless the player has put it somewhere. Returns whether it moved.
function Tour:KeepOffTarget(target)
    local f = self.frame
    if not (f and target and target.IsShown and target:IsShown() and not f.movedByPlayer) then return false end
    if not (target.GetLeft and UIParent and UIParent.GetWidth) then return false end
    local tl, tr, tt, tb = target:GetLeft(), target:GetRight(), target:GetTop(), target:GetBottom()
    local fl, fr, ft, fb = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
    if not (tl and tr and tt and tb and fl and fr and ft and fb) then return false end
    -- in the screen's units; the window itself is at scale 1
    local scale = (target.GetEffectiveScale and target:GetEffectiveScale() or 1)
        / (UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1)
    tl, tr, tt, tb = tl * scale, tr * scale, tt * scale, tb * scale
    if tl >= fr or tr <= fl or tb >= ft or tt <= fb then return false end
    local screen = UIParent:GetWidth()
    if type(screen) ~= "number" or screen <= 0 then return false end
    local width, margin = fr - fl, 14
    local toLeft = tl - margin - width
    local toRight = tr + margin
    local x
    local leftFits, rightFits = toLeft >= 0, toRight + width <= screen
    if (tl + tr) / 2 > screen / 2 then
        x = leftFits and toLeft or (rightFits and toRight or nil)
    else
        x = rightFits and toRight or (leftFits and toLeft or nil)
    end
    if not x then return false end
    f:ClearAllPoints()
    f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, fb)
    return true
end

-- ============================================================================
-- Flow
-- ============================================================================

function Tour:Show(index, newsOnly)
    self:Build()
    self.newsOnly = newsOnly and true or false
    self.index = math.max(1, math.min(#Tour.PAGES, index or 1))
    self.active = true
    self.frame:Show()
    self:Render()
    if UI() and UI().FadeIn then UI().FadeIn(self.frame, 0.3) end
end

function Tour:Go(index)
    if not self.frame or self.newsOnly then return end
    self.index = math.max(1, math.min(#Tour.PAGES, index))
    self:Render()
end

function Tour:Next()
    if self.newsOnly then
        self:Close()
        return
    end
    if self.index >= #Tour.PAGES then
        self:Finish(false)
        return
    end
    self:Go(self.index + 1)
end

function Tour:Back()
    if self.index > 1 then self:Go(self.index - 1) end
end

local function StopSpot(self)
    if self.spot then
        self.spot:Hide()
        if UI() and UI().StopBreathe then UI().StopBreathe(self.spot) end
    end
end

-- Finished, or skipped: this character does not get it again by itself
function Tour:Finish(skipped)
    local store = CharStore()
    store.seen = TOUR_VERSION
    store.skipped = skipped and true or nil
    store.page = nil
    self.active = false
    StopSpot(self)
    if self.frame and self.frame:IsShown() then self.frame:Hide() end
    if not skipped then
        print(L["MSG_PREFIX"] .. " " .. L["TOUR_FINISHED"])
    end
end

-- The cross or Escape: closed for now, back at the next login
function Tour:Close(fromHide)
    -- 2.58.0: the next login goes on from this chapter (by its name: chapters
    -- may be added between versions)
    local page = Tour.PAGES[self.index or 0]
    if page and not self.newsOnly then CharStore().page = page.id end
    self.active = false
    StopSpot(self)
    if not fromHide and self.frame and self.frame:IsShown() then self.frame:Hide() end
end

-- Account-wide: whether the news page comes by itself at login. The switch
-- is on the news page itself ("do not show this again") and in
-- Settings > General; /qm news shows the page whatever it says.
function Tour:ShowsNewsAtLogin()
    return Store().newsOff ~= true
end

function Tour:SetShowNewsAtLogin(on)
    Store().newsOff = (not on) or nil
end

function Tour:ShowsOnNewCharacters()
    return Store().newCharacters ~= false
end

function Tour:SetShowOnNewCharacters(on)
    Store().newCharacters = on and true or false
end

-- Due on this character: not finished or skipped this version, and not
-- switched off for new characters
function Tour:IsDue()
    if not self:ShowsOnNewCharacters() then return false end
    return (tonumber(CharStore().seen) or 0) < TOUR_VERSION
end

function QM:ShowOnboarding(index)
    Tour:Show(index)
end

-- The page with what is new, on its own
function Tour:NewsIndex()
    for n, page in ipairs(Tour.PAGES) do
        if page.news then return n end
    end
    return 1
end

function QM:ShowNews()
    Tour:Show(Tour:NewsIndex(), true)
end

-- The news come at every login and reload until the player switches them
-- off ("do not show this again"). They used to come once per version, and
-- an update inside one version - or a character that had seen them - got
-- nothing.
-- 2.74.1: switched off is off. It used to come once more for every version
-- this account had not seen - with an update nearly every day, "do not show
-- this again" did not hold (Naij0). /qm news and the button in
-- Settings > General still show it.
function Tour:NewsDue()
    return self:ShowsNewsAtLogin()
end

-- Where the tour starts at login: at the start for a character that has
-- never seen it; for one that saw an older version, at the first page that
-- is new since then (only the news, not fourteen chapters again)
function Tour:FirstPage()
    local seen = tonumber(CharStore().seen) or 0
    if seen <= 0 then return 1 end
    for n, page in ipairs(Tour.PAGES) do
        if page.since and page.since > seen then return n end
    end
    return 1
end

-- A character that closed the tour half way goes on from there
function Tour:ResumeIndex()
    local id = CharStore().page
    for n, page in ipairs(Tour.PAGES) do
        if page.id == id then return n end
    end
    return 1
end

-- What to show at login: a page index and whether it is the news alone, or
-- nothing. A character that never saw the tour gets all of it (the news page
-- is in it, near the end). One that saw an older tour is taken to the pages
-- that are new to it, and on through the rest, the news page included. One
-- that has seen the whole tour gets the news page alone, at every login and
-- reload - also when the tour is off for new characters - until the player
-- ticks "do not show this again".
function Tour:LoginPlan()
    local seen = tonumber(CharStore().seen) or 0
    local newsDue = self:NewsDue()
    local tourDue = self:IsDue()
    if tourDue and seen <= 0 then return self:ResumeIndex(), false end
    local newPage
    if seen > 0 then
        for n, page in ipairs(Tour.PAGES) do
            if page.since and page.since > seen then newPage = n; break end
        end
    end
    if tourDue then return newPage or 1, false end
    if newsDue then return self:NewsIndex(), true end
    return nil
end

-- A moment after login, on a character that is due; never in combat (it
-- waits until the fight is over)
function QM:InitializeOnboarding()
    if not Tour:LoginPlan() then Tour.loginDone = true; return end
    local function Try()
        local page, newsOnly = Tour:LoginPlan()
        if not page or (Tour.frame and Tour.frame:IsShown()) then return end
        if InCombatLockdown and InCombatLockdown() then
            if C_Timer and C_Timer.After then C_Timer.After(5, Try) end
            return
        end
        Tour.loginDone = true
        Tour:Show(page, newsOnly)
    end
    if C_Timer and C_Timer.After then C_Timer.After(4, Try) else Try() end
end

-- ============================================================================
-- Tips: a word at the right moment
-- ============================================================================
-- The tour explains things before they happen. A tip explains one when it
-- happens for the first time: the first guide in the tracker, the first quest
-- ready to hand in, the first finished zone, the first world marker, the
-- first group target, the first quest item to use. A small bubble beside the
-- thing itself, with a pointer at it - once per account, never in combat,
-- never while the tour is open, and "No more tips" switches them all off.

QM.Tips = QM.Tips or {}
local Tips = QM.Tips

local TIP_WIDTH = 236
local TIP_WIDTH_PROMO = 320     -- with the picture for the voices

-- id -> what it says and the symbol it carries
Tips.CATALOG = {
    guide    = {text = "TIP_GUIDE",    icon = "go"},
    complete = {text = "TIP_COMPLETE", icon = "turnin"},
    nextzone = {text = "TIP_NEXTZONE", icon = "zone"},
    marker   = {text = "TIP_MARKER",   icon = "navarrow"},
    party    = {text = "TIP_PARTY",    icon = "party"},
    item     = {text = "TIP_ITEM",     icon = "info"},
    ding     = {text = "TIP_DING",     icon = "time"},
    voices   = {text = "TIP_VOICES",   icon = "spark", promo = true},
    -- 2.93.0: a book opened without QuestMaster_Voices_BooksLetters (Modules\Readables.lua)
    books    = {text = "TIP_BOOKS",    icon = "note", promo = true},
    -- 2.96.0: the dialogue window, offered once at a quest giver while it is off (Modules\Dialogue.lua)
    dialogue = {text = "TIP_DIALOGUE", icon = "info"},
}

local function TipStore()
    local store = Store()
    store.tips = store.tips or {}
    return store
end

function Tips:Enabled()
    return not TipStore().tipsOff
end

function Tips:Seen(id)
    return TipStore().tips[id] and true or false
end

function Tips:SetEnabled(on)
    TipStore().tipsOff = not on or nil
    if not on then self:Hide() end
end

-- Every tip may show once more
function Tips:Reset()
    local store = TipStore()
    store.tips = {}
    store.tipsOff = nil
end

function Tips:Build()
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "QuestMasterTip", UIParent)
    f:SetSize(TIP_WIDTH, 80)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(130)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)

    if UI() and UI().NineSlice then
        QM.UI.GuildCase(f, 11)
        f.surface = UI().NineSlice(f, Icon("card"), 8, nil, nil, "BACKGROUND", 0)
        local r, g, b = 0.035, 0.038, 0.048
        if QM.SkinColor then r, g, b = QM:SkinColor("bgDarkest") end
        f.surface:SetColor(r * 1.14, g * 1.14, b * 1.14, 0.97)
        f.outline = UI().NineSlice(f, Icon("border"), 8, nil, nil, "BORDER", 0)
        local shadow = CreateFrame("Frame", nil, f)
        shadow:SetPoint("TOPLEFT", f, "TOPLEFT", -12, 12)
        shadow:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 12, -12)
        shadow:SetFrameLevel(math.max(0, f:GetFrameLevel() - 1))
        if shadow.EnableMouse then shadow:EnableMouse(false) end
        f.shadow = UI().NineSlice(shadow, Icon("shadow"), 22, nil, nil, "BACKGROUND", 0)
        f.shadow:SetColor(0, 0, 0, 0.55)
    end

    -- The pointer: the arrow of the icon set, turned towards what the tip is about
    f.pointer = f:CreateTexture(nil, "ARTWORK")
    f.pointer:SetTexture(Icon("classic_lance") or Icon("navarrow"))
    f.pointer:SetSize(14, 14)

    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(16, 16)
    f.icon:SetPoint("TOPLEFT", 12, -11)
    f.text = FontString(f, 11, 0.9, 0.9, 0.93)
    f.text:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 9, 1)
    f.text:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    f.text:SetJustifyH("LEFT")
    f.text:SetSpacing(2)

    f.ok = PillButton(f, true, function() Tips:Hide() end)
    f.ok:SetSize(84, 20)
    f.ok:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 9)
    f.off = CreateFrame("Button", nil, f)
    f.off:SetSize(110, 18)
    f.off:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 10)
    f.off.text = FontString(f.off, 10, 0.55, 0.56, 0.6)
    f.off.text:SetPoint("LEFT")
    f.off:SetScript("OnClick", function() Tips:SetEnabled(false) end)
    f.off:SetScript("OnEnter", function(s) local r, g, b = Gold(); s.text:SetTextColor(r, g, b) end)
    f.off:SetScript("OnLeave", function(s) s.text:SetTextColor(0.55, 0.56, 0.6) end)

    -- Gone with what it points at, and after a while by itself
    f:SetScript("OnUpdate", function(s, dt)
        s.age = (s.age or 0) + (dt or 0)
        local anchor = s.anchor
        if s.age > 30 or not (anchor and anchor.IsShown and anchor:IsShown()) then Tips:Hide() end
    end)

    f:Hide()
    self.frame = f
    return f
end

-- Show tip `id` beside `anchor`, if it is due. Called from wherever the
-- moment happens; cheap when the tip was seen already. now: asked for (the
-- settings' button), seen or not, the tour or not, in place of another tip.
function Tips:Show(id, anchor, now)
    local spec = Tips.CATALOG[id]
    if not spec or not self:Enabled() or (self:Seen(id) and not now) then return false end
    if not (anchor and anchor.IsShown and anchor:IsShown()) then return false end
    -- Not before the tour (it is due, or open): the tour comes first
    if not now and (Tour.active or Tour:IsDue()) then return false end
    if InCombatLockdown and InCombatLockdown() then return false end
    local community = QM.Community
    if spec.promo and not (community and community.PromoEnabled and community:PromoEnabled()) then return false end
    if now then self:Hide() end
    if self.frame and self.frame:IsShown() then return false end   -- one at a time

    TipStore().tips[id] = true
    local f = self:Build()
    local r, g, b = Gold()
    local art = QM.UI.IsAstral() and chapterArt[id]
    f.icon:SetTexture(Icon(art or spec.icon))
    if art then f.icon:SetVertexColor(1, 1, 1) else f.icon:SetVertexColor(r, g, b) end
    QM.UI.GuildFlash(f, f.icon)
    f.text:SetText(L[spec.text])
    f.ok.text:SetText(L["TIP_GOT_IT"])
    f.ok:Paint(false)
    f.off.text:SetText(L["TIP_NO_MORE"])
    if f.outline then f.outline:SetColor(r, g, b, 0.55) end
    f.pointer:SetVertexColor(r, g, b)
    -- 2.55.0: the picture for the voices between the words and the buttons
    f:SetWidth(spec.promo and TIP_WIDTH_PROMO or TIP_WIDTH)
    local textHeight = f.text:GetStringHeight() or 28
    if spec.promo then
        f.promo = f.promo or community:PromoPicture(f)
        f.promo:ClearAllPoints()
        f.promo:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -(11 + textHeight + 8))
        f:SetHeight(11 + textHeight + 8 + f.promo:Fit(TIP_WIDTH_PROMO - 24) + 8 + 30)
    else
        if f.promo then f.promo:Hide() end
        f:SetHeight(math.max(78, textHeight + 56))
    end

    -- Beside the anchor, on the side with more room; the pointer at it
    f:ClearAllPoints()
    f.pointer:ClearAllPoints()
    local ax = anchor.GetCenter and anchor:GetCenter()
    local mid = (UIParent.GetWidth and UIParent:GetWidth() or 1920) / 2
    if ax and ax < mid then
        f:SetPoint("LEFT", anchor, "RIGHT", 16, 0)
        f.pointer:SetPoint("RIGHT", f, "LEFT", 2, 0)
        f.pointer:SetRotation(math.rad(90))      -- pointing left
        f.side = "right"
    else
        f:SetPoint("RIGHT", anchor, "LEFT", -16, 0)
        f.pointer:SetPoint("LEFT", f, "RIGHT", -2, 0)
        f.pointer:SetRotation(math.rad(-90))     -- pointing right
        f.side = "left"
    end
    f.anchor, f.age, f.id = anchor, 0, id
    f:Show()
    if UI() and UI().FadeIn then UI().FadeIn(f, 0.25, f.side == "left" and -10 or 10) end
    return true
end

function Tips:Hide()
    if self.frame and self.frame:IsShown() then self.frame:Hide() end
end

function QM:ShowTip(id, anchor)
    return Tips:Show(id, anchor)
end
