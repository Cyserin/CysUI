--------------------------------------------------------------------------------
-- Cys's UI - Your Characters (the data behind CysUI Home, CysHome.lua)
--
-- What Cys's UI knows about every character on your account: rested XP, gold, currencies, what it wears and
-- carries, professions, spec and free bag slots. The window that shows it is CysUI Home; this file saves the
-- data, answers questions about it, adds the "who has this" lines to item tooltips and owns the minimap button.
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
local GOLD_ICON = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
local SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
local COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"
local ICON = "Interface\\Icons\\INV_Misc_GroupNeedMore" -- a little party: all your characters
if GetFileIDFromPath and not GetFileIDFromPath(ICON) then ICON = "Interface\\Icons\\INV_Misc_GroupLooking" end

local function DB()
    CysUIDB.characters = CysUIDB.characters or {}
    local db = CysUIDB.characters
    if db.minimap == nil then db.minimap = true end
    db.angle = db.angle or 215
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

-- at logout the game already answers 0 gold and no rested XP: keep what the events saved, only note the time
local function SaveLogout()
    local key, now = MyKey(), Now()
    local a, b = DB().data[key], RestDB().chars[key]
    if a then a.time = now end
    if b then b.time = now end
end

local PaceDB -- below
function Chars.Forget(key)
    RestDB().chars[key] = nil
    DB().data[key] = nil
    DB().items[key] = nil
    PaceDB().chars[key] = nil
end

--------------------------------------------------------------------------------
-- Leveling pace: about when each character reaches level 60. One answer from three numbers:
--   XP left / XP per hour of leveling (your last ~10 hours) = leveling time left
--   that time / hours a day you leveled over the last 7 days = the date
-- CysUIDB.pace.chars[key] = { left = XP to level 60, days = { { day, secs, xp }, ... } }, one entry per day played.
-- Only leveling counts as time: a gap of more than 5 minutes between two XP gains counts as 5 minutes.
-- A character you left alone goes by the last week you did play it.
--------------------------------------------------------------------------------
local TOTAL_XP = { -- XP it takes to reach each level from 1
    0, 400, 1300, 2700, 4800, 7600, 11200, 15700, 21100, 27600,
    35200, 44000, 54100, 65500, 78400, 92800, 108800, 126500, 145900, 167200,
    190400, 215600, 242900, 272300, 304000, 338000, 374400, 413300, 454700, 499000,
    546400, 597200, 651700, 710300, 773100, 840200, 911800, 987900, 1068700, 1154400,
    1245100, 1340900, 1441900, 1548200, 1660000, 1777500, 1900700, 2029800, 2164900, 2306100,
    2453600, 2607500, 2767900, 2935000, 3108900, 3289700, 3477600, 3672600, 3874900, 4084700,
}
local PACE_IDLE, PACE_RATE, PACE_DAYS, PACE_KEEP, PACE_MIN = 300, 10 * 3600, 7, 21, 600
local paceXP, paceAt -- total XP and time at the last gain

function PaceDB()
    CysUIDB.pace = CysUIDB.pace or {}
    CysUIDB.pace.chars = CysUIDB.pace.chars or {}
    return CysUIDB.pace
end

-- the day a moment falls on in your own time zone, as a number, and how much of that day is over (0 to 1)
local function DayOf(t)
    local d = date("*t", t)
    local into = d.hour * 3600 + d.min * 60 + d.sec
    return floor((t - into + 43200) / 86400), into / 86400
end

local function EarnedXP()
    return (TOTAL_XP[UnitLevel("player") or 1] or 0) + (UnitXP("player") or 0)
end

-- XP from here to level 60, nil at 60 or before the game knows
function Chars.XPLeft()
    local level, most = UnitLevel("player") or 0, UnitXPMax("player") or 0
    if level < 1 or level >= LEVEL_CAP or most <= 0 then return nil end
    return max(0, most - (UnitXP("player") or 0)) + TOTAL_XP[LEVEL_CAP] - TOTAL_XP[level + 1]
end

local function AddPlay(p, day, secs, xp)
    local d = p.days[#p.days]
    if not d or d.day ~= day then
        d = { day = day, secs = 0, xp = 0 }
        p.days[#p.days + 1] = d
        while #p.days > PACE_KEEP do table.remove(p.days, 1) end
    end
    d.secs, d.xp = d.secs + secs, d.xp + xp
end

-- What the separate Level Pace addon learned, taken over once per character. It has no hours per day, so they come
-- from the XP of each day at its XP per hour. A copy is kept until each character logs in, so the addon can go.
local function TakeOver(p, key)
    local db, lp = PaceDB(), _G.CysLevelingPaceDB
    if not db.old and type(lp) == "table" and type(lp.chars) == "table" then
        db.old = {}
        for name, c in pairs(lp.chars) do
            if type(c) == "table" then db.old[name] = { snaps = CopyTable(c.snaps or {}), play = CopyTable(c.play or {}) } end
        end
    end
    local _, realm = MyKey()
    local id = key .. "-" .. realm
    local old = db.old and db.old[id]
    if not old then return end
    db.old[id] = nil
    if #p.days > 0 then return end
    local secs, xp = 0, 0
    for i = #old.play, 1, -1 do
        secs, xp = secs + (old.play[i].secs or 0), xp + (old.play[i].xp or 0)
        if secs >= PACE_RATE then break end
    end
    if secs < PACE_MIN or xp <= 0 then return end
    for i, s in ipairs(old.snaps) do -- each one: your XP at the first login of a day
        local gain = (old.snaps[i + 1] and old.snaps[i + 1].total or EarnedXP()) - s.total
        if gain > 0 then AddPlay(p, (DayOf(s.t)), gain / xp * secs, gain) end
    end
end

local function PaceGain()
    local key, left = MyKey(), Chars.XPLeft()
    if not left or key == "?" then return end
    local all = PaceDB().chars
    local p = all[key]
    if not p then p = { days = {} }; all[key] = p end
    p.left = left
    local now, xp = time(), EarnedXP()
    if not paceXP then
        TakeOver(p, key)
        paceXP, paceAt = xp, now
        return
    end
    if xp > paceXP then
        AddPlay(p, (DayOf(now)), min(PACE_IDLE, max(0, now - paceAt)), xp - paceXP)
        paceXP, paceAt = xp, now
    end
end

-- Started by the XP bar or by CysUI Home, whichever is on. XP is read a second after it changed: around a level-up
-- the game's level and XP don't match for a moment.
local pacing
function Chars.StartPace()
    if pacing or (UnitLevel("player") or 1) >= LEVEL_CAP then return end
    pacing = true
    local waiting = false
    local function Soon(secs)
        if waiting then return end
        waiting = true
        C_Timer.After(secs, function() waiting = false; PaceGain() end)
    end
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_XP_UPDATE")
    f:SetScript("OnEvent", function() Soon(1) end)
    Soon(3)
end

-- { at = when level 60 is reached, play = seconds of leveling left, perDay = seconds of leveling a day,
--   rate = XP per hour }, or nil while there is less than 10 minutes to go by
function Chars.Pace(key)
    key = key or (MyKey())
    local p = PaceDB().chars[key]
    if not p or not p.left or p.left <= 0 or #p.days == 0 then return nil end
    local days = p.days
    local secs, xp = 0, 0
    for i = #days, 1, -1 do
        secs, xp = secs + days[i].secs, xp + days[i].xp
        if secs >= PACE_RATE then break end
    end
    if secs < PACE_MIN or xp <= 0 then return nil end
    local now = time()
    local today, into = DayOf(now)
    local last = days[#days].day
    local stop = today + into -- up to now, or to the end of the last day played when that is a week or more ago
    if today - last >= PACE_DAYS then today, stop = last, last + 1 end
    local sum, first = 0, last
    for i = #days, 1, -1 do
        local d = days[i]
        if today - d.day >= PACE_DAYS then break end
        sum, first = sum + d.secs, d.day
    end
    -- days you skipped count too; a character you only just started (or came back to) has fewer days to go by
    for i = #days - 1, 1, -1 do
        if days[i + 1].day - days[i].day > PACE_DAYS then break end
        first = min(first, days[i].day)
    end
    local perDay = sum / max(1, stop - max(first, today - PACE_DAYS + 1))
    if perDay <= 0 then return nil end
    local play = p.left / xp * secs
    return { at = now + play / perDay * 86400, play = play, perDay = perDay, rate = xp / secs * 3600 }
end

-- "Jun 2, 2027" and "10d 1h of leveling at 1.5h a day", nil without a pace
function Chars.PaceText(key)
    local p = Chars.Pace(key)
    if not p then return nil end
    local h = floor(p.play / 3600)
    local play = h >= 24 and format("%dd %dh", floor(h / 24), h % 24) or format("%dh %dm", h, floor(p.play % 3600 / 60))
    local per = p.perDay >= 3600 and format("%.1fh", p.perDay / 3600) or format("%dm", max(1, floor(p.perDay / 60 + 0.5)))
    if p.at - time() > 5 * 365 * 86400 then return "more than 5 years away", play .. " of leveling at " .. per .. " a day", p end
    return (date("%b %d, %Y", floor(p.at)):gsub(" 0", " ")), play .. " of leveling at " .. per .. " a day", p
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

-- the talent tree with the most points: "Protection" (WoW Forever's talents are trait trees)
local function SpecName()
    local tr = C_Traits
    local config = C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_ClassTalents.GetActiveConfigID()
    local info = config and tr.GetConfigInfo(config)
    local tree = info and info.treeIDs and info.treeIDs[1]
    if not tree then return end
    local ids, spent, best, most = {}, {}, nil, 0
    local groups = tr.GetGroupDisplayInfoByTreeID(tree)
    for i, g in ipairs(groups) do ids[i] = g.groupID end
    for _, g in ipairs(tr.GetGroupCurrencyInfo(config, ids) or {}) do
        local c = g.currencyInfos and g.currencyInfos[1]
        spent[g.traitNodeGroupID] = c and tonumber(c.spent) or 0
    end
    for _, g in ipairs(groups) do
        local n = spent[g.groupID] or 0
        if n > most then best, most = g.displayName, n end
    end
    return best
end

local function Professions()
    if not (GetProfessions and GetProfessionInfo) then return end
    local out, idx = {}, { GetProfessions() }
    for i = 1, 6 do -- some of the slots can be empty
        if idx[i] then
            local name, icon, rank, most = GetProfessionInfo(idx[i])
            if name then out[#out + 1] = { name = name, icon = icon, rank = rank or 0, max = most or 0 } end
        end
    end
    return out
end

local function FreeSlots()
    local free = CC and CC.GetContainerNumFreeSlots or GetContainerNumFreeSlots
    local n = 0
    for bag = 0, NUM_BAG_SLOTS or 4 do
        local slots, family = free(bag)
        if (family or 0) == 0 then n = n + (slots or 0) end -- quivers and herb bags don't count
    end
    return n
end

-- a value that can't be read right now (loading, locked) keeps what was saved before
local function Keep(rec, key, fn)
    local ok, v = pcall(fn)
    if ok and v ~= nil and not (CysUICompat.Secret and CysUICompat.Secret(v)) then rec[key] = v end
end
local function ItemLevel() local _, worn = GetAverageItemLevel() return worn end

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
    Keep(rec, "race", function() return (UnitRace("player")) end)
    Keep(rec, "spec", SpecName)
    Keep(rec, "prof", Professions)
    Keep(rec, "free", FreeSlots)
    Keep(rec, "ilvl", ItemLevel)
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

-- every saved character: { key, c, rec, me, money, pct, left }, the one you are on first, then the highest level.
-- pct = rested XP in percent of a level now and left = seconds until it is full; both nil at the level cap.
function Chars.All()
    Chars.Save() -- the character you are on uses live numbers
    local db, rest = DB(), RestDB().chars
    local myKey, now = MyKey(), Now()
    local list, total = {}, 0
    for key, c in pairs(db.data) do
        local e = { key = key, c = c, rec = db.items[key] or {}, me = key == myKey, money = c.money or 0 }
        local r = rest[key]
        if r and (c.level or 0) < LEVEL_CAP and (r.max or 0) > 0 then
            local xp, left = Estimate(r, now)
            e.pct, e.left, e.resting = xp / r.max * 100, left, r.resting
        end
        total = total + e.money
        list[#list + 1] = e
    end
    table.sort(list, function(a, b)
        if a.me ~= b.me then return a.me end
        if (a.c.level or 0) ~= (b.c.level or 0) then return (a.c.level or 0) > (b.c.level or 0) end
        return (a.c.name or "") < (b.c.name or "")
    end)
    return list, total
end

-- one entry per currency: { id, info, total, owners = { { c, q } } }, by name
function Chars.Currencies()
    local db, by, list = DB(), {}, {}
    for _, e in ipairs((Chars.All())) do
        for id, q in pairs(e.c.cur or {}) do
            local x = by[id]
            if not x then
                x = { id = id, info = db.curInfo[id] or {}, total = 0, owners = {} }
                by[id] = x
                list[#list + 1] = x
            end
            x.total = x.total + q
            x.owners[#x.owners + 1] = { c = e.c, total = q }
        end
    end
    for _, x in ipairs(list) do table.sort(x.owners, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return (a.c.name or "") < (b.c.name or "")
    end) end
    table.sort(list, function(a, b)
        if (a.info.name or "") ~= (b.info.name or "") then return (a.info.name or "") < (b.info.name or "") end
        return a.id < b.id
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

local function ClassColor(class)
    local cc = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if cc then return cc.r, cc.g, cc.b end
    return 1, 1, 1
end

local function ClassName(c)
    local r, g, b = ClassColor(c.class)
    return format("|cFF%02X%02X%02X%s|r", floor(r * 255 + 0.5), floor(g * 255 + 0.5), floor(b * 255 + 0.5),
        c.name or "?")
end

local function LastSeen(c)
    local ago = Now() - (c.time or Now())
    if ago >= 86400 then return format("%d days ago", floor(ago / 86400)) end
    return format("%d hours ago", floor(ago / 3600))
end

-- shared with CysUI Home
Chars.DB, Chars.Commas, Chars.ClassColor, Chars.ClassName, Chars.IDFromLink, Chars.LEVEL_CAP = DB, Commas, ClassColor, ClassName, IDFromLink, LEVEL_CAP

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

SLASH_CYSCHARS1 = "/cuichars"
SLASH_CYSCHARS2 = "/cuirested"
SLASH_CYSCHARS3 = "/cuigold"
SLASH_CYSLEGACY1 = "/cyslegacy"
SlashCmdList.CYSLEGACY = function() CUI.Home.Toggle("legacy") end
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
    CUI.Home.Toggle(msg == "items" and "items" or (msg == "currency" or msg == "currencies") and "currency"
        or msg == "legacy" and "legacy" or "characters")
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
        if mouse == "RightButton" then CUI:OpenConfig("Characters") else CUI.Home.Toggle() end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("CysUI Home", T.accent[1], T.accent[2], T.accent[3])
        local _, total = Chars.All()
        if total > 0 then
            GameTooltip:AddDoubleLine("Gold on all characters", MoneyText(total), 0.8, 0.8, 0.8, 1, 1, 1)
        end
        GameTooltip:AddLine("Click: every window and command, and all your characters", 1, 1, 1)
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
        if ev == "PLAYER_LOGOUT" then SaveLogout(); return end
        if pending then return end
        pending = true
        C_Timer.After(0.5, function()
            pending = false
            Chars.Save()
            CUI.Home.Refresh("chars")
        end)
    end)
    -- items: gear and bags whenever they change, the bank while it is open
    local itemEvents = CreateFrame("Frame")
    for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "BAG_UPDATE",
                          "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED",
                          "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
                          "SKILL_LINES_CHANGED", "TRAIT_CONFIG_UPDATED", "PLAYER_TALENT_UPDATE" }) do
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
            CUI.Home.Refresh("items")
        end)
    end)
    pcall(HookTooltips)
    BuildMinimapButton()
    Chars.StartPace()
end

CUI:RegisterModule({
    key = "characters",
    name = "CysUI Home",
    addon = "CysUI",
    desc = "One window with every command, your favorites, a 3D view of your character and all your characters: rested XP, gold, items, currencies, professions. Also who-has-it lines on item tooltips. /cui, the minimap button or your own key.",
    onEnable = Chars.Enable,
    open = function() CUI:OpenConfig("Characters") end,
})

CUI:RegisterPage("Characters", function(page)
    local db = DB()
    local width = 480
    W.Header(page, "CysUI Home", width):SetPoint("TOPLEFT", 0, -4)
    W.Checkbox(page, "Show the minimap button", function() return db.minimap end,
        function(on) db.minimap = on; if mmb then mmb:SetShown(on) end end):SetPoint("TOPLEFT", 4, -34)
    W.Checkbox(page, "Close CysUI Home for Talent Planner and Spell ranks", function() return not CUI.Home.DB().stay end,
        function(on) CUI.Home.DB().stay = not on end):SetPoint("TOPLEFT", 4, -60)
    W.Checkbox(page, "Item tooltips: show which of your characters already have the item",
        function() return db.tooltip end, function(on) db.tooltip = on end):SetPoint("TOPLEFT", 4, -86)
    local open = W.Button(page, 130, 22, "Open CysUI Home", true)
    open:SetPoint("TOPLEFT", 4, -122)
    open:SetScript("OnClick", function() CUI.Home.Open() end)
    local favs = W.Button(page, 130, 22, "Reset Favorites")
    favs:SetPoint("LEFT", open, "RIGHT", 10, 0)
    favs:SetScript("OnClick", function() CUI.Home.DB().favs = nil; CUI.Home.Refresh() end)
    local clear = W.Button(page, 130, 22, "Clear the list")
    clear:SetPoint("LEFT", favs, "RIGHT", 10, 0)
    clear.danger = true
    clear:SetScript("OnClick", function()
        wipe(RestDB().chars); wipe(db.data); wipe(db.items); wipe(PaceDB().chars); Chars.Save(); Chars.SaveItems(bankOpen); CUI.Home.Refresh()
    end)
    W.Notes(page, 4, -160, width, "", {
        "Open it with /cui, the minimap button, or a key of your own: Options > Keybindings > AddOns.",
        "Home: your four Favorites on top and every other command under them. Right-click a command to put it in Favorites or take it out. Only modules that are switched on, and addons you have, are listed.",
        "What a command opens shows inside CysUI Home; the Home arrow on top takes you back. Typed on their own (/cysbest and so on) they open as their own window. Talent Planner and Spell ranks sit on the game's own windows.",
        "Settings: the last tab, or /cui settings.",
        "Your character on the left: drag to turn it, scroll to zoom, right-click to put it back.",
        "Characters: level, rested XP, gold and when you last played each one. Click one to see its gear, currencies and professions. Shift + right-click forgets it.",
        "Items: search the gear, bags and bank of every character. The bank is saved each time you open it, so visit the bank once on each character.",
        "Item tooltips list which of your characters already have that item (bags, bank or worn) - handy when you loot something for an alt.",
        "Missing a character? It is only saved after logging in on it with Cys's UI ticked in that character's AddOns list, on the same WoW account, and the game only writes it to disk on a normal logout or /reload (not a crash or Alt+F4). /cuichars list shows what is saved.",
        "Rested XP of the others is worked out from when they logged out: 5% of a level every 8 hours in an inn or city, a quarter of that elsewhere, up to 1.5 levels.",
        "/cuichars opens the Characters page, /cuichars items the Items page and /cyslegacy the Legacy page.",
    })
end)
