--------------------------------------------------------------------------------
-- Cys's UI - Experience Bar
--
-- A slim, gold-edged XP bar with a rested overlay and a tooltip (XP, remaining, quest
-- log XP, rested). Move and resize it in layout mode (/cui layout). Blizzard's own
-- experience bar is hidden by the Action Bars module.
-- At level 60 there is no XP left to show, so the same bar (same spot, same size) shows a reputation instead.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local XP = {}
CUI.XPBar = XP

local floor, min, max = math.floor, math.min, math.max
local LEVEL_CAP = 60
local FLAT = "Interface\\Buttons\\WHITE8X8"

local TEXT_MODES = { "Always", "On mouseover", "Never" }

-- Colors you can pick from (click the buttons on the XP Bar page to cycle)
local PALETTE = {
    { "Purple", 0.60, 0.20, 0.80 }, { "Blue", 0.00, 0.40, 0.85 }, { "Light blue", 0.20, 0.70, 1.00 },
    { "Gold", 1.00, 0.82, 0.00 }, { "Green", 0.20, 0.75, 0.30 }, { "Orange", 1.00, 0.55, 0.10 },
    { "Red", 0.85, 0.20, 0.20 }, { "White", 0.90, 0.90, 0.90 },
}
local COLOR_DEFAULTS = { xpColor = 1, restedColor = 2, questColor = 4 } -- purple XP, blue rested, gold quests

local function DB()
    CysUIDB.xpbar = CysUIDB.xpbar or {}
    local db = CysUIDB.xpbar
    if db.show == nil then db.show = true end
    if db.textMode == nil then db.textMode = 1 end
    if db.questXP == nil then db.questXP = true end
    if db.questBar == nil then db.questBar = true end
    if db.killsText == nil then db.killsText = true end
    if db.pace == nil then db.pace = true end          -- tooltip: about when you reach level 60
    if db.atCap == nil then db.atCap = "rep" end       -- at level 60: "rep" | "hide"
    if db.repPick == nil then db.repPick = "watch" end -- "watch" (picked in the Reputation window) | "last" (last one gained)
    for k, v in pairs(COLOR_DEFAULTS) do if db[k] == nil then db[k] = v end end
    return db
end

local bar, status, rested, quest, text, text2
local questCache = 0

local function Color(key)
    local c = PALETTE[DB()[key]] or PALETTE[COLOR_DEFAULTS[key]]
    return c[2], c[3], c[4]
end

local function Hex(key)
    local r, g, b = Color(key)
    return format("|cFF%02X%02X%02X", floor(r * 255 + 0.5), floor(g * 255 + 0.5), floor(b * 255 + 0.5))
end

--------------------------------------------------------------------------------
-- Reputation (level 60)
--------------------------------------------------------------------------------
-- Hated and Hostile red, Unfriendly orange, Neutral yellow, Friendly green, Honored teal, Revered blue, Exalted purple
local STANDING = {
    { 0.75, 0.15, 0.15 }, { 0.80, 0.22, 0.18 }, { 0.85, 0.45, 0.15 }, { 0.78, 0.62, 0.12 },
    { 0.22, 0.62, 0.25 }, { 0.12, 0.60, 0.52 }, { 0.15, 0.45, 0.85 }, { 0.60, 0.28, 0.80 },
}
local GUILD_FACTION = 1168 -- goes up along with everything else, so it never counts as the last one you gained
local standingOf, startedAt = {}, {} -- [factionID] = standing as last seen / when this session started

local function AtCap() return (UnitLevel("player") or 1) >= LEVEL_CAP end

local function Faction(id)
    local C = C_Reputation
    if not C then return nil end
    local ok, d
    if id then
        if C.GetFactionDataByID then ok, d = pcall(C.GetFactionDataByID, id) end
    elseif C.GetWatchedFactionData then
        ok, d = pcall(C.GetWatchedFactionData)
    end
    if ok and type(d) == "table" and d.factionID and d.factionID ~= 0 and d.name and d.name ~= "" then return d end
end

-- The reputation to show: { id, name, standing, color, value, max, next, capped }, nil when there is none yet.
-- The other way of picking steps in when yours has nothing to show.
local function Reputation()
    local last = CysUICharDB and CysUICharDB.lastRep
    local d
    if DB().repPick == "last" then
        d = (last and Faction(last)) or Faction()
    else
        d = Faction() or (last and Faction(last))
    end
    if not d then return nil end
    local n = d.reaction or 4
    local lo, hi, v = d.currentReactionThreshold or 0, d.nextReactionThreshold or 0, d.currentStanding or 0
    local r = { id = d.factionID, name = d.name, color = STANDING[n] or STANDING[4], capped = n >= 8,
                standing = _G["FACTION_STANDING_LABEL" .. n] or "", next = _G["FACTION_STANDING_LABEL" .. (n + 1)] }
    -- factions with their own ranks (friendships) or with renown levels instead of standings
    local ok, f = pcall(function() return C_GossipInfo.GetFriendshipReputation(d.factionID) end)
    if ok and type(f) == "table" and (f.friendshipFactionID or 0) > 0 then
        r.standing, r.next, r.color, r.capped = f.reaction or "", nil, STANDING[5], not f.nextThreshold
        lo, hi, v = f.reactionThreshold or 0, f.nextThreshold or 0, f.standing or 0
    else
        local okM, m = pcall(function()
            return C_Reputation.IsMajorFaction(d.factionID) and C_MajorFactions.GetMajorFactionData(d.factionID)
        end)
        if okM and type(m) == "table" and m.renownLevel then
            r.standing, r.next, r.color, r.capped = "Renown " .. m.renownLevel, "Renown " .. (m.renownLevel + 1), STANDING[7], false
            lo, hi, v = 0, m.renownLevelThreshold or 0, m.renownReputationEarned or 0
        end
    end
    r.value, r.max = v - lo, hi - lo
    if r.capped or r.max <= 0 then r.value, r.max, r.capped = 1, 1, true end
    if startedAt[r.id] and d.currentStanding then r.session = d.currentStanding - startedAt[r.id] end
    return r
end

local function Amount(v)
    return BreakUpLargeNumbers and BreakUpLargeNumbers(v) or tostring(v)
end

local function RefreshRep(db)
    rested:Hide()
    quest:Hide()
    local r = Reputation()
    local line
    if r then
        status:SetMinMaxValues(0, r.max)
        status:SetValue(max(0, min(r.max, r.value)))
        status:SetStatusBarColor(r.color[1] * 0.62, r.color[2] * 0.62, r.color[3] * 0.62, 1) -- deep, so white text stands out
        if r.capped then
            line = r.name .. "   " .. r.standing
        else
            line = format("%s   %s  %s / %s (%d%%)", r.name, r.standing, Amount(r.value), Amount(r.max),
                floor(r.value / r.max * 100))
        end
    else
        status:SetMinMaxValues(0, 1)
        status:SetValue(0)
        line = "Click to pick a reputation"
    end
    text:SetText(line)
    text2:SetText("")
    text:SetShown(db.textMode == 1 or (db.textMode == 2 and bar.hovering) or false)
    text2:Hide()
end

-- Which reputation went up last: the game names every faction that changed (one quest can move four cities at
-- once), so they are collected for a moment and the biggest gain wins.
local changed, learned
local function ReadStandings()
    local best, gain
    for id in pairs(changed or {}) do
        local d = Faction(id)
        local now = d and d.currentStanding
        if now then
            local was = standingOf[id]
            standingOf[id] = now
            if not startedAt[id] then startedAt[id] = was or now end
            local g = was and now - was or 0 -- 0: a faction seen for the first time
            if id ~= GUILD_FACTION and g >= 0 and (not gain or g > gain) and (g > 0 or not was) then best, gain = id, g end
        end
    end
    changed = nil
    if best and CysUICharDB then CysUICharDB.lastRep = best end
end
local function OnStandingChanged(id)
    if type(id) ~= "number" or not learned then return end -- what the game reports while logging in is not a gain
    if not changed then
        changed = {}
        C_Timer.After(0.3, function() ReadStandings(); XP:Refresh() end)
    end
    changed[id] = true
end
-- where every reputation in the list stands at login, to measure gains from
local function LearnStandings()
    learned = true
    local C = C_Reputation
    if not (C and C.GetNumFactions and C.GetFactionDataByIndex) then return end
    for i = 1, (C.GetNumFactions() or 0) do
        local ok, d = pcall(C.GetFactionDataByIndex, i)
        if ok and type(d) == "table" and d.factionID and d.factionID ~= 0 and d.currentStanding and not standingOf[d.factionID] then
            standingOf[d.factionID], startedAt[d.factionID] = d.currentStanding, d.currentStanding
        end
    end
end

local function RepTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:ClearLines()
    local r = Reputation()
    if r then
        GameTooltip:AddDoubleLine(r.name, r.standing, 1, 0.82, 0, r.color[1] + 0.15, r.color[2] + 0.15, r.color[3] + 0.15)
        if not r.capped then
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine("Reputation:", format("%s / %s (%.1f%%)", Amount(r.value), Amount(r.max), r.value / r.max * 100),
                0.8, 0.8, 0.8, 1, 1, 1)
            GameTooltip:AddDoubleLine(r.next and ("To " .. r.next .. ":") or "To the next rank:", Amount(r.max - r.value), 0.8, 0.8, 0.8, 1, 1, 1)
        end
        if r.session and r.session ~= 0 then
            local up = r.session > 0
            GameTooltip:AddDoubleLine("This session:", (up and "+" or "-") .. Amount(math.abs(r.session)), 0.8, 0.8, 0.8,
                up and 0.3 or 1, up and 1 or 0.3, 0.3)
        end
    else
        GameTooltip:AddLine("Reputation", 1, 0.82, 0)
        GameTooltip:AddLine("Nothing to show yet. Pick a faction in the Reputation window, or gain some.", 1, 1, 1, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: Character window (Reputation is a tab there)", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function Refresh()
    if not bar then return end
    local db = DB()
    local cap = AtCap()
    local away = cap and db.atCap == "hide"
    local m = CUI.movers and CUI.movers.cys_xp_bar
    if m then m.disabled = away and true or nil end -- no box in Layout mode for a bar that never shows
    if not db.show or away then
        bar:Hide()
        return
    end
    bar:Show()
    if cap then RefreshRep(db) return end

    local cur, maxXP = UnitXP("player") or 0, UnitXPMax("player") or 100
    local rest = GetXPExhaustion() or 0
    -- Three layers: your XP (always on top), then quest-log XP and rested XP stretching ahead of it
    status:SetMinMaxValues(0, maxXP)
    status:SetValue(cur)
    do local r, g, b = Color("xpColor"); status:SetStatusBarColor(r, g, b, 0.75) end -- slightly dimmed so the text stays readable

    if rest > 0 then
        rested:Show()
        rested:SetMinMaxValues(0, maxXP)
        rested:SetValue(min(maxXP, cur + rest))
        local r, g, b = Color("restedColor")
        rested:SetStatusBarColor(r, g, b, 0.6)
    else
        rested:Hide()
    end

    local q = db.questBar and questCache or 0
    if q > 0 then
        quest:Show()
        quest:SetMinMaxValues(0, maxXP)
        quest:SetValue(min(maxXP, cur + q))
        local r, g, b = Color("questColor")
        quest:SetStatusBarColor(r, g, b, 0.7)
    else
        quest:Hide()
    end

    local pct = maxXP > 0 and floor(cur / maxXP * 100) or 0
    local line = format("%d / %d (%d%%)", cur, maxXP, pct)
    local extra = ""
    if rest > 0 then extra = extra .. format("   +%d%% Rested", floor(rest / maxXP * 100)) end
    if q > 0 then extra = extra .. format("   +%d%% Quests", floor(q / maxXP * 100)) end
    local KT = CUI.KillTracker
    local n = db.killsText and KT and KT.KillsToLevel and KT.KillsToLevel()
    if n then extra = extra .. format("   ~%d kills", n) end
    text:SetText(line .. extra) -- one string, so the whole line is centred on the bar
    text2:SetText("")
    local mode = db.textMode
    local show = mode == 1 or (mode == 2 and bar.hovering)
    text:SetShown(show)
    text2:SetShown(show)
end

-- The Cozy Sleeping Bag's Well-Rested buff: +1% XP per stack, up to 3, on quests as well as kills. (Well Fed only
-- counts for kills, rested XP too.) The game's quest reward is taken as the plain amount and the buff goes on top.
-- Every turn-in with the buff on checks that against the XP you really got (db.bagInReward: true = the game's number
-- has the buff in it already, so nothing is added).
local BAG_BUFF = 429959
local bagStacks, bagEnds = 0, nil
local function ReadBag()
    if InCombatLockdown() then return false end -- buffs are locked in a fight: what was there before it still counts
    local get = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
    local ok, a
    if get then ok, a = pcall(get, BAG_BUFF) end
    local n, ends = 0, nil
    if ok and type(a) == "table" then
        local P = CysUICompat and CysUICompat.Plain or function(v) return v end
        n = min(3, max(1, tonumber(P(a.applications)) or 1))
        ends = tonumber(P(a.expirationTime))
        if ends and ends <= 0 then ends = nil end
    end
    local changed = n ~= bagStacks
    bagStacks, bagEnds = n, ends
    return changed
end
-- the percent the buff gives on quest XP right now, 0 without it
function XP.QuestBonus()
    if bagEnds and GetTime() >= bagEnds then return 0 end
    return bagStacks
end
local function WithBonus(xp)
    local pct = XP.QuestBonus()
    if pct == 0 or DB().bagInReward then return xp end
    return floor(xp * (100 + pct) / 100)
end

do
    local turnIn
    local f = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "QUEST_COMPLETE", "QUEST_TURNED_IN" }) do
        pcall(f.RegisterEvent, f, e)
    end
    f:RegisterUnitEvent("UNIT_AURA", "player")
    f:SetScript("OnEvent", function(_, event, id)
        if AtCap() then return end
        if event == "QUEST_COMPLETE" then -- the reward page: remember where you stand
            local q = GetQuestID and GetQuestID()
            local ok, xp = pcall(GetQuestLogRewardXP, q)
            turnIn = q and ok and type(xp) == "number" and { id = q, xp = xp, pct = XP.QuestBonus(),
                level = UnitLevel("player"), cur = UnitXP("player"), max = UnitXPMax("player") } or nil
        elseif event == "QUEST_TURNED_IN" then
            local t = turnIn
            turnIn = nil
            if not t or t.id ~= id then return end
            local more = floor(t.xp * (100 + t.pct) / 100)
            if more - t.xp < 5 then return end -- no buff, or too little XP to tell the two apart
            C_Timer.After(0.6, function()
                local up = UnitLevel("player") - t.level
                local got = UnitXP("player") - t.cur
                if up == 1 then got = got + t.max elseif up ~= 0 then return end
                -- anything else (a kill in between, two quests at once) says nothing
                if math.abs(got - more) <= 1 then DB().bagInReward = false
                elseif math.abs(got - t.xp) <= 1 then DB().bagInReward = true
                else return end
                XP.BonusChanged()
            end)
        elseif ReadBag() then
            XP.BonusChanged()
        end
    end)
end

-- XP waiting at the quest givers: tracked quests that are ready to turn in. Second value: how many (nil on clients
-- without a watch list, where every finished quest in the log counts and the selected quest is put back afterwards)
local function QuestLogXP()
    local ready, count = XP.TurnInXP()
    if ready then return ready, count end
    if not (GetNumQuestLogEntries and GetQuestLogRewardXP and SelectQuestLogEntry) then return 0 end
    local total = 0
    local selected = GetQuestLogSelection and GetQuestLogSelection()
    for i = 1, (GetNumQuestLogEntries()) do
        local _, _, _, isHeader, _, isComplete = GetQuestLogTitle(i)
        if not isHeader and isComplete and isComplete > 0 then
            SelectQuestLogEntry(i)
            total = total + WithBonus(GetQuestLogRewardXP() or 0)
        end
    end
    if selected and selected > 0 then SelectQuestLogEntry(selected) end
    return total
end

-- XP from a list of quest IDs, finished or not, with the sleeping bag buff in it. Returns total XP and the number of quests.
function XP.QuestListXP(ids)
    if not GetQuestLogRewardXP then return nil end
    local total = 0
    for _, id in ipairs(ids) do
        local ok, xp = pcall(GetQuestLogRewardXP, id)
        if ok and type(xp) == "number" then total = total + WithBonus(xp) end
    end
    return total, #ids
end

-- XP from the tracked quests that are ready to turn in. Only quests whose objectives you have finished: a plain
-- delivery ("take this letter to...") has no objectives and the game calls it complete from the moment you accept it.
-- only = a list of quest IDs to stay inside (the quest tracker's This zone only), nil = every tracked quest.
-- Returns total XP and the number of quests (nil when the game has no watch list API).
function XP.TurnInXP(only)
    local C = C_QuestLog
    if not (C and C.GetNumQuestWatches and C.GetQuestIDForQuestWatchIndex and C.IsComplete and GetQuestLogRewardXP) then
        return nil
    end
    local allowed
    if only then
        allowed = {}
        for _, id in ipairs(only) do allowed[id] = true end
    end
    local ids, seen = {}, {}
    local okN, count = pcall(C.GetNumQuestWatches)
    for i = 1, (okN and type(count) == "number" and count or 0) do
        local ok, id = pcall(C.GetQuestIDForQuestWatchIndex, i)
        if ok and id and not seen[id] and (not allowed or allowed[id]) then
            seen[id] = true
            local goals = 1
            if C.GetNumQuestObjectives then
                local okG, n = pcall(C.GetNumQuestObjectives, id)
                if okG and type(n) == "number" then goals = n end
            end
            local okC, done = pcall(C.IsComplete, id)
            if goals > 0 and okC and done == true then ids[#ids + 1] = id end
        end
    end
    return XP.QuestListXP(ids)
end

-- XP from every quest you are tracking (the game's watch list), finished or not.
-- Returns total XP and the number of tracked quests (nil when the game has no watch list API).
function XP.TrackedQuestXP()
    if not (C_QuestLog and C_QuestLog.GetNumQuestWatches and C_QuestLog.GetQuestIDForQuestWatchIndex and GetQuestLogRewardXP) then
        return nil
    end
    local ids, seen = {}, {}
    local okN, count = pcall(C_QuestLog.GetNumQuestWatches)
    for i = 1, (okN and type(count) == "number" and count or 0) do
        local ok, id = pcall(C_QuestLog.GetQuestIDForQuestWatchIndex, i)
        if ok and id and not seen[id] then
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    return XP.QuestListXP(ids)
end

local function Num(v)
    v = floor(v + 0.5)
    return BreakUpLargeNumbers and BreakUpLargeNumbers(v) or tostring(v)
end
XP.Num = Num

-- What an amount of XP does for you right now: "levels you to 23 (+1,200 over)" or "38% of a level, 2,100 short".
-- Second value: true when it is enough to level. nil at max level.
function XP.LevelText(xp)
    local lvl = UnitLevel("player") or 1
    local cap = (GetMaxPlayerLevel and GetMaxPlayerLevel()) or LEVEL_CAP
    if lvl >= cap or not xp then return nil end
    local cur, maxXP = UnitXP("player") or 0, UnitXPMax("player") or 0
    if maxXP <= 0 then return nil end
    local need = maxXP - cur
    if xp >= need then
        return format("levels you to %d (+%s over)", lvl + 1, Num(xp - need)), true
    end
    return format("%d%% of a level, %s short", floor(xp / maxXP * 100 + 0.5), Num(need - xp)), false
end

-- Re-count quest XP a moment after the quest log changes (counting selects quests one by one,
-- so it must not run on every event, and the events it causes itself are ignored)
local counting, countTimer = false, nil
local function UpdateQuestXP()
    if counting then return end
    if countTimer then return end
    if AtCap() then return end -- nothing to add up
    countTimer = true
    C_Timer.After(0.5, function()
        countTimer = nil
        counting = true
        questCache = QuestLogXP()
        counting = false
        Refresh()
    end)
end

-- the sleeping bag buff came, went or got a stack: the bar and the Quest Tracker count again
function XP.BonusChanged()
    UpdateQuestXP()
    if CUI.QuestTracker and CUI.QuestTracker.Refresh then CUI.QuestTracker.Refresh() end
end

local function ShowTooltip(self)
    if AtCap() then RepTooltip(self) return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:ClearLines()
    local cur, maxXP = UnitXP("player") or 0, UnitXPMax("player") or 1
    local rest = GetXPExhaustion() or 0
    local pct = cur / maxXP * 100
    local remaining = maxXP - cur
    GameTooltip:AddDoubleLine("Experience", "Level " .. (UnitLevel("player") or "?"), 1, 0.82, 0, 1, 0.82, 0)
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("XP:", format("%.1fK / %.1fK (%.2f%%)", cur / 1000, maxXP / 1000, pct), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Remaining:", format("%.1fK (%.2f%% - %.2f bars)", remaining / 1000, 100 - pct, (100 - pct) / 5),
        0.8, 0.8, 0.8, 1, 1, 1)
    if DB().questXP then
        local q, qn = QuestLogXP()
        GameTooltip:AddDoubleLine(qn and ("Ready to turn in (" .. qn .. "):") or "Quest log XP:", format("%d (%.2f%%)", q, q / maxXP * 100), 0.8, 0.8, 0.8, 1, 1, 1)
    end
    local tq, tn = XP.TrackedQuestXP()
    if tq and tn > 0 then
        local lt, ups = XP.LevelText(tq)
        GameTooltip:AddDoubleLine("All tracked quests (" .. tn .. "):", Num(tq) .. " XP", 0.8, 0.8, 0.8, 1, 1, 1)
        if lt then GameTooltip:AddDoubleLine(" ", lt, 0.8, 0.8, 0.8, ups and 0.3 or 0.8, ups and 1 or 0.8, ups and 0.3 or 0.8) end
    end
    local bonus = XP.QuestBonus()
    if bonus > 0 and (DB().questXP or (tq and tn > 0)) then
        GameTooltip:AddDoubleLine(" ", format("with +%d%% from your sleeping bag", bonus), 0.8, 0.8, 0.8, 0.6, 0.6, 0.6)
    end
    GameTooltip:AddDoubleLine("Rested:", format("+%d (%.2f%%)", rest, rest / maxXP * 100), 0.8, 0.8, 0.8,
        rest > 0 and 0.3 or 0.8, rest > 0 and 0.6 or 0.8, rest > 0 and 1 or 0.8)
    local KT = CUI.KillTracker
    local n, avg
    if KT and KT.Active and KT.Active() then n, avg = KT.KillsToLevel() end
    if n then
        GameTooltip:AddDoubleLine("Kills to level:", format("~%d  (%d XP each)", n, avg), 0.8, 0.8, 0.8, 1, 0.82, 0)
    elseif KT and KT.Active and KT.Active() then
        GameTooltip:AddDoubleLine("Kills to level:", "after your first kill", 0.8, 0.8, 0.8, 0.6, 0.6, 0.6)
    end
    -- XP per hour: at the farm spot you are at, else over the last 15 minutes
    local function K(v) return v >= 10000 and format("%.1fk", v / 1000) or tostring(floor(v)) end
    local s = KT and KT.Active and KT.Active() and KT.Spot and KT.Spot()
    if s and s.xpPerHour then
        GameTooltip:AddDoubleLine("XP per hour here:", format("%s  (level in ~%d min)", K(s.xpPerHour), floor((s.minsToLevel or 0) + 0.5)),
            0.8, 0.8, 0.8, 0.3, 1, 0.3)
    elseif KT and KT.Active and KT.Active() and KT.Rate then
        local r = KT.Rate(900)
        if r then GameTooltip:AddDoubleLine("XP per hour (15 min):", K(r), 0.8, 0.8, 0.8, 0.3, 1, 0.3) end
    end
    -- about when you reach level 60 (worked out in CysCharacters.lua)
    local C = CUI.Characters
    if DB().pace and C and C.PaceText then
        local what, at, how, p = C.PaceText()
        GameTooltip:AddLine(" ")
        if what then
            GameTooltip:AddDoubleLine(what .. ":", at, 1, 0.82, 0, 1, 1, 1)
            GameTooltip:AddDoubleLine(" ", (how and how .. ", " or "") .. K(p.rate) .. " XP an hour", 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
            if not how then GameTooltip:AddDoubleLine(" ", "a date shows once it has seen a day of play", 0.8, 0.8, 0.8, 0.6, 0.6, 0.6) end
        else
            GameTooltip:AddDoubleLine("Level 60 around:", "after 15 minutes of leveling", 1, 0.82, 0, 0.6, 0.6, 0.6)
        end
    end
    GameTooltip:Show()
end

function XP:Refresh() Refresh() end

-- On the action bars: a thin XP line pinned along the top of the highest of action bars 1-3, as wide as that bar
-- (it follows the bar's width), numbers only when you point at it. Uses Layout mode's Attach, so it can still be
-- re-pinned or moved there. Off puts it back on its own spot with its old height and text setting.
local ONBARS_H = 14 -- tall enough for the numbers to sit inside it
local function TopActionBar()
    local best, bestTop
    for _, key in ipairs({ "bar_main", "bar_bl", "bar_br" }) do
        local m = CUI.movers and CUI.movers[key]
        local top = m and not m.disabled and m.frame and m.frame:IsShown() and m.mover:GetTop()
        if top and (not bestTop or top > bestTop) then best, bestTop = key, top end
    end
    return best
end
local hookedBars = {}
local function FollowWidth()
    local db = DB()
    local e = CysUIDB.layout and CysUIDB.layout.cys_xp_bar
    if not (db.onBars and e and e.attach) then return end
    local t = CUI.movers[e.attach]
    local w = t and t.mover:GetWidth()
    if w and w > 40 and math.abs((e.width or 0) - w) >= 1 then
        e.width = math.floor(w + 0.5)
        CUI:ApplyLayout("cys_xp_bar")
    end
end
function XP.SetOnBars(on)
    local db = DB()
    if InCombatLockdown() then CUI:Print("Out of combat, please.") return end
    CysUIDB.layout = CysUIDB.layout or {}
    local e = CysUIDB.layout.cys_xp_bar or {}
    CysUIDB.layout.cys_xp_bar = e
    if on then
        local target = TopActionBar()
        if not target then
            CUI:Print("No action bar to put the XP bar on (Action Bars module off?).")
            db.onBars = false
            return
        end
        if not db.onBars then db.savedText, db.savedH = db.textMode, e.height end
        db.onBars = true
        e.attach, e.spot, e.ax, e.ay = target, "above", 0, 3
        e.height = ONBARS_H
        db.textMode = 1 -- numbers always, inside the bar
        local m = CUI.movers[target]
        if m and not hookedBars[target] then
            hookedBars[target] = true
            m.mover:HookScript("OnSizeChanged", function() C_Timer.After(0, FollowWidth) end)
        end
        e.width = m and math.floor(m.mover:GetWidth() + 0.5) or e.width
    else
        if db.onBars then
            e.attach, e.spot, e.ax, e.ay = nil, nil, nil, nil
            e.height = db.savedH
            db.textMode = db.savedText or 1
        end
        db.onBars = false
    end
    CUI:ApplyLayout("cys_xp_bar")
    Refresh()
end

function XP.Enable()
    DB()
    if CUI.Characters and CUI.Characters.StartPace then CUI.Characters.StartPace() end
    bar = CreateFrame("Button", "CysXPBar", UIParent)
    bar:SetSize(450, 14)
    bar:EnableMouse(true)
    W.Texture(bar, "BACKGROUND", { 0.05, 0.05, 0.05, 0.9 }):SetAllPoints()
    W.Border(bar, 1, T.border, "BORDER")

    -- quest XP is the bottom layer; rested XP is drawn over it (rested starts right after your XP and is
    -- used up first), see-through enough that the gold quest segment still shows underneath
    quest = CreateFrame("StatusBar", nil, bar)
    quest:SetPoint("TOPLEFT", 1, -1)
    quest:SetPoint("BOTTOMRIGHT", -1, 1)
    quest:SetStatusBarTexture(FLAT)
    quest:SetFrameLevel(bar:GetFrameLevel() + 1)
    rested = CreateFrame("StatusBar", nil, bar)
    rested:SetPoint("TOPLEFT", 1, -1)
    rested:SetPoint("BOTTOMRIGHT", -1, 1)
    rested:SetStatusBarTexture(FLAT)
    rested:SetFrameLevel(quest:GetFrameLevel() + 1)
    status = CreateFrame("StatusBar", nil, bar)
    status:SetPoint("TOPLEFT", 1, -1)
    status:SetPoint("BOTTOMRIGHT", -1, 1)
    status:SetStatusBarTexture(FLAT)
    status:SetFrameLevel(rested:GetFrameLevel() + 1)

    local textFrame = CreateFrame("Frame", nil, bar)
    textFrame:SetAllPoints(bar)
    textFrame:SetFrameLevel(status:GetFrameLevel() + 5)
    text = textFrame:CreateFontString(nil, "OVERLAY")
    text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "")
    text:SetTextColor(1, 1, 1)
    text2 = textFrame:CreateFontString(nil, "OVERLAY")
    text2:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "")
    text2:SetTextColor(1, 1, 1)
    for _, fs in ipairs({ text, text2 }) do -- a shadow instead of an outline: an outline fills in letters this small
        fs:SetShadowColor(0, 0, 0, 1)
        fs:SetShadowOffset(1, -1)
    end
    text:SetPoint("CENTER", 0, 0)
    text2:SetPoint("CENTER", text, "CENTER", 0, 0)
    -- text size follows the bar's height
    local function SizeText()
        local h = bar:GetHeight()
        local size = math.max(8, math.min(13, math.floor(h * 0.85 + 0.5)))
        text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(size), "")
        text2:SetFont(CysUICompat.Font(), CysUICompat.FontSize(size), "")
        -- a bar too thin for its numbers (on the action bars) shows them just above it instead
        text:ClearAllPoints()
        if h < 10 then text:SetPoint("BOTTOM", bar, "TOP", 0, 3) else text:SetPoint("CENTER", 0, 0) end
        if h < 10 then bar:SetHitRectInsets(0, 0, -4, -1) else bar:SetHitRectInsets(0, 0, 0, 0) end -- easier to point at
    end
    bar:SetScript("OnSizeChanged", SizeText)
    SizeText()

    -- At 60 a click opens the Character window. Calling ToggleCharacter from here tainted the game's window manager
    -- until a /reload, and the world map's quest pins then got blocked in combat (SetPassThroughButtons). So while
    -- the mouse is on the bar, a secure button lies over it and clicks Blizzard's own Character micro button.
    -- It is placed on UIParent, not anchored to the bar, so the bar itself never becomes protected.
    local px
    local function PlaceClick()
        local micro = _G.CharacterMicroButton
        if InCombatLockdown() or not micro or not AtCap() or CUI.layoutMode then return end
        if not px then
            px = CreateFrame("Button", "CysUIXPBarClick", UIParent, "SecureActionButtonTemplate, SecureHandlerStateTemplate")
            px:RegisterForClicks("AnyUp")
            px:SetAttribute("useOnKeyDown", false)
            px:SetAttribute("*type1", "click")
            px:SetAttribute("*clickbutton1", micro)
            px:SetAttribute("_onstate-combat", [[ if newstate == "1" then self:Hide() end ]])
            RegisterStateDriver(px, "combat", "[combat] 1; 0")
            px:Hide()
            px:SetScript("OnEnter", function()
                bar.hovering = true
                Refresh()
                ShowTooltip(bar)
            end)
            px:SetScript("OnLeave", function(self)
                bar.hovering = false
                Refresh()
                GameTooltip:Hide()
                if not InCombatLockdown() then self:Hide() end
            end)
        end
        local x, y, w, h = bar:GetLeft(), bar:GetBottom(), bar:GetWidth(), bar:GetHeight()
        if not (x and y and w and h) then return end
        local s = bar:GetEffectiveScale() / UIParent:GetEffectiveScale()
        px:ClearAllPoints()
        px:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x * s, y * s)
        px:SetSize(w * s, h * s)
        px:SetFrameStrata(bar:GetFrameStrata())
        px:SetFrameLevel(bar:GetFrameLevel() + 20)
        px:Show()
    end

    bar:SetScript("OnEnter", function(self)
        self.hovering = true
        Refresh()
        ShowTooltip(self)
        PlaceClick()
    end)
    bar:SetScript("OnLeave", function(self)
        self.hovering = false
        Refresh()
        GameTooltip:Hide()
    end)

    bar:SetScript("OnClick", function()
        if not AtCap() then return end
        CUI:Print("The Character window opens from here after combat (or use its key).") -- see PlaceClick
    end)

    CUI:RegisterMovable(bar, "cys_xp_bar", "XP / Reputation Bar", {
        point = "BOTTOM", x = 0, y = 4,
        resizable = true, minW = 150, maxW = 2000, minH = 4, maxH = 30, scalable = false,
    })

    local f = CreateFrame("Frame")
    for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION", "PLAYER_LEVEL_UP",
                          "QUEST_LOG_UPDATE", "UNIT_QUEST_LOG_CHANGED", "QUEST_TURNED_IN" }) do
        f:RegisterEvent(ev)
    end
    for _, ev in ipairs({ "UPDATE_FACTION", "FACTION_STANDING_CHANGED", "MAJOR_FACTION_RENOWN_LEVEL_CHANGED",
                          "QUEST_WATCH_LIST_CHANGED" }) do
        pcall(f.RegisterEvent, f, ev)
    end
    C_Timer.After(2, function() LearnStandings(); Refresh() end) -- the list is there a moment after login
    f:SetScript("OnEvent", function(_, event, arg)
        if event == "FACTION_STANDING_CHANGED" then OnStandingChanged(arg) return end
        if event == "PLAYER_LEVEL_UP" then C_Timer.After(1, Refresh) end -- UnitLevel is a step behind in this event
        if AtCap() and event:find("QUEST", 1, true) then return end
        if event == "QUEST_LOG_UPDATE" or event == "UNIT_QUEST_LOG_CHANGED" or event == "QUEST_TURNED_IN" or event == "QUEST_WATCH_LIST_CHANGED"
            or event == "PLAYER_ENTERING_WORLD" then
            UpdateQuestXP()
        end
        Refresh()
    end)
    Refresh()
    -- on the action bars: keep matching the bar's width after a reload too
    C_Timer.After(3, function()
        local db = DB()
        local e = CysUIDB.layout and CysUIDB.layout.cys_xp_bar
        local m = db.onBars and e and e.attach and CUI.movers[e.attach]
        if m and not hookedBars[e.attach] then
            hookedBars[e.attach] = true
            m.mover:HookScript("OnSizeChanged", function() C_Timer.After(0, FollowWidth) end)
        end
        -- earlier versions made it 5 / 8 / 12 px with numbers on mouseover: now 14 px, numbers always shown inside
        if m and (e.height or 0) < ONBARS_H then e.height = ONBARS_H; CUI:ApplyLayout("cys_xp_bar") end
        if m and not db.onBarsText then
            db.onBarsText = true
            if db.textMode == 2 then db.textMode = 1 end
            Refresh()
        end
        FollowWidth()
    end)
end

CUI:RegisterModule({
    key = "xpbar",
    name = "Experience Bar",
    addon = "CysUI",
    desc = "A slim XP bar with a rested overlay and a detailed tooltip. At level 60 it turns into a reputation bar.",
    onEnable = XP.Enable,
    open = function() CUI:OpenConfig("XP Bar") end,
})

CUI:RegisterPage("XP Bar", function(page)
    local db = DB()
    local width = 480

    W.Header(page, "Experience Bar", width):SetPoint("TOPLEFT", 0, -4)
    local show = W.Checkbox(page, "Show the experience bar", function() return db.show end,
        function(on) db.show = on; Refresh() end)
    show:SetPoint("TOPLEFT", 4, -34)

    local modeOpts = {}
    for i, name in ipairs(TEXT_MODES) do modeOpts[i] = { i, name } end
    local mode = W.Dropdown(page, 260, modeOpts, function() return db.textMode end,
        function(v) db.textMode = v; db.onBarsText = true; Refresh() end, "Numbers on the bar: ")
    mode:SetPoint("TOPLEFT", 4, -66)

    -- the same switch as on the Action Bars page: Blizzard's own XP and reputation bars
    local blizz = W.Checkbox(page, "Hide Blizzard's XP and reputation bars (off needs a /reload)",
        function()
            local ab = CysUIDB.actionbars
            return not ab or ab.hideStatusBars ~= false
        end,
        function(on)
            CysUIDB.actionbars = CysUIDB.actionbars or {}
            CysUIDB.actionbars.hideStatusBars = on
            if on and CUI.ActionBars and CUI.ActionBars.HideStatusBars then CUI.ActionBars:HideStatusBars() end
        end)
    blizz:SetPoint("TOPLEFT", 4, -98)
    local ob = W.Checkbox(page, "Slim bar along the top of the action bars",
        function() return db.onBars end, function(on) XP.SetOnBars(on); mode:Refresh() end)
    ob:SetPoint("TOPLEFT", 4, -124)

    W.Header(page, "At level 60", width):SetPoint("TOPLEFT", 0, -160)
    W.Dropdown(page, 260, { { "rep", "Reputation" }, { "hide", "Nothing" } }, function() return db.atCap end,
        function(v) db.atCap = v; Refresh() end, "The bar shows: "):SetPoint("TOPLEFT", 4, -190)
    W.Dropdown(page, 260, { { "watch", "The one you watch" }, { "last", "The last one you gained" } },
        function() return db.repPick end, function(v) db.repPick = v; Refresh() end, "Reputation: "):SetPoint("TOPLEFT", 4, -222)

    W.Header(page, "While leveling", width):SetPoint("TOPLEFT", 0, -258)
    local q = W.Checkbox(page, "Include turn-in XP in the tooltip", function() return db.questXP end,
        function(on) db.questXP = on end)
    q:SetPoint("TOPLEFT", 4, -288)
    local qb = W.Checkbox(page, "Show XP from tracked quests ready to turn in on the bar", function() return db.questBar end,
        function(on) db.questBar = on; Refresh() end)
    qb:SetPoint("TOPLEFT", 4, -314)
    local kt = W.Checkbox(page, "Show kills to level on the bar (from the Kill Tracker)", function() return db.killsText end,
        function(on) db.killsText = on; Refresh() end)
    kt:SetPoint("TOPLEFT", 4, -340)
    W.Checkbox(page, "Show about when you reach level 60 in the tooltip", function() return db.pace end,
        function(on) db.pace = on end):SetPoint("TOPLEFT", 4, -366)

    W.Header(page, "XP colors", width):SetPoint("TOPLEFT", 0, -402)
    local function ColorButton(y, label, key)
        local opts = {}
        for i, p in ipairs(PALETTE) do
            opts[i] = { i, format("|cFF%02X%02X%02X%s|r", floor(p[2] * 255 + 0.5), floor(p[3] * 255 + 0.5), floor(p[4] * 255 + 0.5), p[1]) }
        end
        local b = W.Dropdown(page, 260, opts, function() return db[key] end,
            function(v) db[key] = v; Refresh() end, label .. ": ")
        b:SetPoint("TOPLEFT", 4, y)
    end
    ColorButton(-432, "Your XP", "xpColor")
    ColorButton(-460, "Rested XP", "restedColor")
    ColorButton(-488, "Completed-quest XP", "questColor")

    local note = W.Text(page, 11, T.desc)
    note:SetPoint("TOPLEFT", 4, -526)
    note:SetWidth(width)
    note:SetJustifyV("TOP")
    note:SetSpacing(3)
    note:SetText("Level 60 goes by the XP an hour of the session you are in, once it has 15 minutes of leveling, and grows it with your level because mobs give more later on. The date uses how long you level on the days you play that character; time without XP (town, flying, away) is left out. All your characters are in CysUI Home, Characters. Watch a reputation in the Reputation window (a tab of the Character window; click the bar at level 60 to open that): select the faction and tick the box that shows it as a bar. With none picked, the last one you gained shows. Width and height are set in layout mode. The Blizzard bars switch is the same one as on the Action Bars page.")
end)
