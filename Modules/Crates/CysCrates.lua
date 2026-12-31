--------------------------------------------------------------------------------
-- Cys's UI - Crate Tracker
--
-- A small window listing every crate in your bags that asks to be filled ("Fill the crate ..." in its tooltip),
-- with the items it needs and, on the far right, how many you carry: green in parentheses when you have enough.
-- Click a crate's heading to fold it. Opens by itself while a crate is in your bags (switch), or /cuicrates.
--
-- What each crate needs is read from the crate's own tooltip, so no item lists are kept here and new crates
-- work without an update.
-- At the Auction House it finds the cheapest way to fill them all and buys it, a click at a time; one button fills the
-- crates from your bags, and one at the trade representative hands in the sealed ones.
--------------------------------------------------------------------------------
_G["BINDING_NAME_CLICK CysCratesKeyButton:LeftButton"] = "CysUI Crates: fill the next one"

CysUI:RegisterModule({
    key = "crates", name = "Crate Tracker",
    desc = "Lists the crates in your bags, finds and buys the cheapest pack for each, fills them and hands in the sealed ones.",
    open = function() CysUI:OpenConfig("Crate Tracker") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T

local Crates = {}
CUI.Crates = Crates

CysUIDB.crates = CysUIDB.crates or {}
local db = CysUIDB.crates
-- when the window shows: "bags" = with Cys's Bags, docked beside them; "crate" = whenever a crate is in your
-- bags; "manual" = only /cuicrates. (Older saves had auto = false for manual.)
if db.show == nil then db.show = (db.auto == false) and "manual" or "bags" end
db.folded = db.folded or {}
db.skip = db.skip or {} -- [crateID] = true: left out of the plan (right-click its heading)
if db.autoCheck == nil then db.autoCheck = true end
if db.wheel == nil then db.wheel = true end -- the wheel over the fill button fills crates
db.ids = db.ids or {} -- [normalised item name] = itemID, remembered once seen

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local WIDTH, HEADER_H, ROW_H, CRATE_H, MAX_ROWS = 320, 26, 18, 22, 120
local TOP = HEADER_H + 4 -- where the list starts under the header
local BAR_W = 6 -- scroll bar width (only shown when the list is taller than the window)
local SLIM_W = 34 -- folded to a small strip (like the bags sidebar): crate icon + how many crates

--------------------------------------------------------------------------------
-- Reading the bags and the crates
--------------------------------------------------------------------------------
local function Norm(s)
    s = (s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    return s:lower():gsub("[^%w]", "")
end

local carried = {}   -- [normalised name] = count in your bags
local idByName = {}  -- [normalised name] = itemID (for icons and tooltips)
local crateIDs = {}  -- itemIDs of everything in your bags, in bag order (crates are picked from these)
local spotByID = {}  -- [itemID] = { bag, slot } of its first stack (for the crates)
local countByID = {} -- [itemID] = how many you carry (how many crates of one kind)
local writs = {}     -- Craftsman's Writs in your bags: { itemID, bag, slot, name, active }
db.writQ = db.writQ or {} -- [questID] = true for quests started from a writ
local spotByKey = {} -- [normalised name] = { bag, slot, n } of its biggest stack (what a click puts in)
local stacksByKey = {} -- [normalised name] = { size of each stack }: a pack has to come out of one stack

local function ScanBags()
    wipe(carried); wipe(crateIDs); wipe(spotByID); wipe(spotByKey); wipe(countByID); wipe(writs); wipe(stacksByKey)
    local seen = {}
    -- WoW Forever's reagent bag (bag 5) has no Enum entry there, so fall back to one past the normal bags,
    -- the same way Cys's Bags does (crates land in the reagent bag).
    local last = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag)
        or ((NUM_BAG_SLOTS or 4) + 1)
    for bag = 0, last do
        local n = C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, n do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then
                local name = info.itemName or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(info.itemID))
                    or (info.hyperlink and info.hyperlink:match("%[(.-)%]"))
                if name then
                    local k = Norm(name)
                    carried[k] = (carried[k] or 0) + (info.stackCount or 1)
                    stacksByKey[k] = stacksByKey[k] or {}
                    table.insert(stacksByKey[k], info.stackCount or 1)
                    local n = info.stackCount or 1
                    if not spotByKey[k] or n > spotByKey[k][3] then spotByKey[k] = { bag, slot, n } end
                    idByName[k] = info.itemID
                    db.ids[k] = info.itemID
                end
                countByID[info.itemID] = (countByID[info.itemID] or 0) + (info.stackCount or 1)
                if name and name:find("Writ:") then
                    local q = C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot)
                    if q and q.questID then db.writQ[q.questID] = true end
                    writs[#writs + 1] = { itemID = info.itemID, bag = bag, slot = slot, name = name,
                        active = q and q.isActive, questID = q and q.questID }
                end
                if not seen[info.itemID] then
                    seen[info.itemID] = true
                    spotByID[info.itemID] = { bag, slot }
                    crateIDs[#crateIDs + 1] = info.itemID
                end
            end
        end
    end
end

local cache, tries = {}, {} -- [itemID] = { name, reqs = { { count, name } } } or false
local waiting = false

-- Fallback reader: a hidden tooltip of our own (C_TooltipInfo can come back empty on WoW Forever)
local scanTip
local function ScanTipLines(itemID)
    if not scanTip then
        scanTip = CreateFrame("GameTooltip", "CysCratesScanTip", nil, "GameTooltipTemplate")
    end
    scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
    scanTip:ClearLines()
    local ok = pcall(scanTip.SetHyperlink, scanTip, "item:" .. itemID)
    if not ok then return end
    local lines = {}
    for i = 1, scanTip:NumLines() or 0 do
        local fs = _G["CysCratesScanTipTextLeft" .. i]
        local t = fs and fs:GetText()
        if type(t) == "string" and t ~= "" then lines[#lines + 1] = t end
    end
    scanTip:Hide()
    return #lines > 0 and lines or nil
end

local function TooltipLines(itemID)
    if C_TooltipInfo and C_TooltipInfo.GetItemByID then
        local ok, data = pcall(C_TooltipInfo.GetItemByID, itemID)
        if ok and data and data.lines then
            local lines = {}
            for _, l in ipairs(data.lines) do
                if type(l.leftText) == "string" and l.leftText ~= "" then lines[#lines + 1] = l.leftText end
            end
            if #lines > 0 then return lines end
        end
    end
    return ScanTipLines(itemID)
end

local SKIP = { charge = true, charges = true, slot = true, slots = true }

-- Item IDs of things crates ask for, so their icons and tooltips work before you have ever carried them.
-- Anything not listed is learned the first time it is in your bags.
local KNOWN = {
    ["Handful of Copper Bolts"] = 4359, ["Copper Tube"] = 4361, ["Copper Modulator"] = 4363,
    ["Strange Dust"] = 10940, ["Lesser Magic Essence"] = 10938, ["Greater Magic Essence"] = 10939,
    ["Small Glimmering Shard"] = 10978, ["Large Glimmering Shard"] = 11084,
    ["Peacebloom"] = 2447, ["Silverleaf"] = 765, ["Earthroot"] = 2449, ["Mageroyal"] = 785, ["Briarthorn"] = 2450,
    ["Vision Dust"] = 11176, ["Greater Mystic Essence"] = 11135, ["Small Radiant Shard"] = 11177,
    ["Large Radiant Shard"] = 11178, ["Soul Dust"] = 11083, ["Greater Astral Essence"] = 11082,
    ["Small Glowing Shard"] = 11138, ["Large Glowing Shard"] = 11139,
    ["Mageweave Cloth"] = 4338, ["Bolt of Mageweave"] = 4339, ["Heavy Leather"] = 4234, ["Cured Heavy Hide"] = 4236,
    ["Gold Ore"] = 2776, ["Mithril Ore"] = 3858, ["Mechanical Repair Kit"] = 11590,
    ["Wintersbite"] = 3819, ["Firebloom"] = 4625, ["Purple Lotus"] = 8831, ["Arthas' Tears"] = 8836,
    ["Liferoot"] = 3357, ["Fadeleaf"] = 3818, ["Goldthorn"] = 3821, ["Khadgar's Whisker"] = 3358,
}
local KNOWN_IDS = {}
for name, id in pairs(KNOWN) do KNOWN_IDS[Norm(name)] = id end

-- Every item Cys's Auction House has seen, by name (its scan keeps names[itemID]). Rebuilt at most every 30 s,
-- and only when a lookup misses.
local ahIDs, ahBuilt = nil, nil
local function AHItemID(key)
    local names = CysAHDB and CysAHDB.names
    if type(names) ~= "table" then return nil end
    if ahIDs and ahIDs[key] then return ahIDs[key] end
    local now = GetTime and GetTime() or 0
    if ahBuilt and now - ahBuilt < 30 then return nil end
    ahBuilt = now
    ahIDs = {}
    for id, n in pairs(names) do
        if type(id) == "number" and type(n) == "string" and n ~= "" then ahIDs[Norm(n)] = id end
    end
    return ahIDs[key]
end

local function Analyze(itemID)
    if cache[itemID] ~= nil then return cache[itemID] end
    if C_Item and C_Item.IsItemDataCachedByID and not C_Item.IsItemDataCachedByID(itemID) then
        tries[itemID] = (tries[itemID] or 0) + 1
        if tries[itemID] <= 20 then
            if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
            waiting = true
            return nil
        end
    end
    local lines = TooltipLines(itemID)
    if not lines then
        tries[itemID] = (tries[itemID] or 0) + 1
        if tries[itemID] > 20 then cache[itemID] = false else waiting = true end
        return nil
    end
    local isCrate = false
    for _, text in ipairs(lines) do
        if text:find("[Ff]ill the crate") then isCrate = true break end
    end
    if not isCrate then
        -- the "Use:" text of new items can arrive a moment after the name: retry items that mention a crate
        local crateish = false
        for _, text in ipairs(lines) do if text:lower():find("crate") then crateish = true break end end
        tries[itemID] = (tries[itemID] or 0) + 1
        if crateish and tries[itemID] <= 20 then waiting = true return nil end
        cache[itemID] = false return false
    end
    local reqs = {}
    for i = 2, #lines do
        for line in lines[i]:gmatch("[^\n]+") do
            line = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^[^%w]+", "")
            local count, name = line:match("^%s*(%d+)%s*[xX]?%s+(.-)%s*$")
            if count and name and #name > 2 and not SKIP[name:lower()] then
                reqs[#reqs + 1] = { count = tonumber(count), name = name, key = Norm(name) }
            end
        end
    end
    if #reqs == 0 then
        tries[itemID] = (tries[itemID] or 0) + 1
        if tries[itemID] <= 20 then waiting = true return nil end
        cache[itemID] = false return false
    end
    local any = false -- one of the packs fills it
    for _, text in ipairs(lines) do if text:lower():find("one of") then any = true break end end
    cache[itemID] = { name = lines[1], reqs = reqs, any = any }
    return cache[itemID]
end

-- the crates in your bags, each with what it needs and what you carry
function Crates.List()
    waiting = false
    ScanBags()
    local list = {}
    for _, itemID in ipairs(crateIDs) do
        local c = Analyze(itemID)
        if c then
            local ready = 0
            for i, r in ipairs(c.reqs) do
                r.have = carried[r.key] or 0
                r.itemID = r.itemID or Crates.PackID(itemID, c.reqs, i) or idByName[r.key] or db.ids[r.key] or AHItemID(r.key) or KNOWN_IDS[r.key]
                if r.itemID and not db.ids[r.key] then db.ids[r.key] = r.itemID end
                if not r.itemID and C_Item and C_Item.GetItemInfoInstant then
                    -- items you don't carry: the game knows many by name once it has seen them anywhere
                    local ok, id = pcall(C_Item.GetItemInfoInstant, r.name)
                    if ok and type(id) == "number" then r.itemID = id; db.ids[r.key] = id end
                end
                if r.have >= r.count then ready = ready + 1 end
            end
            list[#list + 1] = { itemID = itemID, name = c.name, reqs = c.reqs, ready = ready, n = countByID[itemID] or 1,
                any = c.any or Crates.PackID(itemID, c.reqs, 1) ~= nil }
        end
    end
    Crates.AddWrits(list)
    return list
end

-- Craftsman's Writs: a writ not started yet shows the item its name asks for (click its heading to start the
-- quest); a started one shows the quest's objectives with exact counts.
local function ReqFor(name, count)
    local key = Norm(name)
    local id = idByName[key] or db.ids[key] or AHItemID(key) or KNOWN_IDS[key]
    if not id and C_Item and C_Item.GetItemInfoInstant then
        local ok, v = pcall(C_Item.GetItemInfoInstant, name)
        if ok and type(v) == "number" then id = v end
    end
    if id then db.ids[key] = id end
    return { name = name, key = key, count = count, have = carried[key] or 0, itemID = id }
end

function Crates.AddWrits(list)
    local Q = C_QuestLog
    local inLog = {}
    if Q and Q.GetNumQuestLogEntries and Q.GetInfo and Q.GetQuestObjectives then
        for i = 1, (Q.GetNumQuestLogEntries() or 0) do
            local info = Q.GetInfo(i)
            local qid = info and not info.isHeader and info.questID
            local title = info and info.title
            if qid and (db.writQ[qid] or (type(title) == "string" and title:find("Writ"))) then
                db.writQ[qid] = true
                inLog[qid] = true
                local reqs, ready = {}, 0
                for _, o in ipairs(Q.GetQuestObjectives(qid) or {}) do
                    local text = type(o.text) == "string" and o.text or ""
                    local nm = text:gsub("^%s*%d+%s*/%s*%d+%s*", ""):gsub(":?%s*%d+%s*/%s*%d+%s*$", "")
                    if nm ~= "" and o.numRequired and o.numRequired > 0 then
                        local r = ReqFor(nm, o.numRequired)
                        if r.have == 0 and o.numFulfilled then r.have = o.numFulfilled end
                        if r.have >= r.count then ready = ready + 1 end
                        reqs[#reqs + 1] = r
                    end
                end
                list[#list + 1] = { writ = true, fold = "q" .. qid, name = title, reqs = reqs, ready = ready, n = 1 }
            end
        end
    end
    -- writs in your bags whose quest isn't started yet (one heading per kind)
    local seen = {}
    for _, w in ipairs(writs) do
        if not (w.questID and inLog[w.questID]) and not w.active and not seen[w.itemID] then
            seen[w.itemID] = true
            local want = w.name:match("Writ:%s*(.+)$")
            local reqs = want and { ReqFor(want, nil) } or {}
            list[#list + 1] = { writ = true, itemID = w.itemID, fold = w.itemID, name = w.name, reqs = reqs,
                ready = 0, n = countByID[w.itemID] or 1, startMacro = format("/use %d %d", w.bag, w.slot) }
        end
    end
end

local function Money(c)
    local ok, s = pcall(GetMoneyString, c, true)
    if ok and type(s) == "string" then return s end
    return format("%dg %ds", floor(c / 10000), floor(c / 100) % 100)
end

--------------------------------------------------------------------------------
-- Prices, the cheapest plan, and buying
--
-- A Waylaid crate takes ANY ONE of the packs in its tooltip. Every crate gets the pack that costs least on top of
-- what you own, taking the Auction House offers one price at a time, so ten crates of a kind don't all count on the
-- same five cheap auctions. The prices are our own searches at the Auction House; without them, the last scan of an
-- auction addon (CUI.Worth.Auction) gives an estimate, marked with ~.
-- Buying: one click asks the game for the real price, the next one buys. It never pays more than the plan said.
--------------------------------------------------------------------------------
-- Known crates: [crate] = { rank 1-4, itemID and how many, ... }, the packs in the order of the tooltip. Only used to
-- know the items before you have ever seen them; what a crate needs is still read from its own tooltip.
local PACKS = {
    [248683] = { 1, 2770, 20, 2771, 20 }, [248687] = { 2, 2775, 10, 2772, 20 },
    [248692] = { 3, 2776, 10, 3858, 20 }, [248697] = { 4, 7911, 10, 10620, 20, 11370, 20 },
    [248703] = { 1, 2840, 20, 3576, 20, 2841, 10 }, [248706] = { 2, 2842, 10, 3575, 20 },
    [248709] = { 3, 3860, 20, 3859, 15, 3577, 10 }, [248712] = { 4, 11371, 2, 6037, 10, 12359, 20 },
    [248682] = { 1, 2447, 20, 765, 20, 2449, 10, 785, 10, 2450, 10 },
    [248686] = { 2, 3820, 10, 2453, 10, 3355, 10, 3369, 10, 3356, 10 },
    [248690] = { 3, 3357, 20, 3818, 10, 3821, 10, 3358, 10 }, [248691] = { 3, 3819, 10, 4625, 10, 8831, 20, 8836, 10 },
    [248695] = { 4, 13464, 10, 8838, 20, 8839, 10, 8845, 10, 8846, 10 },
    [248696] = { 4, 13463, 20, 13465, 20, 13466, 20, 13467, 20 },
    [248704] = { 1, 4359, 16, 4361, 16, 4363, 4 }, [248707] = { 2, 4371, 8, 4375, 7, 4382, 4, 10558, 45 },
    [248710] = { 3, 4387, 8, 10559, 5, 10560, 12, 10561, 5 }, [248713] = { 4, 15994, 5, 18631, 5, 16000, 2 },
    [248684] = { 1, 2589, 40, 2318, 20 }, [248688] = { 2, 2592, 20, 4306, 40, 2319, 20 },
    [248693] = { 3, 4338, 40, 4234, 20 }, [248698] = { 4, 14047, 40, 4304, 20, 8170, 20 },
    [248702] = { 1, 4231, 2, 2996, 20 }, [248705] = { 2, 2997, 6, 4305, 10, 4233, 2 },
    [248708] = { 3, 4339, 8, 4236, 2 }, [248711] = { 4, 14048, 8, 8172, 2 },
    [248685] = { 1, 10940, 20, 10939, 4, 10978, 6, 11084, 2 }, [248689] = { 2, 11083, 20, 11082, 4, 11138, 6, 11139, 2 },
    [248694] = { 3, 11137, 20, 11135, 4, 11177, 6, 11178, 2 }, [248699] = { 4, 11176, 20, 11175, 4, 14343, 6, 14344, 2 },
}
-- the item of the i-th pack of a crate, when its tooltip lists the same packs as the table
function Crates.PackID(crateID, reqs, i)
    local p = PACKS[crateID]
    if not p or #reqs ~= (#p - 1) / 2 then return nil end
    for n, r in ipairs(reqs) do if r.count ~= p[n * 2 + 1] then return nil end end
    return p[i * 2]
end

-- Sealed crates: five ranks in each of three qualities
local SEALED = {}
for _, first in ipairs({ 248765, 248770, 248775 }) do for rank = 1, 5 do SEALED[first + rank - 1] = rank end end
db.sealed = db.sealed or {} -- ["crate:item"] = the sealed crate that pack gave the last time
local function SealedRank(crateID, itemID)
    local got = db.sealed[crateID .. ":" .. tostring(itemID)]
    return got and SEALED[got] or PACKS[crateID] and PACKS[crateID][1] or 0
end

local AH = { open = false, live = {}, queue = {}, held = {} }
Crates.AH = AH
local FRESH, ANSWER = 120, 8 -- seconds a price counts as current; seconds to wait for an answer
CysUICharDB.crateMail = CysUICharDB.crateMail or {} -- [itemID] = { n bought, bags before, time }: still in the mail
local mail = CysUICharDB.crateMail

local function InBags(itemID) return countByID[itemID] or 0 end
local function InMail(itemID)
    local m = mail[itemID]
    if not m then return 0 end
    local left = m[2] + m[1] - InBags(itemID)
    if left <= 0 or time() - m[3] > 86400 then mail[itemID] = nil return 0 end
    return min(left, m[1])
end
Crates.InMail = InMail

local function Offers(itemID)
    local d = itemID and AH.live[itemID]
    if d then return d.offers, false end
    local each = itemID and CUI.Worth and CUI.Worth.Auction(nil, itemID)
    if each then return { { each, math.huge } }, true end
end
-- copper for one of an item (used for writs too), and true when it is an estimate
Crates.Price = function(itemID)
    local offers, guess = Offers(itemID)
    return offers and offers[1] and offers[1][1] or nil, guess
end

-- What `need` more of an item cost, going on from where the plan is with it. nil = there aren't enough.
local function Take(s, need)
    local t = { own = s.own, i = s.i, used = s.used, buy = 0, cost = 0 }
    local mine = min(need, s.own)
    t.own, need = s.own - mine, need - mine
    while need > 0 do
        local o = s.offers[t.i]
        if not o then return nil end
        local n = min(need, o[2] - t.used)
        t.buy, t.cost, t.used, need = t.buy + n, t.cost + n * o[1], t.used + n, need - n
        if t.used >= o[2] then t.i, t.used = t.i + 1, 0 end
    end
    return t
end
local function Start(itemID)
    local offers, guess = Offers(itemID)
    return { own = InBags(itemID) + InMail(itemID), i = 1, used = 0, offers = offers or {}, known = offers ~= nil,
        guess = guess, buy = 0, cost = 0 }
end

-- The plan for a list of crates: { cost, crates, short = can't be filled, guess, items = { [itemID] = state },
-- order = { itemIDs to buy }, missing = { itemIDs without a current price } }. Each crate gets c.cost, c.pick[key].
function Crates.Plan(list)
    local plan = { cost = 0, crates = 0, short = 0, items = {}, order = {}, missing = {} }
    local listed = {}
    local function State(id)
        plan.items[id] = plan.items[id] or Start(id)
        return plan.items[id]
    end
    for _, c in ipairs(list) do
        c.pick, c.cost, c.guess, c.short = {}, 0, nil, 0
        if not c.writ and not db.skip[c.itemID] then
            for _, q in ipairs(c.reqs) do
                local d = q.itemID and AH.live[q.itemID]
                if q.itemID and (not d or GetTime() - d.at > FRESH) and not listed[q.itemID] then
                    listed[q.itemID] = true
                    plan.missing[#plan.missing + 1] = q.itemID
                end
            end
            for _ = 1, c.n do
                plan.crates = plan.crates + 1
                local best, bt
                for _, q in ipairs(c.reqs) do
                    local t = q.itemID and Take(State(q.itemID), q.count)
                    if t and (not bt or t.cost < bt.cost or t.cost == bt.cost and t.buy < bt.buy) then best, bt = q, t end
                end
                if best then
                    local s = State(best.itemID)
                    s.own, s.i, s.used, s.buy, s.cost = bt.own, bt.i, bt.used, s.buy + bt.buy, s.cost + bt.cost
                    if bt.buy > 0 and not s.listed then
                        s.listed = true
                        plan.order[#plan.order + 1] = best.itemID
                    end
                    s.name = best.name
                    c.pick[best.key] = (c.pick[best.key] or 0) + 1
                    c.cost, plan.cost = c.cost + bt.cost, plan.cost + bt.cost
                    if s.guess and bt.buy > 0 then c.guess, plan.guess = true, true end
                else
                    c.short, plan.short = c.short + 1, plan.short + 1
                end
            end
        end
    end
    return plan
end

-- one crate with this pack: cost, estimate; nil, reason when it can't be had
local function PackCost(q)
    if not q.itemID then return nil end
    local s = Start(q.itemID)
    local t = Take(s, q.count)
    if t then return t.cost, s.guess and t.buy > 0 end
    return nil, s.known and (#s.offers == 0 and "none for sale" or "too few") or nil
end

--------------------------------------------------------------------------------
-- Filling: one crate per click, scroll notch or key press (the game wants a press for each), and always the same
-- kind of crate until none of it can be filled any more. Then presses do nothing until there was a short pause, so
-- a wheel that is still turning doesn't start on the next kind.
--   Run.id = the kind being filled, Run.pick = the kind chosen in the dropdown, Run.filled = how many so far
--   Run.wait = { crate, n, at, to }: the last press, until the bags show it (or it failed)
--------------------------------------------------------------------------------
local Run = { filled = 0, PAUSE = 1.2, WAIT = 3 }
Crates.Run = Run

-- how many crates one pack can fill, each from a single stack
local function Whole(q)
    local n = 0
    for _, size in ipairs(stacksByKey[q.key] or {}) do n = n + floor(size / q.count) end
    return n
end

-- The pack to use for a crate and how many of this kind can be filled now. With several whole packs: the one that
-- gives the better sealed crate, then the one that is worth least. 0 = enough of it, but in stacks that are too small.
function Run.Best(c)
    local best, rank, worth, one
    local total = 0
    for _, q in ipairs(c.reqs) do
        if q.have >= q.count and spotByKey[q.key] and spotByID[c.itemID] then
            local whole = Whole(q)
            total = total + whole
            local each = q.itemID and Crates.Price(q.itemID)
            local r, w, o = SealedRank(c.itemID, q.itemID), each and each * q.count or math.huge, whole > 0
            if not best or (o and not one) or (o == one and (r > rank or (r == rank and w < worth))) then
                best, rank, worth, one = q, r, w, o
            end
        end
    end
    return best, min(total, c.n)
end

-- The next crate to fill: the kind being filled, else the chosen kind, else the first one with a whole pack.
-- Returns crate, pack, how many of this kind, and every kind that can be filled { { c, q, n } ... }.
function Crates.NextFill(list)
    local kinds, split = {}, nil
    for _, c in ipairs(list) do
        if not c.writ and not db.skip[c.itemID] then
            local q, n = Run.Best(c)
            if q and n > 0 then kinds[#kinds + 1] = { c = c, q = q, n = n }
            elseif q and not split then split = { c = c, q = q, n = 0 } end
        end
    end
    local now
    for _, id in ipairs({ Run.id or 0, Run.pick or 0 }) do
        for _, k in ipairs(kinds) do if not now and k.c.itemID == id then now = k end end
    end
    now = now or kinds[1] or split
    if now then return now.c, now.q, now.n, kinds end
    return nil, nil, 0, kinds
end

function Run.Name(c) return (tostring(c.name or "Crate"):gsub("^Waylaid Crate: ", "")) end

local soon = false
local function Update()
    if soon then return end
    soon = true
    C_Timer.After(0.05, function() soon = false; Crates.Refresh() end)
end
local function Say(text, bad)
    AH.msg, AH.bad, AH.msgAt = text, bad, GetTime()
    C_Timer.After(20.5, Update) -- then the total is back
end

-- Searching: one item at a time, whenever the game takes the next message
local function Ready()
    return not C_AuctionHouse.IsThrottledMessageSystemReady or C_AuctionHouse.IsThrottledMessageSystemReady()
end
local function Pump()
    if not AH.open then return end
    if AH.asking then
        -- the game says nothing at all when an item has no auctions: it is only ready for the next question
        local none = AH.readyAt and GetTime() - AH.readyAt >= 1
        if not none and GetTime() - AH.askedAt < ANSWER then return end
        if none then AH.live[AH.asking] = { offers = {}, at = GetTime(), kind = "commodity" } end
        AH.asking = nil
        AH.done = AH.done + 1
        Update()
    end
    if AH.buy or #AH.queue == 0 or not Ready() then return end
    local id = tremove(AH.queue, 1)
    AH.asking, AH.askedAt, AH.readyAt = id, GetTime(), nil
    local key = C_AuctionHouse.MakeItemKey(id)
    if C_AuctionHouse.GetItemKeyInfo then pcall(C_AuctionHouse.GetItemKeyInfo, key) end
    local ok = pcall(C_AuctionHouse.SendSearchQuery, key, { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }, false)
    if not ok then AH.askedAt = -ANSWER end
end
function AH.Check(ids)
    if not AH.open then return end
    if not AH.asking and #AH.queue == 0 then AH.done, AH.total = 0, 0 end
    for _, id in ipairs(ids) do
        local there = AH.asking == id
        for _, q in ipairs(AH.queue) do there = there or q == id end
        if not there then AH.queue[#AH.queue + 1] = id; AH.total = AH.total + 1 end
    end
    Pump()
    Update()
end
local function Checking() return AH.asking ~= nil or #AH.queue > 0 end

local function Got(id, offers, kind)
    table.sort(offers, function(a, b) return a[1] < b[1] end)
    AH.live[id] = { offers = offers, at = GetTime(), kind = kind }
    if AH.asking == id then
        AH.asking = nil
        AH.done = AH.done + 1
        Pump()
    end
    Update()
end
local function ReadCommodity(id)
    if not (AH.asking == id or AH.live[id]) then return end -- somebody else's search
    local offers = {}
    for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(id) or 0 do
        local r = C_AuctionHouse.GetCommoditySearchResultInfo(id, i)
        local n = r and r.unitPrice and (r.quantity or 0) - (r.numOwnerItems or 0) or 0 -- not your own auctions
        if n > 0 then offers[#offers + 1] = { r.unitPrice, n } end
    end
    Got(id, offers, "commodity")
end
local function ReadItem(key)
    local id = type(key) == "table" and key.itemID
    if not id or not (AH.asking == id or AH.live[id]) then return end
    local offers = {}
    for i = 1, C_AuctionHouse.GetNumItemSearchResults(key) or 0 do
        local r = C_AuctionHouse.GetItemSearchResultInfo(key, i)
        if r and r.buyoutAmount and not r.containsOwnerItem and (r.quantity or 0) > 0 then
            offers[#offers + 1] = { r.buyoutAmount, r.quantity }
        end
    end
    Got(id, offers, "item")
end

-- Buying. AH.buy = { id, n, name, cap = the most the plan pays, state = "ask" | "confirm" | "paid", total, at }
function AH.NextBuy(plan)
    for _, id in ipairs(plan.order) do
        local s, d = plan.items[id], AH.live[id]
        if d and d.kind == "commodity" and s.buy > 0 and not AH.held[id] then return id, s end
    end
end
local function StopBuying(cancel)
    if AH.buy and cancel and AH.buy.state ~= "paid" and C_AuctionHouse.CancelCommoditiesPurchase then
        pcall(C_AuctionHouse.CancelCommoditiesPurchase)
    end
    AH.buy = nil
    Update()
end
function AH.Ask(id, s)
    if AH.buy or Checking() or not AH.open then return end
    if GetMoney() < s.cost then Say("Not enough gold: " .. Money(s.cost) .. " needed.", true) Update() return end
    AH.buy = { id = id, n = s.buy, name = s.name, cap = math.ceil(s.cost), state = "ask", at = GetTime(), bags = InBags(id) }
    AH.msg = nil
    C_AuctionHouse.StartCommoditiesPurchase(id, s.buy)
    Update()
end
function AH.Confirm()
    local b = AH.buy
    if not b or b.state ~= "confirm" or GetTime() - b.at < 0.3 then return end -- (a double-click doesn't buy)
    if GetMoney() < b.total then Say("Not enough gold: " .. Money(b.total) .. " needed.", true) StopBuying(true) return end
    b.state, b.at = "paid", GetTime()
    C_AuctionHouse.ConfirmCommoditiesPurchase(b.id, b.n)
    Update()
end
function AH.Cancel() StopBuying(true) end
local function Again(id) AH.live[id] = nil; AH.Check({ id }) end

local function OnQuote(total)
    local b = AH.buy
    if not b or b.state ~= "ask" or type(total) ~= "number" then return end
    if total <= b.cap then
        b.state, b.total, b.at = "confirm", total, GetTime()
        Update()
    else
        Say("The price went up to " .. Money(total) .. ". Not bought.", true)
        StopBuying(true)
        Again(b.id)
    end
end
local function OnNoQuote()
    local b = AH.buy
    if not b or b.state == "paid" then return end
    Say(b.name .. " isn't for sale at that price any more.", true)
    StopBuying(true)
    Again(b.id)
end
local function OnBought(ok)
    local b = AH.buy
    if not b or b.state ~= "paid" then return end
    if ok then
        local m = mail[b.id]
        if InMail(b.id) > 0 then m[1], m[3] = m[1] + b.n, time() else mail[b.id] = { b.n, b.bags, time() } end
        Say(format("Bought %d %s for %s. It's in your mail.", b.n, b.name, Money(b.total)))
    else
        Say("The Auction House didn't sell it. Checking the price again.", true)
    end
    StopBuying()
    Again(b.id)
end
-- answers that never came
local function Waited()
    local b = AH.buy
    if not b then return end
    local s = GetTime() - b.at
    if b.state == "ask" and s > 10 then
        Say("No answer about the price. Try again.", true)
        StopBuying(true)
    elseif b.state == "confirm" and s > 40 then
        Say("The price is only good for a short time. Ask again.")
        StopBuying(true)
    elseif b.state == "paid" and s > 15 then
        AH.held[b.id] = true -- it may have been bought after all: don't offer it again on this visit
        Say("No answer. Look in your mail before you buy " .. b.name .. " again.", true)
        StopBuying()
    end
end

local aev = CreateFrame("Frame")
for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED",
    "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "COMMODITY_PRICE_UPDATED", "COMMODITY_PRICE_UNAVAILABLE",
    "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED" }) do
    pcall(aev.RegisterEvent, aev, e)
end
aev:SetScript("OnEvent", function(_, e, a, b)
    if e == "AUCTION_HOUSE_SHOW" then
        AH.open, AH.auto = C_AuctionHouse and C_AuctionHouse.SendSearchQuery and true or false, false
        wipe(AH.held)
        AH.msg, AH.buy = nil, nil
        if AH.open and not AH.tick then
            AH.tick = C_Timer.NewTicker(1, function() Pump(); Waited() end)
        end
        Update()
    elseif e == "COMMODITY_PURCHASE_SUCCEEDED" or e == "COMMODITY_PURCHASE_FAILED" then
        OnBought(e == "COMMODITY_PURCHASE_SUCCEEDED") -- (can come just after the window closed)
    elseif e == "AUCTION_HOUSE_CLOSED" then
        AH.open = false
        if AH.tick then AH.tick:Cancel(); AH.tick = nil end
        wipe(AH.queue)
        AH.asking = nil
        if AH.buy and AH.buy.state ~= "paid" then StopBuying(true) end
    elseif not AH.open then return
    elseif e == "COMMODITY_SEARCH_RESULTS_UPDATED" then ReadCommodity(a)
    elseif e == "ITEM_SEARCH_RESULTS_UPDATED" then ReadItem(a)
    elseif e == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
        if AH.asking and not AH.readyAt then AH.readyAt = GetTime(); C_Timer.After(1.05, Pump) end
        Pump()
    elseif e == "COMMODITY_PRICE_UPDATED" then OnQuote(b)
    elseif e == "COMMODITY_PRICE_UNAVAILABLE" then OnNoQuote() end
end)

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------
local frame, rows = nil, {}

local function ItemIcon(itemID)
    if not itemID then return nil end
    local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)
    if icon == 134400 then return nil end -- the game's "?" while it doesn't know the item yet
    return icon
end

-- Click a needed item to put it in its crate: does what right-clicking the crate and then the item in your bags
-- does. Using items is protected, so it is one secure button laid over the row you point at (out of combat only;
-- it hides itself when a fight starts).
local fill
local function RowTip(row, owner)
    GameTooltip:SetOwner(owner or row, "ANCHOR_RIGHT")
    if row.itemID then pcall(GameTooltip.SetItemByID, GameTooltip, row.itemID) end
    local tip = row.tip
    if row.fillMacro or row.searchName or tip then GameTooltip:AddLine(" ") end
    for _, l in ipairs(tip or {}) do GameTooltip:AddLine(l, 1, 1, 1, true) end
    if row.fillMacro then
        GameTooltip:AddLine(row.fillHint or "Click to put it in the crate", T.accent[1], T.accent[2], T.accent[3], true)
    end
    if row.split then GameTooltip:AddLine(row.split, 1, 0.6, 0.2, true) end
    if row.canSkip then
        GameTooltip:AddLine(db.skip[row.crate] and "Right-click to count it again" or "Right-click to leave it out", T.accent[1], T.accent[2], T.accent[3])
    end
    if row.searchName then
        GameTooltip:AddLine("Shift-click to search the Auction House", T.accent[1], T.accent[2], T.accent[3])
    end
    GameTooltip:Show()
end

-- Shift-click: the item's name goes into the Auction House search box (or a link into chat when the AH is closed)
function Crates.Search(row)
    local name = row and row.searchName
    if not name then return end
    local ah = _G.AuctionHouseFrame
    local box = ah and ah:IsShown() and ah.SearchBar and ah.SearchBar.SearchBox
    if box then
        box:SetText(name)
        box:SetFocus()
        box:HighlightText(0, 0)
        return
    end
    local link
    if row.itemID and C_Item and C_Item.GetItemInfo then
        local ok, _, l = pcall(C_Item.GetItemInfo, row.itemID)
        if ok then link = l end
    end
    if ChatEdit_InsertLink then ChatEdit_InsertLink(link or name) end
end

local function FillButton()
    if fill then return fill end
    fill = CreateFrame("Button", "CysCratesFillButton", UIParent, "SecureActionButtonTemplate, SecureHandlerStateTemplate")
    fill:SetFrameStrata("DIALOG")
    fill:RegisterForClicks("LeftButtonUp")
    fill:SetAttribute("useOnKeyDown", false)
    fill:SetAttribute("type", "macro")
    fill:SetAttribute("shift-type1", "none") -- Shift-click searches instead of filling
    fill:HookScript("OnClick", function(self) if IsShiftKeyDown() and self.row then Crates.Search(self.row) end end)
    fill:HookScript("PreClick", function(self)
        if InCombatLockdown() then return end
        self:SetAttribute("type", nil)
        local row = self.row
        if not row or IsShiftKeyDown() then return end
        if row == frame.foot.go then Run.Press(self, true) else Run.PressRow(self, row) end
    end)
    fill:Hide()
    fill:SetAttribute("_onstate-combat", [[ if newstate == "in" then self:Hide() self:ClearBindings() end ]])
    RegisterStateDriver(fill, "combat", "[combat] in; out")
    fill:SetScript("OnEnter", function(self)
        local r = self.row
        if r and r:IsVisible() and r.itemID then r.hl:Show(); RowTip(r, self) end
    end)
    fill:SetScript("OnLeave", function(self)
        if self.row then self.row.hl:Hide() end
        GameTooltip:Hide()
        Crates.HideFill()
    end)
    return fill
end

-- While the mouse is on the fill button at the bottom, the wheel presses it. Windows under it that scroll would take
-- the wheel first (CysUI Home), so they let go of it for that time.
function Run.Wheel(on)
    if InCombatLockdown() or not fill then return end
    if on and not Run.wheel then
        Run.wheel = {}
        local p = frame
        while p and p ~= UIParent do
            if p.IsMouseWheelEnabled and p:IsMouseWheelEnabled() then
                Run.wheel[#Run.wheel + 1] = p
                p:EnableMouseWheel(false)
            end
            p = p:GetParent()
        end
        SetOverrideBindingClick(fill, true, "MOUSEWHEELUP", "CysCratesKeyButton", "LeftButton")
        SetOverrideBindingClick(fill, true, "MOUSEWHEELDOWN", "CysCratesKeyButton", "LeftButton")
    elseif not on and Run.wheel then
        ClearOverrideBindings(fill)
        for _, p in ipairs(Run.wheel) do p:EnableMouseWheel(true) end
        Run.wheel = nil
    end
end

local function HideFill()
    if InCombatLockdown() then return end
    Run.Wheel(false)
    if fill and fill:IsShown() then fill:Hide() end
end
Crates.HideFill = HideFill

-- after the bags changed: did the last click fill its crate, and which sealed crate came out?
local function CheckFilled()
    local w = Crates.watch
    if not w then return end
    if GetTime() - w.at > 10 then Crates.watch = nil return end
    if (countByID[w.crate] or 0) >= w.n then return end
    for id, had in pairs(w.sealed) do
        if (countByID[id] or 0) > had then
            if w.item then db.sealed[w.crate .. ":" .. w.item] = id end
            Crates.watch = nil
            return
        end
    end
end

local function ShowFill(row)
    if not row.fillMacro or InCombatLockdown() then return end
    local ok, l, b, w, h = pcall(function()
        local s = row:GetEffectiveScale() / UIParent:GetEffectiveScale()
        local l, b, w, h = row:GetLeft(), row:GetBottom(), row:GetWidth(), row:GetHeight()
        -- only rows fully inside the scrolled view
        local sb, st = frame.scroll:GetBottom(), frame.scroll:GetTop()
        if not row.free and (b < sb - 0.5 or b + h > st + 0.5) then return nil end
        return l * s, b * s, w * s, h * s
    end)
    if not ok or not l then return end
    local f = FillButton()
    f.row = row
    f:SetAttribute("macrotext", row.fillMacro)
    f:ClearAllPoints()
    f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l, b)
    f:SetSize(w, h)
    f:Show()
    Run.Wheel(row == frame.foot.go and db.wheel)
end

-- Windows where using an item from the bags sells it, trades it or puts it away
function Run.Blocked()
    local M, E = C_PlayerInteractionManager, Enum and Enum.PlayerInteractionType
    local function At(kind) return M and M.IsInteractingWithNpcOfType and E and E[kind] and M.IsInteractingWithNpcOfType(E[kind]) end
    local function Open(name) local f = _G[name] return f and f:IsShown() end
    if Open("MerchantFrame") or At("Merchant") then return "the vendor" end
    if Open("TradeFrame") then return "the trade window" end
    if Open("GuildBankFrame") or At("GuildBanker") then return "the guild bank" end
    if Open("BankFrame") or At("Banker") then return "the bank" end
    if Open("SendMailFrame") then return "the Send Mail page" end
end

function Run.Tell(text)
    if Run.told == text and GetTime() - (Run.toldAt or 0) < 4 then return end
    Run.told, Run.toldAt = text, GetTime()
    print("|cffffd200Crates|r " .. text)
end

-- the last crate is still being filled
function Run.Busy()
    local w = Run.wait
    if not w then return false end
    if UnitCastingInfo and UnitCastingInfo("player") then return true end
    if GetTime() - w.at < Run.WAIT then return true end
    Run.wait = nil
    return false
end

-- may this press do something? (too fast, still turning after the last one, a vendor open)
function Run.Free()
    local now = GetTime()
    if Run.hold then
        if now < Run.hold then Run.hold = now + Run.PAUSE return false end
        Run.hold = nil
    end
    if Run.Busy() then return false end
    local where = Run.Blocked()
    if where then Run.Tell("close " .. where .. " first, then fill crates.") return false end
    return true
end

function Run.Arm(button, crateID, itemID, macro)
    Run.last = GetTime()
    local w = { crate = crateID, item = itemID, n = countByID[crateID] or 0, sealed = {}, at = GetTime() }
    for id in pairs(SEALED) do w.sealed[id] = countByID[id] or 0 end
    Crates.watch = w
    if Run.id ~= crateID then Run.id, Run.filled = crateID, 0 end
    Run.wait = { crate = crateID, n = w.n, at = GetTime() }
    button:SetAttribute("type", "macro")
    button:SetAttribute("macrotext", macro)
end

-- the fill button, the wheel over it and the key: the bags are read again, so the spots are always right
function Run.Press(button, mouse)
    if not Run.Free() then return end
    if GetTime() - (Run.last or 0) > 20 then Run.id = nil end -- a new start
    local list = Crates.List()
    local c, q, n = Crates.NextFill(list)
    if Run.id and c and c.itemID ~= Run.id then -- the kind ran out some other way: the same pause
        Run.id, Run.hold = nil, GetTime() + Run.PAUSE
        return
    end
    if not c or (n == 0 and not mouse) then
        Run.Tell(c and "your stacks are smaller than the pack. Sort your bags first." or "no whole pack for a crate in your bags.")
        return
    end
    local from, to = spotByID[c.itemID], spotByKey[q.key]
    local put = format("/use %d %d", to[1], to[2])
    -- the crate from the last press is still asking what goes in: only the pack is missing
    local asking = SpellIsTargeting and SpellIsTargeting() and Run.id == c.itemID
    Run.Arm(button, c.itemID, q.itemID, asking and put or format("/use %d %d\n", from[1], from[2]) .. put)
end

-- a line in the list: exactly that pack (or a writ's quest)
function Run.PressRow(button, row)
    if not row.fillMacro then return end
    if row.fillInfo then
        if not Run.Free() then return end
        Run.Arm(button, row.fillInfo[1], row.fillInfo[2], row.fillMacro)
    else
        button:SetAttribute("type", "macro")
        button:SetAttribute("macrotext", row.fillMacro)
    end
end

-- the bags changed: is the crate filled, and was it the last of its kind?
function Run.Settle()
    local w = Run.wait
    if not w then return end
    local list = Crates.List()
    if (countByID[w.crate] or 0) >= w.n then return end
    Run.wait = nil
    Run.filled = Run.filled + 1
    local more, name, left = 0, nil, 0
    for _, c in ipairs(list) do
        if c.itemID == w.crate then
            local _, n = Run.Best(c)
            more, left = n, c.n
        end
    end
    if more == 0 then
        local info = cache[w.crate]
        name = info and Run.Name(info) or "Crates"
        print(format("|cffffd200Crates|r %s: %d filled%s.", name, Run.filled, left > 0 and format(", %d left without a whole pack", left) or ", none left"))
        Run.id, Run.pick, Run.filled = nil, nil, 0
        Run.hold = GetTime() + Run.PAUSE
    end
    CheckFilled()
    Update()
end

-- The key and the wheel press this one: never seen, works with the window closed. It acts on the way down, because
-- a wheel notch has no real "up".
do
    local key = CreateFrame("Button", "CysCratesKeyButton", UIParent, "SecureActionButtonTemplate")
    key:SetSize(1, 1)
    key:Hide()
    key:RegisterForClicks("AnyDown")
    key:SetAttribute("useOnKeyDown", true)
    key:SetScript("PreClick", function(self)
        if InCombatLockdown() then Run.Tell("filling works after the fight.") return end
        self:SetAttribute("type", nil)
        Run.Press(self)
    end)
    key:SetScript("PostClick", function(self) if not InCombatLockdown() then self:SetAttribute("type", nil) end end)
    Run.key = key

    local rev = CreateFrame("Frame")
    for _, e in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_REGEN_DISABLED", "UI_ERROR_MESSAGE" }) do pcall(rev.RegisterEvent, rev, e) end
    for _, e in ipairs({ "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }) do pcall(rev.RegisterUnitEvent, rev, e, "player") end
    rev:SetScript("OnEvent", function(_, e)
        if e == "BAG_UPDATE_DELAYED" then Run.Settle()
        elseif e == "PLAYER_REGEN_DISABLED" then HideFill(); Run.wait = nil -- the last moment the wheel can be given back
        else Run.wait = nil end -- it didn't work: the next press tries again
    end)
end
function Run.Key() return GetBindingKey and GetBindingKey("CLICK CysCratesKeyButton:LeftButton") end

local function GetRow(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Button", nil, frame.content)
    r:SetHeight(ROW_H)
    r.hl = W.Texture(r, "BACKGROUND", T.hover)
    r.hl:SetAllPoints(); r.hl:Hide()
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.name = W.Text(r, 11)
    r.name:SetWordWrap(false)
    r.right = W.Text(r, 11, { 1, 1, 1 }, "RIGHT")
    r.right:SetPoint("RIGHT", -8, 0)
    r.tag = W.Text(r, 10, T.accent, "RIGHT")
    r.tag:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
    r.line = W.Texture(r, "BORDER", T.line)
    r.line:SetPoint("BOTTOMLEFT", 6, 0); r.line:SetPoint("BOTTOMRIGHT", -6, 0); r.line:SetHeight(1)
    r:SetScript("OnEnter", function(self)
        if not (self.itemID or self.crate) then return end -- nothing to show for an item the game doesn't know
        self.hl:Show()
        if self.itemID then RowTip(self) end
        ShowFill(self)
    end)
    r:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip:Hide() end)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            if self.canSkip then
                db.skip[self.crate] = not db.skip[self.crate] or nil
                GameTooltip:Hide()
                Crates.Refresh()
            end
            return
        end
        if IsShiftKeyDown() and self.searchName then Crates.Search(self) return end
        if self.crate then
            db.folded[self.crate] = not db.folded[self.crate] or nil
            Crates.Refresh()
        end
    end)
    rows[i] = r
    return r
end

--------------------------------------------------------------------------------
-- The bottom of the window: what it all costs, the buy button and the fill button
--------------------------------------------------------------------------------
local function BuildFoot(f)
    local foot = CreateFrame("Frame", nil, f)
    f.foot = foot
    foot:SetPoint("BOTTOMLEFT", 1, 1); foot:SetPoint("BOTTOMRIGHT", -1, 1)
    foot:Hide()
    local line = W.Texture(foot, "BORDER", T.line)
    line:SetPoint("TOPLEFT", 6, 0); line:SetPoint("TOPRIGHT", -6, 0); line:SetHeight(1)
    foot.text = W.Text(foot, 11, { 0.9, 0.9, 0.9 })
    foot.text:SetPoint("TOPLEFT", 8, -7)
    foot.text:SetWidth(WIDTH - 18)

    local buy = W.Button(foot, WIDTH - 18 - 66, 24, "", true)
    foot.buy = buy
    buy:SetScript("OnClick", function(s) if s.act then s.act() end end)
    buy:HookScript("OnEnter", function(s)
        if not s.tip then return end
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetText(s.tip[1], T.accent[1], T.accent[2], T.accent[3])
        GameTooltip:AddLine(s.tip[2], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    buy:HookScript("OnLeave", function() GameTooltip:Hide() end)
    local side = W.Button(foot, 60, 24, "")
    foot.side = side
    side:SetPoint("LEFT", buy, "RIGHT", 6, 0)
    side:SetScript("OnClick", function(s) if s.act then s.act() end end)

    -- which kind of crate to fill, when several can be filled
    foot.kinds = {}
    foot.kind = W.Dropdown(foot, WIDTH - 18, function()
        local out = {}
        for i, k in ipairs(foot.kinds) do out[i] = { k.c.itemID, format("%s (%d)", Run.Name(k.c), k.n) } end
        if #out == 0 then out[1] = { 0, "None" } end
        return out
    end, function() return foot.now or 0 end, function(v)
        Run.pick, Run.id, Run.filled, Run.hold = v, nil, 0, nil
        Crates.Refresh()
    end, "Fill: ")

    -- looks like a button; the click itself lands on the secure one laid over it (ShowFill)
    local go = W.Button(foot, WIDTH - 18, 24, "", true)
    foot.go = go
    go.free = true -- not part of the scrolled list
    go.hl = W.Texture(go, "ARTWORK", T.hover)
    go.hl:SetAllPoints(); go.hl:Hide()
    go:HookScript("OnEnter", function(s) if s.itemID then RowTip(s); ShowFill(s) end end)
    go:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function FootButton(b, label, act, title, text)
    b:SetLabel(label)
    b.act = act
    b.tip = title and { title, text } or nil
    b:SetActive(act ~= nil)
    b:Show()
end

-- fills it in and returns how high it is (0 = nothing to say)
local function PaintFoot(list, plan)
    local foot = frame.foot
    local c, q, n, kinds = Crates.NextFill(list)
    local say = AH.msg and GetTime() - AH.msgAt < 20 and AH.msg or nil
    if plan.crates == 0 and not say then foot:Hide() return 0 end
    local cost = (plan.guess and "about " or "") .. Money(plan.cost)
    local text
    if AH.buy then text, say = format("Buying %d %s", AH.buy.n, AH.buy.name), nil
    elseif say then text = say
    elseif plan.short == plan.crates then text = "No prices yet. Open the Auction House to check them."
        if AH.open then text = #plan.missing > 0 and "Prices not checked yet." or "Nothing for these crates is for sale." end
    elseif plan.cost == 0 then text = "You have everything" .. (plan.short > 0 and format(" for %d of %d crates.", plan.crates - plan.short, plan.crates) or ".")
    else
        text = format("%d %s: %s", plan.crates - plan.short, plan.crates - plan.short == 1 and "crate" or "crates", cost)
        if plan.short > 0 then text = text .. format(AH.open and " (%d can't be filled)" or " (no price for %d)", plan.short) end
    end
    foot.text:SetText(text)
    if say and AH.bad then foot.text:SetTextColor(1, 0.55, 0.35) else foot.text:SetTextColor(0.9, 0.9, 0.9) end
    local y = 7 + max(13, ceil(foot.text:GetStringHeight() or 13)) + 6

    local buy, side = foot.buy, foot.side
    buy:SetShown(AH.open); side:SetShown(AH.open)
    if AH.open then
        buy:ClearAllPoints()
        buy:SetPoint("TOPLEFT", 8, -y)
        y = y + 30
        local b = AH.buy
        local id, s = AH.NextBuy(plan)
        local function Recheck() -- all of them, the current ones too
            local ids, seen = {}, {}
            for _, cr in ipairs(list) do
                if not cr.writ and not db.skip[cr.itemID] then
                    for _, r in ipairs(cr.reqs) do
                        if r.itemID and not seen[r.itemID] then seen[r.itemID] = true; ids[#ids + 1] = r.itemID end
                    end
                end
            end
            AH.msg = nil
            AH.Check(ids)
        end
        FootButton(side, b and b.state ~= "paid" and "Cancel" or "Refresh", (b and (b.state ~= "paid" and AH.Cancel or nil))
            or (not b and not Checking() and Recheck) or nil)
        if b and b.state == "ask" then FootButton(buy, "Asking the price...")
        elseif b and b.state == "paid" then FootButton(buy, "Buying...")
        elseif b then
            FootButton(buy, format("Confirm: pay %s", Money(b.total)), AH.Confirm, format("%d %s", b.n, b.name),
                "This is the real price right now. Clicking pays it; the items come by mail.")
        elseif Checking() then FootButton(buy, format("Checking prices, %d of %d", min(AH.done + 1, AH.total), AH.total))
        elseif id then
            FootButton(buy, format("Buy %d %s: %s", s.buy, s.name, Money(s.cost)), function() AH.Ask(id, s) end, "Buy the cheapest pack",
                "The first click asks for the real price, the second one pays. If it costs more than shown here, nothing is bought.")
        elseif #plan.missing > 0 then
            FootButton(buy, "Check prices", function() AH.msg = nil; AH.Check(plan.missing) end, "Check prices", "Looks up everything your crates can take.")
        else FootButton(buy, "Nothing to buy") end
        local fs = buy.label
        fs:SetWordWrap(false)
        fs:SetWidth(buy:GetWidth() - 10)
    end

    foot.kinds, foot.now = kinds, c and c.itemID
    foot.kind:SetShown(#kinds > 1)
    if #kinds > 1 then
        foot.kind:ClearAllPoints()
        foot.kind:SetPoint("TOPLEFT", 8, -y)
        foot.kind:Refresh()
        y = y + 28
    end
    local go = foot.go
    go.itemID, go.fillMacro, go.fillHint, go.fillInfo = nil, nil, nil, nil
    if c then
        local from, to = spotByID[c.itemID], spotByKey[q.key]
        go.itemID, go.fillInfo = c.itemID, { c.itemID, q.itemID }
        go.fillMacro = format("/use %d %d\n/use %d %d", from[1], from[2], to[1], to[2])
        local key = Run.Key()
        go.fillHint = format("%s to put %d %s in one crate. It stays with this kind of crate until none can be filled.",
            "Click" .. (db.wheel and (key and ", scroll" or " or scroll") or "") .. (key and " or press " .. key or ""), q.count, q.name)
        go.split = to[3] < q.count and "Your stacks are smaller than the pack: sort your bags first if it doesn't fill." or nil
        go:SetLabel(InCombatLockdown() and "Fill crates after the fight" or format(n > 0 and "Fill with %d %s (%d left)" or "Fill with %d %s", q.count, q.name, n))
        go:SetActive(not InCombatLockdown())
        go:ClearAllPoints()
        go:SetPoint("TOPLEFT", 8, -y)
        y = y + 30
    end
    go:SetShown(c ~= nil)
    y = y + 2
    foot:SetHeight(y)
    foot:Show()
    return y
end

-- a crate is ready with one whole pack; a writ needs everything on it
local function IsReady(c)
    if c.any then return c.ready > 0 end
    return c.ready == #c.reqs
end

function Crates.Refresh()
    HideFill()
    if not frame or not frame:IsShown() then return end
    local list = Crates.List()
    local slim = db.slim and not frame.cysInHome -- no small strip inside CysUI Home
    frame.header:SetShown(not slim)
    frame.slim:SetShown(slim and true or false)
    if slim then
        for i = 1, #rows do rows[i]:Hide() end
        frame.empty:Hide()
        frame.scroll:Hide(); frame.bar:Hide()
        local ready, total = 0, 0
        frame.foot:Hide()
        for _, c in ipairs(list) do total = total + 1; if IsReady(c) then ready = ready + 1 end end
        frame.slim.count:SetText(total)
        if total > 0 and ready == total then frame.slim.count:SetTextColor(0.35, 0.85, 0.35)
        else frame.slim.count:SetTextColor(1, 1, 1) end
        frame:SetSize(SLIM_W, 56)
        if waiting then C_Timer.After(1, Crates.Refresh) end
        return
    end
    frame:SetWidth(WIDTH)
    frame.scroll:Show()
    CheckFilled()
    local plan = Crates.Plan(list)
    if AH.open and db.autoCheck and not AH.auto and #plan.missing > 0 and not waiting then
        AH.auto = true -- once per visit
        AH.Check(plan.missing)
    end
    local y, n = TOP, 0
    for _, c in ipairs(list) do
        if n >= MAX_ROWS then break end
        n = n + 1
        local r = GetRow(n)
        r.crate, r.itemID, r.fillMacro, r.searchName = c.fold or c.itemID, c.itemID, c.startMacro, nil
        r.fillInfo, r.split, r.tip = nil, nil, nil
        r.canSkip = not c.writ
        local skip = r.canSkip and db.skip[c.itemID]
        r:SetAlpha(skip and 0.5 or 1)
        r.fillHint = c.startMacro and "Click to start the writ's quest" or nil
        r:SetHeight(CRATE_H)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 1, -(y - TOP)); r:SetPoint("TOPRIGHT", -1, -(y - TOP))
        r.icon:SetSize(16, 16)
        r.icon:ClearAllPoints(); r.icon:SetPoint("LEFT", 8, 0)
        r.icon:SetTexture(ItemIcon(c.itemID) or (c.writ and "Interface\\Icons\\INV_Scroll_03") or "Interface\\Icons\\INV_Crate_02")
        r.icon:Show()
        r.name:ClearAllPoints(); r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        r.name:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
        r.name:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
        r.name:SetText((db.folded[c.fold or c.itemID] and "+ " or "") .. (c.name or "Crate")
            .. ((c.n or 1) > 1 and format("  |cFFFFFFFFx%d|r", c.n) or ""))
        local all = IsReady(c)
        local right = all and "Ready" or format("%d of %d items", c.ready, #c.reqs)
        if skip then right, all = "left out", false
        elseif c.any then
            if c.cost > 0 then right = (all and "Ready, " or "") .. (c.guess and "~" or "") .. CUI.Worth.Short(c.cost)
            elseif not all then right = c.short == c.n and "" or "in your mail" end
            r.tip = { "One of these packs fills it. The gold one costs you the least." }
            if c.cost > 0 then
                r.tip[2] = format("%s for %s%s.", Money(c.cost), c.n > 1 and "all " .. c.n or "it", c.guess and ", from the last scan" or "")
            end
        end
        r.right:SetText(c.startMacro and "not started" or right)
        if all then r.right:SetTextColor(0.35, 0.85, 0.35) else r.right:SetTextColor(0.7, 0.7, 0.7) end
        r.tag:SetText("")
        r.line:Show()
        r:Show()
        y = y + CRATE_H
        if not db.folded[c.fold or c.itemID] then
            for _, q in ipairs(c.reqs) do
                if n >= MAX_ROWS then break end
                n = n + 1
                local s = GetRow(n)
                s.crate, s.itemID, s.searchName, s.fillHint = nil, q.itemID, q.name, nil
                s.canSkip, s.split, s.tip = nil, nil, nil
                s.fillInfo = not c.writ and { c.itemID, q.itemID } or nil
                s:SetAlpha(r:GetAlpha())
                local from, to = spotByID[c.itemID], spotByKey[q.key]
                s.fillMacro = (not c.writ and from and to and q.have > 0)
                    and format("/use %d %d\n/use %d %d", from[1], from[2], to[1], to[2]) or nil
                s:SetHeight(ROW_H)
                s:ClearAllPoints()
                s:SetPoint("TOPLEFT", 1, -(y - TOP)); s:SetPoint("TOPRIGHT", -1, -(y - TOP))
                s.icon:SetSize(14, 14)
                s.icon:ClearAllPoints(); s.icon:SetPoint("LEFT", 22, 0)
                local tex = ItemIcon(q.itemID)
                s.icon:SetTexture(tex)
                s.icon:SetShown(tex ~= nil)
                if not tex and q.itemID and C_Item and C_Item.RequestLoadItemDataByID then
                    tries[q.itemID] = (tries[q.itemID] or 0) + 1
                    if tries[q.itemID] <= 5 then C_Item.RequestLoadItemDataByID(q.itemID); waiting = true end
                end
                s.name:ClearAllPoints(); s.name:SetPoint("LEFT", s.icon, "RIGHT", 6, 0)
                s.name:SetPoint("RIGHT", s.tag, "LEFT", -6, 0)
                s.name:SetTextColor(0.9, 0.9, 0.9)
                s.name:SetText(q.count and format("|cFFBBBBBB%d|r  %s", q.count, q.name) or q.name)
                local posted = q.itemID and not c.writ and InMail(q.itemID) or 0
                s.right:SetText(posted > 0 and format("(%d+%d)", q.have, posted) or format("(%d)", q.have))
                if not q.count then s.right:SetTextColor(1, 1, 1)
                elseif q.have >= q.count then s.right:SetTextColor(0.35, 0.85, 0.35)
                elseif q.have > 0 then s.right:SetTextColor(0.95, 0.75, 0.3)
                else s.right:SetTextColor(0.85, 0.35, 0.3) end
                local tag, picked = "", c.pick[q.key]
                if c.writ and q.itemID then
                    -- writs: what the rest costs on the AH (or one, before the quest says how many)
                    local each, guess = Crates.Price(q.itemID)
                    local need = q.count and max(0, q.count - q.have) or 1
                    if each and need > 0 then tag = (guess and "~" or "") .. Money(each * need) end
                elseif not c.writ then
                    local cost, guess = PackCost(q)
                    if cost and cost > 0 then tag = (guess and "~" or "") .. CUI.Worth.Short(cost)
                    elseif not cost then tag = guess or "" end -- (then it says why)
                    s.tip = {}
                    if cost and cost > 0 then
                        s.tip[1] = format("%s%s for the %d you still need.", guess and "About " or "", Money(cost), max(0, q.count - q.have - posted))
                    end
                    if posted > 0 then s.tip[#s.tip + 1] = format("%d bought and still in your mail.", posted) end
                    local got = q.itemID and db.sealed[c.itemID .. ":" .. q.itemID]
                    local gotName = got and C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(got)
                    if gotName then s.tip[#s.tip + 1] = "Gave you last time: " .. gotName end
                    if #s.tip == 0 then s.tip = nil end
                end
                if picked or c.writ then
                    s.tag:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
                    if picked then s.name:SetTextColor(T.accent[1], T.accent[2], T.accent[3]) end
                else s.tag:SetTextColor(0.6, 0.6, 0.6) end
                s.tag:SetText(tag)
                s.line:Hide()
                s:Show()
                y = y + ROW_H
            end
        end
    end
    for i = n + 1, #rows do rows[i]:Hide() end
    local anyOpen = false
    for _, c in ipairs(list) do if not db.folded[c.fold or c.itemID] then anyOpen = true break end end
    local fold = frame.fold
    fold.collapse = anyOpen
    fold.text:SetText(anyOpen and "Collapse all" or "Expand all")
    fold:SetWidth((fold.text:GetStringWidth() or 60) + 4)
    fold:SetShown(#list > 1)
    -- the fold-to-strip button sits next to Collapse all, or next to the close button when that's hidden
    if frame.slimBtn then
        frame.slimBtn:ClearAllPoints()
        frame.slimBtn:SetPoint("RIGHT", #list > 1 and fold or frame.closeBtn, "LEFT", -6, 0)
    end
    frame.empty:SetShown(#list == 0)
    if #list == 0 then y = y + 30 end
    -- never taller than the bags (docked) or the bags height cap; scroll the rest
    local listH = y - TOP
    local footH = PaintFoot(list, plan)
    local viewH = max(ROW_H * 3, min(listH, Crates.MaxHeight() - TOP - 8 - footH))
    local over = listH > viewH + 0.5
    frame.scroll:SetHeight(viewH)
    frame.content:SetHeight(max(listH, 1))
    frame.scroll:ClearAllPoints()
    frame.scroll:SetPoint("TOPLEFT", 0, -TOP)
    frame.scroll:SetPoint("TOPRIGHT", over and -(BAR_W + 4) or 0, -TOP)
    frame.content:SetWidth(WIDTH - (over and (BAR_W + 4) or 0))
    frame.maxScroll = over and (listH - viewH) or 0
    Crates.SetScroll(frame.scroll:GetVerticalScroll() or 0)
    frame:SetHeight(TOP + viewH + 8 + footH)
    local go = frame.foot.go -- the mouse is still on it after a crate was filled: ready for the next click
    if go:IsVisible() and go:IsMouseOver() then ShowFill(go) end
    if waiting then C_Timer.After(1, Crates.Refresh) end -- some crate tooltips were still loading
end

-- How tall the window may be: as tall as Cys's Bags while docked, else the bags height cap.
local function SafeHeight(f)
    local ok, h = pcall(function()
        local v = f:GetHeight() * f:GetEffectiveScale() / frame:GetEffectiveScale()
        if v > 0 then return v end
    end)
    return ok and h or nil
end
function Crates.MaxHeight()
    if frame and frame.cysInHome then return 540 end
    local bags = _G.CysBagsFrame
    if frame and frame.docked and bags and bags:IsShown() then
        local h = SafeHeight(bags)
        if h then return h end
    end
    local auto = CysUIDB.automation
    return (auto and tonumber(auto.bagsMaxH)) or 650
end

function Crates.SetScroll(v)
    if not frame then return end
    local m = frame.maxScroll or 0
    v = max(0, min(v or 0, m))
    if v ~= frame.scroll:GetVerticalScroll() then HideFill() end
    frame.scroll:SetVerticalScroll(v)
    local bar, thumb = frame.bar, frame.thumb
    if m <= 0 then bar:Hide(); return end
    bar:Show()
    local track = frame.scroll:GetHeight()
    local th = max(20, track * track / (track + m))
    thumb:SetHeight(th)
    thumb:ClearAllPoints()
    thumb:SetPoint("TOP", bar, "TOP", 0, -((track - th) * v / m))
end

local function BuildWindow()
    local f = CreateFrame("Frame", "CysCratesFrame", UIParent)
    frame = f
    f:SetSize(WIDTH, 120)
    f:SetFrameStrata("HIGH") -- same layer as Cys's Bags: drawn over action bars, chat and the like
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:Hide()
    if db.pos then f:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4])
    else f:SetPoint("RIGHT", UIParent, "RIGHT", -260, 60) end
    W.Texture(f, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.94 }):SetAllPoints()
    W.Border(f, 1, T.border, "BORDER")

    local header = CreateFrame("Frame", nil, f)
    f.header = header
    header:SetPoint("TOPLEFT", 1, -1); header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(HEADER_H)
    W.Texture(header, "BACKGROUND", T.header):SetAllPoints()
    local hline = W.Texture(header, "BORDER", T.border)
    hline:SetPoint("BOTTOMLEFT"); hline:SetPoint("BOTTOMRIGHT"); hline:SetHeight(1)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() if not f.docked then f:StartMoving() end end)
    header:SetScript("OnDragStop", function()
        if f.docked then return end
        f:StopMovingOrSizing()
        local p, _, rp, x, yy = f:GetPoint(1)
        if p then db.pos = { p, rp, x, yy } end
    end)
    local icon = header:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT", 8, 0)
    icon:SetTexture("Interface\\Icons\\INV_Crate_02")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local title = W.Text(header, 12, T.accent)
    title:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    title:SetText("Crate Tracker")
    local close = CreateFrame("Button", nil, header)
    close:SetSize(22, 22)
    close:SetPoint("RIGHT", -4, 0)
    close.text = CysUI.W.CloseGlyph(close, { 1, 1, 1 })
    close:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    close:SetScript("OnLeave", function(s) s.text:SetTextColor(1, 1, 1) end)
    close:SetScript("OnClick", function()
        f:Hide()
        Crates.closedWith = #Crates.List() -- don't pop straight back up for the same crates (until the bags reopen)
    end)

    -- one toggle: Collapse all while any crate is open, Expand all when all are folded
    local fold = CreateFrame("Button", nil, header)
    fold:SetHeight(20)
    fold:SetPoint("RIGHT", close, "LEFT", -6, 0)
    fold.text = W.Text(fold, 10, T.dim, "RIGHT")
    fold.text:SetPoint("RIGHT")
    fold:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 1, 1) end)
    fold:SetScript("OnLeave", function(s) s.text:SetTextColor(T.dim[1], T.dim[2], T.dim[3]) end)
    fold:SetScript("OnClick", function(s)
        for _, c in ipairs(Crates.List()) do db.folded[c.fold or c.itemID] = s.collapse or nil end
        Crates.Refresh()
    end)
    f.fold = fold

    -- fold the window down to a small strip (the bags sidebar does the same); click the strip to open it again
    local slimBtn = CreateFrame("Button", nil, header)
    slimBtn:SetSize(18, 20)
    slimBtn:SetPoint("RIGHT", fold, "LEFT", -6, 0)
    slimBtn.text = W.Text(slimBtn, 13, T.dim, "CENTER")
    slimBtn.text:SetPoint("CENTER")
    slimBtn.text:SetText(">")
    slimBtn:SetScript("OnEnter", function(s)
        s.text:SetTextColor(1, 1, 1)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:SetText("Fold to a small strip", 1, 1, 1)
        GameTooltip:Show()
    end)
    slimBtn:SetScript("OnLeave", function(s) s.text:SetTextColor(T.dim[1], T.dim[2], T.dim[3]); GameTooltip:Hide() end)
    slimBtn:SetScript("OnClick", function() db.slim = true; GameTooltip:Hide(); Crates.Refresh() end)
    f.slimBtn, f.closeBtn = slimBtn, close
    f.cysHide = { close, slimBtn } -- inside CysUI Home
    f.cysOnHome = function() Crates.Refresh() end

    local slim = CreateFrame("Button", nil, f)
    slim:SetAllPoints()
    slim:Hide()
    slim.icon = slim:CreateTexture(nil, "ARTWORK")
    slim.icon:SetSize(20, 20)
    slim.icon:SetPoint("TOP", 0, -7)
    slim.icon:SetTexture("Interface\\Icons\\INV_Crate_02")
    slim.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    slim.count = W.Text(slim, 12, { 1, 1, 1 }, "CENTER")
    slim.count:SetPoint("TOP", slim.icon, "BOTTOM", 0, -4)
    slim.hl = slim:CreateTexture(nil, "HIGHLIGHT")
    slim.hl:SetAllPoints()
    slim.hl:SetColorTexture(1, 1, 1, 0.06)
    slim:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_LEFT")
        GameTooltip:SetText("Crate Tracker", T.accent[1], T.accent[2], T.accent[3])
        GameTooltip:AddLine("Click to open it again", 1, 1, 1)
        GameTooltip:Show()
    end)
    slim:SetScript("OnLeave", function() GameTooltip:Hide() end)
    slim:SetScript("OnClick", function() db.slim = nil; GameTooltip:Hide(); Crates.Refresh() end)
    f.slim = slim

    -- the list scrolls when it is taller than the window may be
    local scroll = CreateFrame("ScrollFrame", nil, f)
    scroll:SetPoint("TOPLEFT", 0, -TOP); scroll:SetPoint("TOPRIGHT", 0, -TOP)
    scroll:SetHeight(100)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH, 1)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        Crates.SetScroll(scroll:GetVerticalScroll() - delta * ROW_H * 3)
    end)
    f.scroll, f.content = scroll, content

    local bar = CreateFrame("Frame", nil, f)
    bar:SetWidth(BAR_W)
    bar:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", BAR_W + 2, 0)
    bar:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", BAR_W + 2, 0)
    W.Texture(bar, "BACKGROUND", { 1, 1, 1, 0.06 }):SetAllPoints()
    bar:EnableMouse(true)
    bar:Hide()
    local thumb = CreateFrame("Button", nil, bar)
    thumb:SetWidth(BAR_W)
    thumb.tex = W.Texture(thumb, "ARTWORK", { T.accent[1], T.accent[2], T.accent[3], 0.55 })
    thumb.tex:SetAllPoints()
    thumb:SetScript("OnEnter", function(s) s.tex:SetAlpha(1) end)
    thumb:SetScript("OnLeave", function(s) if not s.drag then s.tex:SetAlpha(0.55) end end)
    local function CursorY() local _, cy = GetCursorPosition(); return cy / bar:GetEffectiveScale() end
    thumb:SetScript("OnMouseDown", function(s)
        s.drag, s.startY, s.startScroll = true, CursorY(), scroll:GetVerticalScroll()
        s:SetScript("OnUpdate", function()
            local track = bar:GetHeight() - s:GetHeight()
            if track <= 0 then return end
            Crates.SetScroll(s.startScroll + (s.startY - CursorY()) / track * (f.maxScroll or 0))
        end)
    end)
    thumb:SetScript("OnMouseUp", function(s)
        s.drag = nil; s:SetScript("OnUpdate", nil)
        if not s:IsMouseOver() then s.tex:SetAlpha(0.55) end
    end)
    -- clicking the track pages up / down
    bar:SetScript("OnMouseDown", function()
        local page = scroll:GetHeight() - ROW_H
        if CursorY() > thumb:GetTop() then page = -page end
        Crates.SetScroll(scroll:GetVerticalScroll() + page)
    end)
    f.bar, f.thumb = bar, thumb

    f.empty = W.Text(f, 11, T.dim, "CENTER")
    f.empty:SetPoint("TOP", 0, -(HEADER_H + 14))
    f.empty:SetText("No crates to fill in your bags.")
    BuildFoot(f)
    f:SetScript("OnShow", Crates.Refresh)
    f:HookScript("OnHide", HideFill)
end


-- Docked: beside Cys's Bags (left side, top edges lined up; right side when the bags are near the left edge)
local function Bags() return _G.CysBagsFrame end

local function Place()
    if not frame or frame.cysInHome then return end
    local bags = Bags()
    frame:ClearAllPoints()
    if db.show == "bags" and bags and bags:IsShown() then
        frame.docked = true
        local left = bags:GetLeft() or 0
        local scale = (bags:GetEffectiveScale() or 1) / (frame:GetEffectiveScale() or 1)
        if left * scale < WIDTH + 10 then
            frame:SetPoint("TOPLEFT", bags, "TOPRIGHT", 4, 0)
        else
            frame:SetPoint("TOPRIGHT", bags, "TOPLEFT", -4, 0)
        end
    else
        frame.docked = false
        if db.pos then frame:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4])
        else frame:SetPoint("RIGHT", UIParent, "RIGHT", -260, 60) end
    end
end

local function AutoShow()
    if frame and frame.cysInHome then return end -- open inside CysUI Home: the bags don't touch it
    if db.show == "manual" then return end
    local count = #Crates.List()
    if db.show == "bags" then
        local bags = Bags()
        local want = bags and bags:IsShown() and count > 0 and not Crates.closedWith
        if want then
            if not frame then BuildWindow() end
            Place()
            if not frame:IsShown() then frame:Show() end
        elseif frame and frame:IsShown() and frame.docked then
            frame:Hide()
        end
        return
    end
    -- "crate": open while a crate is in your bags (unless you closed it), close when the last one is gone
    if count == 0 then
        Crates.closedWith = nil
        if frame and frame:IsShown() then frame:Hide() end
    elseif not (Crates.closedWith and count <= Crates.closedWith) then
        if not frame then BuildWindow() end
        Place()
        if not frame:IsShown() then frame:Show() end
    end
end

-- follow Cys's Bags opening and closing (the window is made when the bags first open)
local hookedBags = false
local function HookBags()
    local bags = Bags()
    if hookedBags or not bags then return end
    hookedBags = true
    bags:HookScript("OnShow", function()
        Crates.closedWith = nil -- the X only keeps it closed until the bags open again
        C_Timer.After(0, AutoShow)
    end)
    bags:HookScript("OnHide", function()
        if frame and frame:IsShown() and frame.docked and not frame.cysInHome then frame:Hide() end
    end)
    bags:HookScript("OnSizeChanged", function()
        if frame and frame:IsShown() and frame.docked then Crates.Refresh() end
    end)
end
Crates.HookBags = HookBags

function Crates.Toggle()
    if not frame then BuildWindow() end
    if not frame:IsShown() then Place() end
    frame:SetShown(not frame:IsShown())
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED", "QUEST_LOG_UPDATE",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
local queued = false
ev:SetScript("OnEvent", function(_, e)
    if e == "GET_ITEM_INFO_RECEIVED" and not waiting then return end
    if queued then return end
    queued = true
    C_Timer.After(e == "PLAYER_ENTERING_WORLD" and 3 or 0.4, function()
        queued = false
        HookBags()
        AutoShow()
        Crates.Refresh()
        if waiting then C_Timer.After(1, function() if waiting then ev:GetScript("OnEvent")(ev, "BAG_UPDATE_DELAYED") end end) end
    end)
end)

--------------------------------------------------------------------------------
-- Handing in sealed crates
--
-- The trade representative takes each sealed crate for a repeatable quest ("A Sealed Crate"). One button beside the
-- window does them all, one after another. Only those quests, only with the crate in your bags, and it stops when
-- anything else turns up.
--------------------------------------------------------------------------------
if db.handIn == nil then db.handIn = true end
local SEALED_QUEST = {} -- [questID] = the sealed crate it asks for
for rank = 1, 5 do
    SEALED_QUEST[91898 + rank] = 248764 + rank
    SEALED_QUEST[91903 + rank] = 248769 + rank
end
local hand = { n = 0 } -- on = running, want = the quest picked last, from = "gossip" | "greeting"
Crates.Hand = hand

local function Has(quest)
    local id = SEALED_QUEST[quest]
    return id and (C_Item.GetItemCount(id) or 0) > 0
end
-- the sealed crate quests this character offers right now, the ones already taken first
local function Offered()
    local out = {}
    local function Add(quest, pick) if SEALED_QUEST[quest] then out[#out + 1] = { quest, pick } end end
    if hand.from == "gossip" and C_GossipInfo then
        for _, q in ipairs(C_GossipInfo.GetActiveQuests() or {}) do Add(q.questID, function() C_GossipInfo.SelectActiveQuest(q.questID) end) end
        for _, q in ipairs(C_GossipInfo.GetAvailableQuests() or {}) do Add(q.questID, function() C_GossipInfo.SelectAvailableQuest(q.questID) end) end
    elseif hand.from == "greeting" then
        for i = 1, GetNumActiveQuests() or 0 do Add(GetActiveQuestID and GetActiveQuestID(i), function() SelectActiveQuest(i) end) end
        for i = 1, GetNumAvailableQuests() or 0 do Add((select(5, GetAvailableQuestInfo(i))), function() SelectAvailableQuest(i) end) end
    end
    return out
end
local function Left() -- how many you can hand in here
    local n, seen = 0, {}
    for _, o in ipairs(Offered()) do
        if not seen[o[1]] then seen[o[1]] = true; n = n + (C_Item.GetItemCount(SEALED_QUEST[o[1]]) or 0) end
    end
    return n
end
local function Npc()
    if QuestFrame and QuestFrame:IsShown() then return QuestFrame end
    if GossipFrame and GossipFrame:IsShown() then return GossipFrame end
end

local handBtn
local function PaintHand()
    local npc = Npc()
    local left = npc and hand.from and Left() or 0
    -- Automation's own quest switch hands them in already
    local auto = CysUIDB.automation and CysUIDB.automation.autoQuest and CUI:IsModuleEnabled("automation")
    if not npc or not db.handIn or (auto and not hand.on) or (left == 0 and not hand.on) then
        if handBtn then handBtn:Hide() end
        return
    end
    if not handBtn then
        handBtn = W.Button(UIParent, 210, 26, "", true)
        handBtn:SetFrameStrata("HIGH")
        handBtn:SetScript("OnClick", function() if hand.on then hand.Stop() else hand.Start() end end)
    end
    handBtn:ClearAllPoints()
    handBtn:SetPoint("TOPLEFT", npc, "TOPRIGHT", 6, -30)
    handBtn:SetLabel(hand.on and format("Stop (%d handed in)", hand.n) or format("Hand in %d sealed %s", left, left == 1 and "crate" or "crates"))
    handBtn:Show()
end
local function PaintSoon() C_Timer.After(0.05, PaintHand) end -- after the game's own windows

function hand.Stop(why)
    if hand.on then
        print(format("|cffffd200Crates|r %d sealed %s handed in.%s", hand.n, hand.n == 1 and "crate" or "crates", why and " " .. why or ""))
    end
    hand.on, hand.want = false, nil
    PaintSoon()
end
local function Next()
    for _, o in ipairs(Offered()) do
        if Has(o[1]) then
            hand.want = o[1]
            o[2]()
            return
        end
    end
    hand.Stop()
end
function hand.Start()
    hand.on, hand.n, hand.want = true, 0, nil
    Next()
    PaintSoon()
end

local hev = CreateFrame("Frame")
for _, e in ipairs({ "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_ACCEPTED",
    "QUEST_TURNED_IN", "GOSSIP_CLOSED", "QUEST_FINISHED", "BAG_UPDATE_DELAYED" }) do
    pcall(hev.RegisterEvent, hev, e)
end
hev:SetScript("OnEvent", function(_, e, a, b)
    if e == "GOSSIP_SHOW" or e == "QUEST_GREETING" then
        hand.from = e == "GOSSIP_SHOW" and "gossip" or "greeting"
        if hand.on then
            -- back at the list although the quest picked last didn't move on: stop instead of going round in circles
            if hand.want then hand.Stop("The last one didn't go through.") else Next() end
        end
    elseif e == "QUEST_DETAIL" or e == "QUEST_PROGRESS" or e == "QUEST_COMPLETE" then
        if hand.on then
            local quest = GetQuestID and GetQuestID() or 0
            if not SEALED_QUEST[quest] then hand.Stop("Another quest came up.")
            elseif e == "QUEST_DETAIL" then
                if Has(quest) then AcceptQuest() else hand.Stop() end
            elseif e == "QUEST_PROGRESS" then
                if IsQuestCompletable() and (GetQuestMoneyToGet and GetQuestMoneyToGet() or 0) == 0 then CompleteQuest()
                else hand.Stop("That crate isn't in your bags.") end
            elseif (GetNumQuestChoices() or 0) > 1 then hand.Stop("Pick your reward yourself.")
            else GetQuestReward(GetNumQuestChoices() or 0) end
        end
    elseif e == "QUEST_ACCEPTED" then
        if hand.on and (SEALED_QUEST[a] or SEALED_QUEST[b]) then hand.want = nil end
        return
    elseif e == "QUEST_TURNED_IN" then
        if hand.on and SEALED_QUEST[a] then hand.n, hand.want = hand.n + 1, nil end
    elseif e == "BAG_UPDATE_DELAYED" then
        if not hand.from or hand.on then return end
    else -- closed: for good, or only until the next step
        C_Timer.After(1.5, function()
            if Npc() then return end
            hand.from = nil
            if hand.on then hand.Stop("Talk to the trader again for the rest.") end
            PaintHand()
        end)
        return
    end
    PaintSoon()
end)

SLASH_CYSCRATES1 = "/cuicrates"
SlashCmdList.CYSCRATES = function(msg)
    if (msg or ""):lower():match("^%s*scan") then
        wipe(cache); wipe(tries)
        ScanBags()
        local found = 0
        for _, itemID in ipairs(crateIDs) do
            local lines = TooltipLines(itemID)
            local all = lines and table.concat(lines, " | ") or "(no tooltip yet)"
            if all:lower():find("crate") then
                found = found + 1
                print("|cffffd200Crates|r " .. itemID .. ": " .. all:gsub("\n", " / "))
                local c = Analyze(itemID)
                print("|cffffd200Crates|r   -> " .. (c and (#c.reqs .. " items needed") or tostring(c)))
            end
        end
        print("|cffffd200Crates|r items with \"crate\" in the tooltip: " .. found .. " (of " .. #crateIDs .. " scanned)")
        return
    end
    Crates.Toggle()
end

CUI:RegisterPage("Crate Tracker", function(page)
    local width = 480
    W.Header(page, "Crate Tracker", width):SetPoint("TOPLEFT", 0, -4)
    W.Dropdown(page, 300, {
        { "bags", "with my bags (docked beside them)" },
        { "crate", "whenever a crate is in my bags" },
        { "manual", "only when I open it (/cuicrates)" },
    }, function() return db.show end, function(v)
        db.show = v
        Crates.closedWith = nil
        if frame and frame:IsShown() then frame:Hide() end
        HookBags(); AutoShow()
    end, "Show the window: "):SetPoint("TOPLEFT", 4, -34)
    W.Checkbox(page, "Check prices when the Auction House opens", function() return db.autoCheck end, function(on) db.autoCheck = on end):SetPoint("TOPLEFT", 4, -68)
    W.Checkbox(page, "Button to hand in all sealed crates", function() return db.handIn end, function(on) db.handIn = on end):SetPoint("TOPLEFT", 4, -94)
    W.Checkbox(page, "Fill crates with the mouse wheel (on the Fill button)", function() return db.wheel end, function(on) db.wheel = on; HideFill() end):SetPoint("TOPLEFT", 4, -120)
    local open = W.Button(page, 150, 22, "Open the window", true)
    open:SetPoint("TOPLEFT", 4, -158)
    open:SetScript("OnClick", function()
        if not CUI.Home.Tool("crates") and not (frame and frame:IsShown()) then Crates.Toggle() end
    end)
    local forget = W.Button(page, 150, 22, "Forget bought items")
    forget:SetPoint("LEFT", open, "RIGHT", 8, 0)
    forget:SetScript("OnClick", function() wipe(mail); Crates.Refresh() end)
    W.Notes(page, 4, -200, width, "", {
        { "Prices", "a crate takes any one of its packs. Each pack shows what you would still have to pay, and the cheapest is gold. ~ means the price is from the last scan of Auctionator or TSM, not from the Auction House right now." },
        { "Buy", "at the Auction House, the button at the bottom buys the cheapest packs one by one. The first click asks for the real price, the second one pays, and never more than it said." },
        { "Fill", "the button at the bottom puts a whole pack from your bags in a crate, one crate per click or wheel notch, and stays with the same kind of crate until none can be filled. The dropdown over it picks the kind. You can also click a pack in the list. Not in combat, and not with a vendor, a trade or the bank open." },
        { "Key", "the game's Keybindings, AddOns: CysUI Crates: fill the next one. Works with the window closed." },
        { "Leave out", "right-click a crate's name to keep it out of the plan. Click it to fold it." },
        { "Sealed crates", "the trade representative gets a button beside the window that hands them all in. It stays away while Automation turns in quests for you." },
        { "Forget bought items", "what you buy counts as yours while it is in the mail. Use this if you sold or used it before the window noticed." },
        "Writs, Shift-click to search the Auction House and /cuicrates work as before.",
    })
end, function() end)

    end,
})
