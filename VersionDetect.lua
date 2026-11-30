--[[
    QuestMaster Version Detection
    Detects the current WoW game version and sets QM.gameVersion accordingly.
    This file MUST be loaded before all other QuestMaster files.
]]

local addonName, QM = ...

-- Detect game version from interface number
local buildVersion, buildNumber, _, interfaceVersion = GetBuildInfo()

interfaceVersion = tonumber(interfaceVersion)
if not interfaceVersion then
    -- Some clients (and every beta build so far that shipped a non-standard
    -- launcher) can report an empty TOC number. Derive it from the version
    -- string instead, the same way a TOC writes it: "1.60.1" -> 16001.
    local major, minor, patch = tostring(buildVersion or ""):match("^(%d+)%.(%d+)%.?(%d*)")
    if major then
        interfaceVersion = tonumber(major) * 10000 + tonumber(minor) * 100 + (tonumber(patch) or 0)
    else
        interfaceVersion = 11509
    end
end

QM.interfaceVersion = interfaceVersion
QM.buildVersion = buildVersion
QM.buildNumber = buildNumber

-- WoW Forever ("Camelot", game version 1.60.x -> interface 16xxx) is a
-- Vanilla-based client with the Classic Era API surface, but it carries its own
-- interface range above Era's 115xx and its own WOW_PROJECT_ID. It therefore
-- needs the Classic code paths without being mistaken for Classic Era itself
-- (no Season of Discovery, and its Classic+ content is not in the Era database).
local FOREVER_MIN, FOREVER_MAX = 16000, 19999
QM.isForever = (interfaceVersion >= FOREVER_MIN and interfaceVersion <= FOREVER_MAX)

if QM.isForever then
    QM.gameVersion = "Forever"
elseif interfaceVersion >= 50000 then
    QM.gameVersion = "MoP"
elseif interfaceVersion >= 40000 then
    QM.gameVersion = "Cata"
elseif interfaceVersion >= 30000 then
    QM.gameVersion = "Wrath"
elseif interfaceVersion >= 20000 then
    QM.gameVersion = "TBC"
else
    QM.gameVersion = "Classic"
end

-- Convenience booleans
QM.isClassic = (QM.gameVersion == "Classic")

-- Season of Discovery detection (same check Questie uses).
-- Guarded because C_Seasons/Enum.SeasonID only exist on Classic clients.
QM.isSoD = false
if QM.isClassic and C_Seasons and C_Seasons.HasActiveSeason and C_Seasons.GetActiveSeason
    and Enum and Enum.SeasonID and Enum.SeasonID.SeasonOfDiscovery then
    local ok, isSeason = pcall(C_Seasons.HasActiveSeason)
    if ok and isSeason then
        local okId, seasonId = pcall(C_Seasons.GetActiveSeason)
        QM.isSoD = okId and seasonId == Enum.SeasonID.SeasonOfDiscovery or false
    end
end
QM.isTBC = (QM.gameVersion == "TBC")
QM.isWrath = (QM.gameVersion == "Wrath")

-- Titan Reforged (the Wrath client of the Chinese Titan realms, interface 380xx):
-- Wrath with active season 109, as Questie and QuestieDB check it (there is no
-- Enum.SeasonID entry for it). Its own corrections, events and names follow it.
QM.isTitan = false
if QM.isWrath and C_Seasons and C_Seasons.GetActiveSeason then
    local okId, seasonId = pcall(C_Seasons.GetActiveSeason)
    QM.isTitan = okId and seasonId == 109 or false
end
QM.isCata = (QM.gameVersion == "Cata")
QM.isMoP = (QM.gameVersion == "MoP")

-- True on every client that shares the Vanilla world and the Classic Era API
-- surface: Classic Era, SoD, Hardcore and WoW Forever. Use this instead of
-- QM.isClassic wherever the check is about the map/API surface, not the season.
QM.isClassicLine = QM.isClassic or QM.isForever

-- Feature flags based on version
QM.hasOutland = QM.isTBC or QM.isWrath or QM.isCata or QM.isMoP
QM.hasNorthrend = QM.isWrath or QM.isCata or QM.isMoP
QM.hasCataZones = QM.isCata or QM.isMoP
QM.hasPandaria = QM.isMoP
