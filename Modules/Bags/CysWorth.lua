--------------------------------------------------------------------------------
-- Cys's UI - what an item is worth (used by Cys's Bags: the Disenchant window and the full bags mark)
--
--   CUI.Worth.Vendor(link)            copper for one at a vendor, or nil
--   CUI.Worth.Auction(link, itemID)   copper for one at the Auction House, or nil (Cys's Auction House, Auctionator, TSM)
--   CUI.Worth.Sold(link, itemID, bound)   the better of the two after the Auction House cut, and "auction" | "vendor"
--   CUI.Worth.Disenchant(link, itemID)    { { id, name, chance, lo, hi } ... }, average copper (nil without prices)
--
-- The disenchant table is by item level: publicly known numbers from Classic, which Forever guides list as well.
-- They are averages, so everything built on them says "about".
--------------------------------------------------------------------------------
local CUI = CysUI
local Worth = {}
CUI.Worth = Worth

local CUT = 0.95 -- what is left of a sale after the Auction House takes its share
Worth.CUT = CUT

local MATS = {
    [10940] = "Strange Dust", [11083] = "Soul Dust", [11137] = "Vision Dust", [11176] = "Dream Dust", [16204] = "Illusion Dust",
    [10938] = "Lesser Magic Essence", [10939] = "Greater Magic Essence", [10998] = "Lesser Astral Essence", [11082] = "Greater Astral Essence",
    [11134] = "Lesser Mystic Essence", [11135] = "Greater Mystic Essence", [11174] = "Lesser Nether Essence", [11175] = "Greater Nether Essence",
    [16202] = "Lesser Eternal Essence", [16203] = "Greater Eternal Essence",
    [10978] = "Small Glimmering Shard", [11084] = "Large Glimmering Shard", [11138] = "Small Glowing Shard", [11139] = "Large Glowing Shard",
    [11177] = "Small Radiant Shard", [11178] = "Large Radiant Shard", [14343] = "Small Brilliant Shard", [14344] = "Large Brilliant Shard",
    [20725] = "Nexus Crystal",
}
Worth.MATS = MATS

-- greens: up to this item level, dust (id, from, to), essence (id, from, to), shard, chances for armor (weapons: dust and
-- essence the other way round)
local GREEN = {
    { 15, 10940, 1, 2, 10938, 1, 2, nil,   80, 20, 0 },
    { 20, 10940, 2, 3, 10939, 1, 2, 10978, 75, 20, 5 },
    { 25, 10940, 4, 6, 10998, 1, 2, 10978, 75, 15, 10 },
    { 30, 11083, 1, 2, 11082, 1, 2, 11084, 75, 20, 5 },
    { 35, 11083, 2, 5, 11134, 1, 2, 11138, 75, 20, 5 },
    { 40, 11137, 1, 2, 11135, 1, 2, 11139, 75, 20, 5 },
    { 45, 11137, 2, 5, 11174, 1, 2, 11177, 75, 20, 5 },
    { 50, 11176, 1, 2, 11175, 1, 2, 11178, 75, 20, 5 },
    { 55, 11176, 2, 5, 16202, 1, 2, 14343, 75, 20, 5 },
    { 60, 16204, 1, 2, 16203, 1, 2, 14344, 75, 20, 5 },
    { math.huge, 16204, 2, 5, 16203, 2, 3, 14344, 75, 20, 5 },
}
local BLUE = { { 25, 10978 }, { 30, 11084 }, { 35, 11138 }, { 40, 11139 }, { 45, 11177 }, { 50, 11178 }, { 55, 14343 }, { math.huge, 14344 } }
local EPIC = { { 45, 11177, 2, 4 }, { 50, 11178, 2, 4 }, { 55, 14343, 2, 4 }, { 60, 20725, 1, 1 }, { math.huge, 20725, 1, 2 } }

local function Row(t, level)
    for _, r in ipairs(t) do if level <= r[1] then return r end end
end

local function Good(ok, v) return ok and type(v) == "number" and v > 0 and v or nil end

function Worth.Vendor(link)
    return Good(pcall(function() return (select(11, GetItemInfo(link))) end))
end

-- the first price source that knows the item
function Worth.Auction(link, itemID)
    itemID = itemID or tonumber(tostring(link):match("item:(%d+)"))
    if CysAH and CysAH.GetPrice then
        local p = Good(pcall(CysAH.GetPrice, link or itemID))
        if p then return p end
    end
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if api then
        local p
        if link and api.GetAuctionPriceByItemLink then p = Good(pcall(api.GetAuctionPriceByItemLink, "CysUI", link))
        elseif itemID and api.GetAuctionPriceByItemID then p = Good(pcall(api.GetAuctionPriceByItemID, "CysUI", itemID)) end
        if p then return p end
    end
    if TSM_API and TSM_API.GetCustomPriceValue then
        local str = "i:" .. tostring(itemID)
        if link and TSM_API.ToItemString then
            local ok, s = pcall(TSM_API.ToItemString, link)
            if ok and type(s) == "string" then str = s end
        end
        return Good(pcall(TSM_API.GetCustomPriceValue, "first(DBMinBuyout, DBMarket)", str))
    end
end

-- is there any price addon at all? (for the hint in tooltips)
function Worth.HasPrices()
    return (CysAH and CysAH.GetPrice or Auctionator and Auctionator.API or TSM_API) and true or false
end

function Worth.Sold(link, itemID, bound)
    local vendor = Worth.Vendor(link)
    local auction = not bound and Worth.Auction(link, itemID) or nil
    auction = auction and auction * CUT
    if auction and auction > (vendor or 0) then return math.floor(auction + 0.5), "auction" end
    if vendor then return vendor, "vendor" end
end

-- what it turns into, and what that sells for on average (after the cut). No value when a material that comes up
-- often has no price; a rare one without a price just counts as nothing.
local lists = {} -- "quality:row:kind" -> list, built once
function Worth.Disenchant(link, itemID)
    local _, _, quality, level = GetItemInfo(link)
    local _, _, _, _, _, classID = GetItemInfoInstant(itemID or link)
    if not quality or not level or (classID ~= 2 and classID ~= 4) then return end
    local t = quality == 2 and GREEN or quality == 3 and BLUE or quality == 4 and EPIC
    local r = t and Row(t, level)
    if not r or (quality == 2 and level < 5) or (quality == 4 and level < 40) then return end
    local key = quality .. ":" .. tostring(r[1]) .. ":" .. classID
    local list = lists[key]
    if not list then
        list = {}
        local function Add(id, chance, lo, hi)
            if id and chance > 0 then list[#list + 1] = { id = id, name = MATS[id], chance = chance, lo = lo, hi = hi } end
        end
        if quality == 2 then
            local dust, essence = r[9], r[10]
            if classID == 2 then dust, essence = essence, dust end
            Add(r[2], dust, r[3], r[4])
            Add(r[5], essence, r[6], r[7])
            Add(r[8], r[11], 1, 1)
        elseif quality == 3 then
            local crystal = level > 55 and 0.5 or 0
            Add(r[2], 100 - crystal, 1, 1)
            Add(20725, crystal, 1, 1)
        else
            Add(r[2], 100, r[3], r[4])
        end
        table.sort(list, function(a, b) return a.chance > b.chance end)
        lists[key] = list
    end
    local value = 0
    for _, m in ipairs(list) do
        local p = Worth.Auction(nil, m.id)
        if p then value = value + p * CUT * m.chance / 100 * (m.lo + m.hi) / 2
        elseif m.chance >= 15 then value = nil break end
    end
    return list, value and value > 0 and math.floor(value + 0.5) or nil
end

-- short money for tight rows: 1g 20s, 45s, 80c
function Worth.Short(c)
    c = math.floor((c or 0) + 0.5)
    local g, s = math.floor(c / 10000), math.floor(c / 100) % 100
    if g >= 100 then return g .. "g" end
    if g > 0 then return s > 0 and (g .. "g " .. s .. "s") or (g .. "g") end
    if s > 0 then return s .. "s" end
    return (c % 100) .. "c"
end
