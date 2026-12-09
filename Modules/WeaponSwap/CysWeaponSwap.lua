--------------------------------------------------------------------------------
-- Cys's UI - Weapon Swap
--
-- Two weapon sets (for example a one-hander + shield and a two-hander) and one key that swaps between
-- them. Weapons only: main hand and off hand. Works in combat.
--
-- How: a secure button runs the game's own /equipslot lines. Each press, a secure snippet puts the other
-- set's lines into the button just before it runs. Out of combat the button is told which set you are
-- wearing, so the next press always goes to the other one.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local WS = {}
CUI.WeaponSwap = WS

local MH, OH = 16, 17
local MH_TYPES = { INVTYPE_WEAPON = true, INVTYPE_2HWEAPON = true, INVTYPE_WEAPONMAINHAND = true }
local OH_TYPES = { INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true }

-- Saved per character AND per talent group (dual spec): each character has its own weapons, and Talent 1
-- and Talent 2 each have their own Set 1 / Set 2.
--   CysUICharDB.weaponswap = { owner = "Name-Realm", key, box, autoSpec, specs = { [1] = {a,b}, [2] = {a,b} } }
-- The table is stamped with the character that owns it. If a character ever finds another character's
-- table (an old account-wide copy, a copied WTF folder, a profile import...) it starts clean instead of
-- showing someone else's weapons.
local function CharName()
    local name = UnitName("player") or "?"
    local realm = (GetRealmName and GetRealmName()) or ""
    return name .. "-" .. realm:gsub("[%s%-']", "") -- the server spells the realm more than one way
end

local function ActiveSpec()
    if CUI.ActiveTalentGroup then
        local g = CUI.ActiveTalentGroup()
        if g == 2 then return 2 end
        return 1
    end
    local fn = (C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup) or GetActiveTalentGroup
    local ok, g = pcall(fn or function() return 1 end)
    return (ok and tonumber(g) == 2) and 2 or 1
end

local function Owns(ids)
    local count = (C_Item and C_Item.GetItemCount) or GetItemCount
    for _, id in ipairs(ids) do
        if id and id ~= 0 then
            local ok, n = pcall(count, id)
            if (ok and type(n) == "number" and n > 0) or GetInventoryItemID("player", 16) == id
                or GetInventoryItemID("player", 17) == id then
                return true
            end
        end
    end
    return false
end

local function CleanSet(s) return { mh = type(s) == "table" and s.mh or nil, oh = type(s) == "table" and s.oh or nil } end

local function DB()
    CysUICharDB = CysUICharDB or {}
    -- the old account-wide sets are what leaked onto every character: they are not read any more
    if CysUIDB and CysUIDB.weaponswap ~= nil then CysUIDB.weaponswap = nil end
    local me = CharName()
    local db = CysUICharDB.weaponswap
    if type(db) ~= "table" or (db.owner and db.owner ~= me) then
        db = { owner = me, autoSpec = true, specs = {} }
        CysUICharDB.weaponswap = db
    end
    if not db.owner then
        -- one-time upgrade from the single-set version: keep the sets only if this character actually
        -- carries one of those weapons (that's how other characters' weapons got here); they go to Talent 1
        local a, b = CleanSet(db.a), CleanSet(db.b)
        db.a, db.b = nil, nil
        db.owner = me
        if db.autoSpec == nil then db.autoSpec = true end
        db.specs = db.specs or {}
        if Owns({ a.mh, a.oh, b.mh, b.oh }) then db.specs[1] = { a = a, b = b } end
    end
    db.specs = db.specs or {}
    for g = 1, 2 do
        local s = db.specs[g]
        if type(s) ~= "table" then s = {}; db.specs[g] = s end
        s.a = type(s.a) == "table" and s.a or {}
        s.b = type(s.b) == "table" and s.b or {}
    end
    return db
end

-- Set 1 / Set 2 of a talent group (the active one when no group is given)
local function Sets(group) return DB().specs[group or ActiveSpec()] end

local function ItemInfo(id)
    local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not (f and id) then return end
    local _, _, _, equipLoc, icon = f(id)
    return equipLoc, icon
end

local function IsTwoHand(id) return id and ItemInfo(id) == "INVTYPE_2HWEAPON" end

local button, keyOwner
local pending = false
local box -- the on-screen weapon box (declared up here so every function below sees the same one)

--------------------------------------------------------------------------------
-- Secure button
--------------------------------------------------------------------------------
local function MacroFor(set)
    if not set.mh then return "" end
    local text = format("/equipslot %d item:%d", MH, set.mh)
    if set.oh and not IsTwoHand(set.mh) then text = text .. format("\n/equipslot %d item:%d", OH, set.oh) end
    return text
end

-- out of combat: hand the button both sets and which one comes next
function WS:Apply()
    if not button then return end
    if InCombatLockdown() then pending = true; return end
    pending = false
    local db = DB()
    local sets = Sets()
    button:SetAttribute("cys-macro-a", MacroFor(sets.a))
    button:SetAttribute("cys-macro-b", MacroFor(sets.b))
    local worn = GetInventoryItemID("player", MH)
    local nxt = "a"
    if worn and worn == sets.a.mh and sets.b.mh then nxt = "b" end
    button:SetAttribute("cys-next", nxt)

    ClearOverrideBindings(keyOwner)
    if db.key and db.key ~= "" then SetOverrideBindingClick(keyOwner, true, db.key, "CysWeaponSwapButton", "LeftButton") end
end

local PRE_CLICK = [=[
    local nxt = self:GetAttribute("cys-next") or "a"
    local text = self:GetAttribute("cys-macro-" .. nxt)
    if not text or text == "" then
        nxt = nxt == "a" and "b" or "a"
        text = self:GetAttribute("cys-macro-" .. nxt)
        if not text or text == "" then return false end
    end
    self:SetAttribute("macrotext", text)
    self:SetAttribute("cys-next", nxt == "a" and "b" or "a")
]=]

local function Build()
    button = CreateFrame("Button", "CysWeaponSwapButton", UIParent, "SecureActionButtonTemplate")
    button:SetSize(1, 1)
    button:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", -50, -50) -- off screen; only the key clicks it
    button:RegisterForClicks("AnyUp")
    button:SetAttribute("useOnKeyDown", false) -- registered for key up only, so it must act on up
    button:SetAttribute("type", "macro")
    button:SetAttribute("macrotext", "")
    local header = CreateFrame("Frame", "CysWeaponSwapHeader", UIParent, "SecureHandlerBaseTemplate")
    SecureHandlerWrapScript(button, "OnClick", header, PRE_CLICK)

    keyOwner = CreateFrame("Frame")
    keyOwner:RegisterEvent("PLAYER_REGEN_ENABLED")
    keyOwner:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    pcall(keyOwner.RegisterEvent, keyOwner, "ACTIVE_TALENT_GROUP_CHANGED")
    pcall(keyOwner.RegisterEvent, keyOwner, "PLAYER_SPECIALIZATION_CHANGED")
    local lastSpec = ActiveSpec()
    keyOwner:SetScript("OnEvent", function(_, event, arg1)
        if event == "ACTIVE_TALENT_GROUP_CHANGED" or event == "PLAYER_SPECIALIZATION_CHANGED" then
            if event == "PLAYER_SPECIALIZATION_CHANGED" and arg1 and arg1 ~= "player" then return end
            local now = ActiveSpec()
            if now == lastSpec then return end
            lastSpec = now
            WS:Apply()
            WS.PaintAll()
            if DB().autoSpec then WS.EquipSpecWeapons() end
            return
        end
        if event == "PLAYER_REGEN_ENABLED" then
            if WS.equipPending then WS.EquipSpecWeapons() end
            if WS.boxPending then WS.ShowBox() end
            WS:Apply()
        elseif pending or arg1 == MH then
            WS:Apply()
        end
    end)
    WS:Apply()
    WS.ShowBox()
end

-- after a spec change: put on Set 1 of the new spec (unless you already wear one of its sets)
local function Equip(id, slot)
    local f = (C_Item and C_Item.EquipItemByName) or EquipItemByName
    if f and id then pcall(f, id, slot) end
end
function WS.EquipSpecWeapons()
    if InCombatLockdown() then WS.equipPending = true; return end
    WS.equipPending = nil
    local sets = Sets()
    local worn = GetInventoryItemID("player", MH)
    if worn and (worn == sets.a.mh or worn == sets.b.mh) then return end
    local set = sets.a.mh and sets.a or sets.b
    if not set.mh then return end
    Equip(set.mh, MH)
    if set.oh and not IsTwoHand(set.mh) then
        -- the off hand goes on a moment later, once the main hand has settled
        C_Timer.After(0.3, function()
            if not InCombatLockdown() and GetInventoryItemID("player", OH) ~= set.oh then Equip(set.oh, OH) end
        end)
    end
end

function WS.Enable()
    DB()
    if InCombatLockdown() then
        local f = CreateFrame("Frame")
        f:RegisterEvent("PLAYER_REGEN_ENABLED")
        f:SetScript("OnEvent", function(self) self:UnregisterAllEvents(); Build() end)
    else
        Build()
    end
end

CUI:RegisterModule({
    key = "weaponswap",
    name = "Weapon Swap",
    addon = "CysUI",
    desc = "Two weapon sets and one key that swaps between them, in combat too (for example sword and shield / two-hander).",
    onEnable = WS.Enable,
    open = function() CUI:OpenConfig("Weapon Swap") end,
})

--------------------------------------------------------------------------------
-- On-screen box: a small action button. Both sets side by side, the one you wear bright and the other dimmed;
-- click it (in combat too) to swap, your key in the corner. Sets are edited on the settings page.
--------------------------------------------------------------------------------
local BuildBox -- defined further down

-- the box is a secure button, so it can only appear / disappear out of combat
function WS.ShowBox()
    if InCombatLockdown() then
        WS.boxPending = true
        return
    end
    WS.boxPending = nil
    local on = DB().box and true or false
    if on and not box and BuildBox and button then BuildBox() end
    if box then box:SetShown(on) end
end

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
local MOUSE_KEYS = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }
local function WithModifiers(key)
    local mods = ""
    if IsAltKeyDown() then mods = mods .. "ALT-" end
    if IsControlKeyDown() then mods = mods .. "CTRL-" end
    if IsShiftKeyDown() then mods = mods .. "SHIFT-" end
    return mods .. key
end

-- every weapon slot (settings page and the on-screen box) repaints together
local allSlots = {}
function WS.PaintAll()
    for _, s in ipairs(allSlots) do s:Paint() end
    if box then box:Paint() end
end

-- a weapon slot: drop a weapon on it (or click while holding one), right-click to empty.
-- getSet() returns the set this slot edits right now (it changes with the spec), so slots never hold on
-- to one table.
local function Slot(page, getSet, field, label, size)
    local paintAll = WS.PaintAll
    local b = CreateFrame("Button", nil, page)
    b:SetSize(size or 40, size or 40)
    allSlots[#allSlots + 1] = b
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    W.Texture(b, "BACKGROUND", T.field):SetAllPoints()
    b.edges = W.Border(b, 1, T.border, "BORDER")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 2, -2)
    b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.empty = W.Text(b, 9, T.dim, "CENTER")
    b.empty:SetPoint("CENTER")
    b.empty:SetText(label)

    function b:Paint()
        local set = getSet()
        local id = set[field]
        local _, icon = ItemInfo(id)
        if id and icon then
            self.icon:SetTexture(icon); self.icon:Show(); self.empty:Hide()
        else
            self.icon:Hide(); self.empty:Show()
        end
        -- an off hand beside a two-hander cannot be used
        local blocked = field == "oh" and IsTwoHand(set.mh)
        self:SetAlpha(blocked and 0.35 or 1)
    end

    local function Take()
        local kind, id = GetCursorInfo()
        if kind ~= "item" or not id then return false end
        local loc = ItemInfo(id)
        local ok = (field == "mh" and MH_TYPES[loc]) or (field == "oh" and OH_TYPES[loc])
        if not ok then
            UIErrorsFrame:AddMessage(field == "mh" and "That can't go in the main hand." or "That can't go in the off hand.", 1, 0.3, 0.3)
            return true
        end
        local set = getSet()
        set[field] = id
        if field == "mh" and loc == "INVTYPE_2HWEAPON" then set.oh = nil end
        ClearCursor()
        paintAll()
        WS:Apply()
        return true
    end
    b:SetScript("OnReceiveDrag", Take)
    b:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then
            getSet()[field] = nil
            paintAll()
            WS:Apply()
        else
            Take()
        end
    end)
    b:SetScript("OnEnter", function(self)
        W.SetBorder(self.edges, T.glow)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local set = getSet()
        if set[field] then
            GameTooltip:SetItemByID(set[field])
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Right-click to empty this slot", 0.6, 0.6, 0.6)
        else
            GameTooltip:AddLine(label, T.accent[1], T.accent[2], T.accent[3])
            GameTooltip:AddLine("Drop a weapon from your bags here", 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self) W.SetBorder(self.edges, T.border); GameTooltip:Hide() end)
    return b
end

-- "SHIFT-BUTTON4" -> "S-M4", like an action bar's key text
local function ShortKey(key)
    if not key or key == "" then return "" end
    local t = key:gsub("ALT%-", "A-"):gsub("CTRL%-", "C-"):gsub("SHIFT%-", "S-")
    t = t:gsub("BUTTON(%d+)", "M%1"):gsub("MOUSEWHEELUP", "MwU"):gsub("MOUSEWHEELDOWN", "MwD")
    t = t:gsub("NUMPAD", "N"):gsub("SPACE", "Spc")
    return t
end

BuildBox = function()
    local S, GAP, PAD, SEP = 28, 2, 4, 8
    -- a secure button that clicks the hidden swap button: works in combat, same as your key
    local f = CreateFrame("Button", "CysWeaponSwapBox", UIParent, "SecureActionButtonTemplate")
    box = f
    f:SetSize(PAD * 2 + (S * 2 + GAP) * 2 + SEP, S + PAD * 2)
    f:SetFrameStrata("MEDIUM")
    f:RegisterForClicks("AnyUp")
    f:SetAttribute("useOnKeyDown", false)
    f:SetAttribute("type1", "click")
    f:SetAttribute("clickbutton1", button)
    W.Texture(f, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.85 }):SetAllPoints()
    f.edges = W.Border(f, 1, T.line, "BORDER")

    -- one weapon icon (display only)
    local function Icon(parent)
        local i = CreateFrame("Frame", nil, parent)
        i:SetSize(S, S)
        W.Texture(i, "BACKGROUND", T.field):SetAllPoints()
        i.edges = W.Border(i, 1, T.border, "BORDER")
        i.tex = i:CreateTexture(nil, "ARTWORK")
        i.tex:SetPoint("TOPLEFT", 1, -1)
        i.tex:SetPoint("BOTTOMRIGHT", -1, 1)
        i.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        return i
    end

    local groups = {}
    for n, key in ipairs({ "a", "b" }) do
        local g = CreateFrame("Frame", nil, f)
        g:SetSize(S * 2 + GAP, S)
        g:SetPoint("LEFT", PAD + (n - 1) * (S * 2 + GAP + SEP), 0)
        g.key = key
        g.mh = Icon(g)
        g.mh:SetPoint("LEFT")
        g.oh = Icon(g)
        g.oh:SetPoint("LEFT", g.mh, "RIGHT", GAP, 0)
        -- a thin gold line under the set you wear
        g.mark = W.Texture(g, "OVERLAY", T.accent)
        g.mark:SetHeight(2)
        g.mark:SetPoint("TOPLEFT", g, "BOTTOMLEFT", 0, -1)
        g.mark:SetPoint("TOPRIGHT", g, "BOTTOMRIGHT", 0, -1)
        -- a short gold flash when this set goes on
        g.flash = W.Texture(g, "OVERLAY", { T.accent[1], T.accent[2], T.accent[3], 0.45 })
        g.flash:SetAllPoints()
        g.flash:SetBlendMode("ADD")
        g.flash:SetAlpha(0)
        local ag = g.flash:CreateAnimationGroup()
        local fade = ag:CreateAnimation("Alpha")
        fade:SetFromAlpha(1)
        fade:SetToAlpha(0)
        fade:SetDuration(0.45)
        g.flashAnim = ag
        groups[n] = g
    end
    -- a small divider between the two sets
    local div = W.Texture(f, "ARTWORK", T.line)
    div:SetSize(1, S - 8)
    div:SetPoint("LEFT", PAD + S * 2 + GAP + SEP / 2, 0)

    local overlay = CreateFrame("Frame", nil, f)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(f:GetFrameLevel() + 10)
    f.keyText = W.Text(overlay, 9, T.text, "RIGHT")
    f.keyText:SetPoint("TOPRIGHT", -3, -2)
    f.specText = W.Text(overlay, 8, T.dim, "LEFT")
    f.specText:SetPoint("BOTTOMLEFT", 3, 2)

    local function PaintIcon(i, id, ghostOf)
        local _, icon = ItemInfo(id or ghostOf)
        if icon then
            i.tex:SetTexture(icon)
            i.tex:Show()
            i.tex:SetDesaturated(ghostOf and true or false) -- the two-hander, greyed out in the off hand
            i.tex:SetAlpha(ghostOf and 0.35 or 1)
        else
            i.tex:Hide()
        end
    end

    local lastWorn
    function f:Paint()
        local sets = Sets()
        local worn = GetInventoryItemID("player", MH)
        local db = DB()
        for _, g in ipairs(groups) do
            local set = sets[g.key]
            PaintIcon(g.mh, set.mh)
            PaintIcon(g.oh, (not IsTwoHand(set.mh)) and set.oh or nil, IsTwoHand(set.mh) and set.mh or nil)
            local on = worn and set.mh == worn
            g:SetAlpha(on and 1 or (self:IsMouseOver() and 0.8 or 0.45))
            g.mark:SetShown(on and true or false)
            if on and lastWorn and lastWorn ~= worn then g.flashAnim:Stop(); g.flashAnim:Play() end
        end
        lastWorn = worn
        self.keyText:SetText(ShortKey(db.key))
        self.specText:SetText("T" .. ActiveSpec())
    end

    f:HookScript("OnClick", function(_, mouse)
        if mouse == "RightButton" and not InCombatLockdown() then CUI:OpenConfig("Weapon Swap") end
    end)
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f:SetScript("OnEnter", function(self)
        W.SetBorder(self.edges, T.glow)
        self:Paint()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Weapon Swap", T.accent[1], T.accent[2], T.accent[3])
        GameTooltip:AddLine("Talent " .. ActiveSpec() .. " sets", 0.7, 0.7, 0.7)
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Click", "Swap sets (works in combat)", 1, 1, 1, 0.8, 0.8, 0.8)
        GameTooltip:AddDoubleLine("Right-click", "Edit sets", 1, 1, 1, 0.8, 0.8, 0.8)
        local key = DB().key
        if key then GameTooltip:AddDoubleLine("Key", GetBindingText(key), 1, 1, 1, 0.8, 0.8, 0.8) end
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function(self) W.SetBorder(self.edges, T.line); GameTooltip:Hide(); self:Paint() end)

    f:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    f:SetScript("OnEvent", function(self) self:Paint() end)
    CUI:RegisterMovable(f, "weaponswap", "Weapon Swap", { point = "CENTER", x = -260, y = 70 })
    WS.PaintAll()
end

CUI:RegisterPage("Weapon Swap", function(page)
    local db = DB()
    local width = 480
    W.Header(page, "Weapon Swap", width):SetPoint("TOPLEFT", 0, -4)

    -- key
    local keyLabel = W.Text(page, 11, T.accent)
    keyLabel:SetPoint("TOPLEFT", 4, -40)
    keyLabel:SetText("Key:")
    local bind = W.Button(page, 170, 22, "", true)
    bind:SetPoint("LEFT", keyLabel, "RIGHT", 10, 0)
    local function ShowKey() bind:SetLabel(db.key and GetBindingText(db.key) or "Click to set a key") end
    ShowKey()
    local clearKey = W.Button(page, 70, 22, "Clear")
    clearKey:SetPoint("LEFT", bind, "RIGHT", 8, 0)
    clearKey:SetScript("OnClick", function() db.key = nil; WS:Apply(); ShowKey(); WS.PaintAll() end)
    local catcher = CreateFrame("Frame", nil, bind)
    catcher:SetAllPoints()
    catcher:Hide()
    local function Done(key)
        catcher:Hide()
        catcher:EnableKeyboard(false)
        if key then db.key = key; WS:Apply() end
        ShowKey()
        WS.PaintAll()
    end
    catcher:SetScript("OnKeyDown", function(_, key)
        if key == "ESCAPE" then Done(nil) return end
        if key:find("SHIFT") or key:find("CTRL") or key:find("ALT") then return end
        Done(WithModifiers(key))
    end)
    catcher:EnableMouse(true)
    catcher:SetScript("OnMouseDown", function(_, mouse)
        if MOUSE_KEYS[mouse] then Done(WithModifiers(MOUSE_KEYS[mouse])) end
    end)
    bind:SetScript("OnClick", function()
        if InCombatLockdown() then return end
        bind:SetLabel("Press a key... (Esc cancels)")
        catcher:Show()
        catcher:EnableKeyboard(true)
    end)

    -- which talent group these sets belong to (starts on the one you're in)
    local PaintAll = WS.PaintAll
    local view = ActiveSpec()
    local specLabel = W.Text(page, 11, T.accent)
    specLabel:SetPoint("TOPLEFT", 4, -80)
    specLabel:SetText("Spec:")
    local tabs = {}
    local function PaintTabs()
        local active = ActiveSpec()
        for g, t in ipairs(tabs) do
            t:SetPrimary(g == view)
            t:SetLabel("Talent " .. g .. (g == active and "  (active)" or ""))
        end
    end
    for g = 1, 2 do
        local t = W.Button(page, 120, 22, "Talent " .. g)
        t:SetPoint("LEFT", g == 1 and specLabel or tabs[1], "RIGHT", g == 1 and 10 or 8, 0)
        t:SetScript("OnClick", function() view = g; PaintTabs(); PaintAll() end)
        tabs[g] = t
    end
    PaintTabs()
    -- follow a spec change while the page is open
    local watch = CreateFrame("Frame", nil, page)
    pcall(watch.RegisterEvent, watch, "ACTIVE_TALENT_GROUP_CHANGED")
    watch:SetScript("OnEvent", function() view = ActiveSpec(); PaintTabs(); PaintAll() end)

    -- the two sets of the spec picked above
    local function SetRow(y, title, which)
        local get = function() return Sets(view)[which] end
        local t = W.Text(page, 12, T.accent)
        t:SetPoint("TOPLEFT", 4, y)
        t:SetText(title)
        local mh = Slot(page, get, "mh", "Main")
        mh:SetPoint("TOPLEFT", 4, y - 20)
        local oh = Slot(page, get, "oh", "Off")
        oh:SetPoint("LEFT", mh, "RIGHT", 8, 0)
        local wear = W.Button(page, 150, 22, "Use what I'm wearing")
        wear:SetPoint("LEFT", oh, "RIGHT", 16, 0)
        wear:SetScript("OnClick", function()
            local set = get()
            set.mh = GetInventoryItemID("player", MH)
            set.oh = not IsTwoHand(set.mh) and GetInventoryItemID("player", OH) or nil
            PaintAll()
            WS:Apply()
        end)
        local clear = W.Button(page, 60, 22, "Clear")
        clear:SetPoint("LEFT", wear, "RIGHT", 8, 0)
        clear:SetScript("OnClick", function() local set = get(); set.mh, set.oh = nil, nil; PaintAll(); WS:Apply() end)
    end
    SetRow(-112, "Set 1", "a")
    SetRow(-184, "Set 2", "b")
    PaintAll()

    local bx = W.Checkbox(page, "Show the weapon box on screen (move it in Layout mode)", function() return db.box end,
        function(on)
            db.box = on
            if InCombatLockdown() then UIErrorsFrame:AddMessage("The weapon box shows / hides when the fight ends.", 1, 0.8, 0.2) end
            WS.ShowBox()
        end)
    bx:SetPoint("TOPLEFT", 4, -252)
    local auto = W.Checkbox(page, "Put on Set 1 when I change spec", function() return db.autoSpec end,
        function(on) db.autoSpec = on end)
    auto:SetPoint("TOPLEFT", 4, -280)

    W.Notes(page, 4, -318, width, "", {
        "Every character has its own sets, and Talent 1 and Talent 2 each have their own Set 1 and Set 2. Pick a spec above to fill its sets; the key and the box always use the spec you're in.",
        "Fill each set: put on the weapons and click Use what I'm wearing, or drop weapons from your bags on the slots. Right-click a slot to empty it.",
        "Leave the off hand empty for a two-hander. Swapping to a two-hander needs a free bag slot for your shield or off-hand.",
        "Each press of the key puts on the other set. Works in combat. Weapons only (main and off hand).",
        "Two copies of the same one-hander (one in each hand) may not swap cleanly.",
        "The weapon box is a button: click it to swap (works in combat, same as the key). The set you wear is bright with a gold line under it; the other is dimmed. Your key shows in the corner, the spec in the other. Right-click it to open this page.",
    })
end)
