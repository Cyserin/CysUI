--------------------------------------------------------------------------------
-- Cys's UI - Weapon Swap
--
-- Two weapon sets (for example a one-hander + shield and a two-hander) and one key that swaps between
-- them. Weapons only: main hand and off hand. Works in combat.
--
-- How: a secure button runs the game's own /equipslot lines. Each press, a secure snippet looks at what you are
-- wearing (the game's own [equipped:...] check, which also works in a fight) and puts the other set's lines into the
-- button just before it runs. Two sets that can't be told apart that way (the same kinds of weapon in both) take turns.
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

-- Which set you are wearing: "a", "b" or nil. Both hands count: two sets often share the same main hand
-- (sword + sword and sword + shield).
local function Match(set, mh, oh)
    if not set.mh or set.mh ~= mh then return 0 end
    if IsTwoHand(set.mh) then return 2 end
    if not set.oh then return 1 end -- no off hand picked: fits with any, but a set that names it wins
    return set.oh == oh and 2 or 0
end
local function Worn()
    local sets = Sets()
    local mh, oh = GetInventoryItemID("player", MH), GetInventoryItemID("player", OH)
    local a, b = Match(sets.a, mh, oh), Match(sets.b, mh, oh)
    if a == 0 and b == 0 then return nil end
    return a >= b and "a" or "b"
end
WS.Worn = Worn

local button, header, keyOwner
local pending = false
local box -- the on-screen weapon box (declared up here so every function below sees the same one)

--------------------------------------------------------------------------------
-- Secure button
--------------------------------------------------------------------------------
local function MacroFor(set, other)
    if not set.mh then return "" end
    local main = format("/equipslot %d item:%d", MH, set.mh)
    if not set.oh or IsTwoHand(set.mh) then return main end
    local off = format("/equipslot %d item:%d", OH, set.oh)
    -- the same main hand in both sets: the off hand is the swap, so it goes first
    if other.mh == set.mh then return off .. "\n" .. main end
    return main .. "\n" .. off
end

-- the kinds of weapon in a set, in the game's own words ("Shields", "Two-Handed Axes"), main hand first
local function Kinds(set)
    local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local list, has = {}, {}
    for _, id in ipairs({ set.mh or 0, (not IsTwoHand(set.mh)) and set.oh or 0 }) do
        if f and id ~= 0 then
            local _, _, sub, _, _, class, subClass = f(id)
            -- "Miscellaneous" armor (held in the off hand) is also every ring and trinket: no use as a check
            if type(sub) == "string" and sub ~= "" and not sub:find("[%[%],;/:]") and not (class == 4 and subClass == 0) and not has[sub] then
                has[sub] = true
                list[#list + 1] = sub
            end
        end
    end
    return list, has
end

-- "[equipped:Shields] b; [equipped:One-Handed Swords] a; none", or nil when the two sets look the same to the game
local function WornCheck(sets)
    if not (sets.a.mh and sets.b.mh and SecureCmdOptionParse) then return nil end
    local la, ha = Kinds(sets.a)
    local lb, hb = Kinds(sets.b)
    local onlyA, onlyB
    for _, k in ipairs(la) do if not hb[k] then onlyA = k end end
    for _, k in ipairs(lb) do if not ha[k] then onlyB = k end end
    if not (onlyA or onlyB) then return nil end
    local text = ""
    if onlyB then text = text .. "[equipped:" .. onlyB .. "] b; " end
    if onlyA then text = text .. "[equipped:" .. onlyA .. "] a; " end
    if not onlyA and la[1] then text = text .. "[equipped:" .. la[1] .. "] a; " end
    if not onlyB and lb[1] then text = text .. "[equipped:" .. lb[1] .. "] b; " end
    text = text .. "none"
    -- only trusted when it agrees with what you are wearing right now
    local worn = Worn()
    if worn then
        local ok, says = pcall(SecureCmdOptionParse, text)
        if not ok or says ~= worn then return nil end
    end
    return text
end

-- out of combat: hand the button both sets, how to tell which one is on, and which one comes next
local boundKey
function WS:Apply()
    if not button then return end
    if InCombatLockdown() then pending = true; return end
    pending = false
    local db = DB()
    local sets = Sets()
    header:SetAttribute("cys-macro-a", MacroFor(sets.a, sets.b))
    header:SetAttribute("cys-macro-b", MacroFor(sets.b, sets.a))
    header:SetAttribute("cys-worn", WornCheck(sets))
    header:SetAttribute("cys-next", Worn() == "a" and "b" or "a")

    local key = db.key and db.key ~= "" and db.key or nil
    if key ~= boundKey then
        boundKey = key
        ClearOverrideBindings(keyOwner)
        if key then SetOverrideBindingClick(keyOwner, true, key, "CysWeaponSwapButton", "LeftButton") end
    end
end

-- runs on the key's button and on the on-screen box; owner = the header that holds the sets
local PRE_CLICK = [=[
    if button == "RightButton" then return end
    local check = owner:GetAttribute("cys-worn")
    local on = check and SecureCmdOptionParse(check)
    local nxt
    if on == "a" then nxt = "b"
    elseif on == "b" or on == "none" then nxt = "a"
    else nxt = owner:GetAttribute("cys-next") or "a" end
    local text = owner:GetAttribute("cys-macro-" .. nxt)
    if not text or text == "" then
        nxt = nxt == "a" and "b" or "a"
        text = owner:GetAttribute("cys-macro-" .. nxt)
        if not text or text == "" then return false end
    end
    self:SetAttribute("macrotext", text)
    owner:SetAttribute("cys-next", nxt == "a" and "b" or "a")
]=]

local function Build()
    button = CreateFrame("Button", "CysWeaponSwapButton", UIParent, "SecureActionButtonTemplate")
    button:SetSize(1, 1)
    button:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", -50, -50) -- off screen; only the key clicks it
    -- acts the moment the key goes down, like the action bars: letting go of Alt / Shift first can't lose the press
    button:RegisterForClicks("AnyDown")
    button:SetAttribute("useOnKeyDown", true)
    button:SetAttribute("type", "macro")
    button:SetAttribute("macrotext", "")
    header = CreateFrame("Frame", "CysWeaponSwapHeader", UIParent, "SecureHandlerBaseTemplate")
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
        elseif pending or arg1 == MH or arg1 == OH then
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
    if Worn() then return end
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
-- On-screen box: a small action button. Both sets side by side: the one you wear in color inside a gold frame, the
-- other grey with your key on it. Click it (in combat too) to swap. Drop a weapon on an icon to change that set.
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
    if WS.PaintTitles then WS.PaintTitles() end
end

-- the weapon, shield or off-hand item on your cursor, or nil
local function HeldItem()
    local kind, id = GetCursorInfo()
    if kind ~= "item" or type(id) ~= "number" then return nil end
    local loc = ItemInfo(id)
    if not (MH_TYPES[loc] or OH_TYPES[loc]) then return nil, true end
    return id, true, loc
end

-- Put what you hold into a set (the page's slots and the on-screen box both use this). It finds the right hand by
-- itself: a shield dropped on the main hand goes to the off hand. Returns true when there was an item to handle.
function WS.Drop(set, field)
    local id, any, loc = HeldItem()
    if not any then return false end
    if not id then
        UIErrorsFrame:AddMessage("Only weapons, shields and off-hand items go in a weapon set.", 1, 0.3, 0.3)
        return true
    end
    if InCombatLockdown() then
        UIErrorsFrame:AddMessage("Weapon sets can be changed after the fight.", 1, 0.8, 0.2)
        return true
    end
    if not (field == "mh" and MH_TYPES or OH_TYPES)[loc] then field = field == "mh" and "oh" or "mh" end
    set[field] = id
    if loc == "INVTYPE_2HWEAPON" then set.oh = nil
    elseif field == "oh" and IsTwoHand(set.mh) then set.mh = nil end -- no off hand beside a two-hander
    ClearCursor()
    WS:Apply()
    WS.PaintAll()
    return true
end

-- while you hold a weapon, every slot you can drop it on lights up
local holding = false
local cursor = CreateFrame("Frame")
pcall(cursor.RegisterEvent, cursor, "CURSOR_CHANGED")
pcall(cursor.RegisterEvent, cursor, "PLAYER_REGEN_DISABLED")
pcall(cursor.RegisterEvent, cursor, "PLAYER_REGEN_ENABLED")
function WS.CheckCursor()
    local now = HeldItem() ~= nil
    if now == holding then return end
    holding = now
    for _, s in ipairs(allSlots) do s:Light(now) end
    if box then box:Drops(now) end
end
cursor:SetScript("OnEvent", function() WS.CheckCursor() end)

-- a weapon slot: drop a weapon on it (or click while holding one), right-click to empty.
-- getSet() returns the set this slot edits right now (it changes with the spec), so slots never hold on
-- to one table.
local function Slot(page, getSet, field, label, size)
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

    function b:Light(on) W.SetBorder(self.edges, on and T.accent or T.border) end

    local function Take() return WS.Drop(getSet(), field) end
    b:SetScript("OnReceiveDrag", Take)
    b:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then
            getSet()[field] = nil
            WS:Apply()
            WS.PaintAll()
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
            GameTooltip:AddLine("Drop another weapon here to change it. Right-click to empty this slot.", 0.6, 0.6, 0.6)
        else
            GameTooltip:AddLine(label, T.accent[1], T.accent[2], T.accent[3])
            GameTooltip:AddLine("Drop a weapon from your bags here", 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self) self:Light(holding); GameTooltip:Hide() end)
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
    local S, GAP, PAD, SEP = 30, 2, 6, 12
    local GREY_TEXT = { 0.85, 0.85, 0.85 }
    -- a secure button with the same swap as your key: works in combat
    local f = CreateFrame("Button", "CysWeaponSwapBox", UIParent, "SecureActionButtonTemplate")
    box = f
    f:SetSize(PAD * 2 + (S * 2 + GAP) * 2 + SEP, S + PAD * 2)
    f:SetFrameStrata("MEDIUM")
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f:SetAttribute("useOnKeyDown", false)
    f:SetAttribute("*type1", "macro") -- "*": also with Alt, Ctrl or Shift held
    f:SetAttribute("macrotext", "")
    SecureHandlerWrapScript(f, "OnClick", header, PRE_CLICK)
    W.Texture(f, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.88 }):SetAllPoints()
    f.edges = W.Border(f, 1, T.line, "BORDER")

    -- one weapon icon (display only)
    local function Icon(parent)
        local i = CreateFrame("Frame", nil, parent)
        i:SetSize(S, S)
        W.Texture(i, "BACKGROUND", T.field):SetAllPoints()
        W.Border(i, 1, { 0, 0, 0, 1 }, "BORDER")
        i.tex = i:CreateTexture(nil, "ARTWORK")
        i.tex:SetPoint("TOPLEFT", 1, -1)
        i.tex:SetPoint("BOTTOMRIGHT", -1, 1)
        i.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        return i
    end

    local groups, drops = {}, {}
    for n, key in ipairs({ "a", "b" }) do
        local g = CreateFrame("Frame", nil, f)
        g:SetSize(S * 2 + GAP, S)
        g:SetPoint("LEFT", PAD + (n - 1) * (S * 2 + GAP + SEP), 0)
        g.key = key
        -- the set you wear: a gold frame around the pair and a soft gold wash behind it
        local frame = CreateFrame("Frame", nil, g)
        frame:SetPoint("TOPLEFT", -4, 4)
        frame:SetPoint("BOTTOMRIGHT", 4, -4)
        frame:SetFrameLevel(g:GetFrameLevel())
        W.Texture(frame, "BACKGROUND", { T.accent[1], T.accent[2], T.accent[3], 0.22 }):SetAllPoints()
        W.Border(frame, 2, T.accent, "BORDER")
        g.worn = frame
        g.mh = Icon(g)
        g.mh:SetPoint("LEFT")
        g.oh = Icon(g)
        g.oh:SetPoint("LEFT", g.mh, "RIGHT", GAP, 0)
        local over = CreateFrame("Frame", nil, g)
        over:SetAllPoints()
        over:SetFrameLevel(g:GetFrameLevel() + 5)
        g.shade = W.Texture(over, "BACKGROUND", { 0, 0, 0, 0.45 }) -- over the set you are not wearing
        g.shade:SetAllPoints()
        g.keyText = over:CreateFontString(nil, "OVERLAY")
        g.keyText:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "OUTLINE")
        g.keyText:SetTextColor(GREY_TEXT[1], GREY_TEXT[2], GREY_TEXT[3])
        g.keyText:SetPoint("CENTER", 0, 0)
        -- a short gold flash when this set goes on
        g.flash = W.Texture(over, "OVERLAY", { T.accent[1], T.accent[2], T.accent[3], 0.45 })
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

        -- a drop spot over each icon, there only while you hold a weapon (so a click never swaps by accident then)
        for _, field in ipairs({ "mh", "oh" }) do
            local d = CreateFrame("Button", nil, f)
            d:SetAllPoints(g[field])
            d:SetFrameLevel(f:GetFrameLevel() + 20)
            d:RegisterForClicks("LeftButtonUp")
            d.fill = W.Texture(d, "ARTWORK", { T.accent[1], T.accent[2], T.accent[3], 0.4 })
            d.fill:SetAllPoints()
            d.fill:SetAlpha(0.35)
            W.Border(d, 2, T.accent, "OVERLAY")
            local function Take() WS.Drop(Sets()[key], field) end
            d:SetScript("OnReceiveDrag", Take)
            d:SetScript("OnClick", Take)
            d:SetScript("OnEnter", function(self)
                self.fill:SetAlpha(1)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine(format("Set %d, %s", n, field == "mh" and "main hand" or "off hand"), T.accent[1], T.accent[2], T.accent[3])
                GameTooltip:AddLine("Drop it here", 1, 1, 1)
                GameTooltip:Show()
            end)
            d:SetScript("OnLeave", function(self) self.fill:SetAlpha(0.35); GameTooltip:Hide() end)
            d:Hide()
            drops[#drops + 1] = d
        end
    end
    function f:Drops(on) for _, d in ipairs(drops) do d:SetShown(on) end end

    local function PaintIcon(i, id, worn, ghost)
        local _, icon = ItemInfo(id)
        if icon then
            i.tex:SetTexture(icon)
            i.tex:SetDesaturated(ghost or not worn)
            i.tex:SetAlpha(ghost and 0.35 or 1) -- the two-hander, faint in the off hand
            i.tex:Show()
        else
            i.tex:Hide()
        end
    end

    local last
    function f:Paint()
        local sets, worn = Sets(), Worn()
        local key = ShortKey(DB().key)
        local nxt = worn == "a" and "b" or "a"
        for _, g in ipairs(groups) do
            local set = sets[g.key]
            local on = g.key == worn
            local two = IsTwoHand(set.mh)
            PaintIcon(g.mh, set.mh, on)
            PaintIcon(g.oh, two and set.mh or set.oh, on, two)
            g.worn:SetShown(on)
            g.shade:SetShown(not on)
            g.keyText:SetText(g.key == nxt and set.mh and key or "")
            if on and last and last ~= worn then g.flashAnim:Stop(); g.flashAnim:Play() end
        end
        last = worn or last
    end

    f:HookScript("OnClick", function(_, mouse)
        if mouse == "RightButton" and not InCombatLockdown() then CUI:OpenConfig("Weapon Swap") end
    end)
    f:SetScript("OnEnter", function(self)
        W.SetBorder(self.edges, T.glow)
        WS.CheckCursor()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Weapon Swap", T.accent[1], T.accent[2], T.accent[3])
        local worn = Worn()
        GameTooltip:AddLine("Talent " .. ActiveSpec() .. (worn == "a" and ", wearing Set 1" or worn == "b" and ", wearing Set 2" or ", wearing neither set"), 0.7, 0.7, 0.7)
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Click", "Swap sets (works in combat)", 1, 1, 1, 0.8, 0.8, 0.8)
        GameTooltip:AddDoubleLine("Drop a weapon", "Put it in that set", 1, 1, 1, 0.8, 0.8, 0.8)
        GameTooltip:AddDoubleLine("Right-click", "Open the settings", 1, 1, 1, 0.8, 0.8, 0.8)
        local key = DB().key
        if key then GameTooltip:AddDoubleLine("Key", GetBindingText(key), 1, 1, 1, 0.8, 0.8, 0.8) end
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function(self) W.SetBorder(self.edges, T.line); GameTooltip:Hide() end)

    f:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
    f:SetScript("OnEvent", function(_, event)
        WS.PaintAll()
        -- your talent group and gear can be known a moment after a loading screen
        if event == "PLAYER_ENTERING_WORLD" then
            for _, s in ipairs({ 1, 4 }) do C_Timer.After(s, function() WS:Apply(); WS.PaintAll() end) end
        end
    end)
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
    local titles = {}
    WS.PaintTitles = function()
        local worn = view == ActiveSpec() and Worn() or nil
        for _, t in ipairs(titles) do
            t.text:SetText(t.title .. (t.which == worn and "   |cFF4FD66Bwearing it now|r" or ""))
        end
    end
    local function SetRow(y, title, which)
        local get = function() return Sets(view)[which] end
        local t = W.Text(page, 12, T.accent)
        t:SetPoint("TOPLEFT", 4, y)
        titles[#titles + 1] = { text = t, title = title, which = which }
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
            WS:Apply()
            PaintAll()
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
        "Each press of the key puts on the other set, in combat too. Both sets can share a weapon, like sword and sword / sword and shield.",
        "Two copies of the same one-hander (one in each hand) may not swap cleanly.",
        "The weapon box: the set you wear is in color inside a gold frame, the other is grey with your key on it. Click it to swap, drop a weapon on an icon to change that set, right-click it to open this page.",
    })
end)
