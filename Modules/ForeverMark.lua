--[[
    QuestMaster - "new in WoW Forever" (2.87.0)
    -------------------------------------------
    The idea from Polestar (fitzforge/polestar, its "New in Forever" mark); the
    code and the list are QuestMaster's own: QMData.foreverQuestIds
    (Database\Forever\ForeverQuests.lua, generated from our two QuestieDB data
    sets - the quests WoW Forever has that Classic has not).

    A small blue sparkle after such a quest's name in the tracker, and a line
    "New in WoW Forever" in the map's quest giver tooltip. Clients without
    Forever's data have no list: nothing shows there.

    Settings > General, Tooltips card: "Mark WoW Forever's own quests"
    (tooltips.foreverMark).
    Nothing here has been seen in a game client.
]]

local addonName, QM = ...

QM.FOREVER_MARK_TEXTURE = "Interface\\AddOns\\QuestMaster\\Media\\Icons\\spark"

function QM:IsForeverQuest(questId)
    local list = _G.QMData and _G.QMData.foreverQuestIds
    return type(questId) == "number" and list ~= nil and list[questId] == true
end

function QM:ForeverMarkOn()
    local t = self.db and self.db.profile and self.db.profile.tooltips
    return not (t and t.foreverMark == false)
end

-- " <sparkle>" after the name, or ""
function QM:ForeverMark(questId, size)
    if not (self:ForeverMarkOn() and self:IsForeverQuest(questId)) then return "" end
    size = size or 12
    return string.format(" |T%s:%d:%d:0:0:64:64:0:64:0:64:102:204:255|t", QM.FOREVER_MARK_TEXTURE, size, size)
end
