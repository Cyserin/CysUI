--------------------------------------------------------------------------------
-- Cys's UI - level-up spell guides: Warrior (WoW Forever)
--
-- Built from Wowhead's WoW Forever Warrior leveling guides: Arms, Fury and Protection (tank).
-- Wowhead's tables are thin (Arms' rank levels are garbled, Fury lists only 8 spells), so:
--   * rank levels come from metabot.gg's Forever trainer list (Slam at 20, Victory Rush at 20,
--     Tactical Mastery at 14 are the Forever changes),
--   * spells the guides only use in their rotations (Execute, Whirlwind, Bloodrage, Berserker Rage ...)
--     are on the list for the spec that uses them; anything no guide mentions is optional.
--   Arms:        Mortal Strike talent ranks, Recklessness, Slam only with Improved Slam.
--   Fury:        Bloodthirst talent ranks, Pummel rank 1 only, Thunder Clap 3+ / Cleave 2+ optional.
--   Protection:  Revenge, Shield Block, Taunt, Shield Slam talent ranks; Overpower, Slam, Pummel optional.
-- Stances come from class quests (Defensive at 10, Berserker at 30), so they are in the tips.
-- Same fields as GuideWarlock.lua (level, buyAt, note, optional, talent).
--------------------------------------------------------------------------------
local CUI = CysUI
CUI.LevelGuides = CUI.LevelGuides or {}
CUI.LevelGuides.WARRIOR = CUI.LevelGuides.WARRIOR or {}

-- metabot.gg Forever trainer levels
local RANKS = {
    ["Battle Shout"]       = { 1, 12, 22, 32, 42, 52, 60 },
    ["Heroic Strike"]      = { 1, 8, 16, 24, 32, 40, 48, 56, 60 },
    ["Charge"]             = { 4, 26, 46 },
    ["Rend"]               = { 4, 10, 20, 30, 40, 50, 60 },
    ["Thunder Clap"]       = { 6, 18, 28, 38, 48, 58 },
    ["Hamstring"]          = { 8, 32, 54 },
    ["Sunder Armor"]       = { 10, 22, 34, 46, 58 },
    ["Overpower"]          = { 12, 28, 44, 60 },
    ["Shield Bash"]        = { 12, 32, 52 },
    ["Demoralizing Shout"] = { 14, 24, 34, 44, 54 },
    ["Revenge"]            = { 14, 24, 34, 44, 54, 60 },
    ["Mocking Blow"]       = { 16, 26, 36, 46, 56 },
    ["Cleave"]             = { 20, 30, 40, 50, 60 },
    ["Slam"]               = { 20, 30, 38, 46, 54 },
    ["Execute"]            = { 24, 32, 40, 48, 56 },
    ["Intercept"]          = { 30, 42, 52 },
    ["Pummel"]             = { 38, 58 },
    ["Mortal Strike"]      = { 40, 48, 54, 60 },
    ["Bloodthirst"]        = { 40, 48, 54, 60 },
    ["Shield Slam"]        = { 40, 48, 54, 60 },
}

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

local function One(g, spell, level, rank, note, optional)
    g.spells[#g.spells + 1] = { level = level, spell = spell, rank = rank, note = note, optional = optional }
end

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

-- on every guide
local function Core(g)
    Add(g, "Battle Shout", { note = "Keep it current and keep it up" })
    Add(g, "Charge", { note = "Your opener and Rage" })
    Add(g, "Rend", { note = "Keep it on the target" })
    Add(g, "Sunder Armor", { note = "Armor down for you and your group" })
    Add(g, "Execute", { note = "Finisher below 20% (not on Wowhead's tables, but in the rotations)" })
    One(g, "Bloodrage", 10, nil, "Free Rage to open a pull")
    One(g, "Tactical Mastery", 14, nil, "Forever: keep up to 10 Rage when you change stances")
    One(g, "Victory Rush", 20, nil, "Forever: free heal after a kill; use it below 90% health")
    One(g, "Intimidating Shout", 22, nil, "Optional: AoE fear to escape a bad pull", true)
    Add(g, "Intercept", { optional = true, note = "Optional: a second gap closer (Berserker Stance)" })
end

-- Arms and Fury
local function DpsSkips(g)
    Skip(g, 12, "Shield Bash", "Needs a shield; Pummel (38) is your interrupt")
    Skip(g, 14, "Revenge", "Defensive Stance tank spell")
    Skip(g, 16, "Shield Block", "Needs a shield")
    Skip(g, 18, "Disarm", "Defensive Stance; rarely needed solo")
    Skip(g, 26, "Challenging Shout", "Tank spell")
end

--------------------------------------------------------------------------------
-- Arms
--------------------------------------------------------------------------------
do
    local g = New("arms", "Arms", "Arms")
    Core(g)
    Add(g, "Heroic Strike", { note = "Very low priority: only above 40 Rage (it stops your swing's Rage)" })
    Add(g, "Overpower", { note = "Use it every time it lights up" })
    Add(g, "Cleave", { note = "Multi-mob pulls with Sweeping Strikes" })
    One(g, "Whirlwind", 36, nil, "AoE with Sweeping Strikes (Berserker Stance)")
    One(g, "Recklessness", 50, nil, "Big cooldown for hard fights")
    Talent(g, "Mortal Strike")
    Add(g, "Slam", { optional = true, note = "Only once you have Improved Slam; Spearing Strike is better on Giants and Dragonkin" })
    Add(g, "Thunder Clap", { optional = true, note = "Optional: can skip to save gold" })
    Add(g, "Hamstring", { optional = true, note = "Optional: runners and PvP" })
    Add(g, "Demoralizing Shout", { optional = true, note = "Optional: less damage taken on multi-mob pulls" })
    Add(g, "Mocking Blow", { optional = true, note = "Optional: can skip to save gold" })
    One(g, "Berserker Rage", 30, nil, "Optional: Rage and fear immunity", true)
    One(g, "Retaliation", 20, nil, "Optional: big damage when several mobs hit you", true)
    One(g, "Pummel", 38, 1, "Optional: interrupt casters (Berserker Stance)", true)
    DpsSkips(g)
    Skip(g, 58, "Pummel", "Rank 1 is enough", 2)
    table.insert(CUI.LevelGuides.WARRIOR, g)
end

--------------------------------------------------------------------------------
-- Fury
--------------------------------------------------------------------------------
do
    local g = New("fury", "Fury", "Fury")
    Core(g)
    Add(g, "Overpower", { note = "Use it every time it lights up (Battle Stance)" })
    Add(g, "Demoralizing Shout", { note = "In Wowhead's rotation" })
    One(g, "Whirlwind", 36, nil, "In the rotation (Berserker Stance)")
    One(g, "Berserker Rage", 30, nil, "Rage and fear immunity")
    One(g, "Pummel", 38, 1, "Interrupt casters. Rank 1 is enough")
    Talent(g, "Bloodthirst")
    Add(g, "Thunder Clap", { to = 2, note = "AoE pulls" })
    Add(g, "Thunder Clap", { from = 3, optional = true, note = "Optional: later ranks can wait to save gold" })
    One(g, "Cleave", 20, 1, "Multi-mob pulls")
    Add(g, "Cleave", { from = 2, optional = true, note = "Optional: later ranks can wait to save gold" })
    Add(g, "Slam", { optional = true, note = "Optional: depends on playstyle" })
    Add(g, "Mocking Blow", { optional = true, note = "Optional: can skip to save gold" })
    Add(g, "Heroic Strike", { optional = true, note = "Optional: not in Wowhead's Fury guide; a Rage dump only" })
    Add(g, "Hamstring", { optional = true, note = "Optional: runners and PvP" })
    One(g, "Retaliation", 20, nil, "Optional: big damage when several mobs hit you", true)
    One(g, "Recklessness", 50, nil, "Optional: big cooldown for hard fights", true)
    DpsSkips(g)
    Skip(g, 58, "Pummel", "Rank 1 is enough", 2)
    table.insert(CUI.LevelGuides.WARRIOR, g)
end

--------------------------------------------------------------------------------
-- Protection
--------------------------------------------------------------------------------
do
    local g = New("protection", "Protection", "Protection", "Tank")
    Core(g)
    Add(g, "Heroic Strike", { note = "Rage dump above 30 Rage (off the GCD)" })
    Add(g, "Thunder Clap", { note = "Leads every AoE pull" })
    Add(g, "Demoralizing Shout", { note = "Keep it up in groups" })
    Add(g, "Revenge", { note = "Forever: improved, a main damage source" })
    Add(g, "Cleave", { note = "AoE Rage dump above 30 Rage" })
    One(g, "Taunt", 10, nil, "Your taunt")
    One(g, "Shield Block", 16, nil, "Off the GCD: more Revenge procs")
    One(g, "Retaliation", 20, nil, "Big damage against groups; swap to a two-hander during it")
    One(g, "Shield Wall", 28, nil, "Emergency cooldown")
    Talent(g, "Shield Slam")
    Add(g, "Shield Bash", { optional = true, note = "Optional: for caster mobs (few Revenge procs)" })
    One(g, "Mocking Blow", 16, 1, "Optional: a second taunt. Rank 1 is enough", true)
    One(g, "Challenging Shout", 26, nil, "Optional: AoE taunt for dungeons", true)
    One(g, "Disarm", 18, nil, "Optional: situational", true)
    Add(g, "Slam", { optional = true, note = "Optional: first to skip to save gold" })
    Add(g, "Overpower", { to = 3, optional = true, note = "Optional: first to skip to save gold" })
    One(g, "Whirlwind", 36, nil, "Optional: situational", true)
    Add(g, "Pummel", { optional = true, note = "Optional: situational" })
    Add(g, "Hamstring", { optional = true, note = "Optional: runners and PvP" })
    One(g, "Berserker Rage", 30, nil, "Optional: fear immunity", true)
    Skip(g, 26, "Mocking Blow", "Rank 1 is enough; Taunt does the job", 2)
    Skip(g, 60, "Overpower", "Not on Wowhead's Protection list", 4)
    Skip(g, 50, "Recklessness", "A damage cooldown; not for tanking")
    table.insert(CUI.LevelGuides.WARRIOR, g)
end

--------------------------------------------------------------------------------
-- Quick reference on the settings page
--------------------------------------------------------------------------------
local STANCES = { "Stances", "Battle Stance from level 1. Defensive Stance from a class quest at 10, Berserker Stance from a class quest at 30. Tactical Mastery (14) keeps 10 Rage on a swap." }
local PROFS = { "Professions", "Mining + Blacksmithing is the standard pair (new Forever recipes, sharpening stones and weightstones). Skinning sells well. Leatherworking to 20 only for the Camp Tent (rested XP). Engineering is an endgame pick." }
local CONS = { "Consumables", "Food first: Well Fed = +5% kill XP. Healing Potions save corpse runs. Keep a sharpening stone on (Rough, Dense, Elemental). Strength/Agility elixirs if you have spare gold." }
local CAMP = { "Camp buffs", "Camp Chair (2% crit) and Camp Tent (rested XP, best from the 20s) first; then Lodestone (Attack Power, not with Blessing of Might), Sharpening Wheel (Strength, not with Strength of Earth), Fish Bowl (not with Kings)." }
local GEAR = { "Gear", "Mail and plate; weapon upgrades matter most. Dungeon XP is in the dungeon quests now, so pick them all up first. Dungeon loot is upgraded on Forever." }

local TIPS = {
    arms = {
        { "Leveling", "Victory Rush below 90% health, Rend, Overpower whenever it lights up, Mortal Strike, Spearing Strike, Thunder Clap, Sunder Armor, Heroic Strike only above 40 Rage. Sweeping Strikes for multi-mob pulls. Gear-hungry: struggles with big pulls and higher-level mobs." },
        { "Legacy points", "First 5 in Thrill of Adventure; past 5, respec into Well Rested then Talented (Mortal Strike sooner). Working Overtime for professions, Bountiful Harvest for gold." },
        STANCES, PROFS, CONS, CAMP, GEAR,
    },
    fury = {
        { "Leveling", "Mostly in Battle Stance. Charge, Rend, Overpower, Bloodthirst, Victory Rush; Whirlwind and Berserker Rage in Berserker Stance. Gore Drinker gives Fury the sustain it used to lack. Needs two good weapons; dungeons suit it." },
        { "Talents", "Fury: Gore Drinker and Bloodthirst first, then Flurry. Arms: Deflection, then Improved Rend and Improved Overpower." },
        { "Legacy points", "Well Rested if you play little or take breaks; Thrill of Adventure for steady play." },
        STANCES, PROFS, CONS, CAMP, GEAR,
    },
    protection = {
        { "Tanking", "Single target: Shield Block, Revenge, Shield Slam, Bloodthirst (if talented), keep Battle Shout, Sunder (5), Thunder Clap and Demoralizing Shout up, Heroic Strike above 30 Rage. AoE: Thunder Clap, Shield Block, Revenge, Cleave above 30 Rage." },
        { "Talents", "Shield Specialization, Improved Revenge, Master of Defense first. Deep Protection for most: Defiance (dungeons), Vanguard (Charge without leaving Defensive Stance), Shield Slam." },
        { "Legacy points", "1-5: Thrill of Adventure. 5-10: Well Rested + Talented. 10-15: add Thrill back. Last point: Gourmand." },
        { "Gear", "Aim for 440 Defense at 60. Highest-level weapon; if equal, the faster one. Thrash Blade (Maraudon quest) until 60." },
        STANCES, PROFS, CONS, CAMP,
    },
}
for _, g in ipairs(CUI.LevelGuides.WARRIOR) do g.tips = TIPS[g.key] end
