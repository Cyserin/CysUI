--------------------------------------------------------------------------------
-- Cys's UI - level-up spell guides: Rogue (WoW Forever)
--
-- Built from Wowhead's WoW Forever Rogue leveling guides (patch 1.60.1): Assassination, Combat and Subtlety.
-- All three pages have a Mandatory and an Optional table with every rank; none of them skips ranks, they only
-- say the optional spells can wait to save gold. What differs per spec is which table a spell sits in:
--   Assassination: Gouge, Distract, Cheap Shot, Blind, Garrote and Ambush are optional.
--   Combat: Garrote and Ambush are optional.
--   Subtlety: Garrote and Ambush are mandatory (Sub respecs into Ambush at 18).
-- Shank (new on Forever, 24 / 44) is only in the Combat and Subtlety text ("keep it on cooldown"), not in a
-- table. Mutilate higher ranks: rank levels from Forever client data (metabot.gg), rank 1 = the talent.
-- Poisons are a secondary skill on Forever (class quest at 20), so they are tips, not trainer spells.
-- Same fields as GuideShaman.lua:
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
CUI.LevelGuides.ROGUE = CUI.LevelGuides.ROGUE or {}

-- Rank levels from Wowhead's Forever tables (the same on all three pages). Shank and Mutilate from Forever
-- client data. Mutilate rank 1 comes from the talent (~30); ranks 2-4 at 40 / 50 / 60 are an estimate of
-- the rank numbers (the trainer scan fixes the levels).
local RANKS = {
    ["Stealth"]         = { 1, 20, 40, 60 },
    ["Sinister Strike"] = { 1, 6, 14, 22, 30, 38, 46, 54 },
    ["Eviscerate"]      = { 1, 8, 16, 24, 32, 40, 48, 56, 60 },
    ["Backstab"]        = { 4, 12, 20, 28, 36, 44, 52, 60 },
    ["Gouge"]           = { 6, 18, 32, 46, 60 },
    ["Slice and Dice"]  = { 10, 42 },
    ["Sprint"]          = { 10, 34, 58 },
    ["Sap"]             = { 10, 28, 48 },
    ["Kick"]            = { 12, 26, 42, 58 },
    ["Expose Armor"]    = { 14, 26, 36, 46, 56 },
    ["Garrote"]         = { 14, 22, 30, 38, 46, 54 },
    ["Feint"]           = { 16, 28, 40, 52, 60 },
    ["Ambush"]          = { 18, 26, 34, 42, 50, 58 },
    ["Rupture"]         = { 20, 28, 36, 44, 52, 60 },
    ["Vanish"]          = { 22, 42 },
    ["Shank"]           = { 24, 44 },
    ["Kidney Shot"]     = { 30, 50 },
    ["Mutilate"]        = { 30, 40, 50, 60 },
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

-- higher ranks of a talent spell (rank 1 comes from the talent itself)
local function Talent(g, spell)
    for rank, level in ipairs(RANKS[spell]) do
        if rank > 1 then g.spells[#g.spells + 1] = { level = level, spell = spell, rank = rank, talent = true } end
    end
end

local function Skip(g, level, spell, why, rank)
    g.skips[#g.skips + 1] = { level = level, spell = spell, rank = rank, why = why }
end

local function New(key, name, spec, role)
    return { key = key, name = name, spec = spec, role = role, client = "Forever", source = "Wowhead",
             spells = {}, skips = {} }
end

-- shared by all three specs (mandatory on every page)
local function Core(g)
    Add(g, "Sinister Strike", { note = "Main combo point builder" })
    Add(g, "Eviscerate", { note = "Main finisher" })
    Add(g, "Stealth", { note = "Opens every pull" })
    One(g, "Evasion", 8, nil, "Survive a bad pull")
    Add(g, "Slice and Dice", { note = "Finisher when more mobs are coming" })
    Add(g, "Sprint", { note = "Escape and travel" })
    Add(g, "Sap", { note = "Crowd control: take one mob out of a pull" })
    Add(g, "Kick", { note = "Interrupt casters" })
    Add(g, "Vanish", { note = "Escape a pull gone wrong" })
    Add(g, "Kidney Shot", { note = "Stun finisher" })
end

-- optional on every page: can wait to save gold
local function Optional(g)
    One(g, "Pick Pocket", 4, nil, "Optional: extra gold from humanoids", true)
    Add(g, "Backstab", { optional = true, note = "Optional: can wait to save gold" })
    Add(g, "Expose Armor", { optional = true, note = "Optional: can wait to save gold" })
    Add(g, "Feint", { optional = true, note = "Optional: mostly for groups" })
    Add(g, "Rupture", { optional = true, note = "Optional: mobs die before it pays off while leveling" })
    One(g, "Detect Traps", 24, nil, "Optional: dungeon utility", true)
    One(g, "Disarm Trap", 30, nil, "Optional: dungeon utility", true)
end

--------------------------------------------------------------------------------
-- Assassination
--------------------------------------------------------------------------------
do
    local g = New("assassination", "Assassination", "Assassination")
    Core(g)
    Talent(g, "Mutilate")
    Optional(g)
    Add(g, "Ambush", { optional = true, note = "Optional on Wowhead's table, but its rotation opens with Ambush" })
    Add(g, "Garrote", { optional = true, note = "Optional: can wait to save gold" })
    Add(g, "Gouge", { optional = true, note = "Optional: can wait to save gold" })
    One(g, "Distract", 22, nil, "Optional", true)
    One(g, "Cheap Shot", 26, nil, "Optional: stun opener", true)
    One(g, "Blind", 34, nil, "Optional: crowd control for a bad pull", true)
    Add(g, "Shank", { optional = true, note = "Optional: not on Wowhead's Assassination page; Combat and Subtlety keep it on cooldown for free Energy" })
    table.insert(CUI.LevelGuides.ROGUE, g)
end

--------------------------------------------------------------------------------
-- Combat
--------------------------------------------------------------------------------
do
    local g = New("combat", "Combat", "Combat")
    Core(g)
    Add(g, "Gouge", { note = "Mandatory on Wowhead's Combat list" })
    One(g, "Distract", 22, nil, "Mandatory on Wowhead's Combat list")
    One(g, "Cheap Shot", 26, nil, "Opener: 2 combo points")
    One(g, "Blind", 34, nil, "Crowd control for a bad pull")
    Add(g, "Shank", { note = "Keep it on cooldown for the free Energy (don't overcap)" })
    Optional(g)
    Add(g, "Ambush", { optional = true, note = "Optional: Combat opens with Cheap Shot" })
    Add(g, "Garrote", { optional = true, note = "Optional: can wait to save gold" })
    table.insert(CUI.LevelGuides.ROGUE, g)
end

--------------------------------------------------------------------------------
-- Subtlety
--------------------------------------------------------------------------------
do
    local g = New("subtlety", "Subtlety", "Subtlety")
    Core(g)
    Add(g, "Ambush", { note = "Core opener: Subtlety's talents build around it from 18" })
    Add(g, "Garrote", { note = "Mandatory on Wowhead's Subtlety list" })
    Add(g, "Gouge", { note = "Mandatory on Wowhead's Subtlety list" })
    One(g, "Distract", 22, nil, "Mandatory on Wowhead's Subtlety list")
    One(g, "Cheap Shot", 26, nil, "Stun opener")
    One(g, "Blind", 34, nil, "Crowd control for a bad pull")
    Add(g, "Shank", { note = "Keep it on cooldown for the free Energy" })
    Optional(g)
    table.insert(CUI.LevelGuides.ROGUE, g)
end

--------------------------------------------------------------------------------
-- Quick reference on the settings page for the loaded guide.
--------------------------------------------------------------------------------
local POISONS = { "Poisons", "From 20, after the class quest (Klaven's Tower / Mission: Possible But Not Probable), which also gives Thistle Tea. Instant Poison on both weapons while leveling; Deadly is hard to stack. Crippling stops runners and chain pulls; Mind-numbing slows casters." }
local PROFS = { "Professions", "Skinning + Leatherworking for gear, or any two of Mining, Skinning and Herbalism for gold (spells, bags, the 40 mount). Keep Lockpicking up for locked chests." }
local CAMP = { "Camp buffs", "Camp Chair (crit), Sharpening Wheel (Strength), Lodestone (melee Attack Power)." }
local CONS = { "Consumables", "Elixir of Minor Agility, Coyote Steak, Thistle Tea for burst Energy, Instant Poison, Coarse Sharpening Stone. Quest gear: Pyrewood Signet Ring (The Horn of Xelthos, lasts to the late 30s) and Ruby-Adorned Blade (The Eye of Bhossca)." }
local LEGACY = { "Legacy points", "Talented is best (talents from 5) but needs 5 points in Well Rested. Thrill of Adventure on a first character (health back after kills). Gourmand is an honorable mention." }

local TIPS = {
    assassination = {
        { "Leveling", "Open with Ambush, Sinister Strike (Mutilate once you have it), Eviscerate when the mob is nearly dead, Slice and Dice when another mob is next." },
        { "Talents", "First 4 points in Efficient Strikes and Remorseless Attacks. At 30, respec into Mutilate / Venom and the early poison talents, then Opportunity and Puncturing Wounds." },
        POISONS, PROFS, CAMP, CONS, LEGACY,
    },
    combat = {
        { "Leveling", "Open with Cheap Shot (2 combo points), Sinister Strike, Riposte whenever it lights up (off the global cooldown, cheap, 6 s disarm), Shank on cooldown, Eviscerate to finish." },
        { "Talents", "First 4 points in Efficient Strikes and Remorseless Attacks. At 20, respec toward Riposte, then 2 points back into Remorseless Attacks. Lightning Reflexes and Deflection for early damage reduction; Blade Flurry early with Talented." },
        POISONS, PROFS, CAMP, CONS, LEGACY,
    },
    subtlety = {
        { "Leveling", "Open with Ambush from Stealth, Sinister Strike, Shank on cooldown, Eviscerate to finish." },
        { "Talents", "First 4 points in Efficient Strikes and Remorseless Attacks (like Combat). At 18, once you have Ambush, respec into the talents that boost Ambush." },
        POISONS, PROFS, CAMP, CONS, LEGACY,
    },
}
for _, g in ipairs(CUI.LevelGuides.ROGUE) do g.tips = TIPS[g.key] end
