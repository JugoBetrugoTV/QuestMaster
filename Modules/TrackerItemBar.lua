--[[
    QuestMaster - the quest items' own bar (3.12.0)
    -----------------------------------------------
    The quest items you can use (the quest log's special items, and the
    database's for a quest whose item the log does not name) as buttons in a
    small bar of their own above the tracker (below it when the tracker sits
    at the screen's top), instead of a button in each quest's row.

    Why: a usable item is a secure button, and a window holding one is
    protected - in a fight the game refuses to move it or change its size
    (any addon's). With the items out of the tracker the tracker can be sized
    and moved in a fight; the bar itself stays where it was until the fight
    ends (the same rule for it), and takes its new place then.

    The bar is not anchored to the tracker (that would protect the tracker
    again): it is placed by the tracker's position, out of a fight.

    Settings > Tracker "Quest items in their own bar" (tracker.itemBar, on).
    Off: the button in each row as before - the tracker is protected in a
    fight again. Switching needs a reload (the rows' buttons are made once).
]]

local addonName, QM = ...
local L = QM.L

local Bar = {}
QM.ItemBar = Bar

Bar.MAX = 10
Bar.SIZE = 28
Bar.GAP = 3

local function Pass(ok, ...) if not ok then return nil end return ... end
local function Call(fn, ...) if type(fn) ~= "function" then return nil end return Pass(pcall(fn, ...)) end
local function Combat() return InCombatLockdown and InCombatLockdown() end
local function Settings()
    if QM.TrackerSettings then
        local ok, t = pcall(QM.TrackerSettings, QM)
        if ok and type(t) == "table" then return t end
    end
    local p = QM.db and QM.db.profile
    return p and p.tracker or {}
end

-- Wanted: the setting (on unless switched off) - read once per session for the rows (a reload switches)
function Bar:Active()
    if self.chosen == nil then self.chosen = Settings().itemBar ~= false end
    return self.chosen
end

-- The quests in the log with a usable item: {questId, title, link, texture, itemID}
function Bar:Items()
    local QL = QM.QL
    if not (QL and QM.TrackerQuestItem) then return {} end
    if Settings().showItemButtons == false then return {} end
    local list = {}
    local count = Call(QL.GetNumQuestLogEntries) or 0
    for index = 1, count do
        local title, _, _, isHeader, _, isComplete, _, questId = Call(QL.GetQuestLogTitle, index)
        if title and not isHeader then
            questId = questId or (QL.QuestIDAtIndex and Call(QL.QuestIDAtIndex, index))
            local link, texture, itemID = Call(QM.TrackerQuestItem, {logIndex = index, id = questId, isComplete = isComplete == 1})
            if link then
                list[#list + 1] = {questId = questId, title = title, link = link, texture = texture, itemID = itemID}
                if #list >= self.MAX then break end
            end
        end
    end
    return list
end

-- ----------------------------------------------------------------- the frame
local function MakeButton(bar, n)
    local b = CreateFrame("Button", "QuestMasterItemBar" .. n, bar, "SecureActionButtonTemplate")
    b:SetSize(Bar.SIZE, Bar.SIZE)
    b:RegisterForClicks("AnyUp")
    b:SetAttribute("useOnKeyDown", false)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(0, 0, 0, 0.6)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 2, -2)
    b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.mount = b:CreateTexture(nil, "OVERLAY", nil, 1)
    b.mount:SetAllPoints()
    QM.UI.SetArt(b.mount, "guild_slot")
    b.edge = b:CreateTexture(nil, "OVERLAY")
    b.edge:SetAllPoints()
    b.edge:SetColorTexture(1, 1, 1, 0)
    b.lit = b:CreateTexture(nil, "HIGHLIGHT")
    b.lit:SetAllPoints()
    b.lit:SetColorTexture(1, 1, 1, 0.15)
    b.cooldown = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cooldown:SetAllPoints(b.icon)
    b:SetScript("OnEnter", function(s)
        if not (GameTooltip and s.item) then return end
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        if not pcall(GameTooltip.SetHyperlink, GameTooltip, s.item.link) then GameTooltip:AddLine(tostring(s.item.link)) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(string.format(L["ITEMBAR_FOR"], tostring(s.item.title)), 0.95, 0.78, 0.25, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b:Hide()
    return b
end

function Bar:Build()
    if self.frame or not CreateFrame or Combat() then return self.frame end
    local f = CreateFrame("Frame", "QuestMasterItemBar", UIParent)
    f:SetSize(Bar.SIZE, Bar.SIZE)
    f:SetFrameStrata("MEDIUM")
    f.buttons = {}
    f:Hide()
    self.frame = f
    return f
end

-- Its place: above the tracker, at its right edge; below it when there is no room above
function Bar:Place(width)
    local f, tracker = self.frame, QM.TrackerFrame
    if not (f and tracker and tracker.GetRight) then return false end
    local right, top, bottom = tracker:GetRight(), tracker:GetTop(), tracker:GetBottom()
    if not (right and top and bottom) then return false end
    local scale = tracker.GetEffectiveScale and tracker:GetEffectiveScale() or 1
    local parent = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
    f:SetScale(scale / parent)
    local screenTop = (UIParent:GetTop() or 768) * parent / scale
    f:ClearAllPoints()
    if top + Bar.SIZE + 6 <= screenTop then
        f:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", right, top + 4)
    else
        f:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", right, bottom - 4)
    end
    return true
end

-- Out of a fight: the buttons for the items, the place, shown or not
function Bar:Refresh()
    if not self:Active() then
        if self.frame and not Combat() then self.frame:Hide() end
        return false
    end
    if Combat() then self.pending = true return false end
    self.pending = nil
    local f = self:Build()
    if not f then return false end
    local tracker = QM.TrackerFrame
    local items = (tracker and tracker:IsShown()) and self:Items() or {}
    for n, item in ipairs(items) do
        local b = f.buttons[n] or MakeButton(f, n)
        f.buttons[n] = b
        if item.itemID then
            b:SetAttribute("type", "macro")
            b:SetAttribute("macrotext", "/use item:" .. item.itemID)
            b:SetAttribute("item", nil)
        else
            b:SetAttribute("type", "item")
            b:SetAttribute("macrotext", nil)
            b:SetAttribute("item", item.link)
        end
        b.item = item
        b.icon:SetTexture(item.texture)
        b:ClearAllPoints()
        b:SetPoint("RIGHT", f, "RIGHT", -((n - 1) * (Bar.SIZE + Bar.GAP)), 0)
        b:Show()
    end
    for n = #items + 1, #f.buttons do
        f.buttons[n].item = nil
        f.buttons[n]:Hide()
    end
    self:Cooldowns()
    local width = math.max(Bar.SIZE, #items * (Bar.SIZE + Bar.GAP) - Bar.GAP)
    f:SetSize(width, Bar.SIZE)
    self:Place(width)
    if #items > 0 then f:Show() else f:Hide() end
    -- the first quest item: it can be used from here
    if #items > 0 and QM.ShowTip then pcall(QM.ShowTip, QM, "item", f.buttons[1]) end
    return #items > 0
end

-- The cooldowns (not protected: also in a fight)
function Bar:Cooldowns()
    local f = self.frame
    if not f then return end
    local getCD = (C_Container and C_Container.GetItemCooldown) or (C_Item and C_Item.GetItemCooldown) or _G.GetItemCooldown
    for _, b in ipairs(f.buttons) do
        local item = b.item
        if item and item.itemID and getCD then
            local start, duration = Call(getCD, item.itemID)
            if start and duration and duration > 0 then b.cooldown:SetCooldown(start, duration)
            elseif b.cooldown.Clear then b.cooldown:Clear() end
        end
    end
end

-- Many events at once: one refresh a moment later
function Bar:Schedule()
    if self.scheduled then return end
    self.scheduled = true
    if C_Timer and C_Timer.After then
        C_Timer.After(0.2, function() Bar.scheduled = nil; pcall(Bar.Refresh, Bar) end)
    else
        self.scheduled = nil
        pcall(self.Refresh, self)
    end
end

-- The tracker moved, changed its size, came or went
function Bar:Attach(tracker)
    if not tracker or self.attachedTo == tracker then return end
    self.attachedTo = tracker
    if tracker.HookScript then
        for _, script in ipairs({"OnDragStop", "OnSizeChanged", "OnShow", "OnHide"}) do
            tracker:HookScript(script, function() Bar:Schedule() end)
        end
    end
    self:Schedule()
end

function Bar:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local watch = CreateFrame("Frame")
    for _, event in ipairs({"QUEST_LOG_UPDATE", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD"}) do
        pcall(watch.RegisterEvent, watch, event)
    end
    pcall(watch.RegisterEvent, watch, "BAG_UPDATE_COOLDOWN")
    watch:SetScript("OnEvent", function(_, event)
        if event == "BAG_UPDATE_COOLDOWN" then pcall(Bar.Cooldowns, Bar) return end
        if event == "PLAYER_REGEN_ENABLED" and not Bar.pending then return end
        Bar:Schedule()
    end)
end

-- Settings > Tracker: switching asks for a reload (the rows' buttons are made once)
local RELOAD_POPUP = "QUESTMASTER_ITEMBAR_RELOAD"
function Bar:AskReload()
    if type(StaticPopupDialogs) ~= "table" or type(StaticPopup_Show) ~= "function" then return false end
    StaticPopupDialogs[RELOAD_POPUP] = {
        text = L["ITEMBAR_RELOAD"], button1 = L["ITEMBAR_RELOAD_NOW"], button2 = L["ITEMBAR_RELOAD_LATER"] or (CANCEL or "Cancel"),
        OnAccept = function() if ReloadUI then ReloadUI() end end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show(RELOAD_POPUP)
    return true
end

Bar:Initialize()
