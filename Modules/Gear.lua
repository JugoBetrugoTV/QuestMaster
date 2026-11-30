--[[
    QuestMaster Gear help
    ---------------------
    Which items in the bags are better than what is worn, by stat weights.

    An item's worth is the sum of its stats times their weights (GetItemStats:
    strength, agility, stamina, armor, weapon damage per second, ...). An
    item in the bags is an upgrade when it is worth more than what is worn in
    its slot - the weaker of the two rings, trinkets or (when the character
    can dual wield) one-handers; a two-hander against main hand and off hand
    together.

    The weights are QuestMaster's own starting values per class and role (a
    suggestion, for levelling, not taken from anywhere), and each can be
    changed on the hub's page; "Reset" goes back to the suggestion. The role
    comes from the talents (the tree with the most points; the specialization
    on Mists of Pandaria) unless the player picks one.

    Whether the character can wear an item: what the game's own tooltip says
    in red ("Plate", "Requires Level 24", "Classes: Mage"). Only the level
    in red: an upgrade later, said so in the tooltip but not counted now.

    Classic and Forever: crit, hit and spell power are "Equip:" effects there;
    the game hands out only some as numbers, so they may count for nothing.

    Where it shows:
      - a line on item tooltips (bags, quest rewards, links): "Upgrade +23%"
      - a chip on the info bar (the mentor's list, Modules/Mentor.lua):
        "Upgrades in bags: 2" - a click opens the page
      - the hub's page Character > Gear: the upgrades with "Equip" and
        "Ignore", the role, the weights

    Data per character: db.char.gear = {role, weights = {[role] = {[stat] = n}},
    ignored = {[itemId] = true}}. Settings: profile.gear = {tooltip}, and the
    chip's switch profile.reminders.gear.
]]

local addonName, QM = ...
local L = QM.L

QM.Gear = QM.Gear or {}
local G = QM.Gear

-- ============================================================================
-- Stats
-- ============================================================================

-- GetItemStats' keys to ours
G.STAT_KEYS = {
    ITEM_MOD_STRENGTH_SHORT = "STR", ITEM_MOD_AGILITY_SHORT = "AGI", ITEM_MOD_STAMINA_SHORT = "STA",
    ITEM_MOD_INTELLECT_SHORT = "INT", ITEM_MOD_SPIRIT_SHORT = "SPI",
    ITEM_MOD_ATTACK_POWER_SHORT = "AP", ITEM_MOD_MELEE_ATTACK_POWER_SHORT = "AP",
    ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "RAP", ITEM_MOD_FERAL_ATTACK_POWER_SHORT = "FAP",
    ITEM_MOD_SPELL_POWER_SHORT = "SP", ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "SP",
    ITEM_MOD_SPELL_HEALING_DONE_SHORT = "HEAL",
    ITEM_MOD_CRIT_RATING_SHORT = "CRIT", ITEM_MOD_CRIT_MELEE_RATING_SHORT = "CRIT",
    ITEM_MOD_CRIT_RANGED_RATING_SHORT = "CRIT", ITEM_MOD_CRIT_SPELL_RATING_SHORT = "CRIT",
    ITEM_MOD_HIT_RATING_SHORT = "HIT", ITEM_MOD_HIT_MELEE_RATING_SHORT = "HIT",
    ITEM_MOD_HIT_RANGED_RATING_SHORT = "HIT", ITEM_MOD_HIT_SPELL_RATING_SHORT = "HIT",
    ITEM_MOD_HASTE_RATING_SHORT = "HASTE", ITEM_MOD_EXPERTISE_RATING_SHORT = "EXP",
    ITEM_MOD_MASTERY_RATING_SHORT = "MASTERY", ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT = "EXP",
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "DEF", ITEM_MOD_DODGE_RATING_SHORT = "DEF",
    ITEM_MOD_PARRY_RATING_SHORT = "DEF", ITEM_MOD_BLOCK_RATING_SHORT = "DEF",
    ITEM_MOD_MANA_REGENERATION_SHORT = "MP5", ITEM_MOD_POWER_REGEN0_SHORT = "MP5",
    RESISTANCE0_NAME = "ARMOR",
    ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "DPS",
}

-- The weights one can change, in the page's order, with their step
G.STATS = {"STR", "AGI", "STA", "INT", "SPI", "AP", "SP", "CRIT", "HIT", "HASTE", "MASTERY", "EXP", "DEF", "MP5", "ARMOR", "DPS"}
G.STEP = {ARMOR = 0.01, DPS = 0.5}
G.MAX = {ARMOR = 1}

-- Classic and Forever give crit and hit in percent, the later clients in
-- rating points: one percent is worth about this many points
G.PERCENT = 15

-- Starting weights per role. Primary stat 1; weapon damage per second counts
-- for the weapons the role fights with (see G:DpsFactor).
G.TEMPLATES = {
    str    = {STR = 1, AGI = 0.5, STA = 0.4, AP = 0.5, CRIT = 0.7, HIT = 0.8, HASTE = 0.5, MASTERY = 0.4, EXP = 0.7, ARMOR = 0.01, DPS = 3},
    agi    = {AGI = 1, STR = 0.5, STA = 0.4, AP = 0.5, CRIT = 0.7, HIT = 0.8, HASTE = 0.5, MASTERY = 0.4, EXP = 0.7, ARMOR = 0.01, DPS = 3},
    ranged = {AGI = 1, STA = 0.4, INT = 0.2, AP = 0.5, CRIT = 0.7, HIT = 0.8, HASTE = 0.5, MASTERY = 0.4, ARMOR = 0.01, DPS = 3},
    caster = {INT = 0.8, SPI = 0.4, STA = 0.5, SP = 1, CRIT = 0.6, HIT = 0.8, HASTE = 0.6, MASTERY = 0.4, MP5 = 1, ARMOR = 0.005, DPS = 1.5},
    healer = {INT = 1, SPI = 0.6, STA = 0.3, SP = 1, CRIT = 0.5, HASTE = 0.6, MASTERY = 0.5, MP5 = 1.5, ARMOR = 0.005, DPS = 0.5},
    tank   = {STA = 1, STR = 0.5, AGI = 0.5, AP = 0.2, HIT = 0.5, EXP = 0.5, MASTERY = 0.6, DEF = 1, ARMOR = 0.06, DPS = 1.5},
}

-- The roles of each class: {id, template, changes}. The first is the one
-- for a character without talents yet.
G.CLASS_ROLES = {
    WARRIOR     = {{"melee", "str"}, {"tank", "tank"}},
    PALADIN     = {{"melee", "str", {INT = 0.3}}, {"tank", "tank", {INT = 0.2}}, {"healer", "healer"}},
    HUNTER      = {{"ranged", "ranged"}},
    ROGUE       = {{"melee", "agi"}},
    PRIEST      = {{"caster", "caster"}, {"healer", "healer"}},
    SHAMAN      = {{"melee", "str", {AGI = 0.7, INT = 0.3}}, {"caster", "caster"}, {"healer", "healer"}},
    MAGE        = {{"caster", "caster"}},
    WARLOCK     = {{"caster", "caster"}},
    -- feral fights with its paws: the weapon's damage does not count
    DRUID       = {{"caster", "caster"}, {"melee", "agi", {STR = 0.6, DPS = 0}}, {"tank", "tank", {AGI = 0.8, DPS = 0}}, {"healer", "healer"}},
    DEATHKNIGHT = {{"melee", "str"}, {"tank", "tank", {STR = 0.6}}},
    MONK        = {{"melee", "agi"}, {"tank", "tank", {AGI = 0.8}}, {"healer", "healer"}},
}

-- The talent trees (Classic to Wrath) and specializations (Mists) to roles
G.TREE_ROLES = {
    WARRIOR = {"melee", "melee", "tank"}, PALADIN = {"healer", "tank", "melee"},
    HUNTER = {"ranged", "ranged", "ranged"}, ROGUE = {"melee", "melee", "melee"},
    PRIEST = {"healer", "healer", "caster"}, SHAMAN = {"caster", "melee", "healer"},
    MAGE = {"caster", "caster", "caster"}, WARLOCK = {"caster", "caster", "caster"},
    DRUID = {"caster", "melee", "tank", "healer"}, DEATHKNIGHT = {"tank", "melee", "melee"},
    MONK = {"tank", "healer", "melee"},
}
-- Before Mists the druid has three trees: balance, feral, restoration
G.TREE_ROLES_OLD = {DRUID = {"caster", "melee", "healer"}}

-- Equip slots: where an item goes (inventory slot IDs)
G.SLOTS = {
    INVTYPE_HEAD = {1}, INVTYPE_NECK = {2}, INVTYPE_SHOULDER = {3}, INVTYPE_CHEST = {5}, INVTYPE_ROBE = {5},
    INVTYPE_WAIST = {6}, INVTYPE_LEGS = {7}, INVTYPE_FEET = {8}, INVTYPE_WRIST = {9}, INVTYPE_HAND = {10},
    INVTYPE_FINGER = {11, 12}, INVTYPE_TRINKET = {13, 14}, INVTYPE_CLOAK = {15},
    INVTYPE_WEAPON = {16, 17}, INVTYPE_2HWEAPON = {16}, INVTYPE_WEAPONMAINHAND = {16},
    INVTYPE_WEAPONOFFHAND = {17}, INVTYPE_SHIELD = {17}, INVTYPE_HOLDABLE = {17},
    INVTYPE_RANGED = {18}, INVTYPE_RANGEDRIGHT = {18}, INVTYPE_THROWN = {18}, INVTYPE_RELIC = {18},
}
G.SLOT_NAMES = {
    [1] = "HEADSLOT", [2] = "NECKSLOT", [3] = "SHOULDERSLOT", [5] = "CHESTSLOT", [6] = "WAISTSLOT",
    [7] = "LEGSSLOT", [8] = "FEETSLOT", [9] = "WRISTSLOT", [10] = "HANDSSLOT", [11] = "FINGER0SLOT",
    [12] = "FINGER1SLOT", [13] = "TRINKET0SLOT", [14] = "TRINKET1SLOT", [15] = "BACKSLOT",
    [16] = "MAINHANDSLOT", [17] = "SECONDARYHANDSLOT", [18] = "RANGEDSLOT",
}

local RANGED = {INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true}
local WAND = 19                 -- weapon subclass
local DUAL_WIELD = 674          -- the spell
local MIN_GAIN = 0.2            -- worth this much more...
local MIN_RATIO = 1.02          -- ...and 2 percent more, or it is noise

-- ============================================================================
-- Store and settings
-- ============================================================================

function G:Store()
    local char = QM.db and QM.db.char
    if not char then return {weights = {}, ignored = {}} end
    char.gear = char.gear or {}
    char.gear.weights = char.gear.weights or {}
    char.gear.ignored = char.gear.ignored or {}
    return char.gear
end

local function Profile()
    return (QM.db and QM.db.profile and QM.db.profile.gear) or {}
end

function G:TooltipOn() return Profile().tooltip ~= false end

local function ClassToken()
    if not UnitClass then return "WARRIOR" end
    local _, token = UnitClass("player")
    return token or "WARRIOR"
end

local function PlayerLevel() return (UnitLevel and UnitLevel("player")) or 1 end

-- Where ranged weapons go: the ranged slot, or (Mists, no ranged slot) the main hand
local function HasRangedSlot() return not (QM.isMoP or QM.isCata) end

-- ============================================================================
-- Roles and weights
-- ============================================================================

function G:Roles(class)
    return G.CLASS_ROLES[class or ClassToken()] or G.CLASS_ROLES.WARRIOR
end

local function RoleSpec(class, id)
    for _, spec in ipairs(G:Roles(class)) do
        if spec[1] == id then return spec end
    end
    return nil
end

-- Points per talent tree; GetTalentTabInfo has the points third (Classic,
-- TBC) or fifth (Wrath, after an ID, a name and a description)
function G:TalentRole(class)
    class = class or ClassToken()
    local trees = G.TREE_ROLES[class]
    if not trees then return nil end
    -- the specialization only where it is one (Mists); before, the trees
    if QM.isMoP and GetSpecialization then
        local ok, spec = pcall(GetSpecialization)
        if ok and type(spec) == "number" and trees[spec] then return trees[spec] end
    end
    if not GetTalentTabInfo then return nil end
    trees = G.TREE_ROLES_OLD[class] or trees
    local best, bestPoints = nil, 0
    for i = 1, #trees do
        local ok, a, b, c, d, e = pcall(GetTalentTabInfo, i)
        local points = ok and ((type(c) == "number" and c) or (type(e) == "number" and e)) or 0
        if points > bestPoints then best, bestPoints = trees[i], points end
    end
    return best
end

-- The role in use: the player's pick, the talents', or the class's first
function G:Role()
    local class = ClassToken()
    local pick = self:Store().role
    if pick and RoleSpec(class, pick) then return pick, "pick" end
    local talent = self:TalentRole(class)
    if talent and RoleSpec(class, talent) then return talent, "talents" end
    return self:Roles(class)[1][1], "class"
end

function G:SetRole(id)
    self:Store().role = id
    self:Changed(true)
end

-- The next role: auto, then each of the class's
function G:CycleRole()
    local roles = self:Roles()
    local pick = self:Store().role
    if not pick then return self:SetRole(roles[1][1]) end
    for i, spec in ipairs(roles) do
        if spec[1] == pick then
            return self:SetRole(roles[i + 1] and roles[i + 1][1] or nil)
        end
    end
    return self:SetRole(nil)
end

-- The suggestion for a role (a fresh table)
function G:Suggested(role, class)
    class = class or ClassToken()
    local spec = RoleSpec(class, role) or self:Roles(class)[1]
    local w = {}
    for stat, value in pairs(G.TEMPLATES[spec[2]] or {}) do w[stat] = value end
    for stat, value in pairs(spec[3] or {}) do w[stat] = value end
    return w
end

-- The weights in use: the suggestion with the player's changes
function G:Weights(role)
    role = role or self:Role()
    local w = self:Suggested(role)
    for stat, value in pairs(self:Store().weights[role] or {}) do w[stat] = value end
    return w
end

function G:Changes(role)
    role = role or self:Role()
    local n = 0
    for _ in pairs(self:Store().weights[role] or {}) do n = n + 1 end
    return n
end

function G:SetWeight(stat, value, role)
    role = role or self:Role()
    local store = self:Store()
    value = math.max(0, math.min(G.MAX[stat] or 10, tonumber(value) or 0))
    value = math.floor(value * 1000 + 0.5) / 1000
    store.weights[role] = store.weights[role] or {}
    if value == (self:Suggested(role)[stat] or 0) then
        store.weights[role][stat] = nil
        if next(store.weights[role]) == nil then store.weights[role] = nil end
    else
        store.weights[role][stat] = value
    end
    self:Changed(true)
end

function G:Nudge(stat, direction, role)
    local w = self:Weights(role)
    self:SetWeight(stat, (w[stat] or 0) + (G.STEP[stat] or 0.1) * direction, role)
end

function G:ResetWeights(role)
    self:Store().weights[role or self:Role()] = nil
    self:Changed(true)
end

-- ============================================================================
-- An item's worth
-- ============================================================================

local function ItemInfo(item)
    local fn = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    if not fn or not item then return nil end
    local ok, name, link, quality, _, minLevel, _, _, _, equipLoc, icon, _, classId, subclassId = pcall(fn, item)
    if not ok or not name then return nil end
    return {name = name, link = link, quality = quality, minLevel = minLevel or 0, equipLoc = equipLoc or "",
        icon = icon, classId = classId, subclassId = subclassId}
end
G.ItemInfo = ItemInfo

local function ItemStats(link)
    local fn = (C_Item and C_Item.GetItemStats) or _G.GetItemStats
    if not fn or not link then return nil end
    local ok, stats = pcall(fn, link)
    if ok and type(stats) == "table" then return stats end
    return nil
end

local function ItemId(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end
G.ItemId = ItemId

-- How much of the weapon's damage counts for the role
function G:DpsFactor(role, info)
    if not info or info.classId ~= 2 then return 1 end
    local wand = info.subclassId == WAND
    local ranged = RANGED[info.equipLoc] == true
    local base = (RoleSpec(ClassToken(), role) or {})[2]
    if base == "caster" or base == "healer" then return wand and 1 or 0 end
    if wand then return 0 end
    if base == "ranged" then return ranged and 1 or 0.3 end
    return ranged and 0.3 or 1
end

-- The worth of an item: sum of stats times weights
function G:Score(link, weights, role)
    if not link then return 0 end
    role = role or self:Role()
    weights = weights or self:Weights(role)
    local stats = ItemStats(link)
    if not stats then return 0 end
    local info = ItemInfo(link)
    local percent = (QM.isClassicLine or QM.isClassic or QM.isForever) and G.PERCENT or 1
    local base = (RoleSpec(ClassToken(), role) or {})[2]
    local score = 0
    for key, value in pairs(stats) do
        local stat = G.STAT_KEYS[key]
        if stat and type(value) == "number" then
            local w
            if stat == "RAP" then w = (base == "ranged") and (weights.AP or 0) or 0
            elseif stat == "FAP" then w = ClassToken() == "DRUID" and (weights.AP or 0) or 0
            elseif stat == "HEAL" then w = (base == "healer") and (weights.SP or 0) or 0
            else w = weights[stat] or 0 end
            if stat == "CRIT" or stat == "HIT" then w = w * percent end
            if stat == "DPS" then w = w * self:DpsFactor(role, info) end
            score = score + w * value
        end
    end
    return score
end

-- ============================================================================
-- Can the character wear it: what the game's tooltip says in red
-- ============================================================================

local function IsRed(r, g, b)
    return type(r) == "number" and r > 0.95 and (g or 1) < 0.2 and (b or 1) < 0.2
end

-- The tooltip's lines: {text, red} for both sides, the name left out
function G:TooltipLines(bag, slot, link)
    local lines = {}
    if C_TooltipInfo and (C_TooltipInfo.GetBagItem or C_TooltipInfo.GetHyperlink) then
        local ok, data
        if bag and slot and C_TooltipInfo.GetBagItem then ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
        elseif link and C_TooltipInfo.GetHyperlink then ok, data = pcall(C_TooltipInfo.GetHyperlink, link) end
        if ok and type(data) == "table" and type(data.lines) == "table" then
            for i = 2, #data.lines do
                local line = data.lines[i]
                for _, side in ipairs({"left", "right"}) do
                    local text, color = line[side .. "Text"], line[side .. "Color"]
                    if type(text) == "string" and text ~= "" then
                        lines[#lines + 1] = {text = text, red = type(color) == "table" and IsRed(color.r, color.g, color.b)}
                    end
                end
            end
            return lines
        end
    end
    if not CreateFrame then return lines end
    if not self.scanTip then
        self.scanTip = CreateFrame("GameTooltip", "QuestMasterGearScan", nil, "GameTooltipTemplate")
    end
    local tip = self.scanTip
    tip:SetOwner(WorldFrame or UIParent, "ANCHOR_NONE")
    tip:ClearLines()
    if bag and slot and tip.SetBagItem then pcall(tip.SetBagItem, tip, bag, slot)
    elseif link then pcall(tip.SetHyperlink, tip, link) end
    for i = 2, tip:NumLines() or 0 do
        for _, side in ipairs({"Left", "Right"}) do
            local fs = _G["QuestMasterGearScanText" .. side .. i]
            local text = fs and fs:GetText()
            if text and text ~= "" then
                lines[#lines + 1] = {text = text, red = IsRed(fs:GetTextColor())}
            end
        end
    end
    tip:Hide()
    return lines
end

-- "yes", "level" (only the level is missing: needs that level), or false
function G:Wearable(info, bag, slot, link)
    if not info or not G.SLOTS[info.equipLoc] then return false end
    local levelLine = (ITEM_MIN_LEVEL and info.minLevel and info.minLevel > 0)
        and string.format(ITEM_MIN_LEVEL, info.minLevel) or nil
    local onlyLevel = false
    for _, line in ipairs(self:TooltipLines(bag, slot, link)) do
        if line.red then
            if levelLine and line.text == levelLine then onlyLevel = true else return false end
        end
    end
    if onlyLevel or (info.minLevel or 0) > PlayerLevel() then return "level", info.minLevel end
    return "yes"
end

-- ============================================================================
-- What is worn
-- ============================================================================

local function Worn(slot)
    if not GetInventoryItemLink then return nil end
    local ok, link = pcall(GetInventoryItemLink, "player", slot)
    return ok and link or nil
end

function G:CanDualWield()
    if CanDualWield then
        local ok, yes = pcall(CanDualWield)
        if ok then return yes == true or yes == 1 end
    end
    for _, fn in ipairs({"IsPlayerSpell", "IsSpellKnown"}) do
        if type(_G[fn]) == "function" then
            local ok, yes = pcall(_G[fn], DUAL_WIELD)
            if ok and yes then return true end
        end
    end
    return false
end

local function IsTwoHand(info)
    if not info then return false end
    if info.equipLoc == "INVTYPE_2HWEAPON" then return true end
    return not HasRangedSlot() and RANGED[info.equipLoc] == true
end

-- The item against what is worn: {slot, gain, ratio, new, old, oldLink}, or nil
-- when it does not go anywhere or is the item worn there
function G:Compare(link, info, weights, role)
    info = info or ItemInfo(link)
    if not info then return nil end
    local slots = G.SLOTS[info.equipLoc]
    if not slots then return nil end
    role = role or self:Role()
    weights = weights or self:Weights(role)
    if not HasRangedSlot() and RANGED[info.equipLoc] then slots = {16} end
    if info.equipLoc == "INVTYPE_WEAPON" and not self:CanDualWield() then slots = {16} end
    local id = ItemId(link)
    for _, s in ipairs(slots) do
        local worn = Worn(s)
        if id and ItemId(worn) == id then return nil end
        -- worn but not known to the client yet (just logged in): no guess
        if worn and not ItemInfo(worn) then
            self.missing = true
            return nil
        end
    end
    local new = self:Score(link, weights, role)
    local mainLink = Worn(16)
    local mainTwoHand = IsTwoHand(mainLink and ItemInfo(mainLink))
    local best
    for _, s in ipairs(slots) do
        local oldLink = Worn(s)
        local old
        if IsTwoHand(info) then
            old = self:Score(Worn(16), weights, role) + self:Score(Worn(17), weights, role)
        elseif s == 17 and mainTwoHand then
            old = nil   -- an off hand would take the two-hander off: not by itself
        else
            old = self:Score(oldLink, weights, role)
        end
        if old and (not best or old < best.old) then
            best = {slot = s, old = old, oldLink = oldLink}
        end
    end
    if not best then return nil end
    best.new = new
    best.gain = new - best.old
    best.ratio = best.old > 0 and (new / best.old) or nil
    return best
end

function G.IsUpgrade(result)
    if not result or result.gain < MIN_GAIN then return false end
    if result.old <= 0 then return result.new > 0 end
    return result.new >= result.old * MIN_RATIO
end

-- The gain in percent (nil: the slot is empty)
function G.Percent(result)
    if not result or result.old <= 0 then return nil end
    return math.floor((result.new / result.old - 1) * 100 + 0.5)
end

-- ============================================================================
-- The bags
-- ============================================================================

local function Container(name)
    return (C_Container and C_Container[name]) or _G[name]
end

local function BagSlots(bag)
    local fn = Container("GetContainerNumSlots")
    if not fn then return 0 end
    local ok, n = pcall(fn, bag)
    return ok and tonumber(n) or 0
end

local function BagLink(bag, slot)
    local fn = Container("GetContainerItemLink")
    if not fn then return nil end
    local ok, link = pcall(fn, bag, slot)
    return ok and link or nil
end

-- Every upgrade in the bags, the biggest first: {bag, slot, link, info, result, wearable}
function G:Scan()
    local list = {}
    local role = self:Role()
    local weights = self:Weights(role)
    local ignored = self:Store().ignored
    local last = (NUM_BAG_SLOTS or 4)
    self.missing = false
    for bag = 0, last do
        for slot = 1, BagSlots(bag) do
            local link = BagLink(bag, slot)
            local info = link and ItemInfo(link)
            local id = ItemId(link)
            if link and not info then self.missing = true end
            if info and G.SLOTS[info.equipLoc] and not (id and ignored[id]) then
                local result = self:Compare(link, info, weights, role)
                if G.IsUpgrade(result) and self:Wearable(info, bag, slot) == "yes" then
                    list[#list + 1] = {bag = bag, slot = slot, link = link, info = info, result = result, id = id}
                end
            end
        end
    end
    table.sort(list, function(a, b)
        local pa, pb = G.Percent(a.result) or 1e9, G.Percent(b.result) or 1e9
        if pa ~= pb then return pa > pb end
        return a.result.gain > b.result.gain
    end)
    self.upgrades = list
    self.scanned = true
    return list
end

function G:Upgrades()
    if not self.scanned then self:Scan() end
    return self.upgrades or {}
end

function G:Ignore(id)
    if id then self:Store().ignored[id] = true end
    self:Changed(true)
end

function G:IgnoredCount()
    local n = 0
    for _ in pairs(self:Store().ignored) do n = n + 1 end
    return n
end

function G:ClearIgnored()
    self:Store().ignored = {}
    self:Changed(true)
end

-- Put it on (not in combat: the game does not let it)
function G:Equip(entry)
    if not entry or not entry.link then return false end
    if InCombatLockdown and InCombatLockdown() then
        if UIErrorsFrame and UIErrorsFrame.AddMessage then UIErrorsFrame:AddMessage(L["GEAR_IN_COMBAT"], 1, 0.1, 0.1) end
        return false
    end
    local fn = (C_Item and C_Item.EquipItemByName) or _G.EquipItemByName
    if not fn then return false end
    local ok = pcall(fn, entry.link, entry.result and entry.result.slot)
    return ok
end

-- ============================================================================
-- The tooltip line, the chip, the mentor's topic
-- ============================================================================

-- {text, r, g, b} for an item's tooltip, or nil
function G:TooltipLine(link)
    if not self:TooltipOn() or not link then return nil end
    self.lineCache = self.lineCache or {}
    local cached = self.lineCache[link]
    if cached ~= nil then return cached or nil end
    local line = self:MakeTooltipLine(link)
    -- an item the client does not know yet: ask again next time
    if line or ItemInfo(link) then self.lineCache[link] = line or false end
    return line
end

function G:MakeTooltipLine(link)
    local info = ItemInfo(link)
    if not info or not G.SLOTS[info.equipLoc] then return nil end
    local result = self:Compare(link, info)
    if not G.IsUpgrade(result) then return nil end
    local wearable, level = self:Wearable(info, nil, nil, link)
    if not wearable then return nil end
    local pct = G.Percent(result)
    local gain = pct and string.format("+%d%%", pct) or L["GEAR_EMPTY_SLOT"]
    if wearable == "level" then
        return {text = string.format(L["GEAR_TT_LATER"], level or info.minLevel or 0, gain), r = 1, g = 0.82, b = 0.2}
    end
    return {text = string.format(L["GEAR_TT_UPGRADE"], gain), r = 0.33, g = 0.87, b = 0.33}
end

function G:OnTooltip(tooltip)
    if not tooltip or (tooltip.IsForbidden and tooltip:IsForbidden()) or not tooltip.GetItem then return end
    local _, link = tooltip:GetItem()
    if type(link) ~= "string" then return end
    local line = self:TooltipLine(link)
    if not line then return end
    tooltip:AddLine(line.text, line.r, line.g, line.b)
    tooltip:Show()
end

-- The chip for the mentor's list, or nil
function G:Tip()
    local n = #self:Upgrades()
    if n == 0 then return nil end
    return {kind = "gear", count = n}
end

-- The mentor's page topic
function G:Topic()
    local n = #self:Upgrades()
    return {kind = "gear", title = L["GEAR_TITLE"],
        text = n > 0 and string.format(L["GEAR_TOPIC_SOME"], n) or L["GEAR_TOPIC_NONE"],
        attention = n > 0, action = function() if QM.Hub then QM.Hub:Show("gear") end end,
        actionLabel = L["GEAR_OPEN"]}
end

function G:RoleName(id)
    return L["GEAR_ROLE_" .. string.upper(id or "")] or id
end

-- ============================================================================
-- Wiring
-- ============================================================================

-- Something changed: scan again (now when asked, else a moment later)
function G:Changed(now)
    self.scanned = false
    self.lineCache = nil
    if now then self:Scan() end
    if QM.Mentor and QM.Mentor.Changed then
        QM.Mentor:Changed()
    elseif QM.UpdateInfoBar then
        pcall(QM.UpdateInfoBar, QM)
    end
    if QM.Hub and QM.Hub.page == "gear" and QM.Hub.IsShown and QM.Hub:IsShown() then QM.Hub:Refresh() end
end

function G:Later()
    if self.pending then return end
    if not (C_Timer and C_Timer.After) then return self:Changed(true) end
    self.pending = true
    C_Timer.After(0.5, function()
        G.pending = false
        G:Changed(true)
    end)
end

function QM:InitializeGear()
    if G.frame or type(CreateFrame) ~= "function" then return end
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP",
        "GET_ITEM_INFO_RECEIVED", "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED",
        "ACTIVE_TALENT_GROUP_CHANGED", "SKILL_LINES_CHANGED", "PLAYER_ENTERING_WORLD"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event)
        -- the client learnt an item: only of interest while one in the bags was unknown
        if event == "GET_ITEM_INFO_RECEIVED" and not G.missing then return end
        if event == "PLAYER_LEVEL_UP" and C_Timer and C_Timer.After then
            -- the level arrives a moment later in UnitLevel
            C_Timer.After(1, function() G:Later() end)
            return
        end
        G:Later()
    end)
    G.frame = frame
end
