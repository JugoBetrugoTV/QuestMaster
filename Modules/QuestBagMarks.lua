--[[
    QuestMaster - quest items marked in the bags (2.86.0)
    -----------------------------------------------------
    The idea from Polestar (fitzforge/polestar, its bag marks); the code is
    QuestMaster's own. A small quest sign in the corner of a bag slot whose item
    a quest in the log still needs (QM.QuestItemGuard:NeededItems - the same
    items the sell and delete guard of 2.82.0 knows), so it is not sold or
    thrown away before the hand-in. It goes once the quest is handed in.

    The game's own bags only, two kinds of them:
      newer     each container frame's UpdateItems, post-hooked on the frame
                (ContainerFrameContainer.ContainerFrames, the combined bag)
      older     ContainerFrame_Update, post-hooked; the buttons are
                ContainerFrame<n>Item<i>
    Nothing of the game's is replaced; the mark is a texture of ours on the
    button, kept here by button.

    Settings > Automation, "Mark quest items in the bags" (auto.questItemMarks).
    Nothing here has been seen in a game client.
]]

local addonName, QM = ...

local M = {}
QM.QuestBagMarks = M

M.ICON = "Interface\\GossipFrame\\ActiveQuestIcon"
M.SIZE = 14
M.NEEDED_TTL = 1          -- the needed items are worked out at most once a second
M.marks = setmetatable({}, {__mode = "k"})
M.hooked = setmetatable({}, {__mode = "k"})

function M:IsOn()
    local auto = QM.db and QM.db.profile and QM.db.profile.auto
    return not (auto and auto.questItemMarks == false)
end

function M:Needed()
    local now = GetTime and GetTime() or 0
    if self.cache and now - (self.cacheAt or 0) < self.NEEDED_TTL then return self.cache end
    local guard = QM.QuestItemGuard
    self.cache = (guard and guard.NeededItems) and guard:NeededItems() or {}
    self.cacheAt = now
    return self.cache
end

function M:Forget() self.cache = nil end

local function SlotItemId(bag, slot)
    if C_Container and C_Container.GetContainerItemID then
        local ok, id = pcall(C_Container.GetContainerItemID, bag, slot)
        if ok then return id end
    end
    if _G.GetContainerItemID then
        local ok, id = pcall(_G.GetContainerItemID, bag, slot)
        if ok then return id end
    end
    return nil
end

local function Mark(button)
    local m = M.marks[button]
    local path = QM.UI.Icon("guild_satchel") or M.ICON
    if m then
        if m.qmPath ~= path then m:SetTexture(path); m.qmPath = path end
        return m
    end
    m = button:CreateTexture(nil, "OVERLAY", nil, 7)
    m:SetTexture(path)
    m.qmPath = path
    m:SetSize(M.SIZE, M.SIZE)
    m:SetPoint("TOPRIGHT", button, "TOPRIGHT", 1, 1)
    M.marks[button] = m
    return m
end

-- One button: the mark on or off
function M:Paint(button, bag, slot, needed)
    if not button then return false end
    local id = bag and slot and SlotItemId(bag, slot)
    local on = self:IsOn() and id ~= nil and (needed or self:Needed())[id] ~= nil
    if on then
        Mark(button):Show()
    elseif self.marks[button] then
        self.marks[button]:Hide()
    end
    return on
end

-- The newer bags: a frame's item buttons
function M:PaintFrame(frame)
    if not (frame and frame.EnumerateValidItems) then return 0 end
    local needed, count = self:Needed(), 0
    for _, button in frame:EnumerateValidItems() do
        local bag = button.GetBagID and select(2, pcall(button.GetBagID, button))
        local slot = button.GetID and button:GetID()
        if type(bag) == "number" and self:Paint(button, bag, slot, needed) then count = count + 1 end
    end
    return count
end

-- The older bags: ContainerFrame<n>, its buttons ContainerFrame<n>Item<i>
function M:PaintOldFrame(frame)
    if not (frame and frame.GetName and frame.GetID) then return 0 end
    local name, bag = frame:GetName(), frame:GetID()
    if not name then return 0 end
    local needed, count = self:Needed(), 0
    for i = 1, tonumber(frame.size) or 36 do
        local button = _G[name .. "Item" .. i]
        if not button then break end
        if self:Paint(button, bag, button:GetID(), needed) then count = count + 1 end
    end
    return count
end

local function NewerFrames()
    local out = {}
    local box = _G.ContainerFrameContainer
    for _, f in ipairs(box and box.ContainerFrames or {}) do out[#out + 1] = f end
    if _G.ContainerFrameCombinedBags then out[#out + 1] = _G.ContainerFrameCombinedBags end
    return out
end

function M:Hook()
    if not hooksecurefunc then return false end
    for _, f in ipairs(NewerFrames()) do
        if not self.hooked[f] and type(f.UpdateItems) == "function" then
            self.hooked[f] = true
            hooksecurefunc(f, "UpdateItems", function(frame) pcall(M.PaintFrame, M, frame) end)
        end
    end
    if not self.oldHooked and type(_G.ContainerFrame_Update) == "function" then
        self.oldHooked = true
        hooksecurefunc("ContainerFrame_Update", function(frame) pcall(M.PaintOldFrame, M, frame) end)
    end
    return true
end

-- Every open bag again (a quest taken or handed in, the switch)
function M:Refresh()
    self:Forget()
    for _, f in ipairs(NewerFrames()) do
        if f.IsShown and f:IsShown() then pcall(self.PaintFrame, self, f) end
    end
    for n = 1, (_G.NUM_CONTAINER_FRAMES or 13) do
        local f = _G["ContainerFrame" .. n]
        if f and f.IsShown and f:IsShown() and not f.EnumerateValidItems then pcall(self.PaintOldFrame, self, f) end
    end
end

function M:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    self:Hook()
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"PLAYER_LOGIN", "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "QUEST_ACCEPTED"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_LOGIN" then M:Hook() end
        M:Refresh()
    end)
    self.frame = frame
end

M:Initialize()
