--[[
    QuestMaster Routes - Test packages
    ----------------------------------
    Two small packages, as TEXT rather than as tables, for exercising the
    import path by hand on a live client.

    They are not registered in the library. They sit here as strings that
    `/qm route testpkg v1` and `/qm route testpkg v2` print into the import
    window, so that the thing being tested is the actual paste-and-import
    path - decode, validate, inspect, preview, commit - and not a shortcut
    around it. A bundled package that registers itself proves the engine works;
    it proves nothing about importing.

    The pair is built for the update story specifically:

      v1  four steps, s1..s4
      v2  s1 unchanged
          s2 unchanged in meaning, reworded and its coordinate corrected
             -> progress on it carries over
          s3 changed meaning (NOTE becomes a VENDOR step)
             -> progress on it does NOT carry over; reported as a conflict
          s4 removed
             -> progress on it does not carry over; reported as a conflict
          s5 new

    So importing v1, finishing a few steps, then importing v2 exercises every
    branch of the migration plan in one sitting, on a real client, without
    needing a real route.

    EVERYTHING IN HERE IS MADE UP. The quest ids are in the 999xxx range, far
    above anything a Classic-line client has ever issued, so they cannot
    collide with a real quest or be mistaken for one that was looked up. The
    coordinates are not the location of anything. Both packages are marked
    synthetic, so QuestMaster labels them as demos everywhere they appear.
]]

local addonName, QM = ...

QM.Routes = QM.Routes or {}
local Routes = QM.Routes

local TestPackages = {}
Routes.TestPackages = TestPackages

-- The text is assembled from lines and checksummed at load, rather than
-- pasted in as a literal with a hand-computed checksum. A literal would go
-- stale the moment the codec changed, and a stale test package fails in a way
-- that looks like a codec bug.
local function Build(lines)
    local body = table.concat(lines, "\n")
    return body .. "\nEND|" .. Routes.Codec.Checksum(body)
end

-- ============================================================================
-- Version 1
-- ============================================================================

TestPackages.v1 = Build({
    "QMROUTE|1",
    "P|qm.test.update|1|Import test (synthetic)|QuestMaster Team|QuestMaster|enUS|1",
    "M|qm-test-product|qm-test-author|QuestMaster test fixture|b1",
    "R|test.main|Import test route|1|60|||" .. "|First version. Made-up data.",
    "S|s1|NOTE||||||[test] Step one - confirm to continue",
    "S|s2|TRAVEL|1429|40|60||||[test] Walk to the first marker",
    "S|s3|NOTE||||||[test] Step three - this becomes a vendor step in v2",
    "S|s4|NOTE||||||[test] Step four - this is removed in v2",
})

-- ============================================================================
-- Version 2
-- ============================================================================

TestPackages.v2 = Build({
    "QMROUTE|1",
    "P|qm.test.update|2|Import test (synthetic)|QuestMaster Team|QuestMaster|enUS|1",
    "M|qm-test-product|qm-test-author|QuestMaster test fixture|b2",
    "R|test.main|Import test route|1|60|||" .. "|Second version. Made-up data.",
    -- unchanged
    "S|s1|NOTE||||||[test] Step one - confirm to continue",
    -- same meaning (still TRAVEL, no quest), reworded and moved slightly:
    -- progress on this one carries over
    "S|s2|TRAVEL|1429|41.5|61.5||||[test] Walk to the first marker (corrected position)",
    -- different meaning (NOTE -> VENDOR): progress does NOT carry over
    "S|s3|VENDOR|1429|42|62||||[test] Sell and repair - changed kind, so progress is dropped",
    -- s4 is gone
    -- new
    "S|s5|NOTE||||||[test] Step five - new in version 2",
})

-- ============================================================================
-- Offering them
-- ============================================================================

TestPackages.list = {
    {key = "v1", label = "Import test v1 (synthetic)", text = TestPackages.v1},
    {key = "v2", label = "Import test v2 (synthetic)", text = TestPackages.v2},
}

function TestPackages:Get(key)
    for _, entry in ipairs(self.list) do
        if entry.key == key then return entry.text, entry.label end
    end
    return nil
end
