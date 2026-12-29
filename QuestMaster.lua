--[[
    QuestMaster - A comprehensive quest helper addon (All-in-One)
    Supports: Classic, TBC, WotLK, MoP
    Features:
    - Navigation arrow pointing to quest objectives
    - Distance display in yards/meters
    - Quest objective tracker with real-time updates
    - Map pins for quest objectives
    - Comprehensive options panel

    Copyright (c) 2024-2026 QuestMaster Team

    This program is free software: you can redistribute it and/or modify it
    under the terms of the GNU General Public License as published by the Free
    Software Foundation, either version 3 of the License, or (at your option)
    any later version. It is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU General
    Public License (the LICENSE file) for more details.

    The bundled libraries in Libs\ keep their own licences.
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function AccentCode() return QM.UI and QM.UI.AccentCode and QM.UI.AccentCode() or "|cFFFFD700" end
local function Themed(r, g, b, a)
    if QM.UI and QM.UI.Themed then return QM.UI.Themed(r, g, b, a) end
    return r, g, b, a
end
-- Chat lines a report window can take instead (QM.Say, QM:CaptureReport in QuestMaster.lua);
-- without one they go to the chat as before
local function Say(...) return (QM.Say or print)(...) end

-- Quest log API through the compatibility layer (Compat.lua). Classic Era, TBC
-- and MoP have these as globals; WoW Forever only has C_QuestLog. Aliasing them
-- as file locals routes every call site below through the wrapper without
-- touching a single Blizzard global.
local QL = QM.QL
local GetNumQuestLogEntries = QL.GetNumQuestLogEntries
local GetQuestLogTitle = QL.GetQuestLogTitle
local GetNumQuestLeaderBoards = QL.GetNumQuestLeaderBoards
local GetQuestLogLeaderBoard = QL.GetQuestLogLeaderBoard
local SelectQuestLogEntry = QL.SelectQuestLogEntry
local GetQuestID = QL.GetQuestID
local ExpandQuestHeader = QL.ExpandQuestHeader
local CollapseQuestHeader = QL.CollapseQuestHeader
local QuestLogPushQuest = QL.QuestLogPushQuest
local GetQuestGreenRange = QL.GetQuestGreenRange

-- Create main addon object using Ace3
QM.addon = LibStub("AceAddon-3.0"):NewAddon(addonName, "AceConsole-3.0", "AceEvent-3.0", "AceTimer-3.0")
local addon = QM.addon

-- Libraries
local AceDB = LibStub("AceDB-3.0")
local HBD = LibStub("HereBeDragons-2.0")
local HBDPins = LibStub("HereBeDragons-Pins-2.0")
local LDB = LibStub("LibDataBroker-1.1")
local LDBIcon = LibStub("LibDBIcon-1.0")

-- Store references in QM namespace
QM.HBD = HBD
QM.HBDPins = HBDPins
QM.LDB = LDB
QM.LDBIcon = LDBIcon

-- Localization
local L = QM.L

-- ============================================================================
-- Skins
-- ============================================================================
-- A skin is a set of surface and text colours; the accent colour is the
-- theme, picked apart from it. Every skin draws the same rounded glass
-- windows - the old "classic" one put Blizzard's grey dialog stone behind
-- the cards and a thick dialog frame around the tracker, and its muted text
-- could not be read on it. Its key stays "classic" so saved profiles keep
-- their choice; it is the warm espresso one now.

QM.DEFAULT_SKIN = "astral"
QM.SKIN_ORDER = {"astral", "modern", "classic", "midnight", "graphite", "emerald", "crimson"}

QM.SKINS = {
    astral = {
        bgDarkest = {0.082, 0.063, 0.051},
        bgDark = {0.130, 0.090, 0.060},
        bgMedium = {0.190, 0.130, 0.080},
        bgLight = {0.260, 0.180, 0.100},
        bgCard = {0.162, 0.120, 0.095},
        border = {0.580, 0.390, 0.200},
        borderLight = {0.820, 0.620, 0.350},
        textWhite = {1, 0.930, 0.780},
        textGray = {0.880, 0.790, 0.640},
        textMuted = {0.750, 0.650, 0.510},
        sidebarBg = {0.090, 0.055, 0.030},
        sidebarHover = {0.260, 0.160, 0.080},
        sidebarActive = {0.420, 0.240, 0.090},
    },
    modern = {
        bgDarkest = {0.037, 0.048, 0.074},
        bgDark    = {0.055, 0.070, 0.102},
        bgMedium  = {0.088, 0.110, 0.154},
        bgLight   = {0.147, 0.175, 0.225},
        bgCard    = {0.075, 0.091, 0.130},
        border    = {0.265, 0.307, 0.380},
        borderLight = {0.385, 0.435, 0.520},
        textWhite = {0.965, 0.975, 1},
        textGray  = {0.77, 0.81, 0.88},
        textMuted = {0.615, 0.665, 0.755},
        sidebarBg     = {0.026, 0.035, 0.055},
        sidebarHover  = {0.103, 0.133, 0.180},
        sidebarActive = {0.148, 0.130, 0.092},
    },
    -- Warm: dark espresso and cream, no frame line around the windows
    classic = {
        bgDarkest = {0.085, 0.066, 0.05},
        bgDark    = {0.105, 0.082, 0.062},
        bgMedium  = {0.15,  0.118, 0.088},
        bgLight   = {0.215, 0.17,  0.125},
        bgCard    = {0.12,  0.094, 0.07},
        border    = {0.42,  0.33,  0.20},
        borderLight = {0.55, 0.44, 0.27},
        textWhite = {0.97, 0.93, 0.85},
        textGray  = {0.80, 0.74, 0.64},
        textMuted = {0.64, 0.58, 0.49},
        sidebarBg     = {0.07, 0.054, 0.04},
        sidebarHover  = {0.15, 0.115, 0.08},
        sidebarActive = {0.20, 0.155, 0.10},
    },
    -- Midnight: deep night blue
    midnight = {
        bgDarkest = {0.03,  0.045, 0.08},
        bgDark    = {0.042, 0.06,  0.10},
        bgMedium  = {0.07,  0.095, 0.15},
        bgLight   = {0.11,  0.145, 0.21},
        bgCard    = {0.055, 0.075, 0.12},
        border    = {0.22,  0.30,  0.45},
        borderLight = {0.32, 0.42, 0.60},
        textWhite = {0.94, 0.96, 1.00},
        textGray  = {0.70, 0.75, 0.84},
        textMuted = {0.52, 0.58, 0.68},
        sidebarBg     = {0.025, 0.037, 0.068},
        sidebarHover  = {0.075, 0.10, 0.16},
        sidebarActive = {0.09, 0.13, 0.21},
    },
    -- Graphite: neutral black and grey, no tint at all
    graphite = {
        bgDarkest = {0.025, 0.025, 0.025},
        bgDark    = {0.042, 0.042, 0.042},
        bgMedium  = {0.075, 0.075, 0.075},
        bgLight   = {0.13,  0.13,  0.13},
        bgCard    = {0.055, 0.055, 0.055},
        border    = {0.28,  0.28,  0.28},
        borderLight = {0.40, 0.40, 0.40},
        textWhite = {0.96, 0.96, 0.96},
        textGray  = {0.72, 0.72, 0.72},
        textMuted = {0.54, 0.54, 0.54},
        sidebarBg     = {0.018, 0.018, 0.018},
        sidebarHover  = {0.08, 0.08, 0.08},
        sidebarActive = {0.11, 0.11, 0.11},
    },
    -- Emerald: dark forest green
    emerald = {
        bgDarkest = {0.03,  0.06,  0.05},
        bgDark    = {0.04,  0.075, 0.062},
        bgMedium  = {0.065, 0.11,  0.09},
        bgLight   = {0.10,  0.16,  0.13},
        bgCard    = {0.05,  0.09,  0.075},
        border    = {0.22,  0.38,  0.30},
        borderLight = {0.32, 0.50, 0.40},
        textWhite = {0.93, 0.98, 0.95},
        textGray  = {0.70, 0.80, 0.74},
        textMuted = {0.52, 0.62, 0.56},
        sidebarBg     = {0.024, 0.05, 0.04},
        sidebarHover  = {0.07, 0.12, 0.10},
        sidebarActive = {0.09, 0.16, 0.12},
    },
    -- Crimson: dark wine red
    crimson = {
        bgDarkest = {0.07,  0.03,  0.035},
        bgDark    = {0.09,  0.04,  0.045},
        bgMedium  = {0.13,  0.06,  0.065},
        bgLight   = {0.19,  0.09,  0.095},
        bgCard    = {0.105, 0.05,  0.055},
        border    = {0.45,  0.20,  0.20},
        borderLight = {0.58, 0.28, 0.28},
        textWhite = {0.98, 0.94, 0.93},
        textGray  = {0.82, 0.72, 0.70},
        textMuted = {0.64, 0.54, 0.52},
        sidebarBg     = {0.055, 0.024, 0.028},
        sidebarHover  = {0.14, 0.065, 0.07},
        sidebarActive = {0.19, 0.085, 0.09},
    },
}

-- What is not a colour: how strong the hairline around a window is (1 is
-- the normal one; 0 none)
QM.SKIN_LOOK = {
    astral = {outline = 1.65},
    classic = {outline = 0},
}

-- Modules register their palette table here so a skin change can reach all
-- of them. The tables are mutated in place, never replaced, because module
-- code holds a direct reference to them.
QM.palettes = {}
-- The windows a design re-colours (the tracker and its blocks)
QM.themedPalettes = {}

-- 3.6.0: what a palette held when it came, so a design that goes can give back a key no skin has
QM.paletteOriginals = setmetatable({}, {__mode = "k"})

function QM:RegisterPalette(palette, themed)
    if type(palette) == "table" then
        table.insert(QM.palettes, palette)
        if themed then table.insert(QM.themedPalettes, palette) end
        local copy = {}
        for key, c in pairs(palette) do
            if type(c) == "table" then copy[key] = {c[1], c[2], c[3]} end
        end
        QM.paletteOriginals[palette] = copy
    end
end

-- Backdrops for the windows still drawn square: "panel" a main window,
-- "card" an inner box, "flat" a bar or header strip. The same for every
-- skin; the palette colours them.
QM.BACKDROPS = {
    panel = {bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1, insets = {left = 1, right = 1, top = 1, bottom = 1}},
    card  = {bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1},
    flat  = {bgFile = "Interface\\Buttons\\WHITE8x8"},
}

function QM:GetBackdrop(kind)
    return QM.BACKDROPS[kind or "panel"] or QM.BACKDROPS.panel
end

local function ActiveSkin()
    return QM.SKINS[QM.activeSkin or QM.DEFAULT_SKIN] or QM.SKINS.modern
end

-- A colour of the active skin: r, g, b
function QM:SkinColor(key)
    local colour = ActiveSkin()[key] or QM.SKINS.modern[key] or QM.SKINS.modern.bgDarkest
    return colour[1], colour[2], colour[3]
end

-- A window's hairline for the active skin: the alpha it would have, scaled
function QM:SkinOutline(alpha)
    local look = QM.SKIN_LOOK[QM.activeSkin or QM.DEFAULT_SKIN]
    local scale = look and look.outline or 1
    return (alpha or 0.1) * scale
end

-- For the settings: every skin, in order
function QM:SkinChoices()
    local list = {}
    for _, key in ipairs(QM.SKIN_ORDER) do
        list[#list + 1] = {value = key, text = L["SKIN_" .. key:upper()]}
    end
    return list
end

-- Headline font: the font picked, else the language's own
function QM:GetHeaderFont()
    return QM:GetFont()
end

-- True while the configured suppression key is held. Auto accept/complete
-- checks this so players can stop it for a single quest.
function QM:AutoModifierHeld()
    local mod = QM.db and QM.db.profile and QM.db.profile.auto and QM.db.profile.auto.modifier
    if mod == "ctrl" then return IsControlKeyDown() end
    if mod == "alt" then return IsAltKeyDown() end
    if mod == "none" then return false end
    return IsShiftKeyDown()
end

function QM:ApplySkin(name)
    if not QM.SKINS[name or ""] then name = QM.DEFAULT_SKIN end
    local skin = QM.SKINS[name]
    for _, palette in ipairs(QM.palettes) do
        for key, colour in pairs(skin) do
            if palette[key] then
                palette[key][1] = colour[1]
                palette[key][2] = colour[2]
                palette[key][3] = colour[3]
            end
        end
    end
    QM.activeSkin = name
    if QM.UI and QM.UI.RefreshArt then QM.UI.RefreshArt() end
    -- A design, if one is on, re-colours its windows on top of the skin
    if QM.Design and QM.Design.ReapplyPalettes then QM.Design:ReapplyPalettes() end
    -- 2.66.0: the windows that draw their colours once
    if QM.UI and QM.UI.Restyle then QM.UI.Restyle() end
end

-- Default database settings
local defaults = {
    -- Account-wide, not per profile: what the client taught us about a quest is
    -- true for every character on the account (see Modules\Discovery.lua).
    global = {
        discovery = {version = 1, quests = {}},
        -- Imported route packages. Account-wide for the same reason: a package
        -- bought once belongs to the account, not to whichever character
        -- happened to paste it in (see Modules\Routes\Library.lua).
        routeLibrary = {version = 1, packages = {}},
        -- Routes being written on this account, before they are published into
        -- the library (see Modules\Routes\Author.lua).
        routeDrafts = {version = 1, packages = {}},
    },
    profile = {
        -- General
        enabled = true,
        lockFrames = false,
        animations = true,      -- short fades, pops and slides in the tracker and guide
        debug = false,
        versionCheck = true,   -- tell other copies our version, say when a newer one is out (VersionCheck.lua)
        -- Interface language. The addon ships in English: "auto" would follow
        -- the game client, which means a German client never sees the language
        -- the addon is actually written and tested in. Pick any locale code
        -- here or in Options -> General. See QM.SUPPORTED_LOCALES.
        language = "enUS",
        skin = QM.DEFAULT_SKIN,
        -- One look for every window (Modules\Design.lua, 3.5.0). 3.7.0: no default again - the dark
        -- look QuestMaster always had; the parchment (the cartographer's design) and the others a choice
        -- How much of the windows' background shows (settings, journal, hub): no default -
        -- nil is the glass they always had (Modules\UIKit.lua, UI.WindowAlphaChoice)

        -- Learn quest locations from the client for quests the bundled
        -- database does not have (see Modules\Discovery.lua)
        discovery = {
            enabled = true,
            -- Remember quests an NPC was seen not to offer, though the
            -- database says it should (Modules\OfferLearning.lua)
            learnNotOffered = true,
            -- Dailies an NPC does not offer today: off the map until the reset (Questie)
            learnDailies = true,
            -- Mists' daily quest groups: the rest left out once the day's are taken (Questie)
            dailyHubs = true,
        },

        -- Step-by-step levelling guide, generated from the bundled database
        guide = {
            enabled = false,
            -- Draw the guide at the bottom of the quest tracker instead of in a
            -- window of its own, so it scrolls with the quests it refers to
            attachToTracker = true,
            -- Move the arrow to whatever the current step is
            autoWaypoint = true,
            -- How many upcoming steps to list below the current one (1-6)
            stepsShown = 3,
            -- Leave out quests so far below the player's level that they are grey
            hideTrivial = true,
            -- Which kinds of quest the guide lists (switches in the tracker's
            -- guide block): ready to hand in, in progress, to be picked up
            filterReady = true,
            filterProgress = true,
            filterAccept = true,
            -- List the hand-ins of quests that cannot be handed in yet
            showWaiting = false,
            -- Navigate and Skip as a row of their own at the foot of the tracker
            actionBar = "guide",   -- Navigate, Skip, Back: "guide" (in its block), "foot" (under the list), "header" / false (small)
            -- Paused (the stage layout's button): the guide neither plans
            -- again, nor advances, nor steers the arrow
            paused = false,
            point = nil, relPoint = nil, x = nil, y = nil,
        },
        -- Imported route packages (see Modules\Routes\). This holds how a
        -- route is played, not the routes themselves: the library is
        -- account-wide (db.global.routeLibrary) and the progress is per
        -- character (db.char.routeProgress), because content and how far
        -- somebody got through it are not the same kind of thing.
        routes = {
            -- Which route is playing, so it comes back after a reload in the
            -- place it was left. Nil means no route, and QuestMaster then
            -- behaves exactly as it did before routes existed.
            activePackageId = nil,
            activeRouteId = nil,
            -- Draw the active route at the bottom of the quest tracker, where
            -- the generated guide already draws
            showInTracker = true,
            -- RestedXP's "announce step completion": a finished route step told to the group
            announceSteps = false,
            -- Point the navigation arrow at whatever the current step is
            autoWaypoint = true,
            -- How many upcoming steps to list below the current one (1-6)
            stepsShown = 4,
            -- How close counts as arrived, for travel steps, in yards
            arriveDistance = 20,
            -- Show the recorder and the export tools. Off for everyone who
            -- only plays routes, which is almost everyone.
            authorMode = false,
            -- 2.95.0: the way this character goes, written down in the background
            -- (Modules\Routes\Journey.lua), to share as a route
            journey = true,
            -- Pass over the steps of a quest the player does not have when it
            -- is grey (skipOverleveled), or when a quest it needs first is
            -- out of reach (skipMissingPrereq). Computed, never saved.
            skipOverleveled = false,
            skipMissingPrereq = false,
            -- Name the quests in the log the route is done with, in the
            -- route block of the tracker
            cleanupHints = true,
        },
        -- How long the flights take, measured on the character's own flights
        -- (Modules\FlightTimes.lua): the time left while flying, and the
        -- time a FLIGHT step of a route is expected to take
        flightTimes = {
            enabled = true,
            show = true,
        },
        minimapButton = {
            hide = false,
        },

        -- Sound settings
        sounds = {
            progress = true,
            complete = true,
            objectiveComplete = true,
            -- Questie's sound choices (Sounds.lua): "default" is QuestMaster's own sound
            progressSound = "default",
            completeSound = "default",
            objectiveSound = "default",
            itemStart = false,              -- 3.29.0: an item that starts a quest was looted
            itemStartSound = "default",
            channel = "Master",
        },
        -- Reading the quest text aloud (Modules\Voice.lua; the voices are in the
        -- optional packs QuestMaster_Voices_*). Off until the player turns it on.
        voice = {
            -- On until the player switches it: chosen = true from then on
            -- (Voice:Enabled). false here, or a choice saved as "off" would
            -- read as on.
            enabled = false,
            autoplay = true,      -- as the quest window opens
            readHandIn = true,    -- the hand-in's text too
            keepPlaying = true,   -- on after the window closes (the automation closes it at once)
            lowerMusic = true,    -- the music down while a line speaks
            channel = "Master",
            -- 2.49.0
            showBar = true,       -- the bar while a line speaks or a window has one
            muteNpcVoices = true, -- the game's own NPC voices off while a line speaks
            stopDeclined = true,  -- an offer not taken goes quiet after its window closes
            -- 2.50.0: what NPCs say when spoken to (QuestMaster_Voices_Gossip):
            -- "always", "questGivers" (their greeting once), "once", "never"
            gossip = "questGivers",
            -- 2.52.0: a quest giver's list reads its first quest (no click)
            readOnTalk = true,
            -- 2.77.0: the text along with the voice, small, on the bar
            showText = true,
            followWords = true,   -- 3.0.0: the words already spoken in full ink, the rest paler
            portrait = true,      -- 3.17.0: the speaker's head over the bar (as Spoken shows it)
        },
        -- 2.90.0: the stories of zones and areas (Modules\Places.lua; the pack QuestMaster_Voices_ZoneLore)
        places = {
            enabled = true,       -- read a place when the character discovers it (only with the pack)
            known = false,        -- ... and places discovered before, once, on the way through
            mapPanel = true,      -- the shown zone's story beside the world map
        },
        -- 2.91.0: books, notes, letters and plaques read aloud (Modules\Readables.lua; the pack QuestMaster_Voices_BooksLetters)
        readables = {
            enabled = true,       -- read what the character opens (only with the pack; never mail)
            auto = true,          -- by itself when opened (off: the button on the book)
            wholeBook = true,     -- from the page opened to the last
            once = false,         -- a book this character has heard: not again by itself
            stopOnClose = false,  -- a closed book reads on
            button = true,        -- the play/stop button on the book
        },
        -- 2.92.0: the bosses' stories (Modules\Bosses.lua; the pack QuestMaster_Voices_BossLegends)
        bosses = {
            enabled = true,       -- a defeated boss's story, once per character (only with the pack)
            world = true,         -- ... world bosses too, watched from when they are seen
        },
        -- 2.96.0: QuestMaster's own dialogue window instead of the game's gossip and quest frames
        -- (Modules\Dialogue.lua). 3.1.1: on by default, with its scene (the author's choice).
        dialogue = {
            enabled = true,
            side = "right",       -- where it opens: "right", "center", "left" (point: where it was dragged)
            scale = 1,
            fontSize = 13,
            typewriter = true,    -- the text appears as it is read
            keys = true,          -- 1-9, Space, Escape, Tab (out of combat)
            pad = true,           -- 3.2.0: a controller's buttons (A, B, X, Y, the d-pad, the shoulders)
            -- 2.97.0: the scene (out of combat only); 3.1.1: on by default; 3.15.1: off by default again
            -- (players did not want it unasked) - the window's gear or Settings > Appearance switch it on
            hideUI = false,       -- the rest of the screen fades while the talk lasts
            camera = false,       -- the camera comes closer, and goes back after
            cameraStyle = "cinematic", -- 3.3.0: "cinematic" (over the shoulder: both seen) or "close"
            -- 2.98.0: the look ("scroll": the parchment scroll; "dark": the card of 2.96.0) and the books
            style = "scroll",
            books = true,         -- books, letters, notes and plaques in the window too
        },
        -- The greeting in the chat after logging in (the warnings show anyway)
        loginMessage = true,
        -- The font: "auto" (the language's own, recommended) or one of
        -- QM.FONT_CHOICES (Locales\Locale.lua)
        font = "auto",

        -- Chat announcements
        announce = {
            accept = false,  -- Disabled by default
            -- 3.15.2: the lines only the player sees about quests (taken, objective done, ready to
            -- hand in, a waypoint chosen) - off: none of them; the group's and guild's stay their own
            ownChat = true,
            acceptChannel = "PARTY",  -- PARTY, GUILD, or NONE (SAY requires hardware event)
            complete = true,   -- the group is told which quest was handed in (only when there is one)
            completeLink = true,   -- ... with the quest as a link, as Questie does
            completeChannel = "PARTY",  -- PARTY, GUILD, or NONE (SAY requires hardware event)
            -- Questie's (QuestieAnnounce.lua, BreadcrumbQuests.lua): an abandoned quest and an
            -- item that starts a quest to the accept channel; a quest taken without its breadcrumb
            abandon = false,
            itemStarts = false,
            breadcrumb = true,     -- only a line for yourself
            progress = false,
            -- 2.81.0: every objective reached, each on its own, to the group (Questie's
            -- questAnnounceObjectives); off for those who have QuestMaster, on in the starting profile
            progressGroup = false,
            levelUp = true,
            levelUpChat = false,  -- Disabled by default (EMOTE works)
            -- Old single choice; Modules/LevelAnnounce.lua turns it into the
            -- levelUpTargets switches (EMOTE / GROUP / GUILD) once
            levelUpChannel = "EMOTE",
            levelUpTime = true,   -- level time and total /played in the line
            levelUpTag = true,    -- "(timed with QuestMaster)"
            levelUpLanguage = "addon",  -- or a locale code: the line's own language
        },

        -- 2.83.0: a rare near the player (Modules\RareAlert.lua) - a card, a sound, a line
        -- 2.88.0: every character of the account, as of its last play (Modules\Characters.lua)
        characters = {
            enabled = true,
        },

        -- 2.85.0: the player's own talent plan (Modules\TalentPlan.lua); the plans themselves are
        -- in db.global.talentPlans, per class
        talentPlan = {
            marks = true,         -- on WoW Forever's talent window
            line = true,          -- a free point: the next pick named in the chat
        },

        rareAlert = {
            enabled = true,
            card = true,
            sound = true,
            chat = true,
            nameplates = true,
            vignettes = true,     -- the game's rare markers on the minimap (WoW Forever)
        },

        -- Quest Timer settings
        questTimer = {
            enabled = true,
            showInTracker = true,
            showInTooltip = true,
            warn = true,          -- a line at 60 and 30 seconds (a sound at 30) before a timed quest runs out
            priority = true,      -- the arrow and the guide go to a quest with a running timer first
        },

        -- XP/Hour Tracker settings
        xpTracker = {
            enabled = true,
            showInTracker = true,
            showBar = true,    -- the level line and XP bar on top of the info bar
        },

        -- Rested XP Display
        restedXP = {
            enabled = true,
            showInTracker = true,
            showBonus = false, -- "+100%" beside the rested XP (2.33.0: off - the chip's tooltip says it)
            bonusReset = false, -- 2.33.0 put showBonus to off once
        },

        -- Level Time Tracker
        levelTime = {
            enabled = true,
            showInTracker = true,
            showAverage = true,  -- Show average time per level
        },

        -- Level splits (Modules/LevelSplits.lua): game time per level from
        -- /played, compared against another run. Recording is on - it is
        -- what makes the level time above count game time instead of wall
        -- time - the window is off until the player opens it.
        -- Targeting (Modules/Targeting.lua): a "QM Targets" macro for what
        -- the route step or the quest log says to kill or talk to, and raid
        -- markers where the client allows addons to set them. Off: the
        -- macro is created in the player's macro list, which they should ask
        -- for.
        targeting = {
            macro = false,
            markers = false,
            source = "auto",        -- "auto" (route step, else quests), "route", "quests"
        },

        levelSplits = {
            enabled = true,
            showWindow = false,
            silencePlayed = true,   -- swallow the chat line of our own /played
            compareTo = nil,        -- key of the run to compare against
            rows = 8,
        },

        -- Run report (Modules/RunReport.lua): what each second went on -
        -- combat, walking, flying, NPCs, dead, standing - per level and per
        -- route step. Only counts; nothing is shown until the hub's page.
        runReport = {
            enabled = true,
        },

        -- Reminders (bags full, repair needed)
        reminders = {
            enabled = true,
            bagsFull = true,      -- Warn when bags are nearly full
            bagsThreshold = 4,    -- Free slots threshold
            repairNeeded = true,  -- Warn when durability is low
            repairThreshold = 25, -- Durability percentage threshold
            -- The mentor's tips (Modules/Mentor.lua), in the same list
            train = true,         -- the class trainer has new spells
            talents = true,       -- talent points to spend
            mount = true,         -- gold saved for the first mount
            mountLevel = nil,     -- nil: the client's usual level (Mentor.MOUNT_DEFAULTS)
            mountGold = nil,      -- nil: the client's usual price, in gold
            gear = true,          -- upgrades in the bags (Modules/Gear.lua)
            dungeonPickup = true, -- 2.84.0: near a dungeon, its quests still to pick up (Modules/DungeonPickup.lua)
            breathWarning = true, -- 2.86.0: breath or fatigue nearly out (Modules/BreathWarning.lua)
            deathAdvice = true,   -- 2.86.0: as a ghost, corpse or spirit healer (Modules/DeathHelper.lua)
            instanceCount = true, -- 2.87.0: five instances an hour, said on the way in (Modules/InstanceLog.lua)
        },

        -- Gear help (Modules/Gear.lua): upgrades by stat weights
        gear = {
            tooltip = true,       -- the upgrade line on item tooltips
        },

        -- Reputation Tracker (TBC factions)
        reputation = {
            enabled = false,
            showInTracker = false,
            trackedFactions = {},  -- List of faction IDs to track
        },

        -- 3.13.0: a quest you can take close by - a small card (Modules\WhileHere.lua)
        whileHere = {
            enabled = true,
            yards = 60,
            quiet = 60,         -- 3.17.1: seconds without a card after one was put away (carolina__dog)
        },

        -- 3.11.0: requests from other players (Modules\SocialAuto.lua) - each off until chosen
        social = {
            summon = false,      -- take a summon (not in a fight)
            resurrect = false,   -- take a resurrection (not a battle one, never on Hardcore)
            invites = false,     -- join a friend's or a guild member's group
            duels = false,       -- turn duel requests down
        },

        -- Party Quest Sync
        partySync = {
            enabled = true,
            lootNeeds = true,           -- 3.13.0: a line when loot holds an item a member's quest needs (Modules\PartyLoot.lua)
            showInTracker = true,       -- Show party member progress in tracker
            broadcastProgress = true,   -- Send your progress to party
            showPartyIndicator = true,  -- Show party icon on shared quests
            shareWaypoint = true,       -- Share where you are heading (guide, route, arrow)
        },

        -- Zone Progress settings
        zoneProgress = {
            enabled = true,
            showInTracker = true,
            showPercentage = true,
        },

        -- Quest History settings
        questHistory = {
            enabled = true,
            maxEntries = 50,
        },

        -- Arrow settings
        arrow = {
            enabled = true,
            scale = 1.0,
            alpha = 0.75,
            showDistance = true,
            showObjective = true,
            -- The zone the target is in, as a second line under the objective
            showZone = false,
            showETA = false,
            autoSelect = true,
            arrivalDist = 10,
            color = "gold",
            style = "modern",       -- "modern" (the icon set's arrow) or "classic" (shaded)
            distanceUnit = "yards",
            x = 0,
            y = -150,
            point = "TOP",
            strata = "high",        -- the arrow's layer: "background", "low", "medium" or "high"
            -- Modules/WorldMarker.lua (clients with C_Navigation, e.g. Forever)
            worldMarker = true,         -- QuestMaster's marker in the world
            -- 2.78.0 (Modules/TargetLine.lua): a dotted line from the player to the target
            targetLineMinimap = true,   -- on the minimap
            targetLineMap = true,       -- on the world map
            markerFarOpacity = 1,       -- how visible it is far away ...
            markerArrivalOpacity = 0.15, -- ... and once there (it fades in between)
            markerHideWithin = 0,        -- yards: gone within this distance (0 = never)
            markerEta = false,          -- the time of arrival under the marker's distance
            markerFadeOverPlayer = true, -- 2.79.0: see-through over the player's own character
            mapWaypoint = true,         -- the game's waypoint pin on the map for the selected quest
            hideBlizzardMarker = true,  -- in place of the game's plain diamond
            syncBlizzard = true,        -- chosen quest = the game's super-tracked quest
            -- quests in the log: the game's own navigation (knows the heights, its own target), as Waypoint
            -- UI does - on for everyone since 2.79.2 (the height was wrong on our flat map point)
            blizzardQuestNav = true,
        },

        -- Tracker settings
        tracker = {
            enabled = true,
            showReadyChip = true,  -- info bar: "3 ready", a click points at the nearest hand-in
            showDiaryChip = true,  -- 3.7.0: info bar: the diary, a click opens it at today
            rails = true,          -- 3.9.0: tools and info chips in rails beside the window (Modules\TrackerRails.lua)
            layout = nil,          -- 3.21.0: "menus" (header menus, the default), "rails" or "classic" (Rails:Layout)
            itemBar = true,        -- 3.12.0: quest items in a bar of their own (the tracker free in a fight)
            infoExpanded = false,  -- info bar: the session details folded out
            scale = 1.0,
            alpha = 0.9,
            fontSize = 9,
            showCompleted = true,
            autoTrack = true,
            -- The goal as a card, what follows it, the rest as lines (the journal design's layout,
            -- for the look without a design); off until the player turns it on
            -- The quests the arrow is not on start folded to one line (a click on the chevron opens one)
            foldOthers = true,
            -- 2.33.0: one quest open at a time - a left-click on a quest opens it and folds the
            -- one before (the chevron still opens more by hand)
            accordion = true,
            focusLayout = false,
            focusNext = 2,                   -- how many quests follow the goal as medium rows (0 - 5)
            showQuestLevel = true,
            showQuestZone = true,            -- the quest's zone in grey after its name; the order is not touched (2.69.0)
            showDistance = true,
            collapseCompleted = false,
            -- Questie's: the play button of the addon VoiceOver; fading the rows' buttons; the
            -- armour figure docked beside the tracker (Modules\TrackerExtras.lua)
            voiceOverButton = true,
            focusButton = true,              -- the focus button on a quest's row (2.63.0)
            showRecipes = true,              -- recipes the player follows, in the tracker (2.63.0)
            fadeItemButtons = false,
            fadeFoldButtons = false,
            dockDurability = false,
            groupByZone = false,     -- one header per quest-log zone (current zone first)
            zoneOrder = "auto",      -- 3.29.0: the order of those groups (QM.ZONE_ORDERS)
            -- 3.3.0: dungeon quests grouped as the quest log groups them ("log"), or by
            -- the dungeon their goals are in ("goals", as before)
            dungeonGroups = "log",
            showTurnInNpc = true,    -- "Turn in to: <NPC> (<zone>)" under finished quests
            showRewards = true,      -- the XP and money of each quest under it (2.31.0)
            colorByDifficulty = true,
            titleByDifficulty = true,    -- the quest names in their difficulty's colour too (2.31.0)
            sortBy = "distance",
            sortReverse = false,             -- the order turned round (Questie's "reversed" sorts)
            x = -20,
            y = -200,
            point = "TOPRIGHT",
            width = 250,
            height = 400,
            -- New display options
            displayMode = "dense",           -- "dense" (2.42.0), "normal" (roomy, the default before), "compact" (minimal)
            showProgressBar = true,          -- Show progress bars under objectives
            showProgressText = true,         -- Show progress text (3/8)
            distanceDisplay = "quest",       -- "quest" (only on quest line), "objective" (on objectives too), "none"
            compactNumbers = true,           -- Use shorter number format (1.2k instead of 1234)
            hideDistanceWhenClose = false,   -- Hide distance when < 100 yards
            progressStyle = "colored",       -- "plain", "colored", "icon"
            hideBlizzardTracker = false,     -- Hide the default Blizzard quest tracker
            zoneFilter = false,              -- Only show quests for current zone
            showBorder = true,               -- Show tracker border
            windowStyle = "glass",           -- "glass" or "minimal" (text only)
            fitHeight = false,               -- as tall as the list, up to `height`
            sessionStats = true,             -- the statistics chips and fold-out in the tracker (2.30.0 off, 2.34.0 on again)
            inlineArrow = false,             -- a small navigation arrow in the info bar
            showQuestText = false,           -- the full quest text under the focused quest
            questTextReset = false,          -- 2.31.0 put showQuestText back to off once
            journalFold = false,             -- journal layout: the other quests start folded
            ornaments = true,                -- a design's ornaments over the frame (pumpkin, skull ...)
            categoryIcons = true,            -- the drawing of what a quest is about, before its name
            categoryStyle = "badge",         -- "badge": a symbol on a disc in the kind's colour; "art": the drawings
            stageLayout = true,              -- a design's tabs and footer layout (Modules\TrackerStage.lua)
            stageTab = "guide",              -- ... and the tab it shows: "guide" or "questlog"
            stageSized = false,              -- ... made tall enough once
            questDetailsPage = false,        -- "open in log" opens the quest's own page (Blizzard's way, taints the map)
            hideInPetBattles = true,         -- out of the way in a pet battle (MoP; Questie's hideTrackerInPetBattles)
            wowheadLink = true,              -- the quest menu offers the quest's Wowhead page to copy (Questie)
            openQuestLog = "ctrl",           -- a click on a quest opens its details and map: "off", "ctrl", "alt" or "click"
            strata = "medium",               -- the window's layer: "background", "low", "medium" or "high"
            completePopup = true,            -- the "click to complete" box for quests that complete anywhere
            -- Context rules: hide or shrink the tracker while fighting or in a dungeon
            hideInCombat = false,
            minimizeInCombat = false,
            hideInDungeons = false,
            minimizeInDungeons = false,
        },

        -- Quest icons above mob nameplates
        nameplates = {
            enabled = true,
            -- Offset and size of the icon above the nameplate
            offsetX = 0,
            offsetY = 4,
            scale = 1.0,
            -- Same marker on the target portrait
            showOnTarget = true,
            -- The drawing of what the quest asks (axe, bag...) before the count
            categoryIcons = true,
        },

        -- Player coordinate readout
        coordinates = {
            enabled = false,
            -- Coordinates on the minimap zone text and on the world map
            showOnMinimap = false,
            showOnMap = true,
            precision = 1,
            point = "TOP",
            x = 0,
            y = -220,
        },

        -- Map settings
        -- Services on the world map (Modules\Townsfolk.lua): which kinds show.
        -- An entry left out takes its kind's default (flight masters,
        -- innkeepers, mailboxes, repair and the class trainer on)
        townsfolk = {
            enabled = true,
            minimap = true,     -- the ones close by on the minimap too
            show = {},
        },
        map = {
            enableWorldMap = true,
            enableMinimap = true,
            -- Keep pins for far-away targets stuck to the minimap rim instead of
            -- hiding them. Without this, objectives are only visible once you
            -- are already within the minimap radius, which made it look like
            -- minimap pins were not working at all.
            minimapEdge = true,
            -- Show quest givers (!) on the minimap too, not just on the map
            minimapAvailable = true,
            pinScale = 1.0,
            pinAlpha = 0.9,
            showObjectivePins = true,
            showTurnInPins = true,
            showAvailablePins = true,
            showLockedQuests = false,   -- also the quest givers of quests not yet available (greyed)
            itemStarters = false,       -- 3.29.0: quests only an item starts, where it drops (Modules/ItemStarters.lua)
            hoverHighlight = true,      -- 3.29.0: the marks of the quest under the mouse in the tracker lit
            hideUnexploredGivers = false, -- quest givers in parts of a zone not explored yet left out
            continentIcons = true,      -- zoomed out to a continent: the marks of its zones (Questie's)
            zoneLevels = true,          -- 2.88.0: each zone's level band on a continent map (Modules/ZoneLevels.lua)
            -- Questie's: the group's objectives, quest givers by kind, TomTom
            showPartyObjectives = true, -- open objectives of group members' quests you do not have
            giverDungeon = true,        -- quest givers of dungeon quests
            giverRaid = true,           -- ... raid quests
            giverPvP = true,            -- ... PvP quests
            giverEvent = true,          -- ... world event quests
            giverRepeatable = true,     -- ... daily, weekly and repeatable quests
            tomtom = true,              -- Ctrl-click on a mark / the quest menu: a TomTom waypoint (when TomTom is there)
            phasing = true,             -- MoP: NPCs only in the phase the character sees (Questie's Phasing)
            sodRuneQuests = false,      -- Season of Discovery: the rune quests shown (Questie's showSoDRunes, off)
            markGlow = false,           -- Questie's alwaysGlowMap: a glow in the quest's colour behind objective marks
            markGlowMinimap = false,    -- ... alwaysGlowMinimap
            hideSkipped = true,         -- quests the player hid (the guide's skip list) stay off the map
            showAreaBlobs = true,
            showDangerZones = true,
            rareMarks = true,                -- a silver sparkle on marks of rare creatures (2.61.0)
            focusOnly = true,                -- a focused quest: the others' marks step aside (2.63.0)
            -- Thinning the map out: tracked quests only, objectives within
            -- some yards (0 = all), pins faded where the player stands
            onlyTrackedQuests = false,
            followGameMarkers = true,   -- hand-ins and quest givers go where the game's own markers say
            pinMaxDistance = 0,
            fadeOverPlayer = false,
            fadeDistance = 3,
            maxPinsPerObjective = 5,    -- (only where allSpawnPoints is off)
            allSpawnPoints = true,      -- every place an objective can be done is on the map
            questColors = true,         -- each quest's marks in a colour of their own
            symbolStyle = "medal",      -- the map's symbols: "medal" (round medallions), "wow" (the game's artwork) or "drawn" (flat glyphs)
            markStyle = "auto",         -- 2.94.0: the objective marks as the symbols ("auto") or pfQuest's discs ("disc")
            reveal = "tint",            -- 3.12.0: the areas not explored yet: dimmed ("tint"), as they are ("on"), "off"
            minimapTracking = false,
            -- Patrol path settings
            showPatrolPaths = true,
            patrolPathAlpha = 0.6,
            patrolMinimap = true,       -- the patrols on the minimap too, dotted (Questie's waypointMinimapEnabled)
            patrolHighlight = true,     -- lit while their objective's mark is hovered (Questie's waypointHighlight)
            patrolPathColor = {0.4, 0.7, 1.0},  -- Light blue
        },

        -- Automation settings
        auto = {
            -- Holding this key suppresses auto accept/complete.
            -- "shift", "ctrl", "alt" or "none" to disable the override.
            modifier = "shift",
            acceptQuests = true,
            acceptTrivial = false,  -- grey quests too (Questie: off as well)
            completeQuests = true,
            markBestReward = true,  -- the reward with the highest vendor price gets a coin
            shareQuests = false,
            -- Questie's autoAccept.abandonBreadcrumbFollowup: the quest taken without its breadcrumb
            -- is abandoned again at once
            abandonBreadcrumbFollowup = false,
            -- Questie's rejectSharedInBattleground: quests other players share in a battleground are declined
            rejectSharedInBattleground = false,
            waypoint = true,
            advanceWaypoint = true,
            prioritizeTurnIn = false,
            corpseWaypoint = true,  -- Auto-set waypoint to corpse on death

            -- NPC automation (Modules/NPCAutomation.lua). All off: an update
            -- must not start spending a player's gold on its own.
            sellJunk = false,
            -- 2.82.0: quest items kept safe - a question, never a purchase by itself (QuestItemGuard.lua)
            questItemGuard = true,
            questItemMarks = true,  -- 2.86.0: a quest sign on bag slots a quest still needs (QuestBagMarks.lua)
            repair = false,
            skipGossip = false,
            trainAll = false,
            routeSteps = false,     -- bind/fly/train when the route step asks
        },

        -- Quest statistics settings
        statistics = {
            enabled = true,
            trackCompletionTimes = true,
            trackXPGained = true,
        },

        -- The all-in-one window: journal, statistics, achievements (Modules\Hub.lua)
        hub = {
            enabled = true,     -- off: the journal opens its own window, as before
        },
        -- 3.4.0: the diary (Modules\Diary.lua) - what happens to the character, day by day
        diary = {
            enabled = true,
            whispers = true,    -- who was whispered with, and how often (never what was said)
            loot = true,        -- rare and better, the first item of each quality, a group member's epic
            seen = true,        -- 3.10.0: players seen nearby (Modules\DiaryRecords.lua)
            reunions = true,    -- 3.11.0: a line when someone grouped with before, or marked, is near again
            story = true,       -- 3.14.0: the days told as a story, with the way on the map (Modules\DiaryStory.lua)
            moments = true,     -- 3.16.0: ... every talk, fight and find in it, told in sentences (Modules\DiaryMoments.lua)
        },

        -- QuestMaster's achievements (Modules\Achievements.lua)
        achievements = {
            enabled = true,     -- counted after login, a hand-in, a new level
            announce = true,    -- a chat line and a sound for each new one
        },

        -- Quest filtering
        filter = {
            showDungeon = true,
            showRaid = true,
            showGroup = true,
            showPvP = true,
            -- Quests the game paints grey for the player's level. (The old
            -- showLowLevel switch was on the settings page and nothing read it:
            -- this one is read, and on, so no quest vanishes from the tracker.)
            showGray = true,
            -- Which available quests the map and the guide offer: "auto"
            -- (those the game still pays experience for), "all" (every low
            -- level one), "offset" (levelOffset below the player) or "range"
            -- (from levelMin to levelMax)
            levelStyle = "auto",
            levelOffset = 7,
            levelMin = 1,
            levelMax = 90,
        },

        -- Tooltip settings
        tooltips = {
            enabled = true,
            showObjectives = true,   -- the objective line under each quest
            showGivers = true,       -- quests an NPC offers, and the ones it takes back
            foreverMark = true,      -- 2.87.0: WoW Forever's own quests marked (Modules/ForeverMark.lua)
            partyProgress = true,    -- group members' progress under a quest of ours (2.67.0)
            replaceGameRows = true,  -- the game's own quest rows (MoP, Forever) left out where ours say the same
            giverXp = true,          -- the experience a quest gives, on a quest giver's mark
            giverBreadcrumbs = true, -- Shift on a quest giver's mark: the breadcrumbs leading to it (Questie)
            questLinks = true,       -- a quest link clicked in the chat: what QuestMaster knows of it (Questie)
            questFrameIcons = false, -- the quests in an NPC's window by kind (Questie's enableQuestFrameIcons)
            xpAtMaxLevel = false,    -- ... also at the highest level (the experience it would give)
            buffBonus = true,        -- experience and reputation with bonus buffs counted (Questie)
            showQuestIds = false,    -- IDs after names, as Questie can (for reports)
            showNpcIds = false,
            showItemIds = false,
            showObjectIds = false,
            showSpellIds = false,    -- spell IDs too (Questie's enableTooltipsSpellID)
        },

        -- Performance settings
        performance = {
            updateInterval = 1.0,
            updateThrottle = 0.25,  -- Minimum seconds between full updates
            lazyMapUpdates = false,
        },

        -- Advanced settings
        advanced = {
            maxNoteLength = 200,  -- Maximum characters for quest notes
        },

        -- Colors
        colors = {
            questTitle = {1, 0.82, 0, 1},
            objectiveIncomplete = {1, 1, 1, 1},
            objectiveComplete = {0, 1, 0, 1},
            objectiveFailed = {1, 0, 0, 1},
            distance = {1, 0.82, 0, 1},
            arrowArrived = {0, 1, 0, 1},
        },
    },
    char = {
        -- How far this character got in each route, filed by route and by the
        -- package's content version (see Modules\Routes\Progress.lua). Kept
        -- apart from the route library on purpose: content is account-wide,
        -- progress is not, and a package being updated or removed must not
        -- touch where anybody stands.
        routeProgress = {version = 1, routes = {}},
        -- How this character is played, for route steps that depend on it
        -- (the "playstyle" condition). Hardcore "auto" asks the client.
        playstyle = {group = true, hardcore = "auto", selfFound = false},
        trackedQuests = {},
        -- Quest Timer data (per quest)
        questStartTimes = {},
        -- Quest History data
        questHistory = {},
        -- XP Tracking data
        xpData = {
            sessionStart = 0,
            sessionStartXP = 0,
            questsCompleted = 0,
            xpGained = 0,
        },
        -- Quest Statistics data
        questStats = {
            totalCompleted = 0,
            totalAbandoned = 0,
            totalXPFromQuests = 0,
            questTimes = {},           -- {questId = completionTimeSeconds, ...}
            fastestQuests = {},        -- Top 5 fastest quests
            slowestQuests = {},        -- Top 5 slowest quests
            questsPerZone = {},        -- {zoneName = count, ...}
            questsPerHour = {},        -- Hourly breakdown
            levelingTimes = {},        -- Time spent per level
            sessionStats = {
                started = 0,
                completed = 0,
                xpGained = 0,
                timeStarted = 0,
            },
        },
        -- Zone Progress data
        completedQuestsByZone = {},
        -- Quest Notes (user-added notes per quest)
        questNotes = {},
        -- Quest Best Times
        questBestTimes = {},
        -- Saved waypoint for persistence across sessions
        savedWaypoint = nil,
    },
}

-- Current state
QM.currentWaypoint = nil
QM.activeQuests = {}
QM.questObjectives = {}
QM.trackedQuestIds = {}

-- Level tracking state
QM.levelStartTime = nil
QM.lastLevel = nil

-- XP/Hour Tracker state
QM.sessionXPStart = 0
QM.sessionStartTime = 0
QM.lastXPUpdate = 0
QM.xpPerHour = 0

-- Quest Timer state (runtime cache)
QM.questStartTimes = {}

-- Update throttling (prevents excessive updates)
local pendingUpdate = false
local lastFullUpdate = 0

-- Dirty flags for selective updates
local dirtyFlags = {
    quests = false,
    tracker = false,
    map = false,
    arrow = false,
}

-- The quest log events fire many times a second in places (looting, combat,
-- a group nearby). Each could start a full round - scan, tracker, map, arrow -
-- so there is a floor under the setting (report: 56% CPU).
local MIN_THROTTLE = 0.25
local function GetUpdateThrottle()
    local setting = QM.db and QM.db.profile.performance.updateThrottle
    return math.max(MIN_THROTTLE, tonumber(setting) or MIN_THROTTLE)
end

-- A part flagged with this runs only when the scan found the quest log
-- changed: a quest log event that changed nothing costs a scan, no more.
local IF_CHANGED = "ifChanged"
QM.IF_CHANGED = IF_CHANGED

-- What each part has cost since login (/qm perf). debugprofilestop is the
-- game's millisecond clock; without it only the runs are counted.
QM.perf = {parts = {}, scans = 0, unchanged = 0}

-- Perform updates based on dirty flags
-- Each part runs on its own. An error in one used to stop every part after
-- it: a tracker error (a quest item button on WoW Forever) left the guide
-- counting nothing, the map pins stale and the arrow pointing at the old
-- target. The error still reaches BugSack - once per part, not as silence.
local function Record(name, started)
    local perf = QM.perf
    perf.since = perf.since or GetTime()
    local part = perf.parts[name] or {runs = 0, ms = 0}
    perf.parts[name] = part
    part.runs = part.runs + 1
    if started then part.ms = part.ms + (debugprofilestop() - started) end
end

-- Time a function under a name for /qm perf; its errors go on as before
function QM:Measured(name, fn, ...)
    local started = debugprofilestop and debugprofilestop()
    local a, b, c = fn(...)
    Record(name, started)
    return a, b, c
end

-- The parts that run on their own - by timer, every frame, after a scan -
-- each timed under its name. Wrapped once the modules are loaded; a method
-- that is not there is left out.
QM.MEASURED = {
    {"Guide", "Rebuild", "guide"},
    {"Guide", "OnQuestLogChanged", "guidestep"},
    {"RoutesEngine", "OnQuestLogChanged", "route"},
    {"Discovery", "ScanQuestLog", "discovery"},
    {"QM", "RebuildNameplateLookup", "nameplates"},
    {"QM", "UpdateQuestDistances", "distances"},
    {"QM", "AutoSelectBestWaypoint", "arrowsearch"},
    {"WorldMarker", "UpdateMarker", "marker"},
    {"Townsfolk", "UpdateMinimap", "services"},
}
function QM:MeasureParts()
    if self.partsMeasured or not debugprofilestop then return end
    self.partsMeasured = true
    local owners = {QM = QM, Guide = QM.Guide, Discovery = QM.Discovery, WorldMarker = QM.WorldMarker,
        Townsfolk = QM.Townsfolk, RoutesEngine = QM.Routes and QM.Routes.Engine}
    for _, entry in ipairs(QM.MEASURED) do
        local owner, method, name = owners[entry[1]], entry[2], entry[3]
        local original = owner and owner[method]
        if type(original) == "function" then
            owner[method] = function(...) return QM:Measured(name, original, ...) end
        end
    end
end

-- 2.73.0: caught through xpcall, so "Report a problem" also has where the error
-- happened (QM.TraceError, Modules\Support.lua). One runner per method, made once.
local function Caught(err)
    if QM.TraceError then return QM.TraceError(err) end
    if QM.NoteError then QM:NoteError(err) end
    return err
end
QM.CaughtError = Caught
local runners = setmetatable({}, {__mode = "k"})

local function RunPart(method, name)
    local started = debugprofilestop and debugprofilestop()
    local run = runners[method]
    if not run then
        run = function() return method(QM) end
        runners[method] = run
    end
    local ok, err = xpcall(run, Caught)
    if name then Record(name, started) end
    if not ok then
        local handler = geterrorhandler and geterrorhandler()
        if handler then handler(err) end
    end
end

local function DoUpdates(all)
    local changed = true
    if all or dirtyFlags.quests then
        dirtyFlags.quests = false
        RunPart(QM.UpdateAllQuests, "quests")
        changed = QM.questLogChanged ~= false
    end
    local function Due(flag) return all or flag == true or (flag == IF_CHANGED and changed) end
    local tracker, map, arrow = Due(dirtyFlags.tracker), Due(dirtyFlags.map), Due(dirtyFlags.arrow)
    dirtyFlags.tracker, dirtyFlags.map, dirtyFlags.arrow = false, false, false
    if tracker then RunPart(QM.UpdateTracker, "tracker") end
    if map then RunPart(QM.UpdateMapPins, "map") end
    if arrow then RunPart(QM.UpdateArrowTarget, "arrow") end
end
QM.DoUpdates = DoUpdates

-- Consolidated update function with throttling
-- flags: optional table {quests=bool, tracker=bool, map=bool, arrow=bool}
-- If no flags provided, updates everything
local function ScheduleUpdate(flags)
    -- Set dirty flags
    if flags then
        for k, v in pairs(flags) do
            -- "always" wins over "only if the quest log changed"
            if v == true then
                dirtyFlags[k] = true
            elseif v and not dirtyFlags[k] then
                dirtyFlags[k] = v
            end
        end
    else
        -- No flags = update all
        dirtyFlags.quests = true
        dirtyFlags.tracker = true
        dirtyFlags.map = true
        dirtyFlags.arrow = true
    end

    if pendingUpdate then return end
    local now = GetTime()
    local throttle = GetUpdateThrottle()
    if now - lastFullUpdate < throttle then
        pendingUpdate = true
        -- Only for what is left of the interval: a quest event 0.1 s after
        -- the last round waited a whole new one, 0.35 s in all
        C_Timer.After(math.max(0.01, throttle - (now - lastFullUpdate)), function()
            pendingUpdate = false
            lastFullUpdate = GetTime()
            DoUpdates(false)
        end)
    else
        lastFullUpdate = now
        DoUpdates(false)
    end
end

-- 2.72.0 (minimalmilktea: "the game's tracker says 4/6 Windsong Crawler Meat, QuestMaster 2/6";
-- a reload put it right): one scan more, a moment after a quest event. Two ways the count was
-- left behind: the modern engine fires its event before the new numbers can be read, and an
-- event that came within the scan's own header changes (QM.OWN_LOG_CHANGE) was taken for one
-- of those and dropped - a quest item looted in that moment was never counted until the next
-- event. The second look runs once per burst, at once and not throttled; what its own header
-- changes cause starts no other (no loop), and a log that did not change costs a signature.
QM.FOLLOW_UP_DELAY = 0.6
function QM:FollowUpScan()
    if self._followUpPending then return end
    local now = GetTime()
    if self._followUpAt and now - self._followUpAt < self.FOLLOW_UP_DELAY then return end
    if not (C_Timer and C_Timer.After) then return end
    self._followUpPending = true
    C_Timer.After(self.FOLLOW_UP_DELAY, function()
        QM._followUpPending = false
        QM._followUpAt = GetTime()
        dirtyFlags.quests = true
        if not dirtyFlags.tracker then dirtyFlags.tracker = IF_CHANGED end
        if not dirtyFlags.arrow then dirtyFlags.arrow = IF_CHANGED end
        DoUpdates(false)
    end)
end
QM.ScheduleUpdate = ScheduleUpdate

-- 2.69.0: the profile a NEW installation starts with - only the settings that differ from
-- the defaults above. It is written once into a database that did not exist (OnInitialize),
-- never into one that does: the defaults above reach every player whose settings were never
-- touched (AceDB does not save a value equal to its default), so a changed default would
-- change what an existing player's addon does; this changes nothing for them.
-- It is the author's own export (2026-11-05, renewed 2026-11-06 with 2.72.0), less what is state and not a setting (the
-- statistics counters, voice.told, the level-up block of a game build). The author chose to
-- keep in it what other people or items feel: the chat announcements, selling junk, the
-- quest's own page from the tracker (the default's comment: it taints the map) and the
-- tracker's size (it follows one screen).
local STARTER_PROFILE = {
    announce = {
        accept = true, abandon = true, itemStarts = true, progress = true, levelUpChat = true,
        progressGroup = true,   -- 2.81.0: each objective reached, to the group
        levelUpTargets = {EMOTE = true, GROUP = true, GUILD = false},
    },
    -- 2.80.1: the author's export of 2026-11-14 - the marker on QuestMaster's own point, not the
    -- game's quest navigation; each quest's marks in its own colour again (the default);
    -- the compact tracker. The level-up line stays "auto" (asked: alone no "not sent" line).
    arrow = {distanceUnit = "meters", scale = 1.4, blizzardQuestNav = false},
    auto = {sellJunk = true},
    coordinates = {enabled = true, showOnMinimap = true},
    guide = {enabled = true},
    -- 2.94.0: no symbolStyle "wow" any more - the default's medallions instead of the game's own look:
    -- a player who had reset found the game's "!" and "?" and the plain marks hard to see (Squape)
    map = {markGlow = true, markGlowMinimap = true},
    reputation = {enabled = true, showInTracker = true},
    -- bonusReset and questTextReset: the one-time resets of 2.33.0 and 2.31.0 are done, so
    -- they leave the two settings here alone
    restedXP = {bonusReset = true, showBonus = true},
    tracker = {
        fontSize = 13, questTextReset = true, questDetailsPage = true,
        width = 409.1665039, height = 667.3334351,
        -- 2.72.0: every quest open, grouped by zone (sorted by distance the group with the
        -- nearest quest is on top since 2.69.0), the armour figure docked, the game's tracker hidden
        accordion = false, foldOthers = false, groupByZone = true, dockDurability = true,
        hideBlizzardTracker = true,
        displayMode = "compact",
    },
    -- the quests read aloud, as chosen (Voice:Enabled: on until chosen otherwise; chosen = the hint
    -- that asks is not needed)
    voice = {enabled = true, chosen = true},
}
QM.STARTER_PROFILE = STARTER_PROFILE

local function MergeInto(node, from)
    for key, value in pairs(from) do
        if type(value) == "table" then
            if type(node[key]) ~= "table" then node[key] = {} end
            MergeInto(node[key], value)
        else
            node[key] = value
        end
    end
end

-- Write the starting profile into a profile table. Returns the table.
function QM.ApplyStarterProfile(profile)
    if type(profile) == "table" then MergeInto(profile, STARTER_PROFILE) end
    return profile
end

-- 2.76.0: "Reset all settings" (Settings > General, Quick Actions; Settings > Advanced): every
-- setting back to what QuestMaster recommends - the defaults with the starting profile over
-- them, as a new installation gets it. Before, the reset gave the bare defaults. Window
-- positions are settings too and go back. Kept, as they are not settings: the interface
-- language, what the game refused of the level-up lines in this build, the voice hint
-- already given, the route in progress. Quests, statistics, history and achievements are
-- in the character's record, not in the profile: untouched.
QM.RESET_KEEP = {
    "language", "voice.told", "announce.levelUpBlocked",
    "routes.activePackageId", "routes.activeRouteId",
}
local function PathGet(t, path)
    for part in path:gmatch("[^%.]+") do
        if type(t) ~= "table" then return nil end
        t = t[part]
    end
    return t
end
local function PathSet(t, path, value)
    local parts = {}
    for part in path:gmatch("[^%.]+") do parts[#parts + 1] = part end
    for i = 1, #parts - 1 do
        if type(t[parts[i]]) ~= "table" then t[parts[i]] = {} end
        t = t[parts[i]]
    end
    t[parts[#parts]] = value
end
function QM:ResetToStarterSettings()
    local db = self.db
    if not (db and db.ResetProfile and type(db.profile) == "table") then return false end
    local kept = {}
    for _, path in ipairs(QM.RESET_KEEP) do kept[path] = PathGet(db.profile, path) end
    db:ResetProfile()
    QM.ApplyStarterProfile(db.profile)
    for path, value in pairs(kept) do
        if value ~= nil then PathSet(db.profile, path, value) end
    end
    return true
end

-- Version info (compatible with all WoW versions)
local function GetAddonVersion()
    -- Try C_AddOns API first (Retail/modern Classic)
    if C_AddOns and C_AddOns.GetAddOnMetadata then
        return C_AddOns.GetAddOnMetadata(addonName, "Version")
    -- Try legacy GetAddOnMetadata (older clients)
    elseif GetAddOnMetadata then
        return GetAddOnMetadata(addonName, "Version")
    end
    return "1.0.0"
end
QM.version = GetAddonVersion()

-- ============================================================================
-- Addon Initialization
-- ============================================================================

-- Opt all existing profiles into the Astral beta before building any frames.
-- A single account flag lets later skin choices and profile imports survive reloads.
function QM.ApplyAstralBeta(db, version)
    if not (version or ""):match("^3%.31%.0%-beta%.%d+$") then return end
    if not db.global or db.global.astralBetaApplied then return end
    for _, profile in pairs(db.profiles) do
        if type(profile) == "table" then
            profile.skin = "astral"
            profile.design = "none" -- illustrated designs override the base skin
        end
    end
    db.global.astralBetaApplied = true
end

function addon:OnInitialize()
    -- Before the database exists: has this account ever saved anything of ours? The saved
    -- variable is nil until the first logout, and AceDB makes it below.
    local freshInstall = rawget(_G, "QuestMasterSavedDB") == nil

    -- Initialize database (use QuestMasterSavedDB to avoid conflict with internal DB)
    local success, err = pcall(function()
        self.db = AceDB:New("QuestMasterSavedDB", defaults, true)
    end)

    if not success then
        print(string.format("|cFFFF0000QuestMaster:|r %s %s", L["MSG_DB_FAIL"], tostring(err)))
        -- Create fallback database
        self.db = {profile = defaults.profile}
    end

    QM.db = self.db
    -- The defaults, for "Reset this tab" (Modules\Options.lua)
    QM.DEFAULTS = defaults

    -- 2.69.0: a NEW installation starts with the starting profile (see STARTER_PROFILE)
    if freshInstall and self.db.global and self.db.profile and not self.db.global.starterProfile then
        QM.ApplyStarterProfile(self.db.profile)
        self.db.global.starterProfile = true
    end

    QM.ApplyAstralBeta(self.db, QM.version)

    -- "Enable QuestMaster" is no longer a setting (the game's addon list
    -- switches an addon off). Whoever had switched it off would otherwise
    -- keep a silent addon with no way back.
    if self.db.profile then self.db.profile.enabled = true end

    -- Initialize character database (before the language is applied: the
    -- language is mirrored in here, see below)
    if not QuestMasterCharDB then
        QuestMasterCharDB = {}
    end
    QM.charDB = QuestMasterCharDB

    -- Apply the saved interface language now that settings are available.
    -- Locales/LocaleApply.lua applied the shipping language at load time, so
    -- this is where a choice the player made takes over.
    --
    -- The choice is written to two independent places: the AceDB profile
    -- (account-wide) and the per-character saved variable. Both were verified
    -- to persist on their own, yet the setting was still lost across a reload
    -- in the field, so they are cross-checked here. If the profile came back
    -- holding nothing but the shipping default while the character file still
    -- remembers a choice, the profile is the one that lost it - the choice is
    -- restored and repaired rather than silently reverting the player's UI.
    -- Which language to use, in order of trust:
    --   1. UserConfig.lua       pinned by hand, so it is meant to win
    --   2. the client store     a CVar in Config.wtf - the only store that
    --                           survives on a client that does not read its
    --                           saved variables back
    --   3. the saved profile    the normal place, on a client that works
    --   4. this character's own file, if the profile came back empty
    if QM.ApplyLocale and QM.db and QM.db.profile then
        local language = QM.db.profile.language
        local remembered = QM.charDB.language

        if remembered and remembered ~= language and language == defaults.profile.language then
            QM.db.profile.language = remembered
            language = remembered
            QM.languageRecovered = true
        end

        local stored = QM.Store and QM.Store:GetLanguage()
        if stored and stored ~= language then
            -- Written together with the profile, so if they disagree the
            -- profile is the one that lost the value.
            language = stored
            QM.db.profile.language = stored
            QM.languageFromStore = true
        end

        local forced = QM.userConfig and QM.userConfig.language
        if forced then
            language = forced
            QM.languageForced = true
        end

        QM:ApplyLocale(language)
    end

    -- Debug: confirm database loaded
    if QM.db and QM.db.profile then
        -- print("|cFF00FF00QuestMaster:|r Database initialized successfully")
    else
        print("|cFFFF0000QuestMaster:|r " .. L["MSG_DB_WARNING"])
    end

    -- Register callbacks for profile changes (only if AceDB loaded correctly)
    if self.db.RegisterCallback then
        self.db.RegisterCallback(self, "OnProfileChanged", "RefreshConfig")
        self.db.RegisterCallback(self, "OnProfileCopied", "RefreshConfig")
        self.db.RegisterCallback(self, "OnProfileReset", "RefreshConfig")
    end

    -- Initialize modules with error protection
    local function SafeInit(name, func)
        local ok, initErr = pcall(func)
        if not ok then
            print(string.format("|cFFFF0000QuestMaster:|r " .. L["MSG_INIT_FAIL"], name, tostring(initErr)))
        end
    end

    -- Skin must be applied before any frame is built: the modules read their
    -- palette tables while creating backdrops.
    if QM.ApplySkin then QM:ApplySkin(QM.db.profile.skin) end

    SafeInit("Database", function() QM:InitializeDatabase() end)
    -- Names in the client's language (Modules\DataLocale.lua, the language pack)
    SafeInit("DataLocale", function() if QM.InitializeDataLocale then QM:InitializeDataLocale() end end)
    SafeInit("Arrow", function() QM:InitializeArrow() end)
    SafeInit("Tracker", function() QM:InitializeTracker() end)
    -- Questie's: the NPC window's symbols, the tracker's extras (VoiceOver, fading, the armour figure)
    SafeInit("QuestgiverIcons", function() if QM.QuestgiverIcons then QM.QuestgiverIcons:Initialize() end end)
    SafeInit("TrackerExtras", function() if QM.TrackerExtras then QM.TrackerExtras:Initialize(QM.TrackerFrame) end end)
    SafeInit("MapPins", function() QM:InitializeMapPins() end)
    SafeInit("Townsfolk", function() QM:InitializeTownsfolk() end)
    SafeInit("QuestPopup", function() if QM.InitializeQuestPopup then QM:InitializeQuestPopup() end end)
    SafeInit("Events", function() QM:InitializeEvents() end)
    SafeInit("Journal", function() QM:InitializeJournal() end)
    SafeInit("MinimapButton", function() QM:InitializeMinimapButton() end)
    SafeInit("Nameplates", function() QM:InitializeNameplates() end)
    SafeInit("Coordinates", function() QM:InitializeCoordinates() end)
    SafeInit("Options", function() QM:InitializeOptions() end)
    SafeInit("Guide", function() QM:InitializeGuide() end)
    SafeInit("Discovery", function() QM:InitializeDiscovery() end)
    SafeInit("Routes", function() QM:InitializeRoutes() end)
    SafeInit("NPCAutomation", function() QM:InitializeNPCAutomation() end)
    SafeInit("LevelSplits", function() QM:InitializeLevelSplits() end)
    SafeInit("RunReport", function() QM:InitializeRunReport() end)
    SafeInit("Mentor", function() QM:InitializeMentor() end)
    SafeInit("Gear", function() QM:InitializeGear() end)
    SafeInit("Targeting", function() QM:InitializeTargeting() end)
    SafeInit("FlightTimes", function() QM:InitializeFlightTimes() end)
    SafeInit("Voice", function() QM.Voice:Initialize() end)
    SafeInit("WorldMarker", function() QM:InitializeWorldMarker() end)
    -- The colour theme, once every window exists to take it. It used to be
    -- applied only when chosen in the settings: after a reload everything
    -- was gold again.
    SafeInit("Theme", function()
        if QM.ApplyTheme then QM:ApplyTheme(QM.db.profile.theme or "gold") end
    end)
    -- The chosen design (Modules\Design.lua); nothing happens without one
    SafeInit("Design", function()
        if QM.InitializeDesign then QM:InitializeDesign() end
    end)
    -- The first-run tour, once per account (a moment after login)
    SafeInit("Onboarding", function()
        if QM.InitializeOnboarding then QM:InitializeOnboarding() end
    end)
    -- The most valuable quest reward, marked on the game's quest window
    SafeInit("RewardHint", function()
        if QM.InitializeRewardHint then QM:InitializeRewardHint() end
    end)
    -- The community box at the start of the game: waits for the tour
    SafeInit("Community", function()
        if QM.InitializeCommunity then QM:InitializeCommunity() end
    end)

    -- Register slash commands
    self:RegisterChatCommand("qm", "SlashCommand")
    self:RegisterChatCommand("questmaster", "SlashCommand")
end

-- Every module contributes one function the rest of the addon calls. If a file
-- did not load - a half-finished copy, a failed upload, an edit saved while the
-- folder was being copied - Lua reports it once, at load, and then the addon
-- dies of a hundred "attempt to call a nil value" further down, none of which
-- name the file that is actually missing. This says it plainly instead.
local REQUIRED_MODULES = {
    {name = "Database\\DatabaseLoader.lua", check = function() return QM.DB and QM.DB.GetQuest end},
    {name = "Database\\ZoneData.lua",       check = function() return QM.DB and type(QM.DB.areaIdToUiMapId) == "table" and next(QM.DB.areaIdToUiMapId) end},
    {name = "Compat.lua",                   check = function() return QM.QL and QM.QL.GetNumQuestLogEntries end},
    {name = "Locales\\Locale.lua",          check = function() return QM.ApplyLocale end},
    {name = "Modules\\MapPins.lua",         check = function() return QM.UpdateMapPins end},
    {name = "Modules\\Townsfolk.lua",       check = function() return QM.InitializeTownsfolk end},
    {name = "Modules\\QuestPopup.lua",      check = function() return QM.InitializeQuestPopup end},
    {name = "Modules\\QuestTooltips.lua",   check = function() return QM.InitializeQuestTooltips end},
    {name = "Modules\\Events.lua",          check = function() return QM.IsQuestHidden end},
    {name = "Modules\\Journal.lua",         check = function() return QM.InitializeJournal end},
    {name = "Modules\\QuestTracker.lua",    check = function() return QM.UpdateTracker end},
    {name = "Modules\\Arrow.lua",           check = function() return QM.InitializeArrow end},
    {name = "Modules\\Options.lua",         check = function() return QM.ToggleSettings end},
    {name = "Modules\\Guide.lua",           check = function() return QM.Guide and QM.Guide.Rebuild end},
    {name = "Modules\\Discovery.lua",       check = function() return QM.Discovery and QM.Discovery.NoteAccepted end},
    {name = "Modules\\NPCAutomation.lua",   check = function() return QM.InitializeNPCAutomation end},
    {name = "Modules\\LevelSplits.lua",     check = function() return QM.InitializeLevelSplits end},
    {name = "Modules\\RunReport.lua",       check = function() return QM.InitializeRunReport end},
    {name = "Modules\\Mentor.lua",          check = function() return QM.InitializeMentor end},
    {name = "Modules\\Gear.lua",            check = function() return QM.InitializeGear end},
    {name = "Modules\\LevelAnnounce.lua",   check = function() return QM.LevelAnnounce and QM.LevelAnnounce.OnLevelUp end},
    {name = "Modules\\Targeting.lua",       check = function() return QM.InitializeTargeting end},
    {name = "Modules\\FlightTimes.lua",     check = function() return QM.InitializeFlightTimes end},
    {name = "Modules\\Voice.lua",           check = function() return QM.Voice and QM.Voice.Initialize end},
    {name = "Modules\\WorldMarker.lua",     check = function() return QM.InitializeWorldMarker end},
    {name = "Modules\\Onboarding.lua",      check = function() return QM.InitializeOnboarding end},
    {name = "Modules\\Community.lua",       check = function() return QM.InitializeCommunity end},
    {name = "Modules\\RewardHint.lua",      check = function() return QM.InitializeRewardHint end},
    {name = "Modules\\Routes\\Schema.lua",  check = function() return QM.Routes and QM.Routes.Schema and QM.Routes.Schema.ValidatePackage end},
    {name = "Modules\\Routes\\Codec.lua",   check = function() return QM.Routes and QM.Routes.Codec and QM.Routes.Codec.Decode end},
    {name = "Modules\\Routes\\Library.lua", check = function() return QM.Routes and QM.Routes.Library and QM.Routes.Library.Import end},
    {name = "Modules\\Routes\\Progress.lua",check = function() return QM.Routes and QM.Routes.Progress and QM.Routes.Progress.Summary end},
    {name = "Modules\\Routes\\Engine.lua",  check = function() return QM.Routes and QM.Routes.Engine and QM.Routes.Engine.Start end},
    {name = "Modules\\Routes\\Tracker.lua", check = function() return QM.Routes and QM.Routes.Tracker and QM.Routes.Tracker.Render end},
    {name = "Modules\\Routes\\Preview.lua", check = function() return QM.Routes and QM.Routes.Preview and QM.Routes.Preview.Start end},
    {name = "Modules\\Routes\\Transfer.lua",check = function() return QM.Routes and QM.Routes.Transfer and QM.Routes.Transfer.Inspect end},
    {name = "Modules\\Routes\\Editor.lua",  check = function() return QM.Routes and QM.Routes.Editor and QM.Routes.Editor.AddStep end},
    {name = "Modules\\Routes\\Studio.lua",  check = function() return QM.Routes and QM.Routes.Studio and QM.Routes.Studio.Show end},
    {name = "Modules\\Routes\\Options.lua", check = function() return QM.CreateRoutesTab end},
}

function QM:CheckModulesLoaded()
    local missing = {}
    for _, module in ipairs(REQUIRED_MODULES) do
        local ok, present = pcall(module.check)
        if not ok or not present then
            missing[#missing + 1] = module.name
        end
    end

    if #missing == 0 then return true end

    print("|cFFFF4444QuestMaster:|r " .. #missing .. " file(s) did not load. The install is incomplete:")
    for _, name in ipairs(missing) do
        print("  |cFFFF4444" .. name .. "|r")
    end
    print("|cFFFF4444QuestMaster:|r Copy the addon folder again (a file may have been")
    print("|cFFFF4444QuestMaster:|r copied while it was still being written), then /reload.")
    return false
end

-- Register an event only if this client knows it. An unknown event is an
-- error at registration on the modern engine, and inside OnEnable that error
-- would stop every registration after it - quest progress, level-ups, the
-- lot - with one message in BugSack that names none of them. The same check
-- other levelling addons make before registering UNIT_QUEST_LOG_CHANGED.
QM.unregisteredEvents = {}
local function SafeRegisterEvent(target, event)
    if C_EventUtils and C_EventUtils.IsEventValid then
        local okValid, valid = pcall(C_EventUtils.IsEventValid, event)
        if okValid and valid == false then
            QM.unregisteredEvents[#QM.unregisteredEvents + 1] = event
            return false
        end
    end
    local ok = pcall(target.RegisterEvent, target, event)
    if not ok then
        QM.unregisteredEvents[#QM.unregisteredEvents + 1] = event
    end
    return ok
end

function addon:OnEnable()
    -- A marker the player cleared stays cleared over a login (before any
    -- event can choose a target again)
    if self.db and self.db.char and self.db.char.markerCleared then
        QM.waypointCleared = true
    end
    -- Say so once, clearly, before anything starts calling into the gaps
    QM:CheckModulesLoaded()
    -- What each part costs, for /qm perf
    QM:MeasureParts()
    -- /way, TomTom's way, while nothing else has it (2.73.0, Modules\Coordinates.lua)
    if QM.ClaimWaySlash then pcall(QM.ClaimWaySlash, QM) end
    -- Options > AddOns > QuestMaster: a button that opens the settings (Modules\Options.lua)
    if QM.RegisterBlizzardOptionsEntry then pcall(QM.RegisterBlizzardOptionsEntry, QM) end

    -- Register events
    SafeRegisterEvent(self, "QUEST_ACCEPTED")
    SafeRegisterEvent(self, "QUEST_REMOVED")
    SafeRegisterEvent(self, "QUEST_LOG_UPDATE")
    SafeRegisterEvent(self, "QUEST_WATCH_UPDATE")
    SafeRegisterEvent(self, "QUEST_TURNED_IN")
    SafeRegisterEvent(self, "UNIT_QUEST_LOG_CHANGED")
    SafeRegisterEvent(self, "ZONE_CHANGED_NEW_AREA")
    SafeRegisterEvent(self, "ZONE_CHANGED")
    SafeRegisterEvent(self, "PLAYER_ENTERING_WORLD")

    -- The scan that waited for the quest log to close
    for _, name in ipairs(QM.QUEST_LOG_FRAMES) do
        local frame = _G[name]
        if type(frame) == "table" and frame.HookScript then
            pcall(frame.HookScript, frame, "OnHide", function()
                if QM._scanAfterLogCloses and not QM:QuestLogOnScreen() then
                    QM._scanAfterLogCloses = false
                    ScheduleUpdate({quests = true, tracker = true, arrow = true})
                end
            end)
        end
    end

    -- Register automation events
    SafeRegisterEvent(self, "QUEST_DETAIL")
    SafeRegisterEvent(self, "QUEST_PROGRESS")
    SafeRegisterEvent(self, "QUEST_COMPLETE")
    SafeRegisterEvent(self, "GOSSIP_SHOW")
    SafeRegisterEvent(self, "QUEST_GREETING")
    SafeRegisterEvent(self, "GOSSIP_CLOSED")
    SafeRegisterEvent(self, "QUEST_FINISHED")
    -- the music a line turned down, back before the game saves its settings
    SafeRegisterEvent(self, "PLAYER_LOGOUT")

    -- Register level up event for tracking
    SafeRegisterEvent(self, "PLAYER_LEVEL_UP")

    -- Register XP tracking event
    SafeRegisterEvent(self, "PLAYER_XP_UPDATE")

    -- Register death/corpse events for corpse waypoint
    SafeRegisterEvent(self, "PLAYER_DEAD")
    SafeRegisterEvent(self, "PLAYER_ALIVE")
    SafeRegisterEvent(self, "PLAYER_UNGHOST")

    -- Register combat end event to apply deferred Blizzard tracker visibility
    SafeRegisterEvent(self, "PLAYER_REGEN_ENABLED")
    SafeRegisterEvent(self, "PLAYER_REGEN_DISABLED")
    -- Pet battles (MoP): the tracker steps aside (Settings > Tracker)
    SafeRegisterEvent(self, "PET_BATTLE_OPENING_START")
    SafeRegisterEvent(self, "PET_BATTLE_CLOSE")

    -- Register party sync events
    SafeRegisterEvent(self, "CHAT_MSG_ADDON")
    SafeRegisterEvent(self, "GROUP_ROSTER_UPDATE")

    -- Initialize Party Quest Sync
    QM:InitializePartySync()

    -- A newer version out? (Modules\VersionCheck.lua)
    if QM.VersionCheck then QM.VersionCheck:Initialize() end

    -- Register tooltip hook
    QM:InitializeTooltipHooks()

    -- 2.81.0: quest lines of others with the logo and a clickable quest
    pcall(QM.InstallAnnounceFilter, QM)

    -- Initialize level tracking
    QM.lastLevel = UnitLevel("player")
    QM.levelStartTime = GetTime()

    -- Initialize XP/Hour Tracker
    QM.sessionStartTime = GetTime()
    QM.sessionXPStart = UnitXP("player")
    QM.lastXPUpdate = GetTime()

    -- Load quest start times from saved data
    if QM.db.char.questStartTimes then
        QM.questStartTimes = QM.db.char.questStartTimes
    end

    -- Initial update
    self:ScheduleTimer(function()
        QM:UpdateAllQuests()
        QM:UpdateTracker()
        QM:UpdateMapPins()
        QM:InitializeQuestTimers()
        -- Restore saved waypoint from previous session
        QM:RestoreWaypoint()
    end, 1)

    -- XP/Hour update timer (every 5 seconds)
    self:ScheduleRepeatingTimer(function()
        QM:UpdateXPPerHour()
    end, 5)

    -- The quest timers in the tracker tick every second on their own
    -- (QM:UpdateQuestTimerDisplays). A timer here rebuilt the whole tracker
    -- every 10 seconds for them as well (/qm perf: most tracker runs).

    -- The greeting (Settings > General > Login message)
    if L and QM.db.profile.loginMessage ~= false then
        print("|cFF00FF00" .. L["ADDON_LOADED"] .. "|r")
    end
end

function addon:OnDisable()
    -- Save current waypoint for persistence
    QM:SaveWaypoint()

    -- Unregister events
    self:UnregisterAllEvents()

    -- Hide UI elements
    if QM.ArrowFrame then
        QM.ArrowFrame:Hide()
    end
    if QM.TrackerFrame then
        QM.TrackerFrame:Hide()
    end

    QM:ClearAllMapPins()
end

-- ============================================================================
-- Waypoint Persistence
-- ============================================================================

function QM:SaveWaypoint()
    if self.currentWaypoint and self.db and self.db.char then
        -- Only save manual waypoints for persistence
        if self.manualWaypoint then
            self.db.char.savedWaypoint = {
                questId = self.currentWaypoint.questId,
                objectiveIndex = self.currentWaypoint.objectiveIndex,
                x = self.currentWaypoint.x,
                y = self.currentWaypoint.y,
                mapId = self.currentWaypoint.mapId,
                description = self.currentWaypoint.description,
                source = self.currentWaypoint.source,
            }
        else
            self.db.char.savedWaypoint = nil
        end
    end
end

function QM:RestoreWaypoint()
    -- The player cleared the marker last time: it stays cleared. Said once,
    -- so a quiet arrow is not taken for a broken one.
    if self.db and self.db.char and self.db.char.markerCleared then
        self.waypointCleared = true
        self.db.char.savedWaypoint = nil
        print(L["MSG_PREFIX"] .. " " .. L["MSG_MARKER_CLEARED"])
        return
    end
    if self.db and self.db.char and self.db.char.savedWaypoint then
        local saved = self.db.char.savedWaypoint
        -- Validate saved waypoint before restoring
        if saved.x and saved.y and saved.mapId then
            local success = self:SetWaypoint(
                saved.questId,
                saved.objectiveIndex,
                saved.x,
                saved.y,
                saved.mapId,
                saved.description,
                true, saved.source
            )
            if success then
                print(L["MSG_PREFIX"] .. " " .. L["MSG_WAYPOINT_RESTORED"])
            end
        end
        -- Clear saved waypoint after restore attempt
        self.db.char.savedWaypoint = nil
    end
end

-- ============================================================================
-- 2.79.3 (Alex21xx): one profile, one place - and a reload the game lets through
-- ============================================================================
-- The game keeps the place of a window moved with StartMoving in its own
-- layout file, per character, and puts it back at login: a shared profile's
-- tracker stood elsewhere on each character, and that place was even written
-- back into the profile. QuestMaster keeps the places itself: a window is not
-- "placed by the user" for the game.
function QM.NotUserPlaced(frame)
    if type(frame) ~= "table" or not (frame.SetUserPlaced and frame.IsUserPlaced) then return end
    local ok, placed = pcall(frame.IsUserPlaced, frame)
    if ok and placed then pcall(frame.SetUserPlaced, frame, false) end
end

-- Every window of ours the game still keeps a place for, once after login:
-- their entries leave its layout file at the next logout
function QM:ForgetLayoutCache()
    local names = {}
    for name, value in pairs(_G) do
        if type(name) == "string" and name:sub(1, 11) == "QuestMaster" and type(value) == "table"
            and type(value.IsUserPlaced) == "function" then
            names[#names + 1] = value
        end
    end
    local cleared = 0
    for _, frame in ipairs(names) do
        local ok, placed = pcall(frame.IsUserPlaced, frame)
        if ok and placed then
            QM.NotUserPlaced(frame)
            cleared = cleared + 1
        end
    end
    return cleared
end

-- The game refused a reload made in the same click as the work before it
-- (import, profile copy: "blocked a call of QuestMaster: Reload()"). The
-- change is made and shown first; the reload is then asked for on its own -
-- the button of that question does nothing else.
function QM:AskReload(textKey)
    if not (StaticPopupDialogs and StaticPopup_Show) then
        if ReloadUI then ReloadUI() end
        return false
    end
    StaticPopupDialogs["QUESTMASTER_RELOAD_NOW"] = {
        text = "%s",
        button1 = L["RELOAD_UI"],
        button2 = L["LATER"],
        OnAccept = function() if ReloadUI then ReloadUI() end end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show("QUESTMASTER_RELOAD_NOW", L[textKey or "RELOAD_NOW_ASK"] or L["RELOAD_NOW_ASK"])
    return true
end

-- The profile's settings in effect now (a copy made quietly tells nobody)
function QM:RefreshConfigNow()
    if addon and addon.RefreshConfig then addon:RefreshConfig() end
end

function addon:RefreshConfig()
    -- Refresh all modules when profile changes
    if QM.ApplyAllSettings then
        QM:ApplyAllSettings()
    end
    -- The profile's design (Modules\Design.lua), if it has one or the old one had
    if QM.Design and QM.Design.OnProfileChanged then QM.Design:OnProfileChanged() end
    -- the profile's window opacity on the windows already open
    if QM.UI and QM.UI.ApplyWindowAlpha then QM.UI.ApplyWindowAlpha() end
    ScheduleUpdate()
end

-- ============================================================================
-- Reports: in a window instead of the chat
-- ============================================================================
-- The checks and lists (database, saving, the quest log API, a pin, the map,
-- the timers, the controller, targets, flights, the guide, routes) say what
-- they found line by line through QM.Say. While a report window collects
-- them (QM:CaptureReport), the lines go there; otherwise to the chat, as
-- they always did. Since 2.17.0 every one of them has a button in the
-- settings; the commands stay for macros.

function QM.Say(...)
    local sink = QM.reportSink
    if not sink then return print(...) end
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    sink[#sink + 1] = table.concat(parts, " ")
end

-- Runs `fn` and returns what it said, as text, and the number of lines
function QM:CaptureReport(fn, ...)
    local sink, outer = {}, QM.reportSink
    QM.reportSink = sink
    local ok, err = pcall(fn, ...)
    QM.reportSink = outer
    if not ok then
        sink[#sink + 1] = "|cFFFF4444" .. tostring(err) .. "|r"
        if QM.NoteError then QM:NoteError(err) end
    end
    return table.concat(sink, "\n"), #sink
end

-- What the targeting macro holds right now, and why
function QM:PrintTargets()
    if not QM.Targeting then return end
    local list = QM.Targeting:Update()
    Say(L["MSG_PREFIX"] .. " " .. string.format(L["TARGETING_LIST"], #list))
    for i, entry in ipairs(list) do
        Say(string.format("  %d. %s |cFF888888(%s)|r", i, entry.name, entry.kind))
    end
    if not QM.Targeting.CanMark() then
        Say(L["MSG_PREFIX"] .. " |cFF888888" .. L["TARGETING_NO_MARKERS"] .. "|r")
    end
end

-- The flights measured so far and how long each takes
function QM:PrintFlightList()
    local Flights = QM.FlightTimes
    local list = Flights and Flights:List() or {}
    if #list == 0 then
        Say(L["MSG_PREFIX"] .. " " .. L["FLIGHT_LIST_EMPTY"])
        return
    end
    Say("|cFFFFD700--- " .. L["FLIGHT_LIST_HEAD"] .. " ---|r")
    for _, leg in ipairs(list) do
        Say(string.format("  %s -> %s  |cFFFFFFFF%s|r  |cFF888888(%d)|r",
            leg.from ~= "" and leg.from or "?", leg.to, Flights.Format(leg.seconds), leg.count or 1))
    end
end

-- ============================================================================
-- Slash Command Handler
-- ============================================================================

function addon:SlashCommand(input)
    local cmd = string.lower(input or "")

    if cmd == "" or cmd == "config" or cmd == "options" then
        -- Open custom settings panel
        QM:ToggleSettings()
    elseif cmd == "arrow" then
        -- Toggle arrow
        QM.db.profile.arrow.enabled = not QM.db.profile.arrow.enabled
        QM:UpdateArrowVisibility()
        print(L["MSG_PREFIX"] .. " Arrow " .. (QM.db.profile.arrow.enabled and L["ENABLED"] or L["DISABLED"]))
    elseif cmd == "tracker" then
        -- Toggle tracker
        QM.db.profile.tracker.enabled = not QM.db.profile.tracker.enabled
        QM:UpdateTrackerVisibility()
        print(L["MSG_PREFIX"] .. " Tracker " .. (QM.db.profile.tracker.enabled and L["ENABLED"] or L["DISABLED"]))
    elseif cmd == "reset" then
        -- Reset frame positions
        QM:ResetFramePositions()
        print(L["MSG_PREFIX"] .. " " .. L["MSG_FRAMES_RESET"])
    elseif cmd == "credits" then
        -- Show credits window
        QM:ToggleCredits()
    elseif cmd == "report" then
        if QM.Support then QM.Support:ShowProblemReport() end
    elseif cmd == "export" then
        if QM.Support then QM.Support:ShowExport() end
    elseif cmd == "stats" then
        -- Show quest statistics
        QM:PrintStatsSummary()
    elseif cmd == "dashboard" or cmd == "dash" then
        -- Show statistics dashboard
        QM:ToggleDashboard()
    elseif cmd == "perf" or cmd == "cpu" then
        QM:PrintPerformance()
    elseif cmd == "db" or cmd == "dbcheck" or cmd == "diag" then
        -- Database / waypoint diagnostics
        QM:PrintDatabaseDiagnostics()
    elseif cmd == "units" or cmd == "meters" or cmd == "yards" then
        -- Distances in yards or meters (also in the arrow's right-click menu, the tracker's view
        -- menu and Settings > Navigation > Display)
        if cmd == "meters" then QM:SetDistanceUnit("meters")
        elseif cmd == "yards" then QM:SetDistanceUnit("yards")
        else QM:ToggleDistanceUnit() end
        print(QM.L["MSG_PREFIX"] .. " " .. QM.L["DISTANCE_UNIT"] .. ": " ..
            (QM:DistanceInMeters() and QM.L["UNIT_METERS"] or QM.L["UNIT_YARDS"]))
    elseif cmd == "pad" or cmd == "controller" or cmd == "gamepad" then
        -- What the game says about the controller (also Settings > General > Controller)
        if QM.Gamepad and QM.Gamepad.Report then QM.Gamepad.Report() end
    elseif cmd == "timers" or cmd == "timer" then
        QM:PrintQuestTimerReport()
    elseif cmd == "mappins" or cmd == "mapcheck" then
        -- What is on the map, per objective, and how it got there
        QM:PrintMapPinReport()
    elseif cmd == "pin" or cmd:sub(1, 4) == "pin " then
        -- Where one quest's turn-in pin is placed, and why
        QM:PrintPinDiagnostics(cmd:sub(5))
    elseif cmd == "api" then
        -- Which quest log API this client offers
        QM:PrintApiDiagnostics()
    elseif cmd == "targets" then
        -- What the targeting macro holds right now, and why
        QM:PrintTargets()
    elseif cmd == "splits" then
        -- Level splits window
        if QM.Splits then QM.Splits:Toggle() end
    elseif cmd == "journal" or cmd == "journey" or cmd == "tagebuch" then
        -- Quest journal: my journey, this zone, search
        if QM.Journal then QM.Journal:Toggle() end
    elseif cmd == "find" or cmd:sub(1, 5) == "find " then
        -- Arrow to the nearest flight master, inn, mailbox, repair, trainer...
        if QM.Townsfolk then QM.Townsfolk:HandleCommand(cmd:sub(6)) end
    elseif cmd == "nav" then
        -- Arrow and world marker: what each one is pointed at
        if QM.WorldMarker and QM.WorldMarker.PrintDiagnostics then
            QM.WorldMarker:PrintDiagnostics()
        else
            print(L["MSG_PREFIX"] .. " " .. L["WORLD_MARKER_UNSUPPORTED"])
        end
    elseif cmd == "ding" or cmd:sub(1, 5) == "ding " then
        -- Level-up announcement: switch it, pick channels, or preview it
        if QM.LevelAnnounce then QM.LevelAnnounce:HandleCommand(cmd:sub(6)) end
    elseif cmd == "savecheck" then
        -- Does this client keep addon settings at all?
        QM:PrintSaveCheck()
    elseif cmd == "learned" or cmd == "discovery" then
        -- What the client has taught us about quests we have no data for
        if QM.Discovery then QM.Discovery:PrintSummary() end
    elseif cmd == "guide" or cmd:sub(1, 6) == "guide " then
        -- Step-by-step guide: toggle, or act on the current route
        local sub = cmd:sub(7):gsub("^%s+", "")
        if QM.Guide then
            if sub == "" then
                QM.Guide:Toggle()
            elseif sub == "skip" then
                QM.Guide:Skip()
            elseif sub == "reset" then
                QM.Guide:ClearSkipped()
                print(L["MSG_PREFIX"] .. " " .. L["GUIDE_SKIPPED_CLEARED"])
            elseif sub == "rebuild" then
                QM.Guide:InvalidateScan()
                QM.Guide:Rebuild(true)
            elseif sub == "list" then
                QM.Guide:PrintRoute(10)
            else
                print(L["MSG_PREFIX"] .. " /qm guide [skip | reset | rebuild | list]")
            end
        end
    elseif cmd == "route" or cmd == "routes" or cmd:sub(1, 6) == "route " then
        -- Imported routes: what is loaded, what is playing, and the controls
        -- that are worth having without opening the settings panel.
        local sub = cmd:sub(7):gsub("^%s+", "")
        local Engine = QM.Routes and QM.Routes.Engine

        if not Engine then
            print(L["MSG_PREFIX"] .. " Modules\\Routes did not load.")
        elseif sub == "" or sub == "status" then
            Engine:PrintStatus()
        elseif sub == "list" then
            QM.Routes.Tracker:PrintRoute(10)
        elseif sub == "stop" then
            if Engine:Stop() then
                print(L["MSG_PREFIX"] .. " " .. L["ROUTE_STOP"])
            else
                print(L["MSG_PREFIX"] .. " " .. L["ROUTE_NONE_ACTIVE"])
            end
        elseif sub == "pause" then
            if Engine:IsPaused() then Engine:Resume() else Engine:Pause() end
            print(L["MSG_PREFIX"] .. " " ..
                (Engine:IsPaused() and L["ROUTE_PAUSED"] or L["ROUTE_RESUME"]))
        elseif sub == "skip" then
            local step = Engine:SkipCurrent()
            if step then
                print(string.format("%s %s", L["MSG_PREFIX"],
                    string.format(L["ROUTE_SKIPPED"], Engine:StepLabel(step))))
            end
        elseif sub == "confirm" or sub == "done" then
            local step = Engine:ConfirmCurrent()
            if step then
                print(string.format("%s %s", L["MSG_PREFIX"],
                    string.format(L["ROUTE_CONFIRMED"], Engine:StepLabel(step))))
            end
        elseif sub == "undo" then
            local step = Engine:UndoLastDecision()
            if step then
                print(string.format("%s %s", L["MSG_PREFIX"],
                    string.format(L["ROUTE_UNDONE"], Engine:StepLabel(step))))
            end
        elseif sub == "way" or sub == "arrow" then
            Engine:SetWaypointToCurrent()
        elseif sub == "skipped" then
            QM.Routes.Tracker:PrintSkipped()
        elseif sub == "cleanup" then
            QM.Routes.Tracker:PrintCleanup()
        elseif sub == "edit" or sub == "editor" or sub == "studio" then
            -- The Route Studio, the route editor (the classic one is gone since 2.16.0)
            if QM.Routes.Studio then QM.Routes.Studio:Toggle() end
        elseif sub == "guide" or sub == "howto" or sub == "help" then
            -- How to write a route (also on the Routes tab and in the editor)
            if QM.Routes.HowTo then QM.Routes.HowTo:Toggle() end
        elseif sub == "import" then
            -- Opens the settings panel on the Routes tab; the import window
            -- itself lives there, and nothing is gained by a second way in.
            QM:ToggleSettings()
            if QM.SelectTab then QM:SelectTab("routes") end
        elseif sub == "preview stop" or sub == "untest" then
            if QM.Routes.Studio then
                QM.Routes.Studio:StopPreview()
            elseif QM.Routes.Preview then
                QM.Routes.Preview:Stop()
            end
        elseif sub:sub(1, 7) == "testpkg" then
            -- Prints a clearly marked synthetic package for trying the import
            -- path. Chat truncates long lines, so this says where to get it
            -- properly rather than pretending a paste from chat will work.
            local which = sub:sub(9):gsub("^%s+", "")
            local TP = QM.Routes.TestPackages
            local text = TP and TP:Get(which ~= "" and which or "v1")
            if text then
                print(string.format("%s |cFFFF8800%s|r", L["MSG_PREFIX"], L["ROUTE_SYNTHETIC_WARNING"]))
                print(string.format("%s %s -> %s", L["MSG_PREFIX"],
                    L["ROUTE_TEST_PACKAGES"], L["ROUTE_TEST_PACKAGES_DESC"]))
            else
                print(L["MSG_PREFIX"] .. " /qm route testpkg [v1 | v2]")
            end
        else
            print(L["MSG_PREFIX"] .. " /qm route [status | list | stop | pause | skip | skipped | cleanup | confirm | undo | way | edit | import]")
        end
    elseif cmd == "voice" or cmd:sub(1, 6) == "voice " then
        -- Reading quests aloud (Modules\Voice.lua; Settings > General > Voice)
        if QM.Voice then QM.Voice:Command(cmd:sub(7)) end
    elseif cmd == "flights" or cmd == "flight" then
        -- The flights measured so far and how long each takes
        QM:PrintFlightList()
    elseif cmd == "lang" or cmd:sub(1, 5) == "lang " then
        -- Language, without going through the settings panel
        QM:HandleLanguageCommand(cmd:sub(6))
    elseif cmd:sub(1, 6) == "search" then
        -- Search quests: /qm search <term>
        local searchTerm = cmd:sub(8)
        if searchTerm and searchTerm ~= "" then
            QM:PrintQuestSearch(searchTerm)
        else
            print(L["MSG_PREFIX"] .. " " .. L["HELP_USAGE"] .. " /qm search <quest name or id>")
        end
    elseif cmd:sub(1, 3) == "way" then
        -- Set waypoint: /qm way <x> <y> [description]
        local args = cmd:sub(5)
        QM:HandleWayCommand(args)
    elseif cmd == "tour" or cmd == "intro" or cmd == "onboarding" then
        if QM.ShowOnboarding then QM:ShowOnboarding(1) end
    elseif cmd == "news" or cmd == "new" or cmd == "whatsnew" then
        if QM.ShowNews then QM:ShowNews() end
    elseif cmd == "tips" or cmd == "tips reset" or cmd == "tips on" or cmd == "tips off" then
        if QM.Tips then
            if cmd == "tips off" then
                QM.Tips:SetEnabled(false)
                print(L["MSG_PREFIX"] .. " " .. L["TIPS_OFF"])
            else
                QM.Tips:Reset()
                print(L["MSG_PREFIX"] .. " " .. L["TIPS_RESET"])
            end
        end
    elseif QM.RunMacroCommand and QM:RunMacroCommand(cmd) then
        -- /qm nearest | turnin | next | prev | clear | menu | map | log | marker
        -- | minimize: the key bindings' actions, for macros
    elseif cmd == "help" then
        print("|cFF00FF00QuestMaster|r " .. L["SLASH_HELP"])
        print("  |cFFFFD700/qm nearest|r, |cFFFFD700turnin|r, |cFFFFD700next|r, |cFFFFD700prev|r, |cFFFFD700clear|r, "
            .. "|cFFFFD700menu|r, |cFFFFD700map|r, |cFFFFD700log|r, |cFFFFD700marker|r, |cFFFFD700minimize|r - "
            .. L["HELP_MACRO"])
        print("  |cFFFFD700/qm tour|r - " .. L["HELP_TOUR"])
        print("  |cFFFFD700/qm voice|r [on/off/stop/skip/replay/test] - " .. L["HELP_VOICE"])
        print("  |cFFFFD700/qm tips reset|r - " .. L["HELP_TIPS"])
        print("  |cFFFFD700/qm ding|r [on/off/emote/group/guild] -" .. L["HELP_DING"])
        print("  " .. L["SLASH_CONFIG"])
        print("  " .. L["SLASH_ARROW"])
        print("  " .. L["SLASH_TRACKER"])
        print("  " .. L["SLASH_RESET"])
        print("  |cFFFFD700/qm credits|r - " .. L["HELP_CREDITS"])
        print("  |cFFFFD700/qm stats|r - " .. L["HELP_STATS"])
        print("  |cFFFFD700/qm db|r - " .. (L["HELP_DB"] or "Diagnose waypoint / location database issues"))
        print("  |cFFFFD700/qm perf|r - " .. L["HELP_PERF"])
        print("  |cFFFFD700/qm api|r - " .. (L["HELP_API"] or "Show which quest log API this client provides"))
        print("  |cFFFFD700/qm nav|r - " .. L["HELP_NAV"])
        print("  |cFFFFD700/qm find|r flight/inn/mail/repair/trainer - " .. L["HELP_FIND"])
        print("  |cFFFFD700/qm journal|r - " .. L["HELP_JOURNAL"])
        print("  |cFFFFD700/qm pin <questId>|r - Show where a quest's turn-in pin is placed, and why")
        print("  |cFFFFD700/qm lang <code>|r - " .. (L["HELP_LANG"] or "Set the interface language"))
        print("  |cFFFFD700/qm guide|r - " .. (L["HELP_GUIDE"] or "Toggle the step-by-step guide"))
        print("  |cFFFFD700/qm route|r - " .. (L["HELP_ROUTE"] or "Route library, playback and status"))
        print("  |cFFFFD700/qm learned|r - " .. (L["HELP_LEARNED"] or "Show quests learned from this client"))
        print("  |cFFFFD700/qm search <name>|r - " .. L["HELP_SEARCH"])
        print("  |cFFFFD700/qm way <x> <y> [desc]|r - " .. L["HELP_WAYPOINT"])
    else
        print(L["MSG_PREFIX"] .. " " .. L["MSG_UNKNOWN_CMD"])
    end
end

-- What QuestMaster's updates have cost since login
-- What QuestMaster's updates have cost, as lines of text: the title first.
-- Used by /qm perf and by the Advanced tab of the settings.
function QM:PerformanceLines()
    local lines = {}
    local perf = self.perf or {parts = {}, scans = 0, unchanged = 0}
    local minutes = math.max(1 / 60, (GetTime() - (perf.since or GetTime())) / 60)
    lines[1] = string.format(L["PERF_TITLE"], string.format("%.0f", minutes))
    -- The rounds first, then the parts of a scan (indented: their time is in
    -- the scan's already), then what runs on its own
    local order = {
        {"quests", "PERF_QUESTS"}, {"guidestep", "PERF_GUIDESTEP", true}, {"guide", "PERF_GUIDE", true},
        {"route", "PERF_ROUTE", true}, {"discovery", "PERF_DISCOVERY", true}, {"nameplates", "PERF_NAMEPLATES", true},
        {"tracker", "PERF_TRACKER"}, {"map", "PERF_MAP"}, {"arrow", "PERF_ARROW"},
        {"arrowsearch", "PERF_ARROWSEARCH"}, {"distances", "PERF_DISTANCES"}, {"marker", "PERF_MARKER"},
        {"services", "PERF_SERVICES"},
    }
    for _, entry in ipairs(order) do
        local part = perf.parts[entry[1]]
        if part and part.runs > 0 then
            lines[#lines + 1] = string.format((entry[3] and "    " or "  ") .. L["PERF_LINE"], L[entry[2]], part.runs / minutes,
                part.ms / part.runs, part.ms / (minutes * 60))
        end
    end
    if perf.scans > 0 then
        lines[#lines + 1] = "  " .. string.format(L["PERF_UNCHANGED"], perf.unchanged, perf.scans)
    end
    return lines
end

-- /qm perf, in the chat. (Its own body, apart from PerformanceLines: the test
-- of the report loads this function on its own.)
function QM:PrintPerformance()
    local perf = self.perf or {parts = {}, scans = 0, unchanged = 0}
    local minutes = math.max(1 / 60, (GetTime() - (perf.since or GetTime())) / 60)
    Say(L["MSG_PREFIX"] .. " " .. string.format(L["PERF_TITLE"], string.format("%.0f", minutes)))
    local order = {
        {"quests", "PERF_QUESTS"}, {"guidestep", "PERF_GUIDESTEP", true}, {"guide", "PERF_GUIDE", true},
        {"route", "PERF_ROUTE", true}, {"discovery", "PERF_DISCOVERY", true}, {"nameplates", "PERF_NAMEPLATES", true},
        {"tracker", "PERF_TRACKER"}, {"map", "PERF_MAP"}, {"arrow", "PERF_ARROW"},
        {"arrowsearch", "PERF_ARROWSEARCH"}, {"distances", "PERF_DISTANCES"}, {"marker", "PERF_MARKER"},
        {"services", "PERF_SERVICES"},
    }
    for _, entry in ipairs(order) do
        local part = perf.parts[entry[1]]
        if part and part.runs > 0 then
            Say(string.format((entry[3] and "    " or "  ") .. L["PERF_LINE"], L[entry[2]], part.runs / minutes,
                part.ms / part.runs, part.ms / (minutes * 60)))
        end
    end
    if perf.scans > 0 then
        Say("  " .. string.format(L["PERF_UNCHANGED"], perf.unchanged, perf.scans))
    end
end

-- Print stats summary to chat
function QM:PrintStatsSummary()
    local summary = self:GetStatsSummary()

    Say("|cFFFFD700" .. L["STATS_HEADER"] .. "|r")
    -- These texts hold their own number and colon; the others end in a colon
    Say("|cFF00FF00" .. string.format(L["STATS_TOTAL_COMPLETED"], summary.totalCompleted) .. "|r")
    Say("|cFF00FF00" .. L["STATS_TOTAL_XP"] .. "|r " .. self:FormatNumber(summary.totalXP))
    Say("|cFF00FF00" .. L["STATS_AVG_TIME"] .. "|r " .. self:FormatPlayTime(summary.averageTime))
    Say("|cFF00FF00" .. string.format(L["STATS_QUESTS_HOUR"], summary.questsPerHour) .. "|r")

    if summary.fastestQuest then
        Say("|cFF4169E1" .. string.format(L["STATS_FASTEST"],
            summary.fastestQuest.title, self:FormatPlayTime(summary.fastestQuest.duration)) .. "|r")
    end
    if summary.slowestQuest then
        Say("|cFFFF8800" .. string.format(L["STATS_SLOWEST"],
            summary.slowestQuest.title, self:FormatPlayTime(summary.slowestQuest.duration)) .. "|r")
    end

    Say("|cFFFFD700--- " .. L["STATS_SESSION"] .. " ---|r")
    Say("|cFF00FF00" .. string.format(L["STATS_SESSION_COMPLETED"], summary.sessionCompleted) .. "|r")
    Say("|cFF00FF00" .. L["STATS_SESSION_XP"] .. "|r " .. self:FormatNumber(summary.sessionXP))

    if #summary.topZones > 0 then
        Say("|cFFFFD700--- " .. L["STATS_TOP_ZONES"] .. " ---|r")
        for i, zone in ipairs(summary.topZones) do
            Say(string.format("  %d. %s: %d " .. L["QUESTS"], i, zone.name, zone.count))
        end
    end
end

-- Re-apply strings and fonts to the surfaces that can be redrawn while the game
-- runs. Everything else (tooltips, one-off dialogs) picks the new language up
-- the next time it is built, which is what the reload prompt is for.
function QM:RefreshLocalizedUI()
    local function Try(fn, ...)
        if type(fn) == "function" then pcall(fn, ...) end
    end

    Try(self.RefreshSettingsStrings, self)
    Try(self.ApplyTrackerFonts, self)
    Try(self.UpdateTracker, self)
    Try(self.UpdateArrowTarget, self)
    if self.Guide then Try(self.Guide.Refresh, self.Guide) end
end

-- Switch the interface language: store it, apply it, and offer the reload that
-- makes it reach the frames which already exist. Used by the settings dropdown
-- and by /qm lang, so both paths behave identically.
function QM:SetLanguage(code)
    if not (self.db and self.db.profile) then return false end

    -- Written to every store there is, because which one comes back depends on
    -- the client: the profile and the per-character file are saved variables,
    -- the third is a CVar in the game's own settings file, which survives even
    -- where saved variables do not. Whichever one is readable next time wins.
    self.db.profile.language = code
    if self.charDB then
        self.charDB.language = code
    end
    local stored = self.Store and self.Store:SetLanguage(code)

    local applied = self.ApplyLocale and self:ApplyLocale(code) or code

    -- Redraw everything that can be redrawn now. No reload prompt: text is
    -- written into frames when they are built, and the ones on screen are
    -- rebuilt right here, so asking would only interrupt.
    self:RefreshLocalizedUI()

    print(string.format("|cFF00FF00QuestMaster:|r %s |cFFFFD700%s|r%s%s",
        L["LANGUAGE"], tostring(code),
        (code ~= applied) and (" -> " .. tostring(applied)) or "",
        stored and "" or (" |cFF888888(" .. L["LANGUAGE_RELOAD"] .. ")|r")))

    -- Quest, NPC and item names: only one language is kept in memory, so a
    -- new one comes with a reload - asked, not forced
    if self.DataLocale and self.DataLocale.NeedsReload and self.DataLocale:NeedsReload() then
        self.DataLocale:AskReload()
    end

    return true
end

-- /qm lang [code] - set the language without touching the settings panel, and
-- show what is actually stored versus what is actually in use.
function QM:HandleLanguageCommand(arg)
    local P = "|cFF00FF00QuestMaster:|r "
    arg = (arg or ""):gsub("^%s+", ""):gsub("%s+$", "")

    if arg == "" then
        print(string.format(P .. "%s: |cFFFFD700%s|r (%s: |cFFFFD700%s|r / |cFFFFD700%s|r, %s: |cFFFFD700%s|r)",
            L["LANGUAGE"], tostring(self.activeLocale),
            L["SAVED"], tostring(self.db and self.db.profile and self.db.profile.language),
            tostring(self.charDB and self.charDB.language),
            "client", tostring(GetLocale and GetLocale())))
        local codes = {}
        for _, entry in ipairs(self.SUPPORTED_LOCALES or {}) do
            codes[#codes + 1] = entry.code
        end
        print(P .. "/qm lang <" .. table.concat(codes, " | ") .. ">")
        return
    end

    -- Accept the code in any casing ("enus" from a lowercased slash command)
    local match
    for _, entry in ipairs(self.SUPPORTED_LOCALES or {}) do
        if string.lower(entry.code) == string.lower(arg) then
            match = entry.code
            break
        end
    end

    if not match then
        print(P .. "|cFFFF4444" .. L["MSG_UNKNOWN_CMD"] .. "|r /qm lang")
        return
    end

    self:SetLanguage(match)
end

-- /qm savecheck - does this client restore saved variables at all?
--
-- Worth having as a command rather than a guess: a client that writes settings
-- at logout but never reads them back looks exactly like an addon that fails to
-- save, and every addon on it loses its settings the same way. Two runs with a
-- /reload in between answer it for good.
function QM:PrintSaveCheck()
    local P = "|cFF00FF00QuestMaster:|r "
    Say("|cFFFFD700--- QuestMaster Save Check ---|r")

    if not (self.db and self.db.global) then
        Say(P .. "|cFFFF4444No database - settings cannot be saved at all.|r")
        return
    end

    local marker = self.db.global.saveCheck
    local now = time()

    if type(marker) == "table" and marker.stamp then
        local age = now - marker.stamp
        Say(string.format(P .. "|cFF00FF00This client keeps settings.|r Marker from %s ago, run %d.",
            SecondsToTime and SecondsToTime(math.max(age, 1)) or (age .. "s"),
            (marker.runs or 1)))
        self.db.global.saveCheck = {stamp = now, runs = (marker.runs or 1) + 1}
        return
    end

    self.db.global.saveCheck = {stamp = now, runs = 1}
    Say(P .. "No marker found. One has been written now.")
    Say(P .. "Type |cFFFFD700/reload|r and then |cFFFFD700/qm savecheck|r again.")
    Say(P .. "If it still says 'no marker', this client does not restore")
    Say(P .. "addon settings - every addon loses its settings here, and the")
    Say(P .. "only setting that survives is one written into UserConfig.lua.")
end

-- Print the quest log API map to chat (/qm api).
-- WoW Forever dropped the original quest log globals in favour of C_QuestLog,
-- and there is no way to know from the outside which of them a new client still
-- has. This lists what the compatibility layer actually found, which turns a
-- guessing game into one line of output.
function QM:PrintApiDiagnostics()
    local P = "|cFF00FF00QuestMaster:|r "
    Say("|cFFFFD700--- QuestMaster Quest Log API ---|r")

    local QLayer = self.QL
    if not QLayer or not QLayer.names then
        Say(P .. "|cFFFF4444Compatibility layer missing (Compat.lua not loaded).|r")
        return
    end

    Say(string.format(P .. "Client: |cFFFFD700%s|r (interface %s) - %s",
        tostring(self.gameVersion), tostring(self.interfaceVersion),
        QLayer.hasLegacyQuestLog and "classic quest log globals"
            or "|cFFFF8800C_QuestLog only|r"))

    local counts = {legacy = 0, modern = 0, missing = 0}
    for _, name in ipairs(QLayer.names) do
        local source = QLayer.status[name] or "missing"
        counts[source] = (counts[source] or 0) + 1
        local colour = (source == "legacy" and "|cFF00FF00")
            or (source == "modern" and "|cFF00AAFF")
            or "|cFFFF4444"
        Say(string.format("  %s: %s%s|r", name, colour, source))
    end

    Say(string.format(P .. "%d legacy, %d via C_QuestLog, %d unavailable",
        counts.legacy, counts.modern, counts.missing))

    -- What "open the quest log" and "show on map" have to work with
    Say("|cFFFFD700--- " .. "Quest log and map windows" .. " ---|r")
    local function Has(label, present)
        Say(string.format("  %s: %s", label, present and "|cFF00FF00yes|r" or "|cFFFF4444no|r"))
    end
    Has("QuestMapFrame_OpenToQuestDetails (the map's quest panel)", type(_G.QuestMapFrame_OpenToQuestDetails) == "function")
    Has("QuestLogFrame / QuestLogExFrame / ClassicQuestLog (standalone log)",
        _G.QuestLogFrame ~= nil or _G.QuestLogExFrame ~= nil or _G.ClassicQuestLog ~= nil)
    Has("WorldMapFrame", _G.WorldMapFrame ~= nil)
    Has("OpenWorldMap", type(_G.OpenWorldMap) == "function")
    Has("ShowUIPanel", type(_G.ShowUIPanel) == "function")

    -- Which calls could describe quests the bundled database does not know
    if QLayer.discoveryNames then
        local have, missing = {}, {}
        for _, path in ipairs(QLayer.discoveryNames) do
            table.insert(QLayer.discovery[path] and have or missing, path)
        end
        Say("|cFFFFD700--- " .. "Discovery APIs" .. " ---|r")
        Say(string.format(P .. "available: |cFF00FF00%d|r of %d",
            #have, #QLayer.discoveryNames))
        for _, path in ipairs(missing) do
            Say("  |cFFFF4444" .. path .. "|r")
        end
        if #missing == 0 then
            for _, path in ipairs(have) do
                Say("  |cFF00AAFF" .. path .. "|r")
            end
        end
    end
    if counts.missing > 0 then
        Say(P .. "|cFFFF8800Unavailable calls degrade quietly: the feature behind|r")
        Say(P .. "|cFFFF8800them is skipped instead of throwing an error.|r")
    end

    -- Events this client does not have, skipped at startup
    local skipped = self.unregisteredEvents or {}
    if #skipped > 0 then
        Say(P .. "|cFFFF8800Events this client does not know (skipped):|r " .. table.concat(skipped, ", "))
    else
        Say(P .. "All quest and automation events registered.")
    end

    -- Where the tracker's quest item buttons come from
    Say(P .. "Quest item buttons: " .. ((QLayer.status.GetQuestLogSpecialItemInfo == "legacy")
        and "|cFF00FF00quest log|r, database as fallback"
        or "|cFF00AAFFQuestMaster database|r (the quest log reports none)"))
end

-- Print database / waypoint diagnostics to chat (/qm db)
-- Helps diagnose "no quests to navigate to" / arrow-not-working reports:
-- the tracker reads the quest log, but waypoints need the bundled location DB.
function QM:PrintDatabaseDiagnostics()
    local P = "|cFF00FF00QuestMaster:|r "
    Say("|cFFFFD700--- QuestMaster Database Diagnostics ---|r")

    -- Detected client / version
    Say(string.format(P .. "Client: |cFFFFD700%s|r (interface %s)%s",
        tostring(self.gameVersion), tostring(self.interfaceVersion),
        self.isSoD and " |cFFFF8800[Season of Discovery]|r" or ""))
    if self.buildVersion then
        Say(string.format(P .. "Build: |cFFFFD700%s|r%s", tostring(self.buildVersion),
            self.buildNumber and (" (" .. tostring(self.buildNumber) .. ")") or ""))
    end

    -- In use / stored in the profile / reported by the client. If the stored
    -- value and the one in use disagree, the setting did not survive a reload;
    -- if they agree but the text is still the old language, frames were built
    -- before the switch.
    Say(string.format(P .. "Language: |cFFFFD700%s|r (profile: |cFFFFD700%s|r, character: |cFFFFD700%s|r, client: |cFFFFD700%s|r)",
        tostring(self.activeLocale),
        tostring(self.db and self.db.profile and self.db.profile.language),
        tostring(self.charDB and self.charDB.language),
        tostring(GetLocale and GetLocale())))
    Say(string.format(P .. "Language store: %s%s",
        (self.Store and self.Store:IsAvailable())
            and ("|cFF00FF00CVar|r (" .. tostring(self.Store:GetLanguage() or "empty") .. ")")
            or "|cFFFF8800saved variables only|r",
        self.languageFromStore and " |cFF00AAFF- restored from it this session|r" or ""))
    if self.languageForced then
        Say(P .. "|cFF00AAFFLanguage is pinned in UserConfig.lua and overrides the setting.|r")
    end
    if self.languageRecovered then
        Say(P .. "|cFFFF8800The account-wide profile had lost the language and was|r")
        Say(P .. "|cFFFF8800restored from this character's own file.|r")
    end
    if not (self.db and self.db.global and self.db.global.saveCheck) then
        Say(P .. "|cFF888888Settings persistence unverified - type /qm savecheck.|r")
    end
    if self.isSoD then
        Say(P .. "|cFFFF8800Note: SoD-specific quests are not in the bundled|r")
        Say(P .. "|cFFFF8800Classic database, so they get no arrow/waypoint.|r")
    end
    if self.isForever then
        Say(P .. "|cFFFF8800Note: WoW Forever runs on the Classic Era database.|r")
        Say(P .. "|cFFFF8800Quests Forever adds on top of it are learned while you|r")
        Say(P .. "|cFFFF8800play (Discovery): an arrow and pins once they are known.|r")
        if self.Discovery and self.Discovery.Count then
            Say(string.format(P .. "Learned so far: |cFFFFD700%d|r quests (|cFFFFD700/qm discovery|r)", self.Discovery:Count()))
        end
    end

    -- DB load status
    if not self.DB then
        Say(P .. "|cFFFF4444Location database object missing (QM.DB is nil).|r")
        return
    end
    if not self.databaseReady then
        Say(P .. "|cFFFF4444Database not initialized yet (databaseReady = false).|r")
    end

    -- Memory footprint
    if UpdateAddOnMemoryUsage and GetAddOnMemoryUsage then
        UpdateAddOnMemoryUsage()
        local kb = GetAddOnMemoryUsage(addonName)
        if kb and kb > 0 then
            Say(string.format(P .. "Memory in use: |cFFFFD700%.1f MB|r", kb / 1024))
        end
    end

    -- Zone mapping (Database\ZoneData.lua) - without it nothing resolves
    local zoneCount = 0
    if type(self.DB.areaIdToUiMapId) == "table" then
        for _ in pairs(self.DB.areaIdToUiMapId) do zoneCount = zoneCount + 1 end
    end
    if zoneCount == 0 then
        Say(P .. "|cFFFF4444Zone mapping is empty - Database\\ZoneData.lua is|r")
        Say(P .. "|cFFFF4444missing from the install. No waypoint can work.|r")
    else
        Say(string.format(P .. "Zone mappings: |cFFFFD700%d|r", zoneCount))
    end

    -- Which of the bundled databases the client picked, and whether that is the
    -- one this client is supposed to use (Database\<flavor>\Flavor.lua)
    if self.DB.GetExpectedDataFlavor then
        local expected = self.DB:GetExpectedDataFlavor()
        if not self.DB.dataFlavor then
            Say(string.format(P .. "Database flavor: |cFFFF8800unknown|r (expected |cFFFFD700%s|r)", expected))
        elseif self.DB:HasFlavorMismatch() then
            Say(string.format(P .. "Database flavor: |cFFFF4444%s|r - this client needs |cFFFFD700%s|r",
                self.DB.dataFlavor, expected))
            Say(P .. "|cFFFF4444Your client did not recognise any of the shipped TOC|r")
            Say(P .. "|cFFFF4444files and fell back to QuestMaster.toc. Renaming the|r")
            Say(P .. "|cFFFF4444matching TOC to the suffix your client uses fixes it.|r")
        else
            Say(string.format(P .. "Database flavor: |cFFFFD700%s|r", self.DB.dataFlavor))
        end
    end

    local stats = self.DB.GetStats and self.DB:GetStats() or nil
    if stats then
        Say(string.format(P .. "Loaded: %d quests, %d creatures, %d objects, %d items",
            stats.quests, stats.npcs, stats.objects, stats.items))
        if stats.quests == 0 or stats.npcs == 0 then
            Say(P .. "|cFFFF8800The location database is empty for this client.|r")
            Say(P .. "|cFFFF8800Make sure the correct TOC was loaded for your game version.|r")
        end
    end

    -- Per-quest coverage for currently tracked quests
    local total, withLoc = 0, 0
    local missing = {}
    for questId, quest in pairs(self.activeQuests or {}) do
        total = total + 1
        local hasLoc = false
        local locs = self:GetQuestObjectiveLocationsFixed(questId)
        if locs then
            for _, objLocs in pairs(locs) do
                if type(objLocs) == "table" and #objLocs > 0 then
                    hasLoc = true
                    break
                end
            end
        end
        if hasLoc then
            withLoc = withLoc + 1
        elseif #missing < 5 then
            table.insert(missing, string.format("  |cFF888888[%s]|r %s", tostring(questId), quest.title or "?"))
        end
    end

    Say(string.format(P .. "Active quests with location data: |cFFFFD700%d/%d|r", withLoc, total))
    if total > 0 and withLoc == 0 then
        Say(P .. "|cFFFF4444None of your quests have location data in the bundled DB.|r")
        Say(P .. "|cFFFF8800This is why the arrow and 'Navigate to Nearest' do nothing.|r")
        Say(P .. "Likely a client/database mismatch or quests not yet covered by the DB.")
    end
    if #missing > 0 then
        Say(P .. "Examples without location data:")
        for _, line in ipairs(missing) do Say(line) end
    end

    -- Defined further down; called through self so the order does not matter.
    if self.PrintMapDiagnostics then
        self:PrintMapDiagnostics()
    end
end

-- ============================================================================
-- Map diagnostics (/qm db, /qm pin)
-- ============================================================================
-- Players on WoW Forever report pins "in the wrong place" with nothing more to
-- go on. The bundled data, the zone table and the map IDs all check out from
-- the outside (Westfall = 1436 matches what other Forever addons use), so the
-- remaining questions can only be answered by the client itself:
--
--   - which copy of HereBeDragons is actually running (LibStub keeps only the
--     first one registered, so another addon's copy can replace QuestMaster's)
--   - what this client calls each map ID the database resolves to
--   - where one specific pin is being put, and why
--
-- These print that, and change nothing.

local MAP_SAMPLES = {
    -- A handful of ids across both continents, with the English name the
    -- Classic Era client gives them. The client's own (localised) answer is
    -- printed beside it, so a mismatch is visible whatever the language.
    {id = 1429, name = "Elwynn Forest"},
    {id = 1436, name = "Westfall"},
    {id = 1453, name = "Stormwind City"},
    {id = 1411, name = "Durotar"},
    {id = 1454, name = "Orgrimmar"},
    {id = 1415, name = "Eastern Kingdoms"},
}

local function ClientMapName(uiMapId)
    if not (uiMapId and C_Map and C_Map.GetMapInfo) then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, uiMapId)
    if ok and type(info) == "table" then return info.name end
    return nil
end

function QM:PrintMapDiagnostics()
    local P = "|cFF00FF00QuestMaster:|r "
    Say("|cFFFFD700--- Map ---|r")

    -- Which HereBeDragons is running.
    local patch = self.HBD and self.HBD.questMasterPatch
    if not self.HBD then
        Say(P .. "|cFFFF4444HereBeDragons is not loaded - no pin or distance can work.|r")
    elseif patch then
        Say(string.format(P .. "HereBeDragons: QuestMaster's copy (Forever branch: %s, Classic branch: %s)",
            tostring(patch.forever), tostring(patch.classicBranch)))
    else
        Say(P .. "|cFFFF8800HereBeDragons: another addon's copy is running, not QuestMaster's.|r")
        if self.isForever then
            Say(P .. "|cFFFF8800QuestMaster's Forever handling in that library is therefore not|r")
            Say(P .. "|cFFFF8800active. If pins look wrong, note which other map addons are installed.|r")
        end
    end

    -- What the client calls the map ids the database uses.
    for _, sample in ipairs(MAP_SAMPLES) do
        local got = ClientMapName(sample.id)
        local mark = got and "|cFF55DD55" or "|cFFFF4444"
        Say(string.format(P .. "  map %d  expected %-17s client: %s%s|r",
            sample.id, sample.name, mark, tostring(got or "unknown to this client")))
    end

    -- Where the player is.
    local px, py, pmap = self:GetPlayerPosition(true)
    if pmap then
        Say(string.format(P .. "You: map %d (%s) at %.1f / %.1f",
            pmap, tostring(ClientMapName(pmap) or "?"), (px or 0) * 100, (py or 0) * 100))
    else
        Say(P .. "|cFFFF8800You: this client did not report a position.|r")
    end
end

-- Where one quest's turn-in pin goes, step by step. /qm pin <questId>
function QM:PrintPinDiagnostics(questId)
    local P = "|cFF00FF00QuestMaster:|r "
    questId = tonumber(questId)
    if not questId then
        Say(P .. "/qm pin <questId>")
        return
    end

    local quest = self.DB and self.DB.GetQuest and self.DB:GetQuest(questId)
    Say(string.format("|cFFFFD700--- Pin for quest %d: %s ---|r",
        questId, tostring(quest and quest.name or "not in the bundled database")))

    -- A quest that is not in the log: where its "!" goes on the map and who
    -- the database says gives it. Asked for by Crutchie ("a few available
    -- quest pins sit in the wrong place"): every giver with every zone, the
    -- database's own point, the point after the client's map correction
    -- (Forever redrew some zones), and the one the scan puts the pin at.
    local DB = self.DB
    if DB and quest and not (self.activeQuests and self.activeQuests[questId]) then
        local shown
        if self.ScanAvailableQuestsByMap then
            for mapId, list in pairs(self:ScanAvailableQuestsByMap() or {}) do
                for _, e in ipairs(list) do
                    if e.questId == questId then
                        shown = e
                        Say(string.format(P .. "Available pin: map %s (%s) at %.1f / %.1f, given by %s",
                            tostring(mapId), tostring(ClientMapName(mapId) or "unknown to this client"),
                            (e.x or 0) * 100, (e.y or 0) * 100,
                            e.npcId and ("NPC " .. e.npcId) or (e.objectId and ("object " .. e.objectId)) or "?"))
                    end
                end
            end
        end
        if not shown then
            Say(P .. "No available pin: not offered to this character (level, race, class, faction, "
                .. "pre-quests) or the client does not know the quest.")
        end
        local function Givers(kind, ids, data, keys)
            for _, id in ipairs(ids or {}) do
                local row = data and data[id]
                local spawns = row and keys and row[keys.spawns]
                Say(string.format(P .. "  %s %s: %s", kind, tostring(id),
                    spawns and "" or "|cFFFF8800no spawn in the database|r"))
                for zoneId, coords in pairs(spawns or {}) do
                    local c = coords and coords[1]
                    if c then
                        local mx, my = DB:MapPoint(zoneId, c[1], c[2])
                        Say(string.format(P .. "    zone %s -> map %s: database %.1f / %.1f, on this client %.1f / %.1f (%d point%s)",
                            tostring(zoneId), tostring(DB:GetZoneMapId(zoneId)), c[1] or 0, c[2] or 0,
                            (mx or 0) * 100, (my or 0) * 100, #coords, #coords == 1 and "" or "s"))
                    end
                end
            end
        end
        local starters = quest.starters
        if type(starters) == "table" then
            Givers("NPC", starters.npcs, DB.npcData, DB.npcKeys)
            Givers("Object", starters.objects, DB.objectData, DB.objectKeys)
        end
    end

    local bundled = self.DB and self.DB.GetQuestTurnInLocations
        and self.DB:GetQuestTurnInLocations(questId)
    local loc = self:GetQuestTurnInLocation(questId)

    if not loc then
        Say(P .. "No turn-in location known - there is no pin to place.")
        return
    end

    Say(string.format(P .. "Source: %s", bundled and "bundled database"
        or "learned from this client (Discovery)"))
    if bundled and #bundled > 1 then
        Say(string.format(P .. "(%d possible locations; the first is used)", #bundled))
    end

    Say(string.format(P .. "Target: map %s (%s) at %.1f / %.1f",
        tostring(loc.mapId), tostring(ClientMapName(loc.mapId) or "unknown to this client"),
        (loc.x or 0) * 100, (loc.y or 0) * 100))

    local px, py, pmap = self:GetPlayerPosition(true)
    Say(string.format(P .. "You:    map %s (%s) at %.1f / %.1f",
        tostring(pmap), tostring(ClientMapName(pmap) or "?"), (px or 0) * 100, (py or 0) * 100))

    -- The same conversion the pins and the arrow use.
    if self.HBD then
        local tx, ty, tInstance = self.HBD:GetWorldCoordinatesFromZone(loc.x, loc.y, loc.mapId)
        local wx, wy, wInstance = self.HBD:GetPlayerWorldPosition()
        Say(string.format(P .. "World: target %s, you %s",
            tx and string.format("%.0f/%.0f (instance %s)", tx, ty, tostring(tInstance)) or "|cFFFF4444not convertible|r",
            wx and string.format("%.0f/%.0f (instance %s)", wx, wy, tostring(wInstance)) or "|cFFFF4444unknown|r"))
        if tInstance and wInstance and tInstance ~= wInstance then
            Say(P .. "|cFFFF8800Different continents: no minimap pin should be drawn.|r")
        end
    end

    local distance = self:GetDistanceToPoint(loc.x, loc.y, loc.mapId)
    Say(string.format(P .. "Distance: %s", distance and string.format("%.0f yards", distance) or "unknown"))

    -- The single most likely reason someone reports "wrong place".
    local edge = self.db and self.db.profile.map and self.db.profile.map.minimapEdge
    if edge and distance and distance > 150 then
        Say(P .. "|cFF59A6F2Minimap: this target is far away, so its icon sits on the minimap|r")
        Say(P .. "|cFF59A6F2RIM, pointing towards it. That is the 'pins on minimap edge' option,|r")
        Say(P .. "|cFF59A6F2not a misplaced pin. It can be switched off under Map settings.|r")
    end
end

-- Print quest search results to chat
function QM:PrintQuestSearch(searchTerm)
    local results = self:SearchQuests(searchTerm, {maxResults = 10})

    if #results == 0 then
        print(string.format(L["MSG_PREFIX"] .. " " .. L["MSG_NO_QUESTS_FOUND"], searchTerm))
        return
    end

    print(string.format("|cFFFFD700=== " .. L["SEARCH_RESULTS"] .. ": '%s' (%d " .. L["RESULTS"] .. ") ===|r", searchTerm, #results))
    for _, quest in ipairs(results) do
        local status = ""
        if quest.isCompleted then
            status = " |cFF00FF00[" .. L["COMPLETED"] .. "]|r"
        elseif quest.isActive then
            status = " |cFFFFFF00[" .. L["IN_PROGRESS"] .. "]|r"
        end

        local levelStr = quest.level and string.format("[%d]", quest.level) or ""
        print(string.format("  |cFFFFD700%s|r %s%s (" .. L["ID"] .. ": %d)", levelStr, quest.name, status, quest.id))
    end
end

-- Handle /way command for manual waypoints
function QM:HandleWayCommand(args)
    if not args or args == "" then
        print(L["MSG_PREFIX"] .. " " .. L["HELP_USAGE"] .. " /qm way [zone] <x> <y> [description]")
        print("  " .. L["EXAMPLE"] .. ": /qm way 45.2 67.8 Meeting spot")
        print("  " .. L["EXAMPLE"] .. ": /qm way Elwynn Forest 42.1 65.9 Hogger")
        return
    end

    -- Parse: TomTom's /way ([#mapID] [zone] x y [title], Modules\Coordinates.lua, 2.73.0)
    local mapId, px, py, desc, err = self:ParseWay(args)
    if not (mapId and px and py) then
        print(L["MSG_PREFIX"] .. " " .. (err or L["MSG_INVALID_COORDS"]))
        return
    end
    local x, y = px * 100, py * 100

    -- Set waypoint
    local description = desc and desc ~= "" and desc or string.format(L["WAYPOINT"] .. " (%.1f, %.1f)", x, y)
    self.currentWaypoint = {
        questId = 0,
        objectiveIndex = 0,
        x = px,
        y = py,
        mapId = mapId,
        description = description,
        isManual = true,
    }
    self.manualWaypoint = true

    print(L["MSG_PREFIX"] .. " " .. string.format(L["MSG_WAYPOINT_SET"], x, y, description))
    self:UpdateArrow()
    self:WaypointSetDirectly()
end

-- ============================================================================
-- Event Handlers
-- ============================================================================

function addon:PLAYER_ENTERING_WORLD()
    -- A ghost logging in or reloading: the way back to the corpse, once the
    -- map knows where the player is
    self:ScheduleTimer(function() QM:RestoreCorpseWaypoint() end, 2)
    -- 2.79.3: the profile's places, not the game's per-character layout file;
    -- 2.79.4: looked at twice, for a place given late in the loading
    self:ScheduleTimer(function()
        if QM.RestoreTrackerPlace then pcall(QM.RestoreTrackerPlace, QM) end
        pcall(QM.ForgetLayoutCache, QM)
    end, 1)
    self:ScheduleTimer(function()
        if QM.RestoreTrackerPlace then pcall(QM.RestoreTrackerPlace, QM) end
    end, 4)

    -- Get current level
    local currentLevel = UnitLevel("player")
    QM.lastLevel = currentLevel

    -- Restore level start time from saved data (persistent across logins)
    -- We store the real-world timestamp when the level started
    local savedLevelData = QM.db.char.levelTimeData or {}

    if savedLevelData.level == currentLevel and savedLevelData.startTime then
        -- Same level - calculate elapsed time since level start
        local elapsedRealTime = time() - savedLevelData.startTime
        -- Convert to GetTime() base: current GetTime() minus elapsed seconds
        QM.levelStartTime = GetTime() - elapsedRealTime
    else
        -- New level or first login - start fresh and save
        QM.levelStartTime = GetTime()
        QM.db.char.levelTimeData = {
            level = currentLevel,
            startTime = time(),  -- Unix timestamp
        }
    end

    -- Apply all saved settings to frames
    self:ScheduleTimer(function()
        -- Apply settings after frames are created
        if QM.ApplyAllSettingsOnLoad then
            QM:ApplyAllSettingsOnLoad()
        end

        -- Hide the default Blizzard tracker if the user opted in
        if QM.ApplyBlizzardTrackerVisibility then
            QM:ApplyBlizzardTrackerVisibility()
        end

        QM:UpdateAllQuests()
        QM:UpdateTracker()
        QM:UpdateMapPins()
    end, 2)

    -- Startup message (only once per session)
    if not QM.startupMessageShown then
        QM.startupMessageShown = true
        self:ScheduleTimer(function()
            -- The greeting, unless switched off; the warnings below always
            if QM.db.profile.loginMessage ~= false then
                print(L["MSG_ADDON_LOADED"])
                print(L["MSG_TWITCH"])
                print(L["MSG_BUGS"])
            end

            -- The client loaded a database meant for another game version.
            -- Left unsaid, this looks like a broken addon: quests get tracked
            -- but every location belongs to a different version of the world.
            if QM.DB and QM.DB.HasFlavorMismatch and QM.DB:HasFlavorMismatch() then
                print(string.format(
                    "|cFFFF4444QuestMaster:|r this client loaded the |cFFFFD700%s|r database, but it needs the |cFFFFD700%s|r one.",
                    tostring(QM.DB.dataFlavor), tostring(QM.DB:GetExpectedDataFlavor())))
                print("|cFFFF4444QuestMaster:|r quest locations will be wrong. Your client does not")
                print("|cFFFF4444QuestMaster:|r recognise any of the shipped TOC files - type |cFFFFD700/qm db|r for details.")
            end
        end, 4)
    end
end

function addon:QUEST_ACCEPTED(event, arg1, arg2)
    -- Old clients pass (logIndex, questID), the modern engine (WoW Forever)
    -- only the quest ID. QM.QL.ResolveQuestEvent sorts out which.
    local questIndex, questId = QM.QL.ResolveQuestEvent(arg1, arg2)
    -- an offer taken is read to its end (Modules\Voice.lua)
    if QM.Voice and QM.Voice.OnQuestAccepted then pcall(QM.Voice.OnQuestAccepted, QM.Voice, questId) end

    local questTitle, questLevel
    if questIndex then
        local title, level, _, _, _, _, _, indexedId = GetQuestLogTitle(questIndex)
        questTitle = title
        questLevel = level
        questId = questId or indexedId
    end
    if not questTitle and questId and C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local ok, title = pcall(C_QuestLog.GetTitleForQuestID, questId)
        if ok then questTitle = title end
    end

    -- Fallback for clients where GetQuestLogTitle doesn't return questId.
    -- While the quest dialog is still open, GetQuestID is this quest.
    if not questId and questIndex and GetQuestID then
        SelectQuestLogEntry(questIndex)
        questId = GetQuestID()
    end

    -- Accepting is the one moment the player provably stands at the quest
    -- giver, so it is where a quest the database does not know gets a position.
    if questId and QM.Discovery then
        QM.Discovery:NoteAccepted(questId)
    end
    -- 3.14.0: the diary's story keeps the quest taken (Modules\DiaryStory.lua)
    if QM.Diary and QM.Diary.Story and questTitle then pcall(QM.Diary.Story.OnQuestAccepted, QM.Diary.Story, questTitle) end

    -- Recording a route: accepting is one of the four things that can be
    -- observed, and it happens at the quest giver, so the position is right.
    if questId and QM.Routes and QM.Routes.Author and QM.Routes.Author.recording then
        QM.Routes.Author:OnQuestAccepted(questId, questTitle)
    end
    -- 2.95.0: and always the character's own journey (Modules\Routes\Journey.lua)
    if questId and QM.Routes and QM.Routes.Journey then
        pcall(function() QM.Routes.Journey:OnQuestAccepted(questId, questTitle) end)
    end

    -- Taken without its breadcrumb (Questie's breadcrumb warning)
    if questId and QM.CheckBreadcrumb then pcall(QM.CheckBreadcrumb, QM, questId, questTitle) end
    -- An island quest of a later step: the Isle of Quel'Danas' choice moves on (TBC)
    if questId and QM.Events and QM.Events.FollowQuelDanas then pcall(QM.Events.FollowQuelDanas, QM.Events, questId) end

    -- Auto-track if enabled
    if QM.db.profile.tracker.autoTrack and questId then
        QM:TrackQuest(questId)
    end

    -- Start quest timer (save real time for persistence)
    if questId and QM.db.profile.questTimer.enabled then
        QM.questStartTimes[questId] = GetTime()
        QM.db.char.questStartTimes[questId] = time()
    end

    -- Announce quest accept
    if QM.db.profile.announce.accept and questTitle then
        -- 2.71.0: the quest as a link (clickable in the chat), also in the group's
        local shown = QM.QuestLinkText and QM:QuestLinkText(questId, questLevel, questTitle) or questTitle
        -- Print locally
        if QM.db.profile.announce.ownChat ~= false then
            print(string.format(L["MSG_PREFIX"] .. " " .. L["MSG_QUEST_ACCEPTED"] .. " %s", shown))
        end
        -- Send to chat channel (PARTY/GUILD work, SAY requires hardware event)
        -- 2.81.0: the quest as the group can read it (QM:GroupQuestText)
        local group = QM.GroupQuestText and QM:GroupQuestText(questId, questLevel, questTitle) or shown
        local send = QM.AnnounceQuest or QM.AnnounceToChannel
        send(QM, string.format(L["MSG_QUEST_ACCEPTED"] .. " %s", group),
            QM.db.profile.announce.acceptChannel or "PARTY")
    end

    -- Auto-share quest with party if enabled
    if QM.db.profile.auto.shareQuests and questIndex then
        local numParty = GetNumGroupMembers and GetNumGroupMembers() or (GetNumPartyMembers and GetNumPartyMembers() or 0)
        -- (3.12.2: not where the game keeps sharing to its own quest log - WoW Forever)
        if numParty > 0 and not (QM.QL and QM.QL.PushRefused and QM.QL.PushRefused()) then
            SelectQuestLogEntry(questIndex)
            if QuestLogPushQuest then
                QuestLogPushQuest()
            end
        end
    end

    -- Broadcast quest accepted to party
    if questId and questTitle then
        QM:BroadcastQuestAccepted(questId, questTitle)
    end

    -- Invalidate available quest pin cache (quest no longer available)
    if QM.InvalidateAvailableQuestCache then
        QM:InvalidateAvailableQuestCache()
    end

    -- A route's accept step is done by this event itself
    if questId and QM.Routes and QM.Routes.Engine and QM.Routes.Engine.OnQuestAccepted then
        QM.Routes.Engine:OnQuestAccepted(questId)
    end

    -- The client sends a new quest's objectives a moment later, and often with the names of
    -- what to kill or collect still missing ("0/1", or a bullet with no text) - without an
    -- event we hear (jooba_: "it only updates when I open the quest log"): scanned again
    QM._acceptedAt = GetTime and GetTime() or 0
    QM:WatchLateObjectives()
    ScheduleUpdate()
    -- Then on to the nearest next thing, as "Navigate" would
    QM:NavigateAfterQuestEvent()
end

-- QUEST_REMOVED can come before QUEST_TURNED_IN (Questie waits for the
-- same reason). By then the scan had taken the quest out of the list, and
-- the turn-in went into the history as "Unknown quest", level 0, no zone,
-- no time - and a route took it for an abandon and walked back. So the
-- quest is remembered a moment, and an abandon is only decided once no
-- turn-in came.
QM.removedQuests = {}
QM.recentTurnIns = {}
QM.ABANDON_DELAY = 2

-- The quest as it was in the log: still there, or just removed
function QM:QuestJustInLog(questId)
    local quest = self.activeQuests and self.activeQuests[questId]
    if quest then return quest end
    local removed = self.removedQuests[questId]
    return removed and removed.quest or nil
end

function QM:DecideAbandon(questId)
    local removed = self.removedQuests[questId]
    self.removedQuests[questId] = nil
    if not removed or removed.turnedIn then return end
    -- Taken again in the meantime: not abandoned after all
    local back = self.activeQuests and self.activeQuests[questId]
    if not back and C_QuestLog and C_QuestLog.IsOnQuest then
        local ok, onQuest = pcall(C_QuestLog.IsOnQuest, questId)
        back = ok and onQuest
    end
    if back then return end
    -- Abandoned: told to the group when asked for (Questie's questAnnounceAbandoned)
    local announce = self.db and self.db.profile and self.db.profile.announce
    if announce and announce.abandon and removed.quest and removed.quest.title then
        local shown = self.GroupQuestText and self:GroupQuestText(questId, removed.quest.level, removed.quest.title)
            or removed.quest.title
        local send = self.AnnounceQuest or self.AnnounceToChannel
        send(self, L["MSG_ABANDONED"] .. " " .. shown, announce.acceptChannel or "PARTY")
    end
    -- Abandoned: its timer goes; the saved start times only ever grew
    if self.questStartTimes then self.questStartTimes[questId] = nil end
    local saved = self.db and self.db.char and self.db.char.questStartTimes
    if saved and saved[questId] and saved[questId] <= removed.at then saved[questId] = nil end
    -- An abandon walks an active route back to the step that picks it up
    if self.Routes and self.Routes.Engine then
        self.Routes.Engine:OnQuestRemoved(questId)
    end
    -- 2.95.0: a dropped quest leaves no step in the shared journey
    if self.Routes and self.Routes.Journey then
        pcall(function() self.Routes.Journey:OnQuestAbandoned(questId) end)
    end
end

function addon:QUEST_REMOVED(event, questId)
    if QM.ForgetFocusQuest then QM:ForgetFocusQuest(questId) end
    QM:UntrackQuest(questId)
    if questId then
        local turnedInAt = QM.recentTurnIns[questId]
        QM.removedQuests[questId] = {
            quest = QM.activeQuests and QM.activeQuests[questId],
            startTime = QM.questStartTimes and QM.questStartTimes[questId],
            at = time(),
            -- the usual order: handed in a moment ago
            turnedIn = turnedInAt ~= nil and GetTime() - turnedInAt < 5,
        }
        if C_Timer and C_Timer.After then
            C_Timer.After(QM.ABANDON_DELAY, function() QM:DecideAbandon(questId) end)
        else
            QM:DecideAbandon(questId)
        end
    end

    -- Invalidate available quest pin cache (quest may be available again)
    if QM.InvalidateAvailableQuestCache then
        QM:InvalidateAvailableQuestCache()
    end
    ScheduleUpdate()
end

function addon:QUEST_LOG_UPDATE()
    -- The scan's own opening and closing of headers fires this event again;
    -- answering it scanned again, and again - a loop that kept redrawing the
    -- quest log. Real progress also comes with UNIT_QUEST_LOG_CHANGED.
    if QM._ownLogChangeAt and GetTime() - QM._ownLogChangeAt < QM.OWN_LOG_CHANGE then
        -- ... but a real change can come in the same moment: a second look (2.72.0)
        QM:FollowUpScan()
        return
    end
    -- Quest data first; tracker and arrow only if the scan finds a change
    ScheduleUpdate({quests = true, tracker = IF_CHANGED, arrow = IF_CHANGED})

    -- Broadcast updated quest list to party (throttled internally)
    QM:BroadcastQuestList()
end

function addon:QUEST_WATCH_UPDATE(event, arg1)
    -- The argument is a log index on old clients and a quest ID on the modern
    -- engine (WoW Forever). Only refresh the one quest when that is certain;
    -- the full scan below runs either way and is the authority.
    local questIndex = QM.QL.ResolveQuestEvent(arg1)
    if questIndex then
        QM:UpdateQuestObjectives(questIndex)
    end
    -- Objectives changed (e.g. the quest just completed): quest data, tracker
    -- and arrow. Runs at once unless an update ran a moment ago.
    ScheduleUpdate({quests = true, tracker = IF_CHANGED, arrow = IF_CHANGED})
    QM:FollowUpScan()
end

-- Party Quest Sync: receive addon messages from party members
function addon:CHAT_MSG_ADDON(event, prefix, message, channel, sender)
    QM:OnPartySyncMessage(prefix, message, channel, sender)
end

-- Party Quest Sync: handle group roster changes
function addon:GROUP_ROSTER_UPDATE()
    -- Joined, left, or someone new: Modules\PartySync.lua sorts it out (the
    -- whole quest list only goes out when someone joined, not on every change)
    QM:OnGroupRosterChanged()
    -- 2.75.0: someone joined or left: the group's marks beside the quests
    local sync = QM.db and QM.db.profile.partySync
    if sync and sync.enabled and sync.showPartyIndicator and QM.PartyMarksChanged
        and QM:PartyMarksChanged() then
        ScheduleUpdate({tracker = true})
    end
end

function addon:QUEST_TURNED_IN(event, questId, xpReward, moneyReward)
    -- Where a quest is handed in is not on any map: it is only ever learned by
    -- watching it happen once.
    if questId and QM.Discovery then
        QM.Discovery:NoteTurnedIn(questId)
    end

    -- Get quest info before untracking - also when QUEST_REMOVED came first
    local quest = questId and QM:QuestJustInLog(questId)
    local removed = questId and QM.removedQuests[questId]
    if removed then removed.turnedIn = true end
    if questId then QM.recentTurnIns[questId] = GetTime() end
    -- Never in the log (a child quest just handed in, "The Warsong Reports"):
    -- the client's title, else the database's - not "Unknown quest"
    local questTitle = quest and quest.title
    if not questTitle and questId and C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local ok, title = pcall(C_QuestLog.GetTitleForQuestID, questId)
        if ok and type(title) == "string" and title ~= "" then questTitle = title end
    end
    if not questTitle and questId and QM.DB and QM.DB.GetQuest then
        local dbQuest = QM.DB:GetQuest(questId)
        questTitle = dbQuest and dbQuest.title
    end
    questTitle = questTitle or L["UNKNOWN_QUEST"]

    -- A turn-in that we watched happen is the only proof that works for a
    -- repeatable quest, whose completed flag is cleared again afterwards. The
    -- engine records it here rather than asking the flag later.
    if questId and QM.Routes and QM.Routes.Engine then
        QM.Routes.Engine:OnQuestTurnedIn(questId)
    end
    if questId and QM.Routes and QM.Routes.Author and QM.Routes.Author.recording then
        QM.Routes.Author:OnQuestTurnedIn(questId, quest and quest.title)
    end
    if questId and QM.Routes and QM.Routes.Journey then
        pcall(function() QM.Routes.Journey:OnQuestTurnedIn(questId, quest and quest.title) end)
    end
    -- 3.10.0: the diary keeps the quest's name (Modules\DiaryRecords.lua)
    if questId and QM.Diary and QM.Diary.OnQuestTitle then
        pcall(QM.Diary.OnQuestTitle, QM.Diary, questId, questTitle)
    end
    local questLevel = quest and quest.level or 0

    -- Calculate quest duration for history
    local duration = 0
    local started = QM.questStartTimes[questId] or (removed and removed.startTime)
    if started then
        duration = GetTime() - started
    end

    -- Add to quest history
    if QM.db.profile.questHistory.enabled then
        QM:AddToQuestHistory(questId, questTitle, questLevel, xpReward or 0, duration)
    end

    -- Track best time for this quest
    if duration > 0 then
        QM:UpdateQuestBestTime(questId, questTitle, duration)
    end

    -- Track zone progress
    if quest then
        local zoneName = QM:GetQuestZone(quest)
        QM:UpdateZoneProgress(zoneName, questId)
    end

    -- Announce quest completion in chat (PARTY/GUILD work, SAY requires hardware event)
    if QM.db.profile.announce.complete then
        local shown = QM.GroupQuestText and QM:GroupQuestText(questId, questLevel, questTitle) or questTitle
        local sayMsg = L["MSG_QUEST_COMPLETED"] .. " " .. shown
        if duration > 60 then
            sayMsg = sayMsg .. " (" .. QM:FormatPlayTime(duration) .. ")"
        end
        local send = QM.AnnounceQuest or QM.AnnounceToChannel
        send(QM, sayMsg, QM.db.profile.announce.completeChannel or "PARTY")
    end

    -- Broadcast quest completion to party
    QM:BroadcastQuestComplete(questId, questTitle)

    -- Invalidate available quest pin cache
    if QM.InvalidateAvailableQuestCache then
        QM:InvalidateAvailableQuestCache()
    end

    -- Clear quest timer
    QM.questStartTimes[questId] = nil
    if QM.db.char.questStartTimes then
        QM.db.char.questStartTimes[questId] = nil
    end

    -- Track XP for XP/Hour
    if xpReward and xpReward > 0 and QM.db.char.xpData then
        QM.db.char.xpData.questsCompleted = (QM.db.char.xpData.questsCompleted or 0) + 1
        QM.db.char.xpData.xpGained = (QM.db.char.xpData.xpGained or 0) + xpReward
    end

    -- Track quest statistics
    if QM.db.profile.statistics.enabled then
        QM:TrackQuestCompletion(questId, questTitle, questLevel, xpReward or 0, duration, quest)
    end

    QM:UntrackQuest(questId)
    ScheduleUpdate()
    -- 3.27.0: and again in a second, for the quests the game completed with this one
    if QM.RecheckAfterTurnIn then QM:RecheckAfterTurnIn() end
    -- Then on to the nearest next thing - a follow-up quest too
    QM:NavigateAfterQuestEvent()
end

function addon:UNIT_QUEST_LOG_CHANGED(event, unit)
    if unit == "player" then
        -- Typically objective progress: tracker and arrow if the scan sees it
        ScheduleUpdate({quests = true, tracker = IF_CHANGED, arrow = IF_CHANGED})
        QM:FollowUpScan()
    elseif type(unit) == "string" and unit:find("^party%d") then
        -- 2.75.0: a member took or dropped a quest: the group's mark beside the quests
        -- (QM:PartyOnQuestCount), only where it shows
        local sync = QM.db and QM.db.profile.partySync
        if sync and sync.enabled and sync.showPartyIndicator and QM.PartyMarksChanged
            and QM:PartyMarksChanged() then
            ScheduleUpdate({tracker = true})
        end
    end
end

function addon:ZONE_CHANGED_NEW_AREA()
    -- Invalidate position cache on zone change
    QM:InvalidatePlayerPositionCache()
    -- Zone changed, update map pins
    QM:UpdateMapPins()
    QM:UpdateArrowTarget()
    -- Entering/leaving an instance changes the hide/minimize rules
    if QM.UpdateTrackerVisibility then QM:UpdateTrackerVisibility() end
    -- The guide plans one zone at a time, so a new zone means a new route
    if QM.Guide and QM.Guide.OnZoneChanged then QM.Guide:OnZoneChanged() end
    -- A new zone is also the moment to ask the client what it knows here
    if QM.Discovery and QM.Discovery.OnZoneChanged then QM.Discovery:OnZoneChanged() end
    -- An active route re-checks its current step, and starts or stops its
    -- position watch depending on whether that step is waiting on one
    if QM.Routes and QM.Routes.Engine then QM.Routes.Engine:OnZoneChanged() end
end

function addon:ZONE_CHANGED()
    -- Invalidate position cache on subzone change
    QM:InvalidatePlayerPositionCache()
    -- Subzone changed
    QM:UpdateArrowTarget()
end

-- The player's level - right after a level-up too: UnitLevel still gives
-- the old one when PLAYER_LEVEL_UP arrives, so the quests of the new level
-- were missing until something else asked again (Questie keeps the higher
-- of the two for the same reason)
function QM:PlayerLevel()
    local level = (UnitLevel and UnitLevel("player")) or 1
    return math.max(level, self.levelUpTo or 0)
end

function addon:PLAYER_LEVEL_UP(event, newLevel)
    -- Announce level up with time played at this level
    newLevel = tonumber(newLevel) or UnitLevel("player") or 1
    QM.levelUpTo = newLevel
    if QM.db.profile.announce.levelUp then
        -- Game time on the level just finished, from /played - never the
        -- session clock, which also counts time logged out. Unknown: no line.
        local levelTime = QM.LevelAnnounce and QM.LevelAnnounce:PlayedTimes(newLevel)

        -- Print to player's chat frame
        -- MSG_LEVEL_UP already names the level (it used to be followed by
        -- MSG_REACHED_LEVEL as well: two %d for one number, an error)
        print(L["MSG_PREFIX"] .. " " .. string.format(L["MSG_LEVEL_UP"], newLevel))
        if levelTime then
            print(string.format(L["MSG_PREFIX"] .. " " .. L["MSG_TIME_FROM_LEVEL"] .. " |cFFFFD700%s|r",
                newLevel - 1, newLevel, QM.LevelAnnounce.FormatTime(levelTime, true)))
        end
    end

    -- Emote / group / guild, as the player chose. A chat type the game
    -- refuses is left alone (LevelAnnounce keeps the list). Before the level
    -- timer moves on below.
    if QM.LevelAnnounce then
        QM.LevelAnnounce:OnLevelUp(newLevel)
    end

    -- Invalidate available quest pin cache (new quests may be available at new level)
    if QM.InvalidateAvailableQuestCache then
        QM:InvalidateAvailableQuestCache()
    end
    -- The guide plans with the new level's quests too: nothing else rebuilt
    -- it on a level-up
    if QM.Guide and QM.Guide.InvalidateScan then
        QM.Guide:InvalidateScan()
        if QM.Guide.Rebuild then QM.Guide:Rebuild(true) end
    end
    if QM.UpdateMapPins then QM:UpdateMapPins() end

    -- Reset timer for next level and save to database
    QM.lastLevel = newLevel
    QM.levelStartTime = GetTime()
    QM.db.char.levelTimeData = {
        level = newLevel,
        startTime = time(),  -- Unix timestamp when this level started
    }

    -- A route step can be gated on level, and levelling is the one thing that
    -- unblocks such a step without any quest log event happening. Without
    -- this, a player who dinged next to the step they were waiting for would
    -- keep seeing it greyed out until the next time they accepted or handed
    -- in something.
    if QM.Routes and QM.Routes.Engine then
        QM.Routes.Engine:OnLevelChanged()
    end
end

-- ============================================================================
-- Automation Event Handlers
-- ============================================================================

-- Accepting and handing in quests: Modules\AutoQuest.lua (with Questie's
-- list of NPCs and quests to leave alone)
-- The voice reads first (Modules\Voice.lua): the automation may close the window at once
local function VoiceSays(method)
    if QM.Voice and QM.Voice[method] then pcall(QM.Voice[method], QM.Voice) end
end
function addon:QUEST_DETAIL()
    -- 2.79.5 (Martinfort): the XP the game itself says this offer gives, for the map's tooltips
    if QM.NoteOfferXP then pcall(QM.NoteOfferXP, QM) end
    VoiceSays("OnQuestDetail")
    if QM.AutoQuest then QM.AutoQuest:OnQuestDetail() end
end
function addon:QUEST_PROGRESS() if QM.AutoQuest then QM.AutoQuest:OnQuestProgress() end end
function addon:QUEST_COMPLETE()
    VoiceSays("OnQuestComplete")
    if QM.AutoQuest then QM.AutoQuest:OnQuestComplete() end
end
function addon:GOSSIP_SHOW()
    -- What the NPC really offers, before anything is accepted from it
    if QM.OfferLearning then pcall(QM.OfferLearning.OnGossipShow, QM.OfferLearning) end
    VoiceSays("OnGossipShow")
    if QM.AutoQuest then QM.AutoQuest:OnGossipShow() end
end
function addon:QUEST_GREETING()
    if QM.OfferLearning then pcall(QM.OfferLearning.OnQuestGreeting, QM.OfferLearning) end
    VoiceSays("OnQuestGreeting")
    if QM.AutoQuest then QM.AutoQuest:OnQuestGreeting() end
end
function addon:GOSSIP_CLOSED()
    VoiceSays("OnGossipClosed")
    if QM.AutoQuest then QM.AutoQuest:OnWindowClosed() end
end
function addon:QUEST_FINISHED()
    VoiceSays("OnWindowClosed")
    if QM.AutoQuest then QM.AutoQuest:OnWindowClosed() end
end
function addon:PLAYER_LOGOUT() VoiceSays("OnLogout") end

-- ============================================================================
-- Dungeon Zone Detection
-- ============================================================================

-- Known TBC dungeon zone IDs (mapId -> dungeon name)
local DUNGEON_ZONES = {
    -- Classic Dungeons
    [1581] = "Deadmines",
    [1583] = "Blackfathom Deeps",
    [1584] = "Blackrock Depths",
    [1585] = "Blackrock Spire",
    [1580] = "Gnomeregan",
    [1586] = "Dire Maul",
    [1587] = "Maraudon",
    [1588] = "Uldaman",
    [1589] = "Razorfen Kraul",
    [1590] = "Razorfen Downs",
    [1591] = "Scarlet Monastery",
    [1592] = "Scholomance",
    [1593] = "Shadowfang Keep",
    [1594] = "Stratholme",
    [1595] = "Sunken Temple",
    [1596] = "Wailing Caverns",
    [1597] = "Zul'Farrak",
    -- TBC Dungeons
    [1944] = "Hellfire Ramparts",
    [1945] = "The Blood Furnace",
    [1946] = "The Shattered Halls",
    [1947] = "The Slave Pens",
    [1948] = "The Underbog",
    [1949] = "The Steamvault",
    [1950] = "Mana-Tombs",
    [1951] = "Auchenai Crypts",
    [1952] = "Sethekk Halls",
    [1953] = "Shadow Labyrinth",
    [1954] = "Old Hillsbrad Foothills",
    [1955] = "The Black Morass",
    [1956] = "The Mechanar",
    [1957] = "The Botanica",
    [1958] = "The Arcatraz",
    [1959] = "Magisters' Terrace",
    -- TBC Raids
    [1960] = "Karazhan",
    [1961] = "Gruul's Lair",
    [1962] = "Magtheridon's Lair",
    [1963] = "Serpentshrine Cavern",
    [1964] = "Tempest Keep",
    [1965] = "Hyjal Summit",
    [1966] = "Black Temple",
    [1967] = "Sunwell Plateau",
    [1968] = "Zul'Aman",
}

-- The creatures of a quest's objectives: the database's creature list and its
-- kill credit (several creatures for one line, 2.39.2). The kill credit's were
-- left out of the elite marks, the danger zones, the patrols and the dungeon tag.
function QM:QuestCreatureIds(dbQuest)
    local ids, seen = {}, {}
    local goals = type(dbQuest) == "table" and dbQuest.objectives
    if type(goals) ~= "table" then return ids end
    local function Add(id)
        if type(id) == "number" and not seen[id] then
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    for _, entry in ipairs(type(goals[1]) == "table" and goals[1] or {}) do
        Add(type(entry) == "table" and entry[1])
    end
    for _, credit in ipairs(type(goals[5]) == "table" and goals[5] or {}) do
        for _, id in ipairs(type(credit) == "table" and type(credit[1]) == "table" and credit[1] or {}) do
            Add(id)
        end
    end
    return ids
end

-- Reverse lookup: quest start NPC zone -> is it a dungeon?
function QM:IsQuestInDungeon(questId)
    if not QM.DB then return false end
    local dbQuest = QM.DB:GetQuest(questId)
    if not dbQuest then return false end

    -- Check if any quest objective creatures/objects are in dungeon zones
    if dbQuest.objectives then
        -- Check creature goals (goals[1] and the kill credit)
        do
            for _, npcId in ipairs(self:QuestCreatureIds(dbQuest)) do
                if npcId then
                    local spawns = QM.DB:GetNPCSpawnLocations(npcId)
                    if spawns then
                        for _, spawn in ipairs(spawns) do
                            if spawn.mapId and DUNGEON_ZONES[spawn.mapId] then
                                return true
                            end
                        end
                    end
                end
            end
        end
        -- Check object goals (goals[2])
        if dbQuest.objectives[2] then
            for _, goal in ipairs(dbQuest.objectives[2]) do
                local objId = goal[1]
                if objId then
                    local spawns = QM.DB:GetObjectSpawnLocations(objId)
                    if spawns then
                        for _, spawn in ipairs(spawns) do
                            if spawn.mapId and DUNGEON_ZONES[spawn.mapId] then
                                return true
                            end
                        end
                    end
                end
            end
        end
    end
    return false
end

-- Get dungeon name for a quest (if it's a dungeon quest)
function QM:GetQuestDungeonName(questId)
    if not QM.DB then return nil end
    local dbQuest = QM.DB:GetQuest(questId)
    if not dbQuest or not dbQuest.objectives then return nil end

    -- Check creature goals (and the kill credit)
    do
        for _, npcId in ipairs(self:QuestCreatureIds(dbQuest)) do
            if npcId then
                local spawns = QM.DB:GetNPCSpawnLocations(npcId)
                if spawns then
                    for _, spawn in ipairs(spawns) do
                        if spawn.mapId and DUNGEON_ZONES[spawn.mapId] then
                            return DUNGEON_ZONES[spawn.mapId]
                        end
                    end
                end
            end
        end
    end
    -- Check object goals
    if dbQuest.objectives[2] then
        for _, goal in ipairs(dbQuest.objectives[2]) do
            local objId = goal[1]
            if objId then
                local spawns = QM.DB:GetObjectSpawnLocations(objId)
                if spawns then
                    for _, spawn in ipairs(spawns) do
                        if spawn.mapId and DUNGEON_ZONES[spawn.mapId] then
                            return DUNGEON_ZONES[spawn.mapId]
                        end
                    end
                end
            end
        end
    end
    return nil
end

-- ============================================================================
-- Quest Management
-- ============================================================================

-- Is the game's quest log on screen? Then the scan leaves its headers alone:
-- every expand and collapse redraws the log and scrolls the quest text back
-- to the top (report: "every time I scroll down, it pops back up").
QM.QUEST_LOG_FRAMES = {"QuestLogFrame", "QuestLogDetailFrame", "QuestMapFrame"}
function QM:QuestLogOnScreen()
    for _, name in ipairs(QM.QUEST_LOG_FRAMES) do
        local frame = _G[name]
        if type(frame) == "table" and frame.IsVisible and frame:IsVisible() then return true end
    end
    return false
end

-- How long the quest log events the scan itself causes (by opening and
-- closing headers) are not answered with another scan
QM.OWN_LOG_CHANGE = 0.3

-- Everything the rest of the addon reads from a scan, as one string: the
-- same string twice means nothing changed
local function QuestLogSignature(quests)
    local ids = {}
    for id in pairs(quests) do ids[#ids + 1] = id end
    table.sort(ids)
    local parts = {}
    for _, id in ipairs(ids) do
        local quest = quests[id]
        parts[#parts + 1] = id .. "|" .. tostring(quest.isComplete) .. "|" .. tostring(quest.isFailed)
            .. "|" .. tostring(quest.title)
        for _, obj in ipairs(quest.objectives or {}) do
            parts[#parts + 1] = tostring(obj.text) .. (obj.finished and "+" or "-")
        end
    end
    return table.concat(parts, "\n")
end
QM.QuestLogSignature = QuestLogSignature

-- Objectives the client has not finished sending: no words (": 0/1", ""), or a quest taken a
-- moment ago with none at all. The scan runs again a few times, spaced out, until they are
-- there (or six tries are used up); a log that is complete costs nothing.
local function ObjectivesPending(quests)
    local recent = QM._acceptedAt and GetTime and (GetTime() - QM._acceptedAt) < 12
    for _, quest in pairs(quests) do
        if not quest.isComplete and not quest.isFailed then
            local objectives = quest.objectives or {}
            if #objectives == 0 then
                if recent then return true end
            else
                for _, obj in ipairs(objectives) do
                    local words = obj.description
                    if not obj.finished and (words == nil or tostring(words):gsub("%s", "") == "") then return true end
                end
            end
        end
    end
    return false
end
QM.ObjectivesPending = ObjectivesPending

function QM:WatchLateObjectives()
    if self._lateScanTimer or not (C_Timer and C_Timer.After) then return end
    self._lateScans = self._lateScans or 0
    if self._lateScans >= 6 then return end
    self._lateScanTimer = true
    C_Timer.After(1.5, function()
        QM._lateScanTimer = false
        QM._lateScans = QM._lateScans + 1
        -- as the quest log events ask: the tracker and the arrow only if the scan sees a change
        local flags = {quests = true, tracker = IF_CHANGED, arrow = IF_CHANGED}
        ScheduleUpdate(flags)
    end)
end

function QM:UpdateAllQuests()
    -- Re-entry guard: prevent double-wipe when ExpandQuestHeader triggers QUEST_LOG_UPDATE
    -- Safety: auto-reset after 2 seconds in case of Lua error during scan
    if self._scanningQuestLog then
        if self._scanStartTime and (GetTime() - self._scanStartTime) < 2 then
            return
        end
    end
    self._scanningQuestLog = true
    self._scanStartTime = GetTime()

    -- With the log open, quests under a collapsed header cannot be read
    -- without opening it: they keep what the last scan knew
    local logOpen = self:QuestLogOnScreen()
    local previous = nil
    if logOpen then
        previous = {}
        for id, quest in pairs(self.activeQuests) do previous[id] = quest end
    end

    wipe(self.activeQuests)
    wipe(self.questObjectives)

    -- Collapsed quest log headers hide their child quests from the API.
    -- We must expand all headers before scanning, then restore collapsed state.
    local collapsedHeaders = {}
    local needsRestore = false
    local numEntries = GetNumQuestLogEntries()

    -- Record which headers are collapsed (by title, since indices shift)
    if ExpandQuestHeader then
        for i = 1, numEntries do
            local title, _, _, isHeader, isCollapsed = GetQuestLogTitle(i)
            if isHeader and isCollapsed then
                collapsedHeaders[title] = true
                needsRestore = true
            end
        end

        if needsRestore and logOpen then
            -- The full scan follows when the log closes
            needsRestore = false
            self._scanAfterLogCloses = true
        end

        -- Expand all headers at once (index 0 = expand all)
        if needsRestore then
            self._ownLogChangeAt = GetTime()
            ExpandQuestHeader(0)
            numEntries = GetNumQuestLogEntries()

            -- Verify expansion worked; if not, expand individually
            if numEntries == 0 then
                numEntries = GetNumQuestLogEntries()
            end
        end
    end

    local currentHeaderZone = ""
    -- 2.72.0: the quests read, for their progress after the whole log is read (see below)
    local scanned = {}
    for i = 1, numEntries do
        local title, level, suggestedGroup, isHeader, isCollapsed, isComplete, frequency, questId = GetQuestLogTitle(i)

        if isHeader then
            -- Quest log headers are zone names - track for zone filter
            currentHeaderZone = title or ""
        end

        -- Fallback: if questId is nil, try to get it from SelectQuestLogEntry + GetQuestID
        if not isHeader and not questId then
            questId = QL.QuestIDAtIndex(i)
        end

        if not isHeader and questId and questId ~= 0 then
            -- Determine quest type from suggestedGroup
            local isDungeon = false
            local isRaid = false
            local isGroup = false
            if suggestedGroup then
                if type(suggestedGroup) == "string" then
                    local sg = suggestedGroup:lower()
                    if sg == "raid" then
                        isRaid = true
                    elseif sg == "dungeon" then
                        isDungeon = true
                        isGroup = true
                    elseif sg ~= "" then
                        isGroup = true
                    end
                elseif type(suggestedGroup) == "number" then
                    if suggestedGroup >= 5 then
                        isRaid = true
                    elseif suggestedGroup >= 2 then
                        isGroup = true
                        isDungeon = self:IsQuestInDungeon(questId)
                    end
                end
            end

            -- Corrected tags (Questie's list): a dungeon quest the client calls a
            -- plain one, an elite quest without its group tag...
            local isPvP = false
            local tag = self.GetQuestTag and self:GetQuestTag(questId)
            if tag == "dungeon" or tag == "heroic" then
                isDungeon, isGroup, isRaid = true, true, false
            elseif tag == "raid" then
                isRaid, isDungeon = true, false
            elseif tag == "elite" then
                isGroup = true
            elseif tag == "pvp" then
                isPvP = true
            end

            local quest = {
                id = questId,
                title = title,
                level = level,
                isPvP = isPvP,
                tag = tag,
                index = i,
                logIndex = i,
                -- The game's tri-state, read as it says: 1 done, -1 failed,
                -- nil running. A failed quest used to ride along as -1,
                -- which is true in Lua: it was listed as ready to hand in.
                isComplete = (isComplete ~= -1) and isComplete or nil,
                isFailed = (isComplete == -1) or nil,
                -- How often the quest can be done: 1 (or nil) is a normal
                -- one-off, 2 is daily, 3 is weekly. It was read from the quest
                -- log above and thrown away; a route needs it, because a
                -- repeating quest must not be treated as finished just
                -- because the character turned it in on a previous run.
                frequency = tonumber(frequency),
                suggestedGroup = suggestedGroup or 0,
                isDungeon = isDungeon,
                isRaid = isRaid,
                isGroup = isGroup,
                zone = currentHeaderZone,
                objectives = {},
            }

            -- Get objectives
            local numObjectives = GetNumQuestLeaderBoards(i)
            for j = 1, numObjectives do
                local text, objectiveType, finished = GetQuestLogLeaderBoard(j, i)
                if text then
                    local current, required, description = self:ParseObjectiveText(text)
                    current = self:ObjectiveCount(current, required, finished)

                    table.insert(quest.objectives, {
                        index = j,
                        text = text,
                        type = objectiveType,
                        finished = finished,
                        current = current,
                        required = required,
                        description = description,
                    })
                end
            end

            self.activeQuests[questId] = quest
            self.questObjectives[questId] = quest.objectives
            scanned[#scanned + 1] = quest
        end
    end

    -- Progress changes (sounds, announcements, the arrow moving on): after the whole log is
    -- read, one quest at a time, each protected. 2.72.0 (minimalmilktea: "it stops counting
    -- when I fulfil the objectives", right again after a reload): it ran in the middle of the
    -- scan, so an error in what an objective done sets off broke the scan there - every quest
    -- after it kept its old numbers - and the arrow chose its next target from half a log.
    local caught = self.CaughtError or function(e) if self.NoteError then self:NoteError(e) end return e end
    for _, quest in ipairs(scanned) do
        local ok, err = xpcall(function() return self:CheckQuestProgress(quest.id, quest) end, caught)
        if not ok then
            local handler = geterrorhandler and geterrorhandler()
            if handler then pcall(handler, err) end
        end
    end

    -- Quests under a header the open log keeps collapsed: as last known,
    -- while the client still has them
    if previous then
        local onQuest = C_QuestLog and C_QuestLog.IsOnQuest
        for id, quest in pairs(previous) do
            if not self.activeQuests[id] and collapsedHeaders[quest.zone or ""] then
                local ok, still = true, true
                if onQuest then ok, still = pcall(onQuest, id) end
                if not ok or still ~= false then self.activeQuests[id] = quest end
            end
        end
    end

    -- Restore originally collapsed headers
    if needsRestore and CollapseQuestHeader then
        self._ownLogChangeAt = GetTime()
        numEntries = GetNumQuestLogEntries()
        for i = numEntries, 1, -1 do
            local title, _, _, isHeader = GetQuestLogTitle(i)
            if isHeader and collapsedHeaders[title] then
                CollapseQuestHeader(i)
            end
        end
    end

    self._scanningQuestLog = false

    -- Nothing changed since the last scan: nothing below has anything new to
    -- do. Most quest log events are like this.
    if ObjectivesPending(self.activeQuests) then
        self:WatchLateObjectives()
    else
        self._lateScans = 0
    end
    local signature = QuestLogSignature(self.activeQuests)
    self.questLogChanged = signature ~= self._questLogSignature
    self._questLogSignature = signature
    if self.perf then
        self.perf.scans = self.perf.scans + 1
        if not self.questLogChanged then self.perf.unchanged = self.perf.unchanged + 1 end
    end
    if not self.questLogChanged then return end

    -- Objectives changed: refresh the nameplate lookup and any visible plates
    if self.RebuildNameplateLookup then
        self:RebuildNameplateLookup()
        self:UpdateNameplateProgress()
    end

    -- Objectives just changed, so this is the cheapest moment to note what the
    -- client says about quests the bundled database is missing. Throttled.
    if self.Discovery then
        self.Discovery:ScanQuestLog()
    end

    -- Same event drives the guide: a step is finished by the quest log, never
    -- by a timer, so this is where it advances.
    if self.Guide and self.Guide.OnQuestLogChanged then
        self.Guide:OnQuestLogChanged()
    end

    -- And the same for an imported route. This is the only place the route
    -- engine hears about quest state at all - it has no timer of its own for
    -- it, and no scan over its steps: it re-checks the current step and moves
    -- on if that one is finished.
    if self.Routes and self.Routes.Engine then
        self.Routes.Engine:OnQuestLogChanged()
    end
end

-- The objective's words without its count: no spaces around them, no colon
-- left at the end - French writes "tuée : 4/10", Chinese and Japanese a
-- full-width colon ("：", three bytes)
local FULLWIDTH_COLON = "\239\188\154"
local function CleanDescription(text)
    text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local changed = true
    while changed do
        changed = false
        if text:sub(-1) == ":" then text = text:sub(1, -2); changed = true end
        if text:sub(-#FULLWIDTH_COLON) == FULLWIDTH_COLON then text = text:sub(1, -#FULLWIDTH_COLON - 1); changed = true end
        if text:sub(1, #FULLWIDTH_COLON) == FULLWIDTH_COLON then text = text:sub(#FULLWIDTH_COLON + 1); changed = true end
        if text:sub(1, 1) == ":" then text = text:sub(2); changed = true end
        text = text:gsub("^%s+", ""):gsub("%s+$", "")
    end
    return text
end

function QM:ParseObjectiveText(text)
    if not text then return nil, nil, text end

    local current, required, description

    -- "3/8 Kill Boars"
    current, required, description = text:match("^(%d+)/(%d+)%s+(.+)")
    if not current then
        -- "Boars slain: 3/8", "Eber getötet: 3/8", "tuée : 3/8", "野猪：3/8"
        description, current, required = text:match("^(.-)%s*:%s*(%d+)/(%d+)%s*$")
        if not current then
            description, current, required = text:match("^(.-)%s*" .. FULLWIDTH_COLON .. "%s*(%d+)/(%d+)%s*$")
        end
    end
    if not current then
        -- "Description (3/8)"
        description, current, required = text:match("(.+)%s*%((%d+)/(%d+)%)")
    end
    if not current then
        -- Any 3/8 in the text
        current, required = text:match("(%d+)/(%d+)")
        if current then description = text:gsub("%s*%d+/%d+", "", 1) end
    end
    if not current then return nil, nil, text end

    description = CleanDescription(description)
    if description == "" then description = text end
    return tonumber(current), tonumber(required), description
end

function QM:UpdateQuestObjectives(questIndex)
    local title, level, suggestedGroup, isHeader, isCollapsed, isComplete, frequency, questId = GetQuestLogTitle(questIndex)

    -- No entry at this index: nothing to update. Without this, the fallback
    -- below asked for "the selected quest" and rewrote a different quest's
    -- objectives with those of an empty slot.
    if not title then return end

    -- Fallback for clients where GetQuestLogTitle doesn't return questId
    if not isHeader and not questId then
        questId = QL.QuestIDAtIndex(questIndex)
    end

    if not isHeader and questId and self.activeQuests[questId] then
        local quest = self.activeQuests[questId]
        quest.isComplete = (isComplete ~= -1) and isComplete or nil
        quest.isFailed = (isComplete == -1) or nil
        wipe(quest.objectives)

        local numObjectives = GetNumQuestLeaderBoards(questIndex)
        for j = 1, numObjectives do
            local text, objectiveType, finished = GetQuestLogLeaderBoard(j, questIndex)
            if text then
                local current, required, description = self:ParseObjectiveText(text)
                    current = self:ObjectiveCount(current, required, finished)

                table.insert(quest.objectives, {
                    index = j,
                    text = text,
                    type = objectiveType,
                    finished = finished,
                    current = current,
                    required = required,
                    description = description,
                })
            end
        end

        self.questObjectives[questId] = quest.objectives

        -- Invalidate location cache for this quest
        if self.InvalidateQuestLocationCache then
            self:InvalidateQuestLocationCache(questId)
        end
    end
end

-- WoW Forever reports some objectives as 1/1 while not finished; the count
-- goes up only when the objective really is done. Shown as 0/1 then (a fact
-- from Questie's QuestieQuest.lua, which corrects it the same way).
function QM:ObjectiveCount(current, required, finished)
    if current == 1 and required == 1 and not finished then return 0 end
    return current
end

function QM:TrackQuest(questId)
    if not self.trackedQuestIds[questId] then
        self.trackedQuestIds[questId] = true
        self.db.char.trackedQuests[questId] = true
    end
end

function QM:UntrackQuest(questId)
    self.trackedQuestIds[questId] = nil
    self.db.char.trackedQuests[questId] = nil

    -- Clear waypoint if this quest was targeted. Through ClearWaypoint, which the world marker listens
    -- to: it takes our point out of the game's navigation too (jooba_: the marker stayed on the screen
    -- where it was after the last quest was untracked)
    if self.currentWaypoint and self.currentWaypoint.questId == questId then
        self:ClearWaypoint()
    end
end

function QM:IsQuestTracked(questId)
    return self.trackedQuestIds[questId] or false
end

function QM:SetWaypoint(questId, objectiveIndex, x, y, mapId, description, isManual, source)
    -- Validate coordinates
    if not x or not y or not mapId then
        return false
    end

    -- Validate coordinate ranges (0-100 for zone coordinates)
    if x < 0 or x > 100 or y < 0 or y > 100 then
        return false
    end

    -- Validate mapId is a valid number
    if type(mapId) ~= "number" or mapId <= 0 then
        return false
    end

    -- The player cleared the marker: only a target the player chooses sets a
    -- waypoint again. The guide, the arrow's own choice and the quest events
    -- wait (Crutchie: "clearing the waypoint immediately returns").
    if self.waypointCleared then
        if not isManual then return false end
        self.waypointCleared = nil
        -- ... and no longer remembered for the next login
        if self.db and self.db.char then self.db.char.markerCleared = nil end
    end

    -- On the way back to the corpse the guide and the quest events wait; a
    -- target the player picks replaces it and stays after the resurrection
    local wp = self.currentWaypoint
    if self.corpseWaypointSet and wp and wp.isCorpse then
        if not isManual then return false end
        self.corpseWaypointSet = false
        self.previousWaypoint, self.previousManual = nil, nil
    end

    self.currentWaypoint = {
        questId = questId,
        objectiveIndex = objectiveIndex,
        x = x,
        y = y,
        mapId = mapId,
        description = description or L["QUEST_OBJECTIVE"],
        -- Set before the arrow and map hooks see it. Index zero alone also means turn-in.
        source = isManual and source or nil,
    }

    -- Mark as manual waypoint if user clicked on map/tracker
    -- This prevents auto-select from overriding it
    self.manualWaypoint = isManual or false

    self:UpdateArrow()
    -- Mark the arrow's quest in the tracker. Only repainted: laying the list
    -- out again moved rows under the mouse, and the next click on a quest or
    -- an objective went astray.
    if self.RefreshTrackerHighlight then
        self:RefreshTrackerHighlight()
    elseif self.UpdateTracker then
        self:UpdateTracker()
    end

    return true
end

function QM:ClearWaypoint()
    self.currentWaypoint = nil
    self.manualWaypoint = false
    self:UpdateArrow()
    if self.RefreshTrackerHighlight then self:RefreshTrackerHighlight() end
end

-- The player clears the marker (key binding, right-click on the pin, the
-- minimap button, the settings): the arrow's target, our pin on the map and
-- the game's own navigation go, and nothing puts them back until the player
-- chooses a new target.
function QM:ClearMarker(silent)
    self.waypointCleared = true
    -- Remembered across /reload and a new login: the game keeps its own
    -- waypoint and tracked quest over a reload, and the arrow chose a target
    -- again - "the pin is back" (Crutchie's Tweaks keeps the same flag)
    if self.db and self.db.char then
        self.db.char.markerCleared = true
        self.db.char.savedWaypoint = nil
    end
    self:ClearWaypoint()
    if not silent then print(L["MSG_PREFIX"] .. " " .. L["MSG_MARKER_CLEARED"]) end
end

function QM:ResetFramePositions()
    -- Reset arrow position
    self.db.profile.arrow.x = 0
    self.db.profile.arrow.y = -150
    self.db.profile.arrow.point = "TOP"

    -- Reset tracker position
    self.db.profile.tracker.x = -20
    self.db.profile.tracker.y = -200
    self.db.profile.tracker.point = "TOPRIGHT"

    -- Every window back to the size it was made with (2.30.0: they can all be resized)
    if self.UI and self.UI.ForgetWindowSizes then self.UI.ForgetWindowSizes() end

    -- The voice's bar back above the action bars (Modules\Voice.lua)
    if self.db.profile.voice then self.db.profile.voice.bar = nil end
    if self.Voice and self.Voice.PlaceBar then self.Voice:PlaceBar() end

    -- Update frames
    self:UpdateArrowSettings()
    self:UpdateTrackerSettings()
end

-- ============================================================================
-- Utility Functions
-- ============================================================================

-- Player position cache (reduces C_Map calls by ~90%)
local cachedPlayerX, cachedPlayerY, cachedPlayerMapId
local lastPlayerPosUpdate = 0
local PLAYER_POS_CACHE_TTL = 0.15  -- Update every 0.15 seconds max

-- World coordinate cache for static target locations (avoids repeated HBD conversions)
local worldCoordCache = {}
local worldCoordCount = 0
-- Past this many remembered places the cache starts over (the places in use
-- are measured again at once): it used to keep every point ever measured
local WORLD_COORD_LIMIT = 3000

-- Player world coordinate cache (same within a single update cycle)
local cachedPlayerWorldX, cachedPlayerWorldY, lastPlayerWorldUpdate = nil, nil, 0
local cachedPlayerInstance = nil

function QM:GetPlayerPosition(forceRefresh)
    local now = GetTime()

    -- Return cached position if still valid
    if not forceRefresh and cachedPlayerX and (now - lastPlayerPosUpdate) < PLAYER_POS_CACHE_TTL then
        return cachedPlayerX, cachedPlayerY, cachedPlayerMapId
    end

    -- Refresh cache
    local mapId = C_Map.GetBestMapForUnit("player")
    -- 3.12.2: a hidden (secret) or no map ID is no map (WoW Forever: "bad argument #1" to GetPlayerMapPosition)
    if not mapId or (issecretvalue and issecretvalue(mapId)) or type(mapId) ~= "number" then return nil, nil, nil end

    local okPos, position = pcall(C_Map.GetPlayerMapPosition, mapId, "player")
    if not okPos or not position or (issecretvalue and issecretvalue(position)) then return nil, nil, mapId end

    -- Update cache
    cachedPlayerX, cachedPlayerY, cachedPlayerMapId = position.x, position.y, mapId
    lastPlayerPosUpdate = now

    return cachedPlayerX, cachedPlayerY, cachedPlayerMapId
end

-- Invalidate player position cache (call on zone change)
function QM:InvalidatePlayerPositionCache()
    cachedPlayerX, cachedPlayerY, cachedPlayerMapId = nil, nil, nil
    cachedPlayerWorldX, cachedPlayerWorldY, cachedPlayerInstance = nil, nil, nil
    lastPlayerPosUpdate = 0
    lastPlayerWorldUpdate = 0
end

function QM:GetDistanceToPoint(x, y, mapId)
    if not x or not y or not mapId then return nil end

    local playerX, playerY, playerMapId = self:GetPlayerPosition()
    if not playerX or not playerY then return nil end

    -- Cache player world coordinates within same update cycle
    local now = lastPlayerPosUpdate  -- Use same timestamp as position cache
    if now ~= lastPlayerWorldUpdate or not cachedPlayerWorldX then
        cachedPlayerWorldX, cachedPlayerWorldY, cachedPlayerInstance = HBD:GetWorldCoordinatesFromZone(playerX, playerY, playerMapId)
        lastPlayerWorldUpdate = now
    end
    if not cachedPlayerWorldX then return nil end

    -- Cache world coordinates for static target locations
    local cacheKey = mapId * 100000000 + math.floor(x * 10000) * 10000 + math.floor(y * 10000)
    local cached = worldCoordCache[cacheKey]
    local targetWorldX, targetWorldY, targetInstance
    if cached then
        targetWorldX, targetWorldY, targetInstance = cached[1], cached[2], cached[3]
    else
        targetWorldX, targetWorldY, targetInstance = HBD:GetWorldCoordinatesFromZone(x, y, mapId)
        if targetWorldX then
            if worldCoordCount >= WORLD_COORD_LIMIT then
                worldCoordCache = {}
                worldCoordCount = 0
            end
            worldCoordCache[cacheKey] = {targetWorldX, targetWorldY, targetInstance}
            worldCoordCount = worldCoordCount + 1
        end
    end

    if not targetWorldX then return nil end
    -- Another continent: no distance. World coordinates of two continents
    -- overlap, and a point in Kalimdor measured from the Eastern Kingdoms
    -- came out "near" (HereBeDragons' own GetZoneDistance says nil too).
    if targetInstance ~= cachedPlayerInstance then return nil end

    -- Inline distance calculation (avoid HBD function call overhead)
    local dx = cachedPlayerWorldX - targetWorldX
    local dy = cachedPlayerWorldY - targetWorldY
    return (dx * dx + dy * dy) ^ 0.5
end

function QM:GetAngleToPoint(x, y, mapId)
    if not x or not y or not mapId then return nil end

    local playerX, playerY, playerMapId = self:GetPlayerPosition()
    if not playerX or not playerY then return nil end

    local playerWorldX, playerWorldY, playerInstance = HBD:GetWorldCoordinatesFromZone(playerX, playerY, playerMapId)
    local targetWorldX, targetWorldY, targetInstance = HBD:GetWorldCoordinatesFromZone(x, y, mapId)

    if not playerWorldX or not targetWorldX then return nil end
    if playerInstance ~= targetInstance then return nil end   -- another continent

    local angle = math.atan2(targetWorldY - playerWorldY, targetWorldX - playerWorldX)
    return angle
end

-- Yards or meters, in the game: the arrow's right-click menu, the tracker's view menu, the
-- settings and /qm units all come here
function QM:DistanceInMeters()
    return self.db and self.db.profile.arrow.distanceUnit == "meters"
end

function QM:SetDistanceUnit(unit)
    if unit ~= "yards" and unit ~= "meters" then return false end
    self.db.profile.arrow.distanceUnit = unit
    if self.UpdateArrowSettings then self:UpdateArrowSettings() end
    if self.UpdateTracker then self:UpdateTracker() end
    return true
end

function QM:ToggleDistanceUnit()
    return self:SetDistanceUnit(self:DistanceInMeters() and "yards" or "meters")
end

function QM:FormatDistance(yards, compact)
    if not yards then return "?" end

    local unit = self.db and self.db.profile.arrow.distanceUnit or "yards"

    if unit == "meters" then
        local value = yards * 0.9144 -- Convert yards to meters
        if compact and value >= 1000 then
            -- kilometres (2.32.0): a thousand metres with a k before the m read as a typo
            return string.format("%.1f k%s", value / 1000, L and L["METERS"] or "m")
        end
        return string.format("%.0f %s", value, L and L["METERS"] or "m")
    else
        -- The language's word for yards here too: several clients call yards
        -- "m" themselves (German, French, Spanish, Russian), and 1.0k yd
        -- stood beside 232 m
        if compact and yards >= 1000 then
            return string.format("%.1fk %s", yards / 1000, L and L["YARDS"] or "yd")
        end
        return string.format("%.0f %s", yards, L and L["YARDS"] or "yd")
    end
end

-- Get color based on distance (consolidated from Tracker:GetDistanceColor)
function QM:GetDistanceColor(yards)
    if not yards then return 0.6, 0.6, 0.6 end
    if yards < 50 then
        return 0.3, 1, 0.3      -- Green - very close
    elseif yards < 150 then
        return 0.6, 1, 0.3      -- Yellow-green - close
    elseif yards < 500 then
        return 1, 0.9, 0.3      -- Yellow - medium
    elseif yards < 1000 then
        return 1, 0.6, 0.2      -- Orange - far
    else
        return 0.8, 0.4, 0.2    -- Red-orange - very far
    end
end

function QM:FormatPlayTime(seconds)
    if not seconds or seconds < 0 then return "0s" end

    local hours = math.floor(seconds / 3600)
    local mins = math.floor((seconds % 3600) / 60)
    local secs = math.floor(seconds % 60)

    if hours > 0 then
        return string.format("%dh %dm %ds", hours, mins, secs)
    elseif mins > 0 then
        return string.format("%dm %ds", mins, secs)
    else
        return string.format("%ds", secs)
    end
end

-- Format time for level up announcements (hours and minutes only)
function QM:FormatLevelUpTime(seconds)
    if not seconds or seconds < 0 then return "0 min" end

    local hours = math.floor(seconds / 3600)
    local mins = math.floor((seconds % 3600) / 60)

    if hours > 0 then
        if mins > 0 then
            return string.format("%dh %dmin", hours, mins)
        else
            return string.format("%dh", hours)
        end
    else
        return string.format("%d min", mins)
    end
end

-- Format large numbers with k/m suffix
function QM:FormatNumber(num)
    if not num then return "0" end
    if num >= 1000000 then
        return string.format("%.1fm", num / 1000000)
    elseif num >= 1000 then
        return string.format("%.1fk", num / 1000)
    else
        return tostring(math.floor(num))
    end
end

-- Get color code for reputation standing
function QM:GetStandingColor(standingId)
    local colors = {
        [1] = "|cFFCC0000",  -- Hated (red)
        [2] = "|cFFFF0000",  -- Hostile (red)
        [3] = "|cFFFF4400",  -- Unfriendly (orange-red)
        [4] = "|cFFFFFF00",  -- Neutral (yellow)
        [5] = "|cFF00FF00",  -- Friendly (green)
        [6] = "|cFF00FF88",  -- Honored (teal)
        [7] = "|cFF00AAFF",  -- Revered (blue)
        [8] = "|cFFFF00FF",  -- Exalted (purple/magenta)
    }
    return colors[standingId] or "|cFFFFFFFF"
end

-- Difficulty color cache (invalidated on level up)
local difficultyColorCache = {}
local cachedPlayerLevel = 0

-- Invalidate difficulty color cache (call on level up)
function QM:InvalidateDifficultyColorCache()
    wipe(difficultyColorCache)
    cachedPlayerLevel = 0
end

-- Unified quest difficulty color function (with caching)
-- WoW Forever says itself how hard each quest is for the player
-- (C_PlayerInfo.GetContentDifficultyQuestForPlayer, once the quest's data is
-- cached - before that it says "fair" for any quest). That wins over the
-- estimate from the level, in the same colours (Questie 12.0.4: "Match Forever
-- quest difficulty colors"). Other clients, or no answer: the level, as before.
local nativeColours
local function NativeDifficultyColour(questId)
    if not (QM.isForever and type(questId) == "number" and questId > 0 and C_PlayerInfo
            and C_PlayerInfo.GetContentDifficultyQuestForPlayer and HaveQuestData
            and Enum and Enum.RelativeContentDifficulty) then
        return nil
    end
    local okData, cached = pcall(HaveQuestData, questId)
    if not (okData and cached) then return nil end
    local ok, difficulty = pcall(C_PlayerInfo.GetContentDifficultyQuestForPlayer, questId)
    if not ok or type(difficulty) ~= "number" then return nil end
    if not nativeColours then
        local E = Enum.RelativeContentDifficulty
        nativeColours = {}
        local function Put(name, colour) if type(E[name]) == "number" then nativeColours[E[name]] = colour end end
        Put("Impossible", {r = 1, g = 0.1, b = 0.1})
        Put("Difficult", {r = 1, g = 0.5, b = 0.25})
        Put("Fair", {r = 1, g = 1, b = 0})
        Put("Easy", {r = 0.25, g = 0.75, b = 0.25})
        Put("Trivial", {r = 0.5, g = 0.5, b = 0.5})
    end
    return nativeColours[difficulty]
end
QM.NativeDifficultyColour = NativeDifficultyColour

function QM:GetQuestDifficultyColor(questLevel, questId)
    local native = NativeDifficultyColour(questId)
    if native then return native end
    local playerLevel = UnitLevel("player")

    -- Invalidate cache if player leveled up
    if playerLevel ~= cachedPlayerLevel then
        wipe(difficultyColorCache)
        cachedPlayerLevel = playerLevel
    end

    -- Return cached color if available
    local cacheKey = questLevel or 0
    if difficultyColorCache[cacheKey] then
        return difficultyColorCache[cacheKey]
    end

    -- Calculate color
    local diff = (questLevel or playerLevel) - playerLevel
    -- Through the compatibility layer: WoW Forever has no GetQuestGreenRange.
    local greenRange = (QM.QL and QM.QL.GetQuestGreenRange and QM.QL.GetQuestGreenRange()) or 8
    local color

    if diff >= 5 then
        color = {r = 1, g = 0.1, b = 0.1}      -- Red
    elseif diff >= 3 then
        color = {r = 1, g = 0.5, b = 0.25}     -- Orange
    elseif diff >= -2 then
        color = {r = 1, g = 1, b = 0}          -- Yellow
    elseif diff >= -greenRange then
        color = {r = 0.25, g = 0.75, b = 0.25} -- Green
    else
        color = {r = 0.5, g = 0.5, b = 0.5}    -- Gray
    end

    -- Cache and return
    difficultyColorCache[cacheKey] = color
    return color
end

-- Wrapper for backwards compatibility (returns r,g,b instead of table)
-- QM:GetQuestColor lives in Modules\QuestTracker.lua (it also honours the
-- "colour by difficulty" setting); a second copy here was always replaced by
-- that one at load.

function QM:GetObjectiveIcon(objectiveType)
    if objectiveType == "monster" or objectiveType == "kill" then
        return "Interface\\AddOns\\QuestMaster\\Media\\Icons\\mark_axe"
    elseif objectiveType == "item" or objectiveType == "loot" then
        return "Interface\\AddOns\\QuestMaster\\Media\\Icons\\mark_bag"
    elseif objectiveType == "object" then
        return "Interface\\AddOns\\QuestMaster\\Media\\Icons\\mark_gear"
    elseif objectiveType == "event" then
        return "Interface\\AddOns\\QuestMaster\\Media\\Icons\\go"
    else
        return "Interface\\AddOns\\QuestMaster\\Media\\Icons\\help"
    end
end

-- ============================================================================
-- Sound Functions
-- ============================================================================

-- Sound file IDs for different events
local SOUNDS = {
    progress = SOUNDKIT.UI_BONUS_EVENT_SYSTEM_VIGNETTES or 888,   -- Quest progress
    complete = SOUNDKIT.ALARM_CLOCK_WARNING_3 or 12867,           -- Quest ready to turn in
    objectiveComplete = SOUNDKIT.UI_QUEST_ROLLING_FORWARD_01 or 618, -- Objective done
    itemStart = SOUNDKIT.IG_QUEST_LIST_OPEN or 875,               -- An item that starts a quest (3.29.0)
}

-- Sounds to choose from (Settings > General > Sounds), as Questie offers them (Modules\Sounds.lua,
-- Questie - GPL-3.0): the game's sound files by their file ID, those that are in every client
-- QuestMaster runs on. "default" is QuestMaster's own sound for the event.
-- {saved name, file ID, words}: the words a key of the locale files, or a race (its ID, as
-- C_CreatureInfo names it in the client's language) and male / female. The saved name never changes.
QM.SOUND_CHOICES = {
    {"default", nil, {key = "SOUND_DEFAULT"}},
    {"Quest complete (Peon)", 558132, {key = "SOUND_QUEST_PEON"}}, {"Quest complete (game)", 567439, {key = "SOUND_QUEST_GAME"}},
    {"Quest update", 567516, {key = "SOUND_QUEST_UPDATE"}}, {"Map ping", 567416, {key = "SOUND_MAP_PING"}},
    {"Window open", 567482, {key = "SOUND_WINDOW_OPEN"}}, {"Window close", 567499, {key = "SOUND_WINDOW_CLOSE"}},
    {"Bell toll (Alliance)", 566564, {key = "SOUND_BELL_ALLIANCE"}}, {"Bell toll (Horde)", 565853, {key = "SOUND_BELL_HORDE"}},
    {"Simon chime", 566076, {key = "SOUND_SIMON"}}, {"War drums", 567275, {key = "SOUND_WAR_DRUMS"}},
    {"Zug zug", 557827, {key = "SOUND_ZUG_ZUG"}},
    {"Human male", 540703, {race = 1, name = "Human"}}, {"Human female", 540654, {race = 1, name = "Human", female = true}},
    {"Dwarf male", 540042, {race = 3, name = "Dwarf"}}, {"Dwarf female", 539981, {race = 3, name = "Dwarf", female = true}},
    {"Gnome male", 540512, {race = 7, name = "Gnome"}}, {"Gnome female", 540432, {race = 7, name = "Gnome", female = true}},
    {"Night elf male", 541085, {race = 4, name = "Night Elf"}}, {"Night elf female", 541031, {race = 4, name = "Night Elf", female = true}},
    {"Orc male", 541401, {race = 2, name = "Orc"}}, {"Orc female", 541317, {race = 2, name = "Orc", female = true}},
    {"Troll male", 543307, {race = 8, name = "Troll"}}, {"Troll female", 543273, {race = 8, name = "Troll", female = true}},
    {"Tauren male", 561484, {race = 6, name = "Tauren"}}, {"Tauren female", 542997, {race = 6, name = "Tauren", female = true}},
    {"Undead male", 542775, {race = 5, name = "Undead"}}, {"Undead female", 542684, {race = 5, name = "Undead", female = true}},
}

-- What the settings show for a choice, in the player's language
function QM:SoundChoiceLabel(entry)
    local words = entry and entry[3]
    if not words then return entry and entry[1] or "?" end
    local L = self.L
    if words.key then return L[words.key] end
    local race = words.name
    if words.race and C_CreatureInfo and C_CreatureInfo.GetRaceInfo then
        local ok, info = pcall(C_CreatureInfo.GetRaceInfo, words.race)
        if ok and type(info) == "table" and info.raceName then race = info.raceName end
    end
    return race .. " (" .. L[words.female and "SOUND_FEMALE" or "SOUND_MALE"] .. ")"
end
QM.SOUND_CHANNELS = {"Master", "SFX", "Music", "Ambience", "Dialog"}

local function SoundFileOf(choice)
    for _, entry in ipairs(QM.SOUND_CHOICES) do
        if entry[1] == choice then return entry[2] end
    end
    return nil
end
QM.SoundFileOf = SoundFileOf

-- The event's sound: the one chosen, else QuestMaster's own; on the chosen channel
function QM:PlayEventSound(kind, choice)
    local sounds = QM.db.profile.sounds
    local channel = sounds.channel or "Master"
    local file = SoundFileOf(choice)
    if file and PlaySoundFile then
        return PlaySoundFile(file, channel)
    end
    return PlaySound(SOUNDS[kind], channel)
end

function QM:PlayProgressSound()
    if QM.db.profile.sounds.progress then
        QM:PlayEventSound("progress", QM.db.profile.sounds.progressSound)
    end
end

function QM:PlayCompleteSound()
    if QM.db.profile.sounds.complete then
        QM:PlayEventSound("complete", QM.db.profile.sounds.completeSound)
    end
end

function QM:PlayObjectiveCompleteSound()
    if QM.db.profile.sounds.objectiveComplete then
        QM:PlayEventSound("objectiveComplete", QM.db.profile.sounds.objectiveSound)
    end
end

function QM:PlayItemStartSound()
    if QM.db.profile.sounds.itemStart then
        QM:PlayEventSound("itemStart", QM.db.profile.sounds.itemStartSound)
    end
end

-- ============================================================================
-- Tooltip Functions
-- ============================================================================

-- Quest info in mob, NPC and item tooltips: Modules\QuestTooltips.lua. These
-- stay as the names the rest of the addon calls.
function QM:InitializeTooltipHooks()
    if self.InitializeQuestTooltips then self:InitializeQuestTooltips() end
end

function QM:OnTooltipSetUnit(tooltip)
    if self.QuestTooltips then return self.QuestTooltips:OnUnit(tooltip) end
end

function QM:OnTooltipSetItem(tooltip)
    if self.QuestTooltips then return self.QuestTooltips:OnItem(tooltip) end
end

-- ============================================================================
-- Quest announcements: where they can go
-- ============================================================================

-- Send a quest announcement to the group or the guild - only when the
-- player is in one. Without this a solo player got "You are not in a party"
-- from the game for every quest. The group means party, raid or instance
-- chat, as the level-up line does it (Modules\LevelAnnounce.lua).
function QM:AnnounceToChannel(text, channel)
    if not text or channel == "NONE" or not channel then return false end
    local target = (channel == "GUILD") and "GUILD" or "GROUP"
    local chatType
    if self.LevelAnnounce and self.LevelAnnounce.ChatType then
        chatType = self.LevelAnnounce:ChatType(target)
    elseif target == "GUILD" then
        chatType = (IsInGuild and IsInGuild()) and "GUILD" or nil
    else
        chatType = (IsInGroup and IsInGroup()) and "PARTY" or nil
    end
    if not chatType then return false end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if type(send) ~= "function" then return false end
    -- 3.15.3 (TheSunnyMachine, BugGrabber: ADDON_ACTION_BLOCKED, 'UNKNOWN()', from the pcall here,
    -- an objective done): the newer game keeps addons out of the chat at times, and a pcall does not
    -- stop the error. In a fight there the line waits for its end (QM:FlushAnnouncements, as the
    -- level-up line does); a chat the game blocks anyway is left alone until the next login.
    self.chatRefused = self.chatRefused or {}
    if self.chatRefused[chatType] then return false end
    if self.ChatHoldsInFight and self:ChatHoldsInFight() then
        return self:HoldAnnouncement(text, channel)
    end
    if self.WatchAnnouncements then self:WatchAnnouncements() end
    self.chatSending = chatType
    local ok = pcall(send, text, chatType)
    self.chatSending = nil
    if self.chatRefused[chatType] then return false end
    return ok and true or false
end

-- 3.15.3: the newer engines (Midnight's, WoW Forever's) in a fight - the lines wait. The older
-- clients send at once, as before.
QM.ANNOUNCE_WAIT = 120     -- seconds a held line may still go out after the fight
QM.ANNOUNCE_HOLD_MAX = 10
function QM:ChatHoldsInFight()
    if not (type(InCombatLockdown) == "function" and InCombatLockdown()) then return false end
    if self.isForever then return true end
    local version = type(GetBuildInfo) == "function" and select(4, GetBuildInfo())
    return type(version) == "number" and version >= 120000
end

function QM:HoldAnnouncement(text, channel)
    self.chatHeld = self.chatHeld or {}
    if #self.chatHeld >= self.ANNOUNCE_HOLD_MAX then return false end
    self.chatHeld[#self.chatHeld + 1] = {text = text, channel = channel, at = GetTime and GetTime() or 0}
    if self.WatchAnnouncements then self:WatchAnnouncements() end
    return true
end

-- Listens for the fight's end, and for the game blocking a line while one is being sent
function QM:WatchAnnouncements()
    if self.chatWatch or type(CreateFrame) ~= "function" then return end
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "PLAYER_REGEN_ENABLED"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event, addon)
        if event == "PLAYER_REGEN_ENABLED" then
            QM:FlushAnnouncements()
        elseif addon == addonName and QM.chatSending then
            local chatType = QM.chatSending
            QM.chatRefused = QM.chatRefused or {}
            if not QM.chatRefused[chatType] then
                QM.chatRefused[chatType] = true
                print(L["MSG_PREFIX"] .. " " .. string.format(L["ANNOUNCE_CHAT_REFUSED"], tostring(chatType)))
            end
        end
    end)
    self.chatWatch = frame
end

-- The lines held in the fight: out now, those not older than QM.ANNOUNCE_WAIT
function QM:FlushAnnouncements()
    local held = self.chatHeld
    if not (held and #held > 0) or self:ChatHoldsInFight() then return 0 end
    self.chatHeld = {}
    local now = GetTime and GetTime() or 0
    local sent = 0
    for _, line in ipairs(held) do
        if now - (line.at or now) <= self.ANNOUNCE_WAIT and self:AnnounceToChannel(line.text, line.channel) then
            sent = sent + 1
        end
    end
    return sent
end

-- 2.71.0: the quest as a link, |Hquest:id:level|h[Title]|h - clickable in the chat, in the
-- player's own and in the group's - unless the switch says plain names (Settings > Group & chat),
-- or the quest is not known well enough for one.
function QM:QuestLinkText(questId, level, title)
    title = title or L["UNKNOWN_QUEST"]
    local announce = self.db and self.db.profile and self.db.profile.announce
    if announce and announce.completeLink == false then return title end
    if type(questId) ~= "number" or questId <= 0 or title == L["UNKNOWN_QUEST"] then return title end
    return string.format("|cffffff00|Hquest:%d:%d|h[%s]|h|r", questId, tonumber(level) or 1, title)
end

-- 2.81.0 (the author: "do it like Questie, but better"): text that goes to other players,
-- without the codes the chat does not let through (colours, textures, stray bars)
function QM.ChatSafe(text)
    text = tostring(text or "")
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|", "")
    return text
end

-- The quest as it goes to the group: the game's own link where it gives one for this very
-- quest (Questie does the same; an older client's GetQuestLink takes a log index, so the
-- link must name the quest), else Questie's plain "[[16] Title (98423)]" - a hand-made
-- link is left to the own chat. Other players with QuestMaster see it as a link
-- (QM.AnnounceChatFilter).
function QM:GroupQuestText(questId, level, title)
    title = QM.ChatSafe(title or L["UNKNOWN_QUEST"])
    if type(questId) ~= "number" or questId <= 0 or title == L["UNKNOWN_QUEST"] then return title end
    local announce = self.db and self.db.profile and self.db.profile.announce
    if not (announce and announce.completeLink == false) then
        local getLink = _G.GetQuestLink or (C_QuestLog and C_QuestLog.GetQuestLink)
        if type(getLink) == "function" then
            local ok, link = pcall(getLink, questId)
            if ok and type(link) == "string" and not (issecretvalue and issecretvalue(link))
                    and link:find("quest:" .. questId .. ":", 1, true) then
                return link
            end
        end
    end
    level = tonumber(level)
    if not level or level <= 0 then
        local q = self.DB and self.DB.GetQuest and self.DB:GetQuest(questId)
        level = q and tonumber(q.questLevel)
    end
    if level and level > 0 then return string.format("[[%d] %s (%d)]", level, title, questId) end
    return string.format("[%s (%d)]", title, questId)
end

-- A quest line to the group or the guild. In front, as Questie does it, a raid star and the
-- addon's name ("{rt1} QuestMaster: ...") - everyone sees the star, players with QuestMaster
-- its logo. Left off when switched off, and when the line would not fit the 255 characters
-- of the chat. The same line twice within a few seconds goes once.
QM.ANNOUNCE_REPEAT = 10
local announcedAt = {}
function QM:AnnounceQuest(text, channel)
    if not text then return false end
    local announce = self.db and self.db.profile and self.db.profile.announce
    local prefix = ""
    if not (announce and announce.questTag == false) then prefix = L["ANNOUNCE_MARK"] .. " QuestMaster: " end
    if #prefix + #text > 255 then prefix = "" end
    local now = GetTime and GetTime() or 0
    local key = tostring(channel) .. "\1" .. text
    if announcedAt[key] and now - announcedAt[key] < QM.ANNOUNCE_REPEAT then return false end
    announcedAt[key] = now
    return self:AnnounceToChannel(prefix .. text, channel)
end

-- An objective reached, to the group (announce.progressGroup): the objective as the game
-- words it, with its count, and the quest it is for. Only in a group (QM:AnnounceToChannel).
function QM:AnnounceObjectiveDone(questId, quest, index, obj)
    if not (quest and obj) then return false end
    local text = (self.ShownObjective and self:ShownObjective(questId, index)) or obj.text
    text = QM.ChatSafe(text)
    if text == "" then return false end
    -- "Bears slain" without its count (some clients): the count put to it
    local current, required = tonumber(obj.current), tonumber(obj.required)
    if required and required > 1 and current and not text:find("%d+%s*/%s*%d+") then
        text = string.format("%s: %d/%d", text, current, required)
    end
    local title = (self.ShownTitle and self:ShownTitle(questId, quest.title)) or quest.title
    local group = self:GroupQuestText(questId, quest.level, title)
    return self:AnnounceQuest(string.format(L["ANNOUNCE_GROUP_OBJECTIVE"], text, group), "PARTY")
end

-- What other players send, as players with QuestMaster see it: the star in front of
-- "QuestMaster:" becomes the logo, and a quest written as "[[16] Title (98423)]" - ours and
-- Questie's - a link to click. Nothing else in the chat is touched.
QM.ANNOUNCE_MARKS = {"{rt1}", "{звезда}"}
QM.ANNOUNCE_LOGO = "|TInterface\\AddOns\\QuestMaster\\Media\\Icons\\logo:0|t"
function QM.AnnounceChatFilter(frame, event, msg, ...)
    if type(msg) ~= "string" or (issecretvalue and issecretvalue(msg)) then return false end
    local out = msg
    for _, mark in ipairs(QM.ANNOUNCE_MARKS) do
        local head = mark .. " QuestMaster:"
        if out:sub(1, #head) == head then
            out = QM.ANNOUNCE_LOGO .. " QuestMaster:" .. out:sub(#head + 1)
            break
        end
    end
    out = out:gsub("%[%[(%d+)%] ([^%[%]|]-) %((%d+)%)%]", function(level, title, id)
        return string.format("|cffffff00|Hquest:%s:%s|h[[%s] %s]|h|r", id, level, level, title)
    end)
    if out ~= msg then return false, out, ... end
    return false
end

function QM:InstallAnnounceFilter()
    if self.announceFilterOn then return true end
    local add = _G.ChatFrame_AddMessageEventFilter or (_G.ChatFrameUtil and _G.ChatFrameUtil.AddMessageEventFilter)
    if type(add) ~= "function" then return false end
    for _, event in ipairs({"CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
            "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER", "CHAT_MSG_GUILD"}) do
        if not pcall(add, event, QM.AnnounceChatFilter) then
            -- (Questie: a filter added too early can be refused; once more a moment later)
            if C_Timer and C_Timer.After then
                C_Timer.After(1, function() pcall(add, event, QM.AnnounceChatFilter) end)
            end
        end
    end
    self.announceFilterOn = true
    return true
end

-- ============================================================================
-- Quest Progress Tracking (for sounds and announcements)
-- ============================================================================

-- Store previous objective states
QM.previousObjectives = {}

function QM:CheckQuestProgress(questId, quest)
    -- First sight of a quest (a login, a reload, a quest just taken): remember
    -- how it stands - nothing has happened yet, so no sound, no message, no
    -- new waypoint. A player: "a bing at every login". Only an empty table
    -- was kept here, so the next scan took every finished quest for one that
    -- had just been finished and played "quest ready" for it.
    if not self.previousObjectives[questId] then
        local prev = {questComplete = quest.isComplete}
        for i, obj in ipairs(quest.objectives or {}) do
            prev[i] = {finished = obj.finished, current = obj.current, required = obj.required}
        end
        self.previousObjectives[questId] = prev
        return
    end

    local prevObjs = self.previousObjectives[questId]

    for i, obj in ipairs(quest.objectives) do
        local prevObj = prevObjs[i]
        if prevObj then
            -- Check if objective just completed
            if obj.finished and not prevObj.finished then
                self:PlayObjectiveCompleteSound()

                -- An objective finishing is the moment the player is standing
                -- where it happens, which is the coordinate a recorded route
                -- wants. Only while recording; otherwise this costs nothing.
                if QM.Routes and QM.Routes.Author and QM.Routes.Author.recording then
                    QM.Routes.Author:OnObjectiveFinished(questId, i, obj.text)
                end
                if QM.Routes and QM.Routes.Journey then
                    pcall(function() QM.Routes.Journey:OnObjectiveFinished(questId, i, obj.text) end)
                end

                if QM.db.profile.announce.progress and QM.db.profile.announce.ownChat ~= false then
                    -- 2.71.0: and the quest it belongs to, as a link
                    local name = (self.ShownTitle and self:ShownTitle(questId, quest.title)) or quest.title
                    local link = self.QuestLinkText and self:QuestLinkText(questId, quest.level, name) or name
                    print(string.format(L["MSG_PREFIX"] .. " " .. L["MSG_OBJECTIVE_COMPLETE"] .. " %s - %s",
                        (self.ShownObjective and self:ShownObjective(questId, i)) or obj.text or "", link))
                end
                -- 2.81.0 (the author, as Questie): every objective reached, each on its own line,
                -- to the group - "Bears slain: 10/10 for [[12] Bear Hunt (123)]"
                if QM.db.profile.announce.progressGroup and self.AnnounceObjectiveDone then
                    pcall(self.AnnounceObjectiveDone, self, questId, quest, i, obj)
                end

                -- On to what comes next. A target the player chose moves on too
                -- once its objective is done (AutoSelectBestWaypoint: the same
                -- quest's next part); before, it stayed on the full "8/8".
                if QM.db.profile.auto.advanceWaypoint then
                    self:AutoSelectBestWaypoint(true)
                end
            end
            -- Check if progress was made
            if obj.current and prevObj.current and obj.current > prevObj.current then
                self:PlayProgressSound()
            end
        end

        -- Store current state
        prevObjs[i] = {
            finished = obj.finished,
            current = obj.current,
            required = obj.required,
        }
    end

    -- Check if quest just completed
    if quest.isComplete and not self.previousObjectives[questId].questComplete then
        self:PlayCompleteSound()

        if QM.db.profile.announce.complete and QM.db.profile.announce.ownChat ~= false then
            local name = (self.ShownTitle and self:ShownTitle(questId, quest.title)) or quest.title
            print(L["MSG_PREFIX"] .. " " .. L["MSG_QUEST_READY"] .. " "
                .. (self.QuestLinkText and self:QuestLinkText(questId, quest.level, name) or name))
        end

        -- On to what comes next. With the guide on, the guide decides - the
        -- nearest step, the hand-in among them: a hand-in set here as the
        -- player's choice took the arrow 128 m away while the guide's next
        -- stop was 51 m off, and the guide could not steer it back.
        local guide = QM.db.profile.guide
        local engine = self.Routes and self.Routes.Engine
        local routePlaying = engine and engine.active and not engine.active.paused
        if (routePlaying or (guide and guide.enabled and guide.autoWaypoint ~= false)) and self.NavigateAfterQuestEvent then
            self:NavigateAfterQuestEvent()
        elseif QM.db.profile.auto.advanceWaypoint then
            -- To the hand-in: by the arrow's choice, or - the player chose
            -- this quest - its own next part, which is now the hand-in
            if self.manualWaypoint and not (self.ManualWaypointHolds and self:ManualWaypointHolds()) then
                self:AutoSelectBestWaypoint(true)
            elseif not self.manualWaypoint then
                self:AutoNavigateAfterCompletion(questId)
            end
        end
    end
    self.previousObjectives[questId].questComplete = quest.isComplete
end

-- Auto-navigate to best target after quest completion
function QM:AutoNavigateAfterCompletion(completedQuestId)
    if self.waypointCleared then return end
    -- Get turn-in location for completed quest
    local turnInLoc = self:GetQuestTurnInLocation(completedQuestId)
    local turnInDist = math.huge

    if turnInLoc then
        turnInDist = self:GetDistanceToPoint(turnInLoc.x, turnInLoc.y, turnInLoc.mapId) or math.huge
    end

    -- Find nearest incomplete quest
    local nearestQuest, nearestQuestDist = nil, math.huge
    for questId, quest in pairs(self.activeQuests) do
        if not quest.isComplete and questId ~= completedQuestId then
            local dist = self:GetNearestObjectiveDistance(questId)
            if dist and dist < nearestQuestDist then
                nearestQuestDist = dist
                nearestQuest = quest
            end
        end
    end

    -- Choose closer target: turn-in or next quest
    if turnInDist <= nearestQuestDist and turnInLoc then
        -- Navigate to turn-in
        self:SetWaypointForQuest(completedQuestId)
        if QM.db.profile.debug then
            print(L["MSG_PREFIX"] .. " " .. L["MSG_AUTO_NAV_TURNIN"])
        end
    elseif nearestQuest then
        -- Navigate to nearest incomplete quest
        self:SetWaypointForQuest(nearestQuest.id)
        if QM.db.profile.debug then
            print(L["MSG_PREFIX"] .. " " .. L["MSG_AUTO_NAV_TO"] .. " " .. ((self.ShownTitle and self:ShownTitle(nearestQuest.id, nearestQuest.title)) or nearestQuest.title))
        end
    end
end

-- ============================================================================
-- Quest Timer Functions
-- ============================================================================

-- Settings > Statistics > Quest timer > "Check the quest timers" (/qm timers):
-- what each way of asking the game for a timed quest's countdown answers, and
-- which quests of the log run one - for a timer that is not on the tracker
function QM:PrintQuestTimerReport()
    local P = "|cFF00FF00QuestMaster:|r "
    local QL = self.QL or {}
    local t = self.db and self.db.profile and self.db.profile.questTimer or {}
    local function Has(v) return v and "yes" or "no" end
    local CQL = _G.C_QuestLog
    -- 2.78.1: which version this is (a report from before an update looks the same)
    Say(P .. "version " .. tostring(self.version or "?"))
    Say(P .. string.format("quest timer settings: on %s, in the tracker %s; the game's calls: C_QuestLog.GetQuestTimers %s, GetTimeAllowed %s, GetQuestTimers %s, GetQuestLogTimeLeft %s",
        Has(t.enabled), Has(t.showInTracker), Has(CQL and CQL.GetQuestTimers), Has(CQL and CQL.GetTimeAllowed),
        Has(_G.GetQuestTimers), Has(_G.GetQuestLogTimeLeft)))
    local list = QL.GetQuestTimerList and QL.GetQuestTimerList()
    local running = 0
    if list then for _ in pairs(list) do running = running + 1 end end
    Say(P .. string.format("the game's list of running timers: %s (%d)", list and "there" or "none on this client", running))
    local found = 0
    local ids = {}
    for questId in pairs(self.activeQuests or {}) do ids[#ids + 1] = questId end
    table.sort(ids)
    for _, questId in ipairs(ids) do
        local quest = self.activeQuests[questId]
        local left = QL.GetQuestTimeLeft and QL.GetQuestTimeLeft(questId, quest.logIndex or quest.index)
        if left or (list and list[questId]) then
            found = found + 1
            Say(string.format("  [%d] %s - %s left%s", questId, quest.title or "?",
                left and string.format("%d:%02d", math.floor(left / 60), math.floor(left % 60)) or "?",
                quest.isComplete and " (finished)" or ""))
            Say("      " .. self:TimerTrackerState(questId))
        end
    end
    if found == 0 then Say("  no quest of your log has a running timer") end
end

-- 2.78.1: what the tracker's last drawing showed of a quest, and why not, in
-- the words of the timer check (English, like the rest of that report)
function QM:TimerTrackerState(questId)
    local view = self.trackerView
    local quest = self.activeQuests and self.activeQuests[questId]
    local tracker = self.db and self.db.profile and self.db.profile.tracker or {}
    local state = view and view.drawn and view.drawn[questId]
    if state == "countdown" then return "tracker: countdown shown" end
    local why = {}
    if not (self.TrackerFrame and self.TrackerFrame.IsShown and self.TrackerFrame:IsShown()) then
        why[#why + 1] = "the tracker is hidden"
    end
    if view and view.minimized then why[#why + 1] = "the tracker is minimized (one quest only)" end
    if view and view.stageTab == "guide" then why[#why + 1] = "the guide's tab is open" end
    if quest and quest.isComplete and tracker.showCompleted == false then
        why[#why + 1] = "ready quests are not listed (Settings > Tracker)"
    end
    if quest and quest.isFailed then why[#why + 1] = "it failed" end
    if state == "row" then
        return "tracker: listed, no countdown" .. (#why > 0 and (" - " .. table.concat(why, ", ")) or "")
    end
    return "tracker: not listed" .. (#why > 0 and (" - " .. table.concat(why, ", ")) or " (folded under its heading?)")
end

function QM:InitializeQuestTimers()
    -- Initialize timers for existing quests if not already tracked
    -- Use real time (time()) for persistence across sessions
    local now = time()
    for questId, _ in pairs(self.activeQuests) do
        if not self.questStartTimes[questId] then
            -- Quest was already in log before addon loaded - use saved time or current
            if self.db.char.questStartTimes and self.db.char.questStartTimes[questId] then
                -- Convert saved real time to GetTime offset
                local savedRealTime = self.db.char.questStartTimes[questId]
                local elapsed = now - savedRealTime
                self.questStartTimes[questId] = GetTime() - elapsed
            else
                -- No saved time, start from now
                self.questStartTimes[questId] = GetTime()
                self.db.char.questStartTimes[questId] = now
            end
        end
    end
end

function QM:GetQuestDuration(questId)
    if not questId or not self.questStartTimes[questId] then
        return nil
    end
    local duration = GetTime() - self.questStartTimes[questId]
    -- Sanity check - don't return negative or huge values
    if duration < 0 or duration > 604800 then -- 7 days max
        return nil
    end
    return duration
end

function QM:FormatQuestDuration(seconds)
    if not seconds or seconds < 0 then return "0s" end

    local hours = math.floor(seconds / 3600)
    local mins = math.floor((seconds % 3600) / 60)
    local secs = math.floor(seconds % 60)

    if hours > 0 then
        return string.format("%dh %dm", hours, mins)
    elseif mins > 0 then
        return string.format("%dm %ds", mins, secs)
    else
        return string.format("%ds", secs)
    end
end

-- ============================================================================
-- Quest Best Time Tracking
-- ============================================================================

function QM:UpdateQuestBestTime(questId, questTitle, duration)
    if not questId or not duration or duration <= 0 then return end

    -- Initialize best times table if needed
    if not self.db.char.questBestTimes then
        self.db.char.questBestTimes = {}
    end

    local existing = self.db.char.questBestTimes[questId]
    local isNewBest = false

    if not existing or duration < existing.duration then
        self.db.char.questBestTimes[questId] = {
            title = questTitle,
            duration = duration,
            date = time(),
        }
        isNewBest = existing ~= nil -- Only flag as "new best" if there was a previous time
    end

    -- Announce best time if it's a new personal record
    if isNewBest and self.db.profile.questTimer.enabled then
        local oldTime = QM:FormatQuestDuration(existing.duration)
        local newTime = QM:FormatQuestDuration(duration)
        print(string.format(
            L["MSG_PREFIX"] .. " " .. L["MSG_NEW_BEST_TIME"],
            questTitle, newTime, oldTime
        ))
    end
end

function QM:GetQuestBestTime(questId)
    if not questId or not self.db.char.questBestTimes then return nil end
    return self.db.char.questBestTimes[questId]
end

-- A timed quest about to run out: one chat line and a sound when the game's
-- own countdown (not a guess of ours) passes 30 seconds, once per run - a
-- quest taken again after it failed warns again.
-- Two steps: a line at 60 seconds, a line and a sound at 30.
QM.TIMER_WARNINGS = {60, 30}

function QM:WarnTimerLow(questId, logIndex)
    local timer = self.db and self.db.profile and self.db.profile.questTimer
    if not (timer and timer.enabled and timer.warn ~= false) then return end
    local left = self.QL and self.QL.GetQuestTimeLeft and self.QL.GetQuestTimeLeft(questId, logIndex)
    if type(left) ~= "number" then return end
    self.timerWarned = self.timerWarned or {}
    local steps = self.TIMER_WARNINGS
    -- More time than the first step: a quest taken again starts afresh
    if left > steps[1] then
        self.timerWarned[questId] = nil
        return
    end
    if left <= 0 then return end
    -- The step this value is in: the smallest one it is still under
    local step
    for _, seconds in ipairs(steps) do
        if left <= seconds then step = seconds end
    end
    local done = self.timerWarned[questId]
    if not step or (done and done <= step) then return end
    self.timerWarned[questId] = step
    local quest = self.activeQuests and self.activeQuests[questId]
    local text = string.format("%d:%02d", math.floor(left / 60), math.floor(left % 60))
    print(L["MSG_PREFIX"] .. " " .. string.format(L["MSG_TIMER_LOW"], (quest and quest.title) or "?", text))
    if step == steps[#steps] and PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then
        pcall(PlaySound, SOUNDKIT.RAID_WARNING)
    end
end

-- Refresh only the timer texts in the tracker - no new layout
function QM:RefreshQuestTimerDisplay()
    if self.UpdateQuestTimerDisplays then self:UpdateQuestTimerDisplays() end
end

-- ============================================================================
-- XP/Hour Tracker Functions
-- ============================================================================

function addon:PLAYER_XP_UPDATE()
    QM:UpdateXPPerHour()
end

function QM:UpdateXPPerHour()
    if not self.db.profile.xpTracker.enabled then return end

    local currentXP = UnitXP("player")
    local currentTime = GetTime()
    local sessionDuration = currentTime - self.sessionStartTime

    if sessionDuration > 0 then
        local xpGained = currentXP - self.sessionXPStart

        -- Account for level ups (XP resets)
        if xpGained < 0 then
            -- Level up occurred, adjust
            xpGained = currentXP + (UnitXPMax("player") - self.sessionXPStart)
            self.sessionXPStart = 0
        end

        -- Calculate XP per hour
        local hoursPlayed = sessionDuration / 3600
        if hoursPlayed > 0 then
            self.xpPerHour = math.floor(xpGained / hoursPlayed)
        end
    end

    self.lastXPUpdate = currentTime
end

function QM:GetXPPerHour()
    return self.xpPerHour or 0
end

function QM:GetTimeToLevel()
    local xpNeeded = UnitXPMax("player") - UnitXP("player")
    if self.xpPerHour and self.xpPerHour > 0 then
        local hoursToLevel = xpNeeded / self.xpPerHour
        return hoursToLevel * 3600 -- Return in seconds
    end
    return nil
end

function QM:FormatTimeToLevel()
    local seconds = self:GetTimeToLevel()
    if not seconds then return "N/A" end

    local hours = math.floor(seconds / 3600)
    local mins = math.floor((seconds % 3600) / 60)

    if hours > 0 then
        return string.format("%dh %dm", hours, mins)
    else
        return string.format("%dm", mins)
    end
end

function QM:ResetXPTracker()
    self.sessionStartTime = GetTime()
    self.sessionXPStart = UnitXP("player")
    self.xpPerHour = 0
    print(L["MSG_PREFIX"] .. " " .. L["MSG_XP_RESET"])
end

-- ============================================================================
-- Corpse Recovery Waypoint
-- ============================================================================

-- Store last known position before death
QM.lastAlivePosition = nil
QM.corpseWaypointSet = false

function addon:PLAYER_DEAD()
    if not QM.db.profile.auto.corpseWaypoint then return end

    -- Get player's death location
    local mapId = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")

    -- (no map: an instance, some caves - the call errs without one, 2.79.5)
    local pos = mapId and C_Map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapId, "player")
    if pos then
        local x, y = pos:GetXY()
        if x and y and x > 0 and y > 0 then
            QM.lastAlivePosition = {
                x = x,
                y = y,
                mapId = mapId,
                time = GetTime(),
            }

            -- Set waypoint to corpse
            QM:SetCorpseWaypoint()
            return
        end
    end
    -- Inside a dungeon the game gives no place: the way back is to its door
    local door = QM:DungeonDoorPosition()
    if door then
        QM.lastAlivePosition = door
        QM:SetCorpseWaypoint()
    end
end

-- The door of the dungeon or raid the player is in (Database\DungeonEntrances.lua),
-- or nil. There was no corpse waypoint at all after a death inside.
function QM:DungeonDoorPosition()
    if not (IsInInstance and GetInstanceInfo and self.DB and self.DB.DungeonOfArea) then return nil end
    local ok, door = pcall(function()
        local inside, kind = IsInInstance()
        if not inside or (kind ~= "party" and kind ~= "raid") then return nil end
        local list = QMData and QMData.instanceIdToAreaId
        local instanceId = select(8, GetInstanceInfo())
        local areaId = type(list) == "table" and type(instanceId) == "number" and list[instanceId]
        local dungeon = areaId and self.DB:DungeonOfArea(areaId)
        for _, place in ipairs(dungeon and dungeon.places or {}) do
            if place.x and place.y and place.x >= 0 and place.y >= 0 and place.mapId then
                return {x = place.x, y = place.y, mapId = place.mapId, time = GetTime(), dungeon = dungeon.name}
            end
        end
    end)
    return ok and door or nil
end

function addon:PLAYER_ALIVE()
    -- Released to the graveyard (a ghost: the corpse waypoint stays - or is
    -- found now, when the place at death could not be read) or brought back
    -- before releasing, by a spell or a soulstone: then it is done. It stayed
    -- behind and held the arrow.
    if not UnitIsDeadOrGhost or UnitIsDeadOrGhost("player") then
        QM:RestoreCorpseWaypoint()
        return
    end
    QM:ClearCorpseWaypoint()
end

function addon:PLAYER_UNGHOST()
    -- Player resurrected - clear corpse waypoint
    QM:ClearCorpseWaypoint()
end

function addon:PET_BATTLE_OPENING_START()
    QM.inPetBattle = true
    if QM.UpdateTrackerVisibility then QM:UpdateTrackerVisibility() end
end

function addon:PET_BATTLE_CLOSE()
    QM.inPetBattle = false
    if QM.UpdateTrackerVisibility then QM:UpdateTrackerVisibility() end
end

function addon:PLAYER_REGEN_DISABLED()
    -- The fight is on (InCombatLockdown() may still say no at this moment)
    QM.inCombat = true
    -- Before the lockdown: a tracker drag under way ends now
    if QM.EndTrackerDrag then QM:EndTrackerDrag() end
    -- Entering combat: apply the hide/minimize rules
    if QM.UpdateTrackerVisibility then QM:UpdateTrackerVisibility() end
end

function addon:PLAYER_REGEN_ENABLED()
    QM.inCombat = false
    -- A layer change that had to wait for the end of the fight
    if QM.trackerStrataPending and QM.ApplyTrackerStrata then QM:ApplyTrackerStrata() end
    -- Combat ended: restore whatever the rules say now
    if QM.UpdateTrackerVisibility then QM:UpdateTrackerVisibility() end
    if QM.db.profile.tracker.hideBlizzardTracker and QM.ApplyBlizzardTrackerVisibility then
        QM:ApplyBlizzardTrackerVisibility()
    end
end

-- Where the game has the corpse (C_DeathInfo), on the player's map or the
-- maps above it - the graveyard can be in the next zone. A login or a reload
-- as a ghost had no corpse waypoint at all.
function QM:CorpsePositionFromGame()
    if not (C_DeathInfo and C_DeathInfo.GetCorpseMapPosition and C_Map and C_Map.GetBestMapForUnit) then
        return nil
    end
    local mapId = C_Map.GetBestMapForUnit("player")
    for _ = 1, 4 do
        if type(mapId) ~= "number" or mapId <= 0 then return nil end
        local ok, pos = pcall(C_DeathInfo.GetCorpseMapPosition, mapId)
        if ok and type(pos) == "table" and pos.GetXY then
            local x, y = pos:GetXY()
            if x and y and x > 0 and y > 0 and x < 1 and y < 1 then
                return {x = x, y = y, mapId = mapId, time = GetTime()}
            end
        end
        local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapId)
        mapId = info and info.parentMapID
    end
    return nil
end

-- A ghost without a corpse waypoint: the game's corpse place
function QM:RestoreCorpseWaypoint()
    if self.corpseWaypointSet then return end
    if not (self.db and self.db.profile.auto.corpseWaypoint) then return end
    if not (UnitIsGhost and UnitIsGhost("player")) then return end
    local pos = self:CorpsePositionFromGame()
    if not pos then return end
    self.lastAlivePosition = pos
    self:SetCorpseWaypoint()
end

function QM:SetCorpseWaypoint()
    if not self.lastAlivePosition then return end

    local pos = self.lastAlivePosition

    -- The target from before, to go back to - once: not the corpse itself
    if not self.corpseWaypointSet then
        self.previousWaypoint = self.currentWaypoint
        self.previousManual = self.manualWaypoint
    end
    self.corpseWaypointSet = true

    -- Set waypoint to corpse
    self.currentWaypoint = {
        questId = 0,
        objectiveIndex = 0,
        x = pos.x,
        y = pos.y,
        mapId = pos.mapId,
        description = pos.dungeon and (L["YOUR_CORPSE"] .. " - " .. pos.dungeon) or L["YOUR_CORPSE"],
        isCorpse = true,
    }
    -- Held like a target the player chose: the arrow's own pick every five
    -- seconds, the guide and the quest events took it away again at once
    -- (video by the user: the arrow never led to the corpse)
    self.manualWaypoint = true

    print("|cFFFF0000QuestMaster:|r " .. L["MSG_WAYPOINT_CORPSE"])
    self:UpdateArrow()
    self:WaypointSetDirectly()
end

-- A waypoint set without SetWaypoint (the corpse, /way, the quest search):
-- the world marker listens to SetWaypoint and stayed on the quest the game
-- was leading to
function QM:WaypointSetDirectly()
    local WM = self.WorldMarker
    if WM and WM.OnWaypointSet then pcall(WM.OnWaypointSet, WM) end
end

function QM:ClearCorpseWaypoint()
    if not self.corpseWaypointSet then return end

    self.corpseWaypointSet = false
    self.lastAlivePosition = nil
    local previous, previousManual = self.previousWaypoint, self.previousManual
    self.previousWaypoint, self.previousManual = nil, nil

    -- The player chose another target on the way back: it stays
    local wp = self.currentWaypoint
    if not (wp and wp.isCorpse) then return end

    -- Restore previous waypoint if exists
    if previous then
        self.currentWaypoint = previous
        self.manualWaypoint = previousManual or false
        print(L["MSG_PREFIX"] .. " " .. L["MSG_WAYPOINT_RESTORED"])
        self:UpdateArrow()
        self:WaypointSetDirectly()
    else
        -- Through ClearWaypoint: the world marker takes the corpse away too
        self:ClearWaypoint()
    end
end

-- ============================================================================
-- Rested XP Functions
-- ============================================================================

-- Rested XP is reported by a single global. It is not wrapped in Compat.lua
-- because nothing else needs it, but it is not assumed either: this addon
-- already ships because one client removed the quest log globals, and calling
-- a missing global here would be a hard error on every tracker refresh, not a
-- missing line of text.
--
-- Which clients actually have GetXPExhaustion has NOT been verified on WoW
-- Forever - see the in-game test list. The guard costs nothing and turns an
-- unknown into a blank readout instead of a crash.
local function SafeExhaustion()
    if type(_G.GetXPExhaustion) ~= "function" then return nil end
    local ok, value = pcall(_G.GetXPExhaustion)
    if not ok then return nil end
    return value
end

function QM:GetRestedXPInfo()
    local exhaustion = SafeExhaustion()
    local restedXP = exhaustion or 0

    local maxXP = UnitXPMax and UnitXPMax("player") or 0

    -- At the level cap there is no "next level" to be rested towards, and
    -- UnitXPMax reports 0. Dividing by it produced a 0% readout that still
    -- claimed to be rested.
    local atMaxLevel = (maxXP or 0) <= 0

    local isRested = restedXP > 0 and not atMaxLevel

    -- How much of a level the rested pool covers. This can legitimately
    -- exceed 100%: the pool caps at one and a half levels.
    local restedPercent = 0
    if not atMaxLevel then
        restedPercent = (restedXP / maxXP) * 100
    end

    -- The XP bar is drawn in 20 segments, so one "bubble" is 5% of a level.
    -- Kept fractional on purpose: the tooltip formats this with %.1f, and
    -- flooring it first threw away the very digit that was then displayed -
    -- every rested readout showed a trailing ".0".
    local bubbles = restedPercent / 5

    return {
        amount = restedXP,
        percent = restedPercent,
        bubbles = bubbles,
        isRested = isRested,
        atMaxLevel = atMaxLevel,
        -- Nil means the client does not report rested XP at all, which is a
        -- different thing from being unrested, and callers that care can tell.
        available = exhaustion ~= nil,
        -- Rested gives 200% XP from kills - double, i.e. a +100% bonus.
        -- Quest XP is not affected.
        bonusMultiplier = isRested and 2 or 1,
    }
end

-- The bonus as a label, derived from the multiplier rather than written out
-- again somewhere else. The tracker used to hardcode "+50%" next to this
-- function's own "200% XP from kills", so the addon disagreed with itself in
-- two places; deriving it means that cannot happen again.
function QM:FormatRestedBonus()
    local info = self:GetRestedXPInfo()
    if not info.isRested then return nil end
    return string.format("+%d%%", (info.bonusMultiplier - 1) * 100)
end

function QM:FormatRestedXP()
    local info = self:GetRestedXPInfo()
    if not info.isRested then
        return nil  -- No rested XP, at the cap, or the client will not say
    end

    local percent = math.floor(info.percent + 0.5)

    if info.amount >= 1000 then
        return string.format("%.1fk (%d%%)", info.amount / 1000, percent)
    else
        return string.format("%d (%d%%)", info.amount, percent)
    end
end

-- ============================================================================
-- Level Time Tracker Functions
-- ============================================================================

-- Store level times in char DB
QM.levelTimes = {}

function QM:GetLevelTimeData()
    if not self.db or not self.db.char then return {} end

    if not self.db.char.levelTimes then
        self.db.char.levelTimes = {}
    end

    return self.db.char.levelTimes
end

function QM:RecordLevelTime(level, timeSpent)
    local levelTimes = self:GetLevelTimeData()
    levelTimes[level] = {
        time = timeSpent,
        timestamp = time(),
    }
end

function QM:GetAverageLevelTime()
    -- Game-time splits when there are any; RecordLevelTime below never had a
    -- caller, so the old store is empty on every install.
    local fromSplits = self.Splits and self.Splits.AverageLevelTime and self.Splits:AverageLevelTime()
    if fromSplits then return fromSplits end

    local levelTimes = self:GetLevelTimeData()
    local total = 0
    local count = 0

    for _, data in pairs(levelTimes) do
        if data.time and data.time > 60 then  -- Only count levels > 1 minute
            total = total + data.time
            count = count + 1
        end
    end

    if count > 0 then
        return total / count
    end
    return nil
end

function QM:GetCurrentLevelTime()
    -- /played game time for the level the addon believes the player is on.
    -- The fallback below is wall-clock time since the level started, which
    -- also counts time spent logged out.
    local played = self.Splits and self.Splits.CurrentLevelTime
        and self.Splits:CurrentLevelTime(self.lastLevel or UnitLevel("player"))
    if played then return played end

    if self.levelStartTime then
        return GetTime() - self.levelStartTime
    end
    return 0
end

function QM:FormatLevelTime(seconds)
    if not seconds or seconds <= 0 then return "0m" end

    local hours = math.floor(seconds / 3600)
    local mins = math.floor((seconds % 3600) / 60)

    if hours > 0 then
        return string.format("%dh %dm", hours, mins)
    else
        return string.format("%dm", mins)
    end
end

-- ============================================================================
-- Reminder Functions (Bags, Repair)
-- ============================================================================

function QM:GetBagSpaceInfo()
    local freeSlots = 0
    local totalSlots = 0

    -- Check all bags (0 = backpack, 1-4 = equipped bags)
    for bag = 0, 4 do
        local numSlots
        if C_Container and C_Container.GetContainerNumSlots then
            numSlots = C_Container.GetContainerNumSlots(bag)
        else
            numSlots = GetContainerNumSlots(bag)
        end

        if numSlots then
            totalSlots = totalSlots + numSlots
            for slot = 1, numSlots do
                local hasItem
                if C_Container and C_Container.GetContainerItemInfo then
                    local itemInfo = C_Container.GetContainerItemInfo(bag, slot)
                    hasItem = itemInfo and itemInfo.itemID
                else
                    -- TBC Classic returns: texture, itemCount, locked, quality, readable, lootable, itemLink
                    local texture = GetContainerItemInfo(bag, slot)
                    hasItem = texture ~= nil
                end

                if not hasItem then
                    freeSlots = freeSlots + 1
                end
            end
        end
    end

    return freeSlots, totalSlots
end

function QM:GetDurabilityInfo()
    local minDurability = 100
    local totalCurrent = 0
    local totalMax = 0

    -- Check all equipment slots
    for slot = 1, 18 do
        local current, max = GetInventoryItemDurability(slot)
        if current and max and max > 0 then
            totalCurrent = totalCurrent + current
            totalMax = totalMax + max
            local percent = (current / max) * 100
            if percent < minDurability then
                minDurability = percent
            end
        end
    end

    local avgDurability = 100
    if totalMax > 0 then
        avgDurability = (totalCurrent / totalMax) * 100
    end

    return math.floor(minDurability), math.floor(avgDurability)
end

function QM:CheckReminders()
    local warnings = {}

    if not self.db.profile.reminders.enabled then
        return warnings
    end

    -- Check bag space
    if self.db.profile.reminders.bagsFull then
        local freeSlots = self:GetBagSpaceInfo()
        local threshold = self.db.profile.reminders.bagsThreshold or 4
        if freeSlots <= threshold then
            table.insert(warnings, {
                type = "bags",
                icon = "Interface\\AddOns\\QuestMaster\\Media\\Icons\\mark_bag",
                text = string.format("|cFFFF6600%d " .. L["SLOTS"] .. "|r", freeSlots),
                priority = freeSlots == 0 and 1 or 2,
            })
        end
    end

    -- Check durability
    if self.db.profile.reminders.repairNeeded then
        local minDura = self:GetDurabilityInfo()
        local threshold = self.db.profile.reminders.repairThreshold or 25
        if minDura <= threshold then
            local color = minDura <= 10 and "FF0000" or "FF6600"
            table.insert(warnings, {
                type = "repair",
                icon = "Interface\\AddOns\\QuestMaster\\Media\\Icons\\svc_anvil",
                text = string.format("|cFF%s%d%%|r", color, minDura),
                priority = minDura <= 10 and 1 or 2,
            })
        end
    end

    -- The mentor's tips: trainer, talents, mount (Modules/Mentor.lua)
    if self.Mentor then
        for _, tip in ipairs(self.Mentor:Tips()) do table.insert(warnings, tip) end
    end

    return warnings
end

-- ============================================================================
-- Reputation Tracker Functions (TBC Factions)
-- ============================================================================

-- TBC Reputation faction IDs
QM.TBC_FACTIONS = {
    -- Outland Factions
    {id = 942, name = "Cenarion Expedition"},
    {id = 935, name = "The Sha'tar"},
    {id = 1011, name = "Lower City"},
    {id = 933, name = "The Consortium"},
    {id = 989, name = "Keepers of Time"},
    {id = 990, name = "The Scale of the Sands"},
    {id = 1015, name = "Netherwing"},
    {id = 1031, name = "Sha'tari Skyguard"},
    {id = 1038, name = "Ogri'la"},
    {id = 978, name = "Kurenai"},        -- Alliance
    {id = 941, name = "The Mag'har"},    -- Horde
    {id = 967, name = "The Violet Eye"},
    {id = 1077, name = "Shattered Sun Offensive"},
    -- Aldor/Scryers
    {id = 932, name = "The Aldor"},
    {id = 934, name = "The Scryers"},
    -- Honor Hold/Thrallmar
    {id = 946, name = "Honor Hold"},     -- Alliance
    {id = 947, name = "Thrallmar"},      -- Horde
}

-- QM:GetFactionStanding lives in Modules\MapPins.lua and returns a NUMBER.
--
-- A second definition used to sit here returning a TABLE, calling
-- GetFactionInfoByID unguarded. It only ever ran by accident: MapPins.lua loads
-- later and replaced it. Had MapPins failed to load, its callers - which
-- compare the result with a number - would have errored on every pin update,
-- and on a client without GetFactionInfoByID it would have errored anyway.
-- Nothing reads the table form, so it is gone rather than kept as a trap.

function QM:GetTrackedReputations()
    local reps = {}

    if not self.db.profile.reputation.enabled then
        return reps
    end

    -- Standing names
    local standingNames = {
        [1] = "Hated",
        [2] = "Hostile",
        [3] = "Unfriendly",
        [4] = "Neutral",
        [5] = "Friendly",
        [6] = "Honored",
        [7] = "Revered",
        [8] = "Exalted",
    }

    local function Add(name, standingId, barMin, barMax, barValue)
        if not (name and standingId and barMin and barMax and barValue) then return end
        local currentRep = barValue - barMin
        local maxRep = barMax - barMin
        table.insert(reps, {
            name = name,
            standingId = standingId,
            standing = standingNames[standingId] or "Unknown",
            current = currentRep,
            max = maxRep,
            percent = maxRep > 0 and math.floor((currentRep / maxRep) * 100) or 0,
        })
    end

    -- The watched faction. This runs on every tracker refresh while the
    -- reputation line is switched on, so a missing API must degrade to "no
    -- line", never to an error per refresh.
    --
    -- The old globals (GetNumFactions / GetFactionInfo) are what Classic Era
    -- and the Anniversary clients have. Modern-engine clients replaced them
    -- with C_Reputation, and WoW Forever appears to be one of those - another
    -- Forever-aware addon loads its retail library set there. Neither shape is
    -- assumed: whichever exists is used, and if neither does the list is empty.
    if type(_G.GetNumFactions) == "function" and type(_G.GetFactionInfo) == "function" then
        local ok, count = pcall(_G.GetNumFactions)
        if ok and type(count) == "number" then
            for i = 1, count do
                local okInfo, name, _, standingId, barMin, barMax, barValue, _, _, _, _, _, isWatched =
                    pcall(_G.GetFactionInfo, i)
                if okInfo and isWatched then
                    Add(name, standingId, barMin, barMax, barValue)
                end
            end
        end
    elseif C_Reputation and C_Reputation.GetNumFactions and C_Reputation.GetFactionDataByIndex then
        -- Not verified on WoW Forever. The fields read here are the ones the
        -- modern API documents; any that are missing simply skip the faction.
        local ok, count = pcall(C_Reputation.GetNumFactions)
        if ok and type(count) == "number" then
            for i = 1, count do
                local okData, data = pcall(C_Reputation.GetFactionDataByIndex, i)
                if okData and type(data) == "table" and data.isWatched then
                    Add(data.name, data.reaction, data.currentReactionThreshold,
                        data.nextReactionThreshold, data.currentStanding)
                end
            end
        end
    end

    return reps
end

function QM:FormatReputation(rep)
    if not rep then return "" end

    local standingColors = {
        [1] = "CC0000",  -- Hated
        [2] = "FF0000",  -- Hostile
        [3] = "FF6600",  -- Unfriendly
        [4] = "FFFF00",  -- Neutral
        [5] = "00FF00",  -- Friendly
        [6] = "00FF88",  -- Honored
        [7] = "00FFFF",  -- Revered
        [8] = "FF00FF",  -- Exalted
    }

    local color = standingColors[rep.standingId] or "FFFFFF"
    return string.format("|cFF%s%d/%d|r", color, rep.current, rep.max)
end

-- ============================================================================
-- Quest History Functions
-- ============================================================================

local MAX_HISTORY_ENTRIES = 500  -- Hard cap on quest history size

function QM:AddToQuestHistory(questId, title, level, xpReward, duration)
    if not self.db.char.questHistory then
        self.db.char.questHistory = {}
    end

    local entry = {
        id = questId,
        title = title,
        level = level,
        xp = xpReward,
        duration = duration,
        timestamp = time(),
    }

    table.insert(self.db.char.questHistory, 1, entry)

    -- Trim to max entries (enforce hard cap)
    local maxEntries = math.floor(tonumber(self.db.profile.questHistory.maxEntries) or 50)
    maxEntries = math.max(0, math.min(maxEntries, MAX_HISTORY_ENTRIES))
    while #self.db.char.questHistory > maxEntries do
        table.remove(self.db.char.questHistory)
    end
end

function QM:GetQuestHistory()
    return self.db.char.questHistory or {}
end

-- Keep the saved list newest-first, regardless of the order chosen in either window.
function QM:FilteredQuestHistory(search, key, descending)
    local history = self:GetQuestHistory()
    local list = {}
    local needle = self.UI.SearchText(search):match("^%s*(.-)%s*$")
    for _, entry in ipairs(history) do
        if needle == "" or self.UI.SearchText(entry.title):find(needle, 1, true) then
            list[#list + 1] = entry
        end
    end
    local field = (key == "level" or key == "duration") and key or "timestamp"
    local function value(entry)
        if key == "name" then return entry.title or "" end
        return entry[field] or 0
    end
    table.sort(list, function(a, b)
        local va, vb = value(a), value(b)
        if va == vb then
            local ta, tb = a.timestamp or 0, b.timestamp or 0
            if ta ~= tb then return ta > tb end
            return (tonumber(a.id) or 0) < (tonumber(b.id) or 0)
        end
        if descending == false then return va < vb end
        return va > vb
    end)
    return list, #history
end

function QM:ClearQuestHistory()
    self.db.char.questHistory = {}
    print(L["MSG_PREFIX"] .. " " .. L["MSG_HISTORY_CLEARED"])
end

-- ============================================================================
-- Zone Progress Functions
-- ============================================================================

function QM:UpdateZoneProgress(zoneName, questId)
    if not zoneName or not questId then return end

    if not self.db.char.completedQuestsByZone then
        self.db.char.completedQuestsByZone = {}
    end

    if not self.db.char.completedQuestsByZone[zoneName] then
        self.db.char.completedQuestsByZone[zoneName] = {}
    end

    self.db.char.completedQuestsByZone[zoneName][questId] = true
end

-- 2.75.0: done and total from the game's completed flags and the database, as the zone
-- achievements count (Modules/Achievements.lua, ZoneCount): the quests of the zone this
-- character can take, also those done before QuestMaster. The zone by its name in the
-- client's language; the player's zone for GetRealZoneText's name. Before: only what was
-- handed in since, against a total for 38 English zone names (akimtda: "0 or an incorrect
-- number"). completedQuestsByZone is still written, no longer read.
function QM:GetZoneProgress(zoneName)
    local A = self.Achievements
    if not (A and A.ZoneMapByName) then return 0, 0 end
    local ok, map = pcall(A.ZoneMapByName, A, zoneName)
    if not (ok and map) then return 0, 0 end
    local ok2, done, total = pcall(A.ZoneCount, A, map)
    if not ok2 then return 0, 0 end
    return done or 0, total or 0
end

function QM:GetTotalZoneQuests(zoneName)
    local _, total = self:GetZoneProgress(zoneName)
    return total
end

-- Every zone with a quest done: {map, name, done, total}, the furthest first
function QM:ZoneProgressList()
    local A = self.Achievements
    if not (A and A.ZoneProgressList) then return {} end
    local ok, list = pcall(A.ZoneProgressList, A)
    return ok and type(list) == "table" and list or {}
end

-- ============================================================================
-- Nearest Quest Button Function
-- ============================================================================

function QM:GetNearestQuest()
    local nearestQuest = nil
    local nearestDist = math.huge

    for questId, quest in pairs(self.activeQuests) do
        if not quest.isComplete then
            local dist = self:GetNearestObjectiveDistance(questId)
            if dist and dist < nearestDist then
                nearestDist = dist
                nearestQuest = quest
            end
        end
    end

    -- If all quests complete, find nearest turn-in
    if not nearestQuest then
        for questId, quest in pairs(self.activeQuests) do
            if quest.isComplete then
                local loc = self:GetQuestTurnInLocation(questId)
                if loc then
                    local dist = self:GetDistanceToPoint(loc.x, loc.y, loc.mapId)
                    if dist and dist < nearestDist then
                        nearestDist = dist
                        nearestQuest = quest
                    end
                end
            end
        end
    end

    return nearestQuest, nearestDist
end

-- "Where to?" has one answer: the guide's next step - planned from where
-- the player stands, nearest first - while the guide is on; else the
-- nearest quest. The header's button, the guide's "Navigate" and "Re-plan"
-- and the keys gave three different answers before.
function QM:NavigateNext()
    local guide = self.Guide
    local on = guide and self.db and self.db.profile.guide and self.db.profile.guide.enabled
    if on and guide.Rebuild then
        if guide.InvalidateScan then guide:InvalidateScan() end
        guide:Rebuild(true)
        if guide.TargetStep and guide:TargetStep() and guide.PointArrowHere then
            guide:PointArrowHere()
            return
        end
    end
    self:NavigateToNearestQuest()
end

-- After every quest taken or handed in: what "Navigate" does, without a
-- word in the chat. A moment later, when the quest log and the completed
-- flags have caught up - a follow-up quest the hand-in unlocked was missed,
-- and quests standing right there were passed over for one further away.
-- The guide steers (not as the player's choice), so when the client
-- confirms more quests a moment after, the next plan may take the arrow on.
QM.NAVIGATE_AFTER_QUEST = 1   -- seconds
-- Is an imported route being played? Then it has its own next step.
local function RoutePlaying(self)
    local engine = self.Routes and self.Routes.Engine
    return engine ~= nil and engine.active ~= nil and not engine.active.paused
end

function QM:NavigateAfterQuestEvent()
    local settings = self.db and self.db.profile.guide
    local guideSteers = settings and settings.enabled and settings.autoWaypoint ~= false
    -- 2.69.0: without the guide the arrow's own choice goes on: the nearest target from where the
    -- player stands. It did nothing - the target the arrow had stayed, however far, while a quest
    -- just taken lay at the player's feet (the walk to and fro). A target the player chose holds.
    local auto = self.db and self.db.profile.auto
    local arrowSteers = not guideSteers and auto and auto.waypoint ~= false
    -- A route playing needs no guide switched on: it steers itself
    if not RoutePlaying(self) and not guideSteers and not arrowSteers then return end
    -- Cleared by the player: the guide waits for a target of theirs
    if self.waypointCleared and not RoutePlaying(self) then return end
    if self.navigateAfterQuestPending then return end
    self.navigateAfterQuestPending = true
    local function Go()
        self.navigateAfterQuestPending = false
        -- A route being played: the route moves on and puts its own waypoint
        -- back. Rebuilding the guide here took the arrow from the route to the
        -- guide's step after every quest (found by SushiCode,
        -- QuestMasterCompanion, who wrapped this function to stop it).
        if RoutePlaying(self) then
            local engine = self.Routes.Engine
            if engine.Evaluate then pcall(engine.Evaluate, engine) end
            if engine.SetWaypointToCurrent then pcall(engine.SetWaypointToCurrent, engine, true) end
            if engine.Refresh then pcall(engine.Refresh, engine) end
            return
        end
        if not guideSteers then
            if self.AutoSelectBestWaypoint then self:AutoSelectBestWaypoint(true) end
            return
        end
        local guide = self.Guide
        if not (guide and guide.Rebuild) then return end
        if guide.InvalidateScan then guide:InvalidateScan() end
        if self.InvalidateAvailableQuestCache then self:InvalidateAvailableQuestCache() end
        guide:Rebuild(true)
        -- A Journal destination may have been chosen while this refresh was queued.
        if self.manualWaypoint and self.currentWaypoint and self.currentWaypoint.source == "journalGiver" then return end
        if guide.TargetStep and guide:TargetStep() and guide.SetWaypointToCurrent then
            self.manualWaypoint = false
            guide:SetWaypointToCurrent(true, false)
        end
    end
    if C_Timer and C_Timer.After then C_Timer.After(self.NAVIGATE_AFTER_QUEST, Go) else Go() end
end

function QM:NavigateToNearestQuest()
    local quest, dist = self:GetNearestQuest()
    if quest then
        self:SetWaypointForQuest(quest.id)
        local distText = dist and (" (" .. self:FormatDistance(dist) .. ")") or ""
        print(L["MSG_PREFIX"] .. " " .. L["MSG_NAVIGATING_TO"] .. " |cFFFFD700" .. ((self.ShownTitle and self:ShownTitle(quest.id, quest.title)) or quest.title) .. "|r" .. distText)
    else
        -- Distinguish "no quests at all" from "quests exist but DB has no location data"
        local hasIncomplete = false
        for _, q in pairs(self.activeQuests or {}) do
            if not q.isComplete then hasIncomplete = true break end
        end
        if hasIncomplete then
            print("|cFFFFFF00QuestMaster:|r " .. (L["MSG_NO_LOCATION_NAV"]
                or "No location data found for your quests. Type /qm db for details."))
        else
            print("|cFFFFFF00QuestMaster:|r " .. L["MSG_NO_QUESTS_NAV"])
        end
    end
end

function QM:NavigateToNearestTurnIn()
    local nearestQuest = nil
    local nearestDist = math.huge

    -- Find nearest completed quest
    for questId, quest in pairs(self.activeQuests or {}) do
        if quest.isComplete then
            local loc = self:GetQuestTurnInLocation(questId)
            local locs = loc and {loc}
            if locs then
                local dist = self:GetDistanceToPoint(locs[1].x, locs[1].y, locs[1].mapId)
                if dist and dist < nearestDist then
                    nearestDist = dist
                    nearestQuest = quest
                end
            end
        end
    end

    if nearestQuest then
        self:SetWaypointForQuest(nearestQuest.id)
        local distText = nearestDist < math.huge and (" (" .. self:FormatDistance(nearestDist) .. ")") or ""
        print(L["MSG_PREFIX"] .. " " .. L["MSG_TURN_IN"] .. " |cFFFFD700" .. ((self.ShownTitle and self:ShownTitle(nearestQuest.id, nearestQuest.title)) or nearestQuest.title) .. "|r" .. distText)
    else
        print(L["MSG_PREFIX"] .. " " .. L["MSG_NO_COMPLETED"])
    end
end

-- ============================================================================
-- Quest Notes Functions
-- ============================================================================

function QM:GetQuestNote(questId)
    if not self.db.char.questNotes then
        self.db.char.questNotes = {}
    end
    return self.db.char.questNotes[questId]
end

-- Get max note length from settings (with fallback)
local function GetMaxNoteLength()
    return QM.db and QM.db.profile.advanced and QM.db.profile.advanced.maxNoteLength or 200
end

function QM:SetQuestNote(questId, note)
    if not self.db.char.questNotes then
        self.db.char.questNotes = {}
    end
    if note and note ~= "" then
        -- Limit note length to prevent excessive storage
        local maxLen = GetMaxNoteLength()
        if #note > maxLen then
            note = note:sub(1, maxLen)
        end
        self.db.char.questNotes[questId] = note
    else
        self.db.char.questNotes[questId] = nil
    end
end

function QM:HasQuestNote(questId)
    return self.db.char.questNotes and self.db.char.questNotes[questId] ~= nil
end

-- Quest Note Edit Dialog
function QM:ShowQuestNoteDialog(questId, questTitle)
    if not self.noteDialog then
        local dialog = CreateFrame("Frame", "QMNoteDialog", UIParent, "BackdropTemplate")
        dialog:SetSize(378, 216)
        QM.UI.GuildCase(dialog, 15)
        QM.UI.GuildBand(dialog, 30)
        QM.UI.GuildBadge(dialog, "guild_quill", 30, 12, 4)
        dialog:SetPoint("CENTER")
        dialog:SetFrameStrata("DIALOG")
        dialog:SetMovable(true)
        dialog:EnableMouse(true)
        -- In the style's colours, like every window
        dialog:SetBackdrop(QM:GetBackdrop("panel"))
        local r, g, bl = QM:SkinColor("bgDarkest")
        dialog:SetBackdropColor(r, g, bl, 0.98)
        r, g, bl = QM:SkinColor("border")
        dialog:SetBackdropBorderColor(r, g, bl, 1)
        dialog:SetScript("OnMouseDown", function(self) self:StartMoving() end)
        dialog:SetScript("OnMouseUp", function(self) self:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(self) end end)
        dialog:Hide()

        -- Title
        dialog.title = dialog:CreateFontString(nil, "OVERLAY")
        dialog.title:SetFont(QM:GetFont(), 12, "OUTLINE")
        dialog.title:SetPoint("TOP", 0, -12)

        -- Close button
        local closeBtn = QM.UI.CloseButton(dialog)
        closeBtn:SetPoint("TOPRIGHT", -2, -2)
        closeBtn:SetScript("OnClick", function() dialog:Hide() end)

        -- Quest name display
        dialog.questName = dialog:CreateFontString(nil, "OVERLAY")
        dialog.questName:SetFont(QM:GetFont(), 10, "")
        dialog.questName:SetPoint("TOP", 0, -41)
        dialog.questName:SetWordWrap(false)
        dialog.questName:SetWidth(320)
        dialog.questName:SetTextColor(Themed(1, 0.82, 0))

        -- Edit box container
        local editContainer = CreateFrame("Frame", nil, dialog, "BackdropTemplate")
        editContainer:SetSize(348, 100)
        QM.UI.NineSlice(editContainer, QM.UI.ArtRef("classic_field"), 9, nil, nil, "BACKGROUND", 2)
        editContainer:SetPoint("TOP", 0, -62)
        editContainer:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8"})
        do
            local r, g, b = QM:SkinColor("bgDarkest")
            editContainer:SetBackdropColor(r, g, b, 1)
        end

        -- Scrollframe for editbox
        local scrollFrame = QM.UI.ScrollFrame(editContainer, nil)
        scrollFrame:SetPoint("TOPLEFT", 5, -5)
        scrollFrame:SetPoint("BOTTOMRIGHT", -25, 5)

        -- Edit box
        local editBox = CreateFrame("EditBox", nil, scrollFrame)
        editBox:SetMultiLine(true)
        editBox:SetAutoFocus(false)
        editBox:SetFont(QM:GetFont(), 12, "")
        editBox:SetWidth(312)
        editBox:SetMaxLetters(GetMaxNoteLength())  -- Limit input based on settings
        editBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        scrollFrame:SetScrollChild(editBox)
        dialog.editBox = editBox

        -- Save button
        local saveBtn = QM.UI.PlainButton(dialog)
        saveBtn:SetSize(80, 24)
        saveBtn:SetPoint("BOTTOMRIGHT", -15, 13)
        QM.UI.NineSlice(saveBtn, QM.UI.ArtRef("classic_button"), 8, nil, nil, "BACKGROUND", 2)
        saveBtn:SetText(L["SAVE"])
        saveBtn:SetScript("OnClick", function()
            QM:SetQuestNote(dialog.questId, dialog.editBox:GetText())
            print(L["MSG_PREFIX"] .. " " .. L["MSG_NOTE_SAVED"] .. " |cFFFFD700" .. (dialog.questTitle or L["QUEST"]) .. "|r")
            dialog:Hide()
            QM:UpdateTracker()
        end)

        -- Delete button
        local deleteBtn = QM.UI.PlainButton(dialog)
        deleteBtn:SetSize(80, 24)
        deleteBtn:SetPoint("BOTTOMLEFT", 15, 13)
        deleteBtn:SetText(L["DELETE"])
        deleteBtn:SetScript("OnClick", function()
            QM:SetQuestNote(dialog.questId, nil)
            print(L["MSG_PREFIX"] .. " " .. L["MSG_NOTE_DELETED"] .. " |cFFFFD700" .. (dialog.questTitle or L["QUEST"]) .. "|r")
            dialog:Hide()
            QM:UpdateTracker()
        end)

        self.noteDialog = dialog
    end

    -- Setup dialog for this quest
    self.noteDialog.questId = questId
    self.noteDialog.questTitle = questTitle
    self.noteDialog.title:SetText(AccentCode() .. L[self:HasQuestNote(questId) and "EDIT_NOTE" or "ADD_NOTE"] .. "|r")
    self.noteDialog.questName:SetText(questTitle or L["UNKNOWN_QUEST"])
    self.noteDialog.editBox:SetText(self:GetQuestNote(questId) or "")
    self.noteDialog:Show()
    self.noteDialog.editBox:SetFocus()
end

-- ============================================================================
-- Quest Statistics Functions
-- ============================================================================

function QM:GetQuestStats()
    -- Use profile storage for persistent stats across sessions
    if not self.db.profile.questStats then
        self.db.profile.questStats = {
            totalCompleted = 0,
            totalAbandoned = 0,
            totalXPFromQuests = 0,
            questTimes = {},
            fastestQuests = {},
            slowestQuests = {},
            questsPerZone = {},
            questsPerHour = {},
            levelingTimes = {},
            sessionStats = {
                started = 0,
                completed = 0,
                xpGained = 0,
                timeStarted = 0,
            },
        }
    end
    return self.db.profile.questStats
end

function QM:TrackQuestCompletion(questId, questTitle, questLevel, xpReward, duration, quest)
    local stats = self:GetQuestStats()

    -- Increment totals
    stats.totalCompleted = (stats.totalCompleted or 0) + 1
    stats.totalXPFromQuests = (stats.totalXPFromQuests or 0) + (xpReward or 0)

    -- Track quest time
    if duration and duration > 0 then
        stats.questTimes = stats.questTimes or {}
        stats.questTimes[questId] = {
            title = questTitle,
            level = questLevel,
            duration = duration,
            xp = xpReward,
            timestamp = time(),
        }

        -- Update fastest/slowest quests
        self:UpdateQuestTimeRankings(questId, questTitle, duration)
    end

    -- Track quests per zone
    if quest then
        local zoneName = self:GetQuestZone(quest) or "Unknown"
        stats.questsPerZone = stats.questsPerZone or {}
        stats.questsPerZone[zoneName] = (stats.questsPerZone[zoneName] or 0) + 1
    end

    -- Track hourly stats
    local hour = date("%Y-%m-%d %H:00")
    stats.questsPerHour = stats.questsPerHour or {}
    stats.questsPerHour[hour] = (stats.questsPerHour[hour] or 0) + 1

    -- Update session stats
    stats.sessionStats = stats.sessionStats or {}
    stats.sessionStats.completed = (stats.sessionStats.completed or 0) + 1
    stats.sessionStats.xpGained = (stats.sessionStats.xpGained or 0) + (xpReward or 0)
end

function QM:UpdateQuestTimeRankings(questId, questTitle, duration)
    local stats = self:GetQuestStats()

    -- Update fastest quests (top 5)
    stats.fastestQuests = stats.fastestQuests or {}
    table.insert(stats.fastestQuests, {
        id = questId,
        title = questTitle,
        duration = duration,
    })
    table.sort(stats.fastestQuests, function(a, b) return a.duration < b.duration end)
    while #stats.fastestQuests > 5 do
        table.remove(stats.fastestQuests)
    end

    -- Update slowest quests (top 5)
    stats.slowestQuests = stats.slowestQuests or {}
    table.insert(stats.slowestQuests, {
        id = questId,
        title = questTitle,
        duration = duration,
    })
    table.sort(stats.slowestQuests, function(a, b) return a.duration > b.duration end)
    while #stats.slowestQuests > 5 do
        table.remove(stats.slowestQuests)
    end
end

function QM:GetStatsSummary()
    local stats = self:GetQuestStats()

    -- Calculate averages
    local totalTime = 0
    local questCount = 0
    for _, data in pairs(stats.questTimes or {}) do
        if data.duration then
            totalTime = totalTime + data.duration
            questCount = questCount + 1
        end
    end
    local avgTime = questCount > 0 and (totalTime / questCount) or 0

    -- Calculate quests per hour rate
    local sessionTime = GetTime() - (self.sessionStartTime or GetTime())
    local session = stats.sessionStats or {}
    local questsPerHour = sessionTime > 0 and ((session.completed or 0) / (sessionTime / 3600)) or 0

    return {
        totalCompleted = stats.totalCompleted or 0,
        totalAbandoned = stats.totalAbandoned or 0,
        totalXP = stats.totalXPFromQuests or 0,
        averageTime = avgTime,
        questsPerHour = questsPerHour,
        fastestQuest = stats.fastestQuests and stats.fastestQuests[1] or nil,
        slowestQuest = stats.slowestQuests and stats.slowestQuests[1] or nil,
        topZones = self:GetTopQuestZones(5),
        sessionCompleted = session.completed or 0,
        sessionXP = session.xpGained or 0,
    }
end

function QM:GetTopQuestZones(limit)
    local stats = self:GetQuestStats()
    local zones = {}

    for zone, count in pairs(stats.questsPerZone or {}) do
        table.insert(zones, {name = zone, count = count})
    end

    table.sort(zones, function(a, b) return a.count > b.count end)

    local result = {}
    for i = 1, math.min(limit, #zones) do
        result[i] = zones[i]
    end
    return result
end

function QM:ResetSessionStats()
    local stats = self:GetQuestStats()
    stats.sessionStats = {
        started = 0,
        completed = 0,
        xpGained = 0,
        timeStarted = GetTime(),
    }
    print(L["MSG_PREFIX"] .. " " .. L["MSG_SESSION_RESET"])
end

-- ============================================================================
-- Quest Database Search Functions
-- ============================================================================

function QM:SearchQuests(searchTerm, options)
    if not self.DB or not self.DB.quests then return {} end

    options = options or {}
    local results = {}
    local searchLower = searchTerm:lower()
    local maxResults = options.maxResults or 50
    local playerLevel = UnitLevel("player")

    for questId, questData in pairs(self.DB.quests) do
        if #results >= maxResults then break end

        local quest = self.DB:GetQuest(questId)
        if quest and quest.name then
            local nameLower = quest.name:lower()
            local match = false

            -- Name search
            if nameLower:find(searchLower, 1, true) then
                match = true
            end

            -- Quest ID search
            if tonumber(searchTerm) and questId == tonumber(searchTerm) then
                match = true
            end

            -- Apply filters
            if match and options.minLevel and quest.minLevel then
                if quest.minLevel < options.minLevel then match = false end
            end
            if match and options.maxLevel and quest.questLevel then
                if quest.questLevel > options.maxLevel then match = false end
            end
            if match and options.zoneId and quest.zone then
                if quest.zone ~= options.zoneId then match = false end
            end
            if match and options.hideCompleted then
                if self:IsQuestCompleted(questId) then match = false end
            end

            if match then
                table.insert(results, {
                    id = questId,
                    name = quest.name,
                    level = quest.questLevel,
                    minLevel = quest.minLevel,
                    zone = quest.zone,
                    isCompleted = self:IsQuestCompleted(questId),
                    isActive = self:IsQuestActive(questId),
                })
            end
        end
    end

    -- Sort by level
    table.sort(results, function(a, b)
        if a.level and b.level then
            return a.level < b.level
        end
        return (a.name or "") < (b.name or "")
    end)

    return results
end

function QM:GetQuestsForZone(zoneId)
    if not self.DB or not self.DB.quests then return {} end

    local results = {}
    local playerLevel = UnitLevel("player")

    for questId, _ in pairs(self.DB.quests) do
        local quest = self.DB:GetQuest(questId)
        if quest and quest.zone == zoneId then
            local levelDiff = (quest.questLevel or 0) - playerLevel
            -- Only show quests within reasonable level range
            if levelDiff >= -10 and levelDiff <= 5 then
                table.insert(results, {
                    id = questId,
                    name = quest.name,
                    level = quest.questLevel,
                    minLevel = quest.minLevel,
                    isCompleted = self:IsQuestCompleted(questId),
                    isActive = self:IsQuestActive(questId),
                })
            end
        end
    end

    table.sort(results, function(a, b)
        return (a.level or 0) < (b.level or 0)
    end)

    return results
end

-- Handed in: the game's completed flag - and, for a few seconds after the hand-in was seen
-- (QUEST_TURNED_IN, QM.recentTurnIns), also before the flag has caught up: the server sets it a
-- moment late, and meanwhile the quest was neither in the log nor done, so the guide and the map
-- offered it again ("accept" at the NPC it was just handed in to). RestedXP keeps the same window.
QM.RECENT_TURNIN = 10   -- seconds
function QM:IsQuestCompleted(questId)
    if type(questId) ~= "number" or questId <= 0 then return false end
    local seen = QM.recentTurnIns and QM.recentTurnIns[questId]
    if seen and GetTime and GetTime() - seen < QM.RECENT_TURNIN then return true end
    local check = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted
    if not check then return false end
    local ok, done = pcall(check, questId)
    return ok and done == true
end

-- Where a quest stands, in one word, asked of the game each time:
--   "failed"      in the log, and the game says it failed
--   "ready"       in the log, every objective done: can be handed in
--   "active"      in the log, in progress
--   "completed"   not in the log, and the game's completed flag is set
--   "notStarted"  not in the log, not completed: it may be offered, or not -
--                 that depends on level, class, faction and prerequisites,
--                 which is the availability rules' question, not this one
-- Abandoned and never started look the same to the game, so they are one
-- state. Nothing here is guessed: an unreadable answer is "notStarted", the
-- one state that makes no promise.
function QM:GetQuestState(questId)
    if type(questId) ~= "number" or questId <= 0 then return "notStarted" end
    local quest = self.activeQuests and self.activeQuests[questId]
    if quest then
        if quest.isFailed or quest.isComplete == -1 then return "failed" end
        if self.IsQuestReady and self:IsQuestReady(questId) then return "ready" end
        return "active"
    end
    if self:IsQuestCompleted(questId) then return "completed" end
    return "notStarted"
end

-- Make addon accessible globally for debugging
_G["QuestMaster"] = QM
