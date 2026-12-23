--------------------------------------------------------------------------------
-- Cys's UI - Cys's UI Users
--
-- Says a quiet hello to other players running Cys's UI and marks them: a "Cys's UI <version>" line on their
-- tooltip, and (switch, default off) a chat note the first time one joins your group.
--
-- How: addon messages on the "CysUI" prefix, which other players never see in chat.
--   "H:<version>"  hello, sent to your group when it grows, and to your guild at login
--   "R:<version>"  the answer, whispered back once to whoever said hello
--   "P:<T|H|D>:<guid>"  your role (tank, healer, damage), to your group only, when the game has no role for you
--   "Q:1"          asks the group for those roles after a login or reload
-- Nothing else is ever sent. Sent only out of combat.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T
local Compat = CysUICompat

local Hello = {}
CUI.Hello = Hello

local PREFIX = "CysUI"
local KEEP_DAYS = 30
local CYS_MARK = "|TInterface\\Icons\\INV_Misc_GroupNeedMore:12:12:0:0:64:64:5:59:5:59|t"

local function DB()
    CysUIDB.hello = CysUIDB.hello or {}
    local db = CysUIDB.hello
    if db.tooltip == nil then db.tooltip = true end
    if db.chatNote == nil then db.chatNote = false end
    if db.guild == nil then db.guild = true end
    if db.role == nil then db.role = true end
    if db.frameMark == nil then db.frameMark = true end
    db.seen = db.seen or {} -- [Name] = { v = version, t = last seen }
    if not db.nameKeys then
        -- one-time move from the old "Name-Realm" keys: keep the newest sighting per name
        local old = db.seen
        db.seen = {}
        for k, e in pairs(old) do
            local name = type(k) == "string" and k:match("^([^%-]+)")
            if name and type(e) == "table" then
                local cur = db.seen[name]
                if not cur or (e.t or 0) > (cur.t or 0) then db.seen[name] = e end
            end
        end
        db.nameKeys = true
    end
    return db
end

local function Now() return (GetServerTime and GetServerTime()) or time() end

local function MyVersion()
    local v = CUI.GetVersion and CUI:GetVersion("CysUI")
    return (v and v ~= "?") and v or "?"
end

-- Players are keyed by character name alone. WoW Forever is one server with rulesets, and the realm part
-- is not reported the same way everywhere (addon message senders come with no realm, the old realm name
-- or an empty one), so "Name-Realm" keys stopped matching and nobody got marked.
local function KeyFromName(full)
    if type(full) ~= "string" or Compat.Secret(full) then return nil end
    local name = full:match("^([^%-]+)")
    if not name then return nil end
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return nil end
    return name
end

local KeyFromSender = KeyFromName

local function KeyFromUnit(unit)
    local ok, name = pcall(UnitName, unit)
    if not ok or not name or Compat.Secret(name) then return nil end
    return KeyFromName(name)
end

local myKey

--------------------------------------------------------------------------------
-- Sending
--------------------------------------------------------------------------------
local function Send(msg, channel, target)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    if InCombatLockdown() then return end
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, channel, target)
end

local function GroupChannel()
    if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
        return "INSTANCE_CHAT"
    end
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
end

local pendingGroup, pendingGuild = false, false
local pendingRole, askRoles, sentRole = false, false, nil
local CODES = { TANK = "T", HEALER = "H", DAMAGER = "D" }
local function RoleMessage()
    local role = DB().role and CUI.Roles and CUI.Roles.ToShare()
    local guid = role and Compat.Plain(UnitGUID("player"))
    return guid and "P:" .. CODES[role] .. ":" .. guid or nil
end
local lastGroupHello, lastGroupSize = 0, 0

local function Flush()
    if InCombatLockdown() then return end -- tried again when the fight ends
    local hello = "H:" .. MyVersion()
    if pendingGroup then
        pendingGroup = false
        local ch = GroupChannel()
        if ch then Send(hello, ch); lastGroupHello = GetTime(); pendingRole = true end
    end
    if pendingRole then
        pendingRole = false
        local ch, msg = GroupChannel(), RoleMessage()
        if ch and msg then Send(msg, ch) end
        sentRole = msg
    end
    if askRoles then
        askRoles = false
        local ch = GroupChannel()
        if ch then Send("Q:1", ch) end
    end
    if pendingGuild then
        pendingGuild = false
        if IsInGuild() and DB().guild then Send(hello, "GUILD") end
    end
end

-- your role changed (talents, a form, set by hand): tell the group once
local function RoleChanged()
    if not Hello.enabled or not IsInGroup() or RoleMessage() == sentRole then return end
    pendingRole = true
    C_Timer.After(2, Flush)
end

local function GroupGrew()
    local size = GetNumGroupMembers() or 0
    local grew = size > lastGroupSize
    lastGroupSize = size
    if size <= 1 or not grew then return end
    pendingGroup = true
    -- one hello per 10 s however fast people join
    local wait = max(1, 10 - (GetTime() - lastGroupHello))
    C_Timer.After(wait, Flush)
end

--------------------------------------------------------------------------------
-- Receiving
--------------------------------------------------------------------------------
local lastAnswer = -99
local answered = {} -- [key] = GetTime() of our last answer (this session)
local noted = {}    -- chat note shown this session

--------------------------------------------------------------------------------
-- Mark on Cys's UI unit frames (target, focus, party): a small Cys badge in the top-right corner
--------------------------------------------------------------------------------
local MARK_ICON = "Interface\\Icons\\INV_Misc_GroupNeedMore"
local MARKED = { target = true, focus = true, party1 = true, party2 = true, party3 = true, party4 = true }

local function MarkFor(f)
    if f.cysUserMark then return f.cysUserMark end
    local m = CreateFrame("Frame", nil, f)
    m:SetSize(13, 13)
    m:SetPoint("CENTER", f, "TOPRIGHT", -3, -1)
    m:SetFrameLevel(f:GetFrameLevel() + 12)
    local edge = m:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints()
    edge:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 1)
    local icon = m:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetTexture(MARK_ICON)
    icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
    m:EnableMouse(true)
    m:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Uses Cys's UI " .. (self.version or ""), T.accent[1], T.accent[2], T.accent[3])
        GameTooltip:Show()
    end)
    m:SetScript("OnLeave", function() GameTooltip:Hide() end)
    m:Hide()
    f.cysUserMark = m
    return m
end

function Hello.UpdateMarks()
    local UF = CUI.UnitFrames
    if not (UF and UF.frames) then return end
    local on = DB().frameMark
    for _, f in pairs(UF.frames) do
        local unit = f.unit
        if unit and MARKED[unit] then
            local version
            if on and UnitExists(unit) then
                local okP, isPlayer = pcall(UnitIsPlayer, unit)
                if okP and not Compat.Secret(isPlayer) and isPlayer then
                    local key = KeyFromUnit(unit)
                    local e = key and key ~= myKey and DB().seen[key]
                    version = e and e.v
                end
            end
            if version then
                local m = MarkFor(f)
                m.version = version
                m:Show()
            elseif f.cysUserMark then
                f.cysUserMark:Hide()
            end
        end
    end
end

local function Seen(key, version, sender)
    if not key or key == myKey then return end
    local db = DB()
    local first = not db.seen[key]
    db.seen[key] = { v = version, t = Now() }
    if Hello.UpdateMarks then pcall(Hello.UpdateMarks) end
    if CUI.UpdateHeard then pcall(CUI.UpdateHeard, version) end
    local inGroup = (UnitInParty(key) or UnitInRaid(key)) and true or false
    if db.chatNote and not noted[key] and (first or inGroup) then
        noted[key] = true
        print(format("|cFFE6C068Cys's UI|r: %s %s uses Cys's UI too (%s).", CYS_MARK, key, version))
    end
end

-- Cys's UI's update check ("a newer version is out") shares the version in guild / group too, on its
-- own prefix. Those count as a sighting, so users are spotted even when a hello is missed.
function Hello.Heard(sender, version)
    if not Hello.enabled or type(version) ~= "string" then return end
    local key = KeyFromSender(sender)
    if not key or key == myKey then return end
    Seen(key, version, sender)
end

local function OnAddonMessage(prefix, msg, channel, sender)
    if Compat.Secret(prefix) or Compat.Secret(msg) or prefix ~= PREFIX or type(msg) ~= "string" then return end
    local code, guid = msg:match("^P:([THD]):(Player%-[%w%-]+)$")
    if code then
        if channel ~= "GUILD" and CUI.Roles then
            CUI.Roles.Shared(guid, code == "T" and "TANK" or code == "H" and "HEALER" or "DAMAGER")
        end
        return
    end
    if msg == "Q:1" then -- someone logged in or reloaded; everyone answers in the group, spread over a few seconds
        if KeyFromSender(sender) ~= myKey and not pendingRole and GetTime() - lastAnswer > 15 then
            lastAnswer = GetTime()
            pendingRole = true
            C_Timer.After(1 + math.random() * 4, Flush)
        end
        return
    end
    local kind, version = msg:match("^([HR]):([%w%.%-]+)$")
    if not kind then return end
    local key = KeyFromSender(sender)
    if not key or key == myKey then return end
    Seen(key, version, sender)
    if kind == "H" then
        local last = answered[key]
        if not last or GetTime() - last > 300 then
            answered[key] = GetTime()
            Send("R:" .. MyVersion(), "WHISPER", sender)
        end
    end
end

--------------------------------------------------------------------------------
-- Tooltip mark
--------------------------------------------------------------------------------
local function OnUnit(tip)
    if tip ~= GameTooltip or not DB().tooltip then return end
    local ok, _, unit = pcall(tip.GetUnit, tip)
    if not ok or not unit or Compat.Secret(unit) then return end
    local okP, isPlayer = pcall(UnitIsPlayer, unit)
    if not okP or Compat.Secret(isPlayer) or not isPlayer then return end
    local key = KeyFromUnit(unit)
    local e = key and (key == myKey and { v = MyVersion() } or DB().seen[key])
    if not e then return end
    tip:AddLine(format("%s Cys's UI %s", CYS_MARK, e.v or ""), T.accent[1], T.accent[2], T.accent[3])
    tip:Show()
end

-- for other windows (Cys's Friends guild list): the Cys's UI line for a "Name" or "Name-Realm"
function Hello.Version(fullName)
    local key = KeyFromSender(fullName)
    if not key then return nil end
    if key == myKey then return MyVersion() end
    local e = DB().seen[key]
    return e and e.v
end

function Hello.AddLine(tip, fullName)
    if not DB().tooltip then return end
    local v = Hello.Version(fullName)
    if v then tip:AddLine(format("%s Cys's UI %s", CYS_MARK, v), T.accent[1], T.accent[2], T.accent[3]) end
end

--------------------------------------------------------------------------------
-- Start-up
--------------------------------------------------------------------------------
function Hello.Enable()
    local db = DB()
    Hello.enabled = true
    myKey = KeyFromUnit("player")
    local cutoff = Now() - KEEP_DAYS * 86400
    for k, e in pairs(db.seen) do if (e.t or 0) < cutoff then db.seen[k] = nil end end

    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    end
    local f = CreateFrame("Frame")
    f:RegisterEvent("CHAT_MSG_ADDON")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:RegisterEvent("GROUP_ROSTER_UPDATE")
    f:RegisterEvent("PLAYER_REGEN_ENABLED")
    pcall(f.RegisterEvent, f, "PLAYER_TARGET_CHANGED")
    pcall(f.RegisterEvent, f, "PLAYER_FOCUS_CHANGED")
    local greeted = false
    f:SetScript("OnEvent", function(_, ev, ...)
        if ev == "CHAT_MSG_ADDON" then
            OnAddonMessage(...)
        elseif ev == "PLAYER_ENTERING_WORLD" then
            myKey = KeyFromUnit("player")
            if not greeted then
                greeted = true
                lastGroupSize = 0
                pendingGuild = true
                C_Timer.After(10, function() askRoles = IsInGroup() and true or false; GroupGrew(); Flush() end)
            end
        elseif ev == "GROUP_ROSTER_UPDATE" then
            if greeted then GroupGrew() end
            if not IsInGroup() then lastGroupSize = 0 end
            C_Timer.After(0.2, function() pcall(Hello.UpdateMarks) end)
        elseif ev == "PLAYER_TARGET_CHANGED" or ev == "PLAYER_FOCUS_CHANGED" then
            pcall(Hello.UpdateMarks)
        elseif ev == "PLAYER_REGEN_ENABLED" then
            if pendingGroup or pendingGuild or pendingRole or askRoles then Flush() end
        end
    end)

    if CUI.Roles then CUI.Roles.OnChange(RoleChanged) end

    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Unit, OnUnit)
    else
        pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", OnUnit)
    end
end

SLASH_CYSHELLO1 = "/cuiusers"
SlashCmdList.CYSHELLO = function(arg)
    arg = strlower(strtrim(arg or ""))
    if arg == "ping" then
        -- say hello to your group and guild right now (handy for testing with a friend)
        if InCombatLockdown() then
            print("|cFFE6C068Cys's UI|r: not during a fight - try again after.")
            return
        end
        pendingGroup, pendingGuild = true, true
        Flush()
        print("|cFFE6C068Cys's UI|r: hello sent to your group and guild. Anyone running Cys's UI will answer.")
        return
    end
    local list = {}
    for k, e in pairs(DB().seen) do list[#list + 1] = { k = k, e = e } end
    table.sort(list, function(a, b) return (a.e.t or 0) > (b.e.t or 0) end)
    print(format("|cFFE6C068Cys's UI|r: %d other player%s seen with Cys's UI (last %d days):", #list,
        #list == 1 and "" or "s", KEEP_DAYS))
    for i = 1, min(#list, 30) do
        local ago = Now() - (list[i].e.t or Now())
        print(format("  %s  %s  |cFF999999%s|r", list[i].k, list[i].e.v or "?",
            ago >= 86400 and format("%dd ago", floor(ago / 86400)) or format("%dh ago", floor(ago / 3600))))
    end
end

CUI:RegisterModule({
    key = "hello",
    name = "Cys's UI Users",
    addon = "CysUI",
    desc = "Spots other players running Cys's UI and marks them on their tooltip. Shares only the version, and your role with your group.",
    onEnable = Hello.Enable,
    open = function() CUI:OpenConfig("Cys's UI Users") end,
})

CUI:RegisterPage("Cys's UI Users", function(page)
    local db = DB()
    local width = 480
    W.Header(page, "Cys's UI Users", width):SetPoint("TOPLEFT", 0, -4)
    local tt = W.Checkbox(page, "Mark Cys's UI users on their tooltip", function() return db.tooltip end,
        function(on) db.tooltip = on end)
    tt:SetPoint("TOPLEFT", 4, -34)
    local gu = W.Checkbox(page, "Say hello to your guild when you log in", function() return db.guild end,
        function(on) db.guild = on end)
    gu:SetPoint("TOPLEFT", 4, -60)
    local cn = W.Checkbox(page, "Chat note when a Cys's UI user joins your group", function() return db.chatNote end,
        function(on) db.chatNote = on end)
    cn:SetPoint("TOPLEFT", 4, -86)
    local fm = W.Checkbox(page, "Small Cys mark on their target, focus and party frames",
        function() return db.frameMark end, function(on) db.frameMark = on; pcall(Hello.UpdateMarks) end)
    fm:SetPoint("TOPLEFT", 4, -112)
    local ro = W.Checkbox(page, "Share my role with my group (tank and healer icons)", function() return db.role end,
        function(on) db.role = on; RoleChanged() end)
    ro:SetPoint("TOPLEFT", 4, -138)
    local forget = W.Button(page, 150, 22, "Forget everyone seen")
    forget:SetPoint("TOPLEFT", 4, -174)
    forget:SetScript("OnClick", function() wipe(db.seen); pcall(Hello.UpdateMarks) end)
    W.Notes(page, 4, -212, width, "", {
        "Cys's UI quietly says hello to your group when it grows and to your guild when you log in. Other players running it answer, and their tooltip gets a line: Cys's UI and their version.",
        "These are hidden addon messages: nobody sees them in chat. What is shared: the version of Cys's UI, and with your group whether you are tank, healer or damage, for the role icons. Nothing is sent during a fight.",
        "Players are remembered for 30 days. /cuiusers lists who has been seen; /cuiusers ping says hello right now.",
    })
end)
