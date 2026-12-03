--------------------------------------------------------------------------------
-- Cys's UI - level-up spell guides: Hunter (WoW Forever)
--
-- Built from Wowhead's WoW Forever leveling guides (patch 1.60.1): Beast Mastery, Marksmanship and
-- Survival. All three share one buy list on Wowhead; the specs differ in notes, rotation and talents.
-- Wowhead's table runs some rows together: Concussive Shot's extra "ranks" (18-54) are really the levels
-- of Multi-Shot, Aspect of the Cheetah, Rapid Fire, Frost Trap, Feign Death and Explosive Trap, and Track
-- Beasts' (4-32) are Aspect of the Monkey, Track Humanoids, Eagle Eye and Flare. They are split back out
-- here using Classic's levels.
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
CUI.LevelGuides.HUNTER = CUI.LevelGuides.HUNTER or {}

-- Rank levels from Wowhead's Forever table (Classic's match). Trueshot Aura: rank 1 from
-- the talent (~30), trained ranks 2-5 at 32 / 40 / 50 / 60 (Wowhead's Forever ability list, 3 Dec 2026).
local RANKS = {
    ["Raptor Strike"]      = { 1, 8, 16, 24, 32, 40, 48, 56 },
    ["Serpent Sting"]      = { 4, 10, 18, 26, 34, 42, 50, 58 },
    ["Hunter's Mark"]      = { 6, 22, 40, 58 },
    ["Arcane Shot"]        = { 6, 12, 20, 28, 36, 44, 52, 60 },
    ["Aspect of the Hawk"] = { 10, 18, 28, 38, 48, 58 },
    ["Mend Pet"]           = { 12, 20, 28, 36, 44, 52, 60 },
    ["Wing Clip"]          = { 12, 38, 60 },
    ["Immolation Trap"]    = { 16, 26, 36, 46, 56 },
    ["Mongoose Bite"]      = { 16, 30, 44, 58 },
    ["Aimed Shot"]         = { 20, 28, 36, 44, 52, 60 },
    ["Freezing Trap"]      = { 20, 40, 60 },
    ["Trueshot Aura"]      = { 30, 32, 40, 50, 60 },
    ["Explosive Trap"]     = { 34, 44, 54 },
    ["Volley"]             = { 40, 50, 58 },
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
-- a talent spell: rank 1 comes from the talent, the trainer sells the higher ranks once you have it
local function Talent(g, spell, note)
    for rank, level in ipairs(RANKS[spell]) do
        if rank > 1 then g.spells[#g.spells + 1] = { level = level, spell = spell, rank = rank, talent = true, note = rank == 2 and note or nil } end
    end
end

local function One(g, spell, level, rank, note, optional)
    g.spells[#g.spells + 1] = { level = level, spell = spell, rank = rank, note = note, optional = optional }
end

local function Skip(g, level, spell, why, rank)
    g.skips[#g.skips + 1] = { level = level, spell = spell, rank = rank, why = why }
end

local function New(key, name, spec, role)
    return { key = key, name = name, spec = spec, role = role, client = "Forever", source = "Wowhead",
             spells = {}, skips = {} }
end

-- The one Wowhead buy list. `melee` = Survival, whose melee spells are part of the rotation.
local function Shared(g, melee)
    -- mandatory: core damage and kiting
    Add(g, "Raptor Strike", { note = melee and "Melee rotation: queue it when you run in" or "Melee hit for when a mob reaches you" })
    Add(g, "Serpent Sting", { note = "Keep it on your target" })
    Add(g, "Hunter's Mark", { note = "Keep it on your target (priority targets on packs)" })
    Add(g, "Arcane Shot", { note = "Instant damage; every third rotation once you have Summon Hawk" })
    One(g, "Concussive Shot", 8, nil, "Slow for kiting")
    Add(g, "Aspect of the Hawk", { note = "Your main aspect: ranged attack power" })
    Add(g, "Mend Pet", { note = "Keep your pet alive: it does your tanking" })
    Add(g, "Wing Clip", { note = "Slow a mob in melee so you can get back to range" })
    Add(g, "Immolation Trap", { note = melee and "Part of your melee rotation" or "Fire damage over time on the mob your pet holds" })
    Add(g, "Mongoose Bite", { note = melee and "Melee rotation" or "Hits after you dodge" })
    One(g, "Multi-Shot", 18, nil, "Hits 3 targets; one rank on Forever, shares a cooldown with Aimed Shot")
    Add(g, "Aimed Shot", { note = "Baseline on Forever; shares a cooldown with Multi-Shot" })
    Add(g, "Freezing Trap", { note = "Crowd control for the extra mob" })
    One(g, "Aspect of the Cheetah", 20, nil, "Run speed between pulls; your mount until 40")
    One(g, "Rapid Fire", 26, nil, "Damage cooldown")
    One(g, "Frost Trap", 28, nil, "Slows everything in the area for kiting")
    One(g, "Feign Death", 30, nil, "Drop aggro or escape a fight gone wrong")
    Talent(g, "Trueshot Aura", "Attack power aura (rank 1 is a talent)")
    Add(g, "Explosive Trap", { note = "AoE: run in and drop it on packs (skip it when low on mana)" })
    Add(g, "Volley", { note = "AoE: channel it for its full duration on packs" })
    -- optional: Wowhead says skip these to save gold
    One(g, "Track Beasts", 1, nil, "Optional: beasts are the most common mobs", true)
    One(g, "Aspect of the Monkey", 4, nil, "Optional: extra dodge for early levels and emergency melee", true)
    One(g, "Track Humanoids", 10, nil, "Optional: find humanoid targets and spot enemy players", true)
    One(g, "Eagle Eye", 14, nil, "Optional: scout for mobs or objects", true)
    One(g, "Flare", 32, nil, "Optional: skip to save gold", true)
    -- not on Wowhead's buy list
    Skip(g, 12, "Distracting Shot", "your pet holds aggro")
    Skip(g, 14, "Scare Beast", "Freezing Trap does the job")
    Skip(g, 20, "Disengage", "rarely needed while your pet tanks")
    Skip(g, 22, "Scorpid Sting", "Serpent Sting is the sting to keep up")
    Skip(g, 24, "Beast Lore", "only shows pet info")
    Skip(g, 36, "Viper Sting", "mostly PvP")
    Skip(g, 40, "Aspect of the Pack", "Cheetah is enough solo, and you have a mount at 40")
    Skip(g, 46, "Aspect of the Wild", "only for nature-heavy fights")
end

--------------------------------------------------------------------------------
-- Beast Mastery: Wowhead's recommended leveling spec; the pet takes the damage and holds aggro.
--------------------------------------------------------------------------------
do
    local g = New("beastmastery", "Beast Mastery", "Beast Mastery")
    Shared(g)
    table.insert(CUI.LevelGuides.HUNTER, g)
end

--------------------------------------------------------------------------------
-- Marksmanship: viable, but Wowhead calls Beast Mastery probably stronger for leveling.
--------------------------------------------------------------------------------
do
    local g = New("marksmanship", "Marksmanship", "Marksmanship")
    Shared(g)
    table.insert(CUI.LevelGuides.HUNTER, g)
end

--------------------------------------------------------------------------------
-- Survival: melee weaving; Wowhead says play Beast Mastery until 32.
--------------------------------------------------------------------------------
do
    local g = New("survival", "Survival", "Survival")
    Shared(g, true)
    table.insert(CUI.LevelGuides.HUNTER, g)
end

--------------------------------------------------------------------------------
-- Quick reference on the settings page for the loaded guide.
--------------------------------------------------------------------------------
local PETS = { "Pets", "Cat or Raptor (1.1x damage; Claw, Bite, Dash) or Carrion Bird (1.0x; Demoralizing Screech). About every 10 levels, tame a pet with higher Claw/Bite, use it until learned, then train your own pet. Claw: Clattering Crawler, Shore Crawler, Black Bear Patriarch, Den Mother. Keep it fed." }
local PROFS = { "Professions", "Skinning + Leatherworking (Dark Leather Boots, Trapper's Leather Belt). Engineering needs Mining: swap Skinning for it later." }
local LEGACY = { "Legacy points", "Thrill of Adventure and Talented for faster leveling, Gourmand for longer XP food, Bountiful Harvest for gold." }
local AOE = { "AoE", "Before 40: Hunter's Mark on priority targets, Multi-Shot, Explosive Trap (run in), Arcane Shot. From 40: Multi-Shot on 4 or fewer, Explosive Trap if mana allows, then Volley for its full duration." }

local TIPS = {
    beastmastery = {
        { "Single target", "Hunter's Mark, Serpent Sting, Summon Hawk (if talented), Arcane Shot (every third rotation with Hawk), Aimed Shot." },
        AOE,
        { "Talents", "Beast Mastery top to bottom, then Marksmanship. First rows: Pathfinding, Improved Revive Pet or Endurance Training. Rapid Killing can go elsewhere. Avoid Lone Wolf." },
        PETS, PROFS, LEGACY,
    },
    marksmanship = {
        { "Note", "Viable, but Wowhead says Beast Mastery is probably the stronger leveling spec." },
        { "Single target", "Hunter's Mark, Serpent Sting, Summon Hawk (if talented), Arcane Shot (every third rotation with Hawk), Aimed Shot. Save Sniper Shot for 60: long cast, heavy mana." },
        AOE,
        { "Talents", "Efficiency once you reach the fourth row. Improved Arcane Shot last. Unleashed Fury optional. Sniper Shot at 60 only. No Lone Wolf: your pet tanks." },
        PETS, PROFS, LEGACY,
    },
    survival = {
        { "Note", "Weakest spec for the first 30 levels (no Strider Kick or Expose Prey yet): play Beast Mastery until 32." },
        { "Single target", "Keep Hunter's Mark and Serpent Sting up, Arcane Shot (every third with Hawk), Multi-Shot at range. Run in: Raptor Strike, Mongoose Bite, Immolation Trap, Strider Kick. Run back out and repeat." },
        AOE,
        { "Talents", "Survival top to bottom, Strider Kick as soon as it unlocks at 30. Then Beast Mastery to Summon Hawk, last points in Marksmanship." },
        { "Consumables", "Superior Frenzy Potion, Major Healing Potion, Solid/Dense Sharpening Stone or Frost Oil, Jungle Stew, Swiftstrike Steak." },
        PETS, PROFS, LEGACY,
    },
}
for _, g in ipairs(CUI.LevelGuides.HUNTER) do g.tips = TIPS[g.key] end
