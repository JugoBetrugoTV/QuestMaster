--[[
    QuestMaster User Config
    -----------------------
    Settings that live in the addon folder instead of in the saved variables.

    Why this file exists: some clients write saved variables at logout but never
    read them back at the next login. The WoW Forever beta is one of them - and
    it is not addon-specific, every addon loses its settings there (BugGrabber's
    own session counter never gets past 1). On such a client nothing chosen in
    the options survives a reload, because there is nothing wrong with the
    writing - the reading never happens.

    Anything set here is read straight from this file every time the game starts,
    so it survives. It also wins over the options panel, which is the point: it
    is a way to pin a setting down on a client that forgets.

    Leave it untouched on a healthy client - the options panel is the better
    place there, and an entry here would override it.

    To check whether your client keeps settings at all: type /qm savecheck,
    then /reload, then /qm savecheck again. It will tell you plainly.
]]

local addonName, QM = ...

QM.userConfig = {

    -- Interface language. Remove the -- in front of the line to switch it on.
    -- One of: "auto" (follow the game client), "enUS", "deDE", "frFR", "esES",
    --         "ptBR", "itIT", "ruRU", "zhCN", "zhTW", "koKR" (English is the default)
    --
    -- language = "enUS",

}
