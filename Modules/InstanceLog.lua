--[[
    QuestMaster - the instance counter (2.87.0)
    -------------------------------------------
    The idea from Polestar (fitzforge/polestar, its instance tracker); the code
    is QuestMaster's own.

    The game lets an account into five new instances an hour. QuestMaster notes
    each dungeon or raid entered - for the whole account (db.global.instanceLog),
    as the limit is the account's - and says on the way in how many of the five
    the last hour has used, and when the next one is free. Going back into the
    same instance is not a new one; after "has been reset" it is.

    "Show instances" lists the last hour's entries and the raid lockouts the game
    keeps (GetSavedInstanceInfo).

    Settings > Statistics, card "Instances" (reminders.instanceCount).
    Nothing here has been seen in a game client.
]]

local addonName, QM = ...
local L = QM.L

local I = {}
QM.InstanceLog = I

I.LIMIT = 5
I.WINDOW = 3600           -- seconds
I.KEEP = 50               -- entries kept at most

local function Now() return (time and time()) or 0 end

function I:IsOn()
    local r = QM.db and QM.db.profile and QM.db.profile.reminders
    return not (r and r.instanceCount == false)
end

function I:Log()
    local g = QM.db and QM.db.global
    if not g then self.memory = self.memory or {} return self.memory end
    g.instanceLog = g.instanceLog or {}
    return g.instanceLog
end

-- The entries of the last hour, oldest first
function I:LastHour(now)
    now = now or Now()
    local list = {}
    for _, e in ipairs(self:Log()) do
        if now - (e.at or 0) < self.WINDOW then list[#list + 1] = e end
    end
    return list
end

-- How many of the five are used, and in how many seconds the next one is free (0: now)
function I:Status(now)
    now = now or Now()
    local list = self:LastHour(now)
    local used = #list
    local wait = 0
    if used >= self.LIMIT then wait = math.max(0, self.WINDOW - (now - list[used - self.LIMIT + 1].at)) end
    return used, wait, list
end

-- Inside an instance now? -> name, kind ("party"/"raid") | nil
function I:Inside()
    if not (_G.IsInInstance and _G.GetInstanceInfo) then return nil end
    local inside, kind = _G.IsInInstance()
    if not inside or (kind ~= "party" and kind ~= "raid") then return nil end
    local name = _G.GetInstanceInfo()
    if type(name) ~= "string" or name == "" then return nil end
    return name, kind
end

-- Entered: a new one unless it is the same as the last one entered and not reset since
function I:OnEnter(name, kind, now)
    now = now or Now()
    local log = self:Log()
    local last = log[#log]
    if last and last.name == name and not self.resetSince[name] then return false end
    self.resetSince[name] = nil
    log[#log + 1] = {name = name, kind = kind, at = now}
    while #log > self.KEEP do table.remove(log, 1) end
    if self:IsOn() then self:Say(now) end
    return true
end

function I:Say(now)
    local used, wait = self:Status(now)
    local text = string.format(L["INSTANCE_USED"], used, self.LIMIT)
    if used >= self.LIMIT then
        text = text .. "  |cFFFF6060" .. string.format(L["INSTANCE_NEXT_FREE"], math.ceil(wait / 60)) .. "|r"
    end
    print(L["MSG_PREFIX"] .. " " .. text)
end

I.resetSince = {}

-- The game's "X has been reset." in the system chat: that instance counts again when entered
function I:OnSystemMessage(text)
    local pattern = self.resetPattern
    if not pattern then
        local template = _G.INSTANCE_RESET_SUCCESS
        if type(template) ~= "string" then return false end
        pattern = "^" .. template:gsub("([%(%)%.%-%+%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$"
        self.resetPattern = pattern
    end
    local name = type(text) == "string" and text:match(pattern)
    if not name then return false end
    self.resetSince[name] = true
    return true
end

-- The report: the last hour and the raid lockouts
function I:PrintReport()
    local used, wait, list = self:Status()
    print(string.format(L["INSTANCE_USED"], used, self.LIMIT)
        .. (used >= self.LIMIT and ("  " .. string.format(L["INSTANCE_NEXT_FREE"], math.ceil(wait / 60))) or ""))
    local now = Now()
    for _, e in ipairs(list) do
        print(string.format("  %s  |cFFAAAAAA%s|r", e.name, string.format(L["INSTANCE_AGO"], math.floor((now - e.at) / 60))))
    end
    if _G.GetNumSavedInstances and _G.GetSavedInstanceInfo then
        local n = tonumber((_G.GetNumSavedInstances())) or 0
        print(n > 0 and L["INSTANCE_LOCKOUTS"] or L["INSTANCE_NO_LOCKOUTS"])
        for i = 1, n do
            local name, _, reset = _G.GetSavedInstanceInfo(i)
            if name then
                print(string.format("  %s  |cFFAAAAAA%s|r", name, string.format(L["INSTANCE_RESETS_IN"],
                    math.floor((tonumber(reset) or 0) / 3600))))
            end
        end
    end
end

function I:ShowReport()
    if QM.ShowReport then QM.ShowReport("INSTANCE_TITLE", function() I:PrintReport() end) else self:PrintReport() end
end

function I:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "CHAT_MSG_SYSTEM"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event, text)
        if event == "CHAT_MSG_SYSTEM" then
            pcall(I.OnSystemMessage, I, text)
            return
        end
        local ok, name, kind = pcall(I.Inside, I)
        if ok and name then
            if I.inside ~= name then
                I.inside = name
                pcall(I.OnEnter, I, name, kind)
            end
        elseif ok then
            I.inside = nil
        end
    end)
    self.frame = frame
end

I:Initialize()
