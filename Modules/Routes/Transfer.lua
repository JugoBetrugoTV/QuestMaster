--[[
    QuestMaster Routes - Transfer
    -----------------------------
    Importing a package that somebody was handed, and exporting one to hand on.

    Import is split in two on purpose.

      Inspect   reads the text, validates it, and works out what accepting it
                would actually do to this installation. It writes nothing. This
                is what the preview panel shows.
      Commit    takes an inspection and a decision, and performs it.

    Nothing between those two steps touches the library, so closing the window,
    pressing Escape, a Lua error in the preview, or simply changing one's mind
    all leave the installation exactly as it was. "A cancelled import changes
    nothing" is not a promise this code makes carefully - it is a property of
    the shape: the code that could change something is not reached.

    The questions Inspect answers, which are the ones that actually come up:

      - Is this the same package I already have, byte for byte?      (no-op)
      - Is it a newer version of something I have?                   (update)
      - Is it older than what I have?                                (downgrade)
      - Does its id collide with a route I am writing myself?        (refuse)
      - Am I playing a route out of it right now?                    (pin)
      - Does it say it is for a different client?                    (warn)

    An update never moves a route that is being played. The player stays on the
    version they started on, and is offered the new one with a plan showing
    exactly which of their finished steps would carry over and which would not.
]]

local addonName, QM = ...
local L = QM.L

QM.Routes = QM.Routes or {}
local Routes = QM.Routes
local Schema = Routes.Schema
local Codec = Routes.Codec
local Library = Routes.Library
local Progress = Routes.Progress
local Engine = Routes.Engine

local Transfer = {}
Routes.Transfer = Transfer

-- What an inspection concluded. The UI switches on this.
Transfer.OUTCOME = {
    NEW        = "new",         -- nothing by this id is installed
    SAME       = "same",        -- byte for byte what is already installed
    UPDATE     = "update",      -- newer content version of an installed package
    DOWNGRADE  = "downgrade",   -- older content version than what is installed
    REPLACE    = "replace",     -- same version, different content
    DRAFT      = "draft",       -- the id belongs to a local draft
    INVALID    = "invalid",     -- it does not decode or does not validate
}

-- ============================================================================
-- Inspecting
-- ============================================================================

-- Read a package and decide what importing it would mean. Writes nothing.
--
-- Returns a report:
--   ok            false when the package cannot be imported at all
--   outcome       one of Transfer.OUTCOME
--   package       the decoded package, when it decoded
--   errors        why not, when ok is false
--   warnings      things worth saying that do not stop the import
--   installed     the package currently under that id, if any
--   affected      routes out of this package this character has progress on
--   activeRoute   the route being played out of this package, if any
--   summary       counts for the preview panel
function Transfer:Inspect(text)
    local report = {
        ok = false,
        outcome = Transfer.OUTCOME.INVALID,
        errors = {},
        warnings = {},
        affected = {},
    }

    local pkg, decodeErrors = Codec.Decode(text)
    if not pkg then
        report.errors = decodeErrors or {"could not read the package"}
        return report
    end

    local valid, errors, warnings = Schema.ValidatePackage(pkg)
    report.warnings = warnings or {}
    if not valid then
        report.errors = errors
        return report
    end

    report.package = pkg

    -- What it is, for the panel. Counted here so the panel does not have to
    -- walk the package itself.
    local steps, manualSteps = 0, 0
    for _, route in ipairs(pkg.routes) do
        steps = steps + #route.steps
        for _, step in ipairs(route.steps) do
            -- Asked of the step, not the kind: a VENDOR step that names its
            -- item finishes on its own and is not a manual step.
            if not Schema.StepAutoDetects(step) then manualSteps = manualSteps + 1 end
        end
    end

    report.summary = {
        name = pkg.name,
        author = pkg.author,
        publisher = pkg.publisher,
        contentVersion = pkg.contentVersion,
        schemaVersion = pkg.schemaVersion,
        language = pkg.language,
        routes = #pkg.routes,
        steps = steps,
        manualSteps = manualSteps,
        synthetic = pkg.synthetic == true,
        productId = pkg.productId,
        authorId = pkg.authorId,
        origin = pkg.origin,
        fingerprint = Codec.Fingerprint(pkg),
    }

    -- Does it say it is for this client? A warning, never a refusal: an author
    -- has to be able to open a package written for another flavor.
    local fits, reason = Schema.ClientFit(pkg)
    if not fits then
        report.warnings[#report.warnings + 1] = reason
        report.clientMismatch = reason
    end

    -- A draft under the same id is the one case that refuses outright.
    -- Overwriting unpublished work of the author's own, with something that
    -- arrived from outside, is not a thing to do on a confirmation dialog.
    local draft = Routes.Author and Routes.Author:GetDraft(pkg.packageId)
    if draft then
        report.outcome = Transfer.OUTCOME.DRAFT
        report.draft = draft
        report.errors = {string.format(
            "'%s' is the id of a draft you are writing. Importing would overwrite it. " ..
            "Rename or delete your draft first, or import this under a different id.",
            pkg.packageId)}
        return report
    end

    report.ok = true

    local installed = Library:Get(pkg.packageId)
    report.installed = installed

    if not installed then
        report.outcome = Transfer.OUTCOME.NEW
    else
        report.installedVersion = installed.contentVersion

        -- Same id, same version, same bytes: there is nothing to do. Saying so
        -- is better than making a second identical copy or a pointless write.
        local installedFingerprint = Codec.Fingerprint(installed)
        if installedFingerprint and installedFingerprint == report.summary.fingerprint then
            report.outcome = Transfer.OUTCOME.SAME
        elseif pkg.contentVersion > installed.contentVersion then
            report.outcome = Transfer.OUTCOME.UPDATE
        elseif pkg.contentVersion < installed.contentVersion then
            report.outcome = Transfer.OUTCOME.DOWNGRADE
        else
            -- Same version number, different content. Almost always an author
            -- who forgot to bump; worth saying out loud, because two people
            -- can now have different "version 3".
            report.outcome = Transfer.OUTCOME.REPLACE
            report.warnings[#report.warnings + 1] = string.format(
                "this is version %d, the same number as the installed one, but the content differs",
                pkg.contentVersion)
        end

        -- Which routes this character has progress on, and what moving each
        -- one to the new version would cost. Computed, not guessed, and shown
        -- before anything is written.
        if installed.contentVersion ~= pkg.contentVersion then
            for _, newRoute in ipairs(pkg.routes) do
                local oldRoute
                for _, candidate in ipairs(installed.routes) do
                    if candidate.routeId == newRoute.routeId then oldRoute = candidate break end
                end

                if oldRoute then
                    local plan = Progress:PlanMigration(pkg.packageId, newRoute.routeId,
                        installed.contentVersion, pkg.contentVersion,
                        oldRoute.steps, newRoute.steps)

                    if plan.hasProgress then
                        report.affected[#report.affected + 1] = {
                            routeId = newRoute.routeId,
                            name = newRoute.name,
                            plan = plan,
                            carried = #plan.carried,
                            conflicts = #plan.conflicts,
                        }
                    end
                else
                    report.warnings[#report.warnings + 1] = string.format(
                        "the route '%s' is new in this version", newRoute.routeId)
                end
            end

            -- Routes that existed and are gone. Progress on them is not
            -- deleted - it stays filed under the old version - but a player
            -- should be told the route is going away.
            for _, oldRoute in ipairs(installed.routes) do
                local stillThere = false
                for _, candidate in ipairs(pkg.routes) do
                    if candidate.routeId == oldRoute.routeId then stillThere = true break end
                end
                if not stillThere then
                    report.warnings[#report.warnings + 1] = string.format(
                        "the route '%s' is not in this version any more", oldRoute.routeId)
                end
            end
        end
    end

    -- Playing something out of this package right now?
    if Engine.active and Engine.active.packageId == pkg.packageId and not Engine.active.preview then
        report.activeRoute = {
            routeId = Engine.active.routeId,
            contentVersion = Engine.active.contentVersion,
        }
    end

    return report
end

-- ============================================================================
-- Committing
-- ============================================================================

-- Perform an inspected import.
--
--   report   what Inspect returned
--   choice   {migrate = true|false}
--            migrate true  carry progress over using the plans in the report
--            migrate false leave the old records alone; the new version starts
--                          from the beginning. Either way the old version's
--                          record is untouched, so going back finds it intact.
--
-- Returns ok, message, details.
function Transfer:Commit(report, choice)
    choice = choice or {}

    if type(report) ~= "table" or not report.ok or not report.package then
        return false, "nothing to import"
    end

    if report.outcome == Transfer.OUTCOME.SAME then
        -- Deliberately not a write. Re-importing what is already installed is
        -- a no-op, so identical imports cannot pile up duplicates.
        return true, L["ROUTE_IMPORT_ALREADY"], {noop = true}
    end

    -- Re-validate rather than trusting the report. Between inspecting and
    -- committing, a person had a dialog open; this is cheap and removes the
    -- question of whether anything could have changed in between.
    local ok, pkg, errors = Library:Store(report.package, "paste")
    if not ok then
        return false, (errors and errors[1]) or "could not store the package"
    end

    local details = {carried = 0, conflicts = 0, routes = {}}

    if choice.migrate and report.affected then
        for _, affected in ipairs(report.affected) do
            if Progress:ApplyMigration(affected.plan) then
                details.carried = details.carried + affected.carried
                details.conflicts = details.conflicts + affected.conflicts
                details.routes[#details.routes + 1] = affected.routeId
            end
        end
    end

    -- A route that is being played stays on the version it started on. The
    -- engine holds a direct reference to the old route table and the old
    -- version number, and Library keeps the superseded version, so playback
    -- simply continues - but say so, because a player who just imported an
    -- update will otherwise wonder why nothing changed.
    if report.activeRoute then
        details.activeStaysOn = report.activeRoute.contentVersion
    end

    return true, L["ROUTE_IMPORT_OK"], details
end

-- ============================================================================
-- Moving an already-installed route to a newer installed version
-- ============================================================================
-- Separate from import, because the two are separate decisions. A player can
-- import an update now and move over to it later, at a sensible moment, rather
-- than being switched mid-route.

-- What moving this route to `toVersion` would cost. Writes nothing.
function Transfer:PlanSwitch(packageId, routeId, fromVersion, toVersion)
    local fromPkg = Library:GetVersion(packageId, fromVersion)
    local toPkg = Library:GetVersion(packageId, toVersion)
    if not (fromPkg and toPkg) then return nil end

    local function RouteOf(pkg)
        for _, route in ipairs(pkg.routes or {}) do
            if route.routeId == routeId then return route end
        end
    end

    local fromRoute, toRoute = RouteOf(fromPkg), RouteOf(toPkg)
    if not toRoute then return nil end

    return Progress:PlanMigration(packageId, routeId, fromVersion, toVersion,
        fromRoute and fromRoute.steps or {}, toRoute.steps)
end

-- Move to another installed version. `migrate` false starts the new version
-- fresh instead of carrying anything over.
function Transfer:Switch(packageId, routeId, fromVersion, toVersion, migrate)
    local plan = self:PlanSwitch(packageId, routeId, fromVersion, toVersion)
    if not plan then return false, "that version is not installed" end

    if migrate then
        Progress:ApplyMigration(plan)
    else
        Progress:StartFresh(packageId, routeId, toVersion)
    end

    -- If this route is the one playing, restart it on the new version so the
    -- tracker is showing the steps the player just agreed to.
    if Engine.active and Engine.active.packageId == packageId
        and Engine.active.routeId == routeId and not Engine.active.preview then
        Engine:Stop(true)
        Engine:Start(packageId, routeId, {contentVersion = toVersion})
    end

    return true, plan
end

-- Is there a newer installed version than the one this route is playing?
function Transfer:UpdateAvailable(packageId, contentVersion)
    local current = Library:Get(packageId)
    if not (current and contentVersion) then return nil end
    if current.contentVersion > contentVersion then
        return current.contentVersion
    end
    return nil
end

-- ============================================================================
-- Exporting
-- ============================================================================

-- The text to hand on.
--
-- What goes in is the package and nothing else. Progress, character names,
-- settings and the rest of the saved variables are a different table entirely
-- and there is no path from here to them - a package is built from the package.
-- That is worth stating because the failure mode is silent: nobody notices
-- their character list went out with a route until somebody else reads it.
function Transfer:Export(packageId, contentVersion)
    local pkg = Library:GetVersion(packageId, contentVersion)
    if not pkg then
        local draft = Routes.Author and Routes.Author:GetDraft(packageId)
        pkg = draft
    end
    if not pkg then return nil, L["ROUTE_ERR_NO_PACKAGE"] end

    local text, err = Codec.Encode(pkg)
    if not text then return nil, err end

    return text, nil, Codec.Describe(pkg)
end

-- Check an exported text round-trips before an author ships it. Encoding and
-- decoding here means a package that cannot survive the trip fails in front of
-- the author rather than in a customer's import box.
function Transfer:VerifyExport(text)
    local pkg, errors = Codec.Decode(text)
    if not pkg then return false, errors end

    local ok, validationErrors = Schema.ValidatePackage(pkg)
    if not ok then return false, validationErrors end

    -- And the bytes have to be stable, or an author diffing two exports of an
    -- unchanged route would see noise.
    local again = Codec.Encode(pkg)
    if again ~= text then
        return false, {"the package does not re-encode to the same text"}
    end

    return true, {}, pkg
end
