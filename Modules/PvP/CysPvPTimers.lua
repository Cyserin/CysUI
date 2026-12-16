--------------------------------------------------------------------------------
-- Cys's UI - PvP Timers
--
-- Small bars that count down what matters in PvP:
--   * your PvP flag (the 5 minutes before it drops after you leave a PvP area or stop fighting)
--   * battleground queue: time waited, and the time left to enter once it pops
--   * battleground start, from the game's own start timer (the chat line until that one runs). The game's red
--     countdown bar gets the Cys look and its own spot in Layout mode; a group's pull countdown uses the same bar
--   * bases, towers and graveyards being taken, read from the map (Arathi Basin, Alterac Valley, Darkspear
--     Islands): any language, and a /reload keeps the time
--   * who wins, when and with what score, and how many bases you need (Arathi Basin, Darkspear Islands)
--   * when the flags are back (Warsong Gulch, Darkspear Islands)
--   * the enemy boss's buff in Alterac Valley: time left, one stack less per tower you burn
--   * the Spirit Healer's next resurrection wave while you wait as a ghost
-- Placed in Layout mode (PvP Timers). /cuipvp test shows sample bars.
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "pvptimers", name = "PvP Timers",
    desc = "Countdown bars for battlegrounds: queue and start, bases and towers being taken, the final score, flags, the Spirit Healer's next resurrection, and your PvP flag.",
    open = function() CysUI:OpenConfig("PvP Timers") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T
local Secret = CysUICompat.Secret
local floor, max, min, huge = math.floor, math.max, math.min, math.huge

CysUIDB.pvptimers = CysUIDB.pvptimers or {}
local db = CysUIDB.pvptimers
for k, v in pairs({ flag = true, queue = true, pop = true, nodes = true, score = true, need = true,
                    flags = true, boss = true, rez = true, width = 260 }) do
    if db[k] == nil then db[k] = v end
end

if not db.look2 then -- 0.58.61: icons and longer lines need more room than the old standard width
    db.look2 = true
    if db.width == 220 then db.width = 260 end
end

if not db.startWhere then db.startWhere = "bar" end -- the start countdown: bar (its own), list (with the others), off (numbers only)
db.start = nil

local MAXBARS = 9
local BAR_H, GAP = 24, 4
local MOVER = "pvptimers"
local INK, EDGE, TRACK = { 0.043, 0.051, 0.063, 0.92 }, { 0.235, 0.259, 0.298, 0.6 }, { 0.118, 0.137, 0.169 }

local COLORS = {
    Alliance = { 0.278, 0.545, 1 },
    Horde    = { 0.92, 0.25, 0.20 },
    flag     = { 0.949, 0.769, 0.227 },
    rez      = { 0.55, 0.85, 1 },
    good     = { 0.298, 0.788, 0.478 },
    neutral  = { 0.910, 0.710, 0.290 },
}
local ICONS = "Interface\\Icons\\"
local BANNER = { Alliance = ICONS .. "INV_BannerPVP_02", Horde = ICONS .. "INV_BannerPVP_01" }

--------------------------------------------------------------------------------
-- The battlegrounds (by instance ID)
--   cap     seconds from assault to capture
--   icons / poi   map icon or map point -> the side that is taking it right now
--   score, bases  the game's score widgets; rate = points per second with 1, 2, 3... bases; tick = seconds between points
--   back    seconds until the flag is back; jump = a score jump this big is a flag capture
--------------------------------------------------------------------------------
local function Sides(alliance, horde)
    local t = {}
    for _, id in ipairs(alliance) do t[id] = "Alliance" end
    for _, id in ipairs(horde) do t[id] = "Horde" end
    return t
end
local AV = 30
local BGS = {
    [489] = { back = 11, flagScore = { [1891] = true, [1892] = true } },                        -- Warsong Gulch
    [529] = { cap = 60, icons = Sides({ 17, 22, 27, 32, 37 }, { 19, 24, 29, 34, 39 }),          -- Arathi Basin
              score = 7467, bases = 1645, total = 5,
              rate = { 10 / 12, 10 / 9, 10 / 6, 10 / 3, 30 }, tick = { 12, 9, 6, 3, 1 } },
    [AV]  = { cap = 301, poi = Sides(                                                           -- Alterac Valley
                  { 1353, 1356, 1381, 1390, 1379, 1407, 1530, 1363, 1396, 1399, 1393, 1388, 1375, 1369, 1373 },
                  { 1354, 1357, 1382, 1391, 1378, 1406, 1529, 1364, 1397, 1400, 1394, 1387, 1376, 1370, 1372 }),
              bossTime = 1200, bossSpell = { Alliance = 1334175, Horde = 1334174 },             -- your side -> their buff
              burned = { Alliance = Sides({}, { 1362, 1377, 1405, 1528 }), Horde = Sides({ 1352, 1355, 1380, 1389 }, {}) } },
    [2997] = { cap = 60, icons = Sides({ 32, 147, 152, 218 }, { 34, 149, 154, 219 }),           -- Darkspear Islands
              score = 7467, bases = 7860, total = 4,
              rate = { 1, 1.5, 2, 25 }, tick = { 2, 2, 2, 2 }, back = 23, jump = 70 },
}

local function Clock(s)
    s = max(0, floor(s + 0.5))
    if s >= 3600 then return format("%d:%02d:%02d", floor(s / 3600), floor(s % 3600 / 60), s % 60) end
    return format("%d:%02d", floor(s / 60), s % 60)
end

-- what a game function returns, or nil when it is missing, fails or is locked
local function Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or Secret(v) then return nil end
    return v
end
local function Num(v) return not Secret(v) and type(v) == "number" and v or nil end
local function MySide()
    local s = Ask(UnitFactionGroup, "player")
    return s == "Horde" and "Horde" or "Alliance"
end

--------------------------------------------------------------------------------
-- Frame + bars
--------------------------------------------------------------------------------
local f = CreateFrame("Frame", "CysPvPTimersFrame", UIParent)
f:SetSize(db.width, MAXBARS * (BAR_H + GAP))
f:SetPoint("TOP", UIParent, "TOP", 330, -150)
f:SetFrameStrata("MEDIUM")
CUI:RegisterMovable(f, MOVER, "PvP Timers", { point = "TOP", x = 330, y = -150 })

-- the same card as the Warnings: black edge, soft line outside, a thin line along the bottom
local function Card(b)
    local out = W.Texture(b, "BACKGROUND", EDGE, -3)
    out:SetPoint("TOPLEFT", -1, 1); out:SetPoint("BOTTOMRIGHT", 1, -1)
    W.Texture(b, "BACKGROUND", { 0, 0, 0, 1 }, -2):SetAllPoints()
    local ink = W.Texture(b, "BACKGROUND", INK, -1)
    ink:SetPoint("TOPLEFT", 1, -1); ink:SetPoint("BOTTOMRIGHT", -1, 1)
    local track = W.Texture(b, "ARTWORK", TRACK, 1)
    track:SetPoint("BOTTOMLEFT", 1, 1); track:SetPoint("BOTTOMRIGHT", -1, 1); track:SetHeight(2)
end
local function CardText(fs) fs:SetShadowColor(0, 0, 0, 0.9); fs:SetShadowOffset(1, -1) end

local bars = {}
local function Bar(i)
    if bars[i] then return bars[i] end
    local b = CreateFrame("Frame", nil, f)
    b:SetSize(db.width, BAR_H)
    b:SetPoint("TOPLEFT", 0, -(i - 1) * (BAR_H + GAP))
    Card(b)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(19, 19)
    b.icon:SetPoint("TOPLEFT", 2, -2)
    b.fill = W.Texture(b, "ARTWORK", COLORS.neutral, -1)
    b.fill:SetPoint("TOPLEFT", 23, -1); b.fill:SetPoint("BOTTOM", 0, 1)
    b.line = W.Texture(b, "ARTWORK", COLORS.neutral, 2)
    b.line:SetPoint("BOTTOMLEFT", 1, 1); b.line:SetHeight(2)
    b.name = W.Text(b, 13, { 0.95, 0.95, 0.95 }, "LEFT")
    CardText(b.name)
    b.name:SetPoint("LEFT", 28, 1)
    b.name:SetPoint("RIGHT", -50, 1)
    b.name:SetWordWrap(false)
    b.time = W.Text(b, 13, { 0.95, 0.95, 0.95 }, "RIGHT")
    CardText(b.time)
    b.time:SetPoint("RIGHT", -7, 1)
    bars[i] = b
    return b
end

local function SetWidth(w)
    f:SetWidth(w)
    for _, b in ipairs(bars) do b:SetWidth(w) end
end

--------------------------------------------------------------------------------
-- The game's own countdown bar (battle start, and the group's pull countdown): same bar, our look, our spot.
-- Only looks and place are touched, after the game has set it up; it still runs itself, big numbers included.
--------------------------------------------------------------------------------
local START_W = 260
local spot = CreateFrame("Frame", "CysStartTimerFrame", UIParent)
spot:SetSize(START_W, BAR_H)
spot:SetPoint("TOP", UIParent, "TOP", 0, -98)
CUI:RegisterMovable(spot, "starttimer", "Battle and pull countdown", { point = "TOP", x = 0, y = -98 })

local dressed = {} -- the game's frame -> our pieces
local function Dress(t)
    local bar = t.bar
    local d = {}
    dressed[t] = d
    for _, r in ipairs({ bar:GetRegions() }) do
        if r ~= bar.timeText then r:SetAlpha(0) end -- the metal border and the old backdrop
    end
    bar:SetSize(START_W, BAR_H)
    bar:ClearAllPoints(); bar:SetPoint("CENTER", t, "CENTER")
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    local fill = bar:GetStatusBarTexture()
    fill:SetAlpha(1)
    local c = COLORS.neutral
    bar:SetStatusBarColor(c[1], c[2], c[3], 0.18)
    Card(bar)
    fill:SetDrawLayer("ARTWORK", 0)
    d.line = W.Texture(bar, "ARTWORK", c, 2)
    d.line:SetPoint("BOTTOMLEFT", 1, 1); d.line:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT", 0, 1); d.line:SetHeight(2)
    d.name = W.Text(bar, 13, { 0.95, 0.95, 0.95 }, "LEFT"); CardText(d.name)
    d.name:SetPoint("LEFT", 10, 1)
    local time = bar.timeText
    time:SetFont(CysUICompat.Font(), CysUICompat.FontSize(14), "")
    time:SetTextColor(0.95, 0.95, 0.95); CardText(time)
    time:SetDrawLayer("OVERLAY", 3)
    time:ClearAllPoints(); time:SetPoint("RIGHT", -9, 1)
    time:SetHeight(0)
end
local function PlaceStart()
    local n = 0
    for _, t in ipairs(TimerTracker and TimerTracker.timerList or {}) do
        if t.bar and not t.isFree then
            if not dressed[t] then Dress(t) end
            local battle = t.type == 0
            dressed[t].name:SetText(battle and "Battle begins" or t.type == 2 and "Pull" or "Starts in")
            t:ClearAllPoints()
            t:SetPoint("CENTER", spot, "CENTER", 0, -n * (BAR_H + GAP))
            t.bar:SetShown(not battle or db.startWhere == "bar")
            n = n + 1
        end
    end
end
if TimerTracker and TimerTracker_StartTimerOfType then
    hooksecurefunc("TimerTracker_StartTimerOfType", PlaceStart)
    PlaceStart() -- one that was already running (after a /reload)
end
local sampleStart
local function SampleStart(on)
    if on and not sampleStart then
        sampleStart = CreateFrame("Frame", nil, spot)
        sampleStart:SetAllPoints()
        Card(sampleStart)
        local c = COLORS.neutral
        local fill = W.Texture(sampleStart, "ARTWORK", { c[1], c[2], c[3], 0.18 }, 0)
        fill:SetPoint("TOPLEFT", 1, -1); fill:SetPoint("BOTTOMLEFT", 1, 1); fill:SetWidth(START_W * 0.7)
        local line = W.Texture(sampleStart, "ARTWORK", c, 2)
        line:SetPoint("BOTTOMLEFT", 1, 1); line:SetSize(START_W * 0.7, 2)
        local a = W.Text(sampleStart, 13, { 0.95, 0.95, 0.95 }, "LEFT"); CardText(a); a:SetPoint("LEFT", 10, 1); a:SetText("Battle begins")
        local b = W.Text(sampleStart, 14, { 0.95, 0.95, 0.95 }, "RIGHT"); CardText(b); b:SetPoint("RIGHT", -9, 1); b:SetText("1:24")
    end
    if sampleStart then sampleStart:SetShown(on and true or false) end
end

--------------------------------------------------------------------------------
-- What is running: key -> { label, color, ends, total, icon, poi, about }
--   about = the time is at most this long (it was already being taken when you arrived)
--------------------------------------------------------------------------------
local timers = {}
local test = nil
local cur, curID            -- this battleground's row of BGS, and its instance ID
local nodes, scanned = {}, false
local score = {}            -- Alliance / Horde: points, since (when they last moved), bases
local win, need             -- the score bar and the "hold N bases" bar
local burned = 0
local flagsWere = {}

local function Add(key, label, color, secs, icon, poi, about)
    timers[key] = { label = label, color = color, ends = GetTime() + secs, total = secs, icon = icon, poi = poi, about = about }
    return timers[key]
end

local function MapID()
    local ok, _, kind, _, _, _, _, _, id = pcall(GetInstanceInfo)
    if not ok or Secret(kind) or Secret(id) then return nil end
    return kind == "pvp" and id or nil
end

-- capture times outlive a /reload (kept with the server's clock, dropped when you leave)
local function Kept()
    local k = CysUICharDB.pvpNodes
    if type(k) ~= "table" or k.map ~= curID then
        k = { map = curID, list = {} }
        CysUICharDB.pvpNodes = k
    end
    return k.list
end

--------------------------------------------------------------------------------
-- Who wins, when, and with how many bases. Left = Alliance, right = Horde, like the game's own score.
--------------------------------------------------------------------------------
local function Points(side, now) -- the points right now: the last number shown plus what has built up since
    local s = score[side]
    local r = cur.rate[s.bases] or 0
    return min(score.max, s.points + r * min(now - s.since, cur.tick[s.bases] or 0))
end

local function Predict()
    win, need = nil, nil
    if not cur or not cur.rate or not score.max then return end
    local now = GetTime()
    local a, h = Points("Alliance", now), Points("Horde", now)
    local ba, bh = score.Alliance.bases, score.Horde.bases
    if score.Alliance.points >= score.max or score.Horde.points >= score.max then return end

    -- play it forward: every base being taken now is held when its time is up
    local coming = {}
    for key, t in pairs(timers) do
        if t.side and t.ends > now then coming[#coming + 1] = { at = t.ends - now, side = t.side } end
    end
    table.sort(coming, function(x, y) return x.at < y.at end)
    local at, i, winner = 0, 1, nil
    local a2, h2, b1, b2 = a, h, ba, bh
    while true do
        local ra, rh = cur.rate[b1] or 0, cur.rate[b2] or 0
        local ta = ra > 0 and (score.max - a2) / ra or huge
        local th = rh > 0 and (score.max - h2) / rh or huge
        local e = coming[i]
        local step = e and e.at - at or huge
        local done = min(ta, th)
        if done <= step then
            if done == huge then break end
            at = at + done
            winner = ta <= th and "Alliance" or "Horde"
            a2, h2 = a2 + ra * done, h2 + rh * done
            break
        end
        at, a2, h2 = at + step, a2 + ra * step, h2 + rh * step
        if e.side == "Alliance" then b1 = min(cur.total, b1 + 1) else b2 = min(cur.total, b2 + 1) end
        i = i + 1
    end
    if winner then
        local other = min(score.max - 10, floor((winner == "Alliance" and h2 or a2) / 10) * 10)
        win = { side = winner, ends = now + at, other = other,
                part = 1 - (winner == "Alliance" and a or h) / score.max }
    end

    -- the fewest bases that win it for you when they hold all the others
    local me = MySide()
    local mine, theirs = me == "Alliance" and a or h, me == "Alliance" and h or a
    for n = 1, cur.total do
        local r = cur.rate[cur.total - n] or 0
        if (score.max - mine) / cur.rate[n] < (r > 0 and (score.max - theirs) / r or huge) then
            need = { n = n, have = score[me].bases }
            break
        end
    end
end

local function Held(icons)
    local n = 0
    for _, i in ipairs(type(icons) == "table" and not Secret(icons) and icons or {}) do
        if Num(i.iconState) == 2 then n = n + 1 end -- 1 = being taken, 2 = held
    end
    return n
end

local function ReadScore()
    if not cur or not cur.score or not C_UIWidgetManager then return end
    local s = Ask(C_UIWidgetManager.GetDoubleStatusBarWidgetVisualizationInfo, cur.score)
    local b = Ask(C_UIWidgetManager.GetDoubleStateIconRowVisualizationInfo, cur.bases)
    if not s or not b then return end
    local a, h, top = Num(s.leftBarValue), Num(s.rightBarValue), Num(s.leftBarMax)
    if not a or not h or not top or top <= 0 then return end
    local now = GetTime()
    local known = score.max ~= nil
    score.max = top
    for side, v in pairs({ Alliance = { a, Held(b.leftIcons) }, Horde = { h, Held(b.rightIcons) } }) do
        local o = score[side]
        if not o then
            score[side] = { points = v[1], since = now, bases = v[2] }
        else
            local up = v[1] - o.points
            if known and cur.jump and up >= cur.jump and up <= 250 then
                Add("flags", "Flag is back", COLORS.neutral, cur.back, BANNER[side])
            end
            if up ~= 0 or v[2] ~= o.bases then o.since = now end
            o.points, o.bases = v[1], v[2]
        end
    end
    Predict()
end

-- Warsong Gulch: "1/3"; one more than before = a capture
local function ReadFlags(id)
    local i = C_UIWidgetManager and Ask(C_UIWidgetManager.GetIconAndTextWidgetVisualizationInfo, id)
    local text = i and not Secret(i.text) and type(i.text) == "string" and i.text
    local n = text and tonumber(text:match("(%d+)%D+%d+"))
    if not n then return end
    if flagsWere[id] and n > flagsWere[id] then
        Add("flags", "Flags are back", COLORS.neutral, cur.back, BANNER[id == 1891 and "Alliance" or "Horde"])
    end
    flagsWere[id] = n
end

--------------------------------------------------------------------------------
-- Bases, towers and graveyards: the map says who is taking what
--------------------------------------------------------------------------------
local function ReadMap()
    if not cur or not cur.cap or not C_AreaPoiInfo then return end
    local map = Ask(C_Map and C_Map.GetBestMapForUnit, "player")
    local ids = map and Ask(C_AreaPoiInfo.GetAreaPOIForMap, map)
    if type(ids) ~= "table" or #ids == 0 then return end
    local first, changed, down = not scanned, false, 0
    local lost = cur.burned and cur.burned[MySide()]
    for _, id in ipairs(ids) do
        if lost and lost[id] then down = down + 1 end
        local i = Ask(C_AreaPoiInfo.GetAreaPOIInfo, map, id)
        local name = i and not Secret(i.name) and i.name
        if name and name ~= "" then
            scanned = true
            local icon = Num(i.textureIndex)
            local side = (cur.poi and cur.poi[id]) or (cur.icons and icon and cur.icons[icon]) or false
            if nodes[name] ~= side then
                nodes[name] = side
                changed = true
                local kept, key = Kept(), "node:" .. name
                if not side then
                    timers[key], kept[name] = nil, nil
                else
                    local secs, about = cur.cap, nil
                    if first then -- already being taken when we look for the first time
                        local k = kept[name]
                        local left = k and k.side == side and k.ends - GetServerTime() or 0
                        if left > 0 and left <= cur.cap then secs = left else about = true end
                    end
                    if not about then kept[name] = { side = side, ends = GetServerTime() + secs } end
                    local t = Add(key, name, COLORS[side], secs, nil, icon, about)
                    t.total, t.side = cur.cap, side
                end
            end
        end
    end
    if lost then burned = down end
    if changed then Predict() end
end

local function Enter()
    local id = MapID()
    if id == curID and id then ReadMap(); ReadScore() return end
    curID, cur = id, id and BGS[id] or nil
    wipe(timers); wipe(nodes); wipe(score); wipe(flagsWere)
    scanned, win, need, burned = false, nil, nil, 0
    if not id then CysUICharDB.pvpNodes = nil return end
    if not cur then return end
    if cur.flagScore then for w in pairs(cur.flagScore) do ReadFlags(w) end end
    ReadMap()
    ReadScore()
end

local function Over() -- the match is decided
    wipe(timers); wipe(nodes)
    win, need, scanned = nil, nil, false
    if cur then cur = nil end -- curID stays: nothing more to count until you leave
end

-- the start, from the chat line (the game's own timer takes over for the last part)
local function OnStart(msg)
    if timers.start and timers.start.exact then return end
    msg = msg:lower()
    if not msg:find("begin") then return end
    local n = msg:match("(%d+) minute")
    local secs = n and tonumber(n) * 60
    if not secs then n = msg:match("(%d+) second"); secs = n and tonumber(n) end
    if not secs and msg:find("half a minute") then secs = 30 end
    if secs then Add("start", "Battle begins", COLORS.neutral, secs, ICONS .. "Spell_Nature_TimeStop") end
end

--------------------------------------------------------------------------------
-- Gather what to show
--------------------------------------------------------------------------------
local list = {}
local function Put(t) list[#list + 1] = t end
local function Wants(key)
    if key == "start" then -- the game's own bar shows it, unless you want it in this list or only the chat line is known
        return db.startWhere == "list" or (db.startWhere == "bar" and not (timers.start.exact and TimerTracker))
    elseif key == "flags" then return db.flags end
    return db.nodes
end

local function Collect()
    wipe(list)
    local now = GetTime()
    if test then
        for _, t in ipairs(test) do Put(t) end
        return
    end

    if win and db.score then
        local left = win.ends - now
        if left > 0 then
            local a, h = win.side == "Alliance" and score.max or win.other, win.side == "Horde" and score.max or win.other
            Put({ rank = 1, label = format("%s wins |cff6FA0FF%d|r - |cffFF6A5A%d|r", win.side, a, h), color = COLORS[win.side],
                  left = left, part = win.part, icon = BANNER[win.side] })
        end
    end
    if need and db.need then
        Put({ rank = 2, label = format("Hold %d base%s to win", need.n, need.n == 1 and "" or "s"), text = format("%d of %d", need.have, need.n),
              color = need.have >= need.n and COLORS.good or COLORS.flag, part = min(1, need.have / need.n), icon = ICONS .. "INV_Misc_Map_01" })
    end

    if db.flag and IsPVPTimerRunning and Ask(IsPVPTimerRunning) then
        local ms = Num(Ask(GetPVPTimer))
        if ms and ms > 0 then
            Put({ label = "PvP flag drops", color = COLORS.flag, left = ms / 1000, total = 300, icon = BANNER[MySide()] })
        end
    end

    if db.queue and GetMaxBattlefieldID then
        for i = 1, GetMaxBattlefieldID() do
            local status, map = GetBattlefieldStatus(i)
            if status == "confirm" and GetBattlefieldPortExpiration then
                local left = Num(GetBattlefieldPortExpiration(i))
                if left and left > 0 then
                    Put({ label = "Enter " .. (map or "battleground"), color = COLORS.good, left = left, total = 90, urgent = 15, icon = ICONS .. "Ability_TownWatch" })
                end
            elseif status == "queued" then
                local waited = (GetBattlefieldTimeWaited and GetBattlefieldTimeWaited(i) or 0) / 1000
                local est = (GetBattlefieldEstimatedWaitTime and GetBattlefieldEstimatedWaitTime(i) or 0) / 1000
                Put({ label = map or "Battleground", color = COLORS.neutral, icon = ICONS .. "INV_Misc_PocketWatch_01",
                      text = est > 0 and format("%s / %s", Clock(waited), Clock(est)) or Clock(waited),
                      part = est > 0 and min(1, waited / est) or 1, rank = 9 })
            end
        end
    end

    if db.rez and UnitIsGhost("player") and GetAreaSpiritHealerTime then
        local left = Num(Ask(GetAreaSpiritHealerTime))
        if left and left > 0 then
            Put({ label = "Resurrection", color = COLORS.rez, left = left, total = 30, icon = ICONS .. "Spell_Holy_Resurrection" })
        end
    end

    if db.boss and cur and cur.bossTime and burned < 4 and C_PvP and Ask(C_PvP.GetActiveMatchState) == 3 then
        local left = cur.bossTime - (Num(Ask(C_PvP.GetActiveMatchDuration)) or cur.bossTime)
        if left > 0 then
            local me = MySide()
            local spell = cur.bossSpell[me]
            local foe = me == "Alliance" and "Horde" or "Alliance"
            Put({ label = format("%s x%d", C_Spell and Ask(C_Spell.GetSpellName, spell) or "Enemy boss buff", 4 - burned), color = COLORS[foe],
                  left = left, total = cur.bossTime, icon = C_Spell and Ask(C_Spell.GetSpellTexture, spell) or BANNER[foe] })
        end
    end

    for key, t in pairs(timers) do
        local left = t.ends - now
        if left <= 0 then
            timers[key] = nil
        elseif Wants(key) then
            Put({ label = t.label, color = t.color, left = left, total = t.total, icon = t.icon, poi = t.poi, about = t.about, urgent = t.side and 10 })
        end
    end
    table.sort(list, function(a, b)
        local ra, rb = a.rank or 5, b.rank or 5
        if ra ~= rb then return ra < rb end
        if a.left ~= b.left then return (a.left or huge) < (b.left or huge) end
        return a.label < b.label
    end)
end

local function Paint()
    Collect()
    local n = min(#list, MAXBARS)
    for i = 1, n do
        local t, b = list[i], Bar(i)
        local c = t.color
        if b.look ~= (t.poi or t.icon) then
            b.look = t.poi or t.icon
            if t.poi and C_Minimap and C_Minimap.GetPOITextureCoords then
                b.icon:SetTexture(136441) -- the map's own icon sheet
                b.icon:SetTexCoord(C_Minimap.GetPOITextureCoords(t.poi))
            else
                b.icon:SetTexture(t.icon or BANNER.Alliance)
                b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            end
        end
        b.name:SetText(t.label)
        b.time:SetText(t.text or ((t.about and "< " or "") .. Clock(t.left)))
        b.name:SetPoint("RIGHT", t.text and #t.text > 6 and -86 or -50, 1)
        if t.urgent and t.left < t.urgent then b.time:SetTextColor(1, 0.541, 0.169) else b.time:SetTextColor(0.95, 0.95, 0.95) end
        local part = max(0, min(1, t.part or (t.total and t.left / t.total) or 1))
        local w = b:GetWidth()
        b.line:SetColorTexture(c[1], c[2], c[3], 1)
        b.line:SetWidth(max(0.01, (w - 2) * part))
        b.fill:SetColorTexture(c[1], c[2], c[3], 0.16)
        b.fill:SetWidth(max(0.01, (w - 2) * part - 22))
        b:Show()
    end
    for i = n + 1, #bars do bars[i]:Hide() end
end

local acc = 0
f:SetScript("OnUpdate", function(_, e)
    acc = acc + e
    if acc < 0.2 then return end
    acc = 0
    Paint()
end)

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
local popped = {}
local function QueuePop()
    if not db.pop or not GetMaxBattlefieldID then return end
    for i = 1, GetMaxBattlefieldID() do
        local now = GetBattlefieldStatus(i) == "confirm"
        if now and not popped[i] then
            if FlashClientIcon then pcall(FlashClientIcon) end -- the taskbar icon, for when you are alt-tabbed
            if GetCVar and GetCVar("Sound_EnableSFX") == "0" then pcall(PlaySound, SOUNDKIT and SOUNDKIT.PVP_THROUGH_QUEUE or 8459, "Master") end
        end
        popped[i] = now
    end
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "CHAT_MSG_BG_SYSTEM_NEUTRAL", "START_TIMER", "AREA_POIS_UPDATED", "UPDATE_UI_WIDGET",
                     "UPDATE_BATTLEFIELD_STATUS", "PVP_MATCH_COMPLETE" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, e, a, b, c)
    if e == "PLAYER_ENTERING_WORLD" then
        Enter()
    elseif e == "UPDATE_UI_WIDGET" then
        local id = cur and type(a) == "table" and not Secret(a) and Num(a.widgetID)
        if not id then return end
        if cur.flagScore then
            if cur.flagScore[id] then ReadFlags(id) end
        elseif id == cur.score or id == cur.bases then
            ReadScore()
        end
    elseif e == "AREA_POIS_UPDATED" then
        ReadMap()
    elseif e == "START_TIMER" then
        if Num(a) ~= 0 or not Num(b) then return end -- 0 = a PvP match starting
        if b <= 0 then timers.start = nil return end
        local t = Add("start", "Battle begins", COLORS.neutral, b, ICONS .. "Spell_Nature_TimeStop")
        t.exact, t.total = true, max(b, Num(c) or 0)
    elseif e == "UPDATE_BATTLEFIELD_STATUS" then
        QueuePop()
    elseif e == "PVP_MATCH_COMPLETE" then
        Over()
    elseif type(a) == "string" and not Secret(a) then
        OnStart(a)
    end
end)

local SAMPLE = {
    { label = "Alliance wins |cff6FA0FF2000|r - |cffFF6A5A1640|r", color = COLORS.Alliance, left = 402, part = 0.45, icon = BANNER.Alliance },
    { label = "Hold 3 bases to win", text = "3 of 3", color = COLORS.good, part = 1, icon = ICONS .. "INV_Misc_Map_01" },
    { label = "Resurrection", color = COLORS.rez, left = 9, total = 30, icon = ICONS .. "Spell_Holy_Resurrection" },
    { label = "Lumber Mill", color = COLORS.Alliance, left = 18, total = 60, poi = 22, icon = BANNER.Alliance },
    { label = "Stables", color = COLORS.Horde, left = 41, total = 60, poi = 39, icon = BANNER.Horde },
}
local function Test(on)
    if on == nil then on = not test end
    test = on and SAMPLE or nil
    SampleStart(on)
    Paint()
end
local wasLayout
hooksecurefunc(CUI, "SetLayoutMode", function(_, on)
    if on then wasLayout = not test; Test(true) elseif wasLayout then wasLayout = nil; Test(false) end
end)

SLASH_CYSUIPVP1 = "/cuipvp"
SlashCmdList.CYSUIPVP = function(msg)
    msg = (msg or ""):lower():match("^%s*(%S*)") or ""
    if msg == "test" then
        Test()
        CUI:Print(test and "PvP Timers: sample bars on (/cuipvp test again hides them)." or "PvP Timers: sample bars off.")
    elseif msg == "map" then -- what the map says here: for a battleground we have no data for yet
        local map = Ask(C_Map and C_Map.GetBestMapForUnit, "player")
        CUI:Print(format("PvP Timers: instance %s, map %s, %s", tostring(MapID()), tostring(map), cur and "known" or "no data"))
        for _, id in ipairs(map and Ask(C_AreaPoiInfo.GetAreaPOIForMap, map) or {}) do
            local i = Ask(C_AreaPoiInfo.GetAreaPOIInfo, map, id)
            if i then CUI:Print(format("  %d  %s  icon %s", id, Secret(i.name) and "(locked)" or tostring(i.name), Secret(i.textureIndex) and "(locked)" or tostring(i.textureIndex))) end
        end
    else
        CUI:Print("/cuipvp test - show sample bars to place them (or use Layout mode, PvP Timers).")
        CUI:Print("/cuipvp map - in a battleground: what the map shows (for bug reports).")
    end
end

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("PvP Timers", function(page)
    local width = 480
    local y = -4
    local function Part(title, rows, first)
        W.Header(page, title, width):SetPoint("TOPLEFT", 0, y)
        y = y - 30
        if first then first() end
        for _, o in ipairs(rows) do
            local key = o[1]
            W.Checkbox(page, o[2], function() return db[key] end, function(on) db[key] = on; Paint() end):SetPoint("TOPLEFT", 4, y)
            y = y - 26
        end
        y = y - 8
    end
    Part("In a battleground", {
        { "nodes", "Bases, towers and graveyards being taken" },
        { "score", "Who wins, when, and the final score" },
        { "need",  "How many bases you need to win" },
        { "flags", "When the flags are back" },
        { "boss",  "The enemy boss's buff (Alterac Valley)" },
        { "rez",   "Spirit Healer's next resurrection (as a ghost)" },
    }, function()
        local l = W.Text(page, 12, T.text)
        l:SetPoint("TOPLEFT", 4, y - 4)
        l:SetText("Battle start countdown")
        W.Dropdown(page, 230, { { "bar", "Its own bar" }, { "list", "With the other timers" }, { "off", "Only the big numbers" } },
            function() return db.startWhere end, function(v) db.startWhere = v; PlaceStart(); Paint() end):SetPoint("TOPLEFT", 206, y)
        y = y - 28
    end)
    Part("Everywhere", {
        { "queue", "Queue: time waited, time left to enter" },
        { "pop",   "Flash the taskbar icon when a queue pops" },
        { "flag",  "My PvP flag (time until it drops)" },
    })
    W.Header(page, "Look", width):SetPoint("TOPLEFT", 0, y)
    W.Stepper(page, "Bar width", function() return db.width end,
        function(v) db.width = v; SetWidth(v); Paint() end, 160, 360, 10, ""):SetPoint("TOPLEFT", 4, y - 30)

    local tb = W.Button(page, 150, 22, "Show sample bars")
    tb:SetPoint("TOPLEFT", 4, y - 66)
    tb:SetScript("OnClick", function(self)
        Test()
        self.label:SetText(test and "Hide sample bars" or "Show sample bars")
    end)

    W.Notes(page, 4, y - 108, width, "", {
        "Bars are colored by the side taking the base. They go away when it is taken or defended.",
        "Final score: for Arathi Basin and Darkspear Islands. It counts the bases being taken right now as held when their time is up.",
        "A time with < in front: it was already being taken when you joined, so it can be done sooner.",
        "Move the bars in Layout mode: PvP Timers, and Battle and pull countdown. A group's pull countdown uses that bar too.",
    })
end)

    end,
})
