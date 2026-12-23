--------------------------------------------------------------------------------
-- Cys's UI - Nameplates
--
-- Draws our own flat nameplates on top of the game's. The game still creates, positions
-- and recycles the plates (so distance, stacking and the V / Shift+V toggles all keep
-- working); we hide its art and show ours:
--
--   * flat health bar colored by class / reaction, with the target in a gold frame
--   * name (with level) above, health percent inside
--   * threat as the bar's whole color (Tank: green while you hold it, yellow when you are losing it, blue when
--     another tank has it, orange when it's loose; DPS: yellow when you are about to pull, orange when it's on you)
--   * your own debuffs on the mob, plus a small row of other players' raid debuffs (Sunder, curses, Judgements ...),
--     a small cast bar with a spark, raid markers, a white edge on the plate under your mouse
--   * crowd control and the mob's own important buffs beside the plate, colors for bosses / strong mobs / casters, and
--     plates that fade when they are out of your reach or not in the fight (Style on the settings page)
--   * an execute mark at 20% on enemy bars for Warriors (Execute) and Paladins (Hammer of Wrath)
--
-- Plates are made with Blizzard's own plate frames as the parent, so they show and hide
-- with them. If anything looks wrong, untick Nameplates under /cui > Modules and reload.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local format, floor, max, min = string.format, math.floor, math.max, math.min
local Secret, Guard = CysUICompat.Secret, CysUICompat.Guard -- WoW Forever locked values

local NP = {}
CUI.Nameplates = NP
NP.plates = {} -- Blizzard plate frame -> our plate

local FLAT = "Interface\\Buttons\\WHITE8X8"
local function DB() return CysUIDB.nameplates end

-- The two styles on the settings page. "raid" is what new and older saves get for every setting they don't have yet;
-- change one of these by hand and the style reads Custom.
NP.LOOKS = {
    raid = { mobBuffs = "key", ccIcon = true, typeColors = "instance", combatSize = true, rangeFade = true, idleFade = true,
             debuffMax = 8, debuffAlign = "center", otherPct = 85, bigTimers = false, kickedBy = true },
    clean = { mobBuffs = "off", ccIcon = false, typeColors = "off", combatSize = false, rangeFade = false, idleFade = false,
              debuffMax = 5, debuffAlign = "left", otherPct = 70, bigTimers = false, kickedBy = false },
}
function NP.FillLook()
    local db = DB()
    for k, v in pairs(NP.LOOKS.raid) do if db[k] == nil then db[k] = v end end
end
function NP.Look()
    local db = DB()
    for name, look in pairs(NP.LOOKS) do
        local same = true
        for k, v in pairs(look) do if db[k] ~= v then same = false break end end
        if same then return name end
    end
    return "custom"
end
function NP.SetLook(name)
    local look = NP.LOOKS[name]
    if not look then return end
    for k, v in pairs(look) do DB()[k] = v end
    NP:ApplyAll()
    NP.RebuildAuras()
end

-- Execute range: Warriors' Execute and Paladins' Hammer of Wrath both work under 20% health.
-- Checked once and again whenever the spellbook changes (see Enable), not on every health tick.
local EXECUTE_PCT = 0.2
-- every rank, since some clients only count the highest one as known; level is the fallback (trainer levels)
local EXECUTE_SPELLS = {
    WARRIOR = { level = 24, ids = { 5308, 20658, 20660, 20661, 20662 } }, -- Execute
    PALADIN = { level = 44, ids = { 24275, 24274, 24239 } },              -- Hammer of Wrath
}
local hasExecute = false
local function Known(id)
    local book = C_SpellBook and Enum and Enum.SpellBookSpellBank
    if book and C_SpellBook.IsSpellKnown then
        local ok, yes = pcall(C_SpellBook.IsSpellKnown, id, book.Player)
        if ok and yes then return true end
    end
    if IsPlayerSpell then
        local ok, yes = pcall(IsPlayerSpell, id)
        if ok and yes then return true end
    end
    if IsSpellKnown then
        local ok, yes = pcall(IsSpellKnown, id)
        if ok and yes then return true end
    end
    return false
end
function NP.RefreshExecute()
    local _, class = UnitClass("player")
    local info = EXECUTE_SPELLS[class]
    hasExecute = false
    if not info then return end
    if (UnitLevel("player") or 0) >= info.level then hasExecute = true return end
    for _, id in ipairs(info.ids) do
        if Known(id) then hasExecute = true return end
    end
end

local PLATE_EVENTS = { "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_NAME_UPDATE", "UNIT_FACTION", "UNIT_AURA", "UNIT_TARGET",
                       "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE", "UNIT_FLAGS" }
local CAST_EVENTS = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
                      "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_UPDATE",
                      "UNIT_SPELLCAST_CHANNEL_STOP" }

--------------------------------------------------------------------------------
-- Colors
--------------------------------------------------------------------------------
local Flag, Plain = CysUICompat.Flag, CysUICompat.Plain -- a locked true/false counts as false; a locked value as nil

-- Is this a player? WoW Forever can lock the answer (PvP): then the GUID says it ("Player-...")
local function IsPlayerUnit(unit)
    local ok, v = pcall(UnitIsPlayer, unit)
    if ok and not Secret(v) then return v and true or false end
    local okG, guid = pcall(UnitGUID, unit)
    guid = okG and Plain(guid)
    return type(guid) == "string" and guid:find("^Player") ~= nil
end

-- A player's class color. If the class itself is locked, the game's own class color lookup is handed it
-- (the color may come back locked too: the caller paints it inside a pcall)
local function ClassColor(unit)
    local ok, _, class = pcall(UnitClass, unit)
    if not ok then return end
    if Secret(class) then
        if C_ClassColor and C_ClassColor.GetClassColor then
            local okC, c = pcall(C_ClassColor.GetClassColor, class)
            if okC and c then return c.r, c.g, c.b end
        end
        return
    end
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
end

-- red / yellow / green by reaction; a locked reaction falls back to attackable / friendly
local function ReactionColor(unit)
    local reaction = UnitReaction(unit, "player")
    if Secret(reaction) then
        if UnitCanAttack and Flag(UnitCanAttack("player", unit)) then return 0.85, 0.2, 0.2 end
        if UnitIsFriend and Flag(UnitIsFriend("player", unit)) then return 0.3, 0.85, 0.4 end
        return 1, 0.82, 0
    end
    if not reaction then return 0.8, 0.8, 0.8 end
    if reaction <= 2 then return 0.85, 0.2, 0.2 end
    if reaction <= 4 then return 1, 0.82, 0 end
    return 0.3, 0.85, 0.4
end

local function BaseColor(unit)
    if UnitIsDeadOrGhost and Flag(UnitIsDeadOrGhost(unit)) then return 0.5, 0.5, 0.5 end
    if DB().classColors and IsPlayerUnit(unit) then
        local r, g, b = ClassColor(unit)
        if r then return r, g, b end
    end
    if UnitIsTapDenied and Flag(UnitIsTapDenied(unit)) and not Flag(UnitPlayerControlled(unit)) then return 0.55, 0.55, 0.55 end
    return ReactionColor(unit)
end

-- paint a bar / text; a locked color the widget won't take falls back to the reaction color
local function PaintColor(obj, method, unit, r, g, b)
    if not pcall(obj[method], obj, r, g, b) then pcall(obj[method], obj, ReactionColor(unit)) end
end

-- An answer the game may lock (WoW Forever, in combat): a locked or failed answer comes back as nil, never tested.
local function Ask(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or Secret(v) then return nil end
    return v
end

-- Your threat on a mob: 3 = you hold it, 2 = you hold it but someone is about to take it, 1 = you are close to
-- pulling it off the tank, 0 = nothing. nil when the game won't say.
local function ThreatStatus(unit)
    local s = Ask(UnitThreatSituation, "player", unit)
    if type(s) == "number" then return s end
end

-- Does this mob have you? When the threat answer is locked we fall back to "is the mob targeting me".
local function HasAggro(unit)
    local s = ThreatStatus(unit)
    if s then return s >= 2 end
    if not Ask(UnitExists, unit .. "target") then return false end
    return Ask(UnitIsUnit, unit .. "target", "player") and true or false
end

-- the other tanks of your group (their group role is Tank, or the raid made them a main tank), looked up again when
-- the group changes
local tanks
local function Tanks()
    if tanks then return tanks end
    tanks = {}
    if not IsInGroup() then return tanks end
    local raid = IsInRaid()
    for i = 1, raid and 40 or 4 do
        local u = (raid and "raid" or "party") .. i
        if Ask(UnitExists, u) and not Ask(UnitIsUnit, u, "player")
            and ((CUI.Roles and CUI.Roles.Get(u) == "TANK") or Ask(GetPartyAssignment, "MAINTANK", u)) then tanks[#tanks + 1] = u end
    end
    return tanks
end
NP.Tanks = Tanks
do
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED", "PLAYER_ENTERING_WORLD", "UNIT_NAME_UPDATE" }) do pcall(ev.RegisterEvent, ev, e) end
    ev:SetScript("OnEvent", function() tanks = nil end)
    function NP.ForgetTanks() tanks = nil end
end

-- Is the mob on another tank of your group?
local function OnOtherTank(unit)
    -- ask each tank's own threat first: in raids the game hides who the mob is looking at
    for _, u in ipairs(Tanks()) do
        local s = Ask(UnitThreatSituation, u, unit)
        if type(s) == "number" and s >= 2 then return true end
    end
    local t = unit .. "target"
    if not Ask(UnitExists, t) or Ask(UnitIsUnit, t, "player") then return false end
    if not (Ask(UnitInParty, t) or Ask(UnitInRaid, t)) then return false end
    if Ask(UnitGroupRolesAssigned, t) == "TANK" then return true end
    if Ask(GetPartyAssignment, "MAINTANK", t) then return true end
    return false
end

-- Which role are you playing right now? Classic has no role API, so it is read from what you are doing:
-- Defensive Stance, Bear Form, Righteous Fury, or a shield with an Enhancement build.
local function TalentPoints(tab)
    if not GetTalentTabInfo then return 0 end
    local ok, a, b, c, d, e = pcall(GetTalentTabInfo, tab)
    if not ok then return 0 end
    if type(a) == "number" then return tonumber(e) or 0 end -- newer clients put an id first
    return tonumber(c) or 0
end
local function HasBuffNamed(spellID)
    local want = GetSpellInfo and GetSpellInfo(spellID)
    if not want then return false end
    for i = 1, 40 do
        local name = UnitBuff("player", i)
        if not name then break end
        if name == want then return true end
    end
    return false
end
-- Shaman tanks (Earth Warden) keep Rockbiter Weapon on: read the main-hand weapon's tooltip for it
local _, playerClass = UnitClass("player")
local rbScan
local function HasRockbiter()
    if playerClass ~= "SHAMAN" or not GetWeaponEnchantInfo then return false end
    local hasMain = GetWeaponEnchantInfo()
    if not hasMain then return false end
    local want = (GetSpellInfo and GetSpellInfo(8017)) or "Rockbiter" -- Rockbiter Weapon, in your game's language
    want = want:gsub(" Weapon$", "")
    -- newer clients (WoW Forever): tooltip data without a tooltip frame
    if C_TooltipInfo and C_TooltipInfo.GetInventoryItem then
        local ok, data = pcall(C_TooltipInfo.GetInventoryItem, "player", 16)
        if ok and data and data.lines then
            for _, line in ipairs(data.lines) do
                local t = line.leftText
                if type(t) == "string" and t:find(want, 1, true) then return true end
            end
            return false
        end
    end
    if not rbScan then rbScan = CreateFrame("GameTooltip", "CysUINameplateRBScan", nil, "GameTooltipTemplate") end
    rbScan:SetOwner(UIParent, "ANCHOR_NONE")
    rbScan:ClearLines()
    rbScan:SetInventoryItem("player", 16)
    for i = 1, rbScan:NumLines() do
        local fs = _G["CysUINameplateRBScanTextLeft" .. i]
        local t = fs and fs:GetText()
        if type(t) == "string" and t:find(want, 1, true) then rbScan:Hide() return true end
    end
    rbScan:Hide()
    return false
end

-- Warriors and Paladins whose most talent points are in Protection
local PROT_TAB = { WARRIOR = 3, PALADIN = 2 }
-- the Protection tree's skill line (Warrior 257, Paladin 267), so the tree is found whatever order it comes in
local PROT_SKILL = { WARRIOR = 257, PALADIN = 267 }
-- WoW Forever: talents are trait trees, and the old per-tab count reads 0 there. Points per tree the way the
-- game's own talent window gets them: the tree's groups (Arms / Fury / Protection ...) and each group's spent points.
-- Returns { [tabIndex] = points } with the trees in their display order, plus the Protection tab index, or nil.
local function TraitTreePoints()
    if not (C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits and C_Traits.GetConfigInfo
            and C_Traits.GetGroupDisplayInfoByTreeID and C_Traits.GetGroupCurrencyInfo) then return nil end
    local configID = C_ClassTalents.GetActiveConfigID()
    if not configID then return nil end
    local config = C_Traits.GetConfigInfo(configID)
    local treeID = config and config.treeIDs and config.treeIDs[1]
    if not treeID then return nil end
    local groups = C_Traits.GetGroupDisplayInfoByTreeID(treeID)
    if type(groups) ~= "table" or #groups == 0 then return nil end
    table.sort(groups, function(a, b) return (a.orderIndex or 0) < (b.orderIndex or 0) end)
    local ids = {}
    for i, g in ipairs(groups) do ids[i] = g.groupID end
    local spentBy = {}
    for _, info in ipairs(C_Traits.GetGroupCurrencyInfo(configID, ids) or {}) do
        local c = info.currencyInfos and info.currencyInfos[1]
        spentBy[info.traitNodeGroupID] = c and tonumber(c.spent) or 0
    end
    local points, protTab = {}, nil
    for i, g in ipairs(groups) do
        points[i] = spentBy[g.groupID] or 0
        if g.skillLineID == PROT_SKILL[playerClass] then protTab = i end
    end
    return points, protTab
end
local function ProtectionBuild()
    local tab = PROT_TAB[playerClass]
    if not tab then return false end
    local ok, points, protTab = pcall(TraitTreePoints)
    if not ok or not points then
        -- fallback: the old talent tabs
        points = { TalentPoints(1), TalentPoints(2), TalentPoints(3) }
    end
    tab = protTab or tab
    local prot, best = points[tab] or 0, 0
    for i, p in pairs(points) do if i ~= tab then best = max(best, p) end end
    return prot > 0 and prot > best
end

-- Druids in Bear Form / Dire Bear Form
local function InBearForm()
    if playerClass ~= "DRUID" then return false end
    local id = GetShapeshiftFormID and GetShapeshiftFormID()
    if id == 5 or id == 8 then return true end
    return HasBuffNamed(5487) or HasBuffNamed(9634)
end

local function DetectRole()
    -- 1. the role you picked for your group (Group Finder / right-click a party member > Set Role)
    -- (only in a group: solo, WoW Forever can hand back a role you never picked)
    local r = IsInGroup() and UnitGroupRolesAssigned and UnitGroupRolesAssigned("player")
    if r == "TANK" then return "tank", "your group role is Tank" end
    if r == "DAMAGER" or r == "HEALER" then return "dps", "your group role is " .. (r == "HEALER" and "Healer" or "Damage") end
    -- 2. no role picked (always the case while solo): read it from what you are doing
    if HasRockbiter() then return "tank", "Rockbiter Weapon is on" end
    if InBearForm() then return "tank", "you are in Bear Form" end
    if ProtectionBuild() then return "tank", "most of your talent points are in Protection" end
    return "dps", "no group role set"
end
function NP.RefreshRole()
    local role, why = DetectRole()
    local changed = NP.autoRole ~= role
    NP.autoRole, NP.autoWhy = role, why
    if changed and NP.ApplyAll and CysUIDB and CysUIDB.nameplates and CysUIDB.nameplates.threat == "auto" then NP:ApplyAll() end
end
do
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "UPDATE_SHAPESHIFT_FORM", "PLAYER_EQUIPMENT_CHANGED", "CHARACTER_POINTS_CHANGED",
                         "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED", "ACTIVE_TALENT_GROUP_CHANGED", "UNIT_INVENTORY_CHANGED",
                         "TRAIT_CONFIG_UPDATED", "PLAYER_TALENT_UPDATE" }) do
        pcall(ev.RegisterEvent, ev, e)
    end
    pcall(ev.RegisterUnitEvent, ev, "UNIT_AURA", "player")
    ev:SetScript("OnEvent", function() pcall(NP.RefreshRole) end)
    -- also look now and then, for a change no event told us about
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(3, function() pcall(NP.RefreshRole) end) end
end

local function ThreatColor(unit)
    local mode = DB().threat
    if mode == "auto" then mode = NP.autoRole or "dps" end
    if mode == "off" then return end
    if IsPlayerUnit(unit) then return end -- players (PvP) always keep their class / reaction color
    if UnitPlayerControlled and Flag(UnitPlayerControlled(unit)) then return end -- their pets too: no tank holds those
    if not UnitAffectingCombat("player") or not Flag(UnitCanAttack("player", unit)) or not Flag(UnitAffectingCombat(unit)) then return end
    local db = DB()
    local s = ThreatStatus(unit)
    local aggro = HasAggro(unit)
    if mode == "dps" then
        -- alone with no pet, everything is always on you: the warning colors would say nothing
        if not IsInGroup() and not UnitExists("pet") then return end
        if aggro then return 1, 0.45, 0.05 end -- it's on you
        if s == 1 and db.pullWarn ~= false then return 1, 0.82, 0.2 end -- you are about to pull it
        return
    end
    if s == 2 and db.losingWarn ~= false then return 1, 0.82, 0.2 end -- you are losing it
    if aggro then return 0.3, 0.85, 0.4, true end -- you're holding it (4th: all is well, no warning)
    if db.coTank ~= false and OnOtherTank(unit) then return 0.25, 0.55, 1, true end -- another tank has it
    return 1, 0.5, 0 -- loose
end
NP.ThreatColor = ThreatColor

-- What kind of mob it is, as a color: boss, strong mob (the game's lieutenants; in dungeons at 60 also elites two levels up) or
-- caster (it has mana). Threat colors win over it. The game keeps rank, level and power type readable in raids.
local TYPE_COLORS = { boss = { 0.52, 0.24, 0.80 }, strong = { 0.74, 0.50, 0.96 }, caster = { 0.16, 0.70, 0.76 } }
NP.TYPE_COLORS = TYPE_COLORS
local inInstance = nil -- "party" or "raid" while inside one
local function MobType(unit)
    if IsPlayerUnit(unit) or Ask(UnitPlayerControlled, unit) or Ask(UnitIsDeadOrGhost, unit) or Ask(UnitIsTapDenied, unit) then return end
    if Ask(UnitCanAttack, "player", unit) == false then return end
    local reaction = Ask(UnitReaction, unit, "player")
    if type(reaction) == "number" and reaction >= 4 then return end -- neutral mobs stay yellow
    local rank, level = Ask(UnitClassification, unit), Ask(UnitLevel, unit)
    if rank == "worldboss" or level == -1 or Ask(UnitIsBossMob, unit) then return "boss" end
    if rank == "rareelite" or Ask(UnitIsLieutenant, unit) then return "strong" end
    local mine = UnitLevel("player") or 1
    if inInstance == "party" and rank == "elite" and mine >= 60 and type(level) == "number" and level >= mine + 2 then return "strong" end
    if Ask(UnitPowerType, unit) == 0 then
        local ok, mx = pcall(UnitPowerMax, unit, 0)
        if ok and (Secret(mx) or (type(mx) == "number" and mx > 0)) then return "caster" end
    end
end
NP.MobType = MobType
function NP.RefreshPlace()
    local ok, _, kind = pcall(IsInInstance)
    inInstance = ok and (kind == "party" or kind == "raid") and kind or nil
end
local function TypeColor(unit)
    local mode = DB().typeColors
    if mode ~= "always" and not (mode == "instance" and inInstance) then return end
    local c = TYPE_COLORS[MobType(unit) or ""]
    if c then return c[1], c[2], c[3] end
end

-- Your own color for a mob by name (db.mobColors = { { name, id = npc ID or nil, c = color key }, ... }, the list on the
-- Nameplates page). The game can lock names in raid fights, so a plate remembers what it found while it could read it.
NP.MOB_COLORS = {
    { "pink", "Pink", 1, 0.38, 0.72 }, { "red", "Red", 0.90, 0.13, 0.18 }, { "cyan", "Cyan", 0.15, 0.95, 0.95 },
    { "lime", "Lime", 0.72, 1, 0.20 }, { "white", "White", 0.95, 0.95, 0.95 }, { "blue", "Deep blue", 0.22, 0.28, 0.95 },
    { "brown", "Brown", 0.62, 0.40, 0.20 },
}
local mobColor, mobByName, mobByID = {}, {}, {}
for _, c in ipairs(NP.MOB_COLORS) do mobColor[c[1]] = { c[3], c[4], c[5] } end
local function MobKey(name) return (name:lower():gsub("^%s+", ""):gsub("%s+$", "")) end
function NP.LoadMobs()
    wipe(mobByName); wipe(mobByID)
    for _, m in ipairs(DB().mobColors or {}) do
        local c = mobColor[m.c] or mobColor.pink
        mobByName[MobKey(m.name or "")] = c
        if m.id then mobByID[m.id] = c end
    end
    for _, p in pairs(NP.plates) do p.mobColor = nil end
end
local function NpcID(unit)
    local guid = Ask(UnitGUID, unit)
    if type(guid) ~= "string" then return end
    local kind, id = guid:match("^(%a+)%-%d*%-%d*%-%d*%-%d*%-(%d+)")
    return (kind == "Creature" or kind == "Vehicle") and tonumber(id) or nil
end
-- r, g, b when the mob on this plate has a color of yours
local function MobColor(p, unit)
    local c = p.mobColor
    if c == nil then
        if not next(mobByName) then return end
        local id, name = NpcID(unit), Ask(UnitName, unit)
        if not id and type(name) ~= "string" then return end -- locked: ask again at the next update
        c = not IsPlayerUnit(unit) and ((id and mobByID[id]) or (type(name) == "string" and mobByName[MobKey(name)])) or false
        p.mobColor = c
    end
    if not c or Ask(UnitIsDeadOrGhost, unit) or Ask(UnitIsTapDenied, unit) then return end
    return c[1], c[2], c[3]
end
-- add a mob to the list, or change its color. Returns false and why when it can't.
NP.MAX_MOBS = 20
function NP.SetMob(name, color, id)
    if type(name) ~= "string" or MobKey(name) == "" then return false, "Target a mob first." end
    local db = DB()
    db.mobColors = db.mobColors or {}
    local entry
    for _, m in ipairs(db.mobColors) do if MobKey(m.name) == MobKey(name) then entry = m end end
    if not entry then
        if #db.mobColors >= NP.MAX_MOBS then return false, "The list is full (" .. NP.MAX_MOBS .. "). Take one off first." end
        entry = { name = (name:gsub("^%s+", ""):gsub("%s+$", "")) }
        -- a color nobody on the list has yet, while there is one
        local used = {}
        for _, m in ipairs(db.mobColors) do used[m.c] = true end
        for _, c in ipairs(NP.MOB_COLORS) do if not used[c[1]] then color = color or c[1] break end end
        db.mobColors[#db.mobColors + 1] = entry
    end
    entry.c = color or entry.c or "pink"
    entry.id = id or entry.id
    NP.LoadMobs(); NP:ApplyAll()
    return true, entry
end
function NP.AddTargetMob()
    if not UnitExists("target") then return false, "Target a mob first." end
    if IsPlayerUnit("target") then return false, "That is a player. This list is for mobs." end
    local name = Ask(UnitName, "target")
    if type(name) ~= "string" then return false, "The game hides this name right now. Try again out of combat." end
    return NP.SetMob(name, nil, NpcID("target"))
end
function NP.RemoveMob(i)
    if DB().mobColors then table.remove(DB().mobColors, i) end
    NP.LoadMobs(); NP:ApplyAll()
end

NP.HasExecute = function() return hasExecute end

--------------------------------------------------------------------------------
-- Auras (your own debuffs)
--------------------------------------------------------------------------------
local MAX_RAID = 10
local function MaxMine(all) return max(DB().debuffMax or 8, all and 8 or 1) end

-- Other players' debuffs: "raid" = a small row of raid debuffs from OTHER players (Sunder Armor, Faerie Fire, curses,
-- Judgements, vulnerabilities ... the list is in Modules\RaidDebuffs), "all" = every debuff from everyone in the
-- main row, "off" = only yours. The game fills these icons itself, so they keep working in combat on Forever, and
-- an icon only shows while that debuff is up.
local function OtherMode()
    local db = DB()
    if db.otherDebuffs == nil then db.otherDebuffs = db.warDebuffs == false and "off" or "raid" end
    return db.otherDebuffs
end
-- the raid debuffs that show big from anyone (Sunder and Expose Armor first), and the ids of the small row
local function RaidSets()
    local R = CUI.RaidDebuffs
    if not (R and R.Sets) then return {}, nil end
    local big, small = R.Sets()
    return big, small
end

-- Crowd control gets its own larger icon beside the plate. The game knows which debuffs those are; the list is for
-- old spells it may not have marked (Polymorph, Sap, Shackle, Hibernate, Banish, fears, stuns, roots ...).
local CC_IDS = {}
for _, id in ipairs({ 118, 12824, 12825, 12826, 28271, 28272, 6770, 2070, 11297, 9484, 9485, 10955, 2637, 18657, 18658,
    710, 18647, 5782, 6213, 6215, 5484, 17928, 6358, 8122, 8124, 10888, 10890, 3355, 14308, 14309, 19386, 24132, 24133,
    19503, 2094, 1776, 1777, 8629, 11285, 11286, 408, 8643, 1833, 853, 5588, 5589, 10308, 20066, 2878, 5627, 10326,
    5211, 6798, 8983, 9005, 9823, 9827, 339, 1062, 5195, 5196, 9852, 9853, 12809, 20253, 20614, 20615, 7922, 5246, 20511,
    122, 865, 6131, 10230, 5530, 12798, 12355, 15269 }) do CC_IDS[id] = true end

--------------------------------------------------------------------------------
-- Cast bar
--------------------------------------------------------------------------------
local function CastOnUpdate(bar)
    local now = GetTime()
    local total = bar.endT - bar.startT
    if total <= 0 then return end
    local progress = bar.channel and (bar.endT - now) or (now - bar.startT)
    bar:SetMinMaxValues(0, total)
    bar:SetValue(max(0, min(total, progress)))
    if bar.time:IsShown() then bar.time:SetFormattedText("%.1f", max(0, bar.endT - now)) end
end

-- WoW Forever: a locked cast's time left, written by the game's own number (no math on it), ten times a second
local function LockedTimeOnUpdate(bar, elapsed)
    bar.tAcc = (bar.tAcc or 0) + elapsed
    if bar.tAcc < 0.1 then return end
    bar.tAcc = 0
    CysUICompat.LockedCastTime(bar.time, bar.lockedDur)
end

-- cast colored by your interrupt (Kick.lua): grey on cooldown, a tick where it comes ready, green when it is up
local function KickApply(bar, unit, info)
    local K = CUI.Kick
    if K and DB().kickCast ~= false then K.Apply(bar, unit, info) end
end

-- no cast: the bar goes away, unless it is still saying who interrupted it
local function NoCast(p)
    p.cast:SetScript("OnUpdate", nil)
    if not p.kicked then p.cast:Hide() end
end
local function EndKicked(p)
    p.kicked = nil
    p.cast.text:SetTextColor(1, 1, 1)
end

-- "Kicked: Name" in class color for a moment. In raids the game can lock who it was: the id then only goes from one
-- game function into the next, and the name straight into the text.
local KICKED_SECS = 1.5
local function ShowKicked(p, by)
    if DB().kickedBy == false or p.nameOnly or not DB().castBar or not UnitNameFromGUID then return end
    if not Secret(by) and (type(by) ~= "string" or by == "") then return end
    local ok, name = pcall(UnitNameFromGUID, by)
    if not ok or not (Secret(name) or (type(name) == "string" and name ~= "")) then return end
    local bar = p.cast
    if not pcall(bar.text.SetFormattedText, bar.text, "Kicked: %s", name) then return end
    bar.text:SetTextColor(1, 1, 1)
    pcall(function()
        local _, class = UnitClassFromGUID(by)
        local c = Secret(class) and C_ClassColor.GetClassColor(class) or RAID_CLASS_COLORS[class]
        bar.text:SetTextColor(c.r, c.g, c.b)
    end)
    if CUI.Kick then CUI.Kick.Clear(bar) end
    bar:SetScript("OnUpdate", nil)
    bar.time:SetText("")
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(1)
    bar:SetStatusBarColor(0.26, 0.26, 0.29)
    bar:Show()
    local mark = {}
    p.kicked = mark
    C_Timer.After(KICKED_SECS, function()
        if p.kicked ~= mark then return end
        EndKicked(p)
        bar:Hide()
    end)
end
ShowKicked = Guard("Nameplate interrupt name", ShowKicked)

local function UpdateCast(p)
    local bar = p.cast
    if CUI.Kick then CUI.Kick.Clear(bar) end
    if p.nameOnly or not DB().castBar then EndKicked(p); bar:Hide(); bar:SetScript("OnUpdate", nil); return end
    bar.time:SetShown(DB().castTime ~= false)
    if not p.kicked then bar.time:SetText("") end
    local unit = p.unit
    local name, _, texture, startMS, endMS = UnitCastingInfo(unit)
    local channel = false
    -- WoW Forever: other units' casts are locked, so the bar runs off the game's own cast timer
    local function Locked() return Secret(name) or Secret(startMS) or Secret(endMS) end
    if Locked() or (name == nil and CysUICompat.LockedCast(unit)) then
        local kind, lname, ltex, dur = CysUICompat.LockedCast(unit)
        bar:SetScript("OnUpdate", nil)
        if not kind then NoCast(p); return end
        EndKicked(p)
        bar.icon:SetTexture(ltex)
        bar.text:SetText(lname)
        if kind == "channel" then bar:SetStatusBarColor(0.3, 0.6, 1) else bar:SetStatusBarColor(T.accent[1], T.accent[2], T.accent[3]) end
        CysUICompat.RunLockedCastBar(bar, kind, dur)
        bar.lockedDur, bar.tAcc = dur, 1
        if dur and bar.time:IsShown() then bar:SetScript("OnUpdate", LockedTimeOnUpdate) end
        bar:Show()
        KickApply(bar, unit, { dur = dur, channel = kind == "channel" })
        return
    end
    if not name then
        name, _, texture, startMS, endMS = UnitChannelInfo(unit)
        if Locked() then NoCast(p); return end
        channel = name ~= nil
    end
    if name and startMS and endMS then
        EndKicked(p)
        bar.startT, bar.endT, bar.channel = startMS / 1000, endMS / 1000, channel
        bar.icon:SetTexture(texture)
        bar.text:SetText(name)
        if channel then bar:SetStatusBarColor(0.3, 0.6, 1) else bar:SetStatusBarColor(T.accent[1], T.accent[2], T.accent[3]) end
        bar:Show()
        bar:SetScript("OnUpdate", CastOnUpdate)
        CastOnUpdate(bar)
        KickApply(bar, unit, { startT = bar.startT, endT = bar.endT, channel = channel })
    else
        NoCast(p)
    end
end
UpdateCast = Guard("Nameplate cast bar", UpdateCast)

--------------------------------------------------------------------------------
-- Who a cast or channel is aimed at, under the cast bar: the fixated player of a boss that fixates. In raids the game
-- locks the name and even "is it me", so both only go where locked values may go: the name into the text, "is it me"
-- into the transparency of two layers (the name, or ON YOU with a red edge around the plate).
--------------------------------------------------------------------------------
local function MakeAim(p)
    local a = CreateFrame("Frame", nil, p)
    a:SetSize(10, 14)
    a:SetFrameLevel(p:GetFrameLevel() + 4)
    a.who = CreateFrame("Frame", nil, a)
    a.who:SetAllPoints(a)
    a.whoText = a.who:CreateFontString(nil, "OVERLAY")
    a.whoText:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "OUTLINE")
    a.whoText:SetPoint("TOP", a, "TOP", 0, 0)
    a.whoText:SetWordWrap(false)
    a.you = CreateFrame("Frame", nil, a)
    a.you:SetPoint("TOPLEFT", p, "TOPLEFT", -3, 3)
    a.you:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 3, -3)
    W.Border(a.you, 2, { 1, 0.2, 0.15, 1 }, "BORDER")
    a.youText = a.you:CreateFontString(nil, "OVERLAY")
    a.youText:SetFont(CysUICompat.Font(), CysUICompat.FontSize(14), "OUTLINE")
    a.youText:SetPoint("TOP", a, "TOP", 0, 0)
    a.youText:SetTextColor(1, 0.3, 0.22)
    a.youText:SetText("ON YOU")
    a:Hide()
    return a
end

local function UpdateAim(p, weakOnly)
    local a, F, unit = p.aim, CUI.Fixate, p.unit
    if weakOnly and not (a:IsShown() and a.weak) then return end
    a:Hide()
    local mode = DB().aimAt or "channel"
    -- alone, everything is aimed at you anyway
    if not F or not unit or mode == "off" or p.nameOnly or not IsInGroup() then return end
    if Ask(UnitCanAttack, "player", unit) == false then return end
    local kind, id = F.Now(unit)
    if not kind or (kind == "cast" and mode ~= "all" and F.Listed(id) ~= true) then return end
    local got, name, class, me, weak = F.Target(unit)
    if not got then return end
    a.weak = weak
    a.whoText:SetTextColor(1, 1, 1)
    if Secret(class) or class ~= nil then
        pcall(function()
            local c = C_ClassColor and C_ClassColor.GetClassColor and C_ClassColor.GetClassColor(class) or RAID_CLASS_COLORS[class]
            a.whoText:SetTextColor(c.r, c.g, c.b)
        end)
    end
    a.whoText:SetFormattedText("> %s", name)
    F.Alpha(a.who, me, 0, 1)
    F.Alpha(a.you, me, 1, 0)
    a:ClearAllPoints()
    a:SetPoint("TOP", DB().castBar and p.cast or p, "BOTTOM", 0, -5)
    a:Show()
end
UpdateAim = Guard("Nameplate cast target", UpdateAim)

--------------------------------------------------------------------------------
-- A plate
--------------------------------------------------------------------------------
-- Long names: "full" (default) = the whole name, the level right after it. The game does the placing, so it also works
-- for the locked names in dungeons and raids, which can't be measured or shortened ("Sandfury S...").
-- "short" = initials for the words in front where the name can be read; what is left always shows whole, "cut" = cut off at the level.
local function NameMode(db) return db.longNames or "full" end
local function PlaceName(p, full)
    if p.nameFull == full then return end
    p.nameFull = full
    p.name:ClearAllPoints()
    p.level:ClearAllPoints()
    p.name:SetPoint("BOTTOMLEFT", p, "TOPLEFT", 0, 3)
    if full then
        p.name:SetWidth(0) -- as wide as the name
        p.level:SetPoint("BOTTOMLEFT", p.name, "BOTTOMRIGHT", 5, 0)
    else
        p.level:SetPoint("BOTTOMRIGHT", p, "TOPRIGHT", 0, 3)
        p.name:SetPoint("BOTTOMRIGHT", p.level, "BOTTOMLEFT", -4, 0)
    end
    p.name:SetJustifyH("LEFT")
    p.level:Show()
end

-- the size of the name and the level, and how far above the bar the debuffs start so they stay clear of both
local TEXT = 11
local function Lift(db)
    local big = max(db.nameSize or TEXT, db.showLevel ~= false and db.levelSize or TEXT)
    return 18 + math.ceil(max(0, big - TEXT) * 1.25)
end

-- mobs that are fighting get a somewhat bigger plate and cast bar
local COMBAT_W, COMBAT_H = 8, 4
function NP:ApplySize(p)
    local db = DB()
    local width = db.width + (p.cysBig and COMBAT_W or 0)
    local height = db.height + (p.cysBig and COMBAT_H or 0)
    p.cysW = width
    p:SetSize(width, height)
    p.name:SetFont(CysUICompat.Font(), CysUICompat.FontSize(db.nameSize or TEXT), "OUTLINE")
    local room = 180 * max(1, (db.nameSize or TEXT) / TEXT)
    p.level:SetFont(CysUICompat.Font(), CysUICompat.FontSize(db.levelSize or TEXT), "OUTLINE")
    p.healthText:SetFont(CysUICompat.Font(), CysUICompat.FontSize(max(height - 3, 7)), "OUTLINE")
    -- health text on the right, clear of the execute line (or in the middle: setting "Health text position")
    p.healthText:ClearAllPoints()
    if db.healthPos == "middle" then p.healthText:SetPoint("CENTER", p, "CENTER", 0, 0)
    else p.healthText:SetPoint("RIGHT", p, "RIGHT", -4, 0) end
    p.shade:SetShown(db.shade ~= false)
    p.cast.shade:SetShown(db.shade ~= false)
    local ch = max(floor(height * 0.8), 8)
    p.cast:SetHeight(ch)
    p.cast.icon:SetSize(ch + 2, ch + 2)
    -- name on the left and level on the right above the bar, or both centred (the older look)
    p.name:ClearAllPoints()
    if p.nameOnly then
        -- friendly NPC: just the name, where the bar would be
        p.name:SetPoint("CENTER", p, "CENTER", 0, 0)
        p.name:SetWidth(room)
        p.name:SetJustifyH("CENTER")
        p.level:Hide()
    elseif db.nameStyle == "center" then
        p.name:SetPoint("BOTTOM", p, "TOP", 0, 3)
        p.name:SetWidth(room)
        p.name:SetJustifyH("CENTER")
        p.level:Hide()
    else
        p.nameFull = nil
        PlaceName(p, NameMode(db) ~= "cut")
    end
    -- the gold side marks stand a little off the bar, as tall as the bar plus a bit
    for _, m in ipairs(p.marks) do m:SetHeight(height + 6) end
    -- the execute mark sits at 20% of the health bar (the bar is the plate minus its 1 px border)
    p.exec:ClearAllPoints()
    local x = floor((width - 2) * EXECUTE_PCT + 0.5)
    p.exec:SetPoint("TOP", p.health, "TOPLEFT", x, 0)
    p.exec:SetPoint("BOTTOM", p.health, "BOTTOMLEFT", x, 0)
end

-- the soft shading of the unit frames: darker toward the bottom. It lies over the bar's fill and only follows its
-- size, so it works with any color and with locked health.
local function Shade(bar)
    local s = bar:CreateTexture(nil, "ARTWORK", nil, 2)
    s:SetTexture(FLAT)
    s:SetAllPoints(bar:GetStatusBarTexture())
    if not (CreateColor and s.SetGradient and pcall(s.SetGradient, s, "VERTICAL", CreateColor(0, 0, 0, 0.40), CreateColor(1, 1, 1, 0.08))) then
        s:SetAlpha(0)
    end
    return s
end

-- a thin gold bracket beside the plate: [ on the left, ] on the right
local function Bracket(p, parent, side)
    local m = CreateFrame("Frame", nil, parent)
    m:SetWidth(4)
    if side == "left" then m:SetPoint("RIGHT", p, "LEFT", -2, 0) else m:SetPoint("LEFT", p, "RIGHT", 2, 0) end
    local edge = side == "left" and "LEFT" or "RIGHT"
    local v = W.Texture(m, "OVERLAY", T.accent)
    v:SetPoint("TOP" .. edge, 0, 0); v:SetPoint("BOTTOM" .. edge, 0, 0); v:SetWidth(2)
    local t = W.Texture(m, "OVERLAY", T.accent)
    t:SetPoint("TOPLEFT", 0, 0); t:SetPoint("TOPRIGHT", 0, 0); t:SetHeight(2)
    local b = W.Texture(m, "OVERLAY", T.accent)
    b:SetPoint("BOTTOMLEFT", 0, 0); b:SetPoint("BOTTOMRIGHT", 0, 0); b:SetHeight(2)
    m.parts = { v, t, b }
    m:Hide()
    return m
end

local function CreatePlate(base)
    local p = CreateFrame("Frame", nil, base)
    p.base = base
    p:SetPoint("CENTER", base, "CENTER", 0, 0)
    p.border = W.Border(p, 1, { 0, 0, 0, 1 }, "BORDER")
    p.bg = W.Texture(p, "BACKGROUND", { 0, 0, 0, 0.7 })
    p.bg:SetAllPoints()

    p.health = CreateFrame("StatusBar", nil, p)
    p.health:SetStatusBarTexture(FLAT)
    p.health:SetPoint("TOPLEFT", 1, -1)
    p.health:SetPoint("BOTTOMRIGHT", -1, 1)
    p.shade = Shade(p.health)

    -- the target's gold edge: a second line around the plate's own border, 2 px together
    local te = CreateFrame("Frame", nil, p)
    te:SetPoint("TOPLEFT", -1, 1)
    te:SetPoint("BOTTOMRIGHT", 1, -1)
    te.edges = W.Border(te, 1, T.accent, "BORDER")
    te:Hide()
    p.targetEdge = te

    -- execute mark: a thin light line with a soft dark edge at 20% of the bar (over the fill, under the text)
    local ex = CreateFrame("Frame", nil, p.health)
    ex:SetFrameLevel(p.health:GetFrameLevel() + 2)
    ex:SetWidth(3)
    ex:SetPoint("TOP", p.health, "TOP", 0, 0)
    ex:SetPoint("BOTTOM", p.health, "BOTTOM", 0, 0)
    local edge = W.Texture(ex, "ARTWORK", { 0, 0, 0, 0.45 })
    edge:SetAllPoints()
    ex.line = W.Texture(ex, "OVERLAY", { 1, 1, 1, 0.95 })
    ex.line:SetPoint("TOPLEFT", 1, 0); ex.line:SetPoint("BOTTOMRIGHT", -1, 0)
    ex:Hide()
    p.exec = ex

    local overlay = CreateFrame("Frame", nil, p)
    overlay:SetAllPoints(p)
    overlay:SetFrameLevel(p:GetFrameLevel() + 3)
    p.healthText = overlay:CreateFontString(nil, "OVERLAY")
    p.healthText:SetPoint("CENTER", p, "CENTER", 0, 0)
    p.name = overlay:CreateFontString(nil, "OVERLAY")
    p.name:SetWordWrap(false)
    p.level = overlay:CreateFontString(nil, "OVERLAY")
    p.level:SetPoint("BOTTOMRIGHT", p, "TOPRIGHT", 0, 3)
    p.level:SetJustifyH("RIGHT")
    p.marks = { Bracket(p, overlay, "left"), Bracket(p, overlay, "right") }

    p.raid = overlay:CreateTexture(nil, "OVERLAY")
    p.raid:SetSize(16, 16)
    p.raid:SetPoint("RIGHT", p, "LEFT", -9, 0)
    p.raid:Hide()

    -- quest marker: a small sword to the right of the plate (see UpdateQuestMark)
    p.quest = overlay:CreateTexture(nil, "OVERLAY")
    p.quest:SetTexture("Interface\\CURSOR\\Attack")
    p.quest:SetSize(14, 14)
    p.quest:SetPoint("LEFT", p, "RIGHT", 8, 0)
    p.quest:Hide()

    -- cast bar tucked right under the plate
    p.cast = CreateFrame("StatusBar", nil, p)
    p.cast:SetStatusBarTexture(FLAT)
    p.cast:SetPoint("TOPLEFT", p, "BOTTOMLEFT", 0, -3)
    p.cast:SetPoint("TOPRIGHT", p, "BOTTOMRIGHT", 0, -3)
    p.cast.shade = Shade(p.cast)
    W.Texture(p.cast, "BACKGROUND", { 0, 0, 0, 0.7 }):SetAllPoints()
    W.Border(p.cast, 1, { 0, 0, 0, 1 }, "BORDER")
    p.cast.icon = p.cast:CreateTexture(nil, "ARTWORK")
    p.cast.icon:SetPoint("RIGHT", p.cast, "LEFT", -2, 0)
    p.cast.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    p.cast.text = p.cast:CreateFontString(nil, "OVERLAY")
    p.cast.text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(8), "OUTLINE")
    p.cast.text:SetPoint("LEFT", p.cast, "LEFT", 3, 0)
    p.cast.text:SetPoint("RIGHT", p.cast, "RIGHT", -24, 0)
    p.cast.text:SetJustifyH("LEFT")
    p.cast.text:SetWordWrap(false)
    p.cast.time = p.cast:CreateFontString(nil, "OVERLAY")
    p.cast.time:SetFont(CysUICompat.Font(), CysUICompat.FontSize(8), "OUTLINE")
    p.cast.time:SetPoint("RIGHT", p.cast, "RIGHT", -3, 0)
    p.cast.time:SetJustifyH("RIGHT")
    -- a thin white spark at the fill's edge (follows the bar's own fill, so it works on locked casts too)
    p.cast.spark = p.cast:CreateTexture(nil, "OVERLAY")
    p.cast.spark:SetColorTexture(1, 1, 1, 0.9)
    p.cast.spark:SetWidth(1)
    p.cast.spark:SetPoint("TOP", p.cast:GetStatusBarTexture(), "TOPRIGHT", 0, 0)
    p.cast.spark:SetPoint("BOTTOM", p.cast:GetStatusBarTexture(), "BOTTOMRIGHT", 0, 0)
    p.cast:Hide()
    p.aim = MakeAim(p)

    -- crowd control and the mob's own buffs, right of the plate (see MakeAuraBox); hidden on friendly units
    p.side = CreateFrame("Frame", nil, p)
    p.side:SetSize(1, 1)
    p.side:SetPoint("LEFT", p, "RIGHT", 8, 0)

    NP:ApplySize(p)

    p:SetScript("OnEvent", function(self, event, _, _, _, by)
        if event:find("^UNIT_SPELLCAST") then
            UpdateCast(self)
            if event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_CHANNEL_STOP" then ShowKicked(self, by) end
            UpdateAim(self)
            return
        end
        if event == "UNIT_TARGET" then UpdateAim(self, true) end
        -- health and threat ticks come often in combat; the debuff icons only need a redraw on aura changes
        self.cysSkipAuras = event ~= "UNIT_AURA" and event ~= "UNIT_FACTION" and event ~= "UNIT_NAME_UPDATE"
        NP:Update(self)
        self.cysSkipAuras = nil
    end)
    return p
end

-- Long names: shorten the leading words to initials until the name fits ("Wormwing Fledgling" -> "W. Fledgling").
-- The last word (or a name of one word) is never shortened: it runs past the bar instead of ending in "...".
-- Locked (secret) names on WoW Forever can't be measured or edited, so those show in full.
-- nil when the game locks the width (a locked name can still slip through as a plain string in combat)
local function TextWidth(fs)
    local ok, w
    if fs.GetUnboundedStringWidth then ok, w = pcall(fs.GetUnboundedStringWidth, fs)
    else ok, w = pcall(fs.GetStringWidth, fs) end
    if not ok or Secret(w) or type(w) ~= "number" then return nil end
    return w
end
local function FitName(fs, name, avail, size)
    fs:SetText(name)
    -- the game won't say how wide it is (in a fight): about half the letter size per letter
    local function Wide(text) return TextWidth(fs) or #text * size * 0.52 end
    if Secret(avail) or type(avail) ~= "number" or avail <= 0 then return name end
    if Wide(name) <= avail then return name end
    local words = {}
    for w in name:gmatch("%S+") do words[#words + 1] = w end
    for i = 1, #words - 1 do
        local first = words[i]:match("^[%z\1-\127\194-\244][\128-\191]*")
        if first and #words[i] > #first + 1 then words[i] = first .. "." end
        local short = table.concat(words, " ")
        fs:SetText(short)
        if Wide(short) <= avail then return short end
    end
    return table.concat(words, " ")
end

-- Returns an RGB color table for unit level difficulty relative to the player
local function GetLevelColor(unit)
    local unitLevel = Plain(UnitLevel(unit))
    if not unitLevel or unitLevel <= 0 then
        return { 0.8, 0.8, 0.8 } -- Boss / unknown
    end
    local playerLevel = UnitLevel("player") or 1
    local diff = unitLevel - playerLevel

    if diff >= 5 then
        return { 1.0, 0.1, 0.1 }   -- Red (+5 or higher)
    elseif diff >= 3 then
        return { 1.0, 0.5, 0.25 }  -- Orange (+3 to +4)
    elseif diff >= -2 then
        return { 1.0, 0.92, 0.0 }  -- Yellow (-2 to +2)
    else
        local greenRange = GetQuestGreenRange and GetQuestGreenRange() or 5
        if unitLevel <= (playerLevel - greenRange) then
            return { 0.6, 0.6, 0.6 } -- Grey
        end
        return { 0.2, 0.8, 0.2 }     -- Green
    end
end

-- Friendly NPCs (quest givers, vendors, guards you can't attack) don't need a health bar: just their name.
-- A locked answer counts as attackable, so a mob never loses its bar by mistake.
local function IsFriendlyNPC(unit)
    if IsPlayerUnit(unit) then return false end
    local ok, can = pcall(UnitCanAttack, "player", unit)
    if not ok or Secret(can) then return false end
    return not can
end

-- Friendly players you can't attack (setting "Friendly players" on the Nameplates page). Hidden plates still
-- exist, so addons that read nameplates (Manners and the like) keep finding those players.
-- A locked answer counts as not friendly, so an enemy plate never disappears by mistake.
local function IsFriendlyPlayer(unit)
    if not IsPlayerUnit(unit) or UnitIsUnit(unit, "player") then return false end
    local ok, can = pcall(UnitCanAttack, "player", unit)
    if not ok or Secret(can) then return false end
    return not can
end

-- invisible plates shouldn't catch your clicks either: friendly plates go click-through while they're hidden
function NP.ApplyFriendlyClicks()
    if not (C_NamePlate and C_NamePlate.SetNamePlateFriendlyClickThrough) then return end
    if InCombatLockdown() then NP.clickPending = true return end
    NP.clickPending = false
    local want = DB().friendlyPlayers == "hide"
    if want then
        pcall(C_NamePlate.SetNamePlateFriendlyClickThrough, true)
        NP.clickSet = true
    elseif NP.clickSet then -- only undo what we set
        pcall(C_NamePlate.SetNamePlateFriendlyClickThrough, false)
        NP.clickSet = nil
    end
end

local function SetNameOnly(p, on)
    on = on and true or false
    if p.nameOnly == on then return end
    p.nameOnly = on
    p.health:SetShown(not on)
    p.bg:SetShown(not on)
    p.healthText:SetShown(not on)
    for _, e in ipairs(p.border) do e:SetShown(not on) end
    if on then
        p.exec:Hide()
        for _, m in ipairs(p.marks) do m:Hide() end
        p.targetEdge:Hide()
        p.aim:Hide()
        p.cast:Hide()
        p.cast:SetScript("OnUpdate", nil)
    end
    NP:ApplySize(p) -- moves the name onto the bar's spot, or back above it
end

-- the quest sword sits right of the plate, or left of it while crowd control and buffs have the right side; the raid
-- marker makes room for it
local function PlaceMarks(p)
    local left = p.cysSideBox and true or false
    local shift = left and p.quest:IsShown() and (DB().questMarkSize or 14) + 3 or 0
    if p.cysMarksLeft == left and p.cysMarksShift == shift then return end
    p.cysMarksLeft, p.cysMarksShift = left, shift
    p.quest:ClearAllPoints()
    if left then p.quest:SetPoint("RIGHT", p, "LEFT", -8, 0) else p.quest:SetPoint("LEFT", p, "RIGHT", 8, 0) end
    p.raid:ClearAllPoints()
    p.raid:SetPoint("RIGHT", p, "LEFT", -9 - shift, 0)
end

local function UpdateRaidIcon(p, unit)
    local index = GetRaidTargetIndex and GetRaidTargetIndex(unit)
    if index and SetRaidTargetIconTexture then
        p.raid:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
        SetRaidTargetIconTexture(p.raid, index)
        p.raid:Show()
    else
        p.raid:Hide()
    end
end

local HOVER_EDGE, BLACK_EDGE = { 0.95, 0.95, 0.95, 1 }, { 0, 0, 0, 1 }

local function FadeAlpha(db, onTarget)
    if db.fadeOthers ~= false and not onTarget and UnitExists("target") then return (db.fadeAlpha or 70) / 100 end
    return 1
end

-- Out of reach: none of your class's spells reaches it. The first ones that answer yes end the search; when the game
-- answers nothing at all (spell not learned, no valid target) the plate doesn't fade.
local RANGE_SPELLS = {
    WARRIOR = { 100, 5246, 355, 20252 },     -- Charge, Intimidating Shout, Taunt, Intercept
    PALADIN = { 20271, 853, 879 },           -- Judgement, Hammer of Justice, Exorcism
    HUNTER = { 75, 3044, 2973 },             -- Auto Shot, Arcane Shot, Raptor Strike
    ROGUE = { 2764, 2094, 1752 },            -- Throw, Blind, Sinister Strike
    PRIEST = { 589, 585 },                   -- Shadow Word: Pain, Smite
    SHAMAN = { 403, 8042 },                  -- Lightning Bolt, Earth Shock
    MAGE = { 133, 116 },                     -- Fireball, Frostbolt
    WARLOCK = { 172, 686 },                  -- Corruption, Shadow Bolt
    DRUID = { 8921, 5176, 6795 },            -- Moonfire, Wrath, Growl
}
local NEAR_ITEM = 17626 -- a 10 yard item: closes the gap between melee range and the shortest Charge / shot
local rangeNames
local function OutOfReach(unit)
    if not (C_Spell and C_Spell.IsSpellInRange) then return false end
    if not rangeNames then
        rangeNames = {}
        for _, id in ipairs(RANGE_SPELLS[playerClass] or {}) do
            local ok, n = pcall(C_Spell.GetSpellName or GetSpellInfo, id) -- by name: the rank you know
            rangeNames[#rangeNames + 1] = ok and type(n) == "string" and n or id
        end
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, NEAR_ITEM) end
    end
    local said = false
    for _, n in ipairs(rangeNames) do
        local yes = Ask(C_Spell.IsSpellInRange, n, unit)
        if yes == true or yes == 1 then return false end
        if yes ~= nil then said = true end
    end
    if not said then return false end
    if C_Item and Ask(C_Item.IsItemInRange, NEAR_ITEM, unit) == true then return false end
    return true
end
NP.OutOfReach = OutOfReach
function NP.ForgetRange() rangeNames = nil end

-- how see-through a plate is: not your target, out of reach, and not in the fight you are in. Your target never fades.
local RANGE_ALPHA, IDLE_ALPHA = 0.65, 0.6
local function PlateAlpha(p, onTarget)
    local db = DB()
    local a = FadeAlpha(db, onTarget)
    if onTarget or p.cysCanHit == false then return a end
    if db.rangeFade and p.cysFar then a = a * RANGE_ALPHA end
    if db.idleFade and p.cysIdle then a = a * IDLE_ALPHA end
    return max(a, 0.25)
end
function NP.UpdateRange()
    local db = DB()
    if not (db.rangeFade or db.idleFade) then return end
    local fight = Ask(UnitAffectingCombat, "player") == true
    for _, p in pairs(NP.plates) do
        if p.unit and not p.nameOnly and not p.friendHidden then
            local can = p.cysCanHit ~= false
            local far = db.rangeFade and can and OutOfReach(p.unit) or false
            local idle = fight and can and Ask(UnitAffectingCombat, p.unit) == false
            if far ~= (p.cysFar or false) or idle ~= (p.cysIdle or false) then
                p.cysFar, p.cysIdle = far, idle
                p:SetAlpha(PlateAlpha(p, Ask(UnitIsUnit, p.unit, "target") and true or false))
            end
        end
    end
end

function NP:Update(p)
    local unit = p.unit
    if not (unit and UnitExists(unit)) then return end
    local db = DB()
    -- WoW Forever: addons can't read the mob's auras in combat. The game fills our aura container itself, or
    -- (without containers) its own debuff row stays visible (see ShowBlizzardAuras)
    if p.cysAuraBox then
        local want = db.myDebuffs and MaxMine(OtherMode() == "all") or 0
        if p.cysAuraCap ~= want then
            p.cysAuraCap = want
            CysUICompat.AuraContainerCap(p.cysAuraBox, "mine", want)
        end
    else
        local af = p.base and p.base.UnitFrame and p.base.UnitFrame.AurasFrame
        if af then pcall(af.SetAlpha, af, db.myDebuffs and 1 or 0) end
    end

    -- keep Blizzard's own plate art invisible
    if p.base.UnitFrame then p.base.UnitFrame:SetAlpha(0) end

    -- friendly players: hidden when picked (the plate stays for other addons, we just don't draw it)
    if db.friendlyPlayers == "hide" and IsFriendlyPlayer(unit) then
        p.friendHidden = true
        p.cast:Hide()
        p.cast:SetScript("OnUpdate", nil)
        p:Hide()
        return
    elseif p.friendHidden then
        p.friendHidden = nil
        p:Show()
    end

    -- friendly NPCs: name only (setting "Friendly NPCs" on the Nameplates page)
    local nameOnly = db.friendlyStyle ~= "full" and IsFriendlyNPC(unit)
    SetNameOnly(p, nameOnly)
    if nameOnly then
        p.side:Hide()
        if p.cysBig then p.cysBig = nil; NP:ApplySize(p) end
        p.name:SetText(UnitName(unit) or "")
        PaintColor(p.name, "SetTextColor", unit, BaseColor(unit))
        local onTarget = UnitIsUnit(unit, "target")
        if Secret(onTarget) then onTarget = false end
        p:SetScale(db.plateScale or 1)
        p:SetAlpha(FadeAlpha(db, onTarget))
        UpdateRaidIcon(p, unit)
        return
    end

    -- in the fight or not: size and fading
    local canHit = Ask(UnitCanAttack, "player", unit) ~= false -- a locked answer counts as yes
    local fighting = Ask(UnitAffectingCombat, unit)
    p.cysCanHit = canHit
    p.cysIdle = canHit and fighting == false and Ask(UnitAffectingCombat, "player") == true
    p.side:SetShown(canHit)
    local big = db.combatSize and canHit and fighting == true or nil
    if big ~= p.cysBig then p.cysBig = big; NP:ApplySize(p) end

    local cur, mx = UnitHealth(unit), UnitHealthMax(unit)
    -- WoW Forever: other units' health is locked. The bar can still show it; the percent text can't be worked out.
    local locked = Secret(cur) or Secret(mx)
    if locked then
        pcall(p.health.SetMinMaxValues, p.health, 0, mx)
        pcall(p.health.SetValue, p.health, cur)
    else
        p.health:SetMinMaxValues(0, max(mx, 1))
        p.health:SetValue(cur)
    end
    local r, g, b, calm = ThreatColor(unit)
    local mine = db.mobFirst or "warn" -- your own mob color: wins unless threat has something to warn about
    if not r or mine == "always" or (mine == "warn" and calm) then
        local mr, mg, mb = MobColor(p, unit)
        if mr then r, g, b = mr, mg, mb end
    end
    if not r then r, g, b = TypeColor(unit) end
    if r then p.health:SetStatusBarColor(r, g, b) else PaintColor(p.health, "SetStatusBarColor", unit, BaseColor(unit)) end

    -- health text: percent, value, both or none (older saves: healthText off = none)
    local hm = db.healthMode or (db.healthText == false and "none") or "percent"
    if hm == "none" then
        p.healthText:SetText("")
    elseif locked then
        -- WoW Forever: the game formats the locked numbers itself
        CysUICompat.LockedUnitText(p.healthText, unit, "health", hm == "both" and "valuepctplain" or hm)
    elseif mx > 0 then
        local pct = mx <= 100 and cur or floor(cur / mx * 100 + 0.5)
        local short = AbbreviateNumbers and AbbreviateNumbers(cur) or tostring(cur)
        if hm == "value" then p.healthText:SetText(short)
        elseif hm == "both" then p.healthText:SetText(format("%s  %d%%", short, pct))
        elseif hm == "percent1" then p.healthText:SetText(format("%.1f%%", cur / mx * 100))
        else p.healthText:SetText(format("%d%%", pct)) end
    else
        p.healthText:SetText("")
    end

    -- execute mark on enemies you can hit; it turns bright gold once the mob is in range (red vanished on red bars) (only where its health can be read)
    local attackable = UnitCanAttack("player", unit)
    if Secret(attackable) then attackable = true end
    local dead = UnitIsDeadOrGhost(unit)
    if Secret(dead) then dead = false end
    if hasExecute and db.executeMark ~= false and attackable and not dead then
        local inRange = not locked and mx > 0 and cur > 0 and cur / mx <= EXECUTE_PCT
        if inRange then p.exec.line:SetColorTexture(1, 0.85, 0.1, 1) else p.exec.line:SetColorTexture(1, 1, 1, 0.8) end
        p.exec:Show()
    else
        p.exec:Hide()
    end

    local name = UnitName(unit)
    if Secret(name) then
        -- WoW Forever: creature names are locked in instances; show the name as it is, without the level in front
        p.name:SetText(name)
        name = nil
    else
        name = name or ""
    end
    local split = db.nameStyle ~= "center"
    if split then
        -- level on the right in its difficulty color, a gold + for elites, Rare for rares, ?? for bosses
        local lt = ""
        if db.showLevel then
            local level = UnitLevel(unit)
            if Secret(level) then level = nil end
            local cls = UnitClassification and UnitClassification(unit)
            if Secret(cls) then cls = nil end
            if level and level > 0 then
                local lc = GetLevelColor(unit)
                lt = format("|cFF%02x%02x%02x%d|r", floor(lc[1] * 255 + 0.5), floor(lc[2] * 255 + 0.5), floor(lc[3] * 255 + 0.5), level)
            else
                lt = "|cFFFF4040??|r"
            end
            if cls == "elite" or cls == "rareelite" then lt = lt .. "|cFFFFD100+|r" end
            if cls == "rare" or cls == "rareelite" then lt = "|cFFC0C8D8Rare|r " .. lt end
        end
        p.level:SetText(lt)
    end
    local mode = NameMode(db)
    if split then PlaceName(p, mode ~= "cut") end
    if name and name ~= "" and (mode == "short" or (mode == "full" and not split)) then
        local avail = split and ((p.cysW or db.width) - 4 - (TextWidth(p.level) or 30)) or 156 * max(1, (db.nameSize or TEXT) / TEXT)
        name = FitName(p.name, name, avail, db.nameSize or TEXT)
    end
    if name and db.showLevel and not split then
        local level = Plain(UnitLevel(unit))
        if level and level > 0 then
            local lc = GetLevelColor(unit)
            local hex = format("%02x%02x%02x", math.floor(lc[1] * 255 + 0.5), math.floor(lc[2] * 255 + 0.5), math.floor(lc[3] * 255 + 0.5))
            name = format("|cFF%s%d|r %s", hex, level, name)
        else
            name = format("|cFFCCCCCC??|r %s", name)
        end
    end
    if name then p.name:SetText(name) end
    -- mob names are white (dark red on dark ground was hard to read); players keep their class color
    if db.nameColor == "reaction" or IsPlayerUnit(unit) then PaintColor(p.name, "SetTextColor", unit, BaseColor(unit))
    else p.name:SetTextColor(1, 1, 1) end

    -- the target gets a gold frame, gold side marks and a touch of extra size; other plates fade a little
    local onTarget = UnitIsUnit(unit, "target")
    if Secret(onTarget) then onTarget = false end
    local isTarget = db.targetHighlight and onTarget
    local hover = p.cysHover and not onTarget and db.mouseover ~= false
    W.SetBorder(p.border, isTarget and T.accent or hover and HOVER_EDGE or BLACK_EDGE)
    if isTarget then W.SetBorder(p.targetEdge.edges, T.accent) end
    local marks = onTarget and db.targetMarks == true
    p.targetEdge:SetShown(isTarget and not marks and true or false) -- with side marks a thin gold line is enough
    p:SetScale((db.plateScale or 1) * (isTarget and (db.targetSize or 105) / 100 or 1))
    for _, m in ipairs(p.marks) do
        if marks then for _, t in ipairs(m.parts) do t:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 1) end end
        m:SetShown(marks)
    end
    p:SetAlpha(PlateAlpha(p, onTarget))
    UpdateRaidIcon(p, unit)
end
NP.Update = Guard("Nameplates", NP.Update) -- WoW Forever: a locked value skips one update instead of erroring

-- The game fades its own plate in and out (distance, target, combat) by setting its alpha again and again,
-- which let its bar flash through under ours. Keep its alpha at zero for good.
-- Some of its pieces (the mouse-over highlight, the target border) ignore their parent's transparency, so every
-- frame, texture and text inside the game's plate is held at zero on its own as well.
local function Silence(obj, depth, keep)
    if not obj or depth > 5 or obj == keep then return end
    local first = not obj.cysSilenced
    obj.cysSilenced = true
    if obj.SetIgnoreParentAlpha then pcall(obj.SetIgnoreParentAlpha, obj, false) end
    if obj.SetAlpha and not first then pcall(obj.SetAlpha, obj, 0) end
    if obj.SetAlpha and first then
        pcall(obj.SetAlpha, obj, 0)
        local fixing = false
        pcall(hooksecurefunc, obj, "SetAlpha", function(self, a)
            if fixing or a == 0 then return end
            fixing = true
            self:SetAlpha(0)
            fixing = false
        end)
        if obj.SetIgnoreParentAlpha then
            pcall(hooksecurefunc, obj, "SetIgnoreParentAlpha", function(self, on)
                if on then self:SetIgnoreParentAlpha(false) end
            end)
        end
    end
    if obj.GetRegions then
        for _, r in ipairs({ obj:GetRegions() }) do Silence(r, depth + 1, keep) end
    end
    if obj.GetChildren then
        for _, c in ipairs({ obj:GetChildren() }) do Silence(c, depth + 1, keep) end
    end
end

-- WoW Forever: addons can't read other units' auras at all in combat ("Auras cannot be accessed when secret
-- while tainted"), but the game's own plate still draws your debuffs. So on Forever the game's debuff row is
-- left visible on top of our plate instead of being hidden with the rest (when containers are missing). Only its transparency is touched.
local function ForeverAuras(uf)
    if CysUICompat.HasAuraContainers() then return nil end -- containers draw our own
    return uf and uf.AurasFrame or nil
end

local function ShowBlizzardAuras(uf)
    local af = ForeverAuras(uf)
    if not af then return end
    if af.SetIgnoreParentAlpha then pcall(af.SetIgnoreParentAlpha, af, true) end
    pcall(af.SetAlpha, af, DB().myDebuffs and 1 or 0)
    if not af.cysAlphaHook then
        af.cysAlphaHook = true
        -- the game's plate fades its pieces; keep the debuff row at the switch's value
        local fixing = false
        pcall(hooksecurefunc, af, "SetAlpha", function(self, a)
            if fixing then return end
            local want = DB().myDebuffs and 1 or 0
            if a == want then return end
            fixing = true
            self:SetAlpha(want)
            fixing = false
        end)
    end
end

local function SilenceBlizzard(base)
    local uf = base.UnitFrame
    if not uf then return end
    Silence(uf, 0, ForeverAuras(uf))
    ShowBlizzardAuras(uf)
    if not uf.cysShowHook and uf.HookScript then
        uf.cysShowHook = true
        uf:HookScript("OnShow", function(self) self:SetAlpha(0) end)
    end
end

-- the main row: Sunder and Expose Armor (and whatever else is set to big) from anyone, each in its own spot, then all
-- your own debuffs. The small row holds the rest of what other players put on.
function NP.AuraGroups()
    local mode = OtherMode()
    local cc = DB().ccIcon
    local groups, listed = {}, {}
    if mode ~= "off" then
        for i, b in ipairs((RaidSets())) do
            local ids = {}
            for _, id in ipairs(b.ids) do ids[id] = true; listed[id] = true end
            groups[i] = { key = "big" .. i, filter = "HARMFUL", max = b.max, cand = { includeSpellIDs = ids }, sameLine = true }
        end
    end
    if cc then for id in pairs(CC_IDS) do listed[id] = true end end -- shown beside the plate instead
    groups[#groups + 1] = { key = "mine", filter = (mode == "all" and "HARMFUL" or "HARMFUL|PLAYER") .. (cc and "|!CROWD_CONTROL" or ""),
        max = MaxMine(mode == "all"), cand = next(listed) and { excludeSpellIDs = listed } or nil, sameLine = true }
    return groups
end

-- right of the plate: crowd control first, then the mob's buffs. "key" = buffs the game marks as important, ones that
-- can be dispelled or purged, and anything that lasts two minutes or less (enrages, shields).
function NP.SideGroups(size)
    local db, groups = DB(), {}
    local function Add(key, filter, n, cand, s) groups[#groups + 1] = { key = key, filter = filter, max = n, cand = cand, size = s, sameLine = true } end
    if db.ccIcon then
        local big = floor(size * 1.25 + 0.5)
        Add("cc", "HARMFUL|CROWD_CONTROL", 2, nil, big)
        Add("cclist", "HARMFUL|!CROWD_CONTROL", 1, { includeSpellIDs = CC_IDS }, big)
    end
    if db.mobBuffs == "all" then
        Add("buffs", "HELPFUL", 6)
    elseif db.mobBuffs == "key" then
        Add("buffs", "HELPFUL|IMPORTANT", 3)
        Add("purge", "HELPFUL|!IMPORTANT|DISPELLABLE", 2)
        Add("short", "HELPFUL|!IMPORTANT|!DISPELLABLE", 2, { maxDuration = 120 })
    end
    return groups
end

function NP.MakeAuraBox(p, unit)
    local db = DB()
    local size = db.debuffSize or 30
    local lift = Lift(db)
    local wide, timer = db.iconShape == "wide", db.bigTimers and 0.6 or 0.4
    -- a container is as wide as the icons in it, so hung by its middle the row stays centered
    local from, to = "BOTTOMLEFT", "TOPLEFT"
    if db.debuffAlign == "center" then from, to = "BOTTOM", "TOP" end
    p.cysAuraBox = CysUICompat.AuraContainer(p, unit, {
        point = { from, p, to, 0, lift },
        anchor = "BOTTOMLEFT", growV = "UP", size = size, gap = 2, noClicks = true, cornerCount = true, wide = wide, timerScale = timer,
        groups = NP.AuraGroups(),
    }) or false
    p.cysAuraCap = nil
    -- raid debuffs from everyone else ("!PLAYER" = not yours): a smaller row above yours (it keeps its spot, so the icons never jump around)
    local ids = OtherMode() == "raid" and select(2, RaidSets())
    if ids and next(ids) then
        local rs = max(10, floor(size * (db.otherPct or 85) / 100 + 0.5))
        p.cysRaidBox = CysUICompat.AuraContainer(p, unit, {
            point = { from, p, to, 0, lift + size + 3 },
            anchor = "BOTTOMLEFT", growV = "UP", size = rs, gap = 1, noClicks = true, cornerCount = true, wide = wide, timerScale = timer,
            groups = { { key = "raid", filter = "HARMFUL|!PLAYER", max = MAX_RAID, cand = { includeSpellIDs = ids } } },
        }) or false
    else
        p.cysRaidBox = false
    end
    local groups = NP.SideGroups(size)
    p.cysSideBox = #groups > 0 and CysUICompat.AuraContainer(p.side, unit, {
        point = { "LEFT", p.side, "LEFT", 0, 0 },
        anchor = "LEFT", size = size, gap = 2, noClicks = true, cornerCount = true, wide = wide, timerScale = timer,
        groups = groups,
    }) or false
    PlaceMarks(p)
end

-- the debuff icon size changed: rebuild the containers (they are built at one size)
function NP.RebuildAuras()
    for _, p in pairs(NP.plates) do
        for _, k in ipairs({ "cysAuraBox", "cysRaidBox", "cysSideBox" }) do
            local box = p[k]
            if box then
                pcall(box.SetEnabled, box, false)
                box:Hide()
            end
            p[k] = nil
        end
        if p.unit then NP.MakeAuraBox(p, p.unit) end
        if p.unit then NP:Update(p) end
    end
end

--------------------------------------------------------------------------------
-- Quest marker: a small sword beside the plate of a mob you still need for a quest - a kill objective or one
-- whose drops you are collecting. The game itself knows which mobs those are (it lists the quest in the mob's
-- tooltip), so this asks the game instead of matching names; a finished objective takes the sword away.
-- Asked when a plate appears and when the quest log changes. If the game won't say (locked mid-fight on
-- WoW Forever), the last answer stays.
--------------------------------------------------------------------------------
local LINE = Enum and Enum.TooltipDataLineType or {}
local LINE_OBJECTIVE, LINE_TITLE, LINE_PLAYER = LINE.QuestObjective or 8, LINE.QuestTitle or 17, LINE.QuestPlayer or 18
-- a group member's name line, cleaned: color codes, spaces and "-Realm" / " Realm" taken off
local function PlainName(text)
    if type(text) ~= "string" then return nil end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", ""):gsub("%s+$", "")
    return (text:match("^([^%-%s]+)") or text)
end
local function QuestNeededRaw(unit)
    if C_TooltipInfo and C_TooltipInfo.GetUnit then
        local data = C_TooltipInfo.GetUnit(unit)
        if type(data) == "table" and type(data.lines) == "table" then
            local me = UnitName("player")
            local mine, saw, need = true, false, false
            for _, line in ipairs(data.lines) do
                local kind = line.type
                if Secret(kind) then return nil end -- locked mid-fight: keep the last answer
                if kind == LINE_TITLE then
                    saw, mine = true, true
                elseif kind == LINE_PLAYER then
                    -- in a group the tooltip lists each member's progress under their name; only our own counts
                    local text = line.leftText
                    if Secret(text) then return nil end
                    mine = PlainName(text) == me
                elseif kind == LINE_OBJECTIVE then
                    saw = true
                    if mine and line.completed ~= true then need = true end
                end
            end
            if saw then return need end
            -- the game lists nothing for us on this mob: in a group the fallback below would answer for the
            -- whole party, so it is only asked when solo
            if IsInGroup and IsInGroup() then return false end
        end
    end
    if C_QuestLog and C_QuestLog.UnitIsRelatedToActiveQuest then
        return C_QuestLog.UnitIsRelatedToActiveQuest(unit) and true or false
    end
    return nil
end
-- Every mob of a kind has the same answer, so it is read once per kind and kept until the quest log changes. Reads go
-- through a queue, a few per frame: a pack coming into view or a quest update no longer reads every plate at once.
local questGen, questKnown, questQueue = 0, {}, {}
local QUEST_READS = 3
local function MobKind(unit)
    local guid = Ask(UnitGUID, unit)
    return type(guid) == "string" and guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)%-") or nil
end
local function PaintQuestMark(p)
    local size = DB().questMarkSize or 14
    p.quest:SetSize(size, size)
    p.quest:SetShown(DB().questMark ~= false and p.questNeed == true)
    PlaceMarks(p)
end
-- true when the answer is up to date without asking the game
local function KnownQuest(p)
    local known = questKnown[MobKind(p.unit) or ""]
    if known then p.questNeed = known.need end -- an old answer is shown until the new one is in
    PaintQuestMark(p)
    return known ~= nil and known.gen == questGen
end
local questWorker = CreateFrame("Frame")
questWorker:Hide()
questWorker:SetScript("OnUpdate", function(self)
    local reads = 0
    for p in pairs(questQueue) do
        if reads >= QUEST_READS then return end
        questQueue[p] = nil
        if p.unit and DB().questMark ~= false and not KnownQuest(p) then
            reads = reads + 1
            local ok, need = pcall(QuestNeededRaw, p.unit)
            if ok and need ~= nil and not Secret(need) then
                p.questNeed = need
                local kind = MobKind(p.unit)
                if kind then questKnown[kind] = { need = need, gen = questGen } end
            end
            PaintQuestMark(p)
        end
    end
    self:Hide()
end)
local function UpdateQuestMark(p)
    if not p.unit then return end
    if DB().questMark == false then PaintQuestMark(p) return end
    if not KnownQuest(p) then questQueue[p] = true; questWorker:Show() end
end
function NP.UpdateQuestMarks()
    questGen = questGen + 1
    for _, p in pairs(NP.plates) do if p.unit then UpdateQuestMark(p) end end
end

-- WoW Forever gives crates, boxes, ore and herb nodes (and other things you can click) a plate of their own when
-- soft targeting is on. Those aren't creatures: no plate of ours for them, so no health bar that isn't theirs.
local function NotACreature(unit)
    if UnitIsGameObject then
        local ok, v = pcall(UnitIsGameObject, unit)
        if ok and not Secret(v) and v then return true end
    end
    if UnitNameplateShowsWidgetsOnly then
        local ok, v = pcall(UnitNameplateShowsWidgetsOnly, unit)
        if ok and not Secret(v) and v then return true end
    end
    if not IsPlayerUnit(unit) then
        local ok, mx = pcall(UnitHealthMax, unit)
        if ok and type(mx) == "number" and not Secret(mx) and mx <= 0 then return true end
    end
    return false
end

-- Friendly NPC plates: "game" leaves the game's setting alone; "off" / "on" keep it that way, because other
-- addons (and some game changes) can flip it. Only written out of combat; checked again after zoning.
-- Name only also switches off the game's "full plate on whatever you could interact with": with that on, every NPC
-- you walk up to grows a plate with a health bar, even with friendly NPC plates off.
local INTERACT_CVAR = "SoftTargetNameplateInteract"
local NPC_CVARS = { "nameplateShowFriendlyNPCs", "nameplateShowFriendlyNpcs" }
function NP.ApplyFriendlyNPC()
    local want = DB().friendlyNPCs
    local plain = DB().friendlyStyle ~= "full"
    if want ~= "off" and want ~= "on" and not plain then return end
    if InCombatLockdown() then NP.npcPending = true return end
    NP.npcPending = false
    if plain then
        local cur = GetCVar and GetCVar(INTERACT_CVAR)
        if cur ~= nil and cur ~= "0" then pcall(SetCVar, INTERACT_CVAR, "0") end
    end
    if want ~= "off" and want ~= "on" then return end
    local v = want == "on" and "1" or "0"
    for _, cv in ipairs(NPC_CVARS) do
        local cur = GetCVar and GetCVar(cv)
        if cur ~= nil and cur ~= v then pcall(SetCVar, cv, v) end
    end
end

-- The game scales plates by itself: your target's up (nameplateSelectedScale) and everybody else's down with distance
-- (nameplateMinScale), so a target ended up far bigger than its neighbors whatever we did. All held at 1 while our
-- plates are on; the size plates had (db.plateScale) is ours to set, so only Target size makes a difference.
-- Can only be written out of combat.
local SCALE_CVARS = { "nameplateSelectedScale", "nameplateMinScale", "nameplateMaxScale" }
local isScaleCVar = {}
for _, cv in ipairs(SCALE_CVARS) do isScaleCVar[cv:lower()] = true end
function NP.ApplyGameScale()
    if InCombatLockdown() then return end -- again after the fight
    local db = DB()
    local low = GetCVar and tonumber(GetCVar("nameplateMinScale"))
    if not low then return end
    local first = not db.plateScale
    if first then db.plateScale = min(1, max(0.6, low)) end
    for _, cv in ipairs(SCALE_CVARS) do
        local cur = tonumber(GetCVar(cv))
        if cur and cur ~= 1 then pcall(SetCVar, cv, "1") end
    end
    if first then NP:ApplyAll() end
end

NP.skipped = {} -- plates left to the game (objects, widgets): unit -> true
function NP.CheckSkipped()
    for unit in pairs(NP.skipped) do
        if not UnitExists(unit) then NP.skipped[unit] = nil
        elseif not NotACreature(unit) then NP:Add(unit) return end -- the next one a moment later
    end
end

function NP:Add(unit)
    local base = C_NamePlate.GetNamePlateForUnit(unit)
    if not base then return end
    if NotACreature(unit) then
        NP.skipped[unit] = true -- asked again soon: a plate can arrive before the game knows what it is
        local old = self.plates[base]
        if old then
            old.unit = nil
            old:UnregisterAllEvents()
            old.cast:Hide()
            old.cast:SetScript("OnUpdate", nil)
            old:Hide()
        end
        return
    end
    NP.skipped[unit] = nil
    SilenceBlizzard(base)
    local p = self.plates[base]
    if not p then
        p = CreatePlate(base)
        self.plates[base] = p
    end
    p.unit = unit
    p.questNeed = nil
    p.mobColor = nil
    p.cysFar = nil
    p.kicked = nil
    p.cast.text:SetTextColor(1, 1, 1)
    -- WoW Forever: the game fills our debuff icons itself through an aura container (works in combat)
    if p.cysAuraBox == nil then
        NP.MakeAuraBox(p, unit)
    else
        CysUICompat.AuraContainerUnit(p.cysAuraBox, unit)
        if p.cysRaidBox then CysUICompat.AuraContainerUnit(p.cysRaidBox, unit) end
        if p.cysSideBox then CysUICompat.AuraContainerUnit(p.cysSideBox, unit) end
    end
    p:UnregisterAllEvents()
    for _, ev in ipairs(PLATE_EVENTS) do pcall(p.RegisterUnitEvent, p, ev, unit) end
    for _, ev in ipairs(CAST_EVENTS) do pcall(p.RegisterUnitEvent, p, ev, unit) end
    p:Show()
    self:Update(p)
    UpdateCast(p)
    UpdateAim(p)
    UpdateQuestMark(p)
end

function NP:Remove(unit)
    NP.skipped[unit] = nil
    for _, p in pairs(self.plates) do
        if p.unit == unit then
            if NP.hoverPlate == p then NP.hoverPlate = nil end
            p.cysHover = nil
            p.kicked = nil
            p.unit = nil
            p:UnregisterAllEvents()
            p.cast:Hide()
            p.cast:SetScript("OnUpdate", nil)
            p:Hide()
        end
    end
end

function NP:ApplyAll()
    NP.ApplyFriendlyNPC()
    NP.ApplyFriendlyClicks()
    for _, p in pairs(self.plates) do
        self:ApplySize(p)
        if p.unit then self:Update(p); UpdateAim(p) end
    end
end

-- The plate under your mouse gets a thin white edge (asked when the mouse-over unit changes, and a few times a
-- second while one is lit, so it goes out when the mouse leaves)
function NP.UpdateHover()
    local found
    if DB().mouseover ~= false and UnitExists("mouseover") then
        for _, p in pairs(NP.plates) do
            if p.unit and p:IsShown() and Ask(UnitIsUnit, p.unit, "mouseover") then found = p break end
        end
    end
    if found == NP.hoverPlate then return end
    local old = NP.hoverPlate
    NP.hoverPlate = found
    if old then old.cysHover = nil; if old.unit then NP:Update(old) end end
    if found then found.cysHover = true; NP:Update(found) end
end

function NP.Enable()
    -- one-time: threat coloring follows your role by itself unless you pick one
    if not DB().threatAuto then DB().threatAuto = true; DB().threat = "auto" end
    if (DB().plateLook or 0) < 2 then -- one-time (0.58.64): side marks and only a touch bigger, instead of a big target plate
        DB().plateLook = 2
        DB().targetMarks = true
        DB().targetSize = nil
    end
    if (DB().auraLook or 0) < 1 then -- one-time (0.58.67): bigger debuffs with a smaller time on them; a size you picked stays
        DB().auraLook = 1
        local s = DB().debuffSize
        if s == nil or s == 20 or s == 22 then DB().debuffSize = 30 end
        DB().bigTimers = false
    end
    NP.FillLook()
    pcall(NP.RefreshRole)
    pcall(NP.RefreshExecute)
    NP.RefreshPlace()
    if CUI.Fixate then CUI.Fixate.Start() end
    -- learning Execute / Hammer of Wrath (or a respec) turns the execute mark on without a reload
    local sb = CreateFrame("Frame")
    for _, ev in ipairs({ "SPELLS_CHANGED", "LEARNED_SPELL_IN_TAB", "PLAYER_LEVEL_UP" }) do pcall(sb.RegisterEvent, sb, ev) end
    sb:SetScript("OnEvent", function()
        local was = hasExecute
        pcall(NP.RefreshExecute)
        NP.ForgetRange()
        if was ~= hasExecute then NP:ApplyAll() end
    end)
    if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then
        CUI:Print("|cFFFF9F43Nameplates: this client has no nameplate API, so the module is idle.|r")
        return
    end
    NP.LoadMobs()
    local f = CreateFrame("Frame")
    f:RegisterEvent("NAME_PLATE_UNIT_ADDED")
    f:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
    f:RegisterEvent("PLAYER_TARGET_CHANGED")
    f:RegisterEvent("RAID_TARGET_UPDATE") -- a skull or other marker set or cleared: show it right away
    f:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
    f:RegisterEvent("PLAYER_REGEN_DISABLED")
    f:RegisterEvent("PLAYER_REGEN_ENABLED")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    C_Timer.NewTicker(0.2, function()
        if NP.hoverPlate then NP.UpdateHover() end
        if next(NP.skipped) then NP.CheckSkipped() end
        NP.UpdateRange()
    end)
    f:SetScript("OnEvent", function(_, event, unit)
        if event == "UPDATE_MOUSEOVER_UNIT" then
            NP.UpdateHover()
        elseif event == "NAME_PLATE_UNIT_ADDED" then
            NP:Add(unit)
        elseif event == "NAME_PLATE_UNIT_REMOVED" then
            NP:Remove(unit)
        else
            if event == "PLAYER_ENTERING_WORLD" then NP.RefreshPlace() end
            for _, p in pairs(NP.plates) do if p.unit then NP:Update(p) end end
        end
    end)
    -- friendly NPC plates: set again after zoning, after combat, and when something else changes the setting
    local npc = CreateFrame("Frame")
    for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_REGEN_ENABLED", "CVAR_UPDATE" }) do
        pcall(npc.RegisterEvent, npc, ev)
    end
    local npcQueued
    npc:SetScript("OnEvent", function(_, event, name)
        if event == "PLAYER_REGEN_ENABLED" and NP.clickPending then NP.ApplyFriendlyClicks() end
        if event == "PLAYER_ENTERING_WORLD" then NP.ApplyFriendlyClicks() end
        if event == "PLAYER_REGEN_ENABLED" then NP.ApplyGameScale() end
        if event == "PLAYER_REGEN_ENABLED" and not NP.npcPending then return end
        if event == "CVAR_UPDATE" and not (type(name) == "string" and (name:lower() == "nameplateshowfriendlynpcs"
            or name:lower() == INTERACT_CVAR:lower() or isScaleCVar[name:lower()])) then return end
        if npcQueued then return end
        npcQueued = true
        C_Timer.After(1.5, function() npcQueued = nil; NP.ApplyFriendlyNPC(); NP.ApplyGameScale() end) -- after other addons had their go
    end)
    -- quest log changes: ask again which mobs are still needed (many changes in one moment count as one)
    local q = CreateFrame("Frame")
    pcall(q.RegisterEvent, q, "QUEST_LOG_UPDATE")
    pcall(q.RegisterEvent, q, "QUEST_ACCEPTED")
    pcall(q.RegisterEvent, q, "QUEST_REMOVED")
    local queued
    q:SetScript("OnEvent", function()
        if queued then return end
        queued = true
        C_Timer.After(0.3, function() queued = nil; NP.UpdateQuestMarks() end)
    end)
    -- plates that already exist (after a /reload)
    if C_NamePlate.GetNamePlates then
        for _, base in ipairs(C_NamePlate.GetNamePlates()) do
            local unit = base.namePlateUnitToken or (base.UnitFrame and base.UnitFrame.unit)
            if unit then NP:Add(unit) end
        end
    end
end

CUI:RegisterModule({
    key = "nameplates",
    name = "Nameplates",
    addon = "CysUI",
    desc = "Flat nameplates: threat as the bar color (tank, co-tank, losing aggro, about to pull), your debuffs plus raid debuffs from anyone, interrupt-colored cast bars and a gold target frame.",
    onEnable = NP.Enable,
    open = function() CUI:OpenConfig("Nameplates") end,
})

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Nameplates", function(page)
    local db = DB()
    local width = 480
    -- older saves: fill in defaults that used to be set on first view
    if db.fadeOthers == nil then db.fadeOthers = true end
    if db.castTime == nil then db.castTime = true end
    if db.kickCast == nil then db.kickCast = true end
    if db.executeMark == nil then db.executeMark = true end
    if db.questMark == nil then db.questMark = true end
    if not db.healthMode then db.healthMode = db.healthText == false and "none" or "percent" end
    OtherMode()
    NP.FillLook()

    local y = -38
    local rows, style = {}, nil -- everything the style changes at once; its own dropdown follows single changes
    local function Row(w)
        rows[#rows + 1] = w
        return w
    end
    local function Done(after)
        if after then after() else NP:ApplyAll() end
        if style then style:Refresh() end
    end
    local function Section(title)
        y = y - 10
        W.Header(page, title, width):SetPoint("TOPLEFT", 0, y)
        y = y - 28
    end
    local function Check(label, key, after)
        local cb = W.Checkbox(page, label, function() return db[key] ~= false and db[key] ~= nil end,
            function(on) db[key] = on and true or false; Done(after) end)
        cb:SetPoint("TOPLEFT", 4, y)
        y = y - 26
        return Row(cb)
    end
    -- for switches that are ON unless turned off (nil = on)
    local function CheckOn(label, key, after)
        local cb = W.Checkbox(page, label, function() return db[key] ~= false end,
            function(on) db[key] = on and true or false; Done(after) end)
        cb:SetPoint("TOPLEFT", 4, y)
        y = y - 26
        return Row(cb)
    end
    local function Drop(label, opts, key, fallback, after, get, set)
        local lab = W.Text(page, 12, T.accent)
        lab:SetPoint("TOPLEFT", 24, y)
        lab:SetText(label)
        local dd = W.Dropdown(page, 230, opts, get or function() return db[key] or fallback end,
            set or function(v) db[key] = v; Done(after) end)
        dd:SetPoint("TOPLEFT", 24, y - 18)
        dd:Refresh()
        y = y - 50
        return Row(dd)
    end
    local function Step(label, get, set, lo, hi, step, suffix)
        local st = W.Stepper(page, label, get, set, lo, hi, step, suffix)
        st:SetPoint("TOPLEFT", 4, y)
        y = y - 30
        return Row(st)
    end

    local function Rebuild() NP.RebuildAuras() end

    Section("Style")
    style = Drop("Nameplate style", function()
        local o = { { "raid", "Raid: buffs, crowd control, mob types" }, { "clean", "Clean: fewer things on the plate" } }
        if NP.Look() == "custom" then o[3] = { "custom", "Custom: your own mix" } end
        return o
    end, nil, nil, nil, NP.Look, function(v)
        NP.SetLook(v)
        for _, w in ipairs(rows) do w:Refresh() end
    end)

    Section("Threat")
    -- the colors of the role in use, as little bars (the same colors as ThreatColor)
    local legend = CreateFrame("Frame", nil, page)
    legend:SetSize(W.SETTINGS_W, 18)
    legend.parts = {}
    for i = 1, 4 do
        local p = { bar = W.Texture(legend, "ARTWORK", { 1, 1, 1 }), text = W.Text(legend, 12, W.GREY) }
        p.bar:SetSize(18, 6)
        if i == 1 then p.bar:SetPoint("LEFT", 0, 0) else p.bar:SetPoint("LEFT", legend.parts[i - 1].text, "RIGHT", 18, 0) end
        p.text:SetPoint("LEFT", p.bar, "RIGHT", 6, 0)
        legend.parts[i] = p
    end
    local COLORS = {
        tank = { { "You hold it", 0.3, 0.85, 0.4 }, { "Losing it", 1, 0.82, 0.2 }, { "Other tank has it", 0.25, 0.55, 1 }, { "Loose", 1, 0.5, 0 } },
        dps = { { "About to pull", 1, 0.82, 0.2 }, { "It's on you", 1, 0.45, 0.05 } },
    }
    local status = W.Text(page, 12, T.text)
    status:SetJustifyH("LEFT")
    local function Describe()
        NP.RefreshRole()
        local m = db.threat or "auto"
        local role = m == "auto" and (NP.autoRole or "dps") or m
        local list = COLORS[role == "tank" and "tank" or "dps"]
        legend:SetShown(m ~= "off")
        for i, p in ipairs(legend.parts) do
            local c = list[i]
            p.bar:SetShown(c ~= nil)
            p.text:SetShown(c ~= nil)
            if c then
                p.bar:SetColorTexture(c[2], c[3], c[4], 1)
                p.text:SetText(c[1])
            end
        end
        if m == "off" then status:SetText("Plates keep their class and reaction colors.")
        elseif m == "auto" then
            status:SetText("Right now: |cFFFFD100" .. (role == "tank" and "Tank" or "Damage / Healer") .. "|r (" .. (NP.autoWhy or "")
                .. "). Auto goes by your group role. Alone it reads Defensive Stance, Bear Form, Rockbiter or a Protection build.")
        elseif role == "tank" then status:SetText("Always the tank colors.")
        else status:SetText("Always the damage colors, in a group or with a pet.") end
    end
    Drop("Threat coloring (the whole bar)", {
        { "auto", "Auto: follow my role" }, { "tank", "Tank" }, { "dps", "Damage / Healer" }, { "off", "Off" },
    }, "threat", "auto", function() Describe(); NP:ApplyAll() end)
    legend:SetPoint("TOPLEFT", 4, y)
    y = y - 22
    status:SetPoint("TOPLEFT", 4, y)
    status:SetWidth(width)
    y = y - 34
    CheckOn("Tank: yellow when you are losing the mob", "losingWarn")
    CheckOn("Tank: blue when another tank holds the mob", "coTank")
    CheckOn("Damage: yellow when you are about to pull", "pullWarn")
    Describe()
    Drop("Color mobs by type (threat colors come first)", {
        { "instance", "In dungeons and raids" }, { "always", "Everywhere" }, { "off", "Off" },
    }, "typeColors", "instance")
    local types, last = CreateFrame("Frame", nil, page), nil
    types:SetSize(W.SETTINGS_W, 18)
    types:SetPoint("TOPLEFT", 4, y)
    for _, t in ipairs({ { "Boss", "boss" }, { "Strong mob", "strong" }, { "Caster", "caster" } }) do
        local bar, text = W.Texture(types, "ARTWORK", NP.TYPE_COLORS[t[2]]), W.Text(types, 12, W.GREY)
        bar:SetSize(18, 6)
        if last then bar:SetPoint("LEFT", last, "RIGHT", 18, 0) else bar:SetPoint("LEFT", 0, 0) end
        text:SetPoint("LEFT", bar, "RIGHT", 6, 0)
        text:SetText(t[1])
        last = text
    end
    y = y - 26

    Section("My mob colors")
    local add = W.Button(page, 150, 22, "Add my target", true)
    add:SetPoint("TOPLEFT", 4, y)
    local say = W.Text(page, 12, W.GREY)
    say:SetPoint("LEFT", add, "RIGHT", 12, 0)
    y = y - 34
    local mobs = CreateFrame("Frame", nil, page)
    mobs:SetPoint("TOPLEFT", 4, y)
    mobs:SetSize(width, 26)
    mobs.rows = {}
    local function PaintMobs(note)
        local list = db.mobColors or {}
        for i = 1, max(#list, #mobs.rows) do
            local r, m = mobs.rows[i], list[i]
            if not r then
                r = CreateFrame("Frame", nil, mobs)
                r:SetSize(width, 24)
                r:SetPoint("TOPLEFT", 0, -(i - 1) * 28)
                r.bar = W.Texture(r, "ARTWORK", { 1, 1, 1 })
                r.bar:SetSize(18, 6)
                r.bar:SetPoint("LEFT", 0, 0)
                r.name = W.Text(r, 12, T.text)
                r.name:SetPoint("LEFT", 28, 0)
                r.name:SetWidth(210)
                r.name:SetWordWrap(false)
                local opts = {}
                for k, c in ipairs(NP.MOB_COLORS) do opts[k] = { c[1], c[2] } end
                r.dd = W.Dropdown(r, 130, opts, function() local e = (db.mobColors or {})[i]; return e and e.c or "pink" end,
                    function(v) local e = (db.mobColors or {})[i]; if e then NP.SetMob(e.name, v); mobs.Paint() end end)
                r.dd:SetPoint("LEFT", 250, 0)
                r.x = CreateFrame("Button", nil, r)
                r.x:SetSize(20, 20)
                r.x:SetPoint("LEFT", r.dd, "RIGHT", 8, 0)
                r.x.text = W.CloseGlyph(r.x, T.dim, true)
                r.x:SetScript("OnClick", function() NP.RemoveMob(i); mobs.Paint() end)
                mobs.rows[i] = r
            end
            r:SetShown(m ~= nil)
            if m then
                local c = NP.MOB_COLORS[1]
                for _, k in ipairs(NP.MOB_COLORS) do if k[1] == m.c then c = k end end
                r.bar:SetColorTexture(c[3], c[4], c[5], 1)
                r.name:SetText(m.name)
                r.dd:Refresh()
            end
        end
        mobs:SetHeight(max(1, #list) * 28)
        say:SetText(note or (#list == 0 and "Target a mob and press this, or type /cysmob and its name." or ""))
    end
    mobs.Paint = PaintMobs
    add:SetScript("OnClick", function()
        local ok, got = NP.AddTargetMob()
        PaintMobs(ok and (got.name .. " is on the list.") or got)
    end)
    PaintMobs()
    NP.PaintMobs = PaintMobs
    y = y - max(1, #(db.mobColors or {})) * 28 - 6
    Drop("My color or the threat color", {
        { "warn", "Mine, unless threat has a warning" }, { "always", "Always mine" }, { "threat", "Threat colors first" },
    }, "mobFirst", "warn")

    Section("Debuffs")
    Check("Show my debuffs on the mob", "myDebuffs")
    Drop("Other players' debuffs", {
        { "raid", "Raid debuffs (Sunder, curses, Judgements...)" }, { "all", "Every debuff from everyone" }, { "off", "Off: only mine" },
    }, "otherDebuffs", "raid", function() NP.RebuildAuras() end)
    local R = CUI.RaidDebuffs
    if R and R.Sets then
        local head = W.Text(page, 12, T.accent)
        head:SetPoint("TOPLEFT", 24, y)
        head:SetText("Raid debuffs from anyone (nameplates, target and boss frames)")
        y = y - 20
        for _, g in ipairs(R.BIG) do
            local lab = W.Text(page, 12, T.text)
            lab:SetPoint("TOPLEFT", 24, y - 5)
            lab:SetText(g.label)
            local dd = W.Dropdown(page, 170, { { "big", "Big, with mine" }, { "small", "Small row" }, { "off", "Off: only mine" } },
                function() return R.Share(g.key) end, function(v)
                    R.SetShare(g.key, v)
                    NP.RebuildAuras()
                    if CUI.UnitFrames and CUI.UnitFrames.RebuildAuras then CUI.UnitFrames.RebuildAuras() end
                    if CUI.BossFrames and CUI.BossFrames.RebuildAuras then CUI.BossFrames.RebuildAuras() end
                end)
            dd:SetPoint("TOPLEFT", 262, y)
            dd:Refresh()
            y = y - 28
        end
        y = y - 8
    end
    Step("Debuff icon size", function() return db.debuffSize or 30 end,
        function(v) db.debuffSize = v; NP.RebuildAuras() end, 12, 48, 2, " px")
    Step("Other players' icons, compared to mine", function() return db.otherPct or 85 end,
        function(v) db.otherPct = v; Done(Rebuild) end, 50, 100, 5, " %")
    Step("Most debuffs of mine at once", function() return db.debuffMax or 8 end,
        function(v) db.debuffMax = v; Done(Rebuild) end, 3, 12, 1)
    Drop("Debuff rows", { { "center", "Centered over the plate" }, { "left", "From the left edge" } }, "debuffAlign", "center", Rebuild)
    Drop("Icon shape", { { "square", "Square" }, { "wide", "Wide" } }, "iconShape", "square", Rebuild)
    Check("Larger time left on the icons", "bigTimers", Rebuild)

    Section("Beside the plate")
    Check("Crowd control as its own larger icon", "ccIcon", Rebuild)
    Drop("Buffs on the mob", {
        { "key", "Important ones: enrages, shields, short buffs" }, { "all", "Every buff" }, { "off", "Off" },
    }, "mobBuffs", "key", Rebuild)

    Section("Casts")
    Check("Show a small cast bar", "castBar")
    Check("Show the time left on casts", "castTime")
    Check("Color casts by my interrupt (green when ready)", "kickCast")
    Check("Say who interrupted it", "kickedBy")
    Drop("Who it is aimed at, under the cast bar (in a group)", {
        { "channel", "Fixates and channels" }, { "all", "Every cast" }, { "off", "Off" },
    }, "aimAt", "channel")

    Section("Target and mouse")
    Check("Gold frame and extra size for your target", "targetHighlight")
    Step("Target size", function() return db.targetSize or 105 end,
        function(v) db.targetSize = v; NP:ApplyAll() end, 100, 160, 5, " %")
    Check("Gold side marks on your target", "targetMarks")
    CheckOn("White edge on the plate under the mouse", "mouseover", function() NP.UpdateHover(); NP:ApplyAll() end)
    Check("Fade the other plates while you have a target", "fadeOthers")
    Step("Faded plates", function() return db.fadeAlpha or 70 end,
        function(v) db.fadeAlpha = v; NP:ApplyAll() end, 20, 100, 5, " %")
    Check("Fade enemies out of my reach", "rangeFade", function() NP.UpdateRange(); NP:ApplyAll() end)
    Check("Fade enemies that aren't in the fight while I am", "idleFade")

    Section("Look")
    Step("Name size", function() return db.nameSize or TEXT end,
        function(v) db.nameSize = v; NP:ApplyAll(); NP.RebuildAuras() end, 8, 24, 1, " px")
    Step("Level size", function() return db.levelSize or TEXT end,
        function(v) db.levelSize = v; NP:ApplyAll(); NP.RebuildAuras() end, 8, 24, 1, " px")
    Check("Show the level", "showLevel", function() NP:ApplyAll(); NP.RebuildAuras() end)
    Check("Class colors for players", "classColors")
    Drop("Health text on the bar", { { "percent", "Percent" }, { "percent1", "Percent with one decimal" }, { "value", "Value" }, { "both", "Value and percent" }, { "none", "None" } },
        "healthMode", "percent")
    Drop("Health text position", { { "right", "Right side" }, { "middle", "Middle" } }, "healthPos", "right")
    Drop("Mob names", { { "white", "White" }, { "reaction", "Red, yellow or green" } }, "nameColor", "white")
    CheckOn("Soft shading on the bars, like the unit frames", "shade")
    Drop("Name and level above the bar", { { "split", "Name left, level right" }, { "center", "Centered" } }, "nameStyle", "split")
    Drop("Long names", { { "full", "Full name" }, { "short", "Shorten to initials" }, { "cut", "Cut off" } }, "longNames", "full")
    Step("Plate width", function() return db.width end, function(v) db.width = v; NP:ApplyAll() end, 60, 220, 4)
    Step("Plate height", function() return db.height end, function(v) db.height = v; NP:ApplyAll() end, 4, 24, 1)
    Check("Bigger plates for mobs in combat", "combatSize")

    Section("Extras")
    Check("Execute mark at 20% (Execute, Hammer of Wrath)", "executeMark")
    Check("Sword beside mobs I still need for a quest", "questMark", function() NP.UpdateQuestMarks() end)
    Step("Quest sword size", function() return db.questMarkSize or 14 end,
        function(v) db.questMarkSize = v; NP.UpdateQuestMarks() end, 8, 28, 2, " px")
    Drop("Friendly NPC plates", { { "game", "Game setting" }, { "off", "Always off" }, { "on", "Always on" } }, "friendlyNPCs", "game",
        function() NP.ApplyFriendlyNPC(); NP:ApplyAll() end)
    Drop("Friendly NPCs (ones you can't attack)", { { "name", "Name only" }, { "full", "Full plate with health" } }, "friendlyStyle", "name",
        function() NP.ApplyFriendlyNPC(); NP:ApplyAll() end)
    Drop("Friendly players", { { "show", "Show" }, { "hide", "Hide (addons still see them)" } }, "friendlyPlayers", "show")

    local note = W.Text(page, 11, T.desc)
    note:SetPoint("TOPLEFT", 4, y - 8)
    note:SetWidth(width)
    note:SetJustifyH("LEFT")
    note:SetSpacing(3)
    note:SetText("The game still decides which plates exist and where they sit (V and Shift+V toggle enemy and friendly "
        .. "plates; the game's Interface options control stacking and distance). Untick Nameplates under Modules and "
        .. "reload to go back to Blizzard's.")
    page.contentHeight = -y + 60
end)

SLASH_CYSMOB1 = "/cysmob"
SlashCmdList.CYSMOB = function(msg)
    local ok, got
    if strtrim(msg or "") == "" then ok, got = NP.AddTargetMob() else ok, got = NP.SetMob(strtrim(msg)) end
    if ok then
        for _, c in ipairs(NP.MOB_COLORS) do
            if c[1] == got.c then CUI:Print("Nameplates: " .. got.name .. " is now " .. c[2]:lower() .. ". Change it on the Nameplates page.") end
        end
    else CUI:Print("Nameplates: " .. got) end
    if NP.PaintMobs then NP.PaintMobs() end
end
