--------------------------------------------------------------------------------
-- Cys's UI - Consumable Bar: the item list
--
-- One entry per button on the bar. Edit freely: items are matched by their exact English name, best first.
-- The bar uses the first one you carry and can use (level, class), unless you right-click the button and
-- pick one yourself.
--
-- Category fields:
--   key      unique id (saved pins use it)          label  shown in the tooltip and settings
--   row      "buff" (top row) or "combat" (second row: potions, healthstones, bombs; no missing-buff border)
--   mode     "best" (default): one buff from the whole list at a time (one flask, one food, one elixir per type)
--            "each": every item has its own buff; the button offers the first one you carry that isn't up
--   weapon   16 = main hand, 17 = off hand: "/use item" then "/use 16|17"; active = the weapon has a temporary
--            enchant (stones, oils, poisons, Shaman / Rockbiter imbues)
--   auras    extra buff names that count as "this category is up" (e.g. Well Fed)
--   mana     true = only for characters with mana          classes = { WARRIOR = true }: only these classes
--   icon     texture shown while you carry nothing for it (only with "Show greyed")
--
-- Item fields (a plain string = just the name):
--   [1]      item name        aura   the buff it gives, when it isn't named like the item (optional: the bar also
--                                   learns it from the item's own spell the first time you carry it)
--   for      "phys" / "caster": Warriors, Rogues and Hunters skip caster items, Mages, Priests and Warlocks skip
--            physical ones (unless you pin one); other classes use the list order
--   weapon   "sharp" (swords, axes, daggers, polearms) / "blunt" (maces, staves, fist weapons); empty = any
--------------------------------------------------------------------------------
local CUI = CysUI

local WEAPON = {
    -- physical
    { "Elemental Sharpening Stone", ["for"] = "phys" },
    { "Dense Sharpening Stone", ["for"] = "phys", weapon = "sharp" },
    { "Dense Weightstone", ["for"] = "phys", weapon = "blunt" },
    { "Solid Sharpening Stone", ["for"] = "phys", weapon = "sharp" },
    { "Solid Weightstone", ["for"] = "phys", weapon = "blunt" },
    { "Heavy Sharpening Stone", ["for"] = "phys", weapon = "sharp" },
    { "Heavy Weightstone", ["for"] = "phys", weapon = "blunt" },
    { "Coarse Sharpening Stone", ["for"] = "phys", weapon = "sharp" },
    { "Coarse Weightstone", ["for"] = "phys", weapon = "blunt" },
    { "Rough Sharpening Stone", ["for"] = "phys", weapon = "sharp" },
    { "Rough Weightstone", ["for"] = "phys", weapon = "blunt" },
    -- Rogue poisons (other classes can't use them, so they're skipped there)
    { "Instant Poison VI", ["for"] = "phys" }, { "Instant Poison V", ["for"] = "phys" },
    { "Instant Poison IV", ["for"] = "phys" }, { "Instant Poison III", ["for"] = "phys" },
    { "Instant Poison II", ["for"] = "phys" }, { "Instant Poison", ["for"] = "phys" },
    { "Deadly Poison V", ["for"] = "phys" }, { "Deadly Poison IV", ["for"] = "phys" },
    { "Deadly Poison III", ["for"] = "phys" }, { "Deadly Poison II", ["for"] = "phys" },
    { "Deadly Poison", ["for"] = "phys" },
    { "Crippling Poison II", ["for"] = "phys" }, { "Crippling Poison", ["for"] = "phys" },
    -- casters and healers
    { "Brilliant Wizard Oil", ["for"] = "caster" },
    { "Brilliant Mana Oil", ["for"] = "caster" },
    { "Wizard Oil", ["for"] = "caster" },
    { "Lesser Mana Oil", ["for"] = "caster" },
    { "Lesser Wizard Oil", ["for"] = "caster" },
    { "Minor Mana Oil", ["for"] = "caster" },
    { "Minor Wizard Oil", ["for"] = "caster" },
    -- procs
    { "Shadow Oil", ["for"] = "phys" },
    { "Frost Oil", ["for"] = "phys" },
}

CUI.ConsumeBarData = {
    ---------------------------------------------------------------- buff row
    { key = "food", label = "Food", row = "buff", auras = { "Well Fed", "Mana Regeneration" },
      icon = "Interface\\Icons\\INV_Misc_Food_64",
      items = {
          { "Smoked Desert Dumplings", ["for"] = "phys" },
          { "Grilled Squid", ["for"] = "phys" },
          "Dirge's Kickin' Chimaerok Chops",
          { "Runn Tum Tuber Surprise", ["for"] = "caster" },
          { "Nightfin Soup", ["for"] = "caster" },
          "Monster Omelet",
          { "Blessed Sunfruit", ["for"] = "phys" },
          { "Blessed Sunfruit Juice", ["for"] = "caster" },
          "Tender Wolf Steak",
          { "Sagefish Delight", ["for"] = "caster" },
          "Hot Wolf Ribs",
          "Herb Baked Egg",
      } },
    { key = "weaponMH", label = "Main-hand weapon", row = "buff", weapon = 16,
      icon = "Interface\\Icons\\INV_Stone_SharpeningStone_05", items = WEAPON },
    { key = "weaponOH", label = "Off-hand weapon", row = "buff", weapon = 17,
      icon = "Interface\\Icons\\INV_Stone_SharpeningStone_05", items = WEAPON },
    { key = "flask", label = "Flask", row = "buff", icon = "Interface\\Icons\\INV_Potion_62",
      items = {
          "Flask of the Titans",
          { "Flask of Supreme Power", ["for"] = "caster" },
          { "Flask of Distilled Wisdom", ["for"] = "caster" },
          "Flask of Chromatic Resistance",
      } },
    { key = "str", label = "Elixir: Strength", row = "buff", icon = "Interface\\Icons\\INV_Potion_61",
      items = {
          { "Juju Power", ["for"] = "phys" },
          { "Elixir of Giants", ["for"] = "phys", aura = "Elixir of the Giants" },
          { "Elixir of Ogre's Strength", ["for"] = "phys" },
          { "Elixir of Lion's Strength", ["for"] = "phys" },
      } },
    { key = "agi", label = "Elixir: Agility", row = "buff", icon = "Interface\\Icons\\INV_Potion_32",
      items = {
          { "Elixir of the Mongoose", ["for"] = "phys" },
          { "Elixir of Greater Agility", ["for"] = "phys", aura = "Greater Agility" },
          { "Elixir of Agility", ["for"] = "phys" },
          { "Elixir of Lesser Agility", ["for"] = "phys" },
          { "Elixir of Minor Agility", ["for"] = "phys" },
      } },
    { key = "ap", label = "Elixir: Attack Power", row = "buff", icon = "Interface\\Icons\\INV_Potion_92",
      items = {
          { "Juju Might", ["for"] = "phys" },
          { "Winterfall Firewater", ["for"] = "phys" },
      } },
    { key = "health", label = "Elixir: Health", row = "buff", icon = "Interface\\Icons\\INV_Potion_44",
      items = {
          { "Elixir of Fortitude", aura = "Health II" },
          "Elixir of Minor Fortitude",
      } },
    { key = "armor", label = "Elixir: Armor", row = "buff", icon = "Interface\\Icons\\INV_Potion_66",
      items = {
          { "Elixir of Superior Defense", aura = "Greater Armor" },
          "Elixir of Greater Defense",
          "Elixir of Defense",
          "Elixir of Minor Defense",
      } },
    -- From the consumables guide: add the item names for these two (exact English names) and they show up
    { key = "dmgtaken", label = "Elixir: Enemy damage taken", row = "buff", icon = "Interface\\Icons\\INV_Potion_25",
      items = {} },
    { key = "physdmg", label = "Elixir: Physical damage", row = "buff", icon = "Interface\\Icons\\INV_Potion_25",
      items = {} },
    { key = "regen", label = "Elixir: Health regen", row = "buff", icon = "Interface\\Icons\\INV_Potion_80",
      items = {
          { "Major Troll's Blood Potion", aura = "Regeneration" },
          "Mighty Troll's Blood Potion",
          "Strong Troll's Blood Potion",
          "Weak Troll's Blood Potion",
      } },
    { key = "spell", label = "Elixir: Spell power", row = "buff", mana = true, icon = "Interface\\Icons\\INV_Potion_25",
      items = {
          { "Greater Arcane Elixir", ["for"] = "caster" },
          { "Arcane Elixir", ["for"] = "caster" },
      } },
    { key = "school", label = "Elixir: School power", row = "buff", mana = true, icon = "Interface\\Icons\\INV_Potion_46",
      items = {
          { "Elixir of Greater Firepower", ["for"] = "caster" },
          { "Elixir of Shadow Power", ["for"] = "caster" },
          { "Elixir of Frost Power", ["for"] = "caster" },
          { "Elixir of Firepower", ["for"] = "caster" },
      } },
    { key = "int", label = "Elixir: Intellect", row = "buff", mana = true, icon = "Interface\\Icons\\INV_Potion_10",
      items = {
          { "Elixir of the Sages", ["for"] = "caster" },
          { "Elixir of Greater Intellect", ["for"] = "caster" },
          { "Elixir of Wisdom", ["for"] = "caster" },
      } },
    { key = "manaregen", label = "Elixir: Mana regen", row = "buff", mana = true, icon = "Interface\\Icons\\INV_Potion_45",
      items = {
          { "Mageblood Potion", ["for"] = "caster" },
      } },
    { key = "stamdrink", label = "Stamina drink", row = "buff", icon = "Interface\\Icons\\INV_Drink_04",
      items = {
          "Rumsey Rum Black Label",
          "Gordok Green Grog",
          "Rumsey Rum Dark",
          "Rumsey Rum",
      } },
    -- each item its own buff. Fire amplifiers from the guide: add their names here
    { key = "special", label = "Special", row = "buff", mode = "each", icon = "Interface\\Icons\\INV_Drink_17",
      items = {
          "Dragonbreath Chili",
          { "Juju Flurry", ["for"] = "phys" },
      } },
    { key = "blasted", label = "Blasted Lands", row = "buff", mode = "each", icon = "Interface\\Icons\\INV_Misc_Dust_02",
      items = {
          { "R.O.I.D.S.", ["for"] = "phys", aura = "Rage of Ages" },
          { "Ground Scorpok Assay", ["for"] = "phys", aura = "Strike of the Scorpok" },
          { "Lung Juice Cocktail", aura = "Spirit of Boar" },
          { "Cerebral Cortex Compound", ["for"] = "caster", aura = "Infallible Mind" },
          { "Gizzard Gum", ["for"] = "caster", aura = "Spiritual Domination" },
      } },

    ---------------------------------------------------------------- combat row
    { key = "hpot", label = "Healing potion", row = "combat", icon = "Interface\\Icons\\INV_Potion_54",
      items = {
          "Major Healing Potion", "Superior Healing Potion", "Greater Healing Potion",
          "Healing Potion", "Lesser Healing Potion", "Minor Healing Potion",
      } },
    { key = "mpot", label = "Mana potion", row = "combat", mana = true, icon = "Interface\\Icons\\INV_Potion_76",
      items = {
          "Major Mana Potion", "Superior Mana Potion", "Greater Mana Potion",
          "Mana Potion", "Lesser Mana Potion", "Minor Mana Potion",
      } },
    { key = "rune", label = "Rune", row = "combat", mana = true, icon = "Interface\\Icons\\INV_Misc_Rune_04",
      items = { "Demonic Rune", "Dark Rune" } },
    { key = "rage", label = "Rage potion", row = "combat", classes = { WARRIOR = true, DRUID = true },
      icon = "Interface\\Icons\\INV_Potion_41",
      items = { "Mighty Rage Potion", "Great Rage Potion", "Rage Potion" } },
    { key = "stone", label = "Healthstone / Tea / Whipper Root", row = "combat", icon = "Interface\\Icons\\INV_Stone_04",
      items = {
          "Major Healthstone", "Greater Healthstone", "Healthstone", "Lesser Healthstone", "Minor Healthstone",
          "Nordanaar Herbal Tea", "Whipper Root Tuber", "Night Dragon's Breath",
      } },
    { key = "utility", label = "Utility potion", row = "combat", icon = "Interface\\Icons\\INV_Potion_04",
      items = {
          "Free Action Potion", "Limited Invulnerability Potion", "Greater Stoneshield Potion",
          "Swiftness Potion", "Restorative Potion",
      } },
    { key = "boom", label = "Explosives", row = "combat", icon = "Interface\\Icons\\INV_Misc_Bomb_08",
      items = {
          "Goblin Sapper Charge", "Dense Dynamite", "Thorium Grenade", "Iron Grenade",
          "EZ-Thro Dynamite II", "Solid Dynamite", "Big Iron Bomb", "Heavy Dynamite",
          "Big Bronze Bomb", "Coarse Dynamite", "Big Copper Bomb", "Rough Dynamite",
      } },
}
