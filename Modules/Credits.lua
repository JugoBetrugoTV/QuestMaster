--[[
    QuestMaster Credits Module
    Displays credits and links in a beautiful separate window
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function AccentCode() return QM.UI and QM.UI.AccentCode and QM.UI.AccentCode() or "|cFFFFD700" end

local CreditsFrame = nil

-- Design constants matching main UI
local DESIGN = QM.UI.Palette()

-- ============================================================================
-- Credits Window Creation
-- ============================================================================

function QM:InitializeCredits()
    if CreditsFrame then return end

    CreditsFrame = CreateFrame("Frame", "QuestMasterCreditsFrame", UIParent, "BackdropTemplate")
    CreditsFrame:SetSize(340, 320)
    CreditsFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 50)
    CreditsFrame:SetFrameStrata("DIALOG")
    CreditsFrame:SetMovable(true)
    CreditsFrame:EnableMouse(true)
    CreditsFrame:RegisterForDrag("LeftButton")
    CreditsFrame:SetClampedToScreen(true)

    -- Premium dark background
    CreditsFrame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
        insets = {left = 1, right = 1, top = 1, bottom = 1}
    })
    CreditsFrame:SetBackdropColor(DESIGN.bgDarkest[1], DESIGN.bgDarkest[2], DESIGN.bgDarkest[3], 0.98)
    CreditsFrame:SetBackdropBorderColor(DESIGN.border[1], DESIGN.border[2], DESIGN.border[3], 0.9)

    -- Drag functionality
    CreditsFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    CreditsFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(self) end end)

    -- Header
    local header = CreateFrame("Frame", nil, CreditsFrame, "BackdropTemplate")
    header:SetHeight(36)
    QM.UI.WindowTrim(CreditsFrame, 12)
    QM.UI.GuildBand(header, 32, 0)
    header:SetPoint("TOPLEFT", CreditsFrame, "TOPLEFT", 4, -4)
    header:SetPoint("TOPRIGHT", CreditsFrame, "TOPRIGHT", -4, -4)
    header:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8"})
    header:SetBackdropColor(DESIGN.bgMedium[1], DESIGN.bgMedium[2], DESIGN.bgMedium[3], 1)

    -- Gold accent line top
    local accentTop = header:CreateTexture(nil, "ARTWORK")
    accentTop:SetHeight(2)
    accentTop:SetPoint("TOPLEFT", header, "TOPLEFT", 0, 0)
    accentTop:SetPoint("TOPRIGHT", header, "TOPRIGHT", 0, 0)
    accentTop:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.6)

    -- Gold accent line bottom
    local accent = header:CreateTexture(nil, "ARTWORK")
    accent:SetHeight(2)
    accent:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 0, 0)
    accent:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, 0)
    accent:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.4)

    -- Header icon
    local hIcon = header:CreateTexture(nil, "ARTWORK")
    hIcon:SetSize(22, 22)
    hIcon:SetPoint("LEFT", 10, 0)
    hIcon:SetTexture(QM.UI.Icon("logo"))

    -- Title
    local title = header:CreateFontString(nil, "OVERLAY")
    title:SetFont(QM:GetFont(), 13, "")
    title:SetPoint("LEFT", hIcon, "RIGHT", 8, 0)
    title:SetText(AccentCode() .. "Quest|r|cFFFFFFFFMaster|r |cFF888888Credits|r")

    -- Close button
    local closeBtn = CreateFrame("Button", nil, header)
    closeBtn:SetSize(20, 20)
    closeBtn:SetPoint("RIGHT", -8, 0)
    closeBtn.line1 = closeBtn:CreateTexture(nil, "ARTWORK")
    closeBtn.line1:SetSize(12, 2)
    closeBtn.line1:SetPoint("CENTER")
    closeBtn.line1:SetColorTexture(DESIGN.textGray[1], DESIGN.textGray[2], DESIGN.textGray[3], 1)
    closeBtn.line1:SetRotation(math.rad(45))
    closeBtn.line2 = closeBtn:CreateTexture(nil, "ARTWORK")
    closeBtn.line2:SetSize(12, 2)
    closeBtn.line2:SetPoint("CENTER")
    closeBtn.line2:SetColorTexture(DESIGN.textGray[1], DESIGN.textGray[2], DESIGN.textGray[3], 1)
    closeBtn.line2:SetRotation(math.rad(-45))
    closeBtn:SetScript("OnClick", function() CreditsFrame:Hide() end)
    closeBtn:SetScript("OnEnter", function(self)
        self.line1:SetColorTexture(0.9, 0.3, 0.3, 1)
        self.line2:SetColorTexture(0.9, 0.3, 0.3, 1)
    end)
    closeBtn:SetScript("OnLeave", function(self)
        self.line1:SetColorTexture(DESIGN.textGray[1], DESIGN.textGray[2], DESIGN.textGray[3], 1)
        self.line2:SetColorTexture(DESIGN.textGray[1], DESIGN.textGray[2], DESIGN.textGray[3], 1)
    end)

    -- Content area
    local content = CreateFrame("Frame", nil, CreditsFrame, "BackdropTemplate")
    content:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 8, -12)
    content:SetPoint("BOTTOMRIGHT", CreditsFrame, "BOTTOMRIGHT", -12, 12)

    local y = 0

    -- Logo/Icon with glow effect
    local iconGlow = content:CreateTexture(nil, "BACKGROUND")
    iconGlow:SetSize(70, 70)
    iconGlow:SetPoint("TOP", 0, y)
    iconGlow:SetTexture("Interface\\Buttons\\WHITE8x8")
    iconGlow:SetVertexColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.08)
    iconGlow:SetBlendMode("ADD")

    local icon = content:CreateTexture(nil, "ARTWORK")
    icon:SetSize(52, 52)
    icon:SetPoint("TOP", 0, y - 9)
    icon:SetTexture(QM.UI.Icon("guild_shield") or QM.UI.Icon("logo"))
    CreditsFrame:HookScript("OnShow", function()
        icon:SetTexture(QM.UI.Icon("guild_shield") or QM.UI.Icon("logo"))
        QM.UI.GuildFlash(content, icon)
    end)
    y = y - 65

    -- Addon name
    local addonTitle = content:CreateFontString(nil, "OVERLAY")
    addonTitle:SetFont(QM:GetFont(), 16, "")
    addonTitle:SetPoint("TOP", 0, y)
    addonTitle:SetText(AccentCode() .. "Quest|r|cFFFFFFFFMaster|r")
    y = y - 20

    -- Version
    local version = content:CreateFontString(nil, "OVERLAY")
    version:SetFont(QM:GetFont(), 10, "")
    version:SetPoint("TOP", 0, y)
    -- Dynamic edition text based on detected game version
    local editionText = "All-in-One Edition"
    if QM.gameVersion == "Forever" then
        editionText = "WoW Forever Edition"
    elseif QM.gameVersion == "Classic" then
        editionText = "Classic Era"
    elseif QM.gameVersion == "TBC" then
        editionText = "TBC Classic Edition"
    elseif QM.gameVersion == "Wrath" then
        editionText = "Wrath Titan Reforged Edition"
    elseif QM.gameVersion == "MoP" then
        editionText = "Mists of Pandaria Edition"
    end
    version:SetText("|cFF666666" .. editionText .. "|r")
    y = y - 28

    -- Divider
    local divider1 = content:CreateTexture(nil, "ARTWORK")
    divider1:SetSize(220, 1)
    divider1:SetPoint("TOP", 0, y)
    divider1:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.3)
    y = y - 18

    -- Created by section
    local createdLabel = content:CreateFontString(nil, "OVERLAY")
    createdLabel:SetFont(QM:GetFont(), 9, "")
    createdLabel:SetPoint("TOP", 0, y)
    createdLabel:SetText("|cFF888888Developed by|r")
    y = y - 18

    local authorName = content:CreateFontString(nil, "OVERLAY")
    authorName:SetFont(QM:GetFont(), 13, "")
    authorName:SetPoint("TOP", 0, y)
    authorName:SetText("|cFF00FF00JugoBetrugoTV|r")
    y = y - 16

    y = y - 12

    -- Divider
    local divider2 = content:CreateTexture(nil, "ARTWORK")
    divider2:SetSize(220, 1)
    divider2:SetPoint("TOP", 0, y)
    divider2:SetColorTexture(DESIGN.border[1], DESIGN.border[2], DESIGN.border[3], 0.5)
    y = y - 18

    -- Social links
    local linksLabel = content:CreateFontString(nil, "OVERLAY")
    linksLabel:SetFont(QM:GetFont(), 9, "")
    linksLabel:SetPoint("TOP", 0, y)
    linksLabel:SetText("|cFF888888Connect|r")
    y = y - 20

    -- Twitch
    local twitchRow = content:CreateFontString(nil, "OVERLAY")
    twitchRow:SetFont(QM:GetFont(), 11, "")
    twitchRow:SetPoint("TOP", 0, y)
    twitchRow:SetText("|cFF9146FFTwitch|r  |cFFDDDDDDtwitch.tv/JugoBetrugoTV|r")
    y = y - 18

    -- Discord
    local discordRow = content:CreateFontString(nil, "OVERLAY")
    discordRow:SetFont(QM:GetFont(), 11, "")
    discordRow:SetPoint("TOP", 0, y)
    discordRow:SetText("|cFF5865F2Discord|r  |cFFDDDDDDdiscord.gg/rv2BsbE|r")
    y = y - 28

    -- Bug reports
    local bugLabel = content:CreateFontString(nil, "OVERLAY")
    bugLabel:SetFont(QM:GetFont(), 9, "")
    bugLabel:SetPoint("TOP", 0, y)
    bugLabel:SetText("|cFFFF8800" .. QM.L["CREDITS_BUGS_VIA"] .. "|r")

    if QM.UI and QM.UI.MakeResizable then
        QM.UI.MakeResizable(CreditsFrame, {key = "credits", minW = 340, minH = 320})
    end
    CreditsFrame:Hide()
    QM.CreditsFrame = CreditsFrame
end

-- ============================================================================
-- Toggle Credits Window
-- ============================================================================

function QM:ToggleCredits()
    if not CreditsFrame then
        self:InitializeCredits()
    end

    if CreditsFrame:IsShown() then
        CreditsFrame:Hide()
    else
        CreditsFrame:Show()
    end
end

function QM:ShowCredits()
    if not CreditsFrame then
        self:InitializeCredits()
    end
    CreditsFrame:Show()
end
