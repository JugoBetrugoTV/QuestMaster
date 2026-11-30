--[[
    QuestMaster Routes - Bundled packages
    -------------------------------------
    Two packages ship with the addon, and neither of them is a playable
    levelling route.

    QMDEMO is synthetic test data. Every step in it is made up: the quest ids
    are not real quest ids, the coordinates are not real coordinates, and the
    map id is a placeholder. It exists so that the format, the engine, the
    tracker block and the settings panel can be exercised on a live client
    without inventing content and passing it off as a route. It is marked
    `synthetic = true`, which makes QuestMaster label it as a demo everywhere
    it appears, in the library list, in the tracker header and in chat.

    Why there is no "real" route in here: a route that claims to level a
    character through WoW Forever has to be walked, on that client, by someone
    who checked every quest id and every coordinate against what the client
    actually does. Nothing in this repository has been. Shipping a plausible
    guess would be worse than shipping nothing, because a wrong route is
    indistinguishable from a broken addon from the inside.

    The free starter route (level 1-10) is therefore an empty shell: the
    package, its metadata and its ids exist and are stable, so that verified
    content can be dropped into it later without anybody's progress, bookmarks
    or settings changing. It carries no steps yet and says so.

    Bundled packages are not written to the saved variables - they come back
    from this file every session.
]]

local addonName, QM = ...

QM.Routes = QM.Routes or {}
local Routes = QM.Routes
local Schema = Routes.Schema
local Library = Routes.Library

-- The placeholder map. 1429 is Elwynn Forest on the Classic line, used here
-- only so the demo's coordinates resolve to somewhere rather than nowhere -
-- the positions themselves are not real locations of anything.
local DEMO_MAP = 1429

-- Quest ids in the demo are deliberately far above anything a Classic-line
-- client has ever issued, so they cannot collide with a real quest and cannot
-- be mistaken for one that was looked up.
local FAKE_QUEST_A = 999001
local FAKE_QUEST_B = 999002

-- ============================================================================
-- Synthetic demo package
-- ============================================================================

Library:RegisterBuiltin({
    schemaVersion = Schema.SCHEMA_VERSION,
    packageId = "qm.demo.synthetic",
    contentVersion = 1,
    name = "QuestMaster Demo (synthetic)",
    author = "QuestMaster Team",
    publisher = "QuestMaster",
    language = "enUS",
    synthetic = true,
    client = {
        -- No flavor and no interface bounds: the demo is meant to load on every
        -- client this addon supports, because its whole purpose is to test the
        -- machinery on whichever one is in front of you.
    },
    routes = {
        {
            routeId = "demo.walkthrough",
            name = "Synthetic walkthrough",
            description = "Made-up data. Exercises every step kind and every status.",
            levelMin = 1,
            levelMax = 60,
            steps = {
                -- A travel step: finishes by standing near the point.
                {
                    stepId = "s1",
                    kind = "TRAVEL",
                    map = DEMO_MAP, x = 41.50, y = 65.80,
                    text = "[demo] Walk to the synthetic marker",
                },
                -- A note: nothing observable, confirmed by hand.
                {
                    stepId = "s2",
                    kind = "NOTE",
                    text = "[demo] Press Confirm to continue - this is what a manual step looks like",
                },
                -- An accept step for a quest that does not exist. It will show
                -- as pending forever, which is the correct behaviour: the
                -- engine never invents a completion it cannot observe.
                {
                    stepId = "s3",
                    kind = "ACCEPT",
                    questId = FAKE_QUEST_A,
                    map = DEMO_MAP, x = 43.20, y = 63.10,
                    text = "[demo] Accept a quest that does not exist (stays pending on purpose)",
                    optional = true,
                },
                -- A guided manual step of the kind a real route uses for a
                -- vendor stop.
                {
                    stepId = "s4",
                    kind = "VENDOR",
                    map = DEMO_MAP, x = 42.10, y = 66.40,
                    text = "[demo] Sell and repair - guided, confirmed by hand",
                },
                -- A step that is blocked until the character is level 5, so
                -- the blocked state is visible on a fresh character.
                {
                    stepId = "s5",
                    kind = "NOTE",
                    text = "[demo] Blocked below level 5 - this is what a blocked step looks like",
                    requires = {
                        {type = "level", min = 5},
                    },
                },
                -- A branch: on a level 10+ character, jump past the next step.
                {
                    stepId = "s6",
                    kind = "NOTE",
                    text = "[demo] Branch point - level 10 and above skips ahead",
                    branch = {
                        {target = "s8", when = {{type = "level", min = 10}}},
                    },
                },
                {
                    stepId = "s7",
                    kind = "NOTE",
                    text = "[demo] Only reached below level 10",
                },
                {
                    stepId = "s8",
                    kind = "TURNIN",
                    questId = FAKE_QUEST_B,
                    map = DEMO_MAP, x = 40.80, y = 64.90,
                    text = "[demo] Hand in a quest that does not exist (stays pending on purpose)",
                    optional = true,
                },
                {
                    stepId = "s9",
                    kind = "NOTE",
                    text = "[demo] End of the synthetic walkthrough",
                },
            },
        },
    },
})

-- ============================================================================
-- Free starter route - the shell, not the content
-- ============================================================================
-- The ids below are the contract: packageId "qm.starter.1to10" and the four
-- routeIds are fixed from here on, so verified steps can be filled in later
-- without anyone losing progress or having to re-pick a route.
--
-- Until each one has steps that were actually walked and checked on the target
-- client, it carries exactly one step, which says so. A route with a single
-- honest note is not a broken route; an empty routes list would fail
-- validation, and a made-up route would fail the player.

local function Placeholder(routeId, name, faction, levelMin, levelMax)
    return {
        routeId = routeId,
        name = name,
        description = "Not filled in yet. Steps are added once they have been walked and verified on the target client.",
        levelMin = levelMin,
        levelMax = levelMax,
        faction = faction,
        steps = {
            {
                stepId = "s1",
                kind = "NOTE",
                text = "This starter route has no verified steps yet. Nothing here is guesswork, which is why it is empty.",
            },
        },
    }
end

Library:RegisterBuiltin({
    schemaVersion = Schema.SCHEMA_VERSION,
    packageId = "qm.starter.1to10",
    contentVersion = 1,
    name = "Starter routes 1-10 (empty)",
    author = "QuestMaster Team",
    publisher = "QuestMaster",
    language = "enUS",
    -- Marked synthetic while it holds nothing but placeholders, so it cannot
    -- be mistaken for finished content. The flag comes off in the same change
    -- that puts verified steps in.
    synthetic = true,
    routes = {
        Placeholder("starter.alliance.1to10", "Alliance 1-10 (empty)", "Alliance", 1, 10),
        Placeholder("starter.horde.1to10", "Horde 1-10 (empty)", "Horde", 1, 10),
    },
})
