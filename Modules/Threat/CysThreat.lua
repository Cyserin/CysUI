--------------------------------------------------------------------------------
-- Cys's UI - group threat list and target threat %
-- (The old threat bar is gone: the nameplates already show the same thing.)
--
-- Group threat list: everyone in your group (or raid) on your target's threat list, highest first, in class
--   colors. Your own line is always shown. Only while you are in a group and fighting.
-- (The pull warning and the tank warnings are in Modules\Alerts\CysAlerts.lua, in the one Warnings spot.)
-- Target threat: your threat percent beside the target frame while you are in a group.
--
-- WoW Forever: the game hides ("secret") threat numbers on bosses during an encounter. A secret number can
-- still fill a bar and show as text, so the list keeps working there, but it can't be sorted (it stays in
-- group order, tanks first).
-- Settings: /cui -> Threat. Move the pieces in /cui layout.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local floor, max, min = math.floor, math.max, math.min

local DEFAULTS = {
    role = "auto",      -- auto / tank / dps
    list = true,        -- group threat list
    listSolo = false,   -- ... also when not in a group
    listRows = 5,
    listPets = false,   -- pets on the list
    targetPct = true,   -- my threat percent beside the target frame
}

local function DB()
    CysUIDB = CysUIDB or {}
    CysUIDB.threat = CysUIDB.threat or {}
    local db = CysUIDB.threat
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = v end
    end
    if not db.soloV then db.soloV = 1; db.listSolo = false end -- 0.58.59: alone, the list only ever says "me, 100%"
    return db
end

local sample   -- when set, the example is showing: { pct, status }

local function IsTank()
    local role = DB().role
    if role == "tank" then return true end
    if role == "dps" then return false end
    -- Automatic: the same role the nameplates work out (group role in a group; solo: Protection talents,
    -- Bear Form or Rockbiter Weapon)
    local NP = CUI.Nameplates
    if NP and NP.autoRole then return NP.autoRole == "tank" end
    if UnitGroupRolesAssigned then
        return UnitGroupRolesAssigned("player") == "TANK"
    end
    return false
end

-- WoW Forever can hand any of these back as a locked ("secret") value. Plain() turns a locked value into nil and
-- Flag() a locked true/false into false, so nothing below tests or does math on one.
local Plain, Flag, Secret = CysUICompat.Plain, CysUICompat.Flag, CysUICompat.Secret

local function HostileTarget()
    return Flag(UnitExists("target")) and Flag(UnitCanAttack("player", "target")) and not Flag(UnitIsDead("target"))
end

-- returns percent (0-100 or nil), status (0-3 or nil), tanking (bool)
local function Read()
    if not HostileTarget() then return nil end
    if UnitDetailedThreatSituation then
        local tanking, status, scaled = UnitDetailedThreatSituation("player", "target")
        tanking, status, scaled = Flag(tanking), Plain(status), Plain(scaled)
        if status ~= nil or scaled ~= nil then
            return scaled, status or 0, tanking
        end
    end
    if UnitThreatSituation then
        local status = Plain(UnitThreatSituation("player", "target"))
        if status ~= nil then return nil, status, status >= 2 end
    end
    -- last resort: is the target looking at me
    local tt = Flag(UnitExists("targettarget")) and Flag(UnitIsUnit("targettarget", "player"))
    return nil, tt and 3 or 0, tt and true or false
end

--------------------------------------------------------------------------------
-- Group threat list
--------------------------------------------------------------------------------
local list, listHead, rows = nil, nil, {}
local listSample
local ROW_H = 16
local MAX_ROWS = 10

local entries, pool = {}, {}

local function ClassColor(unit)
    local _, class = UnitClass(unit)
    class = Plain(class)
    local c = class and (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS)[class]
    if c then return c.r, c.g, c.b end
    return 0.6, 0.6, 0.6 -- pets
end

local function Collect()
    wipe(entries)
    local db = DB()
    local secretSeen = false
    local function Add(unit, order)
        if not Flag(UnitExists(unit)) then return end
        local ok, tanking, _, scaled, _, raw = pcall(UnitDetailedThreatSituation, unit, "target")
        if not ok then return end
        local secret = Secret(scaled)
        if not secret and scaled == nil then return end -- not on this mob's threat list
        if secret then secretSeen = true end
        local e = tremove(pool) or {}
        e.unit, e.scaled, e.secret, e.order = unit, scaled, secret, order
        e.raw = Plain(raw) or 0
        e.tanking = Flag(tanking)
        e.tankRole = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit) == "TANK" or false
        e.player = Flag(UnitIsUnit(unit, "player"))
        entries[#entries + 1] = e
    end
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            Add("raid" .. i, i)
            if db.listPets then Add("raidpet" .. i, 100 + i) end
        end
    else
        Add("player", 0)
        if db.listPets then Add("pet", 100) end
        for i = 1, GetNumSubgroupMembers() do
            Add("party" .. i, i)
            if db.listPets then Add("partypet" .. i, 100 + i) end
        end
    end
    if secretSeen then
        -- secret numbers can't be compared: tanks first, then group order
        table.sort(entries, function(a, b)
            local ta, tb = a.tanking or a.tankRole, b.tanking or b.tankRole
            if ta ~= tb then return ta end
            return a.order < b.order
        end)
    else
        table.sort(entries, function(a, b)
            if a.scaled ~= b.scaled then return a.scaled > b.scaled end
            if a.raw ~= b.raw then return a.raw > b.raw end
            return a.order < b.order
        end)
    end
    return secretSeen
end

local function Recycle()
    for i = #entries, 1, -1 do pool[#pool + 1] = entries[i]; entries[i] = nil end
end

local function MakeRow(i)
    local r = CreateFrame("StatusBar", nil, list)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", list, "TOPLEFT", 1, -18 - (i - 1) * (ROW_H + 1))
    r:SetPoint("TOPRIGHT", list, "TOPRIGHT", -1, -18 - (i - 1) * (ROW_H + 1))
    r:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    r:SetMinMaxValues(0, 100)
    W.Texture(r, "BACKGROUND", { 1, 1, 1, 0.05 }):SetAllPoints()
    r.role = r:CreateTexture(nil, "OVERLAY")
    r.role:SetSize(12, 12)
    r.role:SetPoint("LEFT", 3, 0)
    r.role:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES")
    r.role:SetTexCoord(0, 19 / 64, 22 / 64, 41 / 64)
    r.name = r:CreateFontString(nil, "OVERLAY")
    r.name:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "OUTLINE")
    r.name:SetPoint("LEFT", 18, 0)
    r.name:SetJustifyH("LEFT")
    r.pct = r:CreateFontString(nil, "OVERLAY")
    r.pct:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "OUTLINE")
    r.pct:SetPoint("RIGHT", -4, 0)
    r.name:SetPoint("RIGHT", r.pct, "LEFT", -4, 0)
    r.mark = W.Texture(r, "OVERLAY", { T.accent[1], T.accent[2], T.accent[3], 1 })
    r.mark:SetPoint("TOPLEFT", -1, 0); r.mark:SetPoint("BOTTOMLEFT", -1, 0); r.mark:SetWidth(2)
    rows[i] = r
    return r
end

local function BuildList()
    if list then return end
    list = CreateFrame("Frame", "CysThreatListFrame", UIParent)
    list:SetSize(200, 18 + 5 * (ROW_H + 1))
    list:SetPoint("CENTER", UIParent, "CENTER", 420, -120)
    list:SetFrameStrata("MEDIUM")
    W.Texture(list, "BACKGROUND", { 0.08, 0.085, 0.1, 0.85 }):SetAllPoints()
    W.Border(list, 1, T.border, "BORDER")
    listHead = list:CreateFontString(nil, "OVERLAY")
    listHead:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "OUTLINE")
    listHead:SetPoint("TOPLEFT", 5, -3)
    listHead:SetPoint("TOPRIGHT", -5, -3)
    listHead:SetJustifyH("LEFT")
    listHead:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
    local line = W.Texture(list, "BORDER", T.line)
    line:SetPoint("TOPLEFT", 1, -16); line:SetPoint("TOPRIGHT", -1, -16); line:SetHeight(1)
    list:Hide()
    CUI:RegisterMovable(list, "threatlist", "Group Threat", { point = "CENTER", x = 440, y = -92, resizable = true, minW = 140 })
end

local function FillRow(r, name, nr, ng, nb, value, secret, tank, mine)
    r:SetStatusBarColor(nr, ng, nb, 0.75)
    r:SetValue(value)
    if secret then r.pct:SetFormattedText("%.0f%%", value)
    else r.pct:SetFormattedText("%d%%", floor(value + 0.5)) end
    r.name:SetText(name)
    r.role:SetShown(tank)
    r.name:SetPoint("LEFT", tank and 18 or 5, 0)
    r.mark:SetShown(mine)
    r:Show()
end

local SAMPLE_LIST = {
    { "Tank", "WARRIOR", 100, true }, { "You", nil, 92, false, true }, { "Mage", "MAGE", 71 },
    { "Rogue", "ROGUE", 58 }, { "Healer", "SHAMAN", 24 },
}

local function UpdateList()
    if not list then return end
    local db = DB()
    if not db.list then list:Hide() return end
    local shown = 0
    if listSample then
        listHead:SetText("Example mob")
        for i, s in ipairs(SAMPLE_LIST) do
            if i > db.listRows then break end
            local r = rows[i] or MakeRow(i)
            local cr, cg, cb
            if s[2] then local c = RAID_CLASS_COLORS[s[2]]; cr, cg, cb = c.r, c.g, c.b
            else cr, cg, cb = ClassColor("player") end
            FillRow(r, s[1], cr, cg, cb, s[3], false, s[4], s[5])
            shown = i
        end
    else
        if not (IsInGroup() or db.listSolo) or not HostileTarget() or not UnitDetailedThreatSituation then list:Hide() return end
        local secret = Collect()
        local n = min(#entries, db.listRows)
        -- my own line always shows: swap it into the last row when it would be cut off
        local mine
        for i, e in ipairs(entries) do if e.player then mine = i break end end
        if mine and mine > n and n > 0 then entries[n], entries[mine] = entries[mine], entries[n] end
        for i = 1, n do
            local e = entries[i]
            local r = rows[i] or MakeRow(i)
            local cr, cg, cb = ClassColor(e.unit)
            FillRow(r, UnitName(e.unit), cr, cg, cb, e.scaled, e.secret, e.tanking or (secret and e.tankRole), e.player)
        end
        shown = n
        Recycle()
        if shown == 0 then list:Hide() return end
        listHead:SetText((UnitName("target")))
    end
    for i = shown + 1, #rows do rows[i]:Hide() end
    list:SetHeight(18 + shown * (ROW_H + 1))
    list:Show()
end

--------------------------------------------------------------------------------
-- Threat percent beside the target frame
--------------------------------------------------------------------------------
local tpFrame, tpText

local function BuildTargetPct()
    if tpFrame then return true end
    local tf = _G.CysUITargetFrame or _G.TargetFrame
    if not tf then return false end
    tpFrame = CreateFrame("Frame", "CysThreatTargetPct", tf) -- hides with the target frame
    tpFrame:SetSize(50, 16)
    tpFrame:SetPoint("BOTTOMLEFT", tf, "BOTTOMRIGHT", 6, 0) -- under the target of target docked up there
    tpText = tpFrame:CreateFontString(nil, "OVERLAY")
    tpText:SetFont(CysUICompat.Font(), CysUICompat.FontSize(13), "OUTLINE")
    tpText:SetPoint("LEFT")
    if tf.cysBig then -- the clean look has a spot for it inside the frame
        tpFrame:ClearAllPoints()
        tpFrame:SetPoint("BOTTOMRIGHT", tf.health, "BOTTOMRIGHT", -6, 2)
        tpFrame:SetFrameLevel(tf.overlay:GetFrameLevel() + 1)
        tpFrame.words = "Threat "
        tpText:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "OUTLINE")
        tpText:SetShadowColor(0, 0, 0, 0.9)
        tpText:SetShadowOffset(1, -1)
        tpText:ClearAllPoints()
        tpText:SetPoint("BOTTOMRIGHT")
    end
    tpFrame:Hide()
    return true
end

local function UpdateTargetPct(pct, status, tanking)
    if not BuildTargetPct() then return end
    local db = DB()
    if sample then
        pct, status, tanking = sample.pct, sample.status, sample.status >= 3
    elseif not db.targetPct or not IsInGroup() or status == nil or (status == 0 and not (pct and pct > 0)) then
        tpFrame:Hide() return
    end
    if pct then
        tpText:SetFormattedText("%s%d%%", tpFrame.words or "", floor(max(0, min(100, pct)) + 0.5))
    else
        -- bosses: the number is locked, but the game can still print it
        local _, _, raw = UnitDetailedThreatSituation("player", "target")
        if Secret(raw) then tpText:SetFormattedText("%s%.0f%%", tpFrame.words or "", raw) else tpFrame:Hide() return end
    end
    local r, g, b = 1, 1, 1
    if IsTank() then
        if tanking then r, g, b = 0.48, 0.89, 0.6 else r, g, b = 1, 0.6, 0.3 end
    elseif GetThreatStatusColor then
        local ok, cr, cg, cb = pcall(GetThreatStatusColor, status)
        if ok and cr then r, g, b = cr, cg, cb end
        if status == 0 then r, g, b = 0.85, 0.85, 0.85 end
    end
    tpText:SetTextColor(r, g, b)
    tpFrame:Show()
end

local function Update()
    local pct, status, tanking = Read()
    UpdateTargetPct(pct, status, tanking)
    UpdateList()
end
Update = CysUICompat.Guard("Threat", Update) -- WoW Forever: a locked value skips one update instead of erroring

local built
local function Build()
    if built then return end
    built = true
    BuildList()
end

local ev
local function Enable()
    if ev then return end
    Build()
    ev = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE", "PLAYER_REGEN_DISABLED",
                         "PLAYER_REGEN_ENABLED", "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD" }) do
        pcall(ev.RegisterEvent, ev, e)
    end
    ev:SetScript("OnEvent", function() Update() end)
    -- the threat events are patchy on Classic, so look a few times a second as well
    C_Timer.NewTicker(0.25, Update)
end

local function Example()
    Build()
    local steps = { { 20, 0 }, { 55, 1 }, { 88, 2 }, { 100, 3 } }
    local i = 0
    local tick
    listSample = true
    tick = C_Timer.NewTicker(0.6, function()
        i = i + 1
        local s = steps[i]
        if s then sample = { pct = s[1], status = s[2] } else sample = nil; listSample = nil; tick:Cancel() end
        Update()
    end, #steps + 1)
end

CUI:RegisterModule({
    key = "threat",
    name = "Threat",
    defaultOff = true, -- the nameplates already color by threat; tick it on if you want these too
    addon = "CysUI",
    desc = "A group threat list and your threat % beside the target frame. Move them in /cui layout. The pull warning is under Warnings.",
    onEnable = Enable,
    open = function() CUI:OpenConfig("Threat") end,
})

CUI:RegisterPage("Threat", function(page)
    local db = DB()
    local width = 480
    W.Header(page, "Threat", width):SetPoint("TOPLEFT", 0, -4)
    local intro = W.Text(page, 12, T.text)
    intro:SetPoint("TOPLEFT", 4, -34); intro:SetWidth(width - 8); intro:SetJustifyV("TOP"); intro:SetSpacing(3)
    intro:SetText("The whole group's threat and your threat % beside the target frame. Move them with /cui layout. The pull warning is on the Warnings page.")

    local y = -76
    local dd = W.Dropdown(page, 220, { { "auto", "Colors for: Automatic" }, { "tank", "Colors for: Tank" }, { "dps", "Colors for: Damage dealer" } },
        function() return db.role end, function(v) db.role = v; Update() end)
    dd:SetPoint("TOPLEFT", 4, y); y = y - 36
    local function Check(label, key)
        local c = W.Checkbox(page, label, function() return db[key] end, function(on) db[key] = on; Update() end)
        c:SetPoint("TOPLEFT", 4, y); y = y - 26
    end
    local function Sub(text)
        y = y - 6
        W.Header(page, text, width):SetPoint("TOPLEFT", 0, y)
        y = y - 32
    end

    Check("My threat % beside the target frame (in a group)", "targetPct")

    Sub("Group threat list")
    Check("Show the group threat list", "list")
    Check("Also show it when I am not in a group", "listSolo")
    Check("List pets too", "listPets")
    W.Stepper(page, "Lines", function() return db.listRows end, function(v) db.listRows = v; Update() end, 2, MAX_ROWS, 1)
        :SetPoint("TOPLEFT", 4, y)
    y = y - 34

    local test = W.Button(page, 150, 22, "Show an example", true)
    test:SetPoint("TOPLEFT", 4, y)
    test:SetScript("OnClick", Example)
    W.Notes(page, 4, y - 40, width, "", {
        "Automatic uses your group role while you are in a group. Solo (or with no role set) it counts you as a tank with most talent points in Protection (Warrior, Paladin), in Bear Form, or with Rockbiter Weapon on (Shaman), the same as the nameplates.",
        "The percent is how close you are to pulling: 100% means the mob comes for you (the tank shows 100%). Melee pull at 110% of the tank's threat, ranged at 130%; the game works that out for you.",
        "The group list shows only in a group while someone has threat on your target. Your own line is always on it, marked in gold.",
        "The percent beside the target frame is white when safe, then yellow, orange and red as you get close to pulling. For tanks it is green while you hold the mob.",
        "WoW Forever hides threat numbers on bosses during a fight. The list still shows everyone's bar but in group order (tanks first).",
    })
end)
