--------------------------------------------------------------------------------
-- Cys's UI - Druid Buffs
--
-- A small strip that only shows when one of your buffs is needed, and never in combat:
--   * Mark of the Wild: someone near you lacks it or it is running out. Click = Gift of the Wild (one cast for the
--     whole party and raid on WoW Forever) when enough people need it, else Mark on the next person.
--     Right-click = always Mark on one person.
--   * Thorns: one button per person marked as tank (Tank role, Main Tank, or marked by you), and yourself in the
--     open world. Nobody else.
-- On a ready check Thorns already shows with a few minutes left, so it doesn't drop in the middle of the pull.
-- Hidden in towns, on a mount, on a flight and while dead. Settings: /cui -> Druid Buffs. /cuidruid tank marks your target.
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "druidbuffs", name = "Druid Buffs", class = "DRUID",
    desc = "Druid only: click-to-cast Mark / Gift of the Wild and Thorns. Shows only when someone needs the buff or it is about to run out, and never in combat. Thorns is for people marked as tank, and for you in the open world.",
    open = function() CysUI:OpenConfig("Druid Buffs") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T
local Compat = CysUICompat
local Secret = Compat.Secret
local floor, max, min = math.floor, math.max, math.min

CysUIDB.buffHelper = CysUIDB.buffHelper or {}
CysUIDB.buffHelper.tanks = CysUIDB.buffHelper.tanks or {}
local tanks = CysUIDB.buffHelper.tanks -- the same list as the Buff Helper's, so your paladin knows your tanks too
CysUIDB.druidBuffs = CysUIDB.druidBuffs or {}
local db = CysUIDB.druidBuffs
for k, v in pairs({ mark = true, thorns = true, selfWorld = true, giftAt = 3, markEarly = 5, thornsEarly = 60,
                    readyEarly = 5, height = 34 }) do
    if db[k] == nil then db[k] = v end
end

local MARK, GIFT, THORNS = "Mark of the Wild", "Gift of the Wild", "Thorns"
local MARK_ICON, GIFT_ICON, THORNS_ICON = 1126, 21849, 467
local GIFT2 = 21850                            -- rank 2 (level 60) uses another reagent than rank 1
local THORNROOT, BERRIES = 17026, 17021
local SETTLE = 1.5                             -- a buff has to be gone this long: buffs read empty for a moment after loading
local MAX_THORNS = 5
local GOLD, RED, GREY = { 0.949, 0.769, 0.227 }, { 1, 0.42, 0.37 }, W.GREY

--------------------------------------------------------------------------------
-- Reading the game
--------------------------------------------------------------------------------
local known = {}
local function ScanSpells() known = Compat.KnownSpells() end

-- "none", "has" (with the seconds left when the game tells) or nil when it won't say: nil never counts as missing
local function State(unit, buff)
    local GetBy = C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName
    for _, n in ipairs(GetBy and buff.names or {}) do
        local ok, a = pcall(GetBy, unit, n, "HELPFUL")
        if ok and Secret(a) then return "has" end
        if ok and a then
            local exp = a.expirationTime
            if Secret(exp) or type(exp) ~= "number" or exp <= 0 then return "has" end
            return "has", exp - GetTime()
        end
    end
    local has = Compat.HasBuff(unit, buff.names, buff.ids)
    if has == nil then return nil end
    return has and "has" or "none"
end

local function Units()
    local units = { "player" }
    if IsInRaid() then
        units = {}
        for i = 1, GetNumGroupMembers() do units[i] = "raid" .. i end
    elseif IsInGroup() then
        for i = 1, GetNumSubgroupMembers() do units[#units + 1] = "party" .. i end
    end
    return units
end

local function Name(unit)
    local n = UnitName(unit)
    if n == nil or Secret(n) then return nil end
    return n
end

-- marked as tank: the group's Tank role, Main Tank, or your own mark. No guessing from forms or stances.
local function MarkedTank(unit, name)
    if name and tanks[name] then return true end
    if UnitGroupRolesAssigned then
        local ok, r = pcall(UnitGroupRolesAssigned, unit)
        if ok and not Secret(r) and r == "TANK" then return true end
    end
    if GetPartyAssignment then
        local ok, mt = pcall(GetPartyAssignment, "MAINTANK", unit)
        if ok and not Secret(mt) and mt then return true end
    end
    return false
end

local function InRange(spell, unit)
    if UnitIsUnit(unit, "player") then return true end
    local f = C_Spell and C_Spell.IsSpellInRange or IsSpellInRange
    if f then
        local ok, r = pcall(f, spell, unit)
        if ok and not Secret(r) and r ~= nil then return r == true or r == 1 end
    end
    return true
end

local function Reagent()
    local rank2 = C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(GIFT2)
    local id = rank2 and THORNROOT or BERRIES
    local n = GetItemCount and GetItemCount(id) or 0
    return (type(n) == "number" and not Secret(n)) and n or 0, rank2 and "Thornroot" or "Wild Berries"
end

-- known, and the reagent is there (or a perk made it free: then the game calls the spell usable without one)
local function GiftReady(count)
    if not known[GIFT] then return false end
    if count > 0 then return true end
    local f = C_Spell and C_Spell.IsSpellUsable
    local ok, usable = pcall(f or function() return false end, GIFT)
    return ok and usable == true
end

--------------------------------------------------------------------------------
-- Who needs what
--------------------------------------------------------------------------------
local readyUntil = 0
local gone = {}      -- [buff .. name] = when it was first seen missing
local rows = {}      -- what to show: { spell, unit, ... }, top to bottom
local Later

local function Ready() return GetTime() < readyUntil end

-- the seconds left when it is needed now (0 = missing), else nil. `can` = false when the game won't say.
local function Needs(unit, name, key, early)
    local st, left = State(unit, Compat.BUFFS[key])
    local id = key .. name
    if st == "none" then
        local now = GetTime()
        gone[id] = gone[id] or now
        if now - gone[id] >= SETTLE then return 0, true end
        Later(SETTLE)
        return nil, true
    end
    gone[id] = nil
    if left and left < early then return max(left, 1), true end
    return nil, st ~= nil
end

local function Quiet()
    if UnitIsDeadOrGhost("player") or (UnitOnTaxi and UnitOnTaxi("player")) then return true end
    if Ready() then return false end
    return (IsResting and IsResting()) or (IsMounted and IsMounted()) or false
end

local function Collect()
    wipe(rows)
    if Quiet() then return end
    local doMark = db.mark and known[MARK]
    local doThorns = db.thorns and known[THORNS]
    if not (doMark or doThorns) then return end
    local markEarly = db.markEarly * 60
    local thornsEarly = Ready() and max(db.thornsEarly, db.readyEarly * 60) or db.thornsEarly
    local world = db.selfWorld and not IsInInstance()

    local need, near, total, thorns = {}, {}, 0, {}
    for _, u in ipairs(Units()) do
        local name = Name(u)
        if name and UnitExists(u) and UnitIsConnected(u) and not UnitIsDeadOrGhost(u) and UnitIsVisible(u) then
            local _, class = UnitClass(u)
            local me = UnitIsUnit(u, "player") and true or false
            if doMark then
                local left, can = Needs(u, name, "motw", markEarly)
                if can then total = total + 1 end
                if left then
                    local p = { unit = u, name = name, class = class, left = left, me = me }
                    need[#need + 1] = p
                    if InRange(MARK, u) then near[#near + 1] = p end
                end
            end
            if doThorns and ((me and world) or MarkedTank(u, name)) then
                local left = Needs(u, name, "thorns", thornsEarly)
                if left and InRange(THORNS, u) then
                    thorns[#thorns + 1] = { kind = "thorns", spell = THORNS, icon = THORNS_ICON, unit = u, name = name,
                                            class = class, left = left, me = me, at = GetTime() }
                end
            end
        end
    end

    local function Order(a, b)
        if a.left ~= b.left then return a.left < b.left end
        return a.name < b.name
    end
    if #need > 0 then
        table.sort(need, Order)
        table.sort(near, Order)
        local count, reagent = Reagent()
        local gift = #need >= db.giftAt and GiftReady(count)
        local first = near[1]
        if gift or first then
            local row = { kind = gift and "gift" or "mark", need = need, total = total, count = count, reagent = reagent,
                          icon = gift and GIFT_ICON or MARK_ICON, spell = gift and GIFT or MARK,
                          unit = gift and "player" or first.unit, one = first and first.unit, at = GetTime() }
            if not gift then row.name, row.class, row.left, row.me = first.name, first.class, first.left, first.me end
            rows[1] = row
        end
    end
    table.sort(thorns, Order)
    for i = 1, min(#thorns, MAX_THORNS) do rows[#rows + 1] = thorns[i] end
end

--------------------------------------------------------------------------------
-- The strip
--------------------------------------------------------------------------------
local MAXROWS = MAX_THORNS + 1
local function Size() return floor(db.height * 5.9 + 0.5), db.height end

local anchor = CreateFrame("Frame", "CysDruidBuffsAnchor", UIParent)
do
    local w, h = Size()
    anchor:SetSize(w, h * 3 + 6) -- keeps its size: rows fill it from the top, so nothing jumps around
end
anchor:SetPoint("CENTER", UIParent, "CENTER", 0, 150)
CUI:RegisterMovable(anchor, "druidbuffs", "Druid Buffs", { point = "CENTER", x = 0, y = 150 })

local holder = CreateFrame("Frame", "CysDruidBuffsStrip", anchor, "SecureHandlerStateTemplate")
holder:SetAllPoints()
RegisterStateDriver(holder, "visibility", "[combat] hide; show") -- the game hides it the moment a fight starts

local function Clock(s)
    s = max(0, floor(s))
    return format("%d:%02d", floor(s / 60), s % 60)
end

local function Left(d) -- seconds left right now
    return d.left > 0 and max(0, d.left - (GetTime() - d.at)) or 0
end

local function Value(b)
    local d = b.info
    if not d then return end
    if d.kind == "gift" then
        b.value:SetText((d.total - #d.need) .. " / " .. d.total)
        b.value:SetTextColor(0.95, 0.95, 0.95)
    elseif Left(d) > 0 then
        b.value:SetText(Clock(Left(d)))
        b.value:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    else
        b.value:SetText("Missing")
        b.value:SetTextColor(RED[1], RED[2], RED[3])
    end
end

local function Tip(b)
    local d = b.info
    if not d then return end
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:AddLine(d.spell, 1, 0.82, 0)
    if d.need then
        for i = 1, min(#d.need, 15) do
            local p = d.need[i]
            local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[p.class] or { r = 1, g = 1, b = 1 }
            GameTooltip:AddDoubleLine(p.name, p.left > 0 and Clock(max(0, p.left - (GetTime() - d.at))) or "missing",
                c.r, c.g, c.b, 0.95, 0.95, 0.95)
        end
        if #d.need > 15 then GameTooltip:AddLine("and " .. (#d.need - 15) .. " more", 0.95, 0.95, 0.95) end
        if d.kind == "gift" then
            GameTooltip:AddLine("Click: Gift of the Wild for everyone", 0.63, 0.65, 0.69)
            if d.one then GameTooltip:AddLine("Right-click: Mark on one person", 0.63, 0.65, 0.69) end
        else
            GameTooltip:AddLine("Click: Mark on " .. (d.me and "you" or d.name), 0.63, 0.65, 0.69)
        end
    else
        GameTooltip:AddLine("Click: Thorns on " .. (d.me and "you" or d.name), 0.63, 0.65, 0.69)
    end
    GameTooltip:Show()
end

local btns = {}
local function Btn(i)
    local b = btns[i]
    if b then return b end
    b = CreateFrame("Button", "CysDruidBuffsButton" .. i, holder, "SecureActionButtonTemplate")
    b:RegisterForClicks("AnyUp")
    b:SetAttribute("useOnKeyDown", false)
    b:SetAttribute("*type1", "spell")
    b:SetAttribute("*type2", "spell")
    W.Texture(b, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.92 }):SetAllPoints()
    b.edge = W.Border(b, 1, T.border, "OVERLAY")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.icon:SetPoint("LEFT", 3, 0)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    b.hl:SetColorTexture(1, 1, 1, 0.07)
    b.top = W.Text(b, 12, T.text)
    b.sub = W.Text(b, 10, GREY)
    b.value = W.Text(b, 13, T.text, "RIGHT")
    b.value:SetPoint("RIGHT", -8, 0)
    for _, fs in ipairs({ b.top, b.sub }) do fs:SetWordWrap(false) end
    b.top:SetPoint("BOTTOMLEFT", b.icon, "RIGHT", 8, 0)
    b.top:SetPoint("RIGHT", b.value, "LEFT", -6, 0)
    b.sub:SetPoint("TOPLEFT", b.icon, "RIGHT", 8, -1)
    b.sub:SetPoint("RIGHT", b.value, "LEFT", -6, 0)
    b:SetScript("OnEnter", Tip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:Hide()
    btns[i] = b
    return b
end

local function Paint()
    if InCombatLockdown() then return end
    Collect()
    local w, h = Size()
    anchor:SetSize(w, h * 3 + 6)
    for i = 1, min(#rows, MAXROWS) do
        local d, b = rows[i], Btn(i)
        b.info = d
        b:SetAttribute("*spell1", d.spell)
        b:SetAttribute("*unit1", d.unit)
        b:SetAttribute("*spell2", d.need and MARK or d.spell)
        b:SetAttribute("*unit2", d.need and (d.one or "player") or d.unit)
        b:SetSize(w, h)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -(i - 1) * (h + 3))
        b.icon:SetSize(h - 6, h - 6)
        b.icon:SetTexture((GetSpellTexture and GetSpellTexture(d.icon)) or "Interface\\Icons\\Spell_Nature_Regeneration")
        local k = h / 34
        b.top:SetFont(Compat.Font(), Compat.FontSize(floor(12 * k + 0.5)), "")
        b.sub:SetFont(Compat.Font(), Compat.FontSize(floor(10 * k + 0.5)), "")
        b.value:SetFont(Compat.Font(), Compat.FontSize(floor(13 * k + 0.5)), "")
        if d.kind == "gift" then
            b.top:SetText(GIFT)
            b.top:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
            b.sub:SetText(#d.need .. " need it" .. (d.count > 0 and (", " .. d.count .. " " .. d.reagent) or ""))
        else
            local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[d.class] or { r = 1, g = 1, b = 1 }
            b.top:SetText(d.me and "You" or d.name)
            b.top:SetTextColor(c.r, c.g, c.b)
            local more = d.need and #d.need - 1 or 0
            b.sub:SetText(d.spell .. (more > 0 and (", " .. more .. " more") or ""))
        end
        Value(b)
        b:Show()
        if GameTooltip:IsShown() and GameTooltip:GetOwner() == b then Tip(b) end
    end
    for i = #rows + 1, #btns do
        btns[i].info = nil
        btns[i]:Hide()
    end
end

local pending = {}
function Later(s)
    if pending[s] then return end
    pending[s] = true
    C_Timer.After(s, function() pending[s] = nil; Paint() end)
end
local function Soon() Later(0.3) end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED", "UNIT_AURA", "SPELLS_CHANGED",
                     "PLAYER_ROLES_ASSIGNED", "PLAYER_UPDATE_RESTING", "PLAYER_MOUNT_DISPLAY_CHANGED", "READY_CHECK",
                     "READY_CHECK_FINISHED", "PLAYER_ALIVE", "PLAYER_UNGHOST" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, e, arg1, arg2)
    if e == "UNIT_AURA" then
        -- your own buffs always; the others' only while the strip is up (a cast of yours landed). The ticker does the rest.
        if InCombatLockdown() or Secret(arg1) or (arg1 ~= "player" and #rows == 0) then return end
    elseif e == "READY_CHECK" then
        readyUntil = GetTime() + ((type(arg2) == "number" and not Secret(arg2)) and arg2 or 30)
    elseif e == "READY_CHECK_FINISHED" then
        readyUntil = min(readyUntil, GetTime() + 10) -- a moment to still click it
    elseif e == "SPELLS_CHANGED" or e == "PLAYER_ENTERING_WORLD" then
        ScanSpells()
        if e == "PLAYER_ENTERING_WORLD" then wipe(gone) end
    end
    Soon()
end)
local beat = 0
C_Timer.NewTicker(1, function()
    if InCombatLockdown() then return end
    beat = beat + 1
    if beat % 2 == 0 then Paint() return end
    for i = 1, #rows do if btns[i] then Value(btns[i]) end end
end)
ScanSpells()

--------------------------------------------------------------------------------
-- Tank marks: /cuidruid and the settings page
--------------------------------------------------------------------------------
local function TankList()
    local t = {}
    for n in pairs(tanks) do t[#t + 1] = n end
    table.sort(t)
    return #t > 0 and table.concat(t, ", ") or "nobody"
end

local onTanks
local function ToggleTank(n)
    if not n or n == "" then
        n = UnitExists("target") and UnitIsPlayer("target") and Name("target")
        if not n then CUI:Print("Druid Buffs: target a player first, or type /cuidruid tank Name.") return end
    else
        n = n:sub(1, 1):upper() .. n:sub(2)
    end
    tanks[n] = not tanks[n] or nil
    CUI:Print(format("Druid Buffs: %s is %s marked as a tank. Marked: %s.", n, tanks[n] and "now" or "no longer", TankList()))
    if onTanks then onTanks() end
    Soon()
end
local function ClearTanks()
    wipe(tanks)
    CUI:Print("Druid Buffs: your tank marks are cleared.")
    if onTanks then onTanks() end
    Soon()
end

SLASH_CYSUIDRUID1 = "/cuidruid"
SlashCmdList.CYSUIDRUID = function(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = (cmd or ""):lower()
    if cmd == "tank" then ToggleTank(rest)
    elseif cmd == "clear" then ClearTanks()
    elseif cmd == "check" then
        for _, u in ipairs(Units()) do
            local n = Name(u)
            if n then
                local m, ml = State(u, Compat.BUFFS.motw)
                local t, tl = State(u, Compat.BUFFS.thorns)
                local function Say(s, l) return s == nil and "can't tell" or s == "none" and "missing" or l and Clock(l) or "on" end
                CUI:Print(format("%s: Mark %s, Thorns %s%s", n, Say(m, ml), Say(t, tl), MarkedTank(u, n) and " (tank)" or ""))
            end
        end
    else
        CUI:Print("/cuidruid tank [Name]: mark or unmark a tank (your target if no name). /cuidruid clear: clear your marks. /cuidruid check: what the game says about everyone's Mark and Thorns.")
    end
end

-- for the Missing list: the strip already takes care of Mark
CUI.DruidBuffs = { CoversMark = function() return db.mark and known[MARK] and true or false end }

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Druid Buffs", function(page)
    local width = 480
    local y = -4
    local function Head(text) W.Header(page, text, width):SetPoint("TOPLEFT", 0, y) y = y - 32 end
    local function Check(text, key)
        W.Checkbox(page, text, function() return db[key] end, function(v) db[key] = v and true or false; Soon() end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    local function Step(text, key, lo, hi, step, suffix)
        W.Stepper(page, text, function() return db[key] end, function(v) db[key] = v; Soon() end, lo, hi, step, suffix):SetPoint("TOPLEFT", 4, y)
        y = y - 30
    end

    Head("Mark of the Wild")
    Check("Show Mark / Gift of the Wild", "mark")
    Step("Show with less left than", "markEarly", 0, 30, 1, " min")
    Step("Gift when this many need it", "giftAt", 2, 10, 1, "")
    y = y - 10

    Head("Thorns")
    Check("Show Thorns for people marked as tank", "thorns")
    Check("Thorns on yourself in the open world", "selfWorld")
    Step("Show with less left than", "thornsEarly", 0, 300, 15, " s")
    Step("On a ready check, less than", "readyEarly", 0, 9, 1, " min")
    y = y - 10

    Head("Your tank marks")
    local list = W.Text(page, 12, T.text)
    list:SetPoint("TOPLEFT", 4, y)
    list:SetWidth(width - 8)
    onTanks = function() list:SetText("Marked by you: " .. TankList()) end
    onTanks()
    y = y - 26
    local mark = W.Button(page, 170, 24, "Mark / unmark target")
    mark:SetPoint("TOPLEFT", 4, y)
    mark:SetScript("OnClick", function() ToggleTank() end)
    local clear = W.Button(page, 110, 24, "Clear marks")
    clear:SetPoint("TOPLEFT", 184, y)
    clear:SetScript("OnClick", function() ClearTanks() end)
    y = y - 42

    Head("Look")
    Step("Row height", "height", 26, 48, 1, "")
    y = y - 6

    W.Notes(page, 4, y, width, "", {
        { "When it shows", "only when a buff is needed: never in combat, in towns, on a mount or on a flight. Move it in Layout mode." },
        { "Mark of the Wild", "click casts Gift of the Wild when enough people need it and you have the reagent, else Mark on the next person. Right-click always casts Mark on one person." },
        { "Thorns", "for anyone with the Tank role, a raid Main Tank, or a player you marked here or with /cuidruid tank." },
        { "Hidden buffs", "the game can hide buffs in raids, also between pulls. A buff it hides is never called missing. /cuidruid check shows what it tells." },
    })
end, function() if onTanks then onTanks() end end, "DRUID")

    end,
})
