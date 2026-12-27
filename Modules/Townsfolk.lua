--[[
    QuestMaster Town Folk - services on the map
    -------------------------------------------
    Flight masters, innkeepers, mailboxes, repair, the player's class
    trainer, profession trainers, food and drink for the player's level,
    bankers, auctioneers, stable masters and spirit healers - of the
    player's own faction - as small symbols on the world map (the ones
    within 300 yards on the minimap as well), each kind
    switched on or off on its own. A click on a symbol points the arrow at
    it, and "nearest" finds the closest one of a kind from where the player
    stands (/qm find, the view menu in the tracker's header).

    Everything comes from the bundled database: NPC flags (field 15), titles
    ("Innkeeper", "Warrior Trainer", field 14) and faction ("A", "H", "AH",
    field 13); mailboxes are the world objects called "Mailbox", the other
    faction's left out (DB.mailboxFaction, as Questie's
    Townsfolk.GetFactionSpecificMailboxes). Coordinates
    go through DB:MapPoint, so WoW Forever's redrawn zones are right too.

    The idea, the NPC flag values per expansion and the food and drink item
    lists come from the Questie project (GPL-3.0, Modules/QuestieMenu and
    QuestieDB's expansion constants); this file is QuestMaster's own code.

    3.27.0 (ideas from Questie 12.12-12.16): vendors of what a hunter's pet eats
    (Database\<flavor>\PetFood.lua, from QuestieDB), the crafting stations of the
    player's professions (anvils, forges, alchemy labs - world objects by name), and
    the vendors of a world event only while it runs.
]]

local addonName, QM = ...
local L = QM.L

QM.Townsfolk = QM.Townsfolk or {}
local Town = QM.Townsfolk

local TRACKING = "Interface\\Minimap\\tracking\\"

-- The kinds, in the order the settings and menus list them
Town.CATEGORIES = {
    {key = "flightmaster", label = "TOWN_FLIGHTMASTER", icon = TRACKING .. "flightmaster", default = true},
    {key = "innkeeper",    label = "TOWN_INNKEEPER",    icon = TRACKING .. "innkeeper",    default = true},
    {key = "mailbox",      label = "TOWN_MAILBOX",      icon = TRACKING .. "mailbox",      default = true},
    {key = "repair",       label = "TOWN_REPAIR",       icon = TRACKING .. "repair",       default = true},
    {key = "classtrainer", label = "TOWN_CLASSTRAINER", icon = TRACKING .. "class",        default = true},
    {key = "profession",   label = "TOWN_PROFESSION",   icon = TRACKING .. "profession",   default = false},
    {key = "food",         label = "TOWN_FOOD",         icon = TRACKING .. "food",         default = false},
    {key = "banker",       label = "TOWN_BANKER",       icon = TRACKING .. "banker",       default = false},
    {key = "auctioneer",   label = "TOWN_AUCTIONEER",   icon = TRACKING .. "auctioneer",   default = false},
    {key = "stablemaster", label = "TOWN_STABLEMASTER", icon = TRACKING .. "stablemaster", default = false},
    {key = "spirithealer", label = "TOWN_SPIRITHEALER", icon = "Interface\\RaidFrame\\Raid-Icon-Rez", default = false},
    -- Vendors for what a class keeps buying: on for that class
    {key = "reagents",     label = "TOWN_REAGENTS",     icon = TRACKING .. "reagents",     default = false,
        classes = {MAGE = true, SHAMAN = true, PRIEST = true, PALADIN = true, DEATHKNIGHT = true, WARLOCK = true, DRUID = true}},
    {key = "poisons",      label = "TOWN_POISONS",      icon = TRACKING .. "poisons",      default = false, classes = {ROGUE = true}},
    {key = "ammo",         label = "TOWN_AMMO",         icon = TRACKING .. "ammunition",   default = false, classes = {HUNTER = true}},
    -- 3.27.0: what the hunter's pet eats (off until switched on; nothing for other classes)
    {key = "petfood",      label = "TOWN_PETFOOD",      icon = TRACKING .. "food",         default = false, onlyClass = "HUNTER",
        desc = "TOWN_PETFOOD_DESC"},
    {key = "bags",         label = "TOWN_BAGS",         icon = "Interface\\Icons\\INV_Misc_Bag_08",        default = false},
    {key = "tradegoods",   label = "TOWN_TRADEGOODS",   icon = "Interface\\Icons\\INV_Fabric_Linen_01",    default = false},
    {key = "potions",      label = "TOWN_POTIONS",      icon = "Interface\\Icons\\INV_Potion_51",          default = false},
    {key = "weaponmaster", label = "TOWN_WEAPONMASTER", icon = "Interface\\Icons\\INV_Sword_04",           default = false},
    -- 3.27.0: anvils, forges and alchemy labs - those the player's professions work at
    {key = "stations",     label = "TOWN_STATIONS",     icon = "Interface\\Icons\\Trade_BlackSmithing",    default = false,
        desc = "TOWN_STATIONS_DESC"},
    {key = "meetingstone", label = "TOWN_MEETINGSTONE", icon = "Interface\\Icons\\INV_Misc_StoneTablet_05", default = true},
    -- Moonwells (Questie's Moonwell.lua): mooncloth, night elf and druid quests
    {key = "moonwell",     label = "TOWN_MOONWELL",     icon = "Interface\\Icons\\INV_Fabric_MoonRag_01", default = false},
    -- The doors of the dungeons and raids (Database\DungeonEntrances.lua)
    {key = "dungeon",      label = "TOWN_DUNGEON",      icon = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull", default = true},
}
-- Our own drawing for each kind (Media\\Icons\\svc_*.tga: white with a dark outline, tinted
-- here), used where "Our own map symbols" is on; the game's tracking icon above is the
-- fallback and what the symbol was before
Town.SYMBOLS = {
    flightmaster = {"svc_wing", {0.55, 0.85, 1.00}}, innkeeper = {"svc_mug", {1.00, 0.70, 0.30}},
    mailbox = {"svc_envelope", {1.00, 0.95, 0.75}}, repair = {"svc_anvil", {0.78, 0.85, 0.95}},
    classtrainer = {"svc_book", {0.80, 0.60, 1.00}}, profession = {"svc_flask", {0.50, 1.00, 0.55}},
    food = {"svc_apple", {1.00, 0.45, 0.40}}, banker = {"svc_coin", {1.00, 0.85, 0.20}},
    auctioneer = {"svc_gavel", {0.95, 0.75, 0.45}}, stablemaster = {"svc_horseshoe", {0.85, 0.65, 0.40}},
    spirithealer = {"svc_ankh", {0.70, 1.00, 1.00}}, reagents = {"mark_bag", {0.80, 0.50, 1.00}},
    poisons = {"svc_flask", {0.60, 1.00, 0.30}}, ammo = {"svc_arrow", {0.90, 0.90, 0.70}},
    bags = {"mark_bag", {0.85, 0.60, 0.35}}, tradegoods = {"svc_crate", {0.85, 0.70, 0.50}},
    potions = {"svc_flask", {1.00, 0.40, 0.60}}, weaponmaster = {"svc_sword", {0.85, 0.90, 1.00}},
    meetingstone = {"svc_stone", {0.60, 0.80, 1.00}}, dungeon = {"svc_door", {1.00, 0.45, 0.30}},
    moonwell = {"svc_flask", {0.45, 0.75, 1.00}}, petfood = {"svc_apple", {0.85, 0.55, 0.30}},
    stations = {"svc_anvil", {1.00, 0.60, 0.25}},
}
-- The medallions (the default look): the picture on its dark disc, the kind's ring around it
-- (gold, but where one picture serves several kinds - a flask, a bag - another colour)
Town.MEDALS = {
    flightmaster = {"medal_wing"}, innkeeper = {"medal_mug"}, mailbox = {"medal_envelope"}, repair = {"medal_anvil"},
    classtrainer = {"medal_book"}, profession = {"medal_flask"}, food = {"medal_apple"}, banker = {"medal_coin"},
    auctioneer = {"medal_gavel"}, stablemaster = {"medal_horseshoe"}, spirithealer = {"medal_ankh"},
    reagents = {"medal_collect", {0.80, 0.55, 1.00}}, poisons = {"medal_flask", {0.55, 1.00, 0.40}},
    ammo = {"medal_arrow"}, bags = {"medal_collect", {0.85, 0.65, 0.40}}, tradegoods = {"medal_crate"},
    potions = {"medal_flask", {1.00, 0.50, 0.70}}, weaponmaster = {"medal_sword"},
    meetingstone = {"medal_stone", {0.55, 0.80, 1.00}}, dungeon = {"medal_door", {1.00, 0.45, 0.30}},
    moonwell = {"medal_flask", {0.45, 0.75, 1.00}}, petfood = {"medal_apple", {0.85, 0.55, 0.30}},
    stations = {"medal_anvil", {1.00, 0.55, 0.25}},
}
Town.BY_KEY = {}
for _, c in ipairs(Town.CATEGORIES) do Town.BY_KEY[c.key] = c end

-- NPC flags: Classic Era (also WoW Forever) and TBC onwards number them
-- differently
local FLAGS = {
    classic = {TRAINER = 16, VENDOR = 4, FLIGHT = 8, SPIRIT = 32, INN = 128, BANK = 256,
               AUCTION = 4096, STABLE = 8192, REPAIR = 16384},
    modern  = {TRAINER = 16, VENDOR = 128, REPAIR = 4096, FLIGHT = 8192, SPIRIT = 16384,
               INN = 65536, BANK = 131072, AUCTION = 2097152, STABLE = 4194304},
}

-- Food and drink sold by vendors (item IDs), filtered by the player's level
local DRINK = {159, 8766, 1179, 1708, 1645, 1205, 17404, 19300, 19299, 27860, 28399, 29395, 29454,
    33042, 32453, 32455}
local FOOD = {
    8932, 4536, 8952, 19301, 13724, 8953, 3927, 11109, 8957, 4608, 4599, 4593, 4592, 117, 3770, 3771,
    4539, 8950, 8948, 7228, 2287, 4601, 422, 16166, 4537, 4602, 4542, 4594, 1707, 4540, 414, 4538,
    4607, 17119, 19225, 2070, 21552, 787, 4544, 18632, 16167, 4606, 16170, 4541, 4605, 17408, 17406,
    11444, 21033, 22324, 18635, 21030, 17407, 19305, 18633, 4604, 21031, 16168, 19306, 16169, 19304,
    17344, 19224, 19223, 27857, 27854, 20857, 27858, 27856, 29448, 27855, 29451, 30355, 28486, 29450,
    29393, 29394, 29449, 29452,
}

-- What the class vendors sell (item IDs; Questie's lists, Modules/QuestieMenu/Townsfolk.lua)
local REAGENTS = {
    MAGE = {17031, 17032, 17020}, SHAMAN = {17030}, PRIEST = {17029, 17028}, PALADIN = {21177, 17033},
    DEATHKNIGHT = {37201}, WARLOCK = {5565, 16583}, DRUID = {17034, 17026, 17035, 17021, 17038, 17036, 17037},
}
local POISONS_CLASSIC = {5140, 2928, 8924, 5173, 2930, 8923}
local POISONS_WRATH = {2892}      -- from Wrath on every poison vendor sells every rank
-- Ammunition by kind (3.28.0: the vendors of the kind the ranged weapon shoots; Wrath's
-- Terrorshaft Arrow and Frostbite Bullets added - the data's projectiles sold by the ordinary
-- ammunition vendors, not the few reputation and badge ones)
local ARROWS = {2512, 2515, 3030, 11285, 19316, 28053, 28056, 41586}
local BULLETS = {2516, 2519, 3033, 11284, 19317, 28060, 28061, 41584}
Town.AMMO = {arrows = ARROWS, bullets = BULLETS}
-- The weapon's ammunition type in the data (item field 11) and the weapon subclasses
-- (GetItemInfoInstant) of bows, crossbows and guns
local AMMO_TYPES = {[2] = "arrows", [3] = "bullets"}
local RANGED_SUBCLASSES = {[2] = "arrows", [18] = "arrows", [3] = "bullets"}
local BAGS = {4496, 4497, 4498, 4499, 30744}
local TRADE_GOODS = {
    14256, 12810, 13463, 8845, 8846, 4234, 3713, 8170, 14341, 4389, 3357, 2453, 13464,
    3355, 3356, 3358, 4371, 4304, 5060, 2319, 18256, 8925, 3857, 10940, 2321, 785, 4404, 2692,
    2605, 3372, 2320, 6217, 2449, 4399, 4364, 10938, 18567, 4382, 4289, 765, 3466, 3371, 2447, 2880,
    2928, 4361, 10647, 10648, 4291, 4357, 8924, 8343, 4363, 2678, 5173, 4400, 2930, 4342, 2325, 4340,
    6261, 8923, 2324, 2604, 6260, 4378, 10290, 17194, 4341,
    22012, 21992, 21993, 16084, 16112, 16113, 16085, 19442, 6454, 8547, 23689,   -- First Aid books
    27532, 16082, 16083,                                                         -- Fishing books
    27736, 16072, 16073,                                                         -- Cooking books
}
local POTIONS = {
    118, 858, 929, 1710, 3928, 13446, 18839, 22829, 32947, 33447, 57191,          -- healing
    2455, 3385, 3827, 6149, 13443, 13444, 18841, 22832, 32948, 33448, 57192,      -- mana
}
-- Weapon masters and what they teach (Questie, Modules/Map/WeaponMasterSkills.lua)
local WEAPON_MASTERS = {
    [11865] = {"Fist Weapons", "Guns", "One-Handed Axes", "One-Handed Maces", "Two-Handed Axes", "Two-Handed Maces"},
    [11866] = {"Bows", "Daggers", "Fist Weapons", "Staves", "Thrown"},
    [11867] = {"Crossbows", "Daggers", "One-Handed Swords", "Polearms", "Staves", "Two-Handed Swords"},
    [13084] = {"Crossbows", "Daggers", "Thrown"},
    [2704] = {"Bows", "One-Handed Axes", "Staves", "Thrown", "Two-Handed Axes"},
    [11868] = {"Bows", "Daggers", "Fist Weapons", "One-Handed Axes", "Thrown", "Two-Handed Axes"},
    [11869] = {"Guns", "One-Handed Maces", "Staves", "Two-Handed Maces"},
    [11870] = {"Crossbows", "Daggers", "One-Handed Swords", "Polearms", "Two-Handed Swords"},
    [16621] = {"Bows", "Daggers", "One-Handed Swords", "Polearms", "Thrown", "Two-Handed Swords"},
    [17005] = {"Bows", "Daggers", "One-Handed Swords", "Polearms", "Thrown", "Two-Handed Swords"},
    [16773] = {"Crossbows", "Daggers", "One-Handed Maces", "One-Handed Swords", "Two-Handed Maces", "Two-Handed Swords"},
}
Town.WEAPON_MASTERS = WEAPON_MASTERS

-- The moonwells, world objects (Questie, Modules/Map/Moonwell.lua; the last
-- three from TBC on). One the client's data does not have is not drawn.
local MOONWELLS = {}
for _, objectId in ipairs({19549, 19550, 19551, 19552, 20806, 148501, 174795, 175337, 400010,
    177232, 177272, 177273, 177274, 177275, 177276, 177277, 177278, 177279, 177280, 177281,
    410021, 410022, 410023}) do
    MOONWELLS[objectId] = true
end
Town.MOONWELLS = MOONWELLS

-- The crafting stations: world objects by their (English) name, and the professions that
-- work at each (Questie's ProfessionStations: blacksmiths and engineers at an anvil, and
-- jewelcrafters from Cataclysm on; miners at a forge, and engineers and jewelcrafters from
-- TBC on; alchemists at an alchemy lab up to TBC)
Town.STATIONS = {
    ["Anvil"] = "anvil", ["Forge"] = "forge", ["Alchemy Lab"] = "alchemylab",
}
function Town.StationProfessions(station, flavor)
    local classic = flavor == nil or flavor == "Classic"
    if station == "anvil" then
        return flavor == "MoP" and {"blacksmithing", "engineering", "jewelcrafting"} or {"blacksmithing", "engineering"}
    elseif station == "forge" then
        return classic and {"mining"} or {"mining", "engineering", "jewelcrafting"}
    elseif station == "alchemylab" then
        return (classic or flavor == "TBC") and {"alchemy"} or nil
    end
    return nil
end

-- The vendors of a world event, hidden while it does not run (Questie 12.13: the Smokywood
-- Pastures, Hallow's End, Children's Week and the Faire's drink vendors; names as
-- Modules\Events.lua knows the events)
Town.EVENT_VENDORS = {}
for event, npcs in pairs({
    ["Winter Veil"] = {13418, 13420, 13429, 13430, 13431, 13432, 13433, 13434, 13435, 13436,
        14961, 14962, 14963, 14964, 15124, 15125, 15732},
    ["Hallow's End"] = {15353, 15354},
    ["Children's Week"] = {14480, 14481},
    ["Darkmoon Faire"] = {14844},
}) do
    for _, npcId in ipairs(npcs) do Town.EVENT_VENDORS[npcId] = event end
end

-- A pet refuses food far below its level (Questie: 30 levels, as Feed-O-Matic and
-- TrinityCore have it)
Town.PET_REFUSES_BELOW = 30

-- The database's (English) trainer titles for each class
local CLASS_TITLES = {
    WARRIOR = {"Warrior Trainer"}, PALADIN = {"Paladin Trainer"}, ROGUE = {"Rogue Trainer"},
    PRIEST = {"Priest Trainer"}, SHAMAN = {"Shaman Trainer"}, MAGE = {"Mage Trainer", "Portal Trainer"},
    DRUID = {"Druid Trainer"}, DEATHKNIGHT = {"Death Knight Trainer"}, MONK = {"Monk Trainer"},
    HUNTER = {"Hunter Trainer", "Pet Trainer"}, WARLOCK = {"Warlock Trainer", "Demon Trainer"},
}

-- Words in a profession trainer's title ("Journeyman Alchemist", "Mining Trainer")
local PROFESSION_WORDS = {
    {"alchem", "alchemy"}, {"blacksmith", "blacksmithing"}, {"leatherwork", "leatherworking"},
    {"tailor", "tailoring"}, {"enchant", "enchanting"}, {"engineer", "engineering"},
    {"herbalis", "herbalism"}, {"mining", "mining"}, {"miner", "mining"}, {"skinn", "skinning"},
    {"fishing", "fishing"}, {"fisherman", "fishing"}, {"cooking", "cooking"}, {"cook", "cooking"},
    {"chef", "cooking"}, {"first aid", "firstaid"}, {"jewelcraft", "jewelcrafting"},
    {"inscription", "inscription"}, {"scribe", "inscription"}, {"archaeolog", "archaeology"},
    {"riding", "riding"},
}
-- The professions a player can choose between, in the order of the list
Town.PROFESSIONS = {"alchemy", "blacksmithing", "enchanting", "engineering", "herbalism", "mining",
    "skinning", "tailoring", "leatherworking", "cooking", "firstaid", "fishing", "jewelcrafting", "inscription",
    "riding"}

-- bit.band in the game; plain arithmetic where it is missing (test tools)
local function band(a, b)
    if bit and bit.band then return bit.band(a, b) end
    local result, place = 0, 1
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then result = result + place end
        a, b, place = math.floor(a / 2), math.floor(b / 2), place * 2
    end
    return result
end
local function Has(flags, mask) return mask and band(flags, mask) == mask end

-- ============================================================================
-- Settings
-- ============================================================================

local function Settings()
    local profile = QM.db and QM.db.profile
    if not profile then return {show = {}} end
    profile.townsfolk = profile.townsfolk or {}
    local s = profile.townsfolk
    s.show = s.show or {}
    return s
end

function Town:IsEnabled() return Settings().enabled ~= false end
function Town:SetEnabled(on)
    Settings().enabled = on and true or false
    self:Refresh()
end

-- Which profession's trainers are meant: nil = every profession. One choice
-- for the arrow to the nearest and for the symbols (Settings > Map).
function Town:ProfessionFilter()
    local value = Settings().professionFilter
    if type(value) == "string" and value ~= "" and value ~= "all" then return value end
    return nil
end
function Town:SetProfessionFilter(value)
    if value == "all" or value == "" then value = nil end
    Settings().professionFilter = value
    self:Refresh()
end

-- The skill line of each profession (what the game's skill list is read by)
local SKILL_OF = {alchemy = 171, blacksmithing = 164, enchanting = 333, engineering = 202, herbalism = 182,
    mining = 186, skinning = 393, tailoring = 197, leatherworking = 165, cooking = 185, firstaid = 129,
    fishing = 356, jewelcrafting = 755, inscription = 773}

-- One profession's trainers switched on or off (Settings > Map > Profession
-- trainers; Alex21xx: "toggle specific profession trainers")
function Town:IsProfessionShown(key)
    local list = Settings().professions
    return not (type(list) == "table" and list[key] == false)
end
function Town:SetProfessionShown(key, on)
    local s = Settings()
    s.professions = s.professions or {}
    s.professions[key] = on and true or false
    self:Refresh()
end

-- Only the trainers of the professions the player has learned
function Town:KnownOnly() return Settings().knownOnly == true end
function Town:SetKnownOnly(on)
    Settings().knownOnly = on and true or false
    self.knownAt = nil
    self:Refresh()
end

-- The professions the player has: key -> true. A profession the game cannot
-- say anything about (the skill list is not loaded) is left out of the set and
-- not filtered. Kept for a few seconds - the symbols ask for every point.
function Town:KnownProfessions()
    local now = GetTime and GetTime() or 0
    if self.knownSet and self.knownAt and now - self.knownAt < 5 then return self.knownSet end
    local set = {}
    for key, skill in pairs(SKILL_OF) do
        local rank = QM.GetPlayerSkillRank and QM:GetPlayerSkillRank(skill)
        if rank == nil then set[key] = "unknown" elseif rank > 0 then set[key] = true end
    end
    self.knownSet, self.knownAt = set, now
    return set
end

-- A crafting station none of the player's professions works at. Professions the game cannot
-- tell (the skill list not loaded) count as known: a station is never hidden on a guess.
local function StationFiltered(point)
    local professions = point.station and Town.StationProfessions(point.station,
        (QM.DB and QM.DB.dataFlavor) or (QMData and QMData.dataFlavor))
    if not professions then return true end
    local known = Town:KnownProfessions()
    for _, profession in ipairs(professions) do
        if known[profession] ~= nil then return false end
    end
    return true
end

-- A point that the profession choices leave out, or an event's vendor while the event
-- does not run
local function Filtered(point)
    if point.event then
        local events = QM.Events
        if events and events.IsRunning and not events:IsRunning(point.event) then return true end
    end
    if point.key == "stations" then return StationFiltered(point) end
    if point.key ~= "profession" then return false end
    local wanted = Town:ProfessionFilter()
    if wanted ~= nil and point.profession ~= wanted then return true end
    if point.profession and not Town:IsProfessionShown(point.profession) then return true end
    -- Riding is learned from these trainers rather than practised: "only my
    -- professions" does not hide them
    if point.profession and point.profession ~= "riding" and Town:KnownOnly() then
        local state = Town:KnownProfessions()[point.profession]
        if state == nil then return true end        -- not learned
    end
    return false
end

-- A kind for this character at all (pet food: hunters only)
function Town:IsForPlayer(c)
    if not c.onlyClass then return true end
    local classFile = UnitClass and select(2, UnitClass("player"))
    return classFile == c.onlyClass
end

function Town:IsShown(key)
    local value = Settings().show[key]
    if value == nil then
        local c = self.BY_KEY[key]
        local classFile = UnitClass and select(2, UnitClass("player"))
        if key == "stablemaster" and classFile == "HUNTER" then return true end
        if c and c.classes and classFile and c.classes[classFile] then return true end
        return c and c.default or false
    end
    return value and true or false
end
function Town:SetShown(key, on)
    Settings().show[key] = on and true or false
    self:Refresh()
end

-- ============================================================================
-- The ranged weapon's ammunition (3.28.0)
-- ============================================================================

-- "arrows" or "bullets" for the weapon in the ranged slot (18); nil without one, for a thrown
-- weapon or a wand, or when the game cannot tell yet: then both kinds' vendors
function Town:AmmoKind()
    local id = GetInventoryItemID and GetInventoryItemID("player", 18)
    if type(id) ~= "number" then return nil end
    local row = QM.DB and QM.DB.items and QM.DB.items[id]
    local kind = row and AMMO_TYPES[tonumber(row[11]) or 0]
    if kind then return kind end
    if GetItemInfoInstant then
        local ok, _, _, _, _, _, classId, subclassId = pcall(GetItemInfoInstant, id)
        if ok and classId == 2 then return RANGED_SUBCLASSES[subclassId] end
    end
    return nil
end

-- Another weapon in the ranged slot: the vendors again when the kind changed
function Town:RangedChanged()
    if not self.index then return false end
    local kind = self:AmmoKind() or "both"
    if kind == self.ammoKind then return false end
    self:Invalidate()
    if self:IsShown("ammo") then
        self:ClearMinimap()
        self:Refresh()
    end
    return true
end

-- ============================================================================
-- The hunter's pet: what it eats (3.27.0)
-- ============================================================================

local function PetFoodData() return QMData and QMData.petFood end

-- A number the game answers that may be read (WoW Forever can answer with a secret value)
local function Plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

-- The food types of the pet that is out, and its level; nil when no hunter pet is out or the
-- game says nothing. The game's own answer first, the family's table when that is empty.
function Town:ReadPet()
    local data = PetFoodData()
    if not data then return nil end
    if not (HasPetUI and select(2, HasPetUI())) then return nil end
    local types, seen = {}, {}
    local function Take(foodType)
        if foodType and not seen[foodType] then seen[foodType] = true; types[#types + 1] = foodType end
    end
    local names
    if C_PetInfo and C_PetInfo.GetPetFoodTypes then
        local ok, list = pcall(C_PetInfo.GetPetFoodTypes)
        names = ok and type(list) == "table" and list or nil
    elseif GetPetFoodTypes then
        names = {pcall(GetPetFoodTypes)}
        if table.remove(names, 1) ~= true then names = nil end
    end
    for _, name in ipairs(names or {}) do
        if type(Plain(name)) == "string" then Take(data.names[name]) end
    end
    if #types == 0 and UnitCreatureFamily then
        local ok, _, family = pcall(UnitCreatureFamily, "pet")
        family = ok and Plain(family) or nil
        for _, foodType in ipairs(type(family) == "number" and data.families[family] or {}) do Take(foodType) end
    end
    if #types == 0 then return nil end
    table.sort(types)
    local level = UnitLevel and Plain(UnitLevel("pet"))
    return types, type(level) == "number" and level or 0
end

-- The pet's diet as remembered for this character: the last pet that was out (a dismissed or
-- stabled pet keeps its vendors on the map). Nothing known yet: every food type, no level.
function Town:PetDiet()
    local char = QM.db and QM.db.char
    local saved = char and char.petDiet
    if type(saved) == "table" and type(saved.types) == "table" and #saved.types > 0 then
        return saved.types, tonumber(saved.level) or 0
    end
    local all = {}
    for foodType in pairs((PetFoodData() or {}).items or {}) do all[#all + 1] = foodType end
    table.sort(all)
    return all, 0
end

-- The pet may have changed: remember its diet, and draw again when that changed
function Town:PetChanged()
    local types, level = self:ReadPet()
    if not types then return false end
    local char = QM.db and QM.db.char
    if not char then return false end
    local before = char.petDiet
    local same = type(before) == "table" and before.level == level and type(before.types) == "table"
        and table.concat(before.types, ",") == table.concat(types, ",")
    if same then return false end
    char.petDiet = {types = types, level = level}
    if self:IsShown("petfood") then
        self:Invalidate()
        self:ClearMinimap()
        self:Refresh()
    end
    return true
end

-- The food the pet eats and will not refuse, that the player may buy
function Town:PetFoodItems()
    local data, DB = PetFoodData(), QM.DB
    local list = {}
    if not (data and DB and DB.items) then return list end
    local types, petLevel = self:PetDiet()
    local playerLevel = UnitLevel and UnitLevel("player") or 1
    for _, foodType in ipairs(types) do
        for _, itemId in ipairs(data.items[foodType] or {}) do
            local row = DB.items[itemId]
            local itemLevel, need = row and tonumber(row[9]), row and tonumber(row[10]) or 0
            if itemLevel and itemLevel + self.PET_REFUSES_BELOW > petLevel and need <= playerLevel then
                list[#list + 1] = itemId
            end
        end
    end
    return list
end

-- ============================================================================
-- The index: kind -> points, built once from the database
-- ============================================================================

local function PlayerFactionLetter()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    return faction == "Alliance" and "A" or (faction == "Horde" and "H" or nil)
end

local function Friendly(friendlyTo, letter)
    if not friendlyTo or friendlyTo == "" or friendlyTo == "AH" then return true end
    return letter ~= nil and friendlyTo == letter
end

-- Which profession a trainer's title names: the key, or nil
local function ProfessionOfTitle(title)
    local lower = title:lower()
    for _, entry in ipairs(PROFESSION_WORDS) do
        if lower:find(entry[1], 1, true) then return entry[2] end
    end
    return nil
end

function Town:Flags()
    local DB = QM.DB
    local flavor = (DB and DB.dataFlavor) or (QMData and QMData.dataFlavor)
    return (flavor == nil or flavor == "Classic") and FLAGS.classic or FLAGS.modern
end

-- NPC IDs of every kind. Pure data work.
function Town:CollectIds()
    local DB = QM.DB
    local ids = {}
    local professionOf = {}
    for _, c in ipairs(self.CATEGORIES) do ids[c.key] = {} end
    if not (DB and DB.creatures) then return ids, professionOf end

    local F = self:Flags()
    local letter = PlayerFactionLetter()
    local classFile = UnitClass and select(2, UnitClass("player"))
    local classTitles = {}
    for _, title in ipairs(CLASS_TITLES[classFile or ""] or {}) do classTitles[title] = true end

    for id, c in pairs(DB.creatures) do
        local name, flags, friendlyTo, title = c[1], c[15], c[13], c[14]
        if type(flags) == "number" and flags > 0 and type(name) == "string" and name:sub(1, 5) ~= "[DND]"
            and Friendly(friendlyTo, letter) then
            local list = ids
            if Has(flags, F.FLIGHT) then list.flightmaster[#list.flightmaster + 1] = id end
            -- The flag alone is not enough: a horse merchant in Brill and an
            -- event NPC carry it too. Real ones are called "Innkeeper".
            if Has(flags, F.INN) and ((type(title) == "string" and title:find("Innkeeper", 1, true))
                or name:find("Innkeeper", 1, true)) then
                list.innkeeper[#list.innkeeper + 1] = id
            end
            if Has(flags, F.REPAIR) then list.repair[#list.repair + 1] = id end
            if Has(flags, F.BANK) and type(title) == "string" and #title > 1 then list.banker[#list.banker + 1] = id end
            if Has(flags, F.AUCTION) then list.auctioneer[#list.auctioneer + 1] = id end
            if Has(flags, F.STABLE) then list.stablemaster[#list.stablemaster + 1] = id end
            if Has(flags, F.SPIRIT) then list.spirithealer[#list.spirithealer + 1] = id end
            if Has(flags, F.TRAINER) and type(title) == "string" then
                if classTitles[title] then
                    list.classtrainer[#list.classtrainer + 1] = id
                else
                    local profession = ProfessionOfTitle(title)
                    if profession then
                        list.profession[#list.profession + 1] = id
                        professionOf[id] = profession
                    end
                end
            end
        end
    end

    -- WoW Forever: Questie's lists of its trainers (Database\Forever\Trainers.lua).
    -- Some have a title the words above do not know ("Medic", "Fisher",
    -- "Emerald Circle"), none at all, or no trainer flag. Added beside the
    -- ones found by title, never instead; each once.
    local listed = QM.isForever and QMData and QMData.foreverTrainers
    if type(listed) == "table" then
        local have = {}
        for _, id in ipairs(ids.classtrainer) do have[id] = true end
        for _, id in ipairs(ids.profession) do have[id] = true end
        local function Add(key, id, profession)
            local c = DB.creatures[id]
            if c and not have[id] and Friendly(c[13], letter) then
                have[id] = true
                ids[key][#ids[key] + 1] = id
                if profession then professionOf[id] = profession end
            end
        end
        for _, id in ipairs((listed.classes or {})[classFile or ""] or {}) do Add("classtrainer", id) end
        for profession, list in pairs(listed.professions or {}) do
            for _, id in ipairs(list) do Add("profession", id, profession) end
        end
    end

    -- Vendors of item lists: friendly, really vendors, each once. With
    -- forLevel only items from 20 levels below the player up to the player.
    local level = UnitLevel and UnitLevel("player") or 1
    local function Vendors(key, lists, forLevel)
        local seen = {}
        for _, list in ipairs(lists) do
            for _, itemId in ipairs(list) do
                local item = DB.GetItem and DB:GetItem(itemId)
                local need = item and DB.items and DB.items[itemId] and DB.items[itemId][10]
                if item and item.vendors and (not forLevel or not need or need == 0
                    or (need <= level and need >= level - 20)) then
                    for _, npcId in ipairs(item.vendors) do
                        local c = DB.creatures[npcId]
                        if c and not seen[npcId] and Friendly(c[13], letter) and type(c[15]) == "number"
                            and Has(c[15], F.VENDOR) then
                            seen[npcId] = true
                            ids[key][#ids[key] + 1] = npcId
                        end
                    end
                end
            end
        end
    end
    local flavor = (DB and DB.dataFlavor) or (QMData and QMData.dataFlavor)
    Vendors("food", {FOOD, DRINK}, true)
    if classFile == "HUNTER" then Vendors("petfood", {self:PetFoodItems()}, false) end
    Vendors("reagents", {REAGENTS[classFile or ""] or {}}, false)
    Vendors("poisons", {flavor == "Wrath" and POISONS_WRATH or (flavor ~= "MoP" and POISONS_CLASSIC or {})}, false)
    if flavor ~= "MoP" then                                         -- no ammunition from Cataclysm on
        local kind = self:AmmoKind()
        self.ammoKind = kind or "both"
        Vendors("ammo", kind and {self.AMMO[kind]} or {ARROWS, BULLETS}, true)
    end
    Vendors("bags", {BAGS}, false)
    Vendors("tradegoods", {TRADE_GOODS}, false)
    Vendors("potions", {POTIONS}, false)

    -- Weapon masters: Questie's list, and anyone the data calls one
    for npcId, c in pairs(DB.creatures) do
        local title = c[14]
        if (WEAPON_MASTERS[npcId] or (type(title) == "string" and title:find("Weapon Master", 1, true)))
            and Friendly(c[13], letter) then
            ids.weaponmaster[#ids.weaponmaster + 1] = npcId
        end
    end
    return ids, professionOf
end

-- Every point of every kind, by map, ready to draw and to search
function Town:Build()
    if self.index then return self.index end
    local DB = QM.DB
    if not (DB and DB.creatures) then return nil end

    local index = {}
    -- The same place listed more than once (a mailbox that several object
    -- entries describe, a layer of the same city) is one symbol, not a pile
    -- (Alex21xx: "6 mailboxes in Undercity looked like 20"). Of a kind - and of
    -- a profession, for trainers: two trainers side by side stay two.
    local CELL = 0.003
    local seenAt = {}
    local function Duplicate(key, loc, same)
        local cells = seenAt[key]
        if not cells then cells = {} seenAt[key] = cells end
        local gx, gy = math.floor(loc.x / CELL), math.floor(loc.y / CELL)
        local tag = tostring(same or "")
        for dx = -1, 1 do
            for dy = -1, 1 do
                local list = cells[string.format("%s:%d:%d:%s", tostring(loc.mapId), gx + dx, gy + dy, tag)]
                if list then
                    for _, other in ipairs(list) do
                        if math.abs(other.x - loc.x) < CELL and math.abs(other.y - loc.y) < CELL then return true end
                    end
                end
            end
        end
        local cell = string.format("%s:%d:%d:%s", tostring(loc.mapId), gx, gy, tag)
        cells[cell] = cells[cell] or {}
        table.insert(cells[cell], loc)
        return false
    end
    local function Add(key, loc, id, name, title, isObject, same)
        if key ~= "dungeon" and Duplicate(key, loc, same) then return nil end
        local kind = index[key]
        local point = {x = loc.x, y = loc.y, mapId = loc.mapId, id = id, name = name, title = title,
            key = key, isObject = isObject}
        kind.all[#kind.all + 1] = point
        kind.byMap[loc.mapId] = kind.byMap[loc.mapId] or {}
        table.insert(kind.byMap[loc.mapId], point)
        return point
    end
    for _, c in ipairs(self.CATEGORIES) do index[c.key] = {all = {}, byMap = {}} end

    local collected, professionOf = self:CollectIds()
    for key, list in pairs(collected) do
        for _, npcId in ipairs(list) do
            local c = DB.creatures[npcId]
            for _, loc in ipairs(DB:GetNPCSpawnLocations(npcId) or {}) do
                if loc.x >= 0 and loc.y >= 0 then
                    local point = Add(key, loc, npcId, DB.NPCName and DB:NPCName(npcId, c[1]) or c[1],
                        DB.NPCSubName and DB:NPCSubName(npcId, c[14]) or c[14], false,
                        key == "profession" and professionOf[npcId] or nil)
                    if point and key == "profession" then point.profession = professionOf[npcId] end
                    if point and self.EVENT_VENDORS[npcId] then point.event = self.EVENT_VENDORS[npcId] end
                end
            end
        end
    end
    local mailboxFaction, myLetter = DB.mailboxFaction or {}, PlayerFactionLetter()
    for objectId, o in pairs(DB.objects or {}) do
        local station = self.STATIONS[o[1]]
        local kind = (o[1] == "Mailbox" and "mailbox") or (o[1] == "Meeting Stone" and "meetingstone")
            or (MOONWELLS[objectId] and "moonwell") or (station and "stations") or nil
        -- the other faction's mailbox (one of a neutral character's: kept)
        if kind == "mailbox" and myLetter and mailboxFaction[objectId] and mailboxFaction[objectId] ~= myLetter then kind = nil end
        if kind then
            -- A meeting stone says which dungeon it is for and the levels
            local stone = kind == "meetingstone" and QM.MeetingStones and QM.MeetingStones[objectId]
            local title = stone and string.format("%s (%s)", stone[1], stone[2]) or nil
            -- a station keeps its name (several kinds share the one switch); two
            -- stations of a kind side by side are one symbol, an anvil beside a forge two
            local name = station and (DB.ObjectName and DB:ObjectName(objectId, o[1]) or o[1]) or nil
            for _, loc in ipairs(DB:GetObjectSpawnLocations(objectId) or {}) do
                if loc.x >= 0 and loc.y >= 0 then
                    local point = Add(kind, loc, objectId, name, title, true, station)
                    if point and station then point.station = station end
                end
            end
        end
    end

    -- Dungeon and raid entrances. Dungeons that share a door are one symbol
    -- naming them all; the level range is the meeting stones' table.
    if DB.DungeonIndex then
        local ranges = {}
        for _, stone in pairs(QM.MeetingStones or {}) do ranges[stone[1]] = stone[2] end
        local byPlace = {}
        for _, dungeon in ipairs(DB:DungeonIndex().list) do
            local label = dungeon.name
            if ranges[label] then label = string.format("%s (%s)", label, ranges[label]) end
            for _, place in ipairs(dungeon.places) do
                if place.x >= 0 and place.y >= 0 then
                    local key = string.format("%d:%.3f:%.3f", place.mapId, place.x, place.y)
                    local point = byPlace[key]
                    if not point then
                        point = Add("dungeon", place, dungeon.areaId, label, nil, false)
                        point.names = {label}
                        point.seen = {[label] = true}
                        byPlace[key] = point
                    elseif not point.seen[label] then
                        point.seen[label] = true
                        point.names[#point.names + 1] = label
                    end
                end
            end
        end
    end

    self.index = index
    return index
end

-- Level-up (food changes with it), or another character's faction
function Town:Invalidate()
    self.index = nil
end

-- ============================================================================
-- Nearest one of a kind
-- ============================================================================

function Town:Nearest(key)
    local index = self:Build()
    local kind = index and index[key]
    if not (kind and QM.GetDistanceToPoint) then return nil end
    local best, bestDist
    for _, point in ipairs(kind.all) do
        local d = not Filtered(point) and QM:GetDistanceToPoint(point.x, point.y, point.mapId)
        if d and (not bestDist or d < bestDist) then best, bestDist = point, d end
    end
    return best, bestDist
end

local function PointName(point)
    if point.isObject then return point.name or L[Town.BY_KEY[point.key].label] end
    return point.name or L[Town.BY_KEY[point.key].label]
end

function Town:PointArrowAt(point)
    if not point then return false end
    return QM:SetWaypoint(0, 0, point.x, point.y, point.mapId, PointName(point), true)
end

-- Arrow to the nearest of a kind; says what it found
function Town:GoToNearest(key)
    local c = self.BY_KEY[key]
    if not c then return false end
    local point, dist = self:Nearest(key)
    if not point then
        print(L["MSG_PREFIX"] .. " " .. string.format(L["TOWN_NONE_NEAR"], L[c.label]))
        return false
    end
    self:PointArrowAt(point)
    local distText = QM.FormatDistance and QM:FormatDistance(dist, true) or string.format("%d yd", dist)
    print(L["MSG_PREFIX"] .. " " .. string.format(L["TOWN_NEAREST"], L[c.label], PointName(point), distText))
    return true
end

-- /qm find <kind>, in a few words a player would type
local ALIASES = {
    flight = "flightmaster", fm = "flightmaster", flightmaster = "flightmaster", flug = "flightmaster", taxi = "flightmaster",
    inn = "innkeeper", innkeeper = "innkeeper", gasthaus = "innkeeper", wirt = "innkeeper",
    mail = "mailbox", mailbox = "mailbox", post = "mailbox", briefkasten = "mailbox",
    repair = "repair", rep = "repair", reparatur = "repair",
    trainer = "classtrainer", class = "classtrainer", lehrer = "classtrainer",
    prof = "profession", profession = "profession", beruf = "profession",
    food = "food", drink = "food", essen = "food",
    bank = "banker", banker = "banker",
    ah = "auctioneer", auction = "auctioneer", auktion = "auctioneer",
    stable = "stablemaster", stall = "stablemaster",
    spirit = "spirithealer", geist = "spirithealer",
    dungeon = "dungeon", dungeons = "dungeon", instance = "dungeon", instanz = "dungeon", dg = "dungeon",
    raid = "dungeon", meetingstone = "meetingstone", stone = "meetingstone", stein = "meetingstone",
}

function Town:HandleCommand(arg)
    arg = (arg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local key = ALIASES[arg]
    if key then return self:GoToNearest(key) end
    print(L["MSG_PREFIX"] .. " " .. L["HELP_USAGE"] .. " /qm find flight / inn / mail / repair / trainer / prof / food / bank / ah / stable / spirit / dungeon / stone")
    return false
end

-- ============================================================================
-- World map symbols
-- ============================================================================

local pool, active = {}, {}

-- The picture of a symbol: our drawing in the kind's colour, or the game's icon. Behind our
-- drawing a small dot of the colour: all but covered by it, and all that is seen if the game
-- does not know the picture's file yet (new files need a restart of the game).
function Town:ApplySymbol(pin, c, medalSize)
    -- The medallion: the picture, the ring around it
    local medal = self.MEDALS[c.key]
    local style = QM.SymbolStyle and QM:SymbolStyle() or "medal"
    local picture = medal and style == "medal" and QM.UI and QM.UI.Icon and QM.UI.Icon(medal[1]) or nil
    local crest = picture and (QM.UI.Icon("atlas_crest") or QM.UI.Icon("medal_crest")) or nil
    if picture and crest then
        local tint = medal[2] or {1.0, 0.82, 0.2}
        pin.icon:SetTexture(picture)
        pin.icon:SetVertexColor(1, 1, 1, 1)
        if pin.SetSize and medalSize then pin:SetSize(medalSize, medalSize) end
        if not pin.ring then
            pin.ring = pin:CreateTexture(nil, "BACKGROUND")
            pin.ring:SetAllPoints()
        end
        pin.ring:SetTexture(crest)
        pin.ring:SetVertexColor(tint[1], tint[2], tint[3], 1)
        pin.ring:Show()
        if pin.dot then pin.dot:Hide() end
        return
    end
    if pin.ring then pin.ring:Hide() end
    local sym = self.SYMBOLS[c.key]
    local drawn = style == "drawn"
    local art = sym and drawn and QM.UI and QM.UI.Icon and QM.UI.Icon(sym[1]) or nil
    if art then
        local t = sym[2]
        pin.icon:SetTexture(art)
        pin.icon:SetVertexColor(t[1], t[2], t[3], 1)
        if not pin.dot then
            pin.dot = pin:CreateTexture(nil, "BACKGROUND")
            pin.dot:SetTexture("Interface\\COMMON\\Indicator-Gray")
            pin.dot:SetPoint("CENTER")
        end
        local size = (pin.GetWidth and pin:GetWidth() or 14) * 0.5
        pin.dot:SetSize(size, size)
        pin.dot:SetVertexColor(t[1], t[2], t[3], 1)
        pin.dot:Show()
    else
        -- The game's own look: its tracking icon (the ones of the minimap's "Find ..."
        -- menu), a little larger than before and on a soft dark round plate, so it
        -- stands out on the map and not as a speck
        pin.icon:SetTexture(c.icon)
        pin.icon:SetVertexColor(1, 1, 1, 1)
        if not pin.dot then
            pin.dot = pin:CreateTexture(nil, "BACKGROUND")
            pin.dot:SetTexture("Interface\\COMMON\\Indicator-Gray")
            pin.dot:SetPoint("CENTER")
        end
        local size = (pin.GetWidth and pin:GetWidth() or 14) * 1.25
        pin.dot:SetSize(size, size)
        pin.dot:SetVertexColor(0, 0, 0, 0.5)
        pin.dot:Show()
    end
end

-- One tooltip and one click for the symbols on both maps
-- tooltip: GameTooltip for the mouse, the gamepad map cursor's own otherwise (MapCanvasPins.lua)
local function PinEnter(self, tooltip)
    local point = self.point
    if not point then return end
    if type(tooltip) ~= "table" then tooltip = GameTooltip end
    tooltip:SetOwner(self, "ANCHOR_RIGHT")
    tooltip:AddLine(PointName(point), 1, 1, 1)
    -- Dungeons that share a door
    for i = 2, #(point.names or {}) do tooltip:AddLine(point.names[i], 1, 1, 1) end
    if point.title and point.title ~= "" then tooltip:AddLine("<" .. point.title .. ">", 0.7, 0.7, 0.7) end
    tooltip:AddLine(L[Town.BY_KEY[point.key].label], 1, 0.82, 0)
    for _, skill in ipairs(point.key == "weaponmaster" and WEAPON_MASTERS[point.id] or {}) do
        tooltip:AddLine("  " .. skill, 0.85, 0.85, 0.85)
    end
    tooltip:AddLine("|cFF888888" .. L["PIN_TOOLTIP_CLICK_WAYPOINT"] .. "|r")
    tooltip:Show()
end
local function PinLeave(_, tooltip)
    if type(tooltip) == "table" then tooltip:Hide() else GameTooltip:Hide() end
end
local function PinClick(self, button)
    if button == "LeftButton" and self.point then Town:PointArrowAt(self.point) end
end

local function Pin()
    for _, pin in ipairs(pool) do
        if not pin.inUse then pin.inUse = true return pin end
    end
    local parent = (WorldMapFrame and WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child)
        or WorldMapFrame or UIParent
    local pin = CreateFrame("Button", nil, parent)
    pin.qmTooltipAware = true
    pin:SetSize(14, 14)
    pin:SetFrameStrata("HIGH")
    pin:SetFrameLevel(90)
    pin.icon = pin:CreateTexture(nil, "ARTWORK")
    pin.icon:SetAllPoints()
    pin:SetScript("OnEnter", PinEnter)
    pin:SetScript("OnLeave", PinLeave)
    pin:SetScript("OnClick", PinClick)
    if pin.RegisterForClicks then pin:RegisterForClicks("AnyUp") end
    if QM.Gamepad then QM.Gamepad.Reach(pin, 6) end
    pin.inUse = true
    pool[#pool + 1] = pin
    return pin
end

function Town:ClearPins()
    local pins = QM.HBDPins
    for _, pin in ipairs(active) do
        pin.inUse, pin.point = false, nil
        pin:Hide()
        if pins then pins:RemoveWorldMapIcon("QuestMasterTownsfolk", pin) end
    end
    active = {}
end

-- Draw the symbols for the map being looked at
function Town:UpdateWorldMap(mapId)
    self:ClearPins()
    if not (mapId and self:IsEnabled()) then return 0 end
    local index = self:Build()
    if not index then return 0 end
    local pins = QM.HBDPins
    local scale = (QM.db and QM.db.profile.map and QM.db.profile.map.pinScale) or 1
    local drawn = 0
    for _, c in ipairs(self.CATEGORIES) do
        if self:IsShown(c.key) then
            for _, point in ipairs(index[c.key].byMap[mapId] or {}) do
              if not Filtered(point) then
                local pin = Pin()
                pin.point = point
                self:ApplySymbol(pin, c, 20)
                pin:SetScale(scale)
                if pins then pins:AddWorldMapIconMap("QuestMasterTownsfolk", pin, point.mapId, point.x, point.y, 0) end
                pin:Show()
                active[#active + 1] = pin
                drawn = drawn + 1
              end
            end
        end
    end
    return drawn
end

-- ============================================================================
-- Minimap symbols: the ones close by
-- ============================================================================

-- How far around the player the minimap shows services, in yards (the
-- minimap itself reaches about 150-250 yards, depending on its zoom)
Town.MINIMAP_RANGE = 300

local miniPool, miniActive = {}, {}   -- miniActive: point -> pin

function Town:IsMinimapEnabled()
    local map = QM.db and QM.db.profile and QM.db.profile.map
    return self:IsEnabled() and Settings().minimap ~= false and not (map and map.enableMinimap == false)
end
function Town:SetMinimapEnabled(on)
    Settings().minimap = on and true or false
    self:UpdateMinimap()
end

local function MiniPin()
    for _, pin in ipairs(miniPool) do
        if not pin.inUse then pin.inUse = true return pin end
    end
    local pin = CreateFrame("Button", nil, Minimap or UIParent)
    pin:SetSize(12, 12)
    pin:SetFrameStrata("MEDIUM")
    pin:SetFrameLevel(9)
    pin.icon = pin:CreateTexture(nil, "ARTWORK")
    pin.icon:SetAllPoints()
    pin:SetScript("OnEnter", PinEnter)
    pin:SetScript("OnLeave", PinLeave)
    pin:SetScript("OnClick", PinClick)
    if pin.RegisterForClicks then pin:RegisterForClicks("AnyUp") end
    if QM.Gamepad then QM.Gamepad.Reach(pin, 6) end
    pin.inUse = true
    miniPool[#miniPool + 1] = pin
    return pin
end

local function DropMini(point)
    local pin = miniActive[point]
    if not pin then return end
    miniActive[point] = nil
    pin.inUse, pin.point = false, nil
    pin:Hide()
    if QM.HBDPins then QM.HBDPins:RemoveMinimapIcon("QuestMasterTownsfolk", pin) end
end

function Town:ClearMinimap()
    for point in pairs(miniActive) do DropMini(point) end
    self.lastMiniX, self.lastMiniCount = nil, nil
end

-- Add what came into range, drop what left it: every few seconds, once the
-- player has moved.
-- How far the player must move before the minimap looks again
Town.MINIMAP_MOVE = 25

function Town:UpdateMinimap(force)
    if not self:IsMinimapEnabled() then
        self:ClearMinimap()
        self.lastMiniX = nil
        return 0
    end
    local index = self:Build()
    if not (index and QM.GetDistanceToPoint) then return 0 end
    -- Standing still (or nearly): the same services are close. Every few
    -- seconds this measured the distance to every one in the world.
    local x, y, mapId
    if QM.GetPlayerPosition then x, y, mapId = QM:GetPlayerPosition() end
    if not force and x and self.lastMiniX and mapId == self.lastMiniMap and self.lastMiniCount then
        local moved = QM:GetDistanceToPoint(self.lastMiniX, self.lastMiniY, self.lastMiniMap)
        if moved and moved < self.MINIMAP_MOVE then return self.lastMiniCount end
    end
    self.lastMiniX, self.lastMiniY, self.lastMiniMap = x, y, mapId
    -- Only the map the player stands on: a service in another zone is not
    -- on the minimap, and measuring every one in the world every few seconds
    -- cost time and filled the coordinate cache with thousands of entries
    -- (Where the map is not known, every point is looked at as before.)
    local want = {}
    for _, c in ipairs(self.CATEGORIES) do
        if self:IsShown(c.key) then
            local points = mapId and (index[c.key].byMap[mapId] or {}) or index[c.key].all
            for _, point in ipairs(points) do
                local d = not Filtered(point) and QM:GetDistanceToPoint(point.x, point.y, point.mapId)
                if d and d <= self.MINIMAP_RANGE then want[point] = c end
            end
        end
    end
    for point in pairs(miniActive) do
        if not want[point] then DropMini(point) end
    end
    local scale = ((QM.db and QM.db.profile.map and QM.db.profile.map.pinScale) or 1) * 0.85
    local count = 0
    for point, c in pairs(want) do
        if not miniActive[point] then
            local pin = MiniPin()
            pin.point = point
            self:ApplySymbol(pin, c, 16)
            pin:SetScale(scale)
            -- showing it is the library's: only the pins of the player's zone (QM:PlaceMinimapPin)
            if QM.PlaceMinimapPin then
                QM:PlaceMinimapPin("QuestMasterTownsfolk", pin, point.mapId, point.x, point.y, false)
            elseif QM.HBDPins then
                pin:Hide()
                pin:ClearAllPoints()
                QM.HBDPins:AddMinimapIconMap("QuestMasterTownsfolk", pin, point.mapId, point.x, point.y, false, false)
            end
            miniActive[point] = pin
        end
        count = count + 1
    end
    self.lastMiniCount = count
    return count
end

-- A switch changed: draw the open map and the minimap again
function Town:Refresh()
    if WorldMapFrame and WorldMapFrame:IsShown() and WorldMapFrame.GetMapID then
        self:UpdateWorldMap(WorldMapFrame:GetMapID())
    elseif not self:IsEnabled() then
        self:ClearPins()
    end
    self:UpdateMinimap(true)
end

function QM:InitializeTownsfolk()
    if Town.frame or type(CreateFrame) ~= "function" then return end
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"PLAYER_LEVEL_UP", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA",
            "UNIT_PET", "UNIT_LEVEL", "PET_UI_UPDATE", "PLAYER_EQUIPMENT_CHANGED"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event, unit)
        -- 3.28.0: a weapon in the ranged slot (18)
        if event == "PLAYER_EQUIPMENT_CHANGED" then
            if unit == 18 then Town:RangedChanged() end
            return
        end
        -- 3.27.0: another pet, or the pet a level up: what it eats may have changed
        if event == "UNIT_PET" or event == "UNIT_LEVEL" or event == "PET_UI_UPDATE" then
            if (event == "UNIT_PET" and unit ~= "player") or (event == "UNIT_LEVEL" and unit ~= "pet") then return end
            Town:PetChanged()
            return
        end
        if event == "PLAYER_LEVEL_UP" then
            -- Food changes with the level
            Town:Invalidate()
            Town:ClearMinimap()
        end
        -- the pet that is out at login (or after a loading screen)
        if event == "PLAYER_ENTERING_WORLD" then Town:PetChanged() end
        Town.nextMinimap = 0
        Town.lastMiniX = nil
    end)
    -- The minimap follows the player: look again every few seconds
    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < (Town.nextMinimap or 3) then return end
        elapsed, Town.nextMinimap = 0, 3
        Town:UpdateMinimap()
    end)
    Town.frame = frame
end
