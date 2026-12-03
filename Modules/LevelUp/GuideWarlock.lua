--------------------------------------------------------------------------------
-- Cys's UI - level-up spell guides: Warlock (WoW Forever)
--
-- Built from Wowhead's WoW Forever Warlock leveling guides (patch 1.60.1): Affliction, Demonology and
-- Destruction. All three share the same Affliction / Demonology core list; they differ in:
--   Affliction:  Siphon Life (talent ranks), Immolate after rank 3 optional, Searing Pain rank 1 only,
--                Firestone skipped (Spellstone from 36).
--   Demonology:  Searing Pain every rank (keeps Demonic Brand up), Shadow Bolt optional (opener only),
--                Firestone rank 1 at 28, then Spellstone from 36.
--   Destruction: Shadowburn, Conflagrate, Immolate every rank, Incinerate as talent ranks (Dungeon Build),
--                Firestone kept for the Dungeon Build.
-- Demon spells (Torment, Lash of Pain, Firebolt, Blood Pact ...) are Grimoires from the Demon Trainer and live
-- in the pet's spellbook, so they are in the tips, not the buy list (the box can't see if you have them).
-- Same fields as GuidePriest.lua:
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
CUI.LevelGuides.WARLOCK = CUI.LevelGuides.WARLOCK or {}

-- Rank levels from Wowhead's Forever pages; rank counts checked against metabot.gg's Forever trainer list.
-- Only the top book ranks (Shadow Bolt 10, Immolate 8, Corruption 7) are left out.
local RANKS = {
    ["Shadow Bolt"]           = { 1, 6, 12, 20, 28, 36, 44, 52, 60 },
    ["Immolate"]              = { 1, 10, 20, 30, 40, 50, 60 },
    ["Demon Skin"]            = { 1, 10 },
    ["Corruption"]            = { 4, 14, 24, 34, 44, 54 },
    ["Life Tap"]              = { 6, 16, 26, 36, 46, 56 },
    ["Bane of Agony"]         = { 8, 18, 28, 38, 48, 58 },
    ["Fear"]                  = { 8, 32, 56 },
    ["Create Healthstone"]    = { 10, 22, 34, 46, 58 },
    ["Health Funnel"]         = { 12, 20, 28, 36, 44, 52, 60 },
    ["Drain Life"]            = { 14, 22, 30, 38, 46, 54 },
    ["Create Soulstone"]      = { 18, 30, 40, 50, 60 },
    ["Searing Pain"]          = { 18, 26, 34, 42, 50, 58 },
    ["Curse of the Elements"] = { 20, 30, 40, 50 },
    ["Demon Armor"]           = { 20, 30, 40, 50, 60 },
    ["Shadowburn"]            = { 20, 24, 32, 40, 48, 56 },
    ["Conflagrate"]           = { 25, 32, 40, 48, 54, 60 },
    ["Curse of Tongues"]      = { 26, 50 },
    ["Banish"]                = { 28, 48 },
    ["Create Firestone"]      = { 28, 36, 46, 56 },
    ["Hellfire"]              = { 30, 42, 54 },
    ["Siphon Life"]           = { 30, 38, 48, 58 },
    ["Shadow Ward"]           = { 32, 42, 52, 60 },
    ["Create Spellstone"]     = { 36, 48, 60 },
    ["Howl of Terror"]        = { 40, 54 },
    ["Incinerate"]            = { 40, 50, 60 },
    ["Death Coil"]            = { 42, 50, 58 },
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

-- the list all three guides share
local function Core(g)
    -- Affliction
    Add(g, "Corruption", { note = "Core damage over time" })
    Add(g, "Life Tap", { note = "Your mana: Life Tap, then heal back with Drain Life" })
    Add(g, "Bane of Agony", { note = "Core damage over time" })
    Add(g, "Fear", { note = "Keep it current: cheaper and lasts longer. 20 yd range; fight away from other packs" })
    One(g, "Drain Soul", 10, 1, "Rank 1 is enough: Soul Shards for Healthstones, Soulstones and demons")
    Add(g, "Drain Life", { note = "Heals you; your main filler from Rank 3 at 30 (drain tanking)" })
    Add(g, "Curse of the Elements", { note = "Worth it from the 40s" })
    Add(g, "Howl of Terror", { note = "AoE fear for bad pulls" })
    Add(g, "Death Coil", { note = "Instant horror + self-heal" })
    -- Demonology
    Add(g, "Demon Skin", { note = "Keep it up" })
    Add(g, "Demon Armor", { note = "Replaces Demon Skin; keep it up" })
    Add(g, "Create Healthstone", { note = "A free heal: keep one in your bags" })
    Add(g, "Create Soulstone", { note = "Saves corpse runs after wipes" })
    Add(g, "Create Spellstone", { note = "Weapon enchant: more Shadow damage and a little Haste" })
    One(g, "Summon Felsteed", 40, nil, "Your mount")
    -- Destruction
    Add(g, "Hellfire", { note = "Your AoE; a must for dungeons" })
end

-- optional utility for all three
local function Utility(g)
    One(g, "Curse of Recklessness", 14, 1, "Optional: a feared mob with this curse won't run off. Rank 1 only", true)
    Skip(g, 28, "Curse of Recklessness", "Rank 1 is enough", 2)
    Add(g, "Curse of Tongues", { optional = true, note = "Optional: slows casters (caster mobs, PvP)" })
    Add(g, "Health Funnel", { optional = true, note = "Optional: heals your demon. Between pulls a bandage or a resummon is often better" })
    One(g, "Unending Breath", 16, nil, "Optional: underwater quests", true)
    One(g, "Ritual of Summoning", 20, nil, "Optional: summons your group to a dungeon (Meeting Stones don't on Forever; needs you + 2)", true)
    One(g, "Eye of Kilrogg", 22, nil, "Optional: scouting", true)
    One(g, "Sense Demons", 24, nil, "Optional: demon-kill quests", true)
    Add(g, "Banish", { optional = true, note = "Optional: takes a demon or elemental out of the fight" })
    Add(g, "Shadow Ward", { optional = true, note = "Optional: absorbs Shadow damage" })
    -- skip (all three guides)
    Skip(g, 10, "Drain Soul", "Rank 1 is enough", 2)
    Skip(g, 4, "Curse of Weakness", "Your demon takes the hits, and the curse slot has better uses")
    Skip(g, 20, "Rain of Fire", "Hellfire is your AoE")
    Skip(g, 24, "Drain Mana", "Life Tap covers your mana")
    Skip(g, 26, "Detect Invisibility", "Rarely needed while questing")
    Skip(g, 30, "Subjugate Demon", "Your own demon does the job")
    Skip(g, 48, "Soul Fire", "Long cast, and each cast costs a Soul Shard")
end

--------------------------------------------------------------------------------
-- Affliction
--------------------------------------------------------------------------------
do
    local g = New("affliction", "Affliction", "Affliction")
    Core(g)
    Add(g, "Shadow Bolt", { note = "Keep it current" })
    Add(g, "Immolate", { to = 3, note = "Keep it current to 20" })
    Add(g, "Immolate", { from = 4, optional = true, note = "Optional: later ranks are mainly for single pulls" })
    Talent(g, "Siphon Life")
    One(g, "Searing Pain", 18, 1, "Optional: a cheap Fire finisher instead of the wand. Rank 1 only", true)
    Utility(g)
    Skip(g, 26, "Searing Pain", "Rank 1 is enough", 2)
    Skip(g, 28, "Create Firestone", "Its Fire bonus does little for Affliction: Create Spellstone from 36")
    table.insert(CUI.LevelGuides.WARLOCK, g)
end

--------------------------------------------------------------------------------
-- Demonology
--------------------------------------------------------------------------------
do
    local g = New("demonology", "Demonology", "Demonology")
    Core(g)
    Add(g, "Searing Pain", { note = "Keep it current: keeps Demonic Brand up" })
    Add(g, "Immolate", { to = 3, note = "Keep it current to 20" })
    Add(g, "Immolate", { from = 4, optional = true, note = "Optional: later ranks are mainly for single pulls" })
    Add(g, "Shadow Bolt", { from = 2, optional = true, note = "Optional: only to open on fresh mobs; the wand is your filler until 30" })
    One(g, "Create Firestone", 28, 1, "Use it until Create Spellstone at 36")
    Utility(g)
    Skip(g, 36, "Create Firestone", "Switch to Create Spellstone at 36", 2)
    table.insert(CUI.LevelGuides.WARLOCK, g)
end

--------------------------------------------------------------------------------
-- Destruction
--------------------------------------------------------------------------------
do
    local g = New("destruction", "Destruction", "Destruction")
    Core(g)
    Add(g, "Shadow Bolt", { note = "Keep it current" })
    Add(g, "Immolate", { note = "Keep it current (Conflagrate eats it)" })
    Add(g, "Shadowburn", { note = "Instant finisher (Forever: trained at 20)" })
    Add(g, "Conflagrate", { note = "Eats Immolate for a big Fire hit (Forever: trained at 25)" })
    Talent(g, "Incinerate")
    One(g, "Create Firestone", 28, 1, "Use it until Spellstone at 36 (Solo Build); back to Firestone at 40 in the Dungeon Build")
    Add(g, "Create Firestone", { from = 2, optional = true, note = "Optional: Dungeon Build only" })
    Add(g, "Searing Pain", { optional = true, note = "Optional: good for PvP, but Shadow Bolt is the better filler" })
    Utility(g)
    table.insert(CUI.LevelGuides.WARLOCK, g)
end

--------------------------------------------------------------------------------
-- Quick reference on the settings page for the loaded guide.
--------------------------------------------------------------------------------
local DEMONS = { "Demon spells", "Grimoires from the Demon Trainer (not in this list). Voidwalker: Torment every 10 levels (after 20 only for AoE pulls), Sacrifice every 8 (shield for bad pulls), Consume Shadows only if it's your main pet, Suffering for AoE pulls. Sayaad: Lash of Pain every 8 from 20, Seduction one rank (optional). Skip Soothing Kiss and Lesser Invisibility." }
local PETS = { "Pets", "Voidwalker tanks 10-20, then the Sayaad (Succubus or Incubus). Felhunter comes from a class quest at 30. Send the demon in first and wait a second before your DoTs (opening with Immolate can pull the mob off it). Between pulls, bandage or resummon rather than Health Funnel; a fresh Sayaad costs a Soul Shard." }
local LEGACY = { "Legacy points", "1 each at 25, 45 and 60, at 150/225/300 in a crafting profession and for the Novice and Experienced Spelunker achievements. Thrill of Adventure (health + mana on kills outside dungeons), Well Rested (5 points) into Talented, Bountiful Harvest for gathering gold, Working Overtime for professions." }
local PROFS = { "Professions", "Tailoring + Enchanting (disenchant your own crafts). Engineering's Reagent Bot saves town trips. Gathering makes decent money. Camp Tent (Leatherworking, rested XP) matters most; then Mana Well, Incense Candle, First Aid Kit, Camp Chair, Fish Bowl, Enchanted Lute." }
local CONS = { "Consumables & gear", "Spell power elixirs and food (Well Fed = +5% kill XP). Save mana potions for long fights; Life Tap covers most mana. Lesser Magic Wand (5) and Greater Magic Wand (13) from the AH or an Enchanter: the wand is your filler until 30. Sell starting gear and food at login to pay for Immolate." }

local TIPS = {
    affliction = {
        { "Leveling", "DoTs (Corruption, Bane of Agony, Immolate) and let the demon tank; wand until 30, then drain tank with Drain Life from Rank 3. Fear the second mob on double pulls." },
        { "Talents", "Improved Corruption 5/5 (first point is the big one), Suppression, Unholy Power, Demonic Energies, Improved Drains, Amplify Curse, Improved Bane of Agony, Pandemic, Improved Life Tap, Siphon Life (late on purpose), Soul Siphon, Shadow Mastery (42-46), Wrack (47), Malevolence (48-52). Or respec at 40: Improved Life Tap, Shadow Mastery and Wrack in; Unholy Power back at 41-45, Demonic Energies 46-47." },
        PETS, DEMONS, LEGACY, PROFS, CONS,
    },
    demonology = {
        { "Leveling", "Your demon does much of the damage, so you need less gear. Searing Pain keeps Demonic Brand up. Demon tanks one mob, you fear the other." },
        { "Talents", "Unholy Power, Demonic Energies, Fel Vitality, Master Summoner, Improved Sayaad, Demonic Brand (all three around 25-27), Demonic Embrace 1, then Demonic Sacrifice, Soul Link, Demonic Knowledge, Fel Domination, Master Demonologist, Demonic Pact at 40. Last 20 in Affliction: Improved Corruption, Improved Life Tap, Suppression, Improved Drains, Pandemic." },
        { "Pets", "Voidwalker 10-20, Sayaad 20-40 (re-link Soul Link after a resummon). At 40, sacrifice the Imp (Demonic Sacrifice); Demonic Pact keeps Burning Shadow up." },
        DEMONS, LEGACY, PROFS, CONS,
    },
    destruction = {
        { "Leveling", "Slower solo than Affliction or Demonology, strong in groups. Immolate, Conflagrate, Shadow Bolt, Shadowburn to finish. Incinerate (talent at 40) is the Dungeon Build filler." },
        { "Talents", "Solo: Bane, Cataclysm, Aftermath, Shadowburn, Molten Skin 2, Conflagrate, then Unholy Power, Demonic Energies 1, Improved Life Tap, Suppression, Improved Drains, Agonizing Flames, Amplify Curse, Improved Bane of Agony, Pandemic, Malevolence, Fire and Brimstone (Wowhead's order adds up to 52: check it). Dungeon: Bane, Cataclysm, Aftermath, Shadowburn, Ruin 3, Conflagrate, Agonizing Flames, Bane of Havoc, Fire and Brimstone, Shadow and Flame, Incinerate, Suppression, Improved Imp, Improved Life Tap, Improved Corruption, Amplify Curse, Pandemic." },
        { "Dungeons", "Keep the Imp out: Firebolt (8, 18, then every 10 from 28), Blood Pact for group Stamina (14, 26, 38, 50), Fire Shield on the tank (every 10 from 24). Hellfire for AoE." },
        PETS, DEMONS, LEGACY, PROFS, CONS,
    },
}
for _, g in ipairs(CUI.LevelGuides.WARLOCK) do g.tips = TIPS[g.key] end
