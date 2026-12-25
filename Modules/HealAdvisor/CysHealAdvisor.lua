--------------------------------------------------------------------------------
-- Cys's UI - Heal Advisor (Druid, Paladin, Priest, Shaman)
--
-- An on-demand advisor, not a combat popup. Type /cuirank (or /cui -> Settings -> Class -> General -> Heal Advisor) and a
-- window shows which rank of your heals to use for what. It never plans for a health total (you heal strangers):
-- it compares the ranks you know by heal per mana, with the level penalty on bonus healing counted.
-- The rank numbers and the downrank cut are WoW Forever's, the same ones the ForeverChanges downrank calculator uses.
--
-- Scan: pressing Scan (or opening the window the first time) takes a snapshot of your stats and talents (bonus
-- healing, Intellect, Spirit, mana, and what each healing talent does). The advice keeps using that snapshot, so
-- swapping gear does not change it until you press Scan again. When you learn a spell or level up and the advice
-- would be different, a small popup says so. Bonus healing from a world buff is left out (see WorldBuffHealing).
--
-- Talents: every talent you have points in is read through the game's own tooltip, and the sentence is parsed:
-- "reduces the casting time of your X by N sec" and "increases the healing / effectiveness by N%" change the
-- numbers; mana-cost talents are already inside the costs the game reports; crit, regen and chance-based talents
-- are listed but not counted.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T
local _, myClass = UnitClass("player")

local DEFAULTS = { notify = true, snap = {} }

local function DB()
    CysUIDB = CysUIDB or {}
    CysUIDB.healadvisor = CysUIDB.healadvisor or {}
    local db = CysUIDB.healadvisor
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then
            if type(v) == "table" then db[k] = {} else db[k] = v end
        end
    end
    return db
end

local function CharKey()
    return (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
end

-- WoW Forever rank data, the same numbers the ForeverChanges downrank calculator uses
-- (foreverchanges.pro/downrank-calculator, read 9 Dec 2026). Per rank: spell ID, level learned (lv), level the base
-- stops growing (max), mana, base cast (sec), and its parts. Per part: b = base heal at lv (middle of the range),
-- v = spread (low = b * (1 - v/2), high = b * (1 + v/2)), pl = base gained per level after lv (up to max),
-- c = share of bonus healing per hit or tick, t = ticks, hot = over time, chain/jump = Chain Heal targets.
local DATA = {
    ["Healing Wave"] = {
        { id = 331, lv = 1, max = 5, mana = 25, cast = 1.5, parts = { { b = 39, v = 0.2564, pl = 0.7, c = 0.429 } } },
        { id = 332, lv = 6, max = 11, mana = 45, cast = 2, parts = { { b = 71, v = 0.1972, pl = 1, c = 0.571 } } },
        { id = 547, lv = 12, max = 17, mana = 80, cast = 2.5, parts = { { b = 131, v = 0.1831, pl = 1.5, c = 0.714 } } },
        { id = 913, lv = 18, max = 23, mana = 155, cast = 3, parts = { { b = 256, v = 0.1644, pl = 2.3, c = 0.857 } } },
        { id = 939, lv = 24, max = 29, mana = 200, cast = 3, parts = { { b = 342, v = 0.1569, pl = 2.7, c = 0.857 } } },
        { id = 959, lv = 32, max = 37, mana = 265, cast = 3, parts = { { b = 484, v = 0.1485, pl = 3.3, c = 0.857 } } },
        { id = 8005, lv = 40, max = 45, mana = 340, cast = 3, parts = { { b = 685, v = 0.143, pl = 3.9, c = 0.857 } } },
        { id = 10395, lv = 48, max = 53, mana = 440, cast = 3, parts = { { b = 972, v = 0.1374, pl = 4.7, c = 0.857 } } },
        { id = 10396, lv = 56, max = 61, mana = 560, cast = 3, parts = { { b = 1344, v = 0.1325, pl = 5.5, c = 0.857 } } },
        { id = 25357, lv = 60, max = 65, mana = 620, cast = 3, parts = { { b = 1615, v = 0.1326, pl = 5.5, c = 0.857 } } },
    },
    ["Lesser Healing Wave"] = {
        { id = 8004, lv = 20, max = 25, mana = 105, cast = 1.5, parts = { { b = 153, v = 0.1379, pl = 1.7, c = 0.429 } } },
        { id = 8008, lv = 28, max = 33, mana = 145, cast = 1.5, parts = { { b = 224, v = 0.1288, pl = 2.1, c = 0.429 } } },
        { id = 8010, lv = 36, max = 41, mana = 185, cast = 1.5, parts = { { b = 304, v = 0.1226, pl = 2.5, c = 0.429 } } },
        { id = 10466, lv = 44, max = 49, mana = 235, cast = 1.5, parts = { { b = 426, v = 0.1152, pl = 3, c = 0.429 } } },
        { id = 10467, lv = 52, max = 57, mana = 305, cast = 1.5, parts = { { b = 608, v = 0.1108, pl = 3.6, c = 0.429 } } },
        { id = 10468, lv = 60, max = 65, mana = 380, cast = 1.5, parts = { { b = 820, v = 0.1091, pl = 4.2, c = 0.429 } } },
    },
    ["Chain Heal"] = {
        { id = 1064, lv = 40, max = 45, mana = 260, cast = 2.5, parts = { { b = 251, v = 0.1395, pl = 2.5, c = 0.714, chain = 3, jump = 0.5 } } },
        { id = 10622, lv = 46, max = 51, mana = 315, cast = 2.5, parts = { { b = 335, v = 0.1379, pl = 2.8, c = 0.714, chain = 3, jump = 0.5 } } },
        { id = 10623, lv = 54, max = 59, mana = 405, cast = 2.5, parts = { { b = 490, v = 0.1322, pl = 3.3, c = 0.714, chain = 3, jump = 0.5 } } },
    },
    ["Riptide"] = {
        { id = 408521, lv = 40, max = 48, mana = 150, cast = 0, parts = { { b = 89, c = 0.1, t = 5, hot = true } } },
        { id = 1239242, lv = 50, max = 58, mana = 180, cast = 0, parts = { { b = 115, c = 0.1, t = 5, hot = true } } },
        { id = 1239243, lv = 60, max = 68, mana = 230, cast = 0, parts = { { b = 161, pl = 3.7, c = 0.1, t = 5, hot = true } } },
    },
    ["Lesser Heal"] = {
        { id = 2050, lv = 1, max = 3, mana = 30, cast = 1.5, parts = { { b = 51, v = 0.1961, pl = 0.3, c = 0.429 } } },
        { id = 2052, lv = 4, max = 9, mana = 45, cast = 2, parts = { { b = 94, v = 0.1795, pl = 0.7, c = 0.571 } } },
        { id = 2053, lv = 10, max = 15, mana = 75, cast = 2.5, parts = { { b = 163, v = 0.1507, pl = 1.2, c = 0.714 } } },
    },
    ["Heal"] = {
        { id = 2054, lv = 16, max = 21, mana = 155, cast = 3, parts = { { b = 270, v = 0.1447, pl = 2, c = 0.857 } } },
        { id = 2055, lv = 22, max = 27, mana = 205, cast = 3, parts = { { b = 375, v = 0.1348, pl = 2.9, c = 0.857 } } },
        { id = 6063, lv = 28, max = 33, mana = 255, cast = 3, parts = { { b = 523, v = 0.1258, pl = 4, c = 0.857 } } },
        { id = 6064, lv = 34, max = 39, mana = 305, cast = 3, parts = { { b = 651, v = 0.1214, pl = 4.5, c = 0.857 } } },
    },
    ["Flash Heal"] = {
        { id = 2061, lv = 20, max = 25, mana = 125, cast = 1.5, parts = { { b = 194, v = 0.2047, pl = 1.9, c = 0.429 } } },
        { id = 9472, lv = 26, max = 31, mana = 155, cast = 1.5, parts = { { b = 249, v = 0.1958, pl = 2.2, c = 0.429 } } },
        { id = 9473, lv = 32, max = 37, mana = 185, cast = 1.5, parts = { { b = 312, v = 0.1833, pl = 2.5, c = 0.429 } } },
        { id = 9474, lv = 38, max = 43, mana = 215, cast = 1.5, parts = { { b = 383, v = 0.1777, pl = 2.8, c = 0.429 } } },
        { id = 10915, lv = 44, max = 49, mana = 265, cast = 1.5, parts = { { b = 507, v = 0.1728, pl = 3.3, c = 0.429 } } },
        { id = 10916, lv = 50, max = 55, mana = 315, cast = 1.5, parts = { { b = 644, v = 0.1705, pl = 3.7, c = 0.429 } } },
        { id = 10917, lv = 56, max = 61, mana = 380, cast = 1.5, parts = { { b = 825, v = 0.165, pl = 4.2, c = 0.429 } } },
    },
    ["Prayer of Healing"] = {
        { id = 596, lv = 30, max = 39, mana = 410, cast = 3, parts = { { b = 178, v = 0.0643, pl = 0.8, c = 0.286 } } },
        { id = 996, lv = 40, max = 49, mana = 560, cast = 3, parts = { { b = 265, v = 0.0611, pl = 1, c = 0.286 } } },
        { id = 10960, lv = 50, max = 59, mana = 770, cast = 3, parts = { { b = 401, v = 0.0562, pl = 1.3, c = 0.286 } } },
        { id = 10961, lv = 60, max = 69, mana = 1030, cast = 3, parts = { { b = 583, v = 0.0539, pl = 1.5, c = 0.286 } } },
        { id = 25316, lv = 60, max = 69, mana = 1070, cast = 3, parts = { { b = 649, v = 0.0542, pl = 1.6, c = 0.286 } } },
    },
    ["Greater Heal"] = {
        { id = 2060, lv = 40, max = 45, mana = 370, cast = 3, parts = { { b = 844, v = 0.1192, pl = 5.1, c = 0.857 } } },
        { id = 10963, lv = 46, max = 51, mana = 455, cast = 3, parts = { { b = 1099, v = 0.1148, pl = 5.8, c = 0.857 } } },
        { id = 10964, lv = 52, max = 57, mana = 545, cast = 3, parts = { { b = 1403, v = 0.1129, pl = 6.6, c = 0.857 } } },
        { id = 10965, lv = 58, max = 63, mana = 655, cast = 3, parts = { { b = 1782, v = 0.1094, pl = 7.5, c = 0.857 } } },
        { id = 25314, lv = 60, max = 65, mana = 710, cast = 3, parts = { { b = 1960, v = 0.1096, pl = 8.1, c = 0.857 } } },
    },
    ["Healing Touch"] = {
        { id = 5185, lv = 1, max = 5, mana = 25, cast = 1.5, parts = { { b = 44, v = 0.3182, pl = 0.8, c = 0.429 } } },
        { id = 5186, lv = 8, max = 13, mana = 55, cast = 2, parts = { { b = 100, v = 0.24, pl = 1.3, c = 0.571 } } },
        { id = 5187, lv = 14, max = 19, mana = 110, cast = 2.5, parts = { { b = 201, v = 0.2192, pl = 1.9, c = 0.714 } } },
        { id = 5188, lv = 20, max = 25, mana = 190, cast = 3, parts = { { b = 362, v = 0.203, pl = 2.7, c = 0.857 } } },
        { id = 5189, lv = 26, max = 31, mana = 280, cast = 3.5, parts = { { b = 546, v = 0.1927, pl = 3.5, c = 1 } } },
        { id = 6778, lv = 32, max = 37, mana = 350, cast = 3.5, parts = { { b = 707, v = 0.1858, pl = 4, c = 1 } } },
        { id = 8903, lv = 38, max = 43, mana = 425, cast = 3.5, parts = { { b = 898, v = 0.179, pl = 4.5, c = 1 } } },
        { id = 9758, lv = 44, max = 49, mana = 520, cast = 3.5, parts = { { b = 1173, v = 0.1736, pl = 5.2, c = 1 } } },
        { id = 9888, lv = 50, max = 55, mana = 630, cast = 3.5, parts = { { b = 1516, v = 0.1691, pl = 5.9, c = 1 } } },
        { id = 9889, lv = 56, max = 61, mana = 755, cast = 3.5, parts = { { b = 1920, v = 0.165, pl = 6.6, c = 1 } } },
        { id = 25297, lv = 60, max = 65, mana = 840, cast = 3.5, parts = { { b = 2332, v = 0.1659, pl = 7.3, c = 1 } } },
    },
    ["Regrowth"] = {
        { id = 8936, lv = 12, max = 17, mana = 70, cast = 2, parts = { { b = 87, v = 0.1538, pl = 1.8, c = 0.286 }, { b = 13, c = 0.071, t = 7, hot = true } } },
        { id = 8938, lv = 18, max = 23, mana = 125, cast = 2, parts = { { b = 164, v = 0.1364, pl = 2.5, c = 0.286 }, { b = 22, c = 0.071, t = 7, hot = true } } },
        { id = 8939, lv = 24, max = 29, mana = 170, cast = 2, parts = { { b = 235, v = 0.1323, pl = 3.1, c = 0.286 }, { b = 32, c = 0.071, t = 7, hot = true } } },
        { id = 8940, lv = 30, max = 35, mana = 210, cast = 2, parts = { { b = 311, v = 0.1239, pl = 3.6, c = 0.286 }, { b = 42, c = 0.071, t = 7, hot = true } } },
        { id = 8941, lv = 36, max = 41, mana = 250, cast = 2, parts = { { b = 394, v = 0.1206, pl = 4.1, c = 0.286 }, { b = 52, c = 0.071, t = 7, hot = true } } },
        { id = 9750, lv = 42, max = 47, mana = 305, cast = 2, parts = { { b = 504, v = 0.1179, pl = 4.7, c = 0.286 }, { b = 68, c = 0.071, t = 7, hot = true } } },
        { id = 9856, lv = 48, max = 53, mana = 370, cast = 2, parts = { { b = 645, v = 0.1139, pl = 5.3, c = 0.286 }, { b = 88, c = 0.071, t = 7, hot = true } } },
        { id = 9857, lv = 54, max = 59, mana = 445, cast = 2, parts = { { b = 817, v = 0.112, pl = 6, c = 0.286 }, { b = 113, c = 0.071, t = 7, hot = true } } },
        { id = 9858, lv = 60, max = 65, mana = 525, cast = 2, parts = { { b = 1021, v = 0.1093, pl = 6.8, c = 0.286 }, { b = 142, c = 0.071, t = 7, hot = true } } },
    },
    ["Rejuvenation"] = {
        { id = 774, lv = 4, max = 9, mana = 25, cast = 0, parts = { { b = 8, c = 0.2, t = 4, hot = true } } },
        { id = 1058, lv = 10, max = 15, mana = 40, cast = 0, parts = { { b = 12, c = 0.2, t = 4, hot = true } } },
        { id = 1430, lv = 16, max = 21, mana = 75, cast = 0, parts = { { b = 23, c = 0.2, t = 4, hot = true } } },
        { id = 2090, lv = 22, max = 27, mana = 105, cast = 0, parts = { { b = 32, c = 0.2, t = 4, hot = true } } },
        { id = 2091, lv = 28, max = 33, mana = 135, cast = 0, parts = { { b = 42, c = 0.2, t = 4, hot = true } } },
        { id = 3627, lv = 34, max = 39, mana = 160, cast = 0, parts = { { b = 51, c = 0.2, t = 4, hot = true } } },
        { id = 8910, lv = 40, max = 45, mana = 195, cast = 0, parts = { { b = 71, c = 0.2, t = 4, hot = true } } },
        { id = 9839, lv = 46, max = 51, mana = 235, cast = 0, parts = { { b = 94, c = 0.2, t = 4, hot = true } } },
        { id = 9840, lv = 52, max = 57, mana = 280, cast = 0, parts = { { b = 124, c = 0.2, t = 4, hot = true } } },
        { id = 9841, lv = 58, max = 63, mana = 335, cast = 0, parts = { { b = 161, c = 0.2, t = 4, hot = true } } },
        { id = 25299, lv = 60, max = 65, mana = 360, cast = 0, parts = { { b = 194, c = 0.2, t = 4, hot = true } } },
    },
    ["Renew"] = {
        { id = 139, lv = 8, max = 13, mana = 30, cast = 0, parts = { { b = 9, c = 0.2, t = 5, hot = true } } },
        { id = 6074, lv = 14, max = 19, mana = 65, cast = 0, parts = { { b = 15, c = 0.2, t = 5, hot = true } } },
        { id = 6075, lv = 20, max = 25, mana = 105, cast = 0, parts = { { b = 25, c = 0.2, t = 5, hot = true } } },
        { id = 6076, lv = 26, max = 31, mana = 140, cast = 0, parts = { { b = 32, c = 0.2, t = 5, hot = true } } },
        { id = 6077, lv = 32, max = 37, mana = 170, cast = 0, parts = { { b = 41, c = 0.2, t = 5, hot = true } } },
        { id = 6078, lv = 38, max = 43, mana = 205, cast = 0, parts = { { b = 54, c = 0.2, t = 5, hot = true } } },
        { id = 10927, lv = 44, max = 49, mana = 250, cast = 0, parts = { { b = 74, c = 0.2, t = 5, hot = true } } },
        { id = 10928, lv = 50, max = 55, mana = 305, cast = 0, parts = { { b = 102, c = 0.2, t = 5, hot = true } } },
        { id = 10929, lv = 56, max = 61, mana = 365, cast = 0, parts = { { b = 134, c = 0.2, t = 5, hot = true } } },
        { id = 25315, lv = 60, max = 65, mana = 410, cast = 0, parts = { { b = 166, c = 0.2, t = 5, hot = true } } },
    },
    ["Holy Light"] = {
        { id = 635, lv = 1, max = 5, mana = 35, cast = 2.5, parts = { { b = 43, v = 0.186, pl = 0.8, c = 0.714 } } },
        { id = 639, lv = 6, max = 11, mana = 60, cast = 2.5, parts = { { b = 83, v = 0.1687, pl = 1.1, c = 0.714 } } },
        { id = 647, lv = 14, max = 19, mana = 110, cast = 2.5, parts = { { b = 155, v = 0.1618, pl = 1.7, c = 0.714 } } },
        { id = 1026, lv = 22, max = 27, mana = 190, cast = 2.5, parts = { { b = 287, v = 0.1381, pl = 2.4, c = 0.714 } } },
        { id = 1042, lv = 30, max = 35, mana = 275, cast = 2.5, parts = { { b = 452, v = 0.1188, pl = 3.1, c = 0.714 } } },
        { id = 3472, lv = 38, max = 43, mana = 365, cast = 2.5, parts = { { b = 646, v = 0.111, pl = 3.8, c = 0.714 } } },
        { id = 10328, lv = 46, max = 51, mana = 465, cast = 2.5, parts = { { b = 899, v = 0.1081, pl = 4.6, c = 0.714 } } },
        { id = 10329, lv = 54, max = 59, mana = 580, cast = 2.5, parts = { { b = 1217, v = 0.1078, pl = 5.2, c = 0.714 } } },
        { id = 25292, lv = 60, max = 65, mana = 660, cast = 2.5, parts = { { b = 1580, v = 0.1071, pl = 5.8, c = 0.714 } } },
    },
    ["Flash of Light"] = {
        { id = 19750, lv = 20, max = 25, mana = 35, cast = 1.5, parts = { { b = 46, v = 0.1493, pl = 1, c = 0.429 } } },
        { id = 19939, lv = 26, max = 31, mana = 50, cast = 1.5, parts = { { b = 66, v = 0.1359, pl = 1.3, c = 0.429 } } },
        { id = 19940, lv = 34, max = 39, mana = 70, cast = 1.5, parts = { { b = 101, v = 0.1169, pl = 1.6, c = 0.429 } } },
        { id = 19941, lv = 42, max = 47, mana = 90, cast = 1.5, parts = { { b = 151, v = 0.1148, pl = 1.9, c = 0.429 } } },
        { id = 19942, lv = 50, max = 55, mana = 115, cast = 1.5, parts = { { b = 223, v = 0.1131, pl = 2.2, c = 0.429 } } },
        { id = 19943, lv = 58, max = 63, mana = 140, cast = 1.5, parts = { { b = 303, v = 0.1102, pl = 2.6, c = 0.429 } } },
    },
}

-- WoW Forever's downrank cut (same as the calculator): a rank keeps its full share of bonus healing for 17 levels
-- after you learn it, then loses 5% a level, down to 10% (35 levels after). No extra cut for ranks under level 20.
local CUT = { grace = 17, step = 0.05, floor = 0.10 }
local function Share(learned, level)
    if not learned or learned <= 0 then return 1 end
    return math.max(CUT.floor, math.min(1, 1 - (level - CUT.grace - learned) * CUT.step))
end

-- One rank at your level: direct heal, over-time heal (all ticks), bonus share, the extra Chain Heal targets.
-- Same math as the calculator: base grows by pl a level from lv up to max (whole points), bonus = c x ticks x share.
local function RankNumbers(d, level, bonus, share)
    local at = (d.max and d.max > 0 and level > d.max) and d.max or math.max(level, d.lv)
    local out = { direct = 0, hot = 0, low = 0, high = 0, coef = 0 }
    for _, p in ipairs(d.parts) do
        local n = p.t or 1
        local base = (p.b or 0) + math.floor((at - d.lv) * (p.pl or 0))
        local add = (p.c or 0) * n * share * bonus
        if p.hot then
            out.hot = out.hot + base * n + add
        else
            out.direct = out.direct + base + add
            out.low = out.low + base * (1 - (p.v or 0) / 2) + add
            out.high = out.high + base * (1 + (p.v or 0) / 2) + add
            if p.chain then out.chain, out.jump = p.chain, p.jump end
        end
        out.coef = out.coef + (p.c or 0) * n
    end
    return out
end

-- Base cast time and the level each rank is learned: from DATA, plus the Forever heals it does not cover
-- (listed under "Cooldowns and extras", never picked for a row; their numbers come from the spell text).
local SPELLS = {
    ["Holy Shock"]   = { cast = 0, levels = { 30, 40, 48, 56 } },
    ["Penance"]      = { cast = 2, levels = {} },
    ["Binding Heal"] = { cast = 1.5, levels = {} },
}
-- Spell ID of each rank, used to find ranks the spellbook hides. Each ID is only trusted when the game gives the
-- same spell name for it.
local RANK_IDS, DATA_BY_ID = {}, {}
for name, ranks in pairs(DATA) do
    local sp = { cast = {}, levels = {} }
    RANK_IDS[name] = {}
    for i, d in ipairs(ranks) do
        sp.cast[i], sp.levels[i], RANK_IDS[name][i] = d.cast, d.lv, d.id
        DATA_BY_ID[d.id] = d
        if d.parts[1] and d.parts[1].chain then sp.chain = true end
    end
    if name == "Prayer of Healing" then sp.chain = true end
    SPELLS[name] = sp
end

-- main = the heals compared for everyday use; fast = the quick expensive heal; group = the group heal
local FAMILY = {
    -- main = the slow, efficient single-target ladder (one ladder even when it holds several spells)
    -- fast = the fast-cast single-target heal
    -- group = group heals (own row); exclude = never used for the four single-target rows
    -- rows = which family a row reads from (default: heavy, general, small = main; emergency = fast)
    -- hot = instant heals over time: their own rows and section, never compared with the direct heals
    -- extra = Forever heals shown with their numbers but never picked for a row (cooldowns, two-target heals)
    SHAMAN  = { main = { "Healing Wave" }, fast = { "Lesser Healing Wave" }, group = { "Chain Heal" }, extra = { "Riptide" },
                exclude = { "Chain Heal", "Healing Stream Totem" } },
    PRIEST  = { main = { "Lesser Heal", "Heal", "Greater Heal" }, fast = { "Flash Heal" }, group = { "Prayer of Healing" },
                extra = { "Penance", "Binding Heal" }, hot = { "Renew" },
                exclude = { "Renew", "Power Word: Shield", "Prayer of Healing", "Holy Nova" } },
    DRUID   = { main = { "Healing Touch" }, fast = { "Regrowth" }, group = {}, hot = { "Rejuvenation" },
                exclude = { "Rejuvenation", "Tranquility", "Swiftmend" } }, -- Regrowth counts for its direct heal only
    PALADIN = { main = { "Holy Light" }, fast = { "Flash of Light" }, group = {}, extra = { "Holy Shock" },
                rows = { small = "fast", general = "fast", heavy = "main", emergency = "fast" }, -- to confirm with guild paladins
                exclude = { "Lay on Hands", "Holy Shock" } },
}
local MYFAM = FAMILY[myClass]
-- the spell lists of a class config (not its settings): main, fast, group, extra, hot
local function FamLists(f)
    return { f.main or {}, f.fast or {}, f.group or {}, f.extra or {}, f.hot or {} }
end
local PV -- preview class token while the made-up sample is showing (nil = your real character)

--------------------------------------------------------------------------------
-- Reading the character
--------------------------------------------------------------------------------
local function BookRanks()
    -- [spell name][rank] = spell ID, from the spellbook
    local out = {}
    if not MYFAM then return out end
    local want = {}
    for _, group in ipairs(FamLists(MYFAM)) do for _, n in ipairs(group) do want[n] = true end end
    local getName = GetSpellBookItemName
    local bank = "spell"
    if not getName and C_SpellBook and C_SpellBook.GetSpellBookItemName then
        getName = C_SpellBook.GetSpellBookItemName
        bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or "spell"
    end
    if not getName then return out end
    for i = 1, 1500 do
        local ok, name, sub, id = pcall(getName, i, bank)
        if not ok or not name then break end
        if want[name] then
            if not id and GetSpellBookItemInfo then
                local ok2, _, id2 = pcall(GetSpellBookItemInfo, i, bank)
                if ok2 then id = id2 end
            end
            local rank = tonumber((sub or ""):match("(%d+)")) or 1
            out[name] = out[name] or {}
            if id then out[name][rank] = id end
        end
    end
    -- With the spellbook's "Show all spell ranks" box unticked, only the top rank is listed there.
    -- Ask the game about every rank's spell ID directly so the lower ranks are always found.
    for name in pairs(want) do
        for rank, rid in ipairs(RANK_IDS[name] or {}) do
            local idName = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(rid)) or (GetSpellInfo and GetSpellInfo(rid))
            local known = (idName == nil or idName == name)
                and ((IsSpellKnown and IsSpellKnown(rid)) or (IsPlayerSpell and IsPlayerSpell(rid)))
            if known then
                out[name] = out[name] or {}
                out[name][rank] = out[name][rank] or rid
            end
        end
    end
    return out
end

local scanTip
local function TalentText(tab, index)
    -- the talent's tooltip sentence for the rank you have (not the "Next rank" part)
    if not scanTip then
        scanTip = CreateFrame("GameTooltip", "CysHealAdvisorTip", nil, "GameTooltipTemplate")
    end
    scanTip:SetOwner(UIParent, "ANCHOR_NONE")
    scanTip:ClearLines()
    local ok = pcall(scanTip.SetTalent, scanTip, tab, index)
    if not ok then return "" end
    local parts = {}
    for i = 2, scanTip:NumLines() do
        local fs = _G["CysHealAdvisorTipTextLeft" .. i]
        local text = fs and fs:GetText()
        if text then
            local low = text:lower()
            if low:find("next rank") then break end
            if not low:find("^rank %d") and not low:find("^requires") and not low:find("^click") then
                parts[#parts + 1] = text
            end
        end
    end
    return table.concat(parts, " ")
end

-- Works out what a talent does from its own sentence. kind: cast, heal, cost (already in the game's mana costs),
-- or other (listed, not counted).
-- whole-word match, so "Heal" is not found inside "Healing Wave"
local function Mentions(text, name)
    local padded = " " .. text .. " "
    local from = 1
    while true do
        local a, b = padded:find(name, from, true)
        if not a then return false end
        if not padded:sub(a - 1, a - 1):match("%a") and not padded:sub(b + 1, b + 1):match("%a") then return true end
        from = a + 1
    end
end

local function Classify(text)
    local lower = text:lower()
    local scope = {}
    local names = {}
    for name in pairs(SPELLS) do names[#names + 1] = name end
    table.sort(names, function(x, y) return #x > #y end)
    local work = text
    for _, name in ipairs(names) do
        if Mentions(work, name) then
            scope[name] = true
            local esc = name:gsub("%p", "%%%0")
            work = work:gsub(esc, "#")
        end
    end
    local all = next(scope) == nil
    if lower:find("casting time") and lower:find("reduc") then
        local sec = tonumber(lower:match("by ([%d%.]+) sec"))
        if sec then return "cast", sec, scope, all end
    end
    if lower:find("critical") or lower:find("chance") or lower:find("regenerat") or lower:find("pushback") or lower:find("interrupt") then
        return "other", nil, scope, all
    end
    if lower:find("mana cost") then
        local pct = tonumber(lower:match("by ([%d%.]+)%%"))
        if pct then return "cost", pct, scope, all end
    end
    -- "increases the effect of your Rejuvenation spell by 15%": only when it names one of our heals
    if lower:find("increases") and (lower:find("heal") or lower:find("effectiveness") or (not all and lower:find("effect"))) then
        local pct = tonumber(lower:match("by ([%d%.]+)%%"))
        if pct then return "heal", pct, scope, all end
    end
    return "other", nil, scope, all
end

-- talents that look like they change the numbers but do not (Illumination refunds mana on a crit)
local IGNORE = { ["Illumination"] = true }

-- Backup for when a talent's tooltip comes back empty (it can before the talent window has ever been
-- opened): the healing talents of every class by name. per = value for each point;
-- scope = the spells it changes (nil = all heals).
local KNOWN = {
    -- Shaman
    ["Improved Healing Wave"]  = { kind = "cast", per = 0.1, scope = { "Healing Wave" } },
    ["Tidal Focus"]            = { kind = "cost", per = 1 },
    ["Purification"]           = { kind = "heal", per = 2 },
    ["Healing Way"]            = { kind = "other", text = "Healing Wave can leave a buff that makes the next Healing Waves on that target heal more." },
    ["Ancestral Healing"]      = { kind = "other", text = "A critical heal raises the target's armor for 15 sec." },
    ["Healing Focus"]          = { kind = "other", text = "Less pushback when you are hit while casting a heal." },
    ["Nature's Swiftness"]     = { kind = "other", text = "Your next Nature spell is instant." },
    -- Priest
    ["Spiritual Healing"]      = { kind = "heal", per = 2 },
    ["Improved Healing"]       = { kind = "cost", per = 5, scope = { "Lesser Heal", "Heal", "Greater Heal" } },
    ["Divine Fury"]            = { kind = "cast", per = 0.1, scope = { "Heal", "Greater Heal" } },
    ["Improved Renew"]         = { kind = "heal", per = 5, scope = { "Renew" } },
    ["Holy Specialization"]    = { kind = "other", text = "More critical heals." },
    -- Druid
    ["Improved Healing Touch"] = { kind = "cast", per = 0.1, scope = { "Healing Touch" } },
    ["Gift of Nature"]         = { kind = "heal", per = 2 },
    ["Tranquil Spirit"]        = { kind = "cost", per = 2, scope = { "Healing Touch" } },
    ["Moonglow"]               = { kind = "cost", per = 3 },
    ["Improved Regrowth"]      = { kind = "other", text = "More critical Regrowths." },
    ["Improved Rejuvenation"]  = { kind = "heal", per = 5, scope = { "Rejuvenation" } },
    -- Paladin
    ["Healing Light"]          = { kind = "heal", per = 4, scope = { "Holy Light", "Flash of Light" } },
}
local function KnownText(k, rank)
    if k.text then return k.text end
    local v = k.per * rank
    local what = k.scope and table.concat(k.scope, " and ") or "your healing spells"
    if k.kind == "cast" then return string.format("Reduces the casting time of %s by %.1f sec.", what, v) end
    if k.kind == "cost" then return string.format("Reduces the mana cost of %s by %d%%.", what, v) end
    return string.format("Increases the healing done by %s by %d%%.", what, v)
end

-- one talent with points: work out what it does and keep it if it touches healing
local function AddTalent(t, name, rank, maxRank, text)
    local kind, value, scope, all = Classify(text)
    local known = KNOWN[name]
    -- empty tooltip, or a sentence the reader couldn't place: use the known effect instead
    if known and (text == "" or (kind == "other" and known.kind ~= "other")) then
        if text == "" then text = KnownText(known, rank) end
        kind = known.kind
        value = known.per and known.per * rank or nil
        scope = {}
        for _, n in ipairs(known.scope or {}) do scope[n] = true end
        all = known.scope == nil
    end
    if IGNORE[name] then kind, value = "other", nil end
    local lower = text:lower()
    local healing = lower:find("heal") or lower:find("mana cost") or lower:find("casting time")
    if healing or known or name == "Nature's Swiftness" then
        t.list[#t.list + 1] = { name = name, rank = rank, max = maxRank, text = text, kind = kind, value = value, scope = scope, all = all }
    end
end

-- WoW Forever: talents are the game's trait tree (one tree, three groups = the three specs)
local function TraitText(entryID, rank, spellID)
    if C_TooltipInfo and C_TooltipInfo.GetTraitEntry then
        local ok, data = pcall(C_TooltipInfo.GetTraitEntry, entryID, rank)
        if ok and data and data.lines then
            local parts = {}
            for i = 2, #data.lines do
                local text = data.lines[i].leftText
                if text and text ~= "" then
                    local low = text:lower()
                    if low:find("next rank") then break end
                    if not low:find("^rank %d") and not low:find("^requires") and not low:find("^click")
                        and not low:find("^%d+ points? in") then
                        parts[#parts + 1] = text
                    end
                end
            end
            if #parts > 0 then return table.concat(parts, " ") end
        end
    end
    local getDesc = C_Spell and C_Spell.GetSpellDescription or GetSpellDescription
    if spellID and getDesc then
        local ok, d = pcall(getDesc, spellID)
        if ok and type(d) == "string" then return (d:gsub("[\r\n]+", " ")) end
    end
    return ""
end

local function ReadTraits(t)
    local configID = C_ClassTalents.GetActiveConfigID()
    local ci = configID and C_Traits.GetConfigInfo(configID)
    local treeID = ci and ci.treeIDs and ci.treeIDs[1]
    if not treeID then return false end
    local groupIndex = {}
    local okG, groups = pcall(C_Traits.GetGroupDisplayInfoByTreeID, treeID)
    if okG and groups then
        table.sort(groups, function(x, y) return (x.orderIndex or 0) < (y.orderIndex or 0) end)
        for i, d in ipairs(groups) do groupIndex[d.groupID] = i; t.points[i] = 0 end
    end
    for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
        local info = C_Traits.GetNodeInfo(configID, nodeID)
        local rank = info and (info.activeRank or info.currentRank or info.ranksPurchased) or 0
        if rank > 0 then
            local entryID = (info.activeEntry and info.activeEntry.entryID) or (info.entryIDs and info.entryIDs[1])
            local e = entryID and C_Traits.GetEntryInfo(configID, entryID)
            local def = e and e.definitionID and C_Traits.GetDefinitionInfo(e.definitionID)
            local spellID = def and (def.spellID or def.overriddenSpellID)
            local name = (def and def.overrideName) or (spellID and C_Spell.GetSpellName(spellID))
            if name then
                for _, gid in ipairs(info.groupIDs or {}) do
                    local i = groupIndex[gid]
                    if i then t.points[i] = t.points[i] + rank; break end
                end
                AddTalent(t, name, rank, info.maxRanks, TraitText(entryID, rank, spellID))
            end
        end
    end
    return true
end

local function ReadTalents()
    local t = { list = {}, points = {} }
    if C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits and C_Traits.GetTreeNodes then
        local ok, done = pcall(ReadTraits, t)
        if ok and done then return t end
        t = { list = {}, points = {} }
    end
    -- older talent API (kept as a backup)
    if not (GetNumTalentTabs and GetTalentInfo) then return t end
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded)
    local load = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
    if loaded and load and not loaded("Blizzard_TalentUI") and not InCombatLockdown() then pcall(load, "Blizzard_TalentUI") end
    local okTabs, tabs = pcall(GetNumTalentTabs)
    if not okTabs or not tabs then return t end
    for tab = 1, tabs do
        t.points[tab] = 0
        local okN, n = pcall(GetNumTalents, tab)
        for i = 1, (okN and n or 0) do
            local ok, name, _, _, _, rank, maxRank = pcall(GetTalentInfo, tab, i)
            if ok and name and rank and rank > 0 then
                t.points[tab] = t.points[tab] + rank
                AddTalent(t, name, rank, maxRank, TalentText(tab, i))
            end
        end
    end
    return t
end

local function ParseHeal(id)
    local getDesc = GetSpellDescription or (C_Spell and C_Spell.GetSpellDescription)
    if not (getDesc and id) then return nil end
    local ok, desc = pcall(getDesc, id)
    if not ok or type(desc) ~= "string" then return nil end
    desc = desc:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub(",", "")
    -- the first "X to Y" range that reads as healing (Holy Shock and Penance list their damage first);
    -- otherwise the first range at all
    local first
    local from = 1
    while true do
        local a, b, lo, hi = desc:find("(%d+) to (%d+)", from)
        if not a then break end
        local mid = (tonumber(lo) + tonumber(hi)) / 2
        first = first or mid
        local before = desc:sub(math.max(1, a - 30), a - 1):lower()
        local after = desc:sub(b + 1, b + 14):lower()
        if (after:find("heal") or before:find("heal")) and not after:find("damage") then return mid end
        from = b + 1
    end
    if first then return first end
    local one = desc:match("(%d+)")
    return one and tonumber(one) or nil
end

-- the cast time the game reports right now (talents included); nil when it gives none
local function GameCast(id)
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, i = pcall(C_Spell.GetSpellInfo, id)
        if ok and i and i.castTime and i.castTime > 0 then return i.castTime / 1000 end
    end
    return nil
end

local function ManaCost(id)
    local getCost = (C_Spell and C_Spell.GetSpellPowerCost) or GetSpellPowerCost
    if not getCost then return nil end
    local ok, costs = pcall(getCost, id)
    if ok and type(costs) == "table" then
        for _, c in ipairs(costs) do
            if c.type == 0 or c.name == "MANA" then return c.cost end
        end
        if costs[1] then return costs[1].cost end
    end
    return nil
end

-- The scan: what is frozen until you press Scan again.
local function BonusHealing()
    if GetSpellBonusHealing then
        local ok, v = pcall(GetSpellBonusHealing)
        if ok and type(v) == "number" then return v end
    end
    -- no separate healing stat: use the best spell power the game reports
    local best = 0
    if GetSpellBonusDamage then
        for school = 2, 7 do
            local ok, v = pcall(GetSpellBonusDamage, school)
            if ok and type(v) == "number" and v > best then best = v end
        end
    end
    return best
end

-- World buffs (Rallying Cry of the Dragonslayer, Fengus' Ferocity): their healing comes and goes, so the scan leaves it
-- out and the ranks stay the ones for your gear. On Forever they all say "No effect while in a raid instance", so any
-- buff with that line is read from its own text; WORLD_BUFFS is for when the game has no (English) text for them.
local WORLD_BUFFS = { [22888] = 80, [22817] = 230 }
local function HealingInText(desc)
    desc = desc:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub(",", "")
    local gap, n, pct = desc:match("healing([^%d%.]*)(%d+)(%%?)") -- "spell damage and healing by up to 80"
    if n and #gap <= 40 and gap:find("by") then return pct == "" and tonumber(n) or 0 end
    n = desc:match("(%d+) spell damage and healing") or desc:match("(%d+) healing")
    return tonumber(n) or 0
end

local buffHeal, buffNames = 0, nil -- from the last look outside a fight
local function WorldBuffHealing()
    local C = CysUICompat
    local inRaid = IsInInstance and select(2, IsInInstance()) == "raid"
    if inRaid then return 0 end -- no effect in there
    if not (C and C.AuraData) or (InCombatLockdown and InCombatLockdown()) or (C.AurasLocked and C.AurasLocked()) then
        return buffHeal, buffNames -- buffs can't be read in a fight
    end
    local getDesc = GetSpellDescription or (C_Spell and C_Spell.GetSpellDescription)
    local sum, names = 0, {}
    for i = 1, 60 do
        local a = C.AuraData("player", i, "HELPFUL")
        if not a then break end
        local id = a.spellId
        if id then
            local ok, desc
            if getDesc then ok, desc = pcall(getDesc, id) end
            if not ok or type(desc) ~= "string" then desc = "" end
            local n = 0
            if WORLD_BUFFS[id] or desc:lower():find("no effect while in a raid", 1, true) then n = HealingInText(desc) end
            if n == 0 then n = WORLD_BUFFS[id] or 0 end
            if n > 0 then
                sum = sum + n
                names[#names + 1] = a.name .. " (+" .. n .. ")"
            end
        end
    end
    buffHeal, buffNames = sum, #names > 0 and table.concat(names, ", ") or nil
    return buffHeal, buffNames
end

-- Some clients write bonus healing into the spell's own text. Compare two scans with different bonus healing:
-- if the text numbers moved, the text already holds it (db.descBonus = true) and it must not be added again.
local function CheckDescBonus(old, new)
    if not (old and old.desc and new.desc) then return end
    -- with world buffs in: the text would move with those too
    if math.abs((new.rawBonus or new.bonus or 0) - (old.rawBonus or old.bonus or 0)) < 25 then return end
    local same, moved = 0, 0
    for id, v in pairs(new.desc) do
        local o = old.desc[id]
        if o then
            if math.abs(o - v) > 1 then moved = moved + 1 else same = same + 1 end
        end
    end
    if moved + same == 0 then return end
    DB().descBonus = moved > same
end

local function TakeSnapshot()
    local talents = ReadTalents()
    local raw = BonusHealing()
    local buff, buffName = WorldBuffHealing()
    local snap = {
        time = date and date("%b %d, %H:%M") or "",
        bonus = math.max(0, raw - buff), rawBonus = raw, buff = buffName,
        int = UnitStat and select(2, UnitStat("player", 4)) or 0,
        spirit = UnitStat and select(2, UnitStat("player", 5)) or 0,
        mana = UnitPowerMax("player", 0) or 0,
        talents = talents.list,
        points = talents.points,
        hots = true, -- see Bring
    }
    local okRegen, baseRegen, castRegen = pcall(GetManaRegen)
    if okRegen then snap.regenOut, snap.regenIn = baseRegen, castRegen end
    snap.desc = {}
    for _, ranks in pairs(BookRanks()) do
        for _, id in pairs(ranks) do snap.desc[id] = ParseHeal(id) end
    end
    CheckDescBonus(DB().snap[CharKey()], snap)
    DB().snap[CharKey()] = snap
    return snap
end

--------------------------------------------------------------------------------
-- Preview: a made-up level 40 healer, so the window can be checked without that class
--------------------------------------------------------------------------------
local PV_LEVEL = 40
local function PVBook()
    local out = {}
    for _, group in ipairs(FamLists(MYFAM or {})) do
        for _, name in ipairs(group) do
            local sp = SPELLS[name]
            out[name] = out[name] or {}
            for rank, lv in ipairs(sp.levels) do
                if lv <= PV_LEVEL then out[name][rank] = 900000 + rank end
            end
        end
    end
    return out
end
local function PVSnap()
    local first = MYFAM.main[1]
    local scope = {}
    scope[first] = true
    return {
        time = "sample", bonus = 150, int = 120, spirit = 95, mana = 1800, regenOut = 9.5, regenIn = 4.1,
        points = { 31, 0, 0 },
        talents = {
            { name = "Sample: faster main heal", rank = 5, max = 5, text = "Reduces the casting time of your " .. first .. " spell by 0.5 sec.",
              kind = "cast", value = 0.5, scope = scope },
            { name = "Sample: cheaper heals", rank = 5, max = 5, text = "Reduces the Mana cost of your healing spells by 5%.",
              kind = "cost", value = 5, scope = {}, all = true },
            { name = "Sample: critical heals", rank = 3, max = 3, text = "Gives you a 3% chance to critically heal.",
              kind = "other", scope = {} },
        },
    }
end

--------------------------------------------------------------------------------
-- The numbers
--------------------------------------------------------------------------------
local function Analyze(snap)
    local level = PV and PV_LEVEL or UnitLevel("player")
    local book = PV and PVBook() or BookRanks()
    local spells = {}
    local seen = {}
    for _, group in ipairs(FamLists(MYFAM or {})) do
        for _, name in ipairs(group) do
            if not seen[name] then
                seen[name] = true
                local list = {}
                local sp = SPELLS[name]
                for rank, id in pairs(book[name] or {}) do
                    local d = DATA_BY_ID[id] or (DATA[name] and DATA[name][rank])
                    local cast = type(sp.cast) == "table" and (sp.cast[rank] or sp.cast[#sp.cast]) or sp.cast
                    local apiLevel = (not PV and GetSpellLevelLearned) and GetSpellLevelLearned(id) or 0
                    local learned = (d and d.lv) or ((apiLevel and apiLevel > 0) and apiLevel) or (sp.levels[rank] or 0)
                    local share = Share(learned, level)
                    -- talents that change this spell; the game's own cast time already holds the cast-time talents
                    local gameCast = (not PV) and GameCast(id) or nil
                    local effCast, mult = gameCast or cast, 1
                    for _, tl in ipairs(snap.talents) do
                        if tl.value and (tl.all or tl.scope[name]) then
                            if tl.kind == "cast" and not gameCast then effCast = effCast - tl.value
                            elseif tl.kind == "heal" then mult = mult * (1 + tl.value / 100) end
                        end
                    end
                    effCast = (cast == 0 and not gameCast) and 0 or math.max(1, effCast)
                    -- mana: the game's cost (cost talents included), else the rank's listed cost
                    local cost = (not PV) and ManaCost(id) or nil
                    if not cost and d then cost = d.mana end
                    local heal, hot, chainTotal, ticks
                    if d then
                        -- the calculator's numbers: base at your level + bonus x coefficient x the downrank cut
                        local n = RankNumbers(d, level, snap.bonus or 0, share)
                        local direct = n.direct > 0
                        heal = (direct and n.direct or n.hot) * mult
                        hot = (direct and n.hot > 0) and n.hot * mult or nil
                        ticks = not direct and d.parts[1].t or nil
                        if n.chain then
                            local sum = 0
                            for k = 0, n.chain - 1 do sum = sum + (n.jump or 1) ^ k end
                            chainTotal = heal * sum
                        end
                    else
                        -- a Forever heal the data does not cover: the spell's own text + cast time / 3.5
                        local base = PV and nil or ParseHeal(id)
                        local coef = math.min(1, math.max(1.5, cast) / 3.5) * share
                        local added = DB().descBonus and 0 or (snap.bonus or 0) * coef
                        heal = base and ((base + added) * mult) or nil
                    end
                    list[#list + 1] = {
                        spell = name, rank = rank, id = id, heal = heal, cost = cost, cast = effCast,
                        hpm = (heal and cost and cost > 0) and heal / cost or nil,
                        casts = (cost and cost > 0) and math.floor(snap.mana / cost) or nil,
                        keep = share, learned = learned, hot = hot, chainTotal = chainTotal, data = d ~= nil, ticks = ticks,
                    }
                end
                table.sort(list, function(a, b) return a.rank < b.rank end)
                spells[name] = list
            end
        end
    end
    return spells
end

local function Gather(spells, names)
    local out = {}
    for _, n in ipairs(names or {}) do
        for _, r in ipairs(spells[n] or {}) do out[#out + 1] = r end
    end
    return out
end

local function Peak(list)
    local best
    for _, r in ipairs(list) do
        if r.hpm and (not best or r.hpm > best.hpm) then best = r end
    end
    return best
end

local function Biggest(list)
    local best
    for _, r in ipairs(list) do
        if r.heal and (not best or r.heal > best.heal) then best = r end
    end
    return best
end

-- Rank rules (single-target heals only; heal-over-time spells and parts, absorbs, group heals and cooldowns are left out).
--   families  main = the slow efficient ladder, fast = the quick heal (a class config can move a row to the other family)
--   size      a row only looks at ranks big enough for its job: HEAVY_SIZE, GENERAL_SIZE or SMALL_SIZE of the biggest
--             heal in its family. With a lot of bonus healing at a low level the tiny ranks have the best heal per mana,
--             and without this Healing Touch 1 and 2 were the advice for everything (Cys, level 28, +162)
--   best      the highest heal per mana among the ranks (both families) that are big enough for the row
--   eff(r)    r's heal per mana divided by best
--   heavy     the biggest rank in its family that is still efficient (eff >= HEAVY_EFF)
--   general   the next size down that is also efficient (eff >= GENERAL_EFF): less mana, less overheal, faster
--   small     the smallest efficient rank (eff >= SMALL_EFF)
--   emergency the biggest heal in the fast family; with no fast heal learned yet, the rank with the most healing
--             per second of casting (not tiny). Efficiency is ignored. A rank is never picked just because it is short.
-- Each row has its own rule, so rows may land on the same rank but never share one "most efficient" pick.
-- Heals over time (fam.hot) get their own rows and never touch the ones above:
--   hot       the rank with the most healing in total
--   hotsave   the best heal per mana among the ranks that heal at least HOT_MIN_SIZE of that one (each cast costs a
--             global cooldown, so a rank that heals next to nothing is never the advice); only a row when it is at least
--             HOT_GAIN times as good for the mana
-- Spells you do not know never appear.
local HEAVY_EFF, GENERAL_EFF, SMALL_EFF = 0.90, 0.90, 0.80
local SMALL_MIN_SIZE = 0.20
local ROW_SIZE = { heavy = 0.70, general = 0.40, small = 0.20 }
local HOT_MIN_SIZE, HOT_GAIN = 0.50, 1.10
local DEFAULT_ROWS = { small = "main", general = "main", heavy = "main", emergency = "fast" }

local function BiggerHeal(a, b)
    if a.heal ~= b.heal then return a.heal > b.heal end
    return (a.cost or 0) < (b.cost or 0)
end
local function PickBest(list, better)
    local best
    for _, r in ipairs(list) do
        if not best or better(r, best) then best = r end
    end
    return best
end

local function Situations(spells, snap)
    local rows = {}
    local fam = MYFAM
    local skip = {}
    for _, n in ipairs(fam.exclude or {}) do skip[n] = true end
    local function Ranks(names)
        local out = {}
        for _, n in ipairs(names or {}) do
            if not skip[n] then
                for _, r in ipairs(spells[n] or {}) do
                    if r.heal and r.hpm then out[#out + 1] = r end
                end
            end
        end
        return out
    end
    local pools = { main = Ranks(fam.main), fast = Ranks(fam.fast) }
    local group = Gather(spells, fam.group)
    local src = {}
    for k, v in pairs(DEFAULT_ROWS) do src[k] = (fam.rows and fam.rows[k]) or v end
    local swift = false
    for _, tl in ipairs(snap.talents) do if tl.name == "Nature's Swiftness" then swift = true end end
    local function Add(key, label, r, why) rows[#rows + 1] = { key = key, label = label, rec = r, why = why } end

    local all = {}
    for _, r in ipairs(pools.main) do all[#all + 1] = r end
    for _, r in ipairs(pools.fast) do all[#all + 1] = r end

    local heavy
    if #all > 0 then
        -- efficiency is measured against the best rank across both families, except for a row a class config
        -- moved to another family (Paladin Small/General use Flash of Light): that is measured inside its own family
        local function effFor(row)
            local mine = pools[src[row]]
            if #mine == 0 then mine = all end
            local floor = PickBest(mine, BiggerHeal).heal * ROW_SIZE[row]
            local base = 0
            for _, r in ipairs(src[row] ~= DEFAULT_ROWS[row] and mine or all) do
                if r.heal >= floor and r.hpm > base then base = r.hpm end
            end
            return function(r) return (r.heal >= floor and base > 0) and r.hpm / base or 0 end
        end
        local effHeavy, effGeneral, effSmall = effFor("heavy"), effFor("general"), effFor("small")
        local function Pick(list, test, better, fallback)
            local pool = {}
            for _, r in ipairs(list) do if test(r) then pool[#pool + 1] = r end end
            return PickBest(pool, better) or fallback
        end
        local function pool(row)
            local p = pools[src[row]]
            if #p == 0 then p = (#pools.main > 0) and pools.main or pools.fast end
            return p
        end
        -- heavy first: the other rows depend on it
        local hp = pool("heavy")
        heavy = Pick(hp, function(r) return effHeavy(r) >= HEAVY_EFF end, BiggerHeal,
            PickBest(hp, BiggerHeal))
        local general = Pick(pool("general"), function(r) return r.heal < heavy.heal and effGeneral(r) >= GENERAL_EFF end,
            function(a, b)
                if a.heal ~= b.heal then return a.heal > b.heal end
                if a.cast ~= b.cast then return a.cast < b.cast end
                return (a.cost or 0) < (b.cost or 0)
            end, heavy)
        local small = Pick(pool("small"), function(r) return effSmall(r) >= SMALL_EFF end,
            function(a, b)
                if a.heal ~= b.heal then return a.heal < b.heal end
                return (a.cost or 0) < (b.cost or 0)
            end, general)
        Add("small", "Topping off", small, "Cheapest heal that is still efficient. For small hits and topping people off.")
        Add("general", "General healing", general, general == heavy
            and "Nothing smaller is nearly as efficient, so this is also your biggest efficient heal. Use it most of the time."
            or "Almost as efficient as your biggest heal, faster, and wastes less on normal tank damage. Use this most of the time.")
        Add("heavy", "Heavy damage", heavy, "Your biggest efficient heal. Use it when the target is missing at least this much health.")
    elseif #Gather(spells, fam.main) > 0 then
        Add("general", "General healing", PickBest(Gather(spells, fam.main), BiggerHeal), "The game did not give the heal or mana numbers, so ranks cannot be compared.")
    end

    -- emergency: speed only, never a tiny heal
    local em
    local why = "Fastest big heal. Costs more mana per heal, so save it for real emergencies."
    local emPool = pools[src.emergency]
    if emPool and #emPool > 0 then
        em = PickBest(emPool, BiggerHeal)
    elseif heavy then
        -- No fast heal learned yet: a short-cast low rank only heals a sliver, so the pick is the rank that puts
        -- out the most healing per second of casting (ties go to the faster cast).
        local function MoreHealPerSecond(a, b)
            local ha, hb = a.heal / math.max(a.cast, 1), b.heal / math.max(b.cast, 1)
            if ha ~= hb then return ha > hb end
            return a.cast < b.cast
        end
        local pool = {}
        for _, r in ipairs(all) do
            if r.heal >= heavy.heal * SMALL_MIN_SIZE then pool[#pool + 1] = r end
        end
        em = PickBest(pool, MoreHealPerSecond)
        if em then
            local fastName = fam.fast and fam.fast[1]
            why = "Most healing per second of casting you have. Costs more mana per heal, so save it for real emergencies."
            if fastName then why = why .. " " .. fastName .. " takes over once you learn it." end
        end
    end
    if swift and heavy then why = why .. " Or: Nature's Swiftness + " .. heavy.spell .. " " .. heavy.rank .. "." end
    if em then
        Add("fast", "Emergency", em, why)
    elseif swift and heavy then
        Add("fast", "Emergency", heavy, "Nature's Swiftness + " .. heavy.spell .. " " .. heavy.rank .. ".")
    end
    local hots = {}
    for _, r in ipairs(Gather(spells, fam.hot)) do if r.heal and r.hpm then hots[#hots + 1] = r end end
    local strong = PickBest(hots, BiggerHeal)
    if strong then
        local pool = {}
        for _, r in ipairs(hots) do if r.heal >= strong.heal * HOT_MIN_SIZE then pool[#pool + 1] = r end end
        local save = PickBest(pool, function(a, b)
            if a.hpm ~= b.hpm then return a.hpm > b.hpm end
            return a.heal > b.heal
        end)
        if save.hpm < strong.hpm * HOT_GAIN then save = strong end
        Add("hot", "Over time", strong, "Your strongest heal over time. Instant, so use it on the tank before the damage comes, while you move, and between your bigger heals."
            .. (save == strong and " No smaller rank is clearly better for the mana." or ""))
        if save ~= strong then
            Add("hotsave", "Over time, saving mana", save, "More healing for each point of mana, but less on the target. For light damage, or when your mana runs low. Smaller ranks than this can be cheaper still, but heal less than half as much for the same global cooldown.")
        end
    end
    if #group > 0 then
        Add("group", "Group healing", Peak(group) or Biggest(group), "Your most efficient group heal. It heals the first target fully; the rest get less.")
    end
    return rows
end

local function Recs(spells, snap)
    local out = {}
    local ok = false
    for _, row in ipairs(Situations(spells, snap)) do
        if row.rec then out[row.key] = row.rec.spell .. " " .. row.rec.rank; ok = true end
    end
    return out, ok
end

-- A scan from before heals over time were counted: read the talents again (Improved Rejuvenation / Renew) and fill in
-- the over-time picks quietly, so the "advice changed" popup doesn't announce spells you have had all along.
local function Bring(snap)
    if snap.hots then return end
    snap.hots = true
    local ok, t = pcall(ReadTalents)
    if ok and t and t.list and #t.list > 0 then snap.talents = t.list end
    if snap.recs then
        local recs = Recs(Analyze(snap), snap)
        snap.recs.hot, snap.recs.hotsave = recs.hot, recs.hotsave
    end
end

--------------------------------------------------------------------------------
-- Window (1.0 look): a compact box like Spell Scout. Title bar, stat chips, three tabs (Advice, Ranks,
-- Talents), one line per item, and the explanations in hover tooltips.
--------------------------------------------------------------------------------
local win, content, scroll, lines, tabs
local WIDTH = 320
local CHROME = 78        -- title bar + chips + tabs, above the content
local MAX_CONTENT = 420  -- taller than this scrolls
local ROW_W = WIDTH - 16

local function Fmt(n) return n and tostring(math.floor(n + 0.5)) or "?" end
local function Fmt1(n) return n and string.format("%.1f", n) or "?" end
local function CastTxt(c) return c == 0 and "instant" or (Fmt1(c) .. "s") end
local function Gold(s) return "|cFFFFD100" .. s .. "|r" end
local function Grey(s) return "|cFFB0B0B0" .. s .. "|r" end
local function ClassName(token) return token:sub(1, 1) .. token:sub(2):lower() end

local function ShowTip(owner, title, tipLines)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(title, T.accent[1], T.accent[2], T.accent[3])
    for _, l in ipairs(tipLines or {}) do
        if type(l) == "table" then
            GameTooltip:AddDoubleLine(l[1], l[2], 0.8, 0.8, 0.8, 1, 1, 1)
        else
            GameTooltip:AddLine(l, 1, 1, 1, true)
        end
    end
    GameTooltip:Show()
end
local function HideTip() GameTooltip:Hide() end

local function SpellIcon(id)
    local tex = id and ((C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)) or (GetSpellTexture and GetSpellTexture(id)))
    return tex or 136235 -- a plain question-mark-free placeholder (generic spell icon)
end

-- loose text on the content frame (cleared on every refresh)
local function Txt(x, y, text, color, size, width, justify)
    local fs = W.Text(content, size or 11, color or T.text, justify or "LEFT")
    fs:SetPoint("TOPLEFT", x, y)
    if width then fs:SetWidth(width) end
    fs:SetWordWrap(false)
    fs:SetText(text)
    lines[#lines + 1] = fs
    return fs
end

-- reusable rows: icon, two-line name, right-side numbers, optional bar, hover highlight + tooltip
local rowPool, rowsUsed = {}, 0
local function GetRow()
    rowsUsed = rowsUsed + 1
    local r = rowPool[rowsUsed]
    if not r then
        r = CreateFrame("Frame", nil, content)
        r:SetWidth(ROW_W)
        r:EnableMouse(true)
        r.hl = W.Texture(r, "BACKGROUND", { 1, 1, 1, 0.05 }, 1)
        r.hl:SetAllPoints()
        r.band = W.Texture(r, "BACKGROUND", { 1, 1, 1, 0.025 })
        r.band:SetAllPoints()
        r.iconEdge = W.Texture(r, "ARTWORK", T.line)
        r.iconEdge:SetSize(22, 22)
        r.icon = r:CreateTexture(nil, "OVERLAY")
        r.icon:SetSize(20, 20)
        r.icon:SetPoint("CENTER", r.iconEdge, "CENTER")
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.small = W.Text(r, 10, { 0.62, 0.62, 0.62 })
        r.main = W.Text(r, 12, T.accent)
        r.main:SetWordWrap(false)
        r.right = W.Text(r, 11, T.text, "RIGHT")
        r.right:SetWordWrap(false)
        r.barBg = W.Texture(r, "ARTWORK", T.field)
        r.bar = W.Texture(r, "OVERLAY", T.brand)
        r:SetScript("OnEnter", function(s)
            s.hl:Show()
            if s.tipTitle then ShowTip(s, s.tipTitle, s.tipLines) end
        end)
        r:SetScript("OnLeave", function(s) s.hl:Hide(); HideTip() end)
        rowPool[rowsUsed] = r
    end
    r:ClearAllPoints()
    r.main:SetWidth(0)
    r.hl:Hide()
    r.band:Hide()
    r.tipTitle, r.tipLines = nil, nil
    for _, part in ipairs({ r.iconEdge, r.icon, r.small, r.main, r.right, r.barBg, r.bar }) do part:Hide(); part:ClearAllPoints() end
    r:Show()
    return r
end

-- Advice row: icon | situation (small) over spell + rank (gold) | heal · mana · cast
local function AdviceRow(y, label, rec, tipLines, striped)
    local r = GetRow()
    r:SetPoint("TOPLEFT", 8, y)
    r:SetHeight(32)
    r.band:SetShown(striped)
    r.iconEdge:SetPoint("LEFT", 4, 0); r.iconEdge:Show()
    r.icon:SetPoint("CENTER", r.iconEdge, "CENTER"); r.icon:Show()
    r.icon:SetTexture(SpellIcon(rec and rec.id))
    r.icon:SetDesaturated(not rec)
    r.small:SetPoint("TOPLEFT", 34, -3); r.small:SetText(label); r.small:Show()
    r.main:SetPoint("TOPLEFT", 34, -15)
    r.main:SetText(rec and (rec.spell .. " " .. rec.rank) or Grey("not learned yet"))
    r.main:Show()
    if rec then
        r.right:SetPoint("RIGHT", -6, 0)
        r.right:SetText(Fmt(rec.heal) .. Grey(" \194\183 ") .. Fmt(rec.cost) .. Grey(" \194\183 ") .. CastTxt(rec.cast))
        r.right:Show()
        r.main:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
    end
    r.tipTitle, r.tipLines = label, tipLines
    return 32
end

-- Rank row: name | heal | heal-per-mana bar | number
local BAR_X, BAR_W = 184, 80
local function RankRow(y, r0, best, striped)
    local r = GetRow()
    r:SetPoint("TOPLEFT", 8, y)
    r:SetHeight(16)
    r.band:SetShown(striped)
    r.main:SetPoint("LEFT", 4, 0)
    r.main:SetText(r0.spell .. " " .. Grey(r0.rank))
    r.main:SetWidth(132)
    r.main:Show()
    r.small:SetPoint("RIGHT", r, "LEFT", BAR_X - 8, 0)
    r.small:SetText(Fmt(r0.heal))
    r.small:Show()
    r.barBg:SetPoint("LEFT", BAR_X, 0); r.barBg:SetSize(BAR_W, 6); r.barBg:Show()
    local eff = (r0.hpm and best and best > 0) and math.min(1, r0.hpm / best) or 0
    if eff > 0 then
        r.bar:SetPoint("LEFT", r.barBg, "LEFT")
        r.bar:SetSize(math.max(1, BAR_W * eff), 6)
        local c = T.brand
        r.bar:SetColorTexture(c[1], c[2], c[3], eff >= 0.9 and 1 or 0.45)
        r.bar:Show()
    end
    r.right:SetPoint("RIGHT", -6, 0)
    r.right:SetText(r0.hpm and Fmt1(r0.hpm) or "?")
    r.right:Show()
    r.tipTitle = r0.spell .. " (Rank " .. r0.rank .. ")"
    r.tipLines = {
        { "Heals", Fmt(r0.heal) }, { "Mana", Fmt(r0.cost) }, { "Cast", CastTxt(r0.cast) },
        { "Heal per mana", r0.hpm and Fmt1(r0.hpm) or "?" },
        { "Casts from full mana", r0.casts and tostring(r0.casts) or "?" },
        { "Bonus healing kept", math.floor(100 * r0.keep + 0.5) .. "%" },
    }
    local tip = r.tipLines
    if r0.learned and r0.learned > 0 then
        local full, floor = r0.learned + CUT.grace, r0.learned + CUT.grace + math.floor((1 - CUT.floor) / CUT.step + 0.5)
        tip[#tip + 1] = { "Full bonus until", "level " .. full }
        if r0.keep < 1 then tip[#tip + 1] = { "Down to 10% at", "level " .. floor } end
    end
    if r0.ticks and r0.heal then tip[#tip + 1] = { "Each tick", Fmt(r0.heal / r0.ticks) .. " (" .. r0.ticks .. " ticks)" } end
    if r0.hot then tip[#tip + 1] = { "Plus over time", Fmt(r0.hot) } end
    if r0.chainTotal then tip[#tip + 1] = { "All targets", Fmt(r0.chainTotal) } end
    return 16
end

-- Talent row: bullet name rank | tag
local TAGS = {
    cast = { "|cFF4FD66B", "counted", "The game's cast times already include it." },
    heal = { "|cFF4FD66B", "counted", "Added to every heal it names." },
    cost = { "|cFFFFD100", "in mana costs", "The game's mana costs already include it." },
    other = { "|cFFB0B0B0", "not counted", "Crits, chances and procs are not counted in the numbers." },
}
local function TalentRow(y, tl, striped)
    local r = GetRow()
    r:SetPoint("TOPLEFT", 8, y)
    r:SetHeight(18)
    r.band:SetShown(striped)
    local tag = TAGS[tl.kind] or TAGS.other
    r.right:SetPoint("RIGHT", -6, 0)
    r.right:SetText(tag[1] .. tag[2] .. "|r")
    r.right:Show()
    r.main:SetPoint("LEFT", 4, 0)
    r.main:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
    r.main:SetText(tl.name .. " " .. Grey(tl.rank .. (tl.max and ("/" .. tl.max) or "")))
    r.main:Show()
    r.tipTitle = tl.name
    r.tipLines = { tl.text ~= "" and tl.text or "(no description)", " ", tag[1] .. tag[3] .. "|r" }
    return 18
end

local function SubHead(y, text)
    Txt(12, y - 2, text, T.accent, 10)
    local rule = W.Texture(content, "ARTWORK", T.line)
    rule:SetPoint("TOPLEFT", 12, y - 15)
    rule:SetSize(ROW_W - 8, 1)
    lines[#lines + 1] = rule
    return 20
end

local function Footer(y, text)
    local fs = W.Text(content, 10, { 0.6, 0.6, 0.6 })
    fs:SetPoint("TOPLEFT", 12, y - 6)
    fs:SetWidth(ROW_W - 8)
    fs:SetJustifyV("TOP")
    fs:SetSpacing(2)
    fs:SetText(text)
    lines[#lines + 1] = fs
    return (fs:GetStringHeight() or 12) + 10
end

-- stat chip in the bar under the title
local function SetChip(chip, label, value, tipTitle, tipLines)
    chip.text:SetText(label .. " " .. Gold(value))
    chip:SetWidth((chip.text:GetStringWidth() or 40) + 12)
    chip.tipTitle, chip.tipLines = tipTitle, tipLines
    chip:Show()
end

local function BestHpm(spells)
    local best = 0
    for _, name in ipairs(MYFAM.main or {}) do
        for _, r in ipairs(spells[name] or {}) do if r.hpm and r.hpm > best then best = r.hpm end end
    end
    for _, name in ipairs(MYFAM.fast or {}) do
        for _, r in ipairs(spells[name] or {}) do if r.hpm and r.hpm > best then best = r.hpm end end
    end
    return best
end

local function Refresh(fresh)
    if not win then return end
    for _, o in ipairs(lines) do o:Hide() end
    wipe(lines)
    for i = 1, #rowPool do rowPool[i]:Hide() end
    rowsUsed = 0
    local db = DB()
    local snap, spells
    if PV then
        snap = PVSnap()
        spells = Analyze(snap)
    else
        snap = db.snap[CharKey()]
        if not snap or fresh then snap = TakeSnapshot() end
        Bring(snap)
        spells = Analyze(snap)
        local recs, haveRecs = Recs(spells, snap)
        if (fresh or not snap.recs) and haveRecs then snap.recs = recs end
    end
    local level = PV and PV_LEVEL or UnitLevel("player")
    local className = PV and ClassName(PV) or UnitClass("player")

    -- title bar and chips
    win.sub:SetText((PV and "|cFFFFD100Preview|r " or "") .. className .. " " .. level)
    win.scanTip = PV and "A made-up level 40 " .. className .. ", not your numbers. Scan or close to go back."
        or ("Scanned " .. (snap.time or "?") .. ". Scan again after changing gear.")
    local regen = snap.regenOut or snap.regenIn
    SetChip(win.chips[1], "Healing", Fmt(snap.bonus), "Bonus healing", {
        "From your last scan. A rank gets all of it for 17 levels after you learn it, then 5% less each level, down to 10% (see the Ranks tab).",
        snap.buff and ("Not counted, so your ranks stay the same: " .. snap.buff .. ".") or "Healing from world buffs is never counted.",
        DB().descBonus and "The game's spell text already includes it, so it is not added again for spells read from their text." or nil,
    })
    SetChip(win.chips[2], "Mana", Fmt(snap.mana), "Mana", { { "Intellect", Fmt(snap.int) }, { "Spirit", Fmt(snap.spirit) } })
    if regen then
        SetChip(win.chips[3], "Regen", Fmt1(regen), "Mana per second", {
            { "While casting", Fmt1(snap.regenIn) }, { "Out of casting", Fmt1(snap.regenOut) } })
    else
        win.chips[3]:Hide()
    end

    local tab = db.tab or "advice"
    -- every tab uses the Advice tab's height, so switching tabs never resizes the window (longer tabs scroll)
    local adviceRows = Situations(spells, snap)
    local adviceH = 4 + 22 + (#adviceRows > 0 and #adviceRows * 32 or 22)
    for _, name in ipairs(MYFAM.extra or {}) do
        if spells[name] and #spells[name] > 0 then adviceH = adviceH + 22; break end
    end
    for key, b in pairs(tabs) do
        local on = key == tab
        b.text:SetTextColor(on and T.accent[1] or 0.55, on and T.accent[2] or 0.55, on and T.accent[3] or 0.55)
        b.line:SetShown(on)
    end

    local y = -4
    if tab == "advice" then
        local rows = Situations(spells, snap)
        if #rows == 0 then
            y = y - Footer(y, "No healing spells found in your spellbook yet.")
        end
        local i = 0
        for _, row in ipairs(rows) do
            i = i + 1
            local r = row.rec
            local tip = { row.why }
            if r then
                tip[#tip + 1] = " "
                tip[#tip + 1] = { "Heals", Fmt(r.heal) .. (r.ticks and " in total" or "") }
                if r.ticks and r.heal then tip[#tip + 1] = { "Each tick", Fmt(r.heal / r.ticks) .. " (" .. r.ticks .. " ticks)" } end
                tip[#tip + 1] = { "Mana", Fmt(r.cost) .. (r.casts and ("  (" .. r.casts .. " casts)") or "") }
                tip[#tip + 1] = { "Cast", CastTxt(r.cast) }
                tip[#tip + 1] = { "Heal per mana", r.hpm and Fmt1(r.hpm) or "?" }
            end
            y = y - AdviceRow(y, row.label, r, tip, i % 2 == 0)
        end
        -- Forever extras: one line, details on hover
        local extras, tip = {}, {}
        for _, name in ipairs(MYFAM.extra or {}) do
            local list = spells[name] or {}
            local top = list[#list]
            if top then
                extras[#extras + 1] = top.spell .. " " .. top.rank
                tip[#tip + 1] = { top.spell .. " " .. top.rank, Fmt(top.heal) .. " heal, " .. Fmt(top.cost) .. " mana, " .. CastTxt(top.cast) }
            end
        end
        if #extras > 0 then
            tip[#tip + 1] = " "
            tip[#tip + 1] = "Cooldowns and two-target heals: use them whenever they are ready. They are never picked for a row above."
            local r = GetRow()
            r:SetPoint("TOPLEFT", 8, y - 4)
            r:SetHeight(16)
            r.small:SetPoint("LEFT", 4, 0)
            r.small:SetText("Also: " .. Gold(table.concat(extras, ", ")))
            r.small:Show()
            r.tipTitle, r.tipLines = "Cooldowns and extras", tip
            y = y - 22
        end
        y = y - Footer(y, "Hover a row for why. Numbers: heal \194\183 mana \194\183 cast.")
    elseif tab == "ranks" then
        local best = BestHpm(spells)
        local sections = {
            { "Main heals", MYFAM.main }, { "Fast heals", MYFAM.fast },
            { "Heals over time", MYFAM.hot, true }, { "Group heals", MYFAM.group }, { "Cooldowns and extras", MYFAM.extra },
        }
        local any = false
        for _, sec in ipairs(sections) do
            local list = {}
            for _, name in ipairs(sec[2] or {}) do
                for _, r in ipairs(spells[name] or {}) do list[#list + 1] = r end
            end
            if #list > 0 then
                any = true
                y = y - SubHead(y, sec[1])
                local top = best
                if sec[3] then local p = Peak(list); top = p and p.hpm end -- measured against each other
                for i, r in ipairs(list) do y = y - RankRow(y, r, top, i % 2 == 0) end
                y = y - 4
            end
        end
        if not any then
            y = y - Footer(y, "No healing spells found in your spellbook yet.")
        else
            y = y - Footer(y, "Bars: heal per mana against your best rank (gold = within 10%). Heals over time are measured against each other. Group heals count the first target. Hover a rank for details.")
        end
    else
        if #snap.talents == 0 then
            y = y - Footer(y, "No healing talents with points in them, so nothing changes the numbers.")
        end
        for i, tl in ipairs(snap.talents) do y = y - TalentRow(y, tl, i % 2 == 0) end
        if #snap.talents > 0 then
            y = y - Footer(y, "Hover a talent for what it does. Read from your talent tree at the last scan.")
        end
    end

    local h = -y + 6
    content:SetHeight(h)
    win:SetHeight(CHROME + math.min(math.max(adviceH + 6, 120), MAX_CONTENT) + 4)
    scroll:SetVerticalScroll(0)
end

--------------------------------------------------------------------------------
-- "Your advice changed" popup
--------------------------------------------------------------------------------
local popup
local LABELS = { small = "Topping off", general = "General healing", heavy = "Heavy damage", fast = "Emergency", hot = "Over time", hotsave = "Over time, saving mana", group = "Group" }
local ORDER = { "small", "general", "heavy", "fast", "hot", "hotsave", "group" }

-- title strip shared by the window, the popup and the report box
local function TitleStrip(f, text, h)
    h = h or 22
    local strip = CreateFrame("Frame", nil, f)
    strip:SetPoint("TOPLEFT", 2, -2)
    strip:SetPoint("TOPRIGHT", -2, -2)
    strip:SetHeight(h)
    W.Texture(strip, "ARTWORK", T.header):SetAllPoints()
    local line = W.Texture(f, "ARTWORK", T.brand)
    line:SetPoint("TOPLEFT", strip, "BOTTOMLEFT")
    line:SetPoint("TOPRIGHT", strip, "BOTTOMRIGHT")
    line:SetHeight(1)
    local title = W.Text(strip, 11, T.accent)
    title:SetPoint("LEFT", 8, 0)
    title:SetText(text)
    strip.title = title
    local close = CreateFrame("Button", nil, strip)
    close:SetSize(20, 18)
    close:SetPoint("RIGHT", -2, 0)
    W.CloseGlyph(close, T.desc, true)
    strip.close = close
    strip:EnableMouse(true)
    strip:RegisterForDrag("LeftButton")
    strip:SetScript("OnDragStart", function() f:StartMoving() end)
    strip:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
    return strip
end

local function Shell(name, w, h, strata)
    local f = CreateFrame("Frame", name, UIParent)
    f:SetSize(w, h)
    f:SetFrameStrata(strata)
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    W.Texture(f, "BACKGROUND", T.bg):SetAllPoints()
    W.Border(f, 2, T.border, "BORDER") -- two pixels so no edge is lost after the window is moved
    return f
end

local function BuildPopup()
    if popup then return popup end
    popup = Shell("CysHealAdvisorPopup", 300, 120, "DIALOG")
    popup:SetPoint("TOP", UIParent, "TOP", 0, -160)
    local strip = TitleStrip(popup, "HEAL ADVISOR", 20)
    strip.close:SetScript("OnClick", function() popup:Hide() end)
    popup.title = W.Text(popup, 12, T.accent)
    popup.title:SetPoint("TOPLEFT", 10, -30)
    popup.title:SetText("Your advice changed")
    popup.body = W.Text(popup, 11, T.desc)
    popup.body:SetPoint("TOPLEFT", 10, -48)
    popup.body:SetWidth(280)
    popup.body:SetJustifyV("TOP")
    popup.body:SetSpacing(3)
    popup.open = W.Button(popup, 90, 20, "Open", true)
    popup.open:SetPoint("BOTTOMLEFT", 10, 8)
    popup.open:SetScript("OnClick", function() popup:Hide(); SlashCmdList["CYSRANK"]("open") end)
    popup.close = W.Button(popup, 80, 20, "Dismiss")
    popup.close:SetPoint("LEFT", popup.open, "RIGHT", 6, 0)
    popup.close:SetScript("OnClick", function() popup:Hide() end)
    popup:Hide()
    return popup
end

local function CheckChanges()
    if not MYFAM then return end
    local db = DB()
    if not db.notify then return end
    local snap = db.snap[CharKey()]
    if not (snap and snap.recs) then return end -- nothing scanned yet: nothing to compare with
    Bring(snap)
    local spells = Analyze(snap)
    local recs, ok = Recs(spells, snap)
    if not ok then return end
    local changes = {}
    for _, key in ipairs(ORDER) do
        local old, new = snap.recs[key], recs[key]
        if new and old ~= new then
            changes[#changes + 1] = Grey(LABELS[key] .. ":") .. " " .. (old and (old .. Grey("  >  ")) or "") .. Gold(new)
        end
    end
    if #changes == 0 then return end
    snap.recs = recs
    BuildPopup()
    popup.body:SetText(table.concat(changes, "\n"))
    popup:SetHeight(84 + 15 * #changes)
    popup:Show()
end

--------------------------------------------------------------------------------
-- The window frame
--------------------------------------------------------------------------------
local function Build()
    if win then return win end
    win = Shell("CysHealAdvisorFrame", WIDTH, 300, "DIALOG")
    win:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    win:Hide()
    tinsert(UISpecialFrames, "CysHealAdvisorFrame")
    CUI:ManageWindow(win, "left", 1) -- opens beside Blizzard's windows instead of on top of them

    local strip = TitleStrip(win, "HEAL ADVISOR")
    win.cysHide = { strip.close } -- inside CysUI Home
    strip.close:SetScript("OnClick", function() CUI:HideWindow(win) end)
    local scan = W.Button(strip, 40, 16, "Scan")
    scan:SetPoint("RIGHT", strip.close, "LEFT", -4, 0)
    scan:SetScript("OnClick", function()
        if PV then PV = nil; MYFAM = FAMILY[myClass] end
        if not MYFAM then win:Hide() return end
        Refresh(true)
    end)
    scan:HookScript("OnEnter", function(s) ShowTip(s, "Scan", { "Reads your bonus healing, mana and healing talents again.", win.scanTip }) end)
    scan:HookScript("OnLeave", HideTip)
    local rep = W.Button(strip, 46, 16, "Report")
    rep:SetPoint("RIGHT", scan, "LEFT", -4, 0)
    rep:SetScript("OnClick", function() CUI.HealAdvisorReport() end)
    rep:HookScript("OnEnter", function(s) ShowTip(s, "Copy report", { "Your ranks, costs and talents as text, to paste with /bug in the cysui-feedback channel if a number looks wrong." }) end)
    rep:HookScript("OnLeave", HideTip)
    win.sub = W.Text(strip, 10, T.text, "RIGHT")
    win.sub:SetPoint("RIGHT", rep, "LEFT", -8, 0)
    win.sub:SetWordWrap(false)

    -- stat chips
    win.chips = {}
    for i = 1, 3 do
        local chip = CreateFrame("Frame", nil, win)
        chip:SetHeight(18)
        W.Texture(chip, "BACKGROUND", T.field):SetAllPoints()
        chip.text = W.Text(chip, 10, T.text)
        chip.text:SetPoint("LEFT", 6, 0)
        if i == 1 then chip:SetPoint("TOPLEFT", 8, -30) else chip:SetPoint("LEFT", win.chips[i - 1], "RIGHT", 4, 0) end
        chip:EnableMouse(true)
        chip:SetScript("OnEnter", function(s) if s.tipTitle then ShowTip(s, s.tipTitle, s.tipLines) end end)
        chip:SetScript("OnLeave", HideTip)
        win.chips[i] = chip
    end

    -- tabs (plain text, gold with an underline when selected)
    tabs = {}
    local prev
    for _, t in ipairs({ { "advice", "Advice" }, { "ranks", "Ranks" }, { "talents", "Talents" } }) do
        local b = CreateFrame("Button", nil, win)
        b.text = W.Text(b, 11, T.accent)
        b.text:SetPoint("BOTTOM", 0, 5)
        b.text:SetText(t[2])
        b:SetSize((b.text:GetStringWidth() or 40) + 12, 22)
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 6, 0) else b:SetPoint("TOPLEFT", 8, -54) end
        b.line = W.Texture(b, "ARTWORK", T.brand)
        b.line:SetPoint("BOTTOMLEFT", 2, 0)
        b.line:SetPoint("BOTTOMRIGHT", -2, 0)
        b.line:SetHeight(2)
        b:SetScript("OnClick", function() DB().tab = t[1]; Refresh(false) end)
        b:SetScript("OnEnter", function(s) if DB().tab ~= t[1] then s.text:SetTextColor(0.85, 0.85, 0.85) end end)
        b:SetScript("OnLeave", function(s)
            local on = (DB().tab or "advice") == t[1]
            s.text:SetTextColor(on and T.accent[1] or 0.55, on and T.accent[2] or 0.55, on and T.accent[3] or 0.55)
        end)
        tabs[t[1]] = b
        prev = b
    end
    local rule = W.Texture(win, "ARTWORK", T.line)
    rule:SetPoint("TOPLEFT", 2, -CHROME + 2)
    rule:SetPoint("TOPRIGHT", -2, -CHROME + 2)
    rule:SetHeight(1)

    scroll = CreateFrame("ScrollFrame", nil, win)
    scroll:SetPoint("TOPLEFT", 0, -CHROME)
    scroll:SetPoint("BOTTOMRIGHT", 0, 4)
    scroll:EnableMouseWheel(true)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH, 100)
    scroll:SetScrollChild(content)
    scroll:SetScript("OnMouseWheel", function(s, delta)
        s:SetVerticalScroll(math.max(0, math.min(s:GetVerticalScroll() - delta * 32, s:GetVerticalScrollRange())))
    end)
    lines = {}
    -- closing the window always ends a preview, so /cuirank opens your real character next time
    win:SetScript("OnHide", function()
        if PV then PV = nil; MYFAM = FAMILY[myClass] end
    end)
    return win
end

local function Toggle(show)
    if not MYFAM and not PV then
        CUI:Print("Cys's Heal Advisor covers Druids, Paladins, Priests and Shamans. Your class has no healing spells to compare.")
        return
    end
    Build()
    if win:IsShown() and not show then CUI:HideWindow(win) return end
    Refresh(false)
    CUI:ShowWindow(win)
end

function CUI.HealAdvisorPreview(class)
    PV = class
    MYFAM = FAMILY[class]
    Build()
    Refresh(false)
    CUI:ShowWindow(win)
end

-- A plain-text report a tester can paste into the Discord /bug command (nothing is sent anywhere).
local reportWin
function CUI.HealAdvisorReport()
    if not FAMILY[myClass] then
        CUI:Print("The Heal Advisor report is for Druids, Paladins, Priests and Shamans.")
        return
    end
    local saved, savedPV = MYFAM, PV
    PV = nil
    MYFAM = FAMILY[myClass]
    local out = {}
    local function add(s) out[#out + 1] = s end
    local version, build = "?", "?"
    if GetBuildInfo then version, build = GetBuildInfo() end
    add("Cys's UI " .. CUI:GetVersion("CysUI") .. " Heal Advisor report")
    add("Game " .. tostring(version) .. " (" .. tostring(build) .. "), " .. myClass .. ", level " .. UnitLevel("player"))
    local snap = TakeSnapshot()
    add(string.format("Bonus healing %s, Intellect %s, Spirit %s, Mana %s", Fmt(snap.bonus), Fmt(snap.int), Fmt(snap.spirit), Fmt(snap.mana)))
    if snap.buff then add("World buffs left out: " .. snap.buff .. " (the game says " .. Fmt(snap.rawBonus) .. " bonus healing)") end
    local db = DB()
    add("Spell text already holds bonus healing: " .. (db.descBonus == true and "yes" or db.descBonus == false and "no" or "not known yet (scan, swap in healing gear, scan again)"))
    add("")
    add("Talents with points (kind: what the addon decided):")
    for _, tl in ipairs(snap.talents) do
        add(string.format("- %s %s/%s [%s %s] %s", tl.name, tl.rank, tostring(tl.max), tl.kind, tostring(tl.value), (tl.text or ""):sub(1, 100)))
    end
    add("")
    add("Ranks (spell, rank, id, learned-level from game, advisor heal, mana cost, cast, bonus share, Forever data or not, number in spell text, raw description):")
    local spells = Analyze(snap)
    local getDesc = GetSpellDescription or (C_Spell and C_Spell.GetSpellDescription)
    for _, group in ipairs(FamLists(MYFAM)) do
        for _, name in ipairs(group) do
            for _, r in ipairs(spells[name] or {}) do
                local raw = ""
                if getDesc then
                    local ok, d = pcall(getDesc, r.id)
                    if ok and type(d) == "string" then raw = d:gsub("[\r\n]+", " "):sub(1, 45) end
                end
                local lv = GetSpellLevelLearned and GetSpellLevelLearned(r.id) or "?"
                local castTxt = ""
                if GetSpellInfo then
                    local okI, _, _, _, castMs = pcall(GetSpellInfo, r.id)
                    if okI and type(castMs) == "number" then
                        castTxt = string.format(" cast game %.1f adv %s", castMs / 1000, Fmt1(r.cast))
                    end
                end
                local test = castTxt .. string.format(" share %d%% %s text %s", math.floor(100 * (r.keep or 1) + 0.5),
                    r.data and "data" or "no-data", Fmt(ParseHeal(r.id)))
                add(string.format("- %s rank %s id %s lvl %s heal %s cost %s%s | %s", name, r.rank, tostring(r.id), tostring(lv), Fmt(r.heal), Fmt(r.cost), test, raw))
            end
        end
    end
    local rows = Situations(spells, snap)
    add("")
    add("Advice:")
    for _, row in ipairs(rows) do
        add("- " .. row.label .. ": " .. (row.rec and (row.rec.spell .. " " .. row.rec.rank) or "none"))
    end
    MYFAM, PV = saved, savedPV

    -- the Discord /bug command takes 1500 characters, so the report comes in parts of up to 1400
    local parts, cur = {}, ""
    for _, line in ipairs(out) do
        if #cur > 0 and #cur + #line + 1 > 1400 then
            parts[#parts + 1] = cur
            cur = ""
        end
        cur = (#cur > 0 and (cur .. "\n") or "") .. line
    end
    if #cur > 0 then parts[#parts + 1] = cur end
    local who = myClass .. " L" .. UnitLevel("player")
    if #parts > 1 then
        for i, text in ipairs(parts) do parts[i] = "Heal Advisor report part " .. i .. "/" .. #parts .. " (" .. who .. ")\n" .. text end
    end

    if not reportWin then
        reportWin = Shell("CysHealAdvisorReport", 480, 340, "FULLSCREEN_DIALOG")
        reportWin:SetPoint("CENTER")
        tinsert(UISpecialFrames, "CysHealAdvisorReport")
        local strip = TitleStrip(reportWin, "HEAL ADVISOR REPORT")
        strip.close:SetScript("OnClick", function() reportWin:Hide() end)
        reportWin.title = strip.title
        local hint = W.Text(reportWin, 10, T.desc)
        hint:SetPoint("TOPLEFT", 10, -32)
        hint:SetWidth(460)
        hint:SetJustifyH("LEFT")
        hint:SetSpacing(2)
        hint:SetText("Ctrl+A, Ctrl+C, then in the cysui-feedback channel on Discord type /bug, pick your class under area and paste it into text. Nothing is sent from the game.")
        local nextBtn = W.Button(strip, 70, 16, "Next part", true)
        nextBtn:SetPoint("RIGHT", strip.close, "LEFT", -4, 0)
        reportWin.nextBtn = nextBtn
        local well = W.Texture(reportWin, "BACKGROUND", T.field, 1)
        well:SetPoint("TOPLEFT", 8, -62)
        well:SetPoint("BOTTOMRIGHT", -8, 8)
        local sf = CreateFrame("ScrollFrame", nil, reportWin)
        sf:SetPoint("TOPLEFT", 14, -68)
        sf:SetPoint("BOTTOMRIGHT", -14, 14)
        sf:EnableMouseWheel(true)
        local eb = CreateFrame("EditBox", nil, sf)
        eb:SetMultiLine(true)
        eb:SetAutoFocus(false)
        eb:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
        eb:SetWidth(450)
        eb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
        sf:SetScrollChild(eb)
        sf:SetScript("OnMouseWheel", function(s, d)
            s:SetVerticalScroll(math.max(0, math.min(s:GetVerticalScroll() - d * 30, s:GetVerticalScrollRange())))
        end)
        reportWin.eb = eb
    end
    reportWin.parts, reportWin.part = parts, 1
    local function ShowPart()
        reportWin.title:SetText("HEAL ADVISOR REPORT" .. (#parts > 1 and ("  -  part " .. reportWin.part .. " of " .. #parts) or ""))
        reportWin.eb:SetText(parts[reportWin.part] or "")
        reportWin.eb:SetFocus()
        reportWin.eb:HighlightText()
    end
    reportWin.nextBtn:SetShown(#parts > 1)
    reportWin.nextBtn:SetScript("OnClick", function()
        reportWin.part = reportWin.part % #parts + 1
        ShowPart()
    end)
    reportWin:Show()
    reportWin:Raise()
    ShowPart()
end

SLASH_CYSRANK1 = "/cuirank"
SlashCmdList["CYSRANK"] = function(msg)
    msg = strtrim((msg or ""):lower())
    local pvWord = msg:match("^preview%s*(%a*)")
    if msg == "report" then
        CUI.HealAdvisorReport()
    elseif pvWord then
        local want = pvWord ~= "" and pvWord:upper() or myClass
        if not FAMILY[want] then want = "SHAMAN" end
        CUI.HealAdvisorPreview(want)
    elseif msg == "scan" then
        if PV then PV = nil; MYFAM = FAMILY[myClass] end
        Toggle(true)
        if MYFAM then Refresh(true) end
    else
        Toggle(msg == "open")
    end
end

if MYFAM then -- a last look at your buffs as a fight starts, for a scan during it
    local look = CreateFrame("Frame")
    look:RegisterEvent("PLAYER_REGEN_DISABLED")
    look:SetScript("OnEvent", function() pcall(WorldBuffHealing) end)
end

do
    local pending
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "SPELLS_CHANGED", "PLAYER_LEVEL_UP", "TRAINER_CLOSED", "TRAIT_CONFIG_UPDATED",
                         "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_TALENT_UPDATE" }) do pcall(ev.RegisterEvent, ev, e) end
    local TALENT_EVENTS = { TRAIT_CONFIG_UPDATED = true, ACTIVE_TALENT_GROUP_CHANGED = true, PLAYER_TALENT_UPDATE = true }
    local talentsMoved
    ev:SetScript("OnEvent", function(_, event)
        if TALENT_EVENTS[event] then talentsMoved = true end
        if pending or not MYFAM then return end
        pending = true
        C_Timer.After(3, function()
            pending = false
            if InCombatLockdown and InCombatLockdown() then return end
            -- talents changed (or a dual-spec swap): read them again, keeping the old advice to compare with
            if talentsMoved and not PV then
                talentsMoved = false
                local old = DB().snap[CharKey()]
                if old then
                    Bring(old)
                    local recs = old.recs
                    pcall(function() TakeSnapshot().recs = recs end)
                end
            end
            pcall(CheckChanges)
            if win and win:IsShown() then Refresh(false) end
        end)
    end)
end

CUI:RegisterModule({
    key = "healadvisor", name = "Heal Advisor", class = { "DRUID", "PALADIN", "PRIEST", "SHAMAN" },
    desc = "Healers: /cuirank opens a window that reads your bonus healing, mana, spirit, healing talents and heal ranks and says which rank to use for small hits, general healing, heavy damage, emergencies, heals over time and group healing. A popup tells you when something you learn changes the advice.",
    open = function() CUI:OpenConfig("Heal Advisor") end,
})

--------------------------------------------------------------------------------
-- Settings page (listed under Class > General for every class)
--------------------------------------------------------------------------------
CUI:RegisterPage("Heal Advisor", function(page)
    local db = DB()
    local width = 480
    W.Header(page, "Heal advisor", width):SetPoint("TOPLEFT", 0, -4)
    local intro = W.Text(page, 12, T.text)
    intro:SetPoint("TOPLEFT", 4, -34)
    intro:SetWidth(width - 8)
    intro:SetJustifyV("TOP")
    intro:SetSpacing(3)
    if not MYFAM then
        intro:SetText("For healers (Druid, Paladin, Priest, Shaman). Your class has no healing spells to compare, so there is nothing to set.")
        page.contentHeight = 120
        return
    end
    intro:SetText("Opens a window that reads your character and tells you which heal rank to use for what. It is a lookup you open between pulls, not something that pops up in combat.")

    local open = W.Button(page, 190, 22, "Open the advisor", true)
    open:SetPoint("TOPLEFT", 4, -92)
    open:SetScript("OnClick", function() if not CUI.Home.Tool("heal") then Toggle(true) end end)
    local scan = W.Button(page, 150, 22, "Scan now")
    scan:SetPoint("LEFT", open, "RIGHT", 10, 0)
    scan:SetScript("OnClick", function() Toggle(true); Refresh(true) end)

    local c = W.Checkbox(page, "Tell me when something I learn changes the advice", function() return db.notify end,
        function(on) db.notify = on end)
    c:SetPoint("TOPLEFT", 4, -130)

    local pvClass = myClass
    if not FAMILY[pvClass] then pvClass = "SHAMAN" end
    local pvDrop = W.Dropdown(page, 190, { { "SHAMAN", "Shaman" }, { "PRIEST", "Priest" }, { "DRUID", "Druid" }, { "PALADIN", "Paladin" } },
        function() return pvClass end, function(v) pvClass = v end, "Preview as: ")
    pvDrop:SetPoint("TOPLEFT", 4, -166)
    local pvBtn = W.Button(page, 150, 22, "Preview (level 40)")
    pvBtn:SetPoint("LEFT", pvDrop, "RIGHT", 10, 0)
    pvBtn:SetScript("OnClick", function() CUI.HealAdvisorPreview(pvClass) end)
    local repBtn = W.Button(page, 190, 22, "Copy report for Cys")
    repBtn:SetPoint("TOPLEFT", 4, -200)
    repBtn:SetScript("OnClick", function() CUI.HealAdvisorReport() end)

    W.Notes(page, 4, -240, width, "", {
        { "Preview", "shows the window with a made-up level 40 healer of the class you pick, so you can see the layout without playing that class. The numbers are samples." },
        { "Copy report", "builds a plain-text list of your ranks, spell IDs, mana costs and talents. Paste it with /bug in the cysui-feedback channel on Discord if a number looks wrong." },
        { "/cuirank", "opens or closes the window; /cuirank scan takes a new scan. Advice shows which rank for what (hover a row for why), Ranks shows every rank with a heal-per-mana bar, Talents shows what your healing talents do." },
        { "Scan", "saves your bonus healing, Intellect, Spirit, mana and healing talents. The advice keeps using that scan, so changing gear does not move it until you press Scan. Healing from world buffs (Rallying Cry of the Dragonslayer, Fengus' Ferocity) is left out: they make your heals bigger, but never change which ranks to use." },
        { "Talents", "each healing talent you have points in is read from its own tooltip in the talent tree. Healing-bonus talents change the numbers; cast times come straight from the game, so cast-time talents are already in them; mana-cost talents are already in the game's mana costs; crit and chance talents are listed but not counted." },
        { "Numbers", "Heals, mana costs, bonus healing shares and learn levels are WoW Forever's, the same as the ForeverChanges downrank calculator. Bonus healing: a rank gets all of it for 17 levels after you learn it, then 5% less each level, down to 10%. Your real mana costs and cast times (with talents) come from the game." },
        { "How it picks", "Each row first drops the ranks that heal too little for the job: under 70% of your biggest heal for Heavy damage, under 40% for General healing, under 20% for Topping off. Of the rest, Heavy damage is the biggest one within 10% of the best heal per mana, General healing is the next size down that is also within 10%, and Topping off is the smallest one within 20%. Emergency is the biggest rank of your fast heal (like Flash Heal or Lesser Healing Wave); before you learn one, it is the rank that heals the most per second of casting. It never needs a health number, and only spells you know are named." },
        { "Over time", "Rejuvenation and Renew have their own rows. Over time is the rank that heals the most in total. Over time, saving mana is the rank with the most healing per mana that still heals at least half as much; it only shows when it is at least 10% better for the mana. They are never compared with your direct heals, so those picks stay the same." },
        { "Popup", "when you learn a spell or level up and the advice would be different, a small popup shows what changed." },
        { "Classes", "Shaman, Priest, Druid and Paladin heals. Riptide, Holy Shock and Penance (cooldowns) and Binding Heal (heals your target and you) are listed with their numbers but never picked for a row. Priest, Druid and Paladin are still unchecked in game, so send a report if a number looks off." },
    })
end)
