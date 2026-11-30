--[[
    QuestMaster Profiles
    --------------------
    Every character uses the shared profile ("Default", AceDB-3.0) unless it
    gets one of its own - so a look chosen on one character was the look of
    all of them (IrishBelle: "I hate having to switch the look every time I
    log into a different character"). Questie offers AceDB's profiles in a
    tab of its own (QuestieOptions.lua, AceDBOptions-3.0); this is the same,
    in a card of Settings > Advanced:

      use a profile          any profile on this account and game version
      own profile            one named after the character, starting as a
                             copy of the settings it has now
      shared profile         back to the one all characters use
      copy settings from     another profile's settings into this one
      delete a profile       never the one in use; characters that used it
                             go back to the shared profile (AceDB would
                             otherwise give them an empty one, all defaults)

    Each asks first, then reloads the interface: many windows keep the
    settings table they were built with, and a reload is what Settings >
    Advanced "Reset all settings" does too. Character data (quest progress,
    notes, route progress, the journal) is per character and stays as it is.
]]

local addonName, QM = ...
local L = QM.L

QM.Profiles = QM.Profiles or {}
local P = QM.Profiles

P.SHARED = "Default"

local function DB() return QM.db end

function P:Current()
    local db = DB()
    return db and db.GetCurrentProfile and db:GetCurrentProfile() or nil
end

-- AceDB's key for this character ("Name - Realm"): the name of its own profile
function P:CharacterName()
    local db = DB()
    return db and db.keys and db.keys.char or nil
end

function P:IsOwn()
    local current = self:Current()
    return current ~= nil and current == self:CharacterName()
end

-- Every profile, sorted; the shared one first
function P:List()
    local db = DB()
    if not (db and db.GetProfiles) then return {} end
    local list = db:GetProfiles({}) or {}
    local seen = {}
    for _, name in ipairs(list) do seen[name] = true end
    if not seen[self.SHARED] then list[#list + 1] = self.SHARED end
    table.sort(list, function(a, b)
        if a == self.SHARED then return b ~= self.SHARED end
        if b == self.SHARED then return false end
        return a < b
    end)
    return list
end

-- Every profile but the one in use
function P:Others()
    local current, list = self:Current(), {}
    for _, name in ipairs(self:List()) do
        if name ~= current then list[#list + 1] = name end
    end
    return list
end

function P:Exists(name)
    for _, other in ipairs(self:List()) do
        if other == name then return true end
    end
    return false
end

-- How many characters use a profile (AceDB's profileKeys)
function P:Users(name)
    local db = DB()
    local keys = db and db.sv and db.sv.profileKeys
    local n = 0
    for _, profile in pairs(type(keys) == "table" and keys or {}) do
        if profile == name then n = n + 1 end
    end
    return n
end

-- The name shown for a profile: the shared one says what it is
function P:Label(name)
    if name == self.SHARED then return L["PROFILE_SHARED"] end
    return tostring(name)
end

-- ============================================================================
-- Actions (each returns true when it changed something)
-- ============================================================================

function P:Use(name)
    if type(name) ~= "string" or name == "" or name == self:Current() then return false end
    DB():SetProfile(name)
    return true
end

-- This character's own profile; a new one starts as a copy of the settings it has now
function P:UseOwn()
    local own, from = self:CharacterName(), self:Current()
    if not own or own == from then return false end
    local existed = self:Exists(own)
    DB():SetProfile(own)
    if not existed and from then DB():CopyProfile(from, true) end
    return true
end

function P:CopyFrom(name)
    if type(name) ~= "string" or name == "" or name == self:Current() or not self:Exists(name) then return false end
    DB():CopyProfile(name, true)
    return true
end

-- Never the one in use; characters that used it go back to the shared profile
function P:Delete(name)
    if type(name) ~= "string" or name == "" or name == self:Current() or name == self.SHARED then return false end
    local db = DB()
    local keys = db.sv and db.sv.profileKeys
    for char, profile in pairs(type(keys) == "table" and keys or {}) do
        if profile == name then keys[char] = self.SHARED end
    end
    db:DeleteProfile(name, true)
    return true
end

function P:Do(kind, name)
    local done = false
    if kind == "use" then done = self:Use(name)
    elseif kind == "shared" then done = self:Use(self.SHARED)
    elseif kind == "own" then done = self:UseOwn()
    elseif kind == "copy" then done = self:CopyFrom(name)
    elseif kind == "delete" then done = self:Delete(name)
    end
    if done then
        -- 2.79.3 (Alex21xx): the settings at once (a copy is made quietly and
        -- told nobody), then the reload asked for by itself - in the same
        -- click as the work before it the game refused it
        if QM.RefreshConfigNow then pcall(QM.RefreshConfigNow, QM) end
        if QM.AskReload then QM:AskReload("PROFILE_RELOAD_ASK") elseif ReloadUI then ReloadUI() end
    end
    return done
end

-- Ask first, then do it and reload
local QUESTIONS = {
    use = "PROFILE_ASK_USE", own = "PROFILE_ASK_OWN", shared = "PROFILE_ASK_SHARED",
    copy = "PROFILE_ASK_COPY", delete = "PROFILE_ASK_DELETE",
}

function P:Ask(kind, name)
    if not QUESTIONS[kind] then return false end
    if (kind == "use" or kind == "copy" or kind == "delete") and (type(name) ~= "string" or name == "") then return false end
    local text = string.format(L[QUESTIONS[kind]], self:Label(name or self:CharacterName() or ""), self:Label(self:Current() or ""))
    if not (StaticPopupDialogs and StaticPopup_Show) then return self:Do(kind, name) end
    StaticPopupDialogs["QUESTMASTER_PROFILE"] = {
        text = "%s",
        button1 = L["YES"],
        button2 = L["NO"],
        OnAccept = function(_, data) if data then P:Do(data.kind, data.name) end end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show("QUESTMASTER_PROFILE", text, nil, {kind = kind, name = name})
    return true
end
