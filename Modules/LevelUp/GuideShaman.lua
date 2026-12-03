--------------------------------------------------------------------------------
-- Cys's UI - level-up spell guides: Shaman (WoW Forever)
--
-- Earth Warden: Cys's own tank list (the community name for Enhancement tanking), unchanged.
-- Enhancement, Elemental, Restoration: built from Wowhead's WoW Forever Shaman leveling guides (patch 1.60.1).
--   Enhancement: the Mandatory table gives each spell's top rank (Windfury Totem stops at rank 1); the Call
--     totems and Totemic Call are optional ("skip to save gold"). Rockbiter, Ghost Wolf, Lightning Bolt and
--     Earthbind come from its text, not the table.
--   Elemental / Restoration: Mandatory / Optional tables with the first level only; every rank is listed here.
--     Lightning Bolt ranks above 4 can wait (both pages). Frostbrand, the resistance totems, Far Sight and
--     Windwall are on the Optional tables but described as rarely or never worth it, so they are skips.
--   Restoration: Riptide (40/50/60) is used in its rotations but missing from its tables.
-- Rank levels: metabot.gg's WoW Forever trainer data (same as Classic for these spells).
-- Same fields as the other guide files:
--   level    = the level the rank can be trained
--   buyAt    = (optional) the level it is actually worth buying, when later than `level`
--   note     = (optional) the reason shown on hover
--   optional = (optional) true when it is only worth it for some playstyles
--   talent   = (optional) a higher rank of a talent spell; only counts once you have the talent
-- The levels are a fallback: once you open your class trainer (or /cuiscan there), the trainer's real
-- levels are used instead.
--------------------------------------------------------------------------------
local CUI = CysUI
CUI.LevelGuides = CUI.LevelGuides or {}
CUI.LevelGuides.SHAMAN = CUI.LevelGuides.SHAMAN or {}

table.insert(CUI.LevelGuides.SHAMAN, {
    key = "earthwarden",
    name = "Earth Warden",
    role = "Tank",  -- "Earth Warden" is a community name, not a spec, so it gets a (Tank) tag; the real specs do not
    spec = "Enhancement",
    client = "Forever",
    spells = {
        { level = 1,  spell = "Rockbiter Weapon",        rank = 1 },
        { level = 4,  spell = "Earth Shock",             rank = 1 },
        { level = 4,  spell = "Stoneskin Totem",         rank = 1 },
        { level = 6,  spell = "Earthbind Totem" },
        { level = 8,  spell = "Earth Shock",             rank = 2 },
        { level = 8,  spell = "Rockbiter Weapon",        rank = 2 },
        { level = 8,  spell = "Lightning Shield",        rank = 1 },
        { level = 8,  spell = "Stoneclaw Totem",         rank = 1, note = "Emergency peel only; replaces Stoneskin" },
        { level = 12, spell = "Purge",                   rank = 1 },
        { level = 14, spell = "Earth Shock",             rank = 3 },
        { level = 14, spell = "Stoneskin Totem",         rank = 2 },
        { level = 16, spell = "Lightning Shield",        rank = 2 },
        { level = 16, spell = "Rockbiter Weapon",        rank = 3 },
        { level = 18, spell = "Stoneclaw Totem",         rank = 2 },
        { level = 18, spell = "Tremor Totem",            note = "Breaks fear, charm and sleep" },
        { level = 20, spell = "Frost Shock",             rank = 1, note = "Nature-immune or fleeing mobs" },
        { level = 20, spell = "Lesser Healing Wave",     rank = 1, note = "Emergency self-heal" },
        { level = 20, spell = "Ghost Wolf" },
        { level = 20, spell = "Call of the Elements",    note = "WoW Forever: drops your set of totems in one click" },
        { level = 20, spell = "Lightning Bolt",          rank = 4, note = "R4+ all cast in 3.0s. Max rank for packs/elites/bosses; R1 (1.5s) for fast trash pulls" },
        { level = 22, spell = "Poison Cleansing Totem" },
        { level = 24, spell = "Earth Shock",             rank = 4 },
        { level = 24, spell = "Lightning Shield",        rank = 3 },
        { level = 24, spell = "Rockbiter Weapon",        rank = 4 },
        { level = 24, spell = "Stoneskin Totem",         rank = 3 },
        { level = 28, spell = "Stoneclaw Totem",         rank = 3 },
        { level = 30, spell = "Grounding Totem" },
        { level = 30, spell = "Reincarnation" },
        { level = 30, spell = "Astral Recall" },
        { level = 32, spell = "Lightning Shield",        rank = 4 },
        { level = 32, spell = "Chain Lightning",         rank = 1, note = "Multi-pull opener" },
        { level = 32, spell = "Purge",                   rank = 2 },
        { level = 32, spell = "Lightning Bolt",          rank = 6, note = "Opener" },
        { level = 34, spell = "Rockbiter Weapon",        rank = 5 },
        { level = 34, spell = "Stoneskin Totem",         rank = 4 },
        { level = 34, spell = "Frost Shock",             rank = 2 },
        { level = 36, spell = "Earth Shock",             rank = 5 },
        { level = 38, spell = "Stoneclaw Totem",         rank = 4 },
        { level = 40, spell = "Lightning Shield",        rank = 5 },
        { level = 40, spell = "Chain Lightning",         rank = 2, optional = true, note = "Only if you multi-pull often" },
        { level = 42, spell = "Grace of Air Totem",      rank = 1 },
        { level = 42, spell = "Fire Resistance Totem",   rank = 2, buyAt = 52, note = "Buy when you start BRD" },
        { level = 44, spell = "Rockbiter Weapon",        rank = 6 },
        { level = 44, spell = "Stoneskin Totem",         rank = 5 },
        { level = 44, spell = "Lightning Bolt",          rank = 8, note = "Opener" },
        { level = 46, spell = "Frost Shock",             rank = 3 },
        { level = 48, spell = "Earth Shock",             rank = 6 },
        { level = 48, spell = "Lightning Shield",        rank = 6 },
        { level = 48, spell = "Stoneclaw Totem",         rank = 5 },
        { level = 48, spell = "Chain Lightning",         rank = 3, optional = true, note = "Only if you multi-pull often" },
        { level = 54, spell = "Rockbiter Weapon",        rank = 7 },
        { level = 54, spell = "Stoneskin Totem",         rank = 6 },
        { level = 56, spell = "Lightning Shield",        rank = 7 },
        { level = 56, spell = "Grace of Air Totem",      rank = 2 },
        { level = 56, spell = "Lightning Bolt",          rank = 10, note = "Opener" },
        { level = 56, spell = "Chain Lightning",         rank = 4, optional = true, note = "Only if you multi-pull often" },
        { level = 58, spell = "Frost Shock",             rank = 4 },
        { level = 58, spell = "Stoneclaw Totem",         rank = 6 },
        { level = 60, spell = "Earth Shock",             rank = 7 },
        { level = 60, spell = "Grace of Air Totem",      rank = 3 },
    },
})

--------------------------------------------------------------------------------
-- Rank levels (WoW Forever trainer, from metabot.gg)
--------------------------------------------------------------------------------
local RANKS = {
    ["Rockbiter Weapon"]        = { 1, 8, 16, 24, 34, 44, 54 },
    ["Lightning Bolt"]          = { 1, 8, 14, 20, 26, 32, 38, 44, 50, 56 },
    ["Earth Shock"]             = { 4, 8, 14, 24, 36, 48, 60 },
    ["Lightning Shield"]        = { 8, 16, 24, 32, 40, 48, 56 },
    ["Flame Shock"]             = { 10, 18, 28, 40, 52, 60 },
    ["Strength of Earth Totem"] = { 10, 24, 38, 52, 60 },
    ["Searing Totem"]           = { 10, 20, 30, 40, 50, 60 },
    ["Flametongue Weapon"]      = { 10, 18, 26, 36, 46, 56 },
    ["Fire Nova"]               = { 12, 22, 32, 42, 52 },
    ["Frost Shock"]             = { 20, 34, 46, 58 },
    ["Magma Totem"]             = { 26, 36, 46, 56 },
    ["Windfury Weapon"]         = { 30, 40, 50, 60 },
    ["Chain Lightning"]         = { 32, 40, 48, 56 },
    ["Windfury Totem"]          = { 32, 42, 52 },
    ["Grace of Air Totem"]      = { 42, 56, 60 },
    ["Healing Wave"]            = { 1, 6, 12, 18, 24, 32, 40, 48, 56, 60 },
    ["Lesser Healing Wave"]     = { 20, 28, 36, 44, 52, 60 },
    ["Healing Stream Totem"]    = { 20, 30, 40, 50, 60 },
    ["Mana Spring Totem"]       = { 26, 36, 46, 56 },
    ["Chain Heal"]              = { 40, 46, 54 },
    ["Riptide"]                 = { 40, 50, 60 },
    ["Frostbrand Weapon"]       = { 20, 28, 38, 48, 58 },
    ["Frost Resistance Totem"]  = { 24, 38, 54 },
    ["Fire Resistance Totem"]   = { 28, 42, 58 },
    ["Nature Resistance Totem"] = { 30, 44, 60 },
    ["Windwall Totem"]          = { 36, 46, 56 },
}

-- every rank (opts.from / opts.to limit the range; the note goes on the first rank listed;
-- opts.waitUntil = ranks trained earlier than that level are only suggested from that level)
local function Add(g, spell, opts)
    opts = opts or {}
    local first = true
    for rank, level in ipairs(RANKS[spell]) do
        if (not opts.from or rank >= opts.from) and (not opts.to or rank <= opts.to) then
            local e = { level = level, spell = spell, rank = rank, optional = opts.optional }
            if opts.waitUntil and rank > 1 and level < opts.waitUntil then e.buyAt = opts.waitUntil end
            if first or opts.noteAll then e.note = opts.note end
            first = false
            g.spells[#g.spells + 1] = e
        end
    end
end

-- one rank only (rank = nil for spells without ranks)
local function One(g, spell, level, rank, note, optional)
    g.spells[#g.spells + 1] = { level = level, spell = spell, rank = rank, note = note, optional = optional }
end

local function Skip(g, level, spell, why, rank)
    g.skips[#g.skips + 1] = { level = level, spell = spell, rank = rank, why = why }
end

-- a skip line at each rank's level (the box only shows skips at the level they come up)
local function SkipRanks(g, spell, why, from, to)
    for rank, level in ipairs(RANKS[spell]) do
        if rank >= (from or 1) and rank <= (to or 99) then Skip(g, level, spell, why, rank) end
    end
end

local function New(key, name, spec, role)
    return { key = key, name = name, spec = spec, role = role, client = "Forever", source = "Wowhead",
             spells = {}, skips = {} }
end

-- Optional for every spec: the Call totem sets and Totemic Call (Wowhead's Enhancement page: useful, but
-- skippable to save gold), plus cheap utility none of the pages list.
local function Utility(g)
    One(g, "Call of the Elements", 20, nil, "Optional: drops a set of totems in one cast. Useful, but skippable to save gold", true)
    One(g, "Totemic Call", 22, nil, "Optional: useful, but skippable to save gold", true)
    One(g, "Call of the Ancestors", 30, nil, "Optional: a second totem set. Useful, but skippable to save gold", true)
    One(g, "Call of the Spirits", 40, nil, "Optional: a third totem set. Useful, but skippable to save gold", true)
    One(g, "Ancestral Spirit", 12, 1, "Optional: resurrection. Not on Wowhead's lists; one rank is enough while leveling", true)
end

-- the Optional-table spells Elemental and Restoration describe as rarely or never worth it
local function OptionalSkips(g)
    SkipRanks(g, "Frostbrand Weapon", "Weaker than your other imbues; situational in PvP")
    Skip(g, 24, "Frost Resistance Totem", "Rarely useful while leveling")
    Skip(g, 26, "Far Sight", "An exploration gimmick")
    Skip(g, 28, "Fire Resistance Totem", "Rarely useful while leveling")
    Skip(g, 30, "Nature Resistance Totem", "Rarely useful while leveling")
    Skip(g, 36, "Windwall Totem", "Almost never worth using")
end

--------------------------------------------------------------------------------
-- Enhancement
--------------------------------------------------------------------------------
do
    local g = New("enhancement", "Enhancement", "Enhancement")
    -- Wowhead's Mandatory table (up to the rank it gives)
    Add(g, "Earth Shock", { note = "Mandatory: finishes the mob. If mana runs short, stop using shocks" })
    Add(g, "Flame Shock", { note = "Mandatory: open pulls with it; in AoE put it on as many mobs as you can" })
    Add(g, "Lightning Shield", { note = "Mandatory: your most mana-efficient spell. Keep it up and refresh it between pulls" })
    Add(g, "Fire Nova", { note = "Mandatory: your only AoE. Needs the Call of Fire quest first; long cooldown, costly, lots of threat" })
    Add(g, "Strength of Earth Totem", { note = "Mandatory" })
    Add(g, "Windfury Weapon", { note = "Mandatory from 30" })
    One(g, "Windfury Totem", 32, 1, "Mandatory: rank 1 (Wowhead's table stops there)")
    One(g, "Poison Cleansing Totem", 22, nil, "Mandatory on Wowhead's list")
    One(g, "Disease Cleansing Totem", 38, nil, "Mandatory on Wowhead's list")
    -- from the page's text
    Add(g, "Rockbiter Weapon", { to = 4, note = "Your imbue until Windfury Weapon at 30. Big threat: you can tank while leveling" })
    One(g, "Lightning Bolt", 1, 1, "Pull opener; rank 1 is enough")
    One(g, "Earthbind Totem", 6, nil, "Kite, or get out of fights you don't want")
    One(g, "Ghost Wolf", 20, nil, "A massive help while leveling once a talent makes it instant and usable indoors")
    Utility(g)
    SkipRanks(g, "Rockbiter Weapon", "Windfury Weapon replaces it from 30", 5)
    SkipRanks(g, "Windfury Totem", "Wowhead's table stops at rank 1", 2)
    SkipRanks(g, "Lightning Bolt", "Pull only: rank 1 is enough", 2, 4)
    table.insert(CUI.LevelGuides.SHAMAN, g)
end

--------------------------------------------------------------------------------
-- Elemental
--------------------------------------------------------------------------------
do
    local g = New("elemental", "Elemental", "Elemental")
    -- Mandatory table
    Add(g, "Lightning Bolt", { to = 4, note = "Main damage spell" })
    Add(g, "Lightning Bolt", { from = 5, optional = true, note = "Optional: Wowhead says ranks above 4 can wait until 60, depending on how you play. Downranking loses less damage on Forever" })
    One(g, "Rockbiter Weapon", 1, 1, "Your imbue until Flametongue at 10")
    Add(g, "Earth Shock", { note = "Mandatory. Keep rank 1 on a bar as a cheap interrupt" })
    One(g, "Earthbind Totem", 6, nil, "Mandatory")
    Add(g, "Lightning Shield", { note = "Mandatory: keep it up until you talent Water Shield" })
    Add(g, "Flame Shock", { note = "Mandatory" })
    Add(g, "Strength of Earth Totem", { note = "Mandatory" })
    Add(g, "Searing Totem", { note = "Mandatory" })
    Add(g, "Flametongue Weapon", { note = "Mandatory: your imbue from 10 (better than Rockbiter; faster weapons gain more)" })
    Add(g, "Fire Nova", { note = "Mandatory: AoE" })
    One(g, "Tremor Totem", 18, nil, "Mandatory: breaks fear, charm and sleep")
    One(g, "Ghost Wolf", 20, nil, "Mandatory")
    Add(g, "Frost Shock", { note = "Mandatory" })
    Add(g, "Magma Totem", { note = "Mandatory: AoE" })
    One(g, "Astral Recall", 30, nil, "Mandatory")
    Add(g, "Chain Lightning", { note = "Mandatory: pack damage" })
    Add(g, "Windfury Totem", { note = "Mandatory: for melee in your group" })
    Add(g, "Grace of Air Totem", { note = "Mandatory" })
    -- on the Mandatory table, but only worth it with a very slow two-hander
    Add(g, "Windfury Weapon", { optional = true, note = "Optional: only with a very slow two-hander. Flametongue Weapon + Windfury Totem is better" })
    -- tips text
    One(g, "Stoneclaw Totem", 8, 1, "Optional: pulls the mob's attention off you", true)
    One(g, "Grounding Totem", 30, nil, "Optional: soaks an enemy spell", true)
    Utility(g)
    SkipRanks(g, "Rockbiter Weapon", "Weaker than your other imbues; Flametongue replaces it at 10", 2)
    OptionalSkips(g)
    table.insert(CUI.LevelGuides.SHAMAN, g)
end

--------------------------------------------------------------------------------
-- Restoration (key "heal" kept so saved choices still work)
--------------------------------------------------------------------------------
do
    local g = New("heal", "Restoration", "Restoration")
    -- Mandatory table
    Add(g, "Healing Wave", { note = "Main heal. Downrank to save mana: ranks differ little on Forever" })
    Add(g, "Lightning Bolt", { to = 4, note = "Main damage while leveling" })
    Add(g, "Lightning Bolt", { from = 5, optional = true, note = "Optional: Wowhead says ranks above 4 can wait until 60, depending on how you play" })
    One(g, "Rockbiter Weapon", 1, 1, "Your imbue until Flametongue at 10 (weaker than the others, and adds threat)")
    Add(g, "Earth Shock", { note = "Mandatory" })
    Add(g, "Strength of Earth Totem", { note = "Mandatory" })
    One(g, "Earthbind Totem", 6, nil, "Mandatory")
    Add(g, "Lightning Shield", { note = "Mandatory: keep it up until you talent Water Shield" })
    Add(g, "Searing Totem", { note = "Mandatory" })
    Add(g, "Flametongue Weapon", { note = "Mandatory: your imbue from 10" })
    Add(g, "Fire Nova", { note = "Mandatory: one of your two AoE damage spells" })
    One(g, "Tremor Totem", 18, nil, "Mandatory: breaks fear, charm and sleep")
    One(g, "Ghost Wolf", 20, nil, "Mandatory")
    Add(g, "Frost Shock", { note = "Mandatory" })
    Add(g, "Healing Stream Totem", { note = "Mandatory: weak early, better at higher ranks" })
    Add(g, "Magma Totem", { note = "Mandatory: your other AoE damage spell" })
    One(g, "Astral Recall", 30, nil, "Mandatory")
    Add(g, "Chain Lightning", { note = "Mandatory" })
    Add(g, "Windfury Totem", { note = "Mandatory: for melee in your group" })
    Add(g, "Chain Heal", { note = "Mandatory: your main group heal" })
    Add(g, "Grace of Air Totem", { note = "Mandatory" })
    Add(g, "Riptide", { note = "In Wowhead's rotations (not its tables): learned with Chain Heal at 40" })
    -- Optional table
    Add(g, "Lesser Healing Wave", { optional = true, note = "Optional: a fast emergency heal when a Healing Wave was started too late" })
    -- not on Wowhead's lists, but cheap and useful when healing groups
    Add(g, "Mana Spring Totem", { optional = true, note = "Optional: not on Wowhead's list; mana for you and other casters in groups" })
    One(g, "Cure Poison", 16, nil, "Optional: not on Wowhead's list; worth it if you heal dungeons", true)
    One(g, "Cure Disease", 22, nil, "Optional: not on Wowhead's list; worth it if you heal dungeons", true)
    One(g, "Stoneclaw Totem", 8, 1, "Optional: pulls the mob's attention off you", true)
    One(g, "Grounding Totem", 30, nil, "Optional: soaks an enemy spell", true)
    Utility(g)
    SkipRanks(g, "Rockbiter Weapon", "Weaker than your other imbues and adds threat; Flametongue replaces it at 10", 2)
    OptionalSkips(g)
    table.insert(CUI.LevelGuides.SHAMAN, g)
end

--------------------------------------------------------------------------------
-- Quick reference on the settings page for the loaded guide.
--------------------------------------------------------------------------------
local LEGACY_CASTER = { "Legacy points", "Talented (after Well Rested in the Adventure tree): talents from level 5, best for alts. Gourmand: Well Fed lasts up to 30 minutes instead of 15. Working Overtime: up to 20% chance of an extra profession level-up (weapon skills too)." }
local PROFS_CASTER = { "Professions", "Skinning + Leatherworking: spell power mail (Blue Dragonscale Helm, Ironfeather Leggings, Blue Dragon Mail set, Mystic Medium Armor Kit). Cooking for 5% XP food (level it with Fishing). Enchanting: relics and wizard oils, but costly. Alchemy + Herbalism or Engineering + Mining also work. Tailoring isn't recommended: its gear has no Nature damage." }

local TIPS = {
    earthwarden = {
        { "Threat", "Earth Shock (double threat) is your main threat button. Frost Shock if the target is immune or heavily resistant to nature, or fleeing." },
        { "Rotation", "Keep Lightning Shield up and Earth Shock on cooldown. Once you have Stormstrike (talent), use it on cooldown, then Earth Shock in its 20% nature bonus window. Use max-rank Earth Shock until you're safely ahead on threat, then downrank to save mana." },
        { "Weapon imbue", "Rockbiter at every level. It adds bonus threat to every auto-attack on top of normal damage threat. Never swap it out while tanking." },
        { "Pull", "Lightning Bolt. Rank 1 for fast trash pulls; max rank for packs, elites and bosses (every rank from 4 up casts in 3 seconds). Chain Lightning from 32 to tag 2-3 mobs." },
        { "Loose mob", "Earth Shock it. If two or more mobs are on the healer, drop Stoneclaw Totem, then put Stoneskin back once things settle." },
        { "Earth totem", "Stoneskin. Tremor instead on any pull with fear, charm or sleep. Strength of Earth only if another shaman has Stoneskin down." },
        { "Air totem", "Grace of Air from 42. Grounding on caster pulls at any level. Never Windfury Totem: it overwrites your Rockbiter." },
        { "Water totem", "Healing Stream; Mana Spring when you or the healer are low on mana." },
        { "Fire totem", "Searing on single targets. Magma or Fire Nova only on packs you already have threat on and with no crowd control, since they break sheep and sap. Fire Resistance in Blackrock Depths." },
        { "Self-heal", "Lesser Healing Wave in emergencies only. It's slow to cast while being hit, and it costs mana you need for shocks." },
    },
    enhancement = {
        { "Rotation, solo", "Pull with Flame Shock (or Lightning Bolt), Stormstrike if talented, Earth Shock to finish. Keep Lightning Shield up and refresh it between pulls. Short on mana: stop using shocks." },
        { "AoE", "Drop a fire totem, Flame Shock as many mobs as you can, then Fire Nova (needs the Call of Fire quest; long cooldown, costly, lots of threat)." },
        { "Tanking", "Rockbiter's threat lets Enhancement tank while leveling. Lightning Shield wears off quickly while tanking." },
        { "Escape", "Earthbind Totem to kite or leave a fight; Earthbound once you unlock it. Ghost Wolf becomes instant and usable indoors through talents." },
        { "Talents", "Wowhead gives no levels and its talent names are missing. Deep Enhancement early with the Ghost Wolf talent as soon as possible, then mana talents, then Restoration (hit and mana) or Elemental (Fire Nova damage, best for group leveling). Readers mention Improved Stormstrike, Spirit Weapons, Mindfulness, Water Shield and Mental Dexterity." },
        { "Totems", "Totems are for groups. A fire totem before Fire Nova. The Call totems and Totemic Call are optional." },
        { "Gear", "Almost every stat helps, so most drops are upgrades. Use a weapon close to your level: a new big weapon matters more than imbues. Readers note the page may lag recent changes (Intellect less important now, longer Stormstrike cooldown)." },
        { "Legacy points", "First 5 in Well Rested, which unlocks Talented (up to 5 extra talent points), then Thrill of Adventure (up to 5% health and mana back after a killing blow)." },
        { "Professions", "Leatherworking for filler gear until dungeon drops (buy leather or level Skinning). Enchanting for the Polished Driftwood Icon. Mining and Skinning for gold; Herbalism and Alchemy once you need raid consumables." },
        { "Camp buffs", "Chair (Skinning, 2% crit), Fish Bowl (Fishing, 8% stats), Mana Well (Alchemy, mana regen), Tent (Leatherworking, rested XP), Sharpening Wheel (Blacksmithing, Strength), Lodestone (Mining, attack power)." },
        { "Consumables", "Elixir of Minor Strength, Minor Mana Potion, Swiftness Potion, Minor Arcane Elixir, and your own food for the 5% XP buff." },
    },
    elemental = {
        { "Talents", "Spellhance (hybrid melee): Mindfulness, Water Shield and Tidal Focus early, then Mental Dexterity until 31 (26 with Legacy Points) and respec: Improved Stormstrike, Mental Quickness and Spirit Weapons, back into Restoration for Tidal Focus and Mindfulness, finish in Elemental. True Elemental (ranged): Elemental Alacrity by 28. Readers note Mental Dexterity was cut from 150% to 100%." },
        { "Weapon imbue", "Flametongue from 10; faster weapons gain more from it. Windfury Weapon only with a very slow two-hander: Flametongue + Windfury Totem is better. Rockbiter is weaker than the others." },
        { "Mana", "Downranking loses less damage on Forever, so use lower ranks to save mana. Keep Earth Shock rank 1 on a bar as a cheap interrupt." },
        { "Totems", "Stoneclaw pulls a mob's attention off you; Grounding soaks an enemy spell. Resistance totems and Windwall are rarely worth it." },
        { "Stats", "Spellhance: Intellect, spell power, Strength, Spirit; weapon DPS first for weapons. True Elemental: spell power, Intellect, Spirit; crit, hit and spell penetration are strong but rare." },
        LEGACY_CASTER, PROFS_CASTER,
        { "Camp buffs", "Camp Tent, Camp Chair, Incense Candle and Fish Bowl." },
        { "Consumables", "Always keep buff food up. Minor Wizard Oil (spell power, up to 2.5 hours), Mystic Medium Armor Kit (spell power and armor), Alchemy potions and elixirs." },
    },
    heal = {
        { "Healing", "Healing Wave, downranked to save mana (ranks differ little on Forever). Lesser Healing Wave when a Healing Wave was started too late. Chain Heal and Riptide from 40; Chain Heal is your main group heal." },
        { "Leveling", "Fire Nova and Magma Totem are your AoE damage. Lightning Bolt ranks above 4 can wait until 60." },
        { "Shields", "Lightning Shield until a talent unlocks Water Shield, then Water Shield." },
        { "Totems", "Healing Stream is weak early and gets better with ranks. Stoneclaw pulls a mob's attention off you; Grounding soaks an enemy spell." },
        { "Talents", "A simple, deep Restoration build. Wowhead gives no levels and the early talent names are missing from the page." },
        LEGACY_CASTER, PROFS_CASTER,
        { "Camp buffs", "Camp Tent (Leatherworking, rested XP), Camp Chair (Skinning, crit), Incense Candle (Herbalism, Intellect), Fish Bowl (Fishing, 8% stats; doesn't stack with Blessing of Kings)." },
        { "Consumables", "Buff food for XP. Minor Wizard Oil (spell power, up to 2.5 hours), Mystic Medium Armor Kit (chest, legs, hands, feet). Elixir of the Owl, Major Spellblasting Potion, Flask of Supreme Power." },
    },
}
for _, g in ipairs(CUI.LevelGuides.SHAMAN) do g.tips = TIPS[g.key] end

--------------------------------------------------------------------------------
-- Ranks the WoW Forever trainer doesn't sell (checked against its trainer list, game build 1.60.1):
-- quest rewards come from your class quests; tomes drop at 60.
--------------------------------------------------------------------------------
local NOT_TRAINER = {
    ["Stoneskin Totem:1"] = "Quest reward (class quest), not bought",
    ["Searing Totem:1"] = "Quest reward (class quest), not bought",
    ["Healing Stream Totem:1"] = "Quest reward (class quest), not bought",
    ["Healing Wave:10"] = "From a tome at 60, not the trainer",
    ["Flame Shock:6"] = "From a tome at 60, not the trainer",
    ["Strength of Earth Totem:5"] = "From a tome at 60, not the trainer",
    ["Grace of Air Totem:3"] = "From a tome at 60, not the trainer",
}
for _, g in ipairs(CUI.LevelGuides.SHAMAN) do
    g.client = "Forever"
    for _, e in ipairs(g.spells) do
        local why = NOT_TRAINER[e.spell .. ":" .. (e.rank or 1)]
        if why then e.note = e.note and (e.note .. ". " .. why) or why end
    end
end
