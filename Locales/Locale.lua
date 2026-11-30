--[[
    QuestMaster Locale Manager
    --------------------------
    Loads every translation into its own table and merges the selected one into
    the single live table (QM.L) that all modules hold a reference to.

    The live table is never replaced, only refilled, because modules capture it
    once at load time (`local L = QM.L`). Refilling in place keeps those
    references valid.

    Language selection order:
      1. the language saved in the profile (Options -> General)
      2. "auto" -> the game client language
      3. English, if the chosen language has no table
]]

local addonName, QM = ...

-- Per-language string tables, filled by the individual locale files
QM.locales = QM.locales or {}

-- Live table used by every module.
-- The __index fallback guarantees an undefined key never returns nil, which
-- would otherwise crash any string concatenation using it.
QM.L = setmetatable({}, {
    __index = function(_, key)
        return tostring(key)
    end,
})

-- Languages offered in the settings dropdown (labels shown natively)
QM.SUPPORTED_LOCALES = {
    { code = "auto", label = "Automatic (game client)" },
    { code = "enUS", label = "English" },
    { code = "deDE", label = "Deutsch" },
    { code = "frFR", label = "Français" },
    { code = "esES", label = "Español" },
    { code = "ptBR", label = "Português" },
    { code = "itIT", label = "Italiano" },
    -- "latin" is shown when the client has no font for that script
    { code = "ruRU", label = "Русский",  latin = "Russian" },
    { code = "zhCN", label = "简体中文",  latin = "Chinese (Simplified)" },
    { code = "zhTW", label = "繁體中文",  latin = "Chinese (Traditional)" },
    { code = "koKR", label = "한국어",    latin = "Korean" },
}

-- ============================================================================
-- Fonts
-- The default WoW font (FRIZQT__.TTF) has no Cyrillic or CJK glyphs, so those
-- languages render as empty boxes unless a font that covers the script is used.
-- ============================================================================

local DEFAULT_FONT = "Fonts\\FRIZQT__.TTF"

QM.LOCALE_FONTS = {
    ruRU = "Fonts\\FRIZQT___CYR.TTF",
    zhCN = "Fonts\\ARKai_T.ttf",
    zhTW = "Fonts\\bLEI00D.TTF",
    koKR = "Fonts\\2002.TTF",
}

local fontProbe
local fontAvailable = {}

-- A client only ships the font files it needs, so never assume one exists:
-- apply it to a throwaway FontString and check the path actually took.
local function CanUseFont(path)
    if fontAvailable[path] ~= nil then
        return fontAvailable[path]
    end

    if not fontProbe then
        local holder = CreateFrame("Frame")
        holder:Hide()
        fontProbe = holder:CreateFontString(nil, "ARTWORK")
    end

    local ok = pcall(function()
        fontProbe:SetFont(path, 12, "")
    end)
    if ok then
        local applied = fontProbe:GetFont()
        ok = (applied ~= nil) and (strlower(applied) == strlower(path))
    end

    fontAvailable[path] = ok
    return ok
end

-- Font that can render the given language, falling back to the client's own
-- font (which always covers the client language) and finally to the default.
function QM:GetFontForLocale(code)
    local want = QM.LOCALE_FONTS[code or ""]
    if want and CanUseFont(want) then
        return want
    end

    if GameFontNormal then
        local clientFont = GameFontNormal:GetFont()
        if clientFont then
            return clientFont
        end
    end

    return DEFAULT_FONT
end

-- ============================================================================
-- The font the player picks (Settings > General > Theme > Font)
-- ============================================================================
-- "Automatic" (recommended) is the font for the language, as above. The
-- others: every font the game itself brings, and the fonts other addons
-- share through LibSharedMedia (SharedMedia, ElvUI, Details...). Only those
-- this client really has are offered (CanUseFont), and one that cannot show
-- the language in use gives way to the automatic one rather than drawing
-- boxes.
--
-- Which game font shows which script is LibSharedMedia's own table (checked
-- with DejaVu's langcover and FontForge): "latin" there means German,
-- French, Spanish, Italian, Portuguese too - the Cyrillic Friz lacks é, ö
-- and the like, the traditional Chinese fonts lack them as well.

local SCRIPT_OF = {ruRU = "cyrillic", zhCN = "zhCN", zhTW = "zhTW", koKR = "koKR"}

local L_, CY, CN, TW, KR = "latin", "cyrillic", "zhCN", "zhTW", "koKR"
local function Scripts(...)
    local set = {}
    for _, script in ipairs({...}) do set[script] = true end
    return set
end

QM.FONT_CHOICES = {
    {key = "auto"},
    {key = "friz",        label = "Friz Quadrata",               path = "Fonts\\FRIZQT__.TTF",     scripts = Scripts(L_)},
    {key = "frizcyr",     label = "Friz Quadrata (Cyrillic)",    path = "Fonts\\FRIZQT___CYR.TTF", scripts = Scripts(CY)},
    {key = "arialn",      label = "Arial Narrow",                path = "Fonts\\ARIALN.TTF",       scripts = Scripts(L_, CY)},
    {key = "skurri",      label = "Skurri",                      path = "Fonts\\SKURRI.TTF",       scripts = Scripts(L_)},
    {key = "skurricyr",   label = "Skurri (Cyrillic)",           path = "Fonts\\SKURRI_CYR.TTF",   scripts = Scripts(L_, CY)},
    {key = "morpheus",    label = "Morpheus",                    path = "Fonts\\MORPHEUS.TTF",     scripts = Scripts(L_)},
    {key = "morpheuscyr", label = "Morpheus (Cyrillic)",         path = "Fonts\\MORPHEUS_CYR.TTF", scripts = Scripts(L_, CY)},
    {key = "nimrod",      label = "Nimrod MT",                   path = "Fonts\\NIM_____.ttf",     scripts = Scripts(L_, CY)},
    {key = "mok",         label = "MoK",                         path = "Fonts\\K_Pagetext.TTF",   scripts = Scripts(L_, CY, KR)},
    {key = "k2002",       label = "2002",                        path = "Fonts\\2002.TTF",         scripts = Scripts(L_, CY, KR)},
    {key = "k2002b",      label = "2002 Bold",                   path = "Fonts\\2002B.TTF",        scripts = Scripts(L_, CY, KR)},
    {key = "kdamage",     label = "YDIWingsM",                   path = "Fonts\\K_Damage.TTF",     scripts = Scripts(CY, KR)},
    {key = "arhei",       label = "AR Crystalzcuhei",            path = "Fonts\\ARHei.ttf",        scripts = Scripts(L_, CY, CN, TW)},
    {key = "arkai",       label = "AR Zhongkai",                 path = "Fonts\\ARKai_T.ttf",      scripts = Scripts(L_, CY, CN, TW)},
    {key = "arkaic",      label = "AR Zhongkai (Combat)",        path = "Fonts\\ARKai_C.ttf",      scripts = Scripts(L_, CY, CN, TW)},
    {key = "bhei00",      label = "AR Heiti2 Medium",            path = "Fonts\\bHEI00M.ttf",      scripts = Scripts(TW)},
    {key = "bhei01",      label = "AR Heiti2 Bold",              path = "Fonts\\bHEI01B.ttf",      scripts = Scripts(TW)},
    {key = "bkai",        label = "AR Kaiti Medium",             path = "Fonts\\bKAI00M.ttf",      scripts = Scripts(TW)},
    {key = "blei",        label = "AR Leisu Demi",               path = "Fonts\\bLEI00D.ttf",      scripts = Scripts(TW)},
}
local FONT_BY_KEY = {}
for _, choice in ipairs(QM.FONT_CHOICES) do FONT_BY_KEY[choice.key] = choice end

-- Fonts other addons share (LibSharedMedia), keyed "lsm:<name>". Which
-- scripts they cover is not known: Latin, and on a Russian, Chinese or
-- Korean client also its own - LibSharedMedia only takes fonts there that
-- are flagged for the client's glyphs.
local function SharedFonts()
    local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
    local fonts = LSM and LSM.HashTable and LSM:HashTable("font")
    if type(fonts) ~= "table" then return {} end
    local known = {}
    for _, choice in ipairs(QM.FONT_CHOICES) do
        if choice.path then known[strlower(choice.path)] = true end
    end
    local client = SCRIPT_OF[(GetLocale and GetLocale()) or ""]
    local list = {}
    for name, path in pairs(fonts) do
        if type(name) == "string" and type(path) == "string" and path ~= "" and not known[strlower(path)] then
            local scripts = Scripts(L_)
            if client then scripts[client] = true end
            list[#list + 1] = {key = "lsm:" .. name, label = name, path = path, scripts = scripts, shared = true}
        end
    end
    table.sort(list, function(a, b) return a.label:lower() < b.label:lower() end)
    return list
end

local function Choice(key)
    if type(key) ~= "string" then return nil end
    if FONT_BY_KEY[key] then return FONT_BY_KEY[key] end
    if key:sub(1, 4) == "lsm:" then
        for _, choice in ipairs(SharedFonts()) do
            if choice.key == key then return choice end
        end
    end
    return nil
end

-- Can this font show that language?
function QM:FontCovers(key, code)
    local choice = Choice(key)
    if not choice or not choice.path then return true end   -- automatic covers everything
    return choice.scripts[SCRIPT_OF[code or ""] or "latin"] == true
end

-- The font picked for this language, or nil for the automatic one
function QM:ChosenFont(code)
    local key = QM.db and QM.db.profile and QM.db.profile.font
    local choice = Choice(key)
    if not (choice and choice.path) then return nil end
    if not CanUseFont(choice.path) then return nil end      -- not on this client (or that addon is gone)
    if not QM:FontCovers(key, code) then return nil end     -- would draw boxes
    return choice.path
end

-- For the settings: the fonts this client has - the game's, then the shared
-- ones - each marked when it cannot show the language in use. The name is
-- shown in the font itself, the note beside it in the normal one: a Chinese
-- font has no "ü" for "nicht für diese Sprache".
function QM:FontChoices()
    local list = {}
    local function Add(choice, shared)
        if not CanUseFont(choice.path) then return end
        local notes = {}
        if shared then notes[#notes + 1] = "|cFF7FB2FF(" .. QM.L["FONT_SHARED"] .. ")|r" end
        if not QM:FontCovers(choice.key, QM.activeLocale) then
            notes[#notes + 1] = "|cFF888888(" .. QM.L["FONT_NOT_FOR_LANGUAGE"] .. ")|r"
        end
        list[#list + 1] = {value = choice.key, text = choice.label, font = choice.path,
            note = #notes > 0 and table.concat(notes, " ") or nil}
    end
    list[1] = {value = "auto", text = QM.L["FONT_AUTO"]}
    for _, choice in ipairs(QM.FONT_CHOICES) do
        if choice.path then Add(choice) end
    end
    for _, choice in ipairs(SharedFonts()) do Add(choice, true) end
    return list
end

function QM:SetFontChoice(key)
    if not (QM.db and QM.db.profile) then return end
    local old = QM.GetFont and QM:GetFont()
    QM.db.profile.font = key or "auto"
    QM._activeFont = nil
    if QM.RefreshLocalizedUI then QM:RefreshLocalizedUI() end
    -- 2.66.0: what exists already; it kept the old font until a reload
    if QM.UI and QM.UI.RefreshFonts and QM.GetFont then QM.UI.RefreshFonts(old, QM:GetFont()) end
end

-- Font for the language currently in use - the one picked, where it can show
-- the language. Call this instead of hardcoding a font path, so switching
-- language also switches to a font that can show it.
function QM:GetFont()
    if not QM._activeFont then
        QM._activeFont = QM:ChosenFont(QM.activeLocale) or QM:GetFontForLocale(QM.activeLocale)
    end
    return QM._activeFont
end

-- True when the script of that language can actually be displayed
function QM:CanDisplayLocale(code)
    local want = QM.LOCALE_FONTS[code or ""]
    if not want then
        return true  -- Latin script, always fine
    end
    return CanUseFont(want)
end

-- Turn a stored setting into a language that actually has a table
function QM:ResolveLocale(code)
    if (not code) or code == "auto" then
        code = GetLocale()
        if code == "esMX" then code = "esES" end
    end
    if not QM.locales[code] then
        code = "enUS"
    end
    return code
end

-- Refill QM.L: English base first, then the selected language on top, so a
-- language that is missing a string transparently falls back to English.
function QM:ApplyLocale(code)
    code = QM:ResolveLocale(code)

    local L = QM.L
    wipe(L)

    for k, v in pairs(QM.locales.enUS or {}) do
        L[k] = v
    end

    if code ~= "enUS" then
        for k, v in pairs(QM.locales[code] or {}) do
            L[k] = v
        end
    end

    QM.activeLocale = code
    QM._activeFont = nil  -- re-resolve on next QM:GetFont()
    -- The key binding list names its entries in the new language too
    if QM.ApplyBindingNames then QM:ApplyBindingNames() end
    return code
end
