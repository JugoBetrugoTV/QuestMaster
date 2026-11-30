local _, QM = ...
if not (QM and QM.isForever) then return end -- only WoW Forever

--[[
    QuestMaster - corrections of the database for WoW Forever, from the
    players' "Not here" reports (Settings > Guide > Copy the "Not here" report)

    The quest data comes from QuestieDB, which was made from another version of
    the game; on Forever some NPCs stand elsewhere and some quests are not
    offered (yet). A report line names the quest, the step, the NPC, where
    QuestMaster pointed - and, once the player found the NPC after all, where
    that was ("seen: ..."). Tools\nothere_import.lua turns pasted reports into
    the lines below; every one is checked in the game before it goes in.

    spawnFixes: npcId -> {[areaId] = {{x, y}, ...}}   (0-100, like the database)
    hide:       questId -> "map" (not offered: no pin, no guide step) or true
]]

QMData = QMData or {}

QMData.spawnFixes = QMData.spawnFixes or {
}

local hide = {
}

-- Into the lists the database reads (Database\Classic\Corrections.lua made them)
QMData.blacklist = QMData.blacklist or {}
QMData.blacklist.quests = QMData.blacklist.quests or {}
for questId, how in pairs(hide) do
    if QMData.blacklist.quests[questId] == nil then QMData.blacklist.quests[questId] = how end
end
