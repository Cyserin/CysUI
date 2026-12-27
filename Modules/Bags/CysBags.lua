--------------------------------------------------------------------------------
-- CysBags - categorized all-in-one bags for WoW Forever
--
-- Public API (global table `CysBags`):
--   CysBags:RegisterSetHighlighter(func)   func(itemID, bagID, slotID, itemLink) -> boolean
--   CysBags:UnregisterSetHighlighter(func)
--   CysBags:RefreshHighlights()            call when your saved sets change
--   CysBags:Open() / :Close() / :Toggle() / :IsShown()
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "bags", name = "Cys's Bags",
    desc = "One categorized window for all your bags, with sidebar, search, sort, an All Slots view and drag-to-recategorize.",
    open = function() if CysBags and CysBags.Toggle then CysBags:Toggle() end end,
    body = function(...)
local ADDON_NAME = ...


CysBags = CysBags or {}
local CysBags = CysBags
CysBags.version = "2.4.0"

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local lower, format = string.lower, string.format
local tinsert, sort, wipe = table.insert, table.sort, wipe

--------------------------------------------------------------------------------
-- Style
--------------------------------------------------------------------------------
local function Hex(hex, a)
    return {
        tonumber(hex:sub(1, 2), 16) / 255,
        tonumber(hex:sub(3, 4), 16) / 255,
        tonumber(hex:sub(5, 6), 16) / 255,
        a or 1,
    }
end

local C = {
    -- panel colours are the shared ones, so they follow the Window style setting
    bg       = CysUI.W.T.bg,
    border   = CysUI.W.T.border, -- frame colour (follows the Border color setting)
    header   = CysUI.W.T.header,
    sidebar  = CysUI.W.T.sidebar,
    field    = CysUI.W.T.field,
    slot     = CysUI.W.T.button,
    hover    = CysUI.W.T.hover,
    selected = CysUI.W.T.selected,
    line     = CysUI.W.T.line,
    text     = Hex("E0E0E0"),
    dim      = Hex("777777"),
    accent   = Hex("FFD100"), -- gold: active category, focus rings, active bag slot
    cyan     = Hex("00D9FF"), -- reserved for the set-highlight border
    quest    = Hex("FFD100"),
}

-- Layout
local SLOT_SIZE, SLOT_GAP, COLS = 34, 3, 12 -- COLS follows the window width (corner grip)
local STEP        = SLOT_SIZE + SLOT_GAP
local CONTENT_W   = COLS * STEP - SLOT_GAP
local SIDEBAR_W   = 190
local SIDEBAR_SLIM = 36 -- collapsed sidebar: icons only
local function Slim() return CysBagsDB and CysBagsDB.sidebarSlim and true or false end
-- CysBags.one: the One bag style is showing (set by ApplyStyle). It has no sidebar.
local function SideW() return CysBags.one and 0 or (Slim() and SIDEBAR_SLIM or SIDEBAR_W) end
local HEADER_H    = 34
local FOOTER_H    = 30
local PAD         = 12
local SECTION_H   = 22
local SECTION_GAP = 12
local FRAME_H     = 540 -- default window height (resize it in /cui layout)
local MIN_COLS, MAX_COLS = 6, 16
local ONE = { minCols = 10, maxCols = 20, cols = 12, padV = 8 } -- One bag: column limits, room above and below the slots
local FRAME_W     = CONTENT_W + SIDEBAR_W + PAD * 2 + 2

local FIRST_BAG, LAST_BAG = 0, NUM_BAG_SLOTS or 4
-- WoW Forever has one more bag: the reagent bag (a gathering bag goes in that slot, and ore, herbs, cloth and
-- the like land in it). Its items are shown with the rest; its slots are not counted as free space, since only
-- reagents fit there.
local LAST_NORMAL_BAG = LAST_BAG
LAST_BAG = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or (LAST_BAG + 1)
-- The keyring (bag -2): keys sit there and show under a Keyring section of their own. Its slots don't count as
-- free space (only keys fit). BAG_LIST is every bag we draw: backpack, bags, reagent bag, keyring.
local KEYRING = (Enum and Enum.BagIndex and Enum.BagIndex.Keyring) or KEYRING_CONTAINER or -2
local BAG_LIST = {}
for b = FIRST_BAG, LAST_BAG do BAG_LIST[#BAG_LIST + 1] = b end
BAG_LIST[#BAG_LIST + 1] = KEYRING
local function IsOurBag(id) return type(id) == "number" and ((id >= FIRST_BAG and id <= LAST_BAG) or id == KEYRING) end

-- Shown for an equipped bag whose real icon can't be read (see UpdateBagSlots)
local FALLBACK_BAG_TEXTURE = "Interface\\Icons\\INV_Misc_Bag_08"

--------------------------------------------------------------------------------
-- Categories
--------------------------------------------------------------------------------
-- Item class IDs (GetItemInfoInstant 6th return). Edit this map to re-sort things.
--  0 Consumable  1 Container  2 Weapon  3 Gem  4 Armor  5 Reagent  6 Projectile
--  7 Trade Goods 8 Item Enhancement  9 Recipe  11 Quiver  12 Quest  13 Key  15 Misc
local CLASS_CATEGORY = {
    [0]  = "CONSUMABLE",
    [2]  = "GEAR",
    [4]  = "GEAR",
    [3]  = "TRADE",
    [5]  = "TRADE",
    [7]  = "TRADE",
    [8]  = "TRADE",
    [9]  = "TRADE",
    [12] = "QUEST",
}

-- A small icon in front of each sidebar category
local SIDEBAR_ICONS = {
    ALL = "Interface\\Icons\\INV_Misc_Bag_08",        SLOTS = "Interface\\Icons\\INV_Misc_Bag_10",
    SETS = "Interface\\Icons\\INV_Chest_Chain_05",    CONSUMABLE = "Interface\\Icons\\INV_Potion_54",
    GEAR = "Interface\\Icons\\INV_Sword_04",          BOE = "Interface\\Icons\\INV_Jewelry_Ring_03",
    QUEST = "Interface\\Icons\\INV_Misc_Note_01",     TRADE = "Interface\\Icons\\INV_Fabric_Linen_01",
    MISC = "Interface\\Icons\\INV_Misc_Gear_01",      JUNK = "Interface\\Icons\\INV_Misc_Coin_03",
}

-- Sidebar entries (label) and main-panel section order (title)
local SIDEBAR = {
    { key = "ALL",        label = "All Items" },
    { key = "SLOTS",      label = "All Slots" },
    { key = "SETS",       label = "Equipment Sets" },
    { key = "CONSUMABLE", label = "Consumables" },
    { key = "GEAR",       label = "Armor / Weapons" },
    { key = "BOE",        label = "Bind on Equip" },
    { key = "QUEST",      label = "Quest Items" },       
    { key = "TRADE",      label = "Trade Goods" }, -- short in the sidebar (room for the icon); the section keeps the full title
    { key = "MISC",       label = "Miscellaneous" },
    { key = "JUNK",       label = "Junk" },
}

local SECTIONS = {
    { key = "SETS",       title = "Equipment Sets" },
    { key = "CONSUMABLE", title = "Consumables" },
    { key = "GEAR",       title = "Armor / Weapons" },
    { key = "BOE",        title = "Bind on Equip" },
    { key = "QUEST",      title = "Quest Items" }, 
    { key = "TRADE",      title = "Trade Goods / Professions" },
    { key = "MISC",       title = "Miscellaneous" },
    { key = "JUNK",       title = "Junk" },
}

-- WoW Forever: what sits in the reagent bag gets a section and a sidebar row of its own (just above Junk)
if LAST_BAG > LAST_NORMAL_BAG then
    SIDEBAR_ICONS.REAGENT = "Interface\\Icons\\INV_Ore_Copper_01"
    tinsert(SIDEBAR, #SIDEBAR, { key = "REAGENT", label = "Reagent Bag" })
    tinsert(SECTIONS, #SECTIONS, { key = "REAGENT", title = "Reagent Bag" })
end
-- Keyring: its own section and sidebar row, just above Junk (the row hides while the keyring is empty)
SIDEBAR_ICONS.KEYRING = "Interface\\Icons\\INV_Misc_Key_03"
tinsert(SIDEBAR, #SIDEBAR, { key = "KEYRING", label = "Keyring" })
tinsert(SECTIONS, #SECTIONS, { key = "KEYRING", title = "Keyring" })

-- Pinned: items you pin (Alt-click, or drop them on it) sit at the top. New Items: what came into your bags
-- since you last closed them (shown at the top of All Items; it empties when you close the bags).
SIDEBAR_ICONS.PINNED = "Interface\\Icons\\INV_Misc_Rune_01"
SIDEBAR_ICONS.RECENT = "Interface\\Icons\\INV_Misc_Bag_07_Green"
tinsert(SIDEBAR, 3, { key = "PINNED", label = "Pinned" })
tinsert(SIDEBAR, 4, { key = "RECENT", label = "New Items" })
tinsert(SECTIONS, 1, { key = "PINNED", title = "Pinned" })
tinsert(SECTIONS, 2, { key = "RECENT", title = "New Items" })

local VALID_CATEGORY, CATEGORY_TITLE = {}, {}
for _, sec in ipairs(SECTIONS) do
    VALID_CATEGORY[sec.key] = sec.key ~= "REAGENT" and sec.key ~= "KEYRING" -- bags, not categories: items can't be dragged into them
    CATEGORY_TITLE[sec.key] = sec.title
end
VALID_CATEGORY.RECENT = false -- filled by the game, not by you

-- switches (Automation page); all on unless switched off
local function Opt(key)
    local a = CysUIDB and CysUIDB.automation
    return not (a and a[key] == false)
end

--------------------------------------------------------------------------------
-- API compatibility (C_Container, with the old globals as a fallback)
--------------------------------------------------------------------------------
local CC = C_Container

local RawNumSlots = (CC and CC.GetContainerNumSlots) or GetContainerNumSlots
-- a client without a keyring may refuse bag -2: treat that as 0 slots
local function GetNumSlots(bag)
    local ok, n = pcall(RawNumSlots, bag)
    return ok and n or 0
end
local GetItemCooldown = (CC and CC.GetContainerItemCooldown) or GetContainerItemCooldown
local GetNumFreeSlots = (CC and CC.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
local PickupItem = (CC and CC.PickupContainerItem) or PickupContainerItem

-- returns icon, count, locked, quality, link, itemID, bound
local function GetSlotItem(bag, slot)
    if CC and CC.GetContainerItemInfo then
        local info = CC.GetContainerItemInfo(bag, slot)
        if not info then return end
        return info.iconFileID, info.stackCount, info.isLocked, info.quality, info.hyperlink, info.itemID, info.isBound
    end
    local icon, count, locked, quality, _, _, link, _, _, itemID = GetContainerItemInfo(bag, slot)
    return icon, count, locked, quality, link, itemID
end

local function IsQuestSlot(bag, slot)
    if CC and CC.GetContainerItemQuestInfo then
        local q = CC.GetContainerItemQuestInfo(bag, slot)
        return q and q.isQuestItem or false
    elseif GetContainerItemQuestInfo then
        return (GetContainerItemQuestInfo(bag, slot)) and true or false
    end
    return false
end

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------
local frame, header, sidebar, footer, scroll, content
local holders, buttons = {}, {}

-- WoW Forever runs on the retail client: item buttons are their own frame type ("ItemButton")
-- and ItemButtonTemplate no longer exists as an XML template.
local function NewItemButton(name, parent, template)
    if template == "ItemButtonTemplate" then template = nil end
    return CreateFrame("ItemButton", name, parent, template)
end
local sidebarButtons = {}
local sectionHeaders = {}
local activeButtons = {}
local entryPool, lists, counts = {}, {}, {}
local highlighters, erroredHighlighters = {}, {}
local nameCache, lowerCache, classCache = {}, {}, {}
local slotEntries = {} -- slotEntries[bag][slot] = entry (for the All Slots view)
local setLookup = {} -- itemIDs found in Equipment Manager sets (rebuilt on every Collect)

for _, s in ipairs(SECTIONS) do lists[s.key] = {} end

-- Your own categories: CysBagsDB.custom = { { key = "CUSTOM_n", name, icon } }, listed just above Miscellaneous
local CUSTOM_ICONS = {
    "INV_Misc_Herb_10", "INV_Ore_Copper_01", "INV_Fabric_Linen_01", "INV_Misc_Pelt_Wolf_01", "INV_Misc_Food_15", "INV_Drink_07",
    "INV_Potion_51", "INV_Misc_Bandage_15", "INV_Misc_Fish_02", "INV_Scroll_03", "INV_Misc_Note_01", "INV_Misc_Key_03",
    "INV_Sword_04", "INV_Shield_06", "INV_Misc_Ammo_Arrow_01", "INV_Jewelry_Ring_03", "INV_Misc_Coin_01", "INV_Misc_Gear_01",
    "INV_Pick_02", "INV_Misc_Bag_10", "INV_Misc_Rune_01", "INV_Misc_Orb_01", "Spell_Holy_HolyBolt", "INV_Misc_Gem_Emerald_02",
}
for i, n in ipairs(CUSTOM_ICONS) do CUSTOM_ICONS[i] = "Interface\\Icons\\" .. n end

local function InsertBefore(t, beforeKey, row)
    for i, r in ipairs(t) do if r.key == beforeKey then tinsert(t, i, row); return end end
    tinsert(t, row)
end
-- Sub-categories: one of your own categories can sit inside another category (c.parent = that category's key),
-- like the saved sets under Equipment Sets. Order: CysBagsDB.order = every sidebar key below All Slots, top to
-- bottom, written when you drag a row; a sub-category always stays right under its parent.
local SUB_PARENT, famCounts = {}, {} -- [key] = parent key; [parent key] = items in its sub-categories
local NO_PARENT = { ALL = true, SLOTS = true, RECENT = true, SETS = true, REAGENT = true, KEYRING = true, PINNED = true }
local FIXED_ROW = { ALL = true, SLOTS = true }
local function Fam(key) return (counts[key] or 0) + (famCounts[key] or 0) end
local function SideLabel(key)
    for _, r in ipairs(SIDEBAR) do if r.key == key then return r.label end end
    return CATEGORY_TITLE[key] or key
end
local function ApplyOrder()
    local saved = CysBagsDB and CysBagsDB.order
    local byKey, old = {}, {}
    for i, r in ipairs(SIDEBAR) do byKey[r.key] = r; old[i] = r end
    for key, p in pairs(SUB_PARENT) do
        if not byKey[p] or SUB_PARENT[p] then SUB_PARENT[key] = nil; if byKey[key] then byKey[key].sub = nil end end
    end
    local out, placed = {}, {}
    local function Put(r) if r and not placed[r.key] then placed[r.key] = true; out[#out + 1] = r end end
    for _, r in ipairs(old) do if FIXED_ROW[r.key] then Put(r) end end
    if type(saved) == "table" then
        for _, key in ipairs(saved) do Put(byKey[key]) end
        -- rows the saved order does not know yet (a new category): in front of the row they sat in front of
        for i = #old, 1, -1 do
            local r = old[i]
            if not placed[r.key] then
                local at, nxt = #out + 1, old[i + 1]
                if nxt then for j, o in ipairs(out) do if o == nxt then at = j break end end end
                placed[r.key] = true
                tinsert(out, at, r)
            end
        end
    else
        for _, r in ipairs(old) do Put(r) end
    end
    -- sub-categories right under their parent, in the order they have among themselves
    local final = {}
    for _, r in ipairs(out) do
        if not SUB_PARENT[r.key] then
            final[#final + 1] = r
            for _, c in ipairs(out) do
                if SUB_PARENT[c.key] == r.key then final[#final + 1] = c end
            end
        end
    end
    wipe(SIDEBAR)
    for i, r in ipairs(final) do SIDEBAR[i] = r end
    local pos = {}
    for i, r in ipairs(SIDEBAR) do pos[r.key] = i end
    table.sort(SECTIONS, function(a, b) return (pos[a.key] or 999) < (pos[b.key] or 999) end)
end
local function SaveOrder()
    local o = {}
    for _, r in ipairs(SIDEBAR) do if not FIXED_ROW[r.key] then o[#o + 1] = r.key end end
    CysBagsDB.order = o
end

local function ApplyCustom(c)
    if CATEGORY_TITLE[c.key] then -- already listed: rename / new icon
        for _, r in ipairs(SIDEBAR) do if r.key == c.key then r.label = c.name end end
        for _, r in ipairs(SECTIONS) do if r.key == c.key then r.title = c.name end end
    else
        InsertBefore(SIDEBAR, "MISC", { key = c.key, label = c.name, custom = true })
        InsertBefore(SECTIONS, "MISC", { key = c.key, title = c.name })
    end
    VALID_CATEGORY[c.key] = true
    CATEGORY_TITLE[c.key] = c.name
    SIDEBAR_ICONS[c.key] = c.icon
    lists[c.key] = lists[c.key] or {}
    -- inside another category? Only a top-level one that exists; otherwise it stands on its own
    local p = c.parent
    if p and (p == c.key or NO_PARENT[p] or not CATEGORY_TITLE[p] or SUB_PARENT[p]) then p = nil end
    SUB_PARENT[c.key] = p
    for _, r in ipairs(SIDEBAR) do if r.key == c.key then r.sub = p end end
    ApplyOrder()
end
local function RemoveCustom(key)
    for i = #SIDEBAR, 1, -1 do if SIDEBAR[i].key == key then table.remove(SIDEBAR, i) end end
    for i = #SECTIONS, 1, -1 do if SECTIONS[i].key == key then table.remove(SECTIONS, i) end end
    VALID_CATEGORY[key], CATEGORY_TITLE[key], SIDEBAR_ICONS[key] = nil, nil, nil
    lists[key] = nil
    -- its sub-categories stand on their own again
    SUB_PARENT[key] = nil
    for k, p in pairs(SUB_PARENT) do if p == key then SUB_PARENT[k] = nil end end
    for _, r in ipairs(SIDEBAR) do if r.sub == key then r.sub = nil end end
    local list = CysBagsDB and CysBagsDB.custom
    if list then
        for i = #list, 1, -1 do
            if list[i].parent == key then list[i].parent = nil end
            if list[i].key == key then table.remove(list, i) end
        end
    end
    ApplyOrder()
    if CysBagsDB and CysBagsDB.order then SaveOrder() end
    local o = CysBagsDB and CysBagsDB.overrides
    if o then for id, k in pairs(o) do if k == key then o[id] = nil end end end -- its items go back to sorting themselves
end

-- New Items: compare item counts with the last look; anything that went up is new until the bags close
local seenCounts      -- [itemID] = count at the last look (nil until the first look)
local recent = {}     -- [itemID] = true
local function CountAll()
    local t, any = {}, false
    for _, bag in ipairs(BAG_LIST) do
        for slot = 1, (GetNumSlots(bag) or 0) do
            local _, count, _, _, link, itemID = GetSlotItem(bag, slot)
            if link then
                itemID = itemID or tonumber(link:match("item:(%d+)"))
                if itemID then t[itemID] = (t[itemID] or 0) + (count or 1); any = true end
            end
        end
    end
    -- what you wear counts too, so taking gear off (or putting it on) never makes it "new"
    if GetInventoryItemID then
        for slot = 1, 19 do
            local id = GetInventoryItemID("player", slot)
            if id then t[id] = (t[id] or 0) + 1 end
        end
    end
    return t, any
end
local function MarkRecent()
    local cur, any = CountAll()
    if not seenCounts then
        if any then seenCounts = cur end -- the first look only sets the baseline
        return
    end
    for id, n in pairs(cur) do
        if n > (seenCounts[id] or 0) then recent[id] = true end
    end
    for id in pairs(recent) do if not cur[id] then recent[id] = nil end end -- gone again (sold, used up)
    seenCounts = cur
end
function CysBags:ClearRecent()
    wipe(recent)
    local cur, any = CountAll()
    if any then seenCounts = cur end
end

CysBags.filter = "ALL"
CysBags.search = ""
CysBags.dirty = true
CysBags.used, CysBags.total, CysBags.free = 0, 0, 0

--------------------------------------------------------------------------------
-- Widget helpers
--------------------------------------------------------------------------------
local function SolidTexture(parent, layer, color, sublevel)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel or 0)
    t:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    if color == C.border then CysUI.W.TrackEdge(t) end
    return t
end

-- Flat border made of 4 textures drawn inside `parent`'s edges.
local function CreateBorder(parent, thickness, color, layer, sublevel)
    local e = {}
    for i = 1, 4 do e[i] = SolidTexture(parent, layer or "BORDER", color, sublevel) end
    e[1]:SetPoint("TOPLEFT");     e[1]:SetPoint("TOPRIGHT");     e[1]:SetHeight(thickness)
    e[2]:SetPoint("BOTTOMLEFT");  e[2]:SetPoint("BOTTOMRIGHT");  e[2]:SetHeight(thickness)
    e[3]:SetPoint("TOPLEFT");     e[3]:SetPoint("BOTTOMLEFT");   e[3]:SetWidth(thickness)
    e[4]:SetPoint("TOPRIGHT");    e[4]:SetPoint("BOTTOMRIGHT");  e[4]:SetWidth(thickness)
    return e
end

local function SetBorderColor(edges, r, g, b, a)
    for i = 1, #edges do edges[i]:SetColorTexture(r, g, b, a or 1) end
end

local function ShowBorder(edges, show)
    for i = 1, #edges do edges[i]:SetShown(show) end
end

local function CreateText(parent, size, color, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(CysUICompat.Font(), CysUICompat.FontSize(size or 11), "")
    local c = color or C.text
    fs:SetTextColor(c[1], c[2], c[3])
    fs:SetJustifyH(justify or "LEFT")
    return fs
end

--------------------------------------------------------------------------------
-- Item helpers
--------------------------------------------------------------------------------
local function GetItemName(link)
    local n = nameCache[link]
    if not n then
        n = link:match("%[(.-)%]") or "?"
        nameCache[link] = n
        lowerCache[link] = lower(n)
    end
    return n, lowerCache[link]
end

local function GetItemClass(itemID)
    local c = classCache[itemID]
    if c == nil then
        local _, _, _, _, _, classID = GetItemInfoInstant(itemID)
        c = classID
        if c ~= nil then classCache[itemID] = c end
    end
    return c
end

-- Bind on Equip and not bound yet. Read from the item data: building a hidden tooltip for every item on every
-- redraw (as this once did) made every tooltip addon run too, and the game stuttered while sorting.
local boeCache = {} -- [itemID] = true / false once the item is loaded
local function BindsOnEquip(itemID)
    local b = boeCache[itemID]
    if b == nil then
        local name, _, _, _, _, _, _, _, _, _, _, _, _, bindType = GetItemInfo(itemID)
        if not name then CysBags.needInfo = true return false end -- not loaded yet: asked again shortly
        b = bindType == 2
        boeCache[itemID] = b
    end
    return b
end
local function IsBoE(bag, slot)
    local _, _, _, _, _, itemID, bound = GetSlotItem(bag, slot)
    return itemID and not bound and BindsOnEquip(itemID) or false
end
-- Item level for gear you can wear (weapons and armor; not shirts or tabards)
local GetILvl = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
local NO_ILVL = { [""] = true, INVTYPE_NON_EQUIP_IGNORE = true, INVTYPE_BODY = true, INVTYPE_TABARD = true, INVTYPE_BAG = true }
local levelCache, typeCache = {}, {} -- [link] = item level (false = not gear); [itemID] = "type sub-type" for the search
local function GearLevel(link, itemID)
    local known = levelCache[link]
    if known ~= nil then return known or nil end
    local _, _, _, equipLoc, _, classID = GetItemInfoInstant(itemID)
    if (classID ~= 2 and classID ~= 4) or not equipLoc or NO_ILVL[equipLoc] then levelCache[link] = false return nil end
    local lvl = GetILvl and GetILvl(link)
    if not lvl then lvl = select(4, GetItemInfo(link)) end
    if not lvl then return nil end
    levelCache[link] = lvl > 1 and lvl or false
    return levelCache[link] or nil
end
local function TypeWords(itemID)
    local t = typeCache[itemID]
    if not t then
        local _, itype, isub = GetItemInfoInstant(itemID)
        t = lower((itype or "") .. " " .. (isub or ""))
        if itype then typeCache[itemID] = t end
    end
    return t
end

local function Categorize(e)
    if e.isQuest or CLASS_CATEGORY[GetItemClass(e.itemID)] == "QUEST" then return "QUEST" end
    if e.quality == 0 then return "JUNK" end
    if e.isBoE then return "BOE" end -- <--- Catches BoE gear into its own section
    
    local cat = CLASS_CATEGORY[GetItemClass(e.itemID)]
    return cat or "MISC"
end

local function SortEntries(a, b)
    if a.quality ~= b.quality then return a.quality > b.quality end
    if a.name ~= b.name then return a.name < b.name end
    if a.count ~= b.count then return a.count > b.count end
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
end

-- Search matches the item's name, its type ("trade goods", "herb", "cloth"...), a profession name
-- ("herbalism" finds herbs, "mining" ore and stone...), and whatever the game's own bag search matches.
local PROFESSION_WORDS = {
    herbalism = { "herb" }, alchemy = { "herb", "potion", "elixir", "flask" }, mining = { "metal", "stone" },
    blacksmithing = { "metal", "stone" }, engineering = { "parts", "devices", "explosives", "metal" },
    skinning = { "leather" }, leatherworking = { "leather" }, tailoring = { "cloth" }, ["first aid"] = { "cloth", "bandage" },
    enchanting = { "enchanting" }, cooking = { "meat", "cooking" }, fishing = { "fish" },
}
-- "boe" on its own, or with other words in any order ("boe sword"): only items that bind when equipped and aren't
-- bound yet. The rest of the text is searched as usual.
local function MatchesSearch(e, search)
    if search == "" then return true end
    local boe
    if search:find("bind on equip", 1, true) then boe, search = true, search:gsub("bind on equip", "", 1)
    elseif (" " .. search .. " "):find(" boe ", 1, true) then boe, search = true, (" " .. search .. " "):gsub(" boe ", " ", 1) end
    if boe then
        if not e.isBoE then return false end
        search = strtrim(search)
        if search == "" then return true end
    end
    if e.nameLower:find(search, 1, true) then return true end
    local tl = e.typeLower
    if tl and tl:find(search, 1, true) then return true end
    if tl and #search >= 3 then
        for prof, words in pairs(PROFESSION_WORDS) do
            if prof:sub(1, #search) == search then
                for _, w in ipairs(words) do if tl:find(w, 1, true) then return true end end
            end
        end
    end
    -- the game's own bag search (knows more: tooltip words, sets, item kinds)
    if C_Container and C_Container.SetItemSearch and C_Container.GetContainerItemInfo and e.bag and e.slot then
        local ok, info = pcall(C_Container.GetContainerItemInfo, e.bag, e.slot)
        if ok and type(info) == "table" and info.isFiltered == false and CysBags.engineSearch and not boe then return true end
    end
    return false
end

local function IsHighlighted(e)
    for i = 1, #highlighters do
        local fn = highlighters[i]
        local ok, result = pcall(fn, e.itemID, e.bag, e.slot, e.link)
        if ok then
            if result then return true end
        elseif not erroredHighlighters[fn] then
            erroredHighlighters[fn] = true
            geterrorhandler()(result)
        end
    end
    return false
end
--------------------------------------------------------------------------------
-- Equipment Manager sets & Dynamic Set Sub-Categories
--------------------------------------------------------------------------------
local dynamicSetTitles = {}  -- setKey -> Title ("Set: Tank")
ONE.sets = {}                -- itemID -> { every set it is in }, in the Equipment Manager's order
ONE.order = {}               -- setKey -> 1, 2, 3... (its color, and its place in One bag)
-- A set is one exact copy per slot, and the game says where that copy is. A second copy you loot is just an item.
ONE.spots = {}               -- bag * 1000 + slot -> { [setKey] = true }: the set's own copy sits here
ONE.TAIL = 1000             -- sorting: from this rank on an item belongs in the last slots (sets at the bottom)
ONE.any = {}                 -- itemID -> { [setKey] = true }: the game can't find that set's copy, so every copy counts
ONE.memo = {}                -- bag * 1000 + slot -> the list ONE.Of made for it

-- the bag and slot of an Equipment Manager location; nil, true = it is somewhere else (worn, in the bank); nil = not found
function ONE.Where(loc)
    if type(loc) ~= "number" or loc <= 1 or not EquipmentManager_GetLocationData then return nil end
    local ok, d = pcall(EquipmentManager_GetLocationData, loc)
    if not ok or not d then return nil end
    if d.isBags and not d.isBank and d.bag and d.slot then return d.bag * 1000 + d.slot end
    return nil, (d.isPlayer or d.isBank) and true or nil
end
-- the sets this copy belongs to, in order, or nil
function ONE.Of(e)
    local all = e and ONE.sets[e.itemID]
    if not all then return nil end
    if e.spare ~= nil then return not e.spare and all or nil end -- the sorter decides for itself (see Snapshot)
    local at = e.bag * 1000 + e.slot
    local l = ONE.memo[at]
    if l == nil then
        l = {}
        local here, any = ONE.spots[at], ONE.any[e.itemID]
        for _, k in ipairs(all) do
            if (here and here[k]) or (any and any[k]) then l[#l + 1] = k end
        end
        ONE.memo[at] = l
    end
    return l[1] and l or nil
end

local function BuildSetLookup()
    wipe(setLookup)
    wipe(dynamicSetTitles)
    wipe(ONE.sets)
    wipe(ONE.order)
    wipe(ONE.spots)
    wipe(ONE.any)
    wipe(ONE.memo)
    local at = 0

    -- Blizzard's own Equipment Manager
    if C_EquipmentSet and C_EquipmentSet.GetEquipmentSetIDs then
        local okIDs, ids = pcall(C_EquipmentSet.GetEquipmentSetIDs)
        for _, setID in ipairs(okIDs and ids or {}) do
            local okInfo, setName = pcall(C_EquipmentSet.GetEquipmentSetInfo, setID)
            local okItems, items = pcall(C_EquipmentSet.GetItemIDs, setID)
            if okInfo and setName and okItems and type(items) == "table" then
                local setKey = "SET_" .. setName
                dynamicSetTitles[setKey] = "Set: " .. setName
                at = at + 1
                ONE.order[setKey] = at
                VALID_CATEGORY[setKey] = true
                CATEGORY_TITLE[setKey] = "Set: " .. setName
                local okL, locs = pcall(C_EquipmentSet.GetItemLocations, setID)
                for inv, id in pairs(items) do
                    if type(id) == "number" and id > 0 then
                        local spot, elsewhere = ONE.Where(okL and type(locs) == "table" and locs[inv] or nil)
                        if spot then
                            ONE.spots[spot] = ONE.spots[spot] or {}
                            ONE.spots[spot][setKey] = true
                        elseif not elsewhere then
                            ONE.any[id] = ONE.any[id] or {}
                            ONE.any[id][setKey] = true
                        end
                        setLookup[id] = true
                        local l = ONE.sets[id]
                        if not l then l = {}; ONE.sets[id] = l end
                        if l[#l] ~= setKey then l[#l + 1] = setKey end -- two of the same ring count once
                    end
                end
            end
        end
    end
end

-- Resolve category: items belonging to a set return their specific set key ("SET_Tank")
local function ResolveCategory(e)
    if e.highlight == nil then e.highlight = IsHighlighted(e) end
    local overrides = CysBagsDB and CysBagsDB.overrides
    local manual = overrides and overrides[e.itemID]
    if manual and VALID_CATEGORY[manual] then return manual end
    
    -- Check if this copy belongs to a specific named set
    local sets = ONE.Of(e)
    if sets then
        return sets[1]
    end
    if e.highlight then 
        return "SETS" 
    end
    
    return Categorize(e)
end

--------------------------------------------------------------------------------
-- Item buttons (one persistent button per bag/slot - nothing is ever destroyed)
--------------------------------------------------------------------------------
local function UpdateButtonCooldown(btn)
    local cd = btn.cysCooldown
    if not cd then return end
    local start, duration, enable = GetItemCooldown(btn:GetParent():GetID(), btn:GetID())
    CooldownFrame_Set(cd, start or 0, duration or 0, (enable and enable ~= 0) and 1 or 0)
end

local function CreateItemButton(bag, slot)
    local name = "CysBagsItem" .. bag .. "_" .. slot
    local btn = NewItemButton(name, holders[bag], "ContainerFrameItemButtonTemplate")
    if btn.SetBagID then btn:SetBagID(bag) end -- retail item buttons keep their own bag ID
    btn:SetID(slot)
    btn:SetSize(SLOT_SIZE, SLOT_SIZE)

    -- Strip the stock chunky art for the flat look
    local nt = btn:GetNormalTexture()
    if nt then nt:SetAlpha(0) end
    local pt = btn:GetPushedTexture()
    if pt then pt:SetAlpha(0) end
    local ht = btn:GetHighlightTexture()
    if ht then
        ht:SetColorTexture(1, 1, 1, 0.12)
        ht:ClearAllPoints()
        ht:SetAllPoints()
    end
    for _, key in ipairs({ "IconBorder", "IconOverlay", "IconOverlay2", "NewItemTexture",
                           "BattlepayItemTexture", "JunkIcon", "UpgradeIcon", "flash" }) do
        local t = btn[key]
        -- faded rather than only hidden: Blizzard shows IconBorder again on every update (the white edge on common items)
        if t and t.SetAlpha then t:SetAlpha(0) end
        if t and t.Hide then t:Hide() end
    end

    SolidTexture(btn, "BACKGROUND", C.slot):SetAllPoints()

    local icon = btn.icon or _G[name .. "IconTexture"]
    if not icon then icon = btn:CreateTexture(nil, "ARTWORK") end
    icon:ClearAllPoints()
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    btn.cysIcon = icon

    local count = btn.Count or _G[name .. "Count"]
    if not count then
        count = btn:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
        count:SetPoint("BOTTOMRIGHT", -3, 2)
    end
    btn.cysCount = count

    local cd = btn.Cooldown or _G[name .. "Cooldown"]
    if not cd then
        cd = CreateFrame("Cooldown", name .. "Cooldown", btn, "CooldownFrameTemplate")
        cd:SetAllPoints()
    end
    btn.cysCooldown = cd

    -- 1px quality / quest border (set pieces keep their rarity color; they're grouped in Equipment Sets)
    btn.cysQuality = CreateBorder(btn, 1, C.text, "OVERLAY", 5)
    ShowBorder(btn.cysQuality, false)

    -- item level (top left, rarity color) and BoE (bottom left, gold) on gear
    local ilvl = btn:CreateFontString(nil, "OVERLAY")
    ilvl:SetFont(CysUICompat.Font(), CysUICompat.FontSize(10), "OUTLINE")
    ilvl:SetPoint("TOPLEFT", 2, -2)
    ilvl:SetJustifyH("LEFT")
    btn.cysILvl = ilvl
    local boe = btn:CreateFontString(nil, "OVERLAY")
    boe:SetFont(CysUICompat.Font(), CysUICompat.FontSize(9), "OUTLINE")
    boe:SetPoint("BOTTOMLEFT", 2, 2)
    boe:SetTextColor(C.accent[1], C.accent[2], C.accent[3])
    boe:SetText("BoE")
    boe:Hide()
    btn.cysBoE = boe

    -- Alt-click: pin the item (or unpin it). The click picks the item up; we file it and put it back.
    btn:HookScript("PreClick", function(b) b.cysHadCursor = CursorHasItem() end)
    btn:HookScript("OnClick", function(b, button)
        if button ~= "LeftButton" or not IsAltKeyDown() or b.cysHadCursor or not Opt("bagPin") then return end
        local kind, id = GetCursorInfo()
        if kind ~= "item" or not id then return end
        local o = CysBagsDB and CysBagsDB.overrides
        CysBags:AssignCursorItem(o and o[id] == "PINNED" and "ALL" or "PINNED")
    end)

    if CysBags.buttonsProtected == nil then
        CysBags.buttonsProtected = btn:IsProtected() and true or false
    end
    return btn
end

local function GetItemButton(bag, slot)
    local btn = buttons[bag][slot]
    if not btn then
        btn = CreateItemButton(bag, slot)
        buttons[bag][slot] = btn
    end
    return btn
end

-- how strongly an item shows: dimmed when it doesn't match the search, or isn't in the set you lit up
local function ItemAlpha(e)
    local lit = ONE.lit
    if lit and CysBags.one then
        local hit = false
        for _, k in ipairs(ONE.Of(e) or {}) do if k == lit then hit = true end end
        if not hit then return 0.25 end
    end
    if not e then return (CysBags.search or "") == "" and 1 or 0.25 end
    return MatchesSearch(e, CysBags.search) and 1 or 0.25
end

-- One bag marks: a color strip for the set(s) an item is in, a gold dot on new items, grey junk faded
ONE.colors = { { 0.29, 0.56, 1 }, { 1, 0.33, 0.24 }, { 1, 0.6, 0.2 }, { 0.36, 0.8, 0.42 }, { 0.72, 0.45, 1 }, { 0.25, 0.82, 0.85 },
    { 1, 0.5, 0.75 }, { 0.85, 0.85, 0.4 } }
function ONE.Color(setKey) return ONE.colors[((ONE.order[setKey] or 1) - 1) % #ONE.colors + 1] end
function ONE.Choice(key, default)
    local a = CysUIDB and CysUIDB.automation
    local v = a and a[key]
    if v == nil then return default end
    return v
end
function ONE.Marks(btn, e)
    local on = CysBags.one and e
    local m = btn.cysMarks
    if m then
        for i = 1, #m do m[i]:Hide() end
        m.back:Hide(); m.dot:Hide(); m.ring:Hide()
    end
    local junk = on and e.quality == 0 and not e.isQuest and not ONE.sets[e.itemID] and Opt("bagFadeJunk")
    btn.cysIcon:SetAlpha(junk and 0.45 or 1)
    if junk then btn.cysIcon:SetDesaturated(true) end
    if not on then return end
    local sets = ONE.Of(e)
    local n = sets and min(#sets, 3) or 0
    if n == 0 and not e.isRecent then return end
    if not m then
        m = {}
        m.back = btn:CreateTexture(nil, "OVERLAY", nil, 5)
        m.back:SetColorTexture(0, 0, 0, 0.85)
        m.back:SetPoint("BOTTOMLEFT", 1, 1); m.back:SetPoint("BOTTOMRIGHT", -1, 1); m.back:SetHeight(5)
        m.ring = btn:CreateTexture(nil, "OVERLAY", nil, 5)
        m.ring:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
        m.ring:SetVertexColor(0, 0, 0, 0.9)
        m.ring:SetSize(9, 9); m.ring:SetPoint("TOPRIGHT", -2, -2)
        m.dot = btn:CreateTexture(nil, "OVERLAY", nil, 6)
        m.dot:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
        m.dot:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
        m.dot:SetSize(7, 7); m.dot:SetPoint("CENTER", m.ring, "CENTER", 0, 0)
        btn.cysMarks = m
    end
    m.back:SetShown(n > 0)
    local room = SLOT_SIZE - 2 - (n - 1) -- a 1 px gap between two colors
    local x = 1
    for i = 1, n do
        local t = m[i]
        if not t then t = btn:CreateTexture(nil, "OVERLAY", nil, 6); t:SetHeight(4); m[i] = t end
        local w = i == n and (SLOT_SIZE - 1 - x) or floor(room / n)
        local c = ONE.Color(sets[i])
        t:SetColorTexture(c[1], c[2], c[3], 1)
        t:SetWidth(w)
        t:ClearAllPoints(); t:SetPoint("BOTTOMLEFT", x, 1)
        t:Show()
        x = x + w + 1
    end
    m.dot:SetShown(e.isRecent and true or false)
    m.ring:SetShown(e.isRecent and true or false)
end

-- put a button at its place in the list; a button that is there already is left alone (cheap redraws)
function ONE.Place(btn, x, y)
    btn.cysPass = CysBags.pass
    if btn.cysX ~= x or btn.cysY ~= y then
        btn.cysX, btn.cysY = x, y
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", content, "TOPLEFT", x, -y)
    end
end

local function UpdateButton(btn, e)
    btn.cysEntry = e
    btn.cysIcon:SetTexture(e.icon)
    btn.cysIcon:SetDesaturated(e.locked and true or false)

    local countFS = btn.cysCount
    if e.count and e.count > 1 then
        countFS:SetText(e.count)
        countFS:Show()
    else
        countFS:SetText("")
        countFS:Hide()
    end

    local qc = e.quality and e.quality >= 2 and ITEM_QUALITY_COLORS[e.quality]
    if e.isQuest then
        SetBorderColor(btn.cysQuality, C.quest[1], C.quest[2], C.quest[3])
        ShowBorder(btn.cysQuality, true)
    elseif qc then
        SetBorderColor(btn.cysQuality, qc.r, qc.g, qc.b)
        ShowBorder(btn.cysQuality, true)
    else
        ShowBorder(btn.cysQuality, false)
    end

    if e.ilvl and Opt("bagItemLevel") then
        local c = (e.quality and e.quality >= 2 and ITEM_QUALITY_COLORS[e.quality]) or nil
        if c then btn.cysILvl:SetTextColor(c.r, c.g, c.b) else btn.cysILvl:SetTextColor(C.text[1], C.text[2], C.text[3]) end
        btn.cysILvl:SetText(e.ilvl)
        btn.cysILvl:Show()
    else
        btn.cysILvl:Hide()
    end
    btn.cysBoE:SetShown(e.isBoE and Opt("bagBoEText") and true or false)

    ONE.Marks(btn, e)
    btn:SetAlpha(ItemAlpha(e))
    UpdateButtonCooldown(btn)
end

-- An empty slot in the All Slots view: the plain dark square, still a working drop target
local function UpdateEmptyButton(btn)
    btn.cysEntry = nil
    btn.cysIcon:SetTexture(nil)
    btn.cysIcon:SetDesaturated(false)
    btn.cysCount:SetText("")
    btn.cysCount:Hide()
    if btn.cysILvl then btn.cysILvl:Hide() end -- an empty slot keeps nothing from the item that left it
    if btn.cysBoE then btn.cysBoE:Hide() end
    if CysBags.one then -- a thin edge, so the grid reads as slots
        if btn:GetParent():GetID() > LAST_NORMAL_BAG then SetBorderColor(btn.cysQuality, 0.2, 0.36, 0.28) -- reagents only: a green tint
        else SetBorderColor(btn.cysQuality, C.line[1], C.line[2], C.line[3]) end
        ShowBorder(btn.cysQuality, true)
    else
        ShowBorder(btn.cysQuality, false)
    end
    ONE.Marks(btn, nil)
    btn:SetAlpha(ItemAlpha(nil))
    UpdateButtonCooldown(btn)
end

local function GetSectionHeader(key)
    local h = sectionHeaders[key]
    if h then return h end
    h = CreateFrame("Frame", nil, content)
    h:SetSize(CONTENT_W, SECTION_H)
    h.label = CreateText(h, 11, C.text)
    h.label:SetPoint("LEFT", 0, 0)
    h.line = SolidTexture(h, "ARTWORK", C.line)
    h.line:SetHeight(1)
    h.line:SetPoint("LEFT", h.label, "RIGHT", 8, 0)
    h.line:SetPoint("RIGHT", h, "RIGHT", 0, 0)
    sectionHeaders[key] = h
    return h
end

-- small dim label for one set inside All Slots' Equipment Sets block (no rule line; kept with the headers so
-- Layout hides it with them)
local SUB_H = 16
local function GetSubHeader(key)
    local h = sectionHeaders[key]
    if h then return h end
    h = CreateFrame("Frame", nil, content)
    h:SetSize(CONTENT_W, SUB_H)
    h.label = CreateText(h, 10, C.accent) -- the gold active-category color, so set names stand out
    h.label:SetPoint("LEFT", 4, 0)
    sectionHeaders[key] = h
    return h
end

--------------------------------------------------------------------------------
-- Collect / Layout / Refresh
--------------------------------------------------------------------------------
function CysBags:Collect()
    for _, list in pairs(lists) do wipe(list) end
    for _, s in ipairs(SECTIONS) do lists[s.key] = lists[s.key] or {} end
    local useRecent = Opt(self.one and "bagNewMark" or "bagRecent")
    if useRecent then MarkRecent() end
    for _, t in pairs(slotEntries) do wipe(t) end
    wipe(counts)
    BuildSetLookup()

    -- Ensure a list container exists for every dynamic set category
    for setKey in pairs(dynamicSetTitles) do
        if not lists[setKey] then lists[setKey] = {} end
    end

    -- Drop the isolate-one-bag filter if that bag was unequipped
    local bagFilter = self.bagFilter
    if bagFilter and (GetNumSlots(bagFilter) or 0) == 0 then
        bagFilter = nil
        self.bagFilter = nil
    end

    local n, used, total = 0, 0, 0
    for _, bag in ipairs(BAG_LIST) do
        local slots = GetNumSlots(bag) or 0
        local counted = bag >= FIRST_BAG and bag <= LAST_NORMAL_BAG
        if counted then total = total + slots end
        for slot = 1, slots do
            local icon, count, locked, quality, link, itemID, bound = GetSlotItem(bag, slot)
            if link then
                if counted then used = used + 1 end
                itemID = itemID or tonumber(link:match("item:(%d+)"))
                if itemID and (not bagFilter or bagFilter == bag) then
                    n = n + 1
                    local e = entryPool[n]
                    if not e then e = {}; entryPool[n] = e end
                    e.bag, e.slot, e.link, e.itemID = bag, slot, link, itemID
                    e.icon, e.count, e.locked = icon, count or 1, locked
                    e.quality = quality or select(3, GetItemInfo(link)) or 1
                    e.name, e.nameLower = GetItemName(link)
                    e.typeLower = TypeWords(itemID)
                    e.isQuest = IsQuestSlot(bag, slot)
                    slotEntries[bag] = slotEntries[bag] or {}
                    slotEntries[bag][slot] = e
                    e.highlight = nil -- recomputed by ResolveCategory
                    e.isBoE = not bound and BindsOnEquip(itemID)
                    e.ilvl = GearLevel(link, itemID)
                    
                    local category = (bag == KEYRING and "KEYRING") or (bag > LAST_NORMAL_BAG and "REAGENT") or ResolveCategory(e)
                    e.category = category -- All Slots uses this to lift set pieces into a block of their own
                    if not lists[category] then lists[category] = {} end
                    lists[category][#lists[category] + 1] = e
                    -- new since the bags were last closed: also listed under New Items (pinned ones stay pinned)
                    e.isRecent = useRecent and recent[itemID] and category ~= "PINNED" or nil
                    if e.isRecent then lists.RECENT[#lists.RECENT + 1] = e end
                end
            end
        end
    end

    -- Sort standard sections
    for _, s in ipairs(SECTIONS) do
        sort(lists[s.key], SortEntries)
        counts[s.key] = #lists[s.key]
    end

    -- Sort and accumulate dynamic set sub-categories
    local totalSetItems = 0
    for setKey in pairs(dynamicSetTitles) do
        if lists[setKey] then
            sort(lists[setKey], SortEntries)
            counts[setKey] = #lists[setKey]
            totalSetItems = totalSetItems + counts[setKey]

            -- Populate master SETS list for the combined All Items view
            for i = 1, #lists[setKey] do
                local item = lists[setKey][i]
                local exists = false
                for j = 1, #lists["SETS"] do
                    if lists["SETS"][j] == item then exists = true; break end
                end
                if not exists then
                    tinsert(lists["SETS"], item)
                end
            end
        end
    end
    sort(lists["SETS"], SortEntries)
    counts.SETS = #lists["SETS"]

    counts.ALL = n
    counts.SLOTS = bagFilter and (GetNumSlots(bagFilter) or 0) or total
    -- a category's sidebar number includes its sub-categories
    wipe(famCounts)
    for key, p in pairs(SUB_PARENT) do famCounts[p] = (famCounts[p] or 0) + (counts[key] or 0) end
    self.used, self.total, self.free = used, total, total - used

    -- First open after login: if the remembered category is empty now, start on All Items instead
    if self.restoredFilter then
        self.restoredFilter = nil
        local f = self.filter
        if f ~= "ALL" and f ~= "SLOTS" and Fam(f) == 0 then self.filter = "ALL" end
    end
end

-- buttons this redraw did not place
function ONE.HideRest()
    local pass = CysBags.pass
    for _, bag in ipairs(BAG_LIST) do
        for _, btn in pairs(buttons[bag]) do
            if btn.cysPass ~= pass and btn:IsShown() then btn:Hide() end
        end
    end
end

function CysBags:Layout()
    self.pass = (self.pass or 0) + 1
    for _, h in pairs(sectionHeaders) do h:Hide() end
    wipe(activeButtons)
    for _, f in ipairs(self.fillers or {}) do f:Hide() end
    for _, p in ipairs(self.plusSlots or {}) do p:Hide() end
    for _, c in ipairs(ONE.chips or {}) do c:Hide() end
    if self.one then return self:LayoutOne() end
    local usedFillers, usedPlus = 0, 0
    -- "+" at the end of a category: drop an item on it to move the item into that category
    local carrying = CursorHasItem() and true or false
    local function Plus(key, x, yy)
        usedPlus = usedPlus + 1
        self.plusSlots = self.plusSlots or {}
        local p = self.plusSlots[usedPlus]
        if not p then
            p = CreateFrame("Button", nil, content)
            p:SetSize(SLOT_SIZE, SLOT_SIZE)
            SolidTexture(p, "BACKGROUND", { C.slot[1], C.slot[2], C.slot[3], 0.45 }):SetAllPoints()
            p.edges = CreateBorder(p, 1, C.line, "BORDER")
            p.text = CreateText(p, 16, C.dim, "CENTER")
            p.text:SetPoint("CENTER", 0, 1)
            p.text:SetText("+")
            p:SetScript("OnEnter", function(s)
                SetBorderColor(s.edges, C.accent[1], C.accent[2], C.accent[3], 0.9)
                s.text:SetTextColor(C.accent[1], C.accent[2], C.accent[3])
                GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
                GameTooltip:SetText("Move to " .. (CATEGORY_TITLE[s.key] or s.key), 1, 1, 1)
                GameTooltip:AddLine("Drop an item here.", 0.8, 0.8, 0.8)
                GameTooltip:Show()
            end)
            p:SetScript("OnLeave", function(s)
                SetBorderColor(s.edges, C.line[1], C.line[2], C.line[3], 1)
                s.text:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
                GameTooltip:Hide()
            end)
            p:SetScript("OnClick", function(s) if CursorHasItem() then CysBags:AssignCursorItem(s.key) end end)
            p:SetScript("OnReceiveDrag", function(s) CysBags:AssignCursorItem(s.key) end)
            self.plusSlots[usedPlus] = p
        end
        p.key = key
        p:ClearAllPoints()
        p:SetPoint("TOPLEFT", content, "TOPLEFT", x, -yy)
        p:Show()
    end
    local function WantsPlus(key)
        return Opt("bagPlusSlots") and VALID_CATEGORY[key] and key ~= "SETS" and not key:find("^SET_")
    end
    -- empty dark slots that finish a section's last row, so every section is a neat block (look only)
    local function Filler(x, yy)
        usedFillers = usedFillers + 1
        self.fillers = self.fillers or {}
        local f = self.fillers[usedFillers]
        if not f then
            f = CreateFrame("Frame", nil, content)
            f:SetSize(SLOT_SIZE, SLOT_SIZE)
            SolidTexture(f, "BACKGROUND", { C.slot[1], C.slot[2], C.slot[3], 0.45 }):SetAllPoints()
            CreateBorder(f, 1, C.line, "BORDER")
            self.fillers[usedFillers] = f
        end
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", content, "TOPLEFT", x, -yy)
        f:Show()
    end

    local filter, y, any = self.filter, 0, false

    -- Helper function to render an item section
    local function RenderSection(key, title)
        local list = lists[key]
        if not list then return end
        -- All Items: what is under New Items is not shown twice
        if filter == "ALL" and key ~= "RECENT" and #(lists.RECENT or {}) > 0 then
            local keep = {}
            for i = 1, #list do if not list[i].isRecent then keep[#keep + 1] = list[i] end end
            list = keep
        end
        local n = #list
        local plus = WantsPlus(key)
        -- Pinned and your own categories show while you carry an item, even when empty, so you can drop on them
        local showEmpty = n == 0 and plus and carrying and (key == "PINNED" or key:find("^CUSTOM_"))
        if n > 0 or showEmpty then
            any = true
            local h = GetSectionHeader(key)
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
            h.label:SetText(format("%s |cff777777(%d)|r", title, n))
            h:Show()
            y = y + SECTION_H + 6

            for i = 1, n do
                local e = list[i]
                local btn = GetItemButton(e.bag, e.slot)
                local col = (i - 1) % COLS
                local row = floor((i - 1) / COLS)
                ONE.Place(btn, col * STEP, y + row * STEP)
                UpdateButton(btn, e)
                btn:Show()
                activeButtons[#activeButtons + 1] = btn
            end
            local cells = n
            if plus then
                cells = n + 1
                Plus(key, (n % COLS) * STEP, y + floor(n / COLS) * STEP)
            end
            for i = cells + 1, ceil(cells / COLS) * COLS do
                Filler(((i - 1) % COLS) * STEP, y + floor((i - 1) / COLS) * STEP)
            end
            y = y + ceil(cells / COLS) * STEP - SLOT_GAP + SECTION_GAP
        end
    end

    -- All Slots: every real slot in bag order, empty ones included
    if filter == "SLOTS" then
        local i, extra = 0, 0
        -- start a new headed block on a fresh row (with no slots above it, the header sits at the very top)
        local function BlockHeader(key, text)
            local top
            if i > 0 then
                i = ceil(i / COLS) * COLS
                top = (i / COLS) * STEP + extra - SLOT_GAP + SECTION_GAP
                extra = extra - SLOT_GAP + SECTION_GAP + SECTION_H + 6
            else
                top = 0
                extra = extra + SECTION_H + 6
            end
            local h = GetSectionHeader(key)
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -top)
            h.label:SetText(text)
            h:Show()
        end
        local function PlaceSlot(bag, slot, e)
            i = i + 1
            local btn = GetItemButton(bag, slot)
            ONE.Place(btn, ((i - 1) % COLS) * STEP, floor((i - 1) / COLS) * STEP + extra)
            if e then UpdateButton(btn, e) else UpdateEmptyButton(btn) end
            btn:Show()
            activeButtons[#activeButtons + 1] = btn
        end
        -- pieces of a saved Equipment Manager set come out of the ordinary slots and get an
        -- "Equipment Sets" block of their own, under the ordinary slots and above the reagent bag and keyring
        local setSlots, setsDone = {}, false
        local function IsSetEntry(e)
            local c = e and e.category
            return c == "SETS" or (type(c) == "string" and c:find("^SET_") ~= nil)
        end
        local function SetsBlock()
            if setsDone then return end
            setsDone = true
            if #setSlots == 0 then return end
            sort(setSlots, function(a, b)
                local ta, tb = CATEGORY_TITLE[a.category] or a.category, CATEGORY_TITLE[b.category] or b.category
                if ta ~= tb then return ta < tb end
                return SortEntries(a, b)
            end)
            BlockHeader("SETS_SLOTS", format("%s |cff777777%d|r", CATEGORY_TITLE["SETS"] or "Equipment Sets", #setSlots))
            -- one small label per set ("Fury 6"), each set starting on a row of its own
            local groups = {}
            for _, e in ipairs(setSlots) do
                local g = groups[#groups]
                if not g or g.key ~= e.category then
                    g = { key = e.category, items = {} }
                    groups[#groups + 1] = g
                end
                g.items[#g.items + 1] = e
            end
            for gi, g in ipairs(groups) do
                i = ceil(i / COLS) * COLS
                local top = (i / COLS) * STEP + extra
                if gi > 1 then -- a little air under the previous set's last row
                    top = top - SLOT_GAP + 4
                    extra = extra - SLOT_GAP + 4
                end
                local name = g.key == "SETS" and "Other"
                    or ((CATEGORY_TITLE[g.key] or g.key):gsub("^%a+: ", ""):gsub("^SET_", ""))
                local h = GetSubHeader("SETSUB_" .. gi)
                h:ClearAllPoints()
                h:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -top)
                h.label:SetText(format("%s |cff888888%d|r", name, #g.items))
                h:Show()
                extra = extra + SUB_H
                for _, e in ipairs(g.items) do PlaceSlot(e.bag, e.slot, e) end
            end
        end
        for _, bag in ipairs(BAG_LIST) do
            if not self.bagFilter or self.bagFilter == bag then
                local entries = slotEntries[bag]
                local slots = GetNumSlots(bag) or 0
                -- the reagent bag's and the keyring's slots get a block of their own under the ordinary ones
                local special = bag == KEYRING or bag > LAST_NORMAL_BAG
                if special then SetsBlock() end
                local used, last = 0, 0
                if special then
                    for s = 1, slots do if entries and entries[s] then used = used + 1; last = s end end
                end
                -- only keys fit the keyring: show up to the last key, at least one free slot, to the end of that row
                local shown = slots
                if bag == KEYRING then shown = min(slots, ceil((last + 1) / COLS) * COLS) end
                if special and slots > 0 and i > 0 then
                    BlockHeader(bag == KEYRING and "KEYRING_SLOTS" or "REAGENT_SLOTS",
                        format("%s |cff777777%d / %d|r", bag == KEYRING and "Keyring" or "Reagent Bag", used, slots))
                end
                for slot = 1, shown do
                    local e = entries and entries[slot]
                    if not special and IsSetEntry(e) then
                        setSlots[#setSlots + 1] = e
                    else
                        PlaceSlot(bag, slot, e)
                    end
                end
            end
        end
        SetsBlock() -- no reagent bag or keyring shown: the sets go last
        any = i > 0
        y = ceil(i / COLS) * STEP + extra - SLOT_GAP + SECTION_GAP
    end

    -- 2. When specifically clicking the "SETS" sidebar tab, split them into individual set sub-headers
    if filter == "SETS" then
        local sortedSets = {}
        for setKey, setTitle in pairs(dynamicSetTitles) do
            tinsert(sortedSets, { key = setKey, title = setTitle })
        end
        sort(sortedSets, function(a, b) return a.title < b.title end)

        for _, setInfo in ipairs(sortedSets) do
            RenderSection(setInfo.key, setInfo.title)
        end

        -- Fallback if no named sets exist
        if #sortedSets == 0 then
            RenderSection("SETS", CATEGORY_TITLE["SETS"] or "Equipment Sets")
        end
    end

    -- 2b. One equipment set picked in the sidebar (its row under Equipment Sets)
    if filter:find("^SET_") then
        RenderSection(filter, dynamicSetTitles[filter] or filter)
    end

    -- 3. Render standard non-set categories
    -- (in All Items the Equipment Sets show as one block, at the place the sidebar order gives them; a category
    -- picked in the sidebar also shows its sub-categories, each under "Category: Sub-category")
    for _, sec in ipairs(SECTIONS) do
        if sec.key == "SETS" then
            if filter == "ALL" then RenderSection("SETS", CATEGORY_TITLE["SETS"] or "Equipment Sets") end
        elseif filter == "ALL" or filter == sec.key or SUB_PARENT[sec.key] == filter then
            local title, p = sec.title, SUB_PARENT[sec.key]
            if p and filter ~= sec.key then title = SideLabel(p) .. ": " .. title end
            RenderSection(sec.key, title)
        end
    end

    ONE.HideRest()
    local contentH = max(y - SECTION_GAP, 1)
    content:SetHeight(contentH)
    self.emptyText:SetShown(not any)
    -- Auto-size (switch: /cui > Automation): the window grows or shrinks to fit the items, so nothing scrolls,
    -- up to 85% of the screen height. Otherwise it keeps its own height and the content scrolls.
    -- The window keeps the height the All Items view needs, whichever category is showing, so it does not
    -- jump about as you click through the sidebar (it only grows past that when a view needs more room).
    local allH = 0
    for _, sec in ipairs(SECTIONS) do
        local n = sec.key ~= "RECENT" and lists[sec.key] and #lists[sec.key] or 0
        if n > 0 then allH = allH + SECTION_H + 6 + ceil(n / COLS) * STEP - SLOT_GAP + SECTION_GAP end
    end
    allH = max(allH - SECTION_GAP, 1)
    if not self.bagFilter then self.allItemsH = allH end -- one bag picked in the footer: keep the full size too
    self:FitHeight(max(self.allItemsH or allH, contentH))
end

--------------------------------------------------------------------------------
-- One bag: every slot in one grid, like a single big bag (Bags page: Bag style)
--   Never scrolls and stays small: the window is always exactly as tall as its slots, there are no headings (only a
--   small gap between groups), and it adds columns by itself before it would get taller than the screen allows.
--   Order: pinned items, the slots (equipment sets marked where they are, or in a block after them), the reagent bag,
--   the keys (key button).
--------------------------------------------------------------------------------
ONE.GAP, ONE.LINE = 8, 18 -- px between two groups; height of a line of text (bag name, set names)
-- a bag's name (Split by bag): gold on the left, free slots on the right
function ONE.Head(key, y, text, right)
    local h = sectionHeaders[key]
    if not h then
        h = CreateFrame("Frame", nil, content)
        h:SetSize(CONTENT_W, 14)
        h.label = CreateText(h, 11, C.accent)
        h.label:SetPoint("LEFT", 1, 0)
        h.right = CreateText(h, 11, C.dim, "RIGHT")
        h.right:SetPoint("RIGHT", -1, 0)
        sectionHeaders[key] = h
    end
    h:SetWidth(CONTENT_W)
    h.label:SetText(text)
    h.right:SetText(right or "")
    h:ClearAllPoints()
    h:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
    h:Show()
end
function ONE.SetName(key)
    return ((CATEGORY_TITLE[key] or key):gsub("^%a+: ", ""):gsub("^SET_", ""))
end
-- the key to the color strips: one short line of set names; click one to light up its items
function ONE.Chip(i)
    ONE.chips = ONE.chips or {}
    local c = ONE.chips[i]
    if c then return c end
    c = CreateFrame("Button", nil, content)
    c:SetHeight(14)
    c.bar = c:CreateTexture(nil, "ARTWORK")
    c.bar:SetSize(8, 8)
    c.bar:SetPoint("LEFT", 1, 0)
    c.label = CreateText(c, 11, C.text)
    c.label:SetPoint("LEFT", 14, 0)
    function c:Paint()
        local t = (ONE.lit == self.key or self.hot) and C.accent or C.text
        self.label:SetTextColor(t[1], t[2], t[3])
    end
    c:SetScript("OnEnter", function(s)
        s.hot = true; s:Paint()
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:SetText(ONE.SetName(s.key), 1, 1, 1)
        GameTooltip:AddLine(ONE.lit == s.key and "Click to show everything again." or "Click to light up this set.", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    c:SetScript("OnLeave", function(s) s.hot = false; s:Paint(); GameTooltip:Hide() end)
    c:SetScript("OnClick", function(s)
        ONE.lit = ONE.lit ~= s.key and s.key or nil
        for _, o in ipairs(ONE.chips) do o:Paint() end
        CysBags:ApplySearch()
        GameTooltip:Hide()
    end)
    ONE.chips[i] = c
    return c
end

function CysBags:LayoutOne()
    local marks = ONE.Choice("bagSetStyle", "marks") == "marks" -- set items stay in their slots, with the color strip
    local packed = ONE.Choice("bagEmpty", "all") == "one" -- the empty slots as one slot with a number
    local split = ONE.Choice("bagSplitBags", false)
    local bagFilter = self.bagFilter

    -- 1) sort everything into groups: { { bag, slot, entry, number }, ..., title, right, names }
    local groups = {}
    local function Group() local g = {}; groups[#groups + 1] = g; return g end
    local function Slots(g, bag, upTo, skip) -- a bag's slots into a group; empty ones as one slot if you like
        local entries, free, at = slotEntries[bag], 0, nil
        for slot = 1, upTo do
            local e = entries and entries[slot]
            if e then
                if not (skip and skip(e)) then g[#g + 1] = { bag, slot, e } end
            else
                free = free + 1
                if not packed then g[#g + 1] = { bag, slot } else at = at or slot end
            end
        end
        return free, at
    end
    local pinned, inSet, have = {}, {}, {}
    local function Lift(e) -- pinned items and (unless marked in place) set items leave the plain grid
        if e.category == "PINNED" then pinned[#pinned + 1] = { e.bag, e.slot, e } return true end
        if not marks and (ONE.Of(e) or e.category == "SETS") then inSet[#inSet + 1] = { e.bag, e.slot, e } return true end
    end
    local grid = not split and Group() or nil
    local free, freeBag, freeSlot = 0, nil, nil
    for bag = FIRST_BAG, LAST_NORMAL_BAG do
        local n = GetNumSlots(bag) or 0
        if n > 0 and (not bagFilter or bagFilter == bag) then
            local g = grid or Group()
            local f, at = Slots(g, bag, n, Lift)
            if split then
                g.title = bag == 0 and (BACKPACK_TOOLTIP or "Backpack")
                    or (C_Container and C_Container.GetBagName and C_Container.GetBagName(bag)) or ("Bag " .. bag)
                g.right = f .. " free"
                if at then g[#g + 1] = { bag, at, nil, f } end
            elseif at then
                free = free + f
                if not freeBag then freeBag, freeSlot = bag, at end
            end
        end
    end
    if freeBag then grid[#grid + 1] = { freeBag, freeSlot, nil, free } end
    -- pinned items simply come first
    sort(pinned, function(a, b) return SortEntries(a[3], b[3]) end)
    if split and #pinned > 0 then
        tinsert(groups, 1, pinned)
    elseif grid then
        for i, c in ipairs(pinned) do tinsert(grid, i, c) end
    end
    if #inSet > 0 then
        local function At(c) return ONE.order[(ONE.Of(c[3]) or {})[1] or ""] or 999 end
        sort(inSet, function(a, b)
            local x, z = At(a), At(b)
            if x ~= z then return x < z end
            return SortEntries(a[3], b[3])
        end)
        groups[#groups + 1] = inSet
    end
    for _, list in pairs(slotEntries) do
        for _, e in pairs(list) do for _, k in ipairs(ONE.Of(e) or {}) do have[k] = true end end
    end
    -- in their slots: the line names every set, worn or not, so putting a set on or off never moves what is under it
    if marks then for k in pairs(ONE.order) do have[k] = true end end
    local names = {}
    for k in pairs(have) do names[#names + 1] = k end
    sort(names, function(a, b) return (ONE.order[a] or 0) < (ONE.order[b] or 0) end)
    if ONE.lit and not have[ONE.lit] then ONE.lit = nil end
    if #names > 0 then (marks and Group() or inSet).names = names end
    if LAST_BAG > LAST_NORMAL_BAG and (not bagFilter or bagFilter == LAST_BAG) then
        local n = GetNumSlots(LAST_BAG) or 0
        if n > 0 then
            local g = Group()
            local f, at = Slots(g, LAST_BAG, n)
            if at then g[#g + 1] = { LAST_BAG, at, nil, f } end
            if split then g.title, g.right = "Reagent Bag", f .. " free" end
        end
    end
    local keys = 0
    for _ in pairs(slotEntries[KEYRING] or {}) do keys = keys + 1 end
    if keys > 0 and CysBagsDB.oneKeys and not bagFilter then
        local g = Group()
        for slot = 1, GetNumSlots(KEYRING) do
            local e = slotEntries[KEYRING][slot]
            if e then g[#g + 1] = { KEYRING, slot, e } end
        end
        if split then g.title = "Keyring" end
    end
    if self.keyBtn and not bagFilter then self.keyBtn:SetShown(keys > 0); self.keyBtn:Paint() end

    -- 2) how tall is that? Too tall for the screen: more columns, never a scroll bar
    local function Height(cols)
        local h = 0
        for _, g in ipairs(groups) do
            if #g > 0 or g.names then
                if h > 0 then h = h + ONE.GAP end
                if g.title or g.names then h = h + ONE.LINE end
                if #g > 0 then h = h + ceil(#g / cols) * STEP - SLOT_GAP end
            end
        end
        return max(h, SLOT_SIZE)
    end
    if not bagFilter then
        local cols = max(ONE.minCols, min(tonumber(ONE.Choice("bagCols", ONE.cols)) or ONE.cols, ONE.maxCols))
        local room = (UIParent:GetHeight() or 768) / ((frame:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)) * 0.85
            - HEADER_H - FOOTER_H - ONE.padV * 2 - 2
        while cols < ONE.maxCols and Height(cols) > room do cols = cols + 1 end
        if cols ~= COLS or math.abs((frame:GetWidth() or 0) - ONE.Width(cols)) >= 1 then
            self.styling = true
            COLS = cols
            CONTENT_W = COLS * STEP - SLOT_GAP
            content:SetWidth(CONTENT_W)
            self:SetWindowWidth(ONE.Width(cols))
            self.styling = nil
        end
    end

    -- 3) draw it
    local y, chip = 0, 0
    for gi, g in ipairs(groups) do
        if #g > 0 or g.names then
            if y > 0 then y = y + ONE.GAP end
            if g.title then
                ONE.Head("ONE_" .. gi, y, g.title, g.right)
                y = y + ONE.LINE
            elseif g.names then
                local x = 0
                for _, k in ipairs(g.names) do
                    chip = chip + 1
                    local c = ONE.Chip(chip)
                    c.key = k
                    local col = ONE.Color(k)
                    c.bar:SetColorTexture(col[1], col[2], col[3], 1)
                    c.label:SetText(ONE.SetName(k))
                    local w = ceil(c.label:GetStringWidth()) + 16
                    if x + w > CONTENT_W then break end -- one line only; the strips still show the rest
                    c:SetWidth(w)
                    c:ClearAllPoints()
                    c:SetPoint("TOPLEFT", content, "TOPLEFT", x, -y)
                    c:Paint()
                    c:Show()
                    x = x + w + 12
                end
                y = y + ONE.LINE
            end
            for i, c in ipairs(g) do
                local btn = GetItemButton(c[1], c[2])
                ONE.Place(btn, ((i - 1) % COLS) * STEP, y + floor((i - 1) / COLS) * STEP)
                if c[3] then UpdateButton(btn, c[3]) else UpdateEmptyButton(btn) end
                if c[4] then btn.cysCount:SetText(c[4]); btn.cysCount:Show() end
                btn:Show()
                activeButtons[#activeButtons + 1] = btn
            end
            if #g > 0 then y = y + ceil(#g / COLS) * STEP - SLOT_GAP end
        end
    end

    ONE.HideRest()
    y = max(y, SLOT_SIZE)
    content:SetHeight(y)
    scroll:SetVerticalScroll(0)
    self.emptyText:Hide()
    if not bagFilter then self.oneH = y end -- one bag picked in the footer: keep the window's size
    self:FitHeight(max(self.oneH or y, y))
end

-- the header and footer of each style. One bag: search between the name and the icons, no sidebar.
function CysBags:PlaceHeader()
    local one = self.one
    local sb = self.searchBox
    sb:ClearAllPoints()
    self.junkBtn:ClearAllPoints()
    self.sortBtn:ClearAllPoints()
    if not one then
        sb:SetWidth(160)
        sb:SetPoint("RIGHT", self.gearBtn, "LEFT", -10, 0)
    end
    local left = one and self.gearBtn or sb
    if self.junkBtn:IsShown() then
        self.junkBtn:SetPoint("RIGHT", left, "LEFT", -10, 0)
        self.sortBtn:SetPoint("RIGHT", self.junkBtn, "LEFT", -8, 0)
    else
        self.sortBtn:SetPoint("RIGHT", left, "LEFT", -10, 0)
    end
    if one then
        local de = _G.CysBagsDisenchantButton -- left of Sort, for Enchanters
        sb:SetPoint("LEFT", header.addonTitle, "RIGHT", 12, 0)
        sb:SetPoint("RIGHT", self.sortBtn, "LEFT", (de and de:IsShown()) and -36 or -10, 0)
    end
    header.title:SetShown(not one)
    footer.bagSlots[1]:ClearAllPoints()
    footer.bagSlots[1]:SetPoint("LEFT", footer, "LEFT", one and 62 or 112, 0)
    if not one and self.keyBtn then self.keyBtn:Hide() end
    sidebar:SetShown(not one)
    scroll:ClearAllPoints()
    if one then
        scroll:SetPoint("TOPLEFT", header, "BOTTOMLEFT", PAD, -ONE.padV)
        scroll:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", -PAD, ONE.padV)
    else
        scroll:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", PAD, -PAD)
        scroll:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", -PAD, PAD)
    end
    self:UpdateHeader()
end

function ONE.Width(cols) return PAD * 2 + 2 + cols * STEP - SLOT_GAP end
-- a new window width; the side nearest the screen edge stays where it is
function CysBags:SetWindowWidth(want)
    local from = frame:GetWidth() or want
    local m = CysUI.movers and CysUI.movers.bags
    if not m then frame:SetWidth(want) return end
    CysUIDB.layout = CysUIDB.layout or {}
    local e = CysUIDB.layout.bags or {}
    CysUIDB.layout.bags = e
    local cx, cy = frame:GetCenter()
    local ux, uy = UIParent:GetCenter()
    if cx and ux and math.abs(want - from) >= 1 then
        local s = (frame:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
        e.point = "CENTER"
        e.x = floor(cx * s - ux + (cx * s > ux and -1 or 1) * (want - from) * s / 2 + 0.5)
        e.y = floor(cy * s - uy + 0.5)
    end
    e.width = want
    CysUI:ApplyLayout("bags")
end

-- Bag style and Columns from the Bags page. Each style keeps its own width; the side of the window nearest the
-- screen edge stays where it is. Waits for the end of a fight (the window can't change then).
function CysBags:ApplyStyle()
    if not frame then return end
    if InCombatLockdown() and (frame:IsProtected() or self.buttonsProtected) then self.stylePending = true return end
    self.stylePending = nil
    CysUIDB.automation = CysUIDB.automation or {}
    local auto = CysUIDB.automation
    local one = auto.bagStyle == "one" and true or nil
    local first = not self.styled
    self.styled = true
    if first and not one then return end -- Categories at login: everything is in place already
    local from = floor((frame:GetWidth() or FRAME_W) + 0.5)
    if one and not self.one and not first then auto.bagCatsW = from end
    local changed = one ~= self.one
    if not one and not changed then return end
    self.one = one
    if changed then
        CysBagsDB.growUp = nil
        ONE.lit = nil
        self.bagFilter = nil
        self:PlaceHeader()
    end
    local want = from
    if one then
        auto.bagCols = max(ONE.minCols, min(tonumber(auto.bagCols) or ONE.cols, ONE.maxCols))
        want = ONE.Width(auto.bagCols)
    elseif changed then
        want = auto.bagCatsW or (SIDEBAR_W + PAD * 2 + 2 + 12 * STEP - SLOT_GAP)
    end
    COLS = nil -- re-flow for the new width
    self.styling = true
    local m = CysUI.movers and CysUI.movers.bags
    if m then
        m.opts.minW = one and ONE.Width(ONE.minCols) or (SIDEBAR_W + PAD * 2 + 2 + MIN_COLS * STEP - SLOT_GAP)
        m.opts.maxW = one and ONE.Width(ONE.maxCols) or (SIDEBAR_W + PAD * 2 + 2 + MAX_COLS * STEP - SLOT_GAP)
        m.defW = one and ONE.Width(ONE.cols) or FRAME_W
    end
    self:SetWindowWidth(want)
    if COLS == nil then self:ApplySize(want) end
    self.styling = nil
    self.dirty = true
    if frame:IsShown() then self:Refresh() end
end


local function AutoSize()
    local auto = CysUIDB and CysUIDB.automation
    return not (auto and auto.bagsAutoSize == false)
end

-- Set the window height for the content; the top edge stays where it is (the window grows downwards)
-- minOnly: only grow when the sidebar rows no longer fit (also with Auto-size off)
function CysBags:FitHeight(contentH, minOnly)
    if not frame or self.fitting or not (minOnly or self.one or AutoSize()) then return end
    -- opened in a fight: the window can't change size then (the game blocks it). It is redrawn when the fight ends.
    if InCombatLockdown() and frame:IsProtected() then return end
    local minH = max(HEADER_H + FOOTER_H + (self.sidebarH or 320), 200) -- the sidebar's rows must still fit
    if self.one then minH = 120 end
    local want
    if minOnly then
        want = floor(max(minH, frame:GetHeight() or 0) + 0.5)
    else
        want = HEADER_H + FOOTER_H + PAD * 2 + 2 + contentH + 6 -- a few pixels spare so the list never scrolls
        -- grow to fit, but only up to the tallest height chosen on the Automation page; more items than that scroll
        local auto = CysUIDB and CysUIDB.automation
        local tallest = (auto and tonumber(auto.bagsMaxH)) or 650
        local maxH = floor(min((UIParent:GetHeight() or 900) * 0.85, tallest))
        want = floor(max(minH, min(want, maxH)) + 0.5)
        if self.one then want = floor(max(minH, HEADER_H + FOOTER_H + 2 + ONE.padV * 2 + contentH) + 0.5) end -- always all of it
    end
    if math.abs((frame:GetHeight() or 0) - want) < 1 then return end
    self.fitting = true
    local s = (frame:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
    local top = frame:GetTop()
    local cx = frame:GetCenter()
    local oldH = frame:GetHeight()
    frame:SetHeight(want)
    local m = CysUI and CysUI.movers and CysUI.movers.bags
    if m and top and cx and CysUI.ApplyLayout then
        -- with Cys's UI the window hangs off its layout spot by its centre: move that spot so the top stays put
        CysUIDB.layout = CysUIDB.layout or {}
        local e = CysUIDB.layout.bags or {}
        CysUIDB.layout.bags = e
        local ux, uy = UIParent:GetCenter()
        e.point = "CENTER"
        e.x = floor(cx * s - ux + 0.5)
        e.y = floor(top * s - want * s / 2 - uy + 0.5)
        -- up or down is decided once, and again after you drag the window: else it would creep along the screen
        if self.one and CysBagsDB.growUp == nil then CysBagsDB.growUp = (top - oldH / 2) * s < uy end
        if self.one and CysBagsDB.growUp then -- low on the screen: One bag grows upwards
            e.y = floor((top - oldH) * s + want * s / 2 - uy + 0.5)
        end
        e.width = e.width or floor(frame:GetWidth() + 0.5)
        e.height = want
        CysUI:ApplyLayout("bags")
    elseif top then
        local left = frame:GetLeft()
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    end
    self.fitting = false
end

-- Layout mode resizes the window: its width decides how many item columns fit (the height just
-- gives the list more or less room), so the content is re-flowed whenever the column count changes.
function CysBags:ApplySize(w)
    local cols = floor((w - SideW() - PAD * 2 - 2 + SLOT_GAP) / STEP + 0.02) -- (a width of 466.99 is still 12 columns)
    if self.one then cols = max(ONE.minCols, min(cols, ONE.maxCols)) else cols = max(MIN_COLS, min(cols, MAX_COLS)) end
    if cols == COLS then return end
    if self.one and not self.styling and CysUIDB and CysUIDB.automation then
        CysUIDB.automation.bagCols = cols -- dragged with the grip: the Columns setting follows
    end
    COLS = cols
    CONTENT_W = COLS * STEP - SLOT_GAP
    if content then
        content:SetWidth(CONTENT_W)
        if self.emptyText then self.emptyText:SetWidth(CONTENT_W) end
        for _, h in pairs(sectionHeaders) do h:SetWidth(CONTENT_W) end
        self.dirty = true
        if frame and frame:IsShown() then self:Refresh() end
    end
end

-- Sub-category rows: one per equipment set, indented under Equipment Sets
local setButtons = {}
local function SetChildButton(key)
    local b = setButtons[key]
    if b then return b end
    b = CreateFrame("Button", nil, sidebar)
    b.key = key
    b:SetHeight(22)
    b.bg = SolidTexture(b, "BACKGROUND", C.hover)
    b.bg:SetAllPoints()
    b.bg:Hide()
    b.accent = SolidTexture(b, "ARTWORK", C.accent)
    b.accent:SetPoint("TOPLEFT"); b.accent:SetPoint("BOTTOMLEFT"); b.accent:SetWidth(2)
    b.accent:Hide()
    b.label = CreateText(b, 10, C.text)
    b.label:SetPoint("LEFT", 40, 0)
    b.label:SetWidth(SIDEBAR_W - 40 - 36) -- long names end in "..." before the count
    b.label:SetWordWrap(false)
    b.count = CreateText(b, 10, C.dim, "RIGHT")
    b.count:SetPoint("RIGHT", -10, 0)
    b:SetScript("OnEnter", function(s) s.hover = true; CysBags:UpdateSidebar() end)
    b:SetScript("OnLeave", function(s) s.hover = false; CysBags:UpdateSidebar() end)
    b:SetScript("OnClick", function(s) if not CursorHasItem() then CysBags:SetFilter(s.key) end end)
    setButtons[key] = b
    return b
end

-- collapse / expand the sidebar (icons only <-> icons and names); the items get the room
function CysBags:SetSidebarSlim(on)
    if CysBagsDB then CysBagsDB.sidebarSlim = on and true or nil end
    if not sidebar then return end
    sidebar:SetWidth(SideW())
    if self.slimBtn then self.slimBtn.text:SetText(on and ">" or "<") end
    COLS = nil -- re-flow the columns for the new width
    if frame then self:ApplySize(frame:GetWidth()) end
    self:UpdateSidebar()
end

function CysBags:UpdateSidebar()
    if self.one then return end -- not shown in One bag
    local dropping = CursorHasItem() and true or false
    -- empty categories leave the sidebar (switch: /cui > Automation); they come back while an item is on the cursor
    local auto = CysUIDB and CysUIDB.automation
    local hideEmpty = not (auto and auto.hideEmptyBagCats == false) and not dropping
    -- the equipment sets in your bags, by name (their rows go under Equipment Sets)
    local slim = Slim()
    local sets = {}
    for key, title in pairs(slim and {} or dynamicSetTitles) do
        if (counts[key] or 0) > 0 then sets[#sets + 1] = { key = key, title = (title:gsub("^Set: ", "")) } end
    end
    table.sort(sets, function(a, b) return a.title < b.title end)
    -- rows no longer needed are hidden at the end: hiding and re-showing the row under the mouse made it
    -- flicker out of sight (each hide fires its mouse-leave, each show its mouse-enter, over and over)
    local usedSets = {}
    local y = 8
    for _, sb in ipairs(sidebarButtons) do
        local cnt = Fam(sb.key)
        local keep = sb.key == "ALL" or sb.key == "SLOTS" or sb.key == self.filter or cnt > 0
            or sb.key == "PINNED" or (sb.custom and not sb.sub) or famCounts[sb.key] ~= nil
            or (sb.key == "SETS" and self.filter and self.filter:find("^SET_"))
        if hideEmpty and not keep then
            sb:Hide()
        else
            sb:Show()
            sb:ClearAllPoints()
            sb:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 0, -y)
            sb:SetPoint("TOPRIGHT", sidebar, "TOPRIGHT", -1, -y)
            y = y + 27
            if sb.key == "SETS" then
                for _, s in ipairs(sets) do
                    local cb = SetChildButton(s.key)
                    usedSets[cb] = true
                    cb:ClearAllPoints()
                    cb:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 0, -y)
                    cb:SetPoint("TOPRIGHT", sidebar, "TOPRIGHT", -1, -y)
                    cb.label:SetText(s.title)
                    cb.count:SetText(counts[s.key] or 0)
                    local sel = self.filter == s.key
                    cb.accent:SetShown(sel)
                    if sel then cb.bg:SetColorTexture(unpack(C.selected)); cb.bg:Show()
                    elseif cb.hover then cb.bg:SetColorTexture(unpack(C.selected)); cb.bg:Show()
                    else cb.bg:Hide() end
                    if sel then cb.label:SetTextColor(C.accent[1], C.accent[2], C.accent[3])
                    elseif cb.hover then cb.label:SetTextColor(1, 1, 1)
                    else cb.label:SetTextColor(0.75, 0.75, 0.75) end
                    cb:Show()
                    y = y + 23
                end
            end
        end
    end
    for _, cb in pairs(setButtons) do if not usedSets[cb] then cb:Hide() end end
    if self.newCatBtn then
        self.newCatBtn:ClearAllPoints()
        self.newCatBtn:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 0, -(y + 2))
        self.newCatBtn:SetPoint("TOPRIGHT", sidebar, "TOPRIGHT", -1, -(y + 2))
        self.newCatBtn.label:SetText(slim and "+" or "+ New category")
        self.newCatBtn.label:ClearAllPoints()
        if slim then self.newCatBtn.label:SetPoint("CENTER", 0, 0) else self.newCatBtn.label:SetPoint("LEFT", 12, 0) end
        self.newCatBtn:Show()
        y = y + 26
    end
    self.sidebarH = y + 34 -- the rows plus room for the collapse button (used by auto-size)
    -- more rows than room (a new category, a set showing): grow the window so "+ New category" never ends up
    -- under the footer
    if frame and frame:IsShown() and not self.fitting
        and (frame:GetHeight() or 0) + 0.5 < HEADER_H + FOOTER_H + self.sidebarH then
        self:FitHeight(nil, true)
    end
    for _, sb in ipairs(sidebarButtons) do
        -- Check if this sidebar button is selected OR if it's the Equipment Sets tab and a dynamic set is filtered
        local selected = (sb.key == self.filter) or (sb.key == "SETS" and self.filter and self.filter:find("^SET_"))
        
        local n = Fam(sb.key)
        sb:SetAlpha(self.dragRow == sb and 0.4 or 1)
        -- a sub-category sits a step to the right with a smaller icon
        local indent = (sb.sub and not slim) and 14 or 0
        if sb.icon then
            sb.icon:ClearAllPoints()
            sb.icon:SetPoint("LEFT", 10 + indent, 0)
            sb.icon:SetSize(indent > 0 and 13 or 16, indent > 0 and 13 or 16)
        end
        sb.label:ClearAllPoints()
        sb.label:SetPoint("LEFT", indent > 0 and 43 or 32, 0)
        sb.label:SetWidth(SIDEBAR_W - (indent > 0 and 43 or 32) - 36)
        sb.accent:SetShown(selected)
        if selected then
            sb.bg:SetColorTexture(unpack(C.selected)); sb.bg:Show()
        elseif sb.hover then
            sb.bg:SetColorTexture(unpack(C.hover)); sb.bg:Show()
        else
            sb.bg:Hide()
        end
        if sb.icon then sb.icon:SetDesaturated(n == 0 and not selected); sb.icon:SetAlpha((selected or n > 0) and 1 or 0.5) end
        sb.label:SetShown(not slim); sb.count:SetShown(not slim)
        if selected then
            sb.label:SetTextColor(C.accent[1], C.accent[2], C.accent[3]) -- gold: active category
        elseif n == 0 then
            sb.label:SetTextColor(0.35, 0.35, 0.35)                      -- dim: empty category
        else
            sb.label:SetTextColor(0.9, 0.9, 0.9)                         -- white: category with items
        end
        sb.count:SetText(n)
    end
end

function CysBags:UpdateHeader()
    -- quiet title: light word, dim count (the gold stays on the Cys's Bags name)
    -- (the free-slot count lives in the footer only)
    header.title:SetText(self.sorting and "|cFFFFD100Sorting...|r" or "|cFFE0E0E0Inventory|r")
    header.addonTitle:SetText(self.one and self.sorting and "Sorting..." or "Cys's Bags")
end

function CysBags:UpdateBagSlots()
    for i = 1, #footer.bagSlots do
        local btn = footer.bagSlots[i]
        local invID = btn:GetID()
        local tex = GetInventoryItemTexture("player", invID)
        -- Safety net: a bag with slots is definitely equipped even if the texture lookup failed
        if not tex and (GetNumSlots(btn.bagID) or 0) > 0 then tex = FALLBACK_BAG_TEXTURE end
        if tex then
            btn.cysIcon:SetTexture(tex)
            btn.cysIcon:SetAlpha(1)
        else
            btn.cysIcon:SetTexture(btn.emptyTexture)
            btn.cysIcon:SetAlpha(0.45)
        end
        btn.cysIcon:SetDesaturated(IsInventoryItemLocked(invID) and true or false)
        local active = (self.bagFilter == btn.bagID)
        ShowBorder(btn.cysActive, active)
        btn.cysActiveFill:SetShown(active)
    end
end

function CysBags:UpdateFooter()
    -- white, amber when 5 or fewer are left, red at 2 or fewer
    local free = self.free or 0
    local col = (free <= 2 and "FFFF4D40") or (free <= 5 and "FFFFA733") or "FFFFFFFF"
    if self.one then footer.free:SetText("|c" .. col .. free .. "|r |cFF8A8A8Afree|r")
    else footer.free:SetText("|cFFFFD100Free slots:|r |c" .. col .. free .. "|r") end
    footer.gold:SetText(GetCoinTextureString(GetMoney()))
    self:UpdateBagSlots()
end

function CysBags:UpdateCooldowns()
    if not (frame and frame:IsShown()) or CysBags.sorting then return end
    for i = 1, #activeButtons do UpdateButtonCooldown(activeButtons[i]) end
end

function CysBags:ApplySearch()
    for i = 1, #activeButtons do
        local btn = activeButtons[i]
        btn:SetAlpha(ItemAlpha(btn.cysEntry))
    end
end

function CysBags:Refresh()
    if not frame then return end
    -- If the item buttons are protected, we can't move them in combat: what each slot holds is still kept up to
    -- date (a few times a second at most); the list itself is redrawn after the fight.
    if InCombatLockdown() and self.buttonsProtected then
        if self.dirty ~= "fight" then
            local now = GetTime()
            if now - (self.fightAt or 0) < 0.2 then return end
            self.fightAt = now
            self:Collect()
            for i = 1, #activeButtons do
                local btn = activeButtons[i]
                local bag, slot = btn:GetParent():GetID(), btn:GetID()
                local e = slotEntries[bag] and slotEntries[bag][slot]
                if e then UpdateButton(btn, e) else UpdateEmptyButton(btn) end
            end
            self:UpdateFooter()
            self.dirty = "fight" -- nothing to do until something changes or the fight ends
        end
        return
    end
    self.dirty = false
    self:Collect()
    self:Layout()
    self:UpdateSidebar()
    self:UpdateHeader()
    self:UpdateFooter()
    -- an item the game had not loaded yet: look again in a moment (a few times at most)
    if self.needInfo then
        self.needInfo = nil
        self.infoTries = (self.infoTries or 0) + 1
        if self.infoTries <= 5 then C_Timer.After(0.6, function() CysBags.dirty = true end) end
    else
        self.infoTries = 0
    end
end

function CysBags:SetFilter(key)
    self.filter = key
    if CysBagsDB then CysBagsDB.filter = key end -- reopen on the same tab next time
    scroll:SetVerticalScroll(0)
    self.dirty = true
    if frame:IsShown() then self:Refresh() end
end

function CysBags:SetSearch(text)
    self.search = lower(strtrim(text or ""))
    -- also ask the game's bag search; its answer arrives with INVENTORY_SEARCH_UPDATE
    if C_Container and C_Container.SetItemSearch then
        self.engineSearch = false -- trusted again once the game says its results are ready
        pcall(C_Container.SetItemSearch, self.search)
    end
    self:ApplySearch()
end

-- The keyring key/button: open the bags on the Keyring section (or close them if that's what is showing)
-- (not saved as your tab: closing the bags puts back the tab you had)
function CysBags:ToggleKeyring()
    if not frame then return end
    if self.one then -- One bag: the keys come and go at the bottom
        CysBagsDB.oneKeys = not (frame:IsShown() and CysBagsDB.oneKeys) or nil
        self.dirty = true
        self:Open()
        return
    end
    if frame:IsShown() and self.filter == "KEYRING" then self:Close(); return end
    if not self.keyHook then
        self.keyHook = true
        frame:HookScript("OnHide", function()
            if CysBags.filter == "KEYRING" then CysBags.filter = (CysBagsDB and CysBagsDB.filter) or "ALL"; CysBags.dirty = true end
        end)
    end
    self.filter = "KEYRING"
    scroll:SetVerticalScroll(0)
    self.dirty = true
    if frame:IsShown() then self:Refresh() else self:Open() end
end

-- Footer bag slots: click to show only that bag's items, click again to show everything.
function CysBags:ToggleBagFilter(bagID)
    if self.bagFilter == bagID then
        self.bagFilter = nil
    elseif (GetNumSlots(bagID) or 0) > 0 then
        self.bagFilter = bagID
    else
        return -- no bag equipped in that slot
    end
    scroll:SetVerticalScroll(0)
    self.dirty = true
    if frame:IsShown() then self:Refresh() end
end

--------------------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------------------
-- Drop the item on your cursor onto a sidebar category to move it there for good.
-- Dropping on "All Items" puts it back to automatic sorting.
function CysBags:AssignCursorItem(key)
    local kind, itemID, link = GetCursorInfo()
    if kind ~= "item" or not itemID then return false end
    if key ~= "ALL" and not VALID_CATEGORY[key] then return false end
    CysBagsDB.overrides = CysBagsDB.overrides or {}
    local shown = link or ("item " .. itemID)
    if key == "ALL" then
        CysBagsDB.overrides[itemID] = nil
        print("|cFFFFD100Cys's Bags|r: " .. shown .. " is sorted automatically again.")
    else
        CysBagsDB.overrides[itemID] = key
        print("|cFFFFD100Cys's Bags|r: " .. shown .. " moved to |cFFFFD100" .. CATEGORY_TITLE[key] .. "|r.")
    end
    ClearCursor() -- the item was only picked up, so this puts it back where it was
    self.dirty = true
    return true
end

function CysBags:RegisterSetHighlighter(func)
    if type(func) ~= "function" then
        error("CysBags:RegisterSetHighlighter(func): func must be a function", 2)
    end
    for i = 1, #highlighters do
        if highlighters[i] == func then return end
    end
    highlighters[#highlighters + 1] = func
    self:RefreshHighlights()
end

function CysBags:UnregisterSetHighlighter(func)
    for i = #highlighters, 1, -1 do
        if highlighters[i] == func then
            table.remove(highlighters, i)
            erroredHighlighters[func] = nil
        end
    end
    self:RefreshHighlights()
end

function CysBags:RefreshHighlights()
    self.dirty = true -- picked up by the OnUpdate coalescer while the bags are open
end

function CysBags:IsShown() return frame and frame:IsShown() or false end
-- WoW Forever: the item buttons are protected, which makes the whole window protected. In combat addon
-- code can't show or hide it then (the game blocks it and blames CysUI); the bag key still works in
-- combat through the secure toggle below, so the other ways in (bag bar clicks, vendor...) just wait.
local function Locked()
    return frame and InCombatLockdown() and frame:IsProtected() and true or false
end
local combatNoted = false
local function CombatNote()
    if combatNoted then return end
    combatNoted = true
    print("|cFFFFD100Cys's Bags|r: in combat the bags open and close with your bag key only.")
end
function CysBags:Open()
    if not frame or frame:IsShown() then return end
    if Locked() then CombatNote() return end
    frame:Show()
end
function CysBags:Close()
    if not frame or not frame:IsShown() then return end
    if Locked() then return end
    frame:Hide()
end
function CysBags:Toggle()
    if not frame then return end
    if Locked() then CombatNote() return end
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

-- The bag key (Open All Bags / Toggle Backpack) clicks a secure button that shows or hides the window,
-- so it works in combat too. Bindings can only change out of combat.
local secureToggle, bindPending
local function SetupSecureToggle()
    if secureToggle or not frame or InCombatLockdown() then return end
    secureToggle = CreateFrame("Button", "CysBagsSecureToggle", UIParent, "SecureHandlerClickTemplate")
    secureToggle:RegisterForClicks("AnyDown")
    SecureHandlerSetFrameRef(secureToggle, "bags", frame)
    secureToggle:SetAttribute("_onclick", [=[
        local bags = self:GetFrameRef("bags")
        if bags:IsShown() then bags:Hide() else bags:Show() end
    ]=])
end
function CysBags:BindBagKeys()
    if InCombatLockdown() then bindPending = true return end
    bindPending = false
    SetupSecureToggle()
    if not secureToggle then return end
    ClearOverrideBindings(secureToggle)
    -- a plain (unprotected) window toggles fine from Lua in combat: leave the keys alone then
    if not (frame:IsProtected() or CysBags.buttonsProtected) then return end
    for _, action in ipairs({ "OPENALLBAGS", "TOGGLEBACKPACK" }) do
        for _, key in ipairs({ GetBindingKey(action) }) do
            SetOverrideBindingClick(secureToggle, false, key, "CysBagsSecureToggle", "LeftButton")
        end
    end
end

-- Esc closes the bags through UISpecialFrames. In combat the game's Esc / death code can't hide the
-- protected window and blames CysUI, so our entry points at a name that doesn't exist until combat ends.
-- (Only our own slot is rewritten; the list is never shifted.)
local function SetEscEntry(active)
    for i = 1, #UISpecialFrames do
        local n = UISpecialFrames[i]
        if n == "CysBagsFrame" or n == "CysBagsFrameInCombat" then
            UISpecialFrames[i] = active and "CysBagsFrame" or "CysBagsFrameInCombat"
            return
        end
    end
end
function CysBags:CombatStart()
    if frame and (frame:IsProtected() or CysBags.buttonsProtected) then SetEscEntry(false) end
end
function CysBags:CombatEnd()
    SetEscEntry(true)
    combatNoted = false
    if bindPending then self:BindBagKeys() end
end

--------------------------------------------------------------------------------
-- Sorting
--------------------------------------------------------------------------------
-- We move the items ourselves (not C_Container.SortBags), so the categories hold. The whole order is worked out
-- at once and many moves that don't touch each other go out together, a few per frame; then we wait for the server
-- to unlock the slots and look again. The window stands still meanwhile and is redrawn once at the end, so sorting
-- costs no frames. Only normal bags are touched (backpack + bags of family 0). Ammo / profession bags and the
-- keyring are left alone, so a move can never be rejected by a bag that doesn't accept the item.
local sorter = CreateFrame("Frame")
sorter:Hide()
sorter.running = false

local function GetBagFamily(bag)
    if bag == 0 then return 0 end
    local _, family = GetNumFreeSlots(bag)
    return family or 0
end

local function StopSort(message)
    if sorter.quiet then message = nil end -- stacks put together by themselves: no sort messages
    local done = sorter.quiet
    sorter.quiet = nil
    sorter.running, CysBags.sorting = false, nil
    sorter.plan = nil
    sorter:Hide()
    if CysBags.sortBtn then CysBags.sortBtn.icon:SetVertexColor(0.8, 0.8, 0.8) end
    if CysBags.sortCover then CysBags.sortCover:Hide() end
    CysBags.dirty = true
    if header then CysBags:UpdateHeader() end
    if message then print("|cFFFFD100Cys's Bags|r: " .. message) end
    if done and CysBags.MergeDone then CysBags:MergeDone() end
end

do
    local REAGENT_BAG = LAST_BAG > LAST_NORMAL_BAG and LAST_BAG or nil
    local BATCH    = 24  -- most moves sent before we wait for the server
    local FRAME_MS = 2   -- time one frame may spend on moves
    local SETTLE   = 0.05 -- how often we look whether the slots are unlocked

    function sorter:Begin()
        BuildSetLookup()
        self.running, CysBags.sorting = true, true
        self.moves, self.same, self.lastSig, self.age, self.waited, self.plan = 0, 0, nil, 1, 0, nil
        self.noReagent, self.noMerge, self.tried = {}, {}, nil
        self.info, self.rank = {}, {} -- what each item is, worked out once per sort
        self.setCopies = {} -- how many copies of an item are a set's own; the sort moves them, so only the number is kept
        for spot in pairs(ONE.spots) do
            local _, _, _, _, link, _, bound = GetSlotItem(floor(spot / 1000), spot % 1000)
            if link then
                local id = link .. (bound and "b" or "")
                self.setCopies[id] = (self.setCopies[id] or 0) + 1
            end
        end
        -- category order = the order of your sidebar; each equipment set stays together
        local cat = {}
        for i, s in ipairs(SECTIONS) do cat[s.key] = i end
        -- One bag: the sets get a place of their own, before everything else or in the very last slots (ONE.TAIL and up)
        local base = cat.SETS or 1
        if CysBags.one then base = ONE.Choice("bagSetSort", "bottom") == "top" and -1 or ONE.TAIL end
        for key, at in pairs(ONE.order) do cat[key] = base + at / 1000 end
        if cat.SETS then cat.SETS = base + 0.9 end
        self.cat = cat
        if CysBags.sortCover then CysBags.sortCover:Show() end
        if header then CysBags:UpdateHeader() end
    end

    local function Info(link)
        local c = sorter.info[link]
        if c then return c end
        local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        local name, _, _, _, _, _, _, most, _, _, _, _, _, _, _, _, reagent = fn(link)
        c = { most = type(most) == "number" and most or 1, reagent = reagent == true }
        if name then sorter.info[link] = c end
        return c
    end

    -- pos[i] = { bag, slot }; cur[i] = what is in it (nil = empty). Returns nil while a slot is still locked.
    local function Snapshot(reagent)
        local pos, cur, n = {}, {}, 0
        local twins -- copies of set items that are not all the set's own
        for bag = reagent and REAGENT_BAG or FIRST_BAG, reagent and REAGENT_BAG or LAST_NORMAL_BAG do
            if reagent or GetBagFamily(bag) == 0 then
                for slot = 1, (GetNumSlots(bag) or 0) do
                    local _, count, locked, quality, link, itemID, bound = GetSlotItem(bag, slot)
                    if locked then return nil end
                    n = n + 1
                    pos[n] = { bag, slot }
                    if link then
                        itemID = itemID or tonumber(link:match("item:(%d+)"))
                        local e = { bag = bag, slot = slot, link = link, itemID = itemID, count = count or 1, quality = quality or 1 }
                        e.name = GetItemName(link)
                        local known = sorter.rank[link .. (bound and "b" or "") .. (reagent and "r" or "")]
                        if not known then
                            known = {}
                            if reagent then
                                local _, _, _, _, _, cls, sub = GetItemInfoInstant(itemID)
                                known.rank = (cls or 99) * 1000 + (sub or 99)
                            else
                                e.isQuest = IsQuestSlot(bag, slot)
                                e.isBoE = not bound and BindsOnEquip(itemID)
                                known.quest = e.isQuest
                                e.spare = false
                                known.rank = sorter.cat[ResolveCategory(e)] or 99
                                if ONE.sets[itemID] and not ONE.any[itemID] then
                                    e.spare = true
                                    known.spare = sorter.cat[ResolveCategory(e)] or 99
                                end
                                e.spare = nil
                            end
                            sorter.rank[link .. (bound and "b" or "") .. (reagent and "r" or "")] = known
                        end
                        e.rank, e.isQuest = known.rank, known.quest
                        e.key = e.rank .. ":" .. itemID .. ":" .. e.count .. ":" .. e.name -- equal keys = same stack to us
                        cur[n] = e
                        if known.spare and known.spare ~= known.rank then
                            twins = twins or {}
                            local id = link .. (bound and "b" or "")
                            twins[id] = twins[id] or { known = known }
                            tinsert(twins[id], e)
                        end
                    end
                end
            end
        end
        -- Copies with the same link can't be told apart, so which one counts as the set's goes by place: the first ones
        -- when sets sort before that kind of item, else the last ones. That way a finished sort stays finished.
        for id, list in pairs(twins or {}) do
            local own, known = sorter.setCopies[id] or 0, list.known
            for i, e in ipairs(list) do
                local isSet = known.rank < known.spare and i <= own or known.rank > known.spare and i > #list - own
                if not isSet then
                    e.rank = known.spare
                    e.key = e.rank .. ":" .. e.itemID .. ":" .. e.count .. ":" .. e.name
                end
            end
        end
        return pos, cur, n
    end

    local function SortBefore(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.quality ~= b.quality then return a.quality > b.quality end
        if a.name ~= b.name then return a.name < b.name end
        if a.itemID ~= b.itemID then return a.itemID < b.itemID end
        return a.count > b.count
    end
    -- reagent bag: class and sub-class (cloth, leather, metal & stone, herb...), name, fullest stack first
    local function ReagentBefore(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.name ~= b.name then return a.name < b.name end
        if a.itemID ~= b.itemID then return a.itemID < b.itemID end
        return a.count > b.count
    end

    local function Add(plan, kind, from, e, to, there)
        plan[#plan + 1] = { from[1], from[2], to[1], to[2], src = e.link, dst = there and there.link or nil,
            kind = kind, id = e.itemID, count = e.count }
    end

    -- WoW Forever reagent bag: before sorting, fill it from the ordinary bags. First top up its partial stacks, then
    -- put crafting reagents into its empty slots. An item the bag refuses is not tried again in this sort.
    local function PlanReagents(plan, pos, cur, n)
        for _, op in ipairs(sorter.tried or {}) do
            local _, count, _, _, _, id = GetSlotItem(op[1], op[2])
            if id == op.id and count == op.count then sorter.noReagent[id] = true end -- it never moved
        end
        sorter.tried = nil
        if not REAGENT_BAG or not Opt("bagSortReagent") then return true end
        local slots = GetNumSlots(REAGENT_BAG) or 0
        if slots == 0 then return true end
        local used = {}
        local function Source(itemID)
            for i = 1, n do
                local e = cur[i]
                if e and not used[i] and not e.isQuest and not sorter.noReagent[e.itemID]
                    and ((itemID and e.itemID == itemID) or (not itemID and Info(e.link).reagent)) then
                    used[i] = true
                    return pos[i], e
                end
            end
        end
        local empty = {}
        for slot = 1, slots do
            local _, count, locked, _, link, itemID = GetSlotItem(REAGENT_BAG, slot)
            if locked then return false end
            if not link then
                empty[#empty + 1] = slot
            elseif (count or 1) < Info(link).most and #plan < BATCH then
                local from, e = Source(itemID)
                if from then Add(plan, "reagent", from, e, { REAGENT_BAG, slot }, { link = link }) end
            end
        end
        if #plan == 0 then -- top-ups first: what is left over of a stack then goes into an empty slot
            for _, slot in ipairs(empty) do
                if #plan >= BATCH then break end
                local from, e = Source(nil)
                if not from then break end
                Add(plan, "reagent", from, e, { REAGENT_BAG, slot }, nil)
            end
        end
        if #plan > 0 then sorter.tried = plan end
        return true
    end

    -- merge partial stacks of the same item, two by two
    local function PlanMerge(plan, pos, cur, n)
        local open = {}
        for i = 1, n do
            local e = cur[i]
            if e and not sorter.noMerge[e.itemID] and #plan < BATCH then
                local most = Info(e.link).most
                if most > 1 and e.count < most then
                    local first = open[e.itemID]
                    if first then
                        Add(plan, "merge", pos[i], e, pos[first], cur[first])
                        open[e.itemID] = nil
                    else
                        open[e.itemID] = i
                    end
                end
            end
        end
    end

    -- swaps that put stacks where they belong; each slot is used once per round
    local function PlanOrder(plan, pos, cur, n, before)
        local want, m = {}, 0
        for i = 1, n do if cur[i] then m = m + 1; want[m] = cur[i] end end
        sort(want, before)
        if before == SortBefore then -- sets at the bottom: they fill the last slots, the empty ones stay in front of them
            local to = n
            while m > 0 and to > m and want[m].rank >= ONE.TAIL do
                want[to], want[m] = want[m], nil
                to, m = to - 1, m - 1
            end
        end
        local wrong, spare = {}, {}
        for i = 1, n do
            local c, w = cur[i], want[i]
            if (c and c.key) ~= (w and w.key) then
                if w then wrong[#wrong + 1] = i end
                if c then
                    local l = spare[c.key]
                    if not l then l = {}; spare[c.key] = l end
                    l[#l + 1] = i
                end
            end
        end
        local used = {}
        for _, i in ipairs(wrong) do
            if #plan >= BATCH then break end
            if not used[i] then
                local best
                for _, j in ipairs(spare[want[i].key] or {}) do
                    if not used[j] then
                        best = best or j
                        if cur[i] and want[j] and cur[i].key == want[j].key then best = j break end -- puts both right
                    end
                end
                if best then
                    used[i], used[best] = true, true
                    Add(plan, "swap", pos[best], cur[best], pos[i], cur[i])
                end
            end
        end
        return #wrong > 0
    end

    -- what to do next: a list of moves, nil = wait (locked) or finished
    local function Plan()
        local pos, cur, n = Snapshot(false)
        if not pos then return nil end
        local plan = { at = 1 }
        if sorter.quiet then -- only put stacks together (nearly full bags, see CysBags:CheckFull)
            for id in pairs(sorter.leave or {}) do sorter.noMerge[id] = true end
            PlanMerge(plan, pos, cur, n)
            if #plan == 0 then StopSort() return nil end
        elseif not PlanReagents(plan, pos, cur, n) then return nil end
        local left = false
        if #plan == 0 then PlanMerge(plan, pos, cur, n) end
        if #plan == 0 then left = PlanOrder(plan, pos, cur, n, SortBefore) end
        if #plan == 0 and not left and REAGENT_BAG then
            pos, cur, n = Snapshot(true)
            if not pos then return nil end
            PlanMerge(plan, pos, cur, n)
            if #plan == 0 then left = PlanOrder(plan, pos, cur, n, ReagentBefore) end
        end
        if #plan == 0 then
            StopSort(left and "Sort stopped: couldn't find an item to move." or "Bags sorted.")
            return nil
        end
        -- the same first move again and again: the game refuses it
        local op = plan[1]
        local sig = op.kind .. op[1] .. "." .. op[2] .. ">" .. op[3] .. "." .. op[4] .. op.src .. op.count
        if sig == sorter.lastSig then sorter.same = sorter.same + 1 else sorter.lastSig, sorter.same = sig, 0 end
        if sorter.same >= 4 then
            if op.kind == "merge" then
                sorter.noMerge[op.id] = true
                sorter.same = 0
                return nil
            end
            StopSort("Sort stopped: an item couldn't be moved.")
            return nil
        end
        if sorter.moves >= 500 then StopSort("Sort stopped (too many moves).") return nil end
        return plan
    end

    -- one move; false when the slots are not what they were (something came in or went out): look again
    local function Move(op)
        local _, _, lockedA, _, a = GetSlotItem(op[1], op[2])
        local _, _, lockedB, _, b = GetSlotItem(op[3], op[4])
        if lockedA or lockedB or a ~= op.src or b ~= op.dst then return false end
        PickupItem(op[1], op[2])
        PickupItem(op[3], op[4])
        if CursorHasItem() then ClearCursor() end -- refused: the item goes back to its slot
        sorter.moves = sorter.moves + 1
        return true
    end

    sorter:SetScript("OnUpdate", function(self, elapsed)
        if InCombatLockdown() then StopSort("Sort stopped: you entered combat.") return end
        if CursorHasItem() then return end -- you are holding something: wait until you put it down
        local plan = self.plan
        if plan then
            local t0 = debugprofilestop()
            while plan.at <= #plan do
                local op = plan[plan.at]
                plan.at = plan.at + 1
                if not Move(op) then plan.at = #plan + 1 end
                if debugprofilestop() - t0 > FRAME_MS then break end
            end
            if plan.at > #plan then self.plan, self.age, self.waited = nil, 0, 0 end
            return
        end
        self.age = self.age + elapsed
        if self.age < SETTLE then return end
        self.waited = self.waited + self.age
        self.age = 0
        if self.waited > 8 then StopSort("Sort stopped: the game kept an item locked.") return end
        self.plan = Plan()
    end)
end

-- Sort button / "/cysbags sort": start the sorter, or stop it if it is already running
function CysBags:ToggleSort()
    if sorter.running and sorter.quiet then StopSort() end -- stacks were being put together: sorting does that too
    if sorter.running then
        StopSort("Sort cancelled.")
        return
    end
    if InCombatLockdown() then
        print("|cFFFFD100Cys's Bags|r: can't sort in combat.")
        return
    end
    if CursorHasItem() then
        print("|cFFFFD100Cys's Bags|r: put down the item on your cursor first.")
        return
    end
    sorter:Begin()
    if CysBags.sortBtn then CysBags.sortBtn.icon:SetVertexColor(1, 0.35, 0.35) end -- red while sorting: click again to stop
    sorter:Show()
end

--------------------------------------------------------------------------------
-- Guide window
--------------------------------------------------------------------------------
local GOLD = "|cFFFFD100"
local GUIDE_LINES = {
    GOLD .. "Overview|r",
    "All your bags in one window, split into sections with a filter sidebar. Inside each section items are ordered by quality, then name.",
    "",
    GOLD .. "Equipment Sets|r",
    "Items saved in Blizzard's Equipment Manager sets are grouped into the Equipment Sets section at the top. In One bag they stay in their slots with a color strip per set; Sort puts them together in the first or the last slots (Bags page, Sort sets to).",
    "",
    GOLD .. "Moving items between categories|r",
    "Pick an item up and drop it on a category in the sidebar to move it there for good. Drop it on All Items to go back to automatic sorting.",
    "",
    GOLD .. "Bag bar|r (bottom left)",
    "Click a bag to show only that bag; click it again to show everything. Drop a bag onto a slot to equip it (the old bag lands on your cursor), or drag an equipped bag off its slot to pick it up.",
    "",
    GOLD .. "Search and Sort|r",
    "Search dims every item that doesn't match. Type boe for gear that isn't bound yet, or boe sword to narrow it down. Sort merges partial stacks and orders items by category. Ammo and profession bags are skipped. Click Sort again to stop it.",
    "",
    GOLD .. "Bank|r",
    "At a banker, Cys's Bank opens with the same sections, search and bag bar for your whole bank.",
    "",
    GOLD .. "Commands|r",
    "/cysbags or /cbags - toggle the bags",
    "/cysbags sort - sort your bags",
    "/cysbags resetcats - clear every manual category move",
    "/cysbags changelog - show what's new",
    "/cysbags reset - reset the window position",
    "",
    GOLD .. "Tips|r",
    "Drag the header to move the window. Esc closes it.",
}

function CysBags:CreateGuide()
    local g = CreateFrame("Frame", "CysBagsGuideFrame", UIParent)
    g:SetSize(420, 400)
    g:SetPoint("CENTER")
    g:SetFrameStrata("DIALOG")
    g:SetToplevel(true)
    g:SetClampedToScreen(true)
    g:SetMovable(true)
    g:EnableMouse(true)
    g:RegisterForDrag("LeftButton")
    g:SetScript("OnDragStart", g.StartMoving)
    g:SetScript("OnDragStop", g.StopMovingOrSizing)
    g:Hide()
    SolidTexture(g, "BACKGROUND", C.bg):SetAllPoints()
    CreateBorder(g, 1, C.border, "BORDER")

    local title = CreateText(g, 14, C.accent, "CENTER")
    title:SetPoint("TOP", 0, -14)
    title:SetText("Cys's Bags Guide")

    local close = CreateFrame("Button", nil, g)
    close:SetSize(24, 24)
    close:SetPoint("TOPRIGHT", -6, -6)
    close.text = CysUI.W.CloseGlyph(close, { 1, 1, 1 })
    close:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    close:SetScript("OnLeave", function(s) s.text:SetTextColor(1, 1, 1) end)
    close:SetScript("OnClick", function() g:Hide() end)

    local body = CreateText(g, 11, C.text)
    body:SetPoint("TOPLEFT", 20, -46)
    body:SetWidth(380)
    body:SetJustifyV("TOP")
    body:SetSpacing(3)
    body:SetText(table.concat(GUIDE_LINES, "\n"))
    g:SetHeight(46 + body:GetStringHeight() + 26) -- fit the text instead of clipping it

    tinsert(UISpecialFrames, "CysBagsGuideFrame")
    self.guide = g
end

function CysBags:ToggleGuide()
    if not self.guide then self:CreateGuide() end
    if self.guide:IsShown() then self.guide:Hide() else self.guide:Show() end
end

--------------------------------------------------------------------------------
-- Position persistence
--------------------------------------------------------------------------------
function CysBags:RestorePosition()
    local p = CysBagsDB and CysBagsDB.pos
    frame:ClearAllPoints()
    if p then
        frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        frame:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -90, 120)
    end
end

function CysBags:SavePosition()
    local point, _, relPoint, x, y = frame:GetPoint(1)
    if point then CysBagsDB.pos = { point, relPoint, x, y } end
end

--------------------------------------------------------------------------------
-- Footer bag bar: equipped bag slots 1-4 (container IDs 1-4 = inventory slots 20-23)
--------------------------------------------------------------------------------
local BAGSLOT_SIZE, BAGSLOT_GAP = 22, 4
local EMPTY_BAG_TEXTURE = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Bag"

-- Inventory slot that holds equipped bag `bagID` (1-4). This differs between client
-- generations (20-23 on old clients, 31-34 on current Classic), so ask the client.
local function GetBagInventorySlot(bagID)
    local id
    if C_Container and C_Container.ContainerIDToInventoryID then
        id = C_Container.ContainerIDToInventoryID(bagID)
    elseif ContainerIDToInventoryID then
        id = ContainerIDToInventoryID(bagID)
    end
    if not id then
        id = (GetInventorySlotInfo("Bag" .. (bagID - 1) .. "Slot"))
    end
    return id or (30 + bagID)
end

local function CreateBagSlotButton(i)
    local invID = GetBagInventorySlot(i)
    local name = "CysBagsBagSlot" .. i
    local btn = NewItemButton(name, footer, "ItemButtonTemplate")
    btn:SetSize(BAGSLOT_SIZE, BAGSLOT_SIZE)
    btn:SetID(invID)
    btn.bagID = i

    -- Empty-slot art as Blizzard defines it for "Bag0Slot".."Bag3Slot"
    -- (the fifth button, WoW Forever only, is the reagent bag slot)
    local okSlot, _, emptyTex = pcall(GetInventorySlotInfo, i > 4 and "ReagentBag0Slot" or ("Bag" .. (i - 1) .. "Slot"))
    btn.emptyTexture = (okSlot and emptyTex) or EMPTY_BAG_TEXTURE
    btn.isReagentBag = i > 4

    -- The template's stock art is sized for a 37px button; at 22px it overflows
    -- and overlaps its neighbours, so strip it and draw our own flat slot.
    local nt = btn:GetNormalTexture()
    if nt then nt:SetAlpha(0) end
    local pt = btn:GetPushedTexture()
    if pt then pt:SetAlpha(0) end
    local ht = btn:GetHighlightTexture()
    if ht then
        ht:SetColorTexture(1, 1, 1, 0.15)
        ht:ClearAllPoints()
        ht:SetAllPoints()
    end
    for _, key in ipairs({ "IconBorder", "IconOverlay", "IconOverlay2", "Count", "Stock" }) do
        local t = btn[key] or _G[name .. key]
        if t and t.Hide then t:Hide() end
    end

    SolidTexture(btn, "BACKGROUND", C.slot):SetAllPoints()
    local icon = btn.icon or _G[name .. "IconTexture"]
    if not icon then icon = btn:CreateTexture(nil, "ARTWORK") end
    icon:ClearAllPoints()
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    btn.cysIcon = icon

    CreateBorder(btn, 1, C.border, "BORDER") -- gold, matches the frame
    btn.cysActive = CreateBorder(btn, 2, C.accent, "OVERLAY", 7) -- shown while this bag is isolated
    ShowBorder(btn.cysActive, false)
    btn.cysActiveFill = SolidTexture(btn, "OVERLAY", { C.accent[1], C.accent[2], C.accent[3], 0.22 }, 3)
    btn.cysActiveFill:SetAllPoints()
    btn.cysActiveFill:Hide()

    btn:RegisterForClicks("LeftButtonUp")
    btn:RegisterForDrag("LeftButton")

    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if not GameTooltip:SetInventoryItem("player", self:GetID()) then
            GameTooltip:SetText(EQUIP_CONTAINER or "Equip Container", 1, 1, 1)
        end
        if self.isReagentBag then
            GameTooltip:AddLine("Reagent bag: ore, herbs, cloth and other gathered materials go here", 1, 1, 1, true)
        end
        GameTooltip:AddLine("Click: show only this bag", C.accent[1], C.accent[2], C.accent[3])
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Something was dropped on this bag. In a fight the game keeps PutItemInBag and PickupBagFromSlot from addons, so
    -- an item goes into the bag's first free slot instead; putting on or taking off a bag has to wait.
    local function AfterFight(text) UIErrorsFrame:AddMessage(text, 1, 0.82, 0) end
    local function Drop(self)
        if not InCombatLockdown() then
            PutItemInBag(self:GetID()) -- drop a bag here; the old bag swaps onto the cursor
            return
        end
        local kind, id = GetCursorInfo()
        local where = kind == "item" and id and select(4, C_Item.GetItemInfoInstant(id))
        if where == "INVTYPE_BAG" then AfterFight("Bags can be swapped after the fight") return end
        for slot = 1, C_Container.GetContainerNumSlots(self.bagID) or 0 do
            if not C_Container.GetContainerItemID(self.bagID, slot) then
                C_Container.PickupContainerItem(self.bagID, slot)
                return
            end
        end
        AfterFight(ERR_BAG_FULL or "That bag is full.")
    end

    btn:SetScript("OnClick", function(self)
        if CursorHasItem() then
            Drop(self)
        else
            CysBags:ToggleBagFilter(self.bagID)
        end
    end)
    btn:SetScript("OnReceiveDrag", function(self)
        if CursorHasItem() then Drop(self) end
    end)
    btn:SetScript("OnDragStart", function(self)
        if InCombatLockdown() then AfterFight("Bags can be swapped after the fight") return end
        PickupBagFromSlot(self:GetID())
    end)

    return btn
end

--------------------------------------------------
-- Delete Cheapest Junk Helper Function
--------------------------------------------------
-- the grey item (or stack) worth the least at a vendor: bag, slot, link, total value in copper, stack count
local function FindCheapestJunk()
    local cheapestBag, cheapestSlot, cheapestLink, cheapestCount
    local lowestValue = math.huge

    if not C_Container then return end
    for bag = 0, 4 do
        local numSlots = C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, numSlots do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.hyperlink and not info.isLocked then
                local _, _, quality, _, _, _, _, _, _, _, itemSellPrice = GetItemInfo(info.hyperlink)
                
                -- Verify item is strictly Poor (grey = 0) and NOT a quest item
                local questInfo = C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot)
                if quality == 0 and not (questInfo and questInfo.isQuestItem) then
                    local totalValue = (itemSellPrice or 0) * (info.stackCount or 1)
                    if totalValue < lowestValue then
                        lowestValue = totalValue
                        cheapestBag = bag
                        cheapestSlot = slot
                        cheapestLink = info.hyperlink
                        cheapestCount = info.stackCount or 1
                    end
                end
            end
        end
    end
    if cheapestBag then return cheapestBag, cheapestSlot, cheapestLink, lowestValue, cheapestCount end
end

local function CoinText(copper)
    copper = copper or 0
    if C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString then return C_CurrencyInfo.GetCoinTextureString(copper) end
    if GetCoinTextureString then return GetCoinTextureString(copper) end
    return string.format("%dg %ds %dc", math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

local function DeleteCheapestJunk()
    if InCombatLockdown() then
        print("|cFFFFD100Cys's Bags|r: Cannot delete items in combat!")
        return
    end
    local cheapestBag, cheapestSlot, cheapestLink, value, count = FindCheapestJunk()

    if cheapestBag and cheapestSlot then
        ClearCursor()
        C_Container.PickupContainerItem(cheapestBag, cheapestSlot)
        if CursorHasItem() then
            DeleteCursorItem()
            print(string.format("|cFFFFD100Cys's Bags|r: Destroyed cheapest junk %s%s (%s)", cheapestLink or "item",
                (count or 1) > 1 and (" x" .. count) or "", value and value > 0 and CoinText(value) or "no vendor value"))
            CysBags.dirty = true
            if CysBags.Refresh then CysBags:Refresh() end
        end
    else
        print("|cFFFFD100Cys's Bags|r: No grey junk items found to destroy.")
    end
end

--------------------------------------------------------------------------------
-- Frame construction
--------------------------------------------------------------------------------
function CysBags:CreateFrames()
    if frame then return end

    frame = CreateFrame("Frame", "CysBagsFrame", UIParent)
    self.frame = frame
    frame:SetSize(FRAME_W, FRAME_H)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:Hide()
    SolidTexture(frame, "BACKGROUND", C.bg):SetAllPoints()
    CreateBorder(frame, 1, C.border, "BORDER")
    -- another addon was fading the whole window in and out (things behind showed through): keep it solid,
    -- and drop one note in CysBugs with the stack, so /cysbugs shows which addon it was
    hooksecurefunc(frame, "SetAlpha", function(f, a)
        if f.cysAlphaFix or type(a) ~= "number" or a >= 0.99 then return end
        f.cysAlphaFix = true
        if not CysBags.alphaNoted and CysUIBugs and CysUIBugs.Note then
            CysBags.alphaNoted = true
            CysUIBugs.Note(("CysBags: another addon faded the bag window to %d%% (kept it at 100%%)"):format(floor(a * 100)),
                debugstack and debugstack(2) or "")
        end
        f:SetAlpha(1)
        f.cysAlphaFix = nil
    end)
    self:RestorePosition()
    -- With Cys's UI, position and scale come from layout mode (/cui layout)
    if CysUI and CysUI.RegisterMovable then
        CysUI:RegisterMovable(frame, "bags", "Cys's Bags", {
            point = "BOTTOMRIGHT", x = -90, y = 120,
            resizable = true,
            minW = SIDEBAR_W + PAD * 2 + 2 + MIN_COLS * STEP - SLOT_GAP,
            maxW = SIDEBAR_W + PAD * 2 + 2 + MAX_COLS * STEP - SLOT_GAP,
            minH = 300, maxH = 1000,
            onResize = function(_, w) CysBags:ApplySize(w) end,
            freeMove = true, -- dragged by the title bar, resized by the corner grip
        })
        if CysUI.MakeResizeGrip then CysUI:MakeResizeGrip("bags") end
        -- a height you set with the grip sticks: stop growing the window to fit the items (Automation switch)
        local grip = CysUI.movers and CysUI.movers.bags and CysUI.movers.bags.grip
        if grip then
            local startH
            grip:HookScript("OnMouseDown", function() startH = frame:GetHeight() end)
            grip:HookScript("OnMouseUp", function()
                CysBagsDB.growUp = nil
                if CysBags.one then -- the grip picks the columns; the height always fits the slots
                    CysBags.dirty = true
                elseif startH and math.abs((frame:GetHeight() or 0) - startH) > 2 and CysUIDB then
                    CysUIDB.automation = CysUIDB.automation or {}
                    if CysUIDB.automation.bagsAutoSize ~= false then
                        CysUIDB.automation.bagsAutoSize = false
                        print("|cFFE6C068Cys's Bags|r: keeping the height you set. To let the bags grow with your items again, tick it on the Automation page.")
                    end
                end
                startH = nil
            end)
        end
        -- once: back to 12 columns (an earlier auto-size widened windows to 16)
        if CysBagsDB and not CysBagsDB.cols12 and CysUIDB then
            CysBagsDB.cols12 = true
            CysUIDB.layout = CysUIDB.layout or {}
            local e = CysUIDB.layout.bags
            if e then e.width = SIDEBAR_W + PAD * 2 + 2 + 12 * STEP - SLOT_GAP; e.height = nil end
            if CysUI.ApplyLayout then CysUI:ApplyLayout("bags") end
        end
    end
    tinsert(UISpecialFrames, "CysBagsFrame") -- Esc closes the bags

    ---------------------------------------------------------------- header
    header = CreateFrame("Frame", nil, frame)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(HEADER_H)
    SolidTexture(header, "BACKGROUND", C.header):SetAllPoints()
    local hline = SolidTexture(header, "BORDER", C.border)
    hline:SetPoint("BOTTOMLEFT"); hline:SetPoint("BOTTOMRIGHT"); hline:SetHeight(1)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    local function LayoutControlled() return CysUI and CysUI.movers and CysUI.movers.bags end
    -- with Cys's UI the drop spot is saved as the layout position (layout mode and dragging agree)
    header:SetScript("OnDragStart", function()
        if LayoutControlled() then
            if CysUI.StartWindowDrag then CysUI:StartWindowDrag("bags") end
        else frame:StartMoving() end
    end)
    header:SetScript("OnDragStop", function()
        if LayoutControlled() then
            if CysUI.StopWindowDrag then CysUI:StopWindowDrag("bags") end
            CysBagsDB.growUp = nil
            return
        end
        frame:StopMovingOrSizing()
        CysBags:SavePosition()
    end)

    header.addonTitle = CreateText(header, 13, C.accent)
    header.addonTitle:SetPoint("LEFT", 12, 0)
    header.addonTitle:SetText("Cys's Bags")

    header.title = CreateText(header, 11, C.dim) -- "Inventory [x / y Items]" (colored in UpdateHeader)
    header.title:SetPoint("LEFT", header.addonTitle, "RIGHT", 12, 0)

    -- The item buttons make the window protected on Forever, so a plain Lua Hide() is blocked in
    -- combat. The X hides it through a secure handler instead (same as the bag key), with a Lua
    -- fallback for when the window isn't protected.
    local close = CreateFrame("Button", nil, header, "SecureHandlerClickTemplate")
    close:SetSize(24, 24)
    close:SetPoint("RIGHT", -6, 0)
    close:RegisterForClicks("AnyUp")
    close.text = CysUI.W.CloseGlyph(close, { 1, 1, 1 })
    close:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    close:SetScript("OnLeave", function(s) s.text:SetTextColor(1, 1, 1) end)
    SecureHandlerSetFrameRef(close, "bags", frame)
    close:SetAttribute("_onclick", [=[ self:GetFrameRef("bags"):Hide() ]=])
    close:SetScript("PostClick", function()
        if frame:IsShown() and not (InCombatLockdown() and frame:IsProtected()) then frame:Hide() end
    end)

    -- Guide button (gear icon) sits just left of the X
    local gearBtn = CreateFrame("Button", nil, header)
    gearBtn:SetSize(16, 16)
    gearBtn:SetPoint("RIGHT", close, "LEFT", -6, 0)
    local gearTex = gearBtn:CreateTexture(nil, "ARTWORK")
    gearTex:SetAllPoints()
    gearTex:SetTexture("Interface\\Icons\\Trade_Engineering")
    gearTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    gearTex:SetVertexColor(0.8, 0.8, 0.8)
    gearBtn:SetScript("OnEnter", function(s)
        gearTex:SetVertexColor(1, 1, 1)
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Bag options", 1, 1, 1)
        GameTooltip:AddLine("Pick your layout: Categories or One bag, columns, equipment sets and more.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    gearBtn:SetScript("OnLeave", function()
        gearTex:SetVertexColor(0.8, 0.8, 0.8)
        GameTooltip:Hide()
    end)
    gearBtn:SetScript("OnClick", function() if CysUI.OpenConfig then CysUI:OpenConfig("Bags") end end)
    self.gearBtn = gearBtn

    local sb = CreateFrame("EditBox", "CysBagsSearchBox", header)
    sb:SetSize(160, 22)
    sb:SetPoint("RIGHT", gearBtn, "LEFT", -10, 0)
    sb:SetAutoFocus(false)
    sb:SetMaxLetters(40)
    sb:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "")
    sb:SetTextColor(C.text[1], C.text[2], C.text[3])
    sb:SetTextInsets(8, 8, 0, 0)
    SolidTexture(sb, "BACKGROUND", C.field):SetAllPoints()
    local sbBorder = CreateBorder(sb, 1, C.border, "BORDER")
    sb.placeholder = CreateText(sb, 11, C.dim)
    sb.placeholder:SetPoint("LEFT", 8, 0)
    sb.placeholder:SetText("Search items, or boe...")
    sb:SetScript("OnEscapePressed", function(s) s:SetText(""); s:ClearFocus() end)
    sb:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
    sb:SetScript("OnEditFocusGained", function(s)
        s.placeholder:Hide()
        SetBorderColor(sbBorder, C.accent[1], C.accent[2], C.accent[3])
    end)
    sb:SetScript("OnEditFocusLost", function(s)
        s.placeholder:SetShown(s:GetText() == "")
        SetBorderColor(sbBorder, C.border[1], C.border[2], C.border[3])
    end)
    -- X to clear the search
    local clear = CreateFrame("Button", nil, sb)
    clear:SetSize(16, 16)
    clear:SetPoint("RIGHT", -4, 0)
    clear.text = CysUI.W.CloseGlyph(clear, C.dim, true, true)
    clear:SetScript("OnEnter", function(s) s.text:SetTextColor(C.accent[1], C.accent[2], C.accent[3]) end)
    clear:SetScript("OnLeave", function(s) s.text:SetTextColor(C.dim[1], C.dim[2], C.dim[3]) end)
    clear:SetScript("OnClick", function() sb:SetText(""); sb:ClearFocus() end)
    clear:Hide()
    sb:SetTextInsets(8, 22, 0, 0)
    sb:SetScript("OnTextChanged", function(s)
        s.placeholder:SetShown(s:GetText() == "" and not s:HasFocus())
        clear:SetShown(s:GetText() ~= "")
        CysBags:SetSearch(s:GetText())
    end)
    self.searchBox = sb

    ---------------------------------------------------------------- footer
    footer = CreateFrame("Frame", nil, frame)
    footer:SetPoint("BOTTOMLEFT", 1, 1)
    footer:SetPoint("BOTTOMRIGHT", -1, 1)
    footer:SetHeight(FOOTER_H)
    SolidTexture(footer, "BACKGROUND", C.header):SetAllPoints()
    local fline = SolidTexture(footer, "BORDER", C.border)
    fline:SetPoint("TOPLEFT"); fline:SetPoint("TOPRIGHT"); fline:SetHeight(1)
    footer.free = CreateText(footer, 11, C.dim)
    footer.free:SetPoint("LEFT", 12, 0)
    footer.gold = CreateText(footer, 12, C.text, "RIGHT")
    footer.gold:SetPoint("RIGHT", -12, 0)

    footer.bagSlots = {}
    for i = 1, LAST_BAG do
        local btn = CreateBagSlotButton(i)
        if i == 1 then
            btn:SetPoint("LEFT", footer, "LEFT", 112, 0)
        else
            -- the reagent bag slot stands a little apart from the four ordinary bags
            btn:SetPoint("LEFT", footer.bagSlots[i - 1], "RIGHT", i > 4 and (BAGSLOT_GAP + 8) or BAGSLOT_GAP, 0)
        end
        footer.bagSlots[i] = btn
    end

    -- One bag: a key next to the bags shows or hides the keyring's keys
    local kb = CreateFrame("Button", nil, footer)
    kb:SetSize(BAGSLOT_SIZE, BAGSLOT_SIZE)
    kb:SetPoint("LEFT", footer.bagSlots[#footer.bagSlots], "RIGHT", BAGSLOT_GAP, 0)
    SolidTexture(kb, "BACKGROUND", C.slot):SetAllPoints()
    kb.icon = kb:CreateTexture(nil, "ARTWORK")
    kb.icon:SetPoint("TOPLEFT", 1, -1); kb.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    kb.icon:SetTexture(SIDEBAR_ICONS.KEYRING)
    kb.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    CreateBorder(kb, 1, C.border, "BORDER")
    kb.active = CreateBorder(kb, 2, C.accent, "OVERLAY", 7)
    function kb:Paint()
        local on = CysBagsDB.oneKeys and true or false
        ShowBorder(self.active, on)
        self.icon:SetAlpha(on and 1 or 0.6)
    end
    kb:SetScript("OnClick", function()
        CysBagsDB.oneKeys = not CysBagsDB.oneKeys or nil
        CysBags.dirty = true
    end)
    kb:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:SetText("Keyring", 1, 1, 1)
        GameTooltip:AddLine("Click to show or hide your keys.", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    kb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    kb:Hide()
    self.keyBtn = kb

    -- Sort and "destroy cheapest junk" live down here, next to the bag slots
    -- (both are small icons in the header, just left of the search box)
    local function HeaderIcon(btn, texture)
        btn:SetSize(18, 18)
        btn.icon = btn:CreateTexture(nil, "ARTWORK")
        btn.icon:SetAllPoints()
        btn.icon:SetTexture(texture)
        btn.icon:SetVertexColor(0.8, 0.8, 0.8)
        btn.text = btn:CreateFontString(nil, "OVERLAY") -- kept for older calls; the icon tells the state now
        btn.text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(10), ""); btn.text:Hide()
    end
    local sortBtn = CreateFrame("Button", nil, header)
    HeaderIcon(sortBtn, "Interface\\Buttons\\UI-RefreshButton")
    local sortBorder = {}
    sortBtn:SetScript("OnEnter", function(s)
        if not (sorter and sorter.running) then s.icon:SetVertexColor(1, 1, 1) end
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:SetText("Sort bags", 1, 1, 1)
        GameTooltip:AddLine("Merges partial stacks and packs items into your first slots, ordered by category.", 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine("The reagent bag is sorted too, with like reagents together.", 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine("Ammo and profession bags are left alone.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    sortBtn:SetScript("OnLeave", function(s)
        if not (sorter and sorter.running) then s.icon:SetVertexColor(0.8, 0.8, 0.8) end
        GameTooltip:Hide()
    end)
    sortBtn:SetScript("OnClick", function() CysBags:ToggleSort() end)
    self.sortBtn = sortBtn

    local junkBtn = CreateFrame("Button", nil, header)
    HeaderIcon(junkBtn, "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01")
    junkBtn.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    self.junkBtn = junkBtn -- placed by PlaceHeader
    junkBtn:SetScript("OnEnter", function(s)
        s.icon:SetVertexColor(1, 1, 1)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:SetText("Destroy Cheapest Junk", 1, 1, 1)
        GameTooltip:AddLine("Click to delete the cheapest grey junk item in your bags.", 0.8, 0.8, 0.8, true)
        -- what would go, and what it's worth at a vendor, so you can decide if the loot is worth more
        local _, _, link, value, count = FindCheapestJunk()
        GameTooltip:AddLine(" ")
        if link then
            GameTooltip:AddDoubleLine("Next to go:", link .. ((count or 1) > 1 and (" x" .. count) or ""), 1, 0.82, 0, 1, 1, 1)
            GameTooltip:AddDoubleLine("Vendor value:", (value and value > 0) and CoinText(value) or "none", 1, 0.82, 0, 1, 1, 1)
        else
            GameTooltip:AddLine("No grey junk in your bags.", 0.6, 0.6, 0.6)
        end
        GameTooltip:Show()
    end)
    junkBtn:SetScript("OnLeave", function(s)
        s.icon:SetVertexColor(0.8, 0.8, 0.8)
        GameTooltip:Hide()
    end)
    junkBtn:SetScript("OnClick", function() DeleteCheapestJunk() end)
    -- picked DropTheCheapestThing over this button in /cui > Conflicts: leave the job to it
    local cf = CysUIDB and CysUIDB.conflicts
    if cf and cf.DropTheCheapestThing == "theirs" then
        junkBtn:Hide()
    end

    ---------------------------------------------------------------- sidebar
    sidebar = CreateFrame("Frame", nil, frame)
    sidebar:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
    sidebar:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, FOOTER_H + 1)
    if sidebar.SetClipsChildren then sidebar:SetClipsChildren(true) end -- rows never draw over the footer
    sidebar:SetWidth(SideW())
    SolidTexture(sidebar, "BACKGROUND", C.sidebar):SetAllPoints()
    local sline = SolidTexture(sidebar, "BORDER", C.border)
    sline:SetPoint("TOPRIGHT"); sline:SetPoint("BOTTOMRIGHT"); sline:SetWidth(1)

    -- < / > at the bottom of the sidebar: collapse it to icons only, or open it again
    local slimBtn = CreateFrame("Button", nil, sidebar)
    slimBtn:SetSize(20, 20)
    slimBtn:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -8, 6)
    slimBtn.text = CreateText(slimBtn, 14, C.dim, "CENTER")
    slimBtn.text:SetPoint("CENTER")
    slimBtn.text:SetText(Slim() and ">" or "<")
    slimBtn:SetScript("OnEnter", function(s)
        s.text:SetTextColor(C.accent[1], C.accent[2], C.accent[3])
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetText(Slim() and "Expand sidebar" or "Collapse sidebar", 1, 1, 1)
        GameTooltip:Show()
    end)
    slimBtn:SetScript("OnLeave", function(s) s.text:SetTextColor(C.dim[1], C.dim[2], C.dim[3]); GameTooltip:Hide() end)
    slimBtn:SetScript("OnClick", function() CysBags:SetSidebarSlim(not Slim()) end)
    self.slimBtn = slimBtn

    local function MakeRow(cat)
        local b = CreateFrame("Button", nil, sidebar)
        b.key = cat.key
        b.custom = cat.custom
        b:SetHeight(26)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b.bg = SolidTexture(b, "BACKGROUND", C.hover)
        b.bg:SetAllPoints()
        b.bg:Hide()
        b.accent = SolidTexture(b, "ARTWORK", C.accent)
        b.accent:SetPoint("TOPLEFT"); b.accent:SetPoint("BOTTOMLEFT"); b.accent:SetWidth(2)
        b.accent:Hide()
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(16, 16)
        b.icon:SetPoint("LEFT", 10, 0)
        b.icon:SetTexture(SIDEBAR_ICONS[cat.key] or "Interface\\Icons\\INV_Misc_Bag_08")
        b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b.label = CreateText(b, 11, C.text)
        b.label:SetPoint("LEFT", 32, 0)
        b.label:SetWidth(SIDEBAR_W - 32 - 36) -- long names end in "..." before the count
        b.label:SetWordWrap(false)
        b.label:SetText(cat.label)
        b.count = CreateText(b, 11, C.dim, "RIGHT")
        b.count:SetPoint("RIGHT", -10, 0)
        b.dropEdges = CreateBorder(b, 1, { C.accent[1], C.accent[2], C.accent[3], 0.7 }, "OVERLAY")
        ShowBorder(b.dropEdges, false)
        b:SetScript("OnEnter", function(s)
            s.hover = true
            CysBags:UpdateSidebar()
            if CursorHasItem() and s.key ~= "SLOTS" then
                GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
                if s.key == "ALL" then
                    GameTooltip:SetText("Restore automatic sorting", 1, 1, 1)
                else
                    GameTooltip:SetText("Move to " .. (CATEGORY_TITLE[s.key] or s.key), 1, 1, 1)
                end
                GameTooltip:AddLine("Drop the item here.", 0.8, 0.8, 0.8)
                GameTooltip:Show()
            elseif Slim() or (s.label.IsTruncated and s.label:IsTruncated()) then
                -- collapsed sidebar, or a name cut off with "...": the full name and count in a tooltip
                GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
                GameTooltip:SetText(s.label:GetText() or s.key, 1, 1, 1)
                GameTooltip:AddLine((s.count:GetText() or "0") .. " items", 0.8, 0.8, 0.8)
                GameTooltip:Show()
            end
        end)
        b:SetScript("OnLeave", function(s)
            s.hover = false
            CysBags:UpdateSidebar()
            GameTooltip:Hide()
        end)
        b:SetScript("OnClick", function(s, button)
            if button == "RightButton" then
                if s.custom then CysBags:EditCategory(s.key) end
                return
            end
            if CursorHasItem() then CysBags:AssignCursorItem(s.key) else CysBags:SetFilter(s.key) end
        end)
        b:SetScript("OnReceiveDrag", function(s) CysBags:AssignCursorItem(s.key) end)
        -- drag a row up or down to reorder the categories (a sub-category moves among its own group)
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnDragStart", function(s)
            if CursorHasItem() or FIXED_ROW[s.key] then return end
            CysBags:StartRowDrag(s)
        end)
        b:SetScript("OnDragStop", function() CysBags:StopRowDrag(true) end)
        return b
    end
    local rowByKey = {}
    -- (re)build the row list in SIDEBAR order; called again when you add, rename or delete a category
    function CysBags:SyncSidebarRows()
        local want = {}
        wipe(sidebarButtons)
        for _, cat in ipairs(SIDEBAR) do
            local b = rowByKey[cat.key]
            if not b then b = MakeRow(cat); rowByKey[cat.key] = b end
            b.custom = cat.custom
            b.sub = cat.sub
            b.label:SetText(cat.label)
            b.icon:SetTexture(SIDEBAR_ICONS[cat.key] or "Interface\\Icons\\INV_Misc_Bag_08")
            sidebarButtons[#sidebarButtons + 1] = b
            want[cat.key] = true
        end
        for key, b in pairs(rowByKey) do if not want[key] then b:Hide() end end
        self:UpdateSidebar()
    end
    self:SyncSidebarRows()

    -- "+ New category" under the rows
    local nb = CreateFrame("Button", nil, sidebar)
    nb:SetHeight(22)
    nb.label = CreateText(nb, 10, C.dim)
    nb.label:SetPoint("LEFT", 12, 0)
    nb:SetScript("OnEnter", function(s)
        s.label:SetTextColor(C.accent[1], C.accent[2], C.accent[3])
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetText("New category", 1, 1, 1)
        GameTooltip:AddLine("Pick a name and an icon, then drop items on it.", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Right-click one of your categories to change or delete it.", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Drag a category up or down to change the order.", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    nb:SetScript("OnLeave", function(s) s.label:SetTextColor(C.dim[1], C.dim[2], C.dim[3]); GameTooltip:Hide() end)
    nb:SetScript("OnClick", function() CysBags:EditCategory(nil) end)
    self.newCatBtn = nb

    -- dragging a sidebar row: a gold line shows where it will land
    local dropLine = SolidTexture(sidebar, "OVERLAY", C.accent)
    dropLine:SetHeight(2)
    dropLine:Hide()
    local dragWatch = CreateFrame("Frame", nil, sidebar)
    dragWatch:Hide()
    -- where the dragged row would land: in front of a row of its own group, or after the group's last row
    -- returns: the row it lands in front of (nil = at the end), the height of the line on screen, anything to do
    local function DropTarget(row)
        local _, cy = GetCursorPosition()
        cy = cy / sidebar:GetEffectiveScale()
        local last
        for _, sb in ipairs(sidebarButtons) do
            if sb ~= row and sb:IsShown() and not FIXED_ROW[sb.key] and sb.sub == row.sub then
                local top, bottom = sb:GetTop(), sb:GetBottom()
                if top and bottom then
                    if cy > (top + bottom) / 2 then return sb, top, true end
                    last = sb
                end
            end
        end
        if not last then return nil, nil, false end
        local y = last:GetBottom()
        if not row.sub and nb:IsShown() and nb:GetTop() then y = nb:GetTop() + 2 end
        return nil, y, true
    end
    dragWatch:SetScript("OnUpdate", function()
        local row = CysBags.dragRow
        if not row or not IsMouseButtonDown("LeftButton") then CysBags:StopRowDrag(false) return end
        local _, y, ok = DropTarget(row)
        local base = sidebar:GetBottom()
        if ok and y and base then
            dropLine:ClearAllPoints()
            dropLine:SetPoint("TOPLEFT", sidebar, "BOTTOMLEFT", row.sub and 20 or 4, y - base + 1)
            dropLine:SetPoint("TOPRIGHT", sidebar, "BOTTOMRIGHT", -5, y - base + 1)
            dropLine:Show()
        else
            dropLine:Hide()
        end
    end)
    function CysBags:StartRowDrag(row)
        self.dragRow = row
        GameTooltip:Hide()
        dragWatch:Show()
        self:UpdateSidebar()
    end
    function CysBags:StopRowDrag(apply)
        local row = self.dragRow
        if not row then return end
        self.dragRow = nil
        dragWatch:Hide()
        dropLine:Hide()
        if apply then
            local before, _, ok = DropTarget(row)
            if ok then
                -- take the row out (with its sub-categories) and put it back at the new spot
                local moving, rest = {}, {}
                for _, r in ipairs(SIDEBAR) do
                    if r.key == row.key or r.sub == row.key then moving[#moving + 1] = r else rest[#rest + 1] = r end
                end
                local at
                if before then
                    for i, r in ipairs(rest) do if r.key == before.key then at = i break end end
                elseif row.sub then
                    for i, r in ipairs(rest) do if r.sub == row.sub or r.key == row.sub then at = i + 1 end end
                else
                    at = #rest + 1
                end
                if at then
                    for i, r in ipairs(moving) do tinsert(rest, at + i - 1, r) end
                    wipe(SIDEBAR)
                    for i, r in ipairs(rest) do SIDEBAR[i] = r end
                    SaveOrder()
                    ApplyOrder()
                end
            end
        end
        self:SyncSidebarRows()
        self.dirty = true
        if frame:IsShown() then self:Refresh() end
    end

    ---------------------------------------------------------------- main panel
    scroll = CreateFrame("ScrollFrame", nil, frame)
    self:PlaceHeader()
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(s, delta)
        -- the list's own height decides, not the game's scroll range: that also counts button art sticking out past
        -- the slots, so a list that fits could still slide. One bag always fits: it never moves.
        local range = CysBags.one and 0 or max(0, (content:GetHeight() or 0) - (s:GetHeight() or 0))
        s:SetVerticalScroll(max(0, min(s:GetVerticalScroll() - delta * (STEP * 1.5), range)))
    end)
    scroll:SetScript("OnScrollRangeChanged", function(s, _, yRange)
        yRange = yRange or s:GetVerticalScrollRange()
        if s:GetVerticalScroll() > yRange then s:SetVerticalScroll(yRange) end
    end)

    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_W, 1)
    scroll:SetScrollChild(content)

    self.emptyText = CreateText(content, 12, C.dim, "CENTER")
    self.emptyText:SetPoint("TOP", content, "TOP", 0, -30)
    self.emptyText:SetWidth(CONTENT_W)
    self.emptyText:SetText("No items")
    self.emptyText:Hide()

    -- while sorting, the list stands still and takes no clicks (the items are on the move underneath)
    local cover = CreateFrame("Frame", nil, frame)
    cover:SetAllPoints(scroll)
    cover:SetFrameLevel(scroll:GetFrameLevel() + 60)
    cover:EnableMouse(true)
    cover:Hide()
    self.sortCover = cover

    -- Bag "holder" frames: ContainerFrameItemButtonTemplate reads the bag ID from its parent
    for _, bag in ipairs(BAG_LIST) do
        local holder = CreateFrame("Frame", "CysBagsBagHolder" .. bag, content)
        holder:SetAllPoints(content)
        holder:SetID(bag)
        holder.GetBagID = holder.GetID -- retail item button code asks its parent for GetBagID()
        holders[bag] = holder
        buttons[bag] = {}
    end

    ---------------------------------------------------------------- scripts
    frame:SetScript("OnShow", function()
        if SOUNDKIT and SOUNDKIT.IG_BACKPACK_OPEN then PlaySound(SOUNDKIT.IG_BACKPACK_OPEN) end
        CysBags.dirty = true
        CysBags:Refresh()
    end)
    frame:SetScript("OnHide", function()
        if SOUNDKIT and SOUNDKIT.IG_BACKPACK_CLOSE then PlaySound(SOUNDKIT.IG_BACKPACK_CLOSE) end
        -- protected while the frame is secure in combat (the secure bag-toggle hides it then)
        if not (InCombatLockdown() and frame:IsProtected()) then frame:StopMovingOrSizing() end
        sb:ClearFocus()
        if sb:GetText() ~= "" then sb:SetText("") end -- reopen with no search (clears the game's bag search too)
        CysBags.bagFilter = nil -- reopen showing every bag
        ONE.lit = nil
        CysBags:ClearRecent() -- New Items empties once you have seen them
        if CysBags.editor then CysBags.editor:Hide() end
    end)
    -- Only runs while visible. Coalesces bursts of BAG_UPDATE into one rebuild per frame.
    frame:SetScript("OnUpdate", function()
        if sorter.running then return end -- one redraw at the end of the sort, not one per move
        if CysBags.dirty then CysBags:Refresh() end
        local carrying = CursorHasItem() and true or false
        if carrying ~= CysBags.carrying then -- show / hide the drop outlines on the sidebar
            CysBags.carrying = carrying
            CysBags:UpdateSidebar()
            if Opt("bagPlusSlots") and not CysBags.one then CysBags.dirty = true end -- Pinned / your categories open up as drop spots
        end
    end)
end

--------------------------------------------------------------------------------
-- Split box: Shift-click a stack and type how many to take. Split puts that many on the cursor; To free slot
-- splits them off and drops them straight into an empty bag slot. It takes the place of the game's small
-- arrows-only box, for Cys's Bags buttons only (vendors and the bank keep the game's own).
--------------------------------------------------------------------------------
local splitBox
local function SplitFreeSlot()
    for bag = FIRST_BAG, LAST_NORMAL_BAG do
        if GetBagFamily(bag) == 0 then
            for slot = 1, (GetNumSlots(bag) or 0) do
                local _, _, _, _, link = GetSlotItem(bag, slot)
                if not link then return bag, slot end
            end
        end
    end
end
local function SplitTake(toSlot)
    local box = splitBox
    local bag, slot, most = box.bag, box.slot, box.most
    local n = tonumber(box.edit:GetText()) or 0
    box:Hide()
    if n < 1 or most < 2 then return end
    if n > most - 1 then n = most - 1 end -- the whole stack is a plain pick-up, not a split
    local Split = (C_Container and C_Container.SplitContainerItem) or SplitContainerItem
    if not Split or CursorHasItem() then return end
    local freeBag, freeSlot
    if toSlot then
        freeBag, freeSlot = SplitFreeSlot()
        if not freeBag then print("|cFFFFD100Cys's Bags|r: no free slot to split into.") return end
    end
    Split(bag, slot, n)
    if toSlot then
        C_Timer.After(0.15, function() if CursorHasItem() then PickupItem(freeBag, freeSlot) end end)
    end
end
local function BuildSplitBox()
    local Wd = CysUI.W
    local box = CreateFrame("Frame", "CysBagsSplitBox", UIParent)
    box:SetSize(206, 86)
    box:SetFrameStrata("DIALOG")
    box:SetClampedToScreen(true)
    box:EnableMouse(true)
    SolidTexture(box, "BACKGROUND", C.bg):SetAllPoints()
    CreateBorder(box, 1, C.border, "BORDER")
    local title = CreateText(box, 12, C.accent)
    title:SetPoint("TOPLEFT", 10, -8)
    title:SetText("Split stack")
    local close = Wd.Button(box, 18, 18, "x")
    close:SetPoint("TOPRIGHT", -6, -5)
    close:SetScript("OnClick", function() box:Hide() end)

    local minus = Wd.Button(box, 22, 22, "-")
    minus:SetPoint("TOPLEFT", 10, -28)
    local edit = CreateFrame("EditBox", nil, box)
    edit:SetSize(60, 22)
    edit:SetPoint("LEFT", minus, "RIGHT", 4, 0)
    edit:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "")
    edit:SetTextColor(1, 1, 1)
    edit:SetJustifyH("CENTER")
    edit:SetAutoFocus(false)
    edit:SetNumeric(true)
    edit:SetMaxLetters(4)
    SolidTexture(edit, "BACKGROUND", C.field):SetAllPoints()
    CreateBorder(edit, 1, C.line, "BORDER")
    local plus = Wd.Button(box, 22, 22, "+")
    plus:SetPoint("LEFT", edit, "RIGHT", 4, 0)
    box.of = CreateText(box, 12, C.text)
    box.of:SetPoint("LEFT", plus, "RIGHT", 8, 0)
    box.edit = edit

    local function Set(n)
        n = math.max(1, math.min(math.max(box.most - 1, 1), n))
        edit:SetText(n)
    end
    minus:SetScript("OnClick", function() Set((tonumber(edit:GetText()) or 1) - 1) end)
    plus:SetScript("OnClick", function() Set((tonumber(edit:GetText()) or 0) + 1) end)
    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", function(_, delta) Set((tonumber(edit:GetText()) or 1) + (delta > 0 and 1 or -1)) end)
    edit:SetScript("OnEnterPressed", function() SplitTake(false) end)
    edit:SetScript("OnEscapePressed", function() box:Hide() end)

    local split = Wd.Button(box, 90, 22, "Split")
    split:SetPoint("BOTTOMLEFT", 10, 8)
    split:SetScript("OnClick", function() SplitTake(false) end)
    local auto = Wd.Button(box, 90, 22, "To free slot")
    auto:SetPoint("BOTTOMRIGHT", -10, 8)
    auto:SetScript("OnClick", function() SplitTake(true) end)

    -- gone when the bags close or the stack's button goes away
    box:SetScript("OnUpdate", function(self)
        if not (self.owner and self.owner:IsVisible()) then self:Hide() end
    end)
    box:Hide()
    return box
end
function CysBags.InstallSplitBox()
    local game = _G.StackSplitFrame
    if not (game and game.OpenStackSplitFrame and hooksecurefunc) then return end
    hooksecurefunc(game, "OpenStackSplitFrame", function(self, most, owner)
        local auto = CysUIDB and CysUIDB.automation
        if auto and auto.bagSplit == false then return end
        -- only stacks in Cys's Bags (their buttons carry cysEntry); never while a vendor is open, where
        -- Shift-click on the vendor's own items must keep the game's box
        if not (owner and owner.cysEntry and owner.GetID and owner:GetParent()) then return end
        if type(most) ~= "number" or most < 2 then return end
        pcall(self.Hide, self)
        splitBox = splitBox or BuildSplitBox()
        local box = splitBox
        box.owner, box.most = owner, most
        box.bag, box.slot = owner:GetParent():GetID(), owner:GetID()
        box.of:SetText("/ " .. most)
        box.edit:SetText(math.max(1, math.floor(most / 2)))
        box:ClearAllPoints()
        box:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 0, 4)
        box:Show()
        box.edit:SetFocus()
        box.edit:HighlightText()
    end)
end

function CysBags:PreCreateButtons()
    self:ApplyStyle()
    if not frame or InCombatLockdown() then return end
    for _, bag in ipairs(BAG_LIST) do
        for slot = 1, (GetNumSlots(bag) or 0) do
            GetItemButton(bag, slot)
        end
    end
end

--------------------------------------------------------------------------------
-- Replace the default bag toggles
--------------------------------------------------------------------------------
local hooksInstalled = false
local function InstallBagHooks()
    if hooksInstalled then return end
    hooksInstalled = true
    CysBags.InstallSplitBox()

    -- WoW Forever: Blizzard's bag functions are never replaced. Replacing them left addon "taint" in the
    -- path Blizzard's bank runs when it opens (OpenAllBags), and the bank's protected first-tab purchase
    -- got blocked. Instead Blizzard's own bag windows are tucked into a hidden frame, its functions run as
    -- normal, and ours follows whether Blizzard thinks the bags are open.
    local hidden = CreateFrame("Frame")
    hidden:Hide()
    local function Tuck(f) if f and f.SetParent then pcall(f.SetParent, f, hidden) end end
    Tuck(_G.ContainerFrameCombinedBags)
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do Tuck(_G["ContainerFrame" .. i]) end

    -- Never ask with Blizzard's own IsBagOpen: it can build the game's list of bag windows right there, and then that
    -- list carries our taint. The bank reads it when it opens, keeps the taint in its bank type, and every right-click
    -- on a bag item reads that: "CysUI tried to call the protected function" until a /reload. So only look at the frames.
    local function BlizzardOpen()
        local cb = _G.ContainerFrameCombinedBags
        if cb and cb:IsShown() then return true end
        for i = 1, (NUM_CONTAINER_FRAMES or 13) do
            local f = _G["ContainerFrame" .. i]
            if f and f:IsShown() and IsOurBag(f:GetID()) then return true end
        end
        return false
    end
    -- A toggle (the bag key) flips ours, whatever Blizzard's hidden bags think; an open or close (bank,
    -- mailbox, vendor, Escape...) makes ours match Blizzard's. Calls in the same frame are handled once,
    -- because Blizzard's toggle runs its own open and close calls inside.
    -- Only a real "close the bags" may close ours. Putting on or swapping a bag makes Blizzard close and open that one
    -- bag (CloseBag / OpenBag), so CloseBag isn't followed at all and an open call never closes anything.
    local pending, toggled, keys, closing = false, false, false, false
    local function Sync()
        pending = false
        local close = closing
        closing = false
        if toggled then
            toggled = false
            if keys then keys = false; CysBags:ToggleKeyring() else CysBags:Toggle() end
        elseif BlizzardOpen() then
            CysBags:Open()
        elseif close then
            CysBags:Close()
        end
    end
    local function Later()
        if pending then return end
        pending = true
        C_Timer.After(0, Sync)
    end
    for _, name in ipairs({ "OpenBackpack", "OpenAllBags", "OpenBag" }) do
        if _G[name] then hooksecurefunc(name, function() Later() end) end
    end
    for _, name in ipairs({ "CloseBackpack", "CloseAllBags" }) do
        if _G[name] then hooksecurefunc(name, function() closing = true; Later() end) end
    end
    local function Toggled(id)
        if id ~= nil and not IsOurBag(id) then return end
        toggled = true
        keys = id == KEYRING
        Later()
    end
    for _, name in ipairs({ "ToggleBackpack", "ToggleAllBags", "ToggleBag" }) do
        if _G[name] then hooksecurefunc(name, Toggled) end
    end
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

--------------------------------------------------------------------------------
-- Your own categories: a small box to name one and pick its icon (new, or right-click one to change it)
--------------------------------------------------------------------------------
function CysBags:EditCategory(key)
    local ed = self.editor
    if not ed then
        ed = CreateFrame("Frame", "CysBagsCategoryEditor", UIParent)
        ed:SetSize(290, 278)
        ed:SetFrameStrata("DIALOG")
        ed:SetToplevel(true)
        ed:EnableMouse(true)
        ed:SetClampedToScreen(true)
        SolidTexture(ed, "BACKGROUND", C.bg):SetAllPoints()
        CreateBorder(ed, 1, C.border, "BORDER")
        ed.title = CreateText(ed, 12, C.accent)
        ed.title:SetPoint("TOPLEFT", 12, -12)
        local nameLab = CreateText(ed, 11, C.accent)
        nameLab:SetPoint("TOPLEFT", 12, -40)
        nameLab:SetText("Name")
        local box = CreateFrame("EditBox", nil, ed)
        box:SetSize(210, 22)
        box:SetPoint("TOPLEFT", 60, -35)
        box:SetAutoFocus(false)
        box:SetMaxLetters(24)
        box:SetFontObject(ChatFontNormal)
        box:SetTextInsets(6, 6, 0, 0)
        SolidTexture(box, "BACKGROUND", C.field):SetAllPoints()
        CreateBorder(box, 1, C.line, "BORDER")
        ed.box = box
        local iconLab = CreateText(ed, 11, C.accent)
        iconLab:SetPoint("TOPLEFT", 12, -70)
        iconLab:SetText("Icon")
        ed.icons = {}
        for i, tex in ipairs(CUSTOM_ICONS) do
            local b = CreateFrame("Button", nil, ed)
            b:SetSize(30, 30)
            b:SetPoint("TOPLEFT", 12 + ((i - 1) % 8) * 33, -88 - floor((i - 1) / 8) * 33)
            b.tex = b:CreateTexture(nil, "ARTWORK")
            b.tex:SetPoint("TOPLEFT", 1, -1)
            b.tex:SetPoint("BOTTOMRIGHT", -1, 1)
            b.tex:SetTexture(tex)
            b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            b.edges = CreateBorder(b, 1, C.line, "OVERLAY")
            b.path = tex
            b:SetScript("OnClick", function(s) ed.icon = s.path; ed:PaintIcons() end)
            ed.icons[i] = b
        end
        function ed:PaintIcons()
            for _, b in ipairs(self.icons) do
                local on = b.path == self.icon
                SetBorderColor(b.edges, on and C.accent[1] or C.line[1], on and C.accent[2] or C.line[2], on and C.accent[3] or C.line[3], 1)
                b.tex:SetAlpha(on and 1 or 0.7)
            end
        end
        local function Btn(label, w)
            local b = CreateFrame("Button", nil, ed)
            b:SetSize(w, 22)
            SolidTexture(b, "BACKGROUND", C.slot):SetAllPoints()
            b.edges = CreateBorder(b, 1, C.line, "BORDER")
            b.text = CreateText(b, 11, C.accent, "CENTER")
            b.text:SetPoint("CENTER", 0, 0)
            b.text:SetText(label)
            b:SetScript("OnEnter", function(s) SetBorderColor(s.edges, C.accent[1], C.accent[2], C.accent[3], 1) end)
            b:SetScript("OnLeave", function(s) SetBorderColor(s.edges, C.line[1], C.line[2], C.line[3], 1) end)
            return b
        end
        -- sub-category: pick the category this one sits inside (click steps through them)
        local inLab = CreateText(ed, 11, C.accent)
        inLab:SetPoint("TOPLEFT", 12, -203)
        inLab:SetText("Inside")
        ed.parentBtn = Btn("", 210)
        ed.parentBtn:SetPoint("TOPLEFT", 60, -198)
        ed.parentBtn.text:SetTextColor(1, 1, 1)
        ed.parentBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        function ed:ParentChoices()
            local out = { false }
            for _, p in pairs(SUB_PARENT) do
                if self.key and p == self.key then return out end -- it has sub-categories itself: stays top-level
            end
            for _, r in ipairs(SIDEBAR) do
                if not NO_PARENT[r.key] and not r.sub and r.key ~= self.key then out[#out + 1] = r.key end
            end
            return out
        end
        function ed:PaintParent()
            self.parentBtn.text:SetText(self.parent and SideLabel(self.parent) or "Nothing (its own category)")
        end
        ed.parentBtn:SetScript("OnClick", function(_, button)
            local list = ed:ParentChoices()
            local at = 1
            for i, k in ipairs(list) do if k and k == ed.parent then at = i end end
            at = ((at - 1 + (button == "RightButton" and -1 or 1)) % #list) + 1
            ed.parent = list[at] or nil
            ed:PaintParent()
        end)
        ed.parentBtn:HookScript("OnEnter", function(s)
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:SetText("Sub-category", 1, 1, 1)
            GameTooltip:AddLine("Click to step through the categories this one can sit inside (right-click steps back).", 0.8, 0.8, 0.8, true)
            GameTooltip:AddLine("A category that has sub-categories of its own stays where it is.", 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        ed.parentBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)
        ed.save = Btn("Create", 80)
        ed.save:SetPoint("BOTTOMRIGHT", -12, 12)
        ed.cancel = Btn("Cancel", 70)
        ed.cancel:SetPoint("RIGHT", ed.save, "LEFT", -6, 0)
        ed.delete = Btn("Delete", 70)
        ed.delete:SetPoint("BOTTOMLEFT", 12, 12)
        ed.cancel:SetScript("OnClick", function() ed:Hide() end)
        ed.delete:SetScript("OnClick", function()
            if not ed.armed then ed.armed = true; ed.delete.text:SetText("Sure?"); return end
            RemoveCustom(ed.key)
            if CysBags.filter == ed.key then CysBags.filter = "ALL"; if CysBagsDB then CysBagsDB.filter = "ALL" end end
            ed:Hide()
            CysBags:SyncSidebarRows()
            CysBags.dirty = true
        end)
        local function Save()
            local name = strtrim(ed.box:GetText() or "")
            if name == "" then ed.box:SetFocus(); return end
            local list = CysBagsDB.custom
            local c
            if ed.key then
                for _, x in ipairs(list) do if x.key == ed.key then c = x end end
            end
            if not c then
                CysBagsDB.customSeq = (CysBagsDB.customSeq or 0) + 1
                c = { key = "CUSTOM_" .. CysBagsDB.customSeq }
                list[#list + 1] = c
            end
            c.name, c.icon = name, ed.icon or CUSTOM_ICONS[1]
            c.parent = ed.parent or nil
            ApplyCustom(c)
            if CysBagsDB.order then SaveOrder() end
            ed:Hide()
            CysBags:SyncSidebarRows()
            CysBags.dirty = true
        end
        ed.save:SetScript("OnClick", Save)
        box:SetScript("OnEnterPressed", Save)
        box:SetScript("OnEscapePressed", function() ed:Hide() end)
        ed:SetScript("OnHide", function() ed.box:ClearFocus() end)
        self.editor = ed
    end
    local c
    for _, x in ipairs(CysBagsDB.custom or {}) do if x.key == key then c = x end end
    ed.key = c and c.key or nil
    ed.icon = c and c.icon or CUSTOM_ICONS[1]
    ed.armed = false
    ed.title:SetText(c and "Change category" or "New category")
    ed.save.text:SetText(c and "Save" or "Create")
    ed.delete.text:SetText("Delete")
    ed.delete:SetShown(c and true or false)
    ed.box:SetText(c and c.name or "")
    ed.parent = c and SUB_PARENT[c.key] or nil
    ed:PaintParent()
    ed:PaintIcons()
    ed:ClearAllPoints()
    if frame and frame:IsShown() then ed:SetPoint("TOPRIGHT", frame, "TOPLEFT", -8, 0) else ed:SetPoint("CENTER") end
    ed:Show()
    ed.box:SetFocus()
end

local events = CreateFrame("Frame")

events:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON_NAME then return end
        events:UnregisterEvent("ADDON_LOADED")
        CysBagsDB = CysBagsDB or {}
        CysBagsDB.overrides = CysBagsDB.overrides or {}
        CysBagsDB.custom = CysBagsDB.custom or {}
        for _, c in ipairs(CysBagsDB.custom) do if not c.parent then ApplyCustom(c) end end
        for _, c in ipairs(CysBagsDB.custom) do if c.parent then ApplyCustom(c) end end
        ApplyOrder()
        local lastFilter = CysBagsDB.filter
        if lastFilter == "SLOTS" or VALID_CATEGORY[lastFilter] then
            CysBags.filter = lastFilter
            CysBags.restoredFilter = true
        end
        CysBags:CreateFrames()
        CysBags:ApplyStyle()
        events:RegisterEvent("PLAYER_LOGIN")
        events:RegisterEvent("PLAYER_ENTERING_WORLD")
        events:RegisterEvent("PLAYER_REGEN_DISABLED")
        events:RegisterEvent("PLAYER_REGEN_ENABLED")
        events:RegisterEvent("UPDATE_BINDINGS")
        events:RegisterEvent("BAG_UPDATE")
        events:RegisterEvent("BAG_UPDATE_COOLDOWN")
        events:RegisterEvent("PLAYER_MONEY")
        events:RegisterEvent("ITEM_LOCK_CHANGED")
        events:RegisterEvent("UNIT_INVENTORY_CHANGED")
        pcall(events.RegisterEvent, events, "EQUIPMENT_SETS_CHANGED") -- Blizzard's Equipment Manager sets
        pcall(events.RegisterEvent, events, "INVENTORY_SEARCH_UPDATE") -- the game's bag search answered

    elseif event == "PLAYER_LOGIN" then
        InstallBagHooks()

    elseif event == "PLAYER_ENTERING_WORLD" then
        CysBags:PreCreateButtons()
        CysBags:BindBagKeys()
        CysBags.dirty = true

    elseif event == "UPDATE_BINDINGS" then
        CysBags:BindBagKeys()

    elseif event == "PLAYER_REGEN_DISABLED" then
        -- last moment the buttons can move: end a running sort and draw what is really in the slots
        if sorter.running then
            StopSort("Sort stopped: you entered combat.")
            if frame and frame:IsShown() then CysBags:Refresh() end
        end
        CysBags:CombatStart()

    elseif event == "PLAYER_REGEN_ENABLED" then
        CysBags:CombatEnd()
        CysBags.dirty = true
        if CysBags.stylePending then CysBags:ApplyStyle() end
        C_Timer.After(3, function() if not seenCounts then CysBags:ClearRecent() end end) -- New Items baseline

    elseif event == "BAG_UPDATE" then
        -- ignore bank bags; we only draw the player's bags and keyring
        if arg1 == nil or IsOurBag(arg1) then
            CysBags.dirty = true
        end

    elseif event == "BAG_UPDATE_COOLDOWN" then
        CysBags:UpdateCooldowns()

    elseif event == "ITEM_LOCK_CHANGED" then
        -- only the grey-out of that one item changes: no redraw of the whole window
        if sorter.running then return end
        local btn = arg2 and buttons[arg1] and buttons[arg1][arg2]
        if btn and btn.cysEntry and btn:IsShown() then
            local _, _, locked = GetSlotItem(arg1, arg2)
            btn.cysEntry.locked = locked
            btn.cysIcon:SetDesaturated(locked and true or false)
            ONE.Marks(btn, btn.cysEntry)
        elseif not arg2 and frame and frame:IsShown() then
            CysBags:UpdateBagSlots()
        end

    elseif event == "UNIT_INVENTORY_CHANGED" then
        if arg1 == "player" then CysBags.dirty = true end

    elseif event == "EQUIPMENT_SETS_CHANGED" then
        CysBags.dirty = true

    elseif event == "INVENTORY_SEARCH_UPDATE" then
        CysBags.engineSearch = (CysBags.search or "") ~= ""
        if frame and frame:IsShown() then CysBags:ApplySearch() end

    elseif event == "PLAYER_MONEY" then
        if frame and frame:IsShown() then CysBags:UpdateFooter() end
    end
end)

-- Cys's UI runs this file after its settings load, so start up right away
events:GetScript("OnEvent")(events, "ADDON_LOADED", ADDON_NAME)

--------------------------------------------------------------------------------
-- Disenchant list (Enchanters only). A button in the header, left of Sort, opens the Disenchant window beside the bags:
--   gear that can be disenchanted glows; left-click puts a piece on the list (or takes it off), right-click ignores that item for
--   good, there or on a line of the list. Ignored items in the window shows them, the x takes one back off.
--   The big button in the window disenchants the next piece ON THE LIST, one per click. Nothing is ever picked for you.
-- Eligible: green or better armor / weapons, not in an Equipment Manager set, not ignored.
-- Epics and Bind on Equip blues need a second click to get on the list, and so does Add all gear.
-- The list goes by the exact copy (item GUID), so sorting the bags or owning two of the same is fine.
-- Only the big button is secure. Its window belongs to UIParent and is placed by numbers, so the bag window stays
-- free in combat; the window closes when a fight starts.
--------------------------------------------------------------------------------
;(function()
    if not header then return end
    local W, T = CysUI.W, CysUI.W.T
    local DE_ID = 13262
    local function DEName()
        if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(DE_ID) end
        return (GetSpellInfo(DE_ID))
    end
    local function Knows()
        if IsPlayerSpell then return IsPlayerSpell(DE_ID) end
        return IsSpellKnown and IsSpellKnown(DE_ID) or false
    end
    CysBagsDB.deKeep = CysBagsDB.deKeep or {}
    local keep = CysBagsDB.deKeep -- the ignored items: [itemID] = its link (true from before 0.58.68)
    local ignoredView = false     -- the window shows the ignored items instead of the list
    local list = {}           -- { guid, link, itemID, icon, fails } in the order they go
    local armed, armedAt      -- guid waiting for its second click
    local lastTry             -- { guid, t } of the last click, until its cast starts or an error comes
    local casting, waiting    -- guid being disenchanted; { guid, t } done, still in the bags until it is looted
    local allAt = 0           -- when Add all gear was clicked once (it wants a second click)
    local deMode = false
    local win, scroll = nil, 0
    local ROWS, ROW_H, WIDTH = 8, 22, 272
    local PURPLE = { 0.75, 0.45, 1, 1 }
    local GOLD = "|cFFFFD100Cys's Bags|r: "

    local function Eligible(bag, slot)
        local icon, _, locked, quality, link, itemID = GetSlotItem(bag, slot)
        if not itemID or not link then return end
        if not quality or quality < 2 or quality > 4 then return end
        local _, _, _, equipLoc, _, classID = GetItemInfoInstant(itemID)
        if (classID ~= 2 and classID ~= 4) or not equipLoc or NO_ILVL[equipLoc] then return end
        if setLookup[itemID] or keep[itemID] then return end
        local ask = quality == 4 or (quality == 3 and IsBoE(bag, slot))
        return link, itemID, ask, quality, locked, icon
    end
    ---------------------------------------------------------------- what it turns into, and what that is worth
    local Worth = CysUI.Worth
    local COIN = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12|t"
    -- materials, their average value, the best price as it is, "auction" | "vendor", worth more sold?
    local function Value(link, itemID, bound)
        local mats, de = Worth.Disenchant(link, itemID)
        local sold, how = Worth.Sold(link, itemID, bound)
        return mats, de, sold, how, de and sold and sold > de or false
    end
    local function MatName(id)
        return (GetItemInfo(id)) or Worth.MATS[id]
    end
    local function ValueLines(tip, bag, slot)
        local _, _, _, _, link, itemID, bound = GetSlotItem(bag, slot)
        if not link then return end
        local mats, de, sold, how, better = Value(link, itemID, bound)
        if not mats then return end
        tip:AddLine(" ")
        tip:AddLine("Disenchants into about", 0.75, 0.45, 1)
        for _, m in ipairs(mats) do
            local n = m.lo == m.hi and m.lo or (m.lo .. "-" .. m.hi)
            local p = Worth.Auction(nil, m.id)
            tip:AddDoubleLine((m.chance < 1 and "under 1" or m.chance) .. "%  " .. n .. "x " .. MatName(m.id),
                p and (Worth.Short(p) .. " each") or "no price", 1, 1, 1, 0.7, 0.7, 0.7)
        end
        if de then
            tip:AddDoubleLine("Worth disenchanted", "about " .. Worth.Short(de), 1, 0.82, 0, 1, 1, 1)
        elseif not Worth.HasPrices() then
            tip:AddLine("Material prices need Auctionator, TSM or Cys's Auction House.", 0.6, 0.6, 0.6, true)
        end
        if sold then
            tip:AddDoubleLine(how == "auction" and "At the Auction House, after the cut" or "At a vendor", Worth.Short(sold), 1, 0.82, 0, 1, 1, 1)
        end
        if better then tip:AddLine(COIN .. " Worth more sold than disenchanted.", 1, 0.82, 0) end
    end

    -- this session's disenchanting (until logout or /reload): how many, and which materials came in.
    -- The materials are counted in the bags, so it doesn't matter how or how fast the loot is taken.
    local tally = { n = 0, mats = {} }
    local have, countUntil -- material counts at the last look; until when new ones belong to a disenchant
    local CountItem = (C_Item and C_Item.GetItemCount) or GetItemCount
    local function CountMats()
        local now = {}
        for id in pairs(Worth.MATS) do now[id] = CountItem(id) or 0 end
        return now
    end
    local function Settle()
        if not (countUntil and have) then return end
        if GetTime() > countUntil then countUntil = nil return end
        local now = CountMats()
        for id, c in pairs(now) do
            if c > have[id] then tally.mats[id] = (tally.mats[id] or 0) + c - have[id] end
        end
        have = now
    end
    local function TallyValue()
        local sum, all = 0, true
        for id, c in pairs(tally.mats) do
            local p = Worth.Auction(nil, id)
            if p then sum = sum + p * Worth.CUT * c else all = false end
        end
        return sum, all
    end

    local function GUID(bag, slot)
        local ok, g = pcall(function() return C_Item.GetItemGUID(ItemLocation:CreateFromBagAndSlot(bag, slot)) end)
        return ok and g or nil
    end
    local function EachItem(fn)
        for bag = FIRST_BAG, LAST_NORMAL_BAG do
            for slot = 1, GetNumSlots(bag) do
                local link, itemID, ask, quality, locked, icon = Eligible(bag, slot)
                local g = link and GUID(bag, slot)
                if g then fn(bag, slot, g, link, itemID, ask, quality, locked, icon) end
            end
        end
    end
    local function Index(g)
        for i, e in ipairs(list) do if e.guid == g then return i end end
    end

    -- the list follows the bags: what is gone (or was kept / put in a set since) drops off
    local function Prune()
        local there = {}
        EachItem(function(bag, slot, g, link, _, _, _, locked) there[g] = { bag, slot, link, locked } end)
        for i = #list, 1, -1 do
            local at = there[list[i].guid]
            if at then list[i].at = at else table.remove(list, i) end
        end
        if waiting and not there[waiting.guid] then waiting = nil end
    end

    local PaintWindow
    local function Status(text) if win then win.status:SetText(text or "") end end

    local function Ignore(itemID, link)
        keep[itemID] = link or true
        CysBags:UpdateDisenchant()
        Status("Ignored: " .. (link and link:gsub("[%[%]]", "") or "that item"))
    end
    local function Ignored() -- by name
        local t = {}
        for id, link in pairs(keep) do
            local name, known = GetItemInfo(id)
            link = type(link) == "string" and link or known
            name = name or (type(link) == "string" and link:match("%[(.-)%]")) or nil
            t[#t + 1] = { ignored = true, itemID = id, link = link or ("Item " .. id), name = name or "", loading = not (name or link), icon = select(5, GetItemInfoInstant(id)) }
        end
        table.sort(t, function(a, b) if a.name ~= b.name then return a.name < b.name end return a.itemID < b.itemID end)
        return t
    end

    -- left-click on a glowing piece
    local function Toggle(bag, slot)
        local link, itemID, ask, _, _, icon = Eligible(bag, slot)
        local g = link and GUID(bag, slot)
        if not g then return end
        local i = Index(g)
        if i then
            if g ~= casting then table.remove(list, i) end
        else
            allAt = 0
            if ask and not (armed == g and GetTime() - (armedAt or 0) <= 5) then
                armed, armedAt = g, GetTime()
                Status("|cFFFFBF26Click it again to add it.|r")
                print(GOLD .. "click again within 5 seconds to put " .. link .. " on the disenchant list.")
                return
            end
            armed = nil
            list[#list + 1] = { guid = g, link = link, itemID = itemID, icon = icon }
            Status()
        end
        CysBags:UpdateDisenchant()
    end
    -- all = blues and epics too, everything that isn't in a saved set, pinned or kept. Greens go first, epics last.
    -- That asks for a second click, with what it would add; each piece still needs its own click to be disenchanted.
    local function AddMany(all)
        local add, count = {}, { 0, 0, 0, 0 }
        EachItem(function(_, _, g, link, itemID, _, quality, _, icon)
            if (all or quality == 2) and CysBagsDB.overrides[itemID] ~= "PINNED" and not Index(g) then
                add[#add + 1] = { guid = g, link = link, itemID = itemID, icon = icon, q = quality, i = #add }
                count[quality] = count[quality] + 1
            end
        end)
        if #add == 0 then allAt = 0; Status(all and "No more gear to add." or "No more greens to add.") return end
        if count[3] + count[4] > 0 and GetTime() - allAt > 5 then
            allAt = GetTime()
            local what = {}
            for q, word in ipairs({ false, "green", "blue", "epic" }) do
                if word and count[q] > 0 then what[#what + 1] = count[q] .. " " .. word end
            end
            Status("|cFFFFBF26Click again: " .. table.concat(what, ", ") .. (next(setLookup) and "" or ". No sets saved!") .. "|r")
            if not next(setLookup) then print(GOLD .. "you have no equipment sets saved, so nothing is held back as set gear. Right-click a piece in your bags to keep it.") end
            return
        end
        allAt = 0
        table.sort(add, function(a, b) if a.q ~= b.q then return a.q < b.q end return a.i < b.i end)
        for _, e in ipairs(add) do e.q, e.i = nil, nil; list[#list + 1] = e end
        CysBags:UpdateDisenchant()
        local better, n = win and win.sellers or 0, #add
        local word = all and (n == 1 and " item" or " items") or (n == 1 and " green" or " greens")
        Status(n .. word .. " added." .. (better > 0 and (" " .. COIN .. " = better sold (" .. better .. ").") or " Look the list over."))
    end

    local btn = CreateFrame("Button", "CysBagsDisenchantButton", header)
    btn:SetSize(18, 18)
    btn.icon = btn:CreateTexture(nil, "ARTWORK")
    btn.icon:SetAllPoints()
    btn.icon:SetTexture("Interface\\Icons\\INV_Enchant_Disenchant")
    btn.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    btn.edges = CreateBorder(btn, 1, C.accent, "OVERLAY")
    btn:RegisterForClicks("LeftButtonUp")
    btn:SetPoint("RIGHT", CysBags.sortBtn, "LEFT", -8, 0)
    local function PaintButton()
        ShowBorder(btn.edges, deMode)
        btn.icon:SetVertexColor(deMode and 1 or 0.8, deMode and 0.75 or 0.8, deMode and 1 or 0.8)
    end
    PaintButton()

    ---------------------------------------------------------------- the glow on the bag items
    local overlays, used = {}, 0
    local function Overlay()
        used = used + 1
        local o = overlays[used]
        if o then return o end
        o = CreateFrame("Button", nil, frame)
        o:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        o.fill = SolidTexture(o, "ARTWORK", { 0.6, 0.3, 1, 0.14 })
        o.fill:SetAllPoints()
        o.edges = CreateBorder(o, 1, PURPLE, "OVERLAY")
        o.on = SolidTexture(o, "ARTWORK", { 0.6, 0.3, 1, 0.45 }, 1)
        o.on:SetAllPoints()
        o.num = CreateText(o, 14, { 1, 1, 1 }, "CENTER")
        o.num:SetPoint("CENTER", 0, 0)
        o.coin = o:CreateTexture(nil, "OVERLAY") -- worth more sold
        o.coin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
        o.coin:SetSize(12, 12)
        o.coin:SetPoint("TOPRIGHT", -2, -2)
        o:SetScript("OnClick", function(self, mouse)
            if mouse == "RightButton" then
                Ignore(self.itemID, self.link)
            else
                Toggle(self.bag, self.slot)
            end
        end)
        o:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetBagItem, GameTooltip, self.bag, self.slot)
            ValueLines(GameTooltip, self.bag, self.slot)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(self.listed and "Left-click: take it off the disenchant list" or "Left-click: put it on the disenchant list", 0.75, 0.45, 1)
            GameTooltip:AddLine("Right-click: ignore this item (never disenchant it)", 0.8, 0.8, 0.8)
            GameTooltip:Show()
        end)
        o:SetScript("OnLeave", function() GameTooltip:Hide() end)
        overlays[used] = o
        return o
    end
    local function BuildOverlays()
        used = 0
        if deMode and frame and frame:IsShown() then
            EachItem(function(bag, slot, g, link, itemID)
                local item = buttons[bag] and buttons[bag][slot]
                if item and item:IsVisible() then
                    local o = Overlay()
                    o.bag, o.slot, o.link, o.itemID = bag, slot, link, itemID
                    o:SetParent(item)
                    o:SetFrameLevel(item:GetFrameLevel() + 10)
                    o:ClearAllPoints()
                    o:SetAllPoints(item)
                    o.listed = Index(g)
                    o.on:SetShown(o.listed and true or false)
                    o.num:SetText(o.listed or "")
                    o.coin:SetShown(select(5, Value(link, itemID, (select(7, GetSlotItem(bag, slot))))))
                    o:Show()
                end
            end)
        end
        for i = used + 1, #overlays do overlays[i]:Hide() end
    end

    ---------------------------------------------------------------- the window
    local function PlaceWindow()
        if not win or InCombatLockdown() then return end
        local l, t, r = frame:GetLeft(), frame:GetTop(), frame:GetRight()
        if not (l and t and r) then return end
        win.atL, win.atT = l, t
        local k = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
        win:ClearAllPoints()
        if l * k < WIDTH + 10 then win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", r * k + 4, t * k)
        else win:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", l * k - 4, t * k) end
    end

    local function BuildWindow()
        win = CreateFrame("Frame", "CysDisenchantFrame", UIParent)
        win:Hide()
        win:SetSize(WIDTH, 118 + ROWS * ROW_H + 90)
        win:SetFrameStrata(frame:GetFrameStrata())
        win:SetFrameLevel(frame:GetFrameLevel() + 30)
        win:EnableMouse(true)
        win:SetClampedToScreen(true)
        SolidTexture(win, "BACKGROUND", C.bg):SetAllPoints()
        CreateBorder(win, 1, C.border, "BORDER")
        local title = CreateText(win, 14, C.accent)
        title:SetPoint("TOPLEFT", 12, -10)
        title:SetText("Disenchant")
        win.count = CreateText(win, 11, C.dim)
        win.count:SetPoint("LEFT", title, "RIGHT", 8, 0)
        local close = CreateFrame("Button", nil, win)
        close:SetSize(20, 20)
        close:SetPoint("TOPRIGHT", -6, -6)
        close.text = W.CloseGlyph(close, { 1, 1, 1 })
        close:SetScript("OnClick", function() CysBags:SetDisenchantMode(false) end)

        -- the only secure button here: casts Disenchant on the first piece of the list
        local go = CreateFrame("Button", "CysDisenchantNext", win, "SecureActionButtonTemplate")
        go:SetPoint("TOPLEFT", 10, -36)
        go:SetPoint("TOPRIGHT", -10, -36)
        go:SetHeight(44)
        go:RegisterForClicks("AnyUp")
        go:SetAttribute("useOnKeyDown", false) -- Forever acts on the press by default, and an AnyUp button never sees one
        go:SetAttribute("type", "macro")
        go:SetAttribute("macrotext", "")
        go.bg = SolidTexture(go, "BACKGROUND", { 0.30, 0.16, 0.46, 1 })
        go.bg:SetAllPoints()
        go.edges = CreateBorder(go, 1, PURPLE, "BORDER")
        go.icon = go:CreateTexture(nil, "ARTWORK")
        go.icon:SetSize(32, 32)
        go.icon:SetPoint("LEFT", 6, 0)
        go.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        go.label = CreateText(go, 11, { 0.86, 0.74, 1 })
        go.label:SetPoint("TOPLEFT", 46, -7)
        go.value = CreateText(go, 11, { 0.86, 0.74, 1 }, "RIGHT")
        go.value:SetPoint("TOPRIGHT", -8, -7)
        go.item = CreateText(go, 13, { 1, 1, 1 })
        go.item:SetPoint("BOTTOMLEFT", 46, 7)
        go.item:SetPoint("RIGHT", -6, 0)
        go.item:SetWordWrap(false)
        go:SetScript("PreClick", function(self, mouse)
            if InCombatLockdown() then return end
            self:SetAttribute("macrotext", "")
            if mouse ~= "LeftButton" then return end
            local now = GetTime()
            if casting or (UnitCastingInfo and UnitCastingInfo("player")) or (lastTry and now - lastTry.t < 0.5) then return end
            Prune()
            if waiting and now - waiting.t < 4 then Status("Loot the last one first.") return end
            local e = list[1]
            if not e then PaintWindow() return end
            if e.at[4] then Status("That item is busy, try again.") return end -- locked: being moved or looted
            lastTry = { guid = e.guid, t = now }
            Status()
            self:SetAttribute("macrotext", "/cast " .. (DEName() or "Disenchant") .. "\n/use " .. e.at[1] .. " " .. e.at[2])
        end)
        go:SetScript("PostClick", function(self) if not InCombatLockdown() then self:SetAttribute("macrotext", "") end end)
        go:SetScript("OnEnter", function(self)
            self.bg:SetColorTexture(0.38, 0.21, 0.57, 1)
            local e = list[1]
            if not e then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            pcall(GameTooltip.SetBagItem, GameTooltip, e.at[1], e.at[2])
            ValueLines(GameTooltip, e.at[1], e.at[2])
            GameTooltip:Show()
        end)
        go:SetScript("OnLeave", function(self) self.bg:SetColorTexture(0.30, 0.16, 0.46, 1); GameTooltip:Hide() end)
        win.go = go

        win.status = CreateText(win, 11, C.dim)
        win.status:SetPoint("TOPLEFT", 12, -86)
        win.status:SetPoint("RIGHT", -10, 0)
        win.status:SetWordWrap(false)

        win.rows = {}
        for i = 1, ROWS do
            local r = CreateFrame("Button", nil, win)
            r:RegisterForClicks("RightButtonUp")
            r:SetScript("OnClick", function(s)
                local e = s.entry
                if e and not e.ignored and e.guid ~= casting then GameTooltip:Hide(); Ignore(e.itemID, e.link) end
            end)
            r:SetPoint("TOPLEFT", 10, -104 - (i - 1) * ROW_H)
            r:SetPoint("TOPRIGHT", -10, -104 - (i - 1) * ROW_H)
            r:SetHeight(ROW_H)
            r.hl = SolidTexture(r, "BACKGROUND", { 1, 1, 1, 0.05 })
            r.hl:SetAllPoints(); r.hl:Hide()
            r.num = CreateText(r, 10, C.dim, "RIGHT")
            r.num:SetPoint("LEFT", 0, 0)
            r.num:SetWidth(16)
            r.icon = r:CreateTexture(nil, "ARTWORK")
            r.icon:SetSize(16, 16)
            r.icon:SetPoint("LEFT", 21, 0)
            r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            r.name = CreateText(r, 12, C.text)
            r.name:SetPoint("LEFT", 42, 0)
            r.name:SetPoint("RIGHT", -82, 0)
            r.value = CreateText(r, 11, C.dim, "RIGHT")
            r.value:SetPoint("RIGHT", -20, 0)
            r.name:SetWordWrap(false)
            local x = CreateFrame("Button", nil, r)
            x:SetSize(16, 16)
            x:SetPoint("RIGHT", 0, 0)
            W.CloseGlyph(x, C.dim, true)
            x:SetScript("OnClick", function()
                if r.entry and r.entry.ignored then
                    keep[r.entry.itemID] = nil
                    CysBags:UpdateDisenchant()
                    Status("It can go on the list again.")
                elseif r.entry and r.entry.guid ~= casting then
                    local at = Index(r.entry.guid)
                    if at then table.remove(list, at) end
                    CysBags:UpdateDisenchant()
                end
            end)
            r:SetScript("OnEnter", function(s)
                if not s.entry then return end
                s.hl:Show()
                GameTooltip:SetOwner(s, "ANCHOR_LEFT")
                if s.entry.ignored then
                    pcall(GameTooltip.SetItemByID, GameTooltip, s.entry.itemID)
                    GameTooltip:AddLine("Ignored. The x makes it available again.", 0.8, 0.8, 0.8)
                    GameTooltip:Show()
                    return
                end
                pcall(GameTooltip.SetBagItem, GameTooltip, s.entry.at[1], s.entry.at[2])
                ValueLines(GameTooltip, s.entry.at[1], s.entry.at[2])
                GameTooltip:AddLine("Right-click: ignore this item from now on", 0.8, 0.8, 0.8)
                GameTooltip:Show()
            end)
            r:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
            win.rows[i] = r
        end
        win.more = CreateText(win, 10, C.dim, "CENTER")
        win.more:SetPoint("TOP", 0, -106 - ROWS * ROW_H)
        win.empty = CreateText(win, 12, C.dim)
        win.empty:SetPoint("TOPLEFT", 12, -110)
        win.empty:SetWidth(WIDTH - 24)
        win:EnableMouseWheel(true)
        win:SetScript("OnMouseWheel", function(_, d) scroll = scroll - d; PaintWindow() end)

        -- this session: hover for the materials
        local tl = CreateFrame("Frame", nil, win)
        tl:SetPoint("BOTTOMLEFT", 10, 66)
        tl:SetPoint("BOTTOMRIGHT", -10, 66)
        tl:SetHeight(18)
        tl:EnableMouse(true)
        tl.text = CreateText(tl, 11, C.text)
        tl.text:SetPoint("LEFT", 2, 0)
        tl.text:SetPoint("RIGHT", -2, 0)
        tl.text:SetWordWrap(false)
        tl:SetScript("OnEnter", function(self)
            if tally.n == 0 then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText("Disenchanted this session", 1, 1, 1)
            local ids = {}
            for id in pairs(tally.mats) do ids[#ids + 1] = id end
            sort(ids)
            for _, id in ipairs(ids) do
                local p = Worth.Auction(nil, id)
                GameTooltip:AddDoubleLine(tally.mats[id] .. "x " .. MatName(id), p and Worth.Short(p * Worth.CUT * tally.mats[id]) or "no price", 1, 1, 1, 0.7, 0.7, 0.7)
            end
            if #ids == 0 then GameTooltip:AddLine("No materials looted yet.", 0.8, 0.8, 0.8) end
            GameTooltip:AddLine("Counts until you log out or reload.", 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        tl:SetScript("OnLeave", function() GameTooltip:Hide() end)
        win.tally = tl

        win.ign = W.Button(win, WIDTH - 20, 22, "")
        win.ign:SetPoint("BOTTOM", 0, 40)
        win.ign:SetScript("OnClick", function()
            ignoredView, scroll = not ignoredView, 0
            Status()
            PaintWindow()
        end)
        local add = W.Button(win, 80, 24, "Add greens")
        add:SetPoint("BOTTOMLEFT", 10, 10)
        add:SetScript("OnClick", function() ignoredView = false; AddMany(false); PaintWindow() end)
        local every = W.Button(win, 80, 24, "Add all gear")
        every:SetPoint("BOTTOM", 0, 10)
        every:SetScript("OnClick", function() ignoredView = false; AddMany(true); PaintWindow() end)
        every:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Add all gear", 1, 1, 1)
            GameTooltip:AddLine("Greens, blues and epics that aren't in a saved equipment set, pinned or ignored. With blues or epics it asks for a second click.", 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        every:HookScript("OnLeave", function() GameTooltip:Hide() end)
        local clear = W.Button(win, 80, 24, "Clear list")
        clear:SetPoint("BOTTOMRIGHT", -10, 10)
        clear:SetScript("OnClick", function()
            ignoredView = false
            for i = #list, 1, -1 do if list[i].guid ~= casting then table.remove(list, i) end end
            Status()
            CysBags:UpdateDisenchant()
        end)
        -- follow the bag window when it is dragged or changes size
        -- (every frame, so it moves as one with them; it only does something while they move)
        win:SetScript("OnUpdate", function()
            if frame:GetLeft() ~= win.atL or frame:GetTop() ~= win.atT then PlaceWindow() end
        end)
    end

    function PaintWindow()
        if not (win and win:IsShown()) then return end
        local ignored = Ignored()
        if #ignored == 0 then ignoredView = false end
        local shown = ignoredView and ignored or list
        local n = #shown
        win.ign:SetLabel(ignoredView and "Back to the list" or ("Ignored items (" .. #ignored .. ")"))
        win.ign:SetActive(#ignored > 0)
        win.empty:SetText("Click the glowing gear in your bags to put it on this list. Right-click a piece to ignore that item for good.")
        scroll = max(0, min(scroll, n - ROWS))
        -- what everything on the list is worth, and which pieces are better sold
        local sum, sellers = 0, 0
        for _, it in ipairs(list) do
            it.de, it.sold, it.better = nil, nil, nil
            if it.at then
                local _, de, sold, _, better = Value(it.link, it.itemID, (select(7, GetSlotItem(it.at[1], it.at[2]))))
                it.de, it.sold, it.better = de, sold, better
                sum = sum + (de or 0)
                if better then sellers = sellers + 1 end
            end
        end
        win.sellers = sellers
        win.count:SetText(#list > 0 and (#list .. " on the list" .. (sum > 0 and (", about " .. Worth.Short(sum)) or "")) or "")
        local tv, all = TallyValue()
        win.tally.text:SetText(tally.n > 0 and ("This session: " .. tally.n .. (tally.n == 1 and " item" or " items")
            .. (tv > 0 and (", " .. (all and "" or "at least ") .. Worth.Short(tv)) or "")) or "")
        local e = list[1]
        win.go.value:SetText(e and e.de and ((e.better and COIN .. " " or "") .. "about " .. Worth.Short(e.de)) or "")
        win.go.icon:SetTexture(e and e.icon or "Interface\\Icons\\INV_Enchant_Disenchant")
        win.go.icon:SetDesaturated(not e)
        win.go.label:SetText(e and (casting and "Disenchanting..." or "Disenchant next") or "Disenchant next")
        win.go.item:SetText(e and e.link:gsub("[%[%]]", "") or "|cFF8A8A8AThe list is empty|r")
        win.go:SetAlpha(e and 1 or 0.5)
        win.empty:SetShown(n == 0)
        for i, r in ipairs(win.rows) do
            local it = shown[i + scroll]
            r.entry = it
            r:SetShown(it ~= nil)
            if it then
                r.num:SetText(i + scroll)
                r.icon:SetTexture(it.icon)
                r.name:SetText((it.link:gsub("[%[%]]", "")) .. (it.fails and "  |cFFF25A4Dfailed|r" or ""))
                r.value:SetText((it.better and COIN .. " " or "") .. (it.de and Worth.Short(it.de) or ""))
            end
        end
        if ignoredView then -- names the game still has to look up
            for _, it in ipairs(ignored) do
                if it.loading and (win.tries or 0) < 10 then
                    win.tries = (win.tries or 0) + 1
                    C_Timer.After(0.5, function() PaintWindow() end)
                    break
                end
            end
        end
        local below = n - ROWS - scroll
        win.more:SetText((below > 0 and (below .. " more - scroll")) or (scroll > 0 and "scroll up for more") or "")
    end

    function CysBags:UpdateDisenchant()
        local known = Knows()
        if not InCombatLockdown() then
            btn:SetShown(known)
            if CysBags.one then CysBags:PlaceHeader() end -- the search box makes room for it
        end
        if not known then deMode = false end
        PaintButton()
        if deMode then Prune() end
        BuildOverlays()
        PaintWindow()
    end
    function CysBags:SetDisenchantMode(on)
        if on and InCombatLockdown() then print(GOLD .. "disenchanting works after the fight.") return end
        deMode, armed, ignoredView, scroll = on and true or false, nil, false, 0
        if deMode then
            if not win then BuildWindow() end
            PlaceWindow()
            Status()
            win:Show()
        elseif win and not InCombatLockdown() then
            win:Hide()
        end
        self:UpdateDisenchant()
    end

    btn:SetScript("OnClick", function() CysBags:SetDisenchantMode(not deMode) end)
    btn:SetScript("OnEnter", function(self)
        self.icon:SetVertexColor(1, 1, 1)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Disenchant list", 1, 1, 1)
        GameTooltip:AddLine("Click to open or close it. Gear that can be disenchanted glows (not what is in an equipment set or ignored).", 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine("Click the pieces you want gone, then use the button in the window: one click, one item.", 0.8, 0.8, 0.8, true)
        local n = 0
        for _ in pairs(keep) do n = n + 1 end
        if n > 0 then GameTooltip:AddLine("Ignored items: " .. n .. ". The window lists them; /cbags dekeep clear empties the list.", 0.6, 0.6, 0.6, true) end
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() PaintButton(); GameTooltip:Hide() end)

    -- after every bag redraw the glow and the list follow; closing the bags closes the window (the list is kept)
    hooksecurefunc(CysBags, "Refresh", function() if deMode then CysBags:UpdateDisenchant() end end)
    if frame then
        frame:HookScript("OnHide", function() if deMode then CysBags:SetDisenchantMode(false) end end)
    end

    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "SPELLS_CHANGED", "UI_ERROR_MESSAGE", "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED" }) do
        ev:RegisterEvent(e)
    end
    for _, e in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_STOP" }) do
        pcall(ev.RegisterUnitEvent, ev, e, "player")
    end
    ev:SetScript("OnEvent", function(_, event, _, message)
        if event == "PLAYER_REGEN_DISABLED" then
            -- the last moment the window with the secure button can be hidden
            casting, lastTry = nil, nil
            if deMode then CysBags:SetDisenchantMode(false) end
        elseif event == "UNIT_SPELLCAST_START" then
            if lastTry then
                casting, lastTry = lastTry.guid, nil
                Settle()
                if not countUntil then have = CountMats() end
                PaintWindow()
            end
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
            if casting then
                waiting = { guid = casting, t = GetTime() }
                casting = nil
                tally.n = tally.n + 1
                countUntil = GetTime() + 20
                PaintWindow()
            end
        elseif event == "BAG_UPDATE_DELAYED" then
            if countUntil then Settle(); PaintWindow() end
        elseif event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_STOP" then
            if casting then casting = nil; PaintWindow() end -- still first on the list
        elseif event == "UI_ERROR_MESSAGE" or event == "UNIT_SPELLCAST_FAILED" then
            -- it never started (skill too low, can't be disenchanted, moving...): to the end of the list, marked
            if lastTry and GetTime() - lastTry.t < 1.5 then
                local i = Index(lastTry.guid)
                lastTry = nil
                if i then
                    local e = table.remove(list, i)
                    e.fails = (e.fails or 0) + 1
                    list[#list + 1] = e
                end
                CysBags:UpdateDisenchant()
                message = event == "UI_ERROR_MESSAGE" and CysUICompat.Plain(message)
                Status("|cFFF25A4D" .. (type(message) == "string" and message or "That didn't work.") .. "|r")
            end
        else
            CysBags:UpdateDisenchant()
        end
    end)
    CysBags.disenchantTally = tally
    CysBags.ClearDisenchantKeep = function() wipe(keep) end
    CysBags:UpdateDisenchant()
end)()

--------------------------------------------------------------------------------
-- Nearly full bags (two free slots or fewer, reagent bag and keyring not counted):
--   * partial stacks of the same item go together by themselves, but only when that frees a slot (switch bagMerge)
--   * the slot worth the least gets an orange edge and its price (switch bagDropMark). Only a mark: nothing is destroyed.
--------------------------------------------------------------------------------
;(function()
    if not frame then return end
    local FULL = 2
    local Worth = CysUI.Worth
    local TOOLS = { [7005] = true, [2901] = true, [5956] = true, [6219] = true, [10498] = true, [9149] = true, -- knife, pick, hammer, spanners, stone
        [6218] = true, [6339] = true, [11130] = true, [11145] = true, [16207] = true, [4471] = true, [5060] = true, [6948] = true } -- rods, flint, thieves' tools, hearthstone
    local ORANGE = { 1, 0.55, 0.1, 1 }

    local function Free()
        local free, total = 0, 0
        for bag = FIRST_BAG, LAST_NORMAL_BAG do
            if GetBagFamily(bag) == 0 then
                total = total + GetNumSlots(bag)
                free = free + ((GetNumFreeSlots(bag)) or 0)
            end
        end
        return free, total
    end
    local function NearlyFull()
        local free, total = Free()
        return total > 0 and free <= FULL, free
    end

    ---------------------------------------------------------------- stacks together
    local npcOpen, splitAt, before, queued = nil, nil, nil, false
    local refused = {} -- items the game would not put together: left alone until the next login or /reload

    -- how many slots merging would free, and the items it does nothing for
    local function Gain()
        local by, gain, leave = {}, 0, {}
        for bag = FIRST_BAG, LAST_NORMAL_BAG do
            if GetBagFamily(bag) == 0 then
                for slot = 1, GetNumSlots(bag) do
                    local _, count, locked, _, link, id = GetSlotItem(bag, slot)
                    if locked then return 0, leave, true end
                    if link and id then
                        local t = by[id]
                        if not t then
                            local most = select(8, GetItemInfo(link))
                            t = { stacks = 0, n = 0, most = type(most) == "number" and most or 1 }
                            by[id] = t
                        end
                        t.stacks, t.n = t.stacks + 1, t.n + (count or 1)
                    end
                end
            end
        end
        for id, t in pairs(by) do
            local spare = t.most > 1 and t.stacks - ceil(t.n / t.most) or 0
            if spare > 0 and not refused[id] then gain = gain + spare else leave[id] = true end
        end
        return gain, leave
    end

    local function Busy()
        return InCombatLockdown() or CursorHasItem() or npcOpen or sorter.running
            or (TradeFrame and TradeFrame:IsShown()) or (splitBox and splitBox:IsShown())
            or (UnitCastingInfo and UnitCastingInfo("player")) or (UnitChannelInfo and UnitChannelInfo("player"))
            or (splitAt and GetTime() - splitAt < 120) -- you just split a stack: that was on purpose
    end

    function CysBags:CheckFull()
        if not Opt("bagMerge") or Busy() then return end
        if not NearlyFull() then return end
        local gain, leave = Gain()
        if gain == 0 then return end
        before = Free()
        sorter:Begin()
        sorter.quiet, sorter.leave = true, leave
        sorter:Show()
    end
    function CysBags:MergeDone()
        C_Timer.After(0.5, function()
            if sorter.running then return end -- you pressed Sort meanwhile
            local _, leave, locked = Gain()
            if not locked and not InCombatLockdown() then
                -- anything still in needless stacks was refused by the game: don't try it again and again
                for bag = FIRST_BAG, LAST_NORMAL_BAG do
                    for slot = 1, GetNumSlots(bag) do
                        local _, _, _, _, _, id = GetSlotItem(bag, slot)
                        if id and not leave[id] then refused[id] = true end
                    end
                end
            end
            local freed = before and Free() - before or 0
            before = nil
            if freed > 0 then
                print("|cFFFFD100Cys's Bags|r: nearly full, so stacks were put together: " .. freed .. (freed == 1 and " slot" or " slots") .. " freed.")
            end
        end)
    end

    ---------------------------------------------------------------- the cheapest slot
    local marked
    local function Unmark()
        if not marked then return end
        marked.cysDropText = nil
        marked.cysDrop:Hide()
        marked = nil
    end
    local function Mark(btn, value, how)
        local d = btn.cysDrop
        if not d then
            d = CreateFrame("Frame", nil, btn) -- above the item level and the other corner texts
            d:SetAllPoints()
            CreateBorder(d, 2, ORANGE, "BORDER")
            local back = SolidTexture(d, "BACKGROUND", { 0, 0, 0, 0.8 })
            back:SetPoint("TOPLEFT", 2, -2); back:SetPoint("TOPRIGHT", -2, -2); back:SetHeight(12)
            d.text = CreateText(d, 10, { 1, 0.75, 0.3 }, "CENTER")
            d.text:SetPoint("TOP", 0, -2)
            btn.cysDrop = d
        end
        d.text:SetText(Worth.Short(value))
        d:Show()
        btn.cysDropText = "Bags nearly full: this slot is worth the least, " .. Worth.Short(value)
            .. (how == "auction" and " at the Auction House." or " at a vendor.")
            .. (Opt("bagPin") and " Alt-click to pin it and it won't be marked." or "")
        marked = btn
    end

    -- the entry worth the least that is fine to lose
    function CysBags:CheapestSlot()
        local best, low, lowHow
        local keep, pins = CysBagsDB.deKeep or {}, CysBagsDB.overrides or {}
        for bag = FIRST_BAG, LAST_NORMAL_BAG do
            if GetBagFamily(bag) == 0 then
                for slot = 1, GetNumSlots(bag) do
                    local e = slotEntries[bag] and slotEntries[bag][slot]
                    if e and not e.isQuest and not e.locked and (e.quality or 9) <= 2 and not setLookup[e.itemID] and not e.highlight
                        and not keep[e.itemID] and pins[e.itemID] ~= "PINNED" and not TOOLS[e.itemID] then
                        local _, _, _, _, _, class, sub = GetItemInfoInstant(e.itemID)
                        -- never bags, reagents, ammo, quivers, quest items, keys or fishing poles
                        if class ~= 1 and class ~= 5 and class ~= 6 and class ~= 11 and class ~= 12 and class ~= 13 and not (class == 2 and sub == 20) then
                            local one, how = Worth.Sold(e.link, e.itemID, (select(7, GetSlotItem(bag, slot))))
                            local all = one and one * (e.count or 1)
                            if all and (not low or all < low) then best, low, lowHow = e, all, how end
                        end
                    end
                end
            end
        end
        return best, low, lowHow
    end
    function CysBags:UpdateDropMark()
        Unmark()
        if not Opt("bagDropMark") or not frame:IsShown() or self.sorting or not NearlyFull() then return end
        local e, value, how = self:CheapestSlot()
        local btn = e and buttons[e.bag] and buttons[e.bag][e.slot]
        if btn and btn.cysEntry == e then Mark(btn, value, how) end
    end
    hooksecurefunc(CysBags, "Refresh", function() CysBags:UpdateDropMark() end)

    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD",
        "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" }) do
        pcall(ev.RegisterEvent, ev, e)
    end
    ev:SetScript("OnEvent", function(_, event, kind)
        if event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then npcOpen = kind or true return end
        if event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
            if kind == nil or npcOpen == kind then npcOpen = nil end
        elseif event == "PLAYER_ENTERING_WORLD" then npcOpen = nil end
        if queued then return end
        queued = true
        C_Timer.After(1, function() queued = false; CysBags:CheckFull() end)
    end)
    if C_Container and C_Container.SplitContainerItem then
        hooksecurefunc(C_Container, "SplitContainerItem", function() splitAt = GetTime() end)
    end
end)()

--------------------------------------------------------------------------------
-- Slash command
--------------------------------------------------------------------------------
SLASH_CYSBAGS1 = "/cysbags"
SLASH_CYSBAGS2 = "/cbags"
SlashCmdList["CYSBAGS"] = function(msg)
    msg = lower(strtrim(msg or ""))
    if msg == "reset" then
        CysBagsDB.pos = nil
        CysBags:RestorePosition()
        print("|cFFFFD100Cys's Bags|r: position reset.")
    elseif msg == "sort" then
        CysBags:ToggleSort()
    elseif msg == "changelog" or msg == "whatsnew" then
        if CysChangelog then CysChangelog:Show("Cys's UI") end
    elseif msg == "dekeep clear" then
        if CysBags.ClearDisenchantKeep then CysBags.ClearDisenchantKeep() end
        if CysBags.UpdateDisenchant then CysBags:UpdateDisenchant() end
        print("|cFFFFD100Cys's Bags|r: no items are ignored for disenchanting anymore.")
    elseif msg == "resetcats" then
        CysBagsDB.overrides = {}
        CysBags.dirty = true
        print("|cFFFFD100Cys's Bags|r: all manual category moves cleared.")
    elseif msg == "bags" then
        -- diagnostic: which inventory slot / texture the client reports for each equipped bag
        for i = 1, 4 do
            local invID = GetBagInventorySlot(i)
            print(format("|cFFFFD100Cys's Bags|r bag %d: invSlot=%s texture=%s containerSlots=%d",
                i, tostring(invID), tostring(GetInventoryItemTexture("player", invID)), GetNumSlots(i) or 0))
        end
    else
        CysBags:Toggle()
    end
end
end,
})
