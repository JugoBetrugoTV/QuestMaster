--[[
    QuestMaster Routes - the Route Studio
    -------------------------------------
    The route editor. Since 2.16.0 the only one: the classic editor (four views
    behind a breadcrumb) is gone, and everything it did is here - drafts and
    their settings, routes and theirs, an installed route copied for editing,
    check, test run, publish and export - all of it with buttons, nothing that
    needs a command. What it takes from the in-game guide editors players know:

      Guidelime            steps that finish on a vendor visit, a repair, an
                           item gone from the bags; a quest found by its name
      Alenya's Guides      undo, copy and paste, move, insert - an editing
      Writer               suite, not a form per step; recording while playing
      Journeyman           a step is a kind plus its data, no long texts needed

    Three panes: on the left the route's steps (with a mark on the ones that
    still need something) - or your drafts, or the draft's routes, when there
    is no route yet; in the middle the chosen step as a form in plain words, or
    the settings of the draft or the route; on the right how the step shows in
    the tracker and how it will finish, and what the last check found. Below the
    width where three panes are still readable the right one moves under the
    middle one.

    The form says things the way a player would: money in gold, silver and
    copper; an item by its name, from the cursor, or by its ID; an NPC by its
    name or the current target; a step by picking it from the route;
    conditions as what they mean ("A vendor was visited since this step")
    rather than as field names.

    The window holds no route data: every change is one call into the model
    (Modules\Routes\Editor.lua), which is what the publisher uses too. Before
    each change to the steps the route is kept, so Undo can put it back (up to
    40 changes per route, for this session).
]]

local addonName, QM = ...
-- Throwaway values stay in this file: writing the global "_" taints
local _
local L = QM.L

QM.Routes = QM.Routes or {}
local Routes = QM.Routes
local Schema = Routes.Schema
local Editor = Routes.Editor
local Author = Routes.Author
local Library = Routes.Library
local Preview = Routes.Preview
local Codec = Routes.Codec

local Studio = {}
Routes.Studio = Studio

local UI = QM.OptionsUI
local COLORS = UI and UI.COLORS
local FONT_SIZES = UI and UI.FONT_SIZES

local WINDOW_W, WINDOW_H = 960, 620
local MIN_W, MIN_H = 820, 460
local LEFT_W, RIGHT_W = 262, 238
local THREE_PANES = 880          -- narrower: the right pane under the middle one
local PAD = 12
local UNDO_DEPTH = 40
local WARNING = {1, 0.67, 0}

local Frame = nil
-- page: nil (the step), "draft" or "route" (their settings)
-- stepId: the chosen step (its form is shown); selected: every chosen one (Ctrl, Shift)
local view = {packageId = nil, routeId = nil, stepId = nil, page = nil, selected = {}}
local undoStacks = {}            -- "package/route" -> {snapshot, ...}
local clipboard = nil            -- the copied steps, without their ids
local dragging = nil             -- the step a drag in the list started on
local testRun = nil              -- {packageId, routeId}: the draft a test run plays
local searches = {}              -- field name -> {term =, results =}
local newDraft = {id = "", name = ""}
local newRoute = {id = "", name = ""}
local lastCheck = nil            -- {packageId =, ok =, errors =, warnings =, published =}

local function Settings()
    return (QM.db and QM.db.profile and QM.db.profile.routes) or {}
end

-- ============================================================================
-- The pieces every pane is made of (they were the classic editor's)
-- ============================================================================

-- Cutting at a byte offset splits multi-byte characters in half, which in a
-- translated addon happens to the first route name with an umlaut in it. Back
-- up to a character boundary first (UTF-8 continuation bytes are 0x80-0xBF).
local function Utf8Safe(text, bytes)
    bytes = math.max(0, math.min(bytes, #text))
    while bytes > 0 do
        local byte = text:byte(bytes + 1)
        if not byte or byte < 0x80 or byte > 0xBF then break end
        bytes = bytes - 1
    end
    return text:sub(1, bytes)
end

local function Truncate(text, limit)
    text = tostring(text or "")
    if #text <= limit then return text end
    return Utf8Safe(text, math.max(1, limit - 1)) .. "…"
end

local function Colour(font, c) if font and c then font:SetTextColor(c[1], c[2], c[3]) end end

-- A flat button sized to its row
local function SmallButton(parent, width, label, onClick, tooltip, danger)
    local button = CreateFrame("Button", nil, parent, "BackdropTemplate")
    button:SetSize(width, 20)
    button:HookScript("OnEnter", function() QM.UI.ClassicGleam(button) end)
    button.plate = QM.UI.NineSlice(button, QM.UI.ArtRef(danger and "classic_button" or "classic_tool"), 7, nil, nil, "BACKGROUND", 2)
    button:SetBackdrop(QM:GetBackdrop("card"))
    button:SetBackdropColor(COLORS.bgLight[1], COLORS.bgLight[2], COLORS.bgLight[3], 1)
    button:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
    button.text = button:CreateFontString(nil, "OVERLAY")
    button.text:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
    button.text:SetPoint("CENTER")
    button.text:SetText(label)
    Colour(button.text, danger and COLORS.error or COLORS.textWhite)
    button:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 1)
        if tooltip and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(tooltip, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    button:SetScript("OnLeave", function(self)
        self:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        if GameTooltip then GameTooltip:Hide() end
    end)
    button:SetScript("OnClick", onClick)
    return button
end

-- A labelled text field. `onCommit` receives the text; returning a string
-- means "rejected, and here is why", which is shown beside the field. Nothing
-- is committed when the text did not change: a click in and out of a field
-- must not cost an undo step.
local function Field(parent, y, width, label, value, onCommit, tooltip)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetPoint("TOPLEFT", 0, y)
    holder:SetPoint("TOPRIGHT", 0, y)
    holder:SetHeight(38)

    local labelText = holder:CreateFontString(nil, "OVERLAY")
    labelText:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    labelText:SetPoint("TOPLEFT", 2, -2)
    labelText:SetText(label)
    Colour(labelText, COLORS.textGray)

    local original = value ~= nil and tostring(value) or ""
    local box = QM.UI.InputBox(holder)
    box:SetSize(width or 160, 20)
    box:SetPoint("TOPLEFT", 6, -16)
    box:SetAutoFocus(false)
    box:SetMaxLetters(Schema.LIMITS.maxTextLength)
    box:SetText(original)

    local problem = holder:CreateFontString(nil, "OVERLAY")
    problem:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
    problem:SetPoint("LEFT", box, "RIGHT", 8, 0)
    problem:SetPoint("RIGHT", holder, "RIGHT", -4, 0)
    problem:SetJustifyH("LEFT")
    problem:SetWordWrap(false)
    Colour(problem, COLORS.error)

    local function Commit(self)
        local text = self:GetText()
        if text ~= original then
            local err = onCommit(text)
            problem:SetText(type(err) == "string" and Truncate(err, 60) or "")
            if type(err) ~= "string" then original = text end
        end
        self:ClearFocus()
    end
    box:SetScript("OnEnterPressed", Commit)
    -- On focus loss too: an author who types a value and clicks the next field has changed it
    box:SetScript("OnEditFocusLost", Commit)
    box:SetScript("OnEscapePressed", function(self)
        self:SetText(original)
        self:ClearFocus()
    end)
    if tooltip then
        box:SetScript("OnEnter", function(self)
            if not GameTooltip then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(tooltip, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        box:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    holder.box = box
    return holder, y - 40
end

-- A row of choices as small buttons: what there is to pick, all in view
local function ChoiceRow(parent, y, label, choices, current, onPick, perRow)
    local labelText = parent:CreateFontString(nil, "OVERLAY")
    labelText:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    labelText:SetPoint("TOPLEFT", 2, y)
    labelText:SetText(label)
    Colour(labelText, COLORS.textGray)
    y = y - 16
    perRow = perRow or 5
    local width = math.floor(((parent:GetWidth() or 300) - 12) / perRow) - 4
    for index, choice in ipairs(choices) do
        local column = (index - 1) % perRow
        local row = math.floor((index - 1) / perRow)
        local button = SmallButton(parent, width, choice.label, function() onPick(choice.value) end, choice.tooltip)
        button:SetPoint("TOPLEFT", 6 + column * (width + 4), y - row * 24)
        if choice.value == current then
            button:SetBackdropColor(COLORS.gold[1] * 0.25, COLORS.gold[2] * 0.25, COLORS.gold[3] * 0.25, 1)
            button:SetBackdropBorderColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 1)
            Colour(button.text, COLORS.gold)
            button:SetScript("OnLeave", function(self)
                self:SetBackdropBorderColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 1)
                if GameTooltip then GameTooltip:Hide() end
            end)
        end
    end
    return y - math.ceil(#choices / perRow) * 24 - 4
end

local function Heading(parent, y, text)
    local font = parent:CreateFontString(nil, "OVERLAY")
    font:SetFont(QM:GetHeaderFont(), FONT_SIZES.title, "")
    font:SetPoint("TOPLEFT", 2, y)
    font:SetText(text)
    Colour(font, COLORS.gold)
    return y - 22
end

local function Note(parent, y, text, colour)
    local font = parent:CreateFontString(nil, "OVERLAY")
    font:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    font:SetPoint("TOPLEFT", 4, y)
    font:SetPoint("TOPRIGHT", -4, y)
    font:SetJustifyH("LEFT")
    font:SetSpacing(2)
    font:SetText(text)
    Colour(font, colour or COLORS.textGray)
    -- Wrapped text does not report its height until it is laid out: an estimate from the width
    local perLine = math.max(20, math.floor((parent:GetWidth() or 300) / 6))
    local lines = math.max(1, math.ceil(#tostring(text) / perLine))
    return y - lines * 13 - 6
end

Studio.Widgets = {SmallButton = SmallButton, Field = Field, ChoiceRow = ChoiceRow, Heading = Heading,
    Note = Note, Truncate = Truncate, Colour = Colour}

-- ============================================================================
-- What the window says, in words
-- ============================================================================

-- The kind's own word (ROUTE_STEP_*), and one line about it
function Studio.KindLabel(kind)
    local def = Schema.STEP_KINDS[kind]
    return def and def.labelKey and L[def.labelKey] or tostring(kind or "?")
end

function Studio.KindDescription(kind)
    return L["STUDIO_KIND_" .. tostring(kind)]
end

function Studio.ConditionLabel(condType)
    return L["STUDIO_COND_" .. tostring(condType)]
end

-- "1g 2s 3c", as the game writes money
function Studio.MoneyText(copper)
    local g, s, c = Editor.MoneyParts(copper)
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
    return table.concat(parts, " ")
end

function Studio.SortedFields(def)
    local names = {}
    for name in pairs(def and def.fields or {}) do names[#names + 1] = name end
    table.sort(names)
    return names
end

function Studio.ItemName(itemId)
    if type(itemId) ~= "number" then return nil end
    local DB = QM.DB
    local item = DB and DB.GetItem and DB:GetItem(itemId)
    if item and item.name then return item.name end
    if GetItemInfo then
        local ok, name = pcall(GetItemInfo, itemId)
        if ok and name then return name end
    end
    return nil
end

function Studio.NpcName(npcId)
    if type(npcId) ~= "number" then return nil end
    local DB = QM.DB
    local npc = DB and DB.GetNPC and DB:GetNPC(npcId)
    return npc and npc.name or nil
end

function Studio.MapName(mapId)
    if type(mapId) ~= "number" or not (C_Map and C_Map.GetMapInfo) then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, mapId)
    return ok and type(info) == "table" and type(info.name) == "string" and info.name or nil
end

-- A step as it is named in a list: its number, its kind, its words
function Studio.StepLine(step, index)
    if not step then return "?" end
    local words = (step.text and step.text ~= "") and step.text or (step.questId and Editor:QuestName(step.questId)) or ""
    return string.format("%s  %s  %s", tostring(index or "?"), Studio.KindLabel(step.kind), Truncate(words, 36))
end

-- Where a step is in the chosen route
local function StepIndex(stepId)
    local route = Editor:GetRoute(view.packageId, view.routeId)
    for i, step in ipairs(route and route.steps or {}) do
        if step.stepId == stepId then return i, step end
    end
    return nil
end

-- A condition as one line: its words and what it is set to
function Studio.ConditionText(cond)
    if type(cond) ~= "table" then return "?" end
    local text = Studio.ConditionLabel(cond.type)
    local def = Schema.CONDITION_TYPES[cond.type]
    local bits = {}
    for _, name in ipairs(Studio.SortedFields(def)) do
        local value = cond[name]
        if value ~= nil then
            if name == "copper" then value = Studio.MoneyText(value)
            elseif name == "itemId" then value = Studio.ItemName(value) or ("#" .. value)
            elseif name == "questId" then value = (Editor:QuestName(value) or "") .. " #" .. value
            elseif name == "stepId" then
                local index = StepIndex(value)
                value = index and (L["ROUTE_STEP"] .. " " .. index) or value
            end
            bits[#bits + 1] = tostring(value)
        end
    end
    if #bits > 0 then text = text .. ": " .. table.concat(bits, ", ") end
    return text
end

-- The conditions of a step that need a newer QuestMaster than some players have
function Studio.NewestNeeded(step)
    local newest
    local function Look(list)
        for _, cond in ipairs(list or {}) do
            local since = Schema.CONDITIONS_SINCE and Schema.CONDITIONS_SINCE[cond.type]
            if since and (not newest or since > newest) then newest = since end
        end
    end
    if step then
        Look(step.requires)
        Look(step.completeWhen)
        for _, branch in ipairs(step.branch or {}) do Look(branch.when) end
    end
    return newest
end

-- The character's own values first: what an author means nearly every time
local CLASS_FILES = {"WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "DEATHKNIGHT", "SHAMAN", "MAGE",
    "WARLOCK", "MONK", "DRUID", "DEMONHUNTER", "EVOKER"}
local RACE_FILES = {"Human", "Dwarf", "NightElf", "Gnome", "Draenei", "Worgen", "Orc", "Scourge", "Tauren",
    "Troll", "BloodElf", "Goblin", "Pandaren", "Dracthyr", "VoidElf", "LightforgedDraenei", "DarkIronDwarf",
    "KulTiran", "Mechagnome", "Nightborne", "HighmountainTauren", "MagharOrc", "ZandalariTroll", "Vulpera"}

function Studio.ValueChoices(condType)
    local out = {}
    if condType == "faction" then
        out[1] = {value = "Alliance", label = FACTION_ALLIANCE or "Alliance"}
        out[2] = {value = "Horde", label = FACTION_HORDE or "Horde"}
    elseif condType == "class" then
        local names = LOCALIZED_CLASS_NAMES_MALE or {}
        for _, file in ipairs(CLASS_FILES) do out[#out + 1] = {value = file, label = names[file] or file} end
    elseif condType == "race" then
        local names = {}
        if C_CreatureInfo and C_CreatureInfo.GetRaceInfo then
            for id = 1, 90 do
                local ok, info = pcall(C_CreatureInfo.GetRaceInfo, id)
                if ok and type(info) == "table" and info.clientFileString then
                    names[info.clientFileString] = info.raceName
                end
            end
        end
        for _, file in ipairs(RACE_FILES) do out[#out + 1] = {value = file, label = names[file] or file} end
    end
    return out
end

-- ============================================================================
-- Changes, kept for Undo
-- ============================================================================

local function RouteKey() return tostring(view.packageId) .. "/" .. tostring(view.routeId) end

-- One change to the route: kept first, so Undo can put it back. `fn` returns what the model
-- returns; false, or nil with a reason, is a refusal, which is said and not kept.
function Studio:Change(fn)
    local snapshot = view.packageId and view.routeId and Editor:Snapshot(view.packageId, view.routeId)
    local result, err = fn()
    if result == false or (result == nil and err) then
        self:SetStatus(type(err) == "table" and tostring(err[1]) or tostring(err or ""), COLORS and COLORS.error)
        self:RedrawSoon()
        return nil, err
    end
    if snapshot then
        local stack = undoStacks[RouteKey()] or {}
        stack[#stack + 1] = snapshot
        if #stack > UNDO_DEPTH then table.remove(stack, 1) end
        undoStacks[RouteKey()] = stack
    end
    -- what the last check found is about the draft before this change
    lastCheck = nil
    self:RedrawSoon()
    return result
end

-- A change to the draft's or the route's settings: not the steps, so nothing for Undo
function Studio:ChangeSettings(fn)
    local ok, err = fn()
    if not ok then
        self:SetStatus(tostring(err or ""), COLORS and COLORS.error)
        return false, err
    end
    lastCheck = nil
    self:RedrawSoon()
    return true
end

function Studio:CanUndo()
    local stack = undoStacks[RouteKey()]
    return stack ~= nil and #stack > 0
end

function Studio:Undo()
    local stack = undoStacks[RouteKey()]
    local snapshot = stack and table.remove(stack)
    if not snapshot then
        self:SetStatus(L["STUDIO_NOTHING_TO_UNDO"])
        return false
    end
    Editor:Restore(view.packageId, view.routeId, snapshot)
    if view.stepId and not Editor:GetStep(view.packageId, view.routeId, view.stepId) then view.stepId = nil end
    lastCheck = nil
    self:SetStatus(L["STUDIO_UNDONE"])
    self:RedrawSoon()
    return true
end

-- Ask before what cannot be undone. Without the game's dialogs (the tests) it just happens.
function Studio:Confirm(message, onYes)
    if not (StaticPopupDialogs and StaticPopup_Show) then onYes() return end
    StaticPopupDialogs.QUESTMASTER_STUDIO_CONFIRM = StaticPopupDialogs.QUESTMASTER_STUDIO_CONFIRM or {
        text = "%s",
        button1 = YES or "Yes",
        button2 = NO or "No",
        OnAccept = function(_, data) if data and data.onYes then data.onYes() end end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    StaticPopup_Show("QUESTMASTER_STUDIO_CONFIRM", message, nil, {onYes = onYes})
end

-- ============================================================================
-- What the buttons do (the window only calls these)
-- ============================================================================

local function StepIndexOf(stepId)
    local _, index = Editor:GetStep(view.packageId, view.routeId, stepId)
    return index
end

function Studio:Select(packageId, routeId, stepId)
    -- nil: keep what is chosen; false: none
    if packageId ~= nil then view.packageId = packageId or nil end
    if routeId ~= nil then view.routeId = routeId or nil end
    view.stepId = stepId
    view.selected = stepId and {[stepId] = true} or {}
    view.page = nil
    local settings = Settings()
    settings.studioPackageId, settings.studioRouteId = view.packageId, view.routeId
    self:RedrawSoon()
end

-- The draft's or the route's settings in the middle; nil: back to the steps
function Studio:ShowPage(page)
    if page == "route" and not view.routeId then page = "draft" end
    view.page = page
    self:RedrawSoon()
end

-- A second click on the same settings button goes back to the steps
function Studio:TogglePage(page)
    if view.page == page then self:ShowPage(nil) else self:ShowPage(page) end
end

function Studio:View() return view end

function Studio:SelectedIndex()
    local _, index = Editor:GetStep(view.packageId, view.routeId, view.stepId)
    return index
end

-- A new step starts where the author stands, when the client says where that is: the
-- common case is one click rather than three fields. A note has no place.
local function StandHere(step)
    if not step or step.kind == "NOTE" then return end
    local caps = Editor:Capabilities()
    if caps and caps.position then
        pcall(Editor.CapturePosition, Editor, view.packageId, view.routeId, step.stepId)
    end
end

function Studio:AddStep(kind)
    local index = self:SelectedIndex()
    local step = self:Change(function()
        local made, err = Editor:AddStep(view.packageId, view.routeId, {kind = kind}, index and index + 1 or nil)
        StandHere(made)
        return made, err
    end)
    if step then view.stepId = step.stepId; view.page = nil end
    return step
end

function Studio:InsertTemplate(key)
    local index = self:SelectedIndex()
    local made = self:Change(function()
        local steps, err = Editor:InsertTemplate(view.packageId, view.routeId, key, index and index + 1 or nil)
        if not steps or #steps == 0 then return nil, err end
        for _, step in ipairs(steps) do StandHere(step) end
        return steps
    end)
    if made and made[1] then view.stepId = made[1].stepId; view.page = nil end
    return made
end

-- ----------------------------------------------------------------------------
-- Several steps at once: Ctrl+click adds or takes one away, Shift+click takes
-- everything between. Copy, Paste, Duplicate, Up, Down, Delete and a drag act
-- on all of them; the form shows the one clicked last.
-- ----------------------------------------------------------------------------

-- The chosen steps' ids, in the route's order
function Studio:SelectedSteps()
    local route = Editor:GetRoute(view.packageId, view.routeId)
    local ids = {}
    for _, step in ipairs(route and route.steps or {}) do
        if view.selected[step.stepId] or step.stepId == view.stepId then ids[#ids + 1] = step.stepId end
    end
    return ids
end

function Studio:IsSelected(stepId)
    return view.selected[stepId] == true or (stepId ~= nil and stepId == view.stepId)
end

-- A click on a step in the list
function Studio:ClickStep(stepId, ctrl, shift)
    if shift and view.stepId and view.stepId ~= stepId then
        local from = StepIndexOf(view.stepId)
        local to = StepIndexOf(stepId)
        local route = Editor:GetRoute(view.packageId, view.routeId)
        if from and to and route then
            view.selected = {}
            for k = math.min(from, to), math.max(from, to) do view.selected[route.steps[k].stepId] = true end
            view.stepId = stepId
            view.page = nil
            self:RedrawSoon()
            return
        end
    end
    if ctrl and view.stepId then
        if self:IsSelected(stepId) then
            -- taken away; the form moves to another chosen one (one always stays)
            local others = {}
            for _, id in ipairs(self:SelectedSteps()) do if id ~= stepId then others[#others + 1] = id end end
            if #others > 0 then
                view.selected[stepId] = nil
                if view.stepId == stepId then view.stepId = others[#others] end
            end
        else
            view.selected[view.stepId] = true
            view.selected[stepId] = true
            view.stepId = stepId
        end
        view.page = nil
        self:RedrawSoon()
        return
    end
    self:Select(nil, nil, stepId)
end

function Studio:CopyStep()
    local ids = self:SelectedSteps()
    if #ids == 0 then return false end
    local copies = {}
    for _, id in ipairs(ids) do copies[#copies + 1] = Editor:CopyStep(view.packageId, view.routeId, id) end
    clipboard = #copies > 0 and copies or nil
    self:SetStatus(clipboard and (#copies > 1 and string.format(L["STUDIO_COPIED_N"], #copies) or L["STUDIO_COPIED"]) or "")
    self:RedrawSoon()
    return clipboard ~= nil
end

function Studio:HasClipboard() return clipboard ~= nil end

-- Pasted after the chosen step (the last chosen one); the pasted ones are chosen then
function Studio:PasteStep()
    if not clipboard then return nil end
    local ids = self:SelectedSteps()
    local after = ids[#ids] and StepIndexOf(ids[#ids])
    local made = {}
    local first = self:Change(function()
        for k, copied in ipairs(clipboard) do
            local step, err = Editor:PasteStep(view.packageId, view.routeId, copied, after and after + k or nil)
            if not step then return made[1], err end
            made[#made + 1] = step
        end
        return made[1]
    end)
    if first then
        view.stepId = made[#made].stepId
        view.selected = {}
        for _, step in ipairs(made) do view.selected[step.stepId] = true end
    end
    return first
end

function Studio:DuplicateStep()
    local ids = self:SelectedSteps()
    if #ids == 0 then return nil end
    if #ids == 1 then
        local step = self:Change(function() return Editor:DuplicateStep(view.packageId, view.routeId, ids[1]) end)
        if step then view.stepId = step.stepId; view.selected = {[step.stepId] = true} end
        return step
    end
    -- several: their copies, in order, right after the last of them
    local saved = clipboard
    clipboard = {}
    for _, id in ipairs(ids) do clipboard[#clipboard + 1] = Editor:CopyStep(view.packageId, view.routeId, id) end
    local first = self:PasteStep()
    clipboard = saved
    return first
end

-- Up or down by one; several chosen move together (a block stops at the top or the bottom)
function Studio:MoveStep(delta)
    local ids = self:SelectedSteps()
    if #ids == 0 then return nil end
    return self:Change(function()
        local route = Editor:GetRoute(view.packageId, view.routeId)
        if not route then return false end
        local chosen = {}
        for _, id in ipairs(ids) do chosen[id] = true end
        local moved = false
        local from, to, by = 1, #route.steps, 1
        if delta > 0 then from, to, by = #route.steps, 1, -1 end
        for k = from, to, by do
            local step = route.steps[k]
            local other = route.steps[k - (delta > 0 and -1 or 1)]
            if chosen[step.stepId] and other and not chosen[other.stepId] then
                Editor:MoveStep(view.packageId, view.routeId, step.stepId, delta > 0 and 1 or -1)
                moved = true
            end
        end
        return moved and StepIndexOf(ids[1]) or false
    end)
end

-- A drag in the list dropped on the row with index `target`
function Studio:DropStep(stepId, target)
    local ids = self:IsSelected(stepId) and self:SelectedSteps() or {stepId}
    local at = self:Change(function()
        local index = Editor:MoveStepsTo(view.packageId, view.routeId, ids, target)
        return index or false
    end)
    if at and not self:IsSelected(stepId) then self:Select(nil, nil, stepId) end
    return at
end

function Studio:DeleteStep()
    local ids = self:SelectedSteps()
    if #ids == 0 then return false end
    local index = StepIndexOf(ids[1])
    local broken = 0
    local ok = self:Change(function()
        local removed = false
        for _, id in ipairs(ids) do
            local done, refs = Editor:RemoveStep(view.packageId, view.routeId, id)
            removed = removed or done
            broken = broken + #(refs or {})
        end
        return removed
    end)
    if ok then
        local route = Editor:GetRoute(view.packageId, view.routeId)
        local nextStep = route and (route.steps[index] or route.steps[index - 1])
        view.stepId = nextStep and nextStep.stepId or nil
        view.selected = view.stepId and {[view.stepId] = true} or {}
        -- what pointed at them is gone too: said, so the cost of the deletion is seen
        if broken > 0 then
            self:SetStatus(string.format(L["STUDIO_REFS_REMOVED"], broken), COLORS and COLORS.error)
        end
    end
    return ok
end

function Studio:SetField(name, value)
    return self:Change(function() return Editor:SetStepField(view.packageId, view.routeId, view.stepId, name, value) end)
end

function Studio:SetConditionField(listName, index, name, value)
    return self:Change(function()
        return Editor:SetConditionField(view.packageId, view.routeId, view.stepId, listName, index, name, value)
    end)
end

function Studio:AddCondition(listName, condType)
    return self:Change(function()
        return Editor:AddCondition(view.packageId, view.routeId, view.stepId, listName, condType)
    end)
end

function Studio:RemoveCondition(listName, index)
    return self:Change(function()
        return Editor:RemoveCondition(view.packageId, view.routeId, view.stepId, listName, index)
    end)
end

function Studio:AddBranch(target)
    return self:Change(function() return Editor:AddBranch(view.packageId, view.routeId, view.stepId, target) end)
end

function Studio:SetBranchTarget(index, target)
    return self:Change(function()
        return Editor:SetBranchTarget(view.packageId, view.routeId, view.stepId, index, target)
    end)
end

function Studio:RemoveBranch(index)
    return self:Change(function() return Editor:RemoveBranch(view.packageId, view.routeId, view.stepId, index) end)
end

-- The NPC in the target, the item on the cursor, the position: into the step
function Studio:FillFromTarget(name)
    local npcId = Editor.TargetNpcId()
    if not npcId then self:SetStatus(L["STUDIO_NO_TARGET"], COLORS and COLORS.error) return false end
    return self:SetField(name or "npcId", npcId)
end

function Studio:FillFromCursor(name)
    local itemId = Editor.CursorItemId()
    if not itemId then self:SetStatus(L["STUDIO_NO_CURSOR"], COLORS and COLORS.error) return false end
    if ClearCursor then ClearCursor() end
    return self:SetField(name or "itemId", itemId)
end

function Studio:CapturePosition()
    return self:Change(function() return Editor:CapturePosition(view.packageId, view.routeId, view.stepId) end)
end

-- The world map is opened only out of a fight and not in the controller mode
-- (the game refuses the map's windows there - QM.Gamepad.CanOpenWindows)
local function MapUsable()
    if InCombatLockdown and InCombatLockdown() then return false end
    if QM.Gamepad and QM.Gamepad.CanOpenWindows and not QM.Gamepad.CanOpenWindows() then return false end
    return QM.OpenWorldMapTo ~= nil
end

-- The step's place on the world map: the arrow pointed there, the map opened on it
function Studio:ShowOnMap()
    local step = Editor:GetStep(view.packageId, view.routeId, view.stepId)
    if not (step and step.map and step.x and step.y) then
        self:SetStatus(L["STUDIO_NO_POSITION"], COLORS and COLORS.error)
        return false
    end
    if not MapUsable() then
        self:SetStatus(L["STUDIO_MAP_UNAVAILABLE"], COLORS and COLORS.error)
        return false
    end
    if QM.SetWaypoint then
        QM:SetWaypoint(nil, nil, step.x, step.y, step.map, (step.text and step.text ~= "") and step.text
            or Studio.KindLabel(step.kind), true)
    end
    QM:OpenWorldMapTo(step.map)
    return true
end

-- Picking the place on the world map: a click on the map sets the step's map, x and y.
-- A see-through layer over the map's canvas takes the one click (right-click,
-- or closing the map, cancels) and is hidden again at once; nothing of the
-- map itself is written - its map and the cursor position are only read.
local picker, pickFor = nil, nil

function Studio:PickOnMap()
    local step = Editor:GetStep(view.packageId, view.routeId, view.stepId)
    local map = _G.WorldMapFrame
    local container = map and map.ScrollContainer
    if not step then return false end
    if not (MapUsable() and container and container.GetNormalizedCursorPosition and map.GetMapID) then
        self:SetStatus(L["STUDIO_MAP_UNAVAILABLE"], COLORS and COLORS.error)
        return false
    end
    if not picker then
        picker = CreateFrame("Button", nil, container)
        picker:SetAllPoints(container)
        picker:SetFrameLevel((container:GetFrameLevel() or 1) + 100)
        picker:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local shade = picker:CreateTexture(nil, "OVERLAY")
        shade:SetAllPoints()
        shade:SetColorTexture(0.2, 0.6, 1, 0.08)
        picker:SetScript("OnClick", function(_, button) Studio:FinishPick(button) end)
        -- the map closed while picking: cancelled, and not shown again with the map
        picker:SetScript("OnHide", function(self)
            if pickFor then pickFor = nil; Studio:SetStatus(L["STUDIO_PICK_CANCELLED"]) end
            self:Hide()
        end)
        picker:Hide()
    end
    pickFor = {packageId = view.packageId, routeId = view.routeId, stepId = view.stepId}
    if not map:IsShown() then QM:OpenWorldMapTo(step.map) end
    picker:Show()
    self:SetStatus(L["STUDIO_PICK_ACTIVE"], COLORS and COLORS.blue)
    return true
end

function Studio:FinishPick(button)
    local target = pickFor
    pickFor = nil
    if picker then picker:Hide() end
    if not target then return false end
    if button ~= "LeftButton" then
        self:SetStatus(L["STUDIO_PICK_CANCELLED"])
        return false
    end
    local map = _G.WorldMapFrame
    local container = map and map.ScrollContainer
    local okPos, x, y = pcall(container.GetNormalizedCursorPosition, container)
    local okMap, mapId = pcall(map.GetMapID, map)
    if not (okPos and okMap and type(x) == "number" and type(y) == "number" and mapId and x >= 0 and x <= 1
            and y >= 0 and y <= 1) then
        self:SetStatus(L["STUDIO_MAP_UNAVAILABLE"], COLORS and COLORS.error)
        return false
    end
    local savedView = {view.packageId, view.routeId, view.stepId}
    view.packageId, view.routeId, view.stepId = target.packageId, target.routeId, target.stepId
    local ok = self:Change(function()
        local set, err = Editor:SetStepField(target.packageId, target.routeId, target.stepId, "map", mapId)
        if not set then return false, err end
        Editor:SetStepField(target.packageId, target.routeId, target.stepId, "x", math.floor(x * 10000 + 0.5) / 100)
        return Editor:SetStepField(target.packageId, target.routeId, target.stepId, "y", math.floor(y * 10000 + 0.5) / 100)
    end)
    if not ok then view.packageId, view.routeId, view.stepId = savedView[1], savedView[2], savedView[3] end
    if ok then self:SetStatus(L["STUDIO_PICKED"], COLORS and COLORS.enabled) end
    return ok
end

function Studio:IsPicking() return pickFor ~= nil end

-- A search by name: kept per field, shown under it
function Studio:Search(field, term)
    local results
    if field == "itemId" then results = Editor:SearchItems(term, 8)
    elseif field == "npcId" then results = Editor:SearchNPCs(term, 8)
    elseif field == "questId" then
        results = {}
        for _, r in ipairs(Editor:SearchQuests(term, 8)) do
            results[#results + 1] = {id = r.id or r.questId, name = r.title or r.name or ""}
        end
    end
    searches[field] = {term = term, results = results or {}}
    self:RedrawSoon()
    return searches[field].results
end

-- ----------------------------------------------------------------------------
-- Drafts and routes
-- ----------------------------------------------------------------------------

function Studio:CreateDraft(id, name)
    local draft, err = Editor:CreateDraft(id, name)
    if not draft then self:SetStatus(err, COLORS and COLORS.error) return nil end
    newDraft.id, newDraft.name = "", ""
    self:Select(id, false, nil)
    return draft
end

function Studio:CreateRoute(id, name)
    local route, err = Editor:CreateRoute(view.packageId, id, name)
    if not route then self:SetStatus(err, COLORS and COLORS.error) return nil end
    newRoute.id, newRoute.name = "", ""
    self:Select(nil, id, nil)
    return route
end

function Studio:SetPackageField(name, value)
    if not view.packageId then return false end
    return self:ChangeSettings(function() return Editor:SetPackageField(view.packageId, name, value) end)
end

function Studio:SetRouteField(name, value)
    if not (view.packageId and view.routeId) then return false end
    return self:ChangeSettings(function() return Editor:SetRouteField(view.packageId, view.routeId, name, value) end)
end

-- A free id beside an existing one: "main.copy", "main.copy2", ...
local function FreeId(base, taken)
    if not taken(base) then return base end
    for n = 2, 99 do
        if not taken(base .. n) then return base .. n end
    end
    return nil
end

function Studio:DuplicateRoute()
    local draft = view.packageId and Editor:GetDraft(view.packageId)
    if not (draft and view.routeId) then return nil end
    local id = FreeId(view.routeId .. ".copy", function(candidate)
        return Editor:GetRoute(view.packageId, candidate) ~= nil
    end)
    local copy, err = Editor:DuplicateRoute(view.packageId, view.routeId, id)
    if not copy then self:SetStatus(tostring(err), COLORS and COLORS.error) return nil end
    self:Select(nil, copy.routeId, nil)
    view.page = "route"
    return copy
end

function Studio:DeleteRoute(routeId)
    routeId = routeId or view.routeId
    local route = routeId and Editor:GetRoute(view.packageId, routeId)
    if not route then return false end
    local packageId = view.packageId
    self:Confirm(string.format(L["STUDIO_DELETE_ROUTE_CONFIRM"], route.name or routeId), function()
        if not Editor:DeleteRoute(packageId, routeId) then return end
        undoStacks[tostring(packageId) .. "/" .. tostring(routeId)] = nil
        if view.routeId == routeId then
            local draft = Editor:GetDraft(packageId)
            local first = draft and draft.routes[1]
            view.routeId, view.stepId = first and first.routeId or nil, nil
            view.page = (not first) and "draft" or nil
        end
        lastCheck = nil
        Studio:SetStatus(string.format(L["STUDIO_DELETED"], route.name or routeId))
        Studio:RedrawSoon()
    end)
    return true
end

function Studio:DeleteDraft(packageId)
    packageId = packageId or view.packageId
    local draft = packageId and Editor:GetDraft(packageId)
    if not draft then return false end
    self:Confirm(string.format(L["STUDIO_DELETE_DRAFT_CONFIRM"], draft.name or packageId), function()
        if not Editor:DeleteDraft(packageId) then return end
        for key in pairs(undoStacks) do
            if key:sub(1, #packageId + 1) == packageId .. "/" then undoStacks[key] = nil end
        end
        if view.packageId == packageId then
            view.packageId, view.routeId, view.stepId, view.page = nil, nil, nil, nil
        end
        lastCheck = nil
        Studio:SetStatus(string.format(L["STUDIO_DELETED"], draft.name or packageId))
        Studio:RedrawSoon()
    end)
    return true
end

-- An installed route (imported, or one that came with the addon) as a draft of your own
function Studio:AdoptInstalled(packageId)
    local newId = FreeId(packageId .. ".edit", function(candidate) return Editor:GetDraft(candidate) ~= nil end)
    local copy, err = Editor:AdoptForEditing(packageId, newId)
    if not copy then self:SetStatus(tostring(err), COLORS and COLORS.error) return nil end
    local first = copy.routes and copy.routes[1]
    self:Select(copy.packageId, first and first.routeId or false, nil)
    self:SetStatus(string.format("%s -> %s", packageId, copy.packageId), COLORS and COLORS.enabled)
    return copy
end

-- ----------------------------------------------------------------------------
-- Record, test run, check, publish, export
-- ----------------------------------------------------------------------------

function Studio:ToggleRecording()
    if not (view.packageId and view.routeId) then return end
    if Author:IsRecording(view.packageId, view.routeId) then Author:StopRecording()
    else Author:StartRecording(view.packageId, view.routeId) end
    self:RedrawSoon()
end

function Studio:RecordHere()
    local step, err = Author:RecordHere()
    if step then
        self:SetStatus(string.format(L["ROUTE_REC_ADDED"], step.stepId, step.kind), COLORS and COLORS.enabled)
        view.stepId = step.stepId
    else
        self:SetStatus(tostring(err or ""), COLORS and COLORS.error)
    end
    self:RedrawSoon()
    return step
end

-- A draft is not in the library, so it cannot be started by id. Rather than
-- publish it - which would change what a player has - it is staged under a
-- scratch id that Preview owns and clears. The id lives there because the
-- library is saved variables, and a session that ended badly must not leave a
-- scratch package in the player's list.
Studio.PREVIEW_ID = Preview and Preview.SCRATCH_ID

function Studio:PreviewDraft(packageId, routeId)
    local draft = Editor:GetDraft(packageId)
    if not draft then return false, L["ROUTE_ERR_NO_DRAFT"] end
    local ok, errors = Editor:Check(packageId)
    if not ok then
        return false, L["ROUTE_CHECK_FAILED"] .. " " .. tostring(errors and errors[1])
    end
    -- A copy under the scratch id, through the codec, so previewing cannot
    -- reach into the draft being edited.
    local text = Codec.Encode(draft)
    local copy = text and Codec.Decode(text)
    if not copy then return false, L["ROUTE_ERR_COPY_FAILED"] end
    copy.packageId = Studio.PREVIEW_ID
    if not Preview:StageScratch(copy) then return false, L["ROUTE_ERR_COPY_FAILED"] end
    local started, err = Preview:Start(Studio.PREVIEW_ID, routeId)
    if not started then
        Preview:ClearScratch()
        return false, err
    end
    return true
end

-- Ends a draft's test run. Preview clears its own scratch package.
function Studio:StopPreview()
    if Preview then Preview:Stop() end
    self:RedrawSoon()
end

-- The step the test run of the chosen route is on (nil: no test run of it)
function Studio:TestRunStepId()
    if not (testRun and testRun.packageId == view.packageId and testRun.routeId == view.routeId) then return nil end
    if not (Preview and Preview:IsActive()) then return nil end
    local engine = Routes.Engine
    local active = engine and engine.active
    if not (active and active.packageId == Studio.PREVIEW_ID and active.routeId == view.routeId) then return nil end
    local step = engine:CurrentStep()
    return step and step.stepId or nil
end

function Studio:TestRun()
    if not (view.packageId and view.routeId) then return false end
    testRun = {packageId = view.packageId, routeId = view.routeId}
    local ok, err = self:PreviewDraft(view.packageId, view.routeId)
    self:SetStatus(ok and L["ROUTE_PREVIEW_ACTIVE"] or tostring(err or ""), ok and COLORS.blue or COLORS.error)
    return ok
end

function Studio:CheckDraft()
    if not view.packageId then return false end
    local ok, errors, warnings = Editor:Check(view.packageId)
    lastCheck = {packageId = view.packageId, ok = ok, errors = errors or {}, warnings = warnings or {}}
    if ok then self:SetStatus(L["ROUTE_CHECK_OK"], COLORS.enabled)
    else self:SetStatus(L["ROUTE_CHECK_FAILED"] .. " " .. tostring(errors and errors[1] or ""), COLORS.error) end
    self:RedrawSoon()
    return ok
end

function Studio:PublishDraft()
    if not view.packageId then return false end
    local ok, errors, warnings = Editor:Publish(view.packageId)
    lastCheck = {packageId = view.packageId, ok = ok, errors = errors or {}, warnings = warnings or {}, published = ok}
    if ok then self:SetStatus(L["ROUTE_PUBLISHED"], COLORS.enabled)
    else self:SetStatus(L["ROUTE_CHECK_FAILED"] .. " " .. tostring(errors and errors[1] or ""), COLORS.error) end
    self:RedrawSoon()
    return ok
end

-- The draft as text, in the window to copy it from (Routes\Options.lua)
function Studio:ExportDraft()
    if not view.packageId then return nil end
    local text = Author:Export(view.packageId)
    if not text then self:SetStatus(L["ROUTE_EXPORT_FAILED"], COLORS.error) return nil end
    if Routes.ShowTransferWindow then
        Routes.ShowTransferWindow({title = L["ROUTE_EXPORT"], hint = L["ROUTE_EXPORT_HINT"], text = text, selectAll = true})
    end
    return text
end

-- What the last check or publish found, for the right pane
function Studio:CheckLines()
    local lines = {}
    if not (lastCheck and lastCheck.packageId == view.packageId) then return lines end
    lines[#lines + 1] = {L["STUDIO_CHECK_RESULT"], "heading"}
    if lastCheck.ok then
        lines[#lines + 1] = {lastCheck.published and L["ROUTE_PUBLISHED"] or L["ROUTE_CHECK_OK"], "good"}
    else
        lines[#lines + 1] = {L["ROUTE_CHECK_FAILED"], "error"}
        for i = 1, math.min(#lastCheck.errors, 12) do lines[#lines + 1] = {"• " .. tostring(lastCheck.errors[i]), "error"} end
    end
    if #lastCheck.warnings > 0 then
        lines[#lines + 1] = {L["STUDIO_CHECK_WARNINGS"], "heading"}
        for i = 1, math.min(#lastCheck.warnings, 8) do
            lines[#lines + 1] = {"• " .. tostring(lastCheck.warnings[i]), "warning"}
        end
    end
    return lines
end

-- ============================================================================
-- The window
-- ============================================================================

function Studio:SetStatus(text, colour)
    if not Frame then return end
    Frame.status:SetText(Truncate(text or "", 160))
    Colour(Frame.status, colour or (COLORS and COLORS.textMuted))
end

local redrawPending = false
function Studio:RedrawSoon()
    if not (Frame and Frame:IsShown()) then return end
    if not (C_Timer and C_Timer.After) then self:Draw() return end
    if redrawPending then return end
    redrawPending = true
    C_Timer.After(0, function()
        redrawPending = false
        Studio:Draw()
    end)
end

local function Pane(parent, name)
    local holder = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    holder:SetBackdrop(QM:GetBackdrop("card"))
    QM.UI.NineSlice(holder, QM.UI.ArtRef("classic_field"), 10, nil, nil, "BACKGROUND", 2)
    holder:SetBackdropColor(COLORS.bgLight[1], COLORS.bgLight[2], COLORS.bgLight[3], 0.35)
    holder:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 0.8)
    local scroll = QM.UI.ScrollFrame(holder, name)
    scroll:SetPoint("TOPLEFT", 6, -6)
    scroll:SetPoint("BOTTOMRIGHT", -26, 6)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    holder.scroll, holder.content = scroll, content
    return holder
end

local function BuildFrame()
    if Frame then return Frame end
    local frame = CreateFrame("Frame", "QuestMasterRouteStudio", UIParent, "BackdropTemplate")
    frame:SetSize(WINDOW_W, WINDOW_H)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetBackdrop(QM:GetBackdrop("panel"))
    frame:SetBackdropColor(COLORS.bgDark[1], COLORS.bgDark[2], COLORS.bgDark[3], 0.98)
    frame:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
    frame:SetMovable(true)
    frame:SetResizable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(self) end
        local settings = Settings()
        settings.studioPoint, _, settings.studioRelPoint, settings.studioX, settings.studioY = self:GetPoint()
    end)
    frame:SetClampedToScreen(true)
    if frame.SetResizeBounds then frame:SetResizeBounds(MIN_W, MIN_H)
    elseif frame.SetMinResize then frame:SetMinResize(MIN_W, MIN_H) end
    frame:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "QuestMasterRouteStudio") end

    QM.UI.WindowTrim(frame, 12)
    QM.UI.Horizon(frame, 38, 0.45)
    frame.title = frame:CreateFontString(nil, "OVERLAY")
    frame.title:SetFont(QM:GetHeaderFont(), FONT_SIZES.large, "")
    QM.UI.GuildBand(frame, 27, 4)
    QM.UI.GuildBadge(frame, "guild_road", 25, 10, 5)
    frame.title:SetPoint("TOPLEFT", 41, -11)
    Colour(frame.title, COLORS.gold)
    frame.title:SetText(L["STUDIO_TITLE"])

    local close = QM.UI.CloseButton(frame)
    close:SetPoint("TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() Studio:Hide() end)

    -- The guide to writing a route (Modules\Routes\Guide.lua)
    frame.help = SmallButton(frame, 96, L["HOWTO_SHORT"], function()
        if Routes.HowTo then Routes.HowTo:Toggle() end
    end, L["HOWTO_TITLE"])
    frame.help:SetPoint("TOPRIGHT", -36, -10)

    -- The bar: which draft and route, and what to do with them
    local bar = CreateFrame("Frame", nil, frame)
    bar:SetPoint("TOPLEFT", PAD, -38)
    bar:SetPoint("TOPRIGHT", -PAD, -38)
    bar:SetHeight(22)
    frame.bar = bar
    frame.draftPick = SmallButton(bar, 180, "", function(self) Studio:DraftMenu(self) end, L["STUDIO_DRAFT"])
    frame.draftPick:SetPoint("LEFT", 0, 0)
    frame.routePick = SmallButton(bar, 160, "", function(self) Studio:RouteMenu(self) end, L["STUDIO_ROUTE"])
    frame.routePick:SetPoint("LEFT", frame.draftPick, "RIGHT", 6, 0)
    frame.record = SmallButton(bar, 84, L["ROUTE_REC_START"], function() Studio:ToggleRecording() end, L["ROUTE_REC_DESC"])
    frame.record:SetPoint("LEFT", frame.routePick, "RIGHT", 14, 0)
    frame.test = SmallButton(bar, 84, L["ROUTE_PREVIEW"], function() Studio:TestRun() end, L["ROUTE_PREVIEW_DESC"])
    frame.test:SetPoint("LEFT", frame.record, "RIGHT", 6, 0)
    frame.check = SmallButton(bar, 70, L["ROUTE_CHECK"], function() Studio:CheckDraft() end, L["ROUTE_CHECK_DESC"])
    frame.check:SetPoint("LEFT", frame.test, "RIGHT", 6, 0)
    frame.publish = SmallButton(bar, 96, L["ROUTE_REC_PUBLISH"], function() Studio:PublishDraft() end)
    frame.publish:SetPoint("LEFT", frame.check, "RIGHT", 6, 0)
    frame.export = SmallButton(bar, 76, L["ROUTE_EXPORT"], function() Studio:ExportDraft() end, L["ROUTE_EXPORT_DESC"])
    frame.export:SetPoint("LEFT", frame.publish, "RIGHT", 6, 0)

    frame.left = Pane(frame, "QuestMasterStudioSteps")
    frame.middle = Pane(frame, "QuestMasterStudioForm")
    frame.right = Pane(frame, "QuestMasterStudioPreview")

    frame.status = frame:CreateFontString(nil, "OVERLAY")
    frame.status:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    frame.status:SetPoint("BOTTOMLEFT", PAD + 2, PAD)
    frame.status:SetPoint("BOTTOMRIGHT", -PAD - 20, PAD)
    frame.status:SetJustifyH("LEFT")
    frame.status:SetWordWrap(false)
    Colour(frame.status, COLORS.textMuted)

    -- While a test run plays this route: the list follows the step it is on
    local since, lastTest = 0, nil
    frame:SetScript("OnUpdate", function(_, elapsed)
        since = since + (elapsed or 0)
        if since < 0.5 then return end
        since = 0
        if not testRun then return end
        local now = Studio:TestRunStepId()
        if now ~= lastTest then
            lastTest = now
            Studio:RedrawSoon()
        end
    end)

    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    QM.UI.GripArt(grip)
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(frame) end
        Studio:Draw()
    end)

    Frame = frame
    return frame
end

-- Three panes, or two with the right one under the middle one
function Studio:Layout()
    local frame = Frame
    local width = frame:GetWidth() or WINDOW_W
    local three = width >= THREE_PANES
    local top, bottom = -66, PAD + 22
    frame.left:ClearAllPoints()
    frame.left:SetPoint("TOPLEFT", PAD, top)
    frame.left:SetPoint("BOTTOMLEFT", PAD, bottom)
    frame.left:SetWidth(LEFT_W)
    frame.middle:ClearAllPoints()
    frame.middle:SetPoint("TOPLEFT", frame.left, "TOPRIGHT", 8, 0)
    frame.middle:SetPoint("BOTTOM", frame, "BOTTOM", 0, bottom)
    frame.right:ClearAllPoints()
    if three then
        frame.right:SetPoint("TOPRIGHT", -PAD, top)
        frame.right:SetPoint("BOTTOMRIGHT", -PAD, bottom)
        frame.right:SetWidth(RIGHT_W)
        frame.middle:SetPoint("RIGHT", frame.right, "LEFT", -8, 0)
        frame.right:Show()
    else
        frame.middle:SetPoint("RIGHT", frame, "RIGHT", -PAD, 0)
        frame.right:Hide()
    end
    return three
end

local function Clear(content)
    for _, child in pairs({content:GetChildren()}) do child:Hide(); child:SetParent(nil) end
    for _, region in pairs({content:GetRegions()}) do region:Hide(); region:SetParent(nil) end
end

-- ----------------------------------------------------------------------------
-- The bar's menus
-- ----------------------------------------------------------------------------

function Studio:DraftMenu(anchor)
    if not QM.ShowContextMenu then return end
    local items = {{text = L["STUDIO_DRAFT"], isTitle = true}}
    for _, draft in ipairs(Author:AllDrafts()) do
        local id = draft.packageId
        items[#items + 1] = {text = Truncate(draft.name or id, 40), checked = id == view.packageId, func = function()
            local first = draft.routes and draft.routes[1]
            Studio:Select(id, first and first.routeId or false, nil)
        end}
    end
    if view.packageId then
        items[#items + 1] = {text = L["STUDIO_DRAFT_SETTINGS"], isNote = true, func = function() Studio:ShowPage("draft") end}
    end
    items[#items + 1] = {text = L["STUDIO_NEW_DRAFT"], isNote = true, func = function()
        view.packageId, view.routeId, view.stepId, view.page = nil, nil, nil, nil
        Studio:RedrawSoon()
    end}
    QM:ShowContextMenu(items, anchor)
end

function Studio:RouteMenu(anchor)
    local draft = view.packageId and Editor:GetDraft(view.packageId)
    if not (draft and QM.ShowContextMenu) then return end
    local items = {{text = L["STUDIO_ROUTE"], isTitle = true}}
    for _, route in ipairs(draft.routes or {}) do
        local id = route.routeId
        items[#items + 1] = {text = Truncate(route.name or id, 40), checked = id == view.routeId, func = function()
            Studio:Select(nil, id, nil)
        end}
    end
    if view.routeId then
        items[#items + 1] = {text = L["STUDIO_ROUTE_SETTINGS"], isNote = true, func = function() Studio:ShowPage("route") end}
    end
    items[#items + 1] = {text = L["ROUTE_NEW_ROUTE"], isNote = true, func = function()
        view.routeId, view.stepId = nil, nil
        view.page = "draft"
        Studio:RedrawSoon()
    end}
    QM:ShowContextMenu(items, anchor)
end

function Studio:KindMenu(anchor)
    if not QM.ShowContextMenu then return end
    local items = {{text = L["ROUTE_ADD_STEP"], isTitle = true}}
    for _, kind in ipairs(Schema.STEP_KIND_ORDER) do
        items[#items + 1] = {text = Studio.KindLabel(kind), func = function() Studio:AddStep(kind) end}
    end
    QM:ShowContextMenu(items, anchor)
end

function Studio:TemplateMenu(anchor)
    if not QM.ShowContextMenu then return end
    local items = {{text = L["STUDIO_TEMPLATES"], isTitle = true}}
    for _, template in ipairs(Editor.TEMPLATES) do
        items[#items + 1] = {text = L[template.label], func = function() Studio:InsertTemplate(template.key) end}
    end
    QM:ShowContextMenu(items, anchor)
end

-- The steps of the route to pick one from (a branch's target, a step-done condition)
function Studio:StepMenu(anchor, onPick, except)
    local route = Editor:GetRoute(view.packageId, view.routeId)
    if not (route and QM.ShowContextMenu) then return end
    local items = {{text = L["STUDIO_PICK_STEP"], isTitle = true}}
    for index, step in ipairs(route.steps) do
        if step.stepId ~= except then
            items[#items + 1] = {text = Studio.StepLine(step, index), func = function() onPick(step.stepId) end}
        end
    end
    QM:ShowContextMenu(items, anchor)
end

-- ----------------------------------------------------------------------------
-- Left: the steps (or the drafts, or the routes)
-- ----------------------------------------------------------------------------

local function ToolRow(content, y, width, specs)
    local each = math.floor((width - (#specs - 1) * 4) / #specs)
    for i, spec in ipairs(specs) do
        local b = SmallButton(content, each, spec[1], spec[2], spec[3], spec[4])
        b:SetPoint("TOPLEFT", (i - 1) * (each + 4), y)
        if spec.disabled then b:SetAlpha(0.4); b:EnableMouse(false) end
        if spec.on then
            b:SetBackdropBorderColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 1)
            Colour(b.text, COLORS.gold)
        end
    end
    return y - 24
end

-- One row of a list in the left pane: chosen ones in gold
local function ListRow(content, y, width, text, on, onClick, onEnter, onDrag)
    local row = CreateFrame("Button", nil, content, "BackdropTemplate")
    row:SetPoint("TOPLEFT", 0, y)
    row:SetSize(width, 22)
    local wash = row:CreateTexture(nil, "BACKGROUND", nil, 2)
    wash:SetAllPoints()
    QM.UI.SetArt(wash, "folio_tab")
    wash:SetAlpha(on and 0.95 or 0.18)
    row:SetBackdrop(QM:GetBackdrop("card"))
    if on then
        row:SetBackdropColor(COLORS.gold[1] * 0.25, COLORS.gold[2] * 0.25, COLORS.gold[3] * 0.25, 1)
        row:SetBackdropBorderColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 1)
    else
        row:SetBackdropColor(0, 0, 0, 0.25)
        row:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 0.4)
    end
    row.text = row:CreateFontString(nil, "OVERLAY")
    row.text:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    row.text:SetPoint("LEFT", 6, 0)
    row.text:SetPoint("RIGHT", -18, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row.text:SetText(text)
    Colour(row.text, COLORS.textWhite)
    row:SetScript("OnClick", onClick)
    if onDrag then
        row:RegisterForDrag("LeftButton")
        row:SetScript("OnDragStart", function(self) onDrag(self, "start") end)
        row:SetScript("OnDragStop", function(self) onDrag(self, "stop") end)
    end
    if onEnter then
        row:SetScript("OnEnter", onEnter)
        row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    return row, y - 24
end

-- What a step row tells on hover: its quest, its place, and what is wrong with it
local function StepTooltip(row, step, problems)
    if not GameTooltip then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(Studio.KindLabel(step.kind), COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
    if step.text and step.text ~= "" then GameTooltip:AddLine(step.text, 1, 1, 1, true) end
    if step.questId then
        GameTooltip:AddLine("#" .. step.questId .. "  " .. (Editor:QuestName(step.questId) or L["ROUTE_QUEST_UNKNOWN"]),
            0.8, 0.8, 0.8, true)
    end
    if step.map and step.x and step.y then
        GameTooltip:AddLine(string.format("%s  %.1f, %.1f", Studio.MapName(step.map) or step.map, step.x, step.y),
            0.8, 0.8, 0.8)
    end
    if step.optional then GameTooltip:AddLine(L["ROUTE_OPTIONAL"], 0.6, 0.6, 0.6) end
    for _, problem in ipairs(problems or {}) do GameTooltip:AddLine("• " .. tostring(problem), 0.95, 0.35, 0.35, true) end
    GameTooltip:Show()
end

function Studio:DrawSteps(content, width)
    local route = Editor:GetRoute(view.packageId, view.routeId)
    if not route then return 10 end
    local problems = Editor:ValidateRoute(view.packageId, view.routeId)
    local y = -2
    y = Heading(content, y, string.format("%s (%d)", L["STUDIO_STEPS"], #route.steps))
    local selected = view.stepId ~= nil
    y = ToolRow(content, y, width, {
        {L["STUDIO_DRAFT_SETTINGS"], function() Studio:TogglePage("draft") end,
            nil, on = view.page == "draft"},
        {L["STUDIO_ROUTE_SETTINGS"], function() Studio:TogglePage("route") end,
            nil, on = view.page == "route"},
    })
    y = ToolRow(content, y, width, {
        {L["STUDIO_ADD_STEP"], function(self) Studio:KindMenu(self) end, L["ROUTE_ADD_STEP"]},
        {L["STUDIO_TEMPLATES"], function(self) Studio:TemplateMenu(self) end, L["STUDIO_TEMPLATES_DESC"]},
    })
    y = ToolRow(content, y, width, {
        {L["STUDIO_COPY"], function() Studio:CopyStep() end, nil, disabled = not selected},
        {L["STUDIO_PASTE"], function() Studio:PasteStep() end, nil, disabled = not clipboard},
        {L["ROUTE_DUPLICATE"], function() Studio:DuplicateStep() end, nil, disabled = not selected},
    })
    y = ToolRow(content, y, width, {
        {L["ROUTE_MOVE_UP"], function() Studio:MoveStep(-1) end, nil, disabled = not selected},
        {L["ROUTE_MOVE_DOWN"], function() Studio:MoveStep(1) end, nil, disabled = not selected},
        {L["ROUTE_DELETE"], function() Studio:DeleteStep() end, nil, true, disabled = not selected},
        {L["STUDIO_UNDO"], function() Studio:Undo() end, nil, disabled = not Studio:CanUndo()},
    })
    -- While recording: a step where the author stands, one click
    if Author:IsRecording(view.packageId, view.routeId) then
        y = ToolRow(content, y, width, {{L["ROUTE_REC_HERE"], function() Studio:RecordHere() end, L["ROUTE_REC_ACTIVE"],
            on = true}})
    end
    y = y - 4
    if #route.steps == 0 then
        y = Note(content, y, L["STUDIO_NO_STEPS"], COLORS.textMuted)
    elseif #route.steps > 1 then
        y = Note(content, y, L["STUDIO_DRAG_HINT"], COLORS.textMuted)
    end
    local rows = {}
    local testStep = self:TestRunStepId()
    -- A drag ends on the row under the cursor: the steps go there
    local function Drag(row, phase)
        if phase == "start" then
            dragging = row.stepId
            Studio:SetStatus(L["STUDIO_DRAGGING"], COLORS.blue)
            return
        end
        local from = dragging
        dragging = nil
        if not from then return end
        for k, other in ipairs(rows) do
            if other.IsMouseOver and other:IsMouseOver() then
                if other.stepId ~= from then Studio:DropStep(from, k) end
                return
            end
        end
        Studio:SetStatus("")
    end
    for index, step in ipairs(route.steps) do
        local words = (step.text and step.text ~= "") and step.text or (step.questId and Editor:QuestName(step.questId)) or ""
        local here = testStep == step.stepId and "|cFF59A6F2>|r " or ""
        local row
        row, y = ListRow(content, y, width,
            string.format("%s%d  |cFFBBA56A%s|r  %s", here, index, Studio.KindLabel(step.kind), Truncate(words, 60)),
            self:IsSelected(step.stepId) and not view.page,
            function()
                Studio:ClickStep(step.stepId, IsControlKeyDown and IsControlKeyDown(), IsShiftKeyDown and IsShiftKeyDown())
            end,
            function(self)
                StepTooltip(self, step, problems[step.stepId])
                if testStep == step.stepId and GameTooltip then
                    GameTooltip:AddLine(L["STUDIO_TEST_HERE"], 0.35, 0.65, 0.95)
                    GameTooltip:Show()
                end
            end,
            Drag)
        row.stepId = step.stepId
        rows[#rows + 1] = row
        if problems[step.stepId] then
            local mark = row:CreateFontString(nil, "OVERLAY")
            mark:SetFont(QM:GetFont(), FONT_SIZES.small, "OUTLINE")
            mark:SetPoint("RIGHT", -5, 0)
            mark:SetText("|cFFF25959!|r")
        end
    end
    return -y + 10
end

-- No route chosen: the draft's routes, or your drafts
function Studio:DrawLists(content, width)
    local y = -2
    local draft = view.packageId and Editor:GetDraft(view.packageId)
    if draft then
        y = Heading(content, y, L["ROUTE_ROUTES"])
        if #draft.routes == 0 then y = Note(content, y, L["ROUTE_NO_ROUTES_YET"], COLORS.textMuted) end
        for _, route in ipairs(draft.routes) do
            _, y = ListRow(content, y, width, Truncate(route.name or route.routeId, 40), false,
                function() Studio:Select(nil, route.routeId, nil) end)
        end
        return -y + 10
    end
    y = Heading(content, y, L["STUDIO_YOUR_DRAFTS"])
    local drafts = Author:AllDrafts()
    if #drafts == 0 then y = Note(content, y, L["STUDIO_NO_DRAFTS"], COLORS.textMuted) end
    for _, each in ipairs(drafts) do
        _, y = ListRow(content, y, width, Truncate(each.name or each.packageId, 40), false, function()
            local first = each.routes and each.routes[1]
            Studio:Select(each.packageId, first and first.routeId or false, nil)
        end)
    end
    return -y + 10
end

-- ----------------------------------------------------------------------------
-- Middle: the step as a form
-- ----------------------------------------------------------------------------

local FIELD_LABELS = {
    itemId = "ROUTE_FIELD_ITEM", count = "ROUTE_FIELD_COUNT", spellId = "ROUTE_FIELD_SPELL",
    npcId = "ROUTE_FIELD_NPC", skill = "ROUTE_FIELD_SKILL", skillLevel = "ROUTE_FIELD_SKILLLEVEL",
    factionId = "ROUTE_FIELD_FACTION", standing = "ROUTE_FIELD_STANDING", level = "ROUTE_FIELD_LEVEL",
    bindLocation = "ROUTE_FIELD_BIND", gossip = "ROUTE_FIELD_GOSSIP", destination = "ROUTE_FIELD_DESTINATION",
    questId = "ROUTE_STEP_QUEST", index = "ROUTE_STEP_OBJECTIVE_INDEX", map = "ROUTE_STEP_MAP",
    x = "ROUTE_STEP_X", y = "ROUTE_STEP_Y", min = "STUDIO_F_MIN", max = "STUDIO_F_MAX",
    stepId = "STUDIO_F_STEP", radius = "STUDIO_F_RADIUS", value = "STUDIO_F_VALUE",
}
Studio.FIELD_LABELS = FIELD_LABELS

local function FieldLabel(name) return L[FIELD_LABELS[name] or name] end

-- A search box and what it found: a click puts the ID in
local function SearchBlock(content, y, width, field, onPick)
    local state = searches[field] or {term = "", results = {}}
    local holder
    holder, y = Field(content, y, 200, L["STUDIO_SEARCH"], state.term, function(text)
        Studio:Search(field, text)
    end)
    for _, result in ipairs(state.results or {}) do
        local b = SmallButton(content, math.min(width - 20, 320),
            Truncate(string.format("%s  (%d)", result.name or "?", result.id or 0), 48), function()
                searches[field] = nil
                onPick(result.id)
            end)
        b:SetPoint("TOPLEFT", 14, y)
        y = y - 22
    end
    if state.term ~= "" and #(state.results or {}) == 0 then
        y = Note(content, y, "   " .. L["STUDIO_NOTHING_FOUND"], COLORS.textMuted)
    end
    return y
end

-- Money as three boxes: gold, silver, copper
local function MoneyRow(content, y, label, copper, onCommit)
    local labelText = content:CreateFontString(nil, "OVERLAY")
    labelText:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    labelText:SetPoint("TOPLEFT", 14, y)
    labelText:SetText(label)
    Colour(labelText, COLORS.textGray)
    local g, s, c = Editor.MoneyParts(copper)
    local boxes = {}
    local function Commit()
        local value = Editor.MoneyFromParts(boxes[1]:GetText(), boxes[2]:GetText(), boxes[3]:GetText())
        if value ~= copper then onCommit(value) end
    end
    for i, spec in ipairs({{g, "g"}, {s, "s"}, {c, "c"}}) do
        local box = QM.UI.InputBox(content)
        box:SetSize(48, 20)
        box:SetPoint("TOPLEFT", 20 + (i - 1) * 74, y - 16)
        box:SetAutoFocus(false)
        box:SetNumeric(true)
        box:SetText(tostring(spec[1]))
        box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        box:SetScript("OnEditFocusLost", Commit)
        local unit = content:CreateFontString(nil, "OVERLAY")
        unit:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        unit:SetPoint("LEFT", box, "RIGHT", 4, 0)
        unit:SetText(spec[2])
        Colour(unit, i == 1 and COLORS.gold or COLORS.textGray)
        boxes[i] = box
    end
    return y - 42
end

-- A button that opens a menu, with a label above it
local function PickButton(content, y, label, text, onClick, tooltip)
    local labelText = content:CreateFontString(nil, "OVERLAY")
    labelText:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    labelText:SetPoint("TOPLEFT", 2, y)
    labelText:SetText(label)
    Colour(labelText, COLORS.textGray)
    local b = SmallButton(content, 220, Truncate(text, 40) .. "  v", onClick, tooltip)
    b:SetPoint("TOPLEFT", 20, y - 16)
    return y - 42
end

-- One field of a condition: money as three boxes, a step from the route, a fixed list as
-- choices, the character's faction, class or race from a menu, the rest as a box
local function ConditionField(content, y, width, listName, index, cond, name, spec)
    if name == "copper" then
        return MoneyRow(content, y, L["STUDIO_MONEY"], cond.copper, function(copper)
            Studio:SetConditionField(listName, index, "copper", copper)
        end)
    end
    if name == "stepId" then
        local at, target = StepIndex(cond.stepId)
        return PickButton(content, y, "   " .. FieldLabel(name) .. " *",
            at and Studio.StepLine(target, at) or L["STUDIO_PICK_STEP"], function(self)
                Studio:StepMenu(self, function(stepId) Studio:SetConditionField(listName, index, "stepId", stepId) end,
                    view.stepId)
            end)
    end
    if spec.oneOf then
        local choices = {}
        for _, option in ipairs(spec.oneOf) do choices[#choices + 1] = {label = option, value = option} end
        return ChoiceRow(content, y, "   " .. FieldLabel(name), choices, cond[name], function(value)
            Studio:SetConditionField(listName, index, name, value)
        end, 5)
    end
    local values = name == "value" and Studio.ValueChoices(cond.type) or {}
    if #values == 2 then
        return ChoiceRow(content, y, "   " .. FieldLabel(name), values, cond[name], function(value)
            Studio:SetConditionField(listName, index, name, value)
        end, 5)
    elseif #values > 2 then
        local shown = cond[name]
        for _, choice in ipairs(values) do if choice.value == cond[name] then shown = choice.label end end
        return PickButton(content, y, "   " .. FieldLabel(name) .. " *", shown or "?", function(self)
            if not QM.ShowContextMenu then return end
            local items = {{text = Studio.ConditionLabel(cond.type), isTitle = true}}
            for _, choice in ipairs(values) do
                items[#items + 1] = {text = choice.label, checked = choice.value == cond[name], func = function()
                    Studio:SetConditionField(listName, index, name, choice.value)
                end}
            end
            QM:ShowContextMenu(items, self)
        end)
    end
    local holder
    holder, y = Field(content, y, 120, "   " .. FieldLabel(name) .. (spec.required and " *" or ""), cond[name],
        function(text) local ok, err = Studio:SetConditionField(listName, index, name, text) if not ok then return err end end)
    -- the name beside an item's or a quest's ID
    local named = (name == "itemId" and Studio.ItemName(cond[name])) or (name == "questId" and Editor:QuestName(cond[name]))
        or (name == "map" and Studio.MapName(cond[name]))
    if named then
        local note = content:CreateFontString(nil, "OVERLAY")
        note:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        note:SetPoint("LEFT", holder.box, "RIGHT", 10, 0)
        note:SetText(Truncate(named, 40))
        Colour(note, COLORS.enabled)
    end
    return y
end

-- The conditions of one list, each with its fields and an x
local function ConditionItems(content, y, width, list, listName, indent)
    indent = indent or 6
    for index, cond in ipairs(list or {}) do
        local def = Schema.CONDITION_TYPES[cond.type]
        local title = content:CreateFontString(nil, "OVERLAY")
        title:SetFont(QM:GetFont(), FONT_SIZES.normal, "")
        title:SetPoint("TOPLEFT", indent, y)
        title:SetPoint("RIGHT", content, "RIGHT", -40, 0)
        title:SetJustifyH("LEFT")
        title:SetText("• " .. Studio.ConditionLabel(cond.type))
        Colour(title, COLORS.textWhite)
        local remove = SmallButton(content, 24, "x", function() Studio:RemoveCondition(listName, index) end,
            L["ROUTE_DELETE"], true)
        remove:SetPoint("TOPRIGHT", content, "TOPRIGHT", -6, y + 2)
        y = y - 18
        local since = Schema.CONDITIONS_SINCE and Schema.CONDITIONS_SINCE[cond.type]
        if since then y = Note(content, y, string.format(L["STUDIO_NEEDS_VERSION"], since), COLORS.blue) end
        for _, name in ipairs(Studio.SortedFields(def)) do
            y = ConditionField(content, y, width, listName, index, cond, name, def.fields[name])
        end
        y = y - 4
    end
    return y
end

local function AddConditionButton(content, y, listName, heading, x)
    local add = SmallButton(content, 150, L["STUDIO_ADD_COND"], function(self)
        if not QM.ShowContextMenu then return end
        local items = {{text = heading, isTitle = true}}
        for _, condType in ipairs(Studio.CONDITION_ORDER) do
            if Schema.CONDITION_TYPES[condType] then
                items[#items + 1] = {text = Studio.ConditionLabel(condType), func = function()
                    Studio:AddCondition(listName, condType)
                end}
            end
        end
        QM:ShowContextMenu(items, self)
    end)
    add:SetPoint("TOPLEFT", x or 6, y)
    return y - 28
end

local function ConditionList(content, y, width, step, listName, heading, hint)
    y = Heading(content, y, heading)
    y = Note(content, y, hint, COLORS.textMuted)
    y = ConditionItems(content, y, width, step[listName], listName)
    return AddConditionButton(content, y, listName, heading)
end

-- Branches: where the route jumps from here, and on what
local function BranchList(content, y, width, step)
    y = Heading(content, y, L["STUDIO_BRANCHES"])
    y = Note(content, y, L["STUDIO_BRANCHES_HINT"], COLORS.textMuted)
    for index, branch in ipairs(step.branch or {}) do
        local at, target = StepIndex(branch.target)
        local top = y
        y = PickButton(content, y, string.format("%d. %s", index, L["STUDIO_BRANCH_TO"]),
            at and Studio.StepLine(target, at) or tostring(branch.target or L["STUDIO_PICK_STEP"]), function(self)
                Studio:StepMenu(self, function(stepId) Studio:SetBranchTarget(index, stepId) end, step.stepId)
            end)
        local remove = SmallButton(content, 24, "x", function() Studio:RemoveBranch(index) end, L["ROUTE_DELETE"], true)
        remove:SetPoint("TOPRIGHT", content, "TOPRIGHT", -6, top - 16)
        local listName = "branch:" .. index
        if not branch.when or #branch.when == 0 then
            y = Note(content, y, "   " .. L["STUDIO_BRANCH_ALWAYS"], WARNING)
        end
        y = ConditionItems(content, y, width, branch.when, listName, 20)
        y = AddConditionButton(content, y, listName, L["STUDIO_BRANCHES"], 20)
    end
    local add = SmallButton(content, 150, L["STUDIO_ADD_BRANCH"], function() Studio:AddBranch() end)
    add:SetPoint("TOPLEFT", 6, y)
    return y - 28
end

-- The order conditions are offered in: what a step most often waits for first
Studio.CONDITION_ORDER = {
    "merchantVisited", "repairVisited", "moneyGained", "moneySpent", "freeBagSlots", "notHasItem",
    "hasItem", "equipped", "money", "level", "questInLog", "questReady", "questTurnedIn", "questObjective",
    "questNotInLog", "questFailed", "stepDone", "nearPoint", "onMap", "spellKnown", "skillLevel",
    "reputation", "boundAt", "playstyle", "faction", "race", "class", "manual",
}

function Studio:DrawForm(content, width)
    local step, index = Editor:GetStep(view.packageId, view.routeId, view.stepId)
    local y = -2
    if not step then
        y = Heading(content, y, L["STUDIO_TITLE"])
        y = Note(content, y, L["STUDIO_NO_STEP"], COLORS.textGray)
        return -y + 10
    end
    local kindDef = Schema.STEP_KINDS[step.kind] or {}
    y = Heading(content, y, string.format("%s %d - %s", L["ROUTE_STEP"], index, Studio.KindLabel(step.kind)))
    local chosen = #self:SelectedSteps()
    if chosen > 1 then y = Note(content, y, string.format(L["STUDIO_MULTI"], chosen), COLORS.blue) end

    -- the kind: a button with the menu, and what it means
    local kindButton = SmallButton(content, 200, Studio.KindLabel(step.kind) .. "  v", function(self)
        if not QM.ShowContextMenu then return end
        local items = {{text = L["ROUTE_STEP_KIND"], isTitle = true}}
        for _, kind in ipairs(Schema.STEP_KIND_ORDER) do
            items[#items + 1] = {text = Studio.KindLabel(kind), checked = kind == step.kind, func = function()
                Studio:SetField("kind", kind)
            end}
        end
        QM:ShowContextMenu(items, self)
    end, L["ROUTE_STEP_KIND"])
    kindButton:SetPoint("TOPLEFT", 6, y)
    y = y - 26
    y = Note(content, y, Studio.KindDescription(step.kind), COLORS.textGray)

    local holder
    holder, y = Field(content, y, math.max(160, width - 40), L["ROUTE_STEP_TEXT"], step.text,
        function(text) local ok, err = Studio:SetField("text", text) if not ok then return err end end)

    -- the quest (also on another kind that has one set)
    if kindDef.needsQuest or step.questId then
        holder, y = Field(content, y, 120, L["ROUTE_STEP_QUEST"] .. (kindDef.needsQuest and " *" or ""), step.questId,
            function(text) local ok, err = Studio:SetField("questId", text) if not ok then return err end end)
        if step.questId then
            local name = Editor:QuestName(step.questId)
            y = Note(content, y + 4, "   " .. (name or L["ROUTE_QUEST_UNKNOWN"]), name and COLORS.enabled or COLORS.textMuted)
        end
        y = SearchBlock(content, y, width, "questId", function(id) Studio:SetField("questId", id) end)
        if step.kind == "OBJECTIVE" then
            holder, y = Field(content, y, 80, L["ROUTE_STEP_OBJECTIVE_INDEX"], step.objective,
                function(text) local ok, err = Studio:SetField("objective", text) if not ok then return err end end)
        end
    end

    -- the details of the kind
    local required, optional = Editor:FieldsForKind(step.kind)
    local function Detail(name, isRequired)
        holder, y = Field(content, y, 140, FieldLabel(name) .. (isRequired and " *" or ""), step[name],
            function(text) local ok, err = Studio:SetField(name, text) if not ok then return err end end)
        if name == "itemId" then
            local named = Studio.ItemName(step.itemId)
            if named then y = Note(content, y + 4, "   " .. named, COLORS.enabled) end
            local b = SmallButton(content, 150, L["STUDIO_FROM_CURSOR"], function() Studio:FillFromCursor("itemId") end,
                L["STUDIO_FROM_CURSOR_DESC"])
            b:SetPoint("TOPLEFT", 14, y)
            y = y - 24
            y = SearchBlock(content, y, width, "itemId", function(id) Studio:SetField("itemId", id) end)
        elseif name == "npcId" then
            local named = Studio.NpcName(step.npcId)
            if named then y = Note(content, y + 4, "   " .. named, COLORS.enabled) end
            local b = SmallButton(content, 150, L["STUDIO_FROM_TARGET"], function() Studio:FillFromTarget("npcId") end,
                L["STUDIO_FROM_TARGET_DESC"])
            b:SetPoint("TOPLEFT", 14, y)
            y = y - 24
            y = SearchBlock(content, y, width, "npcId", function(id) Studio:SetField("npcId", id) end)
        end
    end
    for _, name in ipairs(required) do Detail(name, true) end
    for _, name in ipairs(optional) do Detail(name, false) end
    if (#required > 0 or #optional > 0) and Schema.StepAutoDetects(step) then
        y = Note(content, y, "* " .. L["ROUTE_AUTO_DETECTED"], COLORS.enabled)
    end

    -- where
    y = Heading(content, y - 4, L["STUDIO_WHERE"])
    holder, y = Field(content, y, 100, L["ROUTE_STEP_MAP"], step.map,
        function(text) local ok, err = Studio:SetField("map", text) if not ok then return err end end)
    local mapName = Studio.MapName(step.map)
    if mapName then y = Note(content, y + 4, "   " .. mapName, COLORS.enabled) end
    holder, y = Field(content, y, 100, L["ROUTE_STEP_X"], step.x,
        function(text) local ok, err = Studio:SetField("x", text) if not ok then return err end end)
    holder, y = Field(content, y, 100, L["ROUTE_STEP_Y"], step.y,
        function(text) local ok, err = Studio:SetField("y", text) if not ok then return err end end)
    -- Only where the client says where the player is; typing the numbers works either way
    local caps = Editor:Capabilities()
    if caps and caps.position then
        local here = SmallButton(content, 150, L["ROUTE_CAPTURE_POSITION"], function() Studio:CapturePosition() end,
            L["ROUTE_CAPTURE_DESC"])
        here:SetPoint("TOPLEFT", 6, y)
        if step.map or step.x then
            local clear = SmallButton(content, 120, L["ROUTE_CLEAR_POSITION"], function()
                Studio:Change(function() return Editor:ClearPosition(view.packageId, view.routeId, view.stepId) end)
            end)
            clear:SetPoint("LEFT", here, "RIGHT", 6, 0)
        end
        y = y - 28
    else
        y = Note(content, y, L["ROUTE_ERR_NO_POSITION_API"], COLORS.textMuted)
    end
    -- The place on the world map: shown there, or picked there with a click
    local onMap = SmallButton(content, 150, L["STUDIO_SHOW_ON_MAP"], function() Studio:ShowOnMap() end,
        L["STUDIO_SHOW_ON_MAP_DESC"])
    onMap:SetPoint("TOPLEFT", 6, y)
    if not (step.map and step.x) then onMap:SetAlpha(0.4) end
    local pick = SmallButton(content, 150, L["STUDIO_PICK_ON_MAP"], function() Studio:PickOnMap() end,
        L["STUDIO_PICK_ON_MAP_DESC"])
    pick:SetPoint("LEFT", onMap, "RIGHT", 6, 0)
    y = y - 28

    -- optional, repeatable (only on quest steps: the validator refuses it elsewhere)
    local optional = SmallButton(content, 170, (step.optional and "[x] " or "[  ] ") .. L["ROUTE_STEP_OPTIONAL"],
        function() Studio:SetField("optional", not step.optional) end, L["ROUTE_STEP_OPTIONAL_DESC"])
    optional:SetPoint("TOPLEFT", 6, y)
    if kindDef.needsQuest then
        local repeatable = SmallButton(content, 170, (step.repeatable and "[x] " or "[  ] ") .. L["ROUTE_STEP_REPEATABLE"],
            function() Studio:SetField("repeatable", not step.repeatable) end, L["ROUTE_STEP_REPEATABLE_DESC"])
        repeatable:SetPoint("LEFT", optional, "RIGHT", 6, 0)
    end
    y = y - 32

    y = ConditionList(content, y, width, step, "completeWhen", L["STUDIO_COMPLETE_WHEN"], L["STUDIO_COMPLETE_WHEN_HINT"])
    y = ConditionList(content, y, width, step, "requires", L["STUDIO_REQUIRES"], L["STUDIO_REQUIRES_HINT"])
    y = BranchList(content, y, width, step)
    return -y + 10
end

-- ----------------------------------------------------------------------------
-- Middle: the draft's settings, the route's settings, a new draft
-- ----------------------------------------------------------------------------

function Studio:DrawDraftPage(content, width)
    local draft = Editor:GetDraft(view.packageId)
    local y = -2
    if not draft then return 10 end
    local holder
    y = Heading(content, y, L["STUDIO_DRAFT_SETTINGS"])
    y = Note(content, y, string.format(L["STUDIO_ID"], draft.packageId) .. "  ·  v" .. (draft.contentVersion or 1),
        COLORS.textMuted)
    y = Note(content, y, L["STUDIO_DRAFT_HINT"], COLORS.textGray)
    local function PackageField(label, name, fieldWidth, tooltip)
        holder, y = Field(content, y, fieldWidth or 240, label, draft[name], function(text)
            local ok, err = Studio:SetPackageField(name, text)
            if not ok then return err end
        end, tooltip)
    end
    PackageField(L["ROUTE_NEW_PACKAGE_NAME"], "name")
    PackageField(L["ROUTE_FIELD_AUTHOR"], "author")
    PackageField(L["ROUTE_FIELD_PUBLISHER"], "publisher")
    PackageField(L["ROUTE_FIELD_LANGUAGE"], "language", 90, L["ROUTE_FIELD_LANGUAGE_TIP"])
    PackageField(L["ROUTE_FIELD_PRODUCT"], "productId", 240, L["ROUTE_FIELD_PRODUCT_TIP"])
    PackageField(L["ROUTE_FIELD_AUTHORID"], "authorId", 240, L["ROUTE_FIELD_AUTHORID_TIP"])

    -- The demo flag: what stops unfinished content passing for finished content
    local flag = SmallButton(content, 170, draft.synthetic and L["ROUTE_DEMO_ON"] or L["ROUTE_DEMO_OFF"], function()
        Studio:SetPackageField("synthetic", not draft.synthetic)
    end, L["ROUTE_DEMO_TIP"])
    flag:SetPoint("TOPLEFT", 6, y)
    if draft.synthetic then
        flag:SetBackdropBorderColor(0.95, 0.53, 0, 1)
        flag.text:SetTextColor(0.95, 0.53, 0)
    end
    y = y - 34

    -- The routes in it
    y = Heading(content, y, L["ROUTE_ROUTES"])
    if #draft.routes == 0 then y = Note(content, y, L["ROUTE_NO_ROUTES_YET"], COLORS.textMuted) end
    for _, route in ipairs(draft.routes) do
        local _, problems = Editor:ValidateRoute(view.packageId, route.routeId)
        local title = content:CreateFontString(nil, "OVERLAY")
        title:SetFont(QM:GetFont(), FONT_SIZES.normal, "")
        title:SetPoint("TOPLEFT", 6, y - 2)
        title:SetPoint("RIGHT", content, "RIGHT", -150, 0)
        title:SetJustifyH("LEFT")
        title:SetWordWrap(false)
        local detail = string.format("%s  |cFF888888%d %s · %d-%d|r", Truncate(route.name or route.routeId, 30),
            #route.steps, L["ROUTE_STEPS"], route.levelMin or 1, route.levelMax or 60)
        if problems > 0 then detail = detail .. "  |cFFF25959" .. string.format(L["ROUTE_STEP_INVALID"], problems) .. "|r" end
        title:SetText(detail)
        Colour(title, COLORS.textWhite)
        local open = SmallButton(content, 66, L["ROUTE_EDIT"], function() Studio:Select(nil, route.routeId, nil) end)
        open:SetPoint("TOPRIGHT", content, "TOPRIGHT", -76, y)
        local settings = SmallButton(content, 66, L["STUDIO_SETTINGS"], function()
            Studio:Select(nil, route.routeId, nil)
            view.page = "route"
        end, L["STUDIO_ROUTE_SETTINGS"])
        settings:SetPoint("TOPRIGHT", content, "TOPRIGHT", -6, y)
        y = y - 26
    end

    -- A new route
    y = Heading(content, y - 4, L["ROUTE_NEW_ROUTE"])
    holder, y = Field(content, y, 200, L["ROUTE_NEW_ROUTE_ID"], newRoute.id, function(text) newRoute.id = text end)
    holder, y = Field(content, y, 200, L["ROUTE_NEW_PACKAGE_NAME"], newRoute.name, function(text) newRoute.name = text end)
    local make = SmallButton(content, 160, L["ROUTE_NEW_ROUTE"], function()
        Studio:CreateRoute(newRoute.id, newRoute.name ~= "" and newRoute.name or newRoute.id)
    end)
    make:SetPoint("TOPLEFT", 6, y)
    y = y - 34

    -- Sharing it, and the one thing on this page that cannot be undone
    local export = SmallButton(content, 120, L["ROUTE_EXPORT"], function() Studio:ExportDraft() end, L["ROUTE_EXPORT_DESC"])
    export:SetPoint("TOPLEFT", 6, y)
    local remove = SmallButton(content, 150, L["STUDIO_DELETE_DRAFT"], function() Studio:DeleteDraft() end, nil, true)
    remove:SetPoint("LEFT", export, "RIGHT", 8, 0)
    y = y - 28
    if view.routeId then
        local back = SmallButton(content, 150, L["STUDIO_BACK"], function() Studio:ShowPage(nil) end)
        back:SetPoint("TOPLEFT", 6, y)
        y = y - 28
    end
    return -y + 10
end

function Studio:DrawRoutePage(content, width)
    local route = Editor:GetRoute(view.packageId, view.routeId)
    local y = -2
    if not route then return 10 end
    local holder
    y = Heading(content, y, L["STUDIO_ROUTE_SETTINGS"])
    y = Note(content, y, string.format(L["STUDIO_ID"], route.routeId), COLORS.textMuted)
    local function RouteField(label, name, fieldWidth)
        holder, y = Field(content, y, fieldWidth or 220, label, route[name], function(text)
            local ok, err = Studio:SetRouteField(name, text)
            if not ok then return err end
        end)
    end
    RouteField(L["ROUTE_NEW_PACKAGE_NAME"], "name")
    RouteField(L["STUDIO_DESCRIPTION"], "description", math.max(220, width - 60))
    RouteField(L["STUDIO_LEVEL_FROM"], "levelMin", 70)
    RouteField(L["STUDIO_LEVEL_TO"], "levelMax", 70)
    y = Note(content, y, L["STUDIO_LEVEL_HINT"], COLORS.textMuted)
    y = ChoiceRow(content, y, L["STUDIO_FACTION"], {
        {value = "", label = L["STUDIO_FACTION_BOTH"]},
        {value = "Alliance", label = FACTION_ALLIANCE or "Alliance"},
        {value = "Horde", label = FACTION_HORDE or "Horde"},
    }, route.faction or "", function(value) Studio:SetRouteField("faction", value) end, 3)
    y = y - 6
    local back = SmallButton(content, 150, L["STUDIO_BACK"], function() Studio:ShowPage(nil) end)
    back:SetPoint("TOPLEFT", 6, y)
    local copy = SmallButton(content, 130, L["STUDIO_COPY_ROUTE"], function() Studio:DuplicateRoute() end)
    copy:SetPoint("LEFT", back, "RIGHT", 8, 0)
    local remove = SmallButton(content, 130, L["STUDIO_DELETE_ROUTE"], function() Studio:DeleteRoute() end, nil, true)
    remove:SetPoint("LEFT", copy, "RIGHT", 8, 0)
    y = y - 30
    return -y + 10
end

function Studio:DrawStart(content, width)
    local y = -2
    local holder
    y = Heading(content, y, L["STUDIO_NEW_DRAFT"])
    y = Note(content, y, L["STUDIO_START_HINT"], COLORS.textGray)
    holder, y = Field(content, y, 240, L["ROUTE_NEW_PACKAGE_ID"], newDraft.id, function(text) newDraft.id = text end)
    holder, y = Field(content, y, 240, L["ROUTE_NEW_PACKAGE_NAME"], newDraft.name, function(text) newDraft.name = text end)
    local make = SmallButton(content, 160, L["ROUTE_NEW_PACKAGE"], function()
        Studio:CreateDraft(newDraft.id, newDraft.name ~= "" and newDraft.name or newDraft.id)
    end)
    make:SetPoint("TOPLEFT", 6, y)
    y = y - 34

    -- Installed routes, to edit a copy of
    local installed = Library:All()
    local shown = {}
    for _, entry in ipairs(installed) do
        if entry.packageId ~= Studio.PREVIEW_ID then shown[#shown + 1] = entry end
    end
    if #shown > 0 then
        y = Heading(content, y, L["STUDIO_INSTALLED"])
        y = Note(content, y, L["STUDIO_INSTALLED_HINT"], COLORS.textMuted)
        for _, entry in ipairs(shown) do
            local title = content:CreateFontString(nil, "OVERLAY")
            title:SetFont(QM:GetFont(), FONT_SIZES.small, "")
            title:SetPoint("TOPLEFT", 6, y - 4)
            title:SetPoint("RIGHT", content, "RIGHT", -110, 0)
            title:SetJustifyH("LEFT")
            title:SetWordWrap(false)
            title:SetText(string.format("%s  |cFF888888v%d|r", Truncate(entry.package.name or entry.packageId, 40),
                entry.package.contentVersion or 1))
            Colour(title, COLORS.textWhite)
            local adopt = SmallButton(content, 96, L["STUDIO_EDIT_COPY"], function() Studio:AdoptInstalled(entry.packageId) end)
            adopt:SetPoint("TOPRIGHT", content, "TOPRIGHT", -6, y)
            y = y - 24
        end
    end
    return -y + 10
end

-- ----------------------------------------------------------------------------
-- Right: how it shows and how it finishes, and what the last check found
-- ----------------------------------------------------------------------------

function Studio:PreviewLines(step)
    local lines = {}
    if not step then return lines end
    local engine = Routes.Engine
    local label = engine and engine.StepLabel and engine:StepLabel(step) or (step.text or "")
    lines[#lines + 1] = {L["STUDIO_IN_TRACKER"], "heading"}
    lines[#lines + 1] = {Studio.KindLabel(step.kind) .. ": " .. tostring(label), "white"}
    lines[#lines + 1] = {L["STUDIO_FINISHES"], "heading"}
    if Schema.StepAutoDetects(step) then
        lines[#lines + 1] = {L["ROUTE_AUTO_DETECTED"], "good"}
    else
        lines[#lines + 1] = {L["ROUTE_MANUAL_HINT"], "blue"}
    end
    for _, cond in ipairs(step.completeWhen or {}) do lines[#lines + 1] = {"• " .. Studio.ConditionText(cond), "gray"} end
    if step.requires and #step.requires > 0 then
        lines[#lines + 1] = {L["STUDIO_REQUIRES"], "heading"}
        for _, cond in ipairs(step.requires) do lines[#lines + 1] = {"• " .. Studio.ConditionText(cond), "gray"} end
    end
    if step.branch and #step.branch > 0 then
        lines[#lines + 1] = {L["STUDIO_BRANCHES"], "heading"}
        for _, branch in ipairs(step.branch) do
            local at = StepIndex(branch.target)
            local words = {}
            for _, cond in ipairs(branch.when or {}) do words[#words + 1] = Studio.ConditionText(cond) end
            lines[#lines + 1] = {string.format("-> %s %s: %s", L["ROUTE_STEP"], tostring(at or branch.target),
                #words > 0 and table.concat(words, "; ") or L["STUDIO_BRANCH_ALWAYS"]), "gray"}
        end
    end
    lines[#lines + 1] = {L["STUDIO_PROBLEMS"], "heading"}
    local ok, problems = Editor:ValidateStep(view.packageId, view.routeId, step.stepId)
    if ok or not problems or #problems == 0 then
        lines[#lines + 1] = {L["STUDIO_NO_PROBLEMS"], "good"}
    else
        for _, problem in ipairs(problems) do lines[#lines + 1] = {"• " .. tostring(problem), "error"} end
    end
    local newest = Studio.NewestNeeded(step)
    if newest then lines[#lines + 1] = {string.format(L["STUDIO_NEEDS_VERSION"], newest), "blue"} end
    return lines
end

function Studio:DrawPreview(content, y)
    local colours = {heading = COLORS.gold, white = COLORS.textWhite, good = COLORS.enabled, blue = COLORS.blue,
        gray = COLORS.textGray, error = COLORS.error, warning = WARNING}
    local function Lines(list)
        for _, line in ipairs(list) do
            if line[2] == "heading" then y = Heading(content, y, line[1])
            else y = Note(content, y, line[1], colours[line[2]] or COLORS.textGray) end
        end
    end
    Lines(self:CheckLines())
    local step = not view.page and Editor:GetStep(view.packageId, view.routeId, view.stepId)
    if step then
        y = Heading(content, y, L["STUDIO_PREVIEW"])
        Lines(self:PreviewLines(step))
    elseif not view.packageId then
        y = Note(content, y, L["STUDIO_DESC"], COLORS.textGray)
    end
    return y
end

-- ----------------------------------------------------------------------------
-- Drawing it all
-- ----------------------------------------------------------------------------

function Studio:Draw()
    if not Frame then return end
    -- a draft or route that went away (deleted, or removed elsewhere)
    if view.packageId and not Editor:GetDraft(view.packageId) then
        view.packageId, view.routeId, view.stepId, view.page = nil, nil, nil, nil
    end
    if view.routeId and not Editor:GetRoute(view.packageId, view.routeId) then view.routeId, view.stepId = nil, nil end
    if view.stepId and not Editor:GetStep(view.packageId, view.routeId, view.stepId) then view.stepId = nil end
    if view.page == "route" and not view.routeId then view.page = view.packageId and "draft" or nil end

    local three = self:Layout()
    local draft = view.packageId and Editor:GetDraft(view.packageId)
    local route = view.routeId and Editor:GetRoute(view.packageId, view.routeId)
    Frame.draftPick.text:SetText(Truncate(draft and (draft.name or draft.packageId) or L["STUDIO_DRAFT"], 26) .. "  v")
    Frame.routePick.text:SetText(Truncate(route and (route.name or route.routeId) or L["STUDIO_ROUTE"], 22) .. "  v")
    local recording = route and Author:IsRecording(view.packageId, view.routeId)
    Frame.record.text:SetText(recording and ("|cFFFF4444o|r " .. L["ROUTE_REC_STOP"]) or L["ROUTE_REC_START"])
    for _, b in ipairs({Frame.record, Frame.test}) do
        b:SetAlpha(route and 1 or 0.4)
        b:EnableMouse(route and true or false)
    end
    for _, b in ipairs({Frame.check, Frame.publish, Frame.export, Frame.routePick}) do
        b:SetAlpha(draft and 1 or 0.4)
        b:EnableMouse(draft and true or false)
    end

    for _, pane in ipairs({Frame.left, Frame.middle, Frame.right}) do Clear(pane.content) end
    local leftWidth = Frame.left.scroll:GetWidth()
    local midWidth = Frame.middle.scroll:GetWidth()
    Frame.left.content:SetWidth(leftWidth)
    Frame.middle.content:SetWidth(midWidth)

    -- left
    if route then
        Frame.left.content:SetHeight(self:DrawSteps(Frame.left.content, leftWidth))
    else
        Frame.left.content:SetHeight(self:DrawLists(Frame.left.content, leftWidth))
    end
    -- middle
    local height
    if not draft then
        height = self:DrawStart(Frame.middle.content, midWidth)
    elseif view.page == "draft" or not route then
        height = self:DrawDraftPage(Frame.middle.content, midWidth)
    elseif view.page == "route" then
        height = self:DrawRoutePage(Frame.middle.content, midWidth)
    else
        height = self:DrawForm(Frame.middle.content, midWidth)
    end
    -- right, or under the middle
    if three then
        local rightWidth = Frame.right.scroll:GetWidth()
        Frame.right.content:SetWidth(rightWidth)
        Frame.right.content:SetHeight(-self:DrawPreview(Frame.right.content, -2) + 10)
    else
        height = -self:DrawPreview(Frame.middle.content, -height - 6) + 10
    end
    Frame.middle.content:SetHeight(height)
end

-- ============================================================================
-- Show / hide
-- ============================================================================

function Studio:Show(packageId, routeId)
    if not UI then
        print("|cFFFF4444QuestMaster:|r " .. L["STUDIO_NEEDS_EDITOR"])
        return
    end
    local frame = BuildFrame()
    local settings = Settings()
    if settings.studioPoint then
        frame:ClearAllPoints()
        frame:SetPoint(settings.studioPoint, UIParent, settings.studioRelPoint or settings.studioPoint,
            settings.studioX or 0, settings.studioY or 0)
    end
    if packageId then
        view.packageId, view.routeId, view.stepId, view.page = packageId, routeId, nil, nil
    elseif not view.packageId and settings.studioPackageId and Editor:GetDraft(settings.studioPackageId) then
        view.packageId, view.routeId = settings.studioPackageId, settings.studioRouteId
    end
    if view.packageId and not view.routeId then
        local draft = Editor:GetDraft(view.packageId)
        local first = draft and draft.routes and draft.routes[1]
        view.routeId = first and first.routeId or nil
    end
    frame:Show()
    self:Draw()
end

function Studio:Hide()
    if Frame then Frame:Hide() end
end

function Studio:Toggle(packageId, routeId)
    if Frame and Frame:IsShown() and not packageId then self:Hide() else self:Show(packageId, routeId) end
end

function Studio:IsShown()
    return Frame ~= nil and Frame:IsShown()
end

-- The window itself (nil until first shown)
function Studio:Window() return Frame end

-- The library changed underneath (a publish, an import): draw again
if Library and Library.OnChanged then
    Library:OnChanged("routeStudio", function() Studio:RedrawSoon() end)
end
