--------------------------------------------------------------------------------
-- Cys's UI - level-up spell guides: Mage (WoW Forever)
--
-- Built from Wowhead's WoW Forever Mage guides (patch 1.60.1): the Arcane and Fire leveling guides, which
-- share one spell table, and the Frost overview, which has no buy list (its list here is the shared table
-- with Frostbolt as the filler).
-- Wowhead's table drops some names: the bare "Remove Lesser Curse", "Blizzard", "Pyroblast" / "Frost Blast"
-- links above it are the unnamed rows in order (20; 20 28-60; 24 30-54 / 24 36-48), and the unnamed 12
-- row (24/36/48/60) is Dampen Magic (Classic's levels match). Arcane Missiles' "58, 56" is read as 48, 56.
-- Teleports, portals and Flamestrike are not in the table; their levels are Classic's / the guide text.
-- Same fields as GuideShaman.lua:
--   level    = the level the rank can be trained
--   buyAt    = (optional) the level it is actually worth buying, when later than `level`
--   note     = (optional) the reason shown on hover
--   optional = (optional) true when it is only worth it for some playstyles
--   talent   = (optional) a higher rank of a talent spell; only counts once you have the talent
--   faction  = (optional) "Horde" / "Alliance": only listed for that faction
-- The levels are a fallback: once you open your class trainer (or /cuiscan there), the trainer's real
-- levels are used instead.
--------------------------------------------------------------------------------
local CUI = CysUI
CUI.LevelGuides = CUI.LevelGuides or {}
CUI.LevelGuides.MAGE = CUI.LevelGuides.MAGE or {}

-- Rank levels from Wowhead's Forever table. Checked against Wowhead's Forever ability list (3 Dec 2026),
-- which gives Pyroblast's trained ranks 2-8 at 24-60. Still estimates: Remove Lesser Curse (20 on Wowhead,
-- 18 in Classic) and the talent spells' first ranks (placeholders: the talent teaches them).
local RANKS = {
    ["Fireball"]           = { 1, 6, 12, 18, 24, 30, 36, 42, 48, 54, 60 },
    ["Frost Armor"]        = { 1, 10, 20 },
    ["Arcane Intellect"]   = { 1, 14, 28, 42, 56 },
    ["Conjure Water"]      = { 4, 10, 20, 30, 40, 50, 60 },
    ["Frostbolt"]          = { 4, 8, 14, 20, 26, 32, 38, 44, 50, 56, 60 },
    ["Conjure Food"]       = { 6, 12, 22, 32, 42, 52, 60 },
    ["Fire Blast"]         = { 6, 14, 22, 30, 38, 46, 54 },
    ["Arcane Missiles"]    = { 8, 16, 24, 32, 40, 48, 56 },
    ["Polymorph"]          = { 8, 20, 40, 60 },
    ["Frost Nova"]         = { 10, 26, 40, 54 },
    ["Arcane Explosion"]   = { 14, 22, 30, 38, 46, 54 },
    ["Blizzard"]           = { 20, 28, 36, 44, 52, 60 },
    ["Arcane Blast"]       = { 20, 30, 40, 50, 60 },
    ["Arcane Wrath"]       = { 25, 36, 48, 60 },
    ["Pyroblast"]          = { 20, 24, 30, 36, 42, 48, 54, 60 },
    ["Frost Blast"]        = { 24, 36, 48 },
    ["Cone of Cold"]       = { 26, 34, 42, 50, 58 },
    ["Ice Armor"]          = { 30, 40, 50, 60 },
    ["Mage Armor"]         = { 34, 46, 58 },
    ["Flamestrike"]        = { 16, 24, 32, 40, 48, 56 },
    ["Dampen Magic"]       = { 12, 24, 36, 48, 60 },
    ["Amplify Magic"]      = { 18, 30, 42, 54 },
    ["Mana Shield"]        = { 20, 28, 36, 44, 52, 60 },
    ["Fire Ward"]          = { 20, 30, 40, 50, 60 },
    ["Frost Ward"]         = { 22, 32, 42, 52, 60 },
    ["Scorch"]             = { 22, 28, 34, 40, 46, 52, 58 },
}

-- every rank (opts.from / opts.to limit the range; the note goes on the first rank listed)
local function Add(g, spell, opts)
    opts = opts or {}
    local first = true
    for rank, level in ipairs(RANKS[spell]) do
        if (not opts.from or rank >= opts.from) and (not opts.to or rank <= opts.to) then
            local e = { level = level, spell = spell, rank = rank, optional = opts.optional }
            if first or opts.noteAll then e.note = opts.note end
            first = false
            g.spells[#g.spells + 1] = e
        end
    end
end

-- one rank only (rank = nil for spells without ranks)
local function One(g, spell, level, rank, note, optional, faction)
    g.spells[#g.spells + 1] = { level = level, spell = spell, rank = rank, note = note, optional = optional, faction = faction }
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

-- The shared Wowhead table. spec = "arcane", "fire" or "frost".
local function Shared(g, spec)
    -- mandatory
    if spec == "fire" then
        Add(g, "Fireball", { note = "Your filler between Pyroblasts" })
    else
        Skip(g, 6, "Fireball", spec == "arcane" and "not on Wowhead's Arcane list: Frostbolt and Arcane spells do the work"
                                                 or "Frostbolt is your filler", 2)
    end
    Add(g, "Frostbolt", { note = spec == "frost" and "Your filler, and it slows the mob"
                                                  or "Slow a dangerous mob before your main damage spells" })
    Add(g, "Frost Armor", { note = "Armor buff until Ice Armor at 30" })
    Add(g, "Arcane Intellect", { note = "Keep it on yourself and the group" })
    Add(g, "Conjure Water", { note = "Free drinks: you drink a lot while leveling" })
    Add(g, "Conjure Food", { note = "Free food" })
    Add(g, "Fire Blast", { note = spec == "fire" and "Guarantees a Heating Up stack" or "Instant damage to finish a mob" })
    Add(g, "Arcane Missiles", { note = spec == "arcane" and "Core spell: rank 3 at 24 is part of the talent plan; use it when Missile Barrage procs"
                                                        or "Use it when Missile Barrage procs" })
    Add(g, "Polymorph", { note = "Crowd control: Frost Nova, then Polymorph the extra mob" })
    Add(g, "Frost Nova", { note = "Root mobs to get away (or for Ice Lance on frozen targets)" })
    Add(g, "Arcane Explosion", { note = "AoE: usually your best AoE spell" })
    One(g, "Blink", 20, nil, "Escape")
    One(g, "Evocation", 20, nil, "Use it on cooldown when low on mana")
    One(g, "Remove Lesser Curse", 20, nil, "Removes curses (Wowhead lists it at 20)")
    Add(g, "Blizzard", { note = "AoE channel" })
    One(g, "Counterspell", 24, nil, "Interrupt")
    Add(g, "Frost Blast", { note = "New Forever spell on Wowhead's list" })
    Add(g, "Cone of Cold", { note = "AoE slow for kiting" })
    One(g, "Conjure Mana Agate", 28, nil, "Mana gem: its own cooldown, separate from potions")
    One(g, "Conjure Mana Jade", 38, nil, "Mana gem upgrade")
    One(g, "Conjure Mana Citrine", 48, nil, "Mana gem upgrade")
    One(g, "Conjure Mana Ruby", 58, nil, "Mana gem upgrade")
    Add(g, "Ice Armor", { note = "Replaces Frost Armor at 30; Wowhead says switch to Mage Armor at 34 (less drinking)" })
    Add(g, "Mage Armor", { note = "Switch to it at 34: less drinking" })
    -- talent spells: their higher ranks only show once you have the talent
    Talent(g, "Arcane Blast")
    Talent(g, "Arcane Wrath")
    Talent(g, "Pyroblast")
    -- teleports: buy them early (not in Wowhead's table)
    One(g, "Teleport: Orgrimmar", 20, nil, "Buy teleports early", nil, "Horde")
    One(g, "Teleport: Undercity", 20, nil, "Buy teleports early", nil, "Horde")
    One(g, "Teleport: Thunder Bluff", 30, nil, "Buy teleports early", nil, "Horde")
    One(g, "Teleport: Stormwind", 20, nil, "Buy teleports early", nil, "Alliance")
    One(g, "Teleport: Ironforge", 20, nil, "Buy teleports early", nil, "Alliance")
    One(g, "Teleport: Darnassus", 30, nil, "Buy teleports early", nil, "Alliance")
    -- optional: Wowhead says skip these to save gold
    if spec == "fire" then
        Add(g, "Flamestrike", { optional = true, note = "Optional: not in Wowhead's table, but the Fire AoE rotation pre-casts it" })
    else
        Skip(g, 16, "Flamestrike", "Arcane Explosion and Blizzard are your AoE")
    end
    Add(g, "Scorch", { optional = true, note = spec == "fire" and "Optional: Wowhead uses it on long fights (bosses)" or "Optional: skip to save gold" })
    Add(g, "Mana Shield", { optional = true, note = "Optional: skip to save gold" })
    Add(g, "Dampen Magic", { optional = true, note = "Optional: skip to save gold" })
    One(g, "Slow Fall", 12, nil, "Optional: skip to save gold", true)
    Add(g, "Amplify Magic", { optional = true, note = "Optional: skip to save gold" })
    Add(g, "Fire Ward", { optional = true, note = "Optional: for fire-heavy mobs" })
    Add(g, "Frost Ward", { optional = true, note = "Optional: for frost-heavy mobs" })
    One(g, "Portal: Orgrimmar", 40, nil, "Optional: you can sell portals to other players", true, "Horde")
    One(g, "Portal: Undercity", 40, nil, "Optional: you can sell portals to other players", true, "Horde")
    One(g, "Portal: Thunder Bluff", 50, nil, "Optional: you can sell portals to other players", true, "Horde")
    One(g, "Portal: Stormwind", 40, nil, "Optional: you can sell portals to other players", true, "Alliance")
    One(g, "Portal: Ironforge", 40, nil, "Optional: you can sell portals to other players", true, "Alliance")
    One(g, "Portal: Darnassus", 50, nil, "Optional: you can sell portals to other players", true, "Alliance")
end

do
    local g = New("arcane", "Arcane", "Arcane")
    Shared(g, "arcane")
    table.insert(CUI.LevelGuides.MAGE, g)
end

do
    local g = New("fire", "Fire", "Fire")
    Shared(g, "fire")
    table.insert(CUI.LevelGuides.MAGE, g)
end

do
    local g = New("frost", "Frost", "Frost")
    Shared(g, "frost")
    table.insert(CUI.LevelGuides.MAGE, g)
end

--------------------------------------------------------------------------------
-- Quick reference on the settings page for the loaded guide.
--------------------------------------------------------------------------------
local PROFS = { "Professions", "Leatherworking for the Camp Tent (rested XP, Wowhead's top camp pick). Tailoring + Enchanting for gear; Herbalism, Mining or Skinning for gold. Camp buffs after the Tent: Faction Banner, Mana Well, Incense Candle (not with Arcane Intellect)." }
local LEGACY = { "Legacy points", "Thrill of Adventure for fast questing, Well Rested to reach Talented earlier, Bountiful Harvest for gold, Working Overtime for professions." }
local PLAY = { "Leveling", "Get a wand early: it finishes mobs without mana. Evocation on cooldown when low. Frost Nova + Polymorph for an extra mob. Well Fed food gives +5% kill XP." }
local CONS = { "Consumables", "Spell power elixirs for damage, Mageblood for less drinking. Wizard Oil stacks with Mage scrolls. Mana gems have their own cooldown. Carry Healing and Mana Potions." }

local TIPS = {
    arcane = {
        { "Talents", "2 Wand Specialization, 1 Precision, Improved Channeling, Missile Barrage, Arcane Subtlety. 21: Arcane Blast. 24: rest of Improved Channeling. 26: Arcane Wrath. Then Arcane Concentration + Meditation, 2nd Precision (27 or 32), damage/crit, Fire's Accelerant + Incineration, Arcane Power, Arcane Geometry, Improved Fire Blast." },
        PLAY, CONS, PROFS, LEGACY,
    },
    fire = {
        { "Single target", "Pyroblast at 3 Heating Up stacks, Fire Blast, Arcane Missiles when it procs, Fireball. Pre-cast Pyroblast on the pull; Scorch on long fights." },
        { "AoE", "Pre-cast Flamestrike (if threat allows), Cone of Cold to kite, then Arcane Explosion." },
        { "Talents", "Accelerant first. Improved Fire Blast + Incineration once you have Heating Up and Pyroblast. Then Arcane: Improved Channeling, Missile Barrage, Arcane Subtlety. Then crit/damage, then Arcane Concentration + Meditation." },
        PLAY, CONS, PROFS, LEGACY,
    },
    frost = {
        { "Note", "Wowhead's Frost page is a max-level overview with no buy list or leveling talents; this list is the shared Mage table with Frostbolt as your filler." },
        { "Rotation", "Fingers of Frost procs + Ice Lance for burst (Ice Lance hits frozen targets hard: Frost Nova, Frostbite). Stack Winter's Chill before Cone of Cold. Ice Barrier is a damage buff to keep up." },
        PLAY, CONS, PROFS, LEGACY,
    },
}
for _, g in ipairs(CUI.LevelGuides.MAGE) do g.tips = TIPS[g.key] end
