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
    dock = "bags",       -- bags = sits on top of Cys's Bags and only shows while they're open; free = own spot
    folded = false,      -- on the bags: put away with the small fold strip between it and the bags
    show = "instance",   -- always / group / instance / raid (own spot only)
    empty = "hide",      -- hide / show: buttons for things you don't carry
    combatRow = "right", -- below / right / off (beside = one row)
    size = 28,
    perRow = 20,         -- buttons per row before wrapping (each row group wraps on its own)
    timers = true,       -- time left on active buffs
    gcd = true,          -- global cooldown swipe on every button
    labels = "off",      -- under / on / off: short name (Str, Agi, MH...) per button
    fade = false,        -- fade the bar out of combat (back to full on mouse-over)
    fadeAlpha = 0.35,
    pins = {},           -- [name - realm] = { [category key] = item name }
    learned = {},        -- [item name] = { n = buff name, id = spell ID } read from the item's own spell
    auto = {},           -- [item name] = category key, for items not in the list (sorted by their "Use:" text)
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
    if (db.v or 1) < 2 then
        -- 0.58.57: smaller, one row, no labels (only where the old defaults were still set);
        -- food found by tooltip is sorted again with the Well Fed-only rule
        if db.size == 32 then db.size = 28 end
        if db.combatRow == "below" then db.combatRow = "right" end
        if db.labels == "under" then db.labels = "off" end
        for name, key in pairs(db.auto) do if key == "food" then db.auto[name] = nil end end
        db.v = 2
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
local CAT_BY_KEY = {}
local LISTED = {} -- item name -> true for every name in the data file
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
        for _, it in ipairs(items) do LISTED[it.name] = true end
        cat.base = items   -- the hand-made list, best first
        cat.autos = {}     -- items found by their tooltip text (added below the list)
        cat.list = items
        CAT_BY_KEY[cat.key] = cat
        CATS[#CATS + 1] = cat
    end
    return CATS
end

local function RebuildList(cat)
    -- best guess for "best": higher required level first
    table.sort(cat.autos, function(a, b)
        if (a.lvl or 0) ~= (b.lvl or 0) then return (a.lvl or 0) > (b.lvl or 0) end
        return a.name < b.name
    end)
    local list = {}
    for _, it in ipairs(cat.base) do list[#list + 1] = it end
    for _, it in ipairs(cat.autos) do list[#list + 1] = it end
    cat.list = list
end

local PHYS_CATS = { str = true, agi = true, ap = true, physdmg = true }
local CASTER_CATS = { int = true, spirit = true, spell = true, school = true, healing = true, manaregen = true }

local function AddAuto(key, name, lvl)
    local cat = CAT_BY_KEY[key]
    if not cat or cat.weapon then return false end
    for _, it in ipairs(cat.autos) do
        if it.name == name then
            if lvl and not it.lvl then it.lvl = lvl; RebuildList(cat) end
            return false
        end
    end
    cat.autos[#cat.autos + 1] = {
        name = name, auto = true, lvl = lvl,
        ["for"] = (PHYS_CATS[key] and "phys") or (CASTER_CATS[key] and "caster") or nil,
    }
    RebuildList(cat)
    return true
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
-- Items that aren't in the list: sorted onto a button by their "Use:" text
-- (Forever renamed some potions, and the list can't know every item; this catches the rest)
--------------------------------------------------------------------------------
local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local USE = (ITEM_SPELL_TRIGGER_ONUSE or "Use:"):lower()
local scanTip
local classified = {} -- item ID -> category key, or false (checked: not for the bar)
local blank = {}      -- item ID -> { n = looks, at = next look }: it has a use, but its text was empty

local function UseText(id)
    local lines = {}
    if C_TooltipInfo and C_TooltipInfo.GetItemByID then
        local ok, data = pcall(C_TooltipInfo.GetItemByID, id)
        if ok and type(data) == "table" and data.lines then
            for _, l in ipairs(data.lines) do
                local t = Plain(l.leftText)
                if type(t) == "string" then lines[#lines + 1] = t end
            end
        end
    end
    if #lines == 0 then
        if not scanTip then
            scanTip = CreateFrame("GameTooltip", "CysConsumeBarScan", nil, "GameTooltipTemplate")
        end
        scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
        scanTip:ClearLines()
        if not pcall(scanTip.SetItemByID, scanTip, id) then return nil end
        for i = 1, scanTip:NumLines() do
            local fs = _G["CysConsumeBarScanTextLeft" .. i]
            local t = fs and Plain(fs:GetText())
            if type(t) == "string" then lines[#lines + 1] = t end
        end
        scanTip:Hide()
    end
    local use = {}
    for _, t in ipairs(lines) do
        local lt = t:lower()
        if lt:sub(1, #USE) == USE then use[#use + 1] = lt end
    end
    return table.concat(use, " ")
end

-- buff length in minutes from "for 1 hour" / "for 30 min" / "for 15 sec"; nil when the text doesn't say
local function Minutes(t)
    local h = t:match("(%d+) hour") or t:match("(%d+) hr")
    if h then return tonumber(h) * 60 end
    local m = t:match("(%d+) min")
    if m then return tonumber(m) end
    local s = t:match("(%d+) sec%.?$") or t:match("for (%d+) sec")
    if s then return tonumber(s) / 60 end
end

local SCHOOLS = { "shadow", "fire", "frost", "nature", "arcane", "holy" }
local MANA_GEMS = { ["Mana Agate"] = true, ["Mana Jade"] = true, ["Mana Citrine"] = true, ["Mana Ruby"] = true }

local function Word(t, w) return t:find("%f[%a]" .. w .. "%f[%A]") ~= nil end

-- An item that can be used, but whose "Use:" text came back empty: the game hasn't loaded it yet (or keeps it
-- locked). That is no answer, so ask for it and look again later, each time after a longer wait. Only after many
-- tries is it called "not for the bar".
local function TextMissing(id)
    if not ItemSpell then return false end
    local ok, name, spell = pcall(ItemSpell, id)
    if not ok then return true end
    if name == nil and spell == nil then return false end
    local b = blank[id] or { n = 0 }
    blank[id] = b
    b.n = b.n + 1
    b.at = GetTime() + 5 * b.n
    spell = Plain(spell)
    if spell and C_Spell and C_Spell.RequestLoadSpellData then pcall(C_Spell.RequestLoadSpellData, spell) end
    return b.n < 12
end

-- the category key for an item, false for "not a bar item", nil for "not loaded yet, ask again later"
local function Classify(id, name)
    local _, _, _, _, _, classID, subID = InstantInfo(id)
    if classID ~= 0 then return false end              -- consumables only
    if subID == 4 or subID == 6 or subID == 7 then return false end -- scrolls, weapon enhancements, bandages
    if name:find("^Scroll of") or MANA_GEMS[name] then return false end
    -- the plain ones by name: their text may not be loaded yet
    if name:find("Healing Potion$") or name:find("Healing Draught$") then return "hpot" end
    if name:find("Mana Potion$") or name:find("Mana Draught$") then return "mpot" end
    if blank[id] and GetTime() < blank[id].at then return nil end
    local info = GetInfo(id)
    if not info then return nil end                    -- item not cached yet
    local t = UseText(id)
    if not t then return nil end
    if t == "" then
        if TextMissing(id) then return nil end
        return false
    end
    if t:find("weapon") then return false end          -- stones, oils, poisons: the weapon list handles those
    local potionish = name:find("Potion") or name:find("Elixir") or name:find("Draught")
        or name:find("Philter") or name:find("Tonic") or name:find("Flask")

    -- food: only the ones whose use gives a Well Fed buff (plain food and drink are on the Consumables macros)
    if subID == 5 or t:find("eating") or t:find("drinking") or t:find("well fed") then
        local buff = t:find("well fed") and (t:find("increas") or t:find("gain") or t:find("%+%d") or t:find("improv"))
        return buff and "food" or false
    end
    if name:find("Healthstone") then return "stone" end
    if name:find("^Flask of") then return "flask" end
    if Word(t, "rage") and not t:find("mana") then return "rage" end
    if t:find("health and") and t:find("mana") and t:find("restores") then return "hpot" end
    if t:find("every %d+ sec") or t:find("per 5 sec") or t:find("every 5 seconds") then
        if t:find("health") then return "regen" end
        if t:find("mana") then return "manaregen" end
    end
    if t:find("restores") and t:find("health") then return "hpot" end
    if t:find("restores") and t:find("mana") then return "mpot" end

    -- protection / resistance / "against demons" potions, and anything that isn't a stat increase: utility
    if t:find("absorb") or t:find("resist") or t:find("immun") or t:find("against") or not t:find("increase") then
        return potionish and "utility" or false
    end

    -- stat buffs: long ones go on the buff row, short ones (a few minutes) are utility potions
    local mins = Minutes(t)
    local long = (mins == nil) or mins >= 10
    local stat
    if t:find("physical damage") then stat = "physdmg"
    elseif t:find("damage taken") then stat = "dmgtaken"
    elseif t:find("maximum health") then stat = "health"
    elseif t:find("healing") and not t:find("damage") then stat = "healing"
    else
        for _, s in ipairs(SCHOOLS) do
            if t:find(s .. " spell") or t:find(s .. " damage") or t:find("damage done by " .. s) then stat = "school" break end
        end
        if not stat then
            if t:find("spell damage") or t:find("magical spells") or t:find("spell power") then stat = "spell"
            elseif t:find("attack power") then stat = "ap"
            elseif Word(t, "strength") then stat = "str"
            elseif Word(t, "agility") then stat = "agi"
            elseif Word(t, "stamina") then stat = "stam"
            elseif Word(t, "intellect") then stat = "int"
            elseif Word(t, "spirit") then stat = "spirit"
            elseif Word(t, "armor") then stat = "armor"
            end
        end
    end
    if stat and long then return stat end
    if potionish then return "utility" end -- resistances, speed, water breathing, invisibility...
    return false
end

-- sort every carried item that isn't in the list (out of combat; tooltips can be locked in combat)
local function AutoSort()
    Cats()
    local db = DB()
    local changed = false
    -- items seen on earlier sessions keep their button (so their buff still counts after the last one is used);
    -- carried ones are sorted fresh below, so a fixed rule moves them
    for name, key in pairs(db.auto) do
        if LISTED[name] then db.auto[name] = nil
        elseif not carried[name] and AddAuto(key, name) then changed = true end
    end
    for name, c in pairs(carried) do
        if c.id and not LISTED[name] then
            local key = classified[c.id]
            if key == nil then
                local ok, k = pcall(Classify, c.id, name)
                if ok and k ~= nil then classified[c.id] = k; key = k end
            end
            if key then
                local lvl = select(5, GetInfo(c.id))
                db.auto[name] = key
                if AddAuto(key, name, Plain(lvl)) then changed = true end
            end
        end
    end
    return changed
end

--------------------------------------------------------------------------------
-- Your buffs
--------------------------------------------------------------------------------
local byName, byId = {}, {} -- buff name / spell ID -> expiration time (0 = no end)
local lasts = {}            -- expiration time -> how long that buff lasts in all
local auraRead = false
local auraShut = false     -- the last look found locked buffs: what is up can't be told for sure

local function ReadAuras()
    local names, ids, full, locked = {}, {}, {}, false
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex and CysUICompat and CysUICompat.AuraEntry then
        for i = 1, 40 do
            local a, refused = CysUICompat.AuraEntry("player", i, "HELPFUL")
            if not a then locked = locked or refused or false; break end
            if a.locked then locked = true
            else
                names[a.name] = a.expirationTime or 0
                full[a.expirationTime or 0] = a.duration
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
    -- Forever can lock your buffs, in combat and in raids: keep the last good read (times keep counting down)
    auraShut = locked
    if locked and auraRead then return end
    byName, byId, lasts, auraRead = names, ids, full, not locked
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
local bar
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
-- For the Missing list and the "last potion" warning (both work with the bar switched off)
--------------------------------------------------------------------------------
-- what kind of potion is this? "hpot" / "mpot" / another category key / false / nil = can't tell yet
function CB.KindOf(id, name)
    local key = classified[id]
    if key == nil and name then
        local ok, k = pcall(Classify, id, name)
        if ok and k ~= nil then classified[id] = k; key = k end
    end
    return key
end
-- is this category's buff off? Returns true / false, its icon, and whether you carry something for it
function CB.Missing(key)
    Cats()
    local cat = CAT_BY_KEY[key]
    if not cat or InCombatLockdown() then return false end
    ReadAuras()
    if auraShut or (CategoryUp(cat)) then return false end -- locked: can't tell, so it isn't called missing
    if not bar then ScanBags(); AutoSort(); Learn() end -- the bar does this itself when it is on
    for _, it in ipairs(cat.list) do
        local c = Fits(it, cat)
        if c then return true, (ItemIcon and ItemIcon(c.id)) or cat.icon, true end
    end
    return true, cat.icon, false
end

function CB.Macro(id, cat)
    local macro = "/use item:" .. id
    if cat.weapon then macro = macro .. "\n/use " .. cat.weapon end
    return macro
end
CB.FindInBags = FindInBags

-- For the Ready Check Window (works with the bar switched off): every buff button the bar would have for this
-- character, in the bar's order, with its item and how its buff stands. soon = seconds.
--   state: "missing" | "soon" (runs out within `soon`, or half of a short buff's time) | "up" | "?" (the game won't say)
--   pickItem / pickId = nil when you carry nothing for it
function CB.Status(soon)
    local out = {}
    if InCombatLockdown() then return out end
    Cats()
    ScanBags(); AutoSort(); Learn(); ReadAuras()
    local _, class = UnitClass("player")
    local role = ROLE[class]
    for _, cat in ipairs(Cats()) do
        if cat.row == "buff" and Applies(cat, role) then
            local it = Pick(cat, role)
            local c = it and carried[it.name]
            local up, exp
            if cat.mode == "each" then exp = it and ItemUp(it); up = exp ~= nil
            else up, exp = CategoryUp(cat) end
            local e = { key = cat.key, cat = cat, pickItem = it, pickId = c and c.id, count = c and c.count or 0,
                        icon = (c and ItemIcon and ItemIcon(c.id)) or cat.icon }
            if up then
                e.left = exp and exp > 0 and exp - GetTime() or nil
                local full = not cat.weapon and lasts[exp or 0] or 0
                local limit = full > 0 and min(soon, full / 2) or soon
                e.state = e.left and e.left < limit and "soon" or "up"
            else
                e.state = "missing"
                if auraShut and not cat.weapon then
                    -- the list is locked: ask for these buffs one by one
                    local names, ids = {}, {}
                    if cat.mode ~= "each" then for _, n in ipairs(cat.auras or {}) do names[#names + 1] = n end end
                    for _, o in ipairs(cat.mode == "each" and { it } or cat.list) do
                        names[#names + 1] = o.aura or o.name
                        local L = DB().learned[o.name]
                        if L then names[#names + 1] = L.n; if L.id then ids[#ids + 1] = L.id end end
                    end
                    local has = CysUICompat.HasBuff("player", names, ids)
                    -- "no" needs a spell ID to go by: without one a locked buff looks the same as none
                    e.state = has and "up" or "?"
                    if has == false and #ids > 0 then e.state = "missing" end
                end
            end
            out[#out + 1] = e
        end
    end
    return out
end

-- For XP Buffs (works with the bar switched off): the Well Fed food the bar's Food button would use, or nil when you
-- carry none. Then whether the buff is up (nil = the game won't say) and when it ends. rescan = read the bags again.
local foodScan
function CB.Food(rescan)
    if InCombatLockdown() then return end
    Cats()
    if not bar and (rescan or not foodScan) then foodScan = true; ScanBags(); AutoSort() end -- the bar does this itself
    local cat = CAT_BY_KEY.food
    local _, class = UnitClass("player")
    local it = cat and Pick(cat, ROLE[class])
    local c = it and carried[it.name]
    if not (c and c.id) then return end
    ReadAuras()
    if auraShut then return c.id end
    local up, exp = CategoryUp(cat)
    return c.id, up and true or false, exp and exp > 0 and exp or nil
end

--------------------------------------------------------------------------------
-- Buttons
--------------------------------------------------------------------------------
local buttons = {}   -- [category key] = button
local shown = {}     -- buttons on the bar now, in order
local pending = false
local menu
local tab            -- the fold button (docked to the bags only)

-- out of combat the bar can fade (full again on mouse-over and in combat)
function CB.Fade()
    if not bar then return end
    local db = DB()
    local a = 1
    if db.fade and not InCombatLockdown() and not bar.hover and not (menu and menu:IsShown()) then
        a = db.fadeAlpha or 0.35
    end
    bar:SetAlpha(a)
    if tab then tab:SetAlpha(a) end
end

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
    end
    CB.PaintCooldowns()
end
CB.Paint = Paint

-- Global cooldown: spell 61304 is the game's "GCD" spell. In combat on Forever its numbers can be locked, so
-- they go straight into the swipe (the widget takes them) without any math on them.
local GCD_SPELL = 61304
local function ReadGCD()
    if C_Spell and C_Spell.GetSpellCooldown then
        local ok, info = pcall(C_Spell.GetSpellCooldown, GCD_SPELL)
        if ok and type(info) == "table" then return info.startTime, info.duration end
    end
    if GetSpellCooldown then
        local ok, s, d = pcall(GetSpellCooldown, GCD_SPELL)
        if ok then return s, d end
    end
end

local function ClearCD(b)
    if b.cd.Clear then b.cd:Clear() else pcall(b.cd.SetCooldown, b.cd, 0, 0) end
end

-- the item's own cooldown (potions, healthstones, runes) when it's longer than a GCD, else the GCD swipe
function CB.PaintCooldowns()
    if not bar then return end
    local db = DB()
    local gs, gd
    if db.gcd then gs, gd = ReadGCD() end
    for _, b in ipairs(shown) do
        local id = b.pickId
        local start, dur
        if id and ItemCD then
            local ok, s, d = pcall(ItemCD, id)
            start, dur = ok and Plain(s), ok and Plain(d)
        end
        if start and dur and start > 0 and dur > 1.5 then
            pcall(b.cd.SetCooldown, b.cd, start, dur)
        elseif id and gs ~= nil and gd ~= nil then
            if not pcall(b.cd.SetCooldown, b.cd, gs, gd) then ClearCD(b) end
        else
            ClearCD(b)
        end
    end
end

local function ShowTooltip(b)
    local cat = b.cat
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    local bag, slot
    if b.pickId then bag, slot = FindInBags(b.pickId) end -- (x and f()) keeps only f's first return
    if bag and slot then GameTooltip:SetBagItem(bag, slot)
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
        if CUI.ReadyCheck then CUI.ReadyCheck.Paint() end
    end)
    menu.empty = W.Text(menu, 11, T.dim)
    menu.empty:SetText("Nothing else in your bags for this")
    menu:Hide()
    menu:SetScript("OnUpdate", function(self)
        if self:IsMouseOver() or (self.owner and self.owner:IsMouseOver()) then hideAt = nil return end
        hideAt = hideAt or (GetTime() + 0.6)
        if GetTime() >= hideAt then self:Hide() end
    end)
    menu:SetScript("OnHide", function() hideAt = nil; CB.Fade() end)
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
        if CUI.ReadyCheck then CUI.ReadyCheck.Paint() end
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

-- right-click on a consumable: the list opens, or closes when it is open there. owner has .cat and .pickItem
function CB.ToggleMenu(owner)
    if menu and menu:IsShown() and menu.owner == owner then menu:Hide() else OpenMenu(owner) end
end
CB.TimeText = TimeText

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
        bar.hover = true
        CB.Fade()
        W.SetBorder(self.edges, T.glow)
        ShowTooltip(self)
    end)
    b:SetScript("OnLeave", function(self)
        self.hot = false
        bar.hover = false
        CB.Fade()
        W.SetBorder(self.edges, self.missing and T.glow or T.line)
        GameTooltip:Hide()
    end)
    b:HookScript("OnClick", function(self, mouse)
        if mouse == "RightButton" then CB.ToggleMenu(self) end
    end)
    buttons[cat.key] = b
    return b
end

--------------------------------------------------------------------------------
-- Building the bar (out of combat only)
--------------------------------------------------------------------------------
-- Docked to Cys's Bags: the bar sits on top of the bag window and opens / closes with it. The bar holds secure
-- buttons, so it can only move, show or hide out of combat: bags opened or closed in a fight catch up afterwards.
local function Bags() return _G.CysBagsFrame end
local function DockedToBags() return DB().dock == "bags" and Bags() ~= nil end

-- The fold button: a flat strip as wide as the bag window, between it and the bar, which folds down into it. It is not secure and belongs to
-- the bags, so it stays in reach while the bar is folded away; the bar itself can't be folded in a fight.
local TAB_H = 12
local tabUnder = false -- the bags reach the top of the screen: strip and bar hang under them
local function PaintTab()
    if not tab then return end
    local db = DB()
    tab:SetShown(db.enabled and #shown > 0 and DockedToBags())
    tab.glyph:SetKind((bar:IsShown() ~= tabUnder) and "down" or "up") -- where a click sends the bar
    tab.glyph:SetColor(tab.hot and T.accent or T.dim)
    W.SetBorder(tab.edges, tab.hot and T.glow or T.line)
end
local function TabTip()
    GameTooltip:SetOwner(tab, "ANCHOR_TOP")
    GameTooltip:SetText(DB().folded and "Show the consumable bar" or "Fold the consumable bar")
    if InCombatLockdown() then GameTooltip:AddLine("After the fight.", 1, 1, 1) end
    GameTooltip:Show()
end
local function MakeTab(bags)
    tab = CreateFrame("Button", "CysConsumeBarTab", bags)
    tab.bg = W.Texture(tab, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.97 })
    tab.bg:SetAllPoints()
    tab.edges = W.Border(tab, 1, T.line, "BORDER")
    tab.glyph = W.Glyph(tab, "down", 7, T.dim, 1.5)
    tab.glyph:SetPoint("CENTER", 0, 0)
    tab:SetScript("OnEnter", function(self) self.hot = true; bar.hover = true; CB.Fade(); PaintTab(); TabTip() end)
    tab:SetScript("OnLeave", function(self) self.hot = false; bar.hover = false; CB.Fade(); PaintTab(); GameTooltip:Hide() end)
    tab:SetScript("OnClick", function()
        if InCombatLockdown() then
            UIErrorsFrame:AddMessage("Consumable bar: folds after the fight", 1, 0.82, 0)
            return
        end
        DB().folded = not DB().folded
        CB.Rebuild()
        TabTip()
    end)
end

local function Place()
    if not bar or InCombatLockdown() then return end
    bar:ClearAllPoints()
    local bags = Bags()
    if DB().dock == "bags" and bags then
        -- same layer as the bags (above quest trackers and other addons' frames), solid like the bag window
        bar:SetFrameStrata(bags:GetFrameStrata())
        bar:SetFrameLevel(bags:GetFrameLevel() + 10)
        if bar.bg then bar.bg:SetColorTexture(T.bg[1], T.bg[2], T.bg[3], 0.97) end
        -- on top of the bags; under them when the bags reach the top of the screen
        local ui = UIParent:GetEffectiveScale()
        local top = bags:GetTop()
        local room = top and (UIParent:GetTop() - top * bags:GetEffectiveScale() / ui)
        local need = bar:GetHeight() * bar:GetEffectiveScale() / ui + 6
        need = need + TAB_H * bar:GetEffectiveScale() / ui
        if not tab then MakeTab(bags) end
        tab:SetScale(bar:GetEffectiveScale() / bags:GetEffectiveScale())
        tab:SetHeight(TAB_H)
        tabUnder = (room and room < need) and true or false
        tab:SetFrameLevel(bags:GetFrameLevel() + 10)
        tab:ClearAllPoints()
        if tabUnder then
            tab:SetPoint("TOPLEFT", bags, "BOTTOMLEFT", 0, -2)
            tab:SetPoint("TOPRIGHT", bags, "BOTTOMRIGHT", 0, -2)
            bar:SetPoint("TOPLEFT", bags, "BOTTOMLEFT", 0, -1 - TAB_H)
        else
            tab:SetPoint("BOTTOMLEFT", bags, "TOPLEFT", 0, 2)
            tab:SetPoint("BOTTOMRIGHT", bags, "TOPRIGHT", 0, 2)
            bar:SetPoint("BOTTOMLEFT", bags, "TOPLEFT", 0, 1 + TAB_H)
        end
    else
        bar:SetFrameStrata("MEDIUM")
        if bar.bg then bar.bg:SetColorTexture(T.bg[1], T.bg[2], T.bg[3], 0.75) end
        local m = CUI.movers and CUI.movers.consumebar
        if m and m.mover then bar:SetPoint("CENTER", m.mover, "CENTER", 0, 0)
        else bar:SetPoint("CENTER", UIParent, "CENTER", 0, 100) end
    end
end

local function WantShown()
    local db = DB()
    if not db.enabled or #shown == 0 then return false end
    if DockedToBags() then return Bags():IsShown() and not db.folded end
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

-- follow Cys's Bags opening and closing
local hookedBags = false
local function HookBags()
    local bags = Bags()
    if hookedBags or not bags then return end
    hookedBags = true
    bags:HookScript("OnShow", function()
        if not bar or DB().dock ~= "bags" then return end
        if InCombatLockdown() then pending = true; PaintTab() return end
        Place()
        bar:SetShown(WantShown())
        PaintTab()
        CB.Fade()
    end)
    bags:HookScript("OnHide", function()
        if not bar or DB().dock ~= "bags" then return end
        if InCombatLockdown() then pending = true return end
        bar:Hide()
    end)
end

function CB.Rebuild()
    if not bar then return end
    HookBags()
    if InCombatLockdown() then pending = true; ScanBags(); Paint(); return end
    pending = false
    local db = DB()
    ScanBags()
    AutoSort()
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
                b:SetAttribute("*type1", "macro")
                b:SetAttribute("*macrotext1", CB.Macro(b.pickId, cat))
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
    Place()
    bar:SetShown(WantShown())
    PaintTab()
    CB.Fade()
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
    bar:SetPoint("CENTER", UIParent, "CENTER", 0, 100)
    bar.bg = W.Texture(bar, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.75 })
    bar.bg:SetAllPoints()
    W.Border(bar, 1, T.line, "BORDER")
    CUI:RegisterMovable(bar, "consumebar", "Consumable Bar", { point = "CENTER", x = 0, y = 100 })

    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "BAG_UPDATE_COOLDOWN", "PLAYER_EQUIPMENT_CHANGED",
                         "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE", "PLAYER_LEVEL_UP",
                         "GET_ITEM_INFO_RECEIVED", "SPELL_UPDATE_COOLDOWN", "ACTIONBAR_UPDATE_COOLDOWN" }) do
        pcall(ev.RegisterEvent, ev, e)
    end
    pcall(ev.RegisterUnitEvent, ev, "UNIT_AURA", "player")
    pcall(ev.RegisterUnitEvent, ev, "UNIT_INVENTORY_CHANGED", "player")
    ev:SetScript("OnEvent", function(_, event)
        if event == "SPELL_UPDATE_COOLDOWN" or event == "ACTIONBAR_UPDATE_COOLDOWN" then CB.PaintCooldowns() return end
        if event == "BAG_UPDATE_COOLDOWN" then Paint() return end
        if event == "UNIT_AURA" then
            ReadAuras()
            if InCombatLockdown() then Paint() else Queue() end
            return
        end
        if event == "PLAYER_REGEN_DISABLED" then CB.Fade() return end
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
        { "bags", "Where: On top of Cys's Bags (while they're open)" },
        { "free", "Where: Its own spot (move it in /cui layout)" },
    }, function() return db.dock end, function(v) db.dock = v; CB.Rebuild() end):SetPoint("TOPLEFT", 4, y); y = y - 32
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
    W.Stepper(page, "Button size", function() return db.size end, function(v) db.size = v; CB.Rebuild() end, 20, 44, 2)
        :SetPoint("TOPLEFT", 4, y); y = y - 32
    W.Stepper(page, "Buttons per row", function() return db.perRow end, function(v) db.perRow = v; CB.Rebuild() end, 2, 20, 1)
        :SetPoint("TOPLEFT", 4, y); y = y - 32
    W.Checkbox(page, "Show time left on buffs that are up", function() return db.timers end, function(on)
        db.timers = on
        Paint()
    end):SetPoint("TOPLEFT", 4, y); y = y - 32
    W.Checkbox(page, "Global cooldown swipe on the buttons", function() return db.gcd end, function(on)
        db.gcd = on
        CB.PaintCooldowns()
    end):SetPoint("TOPLEFT", 4, y); y = y - 32
    W.Checkbox(page, "Fade the bar out of combat (full on mouse-over)", function() return db.fade end, function(on)
        db.fade = on
        CB.Fade()
    end):SetPoint("TOPLEFT", 4, y); y = y - 32
    local notes = W.Notes(page, 4, y, width - 8, "", {
        { "Buff row", "Well Fed food only, weapon stone / oil (main and off hand), flask, one button per stat (a second elixir for the same stat replaces the first on WoW Forever, so one is all you need), and special buffs. A gold edge means you carry it but the buff is missing; dimmed with a timer means it's up." },
        { "Combat items", "beside the buffs by default (one row): runes, rage potions, healthstone / tea / Whipper Root, utility potions and explosives, with their cooldowns." },
        { "Right-click", "a button to choose which item it uses (saved for this character). Auto goes back to the best one you carry." },
        { "Any potion", "items that aren't in the built-in list are sorted onto the right button by their \"Use:\" text (health / mana potions, regen, stat elixirs, buff food; resistance, speed and other potions go on Util)." },
        { "On top of the bags", "the bar opens and closes with Cys's Bags (the Show setting is only for its own spot). The thin strip with the arrow on the edge of the bags folds it away and brings it back; it stays that way until you click it again. Bags opened or closed in a fight update the bar when the fight ends." },
        "Clicks work in combat; a button only switches to a different item out of combat. On its own spot, move the bar in /cui layout.",
    })
    y = y - ((notes and notes.GetHeight and notes:GetHeight()) or 120) - 16
    return y
end
