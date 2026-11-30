--[[
    QuestMaster - corpse or spirit healer? (2.88.0)
    -----------------------------------------------
    The idea from Polestar (fitzforge/polestar, its death helper); the code is
    QuestMaster's own.

    Released as a ghost, the player stands at the graveyard, by its spirit
    healer. One line in the chat compares the two ways back:
      the corpse        how far (the game's corpse place, QuestMaster's corpse
                        waypoint) and how long on foot, at the ghost's own speed
                        (GetUnitSpeed's run speed)
      the spirit healer resurrection sickness (Classic's rule: none up to level
                        10, a minute per level above it, ten minutes from level
                        20) and a quarter of the gear's durability
    and says which is quicker. The corpse waypoint (QuestMaster.lua) is not
    touched: the arrow keeps leading to the corpse.

    Settings > Statistics, the reminders' card: "Corpse or spirit healer" (reminders.deathAdvice).
    Nothing here has been seen in a game client.
]]

local addonName, QM = ...
local L = QM.L

local D = {}
QM.DeathHelper = D

D.WALK_SPEED = 7          -- yards a second, when the game does not say
D.MARGIN = 60             -- the spirit healer only when the run is this much longer than the sickness

function D:IsOn()
    local r = QM.db and QM.db.profile and QM.db.profile.reminders
    return not (r and r.deathAdvice == false)
end

-- Resurrection sickness in seconds at a level (Classic's rule)
function D.Sickness(level)
    level = tonumber(level) or 1
    if level <= 10 then return 0 end
    if level < 20 then return (level - 10) * 60 end
    return 600
end

function D:Speed()
    if _G.GetUnitSpeed then
        local ok, _, run = pcall(_G.GetUnitSpeed, "player")
        if ok and type(run) == "number" and run > 0 then return run end
    end
    return self.WALK_SPEED
end

function D:Corpse()
    local pos = QM.lastAlivePosition
    if not (pos and pos.x and pos.mapId) and QM.CorpsePositionFromGame then pos = QM:CorpsePositionFromGame() end
    return pos
end

-- -> advice {yards, run (s), sickness (s), pick = "corpse"|"healer"} | nil
function D:Advice()
    local pos = self:Corpse()
    if not (pos and pos.x and pos.mapId and QM.GetDistanceToPoint) then return nil end
    local yards = QM:GetDistanceToPoint(pos.x, pos.y, pos.mapId)
    if not yards then return nil end      -- another continent, a dungeon's own map: nothing to compare
    local run = yards / self:Speed()
    local sickness = self.Sickness(UnitLevel and UnitLevel("player"))
    local pick = run > sickness + self.MARGIN and "healer" or "corpse"
    return {yards = yards, run = run, sickness = sickness, pick = pick}
end

local function Minutes(seconds)
    seconds = math.floor((seconds or 0) + 0.5)
    if seconds < 60 then return string.format(L["DEATH_SECONDS"], seconds) end
    return string.format(L["DEATH_MINUTES"], math.floor(seconds / 60 + 0.5))
end
D.Minutes = Minutes

function D:Say()
    if not self:IsOn() then return false end
    if not (UnitIsGhost and UnitIsGhost("player")) then return false end
    local a = self:Advice()
    if not a then return false end
    local far = QM.FormatDistance and QM:FormatDistance(a.yards) or (math.floor(a.yards) .. " yd")
    local healer = a.sickness > 0 and string.format(L["DEATH_HEALER_SICK"], Minutes(a.sickness)) or L["DEATH_HEALER_FREE"]
    local verdict = a.pick == "healer" and L["DEATH_PICK_HEALER"] or L["DEATH_PICK_CORPSE"]
    print(L["MSG_PREFIX"] .. " " .. string.format(L["DEATH_LINE"], far, Minutes(a.run), healer) .. "  |cFFFFD200" .. verdict .. "|r")
    return true
end

function D:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local frame = CreateFrame("Frame")
    pcall(frame.RegisterEvent, frame, "PLAYER_ALIVE")
    frame:SetScript("OnEvent", function()
        -- released: a ghost now (PLAYER_ALIVE also comes for a resurrection before releasing)
        if UnitIsGhost and UnitIsGhost("player") then
            if C_Timer and C_Timer.After then
                C_Timer.After(1, function() pcall(D.Say, D) end)   -- the corpse waypoint is set by then
            else
                pcall(D.Say, D)
            end
        end
    end)
    self.frame = frame
end

D:Initialize()
