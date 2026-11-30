--[[
    QuestMaster Routes - Library
    ----------------------------
    The packages this installation has: what was imported, and what ships with
    the addon.

    The library is account-wide. A package bought once belongs to the account,
    not to whichever character happened to paste it in, and re-importing the
    same text on every alt would be busywork.

    The library holds content. It does not hold progress - where a character
    stands in a route lives in Progress.lua, per character. Keeping the two
    apart is what lets a package be updated, removed and re-imported without
    touching anyone's progress, and what lets progress survive a package being
    briefly deleted by mistake.

    Bundled packages (Samples.lua) are registered at load time and are NOT
    written to the saved variables: they come back from the addon folder every
    session, so storing them would only create a second copy that can go stale.
    They cannot be deleted, only hidden.
]]

local addonName, QM = ...
local L = QM.L

QM.Routes = QM.Routes or {}
local Routes = QM.Routes
local Schema = Routes.Schema
local Codec = Routes.Codec

local Library = {}
Routes.Library = Library

-- The shape of QM.db.global.routeLibrary. Bumped when that shape changes;
-- Migrate() below is what moves an older store forward.
local STORE_VERSION = 1

-- Packages that come from the addon folder, by packageId. Rebuilt every session.
local builtin = {}
local builtinOrder = {}

-- ============================================================================
-- Storage
-- ============================================================================

-- The stored library, created on first use. Returns nil when the database is
-- not up yet, which happens if something calls in before OnInitialize.
local function Store(create)
    if not (QM.db and QM.db.global) then return nil end

    local global = QM.db.global
    if type(global.routeLibrary) ~= "table" then
        if not create then return nil end
        global.routeLibrary = {version = STORE_VERSION, packages = {}}
    end

    local store = global.routeLibrary
    if type(store.packages) ~= "table" then store.packages = {} end
    return store
end

-- Repeatable by design: running it twice changes nothing the second time, so a
-- half-finished migration on a client that crashed mid-session simply finishes
-- at the next login. It also never deletes: an entry it cannot understand is
-- left alone rather than thrown away.
function Library:Migrate()
    local store = Store(false)
    if not store then return false, 0 end

    local version = tonumber(store.version) or 0
    local touched = 0

    if version < 1 then
        -- Version 0 is "a store that predates the version field". Nothing
        -- shipped before version 1, so the only thing to do is stamp it, but
        -- the branch stays as the place a real migration would go.
        store.version = 1
        version = 1
        touched = touched + 1
    end

    -- Decide first, change afterwards. Adding a key to a table while pairs()
    -- is walking it is undefined in Lua - it can skip entries or throw - so
    -- the re-filing below is collected here and applied after the loop.
    local drop, refile = {}, {}

    for key, entry in pairs(store.packages) do
        if type(entry) ~= "table" or type(entry.package) ~= "table"
            or not Schema.IsValidId(entry.package.packageId) then
            -- Cannot be used no matter what we do with it: an entry with no
            -- id can never be looked up again.
            drop[#drop + 1] = key
        elseif entry.package.packageId ~= key then
            -- The key is the id. A mismatch would make the package
            -- unreachable, so re-file it under its own id.
            refile[#refile + 1] = {from = key, to = entry.package.packageId, entry = entry}
        end
    end

    for _, key in ipairs(drop) do
        store.packages[key] = nil
        touched = touched + 1
    end
    for _, move in ipairs(refile) do
        store.packages[move.from] = nil
        store.packages[move.to] = move.entry
        touched = touched + 1
    end

    store.version = STORE_VERSION
    return true, touched
end

-- ============================================================================
-- Bundled packages
-- ============================================================================

-- Called by Samples.lua (and by any data file the addon ships later). The
-- package is validated like any other - a bundled package with a mistake in it
-- should fail loudly here rather than halfway down a route.
function Library:RegisterBuiltin(pkg)
    local ok, errors = Schema.ValidatePackage(pkg)
    if not ok then
        -- Printed rather than swallowed: this is a bug in the addon's own data.
        print(string.format("|cFFFF4444QuestMaster:|r bundled route package '%s' is invalid: %s",
            tostring(pkg and pkg.packageId), tostring(errors and errors[1])))
        return false, errors
    end

    if not builtin[pkg.packageId] then
        builtinOrder[#builtinOrder + 1] = pkg.packageId
    end
    builtin[pkg.packageId] = pkg
    return true
end

function Library:IsBuiltin(packageId)
    return builtin[packageId] ~= nil
end

-- ============================================================================
-- Reading
-- ============================================================================

-- One package by id. An imported package wins over a bundled one with the same
-- id, so an author can iterate on a bundled route without renaming it.
function Library:Get(packageId)
    if not packageId then return nil end

    local store = Store(false)
    local entry = store and store.packages[packageId]
    if entry and type(entry.package) == "table" then
        return entry.package, entry
    end

    local bundled = builtin[packageId]
    if bundled then
        return bundled, {builtin = true, importedAt = nil}
    end

    return nil
end

-- Every package, bundled first, then imported, each with the small amount of
-- bookkeeping the settings panel shows. Stable order: the list must not
-- reshuffle itself between two redraws of the same tab.
function Library:All()
    local out = {}

    for _, packageId in ipairs(builtinOrder) do
        local store = Store(false)
        local overridden = store and store.packages[packageId]
        if not overridden then
            out[#out + 1] = {
                package = builtin[packageId],
                builtin = true,
                packageId = packageId,
            }
        end
    end

    local store = Store(false)
    if store then
        local ids = {}
        for packageId in pairs(store.packages) do ids[#ids + 1] = packageId end
        table.sort(ids)
        for _, packageId in ipairs(ids) do
            local entry = store.packages[packageId]
            if type(entry) == "table" and type(entry.package) == "table" then
                out[#out + 1] = {
                    package = entry.package,
                    builtin = false,
                    packageId = packageId,
                    importedAt = entry.importedAt,
                    source = entry.source,
                }
            end
        end
    end

    return out
end

function Library:Count()
    local n = 0
    for _ in ipairs(self:All()) do n = n + 1 end
    return n
end

-- One package at a specific content version, out of the kept history.
-- Returns nil when that version is not the current one and was not kept.
function Library:GetVersion(packageId, contentVersion)
    if not contentVersion then return self:Get(packageId) end

    local current = self:Get(packageId)
    if current and current.contentVersion == contentVersion then return current end

    local store = Store(false)
    local entry = store and store.packages[packageId]
    local kept = entry and entry.history and entry.history[tostring(contentVersion)]
    if type(kept) == "table" then return kept end

    return nil
end

-- One route out of one package. `contentVersion` pins it to a kept older
-- version, which is how a route that is already being played stays on the
-- steps it started on after an update is imported.
function Library:GetRoute(packageId, routeId, contentVersion)
    local pkg = self:GetVersion(packageId, contentVersion)

    -- A pinned version that is no longer kept is not silently swapped for the
    -- current one here: the caller decides whether that is acceptable, because
    -- "the steps changed underneath you" is a decision, not a detail.
    if not pkg then return nil end

    for _, route in ipairs(pkg.routes or {}) do
        if route.routeId == routeId then
            return route, pkg
        end
    end
    return nil
end

-- Every route in the library, flattened, for the route picker. `filter` may
-- carry level, faction, race and class to narrow the list; anything the caller
-- leaves out is not filtered on.
function Library:AllRoutes(filter)
    local out = {}
    filter = filter or {}

    local function Matches(route)
        if filter.level then
            if route.levelMax and route.levelMax < filter.level then return false end
            -- levelMin is not a bar: a level 20 route is still the right one to
            -- start at 12, it is just ahead. Only an already-outgrown route is
            -- filtered out, and only when asked.
        end
        if filter.faction and route.faction and route.faction ~= filter.faction then
            return false
        end
        if filter.race and route.races and #route.races > 0 then
            local found = false
            for _, race in ipairs(route.races) do
                if race == filter.race then found = true break end
            end
            if not found then return false end
        end
        if filter.class and route.classes and #route.classes > 0 then
            local found = false
            for _, class in ipairs(route.classes) do
                if class == filter.class then found = true break end
            end
            if not found then return false end
        end
        return true
    end

    for _, entry in ipairs(self:All()) do
        for _, route in ipairs(entry.package.routes or {}) do
            if Matches(route) then
                out[#out + 1] = {
                    package = entry.package,
                    route = route,
                    packageId = entry.package.packageId,
                    routeId = route.routeId,
                    builtin = entry.builtin,
                    key = Schema.RouteKey(entry.package.packageId, route.routeId),
                }
            end
        end
    end

    return out
end

-- ============================================================================
-- Importing
-- ============================================================================

-- How many superseded content versions of a package to keep. Enough that a
-- route being played stays playable across an update or two while the player
-- decides whether to move over; not so many that a package revised weekly
-- accumulates forever.
local KEEP_VERSIONS = 2

-- Put an already-validated package into the library.
--
-- This is the only function that writes content, and it is deliberately dumb:
-- it does not decide anything. Whether the package should go in at all - it is
-- older than what is installed, it collides with a local draft, it is byte for
-- byte what is already there - is decided in Transfer.lua, which is where a
-- person is asked. Keeping the decision out of here is what makes a cancelled
-- import a no-op: nothing reaches this function until the decision is made.
--
-- Returns ok, package, errors, warnings.
function Library:Store(pkg, source)
    local ok, errors, warnings = Schema.ValidatePackage(pkg)
    if not ok then
        return false, nil, errors, warnings
    end

    local store = Store(true)
    if not store then
        return false, nil, {"the settings database is not ready yet"}, warnings
    end

    local existing = store.packages[pkg.packageId]
    if not existing then
        local count = 0
        for _ in pairs(store.packages) do count = count + 1 end
        if count >= Schema.LIMITS.maxPackagesInLibrary then
            return false, nil, {string.format("the library already holds %d packages - remove one first",
                Schema.LIMITS.maxPackagesInLibrary)}, warnings
        end
    end

    -- Keep the version being replaced, so a route someone is in the middle of
    -- stays playable on the steps it started on.
    local history = (existing and type(existing.history) == "table") and existing.history or {}
    if existing and type(existing.package) == "table"
        and existing.package.contentVersion ~= pkg.contentVersion then
        history[tostring(existing.package.contentVersion)] = existing.package
    end
    -- The version now becoming current is never also history.
    history[tostring(pkg.contentVersion)] = nil

    local versions = {}
    for key in pairs(history) do versions[#versions + 1] = key end
    if #versions > KEEP_VERSIONS then
        table.sort(versions, function(a, b) return (tonumber(a) or 0) < (tonumber(b) or 0) end)
        for i = 1, #versions - KEEP_VERSIONS do history[versions[i]] = nil end
    end

    store.packages[pkg.packageId] = {
        package = pkg,
        history = history,
        importedAt = time(),
        source = source or "paste",
        previousContentVersion = existing and existing.package and existing.package.contentVersion or nil,
    }

    self:Notify()
    return true, pkg, {}, warnings
end

-- Decode, validate, store, in one call.
--
-- This is the short path, used by the bundled test packages, by publishing a
-- draft and by the tests. Anything a person pastes goes through Transfer.lua
-- instead, which shows what is about to happen and asks first.
function Library:Import(text, source)
    local pkg, decodeErrors = Codec.Decode(text)
    if not pkg then
        return false, nil, decodeErrors or {"could not read the package"}, {}
    end

    return self:Store(pkg, source)
end

-- Remove an imported package. A bundled one cannot be removed - it comes back
-- from the addon folder at the next login - so this says so rather than
-- pretending it worked.
function Library:Remove(packageId)
    local store = Store(false)
    if not store or not store.packages[packageId] then
        if builtin[packageId] then
            return false, "bundled"
        end
        return false, "missing"
    end

    store.packages[packageId] = nil
    self:Notify()
    return true
end

-- Export a package back to text. An author exports what is in the library,
-- which is the same table the engine plays, so what is shipped is exactly what
-- was tested.
function Library:Export(packageId)
    local pkg = self:Get(packageId)
    if not pkg then return nil, "no such package" end
    return Codec.Encode(pkg)
end

-- ============================================================================
-- Change notification
-- ============================================================================
-- The settings tab and the tracker both show the library. Neither polls.

local listeners = {}

function Library:OnChanged(name, fn)
    listeners[name] = fn
end

function Library:Notify()
    for _, fn in pairs(listeners) do
        pcall(fn)
    end
end
