--[[
    QuestMaster Routes - Schema
    ---------------------------
    The declarative description of a route package: what a package, a route and
    a step are allowed to contain, and what every one of those fields means.

    Two rules shape this file.

    1. Route data is data. A package never carries executable Lua - no
       functions, no loadstring, no metatables. Everything a step wants to test
       is expressed as a typed condition table that this addon knows how to
       evaluate. That is what makes a package safe to import from a website:
       the worst a malformed one can do is fail validation.

    2. A missing answer is "unknown", never "done". Every condition evaluates
       to true, false or nil, and nil means the client could not tell us. A
       step whose completion condition is unknown stays on screen and waits for
       the player, because the alternative - quietly marking it finished - is
       how a route silently walks someone past the quest they came for.

    Versioning is split in two, on purpose:

      schemaVersion   the shape of the format. Changes when this file changes.
                      QuestMaster refuses a package whose schema it does not
                      understand, because it cannot know what the new fields
                      mean.
      contentVersion  the author's own revision of the content. Changes every
                      time a step is edited. Progress is stored per content
                      version, so an update never silently rewrites where a
                      player stands (see Progress.lua).

    Coordinates are stored the way a player reads them off the map and the way
    the bundled database already stores them: 0-100 per axis. The engine divides
    by 100 exactly once, where it hands a point to QM:SetWaypoint, which - like
    HereBeDragons - works in 0-1.
]]

local addonName, QM = ...

QM.Routes = QM.Routes or {}
local Routes = QM.Routes

local Schema = {}
Routes.Schema = Schema

-- The format this build can read and writes. Bumped only when the shape of a
-- package changes in a way an older QuestMaster could not interpret.
Schema.SCHEMA_VERSION = 1

-- The oldest schema this build still accepts. Kept separate so a later build
-- can keep reading version 1 packages while writing version 2.
Schema.MIN_SCHEMA_VERSION = 1

-- ============================================================================
-- Step status
-- ============================================================================
-- Four states, and they are not interchangeable. "unknown" exists so that a
-- client that cannot answer a question is never mistaken for a client that
-- answered "no".

Schema.STATUS = {
    PENDING = "pending",   -- not done, and we could tell: work on it
    DONE    = "done",      -- provably finished
    SKIPPED = "skipped",   -- the player chose to pass it by
    BLOCKED = "blocked",   -- a requirement is provably not met right now
    UNKNOWN = "unknown",   -- the client could not answer; do not advance past it
}

-- ============================================================================
-- Step kinds
-- ============================================================================
-- autoDetect says whether QuestMaster can observe completion on its own on the
-- clients this addon supports. Where it cannot, the step is a guided manual
-- one: it shows what to do and where, and the player confirms it. That is the
-- honest option - inventing a detection that half works is worse than asking.

Schema.STEP_KINDS = {
    -- Go somewhere. Completed by standing close enough to the point.
    TRAVEL = {
        needsPoint = true,
        autoDetect = true,
        labelKey = "ROUTE_STEP_TRAVEL",
    },
    -- Pick up a quest. Completed when the quest is in the log (or already
    -- turned in, so a returning character is not sent back to the giver).
    ACCEPT = {
        needsPoint = false,
        needsQuest = true,
        autoDetect = true,
        labelKey = "ROUTE_STEP_ACCEPT",
    },
    -- Work on one objective of a quest, or on the quest as a whole when no
    -- objective index is given.
    OBJECTIVE = {
        needsPoint = false,
        needsQuest = true,
        autoDetect = true,
        labelKey = "ROUTE_STEP_OBJECTIVE",
    },
    -- Hand a quest in. Completed only by the quest actually being turned in -
    -- never by its objectives being finished, which is a different state.
    TURNIN = {
        needsPoint = false,
        needsQuest = true,
        autoDetect = true,
        labelKey = "ROUTE_STEP_TURNIN",
    },
    -- A written hint. Always confirmed by hand.
    NOTE = {
        needsPoint = false,
        autoDetect = false,
        labelKey = "ROUTE_STEP_NOTE",
    },
    -- Buy, train, fly, set the hearthstone. QuestMaster does not currently
    -- observe any of these reliably on the Classic line (a vendor frame opening
    -- is not proof that anything was bought, and the flight master list is not
    -- exposed as "have I unlocked this node"), so they are guided manual steps.
    -- Each one keeps its own kind rather than collapsing into NOTE, so the icon,
    -- the wording and a later automatic detection have somewhere to attach.
    -- Go to a vendor. Manual on its own, but an author who says WHICH item and
    -- how many turns it into a step QuestMaster can see finish, because bag
    -- counts are one of the few things every client answers honestly.
    VENDOR = {
        needsPoint = false,
        autoDetect = false,
        detectsWith = "item",
        labelKey = "ROUTE_STEP_VENDOR",
    },
    -- Same shape: a trainer visit is manual, learning a named spell is not.
    TRAINER = {
        needsPoint = false,
        autoDetect = false,
        detectsWith = "spell",
        labelKey = "ROUTE_STEP_TRAINER",
    },
    -- Taking a flight. Being on some taxi does not say it is the flight the
    -- route meant, so the step itself stays manual. The one exception is NPC
    -- automation: when it took the flight to the step's `destination` itself,
    -- it confirms the step once the client reports the player on a taxi.
    FLIGHT = {
        needsPoint = false,
        autoDetect = false,
        labelKey = "ROUTE_STEP_FLIGHT",
    },
    -- Using the hearthstone. With a bindLocation the engine can see the bind
    -- change; using it to travel is still manual.
    HEARTH = {
        needsPoint = false,
        autoDetect = false,
        detectsWith = "bind",
        labelKey = "ROUTE_STEP_HEARTH",
    },

    -- ------------------------------------------------------------------
    -- Kinds that carry their own detection
    -- ------------------------------------------------------------------
    -- Each of these needs one field, and with it the engine can watch the
    -- step finish. Without that field they are refused at validation rather
    -- than silently degrading to "confirm by hand" - a step that says BUY but
    -- names no item is an author mistake, not a manual step.

    -- Buy something. Finished when the bags hold `count` of `itemId`.
    BUY = {
        needsPoint = false,
        needsItem = true,
        autoDetect = true,
        labelKey = "ROUTE_STEP_BUY",
    },
    -- Get something by any means - loot, quest reward, a drop. Same test as
    -- BUY; a separate kind because the wording a player needs is different.
    COLLECT = {
        needsPoint = false,
        needsItem = true,
        autoDetect = true,
        labelKey = "ROUTE_STEP_COLLECT",
    },
    -- Put an item on. Finished when it is in an equipped slot.
    EQUIP = {
        needsPoint = false,
        needsItem = true,
        autoDetect = true,
        labelKey = "ROUTE_STEP_EQUIP",
    },
    -- Learn a spell. Finished when the client says the player knows it.
    TRAIN = {
        needsPoint = false,
        needsSpell = true,
        autoDetect = true,
        labelKey = "ROUTE_STEP_TRAIN",
    },
    -- Reach a skill level - a weapon skill, a profession.
    SKILL = {
        needsPoint = false,
        needsSkill = true,
        autoDetect = true,
        labelKey = "ROUTE_STEP_SKILL",
    },
    -- Set the hearthstone somewhere. Finished when the bind location matches.
    BIND = {
        needsPoint = false,
        needsBind = true,
        autoDetect = true,
        labelKey = "ROUTE_STEP_BIND",
    },
    -- Grind to a level before carrying on. The one step where "go kill things
    -- for a while" is the actual instruction.
    GRIND = {
        needsPoint = false,
        needsLevel = true,
        autoDetect = true,
        labelKey = "ROUTE_STEP_GRIND",
    },
    -- Drop a quest. Finished when it is out of the log and was not handed in.
    ABANDON = {
        needsPoint = false,
        needsQuest = true,
        autoDetect = true,
        labelKey = "ROUTE_STEP_ABANDON",
    },
    -- Reach a standing with a faction.
    REPUTATION = {
        needsPoint = false,
        needsFaction = true,
        autoDetect = true,
        labelKey = "ROUTE_STEP_REPUTATION",
    },

    -- ------------------------------------------------------------------
    -- Guided manual kinds
    -- ------------------------------------------------------------------
    -- Nothing here is observable on the Classic line without guessing, so
    -- each shows what to do and where, and the player confirms. They are
    -- separate kinds rather than all being NOTE so the wording, the icon and
    -- a later detection have somewhere to attach.

    -- Use an item. `itemId` is optional and only decorates the line: the
    -- client does not report "the player used this", so a USE step that
    -- auto-completed would be inventing it.
    USE = {
        needsPoint = false,
        autoDetect = false,
        labelKey = "ROUTE_STEP_USE",
    },
    -- Kill or target something. Carries an npcId so the tracker can offer a
    -- target line; what counts as "done" is the quest objective, not this.
    TARGET = {
        needsPoint = false,
        autoDetect = false,
        labelKey = "ROUTE_STEP_TARGET",
    },
    -- Pick a dialogue option. Gossip text is localised and reordered between
    -- builds, so matching it automatically is a trap.
    GOSSIP = {
        needsPoint = false,
        autoDetect = false,
        labelKey = "ROUTE_STEP_GOSSIP",
    },
    -- Die on purpose to travel. Deliberately never automatic.
    DEATHSKIP = {
        needsPoint = false,
        autoDetect = false,
        labelKey = "ROUTE_STEP_DEATHSKIP",
    },
    -- Repair and sell.
    REPAIR = {
        needsPoint = false,
        autoDetect = false,
        labelKey = "ROUTE_STEP_REPAIR",
    },
    -- Run a dungeon. Far too much happens in one for a step to track it.
    DUNGEON = {
        needsPoint = false,
        autoDetect = false,
        labelKey = "ROUTE_STEP_DUNGEON",
    },
    -- Pick up a flight point. Whether a node is known is not exposed outside
    -- the flight master's own window on this API, so it is confirmed by hand.
    FLIGHTPATH = {
        needsPoint = false,
        autoDetect = false,
        labelKey = "ROUTE_STEP_FLIGHTPATH",
    },
}

-- A quest step may be marked `repeatable = true`.
--
-- This exists because of one specific, silent failure. An ACCEPT step is
-- normally satisfied by "the quest is in the log" OR "the quest was already
-- turned in" - the second half is what stops a returning character being sent
-- back to a giver for a quest they finished months ago.
--
-- For a repeatable or daily quest that second half is exactly wrong. The
-- quest CAN be picked up again, and must be: skipping it because of a turn-in
-- from a previous run walks the player straight past the thing the route
-- exists to send them to. Marking the step repeatable drops the historical
-- test, so only a turn-in this engine actually watched counts.
--
-- QuestMaster also notices a repeating quest on its own where the client says
-- so (the quest log's `frequency` field, once the quest is in the log), but
-- that only works while it is in the log - which is too late to stop the step
-- being skipped. The author's flag is the reliable half.

-- Order used wherever a list of kinds is offered to an author: the ones used
-- on almost every step first, then the rest grouped by what they are about.
Schema.STEP_KIND_ORDER = {
    -- the spine of any route
    "TRAVEL", "ACCEPT", "OBJECTIVE", "TURNIN", "NOTE",
    -- things the engine can watch finish
    "BUY", "COLLECT", "EQUIP", "TRAIN", "SKILL", "BIND", "GRIND",
    "ABANDON", "REPUTATION",
    -- guided, confirmed by hand
    "VENDOR", "TRAINER", "REPAIR", "USE", "TARGET", "GOSSIP",
    "FLIGHT", "FLIGHTPATH", "HEARTH", "DEATHSKIP", "DUNGEON",
}

-- The extra fields a step may carry beyond stepId/kind/point/quest/text, and
-- which kinds require them. Kept in one table so validation, the codec and
-- the editor form all read the same list - three copies of this would drift.
Schema.STEP_EXTRA_FIELDS = {
    itemId      = {kind = "number", min = 1, max = 99999999, integer = true},
    count       = {kind = "number", min = 1, max = 10000, integer = true},
    spellId     = {kind = "number", min = 1, max = 99999999, integer = true},
    npcId       = {kind = "number", min = 1, max = 99999999, integer = true},
    skill       = {kind = "string", maxLength = 64},
    skillLevel  = {kind = "number", min = 1, max = 1200, integer = true},
    factionId   = {kind = "number", min = 1, max = 99999, integer = true},
    standing    = {kind = "number", min = 1, max = 8, integer = true},
    level       = {kind = "number", min = 1, max = 255, integer = true},
    bindLocation = {kind = "string", maxLength = 64},
    gossip      = {kind = "string", maxLength = 120},
    -- Where a FLIGHT step flies to: matched against the flight master's own
    -- node names, case-insensitively, as a substring ("Sentinel Hill" matches
    -- "Sentinel Hill, Westfall").
    destination = {kind = "string", maxLength = 64},
}

-- What each `needsX` flag on a step kind actually requires.
Schema.STEP_REQUIREMENTS = {
    needsItem    = {fields = {"itemId"},                 what = "an itemId"},
    needsSpell   = {fields = {"spellId"},                what = "a spellId"},
    needsSkill   = {fields = {"skill", "skillLevel"},    what = "a skill and skillLevel"},
    needsBind    = {fields = {"bindLocation"},           what = "a bindLocation"},
    needsLevel   = {fields = {"level"},                  what = "a level"},
    needsFaction = {fields = {"factionId", "standing"},  what = "a factionId and standing"},
}

-- ============================================================================
-- Conditions
-- ============================================================================
-- A condition is a table with a `type` and the fields that type declares. It is
-- used in two places on a step:
--
--   requires     must hold before the step is offered. If one is provably
--                false the step is BLOCKED; if one is unknown the step is
--                still offered, because refusing to show a step over a
--                question we could not ask is the worse failure.
--   completeWhen the step counts as done once all of them hold. If any is
--                unknown the step stays PENDING and waits.
--
-- `fields` lists what the condition carries and how it is checked at import.
-- `evaluator` is the name of the function in Engine.lua that answers it - a
-- name, not a function, so a package can never name one that is not there.

local function Field(kind, opts)
    opts = opts or {}
    return {
        kind = kind,                 -- "number" | "string" | "boolean" | "list"
        required = opts.required or false,
        min = opts.min,
        max = opts.max,
        maxLength = opts.maxLength,
        -- A fixed list of allowed text values. A misspelt value ("hardocre")
        -- would otherwise validate and then silently never match.
        oneOf = opts.oneOf,
    }
end

Schema.CONDITION_TYPES = {
    -- Character level within a range. Either bound may be left out.
    level = {
        evaluator = "EvalLevel",
        fields = {
            min = Field("number", {min = 1, max = 255}),
            max = Field("number", {min = 1, max = 255}),
        },
    },
    -- The quest is in the log right now. Accepting is its own state: a quest
    -- that was accepted and turned in is no longer "in the log".
    questInLog = {
        evaluator = "EvalQuestInLog",
        fields = {questId = Field("number", {required = true, min = 1})},
    },
    -- Every objective of the quest is finished, so it can be handed in. This
    -- is NOT the same as turned in, and the two must never be folded together.
    questReady = {
        evaluator = "EvalQuestReady",
        fields = {questId = Field("number", {required = true, min = 1})},
    },
    -- The game says the quest failed (a timed or an escort quest that ran
    -- out or lost its NPC). A failed quest is neither ready nor handed in: it
    -- has to be abandoned and taken again. false while it runs or is done,
    -- and for a quest that is not in the log; never a guess.
    questFailed = {
        evaluator = "EvalQuestFailed",
        fields = {questId = Field("number", {required = true, min = 1})},
    },
    -- The quest has actually been handed in (the client's completed flag).
    questTurnedIn = {
        evaluator = "EvalQuestTurnedIn",
        fields = {questId = Field("number", {required = true, min = 1})},
    },
    -- One numbered objective of a quest is finished.
    questObjective = {
        evaluator = "EvalQuestObjective",
        fields = {
            questId = Field("number", {required = true, min = 1}),
            index = Field("number", {required = true, min = 1, max = 32}),
        },
    },
    -- Another step of the same route is done or skipped.
    stepDone = {
        evaluator = "EvalStepDone",
        fields = {stepId = Field("string", {required = true, maxLength = 64})},
    },
    -- The player is within `radius` yards of a point. Without a point of its
    -- own it uses the step's own point.
    nearPoint = {
        evaluator = "EvalNearPoint",
        fields = {
            map = Field("number", {min = 1}),
            x = Field("number", {min = 0, max = 100}),
            y = Field("number", {min = 0, max = 100}),
            radius = Field("number", {min = 1, max = 2000}),
        },
    },
    -- The player is on this map (a zone check that does not need coordinates).
    onMap = {
        evaluator = "EvalOnMap",
        fields = {map = Field("number", {required = true, min = 1})},
    },
    -- How the player has said they play (Settings -> Routes -> Playstyle).
    -- Lets an author mark group quests, hardcore detours or self-found
    -- alternatives: make the step optional and require the playstyle, and
    -- players who do not play that way pass over it; or branch on it.
    --   group      willing to do group content
    --   solo       not
    --   hardcore   a hardcore character (the client's own rule where it has
    --              one, otherwise the player's setting)
    --   softcore   not hardcore
    --   selffound  self-found: no trading, no auction house
    playstyle = {
        evaluator = "EvalPlaystyle",
        fields = {value = Field("string", {required = true, maxLength = 16,
            oneOf = {"group", "solo", "hardcore", "softcore", "selffound"}})},
    },
    -- Character identity. Used for branching a route by who is walking it.
    faction = {
        evaluator = "EvalFaction",
        fields = {value = Field("string", {required = true, maxLength = 16})},
    },
    race = {
        evaluator = "EvalRace",
        fields = {value = Field("string", {required = true, maxLength = 32})},
    },
    class = {
        evaluator = "EvalClass",
        fields = {value = Field("string", {required = true, maxLength = 32})},
    },
    -- Carrying an item. Count defaults to 1.
    hasItem = {
        evaluator = "EvalHasItem",
        fields = {
            itemId = Field("number", {required = true, min = 1}),
            count = Field("number", {min = 1, max = 1000}),
        },
    },
    -- The quest is NOT in the log. There is no general "not" wrapper - that
    -- would double the surface of every condition - so the handful of
    -- negatives that routes actually need are their own types.
    questNotInLog = {
        evaluator = "EvalQuestNotInLog",
        fields = {questId = Field("number", {required = true, min = 1})},
    },
    -- The player knows a spell. The reliable half of a trainer step.
    spellKnown = {
        evaluator = "EvalSpellKnown",
        fields = {spellId = Field("number", {required = true, min = 1})},
    },
    -- A skill line has reached a level: a weapon skill, a profession.
    skillLevel = {
        evaluator = "EvalSkillLevel",
        fields = {
            skill = Field("string", {required = true, maxLength = 64}),
            level = Field("number", {required = true, min = 1, max = 1200}),
        },
    },
    -- The item is worn, not merely carried.
    equipped = {
        evaluator = "EvalEquipped",
        fields = {itemId = Field("number", {required = true, min = 1})},
    },
    -- Carrying at least this much money, in copper.
    money = {
        evaluator = "EvalMoney",
        fields = {copper = Field("number", {required = true, min = 1})},
    },
    -- Standing with a faction. 1 hated .. 4 neutral .. 8 exalted.
    reputation = {
        evaluator = "EvalReputation",
        fields = {
            factionId = Field("number", {required = true, min = 1}),
            standing = Field("number", {required = true, min = 1, max = 8}),
        },
    },
    -- The hearthstone is set here. Matched case-insensitively against the
    -- client's own bind location text.
    boundAt = {
        evaluator = "EvalBoundAt",
        fields = {value = Field("string", {required = true, maxLength = 64})},
    },
    -- The player confirmed the step by hand. The only condition whose answer
    -- comes from the player rather than from the client.
    manual = {
        evaluator = "EvalManual",
        fields = {},
    },

    -- Since the step became the current one (2.15.0). A player asked for a step "sell your
    -- junk" that goes on by itself once anything was sold; Guidelime's [V] and [R] steps finish
    -- on a visit to a vendor. These count from the moment the step is reached: the money then,
    -- a vendor window opened since. Kept for the session - after a /reload they count anew.
    -- A step not reached yet has no such moment and is not done.
    --   merchantVisited  a vendor's window was opened
    --   repairVisited    ... one that repairs
    --   moneyGained      at least this much copper more than then (selling, looting)
    --   moneySpent       at least this much copper less than then (buying, training)
    merchantVisited = {
        evaluator = "EvalMerchantVisited",
        fields = {},
    },
    repairVisited = {
        evaluator = "EvalRepairVisited",
        fields = {},
    },
    moneyGained = {
        evaluator = "EvalMoneyGained",
        fields = {copper = Field("number", {required = true, min = 1})},
    },
    moneySpent = {
        evaluator = "EvalMoneySpent",
        fields = {copper = Field("number", {required = true, min = 1})},
    },
    -- At least this many free slots in the bags (not counting special bags).
    freeBagSlots = {
        evaluator = "EvalFreeBagSlots",
        fields = {count = Field("number", {required = true, min = 1, max = 200})},
    },
    -- The item is not in the bags any more (Guidelime's [CI] with an amount of 0).
    notHasItem = {
        evaluator = "EvalNotHasItem",
        fields = {itemId = Field("number", {required = true, min = 1})},
    },
}

-- Conditions that need QuestMaster 2.15.0 or newer to be read: an older copy refuses a package
-- that uses them ("unknown condition"), so the Route Studio says so beside them.
Schema.CONDITIONS_SINCE = {
    merchantVisited = "2.15.0", repairVisited = "2.15.0", moneyGained = "2.15.0",
    moneySpent = "2.15.0", freeBagSlots = "2.15.0", notHasItem = "2.15.0",
}

-- ============================================================================
-- Limits
-- ============================================================================
-- An imported package is untrusted input. These bounds are what keeps a
-- malformed or hostile paste from turning into a frozen client.

Schema.LIMITS = {
    maxRoutesPerPackage = 64,
    maxStepsPerRoute = 2000,
    maxConditionsPerStep = 16,
    maxBranchesPerStep = 8,
    maxTextLength = 400,
    maxIdLength = 64,
    maxNameLength = 120,
    maxPackagesInLibrary = 128,
}

-- Ids have to survive a round trip through the text format and stay usable as
-- table keys, so they are restricted to a plain alphabet. The dot is allowed
-- because it is how publishers namespace a package ("nexus.starter.human").
local ID_PATTERN = "^[%w%._%-]+$"

function Schema.IsValidId(value, maxLength)
    if type(value) ~= "string" then return false end
    if #value == 0 or #value > (maxLength or Schema.LIMITS.maxIdLength) then return false end
    return value:match(ID_PATTERN) ~= nil
end

-- ============================================================================
-- Validation
-- ============================================================================
-- Returns ok, errors, warnings. Errors mean the package is not usable and is
-- rejected. Warnings mean it loads but something in it will not do what the
-- author probably meant - an unreachable step, a point outside the map.
--
-- Validation runs on import, not on every use: a package in the library has
-- already been through here.

local function AddError(errors, format, ...)
    if select("#", ...) > 0 then
        errors[#errors + 1] = string.format(format, ...)
    else
        errors[#errors + 1] = format
    end
end

-- No package may contain a function, a coroutine or userdata anywhere in its
-- tree. This is the single check that makes "no executable code in route data"
-- true rather than merely intended, and it also catches the recursive table a
-- hand-built package could otherwise smuggle in.
local function ScanForCode(value, errors, path, seen, depth)
    local kind = type(value)

    if kind == "function" or kind == "userdata" or kind == "thread" then
        AddError(errors, "%s holds executable %s - route data must be plain data", path, kind)
        return false
    end

    if kind ~= "table" then return true end

    if depth > 12 then
        AddError(errors, "%s is nested too deeply", path)
        return false
    end

    if seen[value] then
        AddError(errors, "%s refers back into itself", path)
        return false
    end
    seen[value] = true

    if getmetatable(value) ~= nil then
        AddError(errors, "%s carries a metatable", path)
        return false
    end

    local ok = true
    for k, v in pairs(value) do
        local keyKind = type(k)
        if keyKind ~= "string" and keyKind ~= "number" then
            AddError(errors, "%s has a key that is neither a name nor a number", path)
            ok = false
            break
        end
        if not ScanForCode(v, errors, path .. "." .. tostring(k), seen, depth + 1) then
            ok = false
            break
        end
    end

    seen[value] = nil
    return ok
end
Schema.ScanForCode = ScanForCode

local function CheckField(container, name, field, errors, path)
    local value = container[name]

    if value == nil then
        if field.required then
            AddError(errors, "%s is missing %s", path, name)
            return false
        end
        return true
    end

    if field.kind == "number" then
        if type(value) ~= "number" then
            AddError(errors, "%s.%s is not a number", path, name)
            return false
        end
        if value ~= value then   -- NaN survives every comparison below
            AddError(errors, "%s.%s is not a number", path, name)
            return false
        end
        if field.min and value < field.min then
            AddError(errors, "%s.%s is below %s", path, name, tostring(field.min))
            return false
        end
        if field.max and value > field.max then
            AddError(errors, "%s.%s is above %s", path, name, tostring(field.max))
            return false
        end
    elseif field.kind == "string" then
        if type(value) ~= "string" then
            AddError(errors, "%s.%s is not text", path, name)
            return false
        end
        if field.maxLength and #value > field.maxLength then
            AddError(errors, "%s.%s is longer than %d characters", path, name, field.maxLength)
            return false
        end
        if field.oneOf then
            local allowed = false
            for _, option in ipairs(field.oneOf) do
                if option == value then allowed = true break end
            end
            if not allowed then
                AddError(errors, "%s.%s must be one of: %s", path, name, table.concat(field.oneOf, ", "))
                return false
            end
        end
    elseif field.kind == "boolean" then
        if type(value) ~= "boolean" then
            AddError(errors, "%s.%s is not yes/no", path, name)
            return false
        end
    end

    return true
end

local function ValidateCondition(cond, errors, path)
    if type(cond) ~= "table" then
        AddError(errors, "%s is not a condition", path)
        return false
    end

    local def = Schema.CONDITION_TYPES[cond.type]
    if not def then
        AddError(errors, "%s uses the unknown condition '%s'", path, tostring(cond.type))
        return false
    end

    local ok = true
    for name, field in pairs(def.fields) do
        if not CheckField(cond, name, field, errors, path) then ok = false end
    end

    -- An unknown field is almost always a typo in a field name, and a typo that
    -- is silently ignored turns into a condition that never does what it says.
    for name in pairs(cond) do
        if name ~= "type" and not def.fields[name] then
            AddError(errors, "%s.%s is not a field of the '%s' condition", path, name, cond.type)
            ok = false
        end
    end

    -- nearPoint without its own point borrows the step's, so it is only an
    -- error when neither exists - checked by the caller, which knows the step.
    return ok
end
Schema.ValidateCondition = ValidateCondition

local function ValidateConditionList(list, errors, path, limit)
    if list == nil then return true end
    if type(list) ~= "table" then
        AddError(errors, "%s is not a list of conditions", path)
        return false
    end
    if #list > limit then
        AddError(errors, "%s holds more than %d conditions", path, limit)
        return false
    end

    local ok = true
    for i = 1, #list do
        if not ValidateCondition(list[i], errors, string.format("%s[%d]", path, i)) then
            ok = false
        end
    end
    return ok
end

local function ValidateStep(step, errors, warnings, path, stepIds)
    if type(step) ~= "table" then
        AddError(errors, "%s is not a step", path)
        return false
    end

    local ok = true

    if not Schema.IsValidId(step.stepId) then
        AddError(errors, "%s has no usable stepId", path)
        return false   -- everything below reports against the id, so stop here
    end

    if stepIds[step.stepId] then
        AddError(errors, "%s repeats the stepId '%s'", path, step.stepId)
        ok = false
    end
    stepIds[step.stepId] = true

    local kind = Schema.STEP_KINDS[step.kind]
    if not kind then
        AddError(errors, "step '%s' uses the unknown kind '%s'", step.stepId, tostring(step.kind))
        return false
    end

    -- Position: both axes or neither, and a map to read them against.
    local hasX, hasY = step.x ~= nil, step.y ~= nil
    if hasX ~= hasY then
        AddError(errors, "step '%s' has only one of x/y", step.stepId)
        ok = false
    end
    if hasX and hasY then
        if not CheckField(step, "x", Field("number", {min = 0, max = 100}), errors, "step '" .. step.stepId .. "'") then ok = false end
        if not CheckField(step, "y", Field("number", {min = 0, max = 100}), errors, "step '" .. step.stepId .. "'") then ok = false end
        if type(step.map) ~= "number" or step.map <= 0 then
            AddError(errors, "step '%s' has coordinates but no map", step.stepId)
            ok = false
        end
    end

    if kind.needsPoint and not (hasX and hasY) then
        AddError(errors, "step '%s' is a %s step and needs a point", step.stepId, step.kind)
        ok = false
    end

    if kind.needsQuest and (type(step.questId) ~= "number" or step.questId <= 0) then
        AddError(errors, "step '%s' is a %s step and needs a questId", step.stepId, step.kind)
        ok = false
    end

    -- The extra fields, and the ones this kind cannot do without.
    --
    -- A kind that carries its own detection is refused when the field that
    -- detection reads is missing, rather than quietly becoming a
    -- confirm-by-hand step. A BUY step that names no item is an author
    -- mistake; letting it through would ship a route with a step that can
    -- never be satisfied except by the player noticing and pressing Confirm.
    for name, spec in pairs(Schema.STEP_EXTRA_FIELDS) do
        if not CheckField(step, name, Field(spec.kind, {
            min = spec.min, max = spec.max, maxLength = spec.maxLength,
        }), errors, "step '" .. step.stepId .. "'") then
            ok = false
        end
        if spec.integer and type(step[name]) == "number"
            and step[name] ~= math.floor(step[name]) then
            AddError(errors, "step '%s'.%s must be a whole number", step.stepId, name)
            ok = false
        end
    end

    for flag, requirement in pairs(Schema.STEP_REQUIREMENTS) do
        if kind[flag] then
            for _, name in ipairs(requirement.fields) do
                if step[name] == nil then
                    AddError(errors, "step '%s' is a %s step and needs %s",
                        step.stepId, step.kind, requirement.what)
                    ok = false
                    break
                end
            end
        end
    end

    -- `count` without an item is meaningless, and reads as if it were doing
    -- something.
    if step.count ~= nil and step.itemId == nil then
        AddError(errors, "step '%s' has a count but no itemId", step.stepId)
        ok = false
    end

    if step.objective ~= nil and (type(step.objective) ~= "number" or step.objective < 1 or step.objective > 32) then
        AddError(errors, "step '%s' has an unusable objective index", step.stepId)
        ok = false
    end

    if step.text ~= nil then
        if type(step.text) ~= "string" then
            AddError(errors, "step '%s' has text that is not text", step.stepId)
            ok = false
        elseif #step.text > Schema.LIMITS.maxTextLength then
            AddError(errors, "step '%s' has text longer than %d characters",
                step.stepId, Schema.LIMITS.maxTextLength)
            ok = false
        end
    end

    if step.optional ~= nil and type(step.optional) ~= "boolean" then
        AddError(errors, "step '%s' has an optional flag that is not yes/no", step.stepId)
        ok = false
    end

    if step.repeatable ~= nil then
        if type(step.repeatable) ~= "boolean" then
            AddError(errors, "step '%s' has a repeatable flag that is not yes/no", step.stepId)
            ok = false
        elseif not kind.needsQuest then
            -- The flag only means anything for a quest step. Allowing it
            -- elsewhere would let an author believe they had marked something
            -- that has no effect.
            AddError(errors, "step '%s' is a %s step, which cannot be repeatable",
                step.stepId, step.kind)
            ok = false
        end
    end

    if not ValidateConditionList(step.requires, errors,
        string.format("step '%s' requires", step.stepId), Schema.LIMITS.maxConditionsPerStep) then ok = false end
    if not ValidateConditionList(step.completeWhen, errors,
        string.format("step '%s' completeWhen", step.stepId), Schema.LIMITS.maxConditionsPerStep) then ok = false end

    -- A nearPoint condition with no point of its own borrows the step's.
    for _, list in ipairs({step.requires or {}, step.completeWhen or {}}) do
        for _, cond in ipairs(list) do
            if type(cond) == "table" and cond.type == "nearPoint"
                and cond.x == nil and not (hasX and hasY) then
                AddError(errors, "step '%s' tests nearPoint but neither the condition nor the step has a point",
                    step.stepId)
                ok = false
            end
        end
    end

    -- A step with no automatic detection and no completion condition of its own
    -- is a manual step. Say so in the data instead of leaving it implied, so
    -- the engine never has to guess.
    if step.branch ~= nil then
        if type(step.branch) ~= "table" then
            AddError(errors, "step '%s' has a branch that is not a list", step.stepId)
            ok = false
        elseif #step.branch > Schema.LIMITS.maxBranchesPerStep then
            AddError(errors, "step '%s' has more than %d branches", step.stepId, Schema.LIMITS.maxBranchesPerStep)
            ok = false
        else
            for i, branch in ipairs(step.branch) do
                local branchPath = string.format("step '%s' branch[%d]", step.stepId, i)
                if type(branch) ~= "table" then
                    AddError(errors, "%s is not a branch", branchPath)
                    ok = false
                else
                    if not Schema.IsValidId(branch.target) then
                        AddError(errors, "%s has no usable target", branchPath)
                        ok = false
                    end
                    if not ValidateConditionList(branch.when, errors, branchPath .. " when",
                        Schema.LIMITS.maxConditionsPerStep) then ok = false end
                end
            end
        end
    end

    return ok
end

local function ValidateRoute(route, errors, warnings, index, routeIds)
    local path = string.format("route[%d]", index)

    if type(route) ~= "table" then
        AddError(errors, "%s is not a route", path)
        return false
    end

    if not Schema.IsValidId(route.routeId) then
        AddError(errors, "%s has no usable routeId", path)
        return false
    end
    if routeIds[route.routeId] then
        AddError(errors, "the routeId '%s' is used twice", route.routeId)
        return false
    end
    routeIds[route.routeId] = true

    path = string.format("route '%s'", route.routeId)
    local ok = true

    if not CheckField(route, "name", Field("string", {required = true, maxLength = Schema.LIMITS.maxNameLength}), errors, path) then ok = false end
    if not CheckField(route, "levelMin", Field("number", {min = 1, max = 255}), errors, path) then ok = false end
    if not CheckField(route, "levelMax", Field("number", {min = 1, max = 255}), errors, path) then ok = false end

    if route.levelMin and route.levelMax and route.levelMin > route.levelMax then
        AddError(errors, "%s has levelMin above levelMax", path)
        ok = false
    end

    for _, name in ipairs({"faction"}) do
        if route[name] ~= nil and type(route[name]) ~= "string" then
            AddError(errors, "%s.%s is not text", path, name)
            ok = false
        end
    end

    for _, name in ipairs({"races", "classes"}) do
        local list = route[name]
        if list ~= nil then
            if type(list) ~= "table" then
                AddError(errors, "%s.%s is not a list", path, name)
                ok = false
            else
                for i = 1, #list do
                    if type(list[i]) ~= "string" then
                        AddError(errors, "%s.%s[%d] is not text", path, name, i)
                        ok = false
                        break
                    end
                end
            end
        end
    end

    if type(route.steps) ~= "table" or #route.steps == 0 then
        AddError(errors, "%s has no steps", path)
        return false
    end
    if #route.steps > Schema.LIMITS.maxStepsPerRoute then
        AddError(errors, "%s has more than %d steps", path, Schema.LIMITS.maxStepsPerRoute)
        return false
    end

    local stepIds = {}
    for i = 1, #route.steps do
        if not ValidateStep(route.steps[i], errors, warnings,
            string.format("%s step[%d]", path, i), stepIds) then
            ok = false
        end
    end

    -- Every reference by id has to point at a step that exists. An unresolved
    -- reference is the one mistake that would otherwise only show up halfway
    -- through a route, in front of the player.
    local function CheckStepRef(stepId, where)
        if stepId and not stepIds[stepId] then
            AddError(errors, "%s points at the step '%s', which this route does not have", where, tostring(stepId))
            ok = false
        end
    end

    for i = 1, #route.steps do
        local step = route.steps[i]
        if type(step) == "table" and type(step.stepId) == "string" then
            for _, list in ipairs({step.requires or {}, step.completeWhen or {}}) do
                for _, cond in ipairs(list) do
                    if type(cond) == "table" and cond.type == "stepDone" then
                        CheckStepRef(cond.stepId, string.format("%s step '%s'", path, step.stepId))
                    end
                end
            end
            for _, branch in ipairs(step.branch or {}) do
                if type(branch) == "table" then
                    CheckStepRef(branch.target, string.format("%s step '%s' branch", path, step.stepId))
                    for _, cond in ipairs(branch.when or {}) do
                        if type(cond) == "table" and cond.type == "stepDone" then
                            CheckStepRef(cond.stepId, string.format("%s step '%s' branch", path, step.stepId))
                        end
                    end
                end
            end
        end
    end

    return ok
end

-- Validate one step on its own, for the editor.
--
-- The editor needs to say what is wrong with *this* step while it is being
-- written, not refuse the whole package at the end, so the same checks the
-- package validator runs are offered per step here. There is deliberately only
-- one implementation: a step that passes in the editor and fails on publish
-- would make the editor a liar.
--
-- `otherStepIds` is the set of ids the rest of the route uses, so a duplicate
-- is caught here too. `allStepIds` is every id in the route, so a stepDone or
-- branch reference can be resolved.
--
-- Returns ok, errors.
function Schema.ValidateStepAlone(step, otherStepIds, allStepIds)
    local errors, warnings = {}, {}

    if not ScanForCode(step, errors, "step", {}, 0) then
        return false, errors
    end

    -- ValidateStep records the id it saw into the table it is given, so it is
    -- handed a copy: validating a step twice must not report it as a duplicate
    -- of itself.
    local seen = {}
    for id in pairs(otherStepIds or {}) do seen[id] = true end
    if type(step) == "table" then seen[step.stepId] = nil end

    local ok = ValidateStep(step, errors, warnings, "step", seen)

    -- References are a route-level question, so they are only checked when the
    -- caller says which ids exist.
    if ok and allStepIds then
        local function CheckRef(stepId, what)
            if stepId and not allStepIds[stepId] then
                errors[#errors + 1] = string.format(
                    "%s points at the step '%s', which this route does not have",
                    what, tostring(stepId))
                ok = false
            end
        end

        for _, list in ipairs({step.requires or {}, step.completeWhen or {}}) do
            for _, cond in ipairs(list) do
                if type(cond) == "table" and cond.type == "stepDone" then
                    CheckRef(cond.stepId, "a requirement")
                end
            end
        end
        for _, branch in ipairs(step.branch or {}) do
            if type(branch) == "table" then
                CheckRef(branch.target, "a branch")
            end
        end
    end

    return (ok and #errors == 0), errors
end

-- Validate a whole package. `pkg` is a plain table, either decoded from the
-- text format or handed in by a bundled data file.
function Schema.ValidatePackage(pkg)
    local errors, warnings = {}, {}

    if type(pkg) ~= "table" then
        AddError(errors, "not a package")
        return false, errors, warnings
    end

    -- Before anything else: prove there is no code in here.
    if not ScanForCode(pkg, errors, "package", {}, 0) then
        return false, errors, warnings
    end

    local schema = pkg.schemaVersion
    if type(schema) ~= "number" then
        AddError(errors, "the package does not say which schema it uses")
        return false, errors, warnings
    end
    if schema < Schema.MIN_SCHEMA_VERSION then
        AddError(errors, "the package uses schema %d, which this QuestMaster no longer reads", schema)
        return false, errors, warnings
    end
    if schema > Schema.SCHEMA_VERSION then
        AddError(errors, "the package uses schema %d; this QuestMaster reads up to %d - update the addon",
            schema, Schema.SCHEMA_VERSION)
        return false, errors, warnings
    end

    if not Schema.IsValidId(pkg.packageId) then
        AddError(errors, "the package has no usable packageId")
    end

    if type(pkg.contentVersion) ~= "number" or pkg.contentVersion < 1
        or pkg.contentVersion ~= math.floor(pkg.contentVersion) then
        AddError(errors, "the package has no usable contentVersion")
    end

    local ok = #errors == 0

    if not CheckField(pkg, "name", Field("string", {required = true, maxLength = Schema.LIMITS.maxNameLength}), errors, "package") then ok = false end
    if not CheckField(pkg, "author", Field("string", {maxLength = Schema.LIMITS.maxNameLength}), errors, "package") then ok = false end
    if not CheckField(pkg, "publisher", Field("string", {maxLength = Schema.LIMITS.maxNameLength}), errors, "package") then ok = false end
    if not CheckField(pkg, "language", Field("string", {maxLength = 8}), errors, "package") then ok = false end

    -- Provenance. These exist so a shop can map a package to a product and an
    -- author to a payee, and so a support ticket can name a build.
    --
    -- They are metadata and nothing more. Every one of them is plain text an
    -- author types, and anyone holding the package text can change any of them
    -- and recompute the checksum. They are NOT proof of purchase, authorship
    -- or origin, and nothing in this addon treats them as such - see
    -- docs/NEXUS_DISTRIBUTION_HANDOFF.md.
    if not CheckField(pkg, "productId", Field("string", {maxLength = Schema.LIMITS.maxIdLength}), errors, "package") then ok = false end
    if not CheckField(pkg, "authorId", Field("string", {maxLength = Schema.LIMITS.maxIdLength}), errors, "package") then ok = false end
    if not CheckField(pkg, "origin", Field("string", {maxLength = Schema.LIMITS.maxNameLength}), errors, "package") then ok = false end
    if not CheckField(pkg, "buildId", Field("string", {maxLength = Schema.LIMITS.maxIdLength}), errors, "package") then ok = false end

    for _, name in ipairs({"productId", "authorId", "buildId"}) do
        if pkg[name] ~= nil and not Schema.IsValidId(pkg[name]) then
            AddError(errors, "package.%s is not a usable id", name)
            ok = false
        end
    end

    if pkg.synthetic ~= nil and type(pkg.synthetic) ~= "boolean" then
        AddError(errors, "package.synthetic is not yes/no")
        ok = false
    end

    if pkg.client ~= nil then
        if type(pkg.client) ~= "table" then
            AddError(errors, "package.client is not a table")
            ok = false
        else
            if not CheckField(pkg.client, "flavor", Field("string", {maxLength = 32}), errors, "package.client") then ok = false end
            if not CheckField(pkg.client, "interfaceMin", Field("number", {min = 1, max = 999999}), errors, "package.client") then ok = false end
            if not CheckField(pkg.client, "interfaceMax", Field("number", {min = 1, max = 999999}), errors, "package.client") then ok = false end
        end
    end

    if type(pkg.routes) ~= "table" or #pkg.routes == 0 then
        AddError(errors, "the package has no routes")
        return false, errors, warnings
    end
    if #pkg.routes > Schema.LIMITS.maxRoutesPerPackage then
        AddError(errors, "the package has more than %d routes", Schema.LIMITS.maxRoutesPerPackage)
        return false, errors, warnings
    end

    local routeIds = {}
    for i = 1, #pkg.routes do
        if not ValidateRoute(pkg.routes[i], errors, warnings, i, routeIds) then ok = false end
    end

    return (ok and #errors == 0), errors, warnings
end

-- ============================================================================
-- Client fit
-- ============================================================================
-- Whether a package says it was made for the client we are on. This never
-- blocks an import - an author testing on one client must be able to load a
-- package written for another - it only produces the warning the library shows.

function Schema.ClientFit(pkg)
    local client = pkg and pkg.client
    if type(client) ~= "table" then return true, nil end

    if client.flavor and QM.gameVersion and client.flavor ~= QM.gameVersion then
        return false, string.format("made for %s, this client is %s",
            tostring(client.flavor), tostring(QM.gameVersion))
    end

    local iface = QM.interfaceVersion
    if type(iface) == "number" then
        if client.interfaceMin and iface < client.interfaceMin then
            return false, string.format("needs interface %d or newer, this client is %d",
                client.interfaceMin, iface)
        end
        if client.interfaceMax and iface > client.interfaceMax then
            return false, string.format("made for interface up to %d, this client is %d",
                client.interfaceMax, iface)
        end
    end

    return true, nil
end

-- Does this step finish on its own, or does the player have to say so?
--
-- Not the same question as `STEP_KINDS[kind].autoDetect`, because three kinds
-- are manual by default and observable once the author supplies one field: a
-- VENDOR step that names the item, a TRAINER step that names the spell, a
-- HEARTH step that names the inn. Asking the kind alone would keep offering a
-- Confirm button on a step that has already finished by itself.
--
-- An explicit completeWhen also counts: the author has said what "done" means.
function Schema.StepAutoDetects(step)
    if type(step) ~= "table" then return false end

    local kind = Schema.STEP_KINDS[step.kind]
    if not kind then return false end
    if kind.autoDetect then return true end

    if step.completeWhen and #step.completeWhen > 0 then
        -- Unless the author's own test is "the player confirms".
        for _, cond in ipairs(step.completeWhen) do
            if type(cond) == "table" and cond.type == "manual" then return false end
        end
        return true
    end

    if kind.detectsWith == "item" and step.itemId then return true end
    if kind.detectsWith == "spell" and step.spellId then return true end
    if kind.detectsWith == "bind" and step.bindLocation then return true end

    return false
end

-- A stable key for one route inside one package.
function Schema.RouteKey(packageId, routeId)
    return tostring(packageId) .. "/" .. tostring(routeId)
end
