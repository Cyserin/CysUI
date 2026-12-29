--------------------------------------------------------------------------------
-- Cys's UI - Macro Templates
--
-- Ready-made macros beside the game's macro window. The Templates button at the bottom of that window opens the
-- list: pick one, pick your spell (and the key to hold), read the text, make it.
--
-- Three lists: any class, pet, and your own class. TEMPLATES below:
--   name, text    what the list says                 icon   for macros that show no spell of their own
--   a / b         a spell to pick: "any", "help" (friends), "harm" (enemies), "pet", "summon"; aLabel / bLabel = its name
--   key = true    when the second part happens can be picked (WHEN below); keyLabel = what the list calls it;
--                 plain = true: only the choices that don't look at your target       short  the macro's name (else the spell's), 16 letters at most
--   needs         spells it uses; the ones you don't know yet are named in the list
--   body          the text. {a} {b} = the picked spells, {when} = the picked condition, {not} = its opposite
--
-- Blizzard's window is only used as an anchor and to read which macro is open: calling its functions or writing its
-- fields from an addon can break the game's own panels until a /reload (taint). A new macro shows up in it by itself.
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "macrotemplates", name = "Macro Templates",
    desc = "Ready-made macros beside the macro window: cast at your mouse, two spells on one button, pet and class macros. Pick one, pick your spell, and it is made for you.",
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T
local max, min = math.max, math.min

CysUIDB.macroTemplates = CysUIDB.macroTemplates or {}
local db = CysUIDB.macroTemplates
db.where = db.where or "char" -- char | general

local _, CLASS = UnitClass("player")
local className = UnitClass("player")
local CONST = Constants and Constants.MacroConsts
local ACCOUNT = CONST and CONST.MAX_ACCOUNT_MACROS or MAX_ACCOUNT_MACROS or 120
local PERCHAR = CONST and CONST.MAX_CHARACTER_MACROS or MAX_CHARACTER_MACROS or 18
local QUESTION = 134400
local MAX_NAME, MAX_BODY = 16, 255

--------------------------------------------------------------------------------
-- The templates
--------------------------------------------------------------------------------
local ANY = {
    { name = "Heal or buff at your mouse", text = "The friend under your mouse, else your target, else you.", a = "help",
      body = "#showtooltip {a}\n/cast [@mouseover,help,nodead][help,nodead][@player] {a}" },
    { name = "Attack spell at your mouse", text = "The enemy under your mouse, else your target.", a = "harm",
      body = "#showtooltip {a}\n/cast [@mouseover,harm,nodead][] {a}" },
    { name = "Always on yourself", text = "Casts on you, your target stays.", a = "help",
      body = "#showtooltip {a}\n/cast [@player] {a}" },
    { name = "Two spells on one button", text = "You pick when the second one is cast.", a = "any", b = "any", key = true,
      body = "#showtooltip\n/cast [{when}] {b}; {a}" },
    { name = "Help friends, hit enemies", text = "One spell for a friendly target, the other for an enemy.", a = "help", b = "harm",
      aLabel = "On a friend", bLabel = "On an enemy", body = "#showtooltip\n/cast [help,nodead] {a}; [harm,nodead] {b}" },
    { name = "Cast and start attacking", text = "Your weapon starts swinging with the spell.", a = "harm",
      body = "#showtooltip {a}\n/startattack\n/cast {a}" },
    { name = "Interrupt right now", text = "Stops your own cast first.", a = "harm",
      body = "#showtooltip {a}\n/stopcasting\n/cast {a}" },
    { name = "Cast at your focus", text = "Your focus if it is an enemy, else your target.", a = "harm",
      body = "#showtooltip {a}\n/cast [@focus,harm,nodead][] {a}" },
    { name = "Set your focus", text = "Who is under your mouse, else your target. You pick when it clears.", key = true, plain = true, keyLabel = "Clear it when", short = "Focus",
      icon = "Ability_Hunter_MasterMarksman", body = "/clearfocus [{when}]\n/focus [{not},@mouseover,exists][{not}]" },
    { name = "At your mouse, no circle", text = "For spells you place on the ground.", a = "any",
      body = "#showtooltip {a}\n/cast [@cursor] {a}" },
    { name = "Trinkets with a spell", text = "Uses both trinkets if they are ready, then casts.", a = "any",
      body = "#showtooltip {a}\n/use 13\n/use 14\n/cast {a}" },
    { name = "Attack what they attack", text = "Takes the target of the friend under your mouse or your target.", short = "Assist",
      icon = "Ability_DualWield", body = "/assist [@mouseover,help,nodead][help,nodead]\n/startattack" },
}

local PET = {
    { name = "Send your pet", text = "At the enemy under your mouse, else your target.", short = "Pet Attack", icon = "Ability_GhoulFrenzy",
      body = "/petattack [@mouseover,harm,nodead][harm,nodead]" },
    { name = "Attack, or come back", text = "You pick when it comes back.", key = true, keyLabel = "Come back when", short = "Pet Go / Back",
      icon = "Ability_GhoulFrenzy", body = "/petattack [{not}]\n/petfollow [{when}]" },
    { name = "Pet, stop everything", text = "Passive and back to you.", short = "Pet Stop", icon = "Ability_Seal",
      body = "/petpassive\n/petfollow" },
    { name = "Cast and send your pet", text = "Your spell and your pet on the same target.", a = "harm",
      body = "#showtooltip {a}\n/petattack\n/cast {a}" },
    { name = "Pet ability at your mouse", text = "The enemy under your mouse, else your target.", a = "pet", aLabel = "Ability",
      body = "#showtooltip {a}\n/cast [@mouseover,harm,nodead][] {a}" },
    { name = "Pet ability on or off", text = "Switches its automatic use.", a = "pet", aLabel = "Ability",
      body = "#showtooltip {a}\n/petautocasttoggle {a}" },
}
if CLASS == "HUNTER" then
    table.insert(PET, 1, { name = "Call, heal or revive", text = "Whatever your pet needs. You pick when to force Revive Pet.", key = true, keyLabel = "Revive when", short = "Pet Care",
        needs = { "Call Pet", "Mend Pet", "Revive Pet" }, body = "#showtooltip\n/cast [@pet,dead][{when}] Revive Pet; [nopet] Call Pet; Mend Pet" })
elseif CLASS == "WARLOCK" then
    table.insert(PET, 1, { name = "One button for every demon", text = "Its own ability, for the demon you have out.", short = "Demon Spell",
        body = "#showtooltip\n/cast [pet:Voidwalker] Sacrifice; [pet:Succubus][pet:Incubus][pet:Sayaad] Seduction; [pet:Felhunter] Spell Lock; [pet:Imp] Fire Shield" })
    table.insert(PET, 2, { name = "Two demons on one button", text = "You pick when the second one is summoned.", a = "summon", b = "summon", key = true, short = "Demons",
        aLabel = "First demon", bLabel = "Second demon", body = "#showtooltip\n/cast [{when}] {b}; {a}" })
end

local WAND = { name = "Wand that keeps going", text = "Pressing it again doesn't stop your wand.", short = "Wand", needs = { "Shoot" },
    body = "#showtooltip Shoot\n/cast !Shoot" }
local MINE = ({
    WARRIOR = {
        { name = "Charge or Intercept", text = "Charge before a fight, Intercept in one. Changes stance for you: press again.", short = "Charge",
          needs = { "Charge", "Intercept" }, body = "#showtooltip\n/cast [nocombat,nostance:1] Battle Stance; [nocombat] Charge; [nostance:3] Berserker Stance; Intercept" },
        { name = "Overpower from any stance", text = "To Battle Stance first, press again to strike.", needs = { "Overpower" },
          short = "Overpower", body = "#showtooltip Overpower\n/startattack\n/cast [nostance:1] Battle Stance; Overpower" },
        { name = "Interrupt from any stance", text = "Shield Bash with a shield on, else Pummel in Berserker Stance.", short = "Interrupt", needs = { "Pummel", "Shield Bash" },
          body = "#showtooltip\n/cast [equipped:Shields,stance:1/2] Shield Bash; [nostance:3] Berserker Stance; Pummel" },
        { name = "Taunt from any stance", text = "To Defensive Stance first, press again to taunt.", short = "Taunt", needs = { "Taunt" },
          body = "#showtooltip Taunt\n/cast [nostance:2] Defensive Stance; Taunt" },
        { name = "Taunt and tell your party", text = "Says who you taunt, on every press, also when it isn't ready. Defensive Stance only.", short = "Taunt + Tell", needs = { "Taunt" },
          body = "#showtooltip Taunt\n/cast Taunt\n/p Taunting %t!" },
        { name = "Whirlwind from any stance", text = "To Berserker Stance first, press again to spin.", short = "Whirlwind", needs = { "Whirlwind" },
          body = "#showtooltip Whirlwind\n/cast [nostance:3] Berserker Stance; Whirlwind" },
    },
    PALADIN = {
        { name = "Bubble and go home", text = "Divine Shield, press again for your Hearthstone.", short = "Bubble Home", needs = { "Divine Shield" },
          body = "#showtooltip Divine Shield\n/cast Divine Shield\n/use Hearthstone" },
        { name = "Drop your bubble", text = "Takes off Divine Shield, Divine Protection and Blessing of Protection.", short = "Drop Bubble", icon = "Spell_Holy_DivineIntervention",
          body = "/cancelaura Divine Shield\n/cancelaura Divine Protection\n/cancelaura Blessing of Protection" },
        { name = "Judge and start attacking", text = "Your weapon starts swinging with it.", short = "Judgement", needs = { "Judgement" },
          body = "#showtooltip Judgement\n/startattack\n/cast Judgement" },
        { name = "Lay on Hands on yourself", text = "You pick when it goes on your target instead.", key = true, plain = true, keyLabel = "On your target when", short = "Lay on Hands", needs = { "Lay on Hands" },
          body = "#showtooltip Lay on Hands\n/cast [{when},help,nodead][@player] Lay on Hands" },
    },
    HUNTER = {
        { name = "Shot that keeps Auto Shot on", text = "Never stops your Auto Shot.", a = "harm", aLabel = "Shot",
          body = "#showtooltip {a}\n/cast !Auto Shot\n/cast {a}" },
        { name = "Mark and send your pet", text = "Hunter's Mark, and your pet goes in.", short = "Mark + Pet", needs = { "Hunter's Mark" },
          body = "#showtooltip Hunter's Mark\n/petattack\n/cast Hunter's Mark" },
        { name = "Feign Death with your pet", text = "Stops your attack and calls your pet back too.", short = "Feign Death", needs = { "Feign Death" },
          body = "#showtooltip Feign Death\n/stopattack\n/petfollow\n/cast Feign Death" },
        { name = "Two aspects", text = "Aspect of the Hawk, and you pick when it is the Cheetah.", key = true, keyLabel = "Cheetah when", short = "Aspects",
          needs = { "Aspect of the Hawk", "Aspect of the Cheetah" }, body = "#showtooltip\n/cast [{when}] Aspect of the Cheetah; Aspect of the Hawk" },
        { name = "Raptor Strike and attack", text = "Your weapon starts swinging with it.", short = "Raptor Strike", needs = { "Raptor Strike" },
          body = "#showtooltip Raptor Strike\n/startattack\n/cast Raptor Strike" },
    },
    ROGUE = {
        { name = "Stealth that stays on", text = "Pressing it again doesn't take you out of Stealth.", short = "Stealth", needs = { "Stealth" },
          body = "#showtooltip Stealth\n/cast [nostealth] Stealth" },
        { name = "Opener or attack", text = "One spell from Stealth, the other in the open.", a = "harm", b = "harm", aLabel = "In the open", bLabel = "From Stealth",
          body = "#showtooltip\n/startattack [nostealth]\n/cast [stealth] {b}; {a}" },
        { name = "Cheap Shot or Kidney Shot", text = "Cheap Shot from Stealth, Kidney Shot in the open.", short = "Stun", needs = { "Cheap Shot", "Kidney Shot" },
          body = "#showtooltip\n/cast [stealth] Cheap Shot; Kidney Shot" },
        { name = "Vanish cleanly", text = "Stops your attack so it doesn't pull you out.", short = "Vanish", needs = { "Vanish" },
          body = "#showtooltip Vanish\n/stopattack\n/cast Vanish" },
        { name = "Kick your focus", text = "Your focus if it is an enemy, else your target.", short = "Kick", needs = { "Kick" },
          body = "#showtooltip Kick\n/cast [@focus,harm,nodead][] Kick" },
    },
    PRIEST = {
        WAND,
        { name = "Shield, or shield yourself", text = "At your mouse or your target. You pick when it is always you.", key = true, plain = true, keyLabel = "Always you when", short = "Shield", needs = { "Power Word: Shield" },
          body = "#showtooltip Power Word: Shield\n/cast [{when},@player][@mouseover,help,nodead][help,nodead][@player] Power Word: Shield" },
        { name = "Dispel at your mouse", text = "Friend or enemy, else your target.", short = "Dispel", needs = { "Dispel Magic" },
          body = "#showtooltip Dispel Magic\n/cast [@mouseover,exists,nodead][] Dispel Magic" },
        { name = "Inner Focus with a heal", text = "Inner Focus when it is ready, then your heal.", a = "help", needs = { "Inner Focus" },
          body = "#showtooltip {a}\n/cast Inner Focus\n/cast {a}" },
    },
    SHAMAN = {
        { name = "Quick shock", text = "Stops your cast and uses the lowest Earth Shock, to interrupt for little mana.", short = "Quick Shock", needs = { "Earth Shock" },
          body = "#showtooltip Earth Shock\n/stopcasting\n/cast Earth Shock(Rank 1)" },
        { name = "Instant heal", text = "Nature's Swiftness with Healing Wave. Press twice.", short = "Instant Heal", needs = { "Nature's Swiftness", "Healing Wave" },
          body = "#showtooltip Nature's Swiftness\n/stopcasting\n/cast Nature's Swiftness\n/cast [help,nodead][@player] Healing Wave" },
        { name = "Purge at your mouse", text = "The enemy under your mouse, else your target.", short = "Purge", needs = { "Purge" },
          body = "#showtooltip Purge\n/cast [@mouseover,harm,nodead][] Purge" },
    },
    MAGE = {
        WAND,
        { name = "Sheep your focus", text = "Your focus if it is an enemy, else your target.", short = "Sheep", needs = { "Polymorph" },
          body = "#showtooltip Polymorph\n/cast [@focus,harm,nodead][] Polymorph" },
        { name = "Counterspell right now", text = "Stops your cast. Your focus if it is an enemy, else your target.", short = "Counterspell", needs = { "Counterspell" },
          body = "#showtooltip Counterspell\n/stopcasting\n/cast [@focus,harm,nodead][] Counterspell" },
        { name = "Ice Block on and off", text = "Press again to come out of it.", short = "Ice Block", needs = { "Ice Block" },
          body = "#showtooltip Ice Block\n/cancelaura Ice Block\n/stopcasting\n/cast Ice Block" },
        { name = "Presence of Mind with a spell", text = "Presence of Mind when it is ready, then your spell.", a = "harm", needs = { "Presence of Mind" },
          body = "#showtooltip {a}\n/cast Presence of Mind\n/cast {a}" },
    },
    WARLOCK = {
        WAND,
        { name = "Fear your focus", text = "Your focus if it is an enemy, else your target.", short = "Fear", needs = { "Fear" },
          body = "#showtooltip Fear\n/cast [@focus,harm,nodead][] Fear" },
        { name = "Banish your focus", text = "Your focus if it is an enemy, else your target.", short = "Banish", needs = { "Banish" },
          body = "#showtooltip Banish\n/cast [@focus,harm,nodead][] Banish" },
        { name = "Corruption at your mouse", text = "Spread it without changing target.", short = "Corruption", needs = { "Corruption" },
          body = "#showtooltip Corruption\n/cast [@mouseover,harm,nodead][] Corruption" },
        { name = "Drain Soul and call back", text = "Your pet stops, so the mob lives long enough for the shard.", short = "Drain Soul", needs = { "Drain Soul" },
          body = "#showtooltip Drain Soul\n/petfollow\n/cast Drain Soul" },
    },
    DRUID = {
        { name = "Growl and tell your party", text = "Says who you taunt, on every press, also when it isn't ready. Bear Form only.", short = "Growl + Tell", needs = { "Growl" },
          body = "#showtooltip Growl\n/cast Growl\n/p Taunting %t!" },
        { name = "Heal from any form", text = "Leaves your form and casts. Your target if it is a friend, else you.", a = "help",
          body = "#showtooltip {a}\n/cancelform\n/cast [help,nodead][@player] {a}" },
        { name = "Bear Form, then Bash", text = "Bear Form, and Bash once you are a bear.", short = "Bear / Bash", needs = { "Bear Form", "Bash" },
          body = "#showtooltip\n/cast [bonusbar:3] Bash; Bear Form" },
        { name = "Cat Form, then Prowl", text = "Cat Form, and Prowl once you are a cat.", short = "Cat / Prowl", needs = { "Cat Form", "Prowl" },
          body = "#showtooltip\n/cast [bonusbar:1,nostealth] Prowl; [nostealth] Cat Form" },
        { name = "Instant heal", text = "Nature's Swiftness with Healing Touch. Press twice.", short = "Instant Heal", needs = { "Nature's Swiftness", "Healing Touch" },
          body = "#showtooltip Nature's Swiftness\n/stopcasting\n/cast Nature's Swiftness\n/cast [help,nodead][@player] Healing Touch" },
    },
})[CLASS] or {}

--------------------------------------------------------------------------------
-- Your spells
--------------------------------------------------------------------------------
local spells = {} -- { name, id }, by name; pet = the pet's own
local known = {}
local function Truth(fn, id)
    if type(fn) ~= "function" or not id then return nil end
    local ok, v = pcall(fn, id)
    if ok then return CysUICompat.Plain(v) end
end
local function ReadBank(bank, first, n, into, seen)
    local I = Enum.SpellBookItemType
    for i = first + 1, first + n do
        local ok, info = pcall(C_SpellBook.GetSpellBookItemInfo, i, bank)
        if ok and info and info.name and info.name ~= "" and not info.isOffSpec
            and (info.itemType == I.Spell or info.itemType == I.PetAction) then
            known[info.name] = true
            if not info.isPassive and not seen[info.name] then
                seen[info.name] = true
                into[#into + 1] = { name = info.name, id = info.spellID or info.actionID }
            end
        end
    end
end
local function ReadSpells()
    spells = { pet = {} }
    wipe(known)
    if not (C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and Enum and Enum.SpellBookSpellBank) then return end
    local seen = {}
    for s = 1, C_SpellBook.GetNumSpellBookSkillLines() do
        local line = C_SpellBook.GetSpellBookSkillLineInfo(s)
        if line and not line.isGuild and not line.offSpecID then
            ReadBank(Enum.SpellBookSpellBank.Player, line.itemIndexOffset, line.numSpellBookItems, spells, seen)
        end
    end
    local ok, n = pcall(C_SpellBook.HasPetSpells)
    n = ok and tonumber(n) or 0
    if n > 0 then ReadBank(Enum.SpellBookSpellBank.Pet, 0, n, spells.pet, {}) end
    local function ByName(a, b) return a.name < b.name end
    table.sort(spells, ByName); table.sort(spells.pet, ByName)
end
-- the spells a template can take
local function Choices(kind)
    if kind == "pet" then return spells.pet or {} end
    if kind == "any" then return spells end
    if kind == "summon" then
        local out = {}
        for _, s in ipairs(spells) do if s.name:find("^Summon ") then out[#out + 1] = s end end
        return out
    end
    local fn = C_Spell and (kind == "help" and C_Spell.IsSpellHelpful or kind == "harm" and C_Spell.IsSpellHarmful) or nil
    local out = {}
    for _, s in ipairs(spells) do if Truth(fn, s.id) then out[#out + 1] = s end end
    return #out > 0 and out or spells -- the game says nothing about them: all of them
end

--------------------------------------------------------------------------------
-- When the second part of a macro happens. Holding a key only works when your bars don't use it: with Shift-1 bound
-- to another button, a macro on 1 never sees the Shift. So there are choices that need no key at all.
--------------------------------------------------------------------------------
local WHEN = {
    { "right",  "I right-click it", "btn:2", "nobtn:2" },
    { "combat", "I am in a fight", "combat", "nocombat" },
    { "pet",    "I have a demon out", "pet", "nopet", summon = true },
    { "friend", "My target is a friend", "help", "nohelp", target = true },
    { "none",   "I have no target", "noexists", "exists", target = true },
    { "group",  "I am in a group", "group", "nogroup" },
    { "shift",  "I hold Shift", "mod:shift", "nomod:shift", hold = "SHIFT-" },
    { "ctrl",   "I hold Ctrl", "mod:ctrl", "nomod:ctrl", hold = "CTRL-" },
    { "alt",    "I hold Alt", "mod:alt", "nomod:alt", hold = "ALT-" },
}
local taken = {} -- [hold] = true: your action bars have buttons on that key
local function ReadKeys()
    wipe(taken)
    if not (GetNumBindings and GetBinding) then return end
    for i = 1, GetNumBindings() or 0 do
        local got = { pcall(GetBinding, i) }
        local cmd = got[2]
        if got[1] and type(cmd) == "string" and (cmd:find("ACTIONBUTTON") or cmd:find("^MULTIACTIONBAR") or cmd:find("^CLICK ")) then
            for k = 4, #got do
                local key = got[k]
                if type(key) == "string" then
                    for _, w in ipairs(WHEN) do if w.hold and key:find(w.hold, 1, true) then taken[w.hold] = true end end
                end
            end
        end
    end
end
local function Fits(w, t) return not (w.target and (t.plain or t.a == "summon")) and (not w.summon or t.a == "summon") end
local function WhenList(t)
    local out = {}
    for _, w in ipairs(WHEN) do
        if Fits(w, t) then out[#out + 1] = { w[1], w[2] .. (w.hold and taken[w.hold] and " (on your keybinds)" or "") } end
    end
    return out
end
-- your last pick; to start with a key your bars leave free, else a right-click
local function When(t)
    local first
    for _, w in ipairs(WHEN) do
        if Fits(w, t) then
            if w[1] == db.when then return w end
            if not first and w.hold and not taken[w.hold] then first = w end
        end
    end
    return first or WHEN[1]
end

--------------------------------------------------------------------------------
-- The macro
--------------------------------------------------------------------------------
local picked                 -- the template
local pick = { a = {}, b = {} } -- [template] = the spell's name
local function Spell(t, slot)
    local kind = t[slot]
    if not kind then return nil end
    local list = Choices(kind)
    local want = pick[slot][t]
    for _, s in ipairs(list) do if s.name == want then return want end end
    local first = slot == "b" and list[2] or list[1]
    return first and first.name
end
local function Body(t)
    local a, b = Spell(t, "a"), Spell(t, "b")
    if (t.a and not a) or (t.b and not b) then return nil end
    local w = When(t)
    local put = { a = a, b = b, when = w[3], ["not"] = w[4] }
    return (t.body:gsub("{(%l+)}", function(k) return put[k] end))
end
local function Missing(t)
    local out = {}
    for _, n in ipairs(t.needs or {}) do if not known[n] then out[#out + 1] = n end end
    return out
end
local function Tidy(s) return ((s or ""):gsub("\r\n?", "\n"):gsub("[ \t]+\n", "\n"):gsub("%s+$", "")) end

-- name, taken: a name no other macro has, and the index of one with the very same text
local function FindName(t, body)
    local numAcc, numChar = GetNumMacros()
    local names, same = {}, nil
    for tab = 0, 1 do
        for i = 1, (tab == 0 and numAcc or numChar) or 0 do
            local index = tab * ACCOUNT + i
            local name, _, text = GetMacroInfo(index)
            if name then
                names[name] = true
                if not same and Tidy(text) == Tidy(body) then same = index end
            end
        end
    end
    local base = (t.short or Spell(t, "a") or t.name):sub(1, MAX_NAME)
    local name, n = base, 1
    while names[name] do
        n = n + 1
        name = base:sub(1, MAX_NAME - #tostring(n) - 1) .. " " .. n
    end
    return name, same
end

-- what you typed in the game's window and didn't save yet: a new macro moves the list and would drop it
local function KeepTyped()
    local f, box = _G.MacroFrame, _G.MacroFrameText
    if not (f and f:IsShown() and f.textChanged and box and f.GetSelectedIndex) then return end
    local at = f:GetSelectedIndex()
    if at and f.macroBase then pcall(EditMacro, f.macroBase + at, nil, nil, box:GetText()) end
end

-- returns the macro's index and what to say, or nil and why not
local function Make()
    local t = picked
    if not t then return nil, "Pick a template first." end
    if InCombatLockdown() then return nil, "Not in a fight. Try again when it is over." end
    local body = Body(t)
    if not body then return nil, "There is no spell to pick for this one yet." end
    local name, same = FindName(t, body)
    if same then return same, "You already have this one: " .. (GetMacroInfo(same)) .. "." end
    if #body > MAX_BODY then return nil, "Too long for a macro." end
    local numAcc, numChar = GetNumMacros()
    local char = db.where == "char"
    if (char and numChar or numAcc) >= (char and PERCHAR or ACCOUNT) then
        return nil, char and "Your character's macros are full." or "Your General macros are full."
    end
    KeepTyped()
    local icon = t.icon or QUESTION
    local ok, index = pcall(CreateMacro, name, icon, body, char)
    index = ok and (tonumber(index) or 0) or 0
    if index == 0 then index = ok and GetMacroIndexByName(name) or 0 end
    if index == 0 then return nil, "The game refused it." end
    return index, "Made: " .. name .. ", on the " .. (char and "character" or "General") .. " tab."
end

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------
local WIDTH, HEIGHT, ROWS, ROW_H, LIST_TOP = 372, 486, 7, 32, -64
local win, opener, open
local rows, offset, tab = {}, 0, "any"
local Paint

local function HasPetTab()
    return CLASS == "HUNTER" or CLASS == "WARLOCK" or #(spells.pet or {}) > 0
end
local function List() return tab == "pet" and PET or tab == "mine" and MINE or ANY end

local function Tab(key)
    tab, offset = key, 0
    picked = List()[1]
    win.said:SetText("")
    Paint()
end

function Paint()
    local pet = HasPetTab()
    if tab == "pet" and not pet then tab, offset, picked = "any", 0, ANY[1] end
    local x, w = 10, (WIDTH - 20 - (pet and 8 or 4)) / (pet and 3 or 2)
    for _, b in ipairs(win.tabs) do
        local on = b.key ~= "pet" or pet
        b:SetShown(on)
        if on then
            b:ClearAllPoints(); b:SetPoint("TOPLEFT", x, -34); b:SetWidth(w)
            x = x + w + 4
        end
        b:SetPrimary(b.key == tab)
    end

    local list = List()
    offset = max(0, min(offset, #list - ROWS))
    for i, r in ipairs(rows) do
        local t = list[i + offset]
        r.t = t
        r:SetShown(t ~= nil)
        if t then
            local miss = Missing(t)
            r.name:SetText(t.name)
            r.text:SetText(#miss > 0 and ("|cFFFF9F43You don't have " .. table.concat(miss, ", ") .. " yet.|r") or t.text)
            r:SetAlpha(#miss > 0 and 0.65 or 1)
            r.sel:SetShown(t == picked); r.mark:SetShown(t == picked)
        end
    end
    local more = #list > ROWS
    win.thumb:SetShown(more)
    if more then
        local h = ROWS * ROW_H
        win.thumb:SetHeight(h * ROWS / #list)
        win.thumb:ClearAllPoints()
        win.thumb:SetPoint("TOPRIGHT", -4, LIST_TOP - h * offset / #list)
    end

    -- what this one needs you to pick
    local t = picked
    local y = LIST_TOP - ROWS * ROW_H - 10
    for _, l in ipairs(win.picks) do
        local on = t and (l.key == "key" and t.key or t[l.key] and l.key ~= "key")
        l.label:SetShown(on and true or false); l.box:SetShown(on and true or false)
        if on then
            l.label:ClearAllPoints(); l.label:SetPoint("TOPLEFT", 12, y - 4)
            l.box:ClearAllPoints(); l.box:SetPoint("TOPRIGHT", -12, y)
            l.label:SetText(l.key == "a" and (t.aLabel or "Spell") or l.key == "b" and (t.bLabel or "Second spell") or t.keyLabel or "Second one when")
            l.box:Refresh()
            y = y - 26
        end
    end
    local body = t and Body(t)
    win.body:SetText(body or t and t.a == "pet" and "Your pet has no abilities here right now. Call it and open this again." or "You have no spell for this one yet.")
    win.field:ClearAllPoints()
    win.field:SetPoint("TOPLEFT", 12, y - 2)
    win.field:SetPoint("BOTTOMRIGHT", -12, 64)
    win.make:SetActive(body ~= nil); win.grab:SetActive(body ~= nil)
end

local function Say(ok, text)
    win.said:SetText((ok and "|cFF4FD66B" or "|cFFFF9F43") .. text .. "|r")
end

local function Build()
    if win then return end
    win = CreateFrame("Frame", "CysMacroTemplatesFrame", UIParent)
    win:SetSize(WIDTH, HEIGHT)
    win:SetFrameStrata("HIGH")
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    win:EnableMouseWheel(true)
    win:Hide()
    W.Texture(win, "BACKGROUND", T.bg):SetAllPoints()
    W.Border(win, 2, T.border, "BORDER")
    local strip = W.Texture(win, "ARTWORK", T.header)
    strip:SetPoint("TOPLEFT", 2, -2); strip:SetPoint("TOPRIGHT", -2, -2); strip:SetHeight(24)
    local line = W.Texture(win, "ARTWORK", T.brand)
    line:SetPoint("TOPLEFT", 2, -26); line:SetPoint("TOPRIGHT", -2, -26); line:SetHeight(2)
    local title = W.Text(win, 12, T.accent)
    title:SetPoint("TOPLEFT", 12, -9)
    title:SetText("MACRO TEMPLATES")
    local close = W.Button(win, 18, 18, "x")
    close:SetPoint("TOPRIGHT", -6, -5)
    close:SetScript("OnClick", function() open = false; win:Hide() end)

    win.tabs = {}
    for i, t in ipairs({ { "any", "Any class" }, { "mine", className }, { "pet", "Pet" } }) do
        local b = W.Button(win, 100, 22, t[2])
        b.key = t[1]
        b:SetScript("OnClick", function() Tab(t[1]) end)
        win.tabs[i] = b
    end

    for i = 1, ROWS do
        local r = CreateFrame("Button", nil, win)
        r:SetHeight(ROW_H)
        r:SetPoint("TOPLEFT", 8, LIST_TOP - (i - 1) * ROW_H)
        r:SetPoint("TOPRIGHT", -12, LIST_TOP - (i - 1) * ROW_H)
        r.sel = W.Texture(r, "BACKGROUND", T.selected); r.sel:SetAllPoints()
        r.hl = W.Texture(r, "BACKGROUND", { 1, 1, 1, 0.05 }, 1); r.hl:SetAllPoints(); r.hl:Hide()
        r.mark = W.Texture(r, "ARTWORK", T.brand)
        r.mark:SetPoint("TOPLEFT", 0, -3); r.mark:SetPoint("BOTTOMLEFT", 0, 3); r.mark:SetWidth(2)
        r.name = W.Text(r, 12, T.text)
        r.name:SetPoint("TOPLEFT", 8, -3); r.name:SetPoint("RIGHT", -4, 0); r.name:SetWordWrap(false)
        r.text = W.Text(r, 10, T.desc)
        r.text:SetPoint("BOTTOMLEFT", 8, 3); r.text:SetPoint("RIGHT", -4, 0); r.text:SetWordWrap(false)
        r:SetScript("OnEnter", function(s)
            s.hl:Show()
            if s.text.IsTruncated and s.text:IsTruncated() then
                GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
                GameTooltip:AddLine(s.t.name, T.accent[1], T.accent[2], T.accent[3])
                GameTooltip:AddLine(s.text:GetText(), 1, 1, 1, true)
                GameTooltip:Show()
            end
        end)
        r:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
        r:SetScript("OnClick", function(s) picked = s.t; win.said:SetText(""); Paint() end)
        rows[i] = r
    end
    win.thumb = W.Texture(win, "OVERLAY", T.brand); win.thumb:SetWidth(3)
    win:SetScript("OnMouseWheel", function(_, d) offset = offset - d; Paint() end)

    win.picks = {}
    local function Pick(key, options, get, set)
        local l = { key = key, label = W.Text(win, 12, T.text) }
        l.box = W.Dropdown(win, 226, options, get, set)
        win.picks[#win.picks + 1] = l
    end
    for _, slot in ipairs({ "a", "b" }) do
        Pick(slot, function()
            local out = {}
            for _, s in ipairs(picked and picked[slot] and Choices(picked[slot]) or {}) do out[#out + 1] = { s.name, s.name } end
            return out
        end, function() return picked and Spell(picked, slot) end,
            function(v) pick[slot][picked] = v; win.said:SetText(""); Paint() end)
    end
    Pick("key", function() return WhenList(picked or ANY[1]) end, function() return When(picked or ANY[1])[1] end,
        function(v) db.when = v; win.said:SetText(""); Paint() end)

    win.field = CreateFrame("Frame", nil, win)
    W.Texture(win.field, "BACKGROUND", T.field):SetAllPoints()
    W.Border(win.field, 1, T.line, "BORDER")
    win.body = W.Text(win.field, 11, T.text)
    win.body:SetPoint("TOPLEFT", 8, -7); win.body:SetPoint("BOTTOMRIGHT", -8, 5)
    win.body:SetJustifyV("TOP"); win.body:SetSpacing(2)

    local where = W.Dropdown(win, 130, { { "char", "My character" }, { "general", "General" } },
        function() return db.where end, function(v) db.where = v end)
    where:SetPoint("BOTTOMLEFT", 12, 32)
    win.make = W.Button(win, 88, 22, "Make macro", true)
    win.make:SetPoint("LEFT", where, "RIGHT", 6, 0)
    win.make:SetScript("OnClick", function() local i, text = Make(); Say(i, text) end)
    win.grab = W.Button(win, 118, 22, "Make and pick up")
    win.grab:SetPoint("LEFT", win.make, "RIGHT", 6, 0)
    win.grab:SetScript("OnClick", function()
        local i, text = Make()
        if i then
            pcall(PickupMacro, i)
            text = text .. " Click a bar slot."
        end
        Say(i, text)
    end)
    win.said = W.Text(win, 11, T.desc)
    win.said:SetPoint("BOTTOMLEFT", 12, 12); win.said:SetPoint("RIGHT", -12, 0); win.said:SetWordWrap(false)
    picked = ANY[1]
end

-- right of the macro window, unless the game's icon picker is open there
local function Sync()
    local host = _G.MacroFrame
    local popup = _G.MacroPopupFrame
    if not (open and host and host:IsVisible()) or (popup and popup:IsShown()) then
        if win then win:Hide() end
        return
    end
    Build()
    ReadSpells()
    ReadKeys()
    win:ClearAllPoints()
    if host.cysPanel then win:SetPoint("TOPLEFT", host.cysPanel, "TOPRIGHT", 6, 0)
    else win:SetPoint("TOPLEFT", host, "TOPRIGHT", 6, 0) end
    win.said:SetText("")
    win:Show()
    Paint()
end

local hooked
local function Attach()
    local host = _G.MacroFrame
    if hooked or not (host and host.HookScript) then return end
    hooked = true
    -- in the free spot between Delete and New
    opener = W.Button(host, 82, 22, "Templates")
    opener.cysOwn = true
    opener:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 89, 4)
    opener:HookScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine("Macro templates", T.accent[1], T.accent[2], T.accent[3])
        GameTooltip:AddLine("Ready-made macros: pick one, pick your spell, done.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    opener:HookScript("OnLeave", function() GameTooltip:Hide() end)
    opener:SetScript("OnClick", function() open = not open; Sync() end)
    host:HookScript("OnShow", Sync)
    host:HookScript("OnHide", Sync)
    local popup = _G.MacroPopupFrame
    if popup and popup.HookScript then
        popup:HookScript("OnShow", Sync)
        popup:HookScript("OnHide", Sync)
    end
    Sync()
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "SPELLS_CHANGED", "UNIT_PET" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, e, name)
    if e == "ADDON_LOADED" then
        if name == "Blizzard_MacroUI" then Attach() end
    elseif win and win:IsShown() then
        ReadSpells()
        Paint()
    end
end)
Attach() -- in case the macro window was loaded before us

CUI.MacroTemplates = { lists = { any = ANY, pet = PET, mine = MINE }, Body = Body } -- for the test client
    end,
})
