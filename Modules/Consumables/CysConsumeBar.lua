--------------------------------------------------------------------------------
-- Cys's UI - Consumable Bar
--
-- A movable bar with one button per consumable buff (food, weapon stones / oils, flask, each elixir type,
-- special and Blasted Lands buffs) and a second row for combat items (potions, healthstones, explosives).
-- Each button uses the best item you carry for it (list: CysConsumeBarData.lua), shows how many you have,
-- turns gold-edged when that buff is missing and dims with the time left while it's up.
-- Right-click a button to pick which item it uses (saved per character); "Auto" goes back to the best.
--
-- Clicks work in combat; which item a button uses can only change out of combat (like the Consumables macros).
-- On WoW Forever your own buffs can be locked in combat: the bar then keeps what it last read and counts down.
-- Part of the Consumables module. Settings: /cui -> Consumables. Move it in /cui layout.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local floor, max, min = math.floor, math.max, math.min
local Plain = (CysUICompat and CysUICompat.Plain) or function(v) return v end

local CB = {}
CUI.ConsumeBar = CB

local DEFAULTS = {
    enabled = true,
    show = "instance",   -- always / group / instance / raid
    empty = "hide",      -- hide / show: buttons for things you don't carry
    combatRow = "below", -- below / right / off
    size = 32,
    perRow = 20,         -- buttons per row before wrapping (each row group wraps on its own)
    timers = true,       -- time left on active buffs
    labels = "under",    -- under / on / off: short name (Str, Agi, MH...) per button
    pins = {},           -- [name - realm] = { [category key] = item name }
    learned = {},        -- [item name] = { n = buff name, id = spell ID } read from the item's own spell
}

local function DB()
    CysUIDB = CysUIDB or {}
    CysUIDB.consumables = CysUIDB.consumables or {}
    local c = CysUIDB.consumables
    c.bar = c.bar or {}
    local db = c.bar
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = (type(v) == "table") and {} or v end
    end
    return db
end
CB.DB = DB

local function CharKey() return (UnitName("player") or "?") .. " - " .. (GetRealmName() or "?") end
local function Pins()
    local db = DB()
    local k = CharKey()
    db.pins[k] = db.pins[k] or {}
    return db.pins[k]
end

--------------------------------------------------------------------------------
-- The item list (strings become { name = ... } once)
--------------------------------------------------------------------------------
local CATS
local function Cats()
    if CATS then return CATS end
    CATS = {}
    local seen = {}
    for _, cat in ipairs(CUI.ConsumeBarData or {}) do
        local items = {}
        for _, it in ipairs(cat.items or {}) do
            if type(it) == "string" then items[#items + 1] = { name = it }
            elseif type(it) == "table" then
                -- shared lists (the weapon list) are normalized once
                if not seen[it] then it.name = it.name or it[1]; seen[it] = true end
                items[#items + 1] = it
            end
        end
        cat.list = items
        CATS[#CATS + 1] = cat
    end
    return CATS
end

--------------------------------------------------------------------------------
-- Bags
--------------------------------------------------------------------------------
local Cn = C_Container
local NumSlots = (Cn and Cn.GetContainerNumSlots) or GetContainerNumSlots
local BagItemID = (Cn and Cn.GetContainerItemID) or GetContainerItemID
local BagLink = (Cn and Cn.GetContainerItemLink) or GetContainerItemLink
local ItemCD = (Cn and Cn.GetItemCooldown) or GetItemCooldown
local InstantInfo = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local ItemSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
local ItemIcon = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
local IsUsable = (C_Item and C_Item.IsUsableItem) or IsUsableItem
local LAST_BAG = NUM_BAG_SLOTS or 4

local carried = {} -- item name -> { id, count }

local function ScanBags()
    wipe(carried)
    for bag = 0, LAST_BAG do
        for s = 1, (NumSlots(bag) or 0) do
            local link = BagLink(bag, s)
            local name = link and link:match("%[(.-)%]")
            if name and not carried[name] then
                carried[name] = { id = BagItemID(bag, s) }
            end
        end
    end
    for _, c in pairs(carried) do c.count = (c.id and GetItemCount(c.id)) or 0 end
end

local function FindInBags(id)
    for bag = 0, LAST_BAG do
        for s = 1, (NumSlots(bag) or 0) do
            if BagItemID(bag, s) == id then return bag, s end
        end
    end
end

local function Usable(id)
    if not IsUsable then return true end
    local ok, usable = pcall(IsUsable, id)
    if not ok then return true end
    return Plain(usable) ~= false
end

-- remember which buff each carried item gives (its own Use: spell), so it is recognized after the last one is used
local function Learn()
    local learned = DB().learned
    for _, cat in ipairs(Cats()) do
        if cat.row == "buff" and not cat.weapon and cat.key ~= "food" then
            for _, it in ipairs(cat.list) do
                local c = carried[it.name]
                if c and c.id and ItemSpell then
                    local ok, sn, sid = pcall(ItemSpell, c.id)
                    sn, sid = ok and Plain(sn), ok and Plain(sid)
                    if sn then learned[it.name] = { n = sn, id = sid } end
                end
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Your buffs
--------------------------------------------------------------------------------
local byName, byId = {}, {} -- buff name / spell ID -> expiration time (0 = no end)
local auraRead = false

local function ReadAuras()
    local names, ids, locked = {}, {}, false
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex and CysUICompat and CysUICompat.AuraEntry then
        for i = 1, 40 do
            local a = CysUICompat.AuraEntry("player", i, "HELPFUL")
            if not a then break end
            if a.locked then locked = true
            else
                names[a.name] = a.expirationTime or 0
                if a.spellId then ids[a.spellId] = a.expirationTime or 0 end
            end
        end
    elseif UnitBuff then
        for i = 1, 40 do
            local name, _, _, _, _, exp, _, _, _, sid = UnitBuff("player", i)
            if not name then break end
            names[name] = exp or 0
            if sid then ids[sid] = exp or 0 end
        end
    end
    -- in combat Forever can lock your buffs: keep the last good read (times keep counting down)
    if locked and auraRead then return end
    byName, byId, auraRead = names, ids, true
end

local function Live(exp)
    if exp == nil then return nil end
    if exp == 0 or exp > GetTime() then return exp end
end

-- expiration of the buff this item gives, or nil when it isn't up
local function ItemUp(it)
    local e = Live(it.aura and byName[it.aura]) or Live(byName[it.name])
    if e then return e end
    local L = DB().learned[it.name]
    if L then return Live(L.id and byId[L.id]) or Live(L.n and byName[L.n]) end
end

local function WeaponUp(slot)
    if not GetWeaponEnchantInfo then return false end
    local ok, hasMH, mhExp, _, _, hasOH, ohExp = pcall(GetWeaponEnchantInfo)
    if not ok then return false end
    local has, ms
    if slot == 16 then has, ms = Plain(hasMH), Plain(mhExp) else has, ms = Plain(hasOH), Plain(ohExp) end
    if not has then return false end
    return true, ms and (GetTime() + ms / 1000) or 0
end

-- is this category's buff up? true + expiration
local function CategoryUp(cat)
    if cat.weapon then return WeaponUp(cat.weapon) end
    for _, n in ipairs(cat.auras or {}) do
        local e = Live(byName[n])
        if e then return true, e end
    end
    for _, it in ipairs(cat.list) do
        local e = ItemUp(it)
        if e then return true, e end
    end
    return false
end

--------------------------------------------------------------------------------
-- Picking the item for each button
--------------------------------------------------------------------------------
local ROLE = { WARRIOR = "phys", ROGUE = "phys", HUNTER = "phys", MAGE = "caster", PRIEST = "caster", WARLOCK = "caster" }
local SHARP = { [0] = true, [1] = true, [6] = true, [7] = true, [8] = true, [15] = true }
local BLUNT = { [4] = true, [5] = true, [10] = true, [13] = true }
local RANGED = { [2] = true, [3] = true, [16] = true, [18] = true, [19] = true }

-- "sharp" / "blunt" / "other" for a melee weapon in that slot, nil for none (or a shield, off-hand item, wand)
local function WeaponKind(slot)
    local id = GetInventoryItemID("player", slot)
    if not id then return nil end
    local _, _, _, _, _, classID, subID = InstantInfo(id)
    if classID ~= 2 or RANGED[subID] then return nil end
    return SHARP[subID] and "sharp" or (BLUNT[subID] and "blunt") or "other"
end

local function UsesMana()
    local mx = UnitPowerMax and Plain(UnitPowerMax("player", 0))
    return type(mx) == "number" and mx > 0
end

-- does this category apply to this character at all?
local function Applies(cat, role)
    if #cat.list == 0 then return false end
    if cat.mana and not UsesMana() then return false end
    if cat.classes then
        local _, class = UnitClass("player")
        if not cat.classes[class] then return false end
    end
    if cat.weapon and not WeaponKind(cat.weapon) then return false end
    if role then
        for _, it in ipairs(cat.list) do
            if not it["for"] or it["for"] == role then return true end
        end
        return false
    end
    return true
end

local function Fits(it, cat)
    local c = carried[it.name]
    if not (c and c.id and (c.count or 0) > 0) then return nil end
    if cat.weapon and it.weapon then
        local kind = WeaponKind(cat.weapon)
        if kind ~= it.weapon then return nil end
    end
    if not Usable(c.id) then return nil end
    return c
end

-- the item a button uses: your pin, else the first fitting item (other role's items only if nothing else)
-- each-mode: the first one whose buff isn't up; when all are up, the one running out first (allUp = true)
local function Pick(cat, role)
    local pin = Pins()[cat.key]
    if pin then
        for _, it in ipairs(cat.list) do
            if it.name == pin and Fits(it, cat) then
                if cat.mode == "each" then local e = ItemUp(it) return it, e ~= nil, e end
                return it
            end
        end
    end
    if cat.mode == "each" then
        local soonest, soonestExp
        for _, it in ipairs(cat.list) do
            if Fits(it, cat) and not (role and it["for"] and it["for"] ~= role) then
                local e = ItemUp(it)
                if not e then return it, false end
                if not soonest or (e ~= 0 and (soonestExp == 0 or e < soonestExp)) then soonest, soonestExp = it, e end
            end
        end
        return soonest, soonest ~= nil, soonestExp
    end
    local other
    for _, it in ipairs(cat.list) do
        if Fits(it, cat) then
            if role and it["for"] and it["for"] ~= role then other = other or it
            else return it end
        end
    end
    return other
end

--------------------------------------------------------------------------------
-- Buttons
--------------------------------------------------------------------------------
local bar
local buttons = {}   -- [category key] = button
local shown = {}     -- buttons on the bar now, in order
local pending = false
local menu

local function TimeText(left)
    if left >= 3600 then return format("%dh", floor(left / 3600 + 0.5)) end
    if left >= 60 then return format("%dm", floor(left / 60 + 0.5)) end
    return format("%d", floor(left + 0.5))
end

local function Paint()
    if not bar then return end
    local db = DB()
    for _, b in ipairs(shown) do
        local cat, id = b.cat, b.pickId
        local count = id and (GetItemCount(id) or 0) or 0
        b.icon:SetTexture((id and ItemIcon and ItemIcon(id)) or cat.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        b.icon:SetDesaturated(count == 0)
        b.count:SetText((id and count > 0) and tostring(count) or "")
        local up, exp = false, nil
        if cat.row == "buff" then
            if cat.mode == "each" then
                exp = b.pickItem and ItemUp(b.pickItem)
                up = exp ~= nil
            else
                up, exp = CategoryUp(cat)
            end
        end
        local missing = cat.row == "buff" and count > 0 and not up
        b.missing = missing
        W.SetBorder(b.edges, (b.hot or missing) and T.glow or T.line)
        b.icon:SetAlpha(up and 0.4 or 1)
        if up and db.timers and exp and exp > 0 then b.timer:SetText(TimeText(exp - GetTime())) else b.timer:SetText("") end
        if cat.row == "combat" and id and ItemCD then
            local ok, start, dur = pcall(ItemCD, id)
            start, dur = ok and Plain(start), ok and Plain(dur)
            pcall(b.cd.SetCooldown, b.cd, start or 0, dur or 0)
        else
            if b.cd.Clear then b.cd:Clear() else pcall(b.cd.SetCooldown, b.cd, 0, 0) end
        end
    end
end
CB.Paint = Paint

local function ShowTooltip(b)
    local cat = b.cat
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    local bag, slot = b.pickId and FindInBags(b.pickId)
    if bag then GameTooltip:SetBagItem(bag, slot)
    else
        GameTooltip:SetText(cat.label, 1, 1, 1)
        GameTooltip:AddLine("Nothing for this in your bags", T.dim[1], T.dim[2], T.dim[3])
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(cat.label .. (Pins()[cat.key] and "  (your pick)" or ""), T.accent[1], T.accent[2], T.accent[3])
    if cat.row == "buff" and b.pickId then
        local up, exp
        if cat.mode == "each" then exp = b.pickItem and ItemUp(b.pickItem); up = exp ~= nil
        else up, exp = CategoryUp(cat) end
        if up then
            GameTooltip:AddLine((exp and exp > 0) and ("Up: " .. TimeText(exp - GetTime()) .. " left") or "Up", T.green[1], T.green[2], T.green[3])
        else
            GameTooltip:AddLine("Missing", 1, 0.82, 0)
        end
    end
    GameTooltip:AddLine("Right-click: choose the item", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

--------------------------------------------------------------------------------
-- Right-click list: pick the item a button uses
--------------------------------------------------------------------------------
local menuButtons = {}
local hideAt

local function BuildMenu()
    if menu then return end
    menu = CreateFrame("Frame", "CysConsumeBarMenu", UIParent)
    menu:SetFrameStrata("DIALOG")
    menu:SetClampedToScreen(true)
    W.Texture(menu, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.94 }):SetAllPoints()
    W.Border(menu, 1, T.border, "BORDER")
    menu.title = W.Text(menu, 11, T.accent)
    menu.title:SetPoint("TOPLEFT", 6, -6)
    menu.auto = W.Button(menu, 60, 20, "Auto")
    menu.auto:SetPoint("TOPRIGHT", -4, -4)
    menu.auto:SetScript("OnClick", function()
        Pins()[menu.cat.key] = nil
        menu:Hide()
        CB.Rebuild()
    end)
    menu.empty = W.Text(menu, 11, T.dim)
    menu.empty:SetText("Nothing else in your bags for this")
    menu:Hide()
    menu:SetScript("OnUpdate", function(self)
        if self:IsMouseOver() or (self.owner and self.owner:IsMouseOver()) then hideAt = nil return end
        hideAt = hideAt or (GetTime() + 0.6)
        if GetTime() >= hideAt then self:Hide() end
    end)
    menu:SetScript("OnHide", function() hideAt = nil end)
end

local function MenuButton(i)
    local b = CreateFrame("Button", nil, menu)
    W.Texture(b, "BACKGROUND", T.field):SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.edges = W.Border(b, 1, T.line, "OVERLAY")
    b.count = b:CreateFontString(nil, "OVERLAY")
    b.count:SetFont(CysUICompat.Font(), CysUICompat.FontSize(10), "OUTLINE")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b:SetScript("OnClick", function(self)
        Pins()[menu.cat.key] = self.itemName
        menu:Hide()
        if InCombatLockdown() then UIErrorsFrame:AddMessage("Consumable bar: changes after the fight", 1, 0.82, 0) end
        CB.Rebuild()
    end)
    b:SetScript("OnEnter", function(self)
        W.SetBorder(self.edges, T.glow)
        local bag, slot = FindInBags(self.itemId)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if bag then GameTooltip:SetBagItem(bag, slot) else GameTooltip:SetText(self.itemName, 1, 1, 1) end
        GameTooltip:AddLine("Click: use this on the button", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self)
        W.SetBorder(self.edges, self.current and T.glow or T.line)
        GameTooltip:Hide()
    end)
    menuButtons[i] = b
    return b
end

local function OpenMenu(owner)
    BuildMenu()
    local cat = owner.cat
    menu.cat, menu.owner = cat, owner
    menu.title:SetText(cat.label)
    ScanBags()
    local list = {}
    for _, it in ipairs(cat.list) do
        local c = Fits(it, cat)
        if c then list[#list + 1] = { name = it.name, id = c.id, count = c.count } end
    end
    local S, GAP, PAD, TOP = 30, 3, 5, 28
    local perRow = max(1, min(6, #list))
    for i, e in ipairs(list) do
        local b = menuButtons[i] or MenuButton(i)
        b:SetSize(S, S)
        b:ClearAllPoints()
        local col, row = (i - 1) % perRow, floor((i - 1) / perRow)
        b:SetPoint("TOPLEFT", PAD + col * (S + GAP), -TOP - row * (S + GAP))
        b.itemName, b.itemId = e.name, e.id
        b.icon:SetTexture(ItemIcon and ItemIcon(e.id))
        b.count:SetText(e.count > 1 and e.count or "")
        b.current = owner.pickItem and owner.pickItem.name == e.name
        W.SetBorder(b.edges, b.current and T.glow or T.line)
        b:Show()
    end
    for i = #list + 1, #menuButtons do menuButtons[i]:Hide() end
    menu.empty:ClearAllPoints()
    menu.empty:SetPoint("TOPLEFT", PAD + 1, -TOP - 2)
    menu.empty:SetShown(#list == 0)
    local rows = max(1, math.ceil(#list / perRow))
    local w = (#list == 0) and 210 or max(150, PAD * 2 + perRow * S + (perRow - 1) * GAP)
    menu:SetSize(w, TOP + rows * (S + GAP) + PAD)
    menu:ClearAllPoints()
    local _, y = owner:GetCenter()
    if y and y > UIParent:GetHeight() * 0.6 then menu:SetPoint("TOP", owner, "BOTTOM", 0, -3)
    else menu:SetPoint("BOTTOM", owner, "TOP", 0, 3) end
    hideAt = nil
    menu:Show()
end

local function MakeButton(cat)
    local b = CreateFrame("Button", "CysConsumeBarButton_" .. cat.key, bar, "SecureActionButtonTemplate")
    b:RegisterForClicks("AnyUp")
    b:SetAttribute("useOnKeyDown", false)
    b.cat = cat
    W.Texture(b, "BACKGROUND", T.field):SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetPoint("TOPLEFT", 1, -1)
    b.cd:SetPoint("BOTTOMRIGHT", -1, 1)
    if b.cd.SetDrawEdge then b.cd:SetDrawEdge(false) end
    local top = CreateFrame("Frame", nil, b)
    top:SetAllPoints()
    top:SetFrameLevel(b.cd:GetFrameLevel() + 2)
    b.count = top:CreateFontString(nil, "OVERLAY")
    b.count:SetFont(CysUICompat.Font(), CysUICompat.FontSize(10), "OUTLINE")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b.timer = top:CreateFontString(nil, "OVERLAY")
    b.timer:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "OUTLINE")
    b.timer:SetPoint("CENTER", 0, 1)
    b.timer:SetTextColor(1, 1, 1)
    b.label = top:CreateFontString(nil, "OVERLAY")
    b.label:SetFont(CysUICompat.Font(), CysUICompat.FontSize(9), "OUTLINE")
    b.label:SetText(cat.short or "")
    b.edges = W.Border(b, 1, T.line, "OVERLAY")
    b:SetScript("OnEnter", function(self)
        self.hot = true
        W.SetBorder(self.edges, T.glow)
        ShowTooltip(self)
    end)
    b:SetScript("OnLeave", function(self)
        self.hot = false
        W.SetBorder(self.edges, self.missing and T.glow or T.line)
        GameTooltip:Hide()
    end)
    b:HookScript("OnClick", function(self, mouse)
        if mouse == "RightButton" then
            if menu and menu:IsShown() and menu.owner == self then menu:Hide() else OpenMenu(self) end
        end
    end)
    buttons[cat.key] = b
    return b
end

--------------------------------------------------------------------------------
-- Building the bar (out of combat only)
--------------------------------------------------------------------------------
local function WantShown()
    local db = DB()
    if not db.enabled or #shown == 0 then return false end
    local s = db.show
    if s == "always" then return true end
    if s == "group" then return IsInGroup() end
    local inside, kind = IsInInstance()
    if s == "raid" then return inside and kind == "raid" end
    return inside and (kind == "party" or kind == "raid")
end

local function Layout()
    local db = DB()
    local S, GAP, PAD = db.size, 3, 3
    local buffs, combat = {}, {}
    for _, b in ipairs(shown) do
        if b.cat.row == "combat" then combat[#combat + 1] = b else buffs[#buffs + 1] = b end
    end
    local LH = (db.labels == "under") and 11 or 0 -- room for the label under each row
    for _, b in ipairs(shown) do
        b:SetSize(S, S)
        b:ClearAllPoints()
        b.label:ClearAllPoints()
        if db.labels == "under" then
            b.label:SetPoint("TOP", b, "BOTTOM", 0, -1)
            b.label:SetTextColor(T.dim[1], T.dim[2], T.dim[3])
        else
            b.label:SetPoint("TOP", b, "TOP", 0, -2)
            b.label:SetTextColor(1, 1, 1)
        end
        b.label:SetShown(db.labels ~= "off")
    end
    local per = max(1, db.perRow or 20)
    -- lay a group out as a grid of `per` columns starting at (x0, y0); returns its width and height
    local function Grid(list, x0, y0)
        if #list == 0 then return 0, 0 end
        for i, b in ipairs(list) do
            local col, row = (i - 1) % per, floor((i - 1) / per)
            b:SetPoint("TOPLEFT", x0 + col * (S + GAP), y0 - row * (S + GAP + LH))
        end
        local cols, rows = min(#list, per), math.ceil(#list / per)
        return cols * S + (cols - 1) * GAP, rows * (S + LH) + (rows - 1) * GAP
    end
    local w, h
    if db.combatRow == "right" then
        local bw, bh = Grid(buffs, PAD, -PAD)
        local cx = PAD + bw + ((bw > 0 and #combat > 0) and GAP * 4 or 0)
        local cw, ch = Grid(combat, cx, -PAD)
        w, h = max(S, cx - PAD + cw) + PAD * 2, max(S, bh, ch) + PAD * 2
    else
        local bw, bh = Grid(buffs, PAD, -PAD)
        local cy = -PAD - bh - ((bh > 0 and #combat > 0) and GAP * 3 or 0)
        local cw, ch = Grid(combat, PAD, cy)
        w, h = max(S, bw, cw) + PAD * 2, max(S, -cy - PAD + ch) + PAD * 2
    end
    bar:SetSize(w, h)
    if CUI.movers and CUI.movers.consumebar then CUI:ApplyLayout("consumebar") end
end

function CB.Rebuild()
    if not bar then return end
    if InCombatLockdown() then pending = true; ScanBags(); Paint(); return end
    pending = false
    local db = DB()
    ScanBags()
    Learn()
    ReadAuras()
    local _, class = UnitClass("player")
    local role = ROLE[class]
    wipe(shown)
    for _, cat in ipairs(Cats()) do
        local b = buttons[cat.key]
        local want = db.enabled and Applies(cat, role) and not (cat.row == "combat" and db.combatRow == "off")
        local it
        if want then
            it = Pick(cat, role)
            if not it and db.empty ~= "show" then want = false end
        end
        if want then
            b = b or MakeButton(cat)
            local c = it and carried[it.name]
            b.pickItem, b.pickId = it, c and c.id
            if b.pickId then
                local macro = "/use item:" .. b.pickId
                if cat.weapon then macro = macro .. "\n/use " .. cat.weapon end
                b:SetAttribute("*type1", "macro")
                b:SetAttribute("*macrotext1", macro)
            else
                b:SetAttribute("*type1", nil)
                b:SetAttribute("*macrotext1", nil)
            end
            shown[#shown + 1] = b
            b:Show()
        elseif b then
            b.pickItem, b.pickId = nil, nil
            b:SetAttribute("*type1", nil)
            b:Hide()
        end
    end
    Layout()
    bar:SetShown(WantShown())
    Paint()
end

local queued = false
local function Queue()
    if queued then return end
    queued = true
    C_Timer.After(0.3, function() queued = false; CB.Rebuild() end)
end

local function Build()
    if bar then return end
    bar = CreateFrame("Frame", "CysConsumeBar", UIParent)
    CB.bar = bar
    bar:SetSize(DB().size + 6, DB().size + 6)
    bar:SetPoint("CENTER", UIParent, "CENTER", 0, -170)
    W.Texture(bar, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.75 }):SetAllPoints()
    W.Border(bar, 1, T.line, "BORDER")
    CUI:RegisterMovable(bar, "consumebar", "Consumable Bar", { point = "CENTER", x = 0, y = -170 })

    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "BAG_UPDATE_COOLDOWN", "PLAYER_EQUIPMENT_CHANGED",
                         "PLAYER_REGEN_ENABLED", "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE", "PLAYER_LEVEL_UP",
                         "GET_ITEM_INFO_RECEIVED" }) do
        pcall(ev.RegisterEvent, ev, e)
    end
    pcall(ev.RegisterUnitEvent, ev, "UNIT_AURA", "player")
    pcall(ev.RegisterUnitEvent, ev, "UNIT_INVENTORY_CHANGED", "player")
    ev:SetScript("OnEvent", function(_, event)
        if event == "BAG_UPDATE_COOLDOWN" then Paint() return end
        if event == "UNIT_AURA" then
            ReadAuras()
            if InCombatLockdown() then Paint() else Queue() end
            return
        end
        if event == "PLAYER_REGEN_ENABLED" then ReadAuras(); CB.Rebuild() return end
        if event == "GET_ITEM_INFO_RECEIVED" and InCombatLockdown() then return end
        Queue()
    end)
    C_Timer.NewTicker(1, Paint)
    CB.Rebuild()
end

-- called by the Consumables module when it loads, and by the settings switch
function CB.Enable()
    DB()
    if not DB().enabled then
        if bar then CB.Rebuild() end
        return
    end
    if bar then CB.Rebuild() return end
    if InCombatLockdown() then
        local f = CreateFrame("Frame")
        f:RegisterEvent("PLAYER_REGEN_ENABLED")
        f:SetScript("OnEvent", function(self) self:UnregisterAllEvents(); Build() end)
    else
        Build()
    end
end

--------------------------------------------------------------------------------
-- Settings (drawn on the Consumables page). Returns the next y.
--------------------------------------------------------------------------------
function CB.Settings(page, y, width)
    local db = DB()
    W.Header(page, "Consumable bar", width):SetPoint("TOPLEFT", 0, y); y = y - 28
    W.Checkbox(page, "Show the consumable bar", function() return db.enabled end, function(on)
        db.enabled = on
        CB.Enable()
    end):SetPoint("TOPLEFT", 4, y); y = y - 30
    W.Dropdown(page, 300, {
        { "always", "Show: Always" },
        { "group", "Show: In a group" },
        { "instance", "Show: In dungeons and raids" },
        { "raid", "Show: In raids only" },
    }, function() return db.show end, function(v) db.show = v; CB.Rebuild() end):SetPoint("TOPLEFT", 4, y); y = y - 32
    W.Dropdown(page, 300, {
        { "hide", "Things I don't carry: Hide" },
        { "show", "Things I don't carry: Show greyed" },
    }, function() return db.empty end, function(v) db.empty = v; CB.Rebuild() end):SetPoint("TOPLEFT", 4, y); y = y - 32
    W.Dropdown(page, 300, {
        { "below", "Combat row: Below the buffs" },
        { "right", "Combat row: Beside the buffs" },
        { "off", "Combat row: Off" },
    }, function() return db.combatRow end, function(v) db.combatRow = v; CB.Rebuild() end):SetPoint("TOPLEFT", 4, y); y = y - 32
    W.Dropdown(page, 300, {
        { "under", "Short labels: Under the buttons" },
        { "on", "Short labels: On the buttons" },
        { "off", "Short labels: Off" },
    }, function() return db.labels end, function(v) db.labels = v; CB.Rebuild() end):SetPoint("TOPLEFT", 4, y); y = y - 36
    W.Stepper(page, "Button size", function() return db.size end, function(v) db.size = v; CB.Rebuild() end, 24, 44, 2)
        :SetPoint("TOPLEFT", 4, y); y = y - 32
    W.Stepper(page, "Buttons per row", function() return db.perRow end, function(v) db.perRow = v; CB.Rebuild() end, 2, 20, 1)
        :SetPoint("TOPLEFT", 4, y); y = y - 32
    W.Checkbox(page, "Show time left on buffs that are up", function() return db.timers end, function(on)
        db.timers = on
        Paint()
    end):SetPoint("TOPLEFT", 4, y); y = y - 32
    local notes = W.Notes(page, 4, y, width - 8, "", {
        { "Top row", "food, weapon stone / oil (main and off hand), flask, one button per stat (a second elixir for the same stat replaces the first on WoW Forever, so one is all you need), and special buffs. A gold edge means you carry it but the buff is missing; dimmed with a timer means it's up." },
        { "Second row", "healing and mana potions, runes, rage potions, healthstone / tea / Whipper Root, utility potions and explosives, with their cooldowns." },
        { "Right-click", "a button to choose which item it uses (saved for this character). Auto goes back to the best one you carry." },
        "Clicks work in combat; a button only switches to a different item out of combat. Move the bar in /cui layout.",
    })
    y = y - ((notes and notes.GetHeight and notes:GetHeight()) or 120) - 16
    return y
end
