--------------------------------------------------------------------------------
-- Cys's UI - the clean look of the single frames
--
-- Player, target, target of target, pet and focus, plus the boss and co-tank frames (Modules\BossFrames), drawn like
-- the party and raid frames: thin dark edge, shaded bar, name top left, percent top right, one small line under them.
-- The frames themselves are made in UnitFrames.lua; this file only dresses them and keeps the look up to date.
--
-- Health, casts and threat of other units can be locked on WoW Forever. Nothing here does math on them: the game's
-- own curves and number formatting turn them into text and color.
--------------------------------------------------------------------------------
local CUI = CysUI
local GL = CUI.GroupLook
local Compat = CysUICompat
local Secret, Plain, Flag = Compat.Secret, Compat.Plain, Compat.Flag
local floor, max, min, format = math.floor, math.max, math.min, string.format

local BL = {}
CUI.BigLook = BL

local FLAT = "Interface\\Buttons\\WHITE8X8"
local WHITE, SOFT = { 0.95, 0.95, 0.95 }, { 0.79, 0.81, 0.84 }
local FIGHT = { 0.90, 0.20, 0.16 }
local GREEN, BLUE = { 0.25, 0.72, 0.42 }, { 0.18, 0.48, 1 }
BL.GREEN, BL.BLUE = GREEN, BLUE

local function DB() return CysUIDB.unitframes end

-- the clean look is on unless the older one was picked (Unit Frames > Frame look)
function BL.On()
    local db = CysUIDB and CysUIDB.unitframes
    return not (db and db.frameLook == "old")
end

-- small = one row; level = level and Elite / Boss tag before the name; mine = your own side, so a low bar turns dark red
local KINDS = {
    player = { level = true, mine = true, over = true },
    target = { level = true, over = true },
    targettarget = { small = true },
    pet = { small = true, mine = true },
    focus = {},
    boss = { boss = true },
    cotank = { mine = true },
}
BL.KINDS = KINDS

--------------------------------------------------------------------------------
-- Dressing a frame
--------------------------------------------------------------------------------
function BL.Dress(f, kind)
    GL.Dress(f, "party") -- edges, empty bar, gold ring, text spots
    f.cysCell, f.cysBig = nil, kind
    f.cysKind = KINDS[kind]
    for _, list in ipairs({ f.edges, f.shadow }) do for _, t in ipairs(list) do t:Hide() end end
    f.healthText:Hide()
    f.strip = f.aggro -- the 3 px line on top: who holds the mob
    f.sub = f.overlay:CreateFontString(nil, "OVERLAY")
    f.sub:SetTextColor(SOFT[1], SOFT[2], SOFT[3])
    f.sub:SetShadowColor(0, 0, 0, 0.9)
    f.sub:SetShadowOffset(1, -1)
    if kind == "target" then
        for _, ring in ipairs({ f.targetRim, f.targetRing }) do for _, t in ipairs(ring) do t:Show() end end
        f.exec = f.health:CreateTexture(nil, "OVERLAY", nil, 2)
        f.exec:SetColorTexture(1, 1, 1, 0.9)
        f.exec:SetWidth(2)
        f.exec:Hide()
    elseif kind ~= "player" and kind ~= "targettarget" then
        pcall(f.RegisterEvent, f, "PLAYER_TARGET_CHANGED") -- gold ring while it is your target
    end
    if kind == "player" then
        f.state = f.overlay:CreateTexture(nil, "OVERLAY")
        f.state:SetTexture("Interface\\CharacterFrame\\UI-StateIcon")
        f.state:SetSize(16, 16)
        f.state:Hide()
        for _, t in ipairs(f.targetRing) do t:SetColorTexture(FIGHT[1], FIGHT[2], FIGHT[3], 1) end -- red while you fight
        local ev = CreateFrame("Frame") -- its own events, so the edge comes and goes the moment the fight does
        for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD" }) do pcall(ev.RegisterEvent, ev, e) end
        ev:SetScript("OnEvent", function(_, e)
            local on
            if e == "PLAYER_REGEN_DISABLED" then on = true elseif e == "PLAYER_REGEN_ENABLED" then on = false end
            BL.CombatEdge(on)
        end)
        for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_UPDATE_RESTING" }) do pcall(f.RegisterEvent, f, e) end
    end
    f:HookScript("OnSizeChanged", function(self) BL.Layout(self) end)
    BL.Layout(f)
end

local function Size(f)
    local s = DB().frameText or 14
    return f.cysKind.small and max(9, s - 2) or s
end

-- room for the name on the left: the role shield or the raid mark of a boss / focus goes before it
local function Lead(f)
    if f.cysBig == "cotank" and f.role:IsShown() then return 16 end
    if (f.cysBig == "boss" or f.cysBig == "focus") and f.raidIcon:IsShown() then return 17 end
    return 0
end

function BL.PlaceName(f)
    local x, size = 6 + Lead(f), f.cysSize or 14
    f.name:ClearAllPoints()
    if f.cysTwo then
        f.name:SetPoint("TOPLEFT", f.health, "TOPLEFT", x, -3 - (f.strip:IsShown() and 1 or 0))
        f.name:SetPoint("TOPRIGHT", f.pctText, "TOPLEFT", -5, 0)
    else
        f.name:SetPoint("LEFT", f.health, "LEFT", x, f.strip:IsShown() and -1 or 0)
        f.name:SetPoint("RIGHT", f.pctText, "LEFT", -5, 0)
    end
    -- a long name gets smaller before it is cut (a locked name can't be measured: it stays and is cut at the percent)
    local w = Plain(f:GetWidth())
    if w then w = w - (f.cysPortW or 0) end -- a portrait takes its share of the frame
    local F, S = Compat.Font(), Compat.FontSize
    for s = size, 9, -1 do
        f.name:SetFont(F, S(s), "OUTLINE")
        if not w or w < 40 then break end
        local tw = f.name.GetUnboundedStringWidth and f.name:GetUnboundedStringWidth() or f.name:GetStringWidth()
        if Secret(tw) or not tw or tw <= w - x - size * 3 - 10 then break end
    end
    BL.State(f)
end

function BL.Layout(f)
    if not f.cysBig then return end
    local F, S = Compat.Font(), Compat.FontSize
    local size = Size(f)
    local h = Plain(f:GetHeight())
    local room = (h or 40) - 2 - ((f.power and not f.powerHidden) and (f.cysPowerH or 7) + 1 or 0)
    -- your cast and your mana can run as thin lines along the bottom: keep the numbers clear of them, also while
    -- they are not showing, so nothing moves when one comes up
    local low = 2
    local both = f.cysLine and f.cysMana == "stack"
    if both then low = 8 elseif f.cysLine or f.cysMana then low = 5 end
    local fit = floor((room - (both and low + 6 or low > 2 and low + 2 or 3)) / 2) -- biggest text that leaves room for two rows
    f.cysTwo = not f.cysKind.small and fit >= min(size, 10)
    if f.cysTwo then size = min(size, fit) elseif room < size + 3 then size = max(8, floor(room - 3)) end
    f.cysSize = size
    f.pctText:SetFont(F, S(size), "OUTLINE")
    f.missText:SetFont(F, S(max(8, size - 1)), "OUTLINE")
    f.sub:SetFont(F, S(max(8, size - 2)), "OUTLINE")
    for _, fs in ipairs({ f.pctText, f.missText, f.sub }) do fs:ClearAllPoints() end
    if f.cysTwo then f.pctText:SetPoint("TOPRIGHT", f.health, "TOPRIGHT", -6, -3)
    else f.pctText:SetPoint("RIGHT", f.health, "RIGHT", -6, 0) end
    f.missText:SetPoint("BOTTOMLEFT", f.health, "BOTTOMLEFT", 6, low)
    f.sub:SetPoint("BOTTOMRIGHT", f.health, "BOTTOMRIGHT", -6, low)
    f.missText:SetShown(f.cysTwo)
    f.sub:SetShown(f.cysTwo)
    if f.manaText then
        f.manaText:SetFont(F, S(max(8, size - 2)), "OUTLINE")
        f.manaLine:SetPoint("TOPLEFT", f.health, "BOTTOMLEFT", 0, both and 3 or 4) -- two lines: each a bit thinner
    end
    local dy = f.cysTwo and -(3 + floor((size - 12) / 2)) or 0
    f.role:SetSize(13, 13)
    f.role:ClearAllPoints()
    f.role:SetPoint(f.cysTwo and "TOPLEFT" or "LEFT", f.health, f.cysTwo and "TOPLEFT" or "LEFT", 5, dy)
    if f.cysBig == "boss" or f.cysBig == "focus" then
        f.raidIcon:SetSize(14, 14)
        f.raidIcon:ClearAllPoints()
        f.raidIcon:SetPoint(f.cysTwo and "TOPLEFT" or "LEFT", f.health, f.cysTwo and "TOPLEFT" or "LEFT", 5, dy)
    elseif f.cysBig == "target" then
        f.raidIcon:SetSize(18, 18)
    end
    if f.exec then
        local w = Plain(f:GetWidth())
        if w then w = w - (f.cysPortW or 0) end
        f.cysExecOK = w and w > 40 or false
        f.exec:ClearAllPoints()
        if f.cysExecOK then
            f.exec:SetPoint("BOTTOMLEFT", f.health, "BOTTOMLEFT", floor((w - 2) * 0.2 + 0.5), 0)
            f.exec:SetHeight(max(6, floor(room * 0.42)))
        end
    end
    BL.PlaceName(f)
end

-- your mana as a thin line along the bottom of your health bar, the same line as your cast, with its number left of
-- your health number. Made the first time it is wanted; Modules\Mana fills it.
-- f.cysMana: "share" = only in Druid forms, where nothing is cast, so it has the cast line's spot; "stack" = always
-- there, so the cast line sits right above it (CB.ApplyJoin)
function BL.ManaLine(f)
    if f.manaLine then return f.manaLine end
    local m = CreateFrame("StatusBar", nil, f)
    m:SetFrameLevel(f:GetFrameLevel() + 2) -- over the health, under the combat edge and the text
    m:SetPoint("TOPLEFT", f.health, "BOTTOMLEFT", 0, 4)
    m:SetPoint("BOTTOMRIGHT", f.health, "BOTTOMRIGHT", 0, 0)
    m:SetStatusBarTexture(FLAT)
    m:SetStatusBarColor(GL.MANA[1], GL.MANA[2], GL.MANA[3])
    local shade = m:CreateTexture(nil, "ARTWORK", nil, 2) -- the cast line's shading
    shade:SetTexture(FLAT)
    shade:SetAllPoints(m:GetStatusBarTexture())
    if not (CreateColor and shade.SetGradient and pcall(shade.SetGradient, shade, "VERTICAL", CreateColor(0, 0, 0, 0.40), CreateColor(0, 0, 0, 0.05))) then shade:SetAlpha(0) end
    local bg = m:CreateTexture(nil, "BACKGROUND")
    bg:SetColorTexture(GL.EMPTY[1], GL.EMPTY[2], GL.EMPTY[3], 1)
    bg:SetAllPoints()
    m.cap = m:CreateTexture(nil, "BACKGROUND") -- a dark hairline between this line and the cast above it
    m.cap:SetColorTexture(0, 0, 0, 1)
    m.cap:SetPoint("BOTTOMLEFT", m, "TOPLEFT", 0, 0)
    m.cap:SetPoint("BOTTOMRIGHT", m, "TOPRIGHT", 0, 0)
    m.cap:SetHeight(1)
    m:Hide()
    local t = f.overlay:CreateFontString(nil, "OVERLAY")
    t:SetFont(Compat.Font(), Compat.FontSize(max(8, (f.cysSize or 14) - 2)), "OUTLINE")
    t:SetTextColor(0.56, 0.78, 1)
    t:SetShadowColor(0, 0, 0, 0.9)
    t:SetShadowOffset(1, -1)
    t:SetPoint("BOTTOMRIGHT", f.sub, "BOTTOMLEFT", -8, 0)
    t:Hide()
    f.manaLine, f.manaText = m, t
    return m
end

-- text size or cast line changed
function BL.LayoutAll()
    local UF = CUI.UnitFrames
    for _, f in pairs(UF and UF.frames or {}) do
        if f.cysBig then BL.Layout(f); if UnitExists(f.unit) then UF:Update(f) end end
    end
end

--------------------------------------------------------------------------------
-- Pieces
--------------------------------------------------------------------------------
-- bar color: shaded, with the class / reaction / threat color; "dark" style = grey bars, the color on the name
function BL.Paint(f, r, g, b, gone)
    local dark = DB().healthStyle == "dark"
    local key = (dark and "d" or "c") .. (gone and "x" or "") .. format("%.2f%.2f%.2f", r, g, b)
    if f.cysBigKey == key then return end
    f.cysBigKey = key
    local top, bot
    if dark then
        top, bot = { 0.231, 0.251, 0.282 }, { 0.165, 0.18, 0.204 }
    else
        local k = 0.86
        local lum = (0.299 * r + 0.587 * g + 0.114 * b) * k
        if lum > 0.6 then k = k * 0.6 / lum end -- pale colors: the white text has to read
        top = { r * k, g * k, b * k }
        bot = { top[1] * 0.63, top[2] * 0.63, top[3] * 0.63 }
    end
    f.health:SetStatusBarColor(top[1], top[2], top[3])
    local tex = f.health:GetStatusBarTexture()
    if tex and tex.SetGradient and CreateColor then
        pcall(tex.SetGradient, tex, "VERTICAL", CreateColor(bot[1], bot[2], bot[3], 1), CreateColor(top[1], top[2], top[3], 1))
    end
    if gone then f.name:SetTextColor(GL.GREY[1], GL.GREY[2], GL.GREY[3])
    elseif dark then
        local lift = max(0, 0.55 - (0.299 * r + 0.587 * g + 0.114 * b))
        f.name:SetTextColor(min(1, r + lift), min(1, g + lift), min(1, b + lift))
    else f.name:SetTextColor(WHITE[1], WHITE[2], WHITE[3]) end
end

local function ThreatColor(unit)
    local NP = CUI.Nameplates
    if not (NP and NP.ThreatColor) then return end
    local ok, r, g, b = pcall(NP.ThreatColor, unit)
    if ok then return r, g, b end
end

function BL.Color(f)
    local unit = f.unit
    local r, g, b
    if f.cysBig == "boss" then r, g, b = ThreatColor(unit) end
    if not r then
        r, g, b = CUI.UnitFrames.UnitColor(unit)
        if DB().classColors == false then local c = CUI.W.T.accent; r, g, b = c[1], c[2], c[3] end
    end
    BL.Paint(f, r, g, b, f.cysGone)
end

-- line on top of the frame: r = nil hides it
function BL.Strip(f, r, g, b)
    local on = r ~= nil
    if on then f.strip:SetColorTexture(r, g, b, 1) end
    if f.strip:IsShown() ~= on then
        f.strip:SetShown(on)
        BL.PlaceName(f)
    end
end

-- a red edge around your own frame for as long as you are in combat (Unit Frames page)
function BL.CombatEdge(on)
    local UF = CUI.UnitFrames
    local f = UF and UF.frames and UF.frames.player
    if not (f and f.cysBig and f.targetRing) then return end
    if on == nil then on = InCombatLockdown() or Flag(UnitAffectingCombat and UnitAffectingCombat("player")) end
    on = on and DB().combatEdge ~= false or false
    for _, ring in ipairs({ f.targetRim, f.targetRing }) do for _, t in ipairs(ring) do t:SetShown(on) end end
end

-- swords while you fight, the moon while you rest: right after your name, so the name never moves
function BL.State(f)
    if not f.state then return end
    local fight = InCombatLockdown() or Flag(UnitAffectingCombat and UnitAffectingCombat("player"))
    local rest = not fight and IsResting and Flag(IsResting())
    if DB().combatIcon == false or not (fight or rest) then f.state:Hide() return end
    if fight then f.state:SetTexCoord(0.5, 1, 0, 0.49) else f.state:SetTexCoord(0, 0.5, 0, 0.421875) end
    local tw = f.name:GetStringWidth()
    if Secret(tw) or not tw then f.state:Hide() return end
    local w = Plain(f.name:GetWidth())
    if w and w > 1 and tw > w then tw = w end
    f.state:ClearAllPoints()
    f.state:SetPoint("LEFT", f.name, "LEFT", tw + 4, 0)
    f.state:Show()
end

function BL.Name(f)
    local unit = f.unit
    if f.cysKind.level then CUI.UnitFrames.UpdateName(f)
    else pcall(f.name.SetText, f.name, (UnitName(unit))) end
    BL.PlaceName(f)
end

local function Execute(f)
    if not f.exec then return end
    local NP = CUI.Nameplates
    local show = f.cysExecOK and not f.cysGone and DB().executeMark ~= false and NP and NP.HasExecute and NP.HasExecute()
    if show then
        local ok, can = pcall(UnitCanAttack, "player", f.unit)
        show = ok and Flag(can)
    end
    f.exec:SetShown(show and true or false)
end

local function Friend(f)
    if f.cysKind.mine then return true end
    if f.cysKind.boss then return false end
    local ok, can = pcall(UnitCanAssist, "player", f.unit)
    return ok and Flag(can)
end

function BL.Health(f)
    if f.cysFake then return end
    local unit = f.unit
    if not unit or not UnitExists(unit) then return end
    local gone = GL.Gone(unit)
    if f.cysGone ~= gone then f.cysGone = gone; BL.Color(f) end
    if gone then
        f.health:SetMinMaxValues(0, 1); f.health:SetValue(0)
        if f.cysForeverHeal then f.cysForeverHeal:Hide(); f.cysForeverStrip:Hide() end
        f.emptyBg:SetVertexColor(GL.GONE[1], GL.GONE[2], GL.GONE[3], 1)
        f.missText:SetText(""); f.sub:SetText("")
        f.pctText:SetTextColor(GL.GREY[1], GL.GREY[2], GL.GREY[3])
        f.pctText:SetText(gone)
        Execute(f)
        return
    end
    pcall(f.health.SetMinMaxValues, f.health, 0, UnitHealthMax(unit))
    pcall(f.health.SetValue, f.health, UnitHealth(unit))
    Compat.ForeverHealBar(f, f.health, unit, GL.HEAL, not f.cysKind.over)

    local cv, friend = GL.Curves(), Friend(f)
    if not (friend and cv.empty and pcall(function() f.emptyBg:SetVertexColor(UnitHealthPercent(unit, true, cv.empty):GetRGB()) end)) then
        f.emptyBg:SetVertexColor(GL.EMPTY[1], GL.EMPTY[2], GL.EMPTY[3], 1)
    end

    local mode = DB().healthText or "both"
    f.pctText:SetTextColor(WHITE[1], WHITE[2], WHITE[3])
    Compat.LockedUnitText(f.pctText, unit, "health", mode == "value" and "value" or "percent")
    if f.cysTwo then
        if f.cysKind.boss then
            f.missBox:SetAlpha(1) -- who it is hitting: see BL.Who
        elseif friend then
            -- missing health: only there while something is missing
            local ok = DB().missing ~= false and cv.hurt and pcall(function()
                f.missBox:SetAlpha(UnitHealthPercent(unit, true, cv.hurt))
                f.missText:SetFormattedText("-%s", AbbreviateNumbers(UnitHealthMissing(unit)))
            end)
            if not ok then f.missText:SetText("") end
            if not (cv.missing and pcall(function() f.missText:SetTextColor(UnitHealthPercent(unit, true, cv.missing):GetRGB()) end)) then
                f.missText:SetTextColor(GL.MISSING[1], GL.MISSING[2], GL.MISSING[3])
            end
        else
            f.missBox:SetAlpha(1)
            f.missText:SetTextColor(WHITE[1], WHITE[2], WHITE[3])
            if mode == "both" then Compat.LockedUnitText(f.missText, unit, "health", "value") else f.missText:SetText("") end
        end
        if f.cysBig == "player" then
            if mode == "both" then Compat.LockedUnitText(f.sub, unit, "health", "value") else f.sub:SetText("") end
        elseif f.cysBig == "target" then
            local tagged = UnitIsTapDenied and Flag(UnitIsTapDenied(unit)) and not Flag(UnitPlayerControlled(unit))
            f.sub:SetText(tagged and "Tagged" or "")
        end
    end
    Execute(f)
end

-- boss frames: who it is hitting. The name can be locked; it goes on the text as it is.
function BL.Who(f)
    if f.cysFake or not f.cysTwo or f.cysGone then return end
    local t = f.unit .. "target"
    f.missText:SetTextColor(0.93, 0.93, 0.93)
    local ok, s = pcall(UnitThreatSituation, "player", f.unit)
    if ok and not Secret(s) and type(s) == "number" and s >= 2 then f.missText:SetText("on you") return end
    local okE, there = pcall(UnitExists, t)
    if okE and (Secret(there) or there) then pcall(f.missText.SetText, f.missText, (UnitName(t))) else f.missText:SetText("") end
end

-- target of target: who has your target, in the nameplate colors. Co-tank: blue while something is on him.
function BL.Threat(f)
    if f.cysFake then return end
    if f.cysBig == "targettarget" then
        if f.cysGone then return BL.Strip(f) end
        return BL.Strip(f, ThreatColor("target"))
    elseif f.cysBig == "cotank" then
        local ok, s = pcall(UnitThreatSituation, f.unit)
        if not f.cysGone and ok and not Secret(s) and type(s) == "number" and s >= 2 then return BL.Strip(f, BLUE[1], BLUE[2], BLUE[3]) end
        BL.Strip(f)
    elseif f.cysBig == "boss" then
        BL.Color(f)
        BL.Who(f)
    end
end

--------------------------------------------------------------------------------
-- Everything at once (UF:Update calls this for a dressed frame)
--------------------------------------------------------------------------------
function BL.Update(f)
    if f.cysFake then return end
    local UF = CUI.UnitFrames
    local Step = UF.Step
    Step("color", BL.Color, f)
    Step("name", BL.Name, f)
    Step("health", BL.Health, f)
    Step("power", UF.UpdatePower, f)
    if f.cysBig ~= "target" and f.cysBig ~= "player" and f.cysBig ~= "targettarget" then
        Step("ring", function() GL.Target(f, f.unit) end)
    end
    Step("threat", BL.Threat, f)
end

-- the game sends no health events for "somebody's target", and threat changes come in patches: look four times a second
local ticker
function BL.Start()
    if ticker then return end
    ticker = C_Timer.NewTicker(0.25, Compat.Guard("Frame look", function()
        local UF = CUI.UnitFrames
        for _, f in pairs(UF.frames) do
            local k = f.cysBig
            if (k == "targettarget" or k == "boss" or k == "cotank") and not f.cysFake and f:IsVisible() and UnitExists(f.unit) then
                if k == "targettarget" then UF.Step("color", BL.Color, f); UF.Step("health", BL.Health, f) end
                if k == "cotank" and GL.Changed(f, f.unit) then UF.Step("health", BL.Health, f) end
                UF.Step("threat", BL.Threat, f)
            end
        end
    end))
end

--------------------------------------------------------------------------------
-- A made-up unit for the preview (Boss & Co-tank page). d = { name, pct, color, who, missing, strip, target, mark }
--------------------------------------------------------------------------------
function BL.Fake(f, d)
    f.cysFake, f.cysGone = true, false
    f.name:SetText(d.name)
    BL.Paint(f, d.color[1], d.color[2], d.color[3])
    f.emptyBg:SetVertexColor(GL.EMPTY[1], GL.EMPTY[2], GL.EMPTY[3], 1)
    f.health:SetMinMaxValues(0, 1); f.health:SetValue(d.pct)
    f.pctText:SetTextColor(WHITE[1], WHITE[2], WHITE[3])
    f.pctText:SetText(format("%d%%", d.pct * 100))
    f.missBox:SetAlpha(1)
    f.missText:SetText(d.who or d.missing or "")
    if d.who then f.missText:SetTextColor(0.93, 0.93, 0.93) else f.missText:SetTextColor(GL.MISSING[1], GL.MISSING[2], GL.MISSING[3]) end
    f.sub:SetText("")
    for _, ring in ipairs({ f.targetRim, f.targetRing }) do for _, t in ipairs(ring) do t:SetShown(d.target and true or false) end end
    if d.mark and SetRaidTargetIconTexture then
        f.raidIcon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
        SetRaidTargetIconTexture(f.raidIcon, d.mark)
    end
    f.raidIcon:SetShown(d.mark ~= nil)
    f.strip:SetShown(d.strip ~= nil)
    if d.strip then f.strip:SetColorTexture(d.strip[1], d.strip[2], d.strip[3], 1) end
    BL.PlaceName(f)
end
function BL.FakeOff(f)
    f.cysFake, f.cysGone, f.cysBigKey = nil, nil, nil
    f.strip:Hide()
end
