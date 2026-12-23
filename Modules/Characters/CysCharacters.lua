--------------------------------------------------------------------------------
-- Cys's UI - Your Characters
--
-- A small window, opened from its own minimap button (or /cuichars), with what Cys's UI knows about every
-- character on your account. Five views, picked with the tabs under the title:
--   Rested XP   how rested each character is now and when it will be full
--   Gold        the gold on each character, the richest first, with the total in the footer
--   Currencies  each character's own currencies (Classic cannot share them between characters)
--   Items       what every character wears and carries, with a search
--   Legacy      your unfinished Legacy challenges, closest to done first (CysLegacy.lua)
--
-- Rested XP: each character saves its own rested XP, level, whether it is resting and the time, when it
-- logs out and whenever these change. The others are worked out from that time: 5% of a level every
-- 8 hours while resting in an inn or city, a quarter of that elsewhere, up to 1.5 levels.
-- Gold and currencies: saved per character in CysUIDB.characters.data when they change.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local Chars = {}
CUI.Characters = Chars

local floor, min, max = math.floor, math.min, math.max
local LEVEL_CAP = 60
local RATE_RESTING = 0.05 / (8 * 3600) -- share of a level gained per second while resting
local RESTED_CAP = 1.5
local RESTING_ICON = "|TInterface\\CharacterFrame\\UI-StateIcon:12:12:0:0:64:64:0:32:0:27|t"
local GOLD_ICON = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
local SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
local COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"
local ICON = "Interface\\Icons\\INV_Misc_GroupNeedMore" -- a little party: all your characters
if GetFileIDFromPath and not GetFileIDFromPath(ICON) then ICON = "Interface\\Icons\\INV_Misc_GroupLooking" end
local ROWS, ROW_H, WIDTH = 14, 20, 400
local TOP = 70 -- first row: header 26 + tabs 22 + headings 22

local function DB()
    CysUIDB.characters = CysUIDB.characters or {}
    local db = CysUIDB.characters
    if db.minimap == nil then db.minimap = true end
    if db.showMax == nil then db.showMax = false end
    db.angle = db.angle or 215
    db.view = db.view or "rested"
    db.data = db.data or {}       -- [key] = { name, realm, class, level, money, cur = { [id] = amount }, time }
    db.curInfo = db.curInfo or {} -- [id] = { name, icon, quality }
    db.items = db.items or {}     -- [key] = { equip, bags, bank, bankTime } (see Items below)
    db.itemNames = db.itemNames or {} -- [itemID] = name, for searching items the game hasn't loaded yet
    if db.tooltip == nil then db.tooltip = true end
    return db
end

local function RestDB()
    CysUIDB.rested = CysUIDB.rested or {}
    CysUIDB.rested.chars = CysUIDB.rested.chars or {}
    return CysUIDB.rested
end

--------------------------------------------------------------------------------
-- Data
--------------------------------------------------------------------------------
local function Now() return (GetServerTime and GetServerTime()) or time() end

-- realm names without spaces or dashes, so "CAMWOW US2 Realm 5 PvE" and "CAMWOWUS2Realm5PvE" (the game gives
-- either, depending on when it is asked) are the same realm
local function NormRealm(realm)
    return ((realm or ""):gsub("[%s%-']", ""))
end

-- characters are keyed by name alone: the server reports its realm under more than one name, which
-- used to save the same character twice ("Cys" and "Cys-CAMWOW US2 Realm...")
local function MyKey()
    local realm = (GetRealmName and GetRealmName()) or ""
    if realm == "" then realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or "?" end
    return (UnitName("player") or "?"), realm
end

-- one entry per character name: older versions saved the same character under each realm spelling.
-- Keep the higher level, then the newer save.
local function Better(a, b)
    if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
    return (a.time or 0) >= (b.time or 0)
end

local function MergeStore(store)
    local merged = {}
    for _, c in pairs(store) do
        if c.name then
            -- very old saves put the realm into the name too ("Name-CAMWOW US2..."): fold those in as well
            c.name = c.name:match("^[^%-]+") or c.name
            local key = c.name
            if not merged[key] or Better(c, merged[key]) then merged[key] = c end
        end
    end
    wipe(store)
    for key, c in pairs(merged) do store[key] = c end
end

-- currencies on the character you are on: { [id] = amount }. Entries under a collapsed heading in the
-- game's currency list cannot be read, so their last saved amounts are kept.
local function ReadCurrencies(old)
    local ci = C_CurrencyInfo
    if not (ci and ci.GetCurrencyListSize and ci.GetCurrencyListInfo) then return old end
    local db = DB()
    local cur, collapsed = {}, false
    local ok, size = pcall(ci.GetCurrencyListSize)
    if not ok or type(size) ~= "number" then return old end
    for i = 1, size do
        local okI, info = pcall(ci.GetCurrencyListInfo, i)
        if okI and info then
            if info.isHeader then
                if info.isHeaderExpanded == false then collapsed = true end
            elseif info.currencyID and (info.quantity or 0) > 0 then
                cur[info.currencyID] = info.quantity
                db.curInfo[info.currencyID] = { name = info.name, icon = info.iconFileID, quality = info.quality }
            end
        end
    end
    if collapsed and old then
        for id, q in pairs(old) do if cur[id] == nil then cur[id] = q end end
    end
    return cur
end

function Chars.Save()
    local name = UnitName("player")
    if not name or name == UNKNOWNOBJECT then return end
    local key, realm = MyKey()
    local _, class = UnitClass("player")
    local level = UnitLevel("player") or 1
    local now = Now()
    local maxXP = UnitXPMax("player") or 0
    if maxXP > 0 then
        RestDB().chars[key] = {
            name = name, realm = realm, class = class, level = level,
            rest = GetXPExhaustion() or 0, max = maxXP,
            resting = IsResting() and true or false,
            time = now,
        }
    end
    local data = DB().data
    local old = data[key]
    data[key] = {
        name = name, realm = realm, class = class, level = level,
        money = GetMoney() or 0,
        cur = ReadCurrencies(old and old.cur),
        time = now,
    }
end

function Chars.Forget(key)
    RestDB().chars[key] = nil
    DB().data[key] = nil
    DB().items[key] = nil
end

--------------------------------------------------------------------------------
-- Items: what each character wears and holds in its bags and bank, so item tooltips can say which of
-- your characters already has an item, and the Items tab can show an alt's gear or search everyone.
--   items[key] = { equip = { [slot] = link }, bags = { [itemID] = count }, bank = { [itemID] = count },
--                  bankTime = when the bank was last read }
-- The bank can only be read while it is open, so it is saved each time you visit a banker.
--------------------------------------------------------------------------------
local CC = C_Container
local GetNumSlots = (CC and CC.GetContainerNumSlots) or GetContainerNumSlots
local LastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
local bankOpen = false

local function IDFromLink(link)
    return link and tonumber(link:match("item:(%d+)"))
end

local function ItemName(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local ok, name = pcall(get, id)
    return ok and name or nil
end

local function SlotItem(bag, slot)
    if CC and CC.GetContainerItemInfo then
        local info = CC.GetContainerItemInfo(bag, slot)
        if info then return info.itemID or IDFromLink(info.hyperlink), info.stackCount or 1 end
        return
    end
    if GetContainerItemInfo then
        local _, count, _, _, _, _, link, _, _, id = GetContainerItemInfo(bag, slot)
        if link then return id or IDFromLink(link), count or 1 end
    end
end

-- reads the given containers into { [itemID] = count }; also returns how many slots it could see
local function ReadContainers(bags)
    local out, slots = {}, 0
    local names = DB().itemNames
    for _, bag in ipairs(bags) do
        local ok, n = pcall(GetNumSlots, bag)
        n = ok and n or 0
        slots = slots + n
        for slot = 1, n do
            local okI, id, count = pcall(SlotItem, bag, slot)
            if okI and id then
                out[id] = (out[id] or 0) + count
                if not names[id] then names[id] = ItemName(id) end
            end
        end
    end
    return out, slots
end

local function PlayerBags()
    local t = {}
    for i = 0, LastBag do t[#t + 1] = i end
    return t
end

-- Classic's bank (-1 plus the bank bags) and the rebuilt retail-style bank tabs, whichever this game has.
-- Warband / account bank tabs are left out: they are shared, not this character's.
local function BankBags()
    local t, seen = {}, {}
    local function add(id)
        if type(id) == "number" and not seen[id] and not (id >= 0 and id <= LastBag) then
            seen[id] = true; t[#t + 1] = id
        end
    end
    add(BANK_CONTAINER or -1)
    for i = 1, NUM_BANKBAGSLOTS or 7 do add(LastBag + i) end
    local E = Enum and Enum.BagIndex
    if E then
        for k, v in pairs(E) do
            if type(k) == "string" and (k:find("^Bank") or k:find("^CharacterBankTab")) then add(v) end
        end
    end
    return t
end

function Chars.SaveItems(bank)
    local name = UnitName("player")
    if not name or name == UNKNOWNOBJECT then return end
    local key = MyKey()
    local all = DB().items
    local rec = all[key] or {}
    all[key] = rec
    rec.equip = {}
    for slot = 1, 19 do
        local link = GetInventoryItemLink("player", slot)
        if link then
            rec.equip[slot] = link
            local id = IDFromLink(link)
            if id and not DB().itemNames[id] then DB().itemNames[id] = ItemName(id) end
        end
    end
    rec.bags = ReadContainers(PlayerBags())
    if bank and bankOpen then
        local items, slots = ReadContainers(BankBags())
        if slots > 0 then rec.bank = items; rec.bankTime = Now() end
    end
    rec.time = Now()
end

-- { { key, c, bags, bank, worn } } for every character holding the item, the one you are on first
function Chars.Owners(id)
    local db = DB()
    local myKey = MyKey()
    local out = {}
    for key, rec in pairs(db.items) do
        local bags = rec.bags and rec.bags[id] or 0
        local bank = rec.bank and rec.bank[id] or 0
        local worn = 0
        for _, link in pairs(rec.equip or {}) do if IDFromLink(link) == id then worn = worn + 1 end end
        if bags + bank + worn > 0 then
            out[#out + 1] = { key = key, c = db.data[key] or RestDB().chars[key] or { name = key },
                              bags = bags, bank = bank, worn = worn, total = bags + bank + worn, me = key == myKey }
        end
    end
    table.sort(out, function(a, b)
        if a.me ~= b.me then return a.me end
        if a.total ~= b.total then return a.total > b.total end
        return (a.c.name or "") < (b.c.name or "")
    end)
    return out
end

-- rested XP now and seconds until it is full
local function Estimate(c, now)
    local maxXP = c.max or 0
    if maxXP <= 0 then return 0, 0 end
    local cap = maxXP * RESTED_CAP
    local rate = RATE_RESTING * (c.resting and 1 or 0.25) * maxXP
    local rest = min(cap, (c.rest or 0) + max(0, now - (c.time or now)) * rate)
    return rest, rest >= cap and 0 or (cap - rest) / rate
end

local function MeFirst(a, b)
    if a.me ~= b.me then return a.me end
    return nil
end

function Chars.List()
    local showMax = DB().showMax
    Chars.Save() -- the character you are on uses live numbers
    local myKey = MyKey()
    local now = Now()
    local list = {}
    for key, c in pairs(RestDB().chars) do
        if showMax or (c.level or 0) < LEVEL_CAP then
            local rest, left = Estimate(c, now)
            list[#list + 1] = { key = key, c = c, left = left, me = key == myKey,
                                pct = (c.max or 0) > 0 and rest / c.max * 100 or 0 }
        end
    end
    table.sort(list, function(a, b)
        local m = MeFirst(a, b); if m ~= nil then return m end -- the character you are on is always first
        if a.pct ~= b.pct then return a.pct > b.pct end
        return (a.c.name or "") < (b.c.name or "")
    end)
    return list
end

function Chars.GoldList()
    Chars.Save()
    local myKey = MyKey()
    local list, total, top = {}, 0, 0
    for key, c in pairs(DB().data) do
        local money = c.money or 0
        list[#list + 1] = { key = key, c = c, money = money, me = key == myKey }
        total = total + money
        top = max(top, money)
    end
    table.sort(list, function(a, b)
        local m = MeFirst(a, b); if m ~= nil then return m end
        if a.money ~= b.money then return a.money > b.money end
        return (a.c.name or "") < (b.c.name or "")
    end)
    return list, total, top
end

-- currencies belong to each character (Classic cannot share them), so one row per character that holds any
function Chars.CurrencyList()
    Chars.Save()
    local db = DB()
    local myKey = MyKey()
    local list = {}
    for key, c in pairs(db.data) do
        local items = {}
        for id, q in pairs(c.cur or {}) do
            items[#items + 1] = { id = id, info = db.curInfo[id] or {}, q = q }
        end
        if #items > 0 then
            table.sort(items, function(a, b) return (a.info.name or "") < (b.info.name or "") end)
            list[#list + 1] = { key = key, c = c, items = items, me = key == myKey }
        end
    end
    table.sort(list, function(a, b)
        local m = MeFirst(a, b); if m ~= nil then return m end
        return (a.c.name or "") < (b.c.name or "")
    end)
    return list
end

-- one row per character with saved items: how many pieces worn, items in bags and in the bank
function Chars.ItemsList()
    Chars.SaveItems(bankOpen)
    local db = DB()
    local myKey = MyKey()
    local list = {}
    for key, rec in pairs(db.items) do
        local worn, bags, bank = 0, 0, nil
        for _ in pairs(rec.equip or {}) do worn = worn + 1 end
        for _, n in pairs(rec.bags or {}) do bags = bags + n end
        if rec.bank then bank = 0; for _, n in pairs(rec.bank) do bank = bank + n end end
        list[#list + 1] = { key = key, c = db.data[key] or RestDB().chars[key] or { name = key }, rec = rec,
                            worn = worn, bags = bags, bank = bank, me = key == myKey }
    end
    table.sort(list, function(a, b)
        local m = MeFirst(a, b); if m ~= nil then return m end
        return (a.c.name or "") < (b.c.name or "")
    end)
    return list
end

-- every item any character holds whose name contains the text: { { id, name, owners, total } }
function Chars.SearchList(text)
    local db = DB()
    text = text:lower()
    local ids = {}
    for _, rec in pairs(db.items) do
        for id in pairs(rec.bags or {}) do ids[id] = true end
        for id in pairs(rec.bank or {}) do ids[id] = true end
        for _, link in pairs(rec.equip or {}) do local id = IDFromLink(link); if id then ids[id] = true end end
    end
    local list = {}
    for id in pairs(ids) do
        local name = db.itemNames[id] or ItemName(id)
        if name then
            db.itemNames[id] = name
            if name:lower():find(text, 1, true) then
                local owners = Chars.Owners(id)
                local total = 0
                for _, o in ipairs(owners) do total = total + o.total end
                list[#list + 1] = { id = id, name = name, owners = owners, total = total, search = true }
            end
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

local function Commas(n)
    if BreakUpLargeNumbers then
        local ok, s = pcall(BreakUpLargeNumbers, n)
        if ok and s then return s end
    end
    local s = tostring(n)
    local k
    repeat s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2") until k == 0
    return s
end

-- gold and silver from 1 gold up (copper is noise there), silver and copper below
function Chars.MoneyText(copper)
    copper = floor(copper or 0)
    local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
    if g > 0 then return format("%s%s %d%s", Commas(g), GOLD_ICON, s, SILVER_ICON) end
    if s > 0 then return format("%d%s %d%s", s, SILVER_ICON, c, COPPER_ICON) end
    return format("%d%s", c, COPPER_ICON)
end
local MoneyText = Chars.MoneyText

local function FormatLeft(sec)
    if sec <= 0 then return "|cFF40D040full|r" end
    local h = sec / 3600
    if h >= 48 then return format("full in %dd", floor(h / 24 + 0.5)) end
    if h >= 1 then return format("full in %dh", floor(h + 0.5)) end
    return format("full in %dm", max(1, floor(sec / 60 + 0.5)))
end

local function ClassColor(class)
    local cc = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if cc then return cc.r, cc.g, cc.b end
    return 1, 1, 1
end

local function ClassName(c, myRealm)
    local r, g, b = ClassColor(c.class)
    return format("|cFF%02X%02X%02X%s|r", floor(r * 255 + 0.5), floor(g * 255 + 0.5), floor(b * 255 + 0.5),
        c.name or "?")
end

local function NameText(c, myRealm, resting)
    return format("%s  |cFFBBBBBB%d|r%s", ClassName(c, myRealm), c.level or 0,
        (resting and c.resting) and ("  " .. RESTING_ICON) or "")
end

local function LastSeen(c)
    local ago = Now() - (c.time or Now())
    if ago >= 86400 then return format("%d days ago", floor(ago / 86400)) end
    return format("%d hours ago", floor(ago / 3600))
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------
local frame, rows, offset = nil, {}, 0
local current = {} -- the list the rows show

-- what each view puts in the column headings, footer and empty text
local VIEWS = {
    { key = "rested", label = "Rested XP", cols = { "CHARACTER", "RESTED", "FULL" },
      empty = "Nothing saved yet - log in on your characters once." },
    { key = "gold", label = "Gold", cols = { "CHARACTER", "SHARE", "GOLD" },
      empty = "Log in on each character once to save its gold." },
    { key = "currency", label = "Currencies", cols = { "CHARACTER", "", "CURRENCIES" },
      empty = "None of your saved characters holds a currency yet." },
    { key = "items", label = "Items", cols = { "CHARACTER", "", "WORN    BAGS    BANK" },
      empty = "Log in on each character once (and visit its bank) to save its items." },
    { key = "legacy", label = "Legacy", cols = { "CLOSEST TO DONE", "", "PROGRESS" },
      empty = "Nothing here. Pick another category below." },
}
local search = "" -- Items tab search text
local VIEW_BY_KEY = {}
for _, v in ipairs(VIEWS) do VIEW_BY_KEY[v.key] = v end

local function CurrencyIcon(info)
    if not info.icon then return "" end
    return format("|T%s:14:14:0:0:64:64:5:59:5:59|t ", tostring(info.icon))
end

local function CurrencyName(info)
    local r, g, b = 1, 1, 1
    local q = info.quality
    if q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] then
        local qc = ITEM_QUALITY_COLORS[q]; r, g, b = qc.r, qc.g, qc.b
    end
    return format("|cFF%02X%02X%02X%s|r", floor(r * 255 + 0.5), floor(g * 255 + 0.5), floor(b * 255 + 0.5),
        info.name or "?")
end

local function SetRowLayout(row, view)
    -- rested: name | bar | % | full in ;  gold: name | bar | gold ;  currency: name ............ total
    local items = view == "items"
    local legacy = view == "legacy"
    row.bar:SetShown(view ~= "currency" and not items)
    row.bar:SetPoint("LEFT", legacy and 224 or 162, 0)
    row.bar:SetWidth(legacy and 84 or 96)
    row.name:SetWidth(row.search and 200 or legacy and 210 or 150)
    row.left:SetWidth(row.search and 170 or 0)
    row.pct:SetShown(view == "rested")
    row.mark:SetShown(view == "rested")
    if view == "gold" or legacy then
        row.bar:SetStatusBarColor(T.brand[1], T.brand[2], T.brand[3], 0.85)
        row.bar:SetMinMaxValues(0, 1)
        row.left:SetTextColor(1, 1, 1)
    else
        row.bar:SetStatusBarColor(0.25, 0.55, 1, 0.9)
        row.bar:SetMinMaxValues(0, RESTED_CAP * 100)
        if view == "rested" then row.left:SetTextColor(0.45, 0.7, 1) else row.left:SetTextColor(1, 1, 1) end
    end
end

local function ItemIcon(id, size)
    local get = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    local ok, icon = pcall(get, id)
    if not ok or not icon then return "" end
    return format("|T%s:%d:%d:0:0:64:64:5:59:5:59|t ", tostring(icon), size or 14, size or 14)
end

local function QualityName(id, name)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local ok, _, _, q = pcall(get, id)
    local qc = ok and q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if not qc then return name end
    return format("|cFF%02X%02X%02X%s|r", floor(qc.r * 255 + 0.5), floor(qc.g * 255 + 0.5), floor(qc.b * 255 + 0.5), name)
end

local function OwnersText(owners)
    local parts = {}
    for _, o in ipairs(owners) do parts[#parts + 1] = format("%s %d", ClassName(o.c), o.total) end
    return table.concat(parts, "  ")
end

local function Paint()
    if not frame or not frame:IsShown() then return end
    local view = VIEW_BY_KEY[DB().view] and DB().view or "rested"
    local def = VIEW_BY_KEY[view]
    local total, top = 0, 0
    local searching = view == "items" and search ~= ""
    if view == "items" then
        current = searching and Chars.SearchList(search) or Chars.ItemsList()
    elseif view == "gold" then
        current, total, top = Chars.GoldList()
    elseif view == "currency" then
        current = Chars.CurrencyList()
    elseif view == "legacy" then
        current = CUI.Legacy.List(DB().legacyShow or "started")
        -- nothing started yet: show them all rather than an empty list
        if #current == 0 and not DB().legacyShow then DB().legacyShow = "all"; current = CUI.Legacy.List("all") end
    else
        current = Chars.List()
    end
    local _, myRealm = MyKey()
    offset = max(0, min(offset, #current - ROWS))
    for i = 1, ROWS do
        local row, e = rows[i], current[i + offset]
        if e then
            row.entry, row.view, row.search = e, view, e.search
            SetRowLayout(row, view)
            if e.search then
                row.name:SetText(ItemIcon(e.id) .. QualityName(e.id, e.name))
                row.left:SetText(OwnersText(e.owners))
            elseif view == "items" then
                row.name:SetText(NameText(e.c, myRealm))
                row.left:SetText(format("%d      %s      %s", e.worn, Commas(e.bags),
                    e.bank and Commas(e.bank) or "|cFF777777?|r"))
            elseif view == "gold" then
                row.name:SetText(NameText(e.c, myRealm))
                row.bar:SetValue(top > 0 and e.money / top or 0)
                row.left:SetText(MoneyText(e.money))
            elseif view == "legacy" then
                row.name:SetText((e.icon and format("|T%s:14:14:0:0:64:64:5:59:5:59|t ", tostring(e.icon)) or "")
                    .. (e.tier == 1 and e.name or ("|cFFA0A7B1" .. e.name .. "|r")))
                row.bar:SetShown(e.tier ~= 3)
                row.bar:SetValue(e.share or 0)
                row.left:SetText(e.tier == 3 and "|cFF777777not shown|r" or format("%s|cFF999999/%s|r", Commas(e.have), Commas(e.need)))
            elseif view == "currency" then
                row.name:SetText(NameText(e.c, myRealm))
                local parts = {}
                for _, it in ipairs(e.items) do parts[#parts + 1] = Commas(it.q) .. " " .. CurrencyIcon(it.info) end
                row.left:SetText(table.concat(parts, "  "))
            else
                row.name:SetText(NameText(e.c, myRealm, true))
                row.bar:SetValue(min(e.pct, RESTED_CAP * 100))
                row.pct:SetText(format("%d%%", floor(e.pct + 0.5)))
                row.left:SetText(FormatLeft(e.left))
            end
            row.mine:SetShown(e.me and true or false)
            row:Show()
        else
            row.entry = nil
            row:Hide()
        end
    end
    for i, h in ipairs(frame.heads) do h:SetText(def.cols[i]) end
    if searching then frame.heads[1]:SetText("ITEM"); frame.heads[3]:SetText("WHO HAS IT") end
    frame.searchBox:SetShown(view == "items")
    frame.hint:SetShown(view == "items" or view == "legacy")
    frame.legacyShow:SetShown(view == "legacy")
    if view == "legacy" then frame.legacyShow:Refresh() end
    frame.hint:SetText(view == "legacy" and CUI.Legacy.Track() or searching and "Shift-click an item to link it" or "Click a character to see their gear")
    frame.foot:SetShown(view ~= "items" and view ~= "legacy")
    for _, tab in ipairs(frame.tabs) do tab:SetActive(tab.key == view) end
    if view == "gold" then
        frame.foot:SetText(format("Total: %s  |cFF999999on %d character%s|r", MoneyText(total), #current,
            #current == 1 and "" or "s"))
    elseif view == "currency" then
        frame.foot:SetText("Hover a character to see its currencies by name.")
    else
        frame.foot:SetText(RESTING_ICON .. " logged out resting.   Shift + right-click a row to forget it.")
    end
    local shown = min(ROWS, #current)
    frame.empty:SetText(searching and "None of your characters has an item by that name." or def.empty)
    frame.empty:SetShown(#current == 0)
    frame:SetHeight(TOP + max(1, shown) * ROW_H + 30)
end
Chars.Refresh = Paint

local function TooltipCharacter(self, e)
    local c = e.c
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(c.name or "?", ClassColor(c.class))
    GameTooltip:AddDoubleLine("Level", tostring(c.level or "?"), 0.8, 0.8, 0.8, 1, 1, 1)
    if self.view == "gold" then
        GameTooltip:AddDoubleLine("Gold", MoneyText(e.money), 0.8, 0.8, 0.8, 1, 1, 1)
    else
        GameTooltip:AddDoubleLine("Rested", format("%d%% of a level", floor(e.pct + 0.5)), 0.8, 0.8, 0.8,
            0.45, 0.7, 1)
    end
    if not e.me then
        if self.view ~= "gold" then
            GameTooltip:AddDoubleLine("Logged out", c.resting and "resting (inn or city)" or "not resting",
                0.8, 0.8, 0.8, 1, 1, 1)
        end
        GameTooltip:AddDoubleLine("Last seen", LastSeen(c), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Shift + right-click to forget this character", 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

local function TooltipCurrency(self, e)
    local c = e.c
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(c.name or "?", ClassColor(c.class))
    for _, it in ipairs(e.items) do
        GameTooltip:AddDoubleLine(CurrencyIcon(it.info) .. CurrencyName(it.info), Commas(it.q), 1, 1, 1, 1, 1, 1)
    end
    if not e.me then
        GameTooltip:AddDoubleLine("Last seen", LastSeen(c), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Shift + right-click to forget this character", 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

local function TooltipItems(self, e)
    local c, rec = e.c, e.rec
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(c.name or "?", ClassColor(c.class))
    GameTooltip:AddDoubleLine("Pieces worn", tostring(e.worn), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Items in bags", Commas(e.bags), 0.8, 0.8, 0.8, 1, 1, 1)
    if e.bank then
        local ago = Now() - (rec.bankTime or Now())
        GameTooltip:AddDoubleLine("Items in the bank", Commas(e.bank), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine("Bank last opened", ago >= 86400 and format("%d days ago", floor(ago / 86400))
            or ago >= 3600 and format("%d hours ago", floor(ago / 3600)) or "just now", 0.8, 0.8, 0.8, 1, 1, 1)
    else
        GameTooltip:AddLine("Bank not seen yet: open it once on this character.", 1, 0.6, 0.25)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click to see what this character is wearing", 1, 1, 1)
    if not e.me then GameTooltip:AddLine("Shift + right-click to forget this character", 0.6, 0.6, 0.6) end
    GameTooltip:Show()
end

local function TooltipLegacy(self, e)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(e.name, T.accent[1], T.accent[2], T.accent[3])
    if e.text and e.text ~= "" then GameTooltip:AddLine(e.text, 1, 1, 1, true) end
    if type(e.points) == "number" then
        GameTooltip:AddLine(e.points .. (e.points == 1 and " Legacy point" or " Legacy points"), 0.6, 0.6, 0.6)
    end
    if #e.steps > 1 then
        GameTooltip:AddLine(" ")
        -- what is left first; a long list stops at 20
        local n = 0
        for pass = 1, 2 do
            for _, s in ipairs(e.steps) do
                if s.done == (pass == 2) then
                    n = n + 1
                    if n <= 20 then
                        local c = s.done and 0.5 or 1
                        GameTooltip:AddDoubleLine(s.text or "?", s.done and "done" or (s.need > 1 and (Commas(s.have) .. "/" .. Commas(s.need)) or " "),
                            c, c, c, s.done and 0.3 or 1, s.done and 0.8 or 1, s.done and 0.4 or 1)
                    end
                end
            end
        end
        if n > 20 then GameTooltip:AddLine("+" .. (n - 20) .. " more", 0.6, 0.6, 0.6) end
    end
    if e.tier == 3 then GameTooltip:AddLine("The game doesn't show addons how far along this one is.", 0.6, 0.6, 0.6, true) end
    if e.reward and e.reward ~= "" then GameTooltip:AddLine(e.reward, 0.31, 0.84, 0.42, true) end
    GameTooltip:AddLine("Shift-click to link it in chat", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function MakeRow(parent, i)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(WIDTH - 16, ROW_H)
    row:SetPoint("TOPLEFT", 8, -(TOP + (i - 1) * ROW_H))
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local hl = W.Texture(row, "BACKGROUND", T.hover)
    hl:SetAllPoints()
    hl:Hide()
    -- the character you are on: a faint gold wash with a gold tick on the left
    row.mine = CreateFrame("Frame", nil, row)
    row.mine:SetAllPoints()
    local wash = W.Texture(row.mine, "BACKGROUND", { T.brand[1], T.brand[2], T.brand[3], 0.08 })
    wash:SetAllPoints()
    local tick = W.Texture(row.mine, "ARTWORK", T.tint)
    tick:SetPoint("TOPLEFT", 0, -3)
    tick:SetPoint("BOTTOMLEFT", 0, 3)
    tick:SetWidth(2)

    row.name = W.Text(row, 11)
    row.name:SetPoint("LEFT", 8, 0)
    row.name:SetWidth(150)
    row.name:SetWordWrap(false)

    row.bar = CreateFrame("StatusBar", nil, row)
    row.bar:SetSize(96, 8)
    row.bar:SetPoint("LEFT", 162, 0)
    row.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    row.bar:SetStatusBarColor(0.25, 0.55, 1, 0.9)
    row.bar:SetMinMaxValues(0, RESTED_CAP * 100)
    W.Texture(row.bar, "BACKGROUND", { 0.02, 0.02, 0.02, 0.9 }):SetAllPoints()
    W.Border(row.bar, 1, T.line, "OVERLAY")
    -- a mark at 100% (one full level of rested XP)
    row.mark = W.Texture(row.bar, "OVERLAY", { 1, 1, 1, 0.35 }, 1)
    row.mark:SetSize(1, 8)
    row.mark:SetPoint("LEFT", 96 / RESTED_CAP - 1, 0)

    row.pct = W.Text(row, 11, { 0.45, 0.7, 1 }, "RIGHT")
    row.pct:SetPoint("LEFT", row.bar, "RIGHT", 4, 0)
    row.pct:SetWidth(38)
    row.left = W.Text(row, 11, { 0.45, 0.7, 1 }, "RIGHT")
    row.left:SetPoint("RIGHT", -6, 0)

    row:SetScript("OnEnter", function(self)
        hl:Show()
        local e = self.entry
        if not e then return end
        if e.search then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink("item:" .. e.id) -- the item's own tooltip, with who has it at the bottom
            GameTooltip:Show()
        elseif self.view == "legacy" then TooltipLegacy(self, e)
        elseif self.view == "items" then TooltipItems(self, e)
        elseif self.view == "currency" then TooltipCurrency(self, e) else TooltipCharacter(self, e) end
    end)
    row:SetScript("OnLeave", function() hl:Hide(); GameTooltip:Hide() end)
    row:SetScript("OnClick", function(self, button)
        local e = self.entry
        if not e then return end
        if button == "LeftButton" then
            if e.legacy then
                local link = IsShiftKeyDown() and GetAchievementLink and GetAchievementLink(e.id)
                local put = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
                if link and put then put(link) end
            elseif e.search then
                local _, link = ((C_Item and C_Item.GetItemInfo) or GetItemInfo)(e.id)
                if link and IsShiftKeyDown() and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
            elseif self.view == "items" and Chars.ShowGear then
                Chars.ShowGear(e.key)
            end
            return
        end
        if e.key and not e.me and IsShiftKeyDown() then
            Chars.Forget(e.key)
            GameTooltip:Hide()
            Paint()
        end
    end)
    return row
end

-- a tab under the title: label with a gold line under the active one
local function MakeTab(parent, view, x)
    local tab = CreateFrame("Button", nil, parent)
    tab.key = view.key
    tab.text = W.Text(tab, 11, { 1, 1, 1 }, "CENTER")
    tab.text:SetPoint("CENTER", 0, 1)
    tab.text:SetText(view.label)
    tab:SetSize(max(60, (tab.text:GetStringWidth() or 50) + 18), 20)
    tab:SetPoint("TOPLEFT", x, -27)
    tab.line = W.Texture(tab, "ARTWORK", T.tint)
    tab.line:SetPoint("BOTTOMLEFT", 6, 0)
    tab.line:SetPoint("BOTTOMRIGHT", -6, 0)
    tab.line:SetHeight(2)
    function tab:SetActive(on)
        self.active = on
        self.line:SetShown(on)
        if on then
            self.text:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
        else
            self.text:SetTextColor(0.7, 0.7, 0.7)
        end
    end
    tab:SetScript("OnEnter", function(self) if not self.active then self.text:SetTextColor(1, 1, 1) end end)
    tab:SetScript("OnLeave", function(self) self:SetActive(self.active) end)
    tab:SetScript("OnClick", function(self)
        DB().view = self.key
        offset = 0
        Paint()
    end)
    return tab
end

local function BuildWindow()
    local db = DB()
    local f = CreateFrame("Frame", "CysCharactersFrame", UIParent)
    frame = f
    f:SetSize(WIDTH, 200)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:Hide()
    if db.pos then
        f:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4])
    else
        f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -230, -220)
    end
    tinsert(UISpecialFrames, "CysCharactersFrame")
    W.Texture(f, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.96 }):SetAllPoints()
    W.Border(f, 1, T.border, "BORDER")

    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(26)
    W.Texture(header, "BACKGROUND", T.header):SetAllPoints()
    local hline = W.Texture(header, "BORDER", T.border)
    hline:SetPoint("BOTTOMLEFT"); hline:SetPoint("BOTTOMRIGHT"); hline:SetHeight(1)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() f:StartMoving() end)
    header:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local point, _, relPoint, x, y = f:GetPoint(1)
        if point then db.pos = { point, relPoint, x, y } end
    end)
    local icon = header:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT", 8, 0)
    icon:SetTexture(ICON)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local title = W.Text(header, 12, T.accent)
    title:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    title:SetText("Your Characters")

    local close = CreateFrame("Button", nil, header)
    close:SetSize(22, 22)
    close:SetPoint("RIGHT", -4, 0)
    close.text = CysUI.W.CloseGlyph(close, { 1, 1, 1 })
    close:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    close:SetScript("OnLeave", function(s) s.text:SetTextColor(1, 1, 1) end)
    close:SetScript("OnClick", function() f:Hide() end)

    -- view tabs
    f.tabs = {}
    local x = 8
    for _, v in ipairs(VIEWS) do
        local tab = MakeTab(f, v, x)
        f.tabs[#f.tabs + 1] = tab
        x = x + tab:GetWidth() + 2
    end
    local tline = W.Texture(f, "BORDER", T.line)
    tline:SetPoint("TOPLEFT", 8, -47); tline:SetPoint("TOPRIGHT", -8, -47); tline:SetHeight(1)

    -- column headings (text set per view)
    f.heads = {}
    local function Heading(point, x2, justify)
        local h = W.Text(f, 10, T.dim, justify)
        h:SetPoint(point, f, point == "TOPRIGHT" and "TOPRIGHT" or "TOPLEFT", x2, -53)
        f.heads[#f.heads + 1] = h
    end
    Heading("TOPLEFT", 16)
    Heading("TOPLEFT", 170)
    Heading("TOPRIGHT", -14, "RIGHT")
    local cline = W.Texture(f, "BORDER", T.line)
    cline:SetPoint("TOPLEFT", 8, -67); cline:SetPoint("TOPRIGHT", -8, -67); cline:SetHeight(1)

    for i = 1, ROWS do rows[i] = MakeRow(f, i) end

    f.empty = W.Text(f, 11, T.dim, "CENTER")
    f.empty:SetPoint("TOP", 0, -(TOP + 8))

    f.foot = W.Text(f, 10, T.dim)
    f.foot:SetPoint("BOTTOMLEFT", 10, 10)

    -- Items tab: search every character's gear, bags and bank by item name
    local sb = CreateFrame("EditBox", nil, f)
    f.searchBox = sb
    sb:SetSize(170, 18)
    sb:SetPoint("BOTTOMLEFT", 10, 7)
    sb:SetAutoFocus(false)
    sb:SetFontObject(GameFontHighlightSmall)
    sb:SetTextInsets(6, 6, 0, 0)
    W.Texture(sb, "BACKGROUND", { 0.02, 0.02, 0.02, 0.9 }):SetAllPoints()
    W.Border(sb, 1, T.line, "BORDER")
    local ph = W.Text(sb, 10, T.dim)
    ph:SetPoint("LEFT", 6, 0)
    ph:SetText("Search all characters...")
    sb:SetScript("OnTextChanged", function(self)
        local t = self:GetText() or ""
        ph:SetShown(t == "")
        t = t:match("^%s*(.-)%s*$")
        if t ~= search then search = t; offset = 0; Paint() end
    end)
    sb:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
    sb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    sb:Hide()
    -- Legacy tab: which challenges
    f.legacyShow = W.Dropdown(f, 130, function() return CUI.Legacy.Options() end, function() return DB().legacyShow or "started" end,
        function(v) DB().legacyShow = v; offset = 0; Paint() end)
    f.legacyShow:SetPoint("BOTTOMLEFT", 8, 5)
    f.legacyShow:Hide()
    f.hint = W.Text(f, 10, T.dim, "RIGHT")
    f.hint:SetPoint("BOTTOMRIGHT", -10, 10)
    f.hint:SetPoint("BOTTOMLEFT", 148, 10)
    f.hint:SetWordWrap(false)
    f.hint:SetText("Click a character to see their gear")
    f.hint:Hide()

    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta * 3
        Paint()
    end)
    f:SetScript("OnShow", function() offset = 0; Paint() end)
    f:SetScript("OnHide", function() if Chars.HideGear then Chars.HideGear() end end)
    local acc = 0
    f:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc >= 30 then acc = 0; Paint() end
    end)
end

--------------------------------------------------------------------------------
-- Gear panel: what a character is wearing, beside the window (Items tab, click a character)
--------------------------------------------------------------------------------
local SLOTS = {
    { 1, "Head" }, { 2, "Neck" }, { 3, "Shoulder" }, { 15, "Back" }, { 5, "Chest" }, { 4, "Shirt" },
    { 19, "Tabard" }, { 9, "Wrist" }, { 10, "Hands" }, { 6, "Waist" }, { 7, "Legs" }, { 8, "Feet" },
    { 11, "Finger" }, { 12, "Finger" }, { 13, "Trinket" }, { 14, "Trinket" }, { 16, "Main Hand" },
    { 17, "Off Hand" }, { 18, "Ranged" },
}
local gear, gearKey

local function BuildGear()
    local g = CreateFrame("Frame", "CysCharactersGearFrame", frame)
    gear = g
    g:SetSize(260, 26 + #SLOTS * 18 + 12)
    g:SetPoint("TOPLEFT", frame, "TOPRIGHT", 4, 0)
    g:EnableMouse(true)
    W.Texture(g, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.96 }):SetAllPoints()
    W.Border(g, 1, T.border, "BORDER")
    local header = CreateFrame("Frame", nil, g)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(24)
    W.Texture(header, "BACKGROUND", T.header):SetAllPoints()
    g.title = W.Text(header, 12, T.accent)
    g.title:SetPoint("LEFT", 8, 0)
    local close = CreateFrame("Button", nil, header)
    close:SetSize(22, 22)
    close:SetPoint("RIGHT", -2, 0)
    close.text = W.CloseGlyph(close, { 1, 1, 1 })
    close:SetScript("OnEnter", function(b) b.text:SetTextColor(1, 0.3, 0.3) end)
    close:SetScript("OnLeave", function(b) b.text:SetTextColor(1, 1, 1) end)
    close:SetScript("OnClick", function() g:Hide() end)
    g.rows = {}
    for i, s in ipairs(SLOTS) do
        local r = CreateFrame("Button", nil, g)
        r:SetSize(244, 18)
        r:SetPoint("TOPLEFT", 8, -(30 + (i - 1) * 18))
        local hl = W.Texture(r, "BACKGROUND", T.hover)
        hl:SetAllPoints(); hl:Hide()
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(15, 15)
        r.icon:SetPoint("LEFT", 2, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.slot = W.Text(r, 10, T.dim)
        r.slot:SetPoint("LEFT", 22, 0)
        r.slot:SetWidth(62)
        r.slot:SetText(s[2])
        r.item = W.Text(r, 11)
        r.item:SetPoint("LEFT", 86, 0)
        r.item:SetWidth(156)
        r.item:SetWordWrap(false)
        r:SetScript("OnEnter", function(self)
            hl:Show()
            if self.link then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetHyperlink(self.link)
                GameTooltip:Show()
            end
        end)
        r:SetScript("OnLeave", function() hl:Hide(); GameTooltip:Hide() end)
        r:SetScript("OnClick", function(self)
            if self.link and IsShiftKeyDown() and ChatEdit_InsertLink then ChatEdit_InsertLink(self.link) end
        end)
        g.rows[i] = r
    end
end

function Chars.ShowGear(key)
    if not frame then return end
    local db = DB()
    local rec = db.items[key]
    if not rec then return end
    if gear and gear:IsShown() and gearKey == key then gear:Hide(); return end -- click again to close
    if not gear then BuildGear() end
    gearKey = key
    local c = db.data[key] or RestDB().chars[key] or { name = key }
    gear.title:SetText(ClassName(c) .. "  |cFFBBBBBB" .. (c.level or "") .. "|r")
    for i, s in ipairs(SLOTS) do
        local r, link = gear.rows[i], rec.equip and rec.equip[s[1]]
        r.link = link
        if link then
            local get = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
            local ok, icon = pcall(get, IDFromLink(link))
            r.icon:SetTexture(ok and icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            r.icon:Show()
            r.item:SetText((link:gsub("[%[%]]", "")))
        else
            r.icon:Hide()
            r.item:SetText("|cFF555555-|r")
        end
    end
    gear:Show()
end

function Chars.HideGear() if gear then gear:Hide() end end

--------------------------------------------------------------------------------
-- Item tooltips: which of your characters already has this item (bags, bank, worn)
--------------------------------------------------------------------------------
local function AddOwners(tip, id)
    if not DB().tooltip or not id or tip.cysOwners then return end
    if tip ~= GameTooltip and tip ~= ItemRefTooltip then return end
    local owners = Chars.Owners(id)
    if #owners == 0 then return end
    tip.cysOwners = true
    tip:AddLine(" ")
    local total = 0
    for i, o in ipairs(owners) do
        total = total + o.total
        if i <= 8 then
            local parts = {}
            if o.worn > 0 then parts[#parts + 1] = "Worn" end
            if o.bags > 0 then parts[#parts + 1] = "Bags " .. o.bags end
            if o.bank > 0 then parts[#parts + 1] = "Bank " .. o.bank end
            local r, g, b = ClassColor(o.c.class)
            tip:AddDoubleLine(o.c.name or "?", table.concat(parts, "  "), r, g, b, 1, 1, 1)
        end
    end
    if #owners > 1 then tip:AddDoubleLine("Total", tostring(total), T.accent[1], T.accent[2], T.accent[3], 1, 1, 1) end
    tip:Show()
end

local function HookTooltips()
    for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
        if tip then
            tip:HookScript("OnTooltipCleared", function(self) self.cysOwners = nil end)
            if not TooltipDataProcessor then
                pcall(tip.HookScript, tip, "OnTooltipSetItem", function(self)
                    local _, link = self:GetItem()
                    AddOwners(self, IDFromLink(link))
                end)
            end
        end
    end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tip, data)
            local id = data and data.id
            if not id and tip.GetItem then local _, link = tip:GetItem(); id = IDFromLink(link) end
            AddOwners(tip, id)
        end)
    end
end

-- is the Legacy tab open? (CysLegacy.lua asks before it reads anything)
function Chars.OnLegacy() return frame ~= nil and frame:IsShown() and DB().view == "legacy" end

function Chars:Toggle(view)
    if not frame then BuildWindow() end
    if view and VIEW_BY_KEY[view] then
        DB().view = view
        if frame:IsShown() then offset = 0; Paint(); return end
        frame:Show()
        return
    end
    frame:SetShown(not frame:IsShown())
end

SLASH_CYSCHARS1 = "/cuichars"
SLASH_CYSCHARS2 = "/cuirested"
SLASH_CYSCHARS3 = "/cuigold"
SLASH_CYSLEGACY1 = "/cyslegacy"
SlashCmdList.CYSLEGACY = function() Chars:Toggle("legacy") end
SlashCmdList.CYSCHARS = function(msg)
    msg = (msg or ""):lower():match("^%s*(%S*)")
    if msg == "probe" then -- what the game says about each currency on this character
        local ci = C_CurrencyInfo
        local size = ci and ci.GetCurrencyListSize and ci.GetCurrencyListSize() or 0
        print("|cFFE6C068Cys's UI|r currencies:", size)
        for i = 1, size do
            local info = ci.GetCurrencyListInfo(i)
            if info and not info.isHeader then
                print(format("  %s (%s): %s  accountWide=%s transferable=%s", tostring(info.name),
                    tostring(info.currencyID), tostring(info.quantity), tostring(info.isAccountWide),
                    tostring(info.isAccountTransferable)))
            end
        end
        return
    end
    if msg == "list" then -- every saved character, to check one is being saved
        local db = DB()
        print("|cFFE6C068Cys's UI|r saved characters on this WoW account:")
        for key, c in pairs(db.data) do
            local rec = db.items[key]
            print(format("  %s (%s)  level %s  last seen %s  items: %s  bank: %s", tostring(c.name), key,
                tostring(c.level or "?"), LastSeen(c), rec and "yes" or "no",
                (rec and rec.bank) and "yes" or "not seen"))
        end
        return
    end
    local view = (msg == "gold" and "gold") or (msg == "items" and "items") or ((msg == "currency" or msg == "currencies") and "currency")
        or (msg == "rested" and "rested") or (msg == "legacy" and "legacy") or nil
    Chars:Toggle(view)
end

--------------------------------------------------------------------------------
-- Minimap button (Cys's minimap button panel picks it up when it collects buttons)
--------------------------------------------------------------------------------
local mmb

local function PlaceButton()
    if not mmb then return end
    local a = math.rad(DB().angle)
    local r = (Minimap:GetWidth() or 140) / 2 + 5
    mmb:ClearAllPoints()
    mmb:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

local function BuildMinimapButton()
    local b = CreateFrame("Button", "CysCharactersMinimapButton", Minimap)
    mmb = b
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(17, 17)
    icon:SetPoint("TOPLEFT", 7, -6)
    icon:SetTexture(ICON)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local ring = b:CreateTexture(nil, "OVERLAY")
    ring:SetSize(53, 53)
    ring:SetPoint("TOPLEFT")
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    b:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then CUI:OpenConfig("Characters") else Chars:Toggle() end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Your Characters", T.accent[1], T.accent[2], T.accent[3])
        local _, total = Chars.GoldList()
        if total > 0 then
            GameTooltip:AddDoubleLine("Gold on all characters", MoneyText(total), 0.8, 0.8, 0.8, 1, 1, 1)
        end
        GameTooltip:AddLine("Click: rested XP, gold, currencies and items of all your characters", 1, 1, 1)
        GameTooltip:AddLine("Right-click: settings", 1, 1, 1)
        GameTooltip:AddLine("Drag: move around the minimap", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- drag around the minimap edge (does nothing once the Cys button panel has collected it)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            DB().angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
            PlaceButton()
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    PlaceButton()
    b:SetShown(DB().minimap)
end

--------------------------------------------------------------------------------
-- Start-up
--------------------------------------------------------------------------------
function Chars.Enable()
    MergeStore(DB().data)
    MergeStore(RestDB().chars)
    local saver = CreateFrame("Frame")
    for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "PLAYER_UPDATE_RESTING", "UPDATE_EXHAUSTION",
                          "PLAYER_LEVEL_UP", "PLAYER_XP_UPDATE", "PLAYER_MONEY", "CURRENCY_DISPLAY_UPDATE" }) do
        pcall(saver.RegisterEvent, saver, ev)
    end
    -- money and currency events can come in bursts (looting, vendoring): save once per burst
    local pending = false
    saver:SetScript("OnEvent", function(_, ev)
        if ev == "PLAYER_LOGOUT" then Chars.Save(); return end
        if pending then return end
        pending = true
        C_Timer.After(0.5, function()
            pending = false
            Chars.Save()
            if frame and frame:IsShown() then Paint() end
        end)
    end)
    -- items: gear and bags whenever they change, the bank while it is open
    local itemEvents = CreateFrame("Frame")
    for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "BAG_UPDATE",
                          "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED",
                          "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" }) do
        pcall(itemEvents.RegisterEvent, itemEvents, ev)
    end
    local itemsPending = false
    itemEvents:SetScript("OnEvent", function(_, ev, arg1)
        local banker = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.Banker
        if ev == "BANKFRAME_OPENED" or (ev == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" and banker and arg1 == banker) then
            bankOpen = true
        elseif ev == "BANKFRAME_CLOSED" or (ev == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" and banker and arg1 == banker) then
            bankOpen = false
            return
        elseif ev:find("^PLAYER_INTERACTION") then
            return
        end
        if itemsPending then return end
        itemsPending = true
        C_Timer.After(0.6, function()
            itemsPending = false
            Chars.SaveItems(true)
            if frame and frame:IsShown() and DB().view == "items" then Paint() end
        end)
    end)
    pcall(HookTooltips)
    BuildMinimapButton()
end

CUI:RegisterModule({
    key = "characters",
    name = "Your Characters",
    addon = "CysUI",
    desc = "A minimap button and window with the rested XP, gold, currencies and items of all your characters, plus who-has-it lines on item tooltips.",
    onEnable = Chars.Enable,
    open = function() CUI:OpenConfig("Characters") end,
})

CUI:RegisterPage("Characters", function(page)
    local db = DB()
    local width = 480
    W.Header(page, "Your Characters", width):SetPoint("TOPLEFT", 0, -4)
    local mm = W.Checkbox(page, "Show the minimap button", function() return db.minimap end,
        function(on) db.minimap = on; if mmb then mmb:SetShown(on) end end)
    mm:SetPoint("TOPLEFT", 4, -34)
    local sm = W.Checkbox(page, "Rested XP: also list characters at level 60", function() return db.showMax end,
        function(on) db.showMax = on; Paint() end)
    sm:SetPoint("TOPLEFT", 4, -60)
    local tt = W.Checkbox(page, "Item tooltips: show which of your characters already have the item",
        function() return db.tooltip end, function(on) db.tooltip = on end)
    tt:SetPoint("TOPLEFT", 4, -86)
    local open = W.Button(page, 130, 22, "Open the window", true)
    open:SetPoint("TOPLEFT", 4, -122)
    open:SetScript("OnClick", function() if not (frame and frame:IsShown()) then Chars:Toggle() end end)
    local clear = W.Button(page, 130, 22, "Clear the list")
    clear:SetPoint("LEFT", open, "RIGHT", 10, 0)
    clear:SetScript("OnClick", function()
        wipe(RestDB().chars); wipe(db.data); wipe(db.items); Chars.Save(); Chars.SaveItems(bankOpen); Paint()
    end)
    W.Notes(page, 4, -160, width, "", {
        "Four views, picked with the tabs at the top of the window: Rested XP, Gold, Currencies and Items.",
        "Items: what each character wears and has in its bags and bank. Click a character to see its gear, or search every character by item name. The bank is saved each time you open it, so visit the bank once on each character.",
        "Item tooltips list which of your characters already have that item (bags, bank or worn) - handy when you loot something for an alt.",
        "Missing a character? It is only saved after logging in on it with Cys's UI ticked in that character's AddOns list, on the same WoW account, and the game only writes it to disk on a normal logout or /reload (not a crash or Alt+F4). /cuichars list shows what is saved.",
        "Each character is added when you log in on it, and saved again when its gold, currencies or rested XP change and when you log out.",
        "Rested XP of the others is worked out from when they logged out: 5% of a level every 8 hours in an inn or city, a quarter of that elsewhere, up to 1.5 levels.",
        "Gold: the richest first, with the total of all characters at the bottom (also on the minimap button tooltip).",
        "Currencies: each character's own currencies (they cannot be shared between characters); hover a character to see them by name.",
        "/cuichars opens the window, /cuichars gold or /cuichars currencies opens it on that view.",
    })
end)
