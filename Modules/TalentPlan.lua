--[[
    QuestMaster - the talent plan (2.85.0)
    --------------------------------------
    The idea from Polestar (fitzforge/polestar, its talent marks); the code is
    QuestMaster's own, and so are the plans: QuestMaster carries no builds. A
    plan is the player's own - recorded while spending the points, or pasted
    from someone who shared theirs - one per class, for every character of the
    account.

      record    while it is on, every point spent is added to the plan, in order
      next      the plan's first pick the character does not have yet
      marks     on WoW Forever's talent window (the node trees,
                PlayerSpellsFrame.TalentsFrame): a ring on the next pick and the
                pick's number on the next few
      line      a free point and a next pick: one line in the chat names it
                (every client; the old talent window gets no marks)
      share     "QMTALENTS:1:CLASS:system:key.rank,key.rank,..." to copy, and paste

    Two kinds of tree:
      traits    C_ClassTalents / C_Traits (WoW Forever): key = the node's ID
      tabs      GetTalentInfo(tab, index) (the Classic clients): key = "tab-index"
    Settings > Statistics, card "Talent plan" (profile.talentPlan).
    Nothing here has been seen in a game client.
]]

local addonName, QM = ...
local L = QM.L

local T = {}
QM.TalentPlan = T

T.PREFIX = "QMTALENTS"
T.BADGES = 5            -- numbered marks on the next few picks

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f = pcall(fn, ...)
    if ok then return a, b, c, d, e, f end
    return nil
end

local function ClassToken()
    if not UnitClass then return "WARRIOR" end
    local _, token = UnitClass("player")
    return token or "WARRIOR"
end
T.ClassToken = ClassToken

function T:Settings()
    local p = QM.db and QM.db.profile
    return (p and p.talentPlan) or {}
end

-- ----------------------------------------------------------------------------
-- The plans (per account and class) and the recording (per character)
-- ----------------------------------------------------------------------------

function T:Plans()
    local g = QM.db and QM.db.global
    if not g then self.memory = self.memory or {} return self.memory end
    g.talentPlans = g.talentPlans or {}
    return g.talentPlans
end

function T:Plan(class)
    return self:Plans()[class or ClassToken()]
end

function T:IsRecording()
    local char = QM.db and QM.db.char
    return char and char.talentRecording == true or false
end

-- ----------------------------------------------------------------------------
-- The live tree: {key = rank}, and the system
-- ----------------------------------------------------------------------------

function T:System()
    if C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits and C_Traits.GetNodeInfo then
        local config = Call(C_ClassTalents.GetActiveConfigID)
        if config then return "traits", config end
    end
    if _G.GetNumTalentTabs and _G.GetTalentInfo then return "tabs" end
    return nil
end

local function TraitTree(config)
    local info = C_Traits.GetConfigInfo and Call(C_Traits.GetConfigInfo, config)
    local ids = type(info) == "table" and info.treeIDs
    return type(ids) == "table" and ids[1] or nil
end

-- committed: the ranks bought (a staged pick on the node trees is not yet, for the record);
-- else the ranks the window shows, staged ones included (for what is next)
function T:Ranks(committed)
    local system, config = self:System()
    local ranks, names = {}, {}
    if system == "traits" then
        local tree = TraitTree(config)
        local nodes = tree and C_Traits.GetTreeNodes and Call(C_Traits.GetTreeNodes, tree)
        for _, id in ipairs(type(nodes) == "table" and nodes or {}) do
            local info = Call(C_Traits.GetNodeInfo, config, id)
            if type(info) == "table" and info.ID and info.ID ~= 0 then
                local rank = committed and (info.activeRank or 0) or (info.currentRank or info.activeRank or 0)
                ranks[tostring(id)] = rank
            end
        end
    elseif system == "tabs" then
        local tabs = Call(_G.GetNumTalentTabs) or 0
        for tab = 1, tabs do
            local count = (_G.GetNumTalents and Call(_G.GetNumTalents, tab)) or 0
            for index = 1, count do
                local name, _, _, _, rank = Call(_G.GetTalentInfo, tab, index)
                if name then
                    local key = tab .. "-" .. index
                    ranks[key] = tonumber(rank) or 0
                    names[key] = name
                end
            end
        end
    end
    return ranks, system, names
end

-- A pick's name, in the client's language
function T:PickName(key)
    local system, config = self:System()
    if system == "tabs" then
        local tab, index = tostring(key):match("^(%d+)%-(%d+)$")
        local name = tab and Call(_G.GetTalentInfo, tonumber(tab), tonumber(index))
        return name
    elseif system == "traits" then
        local info = Call(C_Traits.GetNodeInfo, config, tonumber(key))
        local entry = type(info) == "table" and ((info.activeEntry and info.activeEntry.entryID) or (info.entryIDs and info.entryIDs[1]))
        local e = entry and C_Traits.GetEntryInfo and Call(C_Traits.GetEntryInfo, config, entry)
        local d = type(e) == "table" and e.definitionID and C_Traits.GetDefinitionInfo and Call(C_Traits.GetDefinitionInfo, e.definitionID)
        if type(d) ~= "table" then return nil end
        if d.overrideName and d.overrideName ~= "" then return d.overrideName end
        local spell = d.spellID
        if spell and C_Spell and C_Spell.GetSpellName then return Call(C_Spell.GetSpellName, spell) end
        if spell and _G.GetSpellInfo then return Call(_G.GetSpellInfo, spell) end
    end
    return nil
end

-- ----------------------------------------------------------------------------
-- Recording
-- ----------------------------------------------------------------------------

-- Start: the points spent from now on are added - to this class's plan where it has one for
-- the same kind of tree (a plan is only ever emptied by "Clear"), else to a new one
function T:StartRecording()
    local char = QM.db and QM.db.char
    if not char then return false end
    local ranks, system = self:Ranks(true)
    if not system then return false end
    local plan = self:Plan()
    if not (plan and plan.system == system and type(plan.picks) == "table") then
        plan = {system = system, picks = {}}
        self:Plans()[ClassToken()] = plan
    end
    plan.base = ranks
    char.talentRecording = true
    self.before = ranks
    return true
end

function T:StopRecording()
    local char = QM.db and QM.db.char
    if char then char.talentRecording = nil end
    self.before = nil
end

-- A change: what went up is added, in order
function T:Record()
    if not self:IsRecording() then return 0 end
    local plan = self:Plan()
    local now, system = self:Ranks(true)
    if not (plan and system == plan.system) then return 0 end
    local before = self.before or plan.base or {}
    local keys = {}
    for key in pairs(now) do keys[#keys + 1] = key end
    table.sort(keys)
    local added = 0
    for _, key in ipairs(keys) do
        for rank = (before[key] or 0) + 1, now[key] do
            plan.picks[#plan.picks + 1] = {key = key, rank = rank}
            added = added + 1
        end
    end
    self.before = now
    return added
end

-- ----------------------------------------------------------------------------
-- What is next
-- ----------------------------------------------------------------------------

-- The plan's picks the character has not got yet: {index, key, rank}, in order
function T:Upcoming(limit)
    local plan = self:Plan()
    local list = {}
    if not (plan and plan.picks) then return list end
    local ranks, system = self:Ranks(false)
    if system ~= plan.system then return list end
    for index, pick in ipairs(plan.picks) do
        if (ranks[pick.key] or 0) < pick.rank then
            list[#list + 1] = {index = index, key = pick.key, rank = pick.rank}
            if limit and #list >= limit then break end
        end
    end
    return list
end

function T:Next()
    return self:Upcoming(1)[1]
end

-- Free points: the game's count, where it says it
function T:FreePoints()
    local system, config = self:System()
    if system == "traits" and C_Traits.GetTreeCurrencyInfo then
        local tree = TraitTree(config)
        local list = tree and Call(C_Traits.GetTreeCurrencyInfo, config, tree, false)
        local free = 0
        for _, c in ipairs(type(list) == "table" and list or {}) do
            if type(c) == "table" and type(c.quantity) == "number" then free = free + c.quantity end
        end
        return free
    end
    if _G.UnitCharacterPoints then return tonumber((Call(_G.UnitCharacterPoints, "player"))) or 0 end
    if _G.GetUnspentTalentPoints then return tonumber((Call(_G.GetUnspentTalentPoints))) or 0 end
    return 0
end

-- A free point and a next pick: one line (once per pick)
function T:SayNext()
    if self:Settings().line == false or self:IsRecording() then return false end
    if self:FreePoints() <= 0 then return false end
    local nextPick = self:Next()
    if not nextPick then return false end
    local said = nextPick.key .. "." .. nextPick.rank
    if self.lastSaid == said then return false end
    self.lastSaid = said
    print(L["MSG_PREFIX"] .. " " .. string.format(L["TALENT_NEXT_LINE"], self:PickName(nextPick.key) or ("#" .. nextPick.key),
        nextPick.rank, nextPick.index))
    return true
end

-- ----------------------------------------------------------------------------
-- Sharing
-- ----------------------------------------------------------------------------

function T:Export(class)
    class = class or ClassToken()
    local plan = self:Plan(class)
    if not (plan and plan.picks and #plan.picks > 0) then return nil end
    local parts = {}
    for _, pick in ipairs(plan.picks) do parts[#parts + 1] = pick.key .. "." .. pick.rank end
    return string.format("%s:1:%s:%s:%s", self.PREFIX, class, plan.system, table.concat(parts, ","))
end

-- -> plan, class | nil, reason
function T.Parse(text)
    text = tostring(text or ""):gsub("%s+", "")
    local prefix, version, class, system, body = text:match("^(%u+):(%d+):(%u+):(%a+):(.+)$")
    if prefix ~= T.PREFIX then return nil, "format" end
    if version ~= "1" then return nil, "version" end
    if system ~= "traits" and system ~= "tabs" then return nil, "system" end
    local picks = {}
    for item in body:gmatch("[^,]+") do
        local key, rank = item:match("^([%d%-]+)%.(%d+)$")
        if not key then return nil, "pick" end
        if system == "traits" and not key:match("^%d+$") then return nil, "pick" end
        if system == "tabs" and not key:match("^%d+%-%d+$") then return nil, "pick" end
        picks[#picks + 1] = {key = key, rank = tonumber(rank)}
    end
    if #picks == 0 then return nil, "empty" end
    return {system = system, picks = picks}, class
end

-- Paste: only a plan for this character's class (another class's trees are other trees)
function T:Import(text)
    local plan, class = T.Parse(text)
    if not plan then return false, class end
    if class ~= ClassToken() then return false, "class" end
    self:Plans()[class] = plan
    self.lastSaid = nil
    self:Refresh()
    return true, #plan.picks
end

function T:Clear()
    self:Plans()[ClassToken()] = nil
    self:StopRecording()
    self:Refresh()
end

-- ----------------------------------------------------------------------------
-- The marks on WoW Forever's talent window
-- ----------------------------------------------------------------------------

T.marks = setmetatable({}, {__mode = "k"})

local function TalentsFrame()
    local p = _G.PlayerSpellsFrame
    return p and p.TalentsFrame
end

local function Mark(button)
    local m = T.marks[button]
    if m then return m end
    m = CreateFrame("Frame", nil, button)
    m:SetPoint("TOPLEFT", -4, 4)
    m:SetPoint("BOTTOMRIGHT", 4, -4)
    m:SetFrameLevel((button:GetFrameLevel() or 1) + 5)
    m.ring = m:CreateTexture(nil, "OVERLAY")
    m.ring:SetAllPoints()
    m.ring:SetTexture("Interface\\Buttons\\WHITE8x8")
    m.ring:SetVertexColor(1, 0.82, 0.2, 0.35)
    m.badge = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    m.badge:SetPoint("TOPRIGHT", 2, 2)
    T.marks[button] = m
    return m
end

local function HideMarks()
    for _, m in pairs(T.marks) do m:Hide() end
end

function T:Draw()
    local f = TalentsFrame()
    if not f then return false end
    if self:Settings().marks == false or (_G.InCombatLockdown and _G.InCombatLockdown()) then
        HideMarks()
        return false
    end
    if (f.IsInspecting and f:IsInspecting()) or not (f.IsShown and f:IsShown() and f.EnumerateAllTalentButtons) then
        HideMarks()
        return false
    end
    local upcoming = self:Upcoming(self.BADGES)
    local order = {}
    for n, entry in ipairs(upcoming) do
        if not order[entry.key] then order[entry.key] = {n = n, index = entry.index} end
    end
    local seen = {}
    for button in f:EnumerateAllTalentButtons() do
        local id = button.GetNodeID and button:GetNodeID()
        local o = id and order[tostring(id)]
        if o then
            local m = Mark(button)
            seen[m] = true
            m.ring:SetShown(o.n == 1)
            m.badge:SetText(tostring(o.index))
            m:Show()
        end
    end
    for _, m in pairs(self.marks) do if not seen[m] then m:Hide() end end
    return true
end

function T:Refresh()
    if self.queued or not (C_Timer and C_Timer.After) then
        if not self.queued then pcall(self.Draw, self) end
        return
    end
    self.queued = true
    C_Timer.After(0, function()
        T.queued = false
        pcall(T.Draw, T)
    end)
end

function T:Attach()
    local f = TalentsFrame()
    if self.attached or not f then return self.attached or false end
    self.attached = true
    if f.HookScript then f:HookScript("OnShow", function() T:Refresh() end) end
    if _G.EventRegistry and _G.EventRegistry.RegisterCallback then
        pcall(_G.EventRegistry.RegisterCallback, _G.EventRegistry, "TalentFrameBase.ButtonsUpdated", function() T:Refresh() end, T)
    end
    self:Refresh()
    return true
end

-- ----------------------------------------------------------------------------
-- Start
-- ----------------------------------------------------------------------------

function T:OnEvent(event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == "Blizzard_PlayerSpells" then self:Attach() end
        return
    end
    if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
        self:Attach()
        if self:IsRecording() and not self.before then self.before = self:Ranks(true) end
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then self:Refresh() return end
    -- a talent changed, or a level brought a point
    if self:IsRecording() then self:Record() end
    self:Refresh()
    self:SayNext()
end

function T:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED",
            "TRAIT_CONFIG_UPDATED", "TRAIT_NODE_CHANGED", "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED",
            "PLAYER_LEVEL_UP"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event, a) pcall(T.OnEvent, T, event, a) end)
    self.frame = frame
end

T:Initialize()
