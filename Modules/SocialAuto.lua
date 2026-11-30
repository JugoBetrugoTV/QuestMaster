--[[
    QuestMaster - requests from other players (3.11.0)
    ---------------------------------------------------
    Each switch off by default (Settings > Automation, card "Other players"):

      summon      take a summon - not in a fight
      resurrect   take a resurrection once the corpse delay allows - not while
                  the one who cast it fights (a battle resurrection is yours to
                  time), never on a Hardcore realm
      invites     join a group when a friend or a guild member invites you
      duels       turn duel requests down

    Holding Shift when it comes: the game's own question stays, nothing is done.
    Each says in the chat what it did.

    The idea is Polestar's (github.com/fitzforge/polestar, GPL-3.0); the code
    is QuestMaster's own.
]]

local addonName, QM = ...
local L = QM.L

local Social = {}
QM.SocialAuto = Social

local function Pass(ok, ...) if not ok then return nil end return ... end
local function Call(fn, ...) if type(fn) ~= "function" then return nil end return Pass(pcall(fn, ...)) end
local function G(name) return _G[name] end
local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function Readable(v) if Secret(v) then return nil end return v end

function Social:Settings()
    local p = QM.db and QM.db.profile
    if not p then return {} end
    p.social = p.social or {}
    return p.social
end
local function On(key) return Social:Settings()[key] == true end
local function Fighting() return Call(G("InCombatLockdown")) or Call(G("UnitAffectingCombat"), "player") end
local function Holding() return Call(G("IsShiftKeyDown")) end
local function Say(text) print((L["MSG_PREFIX"] or "QuestMaster:") .. " " .. text) end
local function HidePopup(...)
    local hide = G("StaticPopup_Hide")
    if type(hide) ~= "function" then return end
    for _, which in ipairs({...}) do pcall(hide, which) end
end

-- ----------------------------------------------------------------- who is a friend
local function Short(name)
    name = Readable(name)
    if type(name) ~= "string" then return nil end
    return (name:gsub("%-.*$", ""))
end

function Social:IsFriend(name, guid)
    local FL = G("C_FriendList")
    if FL then
        if guid and FL.IsFriend and Call(FL.IsFriend, guid) then return true end
        if FL.GetNumFriends and FL.GetFriendInfoByIndex then
            for i = 1, (Call(FL.GetNumFriends) or 0) do
                local info = Call(FL.GetFriendInfoByIndex, i)
                if info and Short(info.name) == Short(name) then return true end
            end
        end
    end
    local count = Call(G("GetNumFriends"))
    if type(count) == "number" then
        for i = 1, count do
            if Short(Call(G("GetFriendInfo"), i)) == Short(name) then return true end
        end
    end
    -- Battle.net friends playing this game
    local BN = G("C_BattleNet")
    if guid and BN and BN.GetGameAccountInfoByGUID and Call(BN.GetGameAccountInfoByGUID, guid) then return true end
    return false
end

function Social:IsGuildMate(name, guid)
    if guid and Call(G("IsGuildMember"), guid) then return true end
    if not Call(G("IsInGuild")) then return false end
    local count = Call(G("GetNumGuildMembers"))
    if type(count) ~= "number" then return false end
    for i = 1, count do
        if Short(Call(G("GetGuildRosterInfo"), i)) == Short(name) then return true end
    end
    return false
end

-- ----------------------------------------------------------------- the requests
function Social:OnSummon()
    if not On("summon") or Holding() or Fighting() then return false end
    local SI = G("C_SummonInfo")
    local who = Readable(SI and SI.GetSummonConfirmSummoner and Call(SI.GetSummonConfirmSummoner))
        or Readable(Call(G("GetSummonConfirmSummoner")))
    local area = Readable(SI and SI.GetSummonConfirmAreaName and Call(SI.GetSummonConfirmAreaName))
        or Readable(Call(G("GetSummonConfirmAreaName")))
    local confirm = (SI and SI.ConfirmSummon) or G("ConfirmSummon")
    if type(confirm) ~= "function" then return false end
    if not pcall(confirm) then return false end
    HidePopup("CONFIRM_SUMMON")
    Say(string.format(L["SOCIAL_SUMMONED"], tostring(who or "?"), tostring(area or "?")))
    return true
end

function Social:OnResurrect(caster)
    if not On("resurrect") or Holding() then return false end
    local rules = G("C_GameRules")
    if rules and rules.IsHardcoreActive and Call(rules.IsHardcoreActive) then return false end
    caster = Readable(caster)
    -- a battle resurrection: the one who cast it fights - yours to time
    if caster and Call(G("UnitAffectingCombat"), caster) then return false end
    local delay = tonumber(Call(G("GetCorpseRecoveryDelay"))) or 0
    if delay > 0 then
        -- the corpse delay first: then, if it is still asked
        local token = {}
        self.waiting = token
        if C_Timer and C_Timer.After then
            C_Timer.After(delay + 0.2, function()
                if self.waiting == token then self.waiting = nil; self:Accept(caster) end
            end)
        end
        return true
    end
    return self:Accept(caster)
end

function Social:Accept(caster)
    local accept = G("AcceptResurrect")
    if type(accept) ~= "function" or not pcall(accept) then return false end
    HidePopup("RESURRECT", "RESURRECT_NO_SICKNESS", "RESURRECT_NO_TIMER")
    Say(string.format(L["SOCIAL_RESURRECTED"], tostring(caster or "?")))
    return true
end

-- PARTY_INVITE_REQUEST: name, tank, healer, damage, cross-realm, roles, the inviter's GUID
function Social:OnInvite(name, _, _, _, _, _, guid)
    if not On("invites") or Holding() then return false end
    name, guid = Readable(name), Readable(guid)
    if not name then return false end
    local why = (self:IsFriend(name, guid) and "friend") or (self:IsGuildMate(name, guid) and "guild") or nil
    if not why then return false end
    local accept = G("AcceptGroup")
    if type(accept) ~= "function" or not pcall(accept) then return false end
    HidePopup("PARTY_INVITE", "PARTY_INVITE_XREALM")
    Say(string.format(L[why == "friend" and "SOCIAL_JOINED_FRIEND" or "SOCIAL_JOINED_GUILD"], name))
    return true
end

function Social:OnDuel(name)
    if not On("duels") or Holding() then return false end
    local cancel = G("CancelDuel")
    if type(cancel) ~= "function" or not pcall(cancel) then return false end
    HidePopup("DUEL_REQUESTED")
    Say(string.format(L["SOCIAL_DUEL_DECLINED"], tostring(Readable(name) or "?")))
    return true
end

-- A death or a new life: a resurrection still waiting its corpse delay is dropped
function Social:Drop() self.waiting = nil end

local EVENTS = {
    CONFIRM_SUMMON = function() Social:OnSummon() end,
    RESURRECT_REQUEST = function(caster) Social:OnResurrect(caster) end,
    PARTY_INVITE_REQUEST = function(...) Social:OnInvite(...) end,
    DUEL_REQUESTED = function(name) Social:OnDuel(name) end,
    PLAYER_ALIVE = function() Social:Drop() end,
    PLAYER_UNGHOST = function() Social:Drop() end,
}
Social.EVENTS = EVENTS

function Social:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local frame = CreateFrame("Frame")
    for event in pairs(EVENTS) do pcall(frame.RegisterEvent, frame, event) end
    frame:SetScript("OnEvent", function(_, event, ...)
        local fn = EVENTS[event]
        if fn then pcall(fn, ...) end
    end)
    self.frame = frame
end

Social:Initialize()
