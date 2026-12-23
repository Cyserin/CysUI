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
-- Druids also get a slim timer bar per bleed of theirs on the target. They stack on the bar (over the combo points),
-- and a row of buff icons sitting there moves up by just what they need, and down again.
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
-- Bleeds (Druid): one slim timer bar per bleed of yours on the target
--
-- Addons can't read debuffs in a fight, not even how many there are, so the game does all of it: one aura container
-- with one group per bleed (its spell IDs, your own casts only). The game fills the bars, stacks them and drops them,
-- and the container is always as tall as what it shows. A row of buff icons that sits on this bar hangs on the
-- container's top edge, so the same thing pushes it up and lets it down again.
--------------------------------------------------------------------------------
local isDruid = playerClass == "DRUID"
local BLEEDS = { -- bottom to top; every rank
    { name = "Rip", color = { 0.70, 0.14, 0.14 }, ids = { 1079, 9492, 9493, 9752, 9894, 9896 } },
    { name = "Rake", color = { 0.80, 0.36, 0.12 }, ids = { 1822, 1823, 1824, 9904 } },
    { name = "Pounce", color = { 0.56, 0.18, 0.34 }, ids = { 9007, 9824, 9826 } },
    { name = "Lacerate", color = { 0.70, 0.14, 0.14 }, ids = { 1328617, 1328616, 414644, 1235826, 1235827 } },
}
local bleeds, UpdateBleeds
if isDruid then
    bleeds = CreateFrame("Frame", "CysBleedBars", holder)
    bleeds:SetSize(db.width, 1)
    local boxes, box = {}, nil -- a container per size and direction (the game never lets go of one), and the one in use
    local hung = {}            -- [inner frame of a buff row] = its holder, while it hangs on the bars

    -- everything in a bar is made here, once: after that it belongs to the game and may not be touched
    local function Build(width, H, d)
        return function(button)
            local ok, err = pcall(function()
                button:SetSize(width, H)
                pcall(button.EnableMouse, button, false)
                local icon = button:CreateTexture(nil, "ARTWORK")
                icon:SetPoint("TOPLEFT", 1, -1)
                icon:SetSize(H - 2, H - 2)
                icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                local bg = button:CreateTexture(nil, "BACKGROUND")
                bg:SetAllPoints()
                bg:SetColorTexture(T.bg[1], T.bg[2], T.bg[3], 0.92)
                local sb = CreateFrame("StatusBar", nil, button)
                sb:SetPoint("TOPLEFT", H, -1)
                sb:SetPoint("BOTTOMRIGHT", -1, 1)
                sb:SetStatusBarTexture(FLAT)
                sb:SetStatusBarColor(d.color[1], d.color[2], d.color[3])
                local over = CreateFrame("Frame", nil, button)
                over:SetAllPoints()
                over:SetFrameLevel(sb:GetFrameLevel() + 1)
                W.Border(over, 1, T.tint, "OVERLAY")
                local function Text()
                    local fs = over:CreateFontString(nil, "OVERLAY")
                    fs:SetFont(CysUICompat.Font(), CysUICompat.FontSize(max(8, H - 4)), "OUTLINE")
                    fs:SetTextColor(1, 1, 1)
                    return fs
                end
                local name, left, stacks = Text(), Text(), Text()
                name:SetPoint("LEFT", H + 4, 0)
                name:SetText(d.name)
                stacks:SetPoint("LEFT", name, "RIGHT", 5, 0)
                stacks:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
                left:SetPoint("RIGHT", -5, 0)
                local dir = Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime
                if not pcall(button.SetIcon, button, icon) then icon:Hide() end
                if not pcall(button.SetDurationBar, button, sb, { direction = dir }) then sb:Hide() end
                -- the time turns orange for the last 5 seconds
                local low = CysUICompat.LowTimeColor and CysUICompat.LowTimeColor()
                if not (low and pcall(button.SetDurationText, button, left, { textColor = low }))
                    and not pcall(button.SetDurationText, button, left, {}) then left:Hide() end
                if not pcall(button.SetApplicationCount, button, stacks, {}) then stacks:Hide() end
            end)
            if not ok then CysUICompat.errors[#CysUICompat.errors + 1] = "Bleed bar: " .. tostring(err) end
        end
    end

    local function MakeBox(width, H, down)
        local ok, c = pcall(CreateFrame, "AuraContainer", nil, bleeds, "CustomAuraContainerTemplate")
        if not ok or not c then
            CysUICompat.errors[#CysUICompat.errors + 1] = "Bleed bars: " .. tostring(c)
            return nil
        end
        local corner = down and "TOPLEFT" or "BOTTOMLEFT"
        c:SetPoint(corner, bleeds, corner, 0, 0)
        c:SetSize(1, 1)
        local dirs = AnchorUtil.FlowDirection
        pcall(c.SetFlowLayoutAnchorPoint, c, corner)
        pcall(c.SetFlowLayoutGrowthDirection, c, dirs.Right, down and dirs.Down or dirs.Up)
        pcall(c.SetFlowLayoutMaximumLineSize, c, width) -- one bar fills a line, so the next one goes on a new line
        for i, d in ipairs(BLEEDS) do
            local ids = {}
            for _, id in ipairs(d.ids) do ids[id] = true end
            local okG, err = pcall(c.AddAuraGroup, c, "bleed" .. i, "HARMFUL|PLAYER", {
                maxFrameCount = 1,
                initializeFrame = Build(width, H, d),
                candidateFilters = { includeSpellIDs = ids },
                layout = { elementWidth = width, elementHeight = H, elementSpacing = 1, lineSpacing = 1, groupSpacing = 1,
                           groupLineSpacing = 1, layoutIndex = i },
            })
            if not okG then CysUICompat.errors[#CysUICompat.errors + 1] = "Bleed bars " .. d.name .. ": " .. tostring(err) end
        end
        pcall(c.SetEnabled, c, true)
        pcall(c.SetUnit, c, "target")
        pcall(c.UpdateAllAuras, c)
        return c
    end

    -- how far the top of the bar is raised by what already sits on it (swing timer, combo points)
    local function Base()
        local up = 1 + SwingLift()
        if combo and combo:IsShown() and db.combo == "above" then up = up + db.comboHeight + 1 end
        return up
    end

    -- buff rows sitting on this bar hang on the top of the bleeds, where they are now while there are none (an empty
    -- container is 1 high)
    local function HangRows(base)
        local want = {}
        if box and db.bleeds == "above" and db.bleedLift and not CUI.layoutMode and CUI.CooldownBuffRows then
            pcall(function()
                local ui = UIParent:GetEffectiveScale()
                local s = holder:GetEffectiveScale() / ui
                local l, b, w, h = holder:GetRect()
                l, b, w, h = l * s, b * s, w * s, h * s
                for _, row in ipairs(CUI.CooldownBuffRows()) do
                    local rs = row.holder:GetEffectiveScale() / ui
                    local rl, rb, rw, rh = row.holder:GetRect() -- the holder itself never moves
                    if rl and not Secret(rl) then
                        rl, rb, rw, rh = rl * rs, rb * rs, rw * rs, rh * rs
                        if rl < l + w and rl + rw > l and rb > b + h - 6 and rb < b + h + 160 then
                            want[row.inner] = { row.holder, (rl - l) / rs, max((rb - (b + h + base * s)) / rs - 1, 1), rw / rs, rh / rs }
                        end
                    end
                end
            end)
        end
        for inner, back in pairs(hung) do
            if not want[inner] then
                hung[inner] = nil
                inner:ClearAllPoints()
                inner:SetAllPoints(back)
            end
        end
        for inner, p in pairs(want) do
            inner:ClearAllPoints()
            inner:SetSize(p[4], p[5])
            if pcall(inner.SetPoint, inner, "BOTTOMLEFT", box, "TOPLEFT", p[2], p[3]) then
                hung[inner] = p[1]
            else -- the game won't have it: the row stays where it is
                if not bleeds.told then
                    bleeds.told = true
                    CysUICompat.errors[#CysUICompat.errors + 1] = "Bleed bars: a buff row could not hang on them"
                end
                inner:ClearAllPoints()
                inner:SetAllPoints(p[1])
            end
        end
    end

    local samples = {} -- Layout mode has no target: two plain bars show the spot
    local function Samples(on, width, H, down)
        for i = 1, 2 do
            local f = samples[i]
            if on and not f then
                f = CreateFrame("Frame", nil, bleeds)
                f.bg = f:CreateTexture(nil, "BACKGROUND")
                f.bg:SetAllPoints()
                f.bg:SetColorTexture(BLEEDS[i].color[1], BLEEDS[i].color[2], BLEEDS[i].color[3], 0.9)
                W.Border(f, 1, T.tint, "OVERLAY")
                f.name = f:CreateFontString(nil, "OVERLAY")
                f.name:SetPoint("LEFT", 5, 0)
                samples[i] = f
            end
            if f then
                f:SetShown(on)
                if on then
                    f:ClearAllPoints()
                    f:SetSize(width, H)
                    local corner = down and "TOPLEFT" or "BOTTOMLEFT"
                    f:SetPoint(corner, bleeds, corner, 0, (i - 1) * (H + 1) * (down and -1 or 1))
                    f.name:SetFont(CysUICompat.Font(), CysUICompat.FontSize(max(8, H - 4)), "OUTLINE")
                    f.name:SetText(BLEEDS[i].name)
                end
            end
        end
    end

    function UpdateBleeds()
        local width = holder:GetWidth()
        if Secret(width) or type(width) ~= "number" or width < 40 then return end
        width = floor(width + 0.5)
        local H, down, on = db.bleedHeight, db.bleeds == "under", db.bleeds ~= "off"
        local base = Base()
        bleeds:ClearAllPoints()
        if down then
            bleeds:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 0, -(1 + ((combo and combo:IsShown() and db.combo == "under") and db.comboHeight + 1 or 0)))
        else
            bleeds:SetPoint("BOTTOMLEFT", holder, "TOPLEFT", 0, base)
        end
        bleeds:SetSize(width, 1)
        local use
        if on and CysUICompat.HasAuraContainers() then
            local sig = width .. ":" .. H .. (down and ":down" or ":up")
            if boxes[sig] == nil then boxes[sig] = MakeBox(width, H, down) or false end
            use = boxes[sig] or nil
        end
        if use ~= box then
            if box then pcall(box.SetEnabled, box, false); box:Hide() end
            if use then use:Show(); pcall(use.SetEnabled, use, true); pcall(use.UpdateAllAuras, use) end
            box = use
        end
        if box then box:SetAlpha(CUI.layoutMode and 0 or 1) end
        Samples(on and CUI.layoutMode and true or false, width, H, down)
        HangRows(base)
    end
    function bleeds.NewTarget() if box then pcall(box.UpdateAllAuras, box) end end

    -- the cooldown bars build and rebuild their rows: look again a moment later
    local queued
    function CUI.BleedRowsChanged()
        if queued then return end
        queued = true
        C_Timer.After(0, function() queued = nil; UpdateBleeds() end)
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
    if CUI.BleedRowsChanged then CUI.BleedRowsChanged() end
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
        W.Header(page, "Bleed timers (Druid)", width):SetPoint("TOPLEFT", 0, y)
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
        { "Bleed timers", "Druids only: a slim bar for each of your bleeds on the target. A Buffs bar of your own (Cooldown Manager page) that sits on this bar moves up to make room, and back down when the bleeds are gone." },
        { "Layout mode", "drag Resource Bar; the size setting on its box there scales the whole bar." },
    })
    page.contentHeight = -y + 110
end, function() end)

    end,
})
