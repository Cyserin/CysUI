--------------------------------------------------------------------------------
-- Cys's UI - level-up spell guides: Priest (WoW Forever)
--
-- Built from Wowhead's WoW Forever Priest leveling guides (patch 1.60.1): Discipline, Holy and Shadow.
-- Discipline: Mandatory / Optional tables with every rank; buffs (Fortitude, Inner Fire, Divine Spirit) and
--   heals (Lesser Heal, Heal, Flash Heal) come from its tips text. Holy Fire / Smite ranks can wait until ~40.
-- Holy: both tables list rank 1 only; the text says keep Heal, Flash Heal, Renew, Power Word: Shield,
--   Shadow Word: Pain and Mind Blast current, so those get every rank.
-- Shadow: the tables only show each spell's top rank (Shadow Word: Death 4 at 56 ... Greater Heal 5 at 60);
--   every rank up to it is listed here. Smite and Holy Fire are skipped (the guide's prose).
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
CUI.LevelGuides.PRIEST = CUI.LevelGuides.PRIEST or {}

-- Rank levels. From Wowhead's Forever pages: Renew, Power Word: Shield, Devouring Plague, Shadow Word: Pain,
-- Holy Fire, Smite and the Shadow page's top ranks. Everything else is Classic's levels (the trainer scan fixes
-- them). Fade and Shadow Word: Death (Forever baseline at 32,
-- rank 4 at 56) checked against Wowhead's Forever ability list (3 Dec 2026).
local RANKS = {
    ["Smite"]                 = { 1, 6, 14, 22, 30, 38, 46, 54 },
    ["Lesser Heal"]           = { 1, 4, 10 },
    ["Power Word: Fortitude"] = { 1, 12, 24, 36, 48, 60 },
    ["Shadow Word: Pain"]     = { 4, 10, 18, 26, 34, 42, 50, 58 },
    ["Power Word: Shield"]    = { 6, 12, 18, 24, 30, 36, 42, 48, 54, 60 },
    ["Renew"]                 = { 8, 14, 20, 26, 32, 38, 44, 50, 56, 60 },
    ["Fade"]                  = { 8, 20, 30, 40, 50, 60 },
    ["Mind Blast"]            = { 10, 16, 22, 28, 34, 40, 46, 52, 58 },
    ["Resurrection"]          = { 10, 22, 34, 46, 58 },
    ["Inner Fire"]            = { 12, 20, 30, 40, 50, 60 },
    ["Psychic Scream"]        = { 14, 28, 42, 56 },
    ["Heal"]                  = { 16, 22, 28, 34 },
    ["Dispel Magic"]          = { 18, 36 },
    ["Flash Heal"]            = { 20, 26, 32, 38, 44, 50, 56 },
    ["Holy Fire"]             = { 20, 24, 30, 36, 42, 48, 54, 60 },
    ["Devouring Plague"]      = { 20, 28, 36, 44, 52, 60 },
    ["Mind Soothe"]           = { 20, 34, 48 },
    ["Shackle Undead"]        = { 20, 40, 60 },
    ["Mind Flay"]             = { 20, 28, 36, 44, 52, 60 },
    ["Prayer of Healing"]     = { 30, 40, 50, 60 },
    ["Divine Spirit"]         = { 30, 40, 50, 60 },
    ["Mind Control"]          = { 30, 44, 58 },
    ["Shadow Protection"]     = { 30, 42, 56 },
    ["Shadow Word: Death"]    = { 32, 40, 48, 56 },
    ["Greater Heal"]          = { 40, 46, 52, 58, 60 },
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

--------------------------------------------------------------------------------
-- Discipline
--------------------------------------------------------------------------------
do
    local g = New("discipline", "Discipline", "Discipline")
    -- mandatory (every rank)
    Add(g, "Power Word: Shield", { note = "Core: shield yourself before the pull, then wand" })
    Add(g, "Renew", { note = "Core heal-over-time" })
    Add(g, "Shadow Word: Pain", { note = "Core: dot the mob, then wand" })
    Add(g, "Devouring Plague", { note = "Core on Wowhead's Discipline list" })
    Add(g, "Holy Fire", { waitUntil = 40, note = "Mandatory, but you mostly wand until ~40: higher ranks can wait until then" })
    Add(g, "Smite", { waitUntil = 40, note = "You mostly wand until ~40: higher ranks can wait until then" })
    -- buffs the guide says to keep up
    Add(g, "Power Word: Fortitude", { note = "Keep it up at all times" })
    Add(g, "Inner Fire", { note = "Keep it up at all times" })
    Add(g, "Divine Spirit", { note = "Trained by every Priest on Forever; keep it up" })
    -- heals the guide uses
    Add(g, "Lesser Heal", { note = "Top yourself up between mobs" })
    Add(g, "Heal", { note = "Main single-target heal with Penance" })
    Add(g, "Flash Heal", { note = "When someone is about to die" })
    -- optional: one rank is enough until you have gold
    One(g, "Resurrection", 10, 1, "Optional: one rank is enough until you're richer", true)
    One(g, "Psychic Scream", 14, 1, "Optional: one rank is enough until you're richer", true)
    One(g, "Mind Soothe", 20, 1, "Optional: one rank is enough until you're richer", true)
    One(g, "Shackle Undead", 20, 1, "Optional: one rank is enough until you're richer", true)
    Skip(g, 22, "Resurrection / Psychic Scream / Mind Soothe / Shackle Undead",
         "Higher ranks of utility spells: one rank is enough while leveling")
    Skip(g, 10, "Mind Blast", "Not on Wowhead's Discipline list: Shadow Word: Pain + wand, Holy Fire later")
    Skip(g, 40, "Greater Heal", "Not on Wowhead's Discipline list (Heal, Flash Heal and Penance do the work)")
    table.insert(CUI.LevelGuides.PRIEST, g)
end

--------------------------------------------------------------------------------
-- Holy
--------------------------------------------------------------------------------
do
    local g = New("holy", "Holy", "Holy")
    -- mandatory, kept current
    Add(g, "Heal", { note = "Keep it current: your main heal until Greater Heal" })
    Add(g, "Flash Heal", { note = "Keep it current" })
    Add(g, "Renew", { note = "Keep it current" })
    Add(g, "Power Word: Shield", { note = "Keep it current. On Forever it no longer starves Warrior/Druid tanks of rage: precast it on them" })
    Add(g, "Shadow Word: Pain", { note = "Keep it current while questing" })
    Add(g, "Mind Blast", { note = "Keep it current while questing" })
    Add(g, "Lesser Heal", { note = "Your only heal until Heal at 16" })
    Add(g, "Power Word: Fortitude", { note = "Keep it up on yourself and the group" })
    Add(g, "Inner Fire", { note = "Keep it up" })
    Add(g, "Greater Heal", { note = "Big heal from 40" })
    Add(g, "Prayer of Healing", { note = "For emergency group pulls (reaches party members within 40 yards of the target)" })
    Add(g, "Divine Spirit", { note = "Trained by every Priest on Forever; keep it up" })
    Add(g, "Dispel Magic", { note = "Dispel" })
    One(g, "Fade", 8, 1, "Drop threat")
    One(g, "Cure Disease", 14, nil, "Removes a disease")
    One(g, "Fear Ward", 20, nil, "Fear protection for the tank")
    One(g, "Abolish Disease", 32, nil, "Removes diseases over time")
    -- rank 1 on Wowhead's list; higher ranks only if you have gold
    Add(g, "Smite", { from = 2, optional = true, note = "Optional: Shadow Word: Pain + Mind Blast do your questing damage" })
    One(g, "Holy Fire", 20, 1, "Opener on Wowhead's list")
    Add(g, "Holy Fire", { from = 2, optional = true, note = "Optional: higher ranks can wait" })
    Add(g, "Fade", { from = 2, optional = true, note = "Optional: higher ranks can wait" })
    -- optional
    One(g, "Resurrection", 10, 1, "Optional: train it after your first group wipe; higher ranks can wait", true)
    One(g, "Devouring Plague", 20, 1, "Optional", true)
    One(g, "Mind Control", 30, 1, "Optional", true)
    One(g, "Shadow Word: Death", 32, 1, "Optional: Forever baseline, a decent questing finisher; not for dungeon healing", true)
    One(g, "Levitate", 34, nil, "Optional", true)
    Skip(g, 22, "Resurrection / Devouring Plague / Mind Control", "Higher ranks: optional spells can wait to save gold")
    table.insert(CUI.LevelGuides.PRIEST, g)
end

--------------------------------------------------------------------------------
-- Shadow
--------------------------------------------------------------------------------
do
    local g = New("shadow", "Shadow", "Shadow")
    -- mandatory (Wowhead's table: up to the top rank shown)
    Add(g, "Shadow Word: Pain", { note = "Core damage over time" })
    Add(g, "Mind Blast", { note = "Core nuke" })
    Add(g, "Shadow Word: Death", { note = "Core finisher (Forever baseline at 32)" })
    Add(g, "Power Word: Shield", { note = "Shield before the pull" })
    Add(g, "Power Word: Fortitude", { note = "Keep it up" })
    Add(g, "Inner Fire", { note = "Keep it up" })
    Talent(g, "Mind Flay")
    -- optional
    Add(g, "Lesser Heal", { optional = true, note = "Optional: self-heal between mobs" })
    Add(g, "Renew", { optional = true, note = "Optional: self-heal; higher heal ranks matter if you heal dungeons" })
    Add(g, "Flash Heal", { optional = true, note = "Optional: higher heal ranks matter if you heal dungeons" })
    Add(g, "Heal", { optional = true, note = "Optional: only if you heal dungeons" })
    Add(g, "Greater Heal", { optional = true, note = "Optional: only if you heal dungeons" })
    Add(g, "Mind Control", { optional = true, note = "Optional: can wait to save gold" })
    Add(g, "Resurrection", { optional = true, note = "Optional: can wait to save gold" })
    Add(g, "Fade", { optional = true, note = "Optional: can wait to save gold" })
    Add(g, "Shackle Undead", { optional = true, note = "Optional: can wait to save gold" })
    Add(g, "Divine Spirit", { optional = true, note = "Optional: Spirit buff; can wait to save gold" })
    Add(g, "Devouring Plague", { optional = true, note = "Optional: mana-heavy until you talent Devouring Contagion" })
    One(g, "Psychic Scream", 14, 1, "Optional: escape a bad pull", true)
    One(g, "Dispel Magic", 18, 1, "Optional: utility", true)
    One(g, "Cure Disease", 14, nil, "Optional: utility", true)
    -- skip
    Skip(g, 6, "Smite", "Shadow damage does the work: Smite won't see much use", 2)
    Skip(g, 20, "Holy Fire", "Won't see much use as Shadow")
    table.insert(CUI.LevelGuides.PRIEST, g)
end

--------------------------------------------------------------------------------
-- Quick reference on the settings page for the loaded guide.
--------------------------------------------------------------------------------
local PROFS = { "Professions", "Tailoring for cloth gear (Novice Arcanist's Sash is BoP and strong). Enchanting for wands: Novice's Practice Wand (1), Lesser Magic Wand (5), Greater Magic Wand (13). Gathering for gold; First Aid for everyone." }
local CAMP = { "Camp buffs", "Camp Tent (Leatherworking, rested XP), Mana Well (Alchemy, MP5 that ticks while casting), Incense Candle (Herbalism, Intellect), Enchanted Lute (Enchanting). First Aid Kit doesn't stack with Fortitude; Faction Banner doesn't stack with Divine Spirit." }
local CONS = { "Consumables", "Food, drinks, Health and Mana Potions matter most; buy lots of water before dungeons. Weapon buffs, combat potions and elixirs are much less worth the gold. Well Fed food (e.g. Herb Baked Egg) gives bonus XP." }
local LEGACY = { "Legacy points", "Well Rested and Talented first. The Quick and the Dead if you die in dungeons; High Alert on PvP realms (open world only)." }

local TIPS = {
    discipline = {
        { "Leveling", "Shield, Shadow Word: Pain, then wand. Mana only regenerates after 5 s without casting until Meditation; Spirit speeds it up. Casting outdoes wanding from about 41." },
        { "Talents", "Wand Specialization, Meditation, Improved Inner Fire, Penance at 30, then Twilight Focus + Divine Fury. Spirit Tap optional (less downtime, a path to Power Infusion)." },
        { "Healing", "Penance and Heal as main heals, Flash Heal when someone is about to die, Renew and Shield to prevent damage." },
        { "Legacy points", "First point at 25: Well Rested, Talented (Penance sooner), Thrill of Adventure (heal + mana after kills)." },
        PROFS, CAMP, CONS,
    },
    holy = {
        { "Talents", "No level order on Wowhead. All Holy from the start, or 2 Wand Specialization first, then Holy. Binding Heal at 15 Holy points (~25); Meditation and Inner Focus on the way; Prayer of Mending at 31 Holy (early 40s)." },
        { "Dungeons", "Shield can be precast on Warrior and Druid tanks (no rage loss on Forever). Prayer of Healing reaches party members within 40 yards of the target; save it for big pulls. Fear Ward the tank." },
        PROFS, CAMP, CONS, LEGACY,
    },
    shadow = {
        { "Talents", "Wand Specialization at 10, Meditation around 20. Respec to Shadow at 40 for Shadowform (earlier if you can afford it). After 53: Twilight Focus, Shadow Focus, Mental Strength, Dark Inspiration or Silence." },
        { "Leveling", "Shadow Word: Pain, Mind Blast, Mind Flay; Shadow Word: Death to finish. Undead: keep Touch of Weakness up." },
        PROFS, CAMP, CONS, LEGACY,
    },
}
for _, g in ipairs(CUI.LevelGuides.PRIEST) do g.tips = TIPS[g.key] end
