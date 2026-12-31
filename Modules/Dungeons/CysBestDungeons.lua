--------------------------------------------------------------------------------
-- Cys's UI - Best Dungeons
--
-- Which dungeon has the most upgrades for you: every dungeon (or raid) with the pieces in it that beat what you
-- wear, the best places on top. Opened with /cysbest or from CysUI Home.
--
-- Where items drop and what they are worth to you both come from Forever Leveling BiS, asked through its public API
-- (ForeverLevelingBiS_API: GetSources, GetGain). Nothing of its data is stored here: the drop list is asked for once
-- per session, a few milliseconds per frame while the window is open, and the scores again when your gear changes.
--
-- My wish lists (first dropdown, /cysbest wish): every wish list you keep in that addon at once, by dungeon, with what
-- each piece gains the spec the list is named after ("Fury", "Prot"). It shows one list at a time itself. We only read
-- the lists (GetWishLists): its stars put things on them and it takes them off when you have them.
--
-- Undermine Reals (first dropdown, /cysbest reals): what they buy, with the gain for each of your specs, and which
-- bosses still have some for you today.
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "dungeons", name = "Best Dungeons",
    desc = "Which dungeon or raid has the most upgrades for you, and who drops them. Needs the addon Forever Leveling BiS: it knows what drops where and scores it for your spec.",
    open = function()
        local Home = CysUI.Home
        if not (Home and Home.Tool and Home.Tool("best")) then CysUI.BestDungeons.Toggle() end
    end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T

local BD = {}
CUI.BestDungeons = BD

local floor, max, min, format = math.floor, math.max, math.min, string.format
local WIDTH, HEADER_H, BAR_H, ROW_H, ROWS, FOOT_H = 700, 44, 42, 36, 11, 28
local LIST_W = 262
local HEIGHT = HEADER_H + BAR_H + ROWS * ROW_H + FOOT_H
local STEP_MS = 4 -- work per frame while it reads
-- item numbers that exist on Forever: Classic's own, and the new ones
local RANGES = { { 1, 33000 }, { 180000, 310000 } }

local function DB()
    CysUIDB.bestDungeons = CysUIDB.bestDungeons or {}
    local db = CysUIDB.bestDungeons
    db.show = db.show or "dungeon"
    if db.sort ~= "total" then db.sort = "count" end
    if db.level ~= "all" then db.level = "mine" end -- mine: dungeons for your level | all: every level
    return db
end

local function API()
    local a = _G.ForeverLevelingBiS_API
    if type(a) == "table" and (a.version or 1) >= 6 and a.GetSources and a.GetGain then return a end
end
BD.API = API

--------------------------------------------------------------------------------
-- Data
--------------------------------------------------------------------------------
local zones       -- [name] = { id, name, raid, items = { [itemID] = { pct, who = { names }, boe, quests } } }; a wing is its own entry
local results     -- the list the window shows
local reading     -- "drops" | "scores" while it works
local progress = 0
local questItems  -- quest rewards, put with their dungeon once every dungeon's name is known

-- Who a dungeon is for, by zone ID, a wing by its name: { from, to, tank from, to, healer from, to, dps from, to }.
-- Ranges and role sweet spots were put together by Cys.
-- side: only that faction runs it. melee: the first good level for melee damage, where it differs.
local LEVELS = {
    [16919] = { 13, 20, 16, 18, 14, 16, 15, 17 }, -- Hall of Thanes
    [1581]  = { 17, 26, 20, 22, 18, 20, 19, 21 }, -- Deadmines
    [719]   = { 24, 32, 26, 28, 23, 25, 24, 26 }, -- Blackfathom Deeps
    [717]   = { 24, 32, 27, 28, 24, 26, 25, 27, side = "Alliance" }, -- Stockade
    [16732] = { 24, 33, 28, 29, 25, 27, 26, 28 }, -- Excavation Site
    [16544] = { 28, 35, 31, 32, 28, 30, 29, 31 }, -- City of Dalaran
    [721]   = { 29, 38, 33, 34, 30, 32, 31, 33 }, -- Gnomeregan
    [16550] = { 35, 42, 38, 40, 35, 37, 36, 38 }, -- Drowned City
    [16842] = { 40, 45, 43, 44, 40, 42, 41, 43 }, -- Krol'dok Stronghold
    [1176]  = { 44, 48, 46, 48, 43, 45, 44, 46 }, -- Zul'Farrak
    [2100]  = { 45, 50, 48, 49, 45, 47, 46, 48 }, -- Maraudon
    [16620] = { 48, 53, 51, 52, 48, 50, 49, 51 }, -- Alcaz Prison
    [1477]  = { 50, 55, 53, 54, 50, 52, 51, 53 }, -- Sunken Temple
    [1584]  = { 52, 60, 56, 58, 53, 56, 54, 57 }, -- Blackrock Depths
    [2557]  = { 54, 60, 58, 60, 55, 57, 56, 58 }, -- Dire Maul
    [16554] = { 55, 60, 59, 60, 56, 58, 57, 59 }, -- Blackmaw Hold
    [16667] = { 58, 60, 60, 60, 58, 60, 58, 60 }, -- Shaper's Terrace
    [2437]  = { 13, 18, 14, 16, 12, 15, 13, 16, side = "Horde" }, -- Ragefire Chasm
    [16611] = { 15, 22, 18, 20, 16, 19, 17, 20 }, -- Ruins of Lordaeron
    [718]   = { 15, 25, 19, 21, 17, 20, 17, 21 }, -- Wailing Caverns
    [209]   = { 20, 30, 23, 24, 21, 23, 20, 23 }, -- Shadowfang Keep
    [491]   = { 29, 38, 31, 33, 30, 32, 30, 32 }, -- Razorfen Kraul
    [722]   = { 37, 46, 39, 41, 36, 41, 37, 41 }, -- Razorfen Downs
    [1337]  = { 41, 51, 44, 46, 42, 44, 44, 45 }, -- Uldaman
    [2057]  = { 58, 60, 59, 60, 58, 60, 58, 60 }, -- Scholomance
    [2017]  = { 58, 60, 59, 60, 57, 60, 58, 60 }, -- Stratholme, both sides
    [796] = { 28, 46 }, [1583] = { 55, 60 }, [2159] = { 60, 60 }, -- Scarlet and Spire without a wing, Onyxia
}
local WINGS = {
    ["Scarlet Monastery: Graveyard"] = { 30, 38, 33, 36, 31, 35, 32, 36 },
    ["Scarlet Monastery: Library"]   = { 30, 38, 33, 36, 31, 35, 32, 36 },
    ["Scarlet Monastery: Armory"]    = { 34, 41, 37, 39, 35, 37, 36, 38 },
    ["Scarlet Monastery: Cathedral"] = { 37, 44, 40, 42, 37, 39, 38, 40 },
    ["Blackrock Spire: Lower"]       = { 55, 60, 59, 60, 56, 58, 57, 59 },
    ["Blackrock Spire: Upper"]       = { 58, 60, 60, 60, 58, 60, 58, 60, melee = 59 },
}
-- Levels of the ordinary enemies inside. The old dungeons: Classic's levels; the new ones: Blizzard's own range for
-- them, until somebody writes down the real ones. Only used to see when a place has gone grey for you.
local ENEMIES = {
    [16919] = { 13, 18 }, [1581] = { 18, 21 }, [719] = { 23, 28 }, [717] = { 23, 29 }, [16732] = { 26, 31 }, [16544] = { 28, 33 },
    [721] = { 25, 34 }, [16550] = { 35, 40 }, [16842] = { 40, 45 }, [1176] = { 43, 48 }, [2100] = { 43, 51 }, [16620] = { 48, 53 },
    [1477] = { 49, 55 }, [1584] = { 51, 59 }, [2437] = { 13, 16 }, [16611] = { 15, 20 }, [718] = { 17, 22 }, [209] = { 20, 26 },
    [491] = { 28, 33 }, [722] = { 39, 41 }, [1337] = { 37, 47 }, [796] = { 32, 42 },
    ["Scarlet Monastery: Graveyard"] = { 29, 34 }, ["Scarlet Monastery: Library"] = { 33, 37 },
    ["Scarlet Monastery: Armory"] = { 36, 40 }, ["Scarlet Monastery: Cathedral"] = { 38, 42 },
}
-- the roles a class can play; everyone can deal damage
local TANKS = { WARRIOR = true, PALADIN = true, DRUID = true, SHAMAN = true }
local HEALERS = { PRIEST = true, PALADIN = true, DRUID = true, SHAMAN = true }
local MELEE = { WARRIOR = true, ROGUE = true, PALADIN = true }
local ROLES = { { "Tank", 3, TANKS }, { "Healer", 5, HEALERS }, { "DPS", 7 } }
local EARLY, LATE, SOON = 1, 5, 3 -- a level early is fine, 5 levels past it still counts; gear you can wear within 3 levels

local function MyLevel()
    local l = UnitLevel("player")
    return type(l) == "number" and not (issecretvalue and issecretvalue(l)) and l > 0 and l or 60
end
-- the highest enemy level that is grey for you
local function GreyLevel(me)
    if me < 6 then return 0 elseif me < 40 then return me - floor(me / 10) - 5 elseif me < 60 then return me - floor(me / 5) - 1 end
    return me - 9
end
-- "none" | "some" | "most": how much of a place is grey for you, and its enemy levels
local function Grey(z)
    local e = not z.raid and (ENEMIES[z.name] or ENEMIES[z.id])
    if not e then return "none" end
    local grey = GreyLevel(MyLevel())
    return grey >= (e[1] + e[2]) / 2 and "most" or grey >= e[1] and "some" or "none", e[1], e[2]
end
local function Levels(z)
    if z.raid then return 60, 60 end
    local b = WINGS[z.name] or LEVELS[z.id]
    if b then return b[1], b[2] end
    return 58, 60 -- a dungeon this list doesn't know yet: only for the top levels
end
-- the sweet spots for the roles your class can play: { { "Tank", 20, 22 }, ... }, empty when none are known
local function Spots(z)
    local out, b = {}, not z.raid and (WINGS[z.name] or LEVELS[z.id])
    if not (b and b[3]) then return out end
    local _, class = UnitClass("player")
    for _, role in ipairs(ROLES) do
        if not role[3] or role[3][class] then
            local from = b[role[2]]
            if role[1] == "DPS" and b.melee and MELEE[class] then from = b.melee end
            out[#out + 1] = { role[1], from, b[role[2] + 1] }
        end
    end
    return out
end
local function Range(from, to) return from == to and tostring(from) or (from .. "-" .. to) end
-- "Tank 20-22  DPS 19-21": green while your level is in it
local function SpotText(e)
    local me, parts = MyLevel(), {}
    for i, sp in ipairs(e.spots) do
        parts[i] = sp[1] .. " " .. (me >= sp[2] and me <= sp[3] and "|cFF4FD66B" or "|cFFFFFFFF") .. Range(sp[2], sp[3]) .. "|r"
    end
    if #parts == 0 then return (e.from == e.to and "Level " or "Levels ") .. Range(e.from, e.to) end
    return table.concat(parts, "  ")
end
local function ForMe(z)
    local side = LEVELS[z.id] and LEVELS[z.id].side
    local mine = side and UnitFactionGroup("player")
    if mine and mine ~= side and (mine == "Horde" or mine == "Alliance") then return false end
    if DB().level == "all" then return true end
    local from, to = Levels(z)
    local me = MyLevel()
    return me >= from - EARLY and me <= to + LATE and Grey(z) ~= "most" -- grey enemies give nothing
end
BD.Levels, BD.ForMe = Levels, ForMe

local function Zone(id, name, raid)
    local z = zones[name]
    if not z then z = { id = id, name = name, items = {} }; zones[name] = z end
    if raid then z.raid = true end
    return z
end
local function ZoneItem(z, id)
    local it = z.items[id]
    if not it then it = { who = {} }; z.items[id] = it end
    return it
end

local function ReadItem(api, id)
    local ok, sources = pcall(api.GetSources, "item:" .. id) -- as a link: the addon then asks the game nothing
    if not ok or type(sources) ~= "table" then return end
    for _, s in ipairs(sources) do
        if s.zoneId and s.zone and (s.type == "drop" or (s.type == "boe" and s.dungeon)) then
            local it = ZoneItem(Zone(s.zoneId, s.zone, s.raid), id)
            local pct = tonumber(s.pct)
            if pct and pct > (it.pct or 0) then it.pct = pct end
            if s.type == "boe" or s.boe then it.boe = true end
            if s.npc and s.npc ~= "" and #it.who < 3 then it.who[#it.who + 1] = s.npc end
        elseif s.type == "quest" and s.zoneId and s.id then
            questItems[#questItems + 1] = { zone = s.zoneId, item = id, quest = s.id, name = s.name, level = tonumber(s.reqLevel or s.minLevel) }
        end
    end
end

local EQUIP_GROUP = { INVTYPE_ROBE = "INVTYPE_CHEST", INVTYPE_WEAPON = "hands", INVTYPE_WEAPONMAINHAND = "hands",
    INVTYPE_WEAPONOFFHAND = "hands", INVTYPE_2HWEAPON = "hands", INVTYPE_SHIELD = "hands", INVTYPE_HOLDABLE = "hands",
    INVTYPE_RANGEDRIGHT = "INVTYPE_RANGED", INVTYPE_THROWN = "INVTYPE_RANGED" }
local function EquipLoc(id)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get then return end
    local ok, _, _, _, loc = pcall(get, id)
    return ok and loc or nil
end
local function Owned(id)
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not get then return false end
    local ok, n = pcall(get, id, true)
    return ok and type(n) == "number" and n > 0
end
local function QuestDone(id)
    return C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(id) or false
end

-- the spec line picked in the window; the main spec when that line is gone
local function Line(api)
    local want = DB().line or 1
    if want == 1 or not api.GetSpecLines then return 1 end
    local ok, lines = pcall(api.GetSpecLines)
    return ok and type(lines) == "table" and lines[want] and want or 1
end

-- Weapons the picked spec line doesn't fight with. Forever Leveling BiS scores a weapon your setup can't hold in the
-- spec's OTHER setup (a two-hander for a dual wield Fury with Fury's two-hander weights), which looks like a big gain.
-- Casters and healers keep both: a staff, or a one-hander with something in the off hand, are equal choices for them.
local ONE_HAND = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true }
local TWO_HAND = { INVTYPE_2HWEAPON = true }
local TWO_HAND_CLASS = { WARRIOR = true, PALADIN = true, HUNTER = true }
local function NotMine(api, line)
    if not api.GetSpecLines then return end
    local ok, lines = pcall(api.GetSpecLines)
    local l = ok and type(lines) == "table" and lines[line]
    if not l then return end
    if l.setup == "dualwield" or l.setup == "shield" then return TWO_HAND end
    local _, class = UnitClass("player")
    local melee = TWO_HAND_CLASS[class] and not tostring(l.spec):find("^holy") or tostring(l.spec):find("^enhancement")
    if l.setup == "twohand" and melee then return ONE_HAND end
end

-- What a dungeon is worth: its upgrades, and for every slot only the best one counts toward the totals
local function Rate(z, gains, needs)
    local ups, best = {}, {}
    local cap = DB().level == "mine" and MyLevel() or nil -- quests you can't take yet don't count
    for id, it in pairs(z.items) do
        local gain = gains[id]
        if gain then
            it.quest, it.wings = nil, nil
            local open = it.pct or it.boe or #it.who > 0 -- a drop; a quest reward counts only until the quest is done
            for _, q in ipairs(it.quests or {}) do if not QuestDone(q.id) and not (cap and q.level and q.level > cap) then open = true; it.quest, it.wings = q.name or true, q.wings end end
            if open and not Owned(id) then
                local loc = EquipLoc(id)
                local group = EQUIP_GROUP[loc or ""] or loc or "?"
                ups[#ups + 1] = { id = id, gain = gain, loc = loc, src = it, need = needs[id] }
                best[group] = max(best[group] or 0, gain)
            end
        end
    end
    if #ups == 0 then return end
    table.sort(ups, function(a, b) if a.gain ~= b.gain then return a.gain > b.gain end return a.id < b.id end)
    local total = 0
    for _, v in pairs(best) do total = total + v end
    local from, to = Levels(z)
    local grey, low, high = Grey(z)
    return { name = z.name, grey = grey, low = low, high = high, from = from, to = to, spots = Spots(z), raid = z.raid, ups = ups, count = #ups, total = total }
end

--------------------------------------------------------------------------------
-- Wish lists
--------------------------------------------------------------------------------
local wish, wishWait, wishTries -- the rows, made when shown; true while a gain wasn't loaded yet
local ELSEWHERE = "Anywhere else"
local ROLE_WORDS = { tank = { "protection", "bear" }, heal = { "restoration", "holy" }, healer = { "restoration", "holy" }, healing = { "restoration", "holy" } }
local function WishMode() return DB().view == "wish" end

-- the spec line a list is for, by its name; false = a spec of yours that isn't set up as a line there; else the main spec
local function LineOf(name, lines, specs)
    for word in name:lower():gmatch("%a+") do
        for _, want in ipairs(#word >= 3 and (ROLE_WORDS[word] or { word }) or {}) do
            for i, l in ipairs(lines) do if tostring(l.spec):find("^" .. want) then return i end end
            for _, s in ipairs(specs) do if s:find("^" .. want) then return false end end
        end
    end
    return 1
end

-- where a piece comes from: { { place, src } }, dungeons and raids first; one row under ELSEWHERE when there is none
local function Places(api, id)
    local out, other = {}, nil
    local ok, sources = pcall(api.GetSources, "item:" .. id)
    for _, s in ipairs(ok and type(sources) == "table" and sources or {}) do
        local place, raid = nil, s.raid
        if (s.type == "drop" or (s.type == "boe" and s.dungeon)) and s.zoneId then place = s.zone
        elseif s.type == "quest" and LEVELS[s.zoneId or 0] and C_Map and C_Map.GetAreaInfo then
            local fine, n = pcall(C_Map.GetAreaInfo, s.zoneId)
            place = fine and n or nil
        end
        if place then
            local at
            for _, o in ipairs(out) do if o.name == place then at = o end end
            if not at then at = { name = place, id = s.zoneId, raid = raid, src = { who = {} } }; out[#out + 1] = at end
            local src = at.src
            if s.type == "quest" then src.quest = s.name or true end
            if s.type == "boe" or s.boe then src.boe = true end
            if s.npc and s.npc ~= "" and #src.who < 3 then src.who[#src.who + 1] = s.npc end
        elseif not other then
            other = { name = ELSEWHERE, src = { who = {}, boe = s.type == "boe" or nil } }
            if s.type == "quest" then other.src.quest = s.name or true
            else other.src.who[1] = s.type == "crafted" and (s.profession or "Crafted") or s.type == "vendor" and (s.npc or "Vendor") or s.type == "boe" and "World drop" or s.npc end
        end
    end
    if #out == 0 then out[1] = other or { name = ELSEWHERE, src = { who = {} } } end
    return out
end

local function ReadWish(api)
    local ok, all = pcall(api.GetWishLists)
    local okL, lines = pcall(api.GetSpecLines)
    local _, class = UnitClass("player")
    local okS, specs = pcall(api.GetSpecs, class)
    lines, specs = okL and type(lines) == "table" and lines or {}, okS and type(specs) == "table" and specs or {}
    local items, order = {}, {}
    wishWait = false
    for _, l in ipairs(ok and type(all) == "table" and all or {}) do
        local line = LineOf(l.name or "", lines, specs)
        local skip = line and NotMine(api, line)
        for _, e in ipairs(l.items or {}) do
            local it = items[e.id]
            if not it then it = { id = e.id, loc = EquipLoc(e.id), tags = {} }; items[e.id] = it; order[#order + 1] = it end
            local tag = { name = l.name or "Wish list", noSpec = line == false }
            if line and not (skip and skip[it.loc or ""]) then
                local what = e.itemString or e.id
                local gain, loading = api.GetGain(what, line)
                if gain == nil and not loading then gain, loading = api.GetGain(what, line, { later = true }) end
                if loading then wishWait = true end
                if type(gain) == "number" then tag.gain = gain; it.gain = max(it.gain or gain, gain) end
            end
            it.tags[#it.tags + 1] = tag
        end
    end
    local places, out = {}, {}
    for _, it in ipairs(order) do
        for _, p in ipairs(Places(api, it.id)) do
            local r = places[p.name]
            if not r then
                r = { name = p.name, id = p.id, raid = p.raid, ups = {}, total = 0, wish = true }
                if p.name == ELSEWHERE then r.spots, r.note = {}, "Crafted, vendors, quests, world drops"
                else
                    r.from, r.to = Levels(r)
                    r.grey, r.low, r.high = Grey(r)
                    r.spots = Spots(r)
                end
                places[p.name] = r
                out[#out + 1] = r
            end
            r.ups[#r.ups + 1] = { id = it.id, gain = it.gain, loc = it.loc, src = p.src, tags = it.tags }
        end
    end
    for _, r in ipairs(out) do
        r.count = #r.ups
        table.sort(r.ups, function(a, b)
            local x, y = a.gain or -1e9, b.gain or -1e9
            if x ~= y then return x > y end
            return a.id < b.id
        end)
    end
    table.sort(out, function(a, b)
        if (a.name == ELSEWHERE) ~= (b.name == ELSEWHERE) then return b.name == ELSEWHERE end
        if a.count ~= b.count then return a.count > b.count end
        return a.name < b.name
    end)
    return out
end
local function WishRows()
    local api = API()
    if not (api and api.GetWishLists and api.GetSpecs) then return {} end
    if not wish then
        wish = ReadWish(api)
        if wishWait and (wishTries or 0) < 4 then
            wishTries = (wishTries or 0) + 1
            C_Timer.After(2, function() wish = nil; if BD.IsOpen() and WishMode() then BD.Paint() end end)
        end
    end
    return wish
end
-- "Fury +12.3": green for a gain, grey for none (or no score)
local function TagText(t)
    local name = t.name
    if #name > 12 then name = name:sub(1, 11):gsub("[\194-\244][\128-\191]*$", "") .. "." end
    return "|cFFFFFFFF" .. name .. "|r" .. (t.gain and format(t.gain > 0 and " |cFF4FD66B%+.1f|r" or " |cFF999999%+.1f|r", t.gain) or "")
end

--------------------------------------------------------------------------------
-- Tarnished Undermine Reals (first dropdown, /cysbest reals)
--
-- What they buy, with what each piece gains your specs, and which bosses still have one for you today. A boss gives its
-- Reals once a day; the game doesn't say which ones you had, so we write it down when your Reals go up in a dungeon:
-- the boss is the one whose loot was open, or else the last one that died. Works without Forever Leveling BiS too,
-- only without the gains.
--------------------------------------------------------------------------------
local RL = { CURRENCY = 3469, ITEM = 226404, CAP = 165 }
BD.Reals = RL
-- bosses: { name, Reals, encounter IDs, creature IDs }. zone: the name Forever Leveling BiS has for the place.
RL.DUNGEONS = {
    { name = "Sunken Temple", zone = "The Temple of Atal'Hakkar", none = "the six altar bosses", bosses = {
        { "Atal'alarion", 1, { 3582 }, { 8580 } }, { "Dreamscythe & Weaver", 1, { 486, 487, 3587, 3588 }, { 5720, 5721 } },
        { "Morphaz & Hazzas", 1, { 490, 491, 3586 }, { 5719, 221943 } }, { "Jammal'an & Ogom", 1, { 488, 3589 }, { 5710, 5711 } },
        { "Avatar of Hakkar", 1, { 492, 3583 }, { 8443 } }, { "Shade of Eranikus", 1, { 493, 3584 }, { 5709 } } } },
    { name = "Blackrock Depths", zone = "Blackrock Depths", none = "Gerstahn, Roccor, Grebmar, the Ring of Law, Loregrain, Stilgiss, the bar bosses and Princess Moira. The Seven: not confirmed", bosses = {
        { "Lord Incendius", 1, { 232 }, { 9017 } }, { "Fineous Darkvire", 1, { 234 }, { 9056 } }, { "Bael'Gar", 1, { 235 }, { 9016 } },
        { "General Angerforge", 1, { 236 }, { 9033 } }, { "Golem Lord Argelmach", 1, { 237 }, { 8983 } },
        { "Hurley Blackbreath", 1, { 238 }, { 9537 } }, { "Phalanx", 1, { 239 }, { 9502 } }, { "Ambassador Flamelash", 1, { 242 }, { 9156 } },
        { "Magmus", 1, { 244 }, { 9938 } }, { "Emperor Dagran Thaurissan", 2, { 245 }, { 9019 } } } },
    { name = "Lower Blackrock Spire", zone = "Blackrock Spire: Lower", none = "Quartermaster Zigris", bosses = {
        { "Highlord Omokk", 1, { 267 }, { 9196 } }, { "Shadow Hunter Vosh'gajin", 1, { 268 }, { 9236 } }, { "War Master Voone", 1, { 269 }, { 9237 } },
        { "Mother Smolderweb", 1, { 270 }, { 10596 } }, { "Urok Doomhowl", 1, { 271 }, { 10584 } }, { "Halycon", 1, { 274 }, { 10220 } },
        { "Gizrul the Slavener", 1, { 273 }, { 10268 } }, { "Overlord Wyrmthalak", 3, { 275 }, { 9568 } } } },
    { name = "Upper Blackrock Spire", zone = "Blackrock Spire: Upper", none = "Solakar Flamewreath, Goraluk Anvilcrack and Gyth", bosses = {
        { "Pyroguard Emberseer", 1, { 276, 3062 }, { 9816 } }, { "Warchief Rend Blackhand", 1, { 278, 3063 }, { 10429 } },
        { "The Beast", 1, { 279, 3068 }, { 10430 } }, { "General Drakkisath", 3, { 280, 3069 }, { 10363 } } } },
    { name = "Dire Maul: East", zone = "Dire Maul", bosses = {
        { "Pusillin", 1, {}, { 14354 } }, { "Zevrim Thornhoof", 1, { 343 }, { 11490 } }, { "Hydrospawn", 1, { 344 }, { 13280 } },
        { "Lethtendris", 1, { 345 }, { 14327 } }, { "Alzzin the Wildshaper", 1, { 346 }, { 11492 } } } },
    { name = "Dire Maul: West", zone = "Dire Maul", bosses = {
        { "Tendris Warpwood", 1, { 350 }, { 11489 } }, { "Illyanna Ravenoak", 1, { 347 }, { 11488 } }, { "Magister Kalendris", 1, { 348 }, { 11487 } },
        { "Immol'thar", 1, { 349 }, { 11496 } }, { "Prince Tortheldrin", 1, { 361 }, { 11486 } } } },
    { name = "Dire Maul: North", zone = "Dire Maul", none = "everyone before the king", bosses = { { "King Gordok", 3, { 368 }, { 11501 } } } },
    { name = "Blackmaw Hold", zone = "Blackmaw Hold", bosses = {
        { "Impaan the Imprisoner", 1, { 3316 }, { 247206 } }, { "Bonesnout the Unbroken", 1, { 3322 }, { 247198 } }, { "Withermaw", 1, { 3315 }, { 247195 } },
        { "Elder Shaman Bloodmane", 1, { 3327 }, { 247209 } }, { "Blackmaw Behemoth", 1, { 3323 }, { 247207 } },
        { "Unbound Spirit", 1, { 3336 }, { 247231 } }, { "Varrox Bleakhoof", 1, { 3334 }, { 247234 } } } },
    { name = "Shaper's Terrace", zone = "The Shaper's Terrace", bosses = {
        { "Titanosaur", 1, { 3498 }, {} }, { "Venomridge", 1, { 3501 }, { 261813 } }, { "Thunderhoof", 1, { 3500 }, { 261812 } },
        { "Direhorn Matriarch", 1, { 3507 }, { 262127 } }, { "Cinder", 1, { 3503 }, {} }, { "Bolt", 1, { 3505 }, {} }, { "Snowtalon", 1, { 3597 }, {} },
        { "Vitrix", 1, { 3600 }, {} }, { "Izha'Rel and Tor'Rel", 1, { 3499 }, { 261811 } }, { "Nanaya", 1, { 3502 }, { 261809 } } } },
    { name = "Scholomance", zone = "Scholomance", bosses = {
        { "Kirtonos the Herald", 1, { 2805 }, { 10506 } }, { "Jandice Barov", 1, { 2804 }, { 10503 } }, { "Rattlegore", 1, { 2811 }, { 11622 } },
        { "Marduk Blackpool", 1, { 2809 }, { 10433 } }, { "Vectus", 1, { 2813 }, { 10432 } }, { "Ras Frostwhisper", 1, { 2810 }, { 10508 } },
        { "Instructor Malicia", 1, { 2803 }, { 10505 } }, { "Doctor Theolen Krastinov", 1, { 2802 }, { 11261 } },
        { "Lorekeeper Polkelt", 1, { 2808 }, { 10901 } }, { "The Ravenian", 1, { 2812 }, { 10507 } }, { "Lord Alexei Barov", 1, { 2807 }, { 10504 } },
        { "Lady Illucia Barov", 1, { 2806 }, { 10502 } }, { "Darkmaster Gandling", 1, { 2801 }, { 1853 } } } },
    { name = "Stratholme: Living", zone = "Stratholme: Live", bosses = {
        { "The Unforgiven", 1, { 472 }, { 10516 } }, { "Timmy the Cruel", 1, { 474 }, { 10808 } }, { "Malor the Zealous", 1, { 476 }, { 11032 } },
        { "Postmaster Malown", 1, { 2798 }, { 11143 } }, { "Ezra Grimm", 1, {}, { 11058 } }, { "Cannon Master Willey", 1, { 475 }, { 10997 } },
        { "Archivist Galford", 1, { 477 }, { 10811 } }, { "Balnazzar", 1, { 478 }, { 10812, 10813 } } } },
    { name = "Stratholme: Undead", zone = "Stratholme: Undead", bosses = {
        { "Baroness Anastari", 1, { 479 }, { 10436 } }, { "Nerub'enkan", 1, { 480 }, { 10437 } }, { "Maleki the Pallid", 1, { 481 }, { 10438 } },
        { "Magistrate Barthilas", 1, { 482 }, { 10435 } }, { "Ramstein the Gorger", 1, { 483 }, { 10439 } }, { "Baron Rivendare", 2, { 484 }, { 10440 } } } },
}
-- what Pix Xizzix sells: { item, price, classes }; no classes = for everyone
RL.SHOP = {
    { 272437, 125 }, { 272438, 125 }, { 272439, 125 }, { 272440, 125 }, -- trinkets
    { 272406, 75 }, { 272407, 75 }, { 272408, 75 }, { 272409, 75 }, { 272411, 75 }, { 272413, 75 }, { 272414, 75 }, { 272415, 75 }, -- rings, cloaks
    { 272393, 100, "PRIEST MAGE WARLOCK" }, { 272394, 100, "PRIEST" }, { 272395, 100, "ROGUE" }, { 272397, 100, "HUNTER" }, { 272403, 100, "WARRIOR" }, -- belts
    { 272396, 100, "DRUID" }, { 272398, 100, "DRUID" }, { 272401, 100, "DRUID" }, { 272404, 100, "PALADIN" }, { 272405, 100, "PALADIN" },
    { 272399, 100, "SHAMAN" }, { 272402, 100, "SHAMAN" }, { 272410, 100, "SHAMAN" },
    { 272427, 50, "DRUID" }, { 272428, 50, "DRUID" }, { 272429, 50, "DRUID" }, { 272430, 50, "DRUID" }, -- relics
    { 272431, 50, "SHAMAN" }, { 272432, 50, "SHAMAN" }, { 272433, 50, "SHAMAN" }, { 228176, 15, "SHAMAN" },
    { 272434, 50, "PALADIN" }, { 272435, 50, "PALADIN" }, { 272436, 50, "PALADIN" }, { 228175, 15, "PALADIN" },
    { 272151, 5, again = true }, -- supply crate: herbs and other materials
}
RL.byFight, RL.byNPC = {}, {}
for _, d in ipairs(RL.DUNGEONS) do
    for _, b in ipairs(d.bosses) do
        for _, id in ipairs(b[3]) do RL.byFight[id] = b end
        for _, id in ipairs(b[4]) do RL.byNPC[id] = b end
    end
end

function RL.On() return DB().view == "reals" end
function RL.Plain(v)
    if issecretvalue and issecretvalue(v) then return end
    return v
end
-- how many you have and how many you can hold; nil while the game doesn't say
function RL.Have()
    if not (C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo) then return nil, RL.CAP end
    local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfo, RL.CURRENCY)
    if not ok or type(info) ~= "table" then return nil, RL.CAP end
    local cap = tonumber(RL.Plain(info.maxQuantity))
    return tonumber(RL.Plain(info.quantity)), cap and cap > 0 and cap or RL.CAP
end
function RL.Icon()
    return C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(RL.ITEM) or "Interface\\Icons\\INV_Misc_Coin_16"
end
function RL.Now() return GetServerTime and GetServerTime() or time() end
-- seconds until the bosses have Reals again (the game's daily reset)
function RL.UntilReset()
    local get = C_DateAndTime and C_DateAndTime.GetSecondsUntilDailyReset or GetQuestResetTime
    local ok, s = pcall(get)
    s = ok and tonumber(s)
    return s and s > 0 and s <= 86400 and s or nil
end
-- this character's bosses: [boss name] = when its Reals were looted, only today's
function RL.Looted()
    CysUICharDB = CysUICharDB or {}
    local t = CysUICharDB.realsLooted
    if type(t) ~= "table" then t = {}; CysUICharDB.realsLooted = t end
    local now = RL.Now()
    local since = now - 86400 + (RL.UntilReset() or 0)
    for name, at in pairs(t) do if type(at) ~= "number" or at < since then t[name] = nil end end
    return t
end
-- what a boss gives: what we saw it give, else the list above
function RL.Worth(b) return DB().realWorth and DB().realWorth[b[1]] or b[2] end
-- still there today, and in all: one dungeon, or every wing of a place by its name in Forever Leveling BiS
function RL.Left(d, looted)
    local n, all = 0, 0
    looted = looted or RL.Looted()
    for _, b in ipairs(d.bosses) do
        local w = RL.Worth(b)
        all = all + w
        if not looted[b[1]] then n = n + w end
    end
    return n, all
end
function RL.ByZone(zone)
    local n, all, looted = 0, 0, nil
    for _, d in ipairs(RL.DUNGEONS) do
        if d.zone == zone then
            looted = looted or RL.Looted()
            local x, y = RL.Left(d, looted)
            n, all = n + x, all + y
        end
    end
    if all > 0 then return n, all end
end

-- the shop's rows for your class, best gain first; what you own is left out
function RL.Items(have)
    if RL.items then return RL.items end
    local api, out, wait = API(), {}, false
    local ok, lines
    if api and api.GetSpecLines then ok, lines = pcall(api.GetSpecLines) end
    lines = ok and type(lines) == "table" and lines or {}
    local _, class = UnitClass("player")
    for _, s in ipairs(RL.SHOP) do
        local id = s[1]
        if (not s[3] or s[3]:find(class or "?", 1, true)) and (s.again or not Owned(id)) then
            local e = { id = id, cost = s[2], have = have, loc = EquipLoc(id), tags = {}, src = { who = {} } }
            for i, l in ipairs(s.again and {} or lines) do
                local gain, loading = api.GetGain(id, i)
                if gain == nil and not loading then gain, loading = api.GetGain(id, i, { later = true }) end
                if loading then wait = true end
                if type(gain) == "number" then
                    e.tags[#e.tags + 1] = { name = l.label or l.spec or "Spec " .. i, gain = gain, spec = true }
                    e.gain = max(e.gain or gain, gain)
                end
            end
            table.sort(e.tags, function(a, b) return a.gain > b.gain end)
            out[#out + 1] = e
        end
    end
    table.sort(out, function(a, b)
        local x, y = a.gain or -1e9, b.gain or -1e9
        if x ~= y then return x > y end
        if a.cost ~= b.cost then return a.cost > b.cost end
        return a.id < b.id
    end)
    RL.items = out
    if wait and (RL.tries or 0) < 4 then
        RL.tries = (RL.tries or 0) + 1
        C_Timer.After(2, function() RL.items = nil; if BD.IsOpen() and RL.On() then BD.Paint() end end)
    end
    return out
end

-- the window's list: the shop first, then the dungeons with the most Reals left today
function RL.Rows()
    local have, cap = RL.Have()
    local looted, out = RL.Looted(), {}
    for _, d in ipairs(RL.DUNGEONS) do
        local n, all = RL.Left(d, looted)
        local r = { name = d.name, reals = true, count = n, all = all, none = d.none, spots = {}, ups = {}, bar = n / all,
            note = n == 0 and "|cFF4FD66BDone for today|r" or n .. " of " .. all .. " left today" }
        for _, b in ipairs(d.bosses) do r.ups[#r.ups + 1] = { boss = b[1], n = RL.Worth(b), done = looted[b[1]] ~= nil } end
        out[#out + 1] = r
    end
    table.sort(out, function(a, b) if a.count ~= b.count then return a.count > b.count end return a.name < b.name end)
    local full = have and have >= cap
    table.insert(out, 1, { name = "What to buy", reals = true, shop = true, count = have or 0, spots = {}, bar = (have or 0) / cap,
        note = "Pix Xizzix, Booty Bay" .. (full and "  |cFFFF9933Full|r" or ""), have = have, cap = cap, ups = RL.Items(have) })
    return out
end
function RL.Price(e)
    local slot = e.loc and e.loc ~= "" and _G[e.loc]
    local t = (type(slot) == "string" and slot ~= "" and slot .. "  |cFF555555-|r  " or "") .. "|cFFFFFFFF" .. e.cost .. " Reals|r"
    if not e.have then return t end
    return t .. "  |cFF555555-|r  " .. (e.have >= e.cost and "|cFF4FD66BYou can buy it|r" or (e.cost - e.have) .. " to go")
end
function RL.Foot()
    local s = RL.UntilReset()
    return "Each boss gives its Reals once a day." .. (s and format("  New ones in %dh %dm.", floor(s / 3600), floor(s % 3600 / 60)) or "")
end

-- Which boss a Real came from
function RL.Got(change, have, cap)
    local now, b = RL.Now(), nil
    local looted = RL.Looted()
    if RL.open and now - RL.open.at <= 120 and not looted[RL.open.boss[1]] then b = RL.open.boss end
    if not b then -- the last boss that died and still had some
        for i = #(RL.kills or {}), 1, -1 do
            local k = RL.kills[i]
            if now - k.at <= 900 and not looted[k.boss[1]] then b = k.boss break end
        end
    end
    RL.open = nil
    if not b then return end
    looted[b[1]] = now
    if have < cap and change <= 5 and change ~= b[2] then -- not when the cap cut it short
        DB().realWorth = DB().realWorth or {}
        DB().realWorth[b[1]] = change
    elseif change == b[2] and DB().realWorth then DB().realWorth[b[1]] = nil end
end
RL.watch = CreateFrame("Frame")
for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "CURRENCY_DISPLAY_UPDATE", "ENCOUNTER_END", "LOOT_READY" }) do RL.watch:RegisterEvent(ev) end
RL.watch:SetScript("OnEvent", function(_, event, id, _, _, _, success)
    if event == "ENCOUNTER_END" then
        id, success = RL.Plain(id), RL.Plain(success)
        local b = id and RL.byFight[id]
        if b and success == 1 then
            RL.kills = RL.kills or {}
            RL.kills[#RL.kills + 1] = { boss = b, at = RL.Now() }
        end
    elseif event == "LOOT_READY" then
        if not (IsInInstance() and GetLootSourceInfo) then return end
        for slot = 1, GetNumLootItems() do
            local guid = RL.Plain((GetLootSourceInfo(slot)))
            local npc = type(guid) == "string" and tonumber(guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
            if npc and RL.byNPC[npc] then RL.open = { boss = RL.byNPC[npc], at = RL.Now() } break end
        end
    else
        local have, cap = RL.Have()
        if not have then return end
        local before = RL.last
        RL.last = have
        if before == have then return end
        local _, kind = IsInInstance()
        if event == "CURRENCY_DISPLAY_UPDATE" and before and have > before and kind == "party" then RL.Got(have - before, have, cap) end
        RL.items = nil
        if BD.IsOpen() and RL.On() then BD.Paint() end
    end
end)

local worker = CreateFrame("Frame")
worker:Hide()
local job
worker:SetScript("OnUpdate", function()
    local stop = debugprofilestop() + STEP_MS
    repeat
        local ok, done = xpcall(job, geterrorhandler())
        if not ok or done then
            job = nil
            worker:Hide()
            if not ok then reading = nil end
            BD.Paint()
            return
        end
    until debugprofilestop() >= stop
    BD.PaintProgress()
end)
local function Work(kind, fn)
    reading, progress, job = kind, 0, fn
    worker:Show()
end

-- the level a piece asks for; nil while the game hasn't loaded it
local function NeedLevel(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local ok, name, _, _, _, need = pcall(get, id)
    if ok and name then return tonumber(need) or 0 end
end

-- score every item once for the spec in use, then rank the dungeons
local dirty
function BD.Score()
    local api = API()
    if not (api and zones) then return end
    dirty = nil
    local line, list, seen, gains, needs, mine = Line(api), {}, {}, {}, {}, {}
    for _, z in pairs(zones) do
        if ForMe(z) then
            mine[#mine + 1] = z
            for id in pairs(z.items) do if not seen[id] then seen[id] = true; list[#list + 1] = id end end
        end
    end
    local me = MyLevel()
    local soon = DB().level == "mine" and me < 60
    local least = tonumber(api.UPGRADE_GAIN) or 0.05
    local i, waiting, skip = 0, false, NotMine(api, line)
    Work("scores", function()
        i = i + 1
        local id = list[i]
        if id then
            progress = i / #list
            if skip and skip[EquipLoc(id) or ""] then return end
            local gain, loading = api.GetGain(id, line)
            if type(gain) == "number" and gain >= least then gains[id] = gain end
            if loading then waiting = true
            elseif gain == nil and soon then
                -- not wearable yet: a dungeon's own drops often ask for a level or two more
                local later, wait = api.GetGain(id, line, { later = true })
                if wait then waiting = true
                elseif type(later) == "number" and later >= least then
                    local need = NeedLevel(id)
                    if not need then waiting = true
                    elseif need > me and need <= me + SOON then gains[id], needs[id] = later, need end
                end
            end
            return
        end
        local out = {}
        for _, z in ipairs(mine) do
            local r = Rate(z, gains, needs)
            if r then out[#out + 1] = r end
        end
        results, reading = out, nil
        -- something wasn't loaded yet (right after login): again in a moment, a few times at most
        if waiting and (BD.retries or 0) < 4 then
            BD.retries = (BD.retries or 0) + 1
            C_Timer.After(2, function() if BD.IsOpen() and not reading then BD.Score() end end)
        end
        return true
    end)
end

function BD.Read()
    local api = API()
    if not api or reading then return end
    if zones then return BD.Score() end
    zones, questItems = {}, {}
    local r, id, total, did = 1, RANGES[1][1] - 1, 0, 0
    for _, x in ipairs(RANGES) do total = total + x[2] - x[1] + 1 end
    Work("drops", function()
        for _ = 1, 50 do
            id = id + 1
            if id > RANGES[r][2] then
                r = r + 1
                if not RANGES[r] then
                    -- quests filed under a dungeon belong to its loot too
                    -- (a dungeon with wings gets them in every wing: which one a quest is for isn't known)
                    local byID = {}
                    for _, z in pairs(zones) do
                        byID[z.id] = byID[z.id] or {}
                        table.insert(byID[z.id], z)
                    end
                    for _, q in ipairs(questItems) do
                        for _, z in ipairs(byID[q.zone] or {}) do
                            local it = ZoneItem(z, q.item)
                            it.quests = it.quests or {}
                            it.quests[#it.quests + 1] = { id = q.quest, name = q.name, level = q.level, wings = #byID[q.zone] > 1 }
                        end
                    end
                    questItems, reading = nil, nil
                    if not next(zones) then zones = nil; results = {}; return true end -- not ready: read again next time
                    C_Timer.After(0, BD.Score)
                    return true
                end
                id = RANGES[r][1]
            end
            did = did + 1
            ReadItem(api, id)
        end
        progress = did / total
    end)
end

local hooked
local function Listen()
    local api = API()
    if hooked or not (api and api.OnChanged) then return end
    hooked = true
    local queued
    if api.OnWishListChanged then
        api.OnWishListChanged(function() wish = nil; if BD.IsOpen() and WishMode() then BD.Paint() end end)
    end
    api.OnChanged(function()
        dirty, wish, RL.items = true, nil, nil
        if queued or not BD.IsOpen() then return end
        queued = true
        C_Timer.After(1, function()
            queued = nil
            if BD.IsOpen() and (WishMode() or RL.On()) then BD.Paint()
            elseif dirty and BD.IsOpen() and not reading and not InCombatLockdown() then BD.Score() end
        end)
    end)
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------
local frame
local left, right = {}, {}
local offL, offR, picked = 0, 0, nil
function BD.IsOpen() return frame ~= nil and frame:IsShown() end

local SHOW = { { "dungeon", "Dungeons" }, { "raid", "Raids" }, { "all", "Dungeons and raids" } }
local SORT = { { "count", "Most upgrades" }, { "total", "Biggest gain" } }
local LEVEL = { { "mine", "Right for my level" }, { "all", "Any level" } }
local LEVEL_TIP = {
    { "Right for my level", "dungeons you can run now where most enemies aren't grey for you, quests you can take, and drops you can wear within " .. SOON .. " levels" },
    { "Any level", "every dungeon, also far above or below you" },
}
local SORT_TIP = {
    { "Most upgrades", "how many pieces beat what you wear" },
    { "Biggest gain", "what you gain with the best piece for every slot" },
}

local function List()
    if WishMode() then return WishRows(), "count" end
    if RL.On() then return RL.Rows(), "count" end
    local db, out = DB(), {}
    for _, r in ipairs(results or {}) do
        if db.show == "all" or (db.show == "raid") == (r.raid == true) then out[#out + 1] = r end
    end
    local key = db.sort
    table.sort(out, function(a, b)
        if a[key] ~= b[key] then return a[key] > b[key] end
        if a.total ~= b.total then return a.total > b.total end
        return a.name < b.name
    end)
    return out, key
end

local function ItemText(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, link, quality = get(id)
    if not name then return "|cFF999999Loading...|r" end
    local q = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality or 1]
    return q and q.hex and (q.hex .. name .. "|r") or name, link
end

local function SourceText(e)
    if e.cost then return RL.Price(e) end
    local parts, s = {}, e.src
    local slot = e.loc and _G[e.loc]
    if type(slot) == "string" and slot ~= "" then parts[1] = slot end
    if s.quest then parts[#parts + 1] = "|cFFFFD100Quest|r" .. (type(s.quest) == "string" and (" " .. s.quest) or "") .. (s.wings and "  |cFF999999(some wing)|r" or "")
    elseif #s.who > 0 then parts[#parts + 1] = s.who[1] .. (#s.who > 1 and (" +" .. (#s.who - 1)) or "") end
    if s.boe then parts[#parts + 1] = "|cFF4FD66BBind on Equip|r" end
    if e.need then table.insert(parts, 1, "|cFFFF9933Level " .. e.need .. "|r") end
    return table.concat(parts, "  |cFF555555-|r  ")
end

local function LeftRow(i)
    local r = CreateFrame("Button", nil, frame)
    r:SetSize(LIST_W, ROW_H)
    r:SetPoint("TOPLEFT", 1, -(HEADER_H + BAR_H + (i - 1) * ROW_H))
    r.sel = W.Texture(r, "BACKGROUND", T.selected); r.sel:SetAllPoints()
    r.hl = W.Texture(r, "BACKGROUND", T.cardHover, 1); r.hl:SetAllPoints(); r.hl:Hide()
    r.tick = W.Texture(r, "ARTWORK", T.tint)
    r.tick:SetPoint("TOPLEFT"); r.tick:SetPoint("BOTTOMLEFT"); r.tick:SetWidth(2)
    r.name = W.Text(r, 13, { 1, 1, 1 })
    r.name:SetPoint("TOPLEFT", 12, -3)
    r.name:SetPoint("RIGHT", -58, 0)
    r.name:SetWordWrap(false)
    r.num = W.Text(r, 13, T.accent, "RIGHT")
    r.num:SetPoint("TOPRIGHT", -12, -3)
    r.spot = W.Text(r, 11, W.GREY)
    r.spot:SetPoint("BOTTOMLEFT", 12, 7)
    r.spot:SetPoint("RIGHT", -8, 0)
    r.spot:SetWordWrap(false)
    r.track = W.Texture(r, "BORDER", T.card)
    r.track:SetPoint("BOTTOMLEFT", 12, 3); r.track:SetSize(LIST_W - 24, 2)
    r.bar = W.Texture(r, "ARTWORK", T.brand)
    r.bar:SetPoint("LEFT", r.track, "LEFT"); r.bar:SetHeight(2)
    r:SetScript("OnEnter", function(s)
        s.hl:Show()
        local e = s.entry
        if not e then return end
        GameTooltip:SetOwner(s, "ANCHOR_LEFT")
        GameTooltip:AddLine(e.name, 1, 0.82, 0)
        if e.shop then
            GameTooltip:AddLine("Pix Xizzix in Booty Bay (28, 76) sells these for Tarnished Undermine Reals.", 1, 1, 1, true)
            if e.have then GameTooltip:AddDoubleLine("You have", e.have .. " of " .. e.cap, 0.7, 0.7, 0.7, 1, 1, 1) end
        elseif e.note then GameTooltip:AddLine(e.note, 1, 1, 1) else GameTooltip:AddDoubleLine("Levels", Range(e.from, e.to), 0.7, 0.7, 0.7, 1, 1, 1) end
        if e.low then
            local bad = e.grey ~= "none"
            GameTooltip:AddDoubleLine("Enemies", Range(e.low, e.high) .. (e.grey == "most" and " (mostly grey for you)" or bad and " (some grey for you)" or ""),
                0.7, 0.7, 0.7, bad and 0.65 or 1, bad and 0.65 or 1, bad and 0.65 or 1)
        end
        for _, sp in ipairs(e.spots) do
            local hit = MyLevel() >= sp[2] and MyLevel() <= sp[3]
            GameTooltip:AddDoubleLine(sp[1] .. " sweet spot", Range(sp[2], sp[3]) .. (hit and " (you)" or ""), 0.7, 0.7, 0.7, hit and 0.31 or 1, hit and 0.84 or 1, hit and 0.42 or 1)
        end
        if e.reals then
            if e.none then GameTooltip:AddLine("|cFFFFD100No Reals:|r " .. e.none .. ".", 1, 1, 1, true) end
        elseif e.wish then GameTooltip:AddDoubleLine("On your wish lists", tostring(e.count), 0.7, 0.7, 0.7, 1, 1, 1)
        else
            GameTooltip:AddDoubleLine("Upgrades", tostring(e.count), 0.7, 0.7, 0.7, 1, 1, 1)
            GameTooltip:AddDoubleLine("With the best for every slot", format("+%.1f", e.total), 0.7, 0.7, 0.7, 1, 1, 1)
            local n, all = RL.ByZone(e.name)
            if n then GameTooltip:AddDoubleLine("Undermine Reals left today", n .. " of " .. all, 0.7, 0.7, 0.7, 1, 1, 1) end
        end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
    r:SetScript("OnClick", function(s) if s.entry then picked, offR = s.entry.name, 0; BD.Paint() end end)
    left[i] = r
    return r
end

local function RightRow(i)
    local r = CreateFrame("Button", nil, frame)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", LIST_W + 2, -(HEADER_H + BAR_H + (i - 1) * ROW_H))
    r:SetPoint("RIGHT", frame, "RIGHT", -1, 0)
    r.hl = W.Texture(r, "BACKGROUND", T.cardHover); r.hl:SetAllPoints(); r.hl:Hide()
    r.line = W.Texture(r, "BORDER", T.line)
    r.line:SetPoint("BOTTOMLEFT", 12, 0); r.line:SetPoint("BOTTOMRIGHT", -12, 0); r.line:SetHeight(1)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(26, 26)
    r.icon:SetPoint("LEFT", 12, 0)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.gain = W.Text(r, 13, T.green, "RIGHT")
    r.gain:SetPoint("TOPRIGHT", -12, -4)
    r.pct = W.Text(r, 11, W.GREY, "RIGHT")
    r.pct:SetPoint("BOTTOMRIGHT", -12, 5)
    r.name = W.Text(r, 13, { 1, 1, 1 })
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 10, 1)
    r.name:SetPoint("RIGHT", -74, 0)
    r.name:SetWordWrap(false)
    r.src = W.Text(r, 11, W.GREY)
    r.src:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 10, -1)
    r.src:SetPoint("RIGHT", -64, 0)
    r.src:SetWordWrap(false)
    r:SetScript("OnEnter", function(s)
        s.hl:Show()
        if not s.entry or s.entry.boss then return end
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink("item:" .. s.entry.id)
        for _, t in ipairs(s.entry.tags or {}) do
            GameTooltip:AddDoubleLine((t.spec and "|cFFFFD100Gain:|r " or "|cFFFFD100Wish list:|r ") .. t.name, t.gain and format("%+.1f", t.gain) or t.noSpec and "spec not set up" or "no score", 1, 1, 1, 1, 1, 1)
            if t.noSpec then GameTooltip:AddLine("Add that spec as an off spec in Forever Leveling BiS (its Settings) to see the gain.", 0.7, 0.7, 0.7, true) end
        end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
    r:SetScript("OnClick", function(s)
        local _, link = ItemText(s.entry and s.entry.id or 0)
        if not link then return end
        if IsControlKeyDown() and DressUpItemLink then DressUpItemLink(link)
        elseif IsShiftKeyDown() then
            local put = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
            if put then put(link) end
        end
    end)
    right[i] = r
    return r
end

local function Build()
    local db = DB()
    local f = CreateFrame("Frame", "CysBestDungeonsFrame", UIParent)
    frame = f
    f:SetSize(WIDTH, HEIGHT)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:Hide()
    if db.pos then f:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4]) else f:SetPoint("CENTER", 0, 60) end
    tinsert(UISpecialFrames, "CysBestDungeonsFrame")
    W.Texture(f, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.97 }):SetAllPoints()
    W.Border(f, 1, T.border, "BORDER")

    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", 1, -1); header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(HEADER_H)
    W.Texture(header, "BACKGROUND", T.header):SetAllPoints()
    local hline = W.Texture(header, "BORDER", T.line)
    hline:SetPoint("BOTTOMLEFT"); hline:SetPoint("BOTTOMRIGHT"); hline:SetHeight(1)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() f:StartMoving() end)
    header:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local p, _, rp, x, y = f:GetPoint(1)
        if p then db.pos = { p, rp, x, y } end
    end)
    local crest = header:CreateTexture(nil, "ARTWORK")
    crest:SetTexture("Interface\\AddOns\\CysUI\\Media\\CysLogo")
    crest:SetSize(30, 30)
    crest:SetPoint("LEFT", 10, 0)
    local title = W.Text(header, 15, T.accent)
    title:SetPoint("TOPLEFT", crest, "TOPRIGHT", 10, 1)
    title:SetText("Best Dungeons")
    local sub = W.Text(header, 11, W.GREY)
    sub:SetPoint("BOTTOMLEFT", crest, "BOTTOMRIGHT", 10, -1)
    sub:SetText("Where your upgrades drop")
    local close = CreateFrame("Button", nil, header)
    close:SetSize(22, 22)
    close:SetPoint("RIGHT", -10, 0)
    close.text = W.CloseGlyph(close, { 1, 1, 1 })
    close:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    close:SetScript("OnLeave", function(s) s.text:SetTextColor(1, 1, 1) end)
    close:SetScript("OnClick", function() f:Hide() end)
    f.cysHide, f.cysTrim = { header }, HEADER_H -- inside CysUI Home, which has its own title and close button

    -- which spec, which places, in which order
    local function Specs()
        local api, out = API(), {}
        local ok, lines
        if api and api.GetSpecLines then ok, lines = pcall(api.GetSpecLines) end
        for i, l in ipairs(ok and type(lines) == "table" and lines or {}) do out[i] = { i, l.label or l.spec or "Spec " .. i } end
        if #out == 0 then out[1] = { 1, "My spec" } end
        if api and api.GetWishLists then out[#out + 1] = { "wish", "My wish lists" } end
        out[#out + 1] = { "reals", "Undermine Reals" }
        return out
    end
    f.spec = W.Dropdown(f, 186, Specs, function() local a = API(); return DB().view or a and Line(a) or 1 end,
        function(v)
            offL, offR, picked = 0, 0, nil
            db.view = type(v) == "string" and v or nil
            if not db.view then
                db.line = v
                if not zones then BD.Read() elseif not reading then BD.Score() end
            end
            BD.Paint()
        end)
    f.spec:SetPoint("TOPLEFT", 12, -(HEADER_H + 10))
    f.show = W.Dropdown(f, 150, SHOW, function() return db.show end, function(v) db.show = v; offL, picked = 0, nil; BD.Paint() end)
    f.show:SetPoint("LEFT", f.spec, "RIGHT", 8, 0)
    f.sort = W.Dropdown(f, 140, SORT, function() return db.sort end, function(v) db.sort = v; offL, picked = 0, nil; BD.Paint() end)
    f.sort:SetPoint("LEFT", f.show, "RIGHT", 8, 0)
    f.level = W.Dropdown(f, 166, LEVEL, function() return db.level end, function(v)
        db.level = v; offL, offR, picked = 0, 0, nil
        BD.retries = 0
        if zones and not (reading == "drops") then results = nil; BD.Score() end
        BD.Paint()
    end)
    f.level:SetPoint("LEFT", f.sort, "RIGHT", 8, 0)
    local function Tip(b, lines)
        b:HookScript("OnEnter", function(s)
            if s.open then return end
            GameTooltip:SetOwner(s, "ANCHOR_TOP")
            for _, t in ipairs(lines) do GameTooltip:AddLine("|cFFFFD100" .. t[1] .. ":|r " .. t[2], 1, 1, 1) end
            GameTooltip:Show()
        end)
        b:HookScript("OnLeave", function() GameTooltip:Hide() end)
        b:HookScript("OnClick", function() GameTooltip:Hide() end)
    end
    Tip(f.sort, SORT_TIP)
    Tip(f.level, LEVEL_TIP)

    local top = W.Texture(f, "BORDER", T.line)
    top:SetPoint("TOPLEFT", 1, -(HEADER_H + BAR_H - 1)); top:SetPoint("TOPRIGHT", -1, -(HEADER_H + BAR_H - 1)); top:SetHeight(1)
    local mid = W.Texture(f, "BORDER", T.line)
    mid:SetPoint("TOPLEFT", LIST_W + 1, -(HEADER_H + BAR_H)); mid:SetPoint("BOTTOMLEFT", LIST_W + 1, FOOT_H); mid:SetWidth(1)
    local low = W.Texture(f, "BORDER", T.line)
    low:SetPoint("BOTTOMLEFT", 1, FOOT_H - 1); low:SetPoint("BOTTOMRIGHT", -1, FOOT_H - 1); low:SetHeight(1)
    f.foot = W.Text(f, 11, T.dim)
    f.foot:SetPoint("BOTTOMLEFT", 12, 8)
    f.more = W.Text(f, 11, T.dim, "RIGHT")
    f.more:SetPoint("BOTTOMRIGHT", -12, 8)
    f.empty = W.Text(f, 13, W.GREY, "CENTER")
    f.empty:SetPoint("CENTER", 0, -20)
    f.empty:SetWidth(420)
    f.empty:SetWordWrap(true)
    f.empty:SetSpacing(4)

    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        local x = GetCursorPosition() / (f:GetEffectiveScale() or 1)
        if x < (f:GetLeft() or 0) + LIST_W then offL = offL - delta else offR = offR - delta end
        BD.Paint()
    end)
    f:SetScript("OnShow", function()
        Listen()
        BD.retries = 0
        wish, wishTries, RL.items, RL.tries = nil, 0, nil, 0
        if DB().view then -- nothing to work out first
        elseif not zones then BD.Read() elseif dirty and not reading then BD.Score() end
        f.spec:Refresh()
        BD.Paint()
    end)
    f:SetScript("OnHide", function() GameTooltip:Hide() end)
    -- names of items the game hadn't loaded yet
    f:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    local queued
    f:SetScript("OnEvent", function()
        if queued or not f:IsShown() then return end
        queued = true
        C_Timer.After(0.3, function() queued = nil; BD.Paint() end)
    end)
end

function BD.PaintProgress()
    if not BD.IsOpen() or DB().view then return end
    if reading and not results then
        frame.empty:SetText((reading == "drops" and "Reading what drops where...  " or "Comparing with what you wear...  ")
            .. floor(progress * 100) .. "%")
    end
end

-- For CysUI Home: the dungeon with the most upgrades (name, count), false = nothing beats what you wear,
-- nil = not worked out yet. Prepare() starts the work; BD.onNews is called when there is something new.
function BD.Top()
    if not results then return end
    local name, most = nil, 0
    for _, r in ipairs(results) do
        if not r.raid and (r.count > most or (r.count == most and name and r.name < name)) then name, most = r.name, r.count end
    end
    return name or false, most
end
function BD.Prepare()
    if not API() or reading or InCombatLockdown() then return end
    Listen()
    if not zones then BD.Read() elseif dirty or not results then BD.Score() end
end

function BD.Paint()
    if BD.onNews and not reading then BD.onNews() end
    if not BD.IsOpen() then return end
    local api, wishing, reals = API(), WishMode(), RL.On()
    for _, b in ipairs({ frame.show, frame.sort, frame.level }) do b:SetShown(not (wishing or reals)) end
    local list, key = List()
    offL = max(0, min(offL, #list - ROWS))
    local sel
    for _, r in ipairs(list) do if r.name == picked then sel = r end end
    sel = sel or list[1]
    local best = list[1] and list[1][key] or 1
    for i = 1, ROWS do
        local e = list[i + offL]
        local r = left[i] or (e and LeftRow(i))
        if r then
            r.entry = e
            r:SetShown(e ~= nil)
            if e then
                r.name:SetText(e.name)
                r.spot:SetText(e.note or SpotText(e))
                r.num:SetText(key == "count" and tostring(e.count) or format("+%.1f", e[key]))
                r.bar:SetWidth(max(1, (LIST_W - 24) * (e.bar or best > 0 and e[key] / best or 0)))
                r.sel:SetShown(e == sel); r.tick:SetShown(e == sel)
            end
        end
    end
    local ups = sel and sel.ups or {}
    offR = max(0, min(offR, #ups - ROWS))
    for i = 1, ROWS do
        local e = ups[i + offR]
        local r = right[i] or (e and RightRow(i))
        if r then
            r.entry = e
            r:SetShown(e ~= nil)
            if e then r.icon:SetDesaturated(e.done == true); r.icon:SetAlpha(e.done and 0.5 or 1) end
            if e and e.boss then
                r.icon:SetTexture(RL.Icon())
                r.name:SetPoint("RIGHT", -74, 0)
                r.src:SetPoint("RIGHT", -64, 0)
                r.name:SetText(e.done and "|cFF999999" .. e.boss .. "|r" or e.boss)
                r.src:SetText(e.done and "Looted today" or "Still there today")
                r.gain:SetText((e.done and "|cFF999999" or "|cFFFFFFFF") .. e.n .. (e.n == 1 and " Real|r" or " Reals|r"))
                r.pct:SetText("")
            elseif e then
                local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(e.id)
                r.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                r.name:SetText((ItemText(e.id)))
                r.src:SetText(SourceText(e))
                r.name:SetPoint("RIGHT", e.tags and -124 or -74, 0)
                r.src:SetPoint("RIGHT", e.tags and -124 or -64, 0)
                r.gain:SetText(e.tags and (e.tags[1] and TagText(e.tags[1]) or "") or format("+%.1f", e.gain))
                r.pct:SetText(e.tags and (#e.tags > 2 and "+" .. (#e.tags - 1) .. (e.cost and " more specs" or " more lists") or e.tags[2] and TagText(e.tags[2]) or "") or e.src.pct and format(e.src.pct < 10 and "%.1f%%" or "%.0f%%", e.src.pct) or "")
            end
        end
    end
    frame.empty:SetShown(#list == 0)
    if #list == 0 then
        if not api then
            frame.empty:SetText("This list needs the addon Forever Leveling BiS: it knows what drops where and scores it for your spec.")
        elseif wishing then
            frame.empty:SetText("Your wish lists are empty.\n\nIn Forever Leveling BiS, click the star beside an item. Right-click the star to pick which list it goes on. Name your lists after your specs, like Fury and Prot.")
        elseif reading then BD.PaintProgress()
        elseif results then
            local mine, me = DB().level == "mine", MyLevel()
            frame.empty:SetText(mine and DB().show == "raid" and me < 60 and "Raids start at level 60."
                or mine and me < 12 and "No dungeon is for your level yet. The first ones start around level 13."
                or DB().show == "raid" and "No raid has an upgrade for you." or "Nothing here beats what you wear. Nice.")
        else frame.empty:SetText("") end
    end
    frame.foot:SetText(reals and RL.Foot() or wishing and #list > 0 and "Your wish lists in Forever Leveling BiS. Its stars add and remove items." or #list > 0 and "Drops and scores: Forever Leveling BiS.  Pieces you own are left out." or "")
    frame.more:SetText(#ups > ROWS and ((offR + 1) .. "-" .. (offR + ROWS) .. " of " .. #ups) or "")
end

function BD.Toggle()
    if not frame then Build() end
    frame:SetShown(not frame:IsShown())
end

SLASH_CYSBEST1 = "/cysbest"
SlashCmdList.CYSBEST = function(msg)
    if type(msg) == "string" and msg:lower():find("wish") then
        DB().view = "wish"
        if BD.IsOpen() then frame.spec:Refresh(); BD.Paint() return end
    elseif type(msg) == "string" and msg:lower():find("^%s*re[ae]l") then
        DB().view = "reals"
        offL, offR, picked = 0, 0, nil
        if BD.IsOpen() then frame.spec:Refresh(); BD.Paint() return end
    end
    BD.Toggle()
end
end,
})
