--[[
    Applies the initial language once every locale table has been loaded.

    The saved profile setting is not available yet at this point (AceDB is
    created later), so this uses the language the addon ships in. Core re-applies
    the player's own choice during initialization, a moment later.

    English rather than the client language on purpose: that is the default in
    QuestMaster.lua, and the two have to agree, otherwise everything printed
    before initialization would be in a language the player never chose.
]]

local addonName, QM = ...

-- Order: pinned in UserConfig.lua, then the client-side store (a CVar, which
-- survives even where saved variables do not), then the shipping language.
-- The saved profile is not available yet; Core applies it a moment later if it
-- holds something newer.
local forced = QM.userConfig and QM.userConfig.language
local stored = QM.Store and QM.Store:GetLanguage()

QM:ApplyLocale(forced or stored or "enUS")
