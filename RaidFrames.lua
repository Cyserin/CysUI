--------------------------------------------------------------------------------
-- Cys's UI - Raid Frames
--
-- Flat raid frames for 10, 20 and 40 player raids, built on the game's secure group headers
-- (one per raid group) so they update, target and click in combat just like the stock ones.
--
--   10-man: groups 1-2, 100 x 48 with a mana bar     20-man: groups 1-4, 100 x 42     40-man: all 8, 82 x 38
--   Each group is one row of five (or one column, see the Groups setting).
--   "Auto" picks the layout from the highest raid group in use (checked out of combat).
--
-- What one frame shows is in the GroupLook part below; the party frames use the same look.
-- Layout changes wait for combat to end. Untick Raid Frames under /cui > Modules and reload to get Blizzard's
-- raid frames back.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local format, floor, max, min = string.format, math.floor, math.max, math.min
local Secret, Guard = CysUICompat.Secret, CysUICompat.Guard -- WoW Forever locked values
-- The raid headers would size new buttons with an initialConfigFunction snippet, but WoW Forever can't run
-- those snippets (Blizzard bug), so the buttons are sized directly instead (RF:ApplyMode).

local RF = {}
CUI.RaidFrames = RF
RF.headers = {}
local byUnit = {}   -- unit token ("raid7") -> its button

local FLAT = "Interface\\Buttons\\WHITE8X8"

local MODES = {
    ["10"] = { groups = 2, w = 100, h = 48, gap = 3, font = 13, icon = 18, role = 11, hot = 11 },
    ["20"] = { groups = 4, w = 100, h = 42, gap = 3, font = 13, icon = 18, role = 11, hot = 11 },
    ["40"] = { groups = 8, cols = 4, w = 82, h = 38, gap = 3, font = 13, icon = 18, role = 11, hot = 11 },
}
RF.MODES = MODES

-- barStyle, showHots, hotSize, hotTime, showBig and showAggro count for the party frames too
local DEFAULTS = { mode = "auto", groups = "rows", barStyle = "class", healthText = "deficit", rangeFade = true,
                   debuffIcons = true, dispelBorder = true, dispelOnly = true, roleIcons = "tankheal", roleSize = "medium", roleLook = true, roles = {}, manaWho = "healers", manaWhere = "all",
                   showHots = true, hotSize = "medium", hotTime = true, showBig = true, showAggro = true, pvpMark = "all", wAdj = 0, hAdj = 0 }

local function DB()
    CysUIDB = CysUIDB or {}
    CysUIDB.raidframes = CysUIDB.raidframes or {}
    local db = CysUIDB.raidframes
    if not db.look then -- the first run of the new look: damage role icons go (the old default showed all)
        db.look = 1
        if db.roleIcons == "all" then db.roleIcons = nil end
    end
    if db.powerBar ~= nil then -- was one switch, for every mana user on 10-man frames
        if db.powerBar == false then db.manaWho = "off" end
        db.powerBar = nil
    end
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = type(v) == "table" and {} or v end
    end
    return db
end
CUI.GroupDB = DB

--------------------------------------------------------------------------------
-- Who does what: one answer for party frames, raid frames, warnings, nameplates and the Raids tab.
-- Order: set by hand (/cysraid role), the game's role, Main Tank, what another Cys's UI user shares (CysHello.lua),
-- your own talents, other players' talents (looked at out of combat), then the class: a Priest heals, the rest is damage.
-- In a fight the game can lock who somebody is; the last answer it gave for that spot is used then.
--------------------------------------------------------------------------------
local Roles = {}
CUI.Roles = Roles
do
    local Plain, Flag = CysUICompat.Plain, CysUICompat.Flag
    local shared, seen = {}, {}   -- guid -> role: told by them / read from their talents (false = no idea)
    local kept = {}               -- what was last readable: kept[function][unit]
    local watchers = {}
    local NP = function() return CUI.Nameplates end

    local function Read(fn, unit)
        if not fn then return nil end
        local ok, v = pcall(fn, unit)
        if not ok then return nil end
        local fixed = unit == "player" or unit:find("^party%d$") or unit:find("^raid%d+$")
        local t = kept[fn]
        if not t then t = {}; kept[fn] = t end
        if Secret(v) then return fixed and t[unit] or nil end
        if fixed then t[unit] = v end
        return v
    end
    local function ClassOf(unit) local _, c = UnitClass(unit); return c end
    local function NameOf(unit) return (UnitName(unit)) end
    local function GameRole(unit) return (UnitGroupRolesAssigned(unit)) end
    function Roles.Class(unit) return Read(ClassOf, unit) end

    -- talents: points per tree, the way the game's own talent window reads them
    local HEAL, TANK, FERAL = "HEALER", "TANK", "FERAL"
    local BY_SKILL = { [613] = HEAL, [56] = HEAL, [594] = HEAL, [374] = HEAL, [573] = HEAL, [257] = TANK, [267] = TANK, [134] = FERAL }
    local BY_TAB = { WARRIOR = { false, false, TANK }, PALADIN = { HEAL, TANK, false }, PRIEST = { HEAL, HEAL, false },
        SHAMAN = { false, false, HEAL }, DRUID = { false, FERAL, HEAL } }
    local function FromTalents(class, config, tree)
        local tabs, X = BY_TAB[class], C_Traits
        if not (tabs and config and X and X.GetConfigInfo and X.GetGroupDisplayInfoByTreeID and X.GetGroupCurrencyInfo) then return nil end
        local info = X.GetConfigInfo(config)
        tree = info and info.treeIDs and info.treeIDs[1] or tree
        local groups = tree and X.GetGroupDisplayInfoByTreeID(tree)
        if type(groups) ~= "table" or #groups == 0 then return nil end
        table.sort(groups, function(a, b) return (a.orderIndex or 0) < (b.orderIndex or 0) end)
        local ids, spent, bySkill = {}, {}, false
        for i, g in ipairs(groups) do
            ids[i] = g.groupID
            if BY_SKILL[g.skillLineID or 0] then bySkill = true end
        end
        for _, g in ipairs(X.GetGroupCurrencyInfo(config, ids) or {}) do
            local c = g.currencyInfos and g.currencyInfos[1]
            spent[g.traitNodeGroupID] = c and tonumber(c.spent) or 0
        end
        local sum, damage, total = {}, 0, 0
        for i, g in ipairs(groups) do
            local n, job = spent[g.groupID] or 0, nil
            if bySkill then job = BY_SKILL[g.skillLineID or 0] else job = tabs[i] end
            total = total + n
            if job then sum[job] = (sum[job] or 0) + n else damage = max(damage, n) end
        end
        if total < 5 then return nil end
        local best, most = "DAMAGER", damage
        for job, n in pairs(sum) do if n > most then best, most = job, n end end
        return best
    end

    -- yourself. A Feral Druid is what the last fight ended in: Bear Form = tank, else damage.
    local form
    function Roles.Mine()
        local pick = CysUIDB and CysUIDB.nameplates and CysUIDB.nameplates.threat
        if pick == "tank" then return TANK end
        local class = Roles.Class("player")
        local config = C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_ClassTalents.GetActiveConfigID()
        local ok, role = pcall(FromTalents, class, config)
        if not ok then role = nil end
        if role == FERAL then role = form or nil
        -- Protection, or a Shaman with Rockbiter Weapon on (Nameplates.lua reads that)
        elseif class ~= "DRUID" and NP() and NP().autoRole == "tank" then role = TANK end
        if role == TANK and pick == "dps" then role = "DAMAGER" end
        return role
    end
    local mine -- worked out when something changes, not on every question
    local function RefreshMine() mine = Roles.Mine() end

    -- role, where it comes from
    function Roles.Get(unit)
        local name = Read(NameOf, unit)
        local hand = name and DB().roles[name]
        if hand then return hand, "hand" end
        if IsInGroup() then
            local r = UnitGroupRolesAssigned and Read(GameRole, unit)
            if r and r ~= "NONE" then return r, "game" end
        end
        if GetPartyAssignment then
            local ok, mt = pcall(GetPartyAssignment, "MAINTANK", unit)
            if ok and Flag(mt) then return "TANK", "maintank" end
        end
        local guid = Read(UnitGUID, unit)
        if guid then
            if guid == Read(UnitGUID, "player") then
                if mine then return mine, "own" end
            elseif shared[guid] then return shared[guid], "shared"
            elseif seen[guid] then return seen[guid], "talents" end
        end
        return Read(ClassOf, unit) == "PRIEST" and "HEALER" or "DAMAGER", "class"
    end

    -- what the group should know about you: nothing while the game has a role for you, everyone sees that one
    function Roles.ToShare()
        local role, how = Roles.Get("player")
        return (how == "own" or how == "hand") and role or nil
    end

    function Roles.OnChange(fn) watchers[#watchers + 1] = fn end
    local soon = false
    function Roles.Changed()
        if soon then return end
        soon = true
        C_Timer.After(0.1, function()
            soon = false
            RefreshMine()
            if NP() and NP().ForgetTanks then NP().ForgetTanks() end
            for _, fn in ipairs(watchers) do
                local ok, err = pcall(fn)
                if not ok then CysUICompat.errors[#CysUICompat.errors + 1] = "Roles: " .. tostring(err) end
            end
        end)
    end
    function Roles.Shared(guid, role)
        if shared[guid] ~= role then shared[guid] = role; Roles.Changed() end
    end

    local function Units()
        local out = {}
        if IsInRaid() then for i = 1, 40 do out[i] = "raid" .. i end
        elseif IsInGroup() then for i = 1, 4 do out[i] = "party" .. i end end
        return out
    end

    -- everyone picks a role in the game's own window; the answers come back as the game's roles
    function Roles.Poll()
        if not IsInGroup() then CUI:Print("A role check needs a group.") return end
        if not (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) then CUI:Print("Only the leader and assistants can start a role check.") return end
        if InCombatLockdown() then CUI:Print("The role check waits until you leave combat.") return end
        if type(InitiateRolePoll) ~= "function" then CUI:Print("The game has no role check here.") return end
        InitiateRolePoll()
    end

    local WHY = { hand = "set by hand", game = "the game's role", maintank = "Main Tank", shared = "shared by their Cys's UI",
        own = "your talents", talents = "their talents", class = "guess by class" }
    function Roles.Print()
        local units = Units()
        if not IsInRaid() then table.insert(units, 1, "player") end
        local n = 0
        for _, u in ipairs(units) do
            if UnitExists(u) then
                local role, how = Roles.Get(u)
                if role ~= "DAMAGER" then
                    n = n + 1
                    CUI:Print(format("%s: %s (%s)", tostring(Read(NameOf, u) or "?"), role == "TANK" and "tank" or "healer", WHY[how] or how))
                end
            end
        end
        if n == 0 then CUI:Print("Nobody counts as tank or healer. Start a role check with /cysraid rolecheck.") end
    end

    -- other players' talents: one player every few seconds, out of combat, only classes that can tank or heal and only
    -- while nothing better is known. Stays out of the way of the inspect window and other addons' inspecting.
    local asked, pending, lastAsk = {}, nil, 0
    if type(NotifyInspect) == "function" then hooksecurefunc("NotifyInspect", function() lastAsk = GetTime() end) end
    local function Look()
        if not IsInGroup() or InCombatLockdown() or not DB().roleLook or GetTime() - lastAsk < 5 then return end
        if type(NotifyInspect) ~= "function" or type(CanInspect) ~= "function" then return end
        if InspectFrame and InspectFrame:IsShown() then return end
        local _, where = IsInInstance()
        if where == "pvp" or where == "arena" then return end
        for _, u in ipairs(Units()) do
            if UnitExists(u) and Flag(UnitIsConnected(u)) and Flag(UnitIsVisible(u)) and not Flag(UnitIsUnit(u, "player")) then
                local guid = Plain(UnitGUID(u))
                local _, how = Roles.Get(u)
                if guid and how == "class" and seen[guid] == nil and BY_TAB[Roles.Class(u) or ""] and GetTime() - (asked[guid] or -99) > 60 then
                    local ok, can = pcall(CanInspect, u)
                    if ok and Flag(can) then
                        asked[guid], pending = GetTime(), guid
                        NotifyInspect(u)
                        return
                    end
                end
            end
        end
    end
    local function Inspected(guid)
        guid = Plain(guid)
        if not guid or guid ~= pending then return end
        pending = nil
        if not (C_Traits and C_Traits.HasValidInspectData and C_Traits.HasValidInspectData()) then return end
        for _, u in ipairs(Units()) do
            if UnitExists(u) and Plain(UnitGUID(u)) == guid then
                local tree
                if C_ClassTalents and C_ClassTalents.GetTraitTreeForSpec and C_SpecializationInfo and C_SpecializationInfo.GetInspectSpecialization then
                    local ok, spec = pcall(C_SpecializationInfo.GetInspectSpecialization, u)
                    if ok and spec and spec > 0 then tree = C_ClassTalents.GetTraitTreeForSpec(spec) end
                end
                local role = FromTalents(Roles.Class(u), Constants and Constants.TraitConsts and Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID or -1, tree)
                seen[guid] = role and role ~= FERAL and role or false -- cat or bear can't be told from talents
                if seen[guid] then Roles.Changed() end
                return
            end
        end
    end

    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "TRAIT_CONFIG_UPDATED",
        "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED", "INSPECT_READY" }) do pcall(ev.RegisterEvent, ev, e) end
    ev:SetScript("OnEvent", function(_, e, guid)
        if e == "INSPECT_READY" then pcall(Inspected, guid) return end
        if e == "PLAYER_REGEN_ENABLED" then
            local id = GetShapeshiftFormID and Plain(GetShapeshiftFormID())
            form = (id == 5 or id == 8) and TANK or "DAMAGER"
        elseif e == "GROUP_ROSTER_UPDATE" and not IsInGroup() then
            wipe(shared); wipe(seen); wipe(asked)
        end
        Roles.Changed()
    end)
    C_Timer.NewTicker(3, function()
        pcall(Look)
        local was = mine -- a weapon buff or a changed setting has no event of its own
        RefreshMine()
        if mine ~= was then Roles.Changed() end
    end)
end


local anchor
local hidden = CreateFrame("Frame")
hidden:Hide()

--------------------------------------------------------------------------------
-- One look for every party and raid frame (party frames live in UnitFrames.lua and use this too)
--
--   name on its own line; under it the role (tank / healer), one icon (what you can dispel, else a big cooldown,
--   else a resurrection on the way) and the missing health; your own heals small in the corner.
--   Outline + color wash = you can dispel something, gold outline = your target, red strip on top = has aggro,
--   dark red behind the health = nearly dead.
--
-- WoW Forever locks other players' health and auras for addons. Nothing here reads them: the game's own curves,
-- number formatting and aura containers turn them into colors, text and icons.
--------------------------------------------------------------------------------
local GL = {
    EMPTY = { 0.086, 0.098, 0.118 }, LOW = { 0.29, 0.09, 0.078 }, GONE = { 0.11, 0.118, 0.133 },
    RIM = { 0.235, 0.259, 0.298, 0.55 }, AGGRO = { 1, 0.23, 0.18 }, GREY = { 0.66, 0.67, 0.70 },
    WHITE = { 0.95, 0.95, 0.95 }, MISSING = { 1, 0.88, 0.855 }, MISSING_LOW = { 1, 0.71, 0.66 },
    HEAL = { 0.36, 0.88, 0.55, 0.62 }, MANA = { 0.184, 0.482, 1 }, TARGET = { 0.91, 0.71, 0.29 },
    lowAt = 0.35,
}
CUI.GroupLook = GL

-- ring of four lines around a frame: `out` px outside its edge, `thick` px wide
function GL.Ring(parent, owner, out, thick, color, layer, sub)
    local e = {}
    for i = 1, 4 do
        e[i] = parent:CreateTexture(nil, layer or "BORDER", nil, sub or 0)
        e[i]:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    end
    e[1]:SetPoint("TOPLEFT", owner, "TOPLEFT", -out, out); e[1]:SetPoint("TOPRIGHT", owner, "TOPRIGHT", out, out); e[1]:SetHeight(thick)
    e[2]:SetPoint("BOTTOMLEFT", owner, "BOTTOMLEFT", -out, -out); e[2]:SetPoint("BOTTOMRIGHT", owner, "BOTTOMRIGHT", out, -out); e[2]:SetHeight(thick)
    e[3]:SetPoint("TOPLEFT", owner, "TOPLEFT", -out, out); e[3]:SetPoint("BOTTOMLEFT", owner, "BOTTOMLEFT", -out, -out); e[3]:SetWidth(thick)
    e[4]:SetPoint("TOPRIGHT", owner, "TOPRIGHT", out, out); e[4]:SetPoint("BOTTOMRIGHT", owner, "BOTTOMRIGHT", out, -out); e[4]:SetWidth(thick)
    return e
end
local function ShowAll(list, on) for i = 1, #list do list[i]:SetShown(on) end end

-- curves the game reads for us (they take a health percent between 0 and 1)
local function Curve(color, points)
    local ok, c = pcall(function()
        local c = color and C_CurveUtil.CreateColorCurve() or C_CurveUtil.CreateCurve()
        c:SetType(Enum.LuaCurveType.Step)
        for _, p in ipairs(points) do c:AddPoint(p[1], color and CreateColor(p[2][1], p[2][2], p[2][3], 1) or p[2]) end
        return c
    end)
    return ok and c or nil
end
function GL.Curves()
    if GL.curves then return GL.curves end
    GL.curves = {
        hurt = Curve(false, { { 0, 1 }, { 1, 0 } }), -- text only while something is missing
        empty = Curve(true, { { 0, GL.LOW }, { GL.lowAt, GL.EMPTY } }),
        missing = Curve(true, { { 0, GL.MISSING_LOW }, { GL.lowAt, GL.MISSING } }),
    }
    return GL.curves
end

-- what is drawn on every frame. b needs b.health and b.overlay (text layer); kind = "raid" or "party"
function GL.Dress(b, kind)
    b.cysCell = kind
    local party = kind == "party"
    GL.Ring(b, b, 1, 1, GL.RIM, "BACKGROUND", -7)
    b.inner = GL.Ring(b, b, 0, 1, { 0, 0, 0 }, "BORDER", 2)
    b.emptyBg = b.health:CreateTexture(nil, "BACKGROUND", nil, 2)
    b.emptyBg:SetTexture(FLAT)
    b.emptyBg:SetAllPoints()
    b.emptyBg:SetVertexColor(GL.EMPTY[1], GL.EMPTY[2], GL.EMPTY[3], 1)

    -- state lines sit between the bars and the text
    local state = CreateFrame("Frame", nil, b)
    state:SetAllPoints(b)
    state:SetFrameLevel(b:GetFrameLevel() + 3)
    b.targetRim = GL.Ring(state, b, 2, 1, { 0, 0, 0 }, "OVERLAY", 1)
    b.targetRing = GL.Ring(state, b, 1, 2, GL.TARGET, "OVERLAY", 2)
    ShowAll(b.targetRim, false); ShowAll(b.targetRing, false)
    b.aggro = state:CreateTexture(nil, "ARTWORK")
    b.aggro:SetColorTexture(GL.AGGRO[1], GL.AGGRO[2], GL.AGGRO[3], 1)
    b.aggro:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    b.aggro:SetPoint("TOPRIGHT", b, "TOPRIGHT", -1, -1)
    b.aggro:SetHeight(3)
    b.aggro:Hide()

    local o = b.overlay
    if not b.name then b.name = o:CreateFontString(nil, "OVERLAY") end
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b.missBox = CreateFrame("Frame", nil, o) -- its own frame: the game fades it at full health
    b.missBox:SetAllPoints(b)
    b.missText = b.missBox:CreateFontString(nil, "OVERLAY")
    b.status = o:CreateFontString(nil, "OVERLAY") -- Dead / Offline
    b.status:SetTextColor(GL.GREY[1], GL.GREY[2], GL.GREY[3])
    if party then b.pctText = o:CreateFontString(nil, "OVERLAY") end
    for _, k in ipairs({ "name", "missText", "status", "pctText" }) do
        local fs = b[k]
        if fs then
            fs:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "OUTLINE")
            fs:SetShadowColor(0, 0, 0, 0.9)
            fs:SetShadowOffset(1, -1)
        end
    end
    b.role = o:CreateTexture(nil, "OVERLAY", nil, 2)
    b.role:Hide()
    -- a resurrection on the way; the dispel and cooldown icons share the spot and cover it
    b.res = CreateFrame("Frame", nil, o)
    b.res.edges = W.Border(b.res, 1, { 0.56, 0.88, 0.67 }, "OVERLAY")
    local bg = W.Texture(b.res, "BACKGROUND", { 0.09, 0.22, 0.14 })
    bg:SetAllPoints()
    b.res.icon = b.res:CreateTexture(nil, "ARTWORK")
    b.res.icon:SetTexture("Interface\\RaidFrame\\Raid-Icon-Rez")
    b.res.icon:SetPoint("TOPLEFT", 1, -1); b.res.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.res:Hide()
end

-- sizes and spots. opt = { font, icon, role, hot }
local ROLE_SIZE = { small = { 11, 14 }, medium = { 14, 18 }, large = { 18, 22 } } -- raid, party
function GL.RoleSize(party)
    local s = ROLE_SIZE[DB().roleSize] or ROLE_SIZE.medium
    return party and s[2] or s[1]
end
function GL.Layout(b, opt)
    b.cysOpt = opt or b.cysOpt
    opt = b.cysOpt
    local party = b.cysCell == "party"
    local role = GL.RoleSize(party)
    local F, S = CysUICompat.Font(), CysUICompat.FontSize
    for _, k in ipairs({ "missText", "status", "pctText" }) do
        if b[k] then b[k]:SetFont(F, S(opt.font), "OUTLINE"); b[k]:ClearAllPoints() end
    end
    b.role:SetSize(role, role)
    b.role:ClearAllPoints()
    b.res:SetSize(opt.icon, opt.icon)
    b.res:ClearAllPoints()
    if party then
        b.role:SetPoint("TOPLEFT", b, "TOPLEFT", 6, -6)
        b.pctText:SetPoint("TOPRIGHT", b.health, "TOPRIGHT", -4, -3)
        local x = b.role:IsShown() and role + 8 or 5
        b.missText:SetPoint("BOTTOMLEFT", b.health, "BOTTOMLEFT", x, 2)
        b.status:SetPoint("BOTTOMLEFT", b.health, "BOTTOMLEFT", x, 2)
        b.res:SetPoint("CENTER", b.health, "CENTER", 0, 0)
    else
        b.role:SetPoint("BOTTOMLEFT", b.health, "BOTTOMLEFT", 3, 2)
        b.missText:SetPoint("BOTTOMRIGHT", b.health, "BOTTOMRIGHT", -3, 1)
        b.status:SetPoint("BOTTOMRIGHT", b.health, "BOTTOMRIGHT", -3, 1)
        b.res:SetPoint("BOTTOMLEFT", b.health, "BOTTOMLEFT", role + 6, 1)
        if b.cysSpots and b.cysSpotX ~= role + 6 and not InCombatLockdown() then -- the size was changed: the icons beside it move along
            b.cysSpotX = role + 6
            for _, f in ipairs(b.cysSpots) do pcall(f.SetPoint, f, "BOTTOMLEFT", b.health, "BOTTOMLEFT", role + 6, 1) end
        end
    end
    GL.PlaceName(b)
end
function GL.PlaceName(b)
    local y = b.aggro:IsShown() and -4 or -2
    b.name:ClearAllPoints()
    if b.cysCell == "party" then
        b.name:SetPoint("TOPLEFT", b.health, "TOPLEFT", b.role:IsShown() and GL.RoleSize(true) + 8 or 5, y - 1)
        b.name:SetPoint("RIGHT", b.pctText, "LEFT", -4, 0)
    else
        b.name:SetPoint("TOPLEFT", b.health, "TOPLEFT", 4, y)
        b.name:SetPoint("RIGHT", b.health, "RIGHT", -3, 0)
    end
    GL.FitName(b)
end
-- a long name gets a smaller font before it gets cut
function GL.FitName(b)
    local opt = b.cysOpt
    if not opt then return end
    local F, S = CysUICompat.Font(), CysUICompat.FontSize
    local w = b:GetWidth()
    local known = w and not Secret(w) and w > 20
    local room = 0
    if known then room = b.cysCell == "party" and w - GL.RoleSize(true) - 10 - 46 or w - 9 end
    for size = opt.font, 9, -1 do
        b.name:SetFont(F, S(size), "OUTLINE")
        if not known then return end
        local tw = b.name.GetUnboundedStringWidth and b.name:GetUnboundedStringWidth() or b.name:GetStringWidth()
        if Secret(tw) or not tw or tw <= room then return end
    end
end

-- colors -----------------------------------------------------------------------
-- bar style: "class" = class colored bars, white names; "dark" = dark grey bars, names in the class color
function GL.Paint(b, r, g, bl, gone)
    local style = DB().barStyle
    local key = style .. (gone and "x" or "") .. format("%.2f%.2f%.2f", r, g, bl)
    if b.cysPaintKey == key then return end
    b.cysPaintKey = key
    local top, bot
    if style == "dark" then
        top, bot = { 0.231, 0.251, 0.282 }, { 0.165, 0.18, 0.204 }
    else
        local k = 0.8
        local lum = (0.299 * r + 0.587 * g + 0.114 * bl) * k
        if lum > 0.62 then k = k * 0.62 / lum end -- white and yellow: the white name has to read
        top, bot = { r * k, g * k, bl * k }, { r * k * 0.63, g * k * 0.63, bl * k * 0.63 }
    end
    b.health:SetStatusBarColor(top[1], top[2], top[3])
    local tex = b.health:GetStatusBarTexture()
    if tex and tex.SetGradient and CreateColor then
        pcall(tex.SetGradient, tex, "VERTICAL", CreateColor(bot[1], bot[2], bot[3], 1), CreateColor(top[1], top[2], top[3], 1))
    end
    if gone then b.name:SetTextColor(GL.GREY[1], GL.GREY[2], GL.GREY[3])
    elseif style == "dark" then
        local lift = max(0, 0.55 - (0.299 * r + 0.587 * g + 0.114 * bl)) -- Shaman blue on dark grey needs some light
        b.name:SetTextColor(min(1, r + lift), min(1, g + lift), min(1, bl + lift))
    else b.name:SetTextColor(GL.WHITE[1], GL.WHITE[2], GL.WHITE[3]) end
end
function GL.Color(b, unit)
    local _, class = UnitClass(unit)
    class = CysUICompat.Plain(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    GL.Paint(b, c and c.r or 0.6, c and c.g or 0.6, c and c.b or 0.6, b.cysGone)
end

-- health -----------------------------------------------------------------------
function GL.Gone(unit)
    if CysUICompat.Plain(UnitIsConnected(unit)) == false then return "Offline" end
    if CysUICompat.Flag(UnitIsDeadOrGhost(unit)) and not (UnitIsFeignDeath and CysUICompat.Flag(UnitIsFeignDeath(unit))) then return "Dead" end
    return false
end
-- dead, alive or offline changed without this frame hearing about it: the game can send the health of someone who was
-- just resurrected while it still counts them as a ghost, and nothing after that. Checked with the range, twice a second.
function GL.Changed(b, unit) return UnitExists(unit) and b.cysGone ~= nil and b.cysGone ~= GL.Gone(unit) end
function GL.Health(b, unit, textMode)
    unit = unit or b.unit
    if not unit or not UnitExists(unit) then return end
    local gone = GL.Gone(unit)
    if b.cysGone ~= gone then
        b.cysGone = gone
        GL.Color(b, unit)
        b.status:SetText(gone or "")
    end
    if gone then
        b.health:SetMinMaxValues(0, 1); b.health:SetValue(0)
        if b.cysForeverHeal then b.cysForeverHeal:Hide(); b.cysForeverStrip:Hide() end
        b.emptyBg:SetVertexColor(GL.GONE[1], GL.GONE[2], GL.GONE[3], 1)
        b.missText:SetText("")
        if b.pctText then b.pctText:SetText("") end
        return
    end
    pcall(b.health.SetMinMaxValues, b.health, 0, UnitHealthMax(unit))
    pcall(b.health.SetValue, b.health, UnitHealth(unit))
    CysUICompat.ForeverHealBar(b, b.health, unit, GL.HEAL, true)
    local cv = GL.Curves()
    if not (cv.empty and pcall(function() b.emptyBg:SetVertexColor(UnitHealthPercent(unit, true, cv.empty):GetRGB()) end)) then
        b.emptyBg:SetVertexColor(GL.EMPTY[1], GL.EMPTY[2], GL.EMPTY[3], 1)
    end
    textMode = textMode or "deficit"
    if textMode == "none" then
        b.missText:SetText("")
    elseif textMode == "percent" then
        b.missText:SetTextColor(GL.WHITE[1], GL.WHITE[2], GL.WHITE[3])
        b.missBox:SetAlpha(1)
        CysUICompat.LockedUnitText(b.missText, unit, "health", "percent")
    else
        -- missing health: only shown while there is some (if the game can't tell us that, no number at all)
        local ok = cv.hurt and pcall(function()
            b.missBox:SetAlpha(UnitHealthPercent(unit, true, cv.hurt))
            b.missText:SetFormattedText("-%s", AbbreviateNumbers(UnitHealthMissing(unit)))
        end)
        if not ok then b.missText:SetText("") end
        if not (cv.missing and pcall(function() b.missText:SetTextColor(UnitHealthPercent(unit, true, cv.missing):GetRGB()) end)) then
            b.missText:SetTextColor(GL.MISSING[1], GL.MISSING[2], GL.MISSING[3])
        end
    end
    if b.pctText then CysUICompat.LockedUnitText(b.pctText, unit, "health", "percent") end
end

-- role, target, aggro, resurrection ------------------------------------------------
local ROLE_ART = { TANK = "roleicon-tiny-tank", HEALER = "roleicon-tiny-healer", DAMAGER = "roleicon-tiny-dps" }
local ROLE_COORDS = { TANK = { 0, 19 / 64, 22 / 64, 41 / 64 }, HEALER = { 20 / 64, 39 / 64, 1 / 64, 20 / 64 }, DAMAGER = { 20 / 64, 39 / 64, 22 / 64, 41 / 64 } }
function GL.SetRole(b, role)
    local mode = DB().roleIcons
    b.cysRole = role
    local show = role and mode ~= "off" and (mode == "all" or role ~= "DAMAGER") and true or false
    if show then
        if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(ROLE_ART[role]) then
            b.role:SetTexCoord(0, 1, 0, 1)
            b.role:SetAtlas(ROLE_ART[role])
        else
            b.role:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES")
            b.role:SetTexCoord(unpack(ROLE_COORDS[role]))
        end
    end
    b.role:SetShown(show)
    if b.cysOpt then GL.Layout(b) end
end
function GL.ShowAggro(b, on)
    on = on and true or false
    if b.aggro:IsShown() == on then return end
    b.aggro:SetShown(on)
    GL.PlaceName(b)
end
function GL.Aggro(b, unit)
    local on = false
    if DB().showAggro and not b.cysGone and b.cysRole ~= "TANK"
        and not (UnitIsUnit(unit, "player") and CUI.Nameplates and CUI.Nameplates.autoRole == "tank") then
        local ok, s = pcall(UnitThreatSituation, unit)
        on = ok and not Secret(s) and s ~= nil and s >= 2
    end
    GL.ShowAggro(b, on)
end
function GL.Target(b, unit)
    local ok, is = pcall(UnitIsUnit, unit, "target")
    local on = ok and CysUICompat.Flag(is)
    ShowAll(b.targetRim, on); ShowAll(b.targetRing, on)
end
function GL.Res(b, unit)
    local ok, on = pcall(function() return UnitHasIncomingResurrection and CysUICompat.Flag(UnitHasIncomingResurrection(unit)) end)
    b.res:SetShown(ok and on and true or false)
end

-- PvP flagged ------------------------------------------------------------------
-- healing, buffing or resurrecting a flagged player flags you too, so whoever is flagged gets a small red tag on the
-- frame's top edge, also while dead. In a dungeon, raid or battleground it says nothing useful, so it stays away there.
-- true / false; nil = the game won't say right now
function GL.Flagged(unit)
    local ok, on = pcall(UnitIsPVP, unit)
    if not ok or Secret(on) then return nil end
    if not on and UnitIsPVPFreeForAll then
        local okF, ffa = pcall(UnitIsPVPFreeForAll, unit)
        on = okF and CysUICompat.Flag(ffa)
    end
    return on and true or false
end
function GL.FlagsMatter()
    local inside = IsInInstance()
    return not inside
end
function GL.ShowPvP(b, on)
    if not on and not b.pvp then return end
    local t = b.pvp
    if not t then
        t = CreateFrame("Frame", nil, b.overlay)
        t:SetSize(27, 12)
        t:SetFrameLevel(b:GetFrameLevel() + 10) -- over the icons in the corner
        t:SetPoint("CENTER", b, "TOPRIGHT", -17, 0)
        W.Texture(t, "BACKGROUND", { 0.62, 0.08, 0.07, 1 }):SetAllPoints()
        W.Border(t, 1, { 0, 0, 0 }, "OVERLAY")
        t.text = t:CreateFontString(nil, "OVERLAY")
        t.text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(9), "OUTLINE")
        t.text:SetPoint("CENTER", 0, 0)
        t.text:SetTextColor(1, 1, 1)
        t.text:SetText("PvP")
        b.pvp = t
    end
    t:SetShown(on and true or false)
end
function GL.PvP(b, unit)
    local mode = DB().pvpMark
    local on = false
    if mode ~= "off" and not (mode == "party" and b.cysCell ~= "party") and GL.FlagsMatter() then
        on = GL.Flagged(unit)
        if on == nil then return end -- no answer: what was shown stays
    end
    GL.ShowPvP(b, on)
end

-- auras ------------------------------------------------------------------------
local function Set(...) local t = {} for i = 1, select("#", ...) do t[select(i, ...)] = true end return t end
-- big cooldowns worth knowing about before you spend a heal (every rank)
GL.BIG = Set(871, 12976, 1022, 5599, 10278, 642, 1020, 498, 5573, 11958, 27619, 45438, 22812, 22842, 22895, 22896, 5277, 26669,
    6940, 20729, 27147, 27148, 19263, 19752, 19753, 33206, 47788, 61336, 402004, 408024)
-- What you put on people yourself. Every heal over time and shield has a spot of its own, counted from the corner, so
-- Rejuvenation is always in the same place. Then one spot for the long ones (classes that have any), then a row with
-- anything else of yours that lasts up to 31 seconds (Innervate, Power Infusion, a new heal of Forever's).
-- Spots and not groups: the game makes ten icons for every group on every frame, but only one for a spot. Found by the known ids of every rank, plus whatever rank of a
-- spell with that name is in your spell book.
GL.MINE = {
    DRUID = { { "Rejuvenation", 774, 1058, 1430, 2090, 2091, 3627, 8910, 9839, 9840, 9841, 25299 },
              { "Regrowth", 8936, 8938, 8939, 8940, 8941, 9750, 9856, 9857, 9858 },
              { "Wild Growth", 48438, 408120 } },
    PRIEST = { { "Renew", 139, 6074, 6075, 6076, 6077, 6078, 10927, 10928, 10929, 25315 },
               { "Power Word: Shield", 17, 592, 600, 3747, 6065, 6066, 10898, 10899, 10900, 10901 } },
    SHAMAN = { { "Riptide", 61295, 408521 } },
}
-- longer than 31 seconds, but worth seeing: Earth Shield, Soulstone, Fear Ward, Beacon of Light (and Prayer of Mending, a Priest's third)
GL.LONG = Set(33076, 41635, 974, 32593, 32594, 49283, 49284, 379, 383648, 408514, 20707, 20762, 20763, 20764, 20765, 6346, 53563, 407613)
GL.LONG_NAMES = { ["Earth Shield"] = true, ["Fear Ward"] = true, ["Beacon of Light"] = true, ["Prayer of Mending"] = true }
GL.LONG_CLASS = { PRIEST = true, SHAMAN = true, PALADIN = true, WARLOCK = true }
-- short buffs you put on people that are nothing to keep up: Inspiration, Ancestral Fortitude
GL.NOISE = Set(14893, 15357, 15359, 16177, 16236, 16237, 16175)

-- the id lists for the icons: { sets = { set, ... }, long = set, rest = everything the last group leaves out, key }
local myCache, myCacheAt -- one look in the spell book for all 40 frames
function GL.MyCasts()
    if myCache and myCacheAt == GL.bookAt then return myCache end
    local _, class = UnitClass("player")
    local list = GL.MINE[class] or {}
    local out = { sets = {}, long = {}, rest = {} }
    local byName = {}
    for i, e in ipairs(list) do
        local s = {}
        for j = 2, #e do s[e[j]] = true end
        out.sets[i], byName[e[1]] = s, s
    end
    for id in pairs(GL.LONG) do out.long[id] = true end
    for name in pairs(GL.LONG_NAMES) do byName[name] = out.long end
    pcall(function()
        local B, bank = C_SpellBook, Enum.SpellBookSpellBank.Player
        for t = 1, B.GetNumSpellBookSkillLines() or 0 do
            local line = B.GetSpellBookSkillLineInfo(t)
            for i = line and line.itemIndexOffset + 1 or 1, line and line.itemIndexOffset + line.numSpellBookItems or 0 do
                local info = B.GetSpellBookItemInfo(i, bank)
                if info and info.name and info.spellID and byName[info.name] then byName[info.name][info.spellID] = true end
            end
        end
    end)
    local n = 0
    for _, s in ipairs({ GL.NOISE, GL.BIG, out.long, unpack(out.sets) }) do
        for id in pairs(s) do if not out.rest[id] then out.rest[id] = true; n = n + 1 end end
    end
    out.key = class .. n -- ids only ever get added
    myCache, myCacheAt = out, GL.bookAt
    return out
end
do -- counts the changes of your spell book, for the raid and the party frames
    local f = CreateFrame("Frame")
    GL.bookAt = 0
    f:RegisterEvent("SPELLS_CHANGED")
    f:SetScript("OnEvent", function() GL.bookAt = GL.bookAt + 1 end)
end
local HOT_SIZE = { small = { 11, 14 }, medium = { 14, 18 }, large = { 18, 22 } } -- raid, party
local HOT_FONT = { [11] = 8, [14] = 9, [18] = 11, [22] = 13 }
function GL.HotSize(party)
    local s = HOT_SIZE[DB().hotSize] or HOT_SIZE.medium
    return party and s[2] or s[1]
end

-- the debuff types to call out: the ones you can remove, or all four
local ALL_TYPES = { Magic = true, Curse = true, Disease = true, Poison = true }
local function Types(onlyMine)
    local t, key = {}, ""
    for _, k in ipairs({ "Magic", "Curse", "Disease", "Poison" }) do
        if not onlyMine or CysUICompat.dispelTypes[k] then t[k] = true; key = key .. k end
    end
    return t, key
end

-- want = { outline, icon, onlyMine, side (party: how many other debuffs beside the frame) }
function GL.Auras(b, unit, want)
    local C = CysUICompat
    local db = DB()
    local party = b.cysCell == "party"
    local types, key = Types(want.onlyMine)
    local hotLook = GL.HotSize(party) .. (db.hotTime and "t" or "")
    if b.cysAuraBox and b.cysHotLook ~= hotLook then -- size or time changed on the settings page: the icons are made anew
        pcall(b.cysAuraBox.SetEnabled, b.cysAuraBox, false)
        b.cysAuraBox:Hide()
        b.cysAuraBox, b.cysSpots = nil, nil
    end
    if b.cysAuraBox == nil then
        b.cysHotLook = hotLook
        local L = b:GetFrameLevel()
        local opt = b.cysOpt
        local hot = GL.HotSize(party)
        local my = GL.MyCasts()
        b.cysMyKey = my.key
        b.cysMySets = #my.sets
        local _, class = UnitClass("player")
        b.cysMyLong = GL.LONG_CLASS[class] and true or false
        local spots = b.cysMySets + (b.cysMyLong and 1 or 0)
        local step = hot + 1
        local mySpec = { size = hot, noMouse = true, noNumbers = true, cornerCount = true, timerFont = HOT_FONT[hot],
                         timerText = db.hotTime and "center" or nil, lowTime = true } -- orange for the last 5 seconds
        local box = C.AuraContainer(b, unit, {
            point = party and { "BOTTOMRIGHT", b.health, "BOTTOMRIGHT", -4 - spots * step, 2 } or { "TOPRIGHT", b.health, "TOPRIGHT", -2 - spots * step, -2 },
            anchor = party and "BOTTOMRIGHT" or "TOPRIGHT", growH = "LEFT", growV = "DOWN", size = hot, gap = 1,
            noMouse = true, noNumbers = true, cornerCount = true, timerFont = mySpec.timerFont, timerText = mySpec.timerText, lowTime = true,
            groups = { { key = "hots", filter = "HELPFUL|PLAYER", max = spots > 0 and 1 or 2, cand = { maxDuration = 31, excludeSpellIDs = my.rest } } },
        })
        b.cysAuraBox = box or false
        if box then
            pcall(box.SetFrameLevel, box, L + 6)
            b.cysTypes = key
            local cand = { includeDispelTypes = key ~= "" and types or ALL_TYPES }
            local function Place(f, up)
                if party then f:SetPoint("CENTER", b.health, "CENTER", 0, 0) else
                    b.cysSpots, b.cysSpotX = b.cysSpots or {}, GL.RoleSize() + 6
                    b.cysSpots[#b.cysSpots + 1] = f
                    f:SetPoint("BOTTOMLEFT", b.health, "BOTTOMLEFT", b.cysSpotX, 1)
                end
                f:SetSize(opt.icon, opt.icon)
                f:SetFrameLevel(L + up)
            end
            for i = 1, spots do
                C.AuraSpot(box, "my" .. i, "HELPFUL|PLAYER", { includeSpellIDs = my.sets[i] or my.long }, mySpec, function(f)
                    if party then f:SetPoint("BOTTOMRIGHT", b.health, "BOTTOMRIGHT", -4 - (i - 1) * step, 2)
                    else f:SetPoint("TOPRIGHT", b.health, "TOPRIGHT", -2 - (i - 1) * step, -2) end
                    f:SetSize(hot, hot)
                    f:SetFrameLevel(L + 7)
                end)
            end
            local look = { size = opt.icon, noMouse = true, noNumbers = not party, timerText = party and "bottom" or nil, cornerCount = true }
            C.AuraDispelLook(box, "look", "HARMFUL", cand, b, b.health, L + 4)
            C.AuraSpot(box, "big", "HELPFUL", { includeSpellIDs = GL.BIG },
                setmetatable({ edgeColor = { 0.91, 0.93, 0.95 } }, { __index = look }), function(f) Place(f, 8) end)
            C.AuraSpot(box, "cure", "HARMFUL", cand, look, function(f) Place(f, 14) end)
            b.cysOn = {}
        end
        if party and b.cysSideBox == nil then
            b.cysSideBox = C.AuraContainer(b, unit, {
                point = { "TOPLEFT", b, "TOPRIGHT", 4, 0 }, anchor = "TOPLEFT", size = 25, gap = 3, noClicks = true,
                timerText = "bottom", cornerCount = true,
                groups = { { key = "debuffs", filter = "HARMFUL", max = 4, cand = { excludeDispelTypes = types } } },
            }) or false
        end
    end
    local box, side = b.cysAuraBox, b.cysSideBox
    if not box then return end
    if b.cysAuraUnit ~= unit then
        b.cysAuraUnit = unit
        C.AuraContainerUnit(box, unit)
        if side then C.AuraContainerUnit(side, unit) end
    end
    if b.cysTypes ~= key then -- learned a cure, changed the setting, Felhunter in or out
        b.cysTypes = key
        if key ~= "" then
            for _, s in ipairs({ "look", "cure" }) do pcall(box.SetAuraSlotCandidateFilters, box, s, { includeDispelTypes = types }) end
        end
        if side then pcall(side.SetAuraGroupCandidateFilters, side, "debuffs", { excludeDispelTypes = types }) end
    end
    if b.cysMyAt ~= GL.bookAt then -- the spell book changed since: maybe a new rank
        b.cysMyAt = GL.bookAt
        local my = GL.MyCasts()
        if my.key ~= b.cysMyKey then
            b.cysMyKey = my.key
            for i = 1, b.cysMySets + (b.cysMyLong and 1 or 0) do
                pcall(box.SetAuraSlotCandidateFilters, box, "my" .. i, { includeSpellIDs = my.sets[i] or my.long })
            end
            pcall(box.SetAuraGroupCandidateFilters, box, "hots", { maxDuration = 31, excludeSpellIDs = my.rest })
        end
    end
    -- on your own frame only the ones on the lists: every short buff on yourself (Clearcasting, Dash) would come along
    local me = UnitIsUnit(unit, "player")
    if not Secret(me) then b.cysMe = me and true or false end
    local function On(name, on, fn, ...)
        on = on and true or false
        if b.cysOn[name] ~= on then b.cysOn[name] = on; pcall(fn, box, name, on, ...) end
    end
    On("look", want.outline and key ~= "", box.SetAuraSlotEnabled)
    On("cure", want.icon and key ~= "", box.SetAuraSlotEnabled)
    On("big", db.showBig, box.SetAuraSlotEnabled)
    for i = 1, b.cysMySets + (b.cysMyLong and 1 or 0) do On("my" .. i, db.showHots, box.SetAuraSlotEnabled) end
    On("hots", db.showHots and not b.cysMe, box.SetAuraGroupEnabled)
    if side and b.cysSide ~= want.side then
        b.cysSide = want.side
        C.AuraContainerCap(side, "debuffs", want.side or 0)
    end
end
-- the group changed: the game's icons look again at who is in the slot now
function GL.Resync(b)
    if b.cysAuraBox then CysUICompat.AuraContainerUnit(b.cysAuraBox, b.unit) end
    if b.cysSideBox then CysUICompat.AuraContainerUnit(b.cysSideBox, b.unit) end
end

-- made-up members for the previews ------------------------------------------------
-- d = { name, class, pct, heal, role, dispel, aggro, target, hots, big, res, gone, far, mana, side, hp }
local FAKE_ICON = { Magic = "Interface\\Icons\\Spell_Shadow_ShadowWordPain", Curse = "Interface\\Icons\\Spell_Shadow_CurseOfTounges",
    Poison = "Interface\\Icons\\Ability_Creature_Poison_02", Disease = "Interface\\Icons\\Spell_Nature_NullifyDisease",
    big = "Interface\\Icons\\Ability_Warrior_ShieldWall", bleed = "Interface\\Icons\\Ability_GhoulFrenzy" }
local FAKE_HOTS = { "Interface\\Icons\\Spell_Nature_Rejuvenation", "Interface\\Icons\\Spell_Nature_ResistNature", "Interface\\Icons\\Spell_Nature_Lightning" }
local FAKE_PRIEST = { "Interface\\Icons\\Spell_Holy_Renew", "Interface\\Icons\\Spell_Holy_PowerWordShield", "Interface\\Icons\\Spell_Holy_PowerInfusion" }
local function FakeIcon(parent, size, level)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)
    f:SetFrameLevel(level)
    W.Texture(f, "BACKGROUND", { 0, 0, 0 }):SetAllPoints()
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetPoint("TOPLEFT", 1, -1); f.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.edges = W.Border(f, 1, { 0, 0, 0 }, "OVERLAY")
    f.time = f:CreateFontString(nil, "OVERLAY")
    f.time:SetFont(CysUICompat.Font(), CysUICompat.FontSize(max(8, floor(size * 0.4))), "OUTLINE")
    f.time:SetPoint("BOTTOM", 0, 2)
    return f
end
function GL.Fake(b, d, want)
    local db = DB()
    local party = b.cysCell == "party"
    local L = b:GetFrameLevel()
    local p = b.cysFake
    if not p then
        p = { hots = {}, side = {}, wash = {} }
        b.cysFake = p
        p.frame = CreateFrame("Frame", nil, b)
        p.frame:SetAllPoints(b); p.frame:SetFrameLevel(L + 4)
        p.rim = GL.Ring(p.frame, b, 2, 1, { 0, 0, 0 }, "OVERLAY", 5)
        p.ring = GL.Ring(p.frame, b, 1, 2, { 1, 1, 1 }, "OVERLAY", 6)
        local clip = CreateFrame("Frame", nil, p.frame)
        clip:SetAllPoints(b.health); clip:SetClipsChildren(true)
        for i, s in ipairs(CysUICompat.WashSteps()) do
            local t = clip:CreateTexture(nil, "ARTWORK")
            t:SetPoint("BOTTOMLEFT", 0, s[1]); t:SetPoint("BOTTOMRIGHT", 0, s[1]); t:SetHeight(s[2])
            p.wash[i] = { t, s[3] }
        end
        p.heal = b.health:CreateTexture(nil, "ARTWORK", nil, 1)
        p.heal:SetColorTexture(GL.HEAL[1], GL.HEAL[2], GL.HEAL[3], GL.HEAL[4])
        p.heal:SetPoint("TOPLEFT", b.health:GetStatusBarTexture(), "TOPRIGHT")
        p.heal:SetPoint("BOTTOMLEFT", b.health:GetStatusBarTexture(), "BOTTOMRIGHT")
        p.icon = FakeIcon(b, b.cysOpt.icon, L + 8)
        p.icon:SetPoint(party and "CENTER" or "BOTTOMLEFT", b.health, party and "CENTER" or "BOTTOMLEFT", party and 0 or GL.RoleSize() + 6, party and 0 or 1)
    end
    if not party then p.icon:SetPoint("BOTTOMLEFT", b.health, "BOTTOMLEFT", GL.RoleSize() + 6, 1) end
    local c = RAID_CLASS_COLORS[d.class] or { r = 0.6, g = 0.6, b = 0.6 }
    b.cysGone, b.cysPaintKey = d.gone or false, nil
    GL.Paint(b, c.r, c.g, c.b, d.gone)
    b.name:SetText(d.name)
    GL.SetRole(b, d.role or "DAMAGER")
    b.health:SetMinMaxValues(0, 1); b.health:SetValue(d.gone and 0 or d.pct)
    if b.cysForeverHeal then b.cysForeverHeal:Hide(); b.cysForeverStrip:Hide() end
    local low = not d.gone and d.pct < GL.lowAt
    local e = d.gone and GL.GONE or low and GL.LOW or GL.EMPTY
    b.emptyBg:SetVertexColor(e[1], e[2], e[3], 1)
    p.heal:SetShown(d.heal and not d.gone and true or false)
    p.heal:SetWidth(max(1, (d.heal or 0) * b.health:GetWidth()))
    b.status:SetText(d.gone or "")
    b.missBox:SetAlpha(1)
    local lost = floor((1 - d.pct) * (d.hp or 4200))
    local mode = party and "deficit" or db.healthText
    local m = low and GL.MISSING_LOW or GL.MISSING
    b.missText:SetTextColor(m[1], m[2], m[3])
    b.missText:SetText((d.gone or mode == "none") and "" or mode == "percent" and floor(d.pct * 100) .. "%"
        or lost > 0 and "-" .. (lost >= 1000 and format("%.1fK", lost / 1000) or lost) or "")
    if b.pctText then b.pctText:SetText(d.gone and "" or floor(d.pct * 100 + 0.5) .. "%") end
    ShowAll(b.targetRim, d.target or false); ShowAll(b.targetRing, d.target or false)
    GL.ShowAggro(b, d.aggro and db.showAggro)
    b.res:SetShown(d.res or false)
    GL.ShowPvP(b, d.pvp and db.pvpMark ~= "off" and (party or db.pvpMark ~= "party"))
    -- what you could dispel; the preview shows every type, so a class without a cure sees the look too
    local col = d.dispel and CysUICompat.DISPEL_COLORS[d.dispel]
    p.frame:SetShown(col and want.outline and true or false)
    if col then
        for i = 1, 4 do p.ring[i]:SetColorTexture(col[1], col[2], col[3], 1) end
        for _, w in ipairs(p.wash) do w[1]:SetColorTexture(col[1], col[2], col[3], w[2]) end
    end
    local icon = (col and want.icon and d.dispel) or (d.big and db.showBig and "big") or nil
    p.icon:SetShown(icon and true or false)
    if icon then
        p.icon.icon:SetTexture(FAKE_ICON[icon])
        W.SetBorder(p.icon.edges, col or { 0.91, 0.93, 0.95 })
        p.icon.time:SetText(party and "9" or "")
    end
    local hot = GL.HotSize(party)
    local _, mine = UnitClass("player")
    for i = 1, 3 do
        local h = p.hots[i]
        if not h then
            h = FakeIcon(b, hot, L + 7)
            h.icon:SetTexture((mine == "PRIEST" and FAKE_PRIEST or FAKE_HOTS)[i])
            h.time:ClearAllPoints()
            h.time:SetPoint("CENTER", 0, 0)
            p.hots[i] = h
        end
        h:SetSize(hot, hot)
        h:ClearAllPoints()
        if party then h:SetPoint("BOTTOMRIGHT", b.health, "BOTTOMRIGHT", -4 - (i - 1) * (hot + 1), 2)
        else h:SetPoint("TOPRIGHT", b.health, "TOPRIGHT", -2 - (i - 1) * (hot + 1), -2) end
        h.time:SetFont(CysUICompat.Font(), CysUICompat.FontSize(HOT_FONT[hot]), "OUTLINE")
        local left = ({ 9, 4, 18 })[i]
        h.time:SetText(db.hotTime and left or "")
        h.time:SetTextColor(1, left <= 5 and 0.54 or 1, left <= 5 and 0.17 or 1)
        h:SetShown(db.showHots and not d.gone and i <= (d.hots or 0) and true or false)
    end
    if party then
        for i = 1, 2 do
            local s = p.side[i]
            if not s then
                s = FakeIcon(b, 25, L + 7)
                s:SetPoint("TOPLEFT", b, "TOPRIGHT", 4 + (i - 1) * 28, 0)
                s.icon:SetTexture(FAKE_ICON.bleed)
                W.SetBorder(s.edges, { 0.8, 0.2, 0.2 })
                s.time:SetText(i == 1 and "4" or "12")
                p.side[i] = s
            end
            s:SetShown((want.side or 0) > 0 and i <= (d.side or 0))
        end
    end
    b:SetAlpha(d.gone == "Offline" and 0.5 or d.far and 0.4 or 1)
end
function GL.FakeOff(b)
    local p = b.cysFake
    if not p then return end
    p.frame:Hide(); p.heal:Hide(); p.icon:Hide()
    for _, l in ipairs({ p.hots, p.side }) do for _, f in ipairs(l) do f:Hide() end end
    b.cysPaintKey, b.cysGone = nil, nil
    b.status:SetText("")
    GL.ShowAggro(b, false)
    ShowAll(b.targetRim, false); ShowAll(b.targetRing, false)
    b.res:Hide()
    GL.ShowPvP(b, false)
    b:SetAlpha(1)
end

--------------------------------------------------------------------------------
-- Updating one raid button
--------------------------------------------------------------------------------
local function RebuildDispels() CysUICompat.RebuildDispels() end
RF.RebuildDispels = RebuildDispels

local UpdatePower
local function UpdateHealth(b)
    local was = b.cysGone
    GL.Health(b, b.unit, DB().healthText)
    if was ~= b.cysGone then UpdatePower(b); GL.Aggro(b, b.unit) end -- died, resurrected, went offline
end

-- mana bars: for whom, and on which raid sizes (Raid Frames page)
local function ManaFor(role)
    local db, size = DB(), tonumber(RF.mode or "10") or 10
    if db.manaWho == "off" or (db.manaWho == "healers" and role ~= "HEALER") then return false end
    return db.manaWhere == "all" or size <= (tonumber(db.manaWhere) or 40)
end
function UpdatePower(b)
    local unit = b.unit
    if not unit or not UnitExists(unit) then return end
    -- only who the setting asks for: everyone else keeps the full height for health
    -- (a Druid keeps their mana in every form, so theirs is asked for by name and never folds away)
    local on = ManaFor(b.cysRole) and not b.cysGone and (CysUICompat.Plain(UnitPowerType(unit)) == 0 or CUI.Roles.Class(unit) == "DRUID")
    if b.cysPowerOn ~= on then
        b.cysPowerOn = on
        b.power:SetHeight(on and 4 or 0.001)
        b.power:SetShown(on)
    end
    if not on then return end
    pcall(b.power.SetMinMaxValues, b.power, 0, UnitPowerMax(unit, 0))
    pcall(b.power.SetValue, b.power, UnitPower(unit, 0))
end

local function UpdateTarget(b) GL.Target(b, b.unit) end
local function UpdateAggro(b) GL.Aggro(b, b.unit) end
local function UpdateRes(b) GL.Res(b, b.unit) end

local function Wanted(db)
    return { outline = db.dispelBorder, icon = db.debuffIcons, onlyMine = db.dispelOnly }
end
local function UpdateAuras(b)
    if b.unit and UnitExists(b.unit) then GL.Auras(b, b.unit, Wanted(DB())) end
end

local function GetRole(unit) return (CUI.Roles.Get(unit)) end -- (see Who does what, above)
local function UpdateRole(b)
    if not b.unit or not UnitExists(b.unit) then return end
    GL.SetRole(b, GetRole(b.unit))
    UpdatePower(b) -- a healer gets a mana bar
    GL.Aggro(b, b.unit)
end

local function UpdateMarks(b)
    local unit = b.unit
    if not unit or not UnitExists(unit) then return end
    local index = GetRaidTargetIndex and GetRaidTargetIndex(unit)
    if index and SetRaidTargetIconTexture then
        b.raidIcon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
        SetRaidTargetIconTexture(b.raidIcon, index)
        b.raidIcon:Show()
    else
        b.raidIcon:Hide()
    end
    local leader = (UnitIsGroupLeader and UnitIsGroupLeader(unit)) or (UnitIsPartyLeader and UnitIsPartyLeader(unit))
    b.leader:SetShown(leader and true or false)
end

local function UpdateName(b)
    local unit = b.unit
    if not unit or not UnitExists(unit) then return end
    local name = UnitName(unit)
    b.name:SetText(name) -- straight in: the game may lock it
    GL.FitName(b)
end

local function Refresh(b)
    local unit = b.unit
    if not unit or not UnitExists(unit) then return end
    GL.Color(b, unit)
    UpdateName(b)
    UpdateHealth(b)
    UpdatePower(b)
    UpdateAuras(b)
    UpdateTarget(b)
    UpdateMarks(b)
    UpdateRole(b)
    UpdateRes(b)
    GL.PvP(b, unit)
end
Refresh = Guard("Raid frames", Refresh) -- WoW Forever: a locked value skips one update instead of erroring

local function UpdateRange(b)
    local unit = b.unit
    if not unit or not UnitExists(unit) then return end
    if GL.Changed(b, unit) then Refresh(b) end
    GL.PvP(b, unit)
    local alpha = 1
    if DB().rangeFade and not UnitIsUnit(unit, "player") and UnitInRange then
        local inRange, checked = UnitInRange(unit)
        if Secret(inRange) or Secret(checked) then
            -- WoW Forever: range is a locked true/false; the button can still apply it as alpha
            if UnitIsConnected and not UnitIsConnected(unit) then b:SetAlpha(0.5) return end
            if b.SetAlphaFromBoolean then pcall(b.SetAlphaFromBoolean, b, inRange, 1, 0.4) end
            return
        end
        if checked and not inRange then alpha = 0.4 end
    end
    if UnitIsConnected and not UnitIsConnected(unit) then alpha = min(alpha, 0.5) end
    b:SetAlpha(alpha)
end
UpdateRange = Guard("Raid range", UpdateRange)

--------------------------------------------------------------------------------
-- Dressing up a header-created button (called from the XML template)
--------------------------------------------------------------------------------
local function RegisterWithClique(f)
    _G.ClickCastFrames = _G.ClickCastFrames or {}
    _G.ClickCastFrames[f] = true
    if Clique and Clique.RegisterFrame then pcall(function() Clique:RegisterFrame(f) end) end
end

local function ModeOpt()
    local m = MODES[RF.mode or "10"] or MODES["10"]
    return m
end
local function LayoutButton(b)
    b.cysPowerOn = nil
    b.health:ClearAllPoints()
    b.health:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    b.health:SetPoint("TOPRIGHT", b, "TOPRIGHT", -1, -1)
    b.health:SetPoint("BOTTOMLEFT", b.power, "TOPLEFT", 0, 0)
    b.health:SetPoint("BOTTOMRIGHT", b.power, "TOPRIGHT", 0, 0)
    b.power:SetHeight(0.001)
    b.power:Hide()
    GL.Layout(b, ModeOpt())
end

local function BuildButton(b, preview)
    -- target / menu clicks are set in RaidTemplates.xml (safe even when the header makes this button mid-fight).
    -- Out of combat the clicks are registered here too, in case the XML attribute is ever ignored.
    if not preview and not InCombatLockdown() then
        b:RegisterForClicks("AnyUp", "AnyDown")
    end

    W.Texture(b, "BACKGROUND", { 0.043, 0.051, 0.063, 1 }):SetAllPoints()

    b.power = CreateFrame("StatusBar", nil, b)
    b.power:SetStatusBarTexture(FLAT)
    b.power:SetStatusBarColor(GL.MANA[1], GL.MANA[2], GL.MANA[3])
    b.power:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 1, 1)
    b.power:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    b.power:SetHeight(0.001)
    b.power:Hide()
    W.Texture(b.power, "BACKGROUND", { 0.055, 0.082, 0.125 }):SetAllPoints()

    b.health = CreateFrame("StatusBar", nil, b)
    b.health:SetStatusBarTexture(FLAT)
    local hl = b.health:CreateTexture(nil, "ARTWORK", nil, 3) -- a faint light edge along the top
    hl:SetColorTexture(1, 1, 1, 0.14)
    hl:SetPoint("TOPLEFT"); hl:SetPoint("TOPRIGHT"); hl:SetHeight(1)

    local overlay = CreateFrame("Frame", nil, b)
    overlay:SetAllPoints(b)
    overlay:SetFrameLevel(b:GetFrameLevel() + 5)
    b.overlay = overlay
    GL.Dress(b, "raid")

    b.raidIcon = overlay:CreateTexture(nil, "OVERLAY", nil, 3)
    b.raidIcon:SetSize(12, 12)
    b.raidIcon:SetPoint("CENTER", b, "TOP", 0, 0)
    b.raidIcon:Hide()
    b.leader = overlay:CreateTexture(nil, "OVERLAY", nil, 3)
    b.leader:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
    b.leader:SetSize(10, 10)
    b.leader:SetPoint("BOTTOMLEFT", b, "TOPLEFT", 2, -4)
    b.leader:Hide()

    if not preview then
        b:SetScript("OnEnter", function(self)
            if not self.unit then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetUnit(self.unit)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end

    LayoutButton(b)
    if not preview then
        RegisterWithClique(b)
        if CUI.UnitFrames and CUI.UnitFrames.Pingable then CUI.UnitFrames.Pingable(b) end
    end
end

function CysUI_RaidButton_OnLoad(b) BuildButton(b, false) end

--------------------------------------------------------------------------------
-- Preview: 40 made-up raiders drawn with the same look, so every layout can be seen while solo
--------------------------------------------------------------------------------
local previewFrames = {}
local FAKE = {
    { name = "Bulwark", class = "WARRIOR", pct = 0.72, heal = 0.14, role = "TANK", hots = 3, big = true },
    { name = "Cyserin", class = "WARRIOR", pct = 0.91, role = "TANK", hots = 1 }, { name = "Grimtusk", class = "WARRIOR", pct = 1 },
    { name = "Tarrok", class = "SHAMAN", pct = 0.64, hots = 1 }, { name = "Dawnhoof", class = "DRUID", pct = 1, role = "HEALER", target = true, mana = 0.64 },
    { name = "Moonveil", class = "PRIEST", pct = 0.74, role = "HEALER", mana = 0.4 }, { name = "Sylwen", class = "ROGUE", pct = 0.75 },
    { name = "Emberlyn", class = "MAGE", pct = 0.87, dispel = "Curse", aggro = true, mana = 0.5 },
    { name = "Wraithe", class = "WARLOCK", pct = 0.28, heal = 0.25, pvp = true, mana = 0.8 }, { name = "Kazrik", class = "HUNTER", pct = 0.78, far = true, mana = 0.7 },
    { name = "Thornpaw", class = "DRUID", pct = 0.77 }, { name = "Velessa", class = "PRIEST", pct = 0.58, role = "HEALER", mana = 0.6 },
    { name = "Brakmar", class = "WARRIOR", pct = 0.83, role = "TANK" }, { name = "Ironjaw", class = "WARRIOR", pct = 1 },
    { name = "Saphira", class = "MAGE", pct = 0.7, dispel = "Magic", mana = 0.9 }, { name = "Duskmane", class = "DRUID", pct = 1 },
    { name = "Orlanth", class = "ROGUE", pct = 0, gone = "Dead" }, { name = "Fizzwick", class = "MAGE", pct = 0.83, mana = 0.3 },
    { name = "Zulrah", class = "SHAMAN", pct = 0.65, role = "HEALER", mana = 0.5 }, { name = "Hexara", class = "WARLOCK", pct = 0.56, heal = 0.2, mana = 0.6 },
    { name = "Stormtotem", class = "SHAMAN", pct = 0.77 }, { name = "Quillin", class = "PRIEST", pct = 1, role = "HEALER" },
    { name = "Marrow", class = "WARLOCK", pct = 0.91, dispel = "Poison" }, { name = "Ashbringa", class = "WARRIOR", pct = 1 },
    { name = "Lunara", class = "DRUID", pct = 0, gone = "Offline" }, { name = "Gorefist", class = "WARRIOR", pct = 0.89 },
    { name = "Pyrelle", class = "MAGE", pct = 0.57 }, { name = "Nightsong", class = "PRIEST", pct = 1, role = "HEALER" },
    { name = "Rokhan", class = "HUNTER", pct = 1, far = true }, { name = "Vexia", class = "WARLOCK", pct = 1 },
    { name = "Skarn", class = "ROGUE", pct = 0.55 }, { name = "Willowmere", class = "DRUID", pct = 0.31, heal = 0.11 },
    { name = "Dreadhoof", class = "SHAMAN", pct = 1 }, { name = "Cindra", class = "MAGE", pct = 0.5, dispel = "Disease" },
    { name = "Mogash", class = "WARRIOR", pct = 1 }, { name = "Faelan", class = "HUNTER", pct = 0.52 },
    { name = "Runestone", class = "SHAMAN", pct = 1, role = "HEALER" }, { name = "Shadowlyn", class = "PRIEST", pct = 0.68, role = "HEALER" },
    { name = "Baldric", class = "PALADIN", pct = 0, gone = "Dead", res = true, pvp = true }, { name = "Torvald", class = "WARRIOR", pct = 0.86 },
}

local function FillPreview(b, i)
    local d = FAKE[i]
    GL.Fake(b, d, Wanted(DB()))
    local mana = d.mana or d.role == "HEALER" and 0.85
    local on = mana and ManaFor(d.role) and not d.gone and true or false
    b.power:SetHeight(on and 4 or 0.001)
    b.power:SetShown(on)
    b.power:SetMinMaxValues(0, 1)
    b.power:SetValue(mana or 0)
    b.leader:SetShown(i == 1)
    b.raidIcon:Hide()
end

-- where group g (and its member i) sits: rows = each group a row of five, columns = each group a column of five
local function Place(m, w, h, g, i)
    local gap = m.gap
    if DB().groups ~= "columns" then return (i - 1) * (w + gap), -((g - 1) * (h + gap)) end
    local cols = m.cols or m.groups
    local blockH = 5 * (h + gap) + gap
    return ((g - 1) % cols) * (w + gap), -(floor((g - 1) / cols) * blockH + (i - 1) * (h + gap))
end
local function Size(m)
    local db = DB()
    return max(60, m.w + (db.wAdj or 0)), max(26, m.h + (db.hAdj or 0))
end

function RF:LayoutPreview()
    if not self.previewing or not anchor then return end
    local m = MODES[self.mode or "10"]
    local w, h = Size(m)
    for i = 1, 40 do
        local g, n = floor((i - 1) / 5) + 1, (i - 1) % 5 + 1
        local b = previewFrames[i]
        if not b then
            b = CreateFrame("Button", nil, anchor)
            b:SetSize(w, h)
            BuildButton(b, true)
            previewFrames[i] = b
        end
        if g <= m.groups then
            b:SetSize(w, h)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", anchor, "TOPLEFT", Place(m, w, h, g, n))
            LayoutButton(b)
            FillPreview(b, i)
            b:Show()
        else
            b:Hide()
        end
    end
end

function CysUI_RaidButton_OnAttributeChanged(b, name, value)
    if name ~= "unit" then return end
    if b.unit and byUnit[b.unit] == b then byUnit[b.unit] = nil end
    b.unit = value
    if value then
        byUnit[value] = b
        Refresh(b)
        UpdateRange(b)
    end
end

--------------------------------------------------------------------------------
-- Headers, layout and mode
--------------------------------------------------------------------------------
local pendingMode = false

local function AutoMode()
    local top = 0
    if IsInRaid and IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            local _, _, subgroup = GetRaidRosterInfo(i)
            if subgroup and subgroup > top then top = subgroup end
        end
    end
    if top <= 2 then return "10" end
    if top <= 4 then return "20" end
    return "40"
end

local function ChosenMode()
    local m = DB().mode
    if m == "10" or m == "20" or m == "40" then return m end
    return AutoMode()
end

function RF:ApplyMode()
    if not anchor then return end
    if InCombatLockdown() then pendingMode = true; return end
    pendingMode = false
    local key = ChosenMode()
    local db = DB()
    local m = MODES[key]
    self.mode = key
    local w, h = Size(m)
    local gap = m.gap
    local rows = db.groups ~= "columns"
    if rows then
        anchor:SetSize(5 * (w + gap) - gap, m.groups * (h + gap) - gap)
    else
        local cols = m.cols or m.groups
        local blocks = math.ceil(m.groups / cols)
        anchor:SetSize(cols * (w + gap) - gap, blocks * (5 * (h + gap) + gap) - 2 * gap)
    end
    for g = 1, 8 do
        local hd = self.headers[g]
        if hd then
            local on = g <= m.groups
            local function Kids(fn)
                for i = 1, 5 do
                    local child = hd:GetAttribute("child" .. i)
                    if child then fn(child) end
                end
            end
            Kids(function(child) child:SetSize(w, h) end) -- before the header places them
            hd:SetAttribute("showRaid", on)
            hd:SetAttribute("point", rows and "LEFT" or "TOP")
            hd:SetAttribute("columnAnchorPoint", rows and "TOP" or "LEFT")
            hd:SetAttribute("xOffset", rows and gap or 0)
            hd:SetAttribute("yOffset", rows and 0 or -gap)
            hd:ClearAllPoints()
            hd:SetPoint("TOPLEFT", anchor, "TOPLEFT", Place(m, w, h, g, 1))
            -- the header only adds points, so switching between rows and columns needs a clean start
            Kids(function(child) child:ClearAllPoints() end)
            hd:SetAttribute("startingIndex", 1)
            Kids(function(child)
                LayoutButton(child)
                if child.unit then Refresh(child) end
            end)
        end
    end
    if CUI.ApplyLayout then pcall(CUI.ApplyLayout, CUI, "raid") end
    if self.previewing then self:LayoutPreview() end
end

local function HideBlizzardRaid()
    for _, name in ipairs({ "CompactRaidFrameManager", "CompactRaidFrameContainer" }) do
        local fr = _G[name]
        if fr then
            pcall(function()
                if fr.UnregisterAllEvents then fr:UnregisterAllEvents() end
                -- Forever: these are Edit Mode frames; hiding them from addon code taints Edit Mode (see Compat)
                if not CysUICompat.HideEditModeFrame(fr) then
                    fr:SetParent(hidden)
                    fr:Hide()
                end
            end)
        end
    end
end

local function Build()
    anchor = CreateFrame("Frame", "CysUIRaidAnchor", UIParent)
    anchor:SetSize(240, 170)
    for g = 1, 8 do
        local hd = CreateFrame("Frame", "CysUIRaidGroup" .. g, UIParent, "SecureGroupHeaderTemplate")
        hd:SetAttribute("template", "CysUIRaidUnitTemplate")
        hd:SetAttribute("templateType", "Button")
        hd:SetAttribute("showRaid", true)
        hd:SetAttribute("showParty", false)
        hd:SetAttribute("showPlayer", false)
        hd:SetAttribute("showSolo", false)
        hd:SetAttribute("groupFilter", tostring(g))
        hd:SetAttribute("sortMethod", "INDEX")
        hd:SetAttribute("point", "LEFT")
        hd:SetAttribute("xOffset", 3)
        hd:SetAttribute("yOffset", 0)
        hd:SetAttribute("unitsPerColumn", 5)
        hd:SetAttribute("maxColumns", 1)
        hd:SetAttribute("columnAnchorPoint", "TOP")
        RF.headers[g] = hd
    end
    RF.mode = ChosenMode()
    RF:ApplyMode()
    -- width / height of each player's frame (the same as Width adjust / Height adjust on the Raid Frames page)
    local function Adj(key, label, lo, hi)
        return { label = label, min = lo, max = hi, get = function() return DB()[key] or 0 end,
                 set = function(v) DB()[key] = v; if not InCombatLockdown() then RF:ApplyMode() end end }
    end
    CUI:RegisterMovable(anchor, "raid", "Raid Frames", { point = "LEFT", x = 40, y = 120,
        extras = { Adj("wAdj", "Frame width (+/- px)", -30, 60), Adj("hAdj", "Frame height (+/- px)", -10, 30) } })
    for g = 1, 8 do RF.headers[g]:Show() end
    -- create all five buttons of every group now, out of combat, so nothing has to be made mid-fight.
    -- This has to run after Show(): a hidden header ignores the startingIndex trick and makes no buttons.
    if not InCombatLockdown() then
        for g = 1, 8 do
            local hd = RF.headers[g]
            hd:SetAttribute("startingIndex", -4)
            hd:SetAttribute("startingIndex", 1)
        end
    end
    -- without the snippet the new buttons start unsized; size and lay them out now
    RF:ApplyMode()
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
local EVENTS = { "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_NAME_UPDATE", "UNIT_CONNECTION", "UNIT_HEAL_PREDICTION",
                 "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER", "UNIT_MANA", "UNIT_RAGE", "UNIT_ENERGY",
                 "GROUP_ROSTER_UPDATE", "PLAYER_TARGET_CHANGED", "RAID_TARGET_UPDATE", "PLAYER_REGEN_ENABLED",
                 "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "UNIT_PET", "PLAYER_LEVEL_UP", "PARTY_LEADER_CHANGED",
                 "UNIT_THREAT_SITUATION_UPDATE", "INCOMING_RESURRECT_CHANGED", "UNIT_FLAGS" }

local POWER = { UNIT_POWER_UPDATE = true, UNIT_MAXPOWER = true, UNIT_DISPLAYPOWER = true, UNIT_MANA = true,
                UNIT_RAGE = true, UNIT_ENERGY = true }

local function EachActive(fn)
    for _, b in pairs(byUnit) do
        if b.unit and UnitExists(b.unit) then fn(b) end
    end
end

function RF.RefreshAll()
    EachActive(Refresh)
    if RF.previewing then RF:LayoutPreview() end
end

CUI.Roles.OnChange(function() EachActive(UpdateRole) end)

local function OnEvent(_, event, unit)
    if event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" or event == "UNIT_HEAL_PREDICTION" then
        local b = byUnit[unit]
        if b then UpdateHealth(b) end
    elseif event == "UNIT_THREAT_SITUATION_UPDATE" then
        local b = byUnit[unit]
        if b then UpdateAggro(b) end
    elseif event == "INCOMING_RESURRECT_CHANGED" then
        local b = byUnit[unit]
        if b then UpdateRes(b) end
    elseif event == "UNIT_FLAGS" then -- died or released
        local b = byUnit[unit]
        if b then UpdateHealth(b) end
    elseif POWER[event] then
        local b = byUnit[unit]
        if b then UpdatePower(b) end
    elseif event == "UNIT_NAME_UPDATE" or event == "UNIT_CONNECTION" then
        local b = byUnit[unit]
        if b then Refresh(b) end
    elseif event == "PLAYER_TARGET_CHANGED" then
        EachActive(UpdateTarget)
    elseif event == "RAID_TARGET_UPDATE" or event == "PARTY_LEADER_CHANGED" then
        EachActive(UpdateMarks)
    elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
        if DB().mode == "auto" then RF:ApplyMode() end
        EachActive(Refresh)
        EachActive(GL.Resync) -- someone else may sit in the slot now
    elseif event == "SPELLS_CHANGED" or event == "PLAYER_LEVEL_UP" or (event == "UNIT_PET" and unit == "player") then
        RebuildDispels()
        EachActive(UpdateAuras)
        if RF.previewing then RF:LayoutPreview() end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingMode then RF:ApplyMode() end
    end
end
OnEvent = Guard("Raid frames", OnEvent) -- WoW Forever: a locked value skips one update instead of erroring

function RF.Enable()
    if InCombatLockdown() then
        CUI:Print("|cFFFF9F43Raid Frames: can't start in combat. Reload out of combat.|r")
        return
    end
    DB()
    local ok, err = pcall(Build)
    if not ok then
        CUI:Print("|cFFFF9F43Raid Frames skipped (" .. tostring(err) .. ")|r")
        return
    end
    HideBlizzardRaid()
    RebuildDispels()
    for _, e in ipairs(EVENTS) do pcall(ev.RegisterEvent, ev, e) end
    ev:SetScript("OnEvent", OnEvent)
    local acc = 0
    ev:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        if acc < 0.4 then return end
        acc = 0
        EachActive(UpdateRange)
    end)
end

-- show a made-up raid in the chosen layout (any time you are out of combat) to look at the styling
function RF:Test(on)
    if InCombatLockdown() then CUI:Print("The raid preview waits until you leave combat.") return end
    if on == nil then on = not self.previewing end
    self.previewing = on
    if on then
        self:LayoutPreview()
    else
        for _, b in ipairs(previewFrames) do b:Hide() end
    end
    CUI:Print("Raid frame preview " .. (on and "ON - pick 10 / 20 / 40 to compare; press Preview again to turn it off" or "off"))
end

SLASH_CYSRAID1 = "/cysraid"
SlashCmdList["CYSRAID"] = function(msg)
    msg = strtrim((msg or ""):lower())
    if msg == "test" then RF:Test() return end
    if msg == "party" then
        local UF = CUI.UnitFrames
        if UF and UF.PartyTest then UF.PartyTest() end
        return
    end
    if msg == "rolecheck" then CUI.Roles.Poll() return end
    if msg == "roles" then CUI.Roles.Print() return end
    local rest = msg:match("^role%s+(.+)$")
    if rest then
        local words = {}
        for w in rest:gmatch("%S+") do words[#words + 1] = w end
        local role = ({ tank = "TANK", heal = "HEALER", healer = "HEALER", dps = "DAMAGER", damage = "DAMAGER", clear = false })[words[#words]]
        if role == nil then CUI:Print("Role must be tank, healer, dps or clear.") return end
        local name
        if #words > 1 then
            name = words[1]:sub(1, 1):upper() .. words[1]:sub(2)
        else
            name = UnitName("target")
        end
        if not name then CUI:Print("Target someone, or type /cysraid role <name> tank|healer|dps|clear") return end
        DB().roles[name] = role or nil
        CUI:Print(format("%s: %s", name, role and (role == "DAMAGER" and "DPS" or role:lower()) or "back to automatic"))
        CUI.Roles.Changed()
        return
    end
    CUI:Print("/cysraid test - toggle a made-up 40-player preview")
    CUI:Print("/cysraid party - toggle a made-up 5-player party preview")
    CUI:Print("/cysraid role [name] tank|healer|dps|clear - set a role by hand (uses your target without a name)")
    CUI:Print("/cysraid rolecheck - ask everyone for their role (leader, assistants)")
    CUI:Print("/cysraid roles - who counts as tank and healer, and why")
end

CUI:RegisterModule({
    key = "raidframes",
    name = "Raid Frames",
    addon = "CysUI",
    desc = "Raid frames for 10, 20 and 40 players: what you can dispel, missing health, incoming heals, your own heals, big cooldowns, aggro. Party frames are in Unit Frames.",
    onEnable = RF.Enable,
    open = function() CUI:OpenConfig("Raid Frames") end,
})

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Raid Frames", function(page)
    local db = DB()
    local width = 480
    local y = -4
    local function All()
        EachActive(Refresh)
        if RF.previewing then RF:LayoutPreview() end
        local UF = CUI.UnitFrames
        if UF and UF.RefreshParty then UF.RefreshParty() end
    end
    local function Head(text) W.Header(page, text, width):SetPoint("TOPLEFT", 0, y); y = y - 32 end
    local function Pick(label, opts, get, set)
        local l = W.Text(page, 12, T.accent)
        l:SetPoint("TOPLEFT", 4, y - 5)
        l:SetText(label)
        W.Dropdown(page, 230, opts, get, set):SetPoint("TOPLEFT", 170, y)
        y = y - 30
    end
    local function Tick(label, key, after)
        W.Checkbox(page, label, function() return db[key] end, function(on)
            db[key] = on
            if after then after() end
            All()
        end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end

    Head("Layout")
    Pick("Raid size", { { "auto", "Auto" }, { "10", "10-man" }, { "20", "20-man" }, { "40", "40-man" } },
        function() return db.mode end,
        function(v)
            db.mode = v
            if InCombatLockdown() then CUI:Print("The layout changes when combat ends.") end
            RF:ApplyMode()
        end)
    Pick("Groups", { { "rows", "each group is a row" }, { "columns", "each group is a column" } },
        function() return db.groups end,
        function(v)
            db.groups = v
            if InCombatLockdown() then CUI:Print("The layout changes when combat ends.") end
            RF:ApplyMode()
        end)
    local wstep = W.Stepper(page, "Width adjust", function() return db.wAdj end,
        function(v) db.wAdj = v; RF:ApplyMode() end, -30, 60, 2, " px")
    wstep:SetPoint("TOPLEFT", 4, y)
    local hstep = W.Stepper(page, "Height adjust", function() return db.hAdj end,
        function(v) db.hAdj = v; RF:ApplyMode() end, -10, 30, 2, " px")
    hstep:SetPoint("TOPLEFT", 4, y - 30)
    y = y - 62
    local test = W.Button(page, 230, 22, "Preview a full raid (on / off)")
    test:SetPoint("TOPLEFT", 4, y)
    test:SetScript("OnClick", function() RF:Test() end)
    local ptest = W.Button(page, 200, 22, "Preview a party (on / off)")
    ptest:SetPoint("LEFT", test, "RIGHT", 8, 0)
    ptest:SetScript("OnClick", function()
        local UF = CUI.UnitFrames
        if UF and UF.PartyTest then UF.PartyTest() else CUI:Print("Party frames are part of the Unit Frames module.") end
    end)
    y = y - 38

    Head("Raid and party frames")
    Pick("Bars", { { "class", "class color" }, { "dark", "dark, names in class color" } },
        function() return db.barStyle end, function(v) db.barStyle = v; All() end)
    Pick("Role icons", { { "tankheal", "tank and healer" }, { "all", "everyone" }, { "off", "off" } },
        function() return db.roleIcons end, function(v) db.roleIcons = v; All() end)
    Pick("Role icon size", { { "small", "small" }, { "medium", "medium" }, { "large", "large" } },
        function() return db.roleSize end, function(v) db.roleSize = v; All() end)
    Tick("Work out missing roles from talents (looks at players near you, out of combat)", "roleLook", function() CUI.Roles.Changed() end)
    local poll = W.Button(page, 230, 22, "Role check (leader, assistants)")
    poll:SetPoint("TOPLEFT", 4, y - 2)
    poll:SetScript("OnClick", function() CUI.Roles.Poll() end)
    y = y - 34
    Tick("What I cast on them: heals over time, shields, Innervate, Soulstone", "showHots")
    Tick("Time left on those icons (orange for the last 5 seconds)", "hotTime")
    Pick("Size of those icons", { { "small", "small" }, { "medium", "medium" }, { "large", "large" } },
        function() return db.hotSize end, function(v) db.hotSize = v; All() end)
    Tick("Big cooldowns (Shield Wall, Last Stand, Blessing of Protection)", "showBig")
    Tick("Red strip on top: has aggro and is not a tank", "showAggro")
    Pick("PvP tag on flagged players", { { "all", "party and raid frames" }, { "party", "party frames only" }, { "off", "off" } },
        function() return db.pvpMark end, function(v) db.pvpMark = v; All() end)
    y = y - 8

    Head("Raid frames")
    Pick("Health number", { { "deficit", "missing health" }, { "percent", "percent" }, { "none", "none" } },
        function() return db.healthText end, function(v) db.healthText = v; All() end)
    Tick("Outline and color the frame when there is something to dispel", "dispelBorder")
    Tick("Show the icon of that debuff", "debuffIcons")
    Tick("Only debuffs I can remove right now", "dispelOnly")
    Tick("Fade members who are out of range", "rangeFade")
    Pick("Mana bars", { { "healers", "healers only" }, { "all", "everyone with mana" }, { "off", "off" } },
        function() return db.manaWho end, function(v) db.manaWho = v; All() end)
    Pick("Show mana bars in", { { "all", "every raid size" }, { "20", "10 and 20-man" }, { "10", "10-man only" } },
        function() return db.manaWhere end, function(v) db.manaWhere = v; All() end)

    W.Notes(page, 4, y - 12, width, "", {
            { "Where a role comes from", "in this order: set by hand (/cysraid role), the game's role, Main Tank, what other Cys's UI users share, their talents. A Priest nobody knows more about counts as a healer." },
            { "What I cast on them", "each has its own spot, counted from the right: Rejuvenation, Regrowth, Wild Growth for a Druid, Renew and Power Word: Shield for a Priest, Riptide for a Shaman. Then Earth Shield, Soulstone, Fear Ward, Prayer of Mending or Beacon of Light, then your other buffs of up to 30 seconds, like Innervate. On your own frame only the named ones show." },
            { "PvP tag", "a small red tag on everyone who is PvP flagged, also while they are dead. Healing, buffing or resurrecting them flags you too. Not shown in dungeons, raids and battlegrounds. The warning for it is on the Warnings page." },
            { "Debuffs you can remove", "color the whole frame and show their icon. New cures count as soon as you learn them." },
            "Auto picks 10, 20 or 40-man from the highest raid group in use.",
            "Colors of the dispel outline: blue Magic, purple Curse, brown Disease, green Poison.",
            "Only debuffs I can remove goes by the cures you have learned (warlocks: Felhunter out).",
            "The space behind the health turns dark red below 35%.",
            "Layout changes wait until combat ends.",
            "Needs a /reload when switching the module on or off - Blizzard's raid frames come straight back when it is off.",
            "Click-casting addons like Clique work on these frames.",
        })
    page.contentHeight = -y + 300
end)
