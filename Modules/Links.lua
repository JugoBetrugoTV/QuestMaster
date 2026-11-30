--[[
    QuestMaster links
    -----------------
    Where the author and the community are: Twitch, Discord, PayPal. They sit
    as three small symbols at the top of the settings window (Modules\Options
    .lua); a click shows the link in a box to copy - a WoW addon cannot open a
    browser.

    One place for the addresses: change them here and nowhere else. An entry
    with no address is not shown.

    Order = the order of the symbols, left to right.

    Links that are not symbols in the header - the addon's own page - are in
    QM.PageLinks (shown by the community box).
]]

local addonName, QM = ...

-- The people who helped, and what each did. This list only grows: a new
-- helper is added at the end (with their words in every language); nobody is
-- ever taken out. The news page shows all of it, every time (a test holds the
-- names that are in it now).
QM.HELPERS = {
    {name = "SushiCode",             what = "HELPER_SUSHICODE"},
    {name = "Crutchie",              what = "HELPER_CRUTCHIE"},
    {name = "Nerdizio",              what = "HELPER_NERDIZIO"},
    {name = "Spacesoulx",            what = "HELPER_SPACESOULX"},
    {name = "Eyhz",                  what = "HELPER_EYHZ"},
    {name = "Zakarume",              what = "HELPER_ZAKARUME"},
    {name = "archmagethews",         what = "HELPER_ARCHMAGETHEWS"},
    {name = "user_dohsyrh8mnwht82g", what = "HELPER_DOHSYRH"},
    {name = "Aimsane",               what = "HELPER_AIMSANE"},
    {name = "Samnthar",              what = "HELPER_SAMNTHAR"},
    {name = "user_wdsuryt12mpog9k6", what = "HELPER_WDSURYT"},
    {name = "dooptydoo90x",          what = "HELPER_DOOPTYDOO"},
    {name = "DrShadowFaux",          what = "HELPER_SHADOWFAUX"},
    {name = "minimalmilktea",        what = "HELPER_MINIMALMILKTEA"},
    {name = "AlteredIgor",           what = "HELPER_ALTEREDIGOR"},
    {name = "Tugaman_",              what = "HELPER_TUGAMAN"},
    {name = "Thews",                 what = "HELPER_THEWS"},
    {name = "SilentCipherX",         what = "HELPER_SILENTCIPHERX"},
    {name = "Micland",               what = "HELPER_MICLAND"},
    {name = "IrishBelle",            what = "HELPER_IRISHBELLE"},
    {name = "themadtux",             what = "HELPER_THEMADTUX"},
    {name = "Naij0",                 what = "HELPER_NAIJ0"},
    {name = "Mazz_0690",             what = "HELPER_MAZZ"},
    {name = "akimtda",               what = "HELPER_AKIMTDA"},
    {name = "shamus150",             what = "HELPER_SHAMUS"},
    {name = "RiskyVector",           what = "HELPER_RISKYVECTOR"},
    {name = "Urzoth5822",            what = "HELPER_URZOTH"},
    {name = "Lokir",                 what = "HELPER_LOKIR"},
    {name = "mondsoldat [PoE]",      what = "HELPER_MONDSOLDAT"},
    {name = "Alex21xx",              what = "HELPER_ALEX"},
    {name = "netguru2k",             what = "HELPER_NETGURU"},
    {name = "GingerZ",               what = "HELPER_GINGERZ"},
    {name = "Borner112",             what = "HELPER_BORNER"},
    {name = "Martinfort",            what = "HELPER_MARTINFORT"},
    {name = "rinnegan10",            what = "HELPER_RINNEGAN"},
    {name = "Venatoris",             what = "HELPER_VENATORIS"},
    {name = "user_t9iqhw0y7ur9yc1j", what = "HELPER_T9IQHW"},
    {name = "Squape",                what = "HELPER_SQUAPE"},
    {name = "Lymn",                  what = "HELPER_LYMN"},
    {name = "TrizzirT",              what = "HELPER_TRIZZIRT"},
    {name = "user_4pkxjvgli68nh2y0", what = "HELPER_4PKX"},
    {name = "whit2k",                what = "HELPER_WHIT2K"},
    {name = "Wraith12",              what = "HELPER_WRAITH12"},
    {name = "user_7uhearuv9fgkiwaq", what = "HELPER_7UHEAR"},
    {name = "TheSunnyMachine",       what = "HELPER_SUNNY"},
    {name = "user_zu58olauwmljfsfs", what = "HELPER_ZU58"},
    {name = "carolina__dog",         what = "HELPER_CAROLINA"},
    {name = "BearKlon82",            what = "HELPER_BEARKLON"},
    {name = "user_avy21sv1l0h67zb1", what = "HELPER_AVY21"},
    {name = "user_pt3das9h27rpwzxi", what = "HELPER_PT3DAS"},
    {name = "proender",              what = "HELPER_PROENDER"},
    {name = "nexitem",               what = "HELPER_NEXITEM"},
    {name = "user_hkxliotaeg0bwbf981330", what = "HELPER_HKXLIO"},
}

QM.SocialLinks = {
    {key = "twitch",  icon = "twitch",  label = "TWITCH",  url = "https://www.twitch.tv/jugobetrugotv"},
    {key = "discord", icon = "discord", label = "DISCORD", url = "https://discord.gg/rv2BsbE"},
    {key = "paypal",  icon = "paypal",  label = "PAYPAL",  url = "https://www.paypal.com/paypalme/jugobetrugotv",
        desc = "PAYPAL_DESC"},
}

-- Where the addon lives: not a symbol in the settings header, a link the
-- community box offers. 3.24.0: downloads on Wago, bug reports on GitHub
QM.PageLinks = {
    {key = "wago",   label = "Wago",   url = "https://addons.wago.io/addons/quest-master"},
    {key = "github", label = "GitHub", url = "https://github.com/JugoBetrugoTV/QuestMaster/issues"},
    -- Where the voice packs are, one page each (Community:ShowVoiceLinks). 3.25.0: their newest
    -- GitHub release - their files are too large for Wago so far. The
    -- label is a text's key: the link window names the pack with it.
    {key = "voicesShared",   label = "VOICE_LINK_SHARED",   url = "https://github.com/JugoBetrugoTV/QuestMaster_Voices_Shared/releases/latest"},
    {key = "voicesAlliance", label = "VOICE_LINK_ALLIANCE", url = "https://github.com/JugoBetrugoTV/QuestMaster_Voices_Alliance/releases/latest"},
    {key = "voicesHorde",    label = "VOICE_LINK_HORDE",    url = "https://github.com/JugoBetrugoTV/QuestMaster_Voices_Horde/releases/latest"},
    {key = "voicesGossip",   label = "VOICE_LINK_GOSSIP",   url = "https://github.com/JugoBetrugoTV/QuestMaster_Voices_Gossip/releases/latest"},
    -- 2.93.0: the stories of places, books and bosses (Modules\Places.lua, Readables.lua, Bosses.lua)
    {key = "voicesPlaces",    label = "VOICE_LINK_PLACES",    url = "https://github.com/JugoBetrugoTV/QuestMaster_Voices_ZoneLore/releases/latest"},
    {key = "voicesReadables", label = "VOICE_LINK_READABLES", url = "https://github.com/JugoBetrugoTV/QuestMaster_Voices_BooksLetters/releases/latest"},
    {key = "voicesBosses",    label = "VOICE_LINK_BOSSES",    url = "https://github.com/JugoBetrugoTV/QuestMaster_Voices_BossLegends/releases/latest"},
}
