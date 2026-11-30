--[[
    QuestMaster Version Check
    -------------------------
    Says when a newer QuestMaster is out. Many reports came from versions a few
    releases old, about things already mended; nothing in the game says that a
    new version exists. As RestedXP and Questie do: copies of QuestMaster tell
    each other their version in addon messages, and a newer one than ours is
    named in the chat once per session.

      - on login, to the guild (once)
      - on joining a group, to the group (and back from those who have a newer
        one, so the one who joined learns it too)

    One message of a few bytes each time, a channel at most once a minute.
    Nothing is sent from a version that is not a plain number (a copy being
    worked on) and nothing is read but the version. Settings > Advanced can
    switch it off; then nothing is sent or shown.
]]

local addonName, QM = ...
local L = QM.L

local VC = {}
QM.VersionCheck = VC

VC.PREFIX = "QuestMasterVer"
VC.SEND_GAP = 60          -- seconds: a channel is told at most this often
VC.LOGIN_DELAY = 20       -- seconds after login before the guild is told

local SendAddonMessage_ = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or _G.SendAddonMessage
local lastSent = {}       -- channel -> time
VC.newest = nil           -- the newest version heard of this session, when newer than ours
VC.told = false           -- the chat line was shown

local function Enabled()
    local p = QM.db and QM.db.profile
    return not (p and p.versionCheck == false)
end

-- "2.11.0" -> {2, 11, 0}; nil for anything else ("@project-version@", "2.11.0-beta")
function VC.Parse(text)
    if type(text) ~= "string" or not text:match("^%d+%.%d+%.?%d*$") then return nil end
    local parts = {}
    for n in text:gmatch("%d+") do parts[#parts + 1] = tonumber(n) end
    return parts
end

-- Is a newer than b?
function VC.IsNewer(a, b)
    local pa, pb = VC.Parse(a), VC.Parse(b)
    if not (pa and pb) then return false end
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if x ~= y then return x > y end
    end
    return false
end

local function Now() return GetTime and GetTime() or 0 end

function VC:Send(channel, force)
    if not (Enabled() and channel and SendAddonMessage_) then return false end
    if not VC.Parse(QM.version) then return false end
    local now = Now()
    if not force and lastSent[channel] and now - lastSent[channel] < VC.SEND_GAP then return false end
    lastSent[channel] = now
    return pcall(SendAddonMessage_, VC.PREFIX, "V|" .. QM.version, channel) == true
end

-- The group's channel (PartySync knows the dungeon finder's)
local function GroupChannel()
    if QM.PartyChannel then return QM.PartyChannel() end
    if not (GetNumGroupMembers and GetNumGroupMembers() > 0) then return nil end
    return IsInRaid and IsInRaid() and "RAID" or "PARTY"
end

function VC:Heard(message, channel, sender)
    if not Enabled() or type(message) ~= "string" then return end
    local kind, version = strsplit("|", message, 2)
    if kind ~= "V" or not VC.Parse(version) then return end
    if type(sender) == "string" and UnitName then
        local name = strsplit("-", sender)
        if name == UnitName("player") then return end
    end
    if VC.IsNewer(version, QM.version) then
        if not VC.newest or VC.IsNewer(version, VC.newest) then VC.newest = version end
        if not VC.told then
            VC.told = true
            print(string.format("%s %s", L["MSG_PREFIX"], string.format(L["VERSION_NEWER"], version, tostring(QM.version))))
        end
    elseif VC.IsNewer(QM.version, version) and channel ~= "GUILD" then
        -- theirs is older: in a group, answer, so they hear of ours
        self:Send(channel)
    end
end

function VC:OnEvent(event, ...)
    if event == "CHAT_MSG_ADDON" then
        local prefix, message, channel, sender = ...
        if prefix == VC.PREFIX then self:Heard(message, channel, sender) end
    elseif event == "GROUP_JOINED" then
        local group = GroupChannel()
        if group then self:Send(group) end
    end
end

function VC:Initialize()
    if self.frame then return end
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, VC.PREFIX)
    end
    local frame = CreateFrame("Frame")
    -- an event a client does not know would raise an error
    for _, event in ipairs({"CHAT_MSG_ADDON", "GROUP_JOINED"}) do pcall(frame.RegisterEvent, frame, event) end
    frame:SetScript("OnEvent", function(_, event, ...) VC:OnEvent(event, ...) end)
    self.frame = frame
    -- Started from the addon's OnEnable, at login: the guild a little later
    if C_Timer and C_Timer.After then
        C_Timer.After(VC.LOGIN_DELAY, function()
            if IsInGuild and IsInGuild() then VC:Send("GUILD") end
            local group = GroupChannel()
            if group then VC:Send(group) end
        end)
    end
end

-- What Settings > Advanced shows
function VC:StatusText()
    if not Enabled() then return L["VERSION_CHECK_OFF"] end
    if VC.newest then return string.format(L["VERSION_NEWER"], VC.newest, tostring(QM.version)) end
    return string.format(L["VERSION_CURRENT"], tostring(QM.version))
end
