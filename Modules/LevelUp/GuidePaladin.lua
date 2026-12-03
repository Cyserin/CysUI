--------------------------------------------------------------------------------
-- Cys's UI - level-up spell guides: Paladin (WoW Forever)
--
-- Built from Wowhead's WoW Forever leveling guides (patch 1.60.1): Holy, Retribution and Protection.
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
CUI.LevelGuides.PALADIN = CUI.LevelGuides.PALADIN or {}

-- Rank levels. Most match Classic, which Forever kept. Holy Strike (8 ranks) and Seal of Fury (7 ranks) are
-- Forever spells. All rank levels checked against Wowhead's Forever ability lists (3 Dec 2026); the talent spells'
-- first rank (Holy Shield, Holy Shock) comes from the talent, so its level here is only a placeholder.
local RANKS = {
    ["Seal of Righteousness"] = { 1, 10, 18, 26, 34, 42, 50, 58 },
    ["Holy Light"]            = { 1, 6, 14, 22, 30, 38, 46, 54, 60 },
    ["Blessing of Might"]     = { 4, 12, 22, 32, 42, 52, 60 },
    ["Holy Strike"]           = { 6, 12, 20, 28, 36, 44, 52, 60 },
    ["Seal of the Crusader"]  = { 6, 12, 22, 32, 42, 52 },
    ["Hammer of Justice"]     = { 8, 24, 40, 54 },
    ["Seal of Fury"]          = { 10, 18, 26, 34, 42, 50, 58 },
    ["Retribution Aura"]      = { 16, 26, 36, 46, 56 },
    ["Consecration"]          = { 20, 30, 40, 50, 60 },
    ["Seal of Command"]       = { 20, 30, 40, 50, 60 },
    ["Exorcism"]              = { 20, 28, 36, 44, 52, 60 },
    ["Flash of Light"]        = { 20, 26, 34, 42, 50, 58 },
    ["Seal of Light"]         = { 30, 40, 50, 60 },
    ["Divine Shield"]         = { 34, 50 },
    ["Hammer of Wrath"]       = { 44, 52, 60 },
    ["Blessing of Wisdom"]    = { 14, 24, 34, 44, 54, 60 },
    ["Redemption"]            = { 12, 24, 36, 48, 60 },
    ["Lay on Hands"]          = { 10, 30, 50 },
    ["Holy Wrath"]            = { 50, 60 },
}

local function Add(g, spell, opts)
    opts = opts or {}
    for rank, level in ipairs(RANKS[spell]) do
        if not opts.from or rank >= opts.from then
            local e = { level = level, spell = spell, rank = rank, optional = opts.optional }
            if rank == 1 or opts.noteAll or (opts.from and rank == opts.from) then e.note = opts.note end
            g.spells[#g.spells + 1] = e
        end
    end
end

-- one rank only (rank = nil for spells without ranks)
local function One(g, spell, level, rank, note, optional)
    g.spells[#g.spells + 1] = { level = level, spell = spell, rank = rank, note = note, optional = optional }
end

-- higher ranks of a talent spell (rank 1 comes from the talent itself)
local function Talent(g, spell, levels)
    for rank, level in ipairs(levels) do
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

-- what every Paladin buys, whatever the spec
local function Shared(g)
    One(g, "Judgement", 4, nil, "Learn it at 4 (no ranks). On Forever it no longer uses up your seal")
    Add(g, "Holy Light", { note = "Main heal and self-heal: heal with spells instead of eating, then drink" })
    Add(g, "Blessing of Might", { note = "Your only blessing before 14" })
    Add(g, "Hammer of Justice", { note = "Stun: interrupts, runners, and set-ups for Judgement" })
    Add(g, "Divine Shield", { note = "Emergency button: save it for when a pull goes wrong" })
    Add(g, "Redemption", { note = "Resurrection" })
    One(g, "Lay on Hands", 10, 1, "First rank only: an emergency full heal")
    One(g, "Purify", 8, nil, "Cheap: removes poison and disease until Cleanse")
    One(g, "Blessing of Freedom", 18, nil, "Breaks roots and slows")
    One(g, "Cleanse", 42, nil, "Replaces Purify and also removes magic")
    One(g, "Summon Warhorse", 40, nil, "Free at 40")
    Skip(g, 24, "Blessing of Protection", "first rank is enough while leveling", 2)
    Skip(g, 24, "Turn Undead", "rarely used while leveling")
end

--------------------------------------------------------------------------------
-- Retribution: two-handed melee with Seal of Command from 20 and Unsealed Wrath from 40.
--------------------------------------------------------------------------------
do
    local g = New("retribution", "Retribution", "Retribution")
    Shared(g)
    -- Righteousness: every rank until 20, Command takes over, then back again once Unsealed Wrath (40) spends Command stacks
    for rank, level in ipairs(RANKS["Seal of Righteousness"]) do
        local e = { level = level, spell = "Seal of Righteousness", rank = rank }
        if rank == 1 then e.note = "Your seal until 20, with the highest-DPS weapon of any speed" end
        if level > 20 and level < 40 then
            e.buyAt = 40
            e.note = "Seal of Command replaces it from 20. At 40 buy the ranks you skipped for Unsealed Wrath (each rank needs the one before it)"
        elseif level >= 40 then
            e.note = "Unsealed Wrath: one Righteousness swing spends your stored Command stacks"
        end
        g.spells[#g.spells + 1] = e
    end
    Add(g, "Holy Strike", { note = "Use on cooldown: it refreshes your Judgements" })
    Add(g, "Seal of the Crusader", { note = "Before the pull: Crusader, then Judgement on elites and bosses" })
    Add(g, "Retribution Aura")
    Add(g, "Seal of Command", { note = "Main seal from 20: best with slow two-handers (2.8 speed or slower)" })
    Add(g, "Consecration", { note = "Your AoE: first priority on packs, on single targets only if mana allows" })
    Add(g, "Flash of Light", { note = "Cheap, quick self-heal" })
    Add(g, "Exorcism", { optional = true, note = "Only if you fight Undead or Demons" })
    Add(g, "Hammer of Wrath", { note = "Finisher on targets under 20% health" })
    One(g, "Devotion Aura", 1, 1, "First rank only", true)
    One(g, "Blessing of Protection", 10, 1, "First rank only", true)
    One(g, "Divine Protection", 6, 1, "First rank only", true)
    Skip(g, 10, "Seal of Fury", "only if you tank")
    Skip(g, 22, "Seal of Justice", "not useful for solo Retribution")
    Skip(g, 22, "Concentration Aura", "not needed while leveling")
    Skip(g, 46, "Blessing of Sacrifice", "skip, or rank 1 only for PvP")
    Skip(g, 50, "Holy Wrath", "rarely used")
    table.insert(CUI.LevelGuides.PALADIN, g)
end

--------------------------------------------------------------------------------
-- Protection: Seal of Fury tanking with Pursuit of Justice early; Holy Shield after a respec.
--------------------------------------------------------------------------------
do
    local g = New("protection", "Protection", "Protection", "Tank")
    Shared(g)
    Add(g, "Holy Strike", { note = "Core tank button; sync it with Judgement for mana" })
    Add(g, "Seal of Fury", { note = "Keep it on while tanking" })
    One(g, "Righteous Fury", 16, nil, "Put it on before you engage")
    Add(g, "Retribution Aura", { note = "Put it on before you engage" })
    Add(g, "Consecration", { note = "Pre-place it before pulls; skip it when mana is low" })
    Add(g, "Seal of the Crusader", { note = "For the first Judgement's debuff; skip it if the mob dies in under 20-30 seconds" })
    Add(g, "Flash of Light", { note = "Quick self-heal" })
    Add(g, "Hammer of Wrath", { note = "When tanking 0-1 targets" })
    Add(g, "Exorcism", { optional = true, note = "Only against Undead or Demons" })
    Add(g, "Holy Wrath", { optional = true, note = "Only against Undead or Demons" })
    Talent(g, "Holy Shield", { 30, 40, 50, 60 })
    Skip(g, 10, "Seal of Righteousness", "Seal of Fury takes over from 10", 2)
    Skip(g, 22, "Seal of Justice", "rarely useful before max level")
    Skip(g, 28, "Shadow Resistance Aura", "rarely useful before max level")
    Skip(g, 32, "Frost Resistance Aura", "rarely useful before max level")
    Skip(g, 36, "Fire Resistance Aura", "rarely useful before max level")
    Skip(g, 40, "Blessing of Light", "a Holy Paladin in the group can buff it instead")
    table.insert(CUI.LevelGuides.PALADIN, g)
end

--------------------------------------------------------------------------------
-- Holy: heals dungeons; quests as a "shockadin" (Holy Shock kept in the off-spec from 40).
--------------------------------------------------------------------------------
do
    local g = New("holy", "Holy", "Holy", "Healer")
    Shared(g)
    Add(g, "Flash of Light", { note = "Cheap, quick heal" })
    Add(g, "Seal of Righteousness", { note = "Questing seal" })
    Add(g, "Seal of the Crusader", { note = "Judge it first on mobs that will live long enough" })
    Add(g, "Holy Strike", { note = "Questing damage" })
    Add(g, "Retribution Aura")
    Add(g, "Consecration", { note = "Last in the questing rotation" })
    Add(g, "Seal of Light")
    Add(g, "Blessing of Wisdom", { note = "Mana for you and other casters" })
    Add(g, "Exorcism", { optional = true, note = "Only against Undead or Demons" })
    Talent(g, "Holy Shock", { 30, 40, 48, 56 })
    One(g, "Seal of Fury", 10, 1, "Skip to save gold", true)
    One(g, "Righteous Fury", 16, nil, "Skip to save gold", true)
    One(g, "Seal of Justice", 22, nil, "Skip to save gold", true)
    table.insert(CUI.LevelGuides.PALADIN, g)
end

--------------------------------------------------------------------------------
-- Quick reference on the settings page for the loaded guide.
--------------------------------------------------------------------------------
local TIPS = {
    retribution = {
        { "Seals", "Righteousness from 1 to 19 with your highest-DPS weapon. Command from 20 with slow two-handers; if two weapons are close, take the slower one. From 40 (Unsealed Wrath), store up to 3 Command stacks, swap to Righteousness for one swing to spend them, then back to Command." },
        { "Single target", "Crusader + Judgement before the pull on elites and bosses. Then Judgement on cooldown, Hammer of Wrath under 20%, Holy Strike on cooldown, Exorcism on Undead or Demons, Consecration only if mana allows." },
        { "AoE", "Consecration first; it hits the first four enemies in it. Avoid hard casts, since they reset your swing timer." },
        { "Tricks", "Stun (Hammer of Justice) or Repentance, then Judge: Command deals double damage to incapacitated targets. Blessing of Wisdom when mana matters more than damage." },
        { "Talents", "10-14 Benediction 5, 15-16 Improved Judgement 2, 17-19 Sanctified Judgement 3, 20 Seal of Command, 21-22 Pursuit of Justice 2, 23-24 Conviction 2, 25 Sacred Arbiter, 26-28 Two-Handed Weapon Spec 3, 29 Conviction 3, 30-32 Vengeance 3, 33 Repentance, 34 Unyielding Faith 1, 35-39 Champion of the Light 5, 40 Unsealed Wrath, 41-45 Divine Strength 5, 46-50 Improved Seals 5, 51-52 Holy Conduit 2, 53-57 Divine Intellect 5, 58-60 Precision 2. With the Talented legacy perk, start at 5 instead of 10." },
        { "Gear", "Attack power (or Strength) plus spell power. Slow two-handers for Command, such as Wolfsbane, Corpsemaker or Ravager. Mail and plate are usable on Forever." },
    },
    protection = {
        { "Before the pull", "Righteous Fury and Retribution Aura on. Pre-place Consecration and put up Holy Shield (talent)." },
        { "Rotation", "Seal of Fury up while tanking. Judgement is off the global cooldown, so weave it with Holy Strike (they share a cooldown until Improved Judgement). Consecration when mana allows. Holy Shield before Holy Strike once you have Shieldsworn. Hammer of Wrath on 0-1 targets, Exorcism and Holy Wrath on Undead or Demons." },
        { "Mana", "Sync Judgement and Holy Strike so the 5-second rule kicks in. Drop Consecration first when mana is low." },
        { "Talents", "Benediction early (Deflection is the alternative), Pursuit of Justice 2/2 at 21 as the top priority. Sanctified Judgement for single-target questing mana; Shield Specialization for multi-target with Holy Shield. Holy Shield needs a respec at 30-40 and slows leveling a little." },
        { "Weapons", "Non-spell-power weapons early (spell power weapons carry a damage penalty); from the mid levels a spell power weapon is better, especially on packs. Blacksmithing is the only early source of spell power mail and plate." },
        { "Blessings", "Blessing of Kings is baseline on Forever, and Salvation can now go on alongside other blessings." },
    },
    holy = {
        { "Healing", "Light's Vigil on the group, then Holy Shock on the same target. Holy Light on Infusion of Light procs. Holy Shock when there's no time to cast. Flash of Light for cheap quick heals, Holy Light for big slow ones." },
        { "Questing", "Crusader + Judgement on mobs that live long enough, Seal of Righteousness up, then Holy Shock, Judgement, Holy Strike, Exorcism on Undead or Demons, Consecration." },
        { "Talents", "Early: Reverence (mana for dungeon healing) or Pursuit of Justice (speed); both end up the same. At 40: dual spec. Full Holy for Light's Vigil in dungeons, shockadin off-spec (keeps Holy Shock) for questing." },
        { "Gear", "Cloth and leather with healing and spell power while leveling. Weapon: Enchant Weapon - Revelation." },
    },
}
for _, g in ipairs(CUI.LevelGuides.PALADIN) do g.tips = TIPS[g.key] end
