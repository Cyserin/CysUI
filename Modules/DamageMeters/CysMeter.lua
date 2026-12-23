--------------------------------------------------------------------------------
-- Cys's Damage Meter (WoW Forever) - our own meter windows, fed by the game's built-in damage meter
--
-- WoW Forever counts damage, healing, interrupts and the rest itself (addons no longer get a combat log), and
-- hands the finished, already sorted lists to the interface. These windows are ours - flat dark panel, gold edge,
-- class-colored bars - and only ask the game for those lists. No combat log parsing, no per-hit work: they
-- repaint at most a few times a second, and only while there is something new to show.
--
-- Several windows can be open at once, each showing its own thing (damage here, healing per second there, the
-- overall total in a third). Everything about a window is set on the window: click its title strip.
--
-- During combat the game locks the numbers: they may go straight onto a bar or a text, but an addon can't
-- compare or add them. So nothing here does math on a locked amount; bars are filled with the game's own values
-- and the order is the game's own.
--
-- The game's own meter window is only faded out (never hidden, moved or re-parented).
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "meter", name = "Cys's Damage Meter", defaultOff = true,
    desc = "WoW Forever: damage meter windows in the Cys look, fed by the game's built-in meter - damage, DPS, healing, HPS, damage taken, interrupts, dispels; current fight, overall or an earlier fight; as many windows as you like. Light on the CPU: no combat log reading.",
    open = function() CysUI:OpenConfig("Damage Meter") end,
    body = function()
local CUI = CysUI
if not (C_DamageMeter and C_DamageMeter.GetCombatSessionFromType and Enum and Enum.DamageMeterType) then return end
local W = CUI.W
local T = W.T
local Secret = CysUICompat.Secret

CysUIDB.meter = CysUIDB.meter or {}
local db = CysUIDB.meter
local DEFAULTS = { rowH = 18, fontSize = 11, show = "always", hideGame = true, classColors = true, rank = true, rate = 0.5,
    icons = true, pinMe = true, hover = true, more = false, autoCurrent = true,
    hideParty = false, hideRaid = false, hidePvP = false, hideWorld = false, greyOOC = false, timer = false,
    fit = false, growUp = false, quietHead = true, footer = true,
    texture = "shade", smooth = true, iconKind = "class", numbers = "short", second = true, pct = true, -- look of the rows
    reportN = 5, newInstance = "never", wipeDeaths = false, bossLine = true, histKeep = 25, timeline = true, reportClose = true }
for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
-- back to full-size windows: switch off the shrink-to-rows / grow-up look once (both stay in settings)
if not db.fullWinV1 then db.fit, db.growUp, db.fullWinV1 = false, false, true end
-- one entry per window: what it shows and its size. (0.58.10 test builds kept a single window's settings flat.)
if not db.windows then
    db.windows = { { id = 1, mode = db.mode or "damage", segment = db.segment or "current", width = db.width or 220, rows = db.rows or 6 } }
    db.winSeq = 1
end
local MAX_WINDOWS = 5

local FLAT = "Interface\\Buttons\\WHITE8X8"
local HEAD = 18
local FOOT = 16 -- the group total line at the bottom
local COLH = 14 -- the column names strip of an Overview (all-in-one) window
local function FootH() return db.footer and FOOT or 0 end
local function ColH(win) return (win and win.cfg and win.cfg.mode == "aio") and COLH or 0 end
local function WinH(rows, win) return HEAD + ColH(win) + rows * (db.rowH + 1) + 2 + FootH() end
local DT, ST = Enum.DamageMeterType, Enum.DamageMeterSessionType or {}
local MODES = {}
for _, m in ipairs({
    -- group = the heading it sits under in the mode menu; tag = a small note on the right of its line
    { key = "damage",     label = "Damage",             type = DT.DamageDone,       per = true, group = "Damage" },
    { key = "dps",        label = "DPS",                type = DT.Dps,              per = true, first = true, group = "Damage" },
    { key = "taken",      label = "Damage taken",       type = DT.DamageTaken,      group = "Damage" },
    { key = "avoidable",  label = "Avoidable damage taken", type = DT.AvoidableDamageTaken, group = "Damage" },
    { key = "enemy",      label = "Enemy damage taken", type = DT.EnemyDamageTaken, group = "Damage" },
    { key = "healing",    label = "Healing",            type = DT.HealingDone,      per = true, group = "Healing" },
    { key = "hps",        label = "HPS",                type = DT.Hps,              per = true, first = true, group = "Healing" },
    { key = "absorbs",    label = "Absorbs",            type = DT.Absorbs,          group = "Healing" },
    { key = "interrupts", label = "Interrupts",         type = DT.Interrupts,       group = "Utility" },
    { key = "dispels",    label = "Dispels",            type = DT.Dispels,          group = "Utility" },
    { key = "deaths",     label = "Deaths",             type = DT.Deaths,           group = "Utility" },
}) do
    if m.type ~= nil then MODES[#MODES + 1] = m end
end
local MODE_GROUPS = { "Damage", "Healing", "Utility" }
local function ModeByKey(key)
    for _, m in ipairs(MODES) do if m.key == key then return m end end
    return nil
end

-- Overview (all-in-one) window: one row per player, several columns side by side (DPS, damage, HPS, interrupts,
-- deaths...). Each column reads its own list from the game. src = which list (a mode key), field = what to show.
local COLS = {}
for _, c in ipairs({
    { key = "dps",     label = "DPS",    name = "DPS",          mode = "dps",        src = "damage",     field = "per",   w = 44 },
    { key = "damage",  label = "Damage", name = "Damage",       mode = "damage",     src = "damage",     field = "total", w = 46, color = { 0.85, 0.85, 0.85 } },
    { key = "hps",     label = "HPS",    name = "HPS",          mode = "hps",        src = "healing",    field = "per",   w = 40, color = { 0.62, 0.89, 0.68 } },
    { key = "healing", label = "Heal",   name = "Healing",      mode = "healing",    src = "healing",    field = "total", w = 46, color = { 0.62, 0.89, 0.68 } },
    { key = "absorbs", label = "Absorb", name = "Absorbs",      mode = "absorbs",    src = "absorbs",    field = "total", w = 44, color = { 0.62, 0.89, 0.68 } },
    { key = "taken",   label = "Taken",  name = "Damage taken", mode = "taken",      src = "taken",      field = "total", w = 46 },
    { key = "ints",    label = "Ints",   name = "Interrupts",   mode = "interrupts", src = "interrupts", field = "total", w = 30 },
    { key = "dispels", label = "Disp",   name = "Dispels",      mode = "dispels",    src = "dispels",    field = "total", w = 30 },
    { key = "deaths",  label = "Deaths", name = "Deaths",       mode = "deaths",     src = "deaths",     field = "count", w = 38 },
}) do
    if ModeByKey(c.mode) and ModeByKey(c.src) then COLS[#COLS + 1] = c end
end
local AIO_DEFAULT = { dps = true, damage = true, hps = true, ints = true, deaths = true }
local AIO_W, AIO_MAXCOLS = 340, 6
local function AioCols(win) -- the columns this window shows, in the fixed order above
    local cfg = win.cfg
    if type(cfg.cols) ~= "table" then
        cfg.cols = {}
        for k in pairs(AIO_DEFAULT) do cfg.cols[k] = true end
    end
    local list = {}
    for _, c in ipairs(COLS) do if cfg.cols[c.key] then list[#list + 1] = c end end
    if #list == 0 and COLS[1] then list[1] = COLS[1] end
    return list
end
-- the column the rows are ordered and barred by: the first one that isn't Deaths
local function AioPrimary(win)
    for _, c in ipairs(AioCols(win)) do if c.src ~= "deaths" then return c end end
    return COLS[1]
end

local function Mode(win)
    if win.cfg.mode == "aio" then -- the column a breakdown is open for, else the one the rows follow
        local c = win.bdCol or AioPrimary(win)
        return (c and ModeByKey(c.mode)) or MODES[1]
    end
    return ModeByKey(win.cfg.mode) or MODES[1]
end

local wins = {}
local Paint, Queue, CreateWindow, CloseWindow, UpdateShown, OpenMenu, CloseMenu, NewWindow, ResetAll, PaintAll, MenuFor

--------------------------------------------------------------------------------
-- Numbers. A plain number is shortened here (397, 1.2K, 12K, 3.4M). A locked one (in combat) can't be compared
-- or rounded by an addon, so the game shortens it with the same rules; the text it hands back can only be shown.
--------------------------------------------------------------------------------
local SHORT = { breakpointData = {
    { breakpoint = 1000000, abbreviation = "M", significandDivisor = 100000, fractionDivisor = 10, abbreviationIsGlobal = false },
    { breakpoint = 10000,   abbreviation = "K", significandDivisor = 1000,   fractionDivisor = 1,  abbreviationIsGlobal = false },
    { breakpoint = 1000,    abbreviation = "K", significandDivisor = 100,    fractionDivisor = 10, abbreviationIsGlobal = false },
    { breakpoint = 1,       abbreviation = "",  significandDivisor = 1,      fractionDivisor = 1,  abbreviationIsGlobal = false },
} }
local function Short(v)
    if type(v) == "number" and not Secret(v) then
        if v >= 1000000 then return string.format("%.1fM", v / 1000000), "%s" end
        if v >= 10000 then return string.format("%dK", v / 1000 + 0.5), "%s" end
        if v >= 1000 then return string.format("%.1fK", v / 1000), "%s" end
        return string.format("%d", v + 0.5), "%s"
    end
    if AbbreviateNumbers then
        local ok, text = pcall(AbbreviateNumbers, v, SHORT)
        if ok and text ~= nil then return text, "%s" end
        ok, text = pcall(AbbreviateNumbers, v)
        if ok and text ~= nil then return text, "%s" end
    end
    return v, "%d"
end

-- Bars: the texture picked in the settings (or any bar texture other addons share), an optional soft shade over the
-- fill, and the game's own easing so bars glide to their new length (it works on locked values too).
local TEXTURES = {
    { "shade", "Soft shade" }, { "flat", "Flat" },
    { "Interface\\TargetingFrame\\UI-StatusBar", "Blizzard" },
    { "Interface\\RaidFrame\\Raid-Bar-Hp-Fill", "Blizzard raid" },
    { "Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar", "Blizzard skills" },
}
local function BarTexture()
    local t = db.texture
    if t == "shade" or t == "flat" or type(t) ~= "string" then return FLAT end
    if t:sub(1, 4) == "lsm:" then
        local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
        return LSM and LSM:Fetch("statusbar", t:sub(5), true) or FLAT
    end
    return t
end
local function TextureOptions()
    local out = {}
    for _, t in ipairs(TEXTURES) do out[#out + 1] = t end
    local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
    for _, name in ipairs(LSM and LSM:List("statusbar") or {}) do if #out < 26 then out[#out + 1] = { "lsm:" .. name, name } end end
    return out
end
local function StyleBar(bar)
    bar:SetStatusBarTexture(BarTexture())
    if not bar.shade and bar.CreateTexture and CreateColor then
        local s = bar:CreateTexture(nil, "ARTWORK", nil, 2)
        bar.shade = s
        s:SetTexture(FLAT)
        if not (s.SetGradient and pcall(s.SetGradient, s, "VERTICAL", CreateColor(0, 0, 0, 0.30), CreateColor(1, 1, 1, 0.10))) then s:SetAlpha(0) end
    end
    if bar.shade then
        bar.shade:ClearAllPoints()
        bar.shade:SetAllPoints(bar:GetStatusBarTexture())
        bar.shade:SetShown(db.texture == "shade")
    end
end
local EASE = Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut
local function Fill(bar, v)
    if EASE and db.smooth then return pcall(bar.SetValue, bar, v, EASE) end
    return pcall(bar.SetValue, bar, v)
end
-- a number on a window row: shortened (12.3K) or in full (12,345). Locked ones in full are written by the game.
local function Num(v)
    if db.numbers ~= "full" then return Short(v) end
    if type(v) == "number" and not Secret(v) then
        local s = string.format("%d", v + 0.5)
        while true do
            local n
            s, n = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
            if n == 0 then break end
        end
        return s, "%s"
    end
    return v, "%d"
end

-- Who a row belongs to, for asking the game for one player's spells. Usually the row says so itself. Where the game
-- locks that during a fight, the group's own ids are still open: matched by name, or by class when only one player
-- in the group has that class.
local groupIds
local function GroupIds()
    if groupIds then return groupIds end
    groupIds = { name = {}, class = {}, n = {} }
    local function Add(unit)
        local okG, g = pcall(UnitGUID, unit)
        if not (okG and type(g) == "string" and not Secret(g)) then return end
        local okN, name = pcall(GetUnitName or UnitName, unit)
        if okN and type(name) == "string" and not Secret(name) then groupIds.name[name] = g end
        local okC, _, class = pcall(UnitClass, unit)
        if okC and type(class) == "string" and not Secret(class) then
            groupIds.n[class] = (groupIds.n[class] or 0) + 1
            groupIds.class[class] = g
        end
    end
    if IsInRaid and IsInRaid() then for i = 1, 40 do if UnitExists("raid" .. i) then Add("raid" .. i) end end
    else Add("player"); for i = 1, 4 do if UnitExists("party" .. i) then Add("party" .. i) end end end
    return groupIds
end
local function WhoIs(src)
    local g = src.sourceGUID
    if g ~= nil and not Secret(g) then return g end
    if src.isLocalPlayer == true then
        local ok, mine = pcall(UnitGUID, "player")
        if ok and mine then return mine end
    end
    local ids = GroupIds()
    if type(src.name) == "string" and not Secret(src.name) and ids.name[src.name] then return ids.name[src.name] end
    local class = src.classFilename
    if type(class) == "string" and not Secret(class) and ids.n[class] == 1 then return ids.class[class] end
    return g
end

local function SessionKind(win) return win.cfg.segment == "overall" and ST.Overall or ST.Current end

-- The game's fight clock can run on from hours ago on WoW Forever: a 35 second fight then counts as 3.6 hours and
-- every per-second number comes out near zero. So we time the fight ourselves. When the game's clock is far off, the
-- per-second numbers are worked out from the total and our time. Mid-fight the totals are locked and can't be
-- divided, so then the per-second part is left out until the fight ends.
local clock = { own = {} } -- start, stop, last, bad; own = fight id -> our length, for fights the game timed wrong
local function ClockSecs()
    local stop = clock.stop or GetTime()
    if clock.stop and clock.last and IsInGroup and IsInGroup() then stop = max(stop, clock.last) end -- dead while the group fights on
    return max(1, stop - clock.start)
end
local function ClockTest() -- mid-fight: only the game's fight length can be read
    if not clock.start or clock.stop or not C_DamageMeter.GetSessionDurationSeconds then return end
    local ok, d = pcall(C_DamageMeter.GetSessionDurationSeconds, ST.Current)
    if ok and type(d) == "number" and not Secret(d) then clock.bad = d > ClockSecs() + 120 end
end
local function ClockDone() -- after the fight: what length do the game's own numbers add up to?
    if not clock.start or not clock.stop then return end
    local ok, s = pcall(C_DamageMeter.GetCombatSessionFromType, ST.Current, DT.DamageDone)
    local src = ok and type(s) == "table" and type(s.combatSources) == "table" and s.combatSources[1]
    local total, per = src and src.totalAmount, src and src.amountPerSecond
    if type(total) == "number" and type(per) == "number" and not Secret(total) and not Secret(per) and total > 0 then
        clock.bad = per <= 0 or total / per > ClockSecs() + 120
    end
    if not clock.bad then return end
    local okL, list = pcall(C_DamageMeter.GetAvailableCombatSessions)
    local newest = okL and type(list) == "table" and list[#list]
    local id = type(newest) == "table" and newest.sessionID
    if type(id) == "number" and not Secret(id) and id ~= clock.before then clock.own[id] = ClockSecs() end
end
local function ClockNewest()
    local ok, list = pcall(C_DamageMeter.GetAvailableCombatSessions)
    local s = ok and type(list) == "table" and list[#list]
    local id = type(s) == "table" and s.sessionID
    return type(id) == "number" and not Secret(id) and id or nil
end
-- our length for a fight, only when the game's is wrong: by fight id, or the current fight
local function OwnSecs(id, kind)
    if id then return clock.own[id] end
    if kind == ST.Current and clock.start and clock.bad then return ClockSecs() end
    return nil
end
local function FixRates(t, secs)
    if not (secs and type(t) == "table") then return t end
    pcall(function()
        t.durationSeconds = secs
        for _, list in ipairs({ t.combatSources or false, t.combatSpells or false }) do
            for _, s in ipairs(list or {}) do
                local v = s.totalAmount
                if type(v) == "number" and not Secret(v) then s.amountPerSecond = v / secs else s.amountPerSecond = nil end
            end
        end
    end)
    return t
end
--------------------------------------------------------------------------------
-- Battlegrounds: the game counts enemy players too. They are left out of every list (rows, ranks, bar lengths, group
-- total) except Enemy damage taken. Who is an enemy:
--   - no class on the row: one of ours always has one (this can be read during a fight too)
--   - the game marks the row as Enemy, or it names the other faction and isn't in your group (after the fight)
-- During a fight the game locks that mark. An addon can't read it then, but a bar can: see "Folding" below.
--------------------------------------------------------------------------------
local pvp = { ids = {} } -- ids = fight id -> true, for fights that were in a battleground
local SIDE = Enum.DamageMeterSourceDisplayType or {}
local ALLY, ENEMY = SIDE.Ally or 1, SIDE.Enemy or 2
local function InPvP()
    local _, kind = IsInInstance()
    return kind == "pvp" or kind == "arena"
end
local function MarkPvP(id)
    if type(id) == "number" and not Secret(id) and InPvP() then pvp.ids[id] = true end
end
local function FromPvP(id, kind) -- a fight by its id, or the current / overall one
    if InPvP() then return true end
    if next(pvp.ids) == nil then return false end
    if id then return pvp.ids[id] == true end
    if kind == ST.Overall then return true end
    local newest = ClockNewest()
    return newest ~= nil and pvp.ids[newest] == true
end
local function InGroup(src)
    local ids = GroupIds()
    if type(src.name) == "string" and not Secret(src.name) and ids.name[src.name] then return true end
    local g = src.sourceGUID
    if type(g) == "string" and not Secret(g) then
        for _, id in pairs(ids.name) do if id == g then return true end end
    end
    return false
end
local function IsFoe(src)
    if src.isLocalPlayer == true then return false end
    local class = src.classFilename
    if type(class) == "string" and not Secret(class) and class == "" then return true end
    local side = src.sourceDisplayType
    if side ~= nil and Secret(side) then return nil end -- can't tell right now
    if side == ENEMY then return true elseif side == ALLY then return false end
    local faction = src.factionGroup
    if InPvP() and type(faction) == "string" and not Secret(faction) and faction ~= "" then
        local mine = UnitFactionGroup("player")
        return mine ~= nil and faction ~= mine and not InGroup(src)
    end
    return false
end
-- the list without enemy players. fold = some may be left that an addon can't tell apart until the fight is over;
-- hidden = the group total still has enemy players in it
local function OurSide(session, dtType, id, kind)
    local sources = type(session) == "table" and session.combatSources
    if dtType == DT.EnemyDamageTaken or type(sources) ~= "table" or not FromPvP(id, kind) then return session end
    local keep, unsure, total, top = {}, false, 0, 0
    for i = 1, #sources do
        local src = sources[i]
        local foe = IsFoe(src)
        if foe == nil then unsure = true end
        if not foe then
            keep[#keep + 1] = src
            local v = src.totalAmount
            if total and type(v) == "number" and not Secret(v) then total, top = total + v, max(top, v) else total = nil end
        end
    end
    if #keep == #sources and not unsure then return session end
    -- locked numbers can't be added up: the bars keep the game's own scale then, and the total is marked as not ours
    local out = { combatSources = keep, durationSeconds = session.durationSeconds, hidden = unsure or not total, fold = unsure, noFoes = true,
        totalAmount = total or session.totalAmount, maxAmount = total and top > 0 and top or session.maxAmount }
    return out
end

local function SessionSource(win, src)
    local mode = Mode(win)
    local ok, detail
    if win.segmentID and C_DamageMeter.GetCombatSessionSourceFromID then
        ok, detail = pcall(C_DamageMeter.GetCombatSessionSourceFromID, win.segmentID, mode.type, WhoIs(src), src.sourceCreatureID)
    else
        ok, detail = pcall(C_DamageMeter.GetCombatSessionSourceFromType, SessionKind(win), mode.type, WhoIs(src), src.sourceCreatureID)
    end
    if ok then FixRates(detail, OwnSecs(win.segmentID, SessionKind(win))) end
    return ok, detail
end
local function Fetch(win)
    local mode = Mode(win)
    local ok, session
    if win.segmentID then
        ok, session = pcall(C_DamageMeter.GetCombatSessionFromID, win.segmentID, mode.type)
    else
        ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, SessionKind(win), mode.type)
    end
    if ok and type(session) == "table" then
        return OurSide(FixRates(session, OwnSecs(win.segmentID, SessionKind(win))), mode.type, win.segmentID, SessionKind(win))
    end
    return nil
end
-- one list of a given kind for the window's fight (the Overview window reads several)
local function FetchType(win, dtType, kind)
    local ok, session
    if win.segmentID and not kind then
        ok, session = pcall(C_DamageMeter.GetCombatSessionFromID, win.segmentID, dtType)
    else
        ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, kind or SessionKind(win), dtType)
    end
    if ok and type(session) == "table" then
        local id = not kind and win.segmentID or nil
        return OurSide(FixRates(session, OwnSecs(id, kind or SessionKind(win))), dtType, id, kind or SessionKind(win))
    end
    return nil
end
-- Can the game's meter be used at all on this character right now? (Its own on/off setting only governs the
-- game's window; the counting behind it runs regardless, so that setting is not looked at.)
local function GameOn()
    if C_DamageMeter.IsDamageMeterAvailable then
        local ok, available, reason = pcall(C_DamageMeter.IsDamageMeterAvailable)
        if ok and available == false then return false, reason end
    end
    return true
end

--------------------------------------------------------------------------------
-- Breakdown: point at a row and that player's spells open in a panel beside the window. It is our own panel (not
-- the game tooltip), so it can show locked values during combat too: your own row always, other players whenever
-- the game hands their list out (otherwise it says so and fills in once the fight is over). It follows the fight
-- while you keep pointing.
--
--   header   class tile, name, rank and spec, total, per second and share of the group
--   spells   icon, bar, amount / per second / share. Pet spells sit under one "Wolf (pet)" line (click it to open)
--   targets  out of combat, damage modes: who this player hit, read from the game's Enemy damage taken list
--
-- Shares during a fight: an addon can't divide a locked number, but the game's curve object can map one onto
-- 0-100 for us (two points: 0 -> 0 and the total -> 100), and the result can still be shown.
--------------------------------------------------------------------------------
local BD_W, BD_ROW = 300, 19
local COL_PCT, COL_PER, COL_AMT = 36, 50, 52
local bd, ShowBreakdown

local function Plain(v) return type(v) == "number" and not Secret(v) end

-- a "curve" for shares: our own math when the total is unlocked, the game's curve object when it is locked
local function MakeShare(whole)
    if Plain(whole) then return { plain = whole } end
    if type(whole) ~= "number" or not (C_CurveUtil and C_CurveUtil.CreateCurve) then return nil end
    local ok, curve = pcall(function()
        local c = C_CurveUtil.CreateCurve()
        c:AddPoint(0, 0)
        c:AddPoint(whole, 100)
        return c
    end)
    return ok and curve or nil
end
local function ShareOf(share, part)
    if not share or type(part) ~= "number" then return nil end
    if share.plain then
        if share.plain > 0 and Plain(part) then return part / share.plain * 100 end
        return nil
    end
    local ok, v = pcall(share.Evaluate, share, part)
    if ok and type(v) == "number" then return v end
    return nil
end
local function SetShare(fs, share, part)
    local v = ShareOf(share, part)
    if v == nil or not pcall(fs.SetFormattedText, fs, "%.0f%%", v) then fs:SetText("") end
end

-- spec name from the icon the game hands out (looked up once, out of combat)
local specNames
local function MySpec()
    local ok, name = pcall(function()
        local i = GetSpecialization and GetSpecialization()
        if i then
            local _, specName = GetSpecializationInfo(i)
            if type(specName) == "string" and specName ~= "" then return specName end
        end
        -- talent trees instead: the tree with the most points spent (newer clients return an id first)
        local best, bestPts = nil, 0
        for tab = 1, (GetNumTalentTabs and GetNumTalentTabs() or 0) do
            local r = { GetTalentTabInfo(tab) }
            local tabName, pts
            if type(r[1]) == "number" then tabName, pts = r[2], r[5] else tabName, pts = r[1], r[3] end
            if type(tabName) == "string" and type(pts) == "number" and pts > bestPts then best, bestPts = tabName, pts end
        end
        return best
    end)
    return ok and type(name) == "string" and name ~= "" and name or nil
end
local function SpecName(icon)
    if not Plain(icon) then return nil end
    if not specNames then
        specNames = {}
        pcall(function()
            for classID = 1, (GetNumClasses and GetNumClasses() or 0) do
                for i = 1, (GetNumSpecializationsForClassID and GetNumSpecializationsForClassID(classID) or 0) do
                    local _, name, _, specIcon = GetSpecializationInfoForClassID(classID, i)
                    if specIcon and name then specNames[specIcon] = name end
                end
            end
        end)
    end
    return specNames[icon]
end

local function PerLabel(mode)
    if mode.key == "healing" or mode.key == "hps" then return "HPS" end
    return "DPS"
end

local function NameKey(name)
    if type(name) ~= "string" or Secret(name) then return nil end
    return Ambiguate and Ambiguate(name, "short") or name
end
-- true only for a plain true (a locked flag can't be read, so it counts as no)
local function IsTrue(v)
    local ok, r = pcall(function() return v == true end)
    return ok and r or false
end
-- the caster(s) behind one spell line: one table, or a list of them
local function Casters(sp)
    local d = type(sp) == "table" and sp.combatSpellDetails
    if type(d) ~= "table" then return nil end
    return d[1] and d or { d }
end
-- damage taken: who the spell came from (the mob's name; may be locked, which is fine for a text)
local function SpellFrom(sp)
    local each = Casters(sp)
    local c = each and each[1]
    if type(c) == "table" and type(c.unitName) == "string" then return c.unitName end
    if type(sp.creatureName) == "string" then return sp.creatureName end
    return nil
end
local CLASS_SHEET = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
local SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local MELEE_ICON = "Interface\\Icons\\INV_Sword_04"
local function ClassRGB(class)
    local cc = db.classColors and type(class) == "string" and not Secret(class) and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if cc then return cc.r, cc.g, cc.b end
    return T.accent[1] * 0.8, T.accent[2] * 0.8, T.accent[3] * 0.8
end

-- Enemy damage taken: who hit this enemy, added up per player from the spells that landed on it. Needs plain
-- names and amounts, so it works out of combat (during a fight the plain spell list shows instead).
local function Attackers(spells)
    if type(spells) ~= "table" then return nil end
    local list, by = {}, {}
    for _, sp in ipairs(spells) do
        local each = Casters(sp)
        if each then
            for _, c in ipairs(each) do
                local who = type(c) == "table" and NameKey(c.unitName)
                local amount = type(c) == "table" and ((Plain(c.amount) and c.amount > 0 and c.amount)
                    or (#each == 1 and Plain(sp.totalAmount) and sp.totalAmount)) or nil
                if who and amount then
                    local pet = IsTrue(c.isPet)
                    local key = who .. (pet and "|pet" or "")
                    local a = by[key]
                    if not a then
                        local class = c.unitClassFilename
                        a = { name = who, pet = pet, class = type(class) == "string" and not Secret(class) and class or nil, amount = 0 }
                        by[key] = a
                        list[#list + 1] = a
                    end
                    a.amount = a.amount + amount
                end
            end
        end
    end
    if #list == 0 then return nil end
    table.sort(list, function(a, b) return a.amount > b.amount end)
    return list
end

-- Deaths: the game's death recap for this death, oldest hit first, plus the player's max health if the game has it
local function Recap(src)
    local id = src.deathRecapID
    if not (Plain(id) and id > 0 and C_DeathRecap and C_DeathRecap.GetRecapEvents) then return nil end
    local ok, events = pcall(C_DeathRecap.GetRecapEvents, id)
    if not ok or type(events) ~= "table" then return nil end
    local list = {}
    local at = {} -- the game lists the newest hit first: hits in the same instant keep that order
    for i, e in ipairs(events) do if type(e) == "table" then list[#list + 1] = e; at[e] = i end end
    if #list == 0 then return nil end
    local function TS(e) return Plain(e.timestamp) and e.timestamp or 0 end
    table.sort(list, function(a, b) if TS(a) ~= TS(b) then return TS(a) < TS(b) end return at[a] > at[b] end)
    local okM, maxHP = false, nil
    if C_DeathRecap.GetRecapMaxHealth then okM, maxHP = pcall(C_DeathRecap.GetRecapMaxHealth, id) end
    if not (okM and Plain(maxHP) and maxHP > 0) then -- not handed out: the highest health seen in the recap
        maxHP = nil
        for _, e in ipairs(list) do
            if Plain(e.currentHP) and (not maxHP or e.currentHP > maxHP) then maxHP = e.currentHP end
        end
    end
    return list, maxHP
end
local function PlainText(v) return type(v) == "string" and not Secret(v) and v ~= "" and v or nil end
local function RecapSpell(e)
    local name, event = PlainText(e.spellName), PlainText(e.event)
    if name then return name end
    if event and event:find("SWING") then return "Melee" end
    if event and event:find("ENVIRONMENTAL") then return "Environment" end
    return "?"
end
local function Clock(secs)
    if not Plain(secs) or secs < 0 then return nil end
    return string.format("%d:%02d", math.floor(secs / 60), math.floor(secs % 60))
end

local function BreakRow(i)
    local r = bd.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, bd)
    r:SetHeight(18)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.icon:SetPoint("LEFT", 0, 0)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.bar = CreateFrame("StatusBar", nil, r)
    r.bar:SetPoint("TOPLEFT", 19, 0)
    r.bar:SetPoint("BOTTOMRIGHT", 0, 0)
    r.bar:SetStatusBarTexture(FLAT)
    local back = r.bar:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0.16, 0.16, 0.16, 0.6)
    -- point at a spell (with the breakdown pinned open by a click) for the game's spell tooltip;
    -- click a pet line to open or close its spells
    r:EnableMouse(true)
    r:SetScript("OnEnter", function(self)
        local id = self.spellID
        if id == nil or Secret(id) then return end
        GameTooltip:SetOwner(self, "ANCHOR_NONE")
        GameTooltip:ClearAllPoints()
        GameTooltip:SetPoint("BOTTOMLEFT", bd, "TOPLEFT", 0, 4)
        if pcall(GameTooltip.SetSpellByID, GameTooltip, id) then GameTooltip:Show() else GameTooltip:Hide() end
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnMouseUp", function(self)
        if not self.petKey then return end
        bd.petOpen[self.petKey] = not bd.petOpen[self.petKey] or nil
        if bd.row then ShowBreakdown(bd.row) end
    end)
    local function Col(width, x)
        local fs = r.bar:CreateFontString(nil, "OVERLAY")
        fs:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "")
        fs:SetJustifyH("RIGHT")
        fs:SetWidth(width)
        fs:SetPoint("RIGHT", x, 0)
        fs:SetShadowOffset(1, -1)
        return fs
    end
    r.pct = Col(COL_PCT, -4)
    r.per = Col(COL_PER, -4 - COL_PCT)
    r.amt = Col(COL_AMT, -4 - COL_PCT - COL_PER)
    r.name = r.bar:CreateFontString(nil, "OVERLAY")
    r.name:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "")
    r.name:SetShadowOffset(1, -1)
    r.name:SetPoint("LEFT", 4, 0)
    r.name:SetPoint("RIGHT", r.amt, "LEFT", -4, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    bd.rows[i] = r
    return r
end
local function Heading(i)
    local h = bd.heads[i]
    if h then return h end
    h = CreateFrame("Frame", nil, bd)
    h:SetHeight(14)
    h.text = W.Text(h, 11, T.accent)
    h.text:SetPoint("LEFT", 0, 0)
    local function Lab(width, x)
        local fs = W.Text(h, 10, { 0.6, 0.6, 0.6 }, "RIGHT")
        fs:SetWidth(width)
        fs:SetPoint("RIGHT", x, 0)
        return fs
    end
    h.pct = Lab(COL_PCT, -4)
    h.per = Lab(COL_PER, -4 - COL_PCT)
    h.amt = Lab(COL_AMT, -4 - COL_PCT - COL_PER)
    bd.heads[i] = h
    return h
end

-- who this player hit: the game's Enemy damage taken list, per enemy, the spells that landed on it and who cast
-- them. Out of combat only (enemy ids and amounts are locked during a fight); kept until the fight list changes.
local function Targets(win, src)
    if not DT.EnemyDamageTaken or InCombatLockdown() then return nil end
    local who = NameKey(src.name)
    if not who then return nil end
    local ok, session
    if win.segmentID then
        ok, session = pcall(C_DamageMeter.GetCombatSessionFromID, win.segmentID, DT.EnemyDamageTaken)
    else
        ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, SessionKind(win), DT.EnemyDamageTaken)
    end
    local enemies = ok and type(session) == "table" and session.combatSources
    if type(enemies) ~= "table" then return nil end
    local key = table.concat({ tostring(win.segmentID or win.cfg.segment), who, #enemies,
        tostring(Plain(session.durationSeconds) and session.durationSeconds or ""), tostring(Plain(session.totalAmount) and session.totalAmount or "") }, "|")
    bd.tcache = bd.tcache or {}
    if bd.tcache[key] then return bd.tcache[key] end
    local list = {}
    for e = 1, math.min(#enemies, 30) do
        local enemy = enemies[e]
        local okD, detail
        if win.segmentID and C_DamageMeter.GetCombatSessionSourceFromID then
            okD, detail = pcall(C_DamageMeter.GetCombatSessionSourceFromID, win.segmentID, DT.EnemyDamageTaken, enemy.sourceGUID, enemy.sourceCreatureID)
        else
            okD, detail = pcall(C_DamageMeter.GetCombatSessionSourceFromType, SessionKind(win), DT.EnemyDamageTaken, enemy.sourceGUID, enemy.sourceCreatureID)
        end
        local spells = okD and type(detail) == "table" and detail.combatSpells
        local sum = 0
        if type(spells) == "table" then
            for _, sp in ipairs(spells) do
                local d = sp.combatSpellDetails
                if type(d) == "table" then
                    local each = d[1] and d or { d } -- a list of casters, or a single one
                    for _, c in ipairs(each) do
                        if type(c) == "table" and c.isPet ~= true and NameKey(c.unitName) == who then
                            -- the caster's own amount comes back as 0: with one caster the spell's total is theirs
                            if Plain(c.amount) and c.amount > 0 then
                                sum = sum + c.amount
                            elseif #each == 1 and Plain(sp.totalAmount) then
                                sum = sum + sp.totalAmount
                            end
                        end
                    end
                end
            end
        end
        local name = type(enemy.name) == "string" and not Secret(enemy.name) and enemy.name or nil
        if sum > 0 and name then list[#list + 1] = { name = name, amount = sum } end
    end
    table.sort(list, function(a, b) return a.amount > b.amount end)
    bd.tcache = { [key] = list } -- only the latest one is kept
    return list
end

-- the outline on the meter row the panel belongs to
local function Outline(row, on)
    if row and row.outline then row.outline:SetShown(on and true or false) end
end

-- force = close it even when it was pinned open by a click
local function HideBreakdown(force)
    if not bd then return end
    if bd.locked and force ~= true then
        if bd.row ~= bd.locked then bd.row = bd.locked; if Paint and bd.locked.win then Paint(bd.locked.win) end end
        return
    end
    Outline(bd.locked, false)
    bd.locked = nil
    local owner = GameTooltip:GetOwner()
    if owner and owner.GetParent and owner:GetParent() == bd then GameTooltip:Hide() end
    bd:Hide()
    bd.row = nil
end

-- Overview window: the breakdown is for the column under the mouse (its own list, rank and fight total). A player
-- with nothing in that column (no interrupts, say) gets the main column's breakdown instead.
local function AioPick(row)
    local win = row and row.win
    if not (win and win.cfg.mode == "aio" and row.srcBy) then return end
    local col = row.col
    if not (col and row.srcBy[col.key]) then col = AioPrimary(win) end
    if not (col and row.srcBy[col.key]) then
        col = nil
        for _, c in ipairs(AioCols(win)) do if row.srcBy[c.key] then col = c break end end
    end
    if not col then return end
    win.bdCol = col
    row.src = row.srcBy[col.key]
    row.rank = row.rankBy[col.key]
    win.session = (win.sessions and win.sessions[col.src]) or win.session
end

function ShowBreakdown(row)
    AioPick(row)
    local src, win = row and row.src, row and row.win
    if not (src and win and (db.hover or (bd and bd.locked == row))) then return HideBreakdown() end
    if not bd then
        bd = CreateFrame("Frame", nil, UIParent)
        bd:SetFrameStrata("TOOLTIP")
        bd:SetClampedToScreen(true)
        W.Texture(bd, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.96 }):SetAllPoints()
        W.Border(bd, 1, T.border, "BORDER")
        -- header: class tile, name / rank and spec on the left; total / per second and share on the right
        bd.tile = bd:CreateTexture(nil, "ARTWORK")
        bd.tile:SetSize(30, 30)
        bd.tile:SetPoint("TOPLEFT", 8, -8)
        bd.tile:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
        bd.total = W.Text(bd, 13, { 1, 1, 1 }, "RIGHT")
        bd.total:SetPoint("TOPRIGHT", -8, -9)
        bd.rate = W.Text(bd, 10, { 0.8, 0.8, 0.8 }, "RIGHT")
        bd.rate:SetPoint("TOPRIGHT", -8, -26)
        bd.title = W.Text(bd, 13, T.accent)
        bd.title:SetPoint("TOPLEFT", 46, -9)
        bd.title:SetPoint("RIGHT", bd.total, "LEFT", -6, 0)
        bd.title:SetWordWrap(false)
        bd.sub = W.Text(bd, 10, { 0.7, 0.7, 0.7 })
        bd.sub:SetPoint("TOPLEFT", 46, -26) -- no right anchor: tied to the (locked) rate text its width would come back locked
        bd.sub:SetWordWrap(false)
        bd.specIcon = bd:CreateTexture(nil, "ARTWORK")
        bd.specIcon:SetSize(12, 12)
        bd.specIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        bd.spec = W.Text(bd, 10, { 0.7, 0.7, 0.7 })
        bd.spec:SetPoint("LEFT", bd.specIcon, "RIGHT", 3, 0)
        bd.spec:SetPoint("RIGHT", bd.rate, "LEFT", -6, 0)
        bd.spec:SetWordWrap(false)
        bd.line = W.Texture(bd, "ARTWORK", T.line)
        bd.line:SetHeight(1)
        bd.line:SetPoint("TOPLEFT", 6, -44)
        bd.line:SetPoint("TOPRIGHT", -6, -44)
        bd.note = W.Text(bd, 11, { 0.7, 0.7, 0.7 })
        bd.note:SetWordWrap(true)
        bd.hint = W.Text(bd, 10, { 0.55, 0.55, 0.55 })
        bd.hint:SetWordWrap(true)
        bd.rows, bd.heads, bd.petOpen = {}, {}, {}
    end
    if bd.row and bd.row ~= row and bd.row ~= bd.locked then Outline(bd.row, false) end
    bd.row = row
    Outline(row, true)
    local mode = Mode(win)
    local session = win.session
    local shift = IsShiftKeyDown()
    local taken = mode.key == "taken" or mode.key == "avoidable"
    local isEnemy = mode.key == "enemy"
    local isDeaths = mode.key == "deaths"

    -- header
    local class = src.classFilename
    local plainClass = type(class) == "string" and not Secret(class) and class or nil
    local cr, cg, cb = T.accent[1] * 0.8, T.accent[2] * 0.8, T.accent[3] * 0.8
    local cc = db.classColors and plainClass and RAID_CLASS_COLORS and RAID_CLASS_COLORS[plainClass]
    if cc then cr, cg, cb = cc.r, cc.g, cc.b end
    local coords = plainClass and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[plainClass]
    if coords then
        bd.tile:SetTexture(CLASS_SHEET)
        bd.tile:SetTexCoord(coords[1] + 0.01, coords[2] - 0.01, coords[3] + 0.01, coords[4] - 0.01)
        bd.tile:Show()
    elseif isEnemy then -- an enemy has no class: a skull tile
        bd.tile:SetTexture(SKULL)
        bd.tile:SetTexCoord(0, 1, 0, 1)
        bd.tile:Show()
    else
        bd.tile:Hide()
    end
    if not pcall(bd.title.SetText, bd.title, src.name) then bd.title:SetText(mode.label) end
    if isEnemy and not cc then bd.title:SetTextColor(1, 1, 1)
    else bd.title:SetTextColor(cc and cr or T.accent[1], cc and cg or T.accent[2], cc and cb or T.accent[3]) end
    -- rank, then the spec icon (the game hands it out locked, but a texture can still show it) and the spec name
    -- where we can know it: always for yourself, for others only if the icon comes unlocked
    bd.sub:SetText(row.rank and ("#" .. row.rank) or "")
    bd.specIcon:ClearAllPoints()
    bd.specIcon:SetPoint("LEFT", bd.sub, "RIGHT", 6, 0) -- anchor, don't measure: the width can be locked in combat
    local hasIcon = type(src.specIconID) == "number" and pcall(bd.specIcon.SetTexture, bd.specIcon, src.specIconID)
    bd.specIcon:SetShown(hasIcon and true or false)
    local spec = (src.isLocalPlayer == true and MySpec()) or SpecName(src.specIconID)
    bd.spec:SetText(spec or "")
    if not hasIcon then
        bd.spec:ClearAllPoints()
        bd.spec:SetPoint("LEFT", bd.sub, "RIGHT", 6, 0)
        bd.spec:SetPoint("RIGHT", bd.rate, "LEFT", -6, 0)
    else
        bd.spec:ClearAllPoints()
        bd.spec:SetPoint("LEFT", bd.specIcon, "RIGHT", 3, 0)
        bd.spec:SetPoint("RIGHT", bd.rate, "LEFT", -6, 0)
    end
    local total, fT = Short(src.totalAmount)
    if not pcall(bd.total.SetFormattedText, bd.total, fT, total) then bd.total:SetText("") end
    local groupShare = ShareOf(MakeShare(session and session.totalAmount), src.totalAmount)
    local okR
    if mode.per and type(src.amountPerSecond) == "number" then
        local per, fP = Short(src.amountPerSecond)
        if groupShare ~= nil then
            okR = pcall(bd.rate.SetFormattedText, bd.rate, fP .. " " .. PerLabel(mode) .. "  |cFF888888·|r  %.0f%%", per, groupShare)
        else
            okR = pcall(bd.rate.SetFormattedText, bd.rate, fP .. " " .. PerLabel(mode), per)
        end
    elseif groupShare ~= nil then
        okR = pcall(bd.rate.SetFormattedText, bd.rate, "%.0f%% of group", groupShare)
    end
    if not okR then bd.rate:SetText("") end
    -- Deaths: when they died on the right, the killing blow under it (filled in with the recap below)
    local recap, maxHP
    if isDeaths then
        bd.total:SetText(Clock(src.deathTimeSeconds) and ("died " .. Clock(src.deathTimeSeconds)) or "")
        bd.rate:SetText("")
        recap, maxHP = Recap(src)
        local last = recap and recap[#recap]
        if last then
            local over = Plain(last.overkill) and last.overkill > 0 and ("  |cFF888888·|r  " .. Short(last.overkill) .. " overkill") or ""
            bd.rate:SetText("|cFFFF6B5E" .. RecapSpell(last) .. "|r" .. over)
        end
    end

    -- spells, pets grouped
    local ok, detail = SessionSource(win, src)
    local spells = ok and type(detail) == "table" and detail.combatSpells
    local n = type(spells) == "table" and #spells or 0
    local entries, pets, allPlain = {}, {}, true
    for i = 1, n do
        local sp = spells[i]
        if not Plain(sp.totalAmount) then allPlain = false end
        local pet = sp.creatureName
        if not (taken or isEnemy) and type(pet) == "string" and not Secret(pet) and pet ~= "" then -- (in those modes it's the mob)
            local g = pets[pet]
            if not g then g = { pet = pet, list = {}, sum = 0 }; pets[pet] = g; entries[#entries + 1] = g end
            g.list[#g.list + 1] = sp
            if Plain(sp.totalAmount) then g.sum = g.sum + sp.totalAmount end
        else
            entries[#entries + 1] = { sp = sp, amount = sp.totalAmount }
        end
    end
    if allPlain then -- unlocked: a pet line takes its place by its combined amount
        for _, e in ipairs(entries) do if e.pet then e.amount = e.sum end end
        table.sort(entries, function(a, b) return (a.amount or 0) > (b.amount or 0) end)
    end
    local share = ok and type(detail) == "table" and MakeShare(detail.totalAmount)
    local maxAmount = ok and type(detail) == "table" and detail.maxAmount
    if allPlain then -- a pet line can be bigger than any single spell
        for _, e in ipairs(entries) do if e.pet and Plain(maxAmount) and e.sum > maxAmount then maxAmount = e.sum end end
    end
    local limit = shift and 40 or (db.more and 15 or 8)
    -- your own row: how often you cast each spell (counted by us; the game doesn't hand out anyone else's)
    local casts = src.isLocalPlayer == true and CUI.MeterReport and CUI.MeterReport.CastsFor(win.segmentID, win.cfg.segment == "overall") or nil

    local y, nr, nh = -50, 0, 0
    local function Head(text, a, p, c)
        nh = nh + 1
        local h = Heading(nh)
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", 8, y)
        h:SetPoint("TOPRIGHT", -8, y)
        h.text:SetText(text)
        h.amt:SetText(a or ""); h.per:SetText(p or ""); h.pct:SetText(c or "")
        h:Show()
        y = y - 16
    end
    local function NextRow(indent)
        nr = nr + 1
        local r = BreakRow(nr)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 8 + (indent or 0), y)
        r:SetPoint("TOPRIGHT", -8, y)
        r.spellID, r.petKey = nil, nil
        r.icon:Show()
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.bar:SetStatusBarColor(cr, cg, cb, 0.6)
        y = y - BD_ROW
        r:Show()
        return r
    end
    local function SpellRow(sp, indent)
        local r = NextRow(indent)
        r.spellID = sp.spellID
        local okI, icon = pcall(C_Spell.GetSpellTexture, sp.spellID)
        if not (okI and icon and pcall(r.icon.SetTexture, r.icon, icon)) then r.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark") end
        local okN, name = pcall(C_Spell.GetSpellName, sp.spellID)
        local pet = sp.creatureName
        local named
        if not (okN and type(name) == "string") and Plain(sp.spellID) and sp.spellID == 0 then -- auto attacks come as spell 0
            okN, name = true, "Melee"
            r.icon:SetTexture(MELEE_ICON)
        end
        if okN and type(name) == "string" and taken then
            -- damage taken: the AVOIDABLE tag, then who it came from in grey
            local tag = IsTrue(sp.isAvoidable) and " |cFFF0A040AVOIDABLE|r" or ""
            local from = SpellFrom(sp)
            if from then named = pcall(r.name.SetFormattedText, r.name, "%s" .. tag .. "  |cFF999999%s|r", name, from) end
            if not named then named = pcall(r.name.SetFormattedText, r.name, "%s" .. tag, name) end
        elseif okN and type(name) == "string" then
            if not indent and type(pet) == "string" and Secret(pet) then -- a pet spell we couldn't group (locked name)
                named = pcall(r.name.SetFormattedText, r.name, "%s |cFF999999(%s)|r", name, pet)
            else
                local n = casts and not indent and Plain(sp.spellID) and casts[sp.spellID]
                if n then named = pcall(r.name.SetFormattedText, r.name, "%s  |cFF999999x%d|r", name, n)
                else named = pcall(r.name.SetText, r.name, name) end
            end
        end
        if not named and not pcall(r.name.SetText, r.name, pet) then r.name:SetText("?") end
        if not pcall(r.bar.SetMinMaxValues, r.bar, 0, maxAmount) then r.bar:SetMinMaxValues(0, 1) end
        if not pcall(r.bar.SetValue, r.bar, sp.totalAmount) then r.bar:SetValue(0) end
        local a, fA = Short(sp.totalAmount)
        if not pcall(r.amt.SetFormattedText, r.amt, fA, a) then r.amt:SetText("") end
        if mode.per and type(sp.amountPerSecond) == "number" then
            local p, fP = Short(sp.amountPerSecond)
            if not pcall(r.per.SetFormattedText, r.per, fP, p) then r.per:SetText("") end
        else
            r.per:SetText("")
        end
        SetShare(r.pct, share, sp.totalAmount)
    end

    local shownSpells = 0
    local attackers = isEnemy and not shift and Attackers(spells)
    if isDeaths then
        -- the recap: each hit with its time before death, amount and the health left. The bar is that health,
        -- in the player's class color, so you can watch it drain toward the killing blow.
        n = 0
        if recap then
            local first = math.max(1, #recap - (shift and 39 or (db.more and 14 or 7)))
            local lastTS = Plain(recap[#recap].timestamp) and recap[#recap].timestamp or nil
            Head("Before death", "Time", "Amount", "Health")
            for i = first, #recap do
                local e = recap[i]
                local r = NextRow()
                local okT, tex = false, nil
                if Plain(e.spellId) and e.spellId > 0 then okT, tex = pcall(C_Spell.GetSpellTexture, e.spellId) end
                if okT and tex then r.icon:SetTexture(tex) else r.icon:SetTexture(RecapSpell(e) == "Melee" and MELEE_ICON or "Interface\\Icons\\INV_Misc_QuestionMark") end
                r.spellID = Plain(e.spellId) and e.spellId > 0 and e.spellId or nil
                local from = PlainText(e.sourceName)
                if from then r.name:SetFormattedText("%s  |cFF999999%s|r", RecapSpell(e), from) else r.name:SetText(RecapSpell(e)) end
                if lastTS and Plain(e.timestamp) then
                    r.amt:SetFormattedText("|cFFB9AE99%.1fs|r", e.timestamp - lastTS)
                else
                    r.amt:SetText("")
                end
                if Plain(e.amount) and e.amount > 0 then r.per:SetText("|cFFFF8A7E-" .. Short(e.amount) .. "|r") else r.per:SetText("") end
                local hp = Plain(e.currentHP) and e.currentHP or nil
                if i == #recap then hp = 0 end -- the killing blow
                if hp and maxHP then
                    r.bar:SetMinMaxValues(0, maxHP)
                    r.bar:SetValue(math.min(hp, maxHP))
                    local pct = hp / maxHP * 100
                    local col = pct > 50 and "4FD66B" or pct > 25 and "E8C547" or "FF6B5E"
                    r.pct:SetFormattedText("|cFF%s%d%%|r", col, pct + 0.5)
                else
                    r.bar:SetMinMaxValues(0, 1)
                    r.bar:SetValue(0)
                    r.pct:SetText("")
                end
            end
        end
    elseif attackers then
        -- who hit this enemy: one class-colored bar per player, as long as their share of the top hitter
        Head("Who hit it", "Amount", "", "%")
        local whole = Plain(src.totalAmount) and src.totalAmount or nil
        local top = attackers[1].amount
        for i = 1, math.min(#attackers, limit) do
            local a = attackers[i]
            local r = NextRow()
            local c = a.class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[a.class]
            if c and not a.pet then
                r.icon:SetTexture(CLASS_SHEET)
                r.icon:SetTexCoord(c[1] + 0.01, c[2] - 0.01, c[3] + 0.01, c[4] - 0.01)
            elseif a.pet then
                r.icon:SetTexture("Interface\\Icons\\Ability_Hunter_Pet_Wolf")
            else
                r.icon:Hide()
            end
            local ar, ag, ab = ClassRGB(a.class)
            if a.pet then ar, ag, ab = ar * 0.75, ag * 0.75, ab * 0.75 end
            r.bar:SetStatusBarColor(ar, ag, ab, 0.72)
            r.bar:SetMinMaxValues(0, top > 0 and top or 1)
            r.bar:SetValue(a.amount)
            if a.pet then r.name:SetFormattedText("%s |cFF999999(pet)|r", a.name) else r.name:SetText(a.name) end
            r.amt:SetText((Short(a.amount)))
            r.per:SetText("")
            if whole and whole > 0 then r.pct:SetFormattedText("%.1f%%", a.amount / whole * 100) else r.pct:SetText("") end
        end
        shownSpells = n -- the spell count isn't what's listed here
        attackers.hidden = math.max(0, #attackers - limit)
    elseif n > 0 then
        Head("Spells", "Amount", mode.per and PerLabel(mode) or "", "%")
        for _, e in ipairs(entries) do
            if nr >= limit then break end
            if e.sp then
                SpellRow(e.sp)
                shownSpells = shownSpells + 1
            else
                local open = shift or bd.petOpen[e.pet]
                local r = NextRow()
                r.petKey = e.pet
                r.icon:SetTexture("Interface\\Icons\\Ability_Hunter_Pet_Wolf")
                r.bar:SetStatusBarColor(cr * 0.75, cg * 0.75, cb * 0.75, 0.6)
                r.name:SetFormattedText("%s %s |cFF999999(pet)|r", open and "-" or "+", e.pet)
                r.per:SetText("")
                if allPlain then
                    r.bar:SetMinMaxValues(0, Plain(maxAmount) and maxAmount > 0 and maxAmount or 1)
                    r.bar:SetValue(e.sum)
                    r.amt:SetText((Short(e.sum)))
                    SetShare(r.pct, share, e.sum)
                else -- the pet's spells can't be added up during a fight
                    r.bar:SetMinMaxValues(0, 1)
                    r.bar:SetValue(0)
                    r.amt:SetText(#e.list == 1 and "1 spell" or (#e.list .. " spells"))
                    r.pct:SetText("")
                end
                if open then
                    for _, sp in ipairs(e.list) do
                        if nr >= limit then break end
                        SpellRow(sp, 12)
                        shownSpells = shownSpells + 1
                    end
                else
                    shownSpells = shownSpells + #e.list
                end
            end
        end
    end
    local hidden = n - shownSpells
    if attackers then hidden = attackers.hidden end
    -- damage taken: how much of it could have been avoided (needs plain amounts, so out of combat)
    local avoidLine
    if taken and allPlain and n > 0 then
        local sum = 0
        for i = 1, n do
            local sp = spells[i]
            if IsTrue(sp.isAvoidable) and Plain(sp.totalAmount) then sum = sum + sp.totalAmount end
        end
        local whole = Plain(detail.totalAmount) and detail.totalAmount or nil
        if sum > 0 then
            avoidLine = "Avoidable: |cFFF0A040" .. Short(sum) .. (whole and whole > 0 and string.format(" · %.1f%%", sum / whole * 100) or "") .. "|r"
        end
    end

    -- targets (damage modes, out of combat)
    local targets = (mode.key == "damage" or mode.key == "dps") and Targets(win, src)
    if targets and #targets > 0 then
        y = y - 4
        Head("Targets", "Amount", "", "%")
        local own = Plain(src.totalAmount) and src.totalAmount or nil
        local top = targets[1].amount
        for i = 1, math.min(#targets, shift and 10 or 3) do
            local t = targets[i]
            local r = NextRow()
            r.icon:Hide()
            r.name:SetText(t.name)
            r.bar:SetStatusBarColor(0.55, 0.2, 0.2, 0.6)
            r.bar:SetMinMaxValues(0, top > 0 and top or 1)
            r.bar:SetValue(t.amount)
            r.amt:SetText((Short(t.amount)))
            r.per:SetText("")
            if own and own > 0 then r.pct:SetFormattedText("%d%%", t.amount / own * 100 + 0.5) else r.pct:SetText("") end
        end
    end
    for i = nr + 1, #bd.rows do bd.rows[i]:Hide() end
    for i = nh + 1, #bd.heads do bd.heads[i]:Hide() end

    -- notes and key hints
    bd.note:ClearAllPoints()
    bd.note:SetPoint("TOPLEFT", 8, y - 2)
    bd.note:SetPoint("RIGHT", -8, 0)
    local lines = {}
    if isDeaths and not recap then
        lines[1] = InCombatLockdown() and "The game keeps the death recap locked during the fight. It shows here once it is over."
            or "No death recap for this death."
    elseif isDeaths then
        lines[1] = "Newest at the bottom"
    elseif n == 0 then
        lines[1] = InCombatLockdown() and "The game keeps this player's spells locked during the fight. They show here once it is over."
            or "No spell list for this row."
    elseif hidden > 0 then
        lines[1] = "... and " .. hidden .. " more"
    end
    if avoidLine then lines[#lines + 1] = avoidLine end
    if isEnemy and not attackers and n > 0 and InCombatLockdown() then lines[#lines + 1] = "Who hit it shows once the fight is over." end
    if #lines > 0 then
        bd.note:SetText(table.concat(lines, "\n"))
        bd.note:Show()
        y = y - 6 - max(14, bd.note:GetStringHeight() or 14)
    else
        bd.note:Hide()
    end
    local shiftHint = isDeaths and "whole recap" or (isEnemy and "spells" or "all spells")
    local hint
    if bd.locked == row then
        hint = "|cFFD8D8D8Click|r the row again: unpin   |cFFD8D8D8Shift|r: " .. shiftHint
        if next(pets) then hint = hint .. "   |cFFD8D8D8Click|r a pet: open" end
    else
        hint = "|cFFD8D8D8Click|r: pin   |cFFD8D8D8Shift|r: " .. shiftHint
    end
    hint = hint .. "   |cFFD8D8D8Right-click|r: full report"
    bd.hint:ClearAllPoints()
    bd.hint:SetPoint("TOPLEFT", 8, y - 6)
    bd.hint:SetPoint("RIGHT", -8, 0)
    bd.hint:SetText(hint)
    y = y - 10 - (bd.hint:GetStringHeight() or 12)
    bd:SetSize(isDeaths and BD_W + 70 or BD_W, -y + 4) -- deaths: room for the mob names

    -- beside the window, on the side with more room
    bd:ClearAllPoints()
    local cx = win.holder:GetCenter()
    local half = (UIParent:GetWidth() or 0) / 2
    if cx and cx * (win.holder:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1) > half then
        bd:SetPoint("BOTTOMRIGHT", win.holder, "BOTTOMLEFT", -4, 0)
    else
        bd:SetPoint("BOTTOMLEFT", win.holder, "BOTTOMRIGHT", 4, 0)
    end
    bd:Show()
end

-- /cysmeterdebug: prints what the game hands out for the pinned row (or the top row of the first window) - spec
-- fields on the player, and how the Enemy damage taken list stores who hit each enemy. Out of combat only.
local function Dump(label, t, depth, seen)
    depth, seen = depth or 0, seen or {}
    if type(t) ~= "table" or seen[t] or depth > 2 then return end
    seen[t] = true
    local count = 0
    for k, v in pairs(t) do
        count = count + 1
        if count > 14 then CUI:Print(string.rep("  ", depth + 1) .. "...") break end
        local shown = type(v) == "table" and ("table (" .. #v .. " in list)") or (Secret(v) and "<locked>" or tostring(v))
        CUI:Print(string.rep("  ", depth + 1) .. tostring(k) .. " = " .. shown)
        if type(v) == "table" then Dump(label, (v[1] ~= nil and type(v[1]) == "table") and v[1] or v, depth + 1, seen) end
    end
end
SLASH_CYSMETERDEBUG1 = "/cysmeterdebug"
SlashCmdList.CYSMETERDEBUG = function()
    if InCombatLockdown() then CUI:Print("Meter debug: run it out of combat.") return end
    local okL, fights = pcall(C_DamageMeter.GetAvailableCombatSessions)
    if okL and type(fights) == "table" and fights[#fights] then
        CUI:Print("Newest fight in the fight list (" .. #fights .. " fights):")
        Dump("fight", fights[#fights])
    else
        CUI:Print("Fight list: empty")
    end
    local row = bd and (bd.locked or bd.row)
    local win = row and row.win or wins[1]
    local src = row and row.src or (win and win.rows[1] and win.rows[1].src)
    if not (win and src) then CUI:Print("Meter debug: no row to read. Point at or pin a row first.") return end
    CUI:Print("|cFFFFD100Meter debug|r  window fight: " .. tostring(win.segmentID or win.cfg.segment))
    CUI:Print("Player row:")
    Dump("src", src)
    if not DT.EnemyDamageTaken then CUI:Print("No Enemy damage taken type in this client.") return end
    local ok, session
    if win.segmentID then
        ok, session = pcall(C_DamageMeter.GetCombatSessionFromID, win.segmentID, DT.EnemyDamageTaken)
    else
        ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, SessionKind(win), DT.EnemyDamageTaken)
    end
    -- battlegrounds: what the game says about each row's side
    local okS, all = pcall(C_DamageMeter.GetCombatSessionFromType, SessionKind(win), DT.DamageDone)
    local sides, names = {}, {}
    for _, s in ipairs(okS and type(all) == "table" and all.combatSources or {}) do
        local k = "side " .. tostring(s.sourceDisplayType) .. ", " .. tostring(s.factionGroup) .. ", " .. (s.classFilename == "" and "no class" or "class")
            .. (IsFoe(s) and " = left out" or " = kept")
        if not sides[k] then names[#names + 1] = k end
        sides[k] = (sides[k] or 0) + 1
    end
    for _, k in ipairs(names) do CUI:Print("Damage rows: " .. sides[k] .. " x " .. k) end
    local enemies = ok and type(session) == "table" and session.combatSources
    CUI:Print("Enemy damage taken: " .. (type(enemies) == "table" and (#enemies .. " enemies") or ("none (" .. tostring(session) .. ")")))
    local enemy = type(enemies) == "table" and enemies[1]
    if not enemy then return end
    Dump("enemy", enemy)
    local okD, detail
    if win.segmentID and C_DamageMeter.GetCombatSessionSourceFromID then
        okD, detail = pcall(C_DamageMeter.GetCombatSessionSourceFromID, win.segmentID, DT.EnemyDamageTaken, enemy.sourceGUID, enemy.sourceCreatureID)
    else
        okD, detail = pcall(C_DamageMeter.GetCombatSessionSourceFromType, SessionKind(win), DT.EnemyDamageTaken, enemy.sourceGUID, enemy.sourceCreatureID)
    end
    CUI:Print("First enemy's detail: " .. (okD and type(detail) == "table" and "" or ("failed: " .. tostring(detail))))
    if okD and type(detail) == "table" then Dump("detail", detail) end
end

-- holding or letting go of Shift while the panel is open shows / hides the full spell list
local shiftWatch = CreateFrame("Frame")
shiftWatch:RegisterEvent("MODIFIER_STATE_CHANGED")
shiftWatch:SetScript("OnEvent", function(_, key)
    if bd and bd:IsShown() and bd.row and type(key) == "string" and key:find("SHIFT") then ShowBreakdown(bd.row) end
end)

--------------------------------------------------------------------------------
-- A window
--------------------------------------------------------------------------------
local function Row(win, i)
    local r = win.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, win.holder)
    r.win = win
    r.icon = r:CreateTexture(nil, "ARTWORK") -- class icon
    r.icon:SetPoint("TOPLEFT", 0, 0)
    r.icon:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
    r.bar = CreateFrame("StatusBar", nil, r)
    StyleBar(r.bar)
    local back = r.bar:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0.16, 0.16, 0.16, 0.6)
    r.mark = r.bar:CreateTexture(nil, "OVERLAY") -- thin gold strip: this row is you
    r.mark:SetWidth(2)
    r.mark:SetPoint("TOPLEFT", 0, 0)
    r.mark:SetPoint("BOTTOMLEFT", 0, 0)
    r.mark:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 1)
    r.value = r.bar:CreateFontString(nil, "OVERLAY")
    r.value:SetPoint("RIGHT", -4, 0)
    r.value:SetJustifyH("RIGHT")
    r.name = r.bar:CreateFontString(nil, "OVERLAY")
    r.name:SetPoint("LEFT", 6, 0)
    r.name:SetPoint("RIGHT", r.value, "LEFT", -6, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    -- thin accent outline while you point at the row (and while its breakdown is pinned open)
    r.outline = CreateFrame("Frame", nil, r)
    r.outline:SetAllPoints()
    r.outline:SetFrameLevel(r.bar:GetFrameLevel() + 3)
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", nil, 1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 1 },
        { "TOPLEFT", "BOTTOMLEFT", 1 }, { "TOPRIGHT", "BOTTOMRIGHT", 1 } }) do
        local t = r.outline:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 0.9)
        t:SetPoint(side[1], 0, 0)
        t:SetPoint(side[2], 0, 0)
        if side[3] then t:SetWidth(1) else t:SetHeight(1) end
    end
    r.outline:Hide()
    r:EnableMouse(true)
    -- Overview window: which column the mouse is over (the name part counts as the main column)
    local function ColAt(self)
        local cells = self.win.cells
        if not (self.cellsOn and cells) then return nil end
        local x = GetCursorPosition() / (self:GetEffectiveScale() or 1)
        local hit
        for j = 1, #cells do
            local fs = self.cells[j]
            local left = fs and fs:IsShown() and fs:GetLeft()
            if Plain(left) and x >= left - 3 then hit = cells[j] end -- (a folded row's place is locked)
        end
        return hit
    end
    local function Track(self)
        local c = ColAt(self)
        if c ~= self.col then
            self.col = c
            if self.win.HotCol then self.win.HotCol(c or AioPrimary(self.win)) end
            ShowBreakdown(self)
        end
    end
    r:SetScript("OnEnter", function(self)
        self.outline:Show()
        if self.cellsOn then
            self.col = ColAt(self)
            if self.win.HotCol then self.win.HotCol(self.col or AioPrimary(self.win)) end
            self:SetScript("OnUpdate", Track)
        end
        ShowBreakdown(self)
    end)
    r:SetScript("OnLeave", function(self)
        self:SetScript("OnUpdate", nil)
        if self.win.HotCol then self.win.HotCol(nil) end
        if not (bd and bd.locked == self) then self.outline:Hide() end
        HideBreakdown()
    end)
    -- click a row: its breakdown stays open (and keeps following the fight) until you click the row again
    -- right-click: the full report on that player (after the fight)
    r:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" then
            if CUI.MeterReport and self.src then
                local key = Mode(self.win).key
                local src = self.src
                HideBreakdown(true)
                CUI.MeterReport.OpenFrom(self.win, key, src)
            end
            return
        end
        if bd and bd.locked == self then
            HideBreakdown(true)
            local over = self:IsMouseOver()
            if not Secret(over) and over then self.outline:Show() end
        else
            if bd and bd.locked then bd.locked.outline:Hide(); bd.locked = nil end
            ShowBreakdown(self)
            if bd and bd:IsShown() then bd.locked = self; self.outline:Show(); ShowBreakdown(self) end -- repaint for the pinned hints
        end
    end)
    win.rows[i] = r
    return r
end

-- Shrink to fit: the window's look (background, border, lock, resize grip) sits on win.back, pinned to the top.
-- It is only as tall as the rows in use, so an empty Current window is just its title strip and one line. The
-- holder keeps the full size (Layout mode and the saved spot use it); the empty part below lets the mouse through.
local function FitBack(win)
    if not win.back then return end
    local cfg = win.cfg
    local full = WinH(cfg.rows, win)
    local h = full
    if db.fit and not win.resizing and not CUI.layoutMode then
        h = WinH(math.min(cfg.rows, max(win.count or 0, 1)), win)
    end
    -- grow up: the window's bottom edge stays put and the title strip rises as rows are added
    local up = db.growUp and true or false
    if win.backH ~= h or win.backUp ~= up then
        win.backH, win.backUp = h, up
        local back = win.back
        back:ClearAllPoints()
        if up then
            back:SetPoint("BOTTOMLEFT", 0, 0)
            back:SetPoint("BOTTOMRIGHT", 0, 0)
            win.holder:SetHitRectInsets(0, 0, full - h, 0)
        else
            back:SetPoint("TOPLEFT", 0, 0)
            back:SetPoint("TOPRIGHT", 0, 0)
            win.holder:SetHitRectInsets(0, 0, 0, full - h)
        end
        back:SetHeight(h)
    end
end

-- a row's parts: icon, bar, texts and (Overview) one text per column
local function Dress(win, r)
    local cols = win.cells
    local aio = cols ~= nil
    local scale = (db.fontSize or 11) / 11
    StyleBar(r.bar)
    r.icon:SetSize(db.rowH, db.rowH)
    r.icon:SetShown(db.icons)
    r.bar:ClearAllPoints()
    r.bar:SetPoint("TOPLEFT", db.icons and (db.rowH + 1) or 0, 0)
    r.bar:SetPoint("TOPRIGHT", 0, 0)
    r.bar:SetHeight(db.rowH)
    for _, fs in ipairs({ r.name, r.value }) do
        fs:SetFont(CysUICompat.Font(), CysUICompat.FontSize(db.fontSize), "")
        fs:SetTextColor(1, 1, 1)
        fs:SetShadowOffset(1, -1)
    end
    r.cells = r.cells or {}
    r.cellsOn = aio
    r.name:ClearAllPoints()
    r.name:SetPoint("LEFT", 6, 0)
    if aio then
        r.value:Hide()
        local anchor, x = r.bar, -4
        for j = #cols, 1, -1 do
            local fs = r.cells[j]
            if not fs then
                fs = r.bar:CreateFontString(nil, "OVERLAY")
                fs:SetJustifyH("RIGHT")
                fs:SetWordWrap(false)
                r.cells[j] = fs
            end
            fs:SetFont(CysUICompat.Font(), CysUICompat.FontSize(db.fontSize), "")
            fs:SetShadowOffset(1, -1)
            fs:ClearAllPoints()
            fs:SetPoint("RIGHT", anchor, anchor == r.bar and "RIGHT" or "LEFT", x, 0)
            fs:SetWidth(math.floor(cols[j].w * scale + 0.5))
            fs:Show()
            anchor, x = fs, 0
        end
        for j = #cols + 1, #r.cells do r.cells[j]:Hide() end
        r.name:SetPoint("RIGHT", r.cells[1], "LEFT", -4, 0)
    else
        r.value:Show()
        for _, fs in ipairs(r.cells) do fs:Hide() end
        r.name:SetPoint("RIGHT", r.value, "LEFT", -6, 0)
    end
end

local function Layout(win)
    local cfg = win.cfg
    local w, h = cfg.width, WinH(cfg.rows, win)
    if w ~= win.lastW or h ~= win.lastH then
        win.lastW, win.lastH = w, h
        win.holder:SetSize(w, h)
        CUI:ApplyLayout(win.mover) -- the Layout mode box follows
    end
    -- Overview window: the column names strip under the title, and one text per column on each row
    local aio = cfg.mode == "aio"
    local cols = aio and AioCols(win) or nil
    win.cells = cols
    local scale = (db.fontSize or 11) / 11
    if aio and not win.colHead then
        local ch = CreateFrame("Frame", nil, win.holder)
        win.colHead = ch
        ch:SetFrameLevel(win.holder:GetFrameLevel() + 2)
        ch:SetPoint("TOPLEFT", win.back, "TOPLEFT", 1, -(HEAD + 1))
        ch:SetPoint("TOPRIGHT", win.back, "TOPRIGHT", -1, -(HEAD + 1))
        ch:SetHeight(COLH - 1)
        ch.nameL = W.Text(ch, 9, { 0.66, 0.6, 0.47 })
        ch.labels = {}
        -- the column the breakdown is showing lights up gold while you point at a row
        function win.HotCol(c)
            if not win.colHead then return end
            for j, fs in ipairs(win.colHead.labels) do
                local on = c and win.cells and win.cells[j] == c
                if on then fs:SetTextColor(T.accent[1], T.accent[2], T.accent[3]) else fs:SetTextColor(0.66, 0.6, 0.47) end
            end
        end
    end
    if win.colHead then
        local ch = win.colHead
        ch:SetShown(aio)
        if aio then
            ch.nameL:ClearAllPoints()
            ch.nameL:SetPoint("LEFT", (db.icons and (db.rowH + 1) or 0) + 6, 0)
            ch.nameL:SetText("NAME")
            local anchor, x = ch, -4
            for j = #cols, 1, -1 do
                local fs = ch.labels[j]
                if not fs then fs = W.Text(ch, 9, { 0.66, 0.6, 0.47 }, "RIGHT"); ch.labels[j] = fs end
                fs:ClearAllPoints()
                fs:SetPoint("RIGHT", anchor, anchor == ch and "RIGHT" or "LEFT", x, 0)
                fs:SetWidth(math.floor(cols[j].w * scale + 0.5))
                fs:SetText(cols[j].label:upper())
                fs:SetTextColor(0.66, 0.6, 0.47)
                fs:Show()
                anchor, x = fs, 0
            end
            for j = #cols + 1, #ch.labels do ch.labels[j]:Hide() end
        end
    end
    local top = HEAD + 1 + ColH(win)
    win.empty:ClearAllPoints()
    win.empty:SetPoint("TOPLEFT", win.back, "TOPLEFT", 8, -top)
    win.empty:SetPoint("TOPRIGHT", win.back, "TOPRIGHT", -8, -top)
    win.folded = nil
    for _, r in ipairs(win.rows) do
        if r.inFlow then r.inFlow = nil; r:SetParent(win.holder); r:SetClipsChildren(false) end
    end
    for i = 1, cfg.rows do
        local r = Row(win, i)
        local y = -top - (i - 1) * (db.rowH + 1)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", win.back, "TOPLEFT", 1, y) -- rows ride with the window's look (grow up / down)
        r:SetPoint("TOPRIGHT", win.back, "TOPRIGHT", -1, y)
        r:SetHeight(db.rowH)
        Dress(win, r)
    end
    for i = cfg.rows + 1, #win.rows do win.rows[i]:Hide() end
    if win.foot then win.foot:SetShown(db.footer and true or false) end
    win.backH = nil
    FitBack(win)
end

--------------------------------------------------------------------------------
-- Folding: enemy rows during a battleground fight. The Enemy mark is locked then, but a status bar may be filled with
-- it. So every row hangs from the fill of a small invisible bar: empty for one of ours (the next row sits a full row
-- lower), full for an enemy (the next row sits in the same place, and this row has no height left). The order stays the
-- game's own. How many rows that leaves can't be read, so spare rows are drawn and cut off at the window's edge, and
-- ranks and the group total wait until the fight is over.
--------------------------------------------------------------------------------
local FOLD_MAX = 40
local function Fold(win, sources, offset, skip)
    local cfg = win.cfg
    local flow = win.flow
    if not flow then
        flow = CreateFrame("Frame", nil, win.holder)
        flow:SetClipsChildren(true)
        flow.bars = {}
        win.flow = flow
    end
    local top, step = HEAD + 1 + ColH(win), db.rowH + 1
    if not win.folded then
        flow:SetFrameLevel(win.holder:GetFrameLevel())
        flow:ClearAllPoints()
        flow:SetPoint("TOPLEFT", win.back, "TOPLEFT", 1, -top)
        flow:SetPoint("TOPRIGHT", win.back, "TOPRIGHT", -1, -top)
        flow:SetHeight(max((cfg.rows - (skip and 1 or 0)) * step, 1)) -- your own row keeps the last line when it is further down
        flow:Show()
    end
    local map, above = {}, nil
    local count = math.min(#sources - offset, cfg.rows * 3, FOLD_MAX)
    local at = 0
    for k = 1, count do
        local index = offset + k
        if index ~= skip then
            at = at + 1
            local i = (skip and at >= cfg.rows) and at + 1 or at
            local r = Row(win, i)
            local b = flow.bars[at]
            if not b then
                b = CreateFrame("StatusBar", nil, flow)
                b:SetStatusBarTexture(FLAT)
                b:SetOrientation("VERTICAL")
                b:SetMinMaxValues(ALLY, ENEMY + 0.004) -- (never quite full: a frame without any height may not cut off its content)
                b:SetAlpha(0)
                flow.bars[at] = b
            end
            local fill = b:GetStatusBarTexture()
            if not r.inFlow then -- hung up once; after that only the bars' values change
                r.inFlow = true
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", above or flow, "TOPLEFT", 0, 0)
                b:SetPoint("TOPRIGHT", above or flow, "TOPRIGHT", 0, 0)
                b:SetHeight(step)
                r:SetParent(flow)
                r:SetClipsChildren(true)
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", above or flow, "TOPLEFT", 0, 0)
                r:SetPoint("BOTTOMRIGHT", fill, "TOPRIGHT", 0, 0)
                Dress(win, r)
            end
            b:SetValue(sources[index].sourceDisplayType or 0)
            map[i] = index
            above = fill
        end
    end
    if skip then map[cfg.rows] = skip end
    win.folded = true
    return map
end
-- which entry each row shows: plain (1, 2, 3 ...) or folded. Returns the map and whether it is folded.
local function Lines(win, entries, session, offset, mine)
    local cfg = win.cfg
    local rows = cfg.rows
    if session and session.fold and not win.noFold and #entries > 0 then
        local own
        for i = 1, #entries do if entries[i].isLocalPlayer == true then own = i break end end
        local skip = db.pinMe and own and (own <= offset or own > offset + rows) and own or nil
        if win.folded and win.foldSkip ~= skip then Layout(win) end -- your own row moves between the list and the last line
        win.foldSkip = skip
        local ok, map = pcall(Fold, win, entries, offset, skip)
        if ok then return map, max(rows, #win.rows), true end
        win.noFold = true -- the game said no: the plain list, as before
        Layout(win)
    elseif win.folded then
        Layout(win)
    end
    if win.flow and not win.folded then win.flow:Hide() end
    local map = {}
    for i = 1, rows do
        local index = offset + i
        if mine and i == rows then index = mine end
        map[i] = index
    end
    return map, rows, false
end

local function SegmentLabel(win)
    if win.segmentID then return win.segmentName or "Earlier fight" end
    return win.cfg.segment == "overall" and "Overall" or "Current"
end

-- Group total line: the whole fight's total (and per second) for what this window shows. During a fight the
-- game's own total is shown as it is; out of combat we can add it up ourselves if the game didn't hand one out.
local function PaintFoot(win, mode, session, sources, n)
    if n == 0 then win.footR:SetText("") return end
    if session and session.hidden then win.footR:SetText("|cFFA0A7B1after the fight|r") return end -- enemy players are still in it
    if mode.key == "deaths" then win.footR:SetText(n == 1 and "1 death" or (n .. " deaths")) return end
    local total = session and session.totalAmount
    if type(total) ~= "number" and not InCombatLockdown() then
        local sum = 0
        for i = 1, n do
            local v = sources[i].totalAmount
            if not Plain(v) then sum = nil break end
            sum = sum + v
        end
        total = sum
    end
    if type(total) ~= "number" then win.footR:SetText("") return end
    local per = session.amountPerSecond
    local secs = session.durationSeconds
    if type(per) ~= "number" and Plain(total) and Plain(secs) and secs > 0 then per = total / secs end
    local t, fT = Num(total)
    local ok
    if mode.per and type(per) == "number" then
        local p, fP = Num(per)
        if mode.first then
            ok = pcall(win.footR.SetFormattedText, win.footR, fP .. " |cFFD8D8D8(" .. fT .. ")|r", p, t)
        else
            ok = pcall(win.footR.SetFormattedText, win.footR, fT .. " |cFFD8D8D8(" .. fP .. ")|r", t, p)
        end
    else
        ok = pcall(win.footR.SetFormattedText, win.footR, fT, t)
    end
    if not ok then win.footR:SetText("") end
end

-- a row's class icon and bar color (shared by the normal and the Overview windows)
local function StyleRow(r, src)
    local class = src.classFilename
    local plainClass = type(class) == "string" and not Secret(class) and class or nil
    local coords = db.icons and plainClass and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[plainClass]
    if db.icons and db.iconKind == "spec" and type(src.specIconID) == "number" and not (Plain(src.specIconID) and src.specIconID == 0)
        and pcall(r.icon.SetTexture, r.icon, src.specIconID) then -- locked or not, a texture can show it
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.icon:SetAlpha(1)
    elseif coords then
        r.icon:SetTexture(CLASS_SHEET)
        r.icon:SetTexCoord(coords[1] + 0.01, coords[2] - 0.01, coords[3] + 0.01, coords[4] - 0.01)
        r.icon:SetAlpha(1)
    else
        r.icon:SetAlpha(0)
    end
    local cr, cg, cb = T.accent[1] * 0.8, T.accent[2] * 0.8, T.accent[3] * 0.8
    if db.classColors then
        local cc = plainClass and RAID_CLASS_COLORS and RAID_CLASS_COLORS[plainClass]
        if cc then cr, cg, cb = cc.r, cc.g, cc.b else cr, cg, cb = 0.55, 0.45, 0.35 end -- creatures, pets without a class
    end
    local grey = db.greyOOC and not InCombatLockdown()
    if grey then -- out of combat: the bars go grey so a fight stands out
        local l = cr * 0.3 + cg * 0.59 + cb * 0.11
        cr, cg, cb = l, l, l
    end
    r.icon:SetDesaturated(grey and true or false)
    r.bar:SetStatusBarColor(cr, cg, cb, 0.72)
end
local function NameRow(r, src, index)
    local okN
    if db.rank and index then
        okN = pcall(r.name.SetFormattedText, r.name, "|cFFD8D8D8%d.|r %s", index, src.name)
    else
        okN = pcall(r.name.SetText, r.name, src.name)
    end
    if not okN then r.name:SetText(index and tostring(index) or "") end
end

-- a player's name that doesn't fit beside the numbers shows as the first name ("Cys" instead of "Cys Val..."); point at
-- the row for the whole name. Runs after the numbers are in. Locked names can't be measured or cut, only your own is known.
local function FitPlayer(r, src, index)
    local class, creature = src.classFilename, src.sourceCreatureID
    if type(class) ~= "string" or Secret(class) or not (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]) then return end
    if Plain(creature) and creature > 0 then return end
    local name = PlainText(src.name) or (IsTrue(src.isLocalPlayer) and PlainText(UnitName("player"))) or nil
    local first = name and name:match("^([^%s%-]+)[%s%-]")
    if not first then return end
    local function Read(fs, method)
        local ok, v = pcall(fs[method], fs)
        return ok and Plain(v) and v or nil
    end
    local room = Read(r.name, "GetWidth")
    if room then r.nameRoom = room else room = r.nameRoom end -- locked numbers: the room it had last time
    local function Put(text)
        if db.rank and index then r.name:SetFormattedText("|cFFD8D8D8%d.|r %s", index, text) else r.name:SetText(text) end
    end
    Put(name)
    local need = Read(r.name, "GetUnboundedStringWidth")
    if room and need and need > room + 0.5 then Put(first) end
end

-- fight length as m:ss (h:mm:ss past an hour); nil when the game doesn't hand out a plain number
local function Length(secs)
    if type(secs) ~= "number" or Secret(secs) or secs <= 0 then return nil end
    if secs >= 3600 then
        return string.format("%d:%02d:%02d", math.floor(secs / 3600), math.floor(secs % 3600 / 60), math.floor(secs % 60))
    end
    return string.format("%d:%02d", math.floor(secs / 60), math.floor(secs % 60))
end
-- title strip: what the window shows (with the little menu arrow after it), which fight and how long
local function HeadText(win, title, session)
    win.title:SetText(title)
    if win.arrow then
        local w, box = win.title:GetStringWidth() or 0, win.title:GetWidth() or 0
        if box > 0 and box < w then w = box end
        win.arrow:ClearAllPoints()
        win.arrow:SetPoint("LEFT", win.title, "LEFT", w + 5, -1)
    end
    local label = SegmentLabel(win)
    local len = Length(session and session.durationSeconds)
    if len then label = label .. "  |cFFFFFFFF" .. len .. "|r" end
    win.sub:SetText(label)
end

local PaintAio
function Paint(win)
    local cfg = win.cfg
    if cfg.mode == "aio" then return PaintAio(win) end
    win.bdCol = nil
    local mode = Mode(win)
    local session = Fetch(win)
    local sources = session and session.combatSources
    local n = type(sources) == "table" and #sources or 0
    win.count = n
    win.session = session
    win.offset = max(0, math.min(win.offset, n - cfg.rows))
    local offset = win.offset

    HeadText(win, mode.label, session)

    -- your own row stays in sight: when you are scrolled out of the window, the last line shows you
    local mine
    if db.pinMe and n > cfg.rows then
        for i = 1, n do
            if sources[i].isLocalPlayer == true then mine = i break end
        end
        if mine and mine > offset and mine <= offset + cfg.rows then mine = nil end
    end

    local map, lines, folded = Lines(win, type(sources) == "table" and sources or {}, session, offset, mine)
    for i = 1, lines do
        local r = Row(win, i)
        local index = map[i]
        local src = n > 0 and index and sources[index]
        if src then
            local rank = not folded and index or nil -- folded: the enemies between the rows can't be counted
            r.src = src
            r.rank = rank
            StyleRow(r, src)
            -- straight from the game into the bar: locked or not, the bar can show it
            if not pcall(r.bar.SetMinMaxValues, r.bar, 0, session.maxAmount) then r.bar:SetMinMaxValues(0, 1) end
            if not Fill(r.bar, src.totalAmount) then r.bar:SetValue(0) end
            NameRow(r, src, rank)
            local total, fT = Num(src.totalAmount)
            local okV
            if mode.key == "deaths" then -- when they died, not a 0
                okV = true
                r.value:SetText(Clock(src.deathTimeSeconds) or "")
            else
                -- share of the group: only once the numbers are unlocked (an addon can't divide locked ones)
                local pct = ""
                if db.pct and not session.hidden and Plain(src.totalAmount) and Plain(session.totalAmount) and session.totalAmount > 0 then
                    pct = string.format("  |cFFF0D48A%.1f%%%%|r", src.totalAmount / session.totalAmount * 100)
                end
                if mode.per and type(src.amountPerSecond) == "number" then
                    local per, fP = Num(src.amountPerSecond)
                    if mode.first then total, per, fT, fP = per, total, fP, fT end -- DPS / HPS: the per-second figure leads
                    if db.second then okV = pcall(r.value.SetFormattedText, r.value, fT .. " |cFFD8D8D8(" .. fP .. ")|r" .. pct, total, per)
                    else okV = pcall(r.value.SetFormattedText, r.value, fT .. pct, total) end
                else
                    okV = pcall(r.value.SetFormattedText, r.value, fT .. pct, total)
                end
            end
            if not okV then r.value:SetText("") end
            FitPlayer(r, src, rank)
            r.mark:SetShown(src.isLocalPlayer == true)
            r:Show()
        else
            r.src = nil
            r:Hide()
        end
    end

    if bd and bd:IsShown() and bd.row and bd.row.win == win then -- the open breakdown follows the fight
        if bd.row.src and bd.row:IsShown() then ShowBreakdown(bd.row) else HideBreakdown(true) end
    end

    if n == 0 then
        if not GameOn() then
            win.empty:SetText("The game's damage meter is not available right now")
        else
            win.empty:SetText("No " .. mode.label:lower() .. " yet")
        end
        win.empty:Show()
    else
        win.empty:Hide()
    end
    if db.footer and win.foot then PaintFoot(win, mode, session, sources, n) end
    FitBack(win)
end
--------------------------------------------------------------------------------
-- Overview (all-in-one) window: one row per player, a column per thing (DPS, damage, HPS, interrupts, deaths...).
-- Rows follow the main column's list (the game's own order); the other columns are matched to the player by
-- GUID or name. During a fight the game may lock those, and then a column is asked for that player directly
-- (its total only - a per second figure can't be worked out from a locked total).
--------------------------------------------------------------------------------
local function SrcKey(src)
    if type(src) ~= "table" then return nil end
    local g = src.sourceGUID
    if type(g) == "string" and not Secret(g) and g ~= "" then return g end
    local n = src.name
    if type(n) == "string" and not Secret(n) and n ~= "" then return "n:" .. n end
    return nil
end
local function SourceFor(win, dtType, src)
    if win.segmentID and C_DamageMeter.GetCombatSessionSourceFromID then
        return pcall(C_DamageMeter.GetCombatSessionSourceFromID, win.segmentID, dtType, WhoIs(src), src.sourceCreatureID)
    end
    return pcall(C_DamageMeter.GetCombatSessionSourceFromType, SessionKind(win), dtType, WhoIs(src), src.sourceCreatureID)
end
local MUTED = { 0.54, 0.5, 0.44 }
function PaintAio(win)
    local cfg = win.cfg
    win.bdCol = nil
    local cols = win.cells or AioCols(win)
    local primary = AioPrimary(win)

    -- each list once
    local sessions, lists, read = {}, {}, {}
    local function Read(key)
        if read[key] then return end
        read[key] = true
        local m = ModeByKey(key)
        local sess = m and FetchType(win, m.type)
        sessions[key] = sess
        lists[key] = sess and type(sess.combatSources) == "table" and sess.combatSources or {}
    end
    Read(primary.src)
    for _, c in ipairs(cols) do Read(c.src) end
    win.sessions = sessions
    local session = sessions[primary.src]
    local plist = lists[primary.src]

    -- the other lists by player (where the game hands out a plain GUID or name)
    local maps, counts = {}, {}
    for key, list in pairs(lists) do
        if key ~= primary.src then
            local map, cnt = {}, {}
            for i = 1, #list do
                local k = SrcKey(list[i])
                if k then
                    if not map[k] then map[k] = i end
                    cnt[k] = (cnt[k] or 0) + 1
                end
            end
            maps[key], counts[key] = map, cnt
        end
    end

    -- rows: the main list in the game's order; out of combat, players who only show up in another list follow
    local entries, seen, allKeyed = {}, {}, true
    for i = 1, #plist do
        local k = SrcKey(plist[i])
        if k then seen[k] = true else allKeyed = false end
        entries[i] = { p = plist[i], any = plist[i], idx = i, key = k }
    end
    if allKeyed and not InCombatLockdown() then
        for _, c in ipairs(cols) do
            if c.src ~= primary.src and c.src ~= "deaths" then
                local list = lists[c.src]
                for i = 1, #list do
                    local k = SrcKey(list[i])
                    if k and not seen[k] then
                        seen[k] = true
                        entries[#entries + 1] = { any = list[i], key = k }
                    end
                end
            end
        end
    end

    local n = #entries
    win.count = n
    win.session = session
    win.offset = max(0, math.min(win.offset, n - cfg.rows))
    local offset = win.offset
    HeadText(win, "Overview", session)

    local mine
    if db.pinMe and n > cfg.rows then
        for i = 1, n do
            if entries[i].any.isLocalPlayer == true then mine = i break end
        end
        if mine and mine > offset and mine <= offset + cfg.rows then mine = nil end
    end

    local who = {}
    for i = 1, n do who[i] = entries[i].any end
    local map, lines, folded = Lines(win, who, session, offset, mine)
    for i = 1, lines do
        local r = Row(win, i)
        local index = map[i]
        local e = index and entries[index]
        if e then
            local any = e.any
            local shown = not folded and index or nil
            r.src, r.rank = any, shown
            StyleRow(r, any)
            if e.p and session and pcall(r.bar.SetMinMaxValues, r.bar, 0, session.maxAmount) then
                if not Fill(r.bar, e.p.totalAmount) then r.bar:SetValue(0) end
            else
                r.bar:SetMinMaxValues(0, 1)
                r.bar:SetValue(0)
            end
            NameRow(r, any, shown)
            r.srcBy, r.rankBy = {}, {}
            for j, c in ipairs(cols) do
                local fs = r.cells[j]
                local s, rank
                if c.src == primary.src then
                    s, rank = e.p, e.p and e.idx
                elseif e.key then
                    local at = maps[c.src] and maps[c.src][e.key]
                    if at then s, rank = lists[c.src][at], at end
                elseif c.field ~= "count" then -- locked: ask the game for this player's line directly
                    local ok, d = SourceFor(win, ModeByKey(c.src).type, any)
                    if ok and type(d) == "table" and d.totalAmount ~= nil then
                        s = { name = any.name, classFilename = any.classFilename, specIconID = any.specIconID,
                            isLocalPlayer = any.isLocalPlayer, sourceGUID = any.sourceGUID, sourceCreatureID = any.sourceCreatureID,
                            totalAmount = d.totalAmount }
                    end
                end
                r.srcBy[c.key], r.rankBy[c.key] = s, not folded and rank or nil
                if fs then
                    local col = c.color or { 1, 1, 1 }
                    if c.field == "count" then
                        local k = e.key and counts[c.src] and (counts[c.src][e.key] or 0)
                        if k then
                            fs:SetText(tostring(k))
                            if k > 0 then fs:SetTextColor(1, 0.54, 0.49) else fs:SetTextColor(MUTED[1], MUTED[2], MUTED[3]) end
                        else
                            fs:SetText("")
                        end
                    elseif not s then
                        local known = e.key or c.src == primary.src
                        fs:SetText(known and "0" or "")
                        fs:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
                    else
                        local v = c.field == "per" and s.amountPerSecond or s.totalAmount
                        if v == nil then
                            fs:SetText("")
                        else
                            local t, f = Short(v)
                            if not pcall(fs.SetFormattedText, fs, f, t) then fs:SetText("") end
                            if Plain(v) and v == 0 then fs:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
                            else fs:SetTextColor(col[1], col[2], col[3]) end
                        end
                    end
                end
            end
            FitPlayer(r, any, shown)
            r.mark:SetShown(any.isLocalPlayer == true)
            r:Show()
        else
            r.src, r.srcBy, r.rankBy = nil, nil, nil
            r:Hide()
        end
    end

    if bd and bd:IsShown() and bd.row and bd.row.win == win then -- the open breakdown follows the fight
        if bd.row.src and bd.row:IsShown() then ShowBreakdown(bd.row) else HideBreakdown(true) end
    end

    if n == 0 then
        win.empty:SetText(GameOn() and "Nothing yet - start a fight" or "The game's damage meter is not available right now")
        win.empty:Show()
    else
        win.empty:Hide()
    end
    if db.footer and win.foot then PaintFoot(win, ModeByKey(primary.mode) or MODES[1], session, plist, #plist) end
    FitBack(win)
end
function PaintAll()
    for _, win in ipairs(wins) do Paint(win) end
end
function ResetAll()
    for _, w in ipairs(wins) do w.segmentID = nil; w.offset = 0 end
    if C_DamageMeter.ResetAllCombatSessions then pcall(C_DamageMeter.ResetAllCombatSessions) end
    PaintAll()
end

-- repaint at most once per Rate, and not at all while the windows are faded out
local waiting, dirty, visible = false, false, true
local keyHidden = false -- hidden with the show / hide key (until it is pressed again or you reload)
function Queue()
    if not visible or waiting then dirty = true return end
    waiting = true
    dirty = false
    PaintAll()
    C_Timer.After(db.rate or 0.5, function()
        waiting = false
        if dirty then Queue() end
    end)
end

function UpdateShown()
    local show = true
    if db.show == "combat" then show = InCombatLockdown() and true or false
    elseif db.show == "group" then show = (IsInGroup and IsInGroup()) and true or false end
    if show and (db.hideParty or db.hideRaid or db.hidePvP or db.hideWorld) then
        local inInstance, kind = IsInInstance()
        if not inInstance or kind == "none" or kind == nil then
            if db.hideWorld then show = false end
        elseif kind == "party" then
            if db.hideParty then show = false end
        elseif kind == "raid" then
            if db.hideRaid then show = false end
        elseif kind == "pvp" or kind == "arena" then
            if db.hidePvP then show = false end
        end
    end
    if keyHidden then show = false end
    if CUI.layoutMode then show = true end
    visible = show
    for _, win in ipairs(wins) do
        win.holder:SetAlpha(show and 1 or 0) -- faded, not hidden, so its Layout mode box keeps working
        win.holder:EnableMouse(show)
        win.head:EnableMouse(show)
        for _, r in ipairs(win.rows) do r:EnableMouse(show) end
        for _, b in ipairs(win.quick or {}) do b:EnableMouse(show) end
        if win.lock then win.lock:EnableMouse(show) end
        if win.subBtn then win.subBtn:EnableMouse(show) end
        if win.grip then win.grip:EnableMouse(show) end
        FitBack(win)
    end
    if not show then HideBreakdown(true); if CloseMenu then CloseMenu() end end
    if show and dirty then Queue() end
end

function CreateWindow(cfg)
    local index = #wins + 1
    local first = cfg.id == 1
    local win = { cfg = cfg, rows = {}, offset = 0, count = 0, mover = first and "meter" or ("meter_" .. cfg.id) }
    local holder = CreateFrame("Frame", first and "CysMeterFrame" or ("CysMeterFrame" .. cfg.id), UIParent)
    win.holder = holder
    local y = 180 -- a window that was never moved sits above the ones before it
    for _, w in ipairs(wins) do y = y + WinH(w.cfg.rows, w) + 8 end
    holder:SetSize(cfg.width, WinH(cfg.rows, win))
    holder:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -30, y)
    -- above the game's own bottom-right pieces (its bag bar keeps taking the mouse even while it is faded out),
    -- so the window's buttons get the click wherever the window is parked
    holder:SetFrameStrata("MEDIUM")
    holder:SetFrameLevel(200) -- the game's bag slots sit at level 54 there (seen with /fstack)
    local back = CreateFrame("Frame", nil, holder) -- the window's look (see FitBack)
    win.back = back
    back:SetFrameLevel(holder:GetFrameLevel()) -- under the rows
    back:SetPoint("TOPLEFT", 0, 0)
    back:SetPoint("TOPRIGHT", 0, 0)
    back:SetHeight(holder:GetHeight())
    W.Texture(back, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.88 }):SetAllPoints()
    local edgeFrame = CreateFrame("Frame", nil, back)
    edgeFrame:SetAllPoints()
    edgeFrame:SetFrameLevel(holder:GetFrameLevel() + 6)
    W.Border(edgeFrame, 1, T.border, "OVERLAY") -- follows the Border color setting
    CUI:RegisterMovable(holder, win.mover, first and "Damage Meter" or ("Damage Meter " .. index), { point = "BOTTOMRIGHT", x = -30, y = y })

    local head = CreateFrame("Button", nil, holder)
    win.head = head
    head:SetPoint("TOPLEFT", back, "TOPLEFT", 1, -1)
    head:SetPoint("TOPRIGHT", back, "TOPRIGHT", -1, -1)
    head:SetHeight(HEAD)
    head:RegisterForClicks("AnyUp")
    local headBg = W.Texture(head, "BACKGROUND", T.header) -- a slightly lighter title strip
    headBg:SetAllPoints()
    local line = W.Texture(head, "ARTWORK", T.line)
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT", 0, 0)
    line:SetPoint("BOTTOMRIGHT", 0, 0)
    win.title = W.Text(head, 11, T.accent)
    win.title:SetPoint("LEFT", 6, 0)
    -- buttons on the strip, right to left: new window, reset, this window, which fight, what to show
    local function Quick(icon, tip, x, fn)
        local b = CreateFrame("Button", nil, head)
        b:SetSize(16, HEAD)
        b:SetPoint("RIGHT", x, 0)
        if icon == "+" then -- drawn, like the rest of the UI's small icons
            b.text = W.Glyph(b, "plus", 9, { 0.75, 0.75, 0.75 }, 1.5)
            b.text:SetPoint("CENTER", 0, 0)
        elseif icon:find("\\") then
            b.tex = b:CreateTexture(nil, "ARTWORK")
            b.tex:SetSize(12, 12)
            b.tex:SetPoint("CENTER", 0, 0)
            b.tex:SetTexture(icon)
            b.tex:SetDesaturated(true)
            b.tex:SetVertexColor(0.75, 0.75, 0.75)
        else
            b.text = W.Text(b, 13, { 0.75, 0.75, 0.75 }, "CENTER")
            b.text:SetPoint("CENTER", 0, 0)
            b.text:SetText(icon)
        end
        function b:Tint(r, g, bl)
            if self.tex then self.tex:SetVertexColor(r, g, bl) else self.text:SetTextColor(r, g, bl) end
        end
        b:SetScript("OnEnter", function(self)
            self:Tint(T.accent[1], T.accent[2], T.accent[3])
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(tip, 1, 1, 1)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function(self) self:Tint(0.75, 0.75, 0.75); GameTooltip:Hide() end)
        b:SetScript("OnClick", fn)
        return b
    end
    win.quick = {
        Quick("+", "New window", -3, function() CloseMenu(); NewWindow(win) end),
        Quick("Interface\\Buttons\\UI-RefreshButton", "Reset all fights (click twice)", -19, function(self)
            if not self.armed then
                self.armed = true
                self:Tint(1, 0.25, 0.25)
                C_Timer.After(2.5, function() self.armed = nil; self:Tint(0.75, 0.75, 0.75) end)
                return
            end
            self.armed = nil
            ResetAll()
        end),
        Quick("Interface\\Buttons\\UI-OptionsButton", "This window: size, lock, close, settings", -35, function() OpenMenu(win, "window") end),
        Quick("Interface\\Buttons\\UI-GuildButton-PublicNote-Up", "Which fight", -51, function() OpenMenu(win, "fight") end),
        Quick("Interface\\CURSOR\\Attack", "What to show", -67, function() OpenMenu(win, "show") end),
    }
    win.sub = W.Text(head, 10, { 0.7, 0.7, 0.7 }, "RIGHT")
    win.sub:SetPoint("RIGHT", -88, 0)
    win.title:SetPoint("RIGHT", win.sub, "LEFT", -14, 0)
    win.title:SetWordWrap(false)
    -- the small arrow after the title says it opens a menu; the fight label is a menu of its own
    win.arrow = W.Glyph(head, "down", 6, { 0.75, 0.75, 0.75 }, 1.5)
    win.arrow:SetPoint("LEFT", win.title, "LEFT", 40, -1)
    local subBtn = CreateFrame("Button", nil, head)
    win.subBtn = subBtn
    subBtn:SetPoint("TOPLEFT", win.sub, "TOPLEFT", -3, 3)
    subBtn:SetPoint("BOTTOMRIGHT", win.sub, "BOTTOMRIGHT", 3, -3)
    subBtn:RegisterForClicks("AnyUp")
    subBtn:SetScript("OnClick", function() OpenMenu(win, "fight") end)
    subBtn:SetScript("OnEnter", function() win.sub:SetTextColor(1, 1, 1) end)
    subBtn:SetScript("OnLeave", function() win.sub:SetTextColor(0.7, 0.7, 0.7) end)
    -- quiet title strip: the five buttons show only while you point at the window (or its menu is open), so the
    -- title and fight time get the whole strip the rest of the time
    function win.PaintHead()
        local hot = win.headHot
        for _, b in ipairs(win.quick) do b:SetAlpha(hot and 1 or 0) end
        win.sub:ClearAllPoints()
        win.sub:SetPoint("RIGHT", hot and -88 or -6, 0)
    end
    local hoverAcc = 0
    holder:HookScript("OnUpdate", function(_, e)
        hoverAcc = hoverAcc + e
        if hoverAcc < 0.1 then return end
        hoverAcc = 0
        local hot = (not db.quietHead) or CUI.layoutMode or back:IsMouseOver() or MenuFor(win) or false
        if hot ~= win.headHot then win.headHot = hot; win.PaintHead() end
        -- the lock and resize grip sit in the bottom-right corner, which is on top of the last row's numbers
        -- when the window has shrunk to fit: show them only while you point at the window (or drag / Layout mode)
        local corner = CUI.layoutMode or win.resizing or back:IsMouseOver() or MenuFor(win) or false
        if corner ~= win.cornerHot then
            win.cornerHot = corner
            if win.lock then win.lock:SetAlpha(corner and 1 or 0) end
            if win.grip then win.grip:SetAlpha(corner and 1 or 0) end
            if win.footR then -- the group total steps aside for the lock and grip
                win.footR:ClearAllPoints()
                win.footR:SetPoint("RIGHT", corner and -34 or -4, 0)
            end
        end
    end)
    win.headHot = not db.quietHead
    win.PaintHead()

    -- lock: bottom-right corner. Unlocked, the window drags by its title strip or its background.
    local lock = CreateFrame("Button", nil, holder)
    win.lock = lock
    lock:SetSize(16, 16)
    lock:SetPoint("BOTTOMRIGHT", back, "BOTTOMRIGHT", -16, 0)
    lock:SetFrameLevel(holder:GetFrameLevel() + 8)
    lock.tex = lock:CreateTexture(nil, "OVERLAY")
    lock.tex:SetAllPoints()
    lock.tex:SetTexCoord(0.2, 0.8, 0.2, 0.8) -- the art sits small in the middle of its file: show just the padlock
    function win.PaintLock()
        lock.tex:SetTexture(cfg.locked and "Interface\\Buttons\\LockButton-Locked-Up" or "Interface\\Buttons\\LockButton-Unlocked-Up")
        lock.tex:SetAlpha(cfg.locked and 0.6 or 1)
    end
    lock:SetScript("OnClick", function() cfg.locked = not cfg.locked and true or nil; win.PaintLock() end)
    lock:SetScript("OnEnter", function(self)
        self.tex:SetAlpha(1)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(cfg.locked and "Locked in place" or "Unlocked: drag the title strip to move", 1, 1, 1)
        GameTooltip:AddLine("Click to " .. (cfg.locked and "unlock." or "lock."), T.accent[1], T.accent[2], T.accent[3])
        GameTooltip:Show()
    end)
    lock:SetScript("OnLeave", function() win.PaintLock(); GameTooltip:Hide() end)
    win.PaintLock()
    lock:SetAlpha(0) -- shown on mouse-over (see the hover check above)
    -- resize: drag the bottom-right corner. Width follows the mouse, height snaps to whole rows, and the top-left
    -- corner stays where it is. Off while the window is locked.
    local grip = CreateFrame("Button", nil, holder)
    win.grip = grip
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", back, "BOTTOMRIGHT", -1, 1)
    grip:SetFrameLevel(holder:GetFrameLevel() + 8)
    grip.tex = grip:CreateTexture(nil, "OVERLAY")
    grip.tex:SetAllPoints()
    grip.tex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip.tex:SetAlpha(0.6)
    grip:SetAlpha(0) -- shown on mouse-over, like the lock
    local sizing
    local function StopSizing()
        sizing = nil
        grip:SetScript("OnUpdate", nil)
        if win.resizing then win.resizing = nil; FitBack(win) end
    end
    grip:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" or cfg.locked or CUI.layoutMode then return end
        local scale = holder:GetEffectiveScale() or 1
        local cx, cy = GetCursorPosition()
        local left, top = holder:GetLeft(), holder:GetTop()
        if not (left and top) then return end
        CloseMenu(); HideBreakdown(true)
        sizing = { x = cx / scale, y = cy / scale, w = cfg.width, rows = cfg.rows, left = left, top = top }
        win.resizing = true -- full height while you drag, so the grip stays under the mouse
        FitBack(win)
        self:SetScript("OnUpdate", function()
            if not sizing or not IsMouseButtonDown("LeftButton") then StopSizing() return end
            local mx, my = GetCursorPosition()
            mx, my = mx / scale, my / scale
            local w = max(120, math.min(500, math.floor((sizing.w + mx - sizing.x) / 2 + 0.5) * 2))
            local rowsN = max(2, math.min(25, sizing.rows + math.floor((sizing.y - my) / (db.rowH + 1) + 0.5)))
            if w == cfg.width and rowsN == cfg.rows then return end
            cfg.width, cfg.rows = w, rowsN
            -- keep the top-left corner in place: the saved spot is the window's middle, so it moves with the size
            local h = WinH(rowsN, win)
            local ux, uy = UIParent:GetCenter()
            local s = scale / (UIParent:GetEffectiveScale() or 1)
            CysUIDB.layout = CysUIDB.layout or {}
            local e = CysUIDB.layout[win.mover] or {}
            CysUIDB.layout[win.mover] = e
            e.point = "CENTER"
            e.x = math.floor((sizing.left + w / 2) * s - ux + 0.5)
            e.y = math.floor((sizing.top - h / 2) * s - uy + 0.5)
            Layout(win)
            Paint(win)
        end)
    end)
    grip:SetScript("OnMouseUp", StopSizing)
    grip:SetScript("OnEnter", function(self)
        self.tex:SetAlpha(1)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(cfg.locked and "Locked: unlock to resize" or "Drag to resize", 1, 1, 1)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function(self) self.tex:SetAlpha(0.6); GameTooltip:Hide() end)

    local function DragStart() if not cfg.locked then CloseMenu(); HideBreakdown(true); CUI:StartWindowDrag(win.mover) end end
    local function DragStop() CUI:StopWindowDrag(win.mover) end
    for _, handle in ipairs({ head, holder, subBtn }) do
        handle:RegisterForDrag("LeftButton")
        handle:SetScript("OnDragStart", DragStart)
        handle:SetScript("OnDragStop", DragStop)
    end

    -- group total line along the bottom edge (rides with the window's look)
    local foot = CreateFrame("Frame", nil, holder)
    win.foot = foot
    foot:SetPoint("BOTTOMLEFT", back, "BOTTOMLEFT", 1, 1)
    foot:SetPoint("BOTTOMRIGHT", back, "BOTTOMRIGHT", -1, 1)
    foot:SetHeight(FOOT - 1)
    foot:SetFrameLevel(holder:GetFrameLevel() + 2)
    W.Texture(foot, "BACKGROUND", T.header):SetAllPoints()
    local footLine = W.Texture(foot, "ARTWORK", T.line)
    footLine:SetHeight(1)
    footLine:SetPoint("TOPLEFT", 0, 0)
    footLine:SetPoint("TOPRIGHT", 0, 0)
    win.footL = W.Text(foot, 10, { 0.7, 0.7, 0.7 })
    win.footL:SetPoint("LEFT", 6, 0)
    win.footL:SetText("Group total")
    win.footR = W.Text(foot, 10, { 1, 1, 1 }, "RIGHT")
    win.footR:SetPoint("RIGHT", -4, 0)
    foot:SetShown(db.footer and true or false)

    win.empty = W.Text(holder, 11, { 0.6, 0.6, 0.6 }, "CENTER")
    win.empty:SetPoint("TOPLEFT", back, "TOPLEFT", 8, -(HEAD + 1)) -- rides with the window's look, like the rows
    win.empty:SetPoint("TOPRIGHT", back, "TOPRIGHT", -8, -(HEAD + 1))
    win.empty:SetHeight(db.rowH)
    win.empty:SetWordWrap(true)

    head:SetScript("OnClick", function(_, button) -- left: what to show, right: the fight report
        if button == "RightButton" and CUI.MeterReport then CloseMenu(); CUI.MeterReport.OpenFrom(win, Mode(win).key) return end
        OpenMenu(win, "show")
    end)
    head:SetScript("OnEnter", function() win.title:SetTextColor(1, 1, 1) end)
    head:SetScript("OnLeave", function() win.title:SetTextColor(T.accent[1], T.accent[2], T.accent[3]) end)
    holder:EnableMouseWheel(true)
    holder:SetScript("OnMouseWheel", function(_, delta)
        local was = win.offset
        win.offset = max(0, math.min(win.offset - delta, win.count - cfg.rows))
        if win.offset ~= was then Paint(win) end
    end)

    wins[index] = win
    Layout(win)
    return win
end

function CloseWindow(win)
    if #wins <= 1 then return end
    for i = #wins, 1, -1 do if wins[i] == win then table.remove(wins, i) end end
    for i = #db.windows, 1, -1 do if db.windows[i] == win.cfg then table.remove(db.windows, i) end end
    HideBreakdown(true)
    win.holder:Hide()
    local m = CUI.movers and CUI.movers[win.mover]
    if m then -- its Layout mode box goes too
        if m.mover then m.mover:Hide() end
        CUI.movers[win.mover] = nil
        for i = #(CUI.moverOrder or {}), 1, -1 do if CUI.moverOrder[i] == win.mover then table.remove(CUI.moverOrder, i) end end
        if CysUIDB.layout then CysUIDB.layout[win.mover] = nil end
    end
end

function NewWindow(from)
    if #db.windows >= MAX_WINDOWS then
        CUI:Print("Damage Meter: " .. MAX_WINDOWS .. " windows is the limit.")
        return
    end
    db.winSeq = (db.winSeq or 1) + 1
    -- a new window starts on something the others are not showing yet
    local taken = {}
    for _, c in ipairs(db.windows) do taken[c.mode] = true end
    local mode = "healing"
    for _, m in ipairs(MODES) do if not taken[m.key] then mode = m.key break end end
    local cfg = { id = db.winSeq, mode = mode, segment = "current", width = from and from.cfg.width or 220, rows = from and from.cfg.rows or 6 }
    db.windows[#db.windows + 1] = cfg
    local win = CreateWindow(cfg)
    UpdateShown()
    Paint(win)
    CUI:Print("Damage Meter: new window added. Drag it in Layout mode (" .. (CUI.movers[win.mover] and CUI.movers[win.mover].label or "Damage Meter") .. ").")
end

--------------------------------------------------------------------------------
-- The game's own meter window: faded out and deaf to the mouse while ours is on (never hidden or moved - it is
-- an Edit Mode piece). Its data keeps flowing; that is what these windows show.
--------------------------------------------------------------------------------
local quietHooked
local function Deafen(frame, depth)
    if depth > 6 or not frame.GetChildren then return end
    for _, child in ipairs({ frame:GetChildren() }) do
        if child.EnableMouse then pcall(child.EnableMouse, child, false) end
        Deafen(child, depth + 1)
    end
end
local function QuietGame()
    local dm = _G.DamageMeter
    if not (db.hideGame and dm and dm.SetAlpha) then return end
    if not quietHooked then
        quietHooked = true
        local busy
        hooksecurefunc(dm, "SetAlpha", function()
            if busy then return end
            busy = true
            dm:SetAlpha(0)
            busy = false
        end)
    end
    dm:SetAlpha(0)
    if not InCombatLockdown() then pcall(Deafen, dm, 0) end
end

--------------------------------------------------------------------------------
-- The window's own options (click its title strip): what it shows, which fight, its size, more windows, reset
--------------------------------------------------------------------------------
local menu, catcher
function MenuFor(win) return (menu and menu:IsShown() and menu.win == win) and true or false end
function CloseMenu()
    if menu then menu:Hide() end
    if catcher then catcher:Hide() end
end
-- Menu lines (Cys look): a gold check on the current choice (its line tinted too), the label, and on the right a
-- small note (fight length) or tag (BOSS, new). Headings are small muted capitals with a thin line above.
local MENU_ROW = 20
local CHECK = "Interface\\Buttons\\UI-CheckBox-Check"
local HEADC = { 0.66, 0.6, 0.47 }
local function MenuRow(i)
    local r = menu.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, menu)
    r:SetHeight(MENU_ROW)
    r.sel = r:CreateTexture(nil, "BACKGROUND") -- the current choice
    r.sel:SetAllPoints()
    r.sel:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 0.10)
    r.hl = r:CreateTexture(nil, "BORDER")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 0.15)
    r.hl:Hide()
    r.check = r:CreateTexture(nil, "ARTWORK")
    r.check:SetSize(14, 14)
    r.check:SetPoint("LEFT", 3, 0)
    r.check:SetTexture(CHECK)
    r.check:SetVertexColor(T.accent[1], T.accent[2], T.accent[3])
    r.right = W.Text(r, 11, { 0.73, 0.68, 0.6 }, "RIGHT")
    r.right:SetPoint("RIGHT", -6, 0)
    r.tag = CreateFrame("Frame", nil, r)
    r.tag:SetHeight(12)
    W.Texture(r.tag, "BACKGROUND", { T.accent[1], T.accent[2], T.accent[3], 1 }):SetAllPoints()
    r.tag.text = W.Text(r.tag, 9, { 0.1, 0.07, 0.03 }, "CENTER")
    r.tag.text:SetPoint("CENTER", 0, 0)
    r.text = W.Text(r, 12, T.text)
    r.text:SetPoint("LEFT", 20, 0)
    r.text:SetWordWrap(false)
    r:SetScript("OnEnter", function(self) self.hl:Show() end)
    r:SetScript("OnLeave", function(self) self.hl:Hide() end)
    menu.rows[i] = r
    return r
end
-- a size line: label, minus, value, plus. The menu stays open while you click.
local function MenuSize(i)
    local s = menu.sizes[i]
    if s then return s end
    s = CreateFrame("Frame", nil, menu)
    s:SetHeight(20)
    s.text = W.Text(s, 12, T.text)
    s.text:SetPoint("LEFT", 20, 0)
    s.plus = W.Button(s, 20, 18, "+")
    s.plus:SetPoint("RIGHT", -4, 0)
    s.value = W.Text(s, 12, T.accent, "CENTER")
    s.value:SetPoint("RIGHT", s.plus, "LEFT", -4, 0)
    s.value:SetWidth(40)
    s.minus = W.Button(s, 20, 18, "-")
    s.minus:SetPoint("RIGHT", s.value, "LEFT", -4, 0)
    menu.sizes[i] = s
    return s
end
-- Report the top of a window to chat (out of combat only: in a fight the numbers are locked and can't be sent)
local function Report(win, channel, count, target)
    if InCombatLockdown() or UnitAffectingCombat("player") then
        CUI:Print("The meter can be reported once the fight is over (the game locks the numbers during it).")
        return
    end
    win.bdCol = nil -- an Overview window reports its main column
    local mode = Mode(win)
    local session = Fetch(win)
    local sources = session and session.combatSources
    if type(sources) ~= "table" or #sources == 0 then CUI:Print("Nothing to report yet.") return end
    local function Plain(v) return type(v) == "number" and not Secret(v) and v or nil end
    local lines = { string.format("%s - %s:", mode.label, SegmentLabel(win)) }
    for i = 1, math.min(count, #sources) do
        local s = sources[i]
        local name = type(s.name) == "string" and not Secret(s.name) and s.name or nil
        local total, per = Plain(s.totalAmount), Plain(s.amountPerSecond)
        if name and total then
            local value = Short(total)
            if mode.per and per then
                if mode.first then value = Short(per) .. " (" .. value .. ")" else value = value .. " (" .. Short(per) .. "/s)" end
            end
            if Plain(session.totalAmount) and session.totalAmount > 0 then value = value .. string.format("  %.1f%%", total / session.totalAmount * 100) end
            if mode.key == "deaths" then value = Clock(s.deathTimeSeconds) or "" end
            lines[#lines + 1] = string.format("%d. %s  %s", i, name, value)
        end
    end
    if #lines == 1 then CUI:Print("Nothing to report yet.") return end
    if CUI.MeterReport then CUI.MeterReport.Send(lines, channel, target) return end
    for _, line in ipairs(lines) do
        if channel then pcall(SendChatMessage, line, channel) else CUI:Print(line) end
    end
end

-- Boss fights in the fight menu. The game's fight list may say so itself (looked for under a few names); if not,
-- every boss pulled since the meter was set up is remembered by name (ENCOUNTER_START) and matched to the list.
db.bossNames = db.bossNames or {}
local function IsBoss(s, name)
    for _, f in ipairs({ "isBossFight", "isBoss", "isEncounter" }) do
        if IsTrue(s[f]) then return true end
    end
    local id = s.encounterID
    if Plain(id) and id > 0 then return true end
    return name and db.bossNames[name] and true or false
end

-- Switch a window to / from the Overview: it needs more width for its columns (given back when you switch away)
local function SetMode(win, key)
    local cfg = win.cfg
    if key == cfg.mode then return end
    if key == "aio" then
        if cfg.width < AIO_W then cfg.preAioW = cfg.width; cfg.width = AIO_W end
    elseif cfg.mode == "aio" and cfg.preAioW then
        cfg.width, cfg.preAioW = cfg.preAioW, nil
    end
    cfg.mode = key
    HideBreakdown(true)
end

function OpenMenu(win, which, keep)
    if not keep and menu and menu:IsShown() and menu.win == win and menu.which == which then CloseMenu() return end
    if not menu then
        catcher = CreateFrame("Button", nil, UIParent)
        catcher:SetAllPoints(UIParent)
        catcher:SetFrameStrata("FULLSCREEN")
        catcher:RegisterForClicks("AnyUp")
        catcher:SetScript("OnClick", CloseMenu)
        menu = CreateFrame("Frame", nil, UIParent)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:SetClampedToScreen(true)
        menu:EnableMouse(true)
        W.Texture(menu, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.98 }):SetAllPoints()
        W.Border(menu, 1, T.border, "BORDER")
        menu.rows, menu.heads, menu.sizes, menu.lines = {}, {}, {}, {}
    end
    menu.win, menu.which = win, which
    local cfg = win.cfg
    local mw = which == "fight" and 236 or (which == "show" and 214 or 210) -- menu width
    for _, r in ipairs(menu.rows) do r:Hide() end
    for _, h in ipairs(menu.heads) do h:Hide() end
    for _, s in ipairs(menu.sizes) do s:Hide() end
    for _, l in ipairs(menu.lines) do l:Hide() end
    local y, n, nh, ns, nl = -4, 0, 0, 0, 0
    local function Heading(text, line)
        if line then
            nl = nl + 1
            local l = menu.lines[nl]
            if not l then l = W.Texture(menu, "ARTWORK", T.line); l:SetHeight(1); menu.lines[nl] = l end
            l:ClearAllPoints()
            l:SetPoint("TOPLEFT", 1, y - 2)
            l:SetPoint("TOPRIGHT", -1, y - 2)
            l:Show()
            y = y - 4
        end
        nh = nh + 1
        local h = menu.heads[nh]
        if not h then h = W.Text(menu, 10, HEADC); menu.heads[nh] = h end
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", 12, y - 4)
        h:SetText(text:upper())
        h:Show()
        y = y - 17
    end
    -- opts: right = note on the right, tag = BOSS / new, keep = the menu stays open (toggles)
    local function Item(text, current, fn, opts)
        opts = opts or {}
        n = n + 1
        local r = MenuRow(n)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 1, y)
        r:SetWidth(mw - 2)
        r.text:SetText(text)
        r.check:SetShown(current and true or false)
        r.sel:SetShown(current and true or false)
        if current then r.text:SetTextColor(T.accent[1], T.accent[2], T.accent[3]) else r.text:SetTextColor(T.text[1], T.text[2], T.text[3]) end
        r.right:SetText(opts.right or "")
        local rightEdge = r.right
        if opts.tag then
            r.tag.text:SetText(opts.tag)
            r.tag:SetWidth((r.tag.text:GetStringWidth() or 20) + 8)
            r.tag:ClearAllPoints()
            if opts.right and opts.right ~= "" then
                r.tag:SetPoint("RIGHT", r, "RIGHT", -12 - (r.right:GetStringWidth() or 28), 0)
            else
                r.tag:SetPoint("RIGHT", r, "RIGHT", -6, 0)
            end
            r.tag:Show()
            rightEdge = r.tag
        else
            r.tag:Hide()
        end
        r.text:ClearAllPoints()
        r.text:SetPoint("LEFT", 20, 0)
        if rightEdge == r.tag then
            r.text:SetPoint("RIGHT", r.tag, "LEFT", -6, 0)
        else
            r.text:SetPoint("RIGHT", r, "RIGHT", -10 - (r.right:GetStringWidth() or 0), 0)
        end
        r:SetScript("OnClick", function()
            if opts.keep then fn(); OpenMenu(win, which, true) else CloseMenu(); fn() end
        end)
        r:Show()
        y = y - MENU_ROW
    end
    local function Size(text, key, lo, hi, step)
        ns = ns + 1
        local s = MenuSize(ns)
        s:ClearAllPoints()
        s:SetPoint("TOPLEFT", 1, y)
        s:SetWidth(mw - 2)
        s.text:SetText(text)
        s.value:SetText(tostring(cfg[key]))
        local function Set(v)
            cfg[key] = max(lo, math.min(hi, v))
            s.value:SetText(tostring(cfg[key]))
            Layout(win)
            Paint(win)
        end
        s.minus:SetScript("OnClick", function() Set(cfg[key] - step) end)
        s.plus:SetScript("OnClick", function() Set(cfg[key] + step) end)
        s:Show()
        y = y - 21
    end
    local function Show(fn) return function() fn(); win.offset = 0; Layout(win); Paint(win) end end

    if which == "show" then
        -- grouped: Damage / Healing / Utility, then the Overview window style
        local first = true
        for _, group in ipairs(MODE_GROUPS) do
            local any = false
            for _, m in ipairs(MODES) do if m.group == group then any = true break end end
            if any then
                Heading(group, not first)
                first = false
                for _, m in ipairs(MODES) do
                    if m.group == group then
                        Item(m.label, cfg.mode == m.key, Show(function() SetMode(win, m.key) end), { tag = m.tag })
                    end
                end
            end
        end
        if #COLS > 1 then
            Heading("Window style", true)
            Item("Overview (all-in-one)", cfg.mode == "aio", Show(function() SetMode(win, "aio") end))
        end
    elseif which == "fight" then
        -- current and overall with their length, then earlier fights newest first (bosses tagged)
        local function LenOf(kind)
            local sess = FetchType(win, (Mode(win) or MODES[1]).type, kind)
            return Length(sess and sess.durationSeconds) or ""
        end
        Item("Current fight", not win.segmentID and cfg.segment ~= "overall",
            Show(function() win.segmentID = nil; cfg.segment = "current" end), { right = LenOf(ST.Current) })
        Item("Overall", not win.segmentID and cfg.segment == "overall",
            Show(function() win.segmentID = nil; cfg.segment = "overall" end), { right = LenOf(ST.Overall) })
        local ok, list = pcall(C_DamageMeter.GetAvailableCombatSessions)
        if ok and type(list) == "table" then
            local added = 0
            for i = #list, 1, -1 do -- newest first, a handful
                local s = list[i]
                if added < 12 and type(s) == "table" and type(s.sessionID) == "number" and not Secret(s.sessionID) then
                    if added == 0 then Heading("Earlier fights", true) end
                    added = added + 1
                    local name = (type(s.name) == "string" and not Secret(s.name) and s.name ~= "" and s.name) or ("Fight " .. s.sessionID)
                    Item(name, win.segmentID == s.sessionID, Show(function() win.segmentID = s.sessionID; win.segmentName = name end),
                        { right = Length(clock.own[s.sessionID] or s.durationSeconds) or "", tag = IsBoss(s, name) and "BOSS" or nil })
                end
            end
        end
        if CUI.MeterReport then
            Heading("Saved", true)
            Item("Boss tries", false, function() CUI.MeterReport.Open(nil, nil, nil, "bosses") end, { right = tostring(#(CysUICharDB.meterFights or {})), tag = "new" })
        end
    else
        if CUI.MeterReport then Item("Fight report", false, function() CUI.MeterReport.OpenFrom(win, Mode(win).key) end, { tag = "new" }) end
        Heading("This window")
        Size("Rows", "rows", 2, 25, 1)
        Size("Width", "width", 120, 500, 10)
        Item(cfg.locked and "Unlock (drag to move)" or "Lock in place", false, function() cfg.locked = not cfg.locked and true or nil; win.PaintLock() end)
        Item("New window", false, function() NewWindow(win) end)
        if #wins > 1 then Item("Close this window", false, function() CloseWindow(win) end) end
        Item("Reset all fights", false, ResetAll)
        if cfg.mode == "aio" then -- pick the Overview's columns (the menu stays open while you pick)
            Heading("Columns", true)
            local on = AioCols(win)
            local set = {}
            for _, c in ipairs(on) do set[c.key] = true end
            for _, c in ipairs(COLS) do
                Item(c.name, set[c.key], function()
                    if set[c.key] then
                        if #on <= 1 then return end -- keep one
                        cfg.cols[c.key] = nil
                    else
                        if #on >= AIO_MAXCOLS then CUI:Print("Damage Meter: " .. AIO_MAXCOLS .. " columns is the most a window shows.") return end
                        cfg.cols[c.key] = true
                    end
                    HideBreakdown(true)
                    Layout(win)
                    Paint(win)
                end, { keep = true })
            end
        end
        local count = db.reportN or 5
        Heading("Report the top " .. count .. " to", true)
        for _, c in ipairs(CUI.MeterReport and CUI.MeterReport.Channels() or { { "SAY", "Say" }, { "ME", "Just me" } }) do
            Item(c[2], false, function() Report(win, c[1] ~= "ME" and c[1] or nil, count, c[3]) end)
        end
        Item("More settings", false, function() CUI:OpenConfig("Damage Meter") end)
    end
    menu:SetSize(mw, -y + 4)
    -- open under the title strip (like a dropdown) when there is room, else above it; the fight menu lines up
    -- with the right edge, the others with the left
    menu:ClearAllPoints()
    local s = (win.head:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
    local bottom = (win.head:GetBottom() or 0) * s
    local below = bottom - (menu:GetHeight() or 0) - 4 > 0
    local side = which == "fight" and "RIGHT" or "LEFT"
    local dx = which == "fight" and 1 or -1
    if below then
        menu:SetPoint("TOP" .. side, win.head, "BOTTOM" .. side, dx, -3)
    else
        menu:SetPoint("BOTTOM" .. side, win.head, "TOP" .. side, dx, 3)
    end
    catcher:Show()
    menu:Show()
end


--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
local function Refresh()
    for _, win in ipairs(wins) do Layout(win) end
    UpdateShown()
    PaintAll()
end
CUI.MeterRefresh = Refresh
if type(CUI.SetLayoutMode) == "function" then hooksecurefunc(CUI, "SetLayoutMode", UpdateShown) end

for _, cfg in ipairs(db.windows) do
    if cfg.wipeFrom then if cfg.mode == "deaths" then cfg.mode = cfg.wipeFrom end cfg.wipeFrom = nil end
    CreateWindow(cfg)
end

--------------------------------------------------------------------------------
-- The fight report (CysMeterReport.lua) and what it needs from here
--------------------------------------------------------------------------------
local wipeWin -- the window switched to Deaths after a wipe, and what it showed before
if CUI.MeterReportBody then
    CUI.MeterReportBody({ db = db, DT = DT, ST = ST, Short = Short, Plain = Plain, PlainText = PlainText, IsTrue = IsTrue, Length = Length,
        FixRates = FixRates, OwnSecs = OwnSecs, OurSide = OurSide, SetSecs = function(id, secs) clock.own[id] = secs end,
        NameKey = NameKey, WhoIs = WhoIs, Casters = Casters, Recap = Recap, RecapSpell = RecapSpell, BarTexture = BarTexture, CLASS_SHEET = CLASS_SHEET, SKULL = SKULL,
        OnWipe = function()
            local win = wins[1]
            if not (db.wipeDeaths and win and ModeByKey("deaths")) or win.cfg.mode == "deaths" then return end
            wipeWin = { win = win, mode = win.cfg.mode }
            win.cfg.wipeFrom = win.cfg.mode -- (in case you log out before the next pull)
            SetMode(win, "deaths")
            win.offset = 0
            Layout(win); Paint(win)
        end })
end
local function BackFromWipe() -- the next pull: the window shows what it did before
    local w = wipeWin
    wipeWin = nil
    if w then w.win.cfg.wipeFrom = nil end
    if w and w.win.cfg.mode == "deaths" then SetMode(w.win, w.mode); w.win.offset = 0; Layout(w.win) end
end

-- a new dungeon or raid: start with clean numbers (never / ask / always)
StaticPopupDialogs["CYSUI_METER_RESET"] = {
    text = "New instance. Reset the damage meter?",
    button1 = "Reset", button2 = "Keep",
    OnAccept = function() ResetAll() end,
    timeout = 30, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}
local function InstanceCheck()
    local inInstance, kind = IsInInstance()
    if not inInstance or (kind ~= "party" and kind ~= "raid") then return end
    local ok, _, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
    if not (ok and Plain(id)) then return end
    if CysUICharDB.meterInstance == id then return end -- a reload or a corpse run
    local first = CysUICharDB.meterInstance == nil
    CysUICharDB.meterInstance = id
    if InCombatLockdown() then return end
    if db.newInstance == "always" then ResetAll(); CUI:Print("Damage Meter: reset for the new instance.")
    elseif db.newInstance == "ask" and not first then StaticPopup_Show("CYSUI_METER_RESET") end
end

--------------------------------------------------------------------------------
-- Combat timer: a small clock of the fight that shows only while it runs (and fades a few seconds after)
--------------------------------------------------------------------------------
local timer = CreateFrame("Frame", "CysMeterCombatTimer", UIParent)
timer:SetSize(70, 22)
timer:SetPoint("CENTER", UIParent, "CENTER", 0, -36)
timer:SetFrameStrata("MEDIUM")
W.Texture(timer, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.85 }):SetAllPoints()
W.Border(timer, 1, T.border, "BORDER")
timer.text = timer:CreateFontString(nil, "OVERLAY")
timer.text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(13), "OUTLINE")
timer.text:SetPoint("CENTER")
timer.text:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
timer.text:SetText("0:00")
timer:SetAlpha(0)
CUI:RegisterMovable(timer, "combattimer", "Combat Timer", { point = "CENTER", x = 0, y = -36 })
local fightStart, fightEnd, tAcc = nil, nil, 0
local function TimerText(secs)
    timer.text:SetFormattedText("%d:%02d", math.floor(secs / 60), math.floor(secs % 60))
end
timer:SetScript("OnUpdate", function(self, e)
    tAcc = tAcc + e
    if tAcc < 0.2 then return end
    tAcc = 0
    if CUI.layoutMode then self:SetAlpha(1) return end
    if not db.timer then self:SetAlpha(0) return end
    local now = GetTime()
    if fightStart and not fightEnd then
        TimerText(now - fightStart)
        self:SetAlpha(1)
    elseif fightEnd and now - fightEnd < 5 then
        self:SetAlpha(math.min(1, 5 - (now - fightEnd)))
    else
        self:SetAlpha(0)
    end
end)

--------------------------------------------------------------------------------
-- Keys: show / hide all windows, reset all fights (set on the settings page)
--------------------------------------------------------------------------------
local keyOwner = CreateFrame("Frame")
local lastKey = 0
local function KeyButton(name, fn)
    local b = CreateFrame("Button", name, UIParent)
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetScript("OnClick", function() -- a key can arrive as a press and a release: act once
        if GetTime() - lastKey < 0.3 then return end
        lastKey = GetTime()
        fn()
    end)
end
KeyButton("CysMeterToggleButton", function() keyHidden = not keyHidden; UpdateShown() end)
KeyButton("CysMeterResetButton", function() ResetAll() end)
KeyButton("CysMeterReportButton", function() if CUI.MeterReport then CUI.MeterReport.Toggle() end end)
local keysPending = false
local function ApplyKeys()
    if InCombatLockdown() then keysPending = true return end
    keysPending = false
    ClearOverrideBindings(keyOwner)
    if db.keyToggle and db.keyToggle ~= "" then SetOverrideBindingClick(keyOwner, true, db.keyToggle, "CysMeterToggleButton") end
    if db.keyReset and db.keyReset ~= "" then SetOverrideBindingClick(keyOwner, true, db.keyReset, "CysMeterResetButton") end
    if db.keyReport and db.keyReport ~= "" then SetOverrideBindingClick(keyOwner, true, db.keyReport, "CysMeterReportButton") end
end
ApplyKeys()

local ev = CreateFrame("Frame")
for _, event in ipairs({ "DAMAGE_METER_COMBAT_SESSION_UPDATED", "DAMAGE_METER_CURRENT_SESSION_UPDATED", "DAMAGE_METER_RESET",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "ZONE_CHANGED_NEW_AREA",
    "ENCOUNTER_START" }) do
    pcall(ev.RegisterEvent, ev, event)
end
ev:SetScript("OnEvent", function(_, event, ...)
    if event == "DAMAGE_METER_COMBAT_SESSION_UPDATED" then MarkPvP((select(2, ...))) end
    if event == "ENCOUNTER_START" then -- remember the boss by name, for the BOSS tag in the fight menu
        local _, name = ...
        if type(name) == "string" and not Secret(name) and name ~= "" then db.bossNames[name] = true end
        return
    elseif event == "DAMAGE_METER_RESET" then
        clock.own, pvp.ids = {}, {}
        for _, win in ipairs(wins) do win.segmentID = nil; win.offset = 0 end
    elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" or event == "GROUP_ROSTER_UPDATE"
        or event == "ZONE_CHANGED_NEW_AREA" then
        if event == "GROUP_ROSTER_UPDATE" then groupIds = nil end
        if event == "PLAYER_REGEN_DISABLED" then
            if wipeWin then BackFromWipe() end
            fightStart, fightEnd = GetTime(), nil
            clock.start, clock.stop, clock.last, clock.before = fightStart, nil, nil, ClockNewest() -- clock.bad keeps its last answer until tested
        elseif event == "PLAYER_REGEN_ENABLED" then
            if fightStart then
                fightEnd = GetTime(); TimerText(fightEnd - fightStart)
                clock.stop = fightEnd
                for _, wait in ipairs({ 0.2, 1.5, 4 }) do -- the numbers unlock a moment after the fight
                    C_Timer.After(wait, function()
                        if not clock.stop or InCombatLockdown() then return end
                        ClockDone()
                        local id = ClockNewest()
                        if id ~= clock.before then MarkPvP(id) end
                        Queue()
                    end)
                end
            end
            if keysPending then ApplyKeys() end
        end
        if event == "PLAYER_REGEN_DISABLED" and db.autoCurrent then -- a new fight: windows looking at an old one come back
            for _, win in ipairs(wins) do
                if win.segmentID then win.segmentID = nil; win.offset = 0 end
            end
        end
        UpdateShown()
        if event == "PLAYER_REGEN_ENABLED" then QuietGame() end
    elseif event == "PLAYER_ENTERING_WORLD" then
        groupIds = nil
        C_Timer.After(2, function() QuietGame(); Refresh(); InstanceCheck() end)
    elseif clock.start then -- new numbers
        local now = GetTime()
        if not clock.stop then
            if now - (clock.tested or 0) > 1 then clock.tested = now; ClockTest() end
        elseif now - (clock.last or clock.stop) < 10 then
            clock.last = now
        end
    end
    Queue()
end)

Refresh()
QuietGame()

--------------------------------------------------------------------------------
-- Settings page (what all windows share; each window's own options are on its title strip)
--------------------------------------------------------------------------------
CUI:RegisterPage("Damage Meter", function(page)
    local width = 480
    W.Header(page, "Damage Meter", width):SetPoint("TOPLEFT", 0, -4)
    local y = -34
    local status = W.Text(page, 12, T.text)
    status:SetPoint("TOPLEFT", 4, y)
    status:SetWidth(width - 8)
    status:SetJustifyH("LEFT")
    local okOn, why = GameOn()
    if okOn then
        status:SetText("Cys's meter windows show the game's own counts. Everything about a window is on its title strip.")
    else
        status:SetText("|cFFFF4040The game's damage meter is not available right now|r" .. ((type(why) == "string" and why ~= "") and (": " .. why) or "."))
    end
    y = y - 40
    local add = W.Button(page, 130, 24, "New window", true)
    add:SetPoint("TOPLEFT", 4, y)
    add:SetScript("OnClick", function() NewWindow(wins[1]) end)
    if CUI.MeterReport then
        local rep = W.Button(page, 130, 24, "Open fight report")
        rep:SetPoint("LEFT", add, "RIGHT", 8, 0)
        rep:SetScript("OnClick", function() if not CUI.Home.Tool("meter") then CUI.MeterReport.Toggle() end end)
    end
    y = y - 38

    local function Check(text, key, fn)
        W.Checkbox(page, text, function() return db[key] end, function(v) db[key] = v; (fn or Refresh)() end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    local function Step(text, key, lo, hi, step, suffix)
        W.Stepper(page, text, function() return db[key] end, function(v) db[key] = v; Refresh() end, lo, hi, step, suffix)
            :SetPoint("TOPLEFT", 4, y)
        y = y - 28
    end
    Step("Row height", "rowH", 12, 30, 1, " px")
    Step("Text size", "fontSize", 8, 18, 1)
    y = y - 6
    local function Pick(text, key, options, fn)
        local l = W.Text(page, 12, T.accent)
        l:SetPoint("TOPLEFT", 24, y - 4)
        l:SetText(text)
        W.Dropdown(page, 230, options, function() return db[key] end, function(v) db[key] = v; (fn or Refresh)() end):SetPoint("TOPLEFT", 190, y)
        y = y - 30
    end
    Pick("Bar texture", "texture", TextureOptions)
    Pick("Numbers", "numbers", { { "short", "short (12.3K)" }, { "full", "in full (12,345)" } })
    Pick("Icons", "iconKind", { { "class", "class" }, { "spec", "talent spec (where the game has it)" } })
    y = y - 4
    Check("Bars glide to their new length", "smooth")
    Check("Show the second number (total or per second)", "second")
    Check("Show each player's share in % (after the fight)", "pct")
    Check("Class-colored bars", "classColors")
    Check("Icon at the start of each row", "icons")
    Check("Number each row (1. 2. 3.)", "rank")
    Check("Shrink each window to the rows it uses", "fit", function() for _, w in ipairs(wins) do FitBack(w) end end)
    local labG = W.Text(page, 12, T.accent)
    labG:SetPoint("TOPLEFT", 24, y - 4)
    labG:SetText("Grow")
    W.Dropdown(page, 230, { { "down", "down from the title" }, { "up", "up from the bottom" } },
        function() return db.growUp and "up" or "down" end,
        function(v) db.growUp = (v == "up"); for _, w in ipairs(wins) do FitBack(w) end end):SetPoint("TOPLEFT", 120, y)
    y = y - 32
    Check("Title strip buttons show only when you point at it", "quietHead", function()
        for _, w in ipairs(wins) do w.headHot = not db.quietHead; w.PaintHead() end
    end)
    Check("Keep my own row in sight (last line when I am scrolled out)", "pinMe")
    Check("Group total line at the bottom of each window", "footer")
    Check("Spell breakdown when pointing at a row", "hover")
    Check("Breakdown shows 15 spells instead of 8", "more")
    Check("Jump back to the current fight when combat starts", "autoCurrent")
    Check("Fade out the game's own meter window (reload to bring it back)", "hideGame", QuietGame)
    y = y - 6

    if CUI.MeterReport then
        local rh = W.Text(page, 12, T.accent)
        rh:SetPoint("TOPLEFT", 4, y)
        rh:SetText("Fight report")
        y = y - 22
        Check("Record a timeline of every fight", "timeline")
        Check("One line in my chat after every boss (my rank, my best)", "bossLine")
        Check("Close the report when a fight starts", "reportClose")
        Check("After a wipe, show Deaths in the first window until the next pull", "wipeDeaths")
        Pick("Boss tries to keep", "histKeep", { { 10, "10" }, { 25, "25" }, { 50, "50" } })
        Pick("Lines in a chat report", "reportN", { { 3, "3" }, { 5, "5" }, { 10, "10" }, { 15, "15" }, { 25, "25" } })
        Pick("Reset in a new instance", "newInstance", { { "never", "never" }, { "ask", "ask me" }, { "always", "always" } })
        local del = W.Button(page, 170, 22, "Delete saved tries")
        del.danger = true
        del:SetPoint("TOPLEFT", 190, y)
        del:SetScript("OnClick", function() StaticPopup_Show("CYSUI_METER_HISTORY") end)
        y = y - 38
    end

    local lab = W.Text(page, 12, T.accent)
    lab:SetPoint("TOPLEFT", 4, y - 4)
    lab:SetText("Show")
    W.Dropdown(page, 230, { { "always", "always" }, { "combat", "only in combat" }, { "group", "only in a group" } },
        function() return db.show end, function(v) db.show = v; Refresh() end):SetPoint("TOPLEFT", 120, y)
    y = y - 32
    local lab2 = W.Text(page, 12, T.accent)
    lab2:SetPoint("TOPLEFT", 4, y - 4)
    lab2:SetText("Updates")
    W.Dropdown(page, 230, { { 0.25, "4 times a second" }, { 0.5, "twice a second" }, { 1, "once a second" } },
        function() return db.rate end, function(v) db.rate = v end):SetPoint("TOPLEFT", 120, y)
    y = y - 40

    local head = W.Text(page, 12, T.accent)
    head:SetPoint("TOPLEFT", 4, y)
    head:SetText("Hide the windows")
    y = y - 22
    Check("In dungeons", "hideParty")
    Check("In raids", "hideRaid")
    Check("In battlegrounds and arenas", "hidePvP")
    Check("Outside instances (open world)", "hideWorld")
    y = y - 6
    Check("Grey bars when you are out of combat", "greyOOC")
    Check("Combat timer: a small fight clock (box in Layout mode)", "timer")
    y = y - 10

    local function WithMods(key)
        local m = ""
        if IsAltKeyDown() then m = m .. "ALT-" end
        if IsControlKeyDown() then m = m .. "CTRL-" end
        if IsShiftKeyDown() then m = m .. "SHIFT-" end
        return m .. key
    end
    local function KeyRow(text, field)
        local lab = W.Text(page, 12, T.accent)
        lab:SetPoint("TOPLEFT", 4, y - 4)
        lab:SetText(text)
        local bind = W.Button(page, 170, 22, "", true)
        bind:SetPoint("TOPLEFT", 170, y)
        local function ShowKey() bind:SetLabel(db[field] and GetBindingText(db[field]) or "Click to set a key") end
        ShowKey()
        local clear = W.Button(page, 60, 22, "Clear")
        clear:SetPoint("LEFT", bind, "RIGHT", 8, 0)
        clear:SetScript("OnClick", function() db[field] = nil; ApplyKeys(); ShowKey() end)
        local catcher = CreateFrame("Frame", nil, bind)
        catcher:SetAllPoints()
        catcher:Hide()
        local function Done(key)
            catcher:Hide()
            catcher:EnableKeyboard(false)
            if key then db[field] = key; ApplyKeys() end
            ShowKey()
        end
        catcher:SetScript("OnKeyDown", function(_, key)
            if key == "ESCAPE" then Done(nil) return end
            if key:find("SHIFT") or key:find("CTRL") or key:find("ALT") then return end
            Done(WithMods(key))
        end)
        bind:SetScript("OnClick", function()
            if InCombatLockdown() then return end
            bind:SetLabel("Press a key... (Esc cancels)")
            catcher:Show()
            catcher:EnableKeyboard(true)
        end)
        y = y - 30
    end
    KeyRow("Show / hide key", "keyToggle")
    KeyRow("Reset all fights key", "keyReset")
    if CUI.MeterReport then KeyRow("Fight report key", "keyReport") end
    y = y - 10

    local note = W.Notes(page, 4, y, width, "", {
        { "On the window", "everything about a window is on its title strip. Click the title for what to show (grouped: damage, healing, utility), click the fight label beside it for which fight (bosses are tagged BOSS)." },
        { "Fight report", "right-click a player (or a window's title) after a fight, or type /cysmeter. Every player and every number of the fight: spells with your casts and average per cast, targets, two players side by side (or you against an earlier try), a timeline (damage, healing, damage taken, threat, or the tank view), what hit the group, enemies, deaths, and your saved boss tries with your personal bests. Send any table to chat from its top right." },
        { "What the game keeps to itself", "crits, hit counts and other players' casts are not given to any addon on WoW Forever, so no meter can show them. During a fight the amounts can be shown but not calculated with, so shares in % and the fight report come right after it." },
        { "Overview window", "pick Overview (all-in-one) in the what-to-show menu: one row per player with several columns side by side - DPS, damage, HPS, interrupts, deaths by default. Choose the columns (up to " .. AIO_MAXCOLS .. ") in the window menu. Point at a number for that column's breakdown." },
        { "More windows", "each window keeps its own choice - damage in one, HPS in another, the overall total in a third. Up to " .. MAX_WINDOWS .. ". Each has its own box in Layout mode." },
        { "Buttons on the strip", "what to show, which fight, this window (rows, width, lock, close), reset all fights (click twice), and + for another window." },
        { "Moving and sizing", "drag a window by its title strip or its background; drag its bottom-right corner to make it wider or longer. The padlock beside the corner fixes it in place. Layout mode still works too." },
        { "Spell tooltips", "with a breakdown pinned open (click a row), point at a spell for the game's tooltip, or click a pet line to open its spells." },
        { "Spell breakdown", "point at a row and that player's breakdown opens beside the window: rank, spec, total, per second and share of the group on top, then each spell with its amount, per second and share. Pet spells sit under one pet line. Out of combat, damage windows also list who the player hit (Targets). Hold Shift for every spell; click a row to pin it open, click it again to close. Your own row works during a fight; for other players the game decides - if it keeps their list locked the panel says so and fills in after the fight." },
        { "Where the numbers come from", "WoW Forever counts everything itself; these windows only show it. Nothing reads a combat log, so it stays light even in a raid." },
        { "The game's own window", "is only faded out. You can also set it to Hidden in the game's Edit Mode." },
    })
    y = y - ((note and note.GetHeight and note:GetHeight() or 150) + 12)
    page.contentHeight = -y + 20
end, function() end)

    end,
})
