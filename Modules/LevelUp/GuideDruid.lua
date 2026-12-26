--------------------------------------------------------------------------------
-- Cys's UI - level-up spell guides: Druid (WoW Forever)
--
-- Built from Wowhead's WoW Forever leveling guides (patch 1.60.1): Feral DPS, Feral Tank, Balance and
-- Restoration. All four have spell tables on Wowhead (checked again 26 Dec 2026: Balance has one now, and neither
-- Feral guide mentions Moonfire, Insect Swarm or Nature's Grasp).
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
CUI.LevelGuides.DRUID = CUI.LevelGuides.DRUID or {}

-- Rank levels. Classic's, which match every top rank the Forever guides name. Checked against Wowhead's
-- Forever ability list (3 Dec 2026): Dash has 2 ranks (26, 46), Ferocious Bite starts at 24 (6 ranks), Shred at 20.
local RANKS = {
    ["Wrath"]             = { 1, 6, 14, 22, 30, 38, 46, 54 },
    ["Healing Touch"]     = { 1, 8, 14, 20, 26, 32, 38, 44, 50, 56, 60 },
    ["Mark of the Wild"]  = { 1, 10, 20, 30, 40, 50, 60 },
    ["Moonfire"]          = { 4, 10, 16, 22, 28, 34, 40, 46, 52, 58 },
    ["Rejuvenation"]      = { 4, 10, 16, 22, 28, 34, 40, 46, 52, 58, 60 },
    ["Thorns"]            = { 6, 14, 24, 34, 44, 54 },
    ["Entangling Roots"]  = { 8, 18, 28, 38, 48, 58 },
    ["Regrowth"]          = { 12, 18, 24, 30, 36, 42, 48, 54, 60 },
    ["Bash"]              = { 14, 30, 46 },
    ["Faerie Fire"]       = { 18, 30, 42, 54 },
    ["Hibernate"]         = { 18, 38, 58 },
    ["Starfire"]          = { 20, 26, 34, 42, 50, 58, 60 },
    ["Rebirth"]           = { 20, 30, 40, 50, 60 },
    ["Dash"]              = { 26, 46 },
    ["Tranquility"]       = { 30, 40, 50, 60 },
    ["Hurricane"]         = { 40, 50, 60 },
    ["Revive"]            = { 12, 24, 36, 48, 60 },
    ["Demoralizing Roar"] = { 10, 20, 32, 42, 52 },
    ["Maul"]              = { 10, 18, 26, 34, 42, 50, 58 },
    ["Swipe"]             = { 16, 24, 34, 44, 54 },
    ["Claw"]              = { 20, 28, 38, 48, 58 },
    ["Rip"]               = { 20, 28, 36, 44, 52, 60 },
    ["Rake"]              = { 24, 34, 44, 54 },
    ["Shred"]             = { 20, 30, 38, 46, 54 },
    ["Ferocious Bite"]    = { 24, 32, 40, 48, 56, 60 },
    ["Prowl"]             = { 20, 40, 60 },
    ["Primal Bite"]       = { 40, 50, 60 },
    ["Insect Swarm"]      = { 20, 30, 40, 50, 60 },
    ["Nature's Grasp"]    = { 10, 18, 28, 38, 48, 58 },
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
local function One(g, spell, level, rank, note, optional)
    g.spells[#g.spells + 1] = { level = level, spell = spell, rank = rank, note = note, optional = optional }
end

-- higher ranks of a talent spell (rank 1 comes from the talent itself)
local function Talent(g, spell, note)
    for rank, level in ipairs(RANKS[spell]) do
        if rank > 1 then g.spells[#g.spells + 1] = { level = level, spell = spell, rank = rank, talent = true, note = rank == 2 and note or nil } end
    end
end

local function Skip(g, level, spell, why, rank)
    g.skips[#g.skips + 1] = { level = level, spell = spell, rank = rank, why = why }
end

local function New(key, name, spec, role)
    return { key = key, name = name, spec = spec, role = role, client = "Forever", source = "Wowhead",
             spells = {}, skips = {} }
end

-- what every Druid buys, whatever the spec
local function Shared(g)
    Add(g, "Mark of the Wild", { note = "Your buff: keep it up on yourself and the group" })
    Add(g, "Healing Touch", { note = "Big heal: shift out between pulls and heal instead of eating" })
    Add(g, "Rejuvenation", { note = "Cheap heal over time" })
    Add(g, "Regrowth", { note = "Quick heal plus a heal over time" })
    Add(g, "Thorns", { note = "Keep it on yourself (or the tank)" })
    Add(g, "Rebirth", { note = "Combat resurrection" })
    One(g, "Bear Form", 10, nil, "From your level-10 class quest")
    One(g, "Cure Poison", 14, nil, "From the level-14 class quest (Power over Poison)")
    One(g, "Aquatic Form", 16, nil, "From the level-16 class quest (Trial of the Sea Lion)")
    One(g, "Omen of Clarity", 20, nil, "Trainable on Forever: free Rage, Energy or mana on procs")
    One(g, "Remove Curse", 24, nil, "Removes curses")
    One(g, "Travel Form", 30, nil, "Fast travel; your mount until 40")
    Skip(g, 32, "Track Humanoids", "handy for some quests, not needed")
end

-- the melee basics both Feral guides share
local function FeralCore(g)
    One(g, "Cat Form", 20, nil, "From the level-20 class quest (Great Cat Spirit)")
    Add(g, "Claw", { note = "Combo point builder" })
    Add(g, "Rake", { note = "Bleed: worth it on mobs that live 6+ seconds" })
    Add(g, "Rip", { note = "Finisher bleed on mobs that will live long enough" })
    Add(g, "Swipe", { note = "Your AoE threat and cleave" })
    Add(g, "Faerie Fire", { note = "Pull with it; lowers armor" })
    Add(g, "Bash", { note = "Stun for when a fight goes wrong" })
    One(g, "Entangling Roots", 8, 1, "First rank only: the later ranks aren't needed")
    Skip(g, 4, "Moonfire", "a Balance spell; pull with Faerie Fire from 18")
    Skip(g, 18, "Entangling Roots", "first rank is enough", 2)
    Skip(g, 20, "Starfire", "Feral doesn't cast it; use Wrath")
    Skip(g, 22, "Soothe Animal", "rarely needed, especially with Prowl")
    Skip(g, 26, "Abolish Poison", "Cure Poison does the job")
    Skip(g, 28, "Cower", "does little solo and is rarely needed in groups")
    One(g, "Barkskin", 44, nil, "Defensive cooldown")
end

--------------------------------------------------------------------------------
-- Feral DPS: Cat Form from 20, bleeds and Shifting Power.
--------------------------------------------------------------------------------
do
    local g = New("feral", "Feral", "Feral")
    Shared(g)
    FeralCore(g)
    Add(g, "Wrath", { to = 3, note = "Your damage before Cat Form (wear spell power gear)" })
    Add(g, "Wrath", { from = 4, optional = true, note = "Only if you still pull with it" })
    Add(g, "Maul", { to = 2, note = "Bear damage from 10 until Cat Form at 20" })
    Add(g, "Demoralizing Roar", { to = 1, note = "Bear Form until 20" })
    One(g, "Growl", 10, nil, "Bear Form until 20")
    Add(g, "Shred", { note = "Use it on Clearcasting procs (from behind)" })
    Add(g, "Ferocious Bite", { note = "Finisher when the mob dies within 3 seconds" })
    Add(g, "Prowl", { note = "Open from stealth and skip fights" })
    Add(g, "Dash", { note = "Run speed in Cat Form" })
    Talent(g, "Primal Bite", "A big milestone: bear-form damage while the bleeds tick")
    Skip(g, 18, "Maul", "Cat Form takes over at 20", 3)
    table.insert(CUI.LevelGuides.DRUID, g)
end

--------------------------------------------------------------------------------
-- Feral Tank: Bear Form for groups, Cat Form for questing.
--------------------------------------------------------------------------------
do
    local g = New("bear", "Bear", "Feral", "Tank")
    Shared(g)
    FeralCore(g)
    Add(g, "Wrath", { to = 3, note = "Damage before your forms take over" })
    One(g, "Growl", 10, nil, "Taunt")
    One(g, "Enrage", 12, nil, "Rage to open a pull")
    Add(g, "Maul", { note = "Main single-target Rage spender" })
    Add(g, "Demoralizing Roar", { note = "Keep it on everything you're tanking" })
    Talent(g, "Primal Bite", "Bear damage and threat: use it when ready")
    One(g, "Dire Bear Form", 40, nil, "Bear survivability")
    Add(g, "Dash", { to = 1, note = "Escape button" })
    Add(g, "Prowl", { optional = true, note = "Sneak past fights in Cat Form" })
    One(g, "Hibernate", 18, 1, "First rank only: crowd control for Beasts and Dragonkin", true)
    Skip(g, 38, "Hibernate", "first rank is enough", 2)
    Skip(g, 30, "Tranquility", "you're rarely free to channel it while tanking")
    Skip(g, 40, "Hurricane", "situational, and can't be cast in forms")
    table.insert(CUI.LevelGuides.DRUID, g)
end

--------------------------------------------------------------------------------
-- Balance: Wrath and DoTs, Moonkin Form at 40. The bear spells are only for getting mana back in Bear Form
-- before 40.
--------------------------------------------------------------------------------
do
    local g = New("balance", "Balance", "Balance")
    Shared(g)
    Add(g, "Wrath", { note = "Main nuke: 1.5-second cast with Starlight Wrath" })
    Add(g, "Moonfire", { note = "Pull and move-and-cast damage" })
    Add(g, "Starfire", { note = "Big nuke when mana is high (Moon and Stars stops pushback)" })
    Talent(g, "Insect Swarm")
    Add(g, "Entangling Roots", { note = "Root and nuke; Improved Entangling Roots holds up to three" })
    One(g, "Innervate", 40, nil, "Mana back")
    One(g, "Barkskin", 44, nil, "Defensive cooldown")
    Add(g, "Faerie Fire", { note = "Lowers armor" })
    Add(g, "Hurricane", { note = "AoE for packs" })
    Add(g, "Tranquility", { optional = true, note = "Group heal for emergencies" })
    local BEAR = "Only if you fight in Bear Form while your mana comes back; not needed once you have Moonkin Form"
    One(g, "Enrage", 12, nil, BEAR, true)
    Add(g, "Demoralizing Roar", { to = 3, optional = true, note = BEAR })
    Add(g, "Swipe", { to = 3, optional = true, note = BEAR })
    Add(g, "Bash", { to = 2, optional = true, note = BEAR })
    Add(g, "Dash", { to = 1, optional = true, note = "Run speed in Cat Form" })
    Add(g, "Hibernate", { optional = true, note = "Crowd control for Beasts and Dragonkin" })
    Add(g, "Revive", { optional = true, note = "Out-of-combat resurrection" })
    One(g, "Abolish Poison", 26, nil, "Skip to save gold: Cure Poison does the job", true)
    Skip(g, 18, "Maul", "you stay in caster or Moonkin Form", 2)
    Skip(g, 20, "Claw", "you stay in caster or Moonkin Form")
    Skip(g, 20, "Rip", "you stay in caster or Moonkin Form")
    table.insert(CUI.LevelGuides.DRUID, g)
end

--------------------------------------------------------------------------------
-- Restoration: heals dungeons; quests with Wrath and DoTs. Optional = "skip to save gold" on Wowhead.
--------------------------------------------------------------------------------
do
    local g = New("restoration", "Restoration", "Restoration", "Healer")
    Shared(g)
    One(g, "Abolish Poison", 26, nil, "Cleanses poison over time for the group")
    One(g, "Innervate", 40, nil, "Mana back")
    Add(g, "Entangling Roots", { note = "Solo: root, then Wrath" })
    Add(g, "Starfire", { note = "Solo: when mana is high and the target is rooted" })
    Add(g, "Revive", { note = "Out-of-combat resurrection" })
    Talent(g, "Insect Swarm")
    Add(g, "Wrath", { optional = true, note = "Optional on Wowhead, but your solo damage relies on it" })
    Add(g, "Moonfire", { optional = true, note = "Skip to save gold; Insect Swarm can pull instead" })
    Add(g, "Faerie Fire", { optional = true, note = "Skip to save gold" })
    One(g, "Barkskin", 44, nil, "Skip to save gold", true)
    Add(g, "Bash", { optional = true, note = "Skip to save gold" })
    Add(g, "Dash", { optional = true, note = "Skip to save gold" })
    Add(g, "Hibernate", { optional = true, note = "Skip to save gold" })
    Add(g, "Nature's Grasp", { optional = true, note = "Skip to save gold" })
    Add(g, "Tranquility", { optional = true, note = "Optional, but used when the whole group takes heavy damage" })
    Add(g, "Hurricane", { optional = true, note = "Dungeon DPS on Clearcasting procs" })
    table.insert(CUI.LevelGuides.DRUID, g)
end

--------------------------------------------------------------------------------
-- Quick reference on the settings page for the loaded guide.
--------------------------------------------------------------------------------
local TIPS = {
    feral = {
        { "Before 20", "Wear spell power gear and use Wrath; Bear Form from 10. Thorns stays useful for a long time." },
        { "Single target", "Rake if the mob lives 6+ seconds, then a 5-point Rip. Shred on Clearcasting (Claw if you can't get behind). Ferocious Bite with 3+ points if the mob dies within 3 seconds. Shifting Power when no Energy would be wasted; pool Energy for Rake and Rip." },
        { "AoE", "Shifting Power below 50 Energy. 5-point Rip on priority targets, Rake on as many as you can, then Shred or Claw." },
        { "Talents", "Feral Swiftness at 20. Wowhead gives no full order for Feral DPS." },
        { "Professions", "Leatherworking + Skinning (Camp Tent for rested XP, Camp Chair for crit) or Engineering + Mining." },
        { "Legacy points", "5 or fewer expected: Gourmand first. More: Talented first, then Gourmand." },
    },
    bear = {
        { "Bear", "Demoralizing Roar on everything you tank, Primal Bite when ready, Swipe on packs, Maul as the main Rage spender. Faerie Fire before the pull." },
        { "Cat", "Rip at 3+ points on mobs that live long enough, Rake, Claw. Shifting Power turns mana into Energy. Swap forms to fit the pull." },
        { "Healing", "Shift out between pulls and heal; mana regenerates while you're in form. Bash and Dash when a fight goes wrong." },
        { "Talents", "Feral Swiftness early, then Rage efficiency and Bear damage. Most: core Feral, rest in Restoration. Alternatives: Balance for Nature's Splendor, or Nature's Majesty + Nature's Reach (more mana-hungry)." },
        { "Legacy points", "0-5: Thrill of Adventure. 5-10: Well Rested, then Talented. 10-15: max Thrill of Adventure after that." },
        { "Gold", "The mount at 40 is nice, but Travel Form carries you, so don't skip spells to save for it." },
    },
    balance = {
        { "Rotation", "Moonfire or Insect Swarm to pull, Entangling Roots, then Wrath. Starfire when mana is high and the target is rooted." },
        { "Talents", "10: Starlight Wrath, Moonglow. Then Moon and Stars, Nature's Majesty, Nature's Splendor, Nature's Reach, Insect Swarm. Early 30s: Vengeance, Eclipse, then Genesis. 40: Moonkin Form. 41-53 (Restoration): Nature's Focus, Reflection, Naturalist. Last 7: Improved Entangling Roots, Overgrowth, Improved Starfire (or Subtlety, or Natural Shapeshifter + Swiftmend + Bloom)." },
        { "Note", "Spellbear (Thorns tanking) is weaker than in beta. Leveling Feral and switching later is fine too." },
    },
    restoration = {
        { "Healing", "Thorns on the tank, Rejuvenation and Regrowth kept up, Swiftmend or Nature's Swiftness + Healing Touch for spikes. Packs: spread Rejuvenation, then Regrowth or Swiftmend, then Wild Growth and Tranquility. Save Clearcasting for a free big heal." },
        { "Solo", "Thorns on yourself, Moonfire or Insect Swarm to pull, Entangling Roots, Wrath. Starfire when mana is high and the target is rooted." },
        { "Talents", "Questing: Starlight Wrath, Reflection, Bloom, Insect Swarm, Nature's Grace, Overgrowth, then Swiftmend, Nature's Swiftness, Improved Regrowth. Dungeons only: Starlight Wrath, Restoration up to Wild Growth, Improved Regrowth, Nature's Splendor, then Genesis." },
        { "Tips", "Resto is one of the slower ways to level: best with a steady dungeon group. Leveling Feral or Balance and switching near 60 is an option. Downrank heals to save mana." },
        { "Professions", "Skinning + Leatherworking, Mining + Engineering, or Herbalism + Alchemy. Not Blacksmithing." },
    },
}
for _, g in ipairs(CUI.LevelGuides.DRUID) do g.tips = TIPS[g.key] end
