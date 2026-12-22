--------------------------------------------------------------------------------
-- Cys's Resource Bar - your rage, energy or mana as its own bar
--
-- One flat bar for whatever your character is spending right now (it follows a Druid through forms), placed in
-- Layout mode and sized on its settings page. Made to sit with the cooldown bars: it can take the main cooldown
-- bar's width so the two line up.
--
-- The amounts go straight from the game into the bar and its text, so
-- nothing here does math on a value the game may lock.
--
-- Rogues and Druids in Cat Form also get their combo points as five blocks on the bar's edge, always exactly as
-- wide as the bar.
--
-- Druids in Cat or Bear Form also get a slim timer bar per bleed of theirs on the target. They stack on the bar (over
-- the combo points), and a row of buff icons sitting there moves up by just what they need, and down again.
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "resource", name = "Cys's Resource Bar",
    desc = "Your rage, energy or mana as its own bar for every class: move it in Layout mode, set its width and height, pick the text. It can match the width of Cys's main cooldown bar.",
    open = function() CysUI:OpenConfig("Resource Bar") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T
local Secret = CysUICompat.Secret

CysUIDB.resource = CysUIDB.resource or {}
local db = CysUIDB.resource
local DEFAULTS = { width = 240, height = 16, text = "current", label = true, match = true, show = "always", fontSize = 12,
    combo = "above", comboHeight = 9, comboWhen = "always",
    bleeds = "above", bleedHeight = 14, bleedLift = true }
for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end

local FLAT = "Interface\\Buttons\\WHITE8X8"
local MOVER = "resource"
local FALLBACK = { MANA = { 0.3, 0.5, 1 }, RAGE = { 0.9, 0.2, 0.2 }, FOCUS = { 1, 0.5, 0.25 }, ENERGY = { 1, 0.9, 0.2 } }
local NAMES = { MANA = "Mana", RAGE = "Rage", FOCUS = "Focus", ENERGY = "Energy", RUNIC_POWER = "Runic Power" }

local holder = CreateFrame("Frame", "CysResourceBar", UIParent)
holder:SetSize(db.width, db.height)
holder:SetPoint("CENTER", UIParent, "CENTER", 0, -118)
holder:SetFrameStrata("MEDIUM")
local back = holder:CreateTexture(nil, "BACKGROUND")
back:SetAllPoints()
back:SetColorTexture(T.bg[1], T.bg[2], T.bg[3], 0.9)
local bar = CreateFrame("StatusBar", nil, holder)
bar:SetPoint("TOPLEFT", 1, -1)
bar:SetPoint("BOTTOMRIGHT", -1, 1)
bar:SetStatusBarTexture(FLAT)
local top = CreateFrame("Frame", nil, holder)
top:SetAllPoints()
top:SetFrameLevel(bar:GetFrameLevel() + 1)
W.Border(top, 1, T.tint, "OVERLAY") -- follows the Border color setting
local text = top:CreateFontString(nil, "OVERLAY")
text:SetPoint("CENTER", 0, 0)
local label = top:CreateFontString(nil, "OVERLAY")
label:SetPoint("LEFT", 5, 0)

CUI:RegisterMovable(holder, MOVER, "Resource Bar", { point = "CENTER", x = 0, y = -118 })

local function ApplyFont()
    for _, fs in ipairs({ text, label }) do
        fs:SetFont(CysUICompat.Font(), CysUICompat.FontSize(db.fontSize), "OUTLINE")
        fs:SetTextColor(1, 1, 1)
    end
    label:SetTextColor(0.85, 0.85, 0.85)
end

--------------------------------------------------------------------------------
-- Combo points (Rogue, Druid in Cat Form): five blocks on the bar's top or bottom edge
--
-- Each block is its own small status bar that fills between i - 1 and i points, so the game's number goes straight
-- in: no reading or comparing it, which would fail when the game locks it in combat. A second, green bar on every
-- block fills only at five.
--------------------------------------------------------------------------------
local COMBO_MAX, COMBO_GAP = 5, 1
local COMBO_TYPE = Enum and Enum.PowerType and Enum.PowerType.ComboPoints or 4
local _, playerClass = UnitClass("player")
local usesCombo = playerClass == "ROGUE" or playerClass == "DRUID"
local combo

local function ComboFill(parent, lo, hi, r, g, b)
    local s = CreateFrame("StatusBar", nil, parent)
    s:SetPoint("TOPLEFT", 1, -1)
    s:SetPoint("BOTTOMRIGHT", -1, 1)
    s:SetStatusBarTexture(FLAT)
    s:SetStatusBarColor(r, g, b)
    s:SetMinMaxValues(lo, hi)
    s:SetValue(lo)
    return s
end
if usesCombo then
    combo = CreateFrame("Frame", "CysComboPoints", holder)
    combo:SetSize(db.width, db.comboHeight)
    combo:Hide()
    combo.blocks = {}
    for i = 1, COMBO_MAX do
        local b = CreateFrame("Frame", nil, combo)
        local bg = b:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(T.bg[1], T.bg[2], T.bg[3], 0.9)
        b.fill = ComboFill(b, i - 1, i, 1, 0.19, 0.19)
        b.full = ComboFill(b, COMBO_MAX - 1, COMBO_MAX, 0.3, 0.8, 0.5)
        b.full:SetFrameLevel(b.fill:GetFrameLevel() + 1)
        local edge = CreateFrame("Frame", nil, b)
        edge:SetAllPoints()
        edge:SetFrameLevel(b.full:GetFrameLevel() + 1)
        W.Border(edge, 1, T.tint, "OVERLAY") -- follows the Border color setting
        combo.blocks[i] = b
    end
end

-- the small marks above the target frame (UnitFrames.lua) are used only when this says so
function CUI.ComboOnTarget() return db.combo == "target" end

-- a swing timer sitting on the bar's top edge: the blocks go above it
local function SwingLift()
    local swing = _G.CysSwingBar
    if not swing then return 0 end
    local ok, lift = pcall(function()
        local hs, ss = holder:GetEffectiveScale(), swing:GetEffectiveScale()
        local hl, hb, hw, hh = holder:GetRect()
        local sl, sb, sw, sh = swing:GetRect()
        hl, hb, hw, hh, sl, sb, sw, sh = hl * hs, hb * hs, hw * hs, hh * hs, sl * ss, sb * ss, sw * ss, sh * ss
        local gap = sb - (hb + hh)
        if sl < hl + hw and sl + sw > hl and gap > -3 * hs and gap < (db.comboHeight + 2) * hs then
            return (sb + sh - hb - hh) / hs
        end
        return 0
    end)
    return ok and max(0, lift) or 0
end

-- five blocks on whole pixels: the widths differ by one at most and the last one always ends with the bar
local function PlaceCombo(w)
    if not combo then return end
    w = w or holder:GetWidth()
    if Secret(w) or type(w) ~= "number" or w < 20 then return end
    combo:ClearAllPoints()
    if db.combo == "under" then
        combo:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 0, -1)
    else
        combo:SetPoint("BOTTOMLEFT", holder, "TOPLEFT", 0, 1 + SwingLift())
    end
    combo:SetSize(w, db.comboHeight)
    local room = w - (COMBO_MAX - 1) * COMBO_GAP
    for i, b in ipairs(combo.blocks) do
        local left = floor(room * (i - 1) / COMBO_MAX + 0.5) + (i - 1) * COMBO_GAP
        local right = i == COMBO_MAX and w or (floor(room * i / COMBO_MAX + 0.5) + (i - 1) * COMBO_GAP)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", left, 0)
        b:SetSize(right - left, db.comboHeight)
    end
end

local function UpdateCombo()
    if not combo then return end
    local show, enemy = false, false
    if db.combo == "above" or db.combo == "under" then
        if CUI.layoutMode then
            show = true
        else
            -- energy = a Rogue, or a Druid in Cat Form
            local _, token = UnitPowerType("player")
            enemy = CysUICompat.Flag(UnitExists("target")) and CysUICompat.Flag(UnitCanAttack("player", "target"))
            show = token == "ENERGY" and (enemy or db.comboWhen ~= "target")
        end
    end
    combo:SetShown(show)
    if not show then return end
    local n
    if CUI.layoutMode then n = 3 -- a sample while placing the bar
    elseif not enemy then n = 0 -- the points sit on the enemy: none without one
    elseif GetComboPoints then n = GetComboPoints("player", "target")
    else n = UnitPower("player", COMBO_TYPE) end
    for _, b in ipairs(combo.blocks) do
        pcall(b.fill.SetValue, b.fill, n)
        pcall(b.full.SetValue, b.full, n)
    end
end

--------------------------------------------------------------------------------
-- Bleeds (Druid in Cat or Bear Form): one slim timer bar per bleed of yours on the target
--
-- In a fight the game locks what a debuff is and how long it has left, but it does hand out a plain list of your
-- debuffs on the target, and per debuff a ready-made timer, name and icon that go straight onto a bar. How many
-- bars there are is therefore always known, and that is all the buff icons above need to make room.
-- What must not get a bar (Faerie Fire...) is told apart by name while names are readable, and by the spell you
-- just cast when they are not.
--------------------------------------------------------------------------------
local isDruid = playerClass == "DRUID"
local MAX_BLEEDS = 5
local NOT_BLEEDS = { ["Faerie Fire"] = true, ["Faerie Fire (Feral)"] = true, ["Demoralizing Roar"] = true, ["Moonfire"] = true,
    ["Insect Swarm"] = true, ["Entangling Roots"] = true, ["Hibernate"] = true, ["Bash"] = true, ["Growl"] = true,
    ["Challenging Roar"] = true, ["Feral Charge"] = true, ["Feral Charge Effect"] = true, ["Pounce"] = true, ["Soothe Animal"] = true }
local bleeds, UpdateBleeds
if isDruid then
    bleeds = CreateFrame("Frame", "CysBleedBars", holder)
    bleeds:SetSize(db.width, 1)
    bleeds.rows = {}
    local tag, seen = {}, {}      -- per debuff of yours (the game's own ID for it): the spell it came from, when it first showed
    local lastCast, lastCastAt
    local lifted = {}

    local function Row(i)
        local r = bleeds.rows[i]
        if r then return r end
        r = CreateFrame("Frame", nil, bleeds)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.icon:SetPoint("TOPLEFT")
        r.icon:SetPoint("BOTTOMLEFT")
        r.bar = CreateFrame("StatusBar", nil, r)
        r.bar:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 1, 0)
        r.bar:SetPoint("BOTTOMRIGHT")
        r.bar:SetStatusBarTexture(FLAT)
        r.bar:SetStatusBarColor(0.66, 0.15, 0.15)
        local bg = r.bar:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(T.bg[1], T.bg[2], T.bg[3], 0.9)
        r.over = CreateFrame("Frame", nil, r)
        r.over:SetAllPoints()
        r.over:SetFrameLevel(r.bar:GetFrameLevel() + 1)
        W.Border(r.over, 1, T.tint, "OVERLAY")
        r.name = r.over:CreateFontString(nil, "OVERLAY")
        r.time = r.over:CreateFontString(nil, "OVERLAY")
        r.count = r.over:CreateFontString(nil, "OVERLAY")
        r.time:SetPoint("RIGHT", -4, 0)
        r.name:SetPoint("LEFT", r.bar, "LEFT", 5, 0)
        r.count:SetPoint("LEFT", r.name, "RIGHT", 5, 0)
        r.name:SetWordWrap(false)
        r.count:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
        bleeds.rows[i] = r
        return r
    end

    -- how far the top of the bar is raised by what already sits on it (swing timer, combo points)
    local function Base()
        local up = 1 + SwingLift()
        if combo and combo:IsShown() and db.combo == "above" then up = up + db.comboHeight + 1 end
        return up
    end

    -- the buff rows sitting on this bar: up by what the bleeds need, down again when they are gone
    local function LiftBuffs(n, base)
        local want = {}
        if n > 0 and db.bleeds == "above" and db.bleedLift and not CUI.layoutMode and holder:GetAlpha() > 0 and CUI.CooldownBuffKeys then
            pcall(function()
                local s = holder:GetEffectiveScale() / UIParent:GetEffectiveScale()
                local l, b, w, h = holder:GetRect()
                l, b, w, h = l * s, b * s, w * s, h * s
                local top = b + h
                local stack = top + (base + n * (db.bleedHeight + 1)) * s
                local most, rows = 0, {}
                for _, key in ipairs(CUI.CooldownBuffKeys()) do
                    local m = CUI.movers[key]
                    local box = m and m.mover -- the box never moves, so this can't chase itself
                    local ml, mb, mw = nil, nil, nil
                    if box then ml, mb, mw = box:GetRect() end
                    if ml and ml < l + w and ml + mw > l and mb > top - 6 and mb < top + 160 then
                        rows[#rows + 1] = key
                        most = max(most, stack + 1 - mb)
                    end
                end
                for _, key in ipairs(rows) do want[key] = floor(most + 0.5) end
            end)
        end
        for key in pairs(lifted) do if not want[key] then lifted[key] = nil; CUI:LiftMovable(key, 0) end end
        for key, up in pairs(want) do
            if up > 0 then lifted[key] = true; CUI:LiftMovable(key, up) end
        end
    end

    -- your debuffs on the target that get a bar, in the order they went on
    local function Collect()
        local out = {}
        local _, token = UnitPowerType("player")
        if db.bleeds == "off" or (token ~= "ENERGY" and token ~= "RAGE") then return out end
        if not (CysUICompat.Flag(UnitExists("target")) and CysUICompat.Flag(UnitCanAttack("player", "target"))) then return out end
        local now = GetTime()
        for _, e in ipairs(CysUICompat.AuraIcons("target", "HARMFUL|PLAYER", 16) or {}) do
            if e.name then
                tag[e.id] = NOT_BLEEDS[e.name] and "no" or e.name
            elseif not tag[e.id] and not seen[e.id] and lastCast and now - lastCastAt < 0.6 then
                -- just went on, right after your cast (Pounce itself is a stun, but it leaves a bleed)
                tag[e.id] = NOT_BLEEDS[lastCast] and lastCast ~= "Pounce" and "no" or lastCast
                lastCast = nil
            end
            seen[e.id] = seen[e.id] or now
            if tag[e.id] ~= "no" and #out < MAX_BLEEDS then out[#out + 1] = e end
        end
        return out
    end

    local SAMPLE = { { name = "Rip", left = 0.7 }, { name = "Rake", left = 0.35 } }
    function UpdateBleeds()
        local sample = CUI.layoutMode and db.bleeds ~= "off"
        local list = sample and SAMPLE or Collect()
        local n, H = #list, db.bleedHeight
        local base = Base()
        bleeds:ClearAllPoints()
        if db.bleeds == "under" then
            local down = 1 + ((combo and combo:IsShown() and db.combo == "under") and db.comboHeight + 1 or 0)
            bleeds:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 0, -down)
            bleeds:SetPoint("TOPRIGHT", holder, "BOTTOMRIGHT", 0, -down)
        else
            bleeds:SetPoint("BOTTOMLEFT", holder, "TOPLEFT", 0, base)
            bleeds:SetPoint("BOTTOMRIGHT", holder, "TOPRIGHT", 0, base)
        end
        bleeds:SetHeight(max(1, n * (H + 1)))
        for i, e in ipairs(list) do
            local r = Row(i)
            r:ClearAllPoints()
            local side = db.bleeds == "under" and "TOP" or "BOTTOM"
            local y = (i - 1) * (H + 1) * (side == "TOP" and -1 or 1)
            r:SetPoint(side .. "LEFT", bleeds, side .. "LEFT", 0, y)
            r:SetPoint(side .. "RIGHT", bleeds, side .. "RIGHT", 0, y)
            r:SetHeight(H)
            r.icon:SetWidth(H)
            local size = CysUICompat.FontSize(max(8, H - 3))
            for _, fs in ipairs({ r.name, r.time, r.count }) do fs:SetFont(CysUICompat.Font(), size, "OUTLINE") end
            if sample then
                r.dur = nil
                r.icon:SetTexture(GetSpellTexture and GetSpellTexture(i == 1 and 1079 or 1822) or 132152)
                r.bar:SetMinMaxValues(0, 1)
                r.bar:SetValue(e.left)
                r.name:SetText(e.name)
                r.time:SetText("")
                r.count:SetText("")
            else
                r.dur = e.dur
                pcall(r.icon.SetTexture, r.icon, e.icon)
                -- the name straight from the game, or the spell it came from
                if not (CysUICompat.Present(e.label) and pcall(r.name.SetText, r.name, e.label)) then r.name:SetText(tag[e.id] or "") end
                if not (CysUICompat.Present(e.count) and pcall(r.count.SetText, r.count, e.count)) then r.count:SetText("") end
                CysUICompat.RunLockedCastBar(r.bar, "channel", e.dur) -- drains
                CysUICompat.LockedCastTime(r.time, e.dur)
            end
            r:Show()
        end
        for i = n + 1, #bleeds.rows do bleeds.rows[i].dur = nil; bleeds.rows[i]:Hide() end
        bleeds.count = n
        LiftBuffs(n, base)
    end

    local wait = 0
    bleeds:SetScript("OnUpdate", function(_, e)
        wait = wait + e
        if wait < 0.1 or bleeds.count == 0 then return end
        wait = 0
        for _, r in ipairs(bleeds.rows) do if r.dur then CysUICompat.LockedCastTime(r.time, r.dur) end end
    end)

    local be = CreateFrame("Frame")
    pcall(be.RegisterUnitEvent, be, "UNIT_AURA", "target")
    pcall(be.RegisterUnitEvent, be, "UNIT_SPELLCAST_SUCCEEDED", "player")
    be:RegisterEvent("PLAYER_REGEN_ENABLED")
    be:SetScript("OnEvent", function(_, event, _, _, spell)
        if event == "UNIT_SPELLCAST_SUCCEEDED" then
            if Secret(spell) or type(spell) ~= "number" then return end
            local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spell)
            if not name or Secret(name) then return end
            -- the debuff may have shown a moment before this event
            local now = GetTime()
            for id, at in pairs(seen) do
                if not tag[id] and now - at < 0.3 then
                    tag[id] = NOT_BLEEDS[name] and name ~= "Pounce" and "no" or name
                    UpdateBleeds()
                    return
                end
            end
            lastCast, lastCastAt = name, now
            return
        elseif event == "PLAYER_REGEN_ENABLED" then
            wipe(tag)
            wipe(seen)
        end
        UpdateBleeds()
    end)
    function bleeds.NewTarget() -- what is already on it did not come from the cast you just made
        lastCast = nil
        UpdateBleeds()
        for id in pairs(seen) do seen[id] = 0 end
    end
end

-- width: your own number, or the main cooldown bar's when that bar is on and Match is ticked
local function WantedWidth()
    local main = db.match and _G.CysCooldownBar_main
    if main and main:IsShown() then
        local w = main:GetWidth()
        if type(w) == "number" and w > 20 then
            return w * (main:GetEffectiveScale() or 1) / (holder:GetEffectiveScale() or 1)
        end
    end
    return db.width
end
local lastW, lastH
local function ApplySize()
    local w, h = WantedWidth(), db.height
    if w == lastW and h == lastH then return end
    lastW, lastH = w, h
    holder:SetSize(w, h)
    PlaceCombo(w)
    CUI:ApplyLayout(MOVER) -- the Layout mode box follows
end

local function Update()
    local ptype, token = UnitPowerType("player")
    local c = (PowerBarColor and token and PowerBarColor[token]) or (PowerBarColor and PowerBarColor[ptype])
    if c and c.r then
        bar:SetStatusBarColor(c.r, c.g, c.b)
    else
        local d = FALLBACK[token or ""] or { 0.6, 0.6, 0.6 }
        bar:SetStatusBarColor(d[1], d[2], d[3])
    end
    -- straight from the game into the bar: locked or not, the bar can show it
    pcall(bar.SetMinMaxValues, bar, 0, UnitPowerMax("player"))
    pcall(bar.SetValue, bar, UnitPower("player"))
    local cur, mx = UnitPower("player"), UnitPowerMax("player")
    local mode = db.text
    if token == "RAGE" and mode == "percent" then mode = "current" end -- rage tops out at 100: the number alone, no "%"
    if mode == "off" then
        text:SetText("")
    elseif mode == "percent" and not Secret(cur) and not Secret(mx) and type(mx) == "number" and mx > 0 then
        text:SetFormattedText("%d%%", cur / mx * 100 + 0.5) -- plain (unlocked) numbers: our own math is fine
    else
        CysUICompat.LockedUnitText(text, "player", "power", mode == "max" and "max" or mode)
    end
    if db.label then
        label:SetText(string.upper(NAMES[token or ""] or (token and _G[token]) or ""))
    else
        label:SetText("")
    end
end

local function UpdateShown()
    local show = true
    if db.show == "combat" then show = InCombatLockdown() and true or false end
    if CUI.layoutMode then show = true end
    holder:SetAlpha(show and 1 or 0) -- faded, not hidden, so its Layout mode box keeps working
end

local function Refresh()
    ApplyFont()
    ApplySize()
    PlaceCombo()
    Update()
    UpdateCombo()
    UpdateShown()
    if bleeds then UpdateBleeds() end
    -- the player frame hides its own power bar while this one is always shown (Unit Frames > Player power bar)
    local UF = CUI.UnitFrames
    if UF and UF.ApplyPlayerPower then pcall(UF.ApplyPlayerPower) end
end
CUI.ResourceRefresh = Refresh
if type(CUI.SetLayoutMode) == "function" then 
    hooksecurefunc(CUI, "SetLayoutMode", function() -- always visible while placing it
        UpdateShown()
        PlaceCombo() -- the bar or the swing timer may have moved
        UpdateCombo()
        if bleeds then UpdateBleeds() end
    end)
end

local ev = CreateFrame("Frame")
pcall(ev.RegisterUnitEvent, ev, "UNIT_POWER_FREQUENT", "player")
pcall(ev.RegisterUnitEvent, ev, "UNIT_POWER_UPDATE", "player")
pcall(ev.RegisterUnitEvent, ev, "UNIT_MAXPOWER", "player")
pcall(ev.RegisterUnitEvent, ev, "UNIT_DISPLAYPOWER", "player")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
pcall(ev.RegisterEvent, ev, "UPDATE_SHAPESHIFT_FORM")
if combo then
    -- the points belong to the target, so they follow target changes too
    for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "COMBO_TARGET_CHANGED" }) do pcall(ev.RegisterEvent, ev, e) end
    pcall(ev.RegisterUnitEvent, ev, "UNIT_FACTION", "target")
end
ev:SetScript("OnEvent", function(_, event)
    UpdateCombo()
    if bleeds then
        if event == "PLAYER_TARGET_CHANGED" then bleeds.NewTarget()
        elseif event == "UPDATE_SHAPESHIFT_FORM" or event == "UNIT_DISPLAYPOWER" then UpdateBleeds() end
    end
    if event == "PLAYER_TARGET_CHANGED" or event == "COMBO_TARGET_CHANGED" or event == "UNIT_FACTION" then return end
    if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
        UpdateShown()
        if bleeds then UpdateBleeds() end
    elseif event == "PLAYER_ENTERING_WORLD" then
        Refresh()
        C_Timer.After(1, Refresh) -- once more after the cooldown bars have built themselves
        return
    end
    Update()
end)

-- follow the main cooldown bar's width as it changes (it is our own frame, so a plain size hook is fine)
local hookedMain
local function HookMain()
    local main = _G.CysCooldownBar_main
    if hookedMain or not main then return end
    hookedMain = true
    main:HookScript("OnSizeChanged", function() C_Timer.After(0, ApplySize) end)
    ApplySize()
end
C_Timer.After(2, HookMain)
C_Timer.After(6, HookMain)
if combo then
    C_Timer.After(2, function()
        local swing = _G.CysSwingBar
        if swing then swing:HookScript("OnSizeChanged", function() C_Timer.After(0, function() PlaceCombo() end) end) end
        PlaceCombo()
    end)
end

Refresh()

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Resource Bar", function(page)
    local width = 480
    W.Header(page, "Resource Bar", width):SetPoint("TOPLEFT", 0, -4)
    local y = -34
    local intro = W.Text(page, 12, T.text)
    intro:SetPoint("TOPLEFT", 4, y)
    intro:SetWidth(width - 8)
    intro:SetJustifyH("LEFT")
    intro:SetText("Your rage, energy or mana as its own bar. Move it in Layout mode (Resource Bar).")
    y = y - 30

    local function Check(text, key)
        W.Checkbox(page, text, function() return db[key] end, function(on) db[key] = on; Refresh() end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    local function Step(text, key, lo, hi, step, suffix)
        W.Stepper(page, text, function() return db[key] end, function(v) db[key] = v; Refresh() end, lo, hi, step, suffix)
            :SetPoint("TOPLEFT", 4, y)
        y = y - 28
    end
    Check("Match the width of Cys's main cooldown bar", "match")
    Step("Width", "width", 60, 800, 10, " px")
    Step("Height", "height", 6, 60, 1, " px")
    y = y - 6

    local lab = W.Text(page, 12, T.accent)
    lab:SetPoint("TOPLEFT", 4, y - 4)
    lab:SetText("Text")
    W.Dropdown(page, 230, { { "current", "current" }, { "max", "current / max" }, { "percent", "percent" }, { "off", "off" } },
        function() return db.text end, function(v) db.text = v; Refresh() end):SetPoint("TOPLEFT", 120, y)
    y = y - 30
    Step("Text size", "fontSize", 8, 24, 1)
    Check("Show the resource name on the left (RAGE, MANA...)", "label")
    y = y - 6

    local lab2 = W.Text(page, 12, T.accent)
    lab2:SetPoint("TOPLEFT", 4, y - 4)
    lab2:SetText("Show")
    W.Dropdown(page, 230, { { "always", "always" }, { "combat", "only in combat" } },
        function() return db.show end, function(v) db.show = v; Refresh() end):SetPoint("TOPLEFT", 120, y)
    y = y - 36

    W.Header(page, "Combo points (Rogue, Druid in Cat Form)", width):SetPoint("TOPLEFT", 0, y)
    y = y - 32
    local lab3 = W.Text(page, 12, T.accent)
    lab3:SetPoint("TOPLEFT", 4, y - 4)
    lab3:SetText("Show them")
    W.Dropdown(page, 230, { { "above", "above this bar" }, { "under", "under this bar" },
        { "target", "small, above the target frame" }, { "off", "off" } },
        function() return db.combo end, function(v)
            db.combo = v
            Refresh()
            local UF = CUI.UnitFrames
            if UF and UF.RefreshCombo then pcall(UF.RefreshCombo) end
        end):SetPoint("TOPLEFT", 120, y)
    y = y - 30
    local lab4 = W.Text(page, 12, T.accent)
    lab4:SetPoint("TOPLEFT", 4, y - 4)
    lab4:SetText("When")
    W.Dropdown(page, 230, { { "always", "always in Cat Form / as a Rogue" }, { "target", "only with an enemy targeted" } },
        function() return db.comboWhen end, function(v) db.comboWhen = v; Refresh() end):SetPoint("TOPLEFT", 120, y)
    y = y - 30
    Step("Block height", "comboHeight", 5, 24, 1, " px")
    y = y - 8

    if bleeds then
        W.Header(page, "Bleed timers (Cat and Bear Form)", width):SetPoint("TOPLEFT", 0, y)
        y = y - 32
        local lab5 = W.Text(page, 12, T.accent)
        lab5:SetPoint("TOPLEFT", 4, y - 4)
        lab5:SetText("Show them")
        W.Dropdown(page, 230, { { "above", "above this bar" }, { "under", "under this bar" }, { "off", "off" } },
            function() return db.bleeds end, function(v) db.bleeds = v; Refresh() end):SetPoint("TOPLEFT", 120, y)
        y = y - 30
        Step("Bar height", "bleedHeight", 10, 24, 1, " px")
        Check("Move my buff icons up while bleeds are showing", "bleedLift")
        y = y - 8
    end

    W.Notes(page, 4, y, width, "", {
        { "Width", "your own Width is used when Match is off, or when Cys's own cooldown bars are not switched on." },
        { "Every class", "the bar shows what your character is spending right now and changes color with it - a Druid's bar follows the form." },
        { "Combo points", "five blocks as wide as the bar: red as you build, all green at five. The game keeps your points on the enemy, so the blocks are empty without a target. They stay clear of a swing timer on top of the bar." },
        { "Bleed timers", "Druids only: a slim bar for each of your bleeds on the target. A row of buff icons from Cys's cooldown bars that sits on this bar moves up to make room, and back down when the bleeds are gone." },
        { "Layout mode", "drag Resource Bar; the size setting on its box there scales the whole bar." },
    })
    page.contentHeight = -y + 110
end, function() end)

    end,
})
