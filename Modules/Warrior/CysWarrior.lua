--------------------------------------------------------------------------------
-- Cys's Warrior - warrior-only helpers (plus a Battle Shout reminder for the other classes, at the bottom)
--   * "BATTLE SHOUT MISSING" alert when you don't have the buff (move it in layout mode)
--   * Overpower alert: icon + countdown when a mob dodges, "> Battle Stance" while you're in another stance
-- Debuff tracking (Sunder, Thunder Clap...) lives in Cys's Raid Debuffs, which works for every class.
-- Switch it off on the Battle Shout page of /cui (Class > Warrior), or the whole module under Modules.
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "warrior", name = "Cys's Warrior", class = "WARRIOR",
    desc = "Warrior only: a Battle Shout missing alert (hidden in towns by default) and an Overpower alert that tells you to swap to Battle Stance when a mob dodges. Debuff tracking is in Cys's Raid Debuffs.",
    open = function() CysUI:OpenConfig("Battle Shout") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T
local floor, max, min = math.floor, math.max, math.min

CysUIDB.warrior = CysUIDB.warrior or {}
local db = CysUIDB.warrior
local DEFAULTS = { shout = true, shoutGroupOnly = false, shoutHideResting = true, shoutCombatOnly = false }
for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end

local function SpellName(id, fallback)
    local n = GetSpellInfo and GetSpellInfo(id)
    return n or fallback
end

--------------------------------------------------------------------------------
-- Battle Shout missing
--------------------------------------------------------------------------------
local BATTLE_SHOUT = SpellName(6673, "Battle Shout")

local alert = CreateFrame("Frame", "CysWarriorShoutAlert", UIParent)
alert:SetSize(360, 40)
alert.text = alert:CreateFontString(nil, "OVERLAY")
alert.text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(28), "OUTLINE")
alert.text:SetPoint("CENTER")
alert.text:SetTextColor(1, 0.35, 0.25)
alert.text:SetText("BATTLE SHOUT MISSING")
alert:Hide()
CUI:RegisterMovable(alert, "warriorshout", "Battle Shout Alert", { point = "CENTER", x = 0, y = 220 })

-- every rank of Battle Shout: the first rank's ID stops counting once a higher rank replaces it
local SHOUT_RANKS = { 6673, 5242, 6192, 11549, 11550, 11551, 25289 }
local function ShoutKnown()
    local book = C_SpellBook
    for _, id in ipairs(SHOUT_RANKS) do
        if IsPlayerSpell and IsPlayerSpell(id) then return true end
        if IsSpellKnown and IsSpellKnown(id) then return true end
        -- WoW Forever: the old "do I know this spell" calls are gone; the spell book answers instead
        if book and book.IsSpellKnown and book.IsSpellKnown(id) then return true end
        if book and book.IsSpellKnownOrInSpellBook and book.IsSpellKnownOrInSpellBook(id) then return true end
    end
    -- last resort: the spell book knows the name
    if GetSpellInfo and GetSpellInfo(BATTLE_SHOUT) and GetSpellCooldown and GetSpellCooldown(BATTLE_SHOUT) then return true end
    return false
end

local SHOUT_ID = {}
for _, id in ipairs(SHOUT_RANKS) do SHOUT_ID[id] = true end

local function OtherWarrior()
    if not (IsInGroup and IsInGroup()) then return false end
    local raid = IsInRaid and IsInRaid()
    for i = 1, raid and 40 or 4 do
        local u = (raid and "raid" or "party") .. i
        if UnitExists(u) and not UnitIsUnit(u, "player") and select(2, UnitClass(u)) == "WARRIOR" then return true end
    end
    return false
end

-- Is Battle Shout missing? On WoW Forever the game hides most buffs from addons in combat, and a hidden buff
-- looks exactly like a missing one, so the alert used to come up in fights with the shout still running.
-- Now a real answer is used whenever the game gives one. When it won't say, the alert goes by what is known:
--   * the shout was missing at the last real look and you have not cast it since -> still missing
--   * you had it or cast it -> it counts as up until its own duration runs out (measured from the buff out of
--     combat, so talents that lengthen it are included). With another Warrior in the group the countdown is not
--     trusted (their shout replaces yours), so nothing shows rather than a wrong alert.
local known, lastDur, expires
local UpdateAlert
local function ShoutMissing()
    local has, a = CysUICompat.PlayerBuff(BATTLE_SHOUT, SHOUT_RANKS)
    if has ~= nil then
        known = has
        expires = nil
        if has and a then
            local d, e = CysUICompat.Plain(a.duration), CysUICompat.Plain(a.expirationTime)
            if d and d > 0 then lastDur = d end
            if e and e > 0 then expires = e end
        end
        return not has
    end
    if known == false then return true end
    if known and expires and GetTime() > expires and not OtherWarrior() then return true end
    return false
end

local function ShoutCast(spellID)
    if not (spellID and SHOUT_ID[CysUICompat.Plain(spellID) or 0]) then return end
    known = true
    local d = lastDur or 120
    expires = GetTime() + d
    C_Timer.After(d + 0.3, function() UpdateAlert() end) -- look again the moment it should have run out
end

function UpdateAlert()
    local missing = ShoutMissing() -- read every time, so the last real answer stays fresh
    local show = db.shout and ShoutKnown() and not UnitIsDeadOrGhost("player")
        and not (IsMounted and IsMounted()) and not (UnitOnTaxi and UnitOnTaxi("player"))
        and not (UnitInVehicle and UnitInVehicle("player"))
        and (not db.shoutGroupOnly or (IsInGroup and IsInGroup()))
        and not (db.shoutHideResting and IsResting and IsResting())
        and (not db.shoutCombatOnly or (InCombatLockdown and InCombatLockdown()))
        and missing
    alert:SetShown(show and true or false)
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "SPELLS_CHANGED",
                     "GROUP_ROSTER_UPDATE", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED", "PLAYER_UPDATE_RESTING",
                     "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
pcall(ev.RegisterUnitEvent, ev, "UNIT_AURA", "player")
pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_SUCCEEDED", "player")
ev:SetScript("OnEvent", function(_, event, _, _, spellID)
    if event == "UNIT_SPELLCAST_SUCCEEDED" then ShoutCast(spellID) end
    UpdateAlert()
end)
UpdateAlert()

CUI.WarriorRefresh = UpdateAlert -- the settings page (below, built for every class) calls this

-- /cui shout: why the alert is or isn't showing right now, one line per reason
CUI.ShoutProbe = function()
    local function YN(v) if v == nil then return "can't tell" end return v and "yes" or "no" end
    local has = CysUICompat.PlayerBuff(BATTLE_SHOUT, SHOUT_RANKS)
    UpdateAlert()
    CUI:Print("Battle Shout check - switch on: " .. YN(db.shout) .. ", spell known: " .. YN(ShoutKnown())
        .. ", buff on you: " .. YN(has) .. ", last real answer: " .. YN(known)
        .. ", buffs locked: " .. YN(CysUICompat.AurasLocked()) .. ", in combat: " .. YN(InCombatLockdown()))
    CUI:Print("resting: " .. YN(IsResting and IsResting()) .. " (hidden while resting: " .. YN(db.shoutHideResting)
        .. "), only in group: " .. YN(db.shoutGroupOnly) .. ", only in combat: " .. YN(db.shoutCombatOnly)
        .. ", mounted: " .. YN(IsMounted and IsMounted()) .. ", alert showing: " .. YN(alert:IsShown()))
end

--------------------------------------------------------------------------------
-- Overpower alert
-- Overpower can only be cast in Battle Stance, so in Berserker (Fury) or Defensive Stance the action button
-- never lights up and the opening goes by unseen. This shows the Overpower icon with the seconds left, and
-- "OVERPOWER > Battle Stance" when you are in another stance, so you know it's worth swapping.
--
-- How the opening is found (WoW Forever gives addons no combat log):
--   * main signal: a Warrior's hidden combo point. It goes up when a mob dodges you and stays for 5 seconds;
--     Overpower uses it up. Up = new opening (each dodge restarts the 5 s), back to 0 = opening over.
--   * if the game ever hides that number: the target dodging (UNIT_COMBAT), and Overpower turning usable
--     while you are in Battle Stance, each start a 5 second opening instead.
--------------------------------------------------------------------------------
local Plain = CysUICompat.Plain
local OP_DEFAULTS = { op = true, opBattle = true, opDefensive = false, opBerserker = true,
    opText = true, opSound = "warning", opCombatOnly = false, opSize = 44, opWhere = "plate", opPlateSize = 26 }
for k, v in pairs(OP_DEFAULTS) do if db[k] == nil then db[k] = v end end

local OP_RANKS = { 11585, 11584, 7887, 7384 } -- highest first
local OP_WINDOW = 5
local COMBO = (Enum and Enum.PowerType and Enum.PowerType.ComboPoints) or 4
local STANCE_BY_SPELL = { [2457] = "battle", [71] = "defensive", [2458] = "berserker" }
local STANCE_ORDER = { "battle", "defensive", "berserker" } -- stance bar order (learned in this order)
local STANCE_KEY = { battle = "opBattle", defensive = "opDefensive", berserker = "opBerserker" }
CUI.OverpowerSounds = {
    { "none", "No sound" },
    { "warning", "Raid warning" },
    { "alarm", "Alarm clock" },
    { "whisper", "Whisper ping" },
}
local SOUND_ID = { warning = 8959, alarm = 12889, whisper = 3081 }

local function KnownAny(ids)
    local book = C_SpellBook
    for _, id in ipairs(ids) do
        if IsPlayerSpell and IsPlayerSpell(id) then return id end
        if IsSpellKnown and IsSpellKnown(id) then return id end
        if book and book.IsSpellKnown and book.IsSpellKnown(id) then return id end
        if book and book.IsSpellKnownOrInSpellBook and book.IsSpellKnownOrInSpellBook(id) then return id end
    end
end

local function Stance()
    local i = Plain(GetShapeshiftForm and GetShapeshiftForm())
    if type(i) ~= "number" or i == 0 then return nil end
    if GetShapeshiftFormInfo then
        local _, _, _, sid = GetShapeshiftFormInfo(i)
        sid = Plain(sid)
        if sid and STANCE_BY_SPELL[sid] then return STANCE_BY_SPELL[sid] end
    end
    return STANCE_ORDER[i]
end

local function ReadCombo()
    local ok, v = pcall(UnitPower, "player", COMBO)
    v = ok and Plain(v)
    return type(v) == "number" and v or nil
end

-- Overpower's own cooldown (not the global one); false when the game won't say
local function OpOnCooldown(id)
    if not (id and C_Spell and C_Spell.GetSpellCooldown) then return false end
    local ok, info = pcall(C_Spell.GetSpellCooldown, id)
    if not ok or type(info) ~= "table" then return false end
    local active, gcd = Plain(info.isActive), Plain(info.isOnGCD)
    if active ~= nil and gcd ~= nil then return active == true and gcd ~= true end
    local d = Plain(info.duration)
    return type(d) == "number" and d > 1.6
end

local function OpUsable(id)
    if not id then return false end
    local ok, usable, noPower
    if C_Spell and C_Spell.IsSpellUsable then ok, usable, noPower = pcall(C_Spell.IsSpellUsable, id)
    elseif IsUsableSpell then ok, usable, noPower = pcall(IsUsableSpell, id) end
    if not ok then return false end
    return Plain(usable) == true or Plain(noPower) == true -- short on rage still counts: it'll be there by the swap
end

-- the alert: Overpower icon (border follows the Border color setting) with the seconds left, text under it
local op = CreateFrame("Frame", "CysWarriorOverpower", UIParent)
op:SetSize(260, 80)
op:SetFrameStrata("HIGH")
op:Hide()
local icon = CreateFrame("Frame", nil, op)
icon:SetPoint("TOP")
icon.bg = W.Texture(icon, "BACKGROUND", { 0, 0, 0, 0.85 })
icon.bg:SetAllPoints()
icon.tex = icon:CreateTexture(nil, "ARTWORK")
icon.tex:SetPoint("TOPLEFT", 1, -1)
icon.tex:SetPoint("BOTTOMRIGHT", -1, 1)
icon.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
icon.tex:SetTexture((C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(7384)) or "Interface\\Icons\\Ability_MeleeDamage")
W.Border(icon, 1, T.border, "OVERLAY")
icon.swipe = CreateFrame("Cooldown", nil, icon, "CooldownFrameTemplate")
icon.swipe:SetPoint("TOPLEFT", 1, -1)
icon.swipe:SetPoint("BOTTOMRIGHT", -1, 1)
icon.swipe:SetReverse(true)
icon.swipe:SetDrawEdge(false)
if icon.swipe.SetHideCountdownNumbers then icon.swipe:SetHideCountdownNumbers(true) end
local holder = CreateFrame("Frame", nil, icon) -- above the swipe
holder:SetAllPoints()
holder:SetFrameLevel(icon.swipe:GetFrameLevel() + 2)
icon.time = holder:CreateFontString(nil, "OVERLAY")
icon.time:SetPoint("CENTER")
icon.time:SetTextColor(1, 1, 1)
op.text = op:CreateFontString(nil, "OVERLAY")
op.text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(20), "OUTLINE")
op.text:SetPoint("TOP", icon, "BOTTOM", 0, -6)
op.text:SetTextColor(1, 0.45, 0.1)

local function ApplyOpSize()
    local s = db.opSize or 44
    icon:SetSize(s, s)
    icon.time:SetFont(CysUICompat.Font(), CysUICompat.FontSize(max(11, floor(s * 0.38))), "OUTLINE")
end
ApplyOpSize()
CUI:RegisterMovable(op, "warriorop", "Overpower Alert", { point = "CENTER", x = 0, y = 150 })

-- the same icon on the nameplate of the mob that dodged: Overpower only hits that mob.
-- Sits right of the health bar so it never covers the debuff row or the name.
local mark = CreateFrame("Frame", "CysWarriorOverpowerPlate", UIParent)
mark:Hide()
mark.bg = W.Texture(mark, "BACKGROUND", { 0, 0, 0, 0.85 })
mark.bg:SetAllPoints()
mark.tex = mark:CreateTexture(nil, "ARTWORK")
mark.tex:SetPoint("TOPLEFT", 1, -1)
mark.tex:SetPoint("BOTTOMRIGHT", -1, 1)
mark.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
mark.tex:SetTexture(icon.tex:GetTexture())
W.Border(mark, 1, T.border, "OVERLAY")
mark.swipe = CreateFrame("Cooldown", nil, mark, "CooldownFrameTemplate")
mark.swipe:SetPoint("TOPLEFT", 1, -1)
mark.swipe:SetPoint("BOTTOMRIGHT", -1, 1)
mark.swipe:SetReverse(true)
mark.swipe:SetDrawEdge(false)
if mark.swipe.SetHideCountdownNumbers then mark.swipe:SetHideCountdownNumbers(true) end
local markHolder = CreateFrame("Frame", nil, mark)
markHolder:SetAllPoints()
markHolder:SetFrameLevel(mark.swipe:GetFrameLevel() + 2)
mark.time = markHolder:CreateFontString(nil, "OVERLAY")
mark.time:SetPoint("CENTER")
mark.time:SetTextColor(1, 1, 1)

local function ApplyMarkSize()
    local s = db.opPlateSize or 26
    mark:SetSize(s, s)
    mark.time:SetFont(CysUICompat.Font(), CysUICompat.FontSize(max(9, floor(s * 0.45))), "OUTLINE")
end
ApplyMarkSize()

local markUnit, markBase        -- nameplate token of the mob that dodged, and the plate it's on now
local targetDodgeAt = -math.huge
-- recent dodges by plate ({ unit, t }) and the moments YOU swung or cast. A mob dodging a teammate also reports
-- a dodge, so only dodges right after one of your own swings / casts count (when the game reports your swings).
local dodges, myHits, swingSeen = {}, {}, false
local MY_HIT_WINDOW = 0.5  -- a dodge this soon after your swing / cast is yours
local MY_HIT_EARLY = 0.3   -- the dodge report can arrive a little BEFORE the swing report for the same hit
local PAIR_WINDOW = 0.6    -- a dodge this close to the opening (before or after) is the one that opened it

local function PlateFor(unit)
    if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return nil end
    local ok, base = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if not ok or not base then return nil end
    return base.namePlateUnitToken or (base.UnitFrame and base.UnitFrame.unit), base
end

local function Push(list, e, cap)
    list[#list + 1] = e
    if #list > cap then table.remove(list, 1) end
end

local function IsMine(t)
    if not swingSeen then return true end -- the game never reported a swing: can't tell, so count every dodge
    for i = #myHits, 1, -1 do
        local d = t - myHits[i]
        if d >= -MY_HIT_EARLY and d <= MY_HIT_WINDOW then return true end
    end
    return false
end

-- the mob whose dodge (yours) landed closest to the moment the opening started; ties go to your target.
-- No such dodge seen (yet): your target, as before.
local function PickMark(at)
    local targetUnit = PlateFor("target")
    local best, bestGap
    for i = #dodges, 1, -1 do
        local d = dodges[i]
        local gap = math.abs(d.t - at)
        if gap <= PAIR_WINDOW and d.mine and PlateFor(d.unit) then
            if not best or gap < bestGap - 0.02 or (math.abs(gap - bestGap) <= 0.02 and d.unit == targetUnit) then
                best, bestGap = d.unit, gap
            end
        end
    end
    return best or targetUnit
end

-- put the icon on the mob's plate; false when that plate isn't on screen
local function PlaceMark()
    if not markUnit then mark:Hide() return false end
    local _, base = PlateFor(markUnit)
    if not base then mark:Hide() return false end
    if base ~= markBase then
        markBase = base
        local np = CUI.Nameplates and CUI.Nameplates.plates and CUI.Nameplates.plates[base]
        local bar = (np and np:IsShown() and np.health) or (base.UnitFrame and base.UnitFrame.healthBar) or base
        pcall(mark.SetParent, mark, base) -- hides with the plate when the mob goes off screen
        mark:SetFrameLevel((base:GetFrameLevel() or 0) + 30)
        mark:ClearAllPoints()
        mark:SetPoint("LEFT", bar, "RIGHT", 4, 0)
    end
    mark:Show()
    return true
end

local opUntil, opStart, opSounded = 0, 0, false
local combo = 0
local lastHiddenCombo, lastTargetDodge = -math.huge, -math.huge
local wasUsable = false
local UpdateOp

local lastOpen -- what the last opening saw, for /cui overpower
local function MobLabel(u)
    if not u then return "none" end
    local ok, n = pcall(UnitName, u)
    local name = ok and type(n) == "string" and not (CysUICompat.Secret and CysUICompat.Secret(n)) and n or "name locked"
    local okT, isT = pcall(UnitIsUnit, u, "target")
    local tgt = okT and isT == true
    return name .. (tgt and " (your target)" or " (not your target)")
end
local function NoteMark(why)
    if lastOpen then lastOpen.mark = MobLabel(markUnit); lastOpen.moved = why or lastOpen.moved end
end

local function OpenWindow(src)
    local now = GetTime()
    if now >= opUntil then opSounded = false end -- a fresh opening, not one being extended
    opStart, opUntil = now, now + OP_WINDOW
    icon.swipe:SetCooldown(opStart, OP_WINDOW)
    -- a combo point only comes from a mob dodging YOU, so a dodge right at this moment is yours
    -- even if the swing report came in out of order
    local fromCombo = src == nil
    if fromCombo then
        for _, d in ipairs(dodges) do
            if math.abs(d.t - now) <= PAIR_WINDOW then d.mine = true end
        end
    end
    markUnit = PickMark(now) or markUnit
    markBase = nil
    local mine, others = 0, 0
    for _, d in ipairs(dodges) do
        if math.abs(d.t - now) <= PAIR_WINDOW then if d.mine then mine = mine + 1 else others = others + 1 end end
    end
    lastOpen = { t = now, src = src or "combo point", mine = mine, others = others }
    NoteMark()
    -- the dodge report can arrive a moment after the opening itself (Cleave / Whirlwind hit several mobs):
    -- look again shortly, so the mark moves to the mob that really dodged
    local this = opStart
    C_Timer.After(0.25, function()
        if opStart ~= this or GetTime() >= opUntil then return end
        local u = PickMark(this)
        if u and u ~= markUnit then markUnit, markBase = u, nil; NoteMark("moved on the second look"); UpdateOp() end
    end)
    mark.swipe:SetCooldown(opStart, OP_WINDOW)
    UpdateOp()
end

local function CloseWindow()
    opUntil = 0
    markUnit, markBase = nil, nil
    UpdateOp()
end

local function OnCombo()
    local v = ReadCombo()
    if v then
        local gained = v > combo
        combo = v
        if gained then OpenWindow() elseif v == 0 then CloseWindow() end
        return
    end
    -- hidden number: pair the change with a dodge reported around the same moment
    combo = 0
    lastHiddenCombo = GetTime()
    if GetTime() - lastTargetDodge <= 1 then OpenWindow("hidden point + target dodge") end
end

local function OnTargetDodge()
    lastTargetDodge = GetTime()
    targetDodgeAt = lastTargetDodge
    if ReadCombo() == nil and GetTime() - lastHiddenCombo <= 1 then OpenWindow("target dodge + hidden point") end
end

-- backup: Overpower turned usable in Battle Stance while we didn't know of an opening
local function CheckUsable()
    local usable = Stance() == "battle" and OpUsable(KnownAny(OP_RANKS))
    if usable and not wasUsable and GetTime() >= opUntil and ReadCombo() ~= 0 then OpenWindow("Overpower turned usable") end
    wasUsable = usable
end

function UpdateOp()
    local now = GetTime()
    local stance = Stance()
    local id = KnownAny(OP_RANKS)
    local show = db.op and id and now < opUntil and stance and db[STANCE_KEY[stance]]
        and not UnitIsDeadOrGhost("player")
        and (not db.opCombatOnly or (InCombatLockdown and InCombatLockdown()))
    if not show then op:Hide(); mark:Hide() return end
    local cd = OpOnCooldown(id)
    icon.tex:SetDesaturated(cd)
    icon.tex:SetAlpha(cd and 0.6 or 1)
    mark.tex:SetDesaturated(cd)
    mark.tex:SetAlpha(cd and 0.6 or 1)
    local where = db.opWhere or "plate"
    local onPlate = where ~= "center" and PlaceMark()
    if where == "center" then mark:Hide() end
    icon:SetShown(where ~= "plate" or not onPlate) -- no plate on screen: the middle icon stands in
    op.text:SetShown(db.opText and true or false)
    op.text:SetText(stance == "battle" and "OVERPOWER" or "OVERPOWER  >  Battle Stance")
    if not op:IsShown() then
        op:Show()
        if not opSounded and SOUND_ID[db.opSound] then
            opSounded = true
            PlaySound(SOUND_ID[db.opSound], "Master")
        end
    end
end

local acc = 0
op:SetScript("OnUpdate", function(_, elapsed)
    acc = acc + elapsed
    if acc < 0.05 then return end
    acc = 0
    local left = opUntil - GetTime()
    if left <= 0 then CloseWindow() return end
    local t = left >= 1 and tostring(floor(left + 0.5)) or string.format("%.1f", left)
    icon.time:SetText(t)
    if markUnit then
        if (db.opWhere or "plate") ~= "center" and (not mark:IsShown() or markBase == nil) then UpdateOp() end
        mark.time:SetText(t)
    end
end)

local opEv = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "UPDATE_SHAPESHIFT_FORM", "SPELL_UPDATE_USABLE",
                     "ACTIONBAR_UPDATE_USABLE", "SPELL_UPDATE_COOLDOWN", "PLAYER_REGEN_DISABLED",
                     "PLAYER_REGEN_ENABLED", "PLAYER_DEAD" }) do
    pcall(opEv.RegisterEvent, opEv, e)
end
pcall(opEv.RegisterUnitEvent, opEv, "UNIT_POWER_UPDATE", "player")
pcall(opEv.RegisterUnitEvent, opEv, "UNIT_POWER_FREQUENT", "player")
pcall(opEv.RegisterEvent, opEv, "UNIT_COMBAT") -- target and every nameplate: which mob dodged
pcall(opEv.RegisterEvent, opEv, "NAME_PLATE_UNIT_REMOVED")
pcall(opEv.RegisterEvent, opEv, "PLAYER_SWING")                       -- your own melee swings
pcall(opEv.RegisterUnitEvent, opEv, "UNIT_SPELLCAST_SUCCEEDED", "player") -- your own casts (Cleave, Whirlwind...)
opEv:SetScript("OnEvent", function(_, event, unit, arg2)
    if event == "UNIT_POWER_UPDATE" or event == "UNIT_POWER_FREQUENT" then
        local ptype = Plain(arg2)
        if ptype == nil or ptype == "COMBO_POINTS" then OnCombo() end
        return
    elseif event == "UNIT_COMBAT" then
        if Plain(arg2) ~= "DODGE" then return end
        local now = GetTime()
        local plateUnit = (unit == "target") and PlateFor("target")
            or (type(unit) == "string" and unit:find("^nameplate") and unit) or nil
        local mine = IsMine(now)
        -- a combo point opening that started a moment ago proves the dodge was yours
        local comboJustOpened = lastOpen and lastOpen.src == "combo point" and now < opUntil and now - opStart <= PAIR_WINDOW
        if comboJustOpened and not mine then
            mine = true
            lastOpen.mine, lastOpen.others = lastOpen.mine + 1, lastOpen.others
        end
        if plateUnit then Push(dodges, { unit = plateUnit, t = now, mine = mine }, 12) end
        if unit == "target" and mine then OnTargetDodge() end
        -- an opening that started a moment ago: point the mark at this mob if it's the better match
        if mine and plateUnit and now < opUntil and now - opStart <= PAIR_WINDOW then
            local u = PickMark(opStart)
            if u and u ~= markUnit then markUnit, markBase = u, nil; NoteMark("moved when the dodge came in") end
        end
        return
    elseif event == "PLAYER_SWING" then
        swingSeen = true
        Push(myHits, GetTime(), 8)
        return
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if unit == "player" then Push(myHits, GetTime(), 8) end
        return
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        -- off screen or dead: the game may hand that plate to another mob, so let go (the middle icon takes over)
        if unit == markUnit then markUnit, markBase = nil, nil; mark:Hide(); UpdateOp() end
        for i = #dodges, 1, -1 do if dodges[i].unit == unit then table.remove(dodges, i) end end
        return
    elseif event == "SPELL_UPDATE_USABLE" or event == "ACTIONBAR_UPDATE_USABLE" or event == "UPDATE_SHAPESHIFT_FORM" then
        CheckUsable()
    elseif event == "PLAYER_ENTERING_WORLD" then
        combo = ReadCombo() or 0
    end
    UpdateOp()
end)

CUI.OverpowerRefresh = function() ApplyOpSize(); ApplyMarkSize(); UpdateOp() end
CUI.OverpowerTest = function() OpenWindow("test") end

-- /cui overpower: what the alert can see right now
CUI.OverpowerProbe = function()
    local function YN(v) if v == nil then return "can't tell" end return v and "yes" or "no" end
    local id = KnownAny(OP_RANKS)
    local c = ReadCombo()
    CUI:Print("Overpower check - switch on: " .. YN(db.op) .. ", known: " .. YN(id ~= nil) .. " (" .. tostring(id) .. ")"
        .. ", stance: " .. tostring(Stance()) .. ", combo point: " .. (c and tostring(c) or "hidden")
        .. ", usable: " .. YN(OpUsable(id)) .. ", on cooldown: " .. YN(OpOnCooldown(id))
        .. ", opening: " .. (GetTime() < opUntil and string.format("%.1fs left", opUntil - GetTime()) or "none")
        .. ", alert showing: " .. YN(op:IsShown()))
    if not lastOpen then
        CUI:Print("Last opening: none since login or /reload.")
        return
    end
    CUI:Print(string.format("Last opening: %.0fs ago, started by: %s, marked: %s%s. Dodges at that moment - yours: %d, other players': %d. Your swings reported by the game: %s.",
        GetTime() - lastOpen.t, lastOpen.src, lastOpen.mark or "none",
        lastOpen.moved and (" (" .. lastOpen.moved .. ")") or "", lastOpen.mine, lastOpen.others, YN(swingSeen)))
end

    end,
})

--------------------------------------------------------------------------------
-- Battle Shout reminder for everyone else
-- Battle Shout is a level 2 Warrior spell, so a Warrior in your group can always give you the attack power.
-- This shows "BATTLE SHOUT MISSING - ask your Warrior" when a Warrior is with you and you lack the buff.
-- On by default for melee classes (Rogue, Hunter, Paladin, Shaman, Druid); anyone else can switch it on.
--------------------------------------------------------------------------------
local CUI, W = CysUI, CysUI.W
local T = W.T
local _, myClass = UnitClass("player")
local MELEE = { ROGUE = true, HUNTER = true, PALADIN = true, SHAMAN = true, DRUID = true }
local PAGE_DEFAULTS = { shout = true, shoutGroupOnly = false, shoutHideResting = true, shoutCombatOnly = false }

local function WDB()
    CysUIDB.warrior = CysUIDB.warrior or {}
    local db = CysUIDB.warrior
    for k, v in pairs(PAGE_DEFAULTS) do if db[k] == nil then db[k] = v end end
    if db.remind == nil then db.remind = MELEE[myClass] and true or false end
    return db
end

local remindFrame
local function WarriorInGroup()
    local n = (IsInRaid and IsInRaid()) and GetNumGroupMembers() or 4
    local prefix = (IsInRaid and IsInRaid()) and "raid" or "party"
    for i = 1, n do
        local u = prefix .. i
        if UnitExists(u) and not UnitIsUnit(u, "player") and UnitIsConnected(u) and not UnitIsDeadOrGhost(u)
            and UnitIsVisible(u) and select(2, UnitClass(u)) == "WARRIOR" then
            return true
        end
    end
    return false
end

-- true only when the game really says the buff is missing; in combat on WoW Forever it often won't say, and then
-- the last real answer stands (a hidden buff must never read as a missing one)
local REMIND_RANKS = { 6673, 5242, 6192, 11549, 11550, 11551, 25289 }
local remindKnown
local function ShoutMissingForMe()
    local has = CysUICompat.PlayerBuff((GetSpellInfo and GetSpellInfo(6673)) or "Battle Shout", REMIND_RANKS)
    if has ~= nil then remindKnown = has end
    return remindKnown == false
end

local function UpdateReminder()
    if not remindFrame then return end
    local db = WDB()
    local show = db.remind and not UnitIsDeadOrGhost("player")
        and not (IsMounted and IsMounted()) and not (UnitOnTaxi and UnitOnTaxi("player"))
        and not (db.shoutHideResting and IsResting and IsResting())
        and (not db.shoutCombatOnly or (InCombatLockdown and InCombatLockdown()))
        and IsInGroup and IsInGroup() and WarriorInGroup() and ShoutMissingForMe()
    remindFrame:SetShown(show and true or false)
end

local function EnableReminder()
    if myClass == "WARRIOR" then return end
    remindFrame = CreateFrame("Frame", "CysShoutReminder", UIParent)
    remindFrame:SetSize(420, 40)
    remindFrame.text = remindFrame:CreateFontString(nil, "OVERLAY")
    remindFrame.text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(24), "OUTLINE")
    remindFrame.text:SetPoint("CENTER")
    remindFrame.text:SetTextColor(1, 0.35, 0.25)
    remindFrame.text:SetText("BATTLE SHOUT MISSING - ask your Warrior")
    remindFrame:Hide()
    CUI:RegisterMovable(remindFrame, "shoutremind", "Battle Shout Reminder", { point = "CENTER", x = 0, y = 220 })
    CUI.ShoutRemindRefresh = UpdateReminder
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "GROUP_ROSTER_UPDATE",
                         "PLAYER_UPDATE_RESTING", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED" }) do
        pcall(ev.RegisterEvent, ev, e)
    end
    pcall(ev.RegisterUnitEvent, ev, "UNIT_AURA", "player")
    ev:SetScript("OnEvent", UpdateReminder)
    C_Timer.NewTicker(2, UpdateReminder) -- a Warrior walking into range does not fire an event
    UpdateReminder()
end

CysUI:RegisterModule({
    key = "shoutremind", name = "Battle Shout Reminder",
    class = { "DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK" },
    desc = "Shows 'Battle Shout missing - ask your Warrior' when a Warrior is in your group and you do not have the buff. On by default for melee classes.",
    onEnable = EnableReminder,
    open = function() CysUI:OpenConfig("Battle Shout") end,
})

--------------------------------------------------------------------------------
-- Settings page: built for every class (listed under Class > Warrior) so the Class section shows what
-- Warriors have. Warriors get the alert for their own buff; every other class gets the reminder options.
--------------------------------------------------------------------------------
CUI:RegisterPage("Battle Shout", function(page)
    local db = WDB()
    local isWarrior = myClass == "WARRIOR"
    local function Refresh()
        if CUI.WarriorRefresh then CUI.WarriorRefresh() end
        if CUI.ShoutRemindRefresh then CUI.ShoutRemindRefresh() end
    end
    local width = 480
    W.Header(page, isWarrior and "Battle Shout alert" or "Battle Shout reminder", width):SetPoint("TOPLEFT", 0, -4)

    local y = -34
    local intro = W.Text(page, 12, T.text)
    intro:SetPoint("TOPLEFT", 4, y)
    intro:SetWidth(width - 8)
    intro:SetJustifyV("TOP")
    intro:SetSpacing(3)
    if isWarrior then
        intro:SetText("Shows \"BATTLE SHOUT MISSING\" when you do not have your own buff.")
        y = y - 30
    else
        intro:SetText("Battle Shout is a Warrior spell that gives melee attack power. When a Warrior is in your group and you do not have the buff, this shows \"BATTLE SHOUT MISSING - ask your Warrior\". It is on by default for Rogues, Hunters, Paladins, Shamans and Druids; healers and casters gain nothing from it, so it starts off for them.")
        y = y - 78
    end
    local function Check(label, key)
        W.Checkbox(page, label, function() return db[key] end,
            function(on) db[key] = on; Refresh() end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    if isWarrior then
        Check("Show \"Battle Shout missing\" when you don't have the buff", "shout")
        Check("Only when I'm in a group", "shoutGroupOnly")
    else
        Check("Remind me when a Warrior in my group could buff me", "remind")
    end
    Check("Hide it while resting (towns and inns)", "shoutHideResting")
    Check("Only in combat", "shoutCombatOnly")

    y = y - 12
    local move = W.Button(page, 240, 22, "Move the alert (layout mode)")
    move:SetPoint("TOPLEFT", 4, y)
    move:SetScript("OnClick", function() CUI:ToggleLayout() end)
    y = y - 38

    local note = W.Text(page, 11, T.desc)
    note:SetPoint("TOPLEFT", 4, y)
    note:SetWidth(width)
    note:SetJustifyV("TOP")
    note:SetSpacing(3)
    note:SetText("Debuff tracking for Sunder Armor, Thunder Clap and the rest moved to the Raid Debuffs page, "
        .. "which works for every class and only shows effects your group can apply.")
    page.contentHeight = 340
end, nil, "WARRIOR")

--------------------------------------------------------------------------------
-- Overpower settings page (Class > Warrior). Built for every class like the Battle Shout page; only
-- Warriors get the options, everyone else sees what it does.
--------------------------------------------------------------------------------
CUI:RegisterPage("Overpower", function(page)
    local width = 480
    W.Header(page, "Overpower alert", width):SetPoint("TOPLEFT", 0, -4)
    local y = -34
    if myClass ~= "WARRIOR" then
        W.Notes(page, 4, y, width - 8, "Warrior only. When a mob dodges a Warrior, Overpower opens up for 5 seconds, "
            .. "but it can only be cast in Battle Stance. This alert shows the opening in any stance so a Warrior knows "
            .. "when to swap.", nil)
        page.contentHeight = 120
        return
    end
    local db = WDB()
    local function Refresh() if CUI.OverpowerRefresh then CUI.OverpowerRefresh() end end

    local notes = W.Notes(page, 4, y, width - 8, "When a mob dodges you, Overpower opens up for 5 seconds, but only "
        .. "Battle Stance can cast it. This shows the Overpower icon with the seconds left:", {
        { "Battle Stance", "it says \"OVERPOWER\", so cast it." },
        { "Berserker / Defensive", "it says \"OVERPOWER > Battle Stance\", so swap and cast it." },
        { "Greyed icon", "Overpower is still on its own cooldown." },
        { "Nameplate", "the icon sits on the mob that dodged, the only one you can Overpower." },
    })
    y = y - (notes:GetHeight() or 80) - 12

    local function Check(label, key)
        W.Checkbox(page, label, function() return db[key] end,
            function(on) db[key] = on; Refresh() end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    Check("Show the Overpower alert", "op")
    y = y - 6
    local lab = W.Text(page, 12, T.accent)
    lab:SetPoint("TOPLEFT", 4, y)
    lab:SetText("Show it while I'm in")
    y = y - 22
    Check("Berserker Stance (Fury)", "opBerserker")
    Check("Battle Stance", "opBattle")
    Check("Defensive Stance", "opDefensive")
    y = y - 6
    Check("Show the text under the icon", "opText")
    Check("Only in combat", "opCombatOnly")
    y = y - 6

    local sl = W.Text(page, 12, T.accent)
    sl:SetPoint("TOPLEFT", 4, y - 4)
    sl:SetText("Sound")
    W.Dropdown(page, 230, CUI.OverpowerSounds or { { "none", "No sound" } },
        function() return db.opSound end, function(v) db.opSound = v; Refresh() end):SetPoint("TOPLEFT", 120, y)
    y = y - 32
    W.Stepper(page, "Icon size", function() return db.opSize end,
        function(v) db.opSize = v; Refresh() end, 28, 80, 2, " px"):SetPoint("TOPLEFT", 4, y)
    y = y - 38

    local wl = W.Text(page, 12, T.accent)
    wl:SetPoint("TOPLEFT", 4, y - 4)
    wl:SetText("Icon shows")
    W.Dropdown(page, 300, {
        { "plate", "On the mob's nameplate (text stays put)" },
        { "both", "On the nameplate and with the text" },
        { "center", "With the text only" },
    }, function() return db.opWhere or "plate" end, function(v) db.opWhere = v; Refresh() end):SetPoint("TOPLEFT", 120, y)
    y = y - 32
    W.Stepper(page, "Nameplate icon size", function() return db.opPlateSize or 26 end,
        function(v) db.opPlateSize = v; Refresh() end, 16, 48, 2, " px"):SetPoint("TOPLEFT", 4, y)
    y = y - 38

    local test = W.Button(page, 150, 22, "Test it (5 seconds)")
    test:SetPoint("TOPLEFT", 4, y)
    test:SetScript("OnClick", function() if CUI.OverpowerTest then CUI.OverpowerTest() end end)
    local move = W.Button(page, 220, 22, "Move the alert (layout mode)")
    move:SetPoint("TOPLEFT", 164, y)
    move:SetScript("OnClick", function() CUI:ToggleLayout() end)
    y = y - 34
    page.contentHeight = -y + 20
end, nil, "WARRIOR")
