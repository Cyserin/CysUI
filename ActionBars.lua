--------------------------------------------------------------------------------
-- Cys's UI - Action Bars
--
-- Keeps Blizzard's own action buttons (so paging, forms / stances, cooldowns, range
-- coloring, proc glows, drag and drop, macros and keybinds all keep working exactly as
-- the game does them) and takes over how they LOOK and WHERE they are. (The micro menu
-- and bag buttons belong to the Micro Menu / Info Bar / Bags addons, not this module.)
--
--   * every bar is a movable block (layout mode: /cui layout): Action Bars 1-8, Pet bar,
--     Stance bar
--   * buttons per row, button size and spacing per bar (1 row, 2 rows, a column...)
--   * flat dark buttons with a thin edge, short keybind text (S1, C2, A-F5, WU...),
--     optional hidden macro names, optional cooldown numbers
--   * optional "show only on mouseover" fade per bar (shown while you drag a spell too)
--   * Blizzard's gryphons and bar art hidden
--
-- Secure buttons can only be moved out of combat, so changes made during a fight wait
-- until it ends. Which bars exist is still the game's setting (Interface options >
-- Action Bars); a bar the game has switched off stays off.
--
-- If anything looks wrong: untick Action Bars under /cui > Modules and /reload.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min

local AB = {}
CUI.ActionBars = AB
AB.bars = {}
AB.pending = {}

--------------------------------------------------------------------------------
-- Settings (this module carries its own defaults)
--------------------------------------------------------------------------------
local function BarCfg(perRow, size, spacing)
    return { enabled = true, perRow = perRow, size = size, spacing = spacing or 4, fade = false }
end

local DEFAULTS = {
    keySize = 11, -- keybind text on the buttons
    art = true,            -- hide Blizzard's gryphons / bar art
    shortKeys = true,      -- S1 instead of s-1, WU instead of Mouse Wheel Up
    hideNames = true,      -- hide macro names on the buttons
    cooldownNumbers = true,
    rangeColor = true,     -- the icon turns red when the target is out of range
    manaColor = true,      -- the icon turns blue when you don't have the mana / rage / energy
    swingSweep = true,     -- your main hand swing as a sweep on Heroic Strike, Cleave, Maul, Raptor Strike
    showEmpty = true,      -- draw a dark slot behind every button, even empty ones
    goldBorders = true,    -- Cys gold edge on every slot (off = a quiet dark edge)
    thinBorders = true,    -- the slot edge is 1 pixel (off = the older 2 pixel edge)
    hideStatusBars = true, -- hide Blizzard's experience / reputation bars (Cys's XP bar replaces them)
    hideBagButtons = true, -- hide Blizzard's backpack / bag slot buttons (Cys's Bags has its own bag bar)
    bars = {
        main   = BarCfg(12, 36), bl = BarCfg(12, 36), br = BarCfg(12, 36),
        right  = BarCfg(1, 36),  right2 = BarCfg(1, 36),
        bar6   = BarCfg(12, 36), bar7 = BarCfg(12, 36), bar8 = BarCfg(12, 36),
        pet    = BarCfg(10, 30), stance = BarCfg(10, 30),
    },
}

local function MergeDefaults(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            MergeDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

local function EnsureDB()
    local firstRun = CysUIDB.actionbars == nil or CysUIDB.actionbars.bars == nil
    CysUIDB.actionbars = CysUIDB.actionbars or {}
    MergeDefaults(CysUIDB.actionbars, DEFAULTS)
    if firstRun then
        -- a fresh install starts like a fresh game: only the bars the game itself has switched on are shown
        local bars = CysUIDB.actionbars.bars
        local ok, bl, br, right, right2 = pcall(function() return GetActionBarToggles() end)
        if not ok then bl, br, right, right2 = false, false, false, false end
        bars.bl.enabled, bars.br.enabled = bl and true or false, br and true or false
        bars.right.enabled, bars.right2.enabled = right and true or false, right2 and true or false
        bars.bar6.enabled, bars.bar7.enabled, bars.bar8.enabled = false, false, false
    end
    return CysUIDB.actionbars
end

local function DB() return CysUIDB.actionbars end

--------------------------------------------------------------------------------
-- The bars: which Blizzard buttons, and where they start out
--------------------------------------------------------------------------------
local ORDER = { "main", "bl", "br", "right", "right2", "bar6", "bar7", "bar8", "pet", "stance" }
local DEFS = {
    main   = { label = "Action Bar 1", short = "Bar 1", prefix = "ActionButton", n = 12, skin = true,
               point = "BOTTOM", x = 0, y = 40 },
    bl     = { label = "Action Bar 2", short = "Bar 2", prefix = "MultiBarBottomLeftButton", blizz = "MultiBarBottomLeft", n = 12, skin = true,
               point = "BOTTOM", x = 0, y = 82 },
    br     = { label = "Action Bar 3", short = "Bar 3", prefix = "MultiBarBottomRightButton", blizz = "MultiBarBottomRight", n = 12, skin = true,
               point = "BOTTOM", x = 0, y = 124 },
    right  = { label = "Action Bar 4", short = "Bar 4", prefix = "MultiBarRightButton", blizz = "MultiBarRight", n = 12, skin = true,
               point = "RIGHT", x = -8, y = 0 },
    right2 = { label = "Action Bar 5", short = "Bar 5", prefix = "MultiBarLeftButton", blizz = "MultiBarLeft", n = 12, skin = true,
               point = "RIGHT", x = -52, y = 0 },
    bar6   = { label = "Action Bar 6", short = "Bar 6", prefix = "MultiBar5Button", blizz = "MultiBar5", n = 12, skin = true,
               point = "BOTTOM", x = 0, y = 208 },
    bar7   = { label = "Action Bar 7", short = "Bar 7", prefix = "MultiBar6Button", blizz = "MultiBar6", n = 12, skin = true,
               point = "BOTTOM", x = 0, y = 250 },
    bar8   = { label = "Action Bar 8", short = "Bar 8", prefix = "MultiBar7Button", blizz = "MultiBar7", n = 12, skin = true,
               point = "BOTTOM", x = 0, y = 292 },
    pet    = { label = "Pet Bar", short = "Pet", prefix = "PetActionButton", pet = true, n = 10, skin = true,
               point = "BOTTOM", x = 0, y = 166 },
    stance = { label = "Stance Bar", short = "Stance", prefix = "ShapeshiftButton", alt = "StanceButton", n = 10,
               skin = true, point = "BOTTOM", x = -330, y = 166 },
}

local function ButtonsFor(def)
    local list = {}
    if def.names then
        for _, name in ipairs(def.names) do
            if _G[name] then list[#list + 1] = _G[name] end
        end
    else
        for i = 1, def.n do
            local b = _G[def.prefix .. i] or (def.alt and _G[def.alt .. i])
            if b then list[#list + 1] = b end
        end
    end
    return list
end

--------------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------------
local hidden = CreateFrame("Frame")
hidden:Hide()

-- Park a Blizzard frame or texture where it can't be seen. The game (Edit Mode in particular) re-parents and
-- re-shows its bar pieces, so keep them parked: put them back if anything moves or shows them again.
local function Kill(obj)
    if not obj then return end
    if obj.UnregisterAllEvents then pcall(obj.UnregisterAllEvents, obj) end
    if obj.SetParent then obj:SetParent(hidden) end
    if obj.Hide then obj:Hide() end
    if not obj.cysKilled and hooksecurefunc and obj.SetParent and obj.Show then
        obj.cysKilled = true
        local function safe(self, fn)
            if InCombatLockdown() and self.IsProtected and self:IsProtected() then return end
            pcall(fn)
        end
        pcall(hooksecurefunc, obj, "SetParent", function(self, parent)
            if parent ~= hidden then safe(self, function() self:SetParent(hidden) end) end
        end)
        pcall(hooksecurefunc, obj, "Show", function(self) safe(self, function() self:Hide() end) end)
    end
end

-- A named piece of a Blizzard button ("Icon", "HotKey", "Count", "Name"...)
local function Part(button, suffix)
    local name = button:GetName()
    return (name and _G[name .. suffix]) or button[suffix] or button[suffix:lower()]
end

local function Guard(label, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        AB.problems = (AB.problems or 0) + 1
        if AB.problems <= 3 then CUI:Print("|cFFFF9F43Action Bars: " .. label .. " skipped (" .. tostring(err) .. ")|r") end
    end
    return ok
end

--------------------------------------------------------------------------------
-- Keybind text
--------------------------------------------------------------------------------
local KEY_NAMES = {
    ["Mouse Wheel Up"] = "WU", ["Mouse Wheel Down"] = "WD", ["Middle Mouse"] = "M3", ["Mouse Button "] = "M",
    ["Num Pad "] = "N", ["Page Up"] = "PU", ["Page Down"] = "PD", ["Spacebar"] = "Sp", ["Insert"] = "Ins",
    ["Delete"] = "Del", ["Home"] = "Hm", ["End"] = "En",
}

local function Shorten(text)
    for long, short in pairs(KEY_NAMES) do text = text:gsub(long, short) end
    text = text:gsub("s%-", "S"):gsub("c%-", "C"):gsub("a%-", "A")
    text = text:gsub("SHIFT%-", "S"):gsub("CTRL%-", "C"):gsub("ALT%-", "A")
    return text
end

local function UpdateKeyText(button)
    local hk = Part(button, "HotKey")
    if not hk then return end
    local text = hk:GetText()
    if text and text ~= "" and text ~= RANGE_INDICATOR then hk:SetText(Shorten(text)) end
end

--------------------------------------------------------------------------------
-- Button look
--------------------------------------------------------------------------------
-- The slot edge color: gold pulse for the attack flash, green for an equipped item (trinkets etc.; Blizzard's own
-- green border is a fixed-size picture that sits off the button), else the normal edge.
local EQUIPPED = { 0.25, 0.85, 0.25 }
local function EdgeColor(b)
    if b and b.cysFlashOn then return T.accent end
    if b and b.cysEquipped then return EQUIPPED end
    return DB().goldBorders and T.tint or T.line
end
local function PaintEdge(b)
    local s = b and b.cysSlot
    if s and s.edges then W.SetBorder(s.edges, EdgeColor(b)) end
end
-- Pressed / checked / hover squares stretched over the button (Blizzard's art is a fixed 46x45 at the top-left)
local function FlatStates(b)
    local pushed = b.GetPushedTexture and b:GetPushedTexture()
    if pushed then pushed:SetColorTexture(1, 1, 1, 0.25); pushed:ClearAllPoints(); pushed:SetAllPoints(b) end
    local checked = b.GetCheckedTexture and b:GetCheckedTexture()
    if checked then checked:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 0.3); checked:ClearAllPoints(); checked:SetAllPoints(b) end
    local highlight = b.GetHighlightTexture and b:GetHighlightTexture()
    if highlight then highlight:SetColorTexture(1, 1, 1, 0.18); highlight:ClearAllPoints(); highlight:SetAllPoints(b) end
end
-- Keybind text: white with a black outline and shadow, so it reads on any icon. The game colors it grey, or red when
-- the target is out of range: the red stays, the grey becomes white.
local keyTexts = {}
local function SizeKey(hk)
    local size = DB().keySize or 11
    hk:SetFont(CysUICompat.Font(), CysUICompat.FontSize(size), "OUTLINE")
    hk:SetHeight(size + 4) -- the game's own box is 10 high, too low for bigger letters
end
local function SkinKey(b, hk)
    SizeKey(hk)
    hk:SetJustifyV("TOP")
    hk:SetAlpha(1)
    hk:SetShadowColor(0, 0, 0, 1)
    hk:SetShadowOffset(1, -1)
    hk:ClearAllPoints()
    hk:SetPoint("TOPRIGHT", b, "TOPRIGHT", -1, -2)
    hk:SetVertexColor(1, 1, 1)
    local own = false
    hooksecurefunc(hk, "SetVertexColor", function(self, r, g)
        if own or (CysUICompat.Secret and (CysUICompat.Secret(r) or CysUICompat.Secret(g))) then return end
        if type(r) == "number" and type(g) == "number" and r > g + 0.3 then return end
        own = true
        self:SetVertexColor(1, 1, 1)
        own = false
    end)
    keyTexts[#keyTexts + 1] = hk
end
local function SkinButton(b)
    if b.cysSkinned then return end
    b.cysSkinned = true

    local normal = b.GetNormalTexture and b:GetNormalTexture()
    if normal then normal:SetAlpha(0) end

    local icon = Part(b, "Icon")
    if icon then
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
        icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    end

    local hk = Part(b, "HotKey")
    if hk then
        SkinKey(b, hk)
    end
    local count = Part(b, "Count")
    if count then
        count:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "OUTLINE")
        count:ClearAllPoints()
        count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 2)
    end

    -- Blizzard's red "attack" flash (auto-attack and /startattack macros) becomes a gold pulse on the slot's edge
    local flash = Part(b, "Flash")
    if flash and hooksecurefunc then
        flash:SetAlpha(0)
        hooksecurefunc(flash, "Show", function() b.cysFlashOn = true; PaintEdge(b) end)
        hooksecurefunc(flash, "Hide", function() b.cysFlashOn = false; PaintEdge(b) end)
    end
    -- Blizzard's green "equipped item" border becomes a green slot edge
    local border = Part(b, "Border")
    if border and hooksecurefunc then
        border:SetAlpha(0)
        hooksecurefunc(border, "Show", function(self) self:SetAlpha(0); b.cysEquipped = true; PaintEdge(b) end)
        hooksecurefunc(border, "Hide", function() b.cysEquipped = false; PaintEdge(b) end)
        -- Blizzard tints it green with SetVertexColor(0, 1, 0, 0.35), and that alpha overrides ours: fade it again
        hooksecurefunc(border, "SetVertexColor", function(self) self:SetAlpha(0) end)
        b.cysEquipped = border:IsShown() and true or false
    end
    -- Newer button art (WoW Forever): the cast fill, target reticle, interrupt and cooldown-done flashes are
    -- drawn at a fixed 45 px, so they show as a small yellow box on our buttons. Faded out (alpha only).
    for _, key in ipairs({ "SpellCastAnimFrame", "TargetReticleAnimFrame", "InterruptDisplay", "CooldownFlash" }) do
        local fx = b[key]
        if fx and fx.SetAlpha then fx:SetAlpha(0) end
    end
    -- same fixed-size pictures for "new action" and the spellbook highlight: stretch them over the button
    for _, key in ipairs({ "NewActionTexture", "SpellHighlightTexture" }) do
        local tex = b[key]
        if tex and tex.ClearAllPoints then tex:ClearAllPoints(); tex:SetAllPoints(b) end
    end

    -- Newer button art (WoW Forever) pins these to the top-left at a fixed 46x45, so on smaller buttons the
    -- pressed square spills out past the edge. Stretch them over the button instead.
    FlatStates(b)
    -- Blizzard puts its pressed picture back (46x45 at the top-left) whenever the bar's art is refreshed
    if b.UpdateButtonArt and hooksecurefunc then hooksecurefunc(b, "UpdateButtonArt", function() FlatStates(b) end) end

    -- Newer button art: the stone slot behind empty buttons and the rounded icon
    -- mask. Cys's UI draws its own flat slot and square icons.
    if b.SlotArt then b.SlotArt:SetAlpha(0) end
    if b.SlotBackground then b.SlotBackground:SetAlpha(0) end
    if b.IconMask and icon and icon.RemoveMaskTexture then pcall(icon.RemoveMaskTexture, icon, b.IconMask) end
    if b.cooldown and icon then
        b.cooldown:ClearAllPoints()
        b.cooldown:SetAllPoints(icon)
        -- WoW Forever's cooldown numbers use one big font made for 45 px buttons: size them to the button
        -- (hooks only; the font string is the cooldown's own)
        local cd = b.cooldown
        local lastSize
        local function SizeCountdown()
            local fs = cd.GetCountdownFontString and cd:GetCountdownFontString()
            if not fs then return end
            local ok, w = pcall(function() local v = b:GetWidth(); return v + 0 end)
            if not ok or type(w) ~= "number" or w <= 0 then w = 36 end
            local size = math.max(8, math.min(16, math.floor(w * 0.36 + 0.5)))
            if lastSize ~= size then
                lastSize = size
                fs:SetFont(CysUICompat.Font(), CysUICompat.FontSize(size), "OUTLINE")
            end
        end
        SizeCountdown()
        b:HookScript("OnSizeChanged", SizeCountdown)
    end

    if DB().hideNames then
        local name = Part(b, "Name")
        if name then name:Hide() end
    end
    if DB().shortKeys then UpdateKeyText(b) end
    -- a changed keybind: the game writes the key anew in its own size and spot
    for _, m in ipairs({ "UpdateHotkeys", "SetHotkeys" }) do
        if hk and type(b[m]) == "function" then
            hooksecurefunc(b, m, function()
                SizeKey(hk)
                hk:ClearAllPoints()
                hk:SetPoint("TOPRIGHT", b, "TOPRIGHT", -1, -2)
                if DB().shortKeys then UpdateKeyText(b) end
            end)
        end
    end
end

--------------------------------------------------------------------------------
-- Laying a bar out
--------------------------------------------------------------------------------
-- Blizzard's buttons live inside frames that can have their own scale; give each button the
-- scale that makes it the same size as everything else on screen.
local function NormalScale(b)
    local parent = b:GetParent()
    local parentScale = parent and parent:GetEffectiveScale() or 1
    if not parentScale or parentScale <= 0 then return 1 end
    return UIParent:GetEffectiveScale() / parentScale
end

-- Re-apply every slot edge whenever the Border color setting changes, so Gold (and every other choice) always lands on the bars
W.OnBorderStyle(function()
    for _, bar in pairs(AB.bars) do
        for _, slot in ipairs(bar.slots or {}) do
            local b = slot.cysButton
            if b and b.cysSlot == slot then PaintEdge(b) else W.SetBorder(slot.edges, DB().goldBorders and T.tint or T.line) end
        end
    end
end)

function AB:LayoutBar(key)
    local bar = self.bars[key]
    if not bar then return end
    if InCombatLockdown() then
        self.pending[key] = true
        return
    end
    local def, cfg = bar.def, DB().bars[key]
    if not cfg.enabled then return end
    local list = ButtonsFor(def)
    local n = #list
    if def.alt then
        -- stance bar: only as many buttons as you have stances / forms (none for most classes)
        n = min(n, GetNumShapeshiftForms and GetNumShapeshiftForms() or n)
        if n == 0 then
            bar.container:SetSize(cfg.size, cfg.size) -- keep a small box to grab in layout mode
            bar.container:Hide()
            for _, s in ipairs(bar.slots) do s:Hide() end
            CUI:ApplyLayout("bar_" .. key)
            return
        end
        bar.container:Show()
    elseif def.pet then
        -- pet bar: only while you have a pet
        if UnitExists and not UnitExists("pet") then
            bar.container:SetSize(cfg.size, cfg.size) -- keep a small box to grab in layout mode
            bar.container:Hide()
            for _, s in ipairs(bar.slots) do s:Hide() end
            CUI:ApplyLayout("bar_" .. key)
            return
        end
        bar.container:Show()
    end
    if n == 0 then return end

    local perRow = max(1, min(cfg.perRow, n))
    local rows = ceil(n / perRow)
    local w, h, gap
    if def.keepSize then
        w, h = list[1]:GetWidth(), list[1]:GetHeight() -- micro / bag buttons keep their own shape
        gap = cfg.spacing
    else
        w, h, gap = cfg.size, cfg.size, cfg.spacing
    end
    bar.container:SetSize(perRow * w + (perRow - 1) * gap, rows * h + (rows - 1) * gap)

        for i = 1, n do
        local b = list[i]
        local col, row = (i - 1) % perRow, floor((i - 1) / perRow)
        b:ClearAllPoints()
        b:SetScale(NormalScale(b))
        if not def.keepSize then b:SetSize(w, h) end
        b:SetPoint("TOPLEFT", bar.container, "TOPLEFT", col * (w + gap), -row * (h + gap))
        if def.skin then Guard(key .. " button", SkinButton, b) end
        -- WoW Forever: SetAttribute / ShowGrid from addon code taints the button (its cooldowns then break), so
        -- Edit Mode's "Always show buttons" setting shows the game's empty slots; our dark slot sits behind them.

        -- a dark slot behind the button, owned by us, so empty slots stay visible
        local slot = bar.slots[i]
        if not slot then
            slot = CreateFrame("Frame", nil, bar.container)
            slot:SetFrameStrata("BACKGROUND")
            W.Texture(slot, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.85 }):SetAllPoints()
            -- the edge sits one pixel outside the slot (1 pixel thick, or 2 with Thin slot borders off)
            local host = CreateFrame("Frame", nil, slot)
            host:SetPoint("TOPLEFT", slot, "TOPLEFT", -1, 1)
            host:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", 1, -1)
            slot.edges = W.Border(host, 2, DB().goldBorders and T.tint or T.line, "BORDER")
            bar.slots[i] = slot
        end
        b.cysSlot = slot
        slot.cysButton = b
        slot:ClearAllPoints()
        slot:SetSize(w, h)
        slot:SetPoint("TOPLEFT", bar.container, "TOPLEFT", col * (w + gap), -row * (h + gap))
        W.SetBorder(slot.edges, EdgeColor(b))
        local px = DB().thinBorders and 1 or 2
        local e = slot.edges
        e[1]:SetHeight(px); e[2]:SetHeight(px); e[3]:SetWidth(px); e[4]:SetWidth(px)
        slot:SetShown(def.skin and DB().showEmpty)
    end
    for i = n + 1, #bar.slots do bar.slots[i]:Hide() end
    bar.buttons = list
    CUI:ApplyLayout("bar_" .. key) -- resize the layout-mode box to match
    self:SetupFade(key)
end

--------------------------------------------------------------------------------
-- Mouseover fade
--------------------------------------------------------------------------------
local function SetBarAlpha(bar, alpha)
    bar.alpha = alpha
    for _, b in ipairs(bar.buttons or {}) do b:SetAlpha(alpha) end
    for _, s in ipairs(bar.slots or {}) do s:SetAlpha(alpha) end
end

local function MouseIsOverBar(bar)
    local c = bar.container
    if c.IsMouseOver then return c:IsMouseOver() end
    return MouseIsOver and MouseIsOver(c) or false
end

local function FadeTick(bar)
    -- stay visible while the mouse is on the bar, or while you're carrying a spell / item / macro
    local show = MouseIsOverBar(bar) or (GetCursorInfo and GetCursorInfo() ~= nil) or CUI.KeybindMode.active
    local target = show and 1 or 0
    local current = bar.alpha or 1
    if math.abs(target - current) < 0.05 then current = target else current = current + (target - current) * 0.5 end
    if current ~= bar.alpha then SetBarAlpha(bar, current) end
end

function AB:SetupFade(key)
    local bar = self.bars[key]
    if not bar then return end
    if DB().bars[key].fade then
        bar.acc = 0
        bar.container:SetScript("OnUpdate", function(_, elapsed)
            bar.acc = bar.acc + elapsed
            if bar.acc < 0.05 then return end
            bar.acc = 0
            FadeTick(bar)
        end)
    else
        bar.container:SetScript("OnUpdate", nil)
        SetBarAlpha(bar, 1)
    end
end

--------------------------------------------------------------------------------
-- Global switches
--------------------------------------------------------------------------------
-- Blizzard's Edit Mode draws a blue selection box over each of its bars and keeps the bars' own frames
-- around at their old spots. CysUI's layout mode replaces all of it, so these are switched off: no selection
-- boxes, and the old bar frames no longer take mouse clicks away from the real buttons.
local EDIT_FRAMES = { "MainActionBar", "MainMenuBar", "MultiBarBottomLeft", "MultiBarBottomRight", "MultiBarLeft", "MultiBarRight",
                      "MultiBar5", "MultiBar6", "MultiBar7", "StanceBar", "PetActionBar", "PossessActionBar",
                      "MainMenuBarArtFrame", "OverrideActionBar", "ExtraAbilityContainer", "MicroMenu",
                      "MicroMenuContainer", "BagsBar", "StatusTrackingBarManager", "MainStatusTrackingBarContainer",
                      "SecondaryStatusTrackingBarContainer", "MultiCastActionBarFrame" }
-- WoW Forever: replacing Blizzard's own functions (like f.HighlightSystem) taints Edit Mode, and then
-- opening it breaks party frames and blocks ClearTarget. So hooksecurefunc (the safe way) hides the
-- selection box right after Blizzard shows it, and nothing of Blizzard's is replaced.
local function QuietEditModeForever(f)
    -- the old bar holders stay where Blizzard put them; don't let them take clicks from the real buttons
    if not InCombatLockdown() and f.EnableMouse then pcall(f.EnableMouse, f, false) end
    if f.cysEditHooked then return end
    f.cysEditHooked = true
    local function HideSel(self)
        local sel = self.Selection
        if sel and sel.Hide then sel:Hide() end
    end
    for _, m in ipairs({ "HighlightSystem", "SelectSystem" }) do
        if type(f[m]) == "function" then pcall(hooksecurefunc, f, m, HideSel) end
    end
    HideSel(f)
end

function AB:NeutralizeEditMode()
    for _, name in ipairs(EDIT_FRAMES) do
        local f = _G[name]
        if f then QuietEditModeForever(f) end
    end
end

local STATUS_BARS = { "MainMenuExpBar", "ReputationWatchBar", "MainMenuBarMaxLevelBar", "ExhaustionTick",
                      "StatusTrackingBarManager" }

function AB:HideStatusBars()
    for _, name in ipairs(STATUS_BARS) do
        if name == "StatusTrackingBarManager" then
            -- holds two Edit Mode pieces: hidden by the game's own state driver, never by our code (see Compat)
            local m = _G[name]
            if m then
                if m.UnregisterAllEvents then pcall(m.UnregisterAllEvents, m) end
                CysUICompat.HideEditModeFrame(m)
            end
        else
            Kill(_G[name])
        end
    end
end
local BAG_BUTTONS = { "MainMenuBarBackpackButton", "CharacterBag0Slot", "CharacterBag1Slot", "CharacterBag2Slot",
                      "CharacterBag3Slot", "KeyRingButton", "CharacterReagentBag0Slot", "BagBarExpandToggle" }

function AB:HideBagButtons()
    -- WoW Forever: the bag buttons live in BagsBar, an Edit Mode piece with its own frame art. Fade it all out
    -- and stop it taking clicks instead of moving Blizzard's buttons around.
    local bagsBar = _G.BagsBar
    if bagsBar then
        pcall(bagsBar.SetAlpha, bagsBar, 0)
        -- Every piece of it, however deep, and again whenever the game lays the bar out anew: a faded slot that
        -- still takes the mouse shows bag tooltips over whatever of ours is parked in that corner (seen on
        -- CharacterReagentBag0Slot under a damage meter window).
        local function Deafen(frame, depth)
            if frame.EnableMouse then pcall(frame.EnableMouse, frame, false) end
            if depth >= 4 or not frame.GetChildren then return end
            for _, c in ipairs({ frame:GetChildren() }) do Deafen(c, depth + 1) end
        end
        local function Quiet()
            if InCombatLockdown() then AB.bagsPending = true return end
            AB.bagsPending = nil
            Deafen(bagsBar, 0)
            for _, name in ipairs(BAG_BUTTONS) do
                local b = _G[name]
                if b then Deafen(b, 3) end
            end
        end
        Quiet()
        if not AB.bagsWatch then
            AB.bagsWatch = CreateFrame("Frame")
            AB.bagsWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
            AB.bagsWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
            AB.bagsWatch:SetScript("OnEvent", function(_, event)
                if event == "PLAYER_ENTERING_WORLD" then C_Timer.After(3, Quiet) elseif AB.bagsPending then Quiet() end
            end)
            if type(bagsBar.Layout) == "function" then
                hooksecurefunc(bagsBar, "Layout", function() C_Timer.After(0, Quiet) end)
            end
            C_Timer.After(3, Quiet)
        end
        return
    end
    for _, name in ipairs(BAG_BUTTONS) do Kill(_G[name]) end
end
local ART = { "MainMenuBarLeftEndCap", "MainMenuBarRightEndCap", "MainMenuBarTexture0", "MainMenuBarTexture1",
              "MainMenuBarTexture2", "MainMenuBarTexture3", "MainMenuBarPageNumber", "ActionBarUpButton",
              "ActionBarDownButton", "MainMenuBarPerformanceBarFrame", "ShapeshiftBarLeft", "ShapeshiftBarMiddle",
              "ShapeshiftBarRight", "StanceBarLeft", "StanceBarMiddle", "StanceBarRight", "SlidingActionBarTexture0",
              "SlidingActionBarTexture1" }

-- Blizzard's page arrows, page number and end caps sit in different places on different client
-- versions. Look through the main bar's frames for anything named like them and tuck it away.
local ART_WORDS = { "PageNumber", "UpButton", "DownButton", "EndCap", "BorderArt" }
local function LooksLikeArt(name)
    if type(name) ~= "string" then return false end
    for _, w in ipairs(ART_WORDS) do if name:find(w) then return true end end
    return false
end
local function SweepFrame(frame, depth)
    if not frame or depth > 3 or not frame.GetChildren then return end
    for key, value in pairs(frame) do
        if LooksLikeArt(key) and type(value) == "table" and value.GetObjectType then Kill(value) end
    end
    for _, child in ipairs({ frame:GetChildren() }) do
        local name = child.GetName and child:GetName()
        if LooksLikeArt(name) then
            Kill(child)
        elseif not (name and (name:find("^ActionButton") or name:find("^MultiBar"))) then
            SweepFrame(child, depth + 1)
        end
    end
end
-- WoW Forever: the main bar's gryphons, frame art and page arrows are Edit Mode pieces that re-show and
-- re-anchor themselves after load, so parking them doesn't stick. Fade them to invisible instead: the game
-- never resets their alpha, and alpha changes don't taint anything.
local function FadeForeverArt()
    local mab = _G.MainActionBar
    if not mab then return end
    local caps = mab.EndCaps
    local list = { mab.BorderArt, mab.ActionBarPageNumber, caps }
    if caps then
        for _, k in ipairs({ "LeftEndCap", "RightEndCap" }) do
            local cap = caps[k]
            if cap then list[#list + 1] = cap; list[#list + 1] = cap.Texture end
        end
    end
    for _, o in pairs(list) do
        if o and o.SetAlpha then pcall(o.SetAlpha, o, 0) end
    end
end
AB.FadeForeverArt = FadeForeverArt

function AB:SweepArt()
    if DB().hideBagButtons then AB:HideBagButtons() end
    if not DB().art then return end
    FadeForeverArt()
    if InCombatLockdown() then return end
    for _, parent in ipairs({ _G.MainMenuBar, _G.MainMenuBarArtFrame }) do SweepFrame(parent, 0) end
end

-- Out of range = red, not enough mana = blue. Looks at every bar button a few times a second and only
-- touches the icon colour when it has something to say, so the game's own greying-out still works.
local function ButtonAction(b)
    local a
    if ActionButton_CalculateAction then
        local ok, v = pcall(ActionButton_CalculateAction, b)
        if ok then a = v end
    end
    return a or b.action
end

function AB:UpdateRangeColors()
    local db = DB()
    for _, bar in pairs(self.bars) do
        for _, b in ipairs(bar.buttons or {}) do
            if b:IsVisible() then
                local icon = Part(b, "Icon")
                local action = icon and ButtonAction(b)
                if icon and action and HasAction(action) then
                    local out = db.rangeColor and IsActionInRange and IsActionInRange(action)
                    local usable, noMana = IsUsableAction(action)
                    if out == 0 or out == false then
                        icon:SetVertexColor(0.85, 0.2, 0.2); b.cysTint = true
                    elseif db.manaColor and noMana then
                        icon:SetVertexColor(0.3, 0.35, 1); b.cysTint = true
                    elseif b.cysTint then
                        if usable then icon:SetVertexColor(1, 1, 1) else icon:SetVertexColor(0.4, 0.4, 0.4) end
                        b.cysTint = nil
                    end
                end
            end
        end
    end
end

function AB:StartRangeColors()
    if self.rangeTicker then return end
    self.rangeTicker = C_Timer.NewTicker(0.15, function()
        local db = DB()
        if db.rangeColor or db.manaColor then pcall(AB.UpdateRangeColors, AB) end
    end)
end

--------------------------------------------------------------------------------
-- Abilities that wait for your next swing (Heroic Strike, Cleave, Maul, Raptor Strike): the main hand swing runs over
-- their button as a soft light sweep, so you see when they will land. Cys's own cooldown bars hand their icons in
-- through SwingSweep.source; there it is a thin gold line running out along the bottom, like the time of a buff or
-- debuff on the other icons (a sweep made that one icon look lit up). Looked up on every swing, so changed bars, pages and macros need no events.
--------------------------------------------------------------------------------
do
    local SS = {}
    CUI.SwingSweep = SS
    local Secret = CysUICompat.Secret
    local BY_CLASS = { WARRIOR = { 78, 845 }, DRUID = { 6807 }, HUNTER = { 2973 } }
    local sweeps = {}  -- button -> its sweep
    local starts, length = 0, 0
    local names

    local function SpellName(id)
        local ok, n = pcall(C_Spell and C_Spell.GetSpellName or GetSpellInfo, id)
        if ok and type(n) == "string" and not Secret(n) then return n end
    end
    local function Names()
        if names then return names end
        local _, class = UnitClass("player")
        names = {}
        for _, id in ipairs(BY_CLASS[class] or {}) do
            local n = SpellName(id)
            if n then names[n] = true end
        end
        return names
    end
    -- the spell on an action slot, macros included
    local function ActionSpell(action)
        local kind, id, sub = GetActionInfo(action)
        if Secret(kind) or Secret(id) or not id then return nil end
        if kind == "spell" then return id end
        if kind == "macro" then
            if sub == "spell" then return id end
            return GetMacroSpell and GetMacroSpell(id) or nil
        end
    end

    local on = {}
    local function Put(b, spell)
        local n = spell and SpellName(spell)
        if not (n and Names()[n]) then return end
        on[b] = true
        local cd = sweeps[b]
        if not cd then
            cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
            cd:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
            cd:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
            cd:SetSwipeTexture("Interface\\Buttons\\WHITE8X8")
            cd:SetSwipeColor(1, 0.86, 0.5, 0.30)
            cd:SetReverse(true) -- fills up toward the swing: a light one, so it never reads as "on cooldown"
            cd:SetDrawEdge(true)
            if cd.SetDrawBling then cd:SetDrawBling(false) end
            cd:SetHideCountdownNumbers(true)
            cd.noCooldownCount = true
            cd:EnableMouse(false)
            sweeps[b] = cd
        end
        if cd.at ~= starts then
            cd.at = starts
            cd:SetCooldown(starts, length)
        end
    end
    -- the line on a cooldown bar's icon: full right after a swing, gone when the next one lands
    local lines = {}   -- icon -> its line
    local function Run(line)
        local left = starts + length - GetTime()
        if left <= 0 then line:Hide() else line:SetValue(left) end
    end
    local function PutLine(f, spell)
        local n = spell and SpellName(spell)
        if not (n and Names()[n]) then return end
        on[f] = true
        local line = lines[f]
        if not line then
            line = CreateFrame("StatusBar", nil, f.top or f) -- over the picture, inside the icon's edge
            line:SetPoint("BOTTOMLEFT", 1, 1)
            line:SetPoint("BOTTOMRIGHT", -1, 1)
            line:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
            line:SetStatusBarColor(T.accent[1], T.accent[2], T.accent[3], 1)
            local under = line:CreateTexture(nil, "BACKGROUND")
            under:SetAllPoints()
            under:SetColorTexture(0, 0, 0, 0.85)
            line:EnableMouse(false)
            line:SetScript("OnUpdate", Run)
            lines[f] = line
        end
        line:SetHeight(math.max(2, math.floor((f:GetHeight() or 36) / 12)))
        line:SetMinMaxValues(0, length)
        Run(line)
        line:SetShown(GetTime() < starts + length)
    end
    local function Sweep()
        wipe(on)
        if GetTime() < starts + length then
            for _, bar in pairs(AB.bars) do
                for _, b in ipairs(bar.buttons or {}) do
                    local action = b:IsVisible() and ButtonAction(b)
                    if type(action) == "number" and not Secret(action) and action > 0 and HasAction(action) then Put(b, ActionSpell(action)) end
                end
            end
            if SS.source then SS.source(PutLine) end
        end
        for b, cd in pairs(sweeps) do if not on[b] and cd.at then cd.at = nil; cd:Clear() end end
        for f, line in pairs(lines) do if not on[f] then line:Hide() end end
    end
    function SS.Stop() starts, length = 0, 0; Sweep() end

    local MAIN = Enum and Enum.PlayerSwingType and Enum.PlayerSwingType.MainHand or 0
    local ev = CreateFrame("Frame")
    local _, class = UnitClass("player")
    if BY_CLASS[class] then
        for _, e in ipairs({ "PLAYER_SWING", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR", "ACTIONBAR_SLOT_CHANGED" }) do pcall(ev.RegisterEvent, ev, e) end
    end
    local queued = false
    ev:SetScript("OnEvent", function(_, e, duration, kind)
        local db = CysUIDB and CysUIDB.actionbars
        if db and db.swingSweep == false then return end
        if e == "PLAYER_SWING" then
            if Secret(kind) or kind ~= MAIN then return end
            if Secret(duration) then
                duration = UnitAttackSpeed("player")
                if Secret(duration) then return end
            end
            if type(duration) ~= "number" or duration <= 0 then return end
            starts, length = GetTime(), duration
            pcall(Sweep)
        elseif not queued and GetTime() < starts + length then -- another bar page mid-swing
            queued = true
            C_Timer.After(0.05, function() queued = false; pcall(Sweep) end)
        end
    end)
end

function AB:ApplyCooldownNumbers()
    pcall(SetCVar, "countdownForCooldowns", DB().cooldownNumbers and "1" or "0")
end

function AB:ApplyNames()
    for _, bar in pairs(self.bars) do
        for _, b in ipairs(bar.buttons or {}) do
            local name = Part(b, "Name")
            if name then
                if DB().hideNames then name:Hide() else name:Show() end
            end
        end
    end
end

function AB:RefreshKeys()
    for _, bar in pairs(self.bars) do
        for _, b in ipairs(bar.buttons or {}) do
            if ActionButton_UpdateHotkeys then pcall(ActionButton_UpdateHotkeys, b, b.buttonType) end
            if DB().shortKeys then UpdateKeyText(b) end
        end
    end
end
-- Turn a bar on or off right now (no reload). Off = its buttons are tucked away in a hidden
-- frame and handed back to Blizzard's bar when you turn it on again.
function AB:ApplyEnabled(key)
    local bar = self.bars[key]
    if not bar then return end
    if InCombatLockdown() then
        self.pending[key] = true
        return
    end
    local on = DB().bars[key].enabled
    local m = CUI.movers and CUI.movers["bar_" .. key]
    if m then
        m.disabled = not on
        if m.mover and CUI.layoutMode then m.mover:SetShown(on) end
    end
    local list = ButtonsFor(bar.def)
    if on then
        for _, b in ipairs(list) do
            b.cysOrig = b.cysOrig or b:GetParent()
            if bar.def.blizz then
                -- Bars 2-8 become ours: we show them ourselves, so it no longer matters whether
                -- they are ticked in the game's own Action Bars options.
                b:SetParent(bar.container)
                b:Show()
            else
                b:SetParent(b.cysOrig) -- bar 1 / pet / stance must stay with Blizzard's bar (paging)
            end
        end
        bar.container:Show()
        self:LayoutBar(key)
    else
        bar.container:Hide()
        for _, slot in ipairs(bar.slots) do slot:Hide() end
        for _, b in ipairs(list) do
            b.cysOrig = b.cysOrig or b:GetParent()
            b:SetParent(hidden)
        end
    end
end

--------------------------------------------------------------------------------
-- Start-up
--------------------------------------------------------------------------------
local function BuildBar(key)
    local def = DEFS[key]
    local container = CreateFrame("Frame", "CysUIBar_" .. key, UIParent)
    container:SetSize(def.n and (def.n * 40) or 200, 40)
    AB.bars[key] = { def = def, container = container, buttons = {}, slots = {}, alpha = 1 }
        -- the same sliders as the settings page, right in layout mode
    local function Field(name, label, lo, hi)
        return { label = label, min = lo, max = hi,
                 get = function() return DB().bars[key][name] end,
                 set = function(v) DB().bars[key][name] = v; AB:LayoutBar(key) end }
    end
    CUI:RegisterMovable(container, "bar_" .. key, def.label,
        { point = def.point, x = def.x, y = def.y, scalable = false,
          extras = { Field("perRow", "Buttons per row", 1, def.n or 12), Field("size", "Button size", 20, 64),
                     Field("spacing", "Spacing", 0, 16) } })
    AB:LayoutBar(key)
end

function AB.Enable()
    local db = EnsureDB()
    if InCombatLockdown() then
        CUI:Print("|cFFFF9F43Action Bars: can't start in combat. Reload out of combat.|r")
        return
    end

    for _, key in ipairs(ORDER) do
        Guard(key, BuildBar, key)
        Guard(key, function() AB:ApplyEnabled(key) end)
    end
    if db.art then
        for _, name in ipairs(ART) do Kill(_G[name]) end
        -- the stance bar's own dark background art (shows as two empty boxes on classes with no stances)
        if _G.StanceBar then
            for _, k in ipairs({ "BackgroundArtLeft", "BackgroundArtMiddle", "BackgroundArtRight" }) do Kill(_G.StanceBar[k]) end
        end
        -- newer client layouts keep the gryphons, background and page arrows as parts of the main bar
        -- (WoW Forever fades them instead: see FadeForeverArt)
        for _, parent in pairs({ _G.MainMenuBar, _G.MainMenuBarArtFrame }) do
            if parent then
                for _, k in ipairs({ "ActionBarPageNumber", "PageNumber", "UpButton", "DownButton", "EndCaps",
                                     "ActionBarUpButton", "ActionBarDownButton",
                                     "LeftEndCap", "RightEndCap", "BorderArt", "Background" }) do
                    Kill(parent[k])
                end
            end
        end
    end
    if db.hideStatusBars then AB:HideStatusBars() end
    AB:SweepArt()
    -- (WoW Forever: Edit Mode stays usable - closing it from addon code taints it, and some settings such as
    -- Always Show Buttons only live there. Its selection boxes over our bars are quieted instead.)
    AB:NeutralizeEditMode()
    C_Timer.After(2, function() if not InCombatLockdown() then AB:NeutralizeEditMode() end end)
    if EditModeManagerFrame and EditModeManagerFrame.HookScript then
        EditModeManagerFrame:HookScript("OnShow", function()
            if not InCombatLockdown() then AB:NeutralizeEditMode() end
        end)
    end
    if db.hideBagButtons then AB:HideBagButtons() end
    AB:ApplyCooldownNumbers()
    AB:StartRangeColors()

    -- Blizzard re-applies its own button art and key text when a button updates
    if ActionButton_Update then
        hooksecurefunc("ActionButton_Update", function(self)
            if self.cysSkinned then
                local normal = self:GetNormalTexture()
                if normal then normal:SetAlpha(0) end
            end
        end)
    end
    if ActionButton_UpdateHotkeys then
        hooksecurefunc("ActionButton_UpdateHotkeys", function(self)
            if self.cysSkinned and DB().shortKeys then UpdateKeyText(self) end
        end)
    end
    if PetActionBar_Update then
        hooksecurefunc("PetActionBar_Update", function()
            for _, b in ipairs(ButtonsFor(DEFS.pet)) do
                if b.cysSkinned then
                    local normal = b:GetNormalTexture()
                    if normal then normal:SetAlpha(0) end
                end
            end
        end)
    end

    -- (WoW Forever redraws its own action buttons; calling the game's button updates from addon code would
    -- taint every button, so CysUI never asks them to redraw.)
    local f = CreateFrame("Frame")
    for _, ev in ipairs({ "PLAYER_REGEN_ENABLED", "UPDATE_SHAPESHIFT_FORMS", "PET_BAR_UPDATE", "UNIT_PET", "SPELLS_CHANGED", "PLAYER_ENTERING_WORLD" }) do
        pcall(f.RegisterEvent, f, ev)
    end
    f:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_ENABLED" then
            for key in pairs(AB.pending) do
                AB.pending[key] = nil
                AB:ApplyEnabled(key)
            end
        elseif event == "PLAYER_ENTERING_WORLD" then
            C_Timer.After(1, function() for _, key in ipairs(ORDER) do AB:LayoutBar(key) end; AB:SweepArt() end)
        else
            C_Timer.After(0.2, function() AB:LayoutBar("stance"); AB:LayoutBar("pet") end)
        end
    end)
end

--------------------------------------------------------------------------------
-- Keybind mode (/ckb, or the Keybinds button in CysUI Home): point at a slot and press the key you want on it
--   * our own see-through buttons lie over the slots while it is on, so nothing on the bars is cast or dragged and
--     none of the game's buttons are touched; the keys themselves are the game's normal keybinds
--   * a new key takes the place of the slot's first key (a second key set in the game's own window stays); if the key
--     did something else before, the window says what
--   * Done, Escape and a starting fight save. Undo all goes back to the last saved keys
--------------------------------------------------------------------------------
do
    local KB = { covers = {} }
    CUI.KeybindMode = KB
    local COMMAND = { main = "ACTIONBUTTON", bl = "MULTIACTIONBAR1BUTTON", br = "MULTIACTIONBAR2BUTTON", right = "MULTIACTIONBAR3BUTTON",
                      right2 = "MULTIACTIONBAR4BUTTON", bar6 = "MULTIACTIONBAR5BUTTON", bar7 = "MULTIACTIONBAR6BUTTON",
                      bar8 = "MULTIACTIONBAR7BUTTON", pet = "BONUSACTIONBUTTON", stance = "SHAPESHIFTBUTTON" }
    local MODIFIER = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true, LMETA = true, RMETA = true,
                       SHIFT = true, CTRL = true, ALT = true, META = true, UNKNOWN = true }
    local panel, over -- over = the slot under the mouse
    local waiting     -- the fight started before the keys could be saved

    -- the game keeps keys apart per "context"; the bars have none today, asked for anyway like its own window does
    local function Context(action)
        local C = C_KeyBindings
        return C and C.GetBindingContextForAction and C.GetBindingContextForAction(action) or nil
    end
    local function Keys(action) return GetBindingKey(action, nil, Context(action)) end
    local function Long(key) return key and (GetBindingText(key) or key) end
    local function Short(key)
        local text = GetBindingText(key, 1) or key
        return DB().shortKeys and Shorten(text) or text
    end
    -- "Bar 2, slot 3" for one of the bars' own keybinds, else the game's name for it
    local function ActionName(action)
        for key, prefix in pairs(COMMAND) do
            local i = action:match("^" .. prefix .. "(%d+)$")
            if i then return DEFS[key].short .. ", slot " .. i end
        end
        return _G["BINDING_NAME_" .. action] or action
    end

    local function Say(text, bad)
        panel.said:SetText(text or "")
        local c = bad and { 1, 0.45, 0.4 } or T.accent
        panel.said:SetTextColor(c[1], c[2], c[3])
    end

    local function Tip(c)
        GameTooltip:SetOwner(c, "ANCHOR_TOP", 0, 6)
        GameTooltip:SetText(ActionName(c.action), T.accent[1], T.accent[2], T.accent[3])
        local k1, k2 = Keys(c.action)
        if k1 then
            GameTooltip:AddLine(Long(k1) .. (k2 and "  and  " .. Long(k2) or ""), 1, 1, 1)
            GameTooltip:AddLine("Press a key to change it, right-click to clear it.", 0.63, 0.65, 0.69)
        else
            GameTooltip:AddLine("No key yet. Press the one you want.", 0.63, 0.65, 0.69)
        end
        GameTooltip:Show()
    end

    local function Paint(c)
        local k1, k2 = Keys(c.action)
        c.key:SetText(k1 and Short(k1) or "")
        c.key2:SetText(k2 and Short(k2) or "")
        local hot = c == over
        W.SetBorder(c.edges, hot and T.accent or k1 and T.tint or T.line)
        if hot then c.bg:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 0.35)
        else c.bg:SetColorTexture(0, 0, 0, k1 and 0.2 or 0.6) end -- slots without a key are the dark ones
    end

    -- Put a key on a slot. Answers whether the game took it.
    local function Bind(action, key)
        local ctx = Context(action)
        local k1, k2 = Keys(action)
        local was = GetBindingAction(key, nil, ctx)
        if was == action then Say(Long(key) .. " is already on " .. ActionName(action) .. ".") return true end
        if was == "" then was = nil end
        local w1, w2
        if was then w1, w2 = GetBindingKey(was, nil, ctx) end
        if k1 then SetBinding(k1, nil, ctx) end
        if k2 then SetBinding(k2, nil, ctx) end
        SetBinding(key, nil, ctx)
        local ok = SetBinding(key, action, ctx)
        if not ok then -- not a key this can have (some only work with the wheel): everything back as it was
            if was then
                for _, k in ipairs({ w1 or false, w2 or false }) do if k then SetBinding(k, was, ctx) end end
            end
            if k1 then SetBinding(k1, action, ctx) end
        end
        if k2 then SetBinding(k2, action, ctx) end
        if not ok then
            Say("The game doesn't allow " .. Long(key) .. " here.", true)
        elseif was then
            local left = GetBindingKey(was, nil, ctx)
            Say(Long(key) .. " is now " .. ActionName(action) .. ". It was " .. ActionName(was)
                .. (left and ", which still has " .. Long(left) or ", which has no key now") .. ".")
        else
            Say(Long(key) .. " is now " .. ActionName(action) .. ".")
        end
        return ok
    end
    local function Clear(action)
        local ctx = Context(action)
        local k1, k2 = Keys(action)
        if not k1 then Say(ActionName(action) .. " has no key.") return end
        SetBinding(k1, nil, ctx)
        if k2 then SetBinding(k2, nil, ctx) end
        Say(ActionName(action) .. " has no key now.")
    end

    -- a key, wheel step or mouse button while the mouse is on a slot
    local function Press(c, key)
        if InCombatLockdown() then return end
        Bind(c.action, (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "") .. (IsShiftKeyDown() and "SHIFT-" or "")
            .. (IsMetaKeyDown and IsMetaKeyDown() and "META-" or "") .. key)
        KB.Refresh()
    end

    local function Cover(i)
        local c = KB.covers[i]
        if c then return c end
        c = CreateFrame("Button", nil, panel.slots)
        c:SetFrameStrata("DIALOG")
        c.bg = W.Texture(c, "BACKGROUND", { 0, 0, 0, 0.5 })
        c.bg:SetAllPoints()
        c.edges = W.Border(c, 1, T.line, "BORDER")
        -- same size and spot as the button's own keybind text, so the two read as one
        c.key = c:CreateFontString(nil, "OVERLAY")
        c.key:SetPoint("TOPRIGHT", -1, -2)
        c.key2 = c:CreateFontString(nil, "OVERLAY")
        c.key2:SetFont(CysUICompat.Font(), CysUICompat.FontSize(9), "OUTLINE")
        c.key2:SetPoint("BOTTOMLEFT", 2, 2)
        c.key2:SetTextColor(0.75, 0.75, 0.75)
        c:EnableMouseWheel(true)
        c:SetScript("OnEnter", function(s)
            local old = over
            over = s
            if old and old ~= s then Paint(old) end
            Paint(s); Tip(s)
        end)
        c:SetScript("OnLeave", function(s)
            if over == s then over = nil end
            Paint(s)
            GameTooltip:Hide()
        end)
        c:SetScript("OnMouseWheel", function(s, delta) Press(s, delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN") end)
        c:SetScript("OnMouseDown", function(s, button)
            if button == "LeftButton" then
                Say("Keep the mouse there and press the key you want.")
            elseif button == "RightButton" then
                if not InCombatLockdown() then Clear(s.action); KB.Refresh() end
            else
                local n = button == "MiddleButton" and "3" or button:match("^Button(%d+)$")
                if n then Press(s, "BUTTON" .. n) end
            end
        end)
        KB.covers[i] = c
        return c
    end

    -- lay a cover over every slot on screen
    function KB.Refresh()
        if not KB.active then return end
        local n = 0
        for _, key in ipairs(ORDER) do
            local def, bar = DEFS[key], AB.bars[key]
            local list = ButtonsFor(def)
            for i, b in ipairs(list) do
                if def.alt and i > (GetNumShapeshiftForms and GetNumShapeshiftForms() or i) then break end
                local slot = bar and bar.slots[i] -- also there when the game hides an empty button
                local on
                if bar then on = DB().bars[key].enabled and bar.container:IsVisible() and slot ~= nil else on = b:IsVisible() end
                if on then
                    n = n + 1
                    local c = Cover(n)
                    c.action = COMMAND[key] .. i
                    c:ClearAllPoints()
                    c:SetAllPoints(slot or b)
                    c.key:SetFont(CysUICompat.Font(), CysUICompat.FontSize(DB().keySize or 11), "OUTLINE")
                    Paint(c)
                    c:Show()
                end
            end
        end
        for i = n + 1, #KB.covers do
            if over == KB.covers[i] then over = nil; GameTooltip:Hide() end
            KB.covers[i]:Hide()
        end
        if over then Tip(over) end
        return n
    end

    local function Save()
        if InCombatLockdown() then waiting = true return end
        waiting = nil
        SaveBindings(GetCurrentBindingSet())
    end

    local function Build()
        local f = CreateFrame("Frame", "CysUIKeybindPanel", UIParent)
        f:SetSize(400, 166)
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
        f:SetFrameStrata("FULLSCREEN_DIALOG")
        f:SetClampedToScreen(true)
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f:Hide()
        W.Texture(f, "BACKGROUND", T.bg, 1):SetAllPoints()
        W.Border(f, 1, T.border, "BORDER")
        f.slots = CreateFrame("Frame", nil, f)
        f.slots:SetAllPoints(UIParent)

        local title = W.Text(f, 13, T.accent)
        title:SetPoint("TOPLEFT", 14, -12)
        title:SetText("Keybind mode")
        f.set = W.Text(f, 11, W.GREY, "RIGHT")
        f.set:SetPoint("TOPRIGHT", -14, -14)
        local help = W.Text(f, 11, T.desc)
        help:SetPoint("TOPLEFT", 14, -34)
        help:SetWidth(372)
        help:SetText("Point at a slot and press the key you want, with Shift, Ctrl or Alt if you like. Mouse buttons and the wheel work too. Right-click a slot to clear it.")
        f.said = W.Text(f, 12, T.accent)
        f.said:SetPoint("TOPLEFT", help, "BOTTOMLEFT", 0, -10)
        f.said:SetWidth(372)

        local done = W.Button(f, 110, 24, "Done", true)
        done:SetPoint("BOTTOMRIGHT", -14, 12)
        done:SetScript("OnClick", function() KB.Stop() end)
        local undo = W.Button(f, 110, 24, "Undo all")
        undo:SetPoint("RIGHT", done, "LEFT", -8, 0)
        undo:SetScript("OnClick", function()
            if InCombatLockdown() then return end
            LoadBindings(GetCurrentBindingSet())
            Say("Everything is back to how it was when you opened this.")
            KB.Refresh()
        end)

        f:EnableKeyboard(true)
        f:SetPropagateKeyboardInput(true)
        f:SetScript("OnKeyDown", function(self, key)
            if InCombatLockdown() then return end -- the game guards the next line in a fight
            local ours = false
            if key == "ESCAPE" then ours = true
            elseif over and not MODIFIER[key] and GetBindingAction(key) ~= "SCREENSHOT" then ours = true end
            self:SetPropagateKeyboardInput(not ours) -- everything else still reaches the game: you can walk around
            if not ours then return end
            if key == "ESCAPE" then
                self:SetPropagateKeyboardInput(false)
                KB.Stop()
            else
                Press(over, key)
            end
        end)
        f:SetScript("OnHide", function() KB.Stop() end)
        return f
    end

    function KB.Start()
        if KB.active then return end
        if InCombatLockdown() then CUI:Print("Keybind mode has to wait until the fight is over.") return end
        if CUI.layoutMode then CUI:Print("Close Layout mode first.") return end
        EnsureDB()
        panel = panel or Build()
        KB.active = true
        -- what this was opened from comes back with Done
        KB.back = nil
        if CUI.Home and CysUIHomeFrame and CysUIHomeFrame:IsShown() then KB.back = "home"
        elseif CysUIConfigFrame and CysUIConfigFrame:IsShown() then KB.back = "settings" end
        if CUI.Home then CUI.Home.Close() end
        if CysUIConfigFrame then CysUIConfigFrame:Hide() end
        Say("")
        panel.set:SetText(GetCurrentBindingSet() == 2 and "Keys of this character only" or "Keys of all your characters")
        panel:Show()
        if KB.Refresh() == 0 then Say("No action bars on screen.", true) end
    end

    function KB.Stop(fight)
        if not KB.active then return end
        KB.active, over = false, nil
        GameTooltip:Hide()
        panel:Hide()
        Save()
        if fight then
            CUI:Print("Keybind mode closed because a fight started. Your keys are saved.")
        elseif KB.back == "home" then
            CUI.Home.Open(CUI.Home.last or "home")
        elseif KB.back == "settings" then
            CysUIConfigFrame:Show()
        end
    end
    function KB.Toggle() if KB.active then KB.Stop() else KB.Start() end end

    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_LOGOUT", "UPDATE_BINDINGS", "PET_BAR_UPDATE",
                         "UPDATE_SHAPESHIFT_FORMS" }) do pcall(ev.RegisterEvent, ev, e) end
    local queued
    ev:SetScript("OnEvent", function(_, e)
        if e == "PLAYER_REGEN_ENABLED" then
            if waiting then Save() end
        elseif not KB.active then
            return
        elseif e == "PLAYER_REGEN_DISABLED" then
            KB.Stop(true)
        elseif e == "PLAYER_LOGOUT" then
            Save() -- a /reload with the window still open
        elseif not queued then -- after the bars have laid themselves out
            queued = true
            C_Timer.After(0.3, function() queued = nil; KB.Refresh() end)
        end
    end)
    hooksecurefunc(CUI, "SetLayoutMode", function(_, on) if on then KB.back = nil; KB.Stop() end end)

    SLASH_CYSKEYBIND1 = "/ckb"
    SLASH_CYSKEYBIND2 = "/cuikeys"
    SlashCmdList.CYSKEYBIND = function() KB.Toggle() end
end

CUI:RegisterModule({
    key = "actionbars",
    name = "Action Bars",
    addon = "CysUI",
    desc = "Movable, resizable flat action bars 1-8, pet and stance bars, using Blizzard's own buttons.",
    onEnable = AB.Enable,
    open = function() CUI:OpenConfig("Action Bars") end,
})

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
-- show only the bars the game itself has switched on (used by the Action Bars page and the welcome window)
function AB:MatchGameBars()
    local ok, bl, br, right, right2 = pcall(function() return GetActionBarToggles() end)
    if not ok then CUI:Print("Could not read the game's action bar settings.") return false end
    local want = { bl = bl, br = br, right = right, right2 = right2, bar6 = false, bar7 = false, bar8 = false }
    for key, on in pairs(want) do
        if DB().bars[key] then
            DB().bars[key].enabled = on and true or false
            AB:ApplyEnabled(key)
        end
    end
    CUI:Print("Action bars now match the game's own Action Bars settings. Turn any bar back on from the list on the left.")
    return true
end

CUI:RegisterPage("Action Bars", function(page)
    local db = EnsureDB()
    local width = 480
    local selected = "main"

    W.Header(page, "Bars", width):SetPoint("TOPLEFT", 0, -4)
    local picks = {}
    local controls = {}
    local function Cfg() return db.bars[selected] end

    local function Apply()
        if InCombatLockdown() then CUI:Print("In combat: the change will apply when it ends.") end
        AB:LayoutBar(selected)
    end
    local function Refresh()
        for key, b in pairs(picks) do b:SetPrimary(key == selected) end
        for _, c in ipairs(controls) do c:Refresh() end  
    end

    for i, key in ipairs(ORDER) do
        local b = W.Button(page, 108, 22, DEFS[key].short)
        b:SetPoint("TOPLEFT", ((i - 1) % 5) * 114, -32 - floor((i - 1) / 5) * 26)
        b:SetScript("OnClick", function() selected = key; Refresh() end)
        picks[key] = b
    end

    local enabled = W.Checkbox(page, "Show this bar", function() return Cfg().enabled end, function(on)
        Cfg().enabled = on and true or false
        if InCombatLockdown() then CUI:Print("In combat: the change will apply when it ends.") end
        AB:ApplyEnabled(selected)
        Refresh()
    end)
    enabled:SetPoint("TOPLEFT", 4, -98)
    local fade = W.Checkbox(page, "Show only on mouseover", function() return Cfg().fade end,
        function(on) Cfg().fade = on; AB:SetupFade(selected) end)
    fade:SetPoint("TOPLEFT", 4, -124)
    local perRow = W.Stepper(page, "Buttons per row", function() return Cfg().perRow end,
        function(v) Cfg().perRow = v; Apply() end, 1, 13, 1)
    perRow:SetPoint("TOPLEFT", 4, -154)
    local size = W.Stepper(page, "Button size", function() return Cfg().size end,
        function(v) Cfg().size = v; Apply() end, 20, 64, 2)
    size:SetPoint("TOPLEFT", 4, -182)
    local spacing = W.Stepper(page, "Spacing", function() return Cfg().spacing end,
        function(v) Cfg().spacing = v; Apply() end, 0, 16, 1)
    spacing:SetPoint("TOPLEFT", 4, -210)
    controls[1], controls[2], controls[3], controls[4], controls[5] = enabled, fade, perRow, size, spacing
    controls.size = size

    W.Header(page, "All bars", width):SetPoint("TOPLEFT", 0, -262)
    local y = -292
    local function Check(label, key, onSet)
        local cb = W.Checkbox(page, label, function() return db[key] end,
            function(on) db[key] = on; if onSet then onSet() end end)
        cb:SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    local keysLabel = W.Text(page, 12, T.text)
    keysLabel:SetPoint("TOPLEFT", 4, y - 4)
    keysLabel:SetText("Set keys with the mouse")
    local keys = W.Button(page, 130, 22, "Keybind mode")
    keys:SetPoint("TOPLEFT", 320, y)
    keys:SetScript("OnClick", function() CUI.KeybindMode.Start() end)
    y = y - 30
    Check("Short key text (S1, C2, WU)", "shortKeys", function() AB:RefreshKeys() end)
    W.Stepper(page, "Key text size", function() return db.keySize end, function(v)
        db.keySize = v
        for _, hk in ipairs(keyTexts) do SizeKey(hk) end
    end, 8, 18, 1):SetPoint("TOPLEFT", 4, y)
    y = y - 28
    Check("Show empty slots", "showEmpty", function() for key in pairs(AB.bars) do AB:LayoutBar(key) end end)
    Check("Gold borders", "goldBorders", function() for key in pairs(AB.bars) do AB:LayoutBar(key) end end)
    Check("Thin slot borders (1 pixel instead of 2)", "thinBorders", function() for key in pairs(AB.bars) do AB:LayoutBar(key) end end)
    Check("Hide the XP and reputation bars (off needs a /reload)", "hideStatusBars",
        function() if DB().hideStatusBars then AB:HideStatusBars() end end)
    Check("Hide Blizzard's bag buttons (turning off needs a /reload)", "hideBagButtons",
        function() if DB().hideBagButtons then AB:HideBagButtons() end end)
    Check("Hide macro names", "hideNames", function() AB:ApplyNames() end)
    Check("Show cooldown numbers", "cooldownNumbers", function() AB:ApplyCooldownNumbers() end)
    Check("Red icon when my target is out of range", "rangeColor")
    Check("Blue icon when I don't have enough mana, rage or energy", "manaColor")
    Check("Swing timer on Heroic Strike, Cleave, Maul, Raptor Strike (a line on the cooldown bars)", "swingSweep", function() CUI.SwingSweep.Stop() end)
    Check("Hide Blizzard's gryphons and bar art (needs a /reload)", "art")


    -- one click to do what a fresh install does: show only the bars the game itself has switched on
    local match = W.Button(page, 330, 22, "Match the game's bars (turns off the rest)")
    match:SetPoint("TOPLEFT", 4, y - 38)
    match:SetScript("OnClick", function()
        if AB:MatchGameBars() then Refresh() end
    end)

    local note = W.Notes(page, 4, y - 82, width, "These are still Blizzard's own buttons, so everything the game does with them keeps working.", {
            "Changes made in combat apply when it ends.",
            "New installs start with only the bars the game itself has switched on; the button above does the same for an existing setup.",
            "To go back to Blizzard's layout, untick Action Bars under Modules and reload.",
        })
    Refresh()
end)

--------------------------------------------------------------------------------
-- /cuiab: prints what the first action buttons hold, for tracking down bars that stay blank after login
--------------------------------------------------------------------------------
SLASH_CUIAB1 = "/cuiab"
SlashCmdList["CUIAB"] = function()
    local function P(...) print("|cFFFFD100CysUI bars:|r", ...) end
    P("stance form", tostring(GetShapeshiftForm and GetShapeshiftForm()), "bonus offset", tostring(GetBonusBarOffset and GetBonusBarOffset()),
      "bar page", tostring(GetActionBarPage and GetActionBarPage()))
    for i = 1, 4 do
        local b = _G["ActionButton" .. i]
        if b then
            local calc = ActionButton_CalculateAction and ActionButton_CalculateAction(b)
            local act = b.action
            local par = b:GetParent()
            P("ActionButton" .. i, "attr action=" .. tostring(b:GetAttribute("action")), "b.action=" .. tostring(act),
              "calc=" .. tostring(calc), "icon=" .. tostring(act and GetActionTexture and GetActionTexture(act)),
              "calcIcon=" .. tostring(calc and GetActionTexture and GetActionTexture(calc)),
              "parent=" .. tostring(par and (par:GetName() or "?")), "shown=" .. tostring(b:IsShown()),
              "useparent=" .. tostring(b:GetAttribute("useparent-actionpage")), "parentPage=" .. tostring(par and par:GetAttribute("actionpage")))
        end
    end
end
