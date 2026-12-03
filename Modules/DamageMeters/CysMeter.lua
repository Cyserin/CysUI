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
    fit = false, growUp = false, quietHead = true, footer = true }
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
local function FootH() return db.footer and FOOT or 0 end
local function WinH(rows) return HEAD + rows * (db.rowH + 1) + 2 + FootH() end
local DT, ST = Enum.DamageMeterType, Enum.DamageMeterSessionType or {}
local MODES = {}
for _, m in ipairs({
    { key = "damage",     label = "Damage",             type = DT.DamageDone,       per = true },
    { key = "dps",        label = "DPS",                type = DT.Dps,              per = true, first = true },
    { key = "healing",    label = "Healing",            type = DT.HealingDone,      per = true },
    { key = "hps",        label = "HPS",                type = DT.Hps,              per = true, first = true },
    { key = "taken",      label = "Damage taken",       type = DT.DamageTaken },
    { key = "avoidable",  label = "Avoidable damage taken", type = DT.AvoidableDamageTaken },
    { key = "absorbs",    label = "Absorbs",            type = DT.Absorbs },
    { key = "interrupts", label = "Interrupts",         type = DT.Interrupts },
    { key = "dispels",    label = "Dispels",            type = DT.Dispels },
    { key = "enemy",      label = "Enemy damage taken", type = DT.EnemyDamageTaken },
}) do
    if m.type ~= nil then MODES[#MODES + 1] = m end
end
local function Mode(win)
    for _, m in ipairs(MODES) do if m.key == win.cfg.mode then return m end end
    return MODES[1]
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

local function SessionKind(win) return win.cfg.segment == "overall" and ST.Overall or ST.Current end
local function SessionSource(win, src)
    local mode = Mode(win)
    if win.segmentID and C_DamageMeter.GetCombatSessionSourceFromID then
        return pcall(C_DamageMeter.GetCombatSessionSourceFromID, win.segmentID, mode.type, src.sourceGUID, src.sourceCreatureID)
    end
    return pcall(C_DamageMeter.GetCombatSessionSourceFromType, SessionKind(win), mode.type, src.sourceGUID, src.sourceCreatureID)
end
local function Fetch(win)
    local mode = Mode(win)
    local ok, session
    if win.segmentID then
        ok, session = pcall(C_DamageMeter.GetCombatSessionFromID, win.segmentID, mode.type)
    else
        ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, SessionKind(win), mode.type)
    end
    if ok and type(session) == "table" then return session end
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
local function NameKey(name)
    if type(name) ~= "string" or Secret(name) then return nil end
    return Ambiguate and Ambiguate(name, "short") or name
end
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

function ShowBreakdown(row)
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
        bd.sub:SetPoint("TOPLEFT", 46, -26)
        bd.sub:SetPoint("RIGHT", bd.rate, "LEFT", -6, 0)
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

    -- header
    local class = src.classFilename
    local plainClass = type(class) == "string" and not Secret(class) and class or nil
    local cr, cg, cb = T.accent[1] * 0.8, T.accent[2] * 0.8, T.accent[3] * 0.8
    local cc = db.classColors and plainClass and RAID_CLASS_COLORS and RAID_CLASS_COLORS[plainClass]
    if cc then cr, cg, cb = cc.r, cc.g, cc.b end
    local coords = plainClass and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[plainClass]
    if coords then
        bd.tile:SetTexCoord(coords[1] + 0.01, coords[2] - 0.01, coords[3] + 0.01, coords[4] - 0.01)
        bd.tile:Show()
    else
        bd.tile:Hide()
    end
    if not pcall(bd.title.SetText, bd.title, src.name) then bd.title:SetText(mode.label) end
    bd.title:SetTextColor(cc and cr or T.accent[1], cc and cg or T.accent[2], cc and cb or T.accent[3])
    -- rank, then the spec icon (the game hands it out locked, but a texture can still show it) and the spec name
    -- where we can know it: always for yourself, for others only if the icon comes unlocked
    bd.sub:SetText("#" .. (row.rank or "?"))
    bd.specIcon:ClearAllPoints()
    bd.specIcon:SetPoint("LEFT", bd.sub, "LEFT", (bd.sub:GetStringWidth() or 12) + 6, 0)
    local hasIcon = type(src.specIconID) == "number" and pcall(bd.specIcon.SetTexture, bd.specIcon, src.specIconID)
    bd.specIcon:SetShown(hasIcon and true or false)
    local spec = (src.isLocalPlayer == true and MySpec()) or SpecName(src.specIconID)
    bd.spec:SetText(spec or "")
    if not hasIcon then
        bd.spec:ClearAllPoints()
        bd.spec:SetPoint("LEFT", bd.sub, "LEFT", (bd.sub:GetStringWidth() or 12) + 6, 0)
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

    -- spells, pets grouped
    local ok, detail = SessionSource(win, src)
    local spells = ok and type(detail) == "table" and detail.combatSpells
    local n = type(spells) == "table" and #spells or 0
    local entries, pets, allPlain = {}, {}, true
    for i = 1, n do
        local sp = spells[i]
        if not Plain(sp.totalAmount) then allPlain = false end
        local pet = sp.creatureName
        if type(pet) == "string" and not Secret(pet) and pet ~= "" then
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
        if okN and type(name) == "string" then
            if not indent and type(pet) == "string" and Secret(pet) then -- a pet spell we couldn't group (locked name)
                named = pcall(r.name.SetFormattedText, r.name, "%s |cFF999999(%s)|r", name, pet)
            else
                named = pcall(r.name.SetText, r.name, name)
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
    if n > 0 then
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
    if n == 0 then
        bd.note:SetText(InCombatLockdown() and "The game keeps this player's spells locked during the fight. They show here once it is over."
            or "No spell list for this row.")
        bd.note:Show()
        y = y - 6 - max(14, bd.note:GetStringHeight() or 14)
    elseif hidden > 0 then
        bd.note:SetText("... and " .. hidden .. " more")
        bd.note:Show()
        y = y - 16
    else
        bd.note:Hide()
    end
    local hint
    if bd.locked == row then
        hint = "|cFFD8D8D8Click|r the row again: unpin   |cFFD8D8D8Shift|r: all spells"
        if next(pets) then hint = hint .. "   |cFFD8D8D8Click|r a pet: open" end
    else
        hint = "|cFFD8D8D8Click|r: pin   |cFFD8D8D8Shift|r: all spells"
    end
    bd.hint:ClearAllPoints()
    bd.hint:SetPoint("TOPLEFT", 8, y - 6)
    bd.hint:SetPoint("RIGHT", -8, 0)
    bd.hint:SetText(hint)
    y = y - 10 - (bd.hint:GetStringHeight() or 12)
    bd:SetSize(BD_W, -y + 4)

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
    r.bar:SetStatusBarTexture(FLAT)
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
    r:SetScript("OnEnter", function(self) self.outline:Show(); ShowBreakdown(self) end)
    r:SetScript("OnLeave", function(self)
        if not (bd and bd.locked == self) then self.outline:Hide() end
        HideBreakdown()
    end)
    -- click a row: its breakdown stays open (and keeps following the fight) until you click the row again
    r:SetScript("OnMouseUp", function(self)
        if bd and bd.locked == self then
            HideBreakdown(true)
            if self:IsMouseOver() then self.outline:Show() end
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
    local full = WinH(cfg.rows)
    local h = full
    if db.fit and not win.resizing and not CUI.layoutMode then
        h = WinH(math.min(cfg.rows, max(win.count or 0, 1)))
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

local function Layout(win)
    local cfg = win.cfg
    local w, h = cfg.width, WinH(cfg.rows)
    if w ~= win.lastW or h ~= win.lastH then
        win.lastW, win.lastH = w, h
        win.holder:SetSize(w, h)
        CUI:ApplyLayout(win.mover) -- the Layout mode box follows
    end
    for i = 1, cfg.rows do
        local r = Row(win, i)
        local y = -(HEAD + 1) - (i - 1) * (db.rowH + 1)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", win.back, "TOPLEFT", 1, y) -- rows ride with the window's look (grow up / down)
        r:SetPoint("TOPRIGHT", win.back, "TOPRIGHT", -1, y)
        r:SetHeight(db.rowH)
        r.icon:SetSize(db.rowH, db.rowH)
        r.icon:SetShown(db.icons)
        r.bar:ClearAllPoints()
        r.bar:SetPoint("TOPLEFT", db.icons and (db.rowH + 1) or 0, 0)
        r.bar:SetPoint("BOTTOMRIGHT", 0, 0)
        for _, fs in ipairs({ r.name, r.value }) do
            fs:SetFont(CysUICompat.Font(), CysUICompat.FontSize(db.fontSize), "")
            fs:SetTextColor(1, 1, 1)
            fs:SetShadowOffset(1, -1)
        end
    end
    for i = cfg.rows + 1, #win.rows do win.rows[i]:Hide() end
    if win.foot then win.foot:SetShown(db.footer and true or false) end
    win.backH = nil
    FitBack(win)
end

local function SegmentLabel(win)
    if win.segmentID then return win.segmentName or "Earlier fight" end
    return win.cfg.segment == "overall" and "Overall" or "Current"
end

-- Group total line: the whole fight's total (and per second) for what this window shows. During a fight the
-- game's own total is shown as it is; out of combat we can add it up ourselves if the game didn't hand one out.
local function PaintFoot(win, mode, session, sources, n)
    if n == 0 then win.footR:SetText("") return end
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
    local t, fT = Short(total)
    local ok
    if mode.per and type(per) == "number" then
        local p, fP = Short(per)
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

function Paint(win)
    local cfg = win.cfg
    local mode = Mode(win)
    local session = Fetch(win)
    local sources = session and session.combatSources
    local n = type(sources) == "table" and #sources or 0
    win.count = n
    win.session = session
    win.offset = max(0, math.min(win.offset, n - cfg.rows))
    local offset = win.offset

    win.title:SetText(mode.label)
    local label = SegmentLabel(win)
    local secs = session and session.durationSeconds
    if type(secs) == "number" and not Secret(secs) and secs > 0 then
        if secs >= 3600 then
            label = string.format("%s  %d:%02d:%02d", label, math.floor(secs / 3600), math.floor(secs % 3600 / 60), math.floor(secs % 60))
        else
            label = string.format("%s  %d:%02d", label, math.floor(secs / 60), math.floor(secs % 60))
        end
    end
    win.sub:SetText(label)

    -- your own row stays in sight: when you are scrolled out of the window, the last line shows you
    local mine
    if db.pinMe and n > cfg.rows then
        for i = 1, n do
            if sources[i].isLocalPlayer == true then mine = i break end
        end
        if mine and mine > offset and mine <= offset + cfg.rows then mine = nil end
    end

    for i = 1, cfg.rows do
        local r = Row(win, i)
        local index = offset + i
        if mine and i == cfg.rows then index = mine end
        local src = n > 0 and sources[index]
        if src then
            r.src = src
            r.rank = index
            local class = src.classFilename
            local plainClass = type(class) == "string" and not Secret(class) and class or nil
            local coords = db.icons and plainClass and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[plainClass]
            if coords then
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
            -- straight from the game into the bar: locked or not, the bar can show it
            if not pcall(r.bar.SetMinMaxValues, r.bar, 0, session.maxAmount) then r.bar:SetMinMaxValues(0, 1) end
            if not pcall(r.bar.SetValue, r.bar, src.totalAmount) then r.bar:SetValue(0) end
            local okN
            if db.rank then
                okN = pcall(r.name.SetFormattedText, r.name, "|cFFD8D8D8%d.|r %s", index, src.name)
            else
                okN = pcall(r.name.SetText, r.name, src.name)
            end
            if not okN then r.name:SetText(tostring(index)) end
            local total, fT = Short(src.totalAmount)
            local okV
            if mode.per then
                local per, fP = Short(src.amountPerSecond)
                if mode.first then -- DPS / HPS: the per-second figure leads
                    okV = pcall(r.value.SetFormattedText, r.value, fP .. " |cFFD8D8D8(" .. fT .. ")|r", per, total)
                else
                    okV = pcall(r.value.SetFormattedText, r.value, fT .. " |cFFD8D8D8(" .. fP .. ")|r", total, per)
                end
            else
                okV = pcall(r.value.SetFormattedText, r.value, fT, total)
            end
            if not okV then r.value:SetText("") end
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
    local y = 180 + (index - 1) * 150
    holder:SetSize(cfg.width, WinH(cfg.rows))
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
    win.title:SetPoint("RIGHT", win.sub, "LEFT", -4, 0)
    win.title:SetWordWrap(false)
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
            local h = WinH(rowsN)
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
    for _, handle in ipairs({ head, holder }) do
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

    head:SetScript("OnClick", function() OpenMenu(win, "show") end)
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
local function MenuRow(i)
    local r = menu.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, menu)
    r:SetSize(188, 19)
    r.hl = r:CreateTexture(nil, "BACKGROUND")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 0.15)
    r.hl:Hide()
    r.dot = r:CreateTexture(nil, "ARTWORK") -- the current choice
    r.dot:SetSize(5, 5)
    r.dot:SetPoint("LEFT", 5, 0)
    r.dot:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 1)
    r.text = W.Text(r, 12, T.text)
    r.text:SetPoint("LEFT", 16, 0)
    r.text:SetPoint("RIGHT", -4, 0)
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
    s:SetSize(188, 20)
    s.text = W.Text(s, 12, T.text)
    s.text:SetPoint("LEFT", 16, 0)
    s.plus = W.Button(s, 20, 18, "+")
    s.plus:SetPoint("RIGHT", 0, 0)
    s.value = W.Text(s, 12, T.accent, "CENTER")
    s.value:SetPoint("RIGHT", s.plus, "LEFT", -4, 0)
    s.value:SetWidth(40)
    s.minus = W.Button(s, 20, 18, "-")
    s.minus:SetPoint("RIGHT", s.value, "LEFT", -4, 0)
    menu.sizes[i] = s
    return s
end
-- Report the top of a window to chat (out of combat only: in a fight the numbers are locked and can't be sent)
local function Report(win, channel, count)
    if InCombatLockdown() or UnitAffectingCombat("player") then
        CUI:Print("The meter can be reported once the fight is over (the game locks the numbers during it).")
        return
    end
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
            lines[#lines + 1] = string.format("%d. %s  %s", i, name, value)
        end
    end
    if #lines == 1 then CUI:Print("Nothing to report yet.") return end
    for _, line in ipairs(lines) do
        if channel then pcall(SendChatMessage, line, channel) else CUI:Print(line) end
    end
end

function OpenMenu(win, which)
    if menu and menu:IsShown() and menu.win == win and menu.which == which then CloseMenu() return end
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
        W.Texture(menu, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 1 }):SetAllPoints()
        W.Border(menu, 1, T.border, "BORDER")
        menu.rows, menu.heads, menu.sizes = {}, {}, {}
    end
    menu.win, menu.which = win, which
    local cfg = win.cfg
    for _, r in ipairs(menu.rows) do r:Hide() end
    for _, h in ipairs(menu.heads) do h:Hide() end
    for _, s in ipairs(menu.sizes) do s:Hide() end
    local y, n, nh, ns = -6, 0, 0, 0
    local function Heading(text)
        nh = nh + 1
        local h = menu.heads[nh]
        if not h then h = W.Text(menu, 11, T.accent); menu.heads[nh] = h end
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", 8, y - 2)
        h:SetText(text)
        h:Show()
        y = y - 18
    end
    local function Item(text, current, fn)
        n = n + 1
        local r = MenuRow(n)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 6, y)
        r.text:SetText(text)
        r.dot:SetShown(current and true or false)
        r:SetScript("OnClick", function() CloseMenu(); fn() end)
        r:Show()
        y = y - 19
    end
    local function Size(text, key, lo, hi, step)
        ns = ns + 1
        local s = MenuSize(ns)
        s:ClearAllPoints()
        s:SetPoint("TOPLEFT", 6, y)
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
    local function Show(fn) return function() fn(); win.offset = 0; Paint(win) end end

    if which == "show" then
        Heading("Show")
        for _, m in ipairs(MODES) do
            Item(m.label, m.key == Mode(win).key, Show(function() cfg.mode = m.key end))
        end
    elseif which == "fight" then
        Heading("Fight")
        Item("Current fight", not win.segmentID and cfg.segment ~= "overall", Show(function() win.segmentID = nil; cfg.segment = "current" end))
        Item("Overall", not win.segmentID and cfg.segment == "overall", Show(function() win.segmentID = nil; cfg.segment = "overall" end))
        local ok, list = pcall(C_DamageMeter.GetAvailableCombatSessions)
        if ok and type(list) == "table" then
            local added = 0
            for i = #list, 1, -1 do -- newest first, a handful
                local s = list[i]
                if added < 12 and type(s) == "table" and type(s.sessionID) == "number" and not Secret(s.sessionID) then
                    added = added + 1
                    local name = (type(s.name) == "string" and not Secret(s.name) and s.name ~= "" and s.name) or ("Fight " .. s.sessionID)
                    local secs = s.durationSeconds
                    local shown = name
                    if type(secs) == "number" and not Secret(secs) then
                        shown = string.format("%s  %d:%02d", name, math.floor(secs / 60), math.floor(secs % 60))
                    end
                    Item(shown, win.segmentID == s.sessionID, Show(function() win.segmentID = s.sessionID; win.segmentName = name end))
                end
            end
        end
    else
        Heading("This window")
        Size("Rows", "rows", 2, 25, 1)
        Size("Width", "width", 120, 500, 10)
        Item(cfg.locked and "Unlock (drag to move)" or "Lock in place", false, function() cfg.locked = not cfg.locked and true or nil; win.PaintLock() end)
        Item("New window", false, function() NewWindow(win) end)
        if #wins > 1 then Item("Close this window", false, function() CloseWindow(win) end) end
        Item("Reset all fights", false, ResetAll)
        Heading("Report the top 5 to")
        if IsInRaid and IsInRaid() then Item("Raid", false, function() Report(win, "RAID", 5) end)
        elseif IsInGroup and IsInGroup() then Item("Party", false, function() Report(win, "PARTY", 5) end) end
        if IsInGuild and IsInGuild() then Item("Guild", false, function() Report(win, "GUILD", 5) end) end
        Item("Say", false, function() Report(win, "SAY", 5) end)
        Item("Just me", false, function() Report(win, nil, 5) end)
        Item("More settings", false, function() CUI:OpenConfig("Damage Meter") end)
    end
    menu:SetSize(200, -y + 6)
    menu:ClearAllPoints()
    menu:SetPoint("BOTTOMLEFT", win.head, "TOPLEFT", -1, 3)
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

for _, cfg in ipairs(db.windows) do CreateWindow(cfg) end

--------------------------------------------------------------------------------
-- Combat timer: a small clock of the fight that shows only while it runs (and fades a few seconds after)
--------------------------------------------------------------------------------
local timer = CreateFrame("Frame", "CysMeterCombatTimer", UIParent)
timer:SetSize(70, 22)
timer:SetPoint("CENTER", UIParent, "CENTER", 0, -60)
timer:SetFrameStrata("MEDIUM")
W.Texture(timer, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.85 }):SetAllPoints()
W.Border(timer, 1, T.border, "BORDER")
timer.text = timer:CreateFontString(nil, "OVERLAY")
timer.text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(13), "OUTLINE")
timer.text:SetPoint("CENTER")
timer.text:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
timer.text:SetText("0:00")
timer:SetAlpha(0)
CUI:RegisterMovable(timer, "combattimer", "Combat Timer", { point = "CENTER", x = 0, y = -60 })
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
local keysPending = false
local function ApplyKeys()
    if InCombatLockdown() then keysPending = true return end
    keysPending = false
    ClearOverrideBindings(keyOwner)
    if db.keyToggle and db.keyToggle ~= "" then SetOverrideBindingClick(keyOwner, true, db.keyToggle, "CysMeterToggleButton") end
    if db.keyReset and db.keyReset ~= "" then SetOverrideBindingClick(keyOwner, true, db.keyReset, "CysMeterResetButton") end
end
ApplyKeys()

local ev = CreateFrame("Frame")
for _, event in ipairs({ "DAMAGE_METER_COMBAT_SESSION_UPDATED", "DAMAGE_METER_CURRENT_SESSION_UPDATED", "DAMAGE_METER_RESET",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "ZONE_CHANGED_NEW_AREA" }) do
    pcall(ev.RegisterEvent, ev, event)
end
ev:SetScript("OnEvent", function(_, event)
    if event == "DAMAGE_METER_RESET" then
        for _, win in ipairs(wins) do win.segmentID = nil; win.offset = 0 end
    elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" or event == "GROUP_ROSTER_UPDATE"
        or event == "ZONE_CHANGED_NEW_AREA" then
        if event == "PLAYER_REGEN_DISABLED" then
            fightStart, fightEnd = GetTime(), nil
        elseif event == "PLAYER_REGEN_ENABLED" then
            if fightStart then fightEnd = GetTime(); TimerText(fightEnd - fightStart) end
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
        C_Timer.After(2, function() QuietGame(); Refresh() end)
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
    Check("Class-colored bars", "classColors")
    Check("Class icons", "icons")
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
    y = y - 10

    local note = W.Notes(page, 4, y, width, "", {
        { "On the window", "everything about a window is on its title strip. Clicking the title itself also opens what to show." },
        { "More windows", "each window keeps its own choice - damage in one, HPS in another, the overall total in a third. Up to " .. MAX_WINDOWS .. ". Each has its own box in Layout mode." },
        { "Buttons on the strip", "what to show, which fight, this window (rows, width, lock, close), reset all fights (click twice), and + for another window." },
        { "Moving and sizing", "drag a window by its title strip or its background; drag its bottom-right corner to make it wider or longer. The padlock beside the corner fixes it in place. Layout mode still works too." },
        { "Spell tooltips", "with a breakdown pinned open (click a row), point at a spell for the game's tooltip, or click a pet line to open its spells." },
        { "Spell breakdown", "point at a row and that player's breakdown opens beside the window: rank, spec, total, per second and share of the group on top, then each spell with its amount, per second and share (shares work during a fight too). Pet spells sit under one pet line. Out of combat, damage windows also list who the player hit (Targets). Hold Shift for every spell; click a row to pin it open, click it again to close. Your own row works during a fight; for other players the game decides - if it keeps their list locked the panel says so and fills in after the fight." },
        { "Where the numbers come from", "WoW Forever counts everything itself; these windows only show it. Nothing reads a combat log, so it stays light even in a raid." },
        { "The game's own window", "is only faded out. You can also set it to Hidden in the game's Edit Mode." },
        { "Details!", "its Cys skin has its own page (Details Skin), if you still use it." },
    })
    y = y - ((note and note.GetHeight and note:GetHeight() or 150) + 12)
    page.contentHeight = -y + 20
end, function() end)

    end,
})
