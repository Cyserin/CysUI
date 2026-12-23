CysUI:RegisterModule({
    key = "upgrade", name = "Cys's Upgrade",
    desc = "Scores gear with stat weights you choose and marks bag items that beat what you have equipped.",
    open = function() CysUI:OpenConfig("Upgrade") end,
    body = function(...)
local ADDON_NAME, addon = ...
local CC = C_Container or { GetContainerNumSlots = GetContainerNumSlots, GetContainerItemLink = GetContainerItemLink }
local CysUpgrade = CreateFrame("Frame", "CysUpgradeFrame", UIParent)
-- what you wear in a slot. While you ride with the Carrot on a Stick on, that is the trinket that comes back (Trinkets module)
local function WornLink(slot)
    local TR = (slot == 13 or slot == 14) and CysUI and CysUI.Trinkets
    if TR and TR.WornLink then return TR.WornLink(slot) end
    local fish = (slot == 16 or slot == 17) and CysUI and CysUI.Fishing -- the weapons that come back after fishing
    if fish and fish.WornLink then return fish.WornLink(slot) end
    return GetInventoryItemLink("player", slot)
end
_G["CysUpgrade"] = CysUpgrade

CysUpgrade:RegisterEvent("PLAYER_LOGIN")
CysUpgrade:RegisterEvent("PLAYER_LOGOUT")
CysUpgrade:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
CysUpgrade:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED")
CysUpgrade:RegisterEvent("PLAYER_LEVEL_UP")
pcall(CysUpgrade.RegisterEvent, CysUpgrade, "CHARACTER_POINTS_CHANGED")
pcall(CysUpgrade.RegisterEvent, CysUpgrade, "PLAYER_TALENT_UPDATE")

-- Ready-made leveling sets: one profile per level range, picked by your level when "Switch by level" is on.
-- ALL OF THESE come from WoW Forever beta advice (level 30 cap, Nov 2026 guides: wow.gg, Warcraft Tavern, the
-- shaman tank guide). Expect them to change as the game is tuned and the level cap rises; revisit at 60.
-- Earth Warden (Shaman tank), from the WoW Forever shaman tank guide's weights (Conquest Capped, level 30 beta
-- testing) and its talent order: fast weapon until Stormstrike (~25), slow after; spell power climbs with
-- Spirit Weapons and Fire Nova at 30. Starting points, meant to be tuned.
local LEVEL_SETS = {
    ["Earth Warden"] = {
        class = "SHAMAN", label = "Earth Warden", tree = 2,
        { min = 1, max = 24, name = "Earth Warden tank 1-24", rows = {
            { key = "ITEM_MOD_STAMINA_SHORT", weight = 4.5 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 4 },
            { key = "ITEM_MOD_STRENGTH_SHORT", weight = 2.5 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 1.5 },
            { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 3 },
            { key = "ITEM_MOD_ATTACK_SPEED", weight = -5 } } },
        { min = 25, max = 29, name = "Earth Warden tank 25-29", rows = {
            { key = "ITEM_MOD_STAMINA_SHORT", weight = 4.5 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 4 },
            { key = "ITEM_MOD_STRENGTH_SHORT", weight = 2 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 2 },
            { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 2.5 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 3 },
            { key = "ITEM_MOD_ATTACK_SPEED", weight = 5 } } },
        { min = 30, max = 60, name = "Earth Warden tank 30+", rows = {
            { key = "ITEM_MOD_STAMINA_SHORT", weight = 4.5 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 4 },
            { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 4 }, { key = "ITEM_MOD_STRENGTH_SHORT", weight = 2 },
            { key = "ITEM_MOD_INTELLECT_SHORT", weight = 2 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 4 },
            { key = "ITEM_MOD_ATTACK_SPEED", weight = 5 } } },
    },
    -- Enhancement: slow two-hander throughout; Windfury at 30 makes weapon damage and Hit lead, Intellect climbs.
    -- Expertise is weighted as if items list it in % like Hit; adjust once real Forever items show it. Attack Power = 1.
    ["Enhancement"] = {
        class = "SHAMAN", label = "Enhancement", tree = 2,
        { min = 1, max = 29, name = "Enhancement 1-29", rows = { { key = "ITEM_MOD_EXPERTISE_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_WEAPON_DPS", weight = 12 }, { key = "ITEM_MOD_CRIT_RATING_SHORT", weight = 12 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 10 }, { key = "ITEM_MOD_STRENGTH_SHORT", weight = 2 }, { key = "ITEM_MOD_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 1.2 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.5 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.5 }, { key = "ITEM_MOD_ATTACK_SPEED", weight = 5 } } },
        { min = 30, max = 60, name = "Enhancement 30+", rows = { { key = "ITEM_MOD_EXPERTISE_RATING_SHORT", weight = 12 }, { key = "ITEM_MOD_WEAPON_DPS", weight = 16 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 14 }, { key = "ITEM_MOD_CRIT_RATING_SHORT", weight = 12 }, { key = "ITEM_MOD_STRENGTH_SHORT", weight = 2 }, { key = "ITEM_MOD_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 1 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 0.5 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.4 }, { key = "ITEM_MOD_ATTACK_SPEED", weight = 8 } } },
    },
    -- Elemental: Spell Power and Intellect lead while leveling (mobs at your level); Haste and Spell Pierce join at 30.
    -- Spell Damage = 1.
    ["Elemental"] = {
        class = "SHAMAN", label = "Elemental", tree = 1,
        { min = 1, max = 29, name = "Elemental 1-29", rows = { { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_SPELL_HIT_RATING_SHORT", weight = 6 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.6 }, { key = "ITEM_MOD_POWER_REGEN0_SHORT", weight = 1 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.4 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.3 } } },
        { min = 30, max = 60, name = "Elemental 30+", rows = { { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_HIT_RATING_SHORT", weight = 9 }, { key = "ITEM_MOD_HASTE_RATING_SHORT", weight = 9 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 7 }, { key = "ITEM_MOD_SPELL_PENETRATION_SHORT", weight = 0.8 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.5 }, { key = "ITEM_MOD_POWER_REGEN0_SHORT", weight = 1 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.3 } } },
    },
    -- Restoration: solo leveling keeps some spell damage; from 30 it's dungeon healing:
    -- Healing Power > Intellect > Haste > MP5 > Spirit > Crit. Healing = 1.
    ["Restoration"] = {
        class = "SHAMAN", label = "Restoration", tree = 3,
        { min = 1, max = 29, name = "Restoration 1-29", rows = { { key = "ITEM_MOD_SPELL_HEALING_DONE_SHORT", weight = 1 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 0.6 }, { key = "ITEM_MOD_POWER_REGEN0_SHORT", weight = 1.5 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.6 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.5 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 6 } } },
        { min = 30, max = 60, name = "Restoration 30+", rows = { { key = "ITEM_MOD_SPELL_HEALING_DONE_SHORT", weight = 1 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.8 }, { key = "ITEM_MOD_HASTE_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_POWER_REGEN0_SHORT", weight = 1.8 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.5 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 5 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.3 } } },
    },
    -- Arms (wow.gg): Weapon Damage > Hit > Crit > Strength > Agility > Stamina; strongest slow 2H. AP = 1.
    ["Warrior Arms"] = {
        class = "WARRIOR", label = "Arms", tree = 1,
            { min = 1, max = 60, name = "Arms", rows = { { key = "ITEM_MOD_WEAPON_DPS", weight = 14 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 12 }, { key = "ITEM_MOD_CRIT_RATING_SHORT", weight = 11 }, { key = "ITEM_MOD_EXPERTISE_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_STRENGTH_SHORT", weight = 2 }, { key = "ITEM_MOD_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 1.2 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.5 }, { key = "ITEM_MOD_ATTACK_SPEED", weight = 4 } } },
    },
    -- Fury (wow.gg): Weapon Damage > Hit > Crit > Strength > Agility > Stamina; dual wield after Dual Wield Specialization, so no speed preference.
    ["Warrior Fury"] = {
        class = "WARRIOR", label = "Fury", tree = 2,
            { min = 1, max = 60, name = "Fury", rows = { { key = "ITEM_MOD_WEAPON_DPS", weight = 14 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 13 }, { key = "ITEM_MOD_CRIT_RATING_SHORT", weight = 12 }, { key = "ITEM_MOD_EXPERTISE_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_STRENGTH_SHORT", weight = 2 }, { key = "ITEM_MOD_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 1.2 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.5 } } },
    },
    -- Protection (wow.gg): Weapon Damage > Hit > Strength > Agility > Armor > Stamina > Crit; shield + 1H.
    ["Warrior Tank"] = {
        class = "WARRIOR", label = "Protection", tree = 3,
            { min = 1, max = 60, name = "Protection tank", rows = { { key = "ITEM_MOD_WEAPON_DPS", weight = 10 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 10 }, { key = "ITEM_MOD_STRENGTH_SHORT", weight = 2 }, { key = "ITEM_MOD_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 1.5 }, { key = "RESISTANCE0_NAME", weight = 0.1 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 1.5 }, { key = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", weight = 1.5 }, { key = "ITEM_MOD_DODGE_RATING_SHORT", weight = 10 }, { key = "ITEM_MOD_PARRY_RATING_SHORT", weight = 10 }, { key = "ITEM_MOD_BLOCK_RATING_SHORT", weight = 5 }, { key = "ITEM_MOD_BLOCK_VALUE_SHORT", weight = 0.5 }, { key = "ITEM_MOD_CRIT_RATING_SHORT", weight = 4 } } },
    },
    -- Holy (wow.gg): Healing Power > Intellect > MP5 > Spirit > Crit (dungeon healing).
    ["Paladin Holy"] = {
        class = "PALADIN", label = "Holy", tree = 1,
            { min = 1, max = 60, name = "Holy", rows = { { key = "ITEM_MOD_SPELL_HEALING_DONE_SHORT", weight = 1 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.8 }, { key = "ITEM_MOD_POWER_REGEN0_SHORT", weight = 1.5 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.5 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 5 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.3 } } },
    },
    -- Protection (wow.gg): Weapon Damage > Hit > Strength > Intellect > Spell Power > Stamina > Armor; needs a shield.
    ["Paladin Prot"] = {
        class = "PALADIN", label = "Protection", tree = 2,
            { min = 1, max = 60, name = "Protection tank", rows = { { key = "ITEM_MOD_WEAPON_DPS", weight = 10 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 10 }, { key = "ITEM_MOD_STRENGTH_SHORT", weight = 2 }, { key = "ITEM_MOD_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 0.8 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 1.5 }, { key = "RESISTANCE0_NAME", weight = 0.1 }, { key = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", weight = 1.5 }, { key = "ITEM_MOD_BLOCK_RATING_SHORT", weight = 5 }, { key = "ITEM_MOD_BLOCK_VALUE_SHORT", weight = 0.5 } } },
    },
    -- Paladin AoE (Cys's Paladin Leveling): matches that addon's steps. 1-19 questing with a slow 2-hander;
    -- 20-39 Scepter + shield cleave/AoE (Stamina > Spell Power > Strength > Block > Hit > Defense > Armor > Intellect);
    -- 40+ same, plate and a slow spell power 1-hander. Spell Power = 1. Starting points, meant to be tuned.
    ["Paladin AoE"] = {
        class = "PALADIN", label = "AoE farm", tree = 2,
            { min = 1, max = 19, name = "Paladin AoE 1-19 (2-hander)", rows = { { key = "ITEM_MOD_WEAPON_DPS", weight = 14 }, { key = "ITEM_MOD_STRENGTH_SHORT", weight = 2 }, { key = "ITEM_MOD_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_CRIT_RATING_SHORT", weight = 10 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 10 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 0.8 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.7 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.3 }, { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 0.3 }, { key = "ITEM_MOD_ATTACK_SPEED", weight = 4 } } },
            { min = 20, max = 39, name = "Paladin AoE 20-39", rows = { { key = "ITEM_MOD_STAMINA_SHORT", weight = 1.2 }, { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_STRENGTH_SHORT", weight = 0.6 }, { key = "ITEM_MOD_BLOCK_VALUE_SHORT", weight = 0.5 }, { key = "ITEM_MOD_BLOCK_RATING_SHORT", weight = 4 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 6 }, { key = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", weight = 1 }, { key = "ITEM_MOD_PARRY_RATING_SHORT", weight = 4 }, { key = "ITEM_MOD_DODGE_RATING_SHORT", weight = 4 }, { key = "RESISTANCE0_NAME", weight = 0.05 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.4 }, { key = "ITEM_MOD_WEAPON_DPS", weight = 2 }, { key = "ITEM_MOD_ATTACK_SPEED", weight = 2 } } },
            { min = 40, max = 60, name = "Paladin AoE 40+", rows = { { key = "ITEM_MOD_STAMINA_SHORT", weight = 1.1 }, { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_STRENGTH_SHORT", weight = 0.5 }, { key = "ITEM_MOD_BLOCK_VALUE_SHORT", weight = 0.6 }, { key = "ITEM_MOD_BLOCK_RATING_SHORT", weight = 5 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 6 }, { key = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", weight = 1 }, { key = "ITEM_MOD_PARRY_RATING_SHORT", weight = 4 }, { key = "ITEM_MOD_DODGE_RATING_SHORT", weight = 4 }, { key = "RESISTANCE0_NAME", weight = 0.05 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.4 }, { key = "ITEM_MOD_WEAPON_DPS", weight = 1 }, { key = "ITEM_MOD_ATTACK_SPEED", weight = 3 } } },
    },
    -- Retribution (wow.gg): Weapon Damage > Hit/Expertise > Crit > Strength > Spell Power > Intellect > Agility; 2H.
    ["Paladin Ret"] = {
        class = "PALADIN", label = "Retribution", tree = 3,
            { min = 1, max = 60, name = "Retribution", rows = { { key = "ITEM_MOD_WEAPON_DPS", weight = 14 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 12 }, { key = "ITEM_MOD_EXPERTISE_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_CRIT_RATING_SHORT", weight = 11 }, { key = "ITEM_MOD_STRENGTH_SHORT", weight = 2 }, { key = "ITEM_MOD_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 0.7 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.5 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 0.8 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.5 }, { key = "ITEM_MOD_ATTACK_SPEED", weight = 4 } } },
    },
    -- Beast Mastery (wow.gg): ranged Weapon Damage > Agility > Spirit > Intellect > Stamina > Hit > Crit. Ranged AP = 1.
    ["Hunter BM"] = {
        class = "HUNTER", label = "Beast Mastery", tree = 1,
            { min = 1, max = 60, name = "Beast Mastery", rows = { { key = "ITEM_MOD_RANGED_DPS", weight = 14 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 2 }, { key = "ITEM_MOD_RANGED_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.6 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.6 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.6 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_CRIT_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_HASTE_RATING_SHORT", weight = 6 } } },
    },
    -- Marksmanship: the shared Hunter stats (Warcraft Tavern: Agility, Hit, Attack Power, Crit, Haste) leaning on Hit and Crit; 9% hit cap vs bosses at 60.
    ["Hunter MM"] = {
        class = "HUNTER", label = "Marksmanship", tree = 2,
            { min = 1, max = 60, name = "Marksmanship", rows = { { key = "ITEM_MOD_RANGED_DPS", weight = 14 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 2 }, { key = "ITEM_MOD_RANGED_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 10 }, { key = "ITEM_MOD_CRIT_RATING_SHORT", weight = 10 }, { key = "ITEM_MOD_HASTE_RATING_SHORT", weight = 7 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.5 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.4 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.5 } } },
    },
    -- Survival: the shared Hunter stats with more Agility and some melee weapon damage.
    ["Hunter SV"] = {
        class = "HUNTER", label = "Survival", tree = 3,
            { min = 1, max = 60, name = "Survival", rows = { { key = "ITEM_MOD_RANGED_DPS", weight = 12 }, { key = "ITEM_MOD_WEAPON_DPS", weight = 5 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 2.3 }, { key = "ITEM_MOD_RANGED_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_ATTACK_POWER_SHORT", weight = 0.5 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 10 }, { key = "ITEM_MOD_CRIT_RATING_SHORT", weight = 10 }, { key = "ITEM_MOD_HASTE_RATING_SHORT", weight = 6 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.6 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.4 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.4 } } },
    },
    -- Assassination: Rogue stats (wow.gg / Warcraft Tavern) leaning on Crit for poisons and Hit.
    ["Rogue Assassination"] = {
        class = "ROGUE", label = "Assassination", tree = 1,
            { min = 1, max = 60, name = "Assassination", rows = { { key = "ITEM_MOD_WEAPON_DPS", weight = 13 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 12 }, { key = "ITEM_MOD_CRIT_RATING_SHORT", weight = 12 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 2 }, { key = "ITEM_MOD_EXPERTISE_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_STRENGTH_SHORT", weight = 1 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.5 } } },
    },
    -- Combat (wow.gg): Weapon Damage > Hit > Agility > Crit > Strength > Stamina. AP = 1.
    ["Rogue Combat"] = {
        class = "ROGUE", label = "Combat", tree = 2,
            { min = 1, max = 60, name = "Combat", rows = { { key = "ITEM_MOD_WEAPON_DPS", weight = 14 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 12 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 2.2 }, { key = "ITEM_MOD_CRIT_RATING_SHORT", weight = 11 }, { key = "ITEM_MOD_EXPERTISE_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_STRENGTH_SHORT", weight = 1 }, { key = "ITEM_MOD_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.5 } } },
    },
    -- Subtlety: Rogue stats leaning on Agility (Warcraft Tavern: Agility is the core Rogue stat).
    ["Rogue Subtlety"] = {
        class = "ROGUE", label = "Subtlety", tree = 3,
            { min = 1, max = 60, name = "Subtlety", rows = { { key = "ITEM_MOD_WEAPON_DPS", weight = 13 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 2.4 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 11 }, { key = "ITEM_MOD_CRIT_RATING_SHORT", weight = 11 }, { key = "ITEM_MOD_EXPERTISE_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_STRENGTH_SHORT", weight = 1 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.5 } } },
    },
    -- Discipline (Warcraft Tavern): Healing Power > Intellect > MP5 > Spirit > Crit.
    ["Priest Disc"] = {
        class = "PRIEST", label = "Discipline", tree = 1,
            { min = 1, max = 60, name = "Discipline", rows = { { key = "ITEM_MOD_SPELL_HEALING_DONE_SHORT", weight = 1 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.9 }, { key = "ITEM_MOD_POWER_REGEN0_SHORT", weight = 1.5 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.6 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 6 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.3 } } },
    },
    -- Holy (Warcraft Tavern): Healing Power > Intellect > MP5 > Spirit > Crit.
    ["Priest Holy"] = {
        class = "PRIEST", label = "Holy", tree = 2,
            { min = 1, max = 60, name = "Holy priest", rows = { { key = "ITEM_MOD_SPELL_HEALING_DONE_SHORT", weight = 1 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.8 }, { key = "ITEM_MOD_POWER_REGEN0_SHORT", weight = 1.5 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.7 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 5 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.3 } } },
    },
    -- Shadow: leveling (wow.gg) Spell Power > Crit > Hit > Intellect > Stamina; level 30+ (Warcraft Tavern) Hit > Spell Power > Crit > Intellect > Spirit.
    ["Priest Shadow"] = {
        class = "PRIEST", label = "Shadow", tree = 3,
            { min = 1, max = 29, name = "Shadow 1-29", rows = { { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_SHADOW_DAMAGE_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 7 }, { key = "ITEM_MOD_SPELL_HIT_RATING_SHORT", weight = 5 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.5 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.4 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.4 } } },
            { min = 30, max = 60, name = "Shadow 30+", rows = { { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_SHADOW_DAMAGE_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_HIT_RATING_SHORT", weight = 10 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 7 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.5 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.4 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.3 } } },
    },
    -- Arcane (Warcraft Tavern): Spell Power/Arcane > Hit > Haste > Intellect > Crit > Spirit > MP5; Hit is rare while leveling.
    ["Mage Arcane"] = {
        class = "MAGE", label = "Arcane", tree = 1,
            { min = 1, max = 29, name = "Arcane 1-29", rows = { { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_ARCANE_DAMAGE_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_HIT_RATING_SHORT", weight = 6 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.7 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.6 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 5 }, { key = "ITEM_MOD_HASTE_RATING_SHORT", weight = 5 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.4 } } },
            { min = 30, max = 60, name = "Arcane 30+", rows = { { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_ARCANE_DAMAGE_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_HIT_RATING_SHORT", weight = 10 }, { key = "ITEM_MOD_HASTE_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.6 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 6 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.4 }, { key = "ITEM_MOD_POWER_REGEN0_SHORT", weight = 0.6 } } },
    },
    -- Fire (Warcraft Tavern): Spell Power/Fire > Hit > Crit > Haste > Spirit > MP5; Crit matters most before Pyroblast is reliable at 30.
    ["Mage Fire"] = {
        class = "MAGE", label = "Fire", tree = 2,
            { min = 1, max = 29, name = "Fire 1-29", rows = { { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_FIRE_DAMAGE_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_SPELL_HIT_RATING_SHORT", weight = 6 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.6 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.6 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.4 } } },
            { min = 30, max = 60, name = "Fire 30+", rows = { { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_FIRE_DAMAGE_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_HIT_RATING_SHORT", weight = 10 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_HASTE_RATING_SHORT", weight = 7 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.4 }, { key = "ITEM_MOD_POWER_REGEN0_SHORT", weight = 0.6 } } },
    },
    -- Frost: leveling (wow.gg) Hit > Spell Power > Spirit > Intellect > Crit > Stamina; 30+ (Warcraft Tavern) Spell Power/Frost > Hit > Haste > Crit > Intellect.
    ["Mage Frost"] = {
        class = "MAGE", label = "Frost", tree = 3,
            { min = 1, max = 29, name = "Frost 1-29", rows = { { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_FROST_DAMAGE_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_HIT_RATING_SHORT", weight = 6 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.6 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.6 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 6 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.4 } } },
            { min = 30, max = 60, name = "Frost 30+", rows = { { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_FROST_DAMAGE_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_HIT_RATING_SHORT", weight = 10 }, { key = "ITEM_MOD_HASTE_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 7 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.5 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.4 }, { key = "ITEM_MOD_POWER_REGEN0_SHORT", weight = 0.6 } } },
    },
    -- Affliction: leveling (wow.gg) Spell Power > Hit > Intellect > Spirit > Crit > Stamina > Haste; 30+ (Warcraft Tavern) Spell Power/Shadow > Crit > Hit.
    ["Warlock Affliction"] = {
        class = "WARLOCK", label = "Affliction", tree = 1,
            { min = 1, max = 29, name = "Affliction 1-29", rows = { { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_SHADOW_DAMAGE_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_HIT_RATING_SHORT", weight = 6 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.6 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.6 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 5 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.5 }, { key = "ITEM_MOD_HASTE_RATING_SHORT", weight = 3 } } },
            { min = 30, max = 60, name = "Affliction 30+", rows = { { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_SHADOW_DAMAGE_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_SPELL_HIT_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.5 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.4 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.4 }, { key = "ITEM_MOD_HASTE_RATING_SHORT", weight = 2 } } },
    },
    -- Demonology (Warcraft Tavern): Spell Power > Fire/Shadow Damage > Hit > Crit.
    ["Warlock Demonology"] = {
        class = "WARLOCK", label = "Demonology", tree = 2,
            { min = 1, max = 60, name = "Demonology", rows = { { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_SHADOW_DAMAGE_SHORT", weight = 0.8 }, { key = "ITEM_MOD_SPELL_FIRE_DAMAGE_SHORT", weight = 0.5 }, { key = "ITEM_MOD_SPELL_HIT_RATING_SHORT", weight = 9 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 7 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.5 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.5 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.6 } } },
    },
    -- Destruction (Warcraft Tavern): Spell Power/Fire > Crit > Hit.
    ["Warlock Destruction"] = {
        class = "WARLOCK", label = "Destruction", tree = 3,
            { min = 1, max = 60, name = "Destruction", rows = { { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_FIRE_DAMAGE_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_SHADOW_DAMAGE_SHORT", weight = 0.5 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 9 }, { key = "ITEM_MOD_SPELL_HIT_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.5 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.4 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.4 } } },
    },
    -- Balance (wow.gg): Spell Power > Intellect > Crit > Haste > Spirit.
    ["Druid Balance"] = {
        class = "DRUID", label = "Balance", tree = 1,
            { min = 1, max = 60, name = "Balance", rows = { { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.6 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 7 }, { key = "ITEM_MOD_HASTE_RATING_SHORT", weight = 6 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.5 }, { key = "ITEM_MOD_SPELL_HIT_RATING_SHORT", weight = 5 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.4 } } },
    },
    -- Feral (wow.gg, cat and bear alike): Weapon Damage > Hit/Expertise > Crit > Strength > Agility > Stamina; weapon speed doesn't matter in forms.
    ["Druid Feral"] = {
        class = "DRUID", label = "Cat", tree = 2,
            { min = 1, max = 60, name = "Feral cat", rows = { { key = "ITEM_MOD_WEAPON_DPS", weight = 14 }, { key = "ITEM_MOD_FERAL_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 12 }, { key = "ITEM_MOD_EXPERTISE_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_CRIT_RATING_SHORT", weight = 11 }, { key = "ITEM_MOD_STRENGTH_SHORT", weight = 2 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 1.5 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 0.5 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.3 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.2 } } },
    },
    -- Bear: the same Feral list leaning on Stamina, Agility and Armor (not named 'tank' so staves stay allowed).
    ["Druid Bear"] = {
        class = "DRUID", label = "Bear", tree = 2,
            { min = 1, max = 60, name = "Feral bear", rows = { { key = "ITEM_MOD_WEAPON_DPS", weight = 10 }, { key = "ITEM_MOD_FERAL_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_ATTACK_POWER_SHORT", weight = 1 }, { key = "ITEM_MOD_HIT_RATING_SHORT", weight = 10 }, { key = "ITEM_MOD_EXPERTISE_RATING_SHORT", weight = 8 }, { key = "ITEM_MOD_STAMINA_SHORT", weight = 1.5 }, { key = "ITEM_MOD_AGILITY_SHORT", weight = 1.8 }, { key = "RESISTANCE0_NAME", weight = 0.1 }, { key = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", weight = 1.5 }, { key = "ITEM_MOD_DODGE_RATING_SHORT", weight = 10 }, { key = "ITEM_MOD_STRENGTH_SHORT", weight = 1.5 }, { key = "ITEM_MOD_CRIT_RATING_SHORT", weight = 4 } } },
    },
    -- Restoration (wow.gg): Spell Power > Intellect > Spirit > Crit > Haste (healing counted first).
    ["Druid Resto"] = {
        class = "DRUID", label = "Restoration", tree = 3,
            { min = 1, max = 60, name = "Druid restoration", rows = { { key = "ITEM_MOD_SPELL_HEALING_DONE_SHORT", weight = 1 }, { key = "ITEM_MOD_SPELL_POWER_SHORT", weight = 0.4 }, { key = "ITEM_MOD_INTELLECT_SHORT", weight = 0.8 }, { key = "ITEM_MOD_SPIRIT_SHORT", weight = 0.8 }, { key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT", weight = 5 }, { key = "ITEM_MOD_HASTE_RATING_SHORT", weight = 5 }, { key = "ITEM_MOD_POWER_REGEN0_SHORT", weight = 1.2 } } },
    },
}
CysUpgrade.LEVEL_SETS = LEVEL_SETS

-- Tank weights: a Survival side and a Threat side, blended (default 60% survival). Both sides are SixtyUpgrades'
-- WoW Forever presets for Protection: Mitigation EP (per point of Stamina) and Threat EP (per point of Attack
-- Power). The Threat side is halved so one point of Strength weighs the same on both sides, then
-- weight = survival% x Survival + (1 - survival%) x Threat. Paladins add Intellect / Spell Power to the threat
-- side; bears drop parry, block and weapon DPS (forms ignore them) and add Feral Attack Power.
local TANK_SURVIVAL = {
    ITEM_MOD_STAMINA_SHORT = 1, ITEM_MOD_HEALTH_SHORT = 0.1, ITEM_MOD_AGILITY_SHORT = 0.91, ITEM_MOD_STRENGTH_SHORT = 0.02,
    RESISTANCE0_NAME = 0.05, ITEM_MOD_DODGE_RATING_SHORT = 16.29, ITEM_MOD_PARRY_RATING_SHORT = 16.29,
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 2.61, ITEM_MOD_BLOCK_VALUE_SHORT = 0.43, ITEM_MOD_BLOCK_VALUE_BONUS = 0.43,
}
local TANK_THREAT = {
    ITEM_MOD_ATTACK_POWER_SHORT = 1, ITEM_MOD_AGILITY_SHORT = 1.05, ITEM_MOD_STRENGTH_SHORT = 2,
    ITEM_MOD_PARRY_RATING_SHORT = 7.47, ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 0.22, ITEM_MOD_BLOCK_VALUE_SHORT = 0.9, ITEM_MOD_BLOCK_VALUE_BONUS = 0.9,
    ITEM_MOD_CRIT_RATING_SHORT = 22, ITEM_MOD_HIT_RATING_SHORT = 27, ITEM_MOD_WEAPON_DPS = 7.5,
}
local TANK_EXTRA = {
    PALADIN = { threat = { ITEM_MOD_INTELLECT_SHORT = 1, ITEM_MOD_SPELL_POWER_SHORT = 0.8 } },
    DRUID = { threat = { ITEM_MOD_FERAL_ATTACK_POWER_SHORT = 1 },
              drop = { ITEM_MOD_PARRY_RATING_SHORT = true, ITEM_MOD_BLOCK_VALUE_SHORT = true, ITEM_MOD_BLOCK_VALUE_BONUS = true, ITEM_MOD_WEAPON_DPS = true } },
}
local TANK_ROW_ORDER = {
    "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", "ITEM_MOD_DODGE_RATING_SHORT", "ITEM_MOD_PARRY_RATING_SHORT",
    "RESISTANCE0_NAME", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_CRIT_RATING_SHORT",
    "ITEM_MOD_WEAPON_DPS", "ITEM_MOD_ATTACK_POWER_SHORT", "ITEM_MOD_FERAL_ATTACK_POWER_SHORT", "ITEM_MOD_BLOCK_VALUE_SHORT", "ITEM_MOD_BLOCK_VALUE_BONUS",
    "ITEM_MOD_HEALTH_SHORT", "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPELL_POWER_SHORT",
}
-- the profile names the leveling sets give tanks, and the classes they belong to
local TANK_PROFILES = { ["Protection tank"] = { WARRIOR = true, PALADIN = true }, ["Feral bear"] = { DRUID = true } }
CysUpgrade.TANK_DEFAULT = 60
function CysUpgrade.TankRows(class, survival)
    local s = math.max(0, math.min(100, tonumber(survival) or CysUpgrade.TANK_DEFAULT)) / 100
    local extra = TANK_EXTRA[class] or {}
    local drop = extra.drop or {}
    local w = {}
    for k, v in pairs(TANK_SURVIVAL) do if not drop[k] then w[k] = (w[k] or 0) + s * v end end
    for k, v in pairs(TANK_THREAT) do if not drop[k] then w[k] = (w[k] or 0) + (1 - s) * v / 2 end end
    for k, v in pairs(extra.threat or {}) do w[k] = (w[k] or 0) + (1 - s) * v / 2 end
    local rows = {}
    for _, k in ipairs(TANK_ROW_ORDER) do
        local v = w[k] and math.floor(w[k] * 1000 + 0.5) / 1000
        if v and v > 0 then rows[#rows + 1] = { key = k, weight = v } end
    end
    return rows
end
function CysUpgrade.IsTankProfile(name, class)
    if not class then class = select(2, UnitClass("player")) end
    return (TANK_PROFILES[name or ""] and TANK_PROFILES[name or ""][class or ""]) and true or false
end
LEVEL_SETS["Warrior Tank"][1].rows = CysUpgrade.TankRows("WARRIOR")
LEVEL_SETS["Paladin Prot"][1].rows = CysUpgrade.TankRows("PALADIN")
LEVEL_SETS["Druid Bear"][1].rows = CysUpgrade.TankRows("DRUID")

-- the talent tree (1-3, in talent window order) with the most points, nil before any are spent
local function TopTalentTree()
    if not GetNumTalentTabs or not GetNumTalents or not GetTalentInfo then return nil end
    local okTabs, tabs = pcall(GetNumTalentTabs)
    if not okTabs or type(tabs) ~= "number" then return nil end
    local best, bestPts = nil, 0
    for tab = 1, tabs do
        local pts = 0
        local okN, n = pcall(GetNumTalents, tab)
        for i = 1, (okN and tonumber(n) or 0) do
            local ok, _, _, _, _, rank = pcall(GetTalentInfo, tab, i)
            if ok and type(rank) == "number" then pts = pts + rank end
        end
        if pts > bestPts then best, bestPts = tab, pts end
    end
    return best
end
CysUpgrade.TopTalentTree = TopTalentTree
-- the order the buttons appear in
local LEVEL_SET_ORDER = {
    "Earth Warden", "Enhancement", "Elemental", "Restoration", "Warrior Arms", "Warrior Fury", "Warrior Tank", "Paladin Holy", "Paladin Prot", "Paladin AoE", "Paladin Ret", "Hunter BM", "Hunter MM", "Hunter SV", "Rogue Assassination", "Rogue Combat", "Rogue Subtlety", "Priest Disc", "Priest Holy", "Priest Shadow", "Mage Arcane", "Mage Fire", "Mage Frost", "Warlock Affliction", "Warlock Demonology", "Warlock Destruction", "Druid Balance", "Druid Feral", "Druid Bear", "Druid Resto",
}
local function LevelSetProfileName(setName, level)
    local set = LEVEL_SETS[setName]
    if not set then return nil end
    level = level or UnitLevel("player") or 1
    for _, stage in ipairs(set) do
        if level >= stage.min and level <= stage.max then return stage.name end
    end
end

local CalculateItemScore
local GetTargetSlotAndEquipped
local UpdateWeightsFromRows
local RefreshRows
local CreateImportExportPopup
local CreateUserGuidePopup
local CheckAutoProfileSwitch

local cysScanner = CreateFrame("GameTooltip", "CysScannerTooltip", nil, "GameTooltipTemplate")
cysScanner:SetOwner(UIParent, "ANCHOR_NONE")

local function NormalizeStatKey(key)
    if not key then return "" end
    return string.gsub(key, "_SHORT$", "")
end

-- The game's GetItemStats ignores the stats of "of the Eagle / Owl / Monkey" style suffixes, so the
-- numbers are read from the item's own tooltip text instead, which always shows what the item really
-- has. GetItemStats only fills in anything the tooltip reading did not recognise.
local statCache = {}
local enchNameCache = {}   -- itemLink -> list of enchant / armor kit names as the tooltip shows them
local enchCache = {}   -- itemLink -> { statKey = value } for the part that comes from enchants and armor kits

local PRIMARY = {
    strength = "ITEM_MOD_STRENGTH", agility = "ITEM_MOD_AGILITY", stamina = "ITEM_MOD_STAMINA",
    intellect = "ITEM_MOD_INTELLECT", spirit = "ITEM_MOD_SPIRIT", health = "ITEM_MOD_HEALTH", mana = "ITEM_MOD_MANA",
}
local RESISTS = { holy = 1, fire = 2, nature = 3, frost = 4, shadow = 5, arcane = 6 }
local SCHOOL_DAMAGE = {
    arcane = "ITEM_MOD_SPELL_ARCANE_DAMAGE", fire = "ITEM_MOD_SPELL_FIRE_DAMAGE", nature = "ITEM_MOD_SPELL_NATURE_DAMAGE",
    frost = "ITEM_MOD_SPELL_FROST_DAMAGE", shadow = "ITEM_MOD_SPELL_SHADOW_DAMAGE", holy = "ITEM_MOD_SPELL_HOLY_DAMAGE",
}
-- "Equip:" lines, lower-cased and without the prefix
local EQUIP_LINES = {
    { "^increases attack power by (%d+) in cat", "ITEM_MOD_FERAL_ATTACK_POWER" },
    { "^increases ranged attack power by (%d+)", "ITEM_MOD_RANGED_ATTACK_POWER" },
    { "^increases attack power by (%d+)", "ITEM_MOD_ATTACK_POWER" },
    { "^increases damage and healing done by magical spells and effects by up to (%d+)", "ITEM_MOD_SPELL_POWER" },
    { "^increases healing done by spells and effects by up to (%d+)", "ITEM_MOD_SPELL_HEALING_DONE" },
    { "^increases damage done by magical spells and effects by up to (%d+)", "ITEM_MOD_SPELL_DAMAGE_DONE" },
    { "^restores (%d+) mana per 5 sec", "ITEM_MOD_POWER_REGEN0" },
    { "^restores (%d+) health per 5 sec", "ITEM_MOD_HEALTH_REGEN" },
    { "^improves your chance to get a critical strike with spells by (%d+)", "ITEM_MOD_SPELL_CRIT_RATING" },
    { "^improves your chance to get a critical strike by (%d+)", "ITEM_MOD_CRIT_RATING" },
    { "^improves your chance to hit with spells by (%d+)", "ITEM_MOD_SPELL_HIT_RATING" },
    { "^improves your chance to hit by (%d+)", "ITEM_MOD_HIT_RATING" },
    { "^increases your chance to dodge an attack by (%d+)", "ITEM_MOD_DODGE_RATING" },
    { "^increases your chance to parry an attack by (%d+)", "ITEM_MOD_PARRY_RATING" },
    { "^increases your chance to block attacks with a shield by (%d+)", "ITEM_MOD_BLOCK_RATING" },
    { "^increases the block value of your shield by (%d+)", "ITEM_MOD_BLOCK_VALUE_BONUS" },
    { "^increased defense %+(%d+)", "ITEM_MOD_DEFENSE_SKILL_RATING" },
    { "^decreases the magical resistances of your spell targets by (%d+)", "ITEM_MOD_SPELL_PENETRATION" },
    -- WoW Forever stats (wording not confirmed yet; the game's own GetItemStats also fills these in)
    { "^increases your expertise[%a ]- by (%d+)", "ITEM_MOD_EXPERTISE_RATING" },
    { "^increases expertise[%a ]- by (%d+)", "ITEM_MOD_EXPERTISE_RATING" },
    { "^your attacks ignore (%d+) of your opponent's armor", "ITEM_MOD_ARMOR_PENETRATION_RATING" },
    { "^increases your armor penetration[%a ]- by (%d+)", "ITEM_MOD_ARMOR_PENETRATION_RATING" },
    { "^increases your spell pierce[%a ]- by (%d+)", "ITEM_MOD_SPELL_PENETRATION" },
    { "^increases spell pierce[%a ]- by (%d+)", "ITEM_MOD_SPELL_PENETRATION" },
    { "^increases your spell penetration[%a ]- by (%d+)", "ITEM_MOD_SPELL_PENETRATION" },
    { "^increases your haste[%a ]- by (%d+)", "ITEM_MOD_HASTE_RATING" },
    { "^improves haste[%a ]- by (%d+)", "ITEM_MOD_HASTE_RATING" },
    { "^increases your attack and casting speed by (%d+)", "ITEM_MOD_HASTE_RATING" },
}
-- green "+12 Expertise" style lines (WoW Forever)
local RATING_WORDS = {
    ["expertise"] = "ITEM_MOD_EXPERTISE_RATING", ["expertise rating"] = "ITEM_MOD_EXPERTISE_RATING",
    ["armor penetration"] = "ITEM_MOD_ARMOR_PENETRATION_RATING", ["armor penetration rating"] = "ITEM_MOD_ARMOR_PENETRATION_RATING",
    ["spell pierce"] = "ITEM_MOD_SPELL_PENETRATION", ["spell penetration"] = "ITEM_MOD_SPELL_PENETRATION",
    ["haste"] = "ITEM_MOD_HASTE_RATING", ["haste rating"] = "ITEM_MOD_HASTE_RATING",
}

local function GetDetailedItemStats(itemLink)
    if not itemLink then return {} end
    if statCache[itemLink] then return statCache[itemLink] end
    local ench, enames = {}, {}

    cysScanner:ClearLines()
    cysScanner:SetHyperlink(itemLink)

    local stats = {}
    local function Add(key, value)
        value = tonumber(value)
        if key and value then stats[key] = (stats[key] or 0) + value end
    end

    local dps, weaponSpeed, rangedDps, rangedSpeed = 0, 0, 0, 0
    local dmgMin, dmgMax, rangedDmgMin, rangedDmgMax = 0, 0, 0, 0
    local equipLoc = select(9, GetItemInfo(itemLink))
    local isRanged = equipLoc and string.find(equipLoc, "RANGED") ~= nil
    local numLines = cysScanner:NumLines()
    for i = 1, numLines do
        local line = _G["CysScannerTooltipTextLeft"..i]
        local leftText = line and line:GetText()
        if leftText then
            local r, g = 1, 1
            if line.GetTextColor then r, g = line:GetTextColor() end
            local isGreen = (r or 1) < 0.5 and (g or 1) > 0.8 -- enchants and "Equip:" lines are green
            local plain = string.lower((string.gsub(string.gsub(leftText, "|c%x%x%x%x%x%x%x%x", ""), "|r", "")))

            -- enchants and armor kits (green lines): "Reinforced Armor +8", "+3 Agility", "+10 Fire Resistance"
            if isGreen and i > 1 then
                local function AddE(key, v)
                    v = tonumber(v)
                    if key and v then
                        Add(key, v); ench[key] = (ench[key] or 0) + v
                        enames[#enames + 1] = strtrim((string.gsub(string.gsub(leftText, "|c%x%x%x%x%x%x%x%x", ""), "|r", "")))
                    end
                end
                local kit = string.match(plain, "^[%a ]-armor %+(%d+)$")
                if kit then AddE("RESISTANCE0_NAME", kit) end
                local en, ew = string.match(plain, "^%+(%d+) (%a+)$")
                if en and PRIMARY[ew] then AddE(PRIMARY[ew], en) end
                local rn2, sch = string.match(plain, "^%+(%d+) (%a+) resistance$")
                if rn2 and RESISTS[sch] then AddE("RESISTANCE" .. RESISTS[sch] .. "_NAME", rn2) end
            end

            -- base and suffix stats: "+3 Intellect", "-5 Stamina", "39 Armor", "+10 Fire Resistance"
            if not isGreen then
                local n, word = string.match(plain, "^([%+%-]%d+) (%a+)$")
                if n and PRIMARY[word] then Add(PRIMARY[word], n) end
                local rn3, rword = string.match(plain, "^%+(%d+)%%? ([%a ]+)$")
                if rn3 and RATING_WORDS[rword] then Add(RATING_WORDS[rword], rn3) end
                local armor = string.match(plain, "^(%d+) armor$")
                if armor then Add("RESISTANCE0_NAME", armor) end
                -- a shield's base "13 Block" line is its Block Value (the site calls it "Block Value (Base)")
                local blockBase = string.match(plain, "^(%d+) block$")
                if blockBase then Add("ITEM_MOD_BLOCK_VALUE", blockBase) end
                -- weapon damage range "23 - 43 Damage" (listed in the change list like the site does, no score)
                local dmin, dmax = string.match(plain, "^(%d+)%s*%-%s*(%d+)%s+.-damage$")
                if dmin and dmax then
                    if isRanged then rangedDmgMin, rangedDmgMax = tonumber(dmin), tonumber(dmax)
                    else dmgMin, dmgMax = tonumber(dmin), tonumber(dmax) end
                end
                local rn, school = string.match(plain, "^%+(%d+) (%a+) resistance$")
                if rn and RESISTS[school] then Add("RESISTANCE" .. RESISTS[school] .. "_NAME", rn) end
            end

            local equip = string.match(plain, "^equip: (.+)$")
            if equip then
                for _, p in ipairs(EQUIP_LINES) do
                    local v = string.match(equip, p[1])
                    if v then Add(p[2], v); break end
                end
                local school, v = string.match(equip, "^increases damage done by (%a+) spells and effects by up to (%d+)")
                if school and SCHOOL_DAMAGE[school] then Add(SCHOOL_DAMAGE[school], v) end
            end

            -- "Speed 2.60" sits in the tooltip's right-hand column, "(9.4 damage per second)" on the left
            local rightLine = _G["CysScannerTooltipTextRight"..i]
            local rightText = rightLine and rightLine:GetText() or ""
            local s = string.match(rightText, "[Ss]peed%s+([%d%.]+)") or string.match(leftText, "[Ss]peed%s+([%d%.]+)")
            if s then
                local val = tonumber(s)
                if val and val > 0 and val < 10 then
                    if isRanged then rangedSpeed = val else weaponSpeed = val end
                end
            end

            local d = string.match(leftText, "%(([%d%.]+)%s+damage per second%)")
            if d then
                local val = tonumber(d)
                if val and val > 0 then
                    if isRanged then rangedDps = val else dps = val end
                end
            end
        end
    end

    -- if the speed was not found line by line, look at every piece of text the tooltip holds
    if weaponSpeed == 0 and rangedSpeed == 0 and cysScanner.GetRegions then
        for _, region in ipairs({ cysScanner:GetRegions() }) do
            if region.GetObjectType and region:GetObjectType() == "FontString" then
                local t = region:GetText()
                local sp = t and string.match(t, "[Ss]peed%s+([%d%.]+)")
                local val = tonumber(sp)
                if val and val > 0 and val < 10 then
                    if isRanged then rangedSpeed = val else weaponSpeed = val end
                    break
                end
            end
        end
    end

    if dmgMax > 0 then stats["ITEM_MOD_WEAPON_DAMAGE_MIN"] = dmgMin; stats["ITEM_MOD_WEAPON_DAMAGE_MAX"] = dmgMax end
    if rangedDmgMax > 0 then stats["ITEM_MOD_RANGED_DAMAGE_MIN"] = rangedDmgMin; stats["ITEM_MOD_RANGED_DAMAGE_MAX"] = rangedDmgMax end
    if dps > 0 then stats["ITEM_MOD_WEAPON_DPS"] = dps end
    if weaponSpeed > 0 then stats["ITEM_MOD_ATTACK_SPEED"] = weaponSpeed end
    if rangedDps > 0 then stats["ITEM_MOD_RANGED_DPS"] = rangedDps end
    if rangedSpeed > 0 then stats["ITEM_MOD_RANGED_ATTACK_SPEED"] = rangedSpeed end

    -- whatever the tooltip reading did not cover
    for k, v in pairs(GetItemStats(itemLink) or {}) do
        local key = NormalizeStatKey(k)
        -- the game's own damage-per-second entry duplicates the weapon DPS read above
        -- the game lists an Equip: block value bonus as plain Block Value; the tooltip reading already has it as Bonus
        local dupBlock = key == "ITEM_MOD_BLOCK_VALUE" and stats["ITEM_MOD_BLOCK_VALUE_BONUS"] ~= nil
        -- a "damage and healing" line is Spell Power already; don't let the game count it again as damage or healing
        local dupSpell = (key == "ITEM_MOD_SPELL_DAMAGE_DONE" or key == "ITEM_MOD_SPELL_HEALING_DONE") and stats["ITEM_MOD_SPELL_POWER"] ~= nil
        if stats[key] == nil and key ~= "ITEM_MOD_DAMAGE_PER_SECOND" and not dupBlock and not dupSpell then stats[key] = v end
    end

    -- only keep it once the game has really loaded the item (an empty first read would stick otherwise)
    if numLines > 1 then statCache[itemLink] = stats; enchCache[itemLink] = ench; enchNameCache[itemLink] = enames end
    return stats
end

CysUI.ItemStats = GetDetailedItemStats -- the Inspect window adds these up for its stats side

-- the part of an item's stats that comes from its enchant or armor kit
local function GetEnchantStats(itemLink)
    GetDetailedItemStats(itemLink)
    return enchCache[itemLink] or {}
end

local function GetEnchantNames(itemLink)
    GetDetailedItemStats(itemLink)
    return enchNameCache[itemLink] or {}
end

-- the item's stats without its enchant or armor kit: items are compared base against base
local function GetBaseStats(itemLink)
    local stats = GetDetailedItemStats(itemLink)
    local ench = GetEnchantStats(itemLink)
    if next(ench) == nil then return stats end
    local out = {}
    for k, v in pairs(stats) do out[k] = v end
    for k, v in pairs(ench) do
        local left = (out[k] or 0) - v
        out[k] = left > 0 and left or nil
    end
    return out
end

-- Profiles made before Block Value was split into Base and Bonus have one Block Value weight: it covers both
-- until the profile gets its own Block Value (Bonus) row.
local function BlockBonusFallback(w)
    if w["ITEM_MOD_BLOCK_VALUE_BONUS"] == nil and w["ITEM_MOD_BLOCK_VALUE"] ~= nil then
        w["ITEM_MOD_BLOCK_VALUE_BONUS"] = w["ITEM_MOD_BLOCK_VALUE"]
    end
    return w
end

-- ===== Forever Leveling BiS weights =====
-- With Forever Leveling BiS installed, CysUpgrade scores with that addon's stat weights, read live through its
-- public API (ForeverLevelingBiS_API, which other addons are free to call). None of its numbers are copied
-- into CysUI: they come from the addon each time, so they follow its level brackets (1-9, 10-14, 15-19 ...),
-- the spec you picked there and any weight profile you made there. Your own CysUpgrade profiles are paused
-- while this is on and come back when you turn it off.
local FLB_MAP = {
    str = { "ITEM_MOD_STRENGTH" }, agi = { "ITEM_MOD_AGILITY" }, sta = { "ITEM_MOD_STAMINA" },
    int = { "ITEM_MOD_INTELLECT" }, spi = { "ITEM_MOD_SPIRIT" },
    atkpwr = { "ITEM_MOD_ATTACK_POWER" }, rgdatkpwr = { "ITEM_MOD_RANGED_ATTACK_POWER" },
    feratkpwr = { "ITEM_MOD_FERAL_ATTACK_POWER" },
    spldmg = { "ITEM_MOD_SPELL_DAMAGE_DONE" }, splheal = { "ITEM_MOD_SPELL_HEALING_DONE" },
    arcsplpwr = { "ITEM_MOD_SPELL_ARCANE_DAMAGE" }, firsplpwr = { "ITEM_MOD_SPELL_FIRE_DAMAGE" },
    frosplpwr = { "ITEM_MOD_SPELL_FROST_DAMAGE" }, holsplpwr = { "ITEM_MOD_SPELL_HOLY_DAMAGE" },
    natsplpwr = { "ITEM_MOD_SPELL_NATURE_DAMAGE" }, shasplpwr = { "ITEM_MOD_SPELL_SHADOW_DAMAGE" },
    splpen = { "ITEM_MOD_SPELL_PENETRATION" }, defrtng = { "ITEM_MOD_DEFENSE_SKILL_RATING" },
    block = { "ITEM_MOD_BLOCK_VALUE", "ITEM_MOD_BLOCK_VALUE_BONUS" }, armor = { "RESISTANCE0_NAME" },
    manargn = { "ITEM_MOD_POWER_REGEN0" }, healthrgn = { "ITEM_MOD_HEALTH_REGEN" },
    dps = { "ITEM_MOD_WEAPON_DPS" }, rangedDps = { "ITEM_MOD_RANGED_DPS" },
    hastertng = { "ITEM_MOD_HASTE_RATING" },
    -- Forever gear has "+1%" hit, crit, expertise, dodge, parry and block; CysUpgrade reads the % number
    hitPct = { "ITEM_MOD_HIT_RATING", "ITEM_MOD_SPELL_HIT_RATING" },
    critPct = { "ITEM_MOD_CRIT_RATING", "ITEM_MOD_SPELL_CRIT_RATING" },
    expPct = { "ITEM_MOD_EXPERTISE_RATING" }, dodgePct = { "ITEM_MOD_DODGE_RATING" },
    parryPct = { "ITEM_MOD_PARRY_RATING" }, blockPct = { "ITEM_MOD_BLOCK_RATING" },
}
local FLB_TANK = { protection = true, bear = true }
local FLB_META = setmetatable({}, { __mode = "k" }) -- weights table -> weapon speed rules and label
local flbCache, flbPendingLevel
local flbAt = {} -- other levels / specs asked for by other addons (Cys's Paladin Leveling), cleared with flbCache

local function FLBApi()
    local a = _G.ForeverLevelingBiS_API
    if type(a) == "table" and (a.version or 1) >= 2 and a.GetWeights then return a end
end
local function FLBCharDB()
    local key = (UnitName("player") or "Unknown") .. " - " .. (GetRealmName() or "Unknown")
    return CysUIDB and CysUIDB.upgrade and CysUIDB.upgrade.charProfiles and CysUIDB.upgrade.charProfiles[key]
end
function CysUpgrade.FLBAvailable() return FLBApi() ~= nil end
-- on by default whenever Forever Leveling BiS is installed
function CysUpgrade.UsingFLB()
    if not FLBApi() then return false end
    local cd = FLBCharDB()
    return not (cd and cd.flbOff)
end
function CysUpgrade.SetUsingFLB(on)
    local cd = FLBCharDB()
    if cd then cd.flbOff = (not on) or nil end
    flbCache = nil
end
function CysUpgrade.InvalidateFLB() flbCache = nil; flbAt = {} end

local function BuildFLBWeights(atLevel, atSpec, atSetup)
    local api = FLBApi()
    if not api then return nil end
    local level = atLevel or UnitLevel("player") or 1
    if not atLevel and flbPendingLevel and flbPendingLevel > level then level = flbPendingLevel end
    local ok, raw, info = pcall(api.GetWeights, nil, atSpec, level, atSetup)
    if not ok or type(raw) ~= "table" then return nil end
    info = type(info) == "table" and info or {}
    local w = {}
    for k, keys in pairs(FLB_MAP) do
        local v = tonumber(raw[k])
        if v and v ~= 0 then for _, key in ipairs(keys) do w[key] = v end end
    end
    -- "damage and healing" spell power: its own weight, else spell damage + healing together
    local sp = tonumber(raw.splpwr) or ((tonumber(raw.spldmg) or 0) + (tonumber(raw.splheal) or 0))
    if sp ~= 0 then w.ITEM_MOD_SPELL_POWER = sp end
    -- speed weights are per 0.1 s; CysUpgrade's speed rows are per 1 s
    local speed, rSpeed = tonumber(raw.speed) or 0, tonumber(raw.rangedSpeed) or 0
    if speed ~= 0 then w.ITEM_MOD_ATTACK_SPEED = speed * 10 end
    if rSpeed ~= 0 then w.ITEM_MOD_RANGED_ATTACK_SPEED = rSpeed * 10 end
    local spec = atSpec
    if not spec and api.GetSpec then local okS, s1 = pcall(api.GetSpec); if okS then spec = s1 end end
    local specName = spec and (string.gsub(spec, "^%l", string.upper)) or "Spec"
    local range = (info.fromLevel and info.toLevel)
        and (info.fromLevel == info.toLevel and tostring(info.fromLevel) or (info.fromLevel .. "-" .. info.toLevel)) or ""
    local label = info.profile and ("FLB " .. tostring(info.source)) or ("FLB " .. specName .. (range ~= "" and (" " .. range) or ""))
    FLB_META[w] = {
        dps = tonumber(raw.dps) or 0, ohDps = tonumber(raw.ohDps), rangedDps = tonumber(raw.rangedDps) or 0,
        speed = speed, ohSpeed = tonumber(raw.ohSpeed) or 0, rangedSpeed = rSpeed,
        speedRef = tonumber(raw.speedRef), ohSpeedRef = tonumber(raw.ohSpeedRef), rangedSpeedRef = tonumber(raw.rangedSpeedRef),
        label = label, spec = spec, range = range, profile = info.profile and tostring(info.source) or nil,
        tank = spec and FLB_TANK[spec] or false, level = level,
    }
    return w
end
-- the weights in use when Forever Leveling BiS is on (nil when it's off or not installed)
function CysUpgrade.FLBWeights()
    if not CysUpgrade.UsingFLB() then return nil end
    if not flbCache then flbCache = BuildFLBWeights() end
    return flbCache, flbCache and FLB_META[flbCache]
end
-- Forever Leveling BiS weights for any level (and spec / weapon setup), in CysUpgrade's keys, for
-- CysUpgrade:GetItemEP(link, weights). Returns weights, info { label, spec, range, tank }; nil without the addon.
-- Works even while "Use Forever Leveling BiS stat weights" is off, so a guide can still rank its own gear.
function CysUpgrade.FLBWeightsAt(level, spec, setup)
    if not FLBApi() then return nil end
    local key = tostring(level) .. ":" .. tostring(spec) .. ":" .. tostring(setup)
    if not flbAt[key] then flbAt[key] = BuildFLBWeights(tonumber(level) or UnitLevel("player") or 1, spec, setup) or false end
    local w = flbAt[key]
    if not w then return nil end
    return w, FLB_META[w]
end
-- the name tooltips show for the weights in use
function CysUpgrade.ActiveLabel()
    local _, meta = CysUpgrade.FLBWeights()
    if meta then return meta.label end
    return CysUpgrade.activeProfileName ~= "" and CysUpgrade.activeProfileName or "Default"
end
local function ActiveIsTank()
    local _, meta = CysUpgrade.FLBWeights()
    if meta then return meta.tank end
    local p = string.lower(CysUpgrade.activeProfileName or "")
    return string.find(p, "tank") ~= nil or string.find(p, "mitigation") ~= nil
end
CysUpgrade.ActiveIsTank = ActiveIsTank

-- Forever Leveling BiS scores a weapon's DPS and speed together, speed counted from a reference speed
-- (two-handers 3.3, ranged 2.8, others 2.4 unless the weights name their own), and never below 0.
local function FLBWeaponScore(meta, stats, equipLoc)
    local total = 0
    local d, sp = stats["ITEM_MOD_WEAPON_DPS"], stats["ITEM_MOD_ATTACK_SPEED"]
    if d and d > 0 then
        local off = equipLoc == "INVTYPE_WEAPONOFFHAND"
        local dw = off and (meta.ohDps or meta.dps / 2) or meta.dps
        local sw = off and meta.ohSpeed or meta.speed
        local ref = (off and meta.ohSpeedRef) or (not off and meta.speedRef) or (equipLoc == "INVTYPE_2HWEAPON" and 3.3 or 2.4)
        local part = d * dw
        if sp and sp > 0 then part = part + (sp - ref) * 10 * sw end
        total = total + math.max(0, part)
    end
    local rd, rsp = stats["ITEM_MOD_RANGED_DPS"], stats["ITEM_MOD_RANGED_ATTACK_SPEED"]
    if rd and rd > 0 then
        local part = rd * meta.rangedDps
        if rsp and rsp > 0 then part = part + (rsp - (meta.rangedSpeedRef or 2.8)) * 10 * meta.rangedSpeed end
        total = total + math.max(0, part)
    end
    return total
end

UpdateWeightsFromRows = function()
    local flbW = CysUpgrade.FLBWeights()
    if flbW then CysUpgrade.weights = flbW; return end
    CysUpgrade.weights = {}
    if CysUpgrade.statRows then
        for _, row in ipairs(CysUpgrade.statRows) do
            if row.key and row.key ~= "" and row.weight then
                CysUpgrade.weights[NormalizeStatKey(row.key)] = tonumber(row.weight) or 0
            end
        end
    end
    BlockBonusFallback(CysUpgrade.weights)
end

local function IsItemValidForClass(itemLink)
    if not itemLink then return false end
    local _, _, _, _, _, itemType, itemSubType, _, itemEquipLoc = GetItemInfo(itemLink)
    local _, playerClass = UnitClass("player")
    playerClass = playerClass or ""
    local playerLevel = UnitLevel("player") or 1

    local subType = itemSubType and string.lower(itemSubType) or ""
    local equipLoc = itemEquipLoc or ""
    local t = itemType and string.lower(itemType) or ""

    if playerClass == "SHAMAN" or playerClass == "DRUID" or playerClass == "PALADIN" then
        if equipLoc == "INVTYPE_RANGED" or equipLoc == "INVTYPE_THROWN" then
            if subType ~= "totem" and subType ~= "idols" and subType ~= "librams" and subType ~= "relic" then
                return false
            end
        end
    end

    if subType == "wand" then
        if playerClass ~= "MAGE" and playerClass ~= "PRIEST" and playerClass ~= "WARLOCK" then
            return false
        end
    end

    if t == "armor" or equipLoc == "INVTYPE_CHEST" or equipLoc == "INVTYPE_HEAD" or equipLoc == "INVTYPE_SHOULDER" or equipLoc == "INVTYPE_LEGS" or equipLoc == "INVTYPE_FEET" or equipLoc == "INVTYPE_WAIST" or equipLoc == "INVTYPE_WRIST" or equipLoc == "INVTYPE_HAND" then
        if playerClass == "SHAMAN" or playerClass == "HUNTER" then
            if subType == "plate" then return false end
            if subType == "mail" and playerLevel < 40 then return false end
        elseif playerClass == "DRUID" or playerClass == "MAGE" or playerClass == "PRIEST" or playerClass == "WARLOCK" then
            if subType == "mail" or subType == "plate" or subType == "leather" then
                if playerClass ~= "DRUID" and subType == "leather" then return false end
                if playerClass == "DRUID" and subType ~= "leather" and subType ~= "cloth" then return false end
            end
        elseif playerClass == "ROGUE" then
            if subType == "mail" or subType == "plate" then return false end
        elseif playerClass == "WARRIOR" or playerClass == "PALADIN" then
            if subType == "plate" and playerLevel < 40 then return false end
        end
    end

    return true
end

function CysUpgrade:GetItemEP(itemLink, customWeights)
    if not itemLink then return 0 end
    if not IsItemValidForClass(itemLink) then return 0 end

    local stats = GetBaseStats(itemLink)
    UpdateWeightsFromRows()
    local rawWeights = (type(customWeights) == "table") and customWeights or CysUpgrade.weights
    local flbMeta = FLB_META[rawWeights]
    local weights = {}
    for k, v in pairs(rawWeights) do weights[NormalizeStatKey(k)] = v end
    BlockBonusFallback(weights)

    local totalScore = 0
    if flbMeta then
        -- Forever Leveling BiS weights: weapon DPS and speed are scored together, the rest as usual
        totalScore = FLBWeaponScore(flbMeta, stats, select(9, GetItemInfo(itemLink)))
        for statKey, statValue in pairs(stats) do
            if statKey ~= "ITEM_MOD_ATTACK_SPEED" and statKey ~= "ITEM_MOD_RANGED_ATTACK_SPEED"
                and statKey ~= "ITEM_MOD_WEAPON_DPS" and statKey ~= "ITEM_MOD_RANGED_DPS" then
                local weight = weights[statKey] or 0
                if weight ~= 0 then totalScore = totalScore + statValue * weight end
            end
        end
        if totalScore == 0 then
            for _, v in pairs(stats) do if v > 0 then totalScore = 1; break end end
        end
        return totalScore
    end
    
    for statKey, statValue in pairs(stats) do
        if statKey ~= "ITEM_MOD_ATTACK_SPEED" and statKey ~= "ITEM_MOD_RANGED_ATTACK_SPEED" then
            local weight = weights[statKey] or 0
            if weight ~= 0 then
                totalScore = totalScore + (statValue * weight)
            end
        end
    end
    
    local weaponSpeed = stats["ITEM_MOD_ATTACK_SPEED"]
    if weaponSpeed and weaponSpeed > 0 then
        local speedWeight = weights["ITEM_MOD_ATTACK_SPEED"] or 0
        if speedWeight ~= 0 then
            totalScore = totalScore + (weaponSpeed * speedWeight)   -- same as SixtyUpgrades: speed x weight
        end
    end

    local rangedSpeed = stats["ITEM_MOD_RANGED_ATTACK_SPEED"]
    if rangedSpeed and rangedSpeed > 0 then
        local rSpeedWeight = weights["ITEM_MOD_RANGED_ATTACK_SPEED"] or 0
        if rSpeedWeight ~= 0 then
            totalScore = totalScore + (rangedSpeed * rSpeedWeight)
        end
    end

    if totalScore == 0 then
        for _, v in pairs(stats) do
            if v > 0 then totalScore = 1; break; end
        end
    end

    return totalScore
end

CalculateItemScore = function(link, weights) return CysUpgrade:GetItemEP(link, weights) end
CysUpgrade.IsItemValidForClass = IsItemValidForClass

local SLOT_MAP = {
    INVTYPE_HEAD              = 1,
    INVTYPE_NECK              = 2,
    INVTYPE_SHOULDER          = 3,
    INVTYPE_BODY              = 4,
    INVTYPE_CHEST             = 5,
    INVTYPE_ROBE              = 5,
    INVTYPE_WAIST             = 6,
    INVTYPE_LEGS              = 7,
    INVTYPE_FEET              = 8,
    INVTYPE_WRIST             = 9,
    INVTYPE_HAND              = 10,
    INVTYPE_FINGER            = {11, 12},
    INVTYPE_TRINKET           = {13, 14},
    INVTYPE_CLOAK             = 15,
    INVTYPE_WEAPON            = {16, 17},
    INVTYPE_2HWEAPON          = 16,
    INVTYPE_WEAPONMAINHAND    = 16,
    INVTYPE_WEAPONOFFHAND     = 17,
    INVTYPE_SHIELD            = 17,
    INVTYPE_HOLDABLE          = 17,
    INVTYPE_RANGED            = 18,
    INVTYPE_RELIC             = 18,
    INVTYPE_RANGEDRIGHT       = 18,
    INVTYPE_THROWN            = 18,
}

GetTargetSlotAndEquipped = function(itemLink, profileWeights)
    if not itemLink then return nil, nil, 0 end
    if not IsItemValidForClass(itemLink) then return nil, nil, nil end

    local _, _, _, _, _, _, _, _, itemEquipLoc = GetItemInfo(itemLink)
    local slotOrTheTable = SLOT_MAP[itemEquipLoc]
    if not slotOrTheTable then return nil, nil, 0 end

    local activeProf = string.lower(CysUpgrade.activeProfileName or "")
    local mainLink = GetInventoryItemLink("player", 16)
    local mainEquipLoc = mainLink and select(9, GetItemInfo(mainLink)) or nil
    local hasTwoHanderEquipped = (mainEquipLoc == "INVTYPE_2HWEAPON")

    local isTankProfile = ActiveIsTank()
    if isTankProfile then
        if itemEquipLoc == "INVTYPE_2HWEAPON" then return nil, nil, nil end
    else
        if hasTwoHanderEquipped and (itemEquipLoc == "INVTYPE_WEAPON" or itemEquipLoc == "INVTYPE_WEAPONMAINHAND" or itemEquipLoc == "INVTYPE_WEAPONOFFHAND" or itemEquipLoc == "INVTYPE_SHIELD") then
            return nil, nil, nil
        end
    end

    if type(slotOrTheTable) == "table" then
        local slot1, slot2 = slotOrTheTable[1], slotOrTheTable[2]
        if isTankProfile and itemEquipLoc == "INVTYPE_WEAPON" then
            slot1 = 16
            local link1 = GetInventoryItemLink("player", slot1)
            local ep1 = link1 and CysUpgrade:GetItemEP(link1, profileWeights) or 0
            return slot1, link1, ep1
        end

        local link1 = WornLink(slot1)
        local link2 = WornLink(slot2)
        local ep1 = link1 and CysUpgrade:GetItemEP(link1, profileWeights) or 0
        local ep2 = link2 and CysUpgrade:GetItemEP(link2, profileWeights) or 0

        if not link1 then return slot1, nil, 0 end
        if not link2 then return slot2, nil, 0 end

        if ep1 <= ep2 then return slot1, link1, ep1 else return slot2, link2, ep2 end
    elseif slotOrTheTable == 16 and (itemEquipLoc == "INVTYPE_WEAPON" or itemEquipLoc == "INVTYPE_WEAPONMAINHAND") then
        local slotID = 16
        local equippedLink = GetInventoryItemLink("player", slotID)
local equippedEP = equippedLink and CysUpgrade:GetItemEP(equippedLink, profileWeights) or 0
return slotID, equippedLink, equippedEP
elseif itemEquipLoc == "INVTYPE_2HWEAPON" then
local link1 = GetInventoryItemLink("player", 16)
local link2 = GetInventoryItemLink("player", 17)
local ep1 = link1 and CysUpgrade:GetItemEP(link1, profileWeights) or 0
local ep2 = link2 and CysUpgrade:GetItemEP(link2, profileWeights) or 0
return 16, link1, ep1 + ep2
else
local slotID = slotOrTheTable
local equippedLink = GetInventoryItemLink("player", slotID)
local equippedEP = equippedLink and CysUpgrade:GetItemEP(equippedLink, profileWeights) or 0
return slotID, equippedLink, equippedEP
end
end

-- Weapons are judged as a whole hand setup:
--   * a two-hander is compared with main hand + off-hand together (equipping it takes both off)
--   * a one-hander or off-hand while a two-hander is in use is paired with the best partner in your bags
--     (an off-hand for a main hand, a main hand for an off-hand) and the pair is compared with the two-hander
local MAIN_LOCS = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true }
local OFF_LOCS  = { INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true, INVTYPE_WEAPONOFFHAND = true }

local function CanDualWield()
    return (IsPlayerSpell and IsPlayerSpell(674)) or (IsSpellKnown and IsSpellKnown(674)) or false
end

-- best item for one hand in your bags (usable, right type), by score. The scan is kept for a second so
-- refreshing every bag arrow doesn't rescan the bags once per weapon.
local handCache = { [true] = { t = -1 }, [false] = { t = -1 } }
local function BestInBags(wantMain, weights, exclude)
    local c = handCache[wantMain]
    local now = GetTime()
    if now - c.t > 1 or c.weights ~= weights then
        c.t, c.weights, c.list = now, weights, {}
        local myLevel = UnitLevel("player") or 1
        local dw = CanDualWield()
        for bag = 0, 4 do
            for slot = 1, (CC.GetContainerNumSlots(bag) or 0) do
                local link = CC.GetContainerItemLink(bag, slot)
                if link and IsItemValidForClass(link) then
                    local _, _, _, _, minLevel, _, _, _, loc = GetItemInfo(link)
                    local fits
                    if wantMain then fits = MAIN_LOCS[loc]
                    else fits = OFF_LOCS[loc] or (dw and loc == "INVTYPE_WEAPON") end
                    if fits and (minLevel or 0) <= myLevel then
                        c.list[#c.list + 1] = { link = link, ep = CysUpgrade:GetItemEP(link, weights) }
                    end
                end
            end
        end
        table.sort(c.list, function(a, b) return a.ep > b.ep end)
    end
    for _, e in ipairs(c.list) do
        if e.link ~= exclude then return e.link, e.ep end
    end
    return nil, 0
end

-- What a new item is judged against: the worn item.
-- Returns slot, link, EP, set name, extra. extra (weapons only):
--   baseLinks = every item the new one replaces (main hand and off-hand for a two-hander)
--   partner, partnerEP = the bag item paired with the new one; add partnerEP to the new item's score
local function GetBaseline(itemLink, weights)
    local prof = CysUpgrade.activeProfileName or ""
    local activeProf = string.lower(prof)
    local isTank = ActiveIsTank()
    local equipLoc = select(9, GetItemInfo(itemLink))

    local setName   -- always nil now (was the linked Era Armory set); kept so callers stay unchanged
    local function Current(sl) return WornLink(sl) end
    local function EP(l) return l and CysUpgrade:GetItemEP(l, weights) or 0 end

    if IsItemValidForClass(itemLink) and not (isTank and equipLoc == "INVTYPE_2HWEAPON") then
        local mh, oh = Current(16), Current(17)
        local mhIs2H = mh and select(9, GetItemInfo(mh)) == "INVTYPE_2HWEAPON"
        if equipLoc == "INVTYPE_2HWEAPON" then
            if not mh and not oh then return 16, nil, 0, setName end
            return 16, mh or oh, EP(mh) + EP(oh), setName, { baseLinks = { mh, oh } }
        elseif mhIs2H and not isTank and (MAIN_LOCS[equipLoc] or OFF_LOCS[equipLoc]) then
            local wantMain = OFF_LOCS[equipLoc] and true or false
            local partner, partnerEP = BestInBags(wantMain, weights, itemLink)
            return 16, mh, EP(mh), setName, { baseLinks = { mh }, partner = partner, partnerEP = partnerEP,
                partnerIsMain = wantMain }
        end
    end

    local slot, eqLink, eqEP = GetTargetSlotAndEquipped(itemLink, weights)
    if not slot then return nil end
    return slot, eqLink, eqEP, nil
end

-- Big upgrade / Upgrade / Sidegrade / Downgrade from the EP gained over the baseline
local function UpgradeLabel(newEP, baseLink, baseEP)
    if not baseLink then return "Upgrade", newEP, nil end
    local diff = newEP - baseEP
    local pct = baseEP > 0 and (diff / baseEP) or (diff > 0 and math.huge or 0)
    local label
    if pct >= 0.25 and diff >= 1 then label = "Big upgrade"
    elseif pct >= 0.10 and diff >= 1 then label = "Upgrade"
    elseif pct <= -0.10 and diff <= -1 then label = "Downgrade"
    else label = "Sidegrade" end
    return label, diff, (baseEP > 0 and pct or nil)
end
-- a Sidegrade says which way it leans, so a small loss does not read like a reason to swap
local function LabelText(label, diff)
    if label ~= "Sidegrade" then return label end
    if diff > 0.05 then return "Sidegrade (slightly better)" end
    if diff < -0.05 then return "Sidegrade (slightly worse)" end
    return "Sidegrade (about equal)"
end
local LABEL_COLOR = { ["Big upgrade"] = "ff40ffff", ["Upgrade"] = "ff20ff20", ["Sidegrade"] = "ffffd100", ["Downgrade"] = "ffff2020" }

CheckAutoProfileSwitch = function(event, levelArg)
local charKey = (UnitName("player") or "Unknown") .. " - " .. (GetRealmName() or "Unknown")
-- another addon (Cys's Paladin Leveling) can name the leveling set to use, e.g. by talent spec
local provided
if CysUpgrade.levelSetProvider then
local okP, key = pcall(CysUpgrade.levelSetProvider)
if okP and key and LEVEL_SETS[key] then provided = key end
end
if provided and CysUIDB then
CysUIDB.upgrade = CysUIDB.upgrade or {}
CysUIDB.upgrade.charProfiles = CysUIDB.upgrade.charProfiles or {}
CysUIDB.upgrade.charProfiles[charKey] = CysUIDB.upgrade.charProfiles[charKey] or { profiles = {}, activeProfile = "", specBindings = {} }
end
if not CysUIDB or not CysUIDB.upgrade or not CysUIDB.upgrade.charProfiles or not CysUIDB.upgrade.charProfiles[charKey] then return end
local charDB = CysUIDB.upgrade.charProfiles[charKey]
charDB.profiles = charDB.profiles or {}
charDB.specBindings = charDB.specBindings or {}
local activeSpec = GetActiveTalentGroup and GetActiveTalentGroup() or 1
local targetProfile = charDB.specBindings[activeSpec]
-- provided set: add its profiles (your edits are kept) and use it. The first time it also turns on
-- "Switch profile by level"; if you turn that off later, it stays off.
if provided and (charDB.levelSet or not charDB.providerSeen) then
charDB.providerSeen = true
for _, stage in ipairs(LEVEL_SETS[provided]) do
if not charDB.profiles[stage.name] then
local rows = {}
for i, r in ipairs(stage.rows) do rows[i] = { key = r.key, weight = r.weight } end
charDB.profiles[stage.name] = { statRows = rows }
if CysUpgrade.IsTankProfile(stage.name) then charDB.profiles[stage.name].blend = CysUpgrade.TANK_DEFAULT end
end
end
charDB.levelSet, charDB.lastLevelSet = provided, provided
else
provided = nil
end
-- "Follow my talents": the leveling set for your main talent tree (only sets you have added)
if not provided and charDB.levelSet and charDB.levelSetByTalents then
local tree = TopTalentTree()
local _, myClass = UnitClass("player")
if tree then
local pick
for _, key in ipairs(LEVEL_SET_ORDER) do
local set = LEVEL_SETS[key]
if set and set.class == myClass and (set.tree == tree or set.tree2 == tree) and set[1] and charDB.profiles[set[1].name] then
if key == charDB.lastLevelSet or key == charDB.levelSet then pick = key; break end
pick = pick or key
end
end
if pick then charDB.levelSet = pick end
end
end
-- a leveling set picks the profile for your level (and wins over the talent spec binding)
if charDB.levelSet then
local byLevel = LevelSetProfileName(charDB.levelSet, (event == "PLAYER_LEVEL_UP" and tonumber(levelArg)) or nil)
if byLevel and charDB.profiles[byLevel] then targetProfile = byLevel end
end
if targetProfile and CysUpgrade.activeProfileName ~= targetProfile and charDB.profiles[targetProfile] then
CysUpgrade.activeProfileName = targetProfile
charDB.activeProfile = targetProfile
CysUpgrade.statRows = charDB.profiles[targetProfile].statRows or { { key = "", weight = 0 } }
UpdateWeightsFromRows()
end
end
-- API for other addons: name the leveling set to use (fn returns a LEVEL_SETS key or nil), re-check now,
-- and read the weights a set uses at a level (your saved profile if you have one, else the set's defaults).
function CysUpgrade.SetLevelSetProvider(fn)
    CysUpgrade.levelSetProvider = fn
    CysUpgrade.Recheck()
end
function CysUpgrade.Recheck()
    if not CheckAutoProfileSwitch then return end
    pcall(CheckAutoProfileSwitch, "PROVIDER")
    if CysUpgrade.OnProfileAutoSwitched then pcall(CysUpgrade.OnProfileAutoSwitched) end
    if _G.UpdateCysBagsUpgradeOverlays then pcall(_G.UpdateCysBagsUpgradeOverlays) end
end
function CysUpgrade.WeightsFor(setKey, level)
    local set = LEVEL_SETS[setKey]
    if not set then return nil end
    local name = LevelSetProfileName(setKey, level)
    if not name then return nil end
    local rows
    local charKey = (UnitName("player") or "Unknown") .. " - " .. (GetRealmName() or "Unknown")
    local cd = CysUIDB and CysUIDB.upgrade and CysUIDB.upgrade.charProfiles and CysUIDB.upgrade.charProfiles[charKey]
    if cd and cd.profiles and cd.profiles[name] then rows = cd.profiles[name].statRows end
    if not rows then for _, st in ipairs(set) do if st.name == name then rows = st.rows end end end
    local w = {}
    for _, r in ipairs(rows or {}) do
        if r.key and r.key ~= "" then w[NormalizeStatKey(r.key)] = tonumber(r.weight) or 0 end
    end
    return w, name
end
local FRIENDLY = {
    ITEM_MOD_STRENGTH = "Strength", ITEM_MOD_AGILITY = "Agility", ITEM_MOD_STAMINA = "Stamina",
    ITEM_MOD_INTELLECT = "Intellect", ITEM_MOD_SPIRIT = "Spirit", ITEM_MOD_MANA = "Mana", ITEM_MOD_HEALTH = "Health",
    ITEM_MOD_HEALTH_REGEN = "Health per 5 Sec.", ITEM_MOD_SPELL_POWER = "Spell Power",
    ITEM_MOD_SPELL_HEALING_DONE = "Healing", ITEM_MOD_SPELL_DAMAGE_DONE = "Spell Damage", ITEM_MOD_SPELL_HIT_RATING = "Spell Hit",
    ITEM_MOD_SPELL_CRIT_RATING = "Spell Crit", ITEM_MOD_SPELL_PENETRATION = "Spell Penetration",
    ITEM_MOD_POWER_REGEN0 = "Mana per 5 Sec.", ITEM_MOD_ATTACK_POWER = "Attack Power",
    ITEM_MOD_RANGED_ATTACK_POWER = "Ranged Attack Power", ITEM_MOD_FERAL_ATTACK_POWER = "Feral Attack Power",
    ITEM_MOD_WEAPON_DPS = "Weapon DPS", ITEM_MOD_RANGED_DPS = "Ranged DPS", ITEM_MOD_HIT_RATING = "Hit Chance",
    ITEM_MOD_CRIT_RATING = "Crit Chance", ITEM_MOD_HASTE_RATING = "Haste", RESISTANCE0_NAME = "Armor",
    ITEM_MOD_EXPERTISE_RATING = "Expertise", ITEM_MOD_ARMOR_PENETRATION_RATING = "Armor Penetration",
    ITEM_MOD_DEFENSE_SKILL_RATING = "Defense", ITEM_MOD_DODGE_RATING = "Dodge Chance",
    ITEM_MOD_PARRY_RATING = "Parry Chance", ITEM_MOD_BLOCK_RATING = "Block Chance", ITEM_MOD_BLOCK_VALUE = "Block Value (Base)",
    ITEM_MOD_BLOCK_VALUE_BONUS = "Block Value (Bonus)",
    ITEM_MOD_WEAPON_DAMAGE_MIN = "Weapon Damage (Min)", ITEM_MOD_WEAPON_DAMAGE_MAX = "Weapon Damage (Max)",
    ITEM_MOD_RANGED_DAMAGE_MIN = "Ranged Damage (Min)", ITEM_MOD_RANGED_DAMAGE_MAX = "Ranged Damage (Max)",
    ITEM_MOD_SPELL_ARCANE_DAMAGE = "Arcane Damage", ITEM_MOD_SPELL_FIRE_DAMAGE = "Fire Damage",
    ITEM_MOD_SPELL_NATURE_DAMAGE = "Nature Damage", ITEM_MOD_SPELL_FROST_DAMAGE = "Frost Damage",
    ITEM_MOD_SPELL_SHADOW_DAMAGE = "Shadow Damage", ITEM_MOD_SPELL_HOLY_DAMAGE = "Holy Damage",
    RESISTANCE1_NAME = "Holy Resistance", RESISTANCE2_NAME = "Fire Resistance", RESISTANCE3_NAME = "Nature Resistance",
    RESISTANCE4_NAME = "Frost Resistance", RESISTANCE5_NAME = "Shadow Resistance", RESISTANCE6_NAME = "Arcane Resistance",
}
local function StatLabel(k)
    if FRIENDLY[k] then return FRIENDLY[k] end
    local s = string.lower((string.gsub(string.gsub(k, "^ITEM_MOD_", ""), "_", " ")))
    return (string.gsub(s, "(%a)(%w*)", function(a, b) return string.upper(a) .. b end))
end
local function Fmt(v) return string.format(v % 1 == 0 and "%d" or "%.1f", v) end
local function FmtSpeed(v)
    local t = string.format("%.2f", v)
    t = string.gsub(t, "0+$", "")
    return (string.gsub(t, "%.$", ""))
end
-- whole numbers like the site; a value that would round to 0 keeps its decimal so it never reads as "+0"
local function Whole(v)
    local r = math.floor(math.abs(v) + 0.5)
    if r == 0 then return string.format("%.1f", math.abs(v)) end
    return tostring(r)
end

-- Armor kits (the original leatherworking kits, unchanged on WoW Forever; prices come from Auctionator when it is
-- installed). `level` is only a fallback: the required level is read from the item itself once the game has it.
local ARMOR_KITS = {
    { name = "Light Armor Kit",  itemID = 2304,  armor = 8,  level = 0 },
    { name = "Medium Armor Kit", itemID = 2313,  armor = 16, level = 5 },
    { name = "Heavy Armor Kit",  itemID = 4265,  armor = 24, level = 20 },
    { name = "Thick Armor Kit",  itemID = 8173,  armor = 32, level = 30 },
    { name = "Rugged Armor Kit", itemID = 15564, armor = 40, level = 40 },
}
local KIT_SLOTS = { INVTYPE_CHEST = true, INVTYPE_ROBE = true, INVTYPE_LEGS = true, INVTYPE_HAND = true, INVTYPE_FEET = true }

local function BestKit()
    -- the best kit you can use: required level from the item (C_Item / GetItemInfo 5th value), else the table
    local me, best = UnitLevel("player") or 1, nil
    for _, kit in ipairs(ARMOR_KITS) do
        local name, _, _, _, minLevel = GetItemInfo(kit.itemID)
        local need = (name == kit.name and tonumber(minLevel)) or kit.level
        if me >= need then best = kit end
    end
    return best
end

local function KitPrice(kit)
    -- only trust the id if the game agrees on the name
    if GetItemInfo(kit.itemID) ~= kit.name then return nil end
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not (api and api.GetAuctionPriceByItemID) then return nil end
    local ok, price = pcall(api.GetAuctionPriceByItemID, "CysUI", kit.itemID)
    if ok and type(price) == "number" and price > 0 then return price end
end

function CysUpgrade.AddKitSuggestion(tooltip, itemLink, weights, equippedLink, itemScore, baseEP)
    local armorWeight = weights["RESISTANCE0_NAME"] or 0
    if armorWeight <= 0 then return end
    local equipLoc = select(9, GetItemInfo(itemLink))
    if not KIT_SLOTS[equipLoc or ""] then return end
    if next(GetEnchantStats(itemLink)) ~= nil then return end
    local best = BestKit()
    if not best then return end
    local ep = best.armor * armorWeight
    local price = KitPrice(best)
    if price then
        local gold = price / 10000
        tooltip:AddLine(string.format("Best armor kit: %s +%d Armor (+%.1f EP, %.1fg, %.1f EP per gold)", best.name, best.armor, ep, gold, gold > 0 and ep / gold or 0), 0.6, 0.8, 1)
    else
        tooltip:AddLine(string.format("Best armor kit: %s +%d Armor (+%.1f EP, if available)", best.name, best.armor, ep), 0.6, 0.8, 1)
    end
    -- both items with the same best kit (a new kit replaces the old one), so a kit cannot flatter either side
    if equippedLink and itemScore then
        local label, diff, pct = UpgradeLabel(itemScore + ep, equippedLink, (baseEP or 0) + ep)
        tooltip:AddLine(string.format("Both with the %s: %+.1f EP%s |c%s%s|r", best.name, diff,
            pct and string.format(" (%+.0f%%)", pct * 100) or "", LABEL_COLOR[label], LabelText(label, diff or 0)), 0.8, 0.8, 0.8)
    end
end

-- on an item you are wearing: would a better armor kit add armor?
function CysUpgrade.AddWornKitNote(tooltip, itemLink, weights)
    local armorWeight = weights["RESISTANCE0_NAME"] or 0
    if armorWeight <= 0 then return end
    local equipLoc = select(9, GetItemInfo(itemLink))
    if not KIT_SLOTS[equipLoc or ""] then return end
    local best = BestKit()
    if not best then return end
    local have = GetEnchantStats(itemLink)["RESISTANCE0_NAME"] or 0
    local gain = best.armor - have
    if gain <= 0 then return end
    local ep = gain * armorWeight
    local price = KitPrice(best)
    local cost = price and string.format(", %.1fg", price / 10000) or ", if available"
    tooltip:AddLine(string.format("%s would add +%d armor here (+%.1f EP%s)", best.name, gain, ep, cost), 0.6, 0.8, 1)
end

local SIDEGRADE = 0.05 -- a score difference smaller than this counts as the same

-- adds the score, what it replaces and exactly what changes to an item tooltip
local function OnTooltipItem(tooltip)
    -- comparison tooltips would otherwise compare an item with itself
    local tipName = tooltip:GetName()
    if tipName == "ShoppingTooltip1" or tipName == "ShoppingTooltip2" then return end

    local _, itemLink = tooltip:GetItem()
    if not itemLink or not IsItemValidForClass(itemLink) then return end

    UpdateWeightsFromRows()
    local weights = CysUpgrade.weights
    local profName = CysUpgrade.ActiveLabel()
    local itemScore = CysUpgrade:GetItemEP(itemLink, weights)
    if itemScore <= 0 then return end

    local isWorn = false
    for sl = 1, 19 do
        if WornLink(sl) == itemLink then isWorn = true; break end
    end
    if isWorn then
        tooltip:AddLine(" ")
        tooltip:AddLine(string.format("|cFFFFD100CysUpgrade Score [%s]:|r %s EP", profName, Whole(itemScore)), 1, 1, 1)
        CysUpgrade.AddWornKitNote(tooltip, itemLink, weights)
        return
    end

    local baseSlot, equippedLink, baseEP, setName, extra = GetBaseline(itemLink, weights)
    extra = extra or {}
    local soloScore = itemScore
    itemScore = itemScore + (extra.partnerEP or 0) -- a one-hander replacing a two-hander counts with its partner
    if not baseSlot then
        tooltip:AddLine(" ")
        tooltip:AddLine(string.format("|cFFFFD100CysUpgrade Score [%s]:|r %s EP", profName, Whole(itemScore)), 1, 1, 1)
        return
    end
    local label, diff, pct = UpgradeLabel(itemScore, equippedLink, baseEP or 0)
    local detail
    if not equippedLink then
        detail = ""
    else
        detail = string.format("  %+.1f EP%s", diff, pct and string.format(" (%+.0f%%)", pct * 100) or "")
    end
    tooltip:AddLine(" ")
    tooltip:AddLine(string.format("|cFFFFD100CysUpgrade Score [%s]:|r %s EP%s |c%s%s|r", profName, Whole(itemScore), detail, LABEL_COLOR[label], LabelText(label, diff or 0)), 1, 1, 1)

    -- the items this one replaces (two for a two-hander over main hand + off-hand)
    local baseLinks = {}
    if extra.baseLinks then
        for i = 1, 2 do if extra.baseLinks[i] then baseLinks[#baseLinks + 1] = extra.baseLinks[i] end end
    elseif equippedLink then
        baseLinks[1] = equippedLink
    end

    -- items are scored without enchants and armor kits; say what the swap would take off, and what a kit could add
    for _, bl in ipairs(baseLinks) do
        local ench = GetEnchantStats(bl)
        if next(ench) ~= nil then
            local enchEP = 0
            for k, v in pairs(ench) do enchEP = enchEP + v * (weights[k] or 0) end
            tooltip:AddLine(string.format("You'd lose: %s (%+.1f EP). Reapply on the new item?",
                table.concat(GetEnchantNames(bl), ", "), enchEP), 1, 0.6, 0.2)
        end
    end
    CysUpgrade.AddKitSuggestion(tooltip, itemLink, weights, equippedLink, soloScore, baseEP)

    if not equippedLink then
        tooltip:AddLine(setName and string.format("Replaces: nothing (empty slot in your %s set)", setName) or "Replaces: nothing (empty slot)", 0.2, 1, 0.2)
        return
    end

    local names = {}
    for _, bl in ipairs(baseLinks) do names[#names + 1] = GetItemInfo(bl) or "?" end
    tooltip:AddLine(string.format("Replaces: %s%s", table.concat(names, " + "), setName and (" (your " .. setName .. " set)") or ""), 0.8, 0.8, 0.8)
    if extra.partner then
        tooltip:AddLine(string.format("Paired with: %s (best %s in your bags)", GetItemInfo(extra.partner) or "?",
            extra.partnerIsMain and "main hand" or "off-hand"), 0.8, 0.8, 0.8)
    elseif extra.partnerEP ~= nil then
        tooltip:AddLine(string.format("No %s in your bags to pair it with, so this is the item on its own.",
            extra.partnerIsMain and "main hand" or "off-hand"), 1, 0.6, 0.2)
    end

    -- only the stats that really differ (both hands added up where two items are involved)
    local function Sum(links)
        local out = {}
        for _, l in ipairs(links) do
            for k, v in pairs(GetBaseStats(l)) do
                if k ~= "ITEM_MOD_ATTACK_SPEED" then out[k] = (out[k] or 0) + v end
            end
        end
        return out
    end
    -- weapon speed: main hand against main hand
    local newMain = (extra.partner and extra.partnerIsMain) and extra.partner or itemLink
    local newStats = Sum({ itemLink, extra.partner })
    local eqStats = Sum(baseLinks)
    newStats["ITEM_MOD_ATTACK_SPEED"] = GetBaseStats(newMain)["ITEM_MOD_ATTACK_SPEED"]
    eqStats["ITEM_MOD_ATTACK_SPEED"] = GetBaseStats(baseLinks[1])["ITEM_MOD_ATTACK_SPEED"]
    local keys, changes = {}, {}
    for k in pairs(newStats) do keys[k] = true end
    for k in pairs(eqStats) do keys[k] = true end
    for k in pairs(keys) do
        if k ~= "ITEM_MOD_ATTACK_SPEED" and k ~= "ITEM_MOD_RANGED_ATTACK_SPEED" then
            local delta = (newStats[k] or 0) - (eqStats[k] or 0)
            if math.abs(delta) > 0.001 then
                changes[#changes + 1] = { label = StatLabel(k), delta = delta, ep = delta * (weights[k] or 0) }
            end
        end
    end
    -- weapon speed counts like any other stat (speed x weight, as on SixtyUpgrades): a negative weight favors
    -- fast weapons, a positive one slow weapons
    local sn, se = newStats["ITEM_MOD_ATTACK_SPEED"], eqStats["ITEM_MOD_ATTACK_SPEED"]
    if sn and se and math.abs(sn - se) > 0.004 then
        changes[#changes + 1] = { label = "Weapon Speed", speed = true, delta = sn - se,
            ep = (sn - se) * (weights["ITEM_MOD_ATTACK_SPEED"] or 0) }
    end
    -- like the site: gains first, then losses, each group in alphabetical order
    -- "gain" means good for you: judged by the EP it adds (so a slower weapon with a negative speed weight,
    -- or fewer of a stat you give no weight, reads right); stats with no EP effect go by plain more/less
    local function IsGain(c)
        if math.abs(c.ep) >= 0.05 then return c.ep > 0 end
        return c.delta > 0
    end
    -- stats your weights ignore (no EP either way) go last, in grey, so they don't read as a gain or loss
    local function Scored(c) return math.abs(c.ep) >= 0.05 end
    table.sort(changes, function(a, b)
        local sa, sb = Scored(a), Scored(b)
        if sa ~= sb then return sa end
        local ga, gb = IsGain(a), IsGain(b)
        if ga ~= gb then return ga end
        return string.lower(a.label) < string.lower(b.label)
    end)
    if #changes == 0 then
        tooltip:AddLine("  Same stats as what you are wearing", 0.8, 0.8, 0.2)
    end
    for _, c in ipairs(changes) do
        local effect = ""
        if math.abs(c.ep) >= 0.05 then effect = string.format("  |cff999999(%+.1f EP)|r", c.ep) end
        local num = c.speed and FmtSpeed(c.delta) or Fmt(c.delta)
        if not Scored(c) then effect = "  |cff777777(not scored)|r" end
        local text = string.format(c.delta > 0 and "  • +%s %s%s" or "  • %s %s%s", num, c.label, effect)
        if not Scored(c) then
            tooltip:AddLine(text, 0.6, 0.6, 0.6)
        elseif IsGain(c) then
            tooltip:AddLine(text, 0.2, 1, 0.2)
        else
            tooltip:AddLine(text, 1, 0.2, 0.2)
        end
    end
end

CysUpgrade:SetScript("OnEvent", function(self, event, arg1)
if event == "ADDON_LOADED" then
local charKey = (UnitName("player") or "Unknown") .. " - " .. (GetRealmName() or "Unknown")
if CysUIDB then
CysUIDB.upgrade = CysUIDB.upgrade or {}
CysUIDB.upgrade.charProfiles = CysUIDB.upgrade.charProfiles or {}
CysUIDB.upgrade.charProfiles[charKey] = CysUIDB.upgrade.charProfiles[charKey] or { profiles = {}, activeProfile = "", specBindings = {} }
local charDB = CysUIDB.upgrade.charProfiles[charKey]
-- one-time switch of the weapon speed convention: the weight used to be multiplied by (3.0 - speed), now by speed
-- itself like SixtyUpgrades does, so the sign of every saved speed weight flips and nothing changes in practice
if (CysUIDB.upgrade.speedConvention or 1) < 2 then
for _, cd in pairs(CysUIDB.upgrade.charProfiles) do
for _, prof in pairs(cd.profiles or {}) do
for _, row in ipairs(prof.statRows or {}) do
if (row.key == "ITEM_MOD_ATTACK_SPEED" or row.key == "ITEM_MOD_RANGED_ATTACK_SPEED") and row.weight then
row.weight = -row.weight
end
end
end
end
CysUIDB.upgrade.speedConvention = 2
end
CysUpgrade.activeProfileName = charDB.activeProfile or ""
if CysUpgrade.activeProfileName ~= "" and charDB.profiles[CysUpgrade.activeProfileName] then
CysUpgrade.statRows = charDB.profiles[CysUpgrade.activeProfileName].statRows
else
CysUpgrade.statRows = { { key = "", weight = 0 } }
CysUpgrade.activeProfileName = ""
end
else
CysUpgrade.statRows = { { key = "", weight = 0 } }
CysUpgrade.activeProfileName = ""
end
UpdateWeightsFromRows()
elseif event == "PLAYER_LOGIN" then
local charKey = (UnitName("player") or "Unknown") .. " - " .. (GetRealmName() or "Unknown")
if CysUIDB and CysUIDB.upgrade and CysUIDB.upgrade.charProfiles and CysUIDB.upgrade.charProfiles[charKey] then
local charDB = CysUIDB.upgrade.charProfiles[charKey]
-- one time: tank profiles from the leveling sets move to the Survival + Threat blend; the old rows stay as "<name> (old)"
if not charDB.tankBlendV and charDB.profiles then
local _, myClass = UnitClass("player")
local names = {}
for name, prof in pairs(charDB.profiles) do
if type(prof) == "table" and not prof.blend and CysUpgrade.IsTankProfile(name, myClass) then names[#names + 1] = name end
end
for _, name in ipairs(names) do
local prof = charDB.profiles[name]
local old = name .. " (old)"
if not charDB.profiles[old] then
local copy = {}
for i, r in ipairs(prof.statRows or {}) do copy[i] = { key = r.key, weight = r.weight } end
charDB.profiles[old] = { statRows = copy }
end
prof.statRows = prof.statRows or {}
wipe(prof.statRows)
for i, r in ipairs(CysUpgrade.TankRows(myClass, CysUpgrade.TANK_DEFAULT)) do prof.statRows[i] = r end
prof.blend = CysUpgrade.TANK_DEFAULT
end
charDB.tankBlendV = 1
end
if CysUpgrade.activeProfileName ~= "" and charDB.profiles[CysUpgrade.activeProfileName] then
CysUpgrade.statRows = charDB.profiles[CysUpgrade.activeProfileName].statRows
end
end
-- Forever Leveling BiS tells us when its weights may have changed (level bracket, spec, its profiles)
local flb = FLBApi()
if flb and flb.OnChanged and not CysUpgrade.flbHooked then
CysUpgrade.flbHooked = true
pcall(flb.OnChanged, function()
flbCache = nil; flbAt = {}
if CysUpgrade.flbRefreshQueued then return end
CysUpgrade.flbRefreshQueued = true
C_Timer.After(0.3, function()
CysUpgrade.flbRefreshQueued = nil
UpdateWeightsFromRows()
if CysUpgrade.OnProfileAutoSwitched then pcall(CysUpgrade.OnProfileAutoSwitched) end
if _G.UpdateCysBagsUpgradeOverlays then pcall(_G.UpdateCysBagsUpgradeOverlays) end
end)
end)
end
flbCache = nil
UpdateWeightsFromRows()
CheckAutoProfileSwitch(event)
-- newer clients feed item tooltips through TooltipDataProcessor and drop the OnTooltipSetItem script
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
if not CysUpgrade.tipHooked then
CysUpgrade.tipHooked = true
pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tooltip)
if tooltip == GameTooltip then OnTooltipItem(tooltip) end
end)
end
elseif GameTooltip and GameTooltip.HookScript then
pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", OnTooltipItem)
end
elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "ACTIVE_TALENT_GROUP_CHANGED" then
CheckAutoProfileSwitch(event)
if event == "ACTIVE_TALENT_GROUP_CHANGED" and CysUpgrade.OnProfileAutoSwitched then pcall(CysUpgrade.OnProfileAutoSwitched) end
elseif event == "CHARACTER_POINTS_CHANGED" or event == "PLAYER_TALENT_UPDATE" then
CheckAutoProfileSwitch(event)
if CysUpgrade.OnProfileAutoSwitched then pcall(CysUpgrade.OnProfileAutoSwitched) end
elseif event == "PLAYER_LEVEL_UP" then
-- the new level isn't in UnitLevel yet when this fires
flbPendingLevel = tonumber(arg1); flbCache = nil; flbAt = {}
C_Timer.After(1, function() flbPendingLevel = nil; flbCache = nil end)
CheckAutoProfileSwitch(event, arg1)
if CysUpgrade.OnProfileAutoSwitched then pcall(CysUpgrade.OnProfileAutoSwitched) end
elseif event == "PLAYER_LOGOUT" then
local charKey = (UnitName("player") or "Unknown") .. " - " .. (GetRealmName() or "Unknown")
if CysUIDB and CysUIDB.upgrade and CysUpgrade.activeProfileName ~= "" then
CysUIDB.upgrade.charProfiles = CysUIDB.upgrade.charProfiles or {}
CysUIDB.upgrade.charProfiles[charKey] = CysUIDB.upgrade.charProfiles[charKey] or { profiles = {} }
CysUpgrade.activeProfileName = CysUpgrade.activeProfileName
CysUIDB.upgrade.charProfiles[charKey].activeProfile = CysUpgrade.activeProfileName
local profs = CysUIDB.upgrade.charProfiles[charKey].profiles
local p = type(profs[CysUpgrade.activeProfileName]) == "table" and profs[CysUpgrade.activeProfileName] or {}
p.statRows = CysUpgrade.statRows -- keep the profile's other fields (the tank blend)
profs[CysUpgrade.activeProfileName] = p
end
end
end)
local STAT_REGISTRY = {
{ name = "Strength", key = "ITEM_MOD_STRENGTH_SHORT" },
{ name = "Agility", key = "ITEM_MOD_AGILITY_SHORT" },
{ name = "Stamina", key = "ITEM_MOD_STAMINA_SHORT" },
{ name = "Intellect", key = "ITEM_MOD_INTELLECT_SHORT" },
{ name = "Spirit", key = "ITEM_MOD_SPIRIT_SHORT" },
{ name = "Mana", key = "ITEM_MOD_MANA_SHORT" },
{ name = "Health", key = "ITEM_MOD_HEALTH_SHORT" },
{ name = "Health per 5 Sec.", key = "ITEM_MOD_HEALTH_REGEN_SHORT" },
{ name = "Spell Damage", key = "ITEM_MOD_SPELL_POWER_SHORT" },
{ name = "Healing", key = "ITEM_MOD_SPELL_HEALING_DONE_SHORT" },
{ name = "Spell Hit", key = "ITEM_MOD_SPELL_HIT_RATING_SHORT" },
{ name = "Spell Crit", key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT" },
{ name = "Spell Penetration", key = "ITEM_MOD_SPELL_PENETRATION_SHORT" },
{ name = "Mana per 5 Sec.", key = "ITEM_MOD_POWER_REGEN0_SHORT" },
{ name = "Arcane Damage", key = "ITEM_MOD_SPELL_ARCANE_DAMAGE_SHORT" },
{ name = "Fire Damage", key = "ITEM_MOD_SPELL_FIRE_DAMAGE_SHORT" },
{ name = "Nature Damage", key = "ITEM_MOD_SPELL_NATURE_DAMAGE_SHORT" },
{ name = "Frost Damage", key = "ITEM_MOD_SPELL_FROST_DAMAGE_SHORT" },
{ name = "Shadow Damage", key = "ITEM_MOD_SPELL_SHADOW_DAMAGE_SHORT" },
{ name = "Holy Damage", key = "ITEM_MOD_SPELL_HOLY_DAMAGE_SHORT" },
{ name = "Attack Power", key = "ITEM_MOD_ATTACK_POWER_SHORT" },
{ name = "Feral Attack Power", key = "ITEM_MOD_FERAL_ATTACK_POWER_SHORT" },
{ name = "Weapon DPS", key = "ITEM_MOD_WEAPON_DPS" },
{ name = "Weapon Speed", key = "ITEM_MOD_ATTACK_SPEED" },
{ name = "Hit Chance", key = "ITEM_MOD_HIT_RATING_SHORT" },
{ name = "Crit Chance", key = "ITEM_MOD_CRIT_RATING_SHORT" },
{ name = "Haste", key = "ITEM_MOD_HASTE_RATING_SHORT" },
{ name = "Expertise", key = "ITEM_MOD_EXPERTISE_RATING_SHORT" },
{ name = "Armor Penetration", key = "ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT" },
{ name = "Ranged Attack Power", key = "ITEM_MOD_RANGED_ATTACK_POWER_SHORT" },
{ name = "Ranged Weapon DPS", key = "ITEM_MOD_RANGED_DPS" },
{ name = "Ranged Weapon Speed", key = "ITEM_MOD_RANGED_ATTACK_SPEED" },
{ name = "Ranged Hit Chance", key = "ITEM_MOD_SPELL_HIT_RATING_SHORT" },
{ name = "Armor", key = "RESISTANCE0_NAME" },
{ name = "Defense", key = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT" },
{ name = "Dodge Chance", key = "ITEM_MOD_DODGE_RATING_SHORT" },
{ name = "Parry Chance", key = "ITEM_MOD_PARRY_RATING_SHORT" },
{ name = "Block Chance", key = "ITEM_MOD_BLOCK_RATING_SHORT" },
{ name = "Block Value", key = "ITEM_MOD_BLOCK_VALUE_SHORT" },
{ name = "Block Value (Bonus)", key = "ITEM_MOD_BLOCK_VALUE_BONUS" },
{ name = "Arcane Resistance", key = "RESISTANCE6_NAME" },
{ name = "Fire Resistance", key = "RESISTANCE2_NAME" },
{ name = "Nature Resistance", key = "RESISTANCE3_NAME" },
{ name = "Frost Resistance", key = "RESISTANCE4_NAME" },
{ name = "Shadow Resistance", key = "RESISTANCE5_NAME" },
}
local ALIAS_MAP = {
strength = "ITEM_MOD_STRENGTH_SHORT", str = "ITEM_MOD_STRENGTH_SHORT",
agility = "ITEM_MOD_AGILITY_SHORT", agi = "ITEM_MOD_AGILITY_SHORT",
stamina = "ITEM_MOD_STAMINA_SHORT", sta = "ITEM_MOD_STAMINA_SHORT",
intellect = "ITEM_MOD_INTELLECT_SHORT", int = "ITEM_MOD_INTELLECT_SHORT",
spirit = "ITEM_MOD_SPIRIT_SHORT", spi = "ITEM_MOD_SPIRIT_SHORT",
mana = "ITEM_MOD_MANA_SHORT", health = "ITEM_MOD_HEALTH_SHORT",
hp5 = "ITEM_MOD_HEALTH_REGEN_SHORT", healthper5sec = "ITEM_MOD_HEALTH_REGEN_SHORT",
spelldamage = "ITEM_MOD_SPELL_POWER_SHORT", sp = "ITEM_MOD_SPELL_POWER_SHORT",
healing = "ITEM_MOD_SPELL_HEALING_DONE_SHORT", heal = "ITEM_MOD_SPELL_HEALING_DONE_SHORT",
spellhit = "ITEM_MOD_SPELL_HIT_RATING_SHORT",
spellcrit = "ITEM_MOD_SPELL_CRIT_RATING_SHORT",
spellpenetration = "ITEM_MOD_SPELL_PENETRATION_SHORT", spellpen = "ITEM_MOD_SPELL_PENETRATION_SHORT",
mp5 = "ITEM_MOD_POWER_REGEN0_SHORT", manaper5sec = "ITEM_MOD_POWER_REGEN0_SHORT",
arcanedamage = "ITEM_MOD_SPELL_ARCANE_DAMAGE_SHORT",
firedamage = "ITEM_MOD_SPELL_FIRE_DAMAGE_SHORT",
naturedamage = "ITEM_MOD_SPELL_NATURE_DAMAGE_SHORT",
frostdamage = "ITEM_MOD_SPELL_FROST_DAMAGE_SHORT",
shadowdamage = "ITEM_MOD_SPELL_SHADOW_DAMAGE_SHORT",
holydamage = "ITEM_MOD_SPELL_HOLY_DAMAGE_SHORT",
attackpower = "ITEM_MOD_ATTACK_POWER_SHORT", ap = "ITEM_MOD_ATTACK_POWER_SHORT",
feralattackpower = "ITEM_MOD_FERAL_ATTACK_POWER_SHORT", fap = "ITEM_MOD_FERAL_ATTACK_POWER_SHORT",
dps = "ITEM_MOD_WEAPON_DPS", weapondps = "ITEM_MOD_WEAPON_DPS",
speed = "ITEM_MOD_ATTACK_SPEED", weaponspeed = "ITEM_MOD_ATTACK_SPEED",
hit = "ITEM_MOD_HIT_RATING_SHORT", hitchance = "ITEM_MOD_HIT_RATING_SHORT",
crit = "ITEM_MOD_CRIT_RATING_SHORT", critchance = "ITEM_MOD_CRIT_RATING_SHORT",
haste = "ITEM_MOD_HASTE_RATING_SHORT",
expertise = "ITEM_MOD_EXPERTISE_RATING_SHORT", expertiserating = "ITEM_MOD_EXPERTISE_RATING_SHORT",
armorpenetration = "ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT", armorpen = "ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT", arp = "ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT",
spellpierce = "ITEM_MOD_SPELL_PENETRATION_SHORT",
rangedattackpower = "ITEM_MOD_RANGED_ATTACK_POWER_SHORT", rap = "ITEM_MOD_RANGED_ATTACK_POWER_SHORT",
rangeddps = "ITEM_MOD_RANGED_DPS", rangedweapondps = "ITEM_MOD_RANGED_DPS",
rangedweaponspeed = "ITEM_MOD_RANGED_ATTACK_SPEED",
rangedhitchance = "ITEM_MOD_SPELL_HIT_RATING_SHORT",
armor = "RESISTANCE0_NAME",
defense = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT",
dodge = "ITEM_MOD_DODGE_RATING_SHORT", dodgechance = "ITEM_MOD_DODGE_RATING_SHORT",
parry = "ITEM_MOD_PARRY_RATING_SHORT", parrychance = "ITEM_MOD_PARRY_RATING_SHORT",
block = "ITEM_MOD_BLOCK_RATING_SHORT", blockchance = "ITEM_MOD_BLOCK_RATING_SHORT",
blockvalue = "ITEM_MOD_BLOCK_VALUE_SHORT", blockvaluebase = "ITEM_MOD_BLOCK_VALUE_SHORT",
blockvaluebonus = "ITEM_MOD_BLOCK_VALUE_BONUS", bonusblockvalue = "ITEM_MOD_BLOCK_VALUE_BONUS",
arcaneresistance = "RESISTANCE6_NAME", arcaneres = "RESISTANCE6_NAME",
fireresistance = "RESISTANCE2_NAME", fireres = "RESISTANCE2_NAME",
natureresistance = "RESISTANCE3_NAME", natureres = "RESISTANCE3_NAME",
frostresistance = "RESISTANCE4_NAME", frostres = "RESISTANCE4_NAME",
shadowresistance = "RESISTANCE5_NAME", shadowres = "RESISTANCE5_NAME",
}
CysUpgrade.activeProfileName = ""
CysUpgrade.weights = {}
local function NormName(s) return (string.gsub(string.lower(s or ""), "[^%w]", "")) end
local NAME_TO_KEY
local function ResolveStatKey(raw)
    if not NAME_TO_KEY then
        NAME_TO_KEY = {}
        for _, info in ipairs(STAT_REGISTRY) do
            local n = NormName(info.name)
            if not NAME_TO_KEY[n] then NAME_TO_KEY[n] = info.key end
        end
    end
    local n = NormName(raw)
    if ALIAS_MAP[n] then return ALIAS_MAP[n] end
    if NAME_TO_KEY[n] then return NAME_TO_KEY[n] end
    if string.find(raw, "^ITEM_MOD_") or string.find(raw, "^RESISTANCE%d_NAME$") then return raw end
    return nil
end

-- "Stamina=1, Intellect=0.8" (also one "Name, 1.2" or "Name: 1.2" per line)
local function ParseWeights(text)
    local rows, skipped = {}, 0
    local function Take(name, value)
        local key = ResolveStatKey(strtrim(name))
        local num = tonumber(value)
        if key and num then
            rows[#rows + 1] = { key = key, weight = num }
        else
            skipped = skipped + 1
        end
    end
    for rawLine in string.gmatch(text .. "\n", "([^\r\n]+)") do
        local line = strtrim(rawLine)
        if string.lower(line):gsub("%s", "") == "stat,value" then line = "" end -- the header line of a SixtyUpgrades CSV
        if line ~= "" then
            if string.find(line, "=") then
                for token in string.gmatch(line .. ",", "([^,;]+)[,;]") do
                    local name, value = string.match(token, "^%s*(.-)%s*=%s*([%-%d%.]+)%s*$")
                    if name then Take(name, value) elseif strtrim(token) ~= "" then skipped = skipped + 1 end
                end
            else
                local name, value = string.match(line, "^%s*(.-)%s*[,:\t]%s*([%-%d%.]+)%s*$")
                if name then Take(name, value) else skipped = skipped + 1 end
            end
        end
    end
    return rows, skipped
end

-- How SixtyUpgrades spells each stat in its CSV (Point Configuration > CSV). The first seven are confirmed from
-- the site; the rest follow the same style and may need a tweak if the site rejects one.
local SITE_NAMES = {
    ITEM_MOD_STRENGTH_SHORT = "strength", ITEM_MOD_AGILITY_SHORT = "agility", ITEM_MOD_STAMINA_SHORT = "stamina",
    ITEM_MOD_INTELLECT_SHORT = "intellect", ITEM_MOD_SPIRIT_SHORT = "spirit",
    ITEM_MOD_ATTACK_POWER_SHORT = "attackPower", ITEM_MOD_CRIT_RATING_SHORT = "crit", ITEM_MOD_HIT_RATING_SHORT = "hit",
    ITEM_MOD_WEAPON_DPS = "dps", ITEM_MOD_ATTACK_SPEED = "speed", RESISTANCE0_NAME = "armor",
    ITEM_MOD_SPELL_POWER_SHORT = "spellPower", ITEM_MOD_SPELL_HEALING_DONE_SHORT = "healing",
    ITEM_MOD_POWER_REGEN0_SHORT = "mp5", ITEM_MOD_HASTE_RATING_SHORT = "haste",
    ITEM_MOD_EXPERTISE_RATING_SHORT = "expertise", ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT = "armorPenetration",
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "defense", ITEM_MOD_DODGE_RATING_SHORT = "dodge",
    ITEM_MOD_PARRY_RATING_SHORT = "parry", ITEM_MOD_BLOCK_RATING_SHORT = "block", ITEM_MOD_BLOCK_VALUE_SHORT = "blockValue", ITEM_MOD_BLOCK_VALUE_BONUS = "blockValueBonus",
    ITEM_MOD_HEALTH_SHORT = "health", ITEM_MOD_MANA_SHORT = "mana", ITEM_MOD_HEALTH_REGEN_SHORT = "hp5",
    ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "rangedAttackPower", ITEM_MOD_FERAL_ATTACK_POWER_SHORT = "feralAttackPower",
}
local function ExportText()
    local lines = { "Stat,Value" }
    for _, row in ipairs(CysUpgrade.statRows or {}) do
        if row.key and row.key ~= "" and row.weight then
            local name = SITE_NAMES[row.key]
            if not name then
                for _, info in ipairs(STAT_REGISTRY) do
                    if info.key == row.key then name = NormName(info.name); break end
                end
            end
            lines[#lines + 1] = string.format("%s,%s", name or row.key, tostring(row.weight))
        end
    end
    return table.concat(lines, "\n")
end

CreateImportExportPopup = function(parent, callback)
    if CysUpgrade.iePopup then
        CysUpgrade.iePopup:ClearAllPoints()
        CysUpgrade.iePopup:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        return CysUpgrade.iePopup
    end
    local W = CysUI.W
    local T = W.T
    local f = CreateFrame("Frame", "CysUpgradeIEPopup", UIParent)
    CysUpgrade.iePopup = f
    f:SetSize(400, 290)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(200)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    W.Texture(f, "BACKGROUND", T.bg):SetAllPoints()
    W.Border(f, 1, T.border, "BORDER")

    local title = W.Text(f, 13, T.accent, "CENTER")
    title:SetPoint("TOP", 0, -14)
    title:SetText("Import / Export weights")
    local hint = W.Text(f, 11, T.desc)
    hint:SetPoint("TOPLEFT", 16, -38)
    hint:SetWidth(368)
    hint:SetJustifyV("TOP")
    hint:SetText("Copy this into SixtyUpgrades (Point Configuration > CSV). To bring weights in, paste the site's CSV, or a line like  Stamina=1, Intellect=0.8,  and press Import. Weights work exactly like the site's, so the same numbers give the same result. If the site rejects a stat name, delete that line.")

    local field = CreateFrame("Frame", nil, f)
    field:SetPoint("TOPLEFT", 16, -112)
    field:SetSize(368, 130)
    W.Texture(field, "BACKGROUND", T.field):SetAllPoints()
    W.Border(field, 1, T.line, "BORDER")
    local editBox = CreateFrame("EditBox", nil, field)
    editBox:SetPoint("TOPLEFT", 6, -6)
    editBox:SetPoint("BOTTOMRIGHT", -6, 6)
    editBox:SetMultiLine(true)
    editBox:SetAutoFocus(false)
    editBox:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "")
    editBox:SetTextColor(T.text[1], T.text[2], T.text[3])
    editBox:SetScript("OnEscapePressed", function(self) self:ClearFocus(); f:Hide() end)

    local status = W.Text(f, 11, T.desc, "CENTER")
    status:SetPoint("BOTTOM", 0, 46)
    status:SetWidth(368)

    local importBtn = W.Button(f, 110, 24, "Import", true)
    importBtn:SetPoint("BOTTOMLEFT", 16, 14)
    importBtn:SetScript("OnClick", function()
        local rows, skipped = ParseWeights(editBox:GetText() or "")
        if #rows == 0 then
            status:SetText("Nothing could be read from that text.")
            status:SetTextColor(T.danger[1], T.danger[2], T.danger[3])
            return
        end
        CysUpgrade.statRows = rows
        UpdateWeightsFromRows()
        if callback then callback() end
        print(string.format("|cFF00BFFF[CysUpgrade]|r Imported %d stat weights%s.", #rows,
            skipped > 0 and (" (" .. skipped .. " not recognised)") or ""))
        f:Hide()
    end)
    local closeBtn = W.Button(f, 110, 24, "Close")
    closeBtn:SetPoint("BOTTOMRIGHT", -16, 14)
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    f:SetScript("OnShow", function()
        status:SetText("")
        editBox:SetText(ExportText())
        editBox:SetFocus()
        editBox:HighlightText()
    end)
    tinsert(UISpecialFrames, "CysUpgradeIEPopup")
    f:Hide()
    return f
end
CreateUserGuidePopup = function(parent)
if CysUpgrade.guidePopup then
CysUpgrade.guidePopup:ClearAllPoints()
CysUpgrade.guidePopup:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
return CysUpgrade.guidePopup
end
local f = CreateFrame("Frame", "CysUpgradeGuidePopup", UIParent)
CysUpgrade.guidePopup = f
f:SetSize(420, 360)
f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
f:SetFrameStrata("FULLSCREEN_DIALOG")
f:SetFrameLevel(999)
f:SetMovable(true)
f:EnableMouse(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", f.StartMoving)
f:SetScript("OnDragStop", f.StopMovingOrSizing)
local bg = f:CreateTexture(nil, "BACKGROUND")
bg:SetColorTexture(0.067, 0.067, 0.067, 1)
bg:SetAllPoints()
local function CreateBorder(p, thickness, color)
local e = {}
for i = 1, 4 do
e[i] = p:CreateTexture(nil, "BORDER")
e[i]:SetColorTexture(color[1], color[2], color[3], 1)
if color == CysUI.W.T.border then CysUI.W.TrackEdge(e[i]) end
end
e[1]:SetPoint("TOPLEFT");     e[1]:SetPoint("TOPRIGHT");     e[1]:SetHeight(thickness)
e[2]:SetPoint("BOTTOMLEFT");  e[2]:SetPoint("BOTTOMRIGHT");  e[2]:SetHeight(thickness)
e[3]:SetPoint("TOPLEFT");     e[3]:SetPoint("BOTTOMLEFT");   e[3]:SetWidth(thickness)
e[4]:SetPoint("TOPRIGHT");    e[4]:SetPoint("BOTTOMRIGHT");  e[4]:SetWidth(thickness)
return e
end
CreateBorder(f, 1, CysUI.W.T.border)
local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetPoint("TOP", f, "TOP", 0, -16)
title:SetTextColor(1, 0.82, 0)
title:SetText("CysUpgrade - User Guide & Stat Weights")
local close = CreateFrame("Button", nil, f)
close:SetSize(24, 24)
close:SetPoint("TOPRIGHT", -6, -6)
local closeText = CysUI.W.CloseGlyph(close, { 1, 1, 1 })
close:SetScript("OnEnter", function() closeText:SetTextColor(1, 0.3, 0.3) end)
close:SetScript("OnLeave", function() closeText:SetTextColor(1, 1, 1) end)
close:SetScript("OnClick", function() f:Hide() end)
local scrollFrame = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
scrollFrame:SetSize(370, 240)
scrollFrame:SetPoint("TOP", title, "BOTTOM", 0, -10)
local content = CreateFrame("Frame", nil, scrollFrame)
content:SetSize(350, 260)
scrollFrame:SetScrollChild(content)
local text = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
text:SetPoint("TOPLEFT", 10, -10)
text:SetWidth(340)
text:SetJustifyH("LEFT")
text:SetText(
"|cFFFFD100How Equivalency Points (EP) Work:|r\n" ..
"CysUpgrade calculates an item's total worth by multiplying each stat value by its assigned weight and summing them up, identical to SixtyUpgrades.\n\n" ..
"|cFFFFD100Standard Stats:|r\n" ..
"• Formula: StatValue × Weight\n" ..
"• Example: 10 Stamina with a weight of 2.0 = 20 EP.\n\n" ..
"|cFFFFD100Weapon DPS:|r\n" ..
"• Formula: WeaponDPS × Weight\n" ..
"• Weights raw weapon damage output directly.\n\n" ..
"|cFFFFD100Weapon Speed:|r\n" ..
"• Formula: WeaponSpeed × Weight (the same as SixtyUpgrades).\n" ..
"• A NEGATIVE weight favors fast weapons, a POSITIVE weight favors slow ones. A weight of -5 means a weapon that is 1.0 faster is worth 5 EP.\n" ..
"• Early shaman tanking (no Stormstrike yet): use a negative weight like -5 so fast weapons (under 2.00) win. Later, once you have Stormstrike: switch it to a positive number, or make a second profile and bind it to your other spec."
)
content:SetHeight(text:GetStringHeight() + 24)
local closeBtn = CysUI.W.Button(f, 100, 24, "Got it", true)
closeBtn:SetPoint("BOTTOM", f, "BOTTOM", 0, 16)
closeBtn:SetScript("OnClick", function() f:Hide() end)
f:Hide()
return f
end
local function SetupUpwardUpgradeIcon(btn)
if not btn.CysUpgradeIcon then
local bg = btn:CreateTexture(nil, "OVERLAY", nil, 1)
bg:SetSize(16, 16)
bg:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
bg:SetColorTexture(0, 0, 0, 0.8)
bg:Hide()
btn.CysUpgradeBg = bg
local icon = btn:CreateTexture(nil, "OVERLAY", nil, 2)
icon:SetSize(14, 14)
icon:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
icon:SetTexture("Interface\\Buttons\\UI-MicroStream-Green")
icon:SetTexCoord(0, 1, 1, 0)
icon:SetVertexColor(0, 1, 1)
icon:Hide()
btn.CysUpgradeIcon = icon
end
end
-- Verdicts are kept per item: Cys's Bags calls this on every redraw, and scoring every piece of gear each time
-- cost frames. bagsOnly = only the bags changed; then they are worked out again only when your worn gear, level,
-- profile or the gear you carry is different. Any other call (weights, profile, spec) starts fresh.
local arrowFor, arrowCount, arrowSig = {}, 0, nil
function _G.UpdateCysBagsUpgradeOverlays(bagsOnly)
local sig = { tostring(CysUpgrade.weights), CysUpgrade.activeProfileName or "", UnitLevel("player") or 0, CanDualWield() and "dw" or "" }
for slot = 1, 19 do sig[#sig + 1] = WornLink(slot) or "-" end
sig = table.concat(sig, ";")
local carried, n, unknown = {}, 0, false
for bag = 0, 4 do
for slot = 1, (CC.GetContainerNumSlots(bag) or 0) do
local link = CC.GetContainerItemLink(bag, slot)
if link and not carried[link] then
carried[link] = true
n = n + 1
if arrowFor[link] == nil then unknown = true end
end
end
end
if not bagsOnly or unknown or n ~= arrowCount or sig ~= arrowSig then wipe(arrowFor) end
arrowCount, arrowSig = n, sig
for bag = 0, 4 do
local numSlots = CC.GetContainerNumSlots(bag) or 0
for slot = 1, numSlots do
local btn = _G[string.format("CysBagsItem%d_%d", bag, slot)]
if btn then
SetupUpwardUpgradeIcon(btn)
local itemLink = CC.GetContainerItemLink(bag, slot)
local showUpgrade = false
local valid = itemLink and arrowFor[itemLink] == nil and IsItemValidForClass(itemLink)
if itemLink and arrowFor[itemLink] ~= nil then
showUpgrade = arrowFor[itemLink]
elseif valid then
UpdateWeightsFromRows()
local itemScore = CysUpgrade:GetItemEP(itemLink, CysUpgrade.weights)
if itemScore > 0 then
local bSlot, eqLink, eqScore, _, extra = GetBaseline(itemLink, CysUpgrade.weights)
if bSlot then
local lbl = UpgradeLabel(itemScore + (extra and extra.partnerEP or 0), eqLink, eqScore or 0)
showUpgrade = (lbl == "Upgrade" or lbl == "Big upgrade")
end
end
end
-- kept once the game has really loaded the item (a first look can come back empty)
if itemLink and arrowFor[itemLink] == nil and GetItemInfo(itemLink) and (not valid or statCache[itemLink]) then
arrowFor[itemLink] = showUpgrade
end
btn.CysUpgradeIcon:SetShown(showUpgrade)
if btn.CysUpgradeBg then btn.CysUpgradeBg:SetShown(showUpgrade) end
end
end
end
end
-- how many different pieces in the bags beat what you wear (CysUI Home)
function CysUpgrade.BagUpgrades()
local n, seen = 0, {}
UpdateWeightsFromRows()
for bag = 0, 4 do
for slot = 1, (CC.GetContainerNumSlots(bag) or 0) do
local link = CC.GetContainerItemLink(bag, slot)
if link and not seen[link] then
seen[link] = true
local loc = select(4, C_Item.GetItemInfoInstant(link))
if loc and loc ~= "" and loc ~= "INVTYPE_NON_EQUIP_IGNORE" and loc ~= "INVTYPE_BAG" and IsItemValidForClass(link) then
local score = CysUpgrade:GetItemEP(link, CysUpgrade.weights)
local bSlot, eqLink, eqScore, _, extra
if score > 0 then bSlot, eqLink, eqScore, _, extra = GetBaseline(link, CysUpgrade.weights) end
if bSlot then
local lbl = UpgradeLabel(score + (extra and extra.partnerEP or 0), eqLink, eqScore or 0)
if lbl == "Upgrade" or lbl == "Big upgrade" then n = n + 1 end
end
end
end
end
end
return n
end
local STAT_CATEGORIES = {
{ category = "ATTRIBUTES", stats = {
{ text = "Strength", key = "ITEM_MOD_STRENGTH_SHORT" },
{ text = "Agility", key = "ITEM_MOD_AGILITY_SHORT" },
{ text = "Stamina", key = "ITEM_MOD_STAMINA_SHORT" },
{ text = "Intellect", key = "ITEM_MOD_INTELLECT_SHORT" },
{ text = "Spirit", key = "ITEM_MOD_SPIRIT_SHORT" },
{ text = "Mana", key = "ITEM_MOD_MANA_SHORT" },
{ text = "Health", key = "ITEM_MOD_HEALTH_SHORT" },
{ text = "Health per 5 Sec.", key = "ITEM_MOD_HEALTH_REGEN_SHORT" },
}},
{ category = "SPELL", stats = {
{ text = "Spell Damage", key = "ITEM_MOD_SPELL_POWER_SHORT" },
{ text = "Healing", key = "ITEM_MOD_SPELL_HEALING_DONE_SHORT" },
{ text = "Spell Hit", key = "ITEM_MOD_SPELL_HIT_RATING_SHORT" },
{ text = "Spell Crit", key = "ITEM_MOD_SPELL_CRIT_RATING_SHORT" },
{ text = "Spell Penetration", key = "ITEM_MOD_SPELL_PENETRATION_SHORT" },
{ text = "Mana per 5 Sec.", key = "ITEM_MOD_POWER_REGEN0_SHORT" },
{ text = "Arcane Damage", key = "ITEM_MOD_SPELL_ARCANE_DAMAGE_SHORT" },
{ text = "Fire Damage", key = "ITEM_MOD_SPELL_FIRE_DAMAGE_SHORT" },
{ text = "Nature Damage", key = "ITEM_MOD_SPELL_NATURE_DAMAGE_SHORT" },
{ text = "Frost Damage", key = "ITEM_MOD_SPELL_FROST_DAMAGE_SHORT" },
{ text = "Shadow Damage", key = "ITEM_MOD_SPELL_SHADOW_DAMAGE_SHORT" },
{ text = "Holy Damage", key = "ITEM_MOD_SPELL_HOLY_DAMAGE_SHORT" },
}},
{ category = "MELEE", stats = {
{ text = "Attack Power", key = "ITEM_MOD_ATTACK_POWER_SHORT" },
{ text = "Feral Attack Power", key = "ITEM_MOD_FERAL_ATTACK_POWER_SHORT" },
{ text = "Weapon DPS", key = "ITEM_MOD_WEAPON_DPS" },
{ text = "Weapon Speed", key = "ITEM_MOD_ATTACK_SPEED" },
{ text = "Hit Chance", key = "ITEM_MOD_HIT_RATING_SHORT" },
{ text = "Crit Chance", key = "ITEM_MOD_CRIT_RATING_SHORT" },
{ text = "Haste", key = "ITEM_MOD_HASTE_RATING_SHORT" },
{ text = "Expertise", key = "ITEM_MOD_EXPERTISE_RATING_SHORT" },
{ text = "Armor Penetration", key = "ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT" },
}},
{ category = "RANGED", stats = {
{ text = "Ranged Attack Power", key = "ITEM_MOD_RANGED_ATTACK_POWER_SHORT" },
{ text = "Ranged Weapon DPS", key = "ITEM_MOD_RANGED_DPS" },
{ text = "Ranged Weapon Speed", key = "ITEM_MOD_RANGED_ATTACK_SPEED" },
{ text = "Ranged Hit Chance", key = "ITEM_MOD_SPELL_HIT_RATING_SHORT" },
}},
{ category = "DEFENSE", stats = {
{ text = "Armor", key = "RESISTANCE0_NAME" },
{ text = "Defense", key = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT" },
{ text = "Dodge Chance", key = "ITEM_MOD_DODGE_RATING_SHORT" },
{ text = "Parry Chance", key = "ITEM_MOD_PARRY_RATING_SHORT" },
{ text = "Block Chance", key = "ITEM_MOD_BLOCK_RATING_SHORT" },
{ text = "Block Value", key = "ITEM_MOD_BLOCK_VALUE_SHORT" },
{ text = "Block Value (Bonus)", key = "ITEM_MOD_BLOCK_VALUE_BONUS" },
}},
{ category = "RESISTANCES", stats = {
{ text = "Arcane Resistance", key = "RESISTANCE6_NAME" },
{ text = "Fire Resistance", key = "RESISTANCE2_NAME" },
{ text = "Nature Resistance", key = "RESISTANCE3_NAME" },
{ text = "Frost Resistance", key = "RESISTANCE4_NAME" },
{ text = "Shadow Resistance", key = "RESISTANCE5_NAME" },
}},
}

-- A small themed pop-up list (replaces the Blizzard drop-down): entries are
-- { text, func } or { text, children = {...} }; clicking outside closes it.
local menu
local function HideMenu() if menu then menu:Hide() end end
local function ShowMenu(anchor, entries)
    local W = CysUI.W
    local T = W.T
    if not menu then
        menu = CreateFrame("Frame", "CysUpgradeMenu", UIParent)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:SetFrameLevel(300)
        menu:EnableMouse(true)
        menu:SetClampedToScreen(true)
        W.Texture(menu, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.98 }):SetAllPoints()
        W.Border(menu, 1, T.border, "BORDER")
        menu.items = {}
        local was = false
        menu:SetScript("OnUpdate", function(self)
            local down = IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton")
            if down and not was and not self:IsMouseOver() and not (self.anchor and self.anchor:IsMouseOver()) then self:Hide() end
            was = down
        end)
        menu:Hide()
    end
    menu.anchor = anchor
    local ROW, WIDTH = 19, 200
    for _, b in ipairs(menu.items) do b:Hide() end
    for i, e in ipairs(entries) do
        local b = menu.items[i]
        if not b then
            b = CreateFrame("Button", nil, menu)
            b:SetHeight(ROW)
            b.hl = W.Texture(b, "BACKGROUND", T.selected)
            b.hl:SetAllPoints()
            b.hl:Hide()
            b.text = W.Text(b, 11, T.text)
            b.text:SetPoint("LEFT", 8, 0)
            b.arrow = W.Text(b, 11, T.dim, "RIGHT")
            b.arrow:SetPoint("RIGHT", -8, 0)
            b:SetScript("OnEnter", function(s) s.hl:Show() end)
            b:SetScript("OnLeave", function(s) s.hl:Hide() end)
            menu.items[i] = b
        end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", menu, "TOPLEFT", 1, -1 - (i - 1) * ROW)
        b:SetWidth(WIDTH - 2)
        b.text:SetText(e.text)
        local c = e.checked and T.accent or T.text
        b.text:SetTextColor(c[1], c[2], c[3])
        b.arrow:SetText(e.children and ">" or "")
        b:SetScript("OnClick", function()
            if e.children then
                local list = { { text = "< Back", func = function() ShowMenu(anchor, entries) end, keepOpen = true } }
                for _, child in ipairs(e.children) do list[#list + 1] = child end
                ShowMenu(anchor, list)
            else
                if not e.keepOpen then HideMenu() end
                if e.func then e.func() end
            end
        end)
        b:Show()
    end
    menu:SetSize(WIDTH, #entries * ROW + 2)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    menu:Show()
end

local function CharKey() return (UnitName("player") or "Unknown") .. " - " .. (GetRealmName() or "Unknown") end
local function CharDB()
    CysUIDB.upgrade = CysUIDB.upgrade or {}
    CysUIDB.upgrade.charProfiles = CysUIDB.upgrade.charProfiles or {}
    local key = CharKey()
    local cd = CysUIDB.upgrade.charProfiles[key] or { profiles = {}, activeProfile = "", specBindings = {} }
    CysUIDB.upgrade.charProfiles[key] = cd
    cd.profiles = cd.profiles or {}
    cd.specBindings = cd.specBindings or {}
    return cd
end
local function RefreshOverlays()
    if _G.UpdateCysBagsUpgradeOverlays then _G.UpdateCysBagsUpgradeOverlays() end
end

-- The Survival / Threat blend of the active tank profile (set with - / + beside the Weights header).
-- GetTankBlend: nil = not a tank profile, a number = the survival %, false = its own rows (not a blend).
function CysUpgrade.GetTankBlend()
    local name = CysUpgrade.activeProfileName or ""
    if not CysUpgrade.IsTankProfile(name) then return nil end
    local prof = CharDB().profiles[name]
    if not prof then return nil end
    if not prof.blend then
        -- a tank profile made from the Leveling buttons got the blend's rows but no mark: if its rows are
        -- still exactly the default mix, mark it now (rows you edited yourself stay your own)
        local def = CysUpgrade.TankRows(select(2, UnitClass("player")), CysUpgrade.TANK_DEFAULT)
        local rows = prof.statRows or {}
        local same = #rows == #def
        if same then
            local have = {}
            for _, r in ipairs(rows) do have[r.key or ""] = tonumber(r.weight) end
            for _, r in ipairs(def) do if have[r.key] ~= r.weight then same = false break end end
        end
        if same then prof.blend = CysUpgrade.TANK_DEFAULT end
    end
    return prof.blend or false
end
function CysUpgrade.SetTankBlend(pct)
    local name = CysUpgrade.activeProfileName or ""
    if not CysUpgrade.IsTankProfile(name) then return false end
    local prof = CharDB().profiles[name]
    if not prof then return false end
    pct = math.max(0, math.min(100, math.floor((tonumber(pct) or CysUpgrade.TANK_DEFAULT) + 0.5)))
    prof.statRows = prof.statRows or {}
    wipe(prof.statRows)
    for i, r in ipairs(CysUpgrade.TankRows(select(2, UnitClass("player")), pct)) do prof.statRows[i] = r end
    prof.blend = pct
    CysUpgrade.statRows = prof.statRows
    UpdateWeightsFromRows()
    RefreshOverlays()
    if CysUpgrade.OnProfileAutoSwitched then pcall(CysUpgrade.OnProfileAutoSwitched) end
    return true
end

local function BuildUpgradeSettingsPage(page)
    local W = CysUI.W
    local T = W.T
    local width = 484 -- the page scrollbar sits at the right edge, so stay clear of it

    -- themed text box
    local function Input(parent, w, h)
        local eb = CreateFrame("EditBox", nil, parent)
        eb:SetSize(w, h)
        eb:SetAutoFocus(false)
        eb:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "")
        eb:SetTextColor(T.text[1], T.text[2], T.text[3])
        eb:SetTextInsets(6, 6, 0, 0)
        W.Texture(eb, "BACKGROUND", T.field):SetAllPoints()
        eb.edges = W.Border(eb, 1, T.line, "BORDER")
        eb:SetScript("OnEditFocusGained", function(s) W.SetBorder(s.edges, T.glow) end)
        eb:SetScript("OnEditFocusLost", function(s) W.SetBorder(s.edges, T.line) end)
        eb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
        eb:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
        return eb
    end

    W.Header(page, "Stat weights", width):SetPoint("TOPLEFT", 0, -4)
    local intro = W.Text(page, 11, T.desc)
    intro:SetPoint("TOPLEFT", 4, -32)
    intro:SetWidth(width - 90)
    intro:SetJustifyV("TOP")
    intro:SetSpacing(3)
    intro:SetText("Each stat times its weight, added up. Better bag items get an upgrade arrow; tooltips list what you gain and lose.")

    -- Forever Leveling BiS: score with its level-bracket weights (shown only when that addon is installed)
    if CysUpgrade.FLBAvailable() then
        local flbStatus = W.Text(page, 10, T.desc)
        flbStatus:SetPoint("TOPLEFT", 28, -96)
        flbStatus:SetWidth(width - 40)
        flbStatus:SetJustifyH("LEFT")
        local function RefreshFLBStatus()
            local _, meta = CysUpgrade.FLBWeights()
            if meta then
                flbStatus:SetText(string.format("Using |cFFFFD200%s|r; switches by level. Profiles below paused.", meta.label))
            else
                flbStatus:SetText("Off: scoring with your own profiles below.")
            end
        end
        local flbBox = W.Checkbox(page, "Use Forever Leveling BiS stat weights",
            function() return CysUpgrade.UsingFLB() end,
            function(on)
                CysUpgrade.SetUsingFLB(on)
                UpdateWeightsFromRows()
                RefreshFLBStatus()
                RefreshOverlays()
            end)
        flbBox:SetPoint("TOPLEFT", 4, -72)
        flbBox:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("Forever Leveling BiS weights", T.accent[1], T.accent[2], T.accent[3])
            GameTooltip:AddLine("Scores gear with the weights Forever Leveling BiS uses for your spec and level, read live from that addon. They change by themselves as you level, and follow the spec and weight profile you pick there.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        flbBox:HookScript("OnLeave", function() GameTooltip:Hide() end)
        page.cysRefreshFLB = RefreshFLBStatus
        RefreshFLBStatus()
    end
    local top = CreateFrame("Frame", nil, page) -- in the title's line
    top:SetSize(194, 22)
    top:SetPoint("TOPLEFT", width - 194, -6)
    local guideBtn = W.Button(top, 76, 22, "Guide")
    guideBtn:SetPoint("RIGHT")
    guideBtn:SetScript("OnClick", function()
        local popup = CreateUserGuidePopup(page)
        if popup:IsShown() then popup:Hide() else popup:Show() end
    end)
    local bestBtn = W.Button(top, 110, 22, "Best Dungeons")
    bestBtn:SetPoint("LEFT")
    bestBtn:SetScript("OnClick", function() if CysUI.BestDungeons then CysUI.BestDungeons.Toggle() end end)

    -- profile row
    local nameLabel = W.Text(page, 12, T.text)
    nameLabel:SetPoint("TOPLEFT", 4, -118)
    nameLabel:SetText("Profile")
    local nameBox = Input(page, 150, 22)
    nameBox:SetPoint("TOPLEFT", 60, -114)
    nameBox:SetText(CysUpgrade.activeProfileName or "")
    local switchBtn = W.Button(page, 100, 22, "Switch profile")
    switchBtn:SetPoint("TOPLEFT", 220, -114)
    local delProfileBtn = W.Button(page, 100, 22, "Delete profile")
    delProfileBtn:SetPoint("TOPLEFT", 328, -114)
    delProfileBtn.label:SetTextColor(T.danger[1], T.danger[2], T.danger[3])

    -- which talent spec uses this profile
    local function Binding(spec)
        local n = strtrim(nameBox:GetText() or "")
        return n ~= "" and CharDB().specBindings[spec] == n
    end
    local function SetBinding(spec, on)
        local n = strtrim(nameBox:GetText() or "")
        if n == "" then print("|cFFFF0000[CysUpgrade]|r Give the profile a name first.") return end
        local cd = CharDB()
        if on then cd.specBindings[spec] = n elseif cd.specBindings[spec] == n then cd.specBindings[spec] = nil end
    end
    local bind1 = W.Checkbox(page, "Use for talent spec 1", function() return Binding(1) end, function(on) SetBinding(1, on) end)
    bind1:SetPoint("TOPLEFT", 4, -148)
    local bind2 = W.Checkbox(page, "Use for talent spec 2", function() return Binding(2) end, function(on) SetBinding(2, on) end)
    bind2:SetPoint("TOPLEFT", 210, -148)
    nameBox:SetScript("OnTextChanged", function() bind1:Refresh(); bind2:Refresh() end)

    -- leveling sets: ready-made profiles per level range, switched by your level
    local _, myClass = UnitClass("player")
    local mySets = {}
    for _, key in ipairs(LEVEL_SET_ORDER) do
        if LEVEL_SETS[key] and LEVEL_SETS[key].class == myClass then mySets[#mySets + 1] = key end
    end
    local setBtns, byLevel = {}, nil
    if #mySets > 0 then
        local lbl = W.Text(page, 11, T.accent)
        lbl:SetPoint("TOPLEFT", 4, -182)
        lbl:SetText("Leveling:")
        -- fit every set's button in the page width next to the label
        local x0, gap, room = 66, 4, 470 - 66
        local bw = math.min(100, math.floor((room - gap * (#mySets - 1)) / #mySets))
        local x = x0
        for _, key in ipairs(mySets) do
            local b = W.Button(page, bw, 22, LEVEL_SETS[key].label or key)
            b:SetPoint("TOPLEFT", x, -178)
            b.setKey = key
            b:HookScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine((LEVEL_SETS[key].label or key) .. " leveling profiles", 1, 0.82, 0)
                GameTooltip:AddLine("Adds this set's profiles (keeps any you edited) and switches by your level.", 1, 1, 1, true)
                GameTooltip:Show()
            end)
            b:HookScript("OnLeave", function() GameTooltip:Hide() end)
            setBtns[#setBtns + 1] = b
            x = x + bw + gap
        end
        byLevel = W.Checkbox(page, "Switch profile by level", function() return CharDB().levelSet ~= nil end,
            function(on)
                local cd = CharDB()
                cd.levelSet = on and (cd.lastLevelSet or mySets[1]) or nil
                if on and CheckAutoProfileSwitch then CheckAutoProfileSwitch("LEVEL_SET") end
                if CysUpgrade.OnProfileAutoSwitched then CysUpgrade.OnProfileAutoSwitched() end
            end)
        byLevel:SetPoint("TOPLEFT", 4, -208)
        local anyTree = false
        for _, key in ipairs(mySets) do if LEVEL_SETS[key].tree then anyTree = true end end
        if anyTree then
            local byTalents = W.Checkbox(page, "Follow my talents", function() return CharDB().levelSetByTalents and true or false end,
                function(on)
                    CharDB().levelSetByTalents = on or nil
                    if on and CheckAutoProfileSwitch then CheckAutoProfileSwitch("LEVEL_SET") end
                    if CysUpgrade.OnProfileAutoSwitched then CysUpgrade.OnProfileAutoSwitched() end
                end)
            byTalents:SetPoint("TOPLEFT", 214, -208)
            byTalents:HookScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine("Follow my talents", 1, 0.82, 0)
                GameTooltip:AddLine("Uses the leveling set for the talent tree with the most points. Add each spec's set once with its button first.", 1, 1, 1, true)
                GameTooltip:Show()
            end)
            byTalents:HookScript("OnLeave", function() GameTooltip:Hide() end)
        end
        local betaNote = W.Text(page, 10, T.dim or T.text)
        betaNote:SetPoint("TOPLEFT", 6, -236)
        betaNote:SetText("From Forever beta advice; expect changes.")
    end
    local SHIFT = (#setBtns > 0) and 78 or 0

    W.Header(page, "Weights", width):SetPoint("TOPLEFT", 0, -184 - SHIFT)
    local colStat = W.Text(page, 11, T.accent)
    colStat:SetPoint("TOPLEFT", 4, -212 - SHIFT)
    colStat:SetText("Stat")
    local colWeight = W.Text(page, 11, T.accent)
    colWeight:SetPoint("TOPLEFT", 214, -212 - SHIFT)
    colWeight:SetText("Weight")

    -- tank profiles: the Survival / Threat mix, shown only while a blended tank profile is active
    local blendText = W.Text(page, 11, T.text)
    blendText:SetPoint("TOPRIGHT", page, "TOPLEFT", width - 56, -212 - SHIFT)
    blendText:SetJustifyH("RIGHT")
    local blendMinus = W.Button(page, 22, 18, "-")
    blendMinus:SetPoint("LEFT", blendText, "RIGHT", 8, 0)
    local blendPlus = W.Button(page, 22, 18, "+")
    blendPlus:SetPoint("LEFT", blendMinus, "RIGHT", 4, 0)
    local function RefreshBlend()
        local b = CysUpgrade.GetTankBlend()
        local on = type(b) == "number"
        blendText:SetShown(on); blendMinus:SetShown(on); blendPlus:SetShown(on)
        if on then
            blendText:SetText(string.format("|cFFFFD200Survival|r %d%%  |cFFFFD200Threat|r %d%%", b, 100 - b))
        end
    end
    page.cysRefreshBlend = RefreshBlend
    local function Nudge(d)
        local b = CysUpgrade.GetTankBlend()
        if type(b) ~= "number" then return end
        CysUpgrade.SetTankBlend(b + d)  -- calls OnProfileAutoSwitched, which redraws the weight rows
        RefreshBlend()
    end
    blendMinus:SetScript("OnClick", function() Nudge(-10) end)
    blendPlus:SetScript("OnClick", function() Nudge(10) end)
    for _, btn in ipairs({ blendMinus, blendPlus }) do
        btn:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("Survival / Threat", T.accent[1], T.accent[2], T.accent[3])
            GameTooltip:AddLine("+ leans on Stamina, Defense, Armor, Dodge and Parry; - on Strength, Hit, Crit and weapon damage. Rewrites this tank profile's weights.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        btn:HookScript("OnLeave", function() GameTooltip:Hide() end)
    end

    local ROW_H, ROWS_TOP = 28, 230 + SHIFT
    local rowsHolder = CreateFrame("Frame", nil, page)
    rowsHolder:SetPoint("TOPLEFT", 0, -ROWS_TOP)
    rowsHolder:SetSize(width, 10)
    local bar = CreateFrame("Frame", nil, page)
    bar:SetPoint("TOPLEFT", rowsHolder, "BOTTOMLEFT", 0, -12)
    bar:SetSize(width, 24)

    local rowFrames = {}
    local function StatName(key)
        if key and key ~= "" then
            for _, info in ipairs(STAT_REGISTRY) do
                if info.key == key then return info.name end
            end
            return key
        end
        return "Select a stat"
    end
    local function StatEntries(onPick)
        local list = {}
        for _, cat in ipairs(STAT_CATEGORIES) do
            local kids = {}
            for _, s in ipairs(cat.stats) do
                kids[#kids + 1] = { text = s.text, func = function() onPick(s) end }
            end
            list[#list + 1] = { text = string.sub(cat.category, 1, 1) .. string.lower(string.sub(cat.category, 2)), children = kids }
        end
        return list
    end

    local RefreshRows
    local function MakeRow()
        local row = CreateFrame("Frame", nil, rowsHolder)
        row:SetSize(width, ROW_H)
        local function Data() return CysUpgrade.statRows[row.index] end
        row.pick = W.Button(row, 200, 22, "Select a stat")
        row.pick:SetPoint("TOPLEFT", 4, -3)
        row.pick:SetScript("OnClick", function(self)
            ShowMenu(self, StatEntries(function(stat)
                local d = Data()
                if not d then return end
                d.key = stat.key
                row.pick:SetLabel(stat.text)
                UpdateWeightsFromRows()
                RefreshOverlays()
            end))
        end)
        row.input = Input(row, 72, 22)
        row.input:SetPoint("TOPLEFT", 214, -3)
        row.input:SetScript("OnTextChanged", function(self, user)
            local d = Data()
            if user and d then
                d.weight = tonumber(self:GetText()) or 0
                UpdateWeightsFromRows()
                RefreshOverlays()
            end
        end)
        row.up = W.Button(row, 24, 22, "^")
        row.up:SetPoint("TOPLEFT", 296, -3)
        row.up:SetScript("OnClick", function()
            local rows, i = CysUpgrade.statRows, row.index
            if i > 1 then rows[i], rows[i - 1] = rows[i - 1], rows[i]; UpdateWeightsFromRows(); RefreshRows() end
        end)
        row.down = W.Button(row, 24, 22, "v")
        row.down:SetPoint("TOPLEFT", 324, -3)
        row.down:SetScript("OnClick", function()
            local rows, i = CysUpgrade.statRows, row.index
            if i < #rows then rows[i], rows[i + 1] = rows[i + 1], rows[i]; UpdateWeightsFromRows(); RefreshRows() end
        end)
        row.del = W.Button(row, 24, 22, "x")
        row.del.label:SetTextColor(T.danger[1], T.danger[2], T.danger[3])
        row.del:SetPoint("TOPLEFT", 356, -3)
        row.del:SetScript("OnClick", function()
            table.remove(CysUpgrade.statRows, row.index)
            if #CysUpgrade.statRows == 0 then table.insert(CysUpgrade.statRows, { key = "", weight = 0 }) end
            UpdateWeightsFromRows()
            RefreshRows()
            RefreshOverlays()
        end)
        return row
    end

    RefreshRows = function()
        local rows = CysUpgrade.statRows
        for i, data in ipairs(rows) do
            local row = rowFrames[i]
            if not row then row = MakeRow(); rowFrames[i] = row end
            row.index = i
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", rowsHolder, "TOPLEFT", 0, -(i - 1) * ROW_H)
            row.pick:SetLabel(StatName(data.key))
            row.input:SetText(tostring(data.weight or 0))
            row.up:SetActive(i > 1)
            row.down:SetActive(i < #rows)
            row:Show()
        end
        for i = #rows + 1, #rowFrames do rowFrames[i]:Hide() end
        rowsHolder:SetHeight(math.max(#rows * ROW_H, 1))
        page.contentHeight = ROWS_TOP + #rows * ROW_H + 12 + 24 + 24
        local content = page:GetParent()
        if content and content.SetHeight then content:SetHeight(math.max(440, page.contentHeight)) end
        if page.cysRefreshBlend then page.cysRefreshBlend() end
    end

    local function LoadProfile(name, data)
        CysUpgrade.activeProfileName = name
        CharDB().activeProfile = name
        CysUpgrade.statRows = data.statRows or { { key = "", weight = 0 } }
        nameBox:SetText(name)
        UpdateWeightsFromRows()
        RefreshRows()
        RefreshOverlays()
    end

    -- the page follows a profile switched by level
    CysUpgrade.OnProfileAutoSwitched = function()
        if not page:IsVisible() then return end
        if page.cysRefreshFLB then page.cysRefreshFLB() end
        nameBox:SetText(CysUpgrade.activeProfileName or "")
        RefreshRows()
        RefreshOverlays()
    end
    for _, setBtn in ipairs(setBtns) do
        setBtn:SetScript("OnClick", function(self)
            local key = self.setKey
            local set = LEVEL_SETS[key]
            local cd = CharDB()
            local made, kept = 0, 0
            for _, stage in ipairs(set) do
                if cd.profiles[stage.name] then
                    kept = kept + 1 -- your own edits stay
                else
                    local rows = {}
                    for i, r in ipairs(stage.rows) do rows[i] = { key = r.key, weight = r.weight } end
                    cd.profiles[stage.name] = { statRows = rows }
                    if CysUpgrade.IsTankProfile(stage.name) then cd.profiles[stage.name].blend = CysUpgrade.TANK_DEFAULT end
                    made = made + 1
                end
            end
            cd.levelSet, cd.lastLevelSet = key, key
            if byLevel then byLevel:Refresh() end
            local now = LevelSetProfileName(key)
            if now and cd.profiles[now] then LoadProfile(now, cd.profiles[now]) end
            print(string.format("|cFF00BFFF[CysUpgrade]|r %s: %d profile(s) added%s. Switching by level is on; now using %s. These weights come from Forever beta advice and will change; tune them as you go.",
                set.label or key, made, kept > 0 and string.format(", %d kept as you had them", kept) or "", now or "?"))
        end)
    end

    switchBtn:SetScript("OnClick", function(self)
        local names = {}
        for n in pairs(CharDB().profiles) do names[#names + 1] = n end
        table.sort(names)
        if #names == 0 then print("|cFF00BFFF[CysUpgrade]|r No saved profiles yet.") return end
        local entries = {}
        for _, n in ipairs(names) do
            entries[#entries + 1] = { text = n, checked = (n == CysUpgrade.activeProfileName),
                func = function() LoadProfile(n, CharDB().profiles[n]) end }
        end
        ShowMenu(self, entries)
    end)

    delProfileBtn:SetScript("OnClick", function()
        local cd = CharDB()
        local cur = CysUpgrade.activeProfileName
        if cd.profiles[cur] then cd.profiles[cur] = nil end
        for n, b in pairs(cd.specBindings) do if b == cur then cd.specBindings[n] = nil end end
        CysUpgrade.activeProfileName = ""
        cd.activeProfile = ""
        local fallbackName, fallbackData = next(cd.profiles)
        if fallbackName then
            LoadProfile(fallbackName, fallbackData)
        else
            CysUpgrade.statRows = { { key = "", weight = 0 } }
            nameBox:SetText("")
            UpdateWeightsFromRows()
            RefreshRows()
            RefreshOverlays()
        end
    end)

    local addBtn = W.Button(bar, 96, 24, "+ Add stat")
    addBtn:SetPoint("TOPLEFT", 4, 0)
    addBtn:SetScript("OnClick", function()
        table.insert(CysUpgrade.statRows, { key = "", weight = 0 })
        RefreshRows()
    end)
    local newProfBtn = W.Button(bar, 104, 24, "+ New profile")
    newProfBtn:SetPoint("TOPLEFT", 104, 0)
    newProfBtn:SetScript("OnClick", function()
        CysUpgrade.statRows = { { key = "", weight = 0 } }
        CysUpgrade.activeProfileName = ""
        nameBox:SetText("")
        RefreshRows()
    end)
    local ieBtn = W.Button(bar, 112, 24, "Import / Export")
    ieBtn:SetPoint("TOPLEFT", 216, 0)
    ieBtn:SetScript("OnClick", function()
        local popup = CreateImportExportPopup(page, function() RefreshRows(); RefreshOverlays() end)
        if popup:IsShown() then popup:Hide() else popup:Show() end
    end)
    local saveBtn = W.Button(bar, 150, 24, "Save and apply", true)
    saveBtn:SetPoint("TOPLEFT", 340, 0)
    saveBtn:SetScript("OnClick", function()
        local profileName = strtrim(nameBox:GetText() or "")
        if profileName == "" then print("|cFFFF0000[CysUpgrade]|r Please enter a profile name!") return end
        -- a saved profile owns its own copy of the rows, so renaming never changes another profile
        local copy = {}
        for i, r in ipairs(CysUpgrade.statRows) do copy[i] = { key = r.key, weight = tonumber(r.weight) or 0 } end
        local cd = CharDB()
        cd.activeProfile = profileName
        cd.profiles[profileName] = { statRows = copy }
        CysUpgrade.activeProfileName = profileName
        CysUpgrade.statRows = copy
        UpdateWeightsFromRows()
        RefreshRows()
        bind1:Refresh(); bind2:Refresh()
        RefreshOverlays()
        print(string.format("|cFF00BFFF[CysUpgrade]|r Profile '%s' saved and applied.", profileName))
    end)

    RefreshRows()
    page.onShow = function()
        if page.cysRefreshFLB then page.cysRefreshFLB() end
        nameBox:SetText(CysUpgrade.activeProfileName or "")
        RefreshRows()
    end
end
if CysUI.RegisterPage then CysUI:RegisterPage("Upgrade", BuildUpgradeSettingsPage) end
_G["SLASH_CYSUP1"] = "/cysup"
_G["SLASH_CYSUP2"] = "/cysupgrade"
_G["SlashCmdList"]["CYSUP"] = function()
if CysUI and CysUI.OpenConfig then CysUI:OpenConfig("Upgrade") end
end
-- Cys's UI runs this file after its settings load, so load the saved profiles right away
CysUpgrade:GetScript("OnEvent")(CysUpgrade, "ADDON_LOADED", ADDON_NAME)
end,
})
