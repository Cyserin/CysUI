--------------------------------------------------------------------------------
-- Cys's Scrolling Combat Text (WoW Forever) - hits on you rise from your player frame
--
-- Damage and heals you take show as a short column just above the player frame: red "-119", green "+50",
-- with a small school icon on the left. The newest sits at the bottom; older ones drift up and fade.
--
-- WoW Forever hides the combat log from addons, so this uses the per-unit hit event the game still sends
-- (UNIT_COMBAT on "player"). The amount can be locked: it goes straight into the text, and fast repeats are
-- only merged when the game hands over a plain number.
--
-- Your hits on enemies rise over that enemy's nameplate. UNIT_COMBAT on a mob fires for everyone's hits, so
-- which ones are yours is worked out:
--   * solo: every hit on your target or an enemy nameplate is yours (your pet's too);
--   * in a group: a hit only counts when one of your own combat log lines arrives with it. The lines
--     themselves are locked, but they only come for what you do (the combat log's "My actions" filter), so
--     their timing is enough. The feed is switched on in the background (C_CombatLog) while needed.
--   * your weapon swings (PLAYER_SWING) and casts (UNIT_SPELLCAST_SUCCEEDED) give the hit its icon.
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "scrolltext", name = "Scrolling Combat Text", defaultOff = true,
    desc = "WoW Forever: damage and heals you take rise above your player frame, and your own hits on enemies rise over their nameplates with the spell's icon (teammates' hits are filtered out).",
    open = function() CysUI:OpenConfig("Scrolling Combat Text") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T
local Secret = CysUICompat.Secret

CysUIDB.scrollText = CysUIDB.scrollText or {}
local db = CysUIDB.scrollText
local DEFAULTS = { size = 16, speed = "normal", icons = true, merge = true, heals = true, misses = true,
    hideBlizz = false, anchor = "player",
    incoming = true, outgoing = true, outAnchor = "target", outSize = 18, groupMode = "matched", hideGame = false }
for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
if not db.outAnchorV then db.outAnchor = "target"; db.outAnchorV = 2 end -- 0.58.51: above the target frame by default
if db.outAnchor == "plate" then db.outAnchor = "target" end -- 4 Dec: no numbers on nameplates

local MAX_LINES = 8
local LIFE = { fast = 1.0, normal = 1.5, slow = 2.2 } -- seconds a line lives
local DRIFT = 18          -- extra pixels a line floats up over its life
local MERGE_WINDOW = 0.2

-- one icon per spell school (only for a single school; mixed or locked schools get none)
local SCHOOL_ICON = {
    [1]  = "Interface\\Icons\\Ability_MeleeDamage",
    [2]  = "Interface\\Icons\\Spell_Holy_HolyBolt",
    [4]  = "Interface\\Icons\\Spell_Fire_FlameBolt",
    [8]  = "Interface\\Icons\\Spell_Nature_Lightning",
    [16] = "Interface\\Icons\\Spell_Frost_FrostBolt02",
    [32] = "Interface\\Icons\\Spell_Shadow_ShadowBolt",
    [64] = "Interface\\Icons\\Spell_Nature_StarFall",
}
local HEAL_ICON = "Interface\\Icons\\Spell_Holy_FlashHeal"

local WORDS = { MISS = "Miss", DODGE = "Dodge", PARRY = "Parry", BLOCK = "Block", RESIST = "Resist", IMMUNE = "Immune",
    ABSORB = "Absorb", DEFLECT = "Deflect", REFLECT = "Reflect", EVADE = "Evade" }
local function Word(key)
    if not WORDS[key] then return nil end
    local g = _G[key]
    if type(g) == "string" and g ~= "" then return g end
    return WORDS[key]
end

--------------------------------------------------------------------------------
-- Frames: a free spot (layout mode) and the column itself, which sits either on that spot or above the
-- player frame. Plain frames, so they can move in combat.
--------------------------------------------------------------------------------
local free = CreateFrame("Frame", "CysScrollTextAnchor", UIParent)
free:SetSize(140, 160)
free:SetPoint("CENTER", UIParent, "CENTER", -300, -40)
CUI:RegisterMovable(free, "scrolltext", "Scrolling Combat Text", { point = "CENTER", x = -300, y = -40 })

local function UnitFrame(key)
    local UF = CUI.UnitFrames
    return UF and UF.frames and UF.frames[key]
end

-- a column of lines rising from a spot: the newest at the bottom, older ones drift up and fade
local function MakeColumn(sizeKey, iconRight)
    local c = { live = {}, pool = {}, sizeKey = sizeKey, iconRight = iconRight }
    c.frame = CreateFrame("Frame", nil, UIParent)
    c.frame:SetSize(160, 160)
    c.frame:SetFrameStrata("MEDIUM")
    c.frame:SetFrameLevel(40)
    c.driver = CreateFrame("Frame")
    c.driver:Hide()
    return c
end
local inCol = MakeColumn("size", false)   -- hits on you: icon left
local outCol = MakeColumn("outSize", true) -- your hits: icon right
local col = inCol.frame

local function Place()
    col:ClearAllPoints()
    local pf = db.anchor == "player" and UnitFrame("player")
    if pf then
        col:SetPoint("BOTTOMLEFT", pf, "TOPLEFT", 0, 22) -- clear of the name / level line on top of the frame
    else
        col:SetPoint("BOTTOMLEFT", free, "BOTTOMLEFT", 0, 0)
    end
end

local function Size(c) return db[c.sizeKey] or 16 end
local function LineHeight(c) return math.floor(Size(c) * 1.25 + 0.5) end

local function Font(c, fs, big)
    fs:SetFont(CysUICompat.Font(), CysUICompat.FontSize(math.floor(Size(c) * (big and 1.3 or 1) + 0.5)), "OUTLINE")
end
local function NewLine(c)
    local l = table.remove(c.pool)
    if l then return l end
    l = CreateFrame("Frame", nil, c.frame)
    l:SetSize(160, 20)
    l.icon = l:CreateTexture(nil, "ARTWORK")
    l.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    l.text = l:CreateFontString(nil, "OVERLAY")
    l.text:SetJustifyH("LEFT")
    return l
end
local function Free(c, l)
    l:Hide()
    c.pool[#c.pool + 1] = l
end

local function Layout(c, l)
    l:SetHeight(LineHeight(c))
    local s = math.floor(Size(c) * 0.95 + 0.5)
    l.icon:SetSize(s, s)
    l.icon:ClearAllPoints()
    l.text:ClearAllPoints()
    if c.iconRight then
        l.text:SetPoint("LEFT", l, "LEFT", 0, 0)
        l.icon:SetPoint("LEFT", l.text, "RIGHT", 4, 0)
    else
        l.icon:SetPoint("LEFT", l, "LEFT", 0, 0)
        if l.icon:IsShown() then l.text:SetPoint("LEFT", l.icon, "RIGHT", 4, 0)
        else l.text:SetPoint("LEFT", l, "LEFT", 0, 0) end
    end
end

local function Step(c, elapsed)
    local life = LIFE[db.speed] or LIFE.normal
    local h = LineHeight(c)
    local live = c.live
    for i = #live, 1, -1 do
        local l = live[i]
        l.age = l.age + elapsed
        if l.age >= life then
            table.remove(live, i)
            Free(c, l)
        end
    end
    for i, l in ipairs(live) do
        -- slide toward its slot (newest = bottom), plus a slow drift upward over its life
        local target = (i - 1) * h
        l.y = l.y + (target - l.y) * math.min(1, elapsed * 14)
        local t = l.age / life
        l:ClearAllPoints()
        l:SetPoint("BOTTOMLEFT", c.frame, "BOTTOMLEFT", 0, l.y + t * DRIFT)
        l:SetAlpha(t < 0.6 and 1 or (1 - (t - 0.6) / 0.4))
    end
    if #live == 0 then c.driver:Hide() end
end
for _, c in ipairs({ inCol, outCol }) do
    c.driver:SetScript("OnUpdate", function(_, elapsed) Step(c, elapsed) end)
end

-- add one line to a column; value goes straight into the text (locked or not)
local function AddTo(c, r, g, b, big, icon, fmt, value, mergeKey, plain)
    local live = c.live
    -- merge a fast repeat of the same kind of hit, only when both numbers are plain
    local newest = live[1]
    if db.merge and mergeKey and plain and newest and newest.mergeKey == mergeKey and newest.plain
        and newest.age < MERGE_WINDOW then
        newest.plain = newest.plain + plain
        newest.count = (newest.count or 1) + 1
        newest.text:SetFormattedText(fmt .. " x%d", newest.plain, newest.count)
        newest.age = 0
        return
    end
    local l = NewLine(c)
    Font(c, l.text, big)
    l.text:SetTextColor(r, g, b)
    local ok
    if fmt then ok = pcall(l.text.SetFormattedText, l.text, fmt, value)
    else ok = pcall(l.text.SetText, l.text, value) end
    if not ok then Free(c, l) return end
    if icon and db.icons then l.icon:SetTexture(icon); l.icon:Show() else l.icon:Hide() end
    Layout(c, l)
    l.age, l.y = 0, -LineHeight(c) -- starts one line low and slides up into the bottom slot
    l.mergeKey, l.plain, l.count = mergeKey, plain, 1
    l:SetAlpha(1)
    l:Show()
    table.insert(live, 1, l)
    while #live > MAX_LINES do Free(c, table.remove(live)) end
    c.driver:Show()
end
local function Add(...) return AddTo(inCol, ...) end

local function OnHit(unit, action, flag, amount, school)
    if unit ~= "player" or not db.incoming then return end
    if type(action) ~= "string" or Secret(action) then return end
    if Secret(flag) then flag = nil end
    local big = flag == "CRITICAL" or flag == "CRUSHING"
    local plainAmount = not Secret(amount) and type(amount) == "number" and amount or nil
    local plainSchool = not Secret(school) and type(school) == "number" and school or nil
    if action == "WOUND" then
        if plainAmount == 0 then
            local word = flag and Word(flag)
            if word and db.misses then Add(0.85, 0.85, 0.85, false, nil, nil, word) end
            return
        end
        Add(1, 0.25, 0.25, big, plainSchool and SCHOOL_ICON[plainSchool], "-%d", amount,
            "W" .. tostring(plainSchool) .. (big and "c" or ""), plainAmount)
    elseif action == "HEAL" then
        if db.heals then
            Add(0.3, 1, 0.3, big, HEAL_ICON, "+%d", amount, "H" .. (big and "c" or ""), plainAmount)
        end
    elseif action ~= "ENERGIZE" then
        local word = Word(action)
        if word and db.misses then Add(0.85, 0.85, 0.85, false, nil, nil, word) end
    end
end

--------------------------------------------------------------------------------
-- Outgoing: your hits on enemies, over their nameplates
--------------------------------------------------------------------------------
local LINE_WINDOW = 0.15  -- a log line this close to a hit (before or after) marks it as yours
local HOLD = 0.18         -- a group hit waits this long for its line
local SWING_WINDOW = 0.8  -- a physical hit this soon after your swing takes the weapon icon
local CAST_WINDOW = 3.0   -- a spell hit this soon after your cast takes the spell's icon
local OUT_LIFE = 1.1
local OUT_RISE = 46

local function Bool(v) return type(v) == "boolean" and not Secret(v) and v end
local function Grouped() return Bool(IsInGroup()) or false end

-- the out-of-plate spot (no nameplate, or "its own spot" picked)
local outFree = CreateFrame("Frame", "CysScrollTextOutAnchor", UIParent)
outFree:SetSize(120, 40)
outFree:SetPoint("CENTER", UIParent, "CENTER", 0, 140)
CUI:RegisterMovable(outFree, "scrolltext_out", "Scrolling Combat Text (your hits)", { point = "CENTER", x = 0, y = 140 })

-- which nameplate is your target (UNIT_COMBAT comes for both tokens; the plate one is used)
local plates, targetPlate = {}, nil
local function FindTargetPlate()
    targetPlate = nil
    for token in pairs(plates) do
        local ok, same = pcall(UnitIsUnit, token, "target")
        if ok and Bool(same) then targetPlate = token return end
    end
end

-- your recent swings and casts, for icons
local swings, casts = {}, {}
local SWING_KIND = {}
do
    local k = Enum and Enum.PlayerSwingType
    if k then
        if k.MainHand then SWING_KIND[k.MainHand] = 16 end
        if k.OffHand then SWING_KIND[k.OffHand] = 17 end
        if k.Ranged then SWING_KIND[k.Ranged] = 18 end
    end
end
local SHOT_SPELLS = { [75] = 18, [5019] = 18, [2764] = 18, [3018] = 18 } -- Auto Shot, Shoot, Throw: swing-like
local function Prune(list, window, now)
    while list[1] and now - list[1].t > window do table.remove(list, 1) end
end
local function SpellIcon(id)
    if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(id) end
    if GetSpellTexture then return GetSpellTexture(id) end
end
-- the icon for a hit: physical takes your oldest unclaimed swing, anything else your oldest unclaimed cast
local function ClaimIcon(physical, now)
    Prune(swings, SWING_WINDOW, now)
    Prune(casts, CAST_WINDOW, now)
    if physical ~= false and swings[1] then
        local sw = table.remove(swings, 1)
        return GetInventoryItemTexture("player", sw.slot)
    end
    if physical ~= true and casts[1] then
        local c = casts[1]
        -- area spells: every hit in the cast's first moment shares it; otherwise one hit per cast
        if not c.first then c.first = now end
        if now - c.first > 0.25 then table.remove(casts, 1); return ClaimIcon(physical, now) end
        return c.icon
    end
end

-- your combat log lines (only their timing is used; the text stays locked)
local lineTimes, lastPlayerHit = {}, 0
local logOurs = false
local function KeepLog()
    if not (C_CombatLog and C_CombatLog.SetFilteredEventsEnabled and C_CombatLog.AreFilteredEventsEnabled) then return end
    local want = db.outgoing and db.groupMode == "matched" and Grouped()
    local ok, on = pcall(C_CombatLog.AreFilteredEventsEnabled)
    if not ok or Secret(on) then return end
    if want and not on then
        pcall(C_CombatLog.SetFilteredEventsEnabled, true); logOurs = true
    elseif not want and on and logOurs then
        local win = _G.COMBATLOG
        if not (win and win.IsShown and Bool(win:IsShown())) then pcall(C_CombatLog.SetFilteredEventsEnabled, false) end
        logOurs = false
    end
end
local function LogAvailable() return C_CombatLog and C_CombatLog.AreFilteredEventsEnabled and true or false end
local function LineNear(t)
    for i = #lineTimes, 1, -1 do
        if math.abs(lineTimes[i] - t) <= LINE_WINDOW then return true end
    end
    return false
end

-- pooled outgoing lines
local outPool, outLive = {}, {}
local function NewOut()
    local l = table.remove(outPool)
    if l then return l end
    l = CreateFrame("Frame", nil, UIParent)
    l:SetFrameStrata("MEDIUM")
    l:SetSize(10, 10)
    l.text = l:CreateFontString(nil, "OVERLAY")
    l.text:SetPoint("CENTER", l, "CENTER", 0, 0)
    l.icon = l:CreateTexture(nil, "ARTWORK")
    l.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    l.icon:SetPoint("LEFT", l.text, "RIGHT", 3, 0)
    return l
end
local function FreeOut(l)
    l:Hide(); l.plate = nil
    outPool[#outPool + 1] = l
end

-- the "your hits" column: above the target frame, or on its own spot
local function PlaceOut()
    outCol.frame:ClearAllPoints()
    local tf = db.outAnchor == "target" and UnitFrame("target")
    if tf then
        outCol.frame:SetPoint("BOTTOMLEFT", tf, "TOPLEFT", 0, 22)
    else
        outCol.frame:SetPoint("BOTTOMLEFT", outFree, "BOTTOMLEFT", 0, 0)
    end
end

local function PlateFor(unit)
    if db.outAnchor ~= "plate" or not unit:find("^nameplate") then return nil end
    local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit(unit)
    if plate and not (plate.IsForbidden and plate:IsForbidden()) then return plate end
end

local outDriver = CreateFrame("Frame")
outDriver:Hide()
outDriver:SetScript("OnUpdate", function(_, elapsed)
    for i = #outLive, 1, -1 do
        local l = outLive[i]
        l.age = l.age + elapsed
        if l.age >= OUT_LIFE then
            table.remove(outLive, i); FreeOut(l)
        else
            if l.plate and not l.plate:IsShown() then
                -- the plate went (mob died / out of range): finish where it was
                local x, y = l.plate:GetCenter()
                l.plate = nil
                if x then l.ax, l.ay = x, y end
            end
            local t = l.age / OUT_LIFE
            local rise = l.base + t * OUT_RISE
            l:ClearAllPoints()
            if l.plate then
                l:SetPoint("BOTTOM", l.plate, "TOP", l.dx, rise)
            elseif l.ax then
                l:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", l.ax + l.dx, l.ay + 10 + rise)
            else
                l:SetPoint("BOTTOM", outFree, "CENTER", l.dx, rise)
            end
            if l.big and l.age < 0.12 then
                l.text:SetScale(1 + (0.12 - l.age) * 3) -- a quick pop on crits
            else
                l.text:SetScale(1)
            end
            l:SetAlpha(t < 0.65 and 1 or (1 - (t - 0.65) / 0.35))
        end
    end
    if #outLive == 0 then outDriver:Hide() end
end)

local function ShowOut(unit, r, g, b, big, icon, fmt, value)
    if db.outAnchor ~= "plate" then
        AddTo(outCol, r, g, b, big, icon, fmt, value) -- one tidy column, like the hits on you
        return
    end
    local l = NewOut()
    l.text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(math.floor(db.outSize * (big and 1.35 or 1) + 0.5)), "OUTLINE")
    l.text:SetTextColor(r, g, b)
    local ok
    if fmt then ok = pcall(l.text.SetFormattedText, l.text, fmt, value) else ok = pcall(l.text.SetText, l.text, value) end
    if not ok then FreeOut(l) return end
    if icon and db.icons then
        local s = math.floor(db.outSize * 0.9 + 0.5)
        l.icon:SetSize(s, s); l.icon:SetTexture(icon); l.icon:Show()
    else
        l.icon:Hide()
    end
    l.plate = PlateFor(unit)
    l.ax, l.ay = nil, nil
    -- hits close together on one enemy step up so they don't sit on top of each other
    local stack = 0
    for _, o in ipairs(outLive) do
        if o.plate == l.plate and o.age < 0.35 then stack = stack + 1 end
    end
    l.base = (stack % 4) * math.floor(db.outSize * 1.1)
    l.dx = ((stack % 2 == 0) and 1 or -1) * math.min(stack, 3) * 6
    l.age, l.big = 0, big
    l:SetAlpha(1); l:Show()
    outLive[#outLive + 1] = l
    while #outLive > 16 do FreeOut(table.remove(outLive, 1)) end
    outDriver:Show()
end

-- one hit on an enemy that is yours: pick its look
local function DrawOut(h)
    local physical
    if h.school ~= nil then physical = (h.school == 1) end
    if h.word then
        ShowOut(h.unit, 0.85, 0.85, 0.85, false, nil, nil, h.word)
        ClaimIcon(physical, h.t) -- a miss still uses up its swing / cast
        return
    end
    local icon = ClaimIcon(physical, h.t)
    if physical == false then
        ShowOut(h.unit, 1, 0.85, 0.3, h.big, icon, "%d", h.amount)   -- spells: warm yellow
    else
        ShowOut(h.unit, 1, 1, 0.9, h.big, icon, "%d", h.amount)      -- physical: white
    end
end

-- group hits wait a moment for their log line
local held = {}
local holdDriver = CreateFrame("Frame")
holdDriver:Hide()
holdDriver:SetScript("OnUpdate", function()
    local now = GetTime()
    while held[1] and now - held[1].t >= HOLD do
        local h = table.remove(held, 1)
        -- a line from a hit on you in the same moment proves nothing
        if LineNear(h.t) and math.abs(lastPlayerHit - h.t) > 0.05 then pcall(DrawOut, h) end
    end
    while lineTimes[1] and now - lineTimes[1] > 2 do table.remove(lineTimes, 1) end
    if not held[1] then holdDriver:Hide() end
end)

local function OnEnemyHit(unit, action, flag, amount, school)
    if not db.outgoing then return end
    if unit == "target" then
        if targetPlate then return end -- its plate reports the same hit
        local ok, hostile = pcall(UnitCanAttack, "player", "target")
        if not (ok and Bool(hostile)) then return end
    elseif not (type(unit) == "string" and unit:find("^nameplate")) then
        return
    else
        local ok, hostile = pcall(UnitCanAttack, "player", unit)
        if not (ok and Bool(hostile)) then return end
    end
    if type(action) ~= "string" or Secret(action) then return end
    if Secret(flag) then flag = nil end
    local h = { unit = unit, t = GetTime(), amount = amount, big = flag == "CRITICAL",
        school = (not Secret(school) and type(school) == "number") and school or nil }
    if action == "WOUND" then
        if not Secret(amount) and amount == 0 then
            h.word = flag and Word(flag)
            if not (h.word and db.misses) then return end
        end
    elseif action ~= "HEAL" and action ~= "ENERGIZE" then
        h.word = Word(action)
        if not (h.word and db.misses) then return end
    else
        return -- heals / power on enemies: not yours to show
    end
    if not Grouped() then pcall(DrawOut, h) return end
    if db.groupMode ~= "matched" or not LogAvailable() then return end -- "game numbers" in groups
    held[#held + 1] = h
    holdDriver:Show()
end

--------------------------------------------------------------------------------
-- Blizzard's own floating text on you (one game setting, changed out of combat only)
--------------------------------------------------------------------------------
local BLIZZ = "enableFloatingCombatText"
local function GetCV(name)
    local ok, v
    if C_CVar and C_CVar.GetCVar then ok, v = pcall(C_CVar.GetCVar, name) end
    if (not ok or v == nil) and GetCVar then ok, v = pcall(GetCVar, name) end
    if ok then return v end
end
local function PutCV(name, value)
    if C_CVar and C_CVar.SetCVar and pcall(C_CVar.SetCVar, name, value) then return end
    if SetCVar then pcall(SetCVar, name, value) end
end
local blizzPending = false
local function ApplyBlizz()
    if InCombatLockdown() then blizzPending = true return end
    blizzPending = false
    if GetCV(BLIZZ) == nil then return end
    if db.hideBlizz then
        if db.blizzBackup == nil then db.blizzBackup = GetCV(BLIZZ) end
        PutCV(BLIZZ, "0")
    elseif db.blizzBackup ~= nil then
        PutCV(BLIZZ, db.blizzBackup)
        db.blizzBackup = nil
    end
end

-- the game's own numbers over enemies (shared with Game Combat Text's "My damage" switch, so both agree)
local function ApplyGameNumbers()
    if InCombatLockdown() then blizzPending = true return end
    if not db.hideGame then return end
    local name = GetCV("floatingCombatTextCombatDamage_v2") ~= nil and "floatingCombatTextCombatDamage_v2"
        or (GetCV("floatingCombatTextCombatDamage") ~= nil and "floatingCombatTextCombatDamage") or nil
    if not name then return end
    if CysUIDB.gameText then CysUIDB.gameText.damage = false end
    PutCV(name, "0")
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "UNIT_COMBAT", "PLAYER_SWING",
    "UNIT_SPELLCAST_SUCCEEDED", "COMBAT_LOG_MESSAGE", "PLAYER_TARGET_CHANGED", "NAME_PLATE_UNIT_ADDED",
    "NAME_PLATE_UNIT_REMOVED", "GROUP_ROSTER_UPDATE" }) do
    pcall(ev.RegisterEvent, ev, e) -- an event this client doesn't have is just skipped
end
ev:SetScript("OnEvent", function(_, event, ...)
    if event == "UNIT_COMBAT" then
        local unit = ...
        if unit == "player" then
            lastPlayerHit = GetTime()
            pcall(OnHit, ...)
        else
            pcall(OnEnemyHit, ...)
        end
    elseif event == "COMBAT_LOG_MESSAGE" then
        lineTimes[#lineTimes + 1] = GetTime()
        if #lineTimes > 40 then table.remove(lineTimes, 1) end
        if held[1] then holdDriver:Show() end
    elseif event == "PLAYER_SWING" then
        local _, kind = ...
        local slot = (not Secret(kind) and SWING_KIND[kind]) or 16
        swings[#swings + 1] = { t = GetTime(), slot = slot }
        if #swings > 6 then table.remove(swings, 1) end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local unit, _, spell = ...
        if unit ~= "player" or Secret(spell) or type(spell) ~= "number" then return end
        if SHOT_SPELLS[spell] then
            swings[#swings + 1] = { t = GetTime(), slot = SHOT_SPELLS[spell] }
        else
            casts[#casts + 1] = { t = GetTime(), icon = SpellIcon(spell) }
            if #casts > 6 then table.remove(casts, 1) end
        end
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        local token = ...
        if type(token) == "string" and not Secret(token) then plates[token] = true; FindTargetPlate() end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        local token = ...
        if type(token) == "string" and not Secret(token) then
            plates[token] = nil
            if targetPlate == token then targetPlate = nil end
        end
    elseif event == "PLAYER_TARGET_CHANGED" then
        FindTargetPlate()
    elseif event == "GROUP_ROSTER_UPDATE" then
        pcall(KeepLog)
    elseif event == "PLAYER_ENTERING_WORLD" then
        Place(); PlaceOut(); pcall(ApplyBlizz); pcall(ApplyGameNumbers); pcall(KeepLog)
    elseif event == "PLAYER_REGEN_ENABLED" and blizzPending then
        blizzPending = false
        pcall(ApplyBlizz); pcall(ApplyGameNumbers)
    end
end)
Place()
PlaceOut()
-- the game turns the log feed off when its Combat Log tab hides, so check now and then
C_Timer.NewTicker(2, function() pcall(KeepLog) end)

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Scrolling Combat Text", function(page)
    local width = 480
    W.Header(page, "Scrolling Combat Text", width):SetPoint("TOPLEFT", 0, -4)
    local y = -34
    local function Check(label, key, after)
        W.Checkbox(page, label, function() return db[key] end, function(on) db[key] = on; if after then after() end end)
            :SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    local function Label(text)
        local l = W.Text(page, 12, T.accent)
        l:SetPoint("TOPLEFT", 4, y - 4)
        l:SetText(text)
    end

    W.Header(page, "Hits on you", width):SetPoint("TOPLEFT", 0, y); y = y - 26
    Check("Show damage and heals you take", "incoming")
    Label("Position")
    W.Dropdown(page, 230, { { "player", "above the player frame" }, { "free", "its own spot (layout mode)" } },
        function() return db.anchor end, function(v) db.anchor = v; Place() end):SetPoint("TOPLEFT", 120, y)
    y = y - 32
    Label("Speed")
    W.Dropdown(page, 230, { { "fast", "fast" }, { "normal", "normal" }, { "slow", "slow" } },
        function() return db.speed end, function(v) db.speed = v end):SetPoint("TOPLEFT", 120, y)
    y = y - 34
    W.Stepper(page, "Text size", function() return db.size end, function(v) db.size = v end, 10, 32, 1):SetPoint("TOPLEFT", 4, y)
    y = y - 34
    W.Header(page, "Your hits on enemies", width):SetPoint("TOPLEFT", 0, y); y = y - 26
    Check("Show your hits over the enemy", "outgoing", function() pcall(KeepLog) end)
    Label("Position")
    W.Dropdown(page, 230, { { "target", "above the target frame" }, { "fixed", "its own spot (layout mode)" } },
        function() return db.outAnchor end, function(v) db.outAnchor = v; PlaceOut() end):SetPoint("TOPLEFT", 120, y)
    y = y - 32
    Label("In a group")
    W.Dropdown(page, 230, { { "matched", "only hits worked out as yours" }, { "off", "don't show (use the game's numbers)" } },
        function() return db.groupMode end, function(v) db.groupMode = v; pcall(KeepLog) end):SetPoint("TOPLEFT", 120, y)
    y = y - 34
    W.Stepper(page, "Text size", function() return db.outSize end, function(v) db.outSize = v end, 10, 36, 1):SetPoint("TOPLEFT", 4, y)
    y = y - 32
    Check("Hide the game's own damage numbers over enemies", "hideGame", function()
        if db.hideGame then pcall(ApplyGameNumbers) end
    end)
    y = y - 4
    W.Header(page, "Both", width):SetPoint("TOPLEFT", 0, y); y = y - 26
    Check("Show heals", "heals")
    Check("Show Miss, Dodge, Parry, Block and the like", "misses")
    Check("Show school icons", "icons")
    Check("Merge fast repeats into one line (x2, x3...)", "merge")
    Check("Hide the game's own floating text on you", "hideBlizz", function() pcall(ApplyBlizz) end)
    y = y - 8
    local test = W.Button(page, 160, 24, "Show test hits")
    test:SetPoint("TOPLEFT", 4, y)
    test:SetScript("OnClick", function()
        local seq = {
            { 1, 0.25, 0.25, false, SCHOOL_ICON[1], "-%d", 119 },
            { 1, 0.25, 0.25, true, SCHOOL_ICON[4], "-%d", 342 },
            { 0.3, 1, 0.3, false, HEAL_ICON, "+%d", 50 },
            { 0.85, 0.85, 0.85, false, nil, nil, Word("DODGE") },
        }
        for i, s in ipairs(seq) do
            C_Timer.After((i - 1) * 0.25, function() Add(unpack(s, 1, 7)) end)
        end
        ShowOut("test", 1, 1, 0.9, false, GetInventoryItemTexture("player", 16), "%d", 143)
        C_Timer.After(0.3, function() ShowOut("test", 1, 0.85, 0.3, true, SCHOOL_ICON[4], "%d", 512) end)
    end)
    y = y - 40
    W.Notes(page, 4, y, width, "", {
        { "What it shows", "damage (red) and heals (green) you take, rising from the player frame. Newest at the bottom; older lines drift up and fade. Crits are bigger." },
        { "Your hits", "white = physical, yellow = spells, with your weapon's or spell's icon. Crits are bigger and pop. They rise above the target frame like the hits on you do; or pick over the enemy's nameplate (needs enemy nameplates on)." },
        { "Worked out", "WoW Forever doesn't tell addons who dealt a hit. Solo, every hit on your target or an enemy nameplate is yours (your pet's too). In a group, a hit only counts when your own combat log line comes with it, so teammates' hits stay hidden. A teammate's hit landing in the very same moment as yours can still slip through." },
        { "Combat log", "in a group this switches the game's combat log feed on in the background. Keep the Combat Log tab's filter on My actions (the game's default)." },
        { "Icons on you", "a school icon (physical, fire, frost...). The game doesn't say which spell hit you, so there are no spell icons there." },
        { "Merging", "only works when the game hands over a plain number; locked numbers always get their own line." },
        { "Position", "\"its own spot\" uses the Scrolling Combat Text box in layout mode (/cui layout)." },
    })
    page.contentHeight = -y + 260
end, function() end)

    end,
})
