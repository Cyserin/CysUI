--------------------------------------------------------------------------------
-- Cys's Combat Text (WoW Forever), 3 of 3: the rising numbers, the events and the settings page
--
-- Hits on you rise above the player frame, your own hits above the target frame: a short column, the newest at the
-- bottom, older ones drift up and fade.
--
-- UNIT_COMBAT on a mob fires for everyone's hits, so which ones are yours is worked out:
--   * solo: every hit on your target or an enemy nameplate is yours (your pet's too);
--   * in a group: a hit only counts when one of your own combat log lines arrives with it. The lines themselves are
--     locked, but they only come for what you do (the combat log's "My actions" filter), so their timing is enough.
--     The feed is switched on in the background (C_CombatLog) while needed.
--   * your weapon swings (PLAYER_SWING) and casts (UNIT_SPELLCAST_SUCCEEDED) give the hit its icon.
--------------------------------------------------------------------------------
local function Body()
local CUI = CysUI
local CT = CUI.CombatText
local W = CUI.W
local T = W.T
local Secret = CysUICompat.Secret
local Still, Game = CT.Still, CT.Game
local s, st = CT.s, CT.st
local C = CT.COLORS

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

local function Rises(side) return s[side] == "rise" or s[side] == "both" end
local function IsStill(side) return s[side] == "still" or s[side] == "both" end

--------------------------------------------------------------------------------
-- Columns. Plain frames, so they can move in combat. Each side has a spot of its own in layout mode, used (and its
-- box shown) only when that position is picked.
--------------------------------------------------------------------------------
local function Spot(name, key, label, x, y)
    local f = CreateFrame("Frame", name, UIParent)
    f:SetSize(140, 160)
    f:SetPoint("CENTER", UIParent, "CENTER", x, y)
    CUI:RegisterMovable(f, key, label, { point = "CENTER", x = x, y = y })
    return f
end
local inSpot = Spot("CysScrollTextAnchor", "scrolltext", "Combat text: hits on you", -300, -40)
local outSpot = Spot("CysScrollTextOutAnchor", "scrolltext_out", "Combat text: your hits", 0, 140)

local function MakeColumn(unit, spot, sizeKey, whereKey, ownSpot)
    local c = { live = {}, pool = {}, unit = unit, spot = spot, sizeKey = sizeKey, whereKey = whereKey, ownSpot = ownSpot }
    c.frame = CreateFrame("Frame", nil, UIParent)
    c.frame:SetSize(160, 160)
    c.frame:SetFrameStrata("MEDIUM")
    c.frame:SetFrameLevel(40)
    c.driver = CreateFrame("Frame")
    c.driver:Hide()
    return c
end
local inCol = MakeColumn("player", inSpot, "size", "anchor", "free")
local outCol = MakeColumn("target", outSpot, "outSize", "outAnchor", "fixed")

local function PlaceColumn(c)
    local align = CT.Align(c.unit)
    c.align = align
    c.frame:ClearAllPoints()
    local uf = st[c.whereKey] ~= c.ownSpot and CT.UnitFrame(c.unit)
    if uf then
        c.frame:SetPoint("BOTTOM" .. align, uf, "TOP" .. align, align == "LEFT" and 4 or -4,
            CT.Lift(uf, align, st[c.sizeKey] * 4) + CT.Gap(uf))
    else
        c.frame:SetPoint("BOTTOM" .. align, c.spot, "BOTTOM" .. align, 0, 0)
    end
end

local function LineHeight(c, big) return math.floor(st[c.sizeKey] * (big and 1.55 or 1.2) + 0.5) end

local function NewLine(c)
    local l = table.remove(c.pool)
    if l then return l end
    l = CreateFrame("Frame", nil, c.frame)
    l:SetSize(160, 20)
    l.icon = l:CreateTexture(nil, "ARTWORK")
    l.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    l.edge = l:CreateTexture(nil, "BACKGROUND") -- the thin dark edge every icon has
    l.edge:SetColorTexture(0, 0, 0, 0.9)
    l.edge:SetPoint("TOPLEFT", l.icon, "TOPLEFT", -1, 1)
    l.edge:SetPoint("BOTTOMRIGHT", l.icon, "BOTTOMRIGHT", 1, -1)
    l.text = l:CreateFontString(nil, "OVERLAY")
    return l
end
local function Free(c, l)
    l:Hide()
    c.pool[#c.pool + 1] = l
end

-- the numbers line up on the frame's edge; the icon sits on their far side
local function LayLine(c, l)
    l:SetHeight(l.h)
    local size = math.floor(st[c.sizeKey] * 0.85 + 0.5)
    local a = c.align
    l.icon:SetSize(size, size)
    l.icon:ClearAllPoints()
    l.text:ClearAllPoints()
    l.text:SetJustifyH(a)
    l.text:SetPoint(a, l, a, 0, 0)
    if a == "LEFT" then l.icon:SetPoint("LEFT", l.text, "RIGHT", 6, 0)
    else l.icon:SetPoint("RIGHT", l.text, "LEFT", -6, 0) end
end

local function Step(c, elapsed)
    local life, live = LIFE[st.speed] or LIFE.normal, c.live
    for i = #live, 1, -1 do
        local l = live[i]
        l.age = l.age + elapsed
        if l.age >= life then
            table.remove(live, i)
            Free(c, l)
        end
    end
    local corner, slot = "BOTTOM" .. c.align, 0
    for _, l in ipairs(live) do
        -- slide toward its slot (newest = bottom), plus a slow drift upward over its life
        l.y = l.y + (slot - l.y) * math.min(1, elapsed * 14)
        slot = slot + l.h
        local t = l.age / life
        l:ClearAllPoints()
        l:SetPoint(corner, c.frame, corner, 0, l.y + t * DRIFT)
        l:SetAlpha(t > 0.6 and (1 - (t - 0.6) / 0.4) or math.min(1, l.age / 0.12)) -- fades in while the others make room
    end
    if #live == 0 then c.driver:Hide() end
end
for _, c in ipairs({ inCol, outCol }) do
    c.driver:SetScript("OnUpdate", function(_, elapsed) Step(c, elapsed) end)
end

-- add one line to a column; the amount goes straight into the text (locked or not)
local function Add(c, color, kind, sign, amount, word, big, icon, school)
    local live = c.live
    local plain = not Secret(amount) and type(amount) == "number" and amount or nil
    local same = kind .. tostring(school) .. tostring(word) .. (big and "c" or "")
    -- a fast repeat joins the line before it, only possible when both numbers are plain
    local newest = live[1]
    if st.merge and plain and newest and newest.plain and newest.same == same and newest.age < MERGE_WINDOW then
        newest.plain, newest.count = newest.plain + plain, newest.count + 1
        newest.text:SetFormattedText("%s%s x%d", sign, CT.Number(newest.plain), newest.count)
        newest.age = 0
        return
    end
    if #live == 0 then PlaceColumn(c) end -- what sits above the frame may have changed since the last one
    local l = NewLine(c)
    CT.Font(l.text, st[c.sizeKey], big)
    l.text:SetTextColor(color[1], color[2], color[3])
    if not CT.Fill(l.text, kind, sign, amount, word) then Free(c, l) return end
    local on = icon and st.icons and kind ~= "word" or false
    if on then l.icon:SetTexture(icon) end
    l.icon:SetShown(on); l.edge:SetShown(on)
    l.h = LineHeight(c, big)
    LayLine(c, l)
    l.age, l.y = 0, -6 -- starts a little low (never on the frame) and slides up into the bottom slot
    l.same, l.plain, l.count = same, plain, 1
    l:ClearAllPoints()
    l:SetPoint("BOTTOM" .. c.align, c.frame, "BOTTOM" .. c.align, 0, l.y)
    l:SetAlpha(0)
    l:Show()
    table.insert(live, 1, l)
    while #live > st.lines do Free(c, table.remove(live)) end
    c.driver:Show()
end

--------------------------------------------------------------------------------
-- Hits on you
--------------------------------------------------------------------------------
local function Wanted(kind)
    if kind == "heal" then return s.heals end
    if kind == "word" then return s.misses end
    return kind ~= nil
end

local function OnYou(action, flag, amount, rawSchool)
    local kind, word, big, school = CT.Read(action, flag, amount, rawSchool)
    if not Wanted(kind) then return end
    if IsStill("you") then Still.Show("player", kind, amount, word, big, school) end
    if Rises("you") then
        if kind == "heal" then Add(inCol, C.heal, kind, "+", amount, word, big, HEAL_ICON, school)
        elseif kind == "word" then Add(inCol, C.word, kind, "", amount, word)
        else Add(inCol, C.hurt, kind, "-", amount, word, big, school and SCHOOL_ICON[school], school) end
    end
end

--------------------------------------------------------------------------------
-- Your hits on enemies
--------------------------------------------------------------------------------
local LINE_WINDOW = 0.15  -- a log line this close to a hit (before or after) marks it as yours
local HOLD = 0.18         -- a group hit waits this long for its line
local SWING_WINDOW = 0.8  -- a physical hit this soon after your swing takes the weapon icon
local CAST_WINDOW = 3.0   -- a spell hit this soon after your cast takes the spell's icon

local function Bool(v) return type(v) == "boolean" and not Secret(v) and v end
local function Grouped() return Bool(IsInGroup()) or false end
local function Hostile(unit)
    local ok, yes = pcall(UnitCanAttack, "player", unit)
    return ok and Bool(yes) or false
end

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
    if C_Spell and C_Spell.GetSpellTexture then return (C_Spell.GetSpellTexture(id)) end
    if GetSpellTexture then return (GetSpellTexture(id)) end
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
local function LogAvailable()
    return C_CombatLog and C_CombatLog.SetFilteredEventsEnabled and C_CombatLog.AreFilteredEventsEnabled and true or false
end
local function KeepLog()
    if not LogAvailable() then return end
    local want = Rises("target") and st.groupMode == "matched" and Grouped()
    if not want and not logOurs then return end
    local ok, on = pcall(C_CombatLog.AreFilteredEventsEnabled)
    if not ok or Secret(on) then return end
    if want and not on then
        pcall(C_CombatLog.SetFilteredEventsEnabled, true); logOurs = true
    elseif not want then
        local win = _G.COMBATLOG
        if on and not (win and win.IsShown and Bool(win:IsShown())) then pcall(C_CombatLog.SetFilteredEventsEnabled, false) end
        logOurs = false
    end
end
local function LineNear(t)
    for i = #lineTimes, 1, -1 do
        if math.abs(lineTimes[i] - t) <= LINE_WINDOW then return true end
    end
    return false
end

-- one hit on an enemy that is yours: pick its look
local function DrawOut(h)
    local physical
    if h.school ~= nil then physical = (h.school == 1) end
    local icon = ClaimIcon(physical, h.t) -- a miss still uses up its swing / cast
    local color = h.kind == "word" and C.word or physical == false and C.spell or C.melee
    Add(outCol, color, h.kind, "", h.amount, h.word, h.big, icon, h.school)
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
    if not held[1] then holdDriver:Hide() end
end)

local function OnEnemy(unit, action, flag, amount, rawSchool)
    if unit == "target" and targetPlate then return end -- its plate reports the same hit
    if not Hostile(unit) then return end
    local kind, word, big, school = CT.Read(action, flag, amount, rawSchool)
    if kind == "heal" or not Wanted(kind) then return end -- heals on enemies: not yours to show
    local h = { t = GetTime(), kind = kind, word = word, amount = amount, big = big, school = school }
    if not Grouped() then DrawOut(h) return end
    if st.groupMode ~= "matched" or not LogAvailable() then return end
    held[#held + 1] = h
    holdDriver:Show()
end

-- does the target get the still number? When it is picked; also with rising numbers for what those can't show: a
-- friend (your heals on him), and a group where your hits can't be told apart.
local function StillOnTarget()
    if IsStill("target") then return true end
    if not Rises("target") then return false end
    if not Hostile("target") then -- not for yourself: your own side shows those
        local ok, me = pcall(UnitIsUnit, "target", "player")
        return not (ok and Bool(me))
    end
    return Grouped() and (st.groupMode == "still" or (st.groupMode == "matched" and not LogAvailable()))
end
local function OnTarget(action, flag, amount, rawSchool)
    if not StillOnTarget() then return end
    local kind, word, big, school = CT.Read(action, flag, amount, rawSchool)
    if Wanted(kind) then Still.Show("target", kind, amount, word, big, school) end
end

--------------------------------------------------------------------------------
-- Events. The ones that only serve your rising hits are listened to only while those are on.
--------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
local OUT_EVENTS = { "PLAYER_SWING", "COMBAT_LOG_MESSAGE", "GROUP_ROSTER_UPDATE" }
local ticker

local function Apply()
    local out = Rises("target")
    for _, e in ipairs(OUT_EVENTS) do pcall(out and ev.RegisterEvent or ev.UnregisterEvent, ev, e) end -- an event this client doesn't have is skipped
    if out then pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_SUCCEEDED", "player") else pcall(ev.UnregisterEvent, ev, "UNIT_SPELLCAST_SUCCEEDED") end
    -- the game turns the log feed off when its Combat Log tab hides, so check now and then
    if out and not ticker then ticker = C_Timer.NewTicker(2, function() pcall(KeepLog) end)
    elseif ticker and not out then ticker:Cancel(); ticker = nil end
    pcall(KeepLog)
    for _, c in ipairs({ inCol, outCol }) do
        PlaceColumn(c)
        local m = CUI.movers and CUI.movers[c == inCol and "scrolltext" or "scrolltext_out"]
        if m then m.disabled = not (Rises(c == inCol and "you" or "target") and st[c.whereKey] == c.ownSpot) end
    end
    Still.Moved()
end
CT.Apply = Apply

for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "UNIT_COMBAT", "PLAYER_TARGET_CHANGED",
    "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, event, unit, ...)
    if event == "UNIT_COMBAT" then
        -- this one comes for every raid member too: only three kinds of unit matter
        if Secret(unit) then return end
        if unit == "player" then
            lastPlayerHit = GetTime()
            pcall(OnYou, ...)
        elseif unit == "target" then
            pcall(OnTarget, ...)
            if Rises("target") then pcall(OnEnemy, unit, ...) end
        elseif plates[unit] and Rises("target") then
            pcall(OnEnemy, unit, ...)
        end
    elseif event == "COMBAT_LOG_MESSAGE" then
        local now = GetTime()
        while lineTimes[1] and now - lineTimes[1] > 1 do table.remove(lineTimes, 1) end
        lineTimes[#lineTimes + 1] = now
        if #lineTimes > 40 then table.remove(lineTimes, 1) end
    elseif event == "PLAYER_SWING" then
        local kind = ...
        local slot = (not Secret(kind) and kind ~= nil and SWING_KIND[kind]) or 16
        swings[#swings + 1] = { t = GetTime(), slot = slot }
        if #swings > 6 then table.remove(swings, 1) end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local _, spell = ...
        if unit ~= "player" or Secret(spell) or type(spell) ~= "number" then return end
        if SHOT_SPELLS[spell] then
            swings[#swings + 1] = { t = GetTime(), slot = SHOT_SPELLS[spell] }
        else
            casts[#casts + 1] = { t = GetTime(), icon = SpellIcon(spell) }
            if #casts > 6 then table.remove(casts, 1) end
        end
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        if type(unit) == "string" and not Secret(unit) then plates[unit] = true; FindTargetPlate() end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        if type(unit) == "string" and not Secret(unit) then
            plates[unit] = nil
            if targetPlate == unit then targetPlate = nil end
        end
    elseif event == "PLAYER_TARGET_CHANGED" then
        Still.Clear("target") -- the old target's number has no place on the new one
        FindTargetPlate()
    elseif event == "GROUP_ROSTER_UPDATE" then
        pcall(KeepLog)
    elseif event == "PLAYER_ENTERING_WORLD" then
        Still.Build(); Apply(); pcall(Game.Apply)
    elseif event == "PLAYER_REGEN_ENABLED" then
        Game.AfterCombat()
    end
end)

--------------------------------------------------------------------------------
-- Examples
--------------------------------------------------------------------------------
local function Examples()
    local weapon = GetInventoryItemTexture("player", 16) or SCHOOL_ICON[1]
    local you = { { "hit", 119, nil, false, 1 }, { "word", 0, CT.Word("DODGE") }, { "hit", 342, CT.Word("BLOCK"), false, 1 },
        { "heal", 486 }, { "hit", 1204, nil, true, 4 } }
    local out = { { "hit", 143, nil, false, 1 }, { "hit", 512, nil, false, 4 }, { "word", 0, CT.Word("PARRY") }, { "hit", 1284, nil, true, 1 } }
    local function Play(list, unit, side, col)
        for i, e in ipairs(list) do
            C_Timer.After((i - 1) * 0.35, function()
                local kind, amount, word, big, school = e[1], e[2], e[3], e[4], e[5]
                if not Wanted(kind) then return end
                if IsStill(side) then Still.Show(unit, kind, amount, word, big, school) end
                if Rises(side) then
                    local mine = unit == "player"
                    local color = kind == "word" and C.word or kind == "heal" and C.heal or mine and C.hurt or school == 1 and C.melee or C.spell
                    Add(col, color, kind, kind == "heal" and "+" or mine and kind == "hit" and "-" or "", amount, word, big,
                        kind == "heal" and HEAL_ICON or (not mine and school == 1 and weapon) or SCHOOL_ICON[school], school)
                end
            end)
        end
    end
    Play(you, "player", "you", inCol)
    Play(out, "target", "target", outCol)
end
CT.Examples = Examples

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Combat Text", function(page)
    local ft, gt = CT.ft, CT.gt
    local width, y = 480, -4
    local X = 200
    local picks = {}
    local function Head(text) W.Header(page, text, width):SetPoint("TOPLEFT", 0, y); y = y - 32 end
    local function Pick(label, options, get, set)
        local l = W.Text(page, 12, T.accent)
        l:SetPoint("TOPLEFT", 4, y - 4)
        l:SetText(label)
        local d = W.Dropdown(page, 270, options, get, function(v) set(v); Apply() end)
        d:SetPoint("TOPLEFT", X, y)
        y = y - 30
        return d
    end
    local function Step_(label, t, key, lo, hi, step, suffix, after)
        W.Stepper(page, label, function() return t[key] end, function(v) t[key] = v; if after then after() end end, lo, hi, step or 1, suffix)
            :SetPoint("TOPLEFT", 4, y)
        y = y - 28
    end
    local function Check(label, t, key, after)
        local c = W.Checkbox(page, label, function() return t[key] end, function(on) t[key] = on and true or false; if after then after() end end)
        c:SetPoint("TOPLEFT", 4, y)
        y = y - 26
        return c
    end
    local LOOKS = { { "rise", "Rising numbers" }, { "still", "One still number" }, { "both", "Both" }, { "off", "Off" } }
    local function Look(side) return function() return s[side] end, function(v) s[side] = v; s.auto = nil end end

    Head("Hits on you")
    Pick("Show as", LOOKS, Look("you"))
    Pick("Rising numbers sit", { { "player", "Above the player frame" }, { "free", "In their own spot (layout mode)" } },
        function() return st.anchor end, function(v) st.anchor = v end)
    Step_("Size of rising numbers", st, "size", 10, 36)

    y = y - 8
    Head("Hits on your target")
    Pick("Show as", LOOKS, Look("target"))
    Pick("Rising numbers sit", { { "target", "Above the target frame" }, { "fixed", "In their own spot (layout mode)" } },
        function() return st.outAnchor end, function(v) st.outAnchor = v end)
    Pick("Rising numbers in a group", { { "matched", "Only my own hits" }, { "still", "Still number, everyone's hits" }, { "off", "Nothing" } },
        function() return st.groupMode end, function(v) st.groupMode = v end)
    Step_("Size of rising numbers", st, "outSize", 10, 40)

    y = y - 8
    Head("Both sides")
    Check("Show heals", s, "heals")
    Check("Show Miss, Dodge, Parry, Block and the like", s, "misses")
    Pick("Numbers line up", { { "inner", "Toward the middle of the screen" }, { "outer", "On the outer edges" } },
        function() return st.side end, function(v) st.side = v end)
    local test = W.Button(page, 160, 24, "Show examples")
    test:SetPoint("TOPLEFT", 4, y - 4)
    test:SetScript("OnClick", function() Examples() end)
    y = y - 40

    Head("Rising numbers")
    Pick("Speed", { { "fast", "Fast" }, { "normal", "Normal" }, { "slow", "Slow" } },
        function() return st.speed end, function(v) st.speed = v end)
    Step_("Lines at most", st, "lines", 1, 8)
    Check("Weapon, spell and school icons", st, "icons")

    y = y - 8
    Head("Still number")
    Pick("Position", { { "above", "Above the frame" }, { "bar", "In the middle of the health bar" } },
        function() return ft.pos end, function(v) ft.pos = v end)
    Step_("Size", ft, "size", 10, 48)
    Step_("Move up (+) or down (-)", ft, "offset", -20, 20, 1, nil, Still.Moved)
    Step_("How long it stays (tenths of a second)", ft, "hold", 3, 40)

    y = y - 8
    Head("The game's own numbers over enemies")
    local gameDrop = Pick("Show", { { "off", "None" }, { "pick", "The ones ticked below" }, { "game", "Leave them to the game" } },
        function() return s.game end, function(v)
            s.game = v
            if v == "game" then
                pcall(Game.Restore)
                CUI:Print("The game's combat text settings are back. The old font returns after a game restart.")
            end
            pcall(Game.Apply)
            for _, c in ipairs(picks) do c:SetActive(v == "pick") end
        end)
    for _, o in ipairs({ { "My damage", "damage" }, { "Miss, Dodge, Parry and the like", "misses" }, { "My pet's damage", "pets" },
        { "Damage over time", "dots" }, { "Heals", "heals" } }) do
        picks[#picks + 1] = Check(o[1], gt, o[2], function() pcall(Game.Apply) end)
    end
    for _, c in ipairs(picks) do c:SetActive(s.game == "pick") end
    Check("Use the Cys font (after a game restart)", gt, "font")
    Step_("Size (% of the game's)", gt, "scale", 50, 150, 5, "%", function() pcall(Game.Apply) end)
    if Game.HasSpread() then
        Step_("Spread (0 = straight up)", gt, "spreadPct", 0, 100, 10, "%", function() pcall(Game.Apply) end)
    end
    Check("Hide the game's floating text on my own character", st, "hideBlizz", function() pcall(Game.Apply) end)
    y = y - 8

    W.Notes(page, 4, y, width, "", {
        { "One number per hit", "pick one look per side. Both puts the still number at the other end of the frame, so the two never overlap." },
        { "Colors", "soft red = damage you take, green = heals, white = weapon hits, yellow = spells. Crits are bigger." },
        { "Your own hits", "the game doesn't tell addons who dealt a hit. Alone, every hit on your target or a nameplate is yours. In a group a hit counts when your own combat log line comes with it, so keep the Combat Log tab's filter on My actions (the game's default). A teammate's hit in the same instant can slip through." },
        { "Still number on the target", "shows every hit your target takes, not only yours. With rising numbers it also shows heals and hits on friendly targets." },
        { "Room above the frames", "the numbers start above trinkets, buffs or anything else you placed there." },
        { "Needs", "the Unit Frames module, or for rising numbers a spot of their own in layout mode." },
    })
    page.gameDrop = gameDrop
end, function() end)
do -- the three old pages still open this one
    local def = CUI.pages[#CUI.pages]
    def.aliases = { ["Game Combat Text"] = true, ["Frame Combat Text"] = true, ["Scrolling Combat Text"] = true }
end
Apply()
end

CysUI:RegisterModule({
    key = "combattext", name = "Combat Text",
    desc = "Damage, heals and misses as numbers above your player and target frames: rising, or one still number. Also sets the game's own numbers over enemies.",
    open = function() CysUI:OpenConfig("Combat Text") end,
    body = function()
        local CUI = CysUI
        if not CUI.CombatText.Setup() then -- the three old modules were all off on this character
            CUI.modules.combattext.loadedEnabled = false
            return
        end
        if CysUIDB.perf and CUI.Perf then pcall(setfenv, Body, CUI.Perf.Env("combattext")) end -- measuring mode
        CUI.CombatText.Game.Font()
        Body()
    end,
})
