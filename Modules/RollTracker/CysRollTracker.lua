--------------------------------------------------------------------------------
-- Cys's Roll Tracker - tracks /roll and "pass" for loot and announces the winner.
--
--   Party (2-5):  the window opens by itself; the winner is announced automatically
--                 once everyone has rolled or passed.
--   Raid:         only the raid leader, an assistant or the master looter get the
--                 window automatically and can announce. The winner is announced when
--                 the roll window ends (default 20s after the first roll of a round),
--                 or sooner if everyone answered. Everybody else can still open the
--                 window with /crt to watch, but can't announce.
--
-- Item rounds: drop an item on the window or /crt start [item]; in a raid a leader, assistant or the
-- master looter linking an item in raid chat starts a round too. First roll counts, only 1-100 counts,
-- ties re-roll among the tied players only. Chat lines wait while the game locks addon chat (mid-fight).
--
-- Commands: /crt (toggle) | /crt start [item] | /crt clear | /crt announce | /crt history | /crt status
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "rolls", name = "Cys's Roll Tracker",
    desc = "Tracks /roll and pass results for loot and announces the winner. In raids only the leader, assistants and master looter announce.",
    open = function() if CysRollTracker then CysRollTracker:Toggle() end end,
    body = function(...)
local ADDON_NAME = ...


CysRollTracker = CysRollTracker or {}
local RT = CysRollTracker
RT.version = "1.3.0"

local format, sort, ceil = string.format, table.sort, math.ceil
local max, min = math.max, math.min

local DEFAULTS = { raidAutoAnnounce = true, raidWindow = 20, leaderLinks = true, startChannel = "RAID" }
local DB = {} -- replaced by the saved table on ADDON_LOADED

--------------------------------------------------------------------------------
-- Style
--------------------------------------------------------------------------------
local C = {
    bg     = CysUI.W.T.bg, -- shared panel colors: follow the Window style setting
    header = CysUI.W.T.header,
    gold   = CysUI.W.T.border, -- follows the Border color setting
    accent = { 1, 0.82, 0 },
    line   = CysUI.W.T.line,
    button = CysUI.W.T.button,
    text   = { 0.88, 0.88, 0.88 },
    dim    = { 0.47, 0.47, 0.47 },
    dark   = { 0.067, 0.067, 0.067 },
}
local GOLD = "|cFFFFD100"

local function Texture(parent, layer, color, alpha)
    local t = parent:CreateTexture(nil, layer)
    t:SetColorTexture(color[1], color[2], color[3], alpha or 1)
    if color == C.gold and not alpha then CysUI.W.TrackEdge(t) end
    return t
end

local function Border(parent, color)
    local e = {}
    for i = 1, 4 do e[i] = Texture(parent, "BORDER", color) end
    e[1]:SetPoint("TOPLEFT");     e[1]:SetPoint("TOPRIGHT");     e[1]:SetHeight(1)
    e[2]:SetPoint("BOTTOMLEFT");  e[2]:SetPoint("BOTTOMRIGHT");  e[2]:SetHeight(1)
    e[3]:SetPoint("TOPLEFT");     e[3]:SetPoint("BOTTOMLEFT");   e[3]:SetWidth(1)
    e[4]:SetPoint("TOPRIGHT");    e[4]:SetPoint("BOTTOMRIGHT");  e[4]:SetWidth(1)
    return e
end

local function SetBorder(edges, color)
    for i = 1, 4 do edges[i]:SetColorTexture(color[1], color[2], color[3], 1) end
end

local function Text(parent, size, color, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(CysUICompat.Font(), CysUICompat.FontSize(size), "")
    fs:SetTextColor(color[1], color[2], color[3])
    fs:SetJustifyH(justify or "LEFT")
    return fs
end

local function Say(msg) print("|cFFFFD100[Cys's Roll Tracker]|r " .. msg) end

local function FlatButton(parent, width, label)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, 22)
    b.bg = Texture(b, "BACKGROUND", C.button)
    b.bg:SetAllPoints()
    b.edges = Border(b, C.line)
    b.label = Text(b, 11, C.accent, "CENTER")
    b.label:SetPoint("CENTER", 0, 0)
    b.label:SetText(label)
    b:SetScript("OnEnter", function(s) SetBorder(s.edges, C.accent) end)
    b:SetScript("OnLeave", function(s) SetBorder(s.edges, C.line) end)
    b:SetScript("OnMouseDown", function(s) s.label:SetPoint("CENTER", 0, -1) end)
    b:SetScript("OnMouseUp", function(s) s.label:SetPoint("CENTER", 0, 0) end)
    return b
end

--------------------------------------------------------------------------------
-- Who may announce
--------------------------------------------------------------------------------
-- Older and newer clients expose these under different names, so each has a fallback.
local function IsLeader()
    if UnitIsGroupLeader then return UnitIsGroupLeader("player") and true or false end
    return (IsRaidLeader and IsRaidLeader()) and true or false
end

local function IsAssistant()
    if UnitIsGroupAssistant then return UnitIsGroupAssistant("player") and true or false end
    return (IsRaidOfficer and IsRaidOfficer()) and true or false
end

local function IsMasterLooter()
    if not GetLootMethod then return false end
    local method, partyID, raidID = GetLootMethod()
    if method ~= "master" then return false end
    if raidID and raidID > 0 then return UnitIsUnit("raid" .. raidID, "player") and true or false end
    return partyID == 0 -- 0 = you, in a party
end

-- Solo and parties: always. Raids: leader, assistant or master looter only.
local function CanAnnounce()
    if not (IsInGroup and IsInGroup()) then return true end
    if not IsInRaid() then return true end
    return IsLeader() or IsAssistant() or IsMasterLooter()
end

-- Online members only, so someone who disconnected doesn't hold up "everyone answered".
local function Connected(unit)
    local c = UnitIsConnected(unit)
    if CysUICompat and CysUICompat.Plain then c = CysUICompat.Plain(c) end
    return c ~= false -- a locked value counts as online
end

local function GroupSize()
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if n <= 1 then return 1 end
    local online = 0
    if IsInRaid() then
        for i = 1, n do if Connected("raid" .. i) then online = online + 1 end end
    else
        online = 1 -- you
        for i = 1, n - 1 do if Connected("party" .. i) then online = online + 1 end end
    end
    return max(online, 1)
end

-- Forever names are "First Last" (or "First-Last" in some events): match on the first name only
local function ShortName(name) return type(name) == "string" and (name:match("^([^%- ]+)") or name) or nil end

-- Raid rank of a sender (2 leader, 1 assistant, 0 member) and whether they are the master looter
local function RaidRank(short)
    if not (IsInRaid() and GetRaidRosterInfo) then return 0, false end
    local mlRaid
    if GetLootMethod then
        local method, _, raidID = GetLootMethod()
        if method == "master" then mlRaid = raidID end
    end
    for i = 1, GetNumGroupMembers() do
        local name, rank = GetRaidRosterInfo(i)
        if name and ShortName(name) == short then return rank or 0, mlRaid == i end
    end
    return 0, false
end

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------
local rolls, passes = {}, {} -- [shortName] = roll / true
local rerolls, ignored = {}, {} -- [shortName] = later roll (not counted) / "54 (1-50)" (wrong range)
local tieOnly                   -- set of names during a tie re-roll; nil otherwise
local roundItem                 -- item link the current round is for, if any
local announced = false
local windowToken, windowEnd = 0, nil
local manualOpen = false
local frame, body, status, hint, btnAnnounce, btnRules, itemRow


local function Count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

-- First item link in a chat line (works with the old |cffxxxxxx and the newer quality color codes)
local function FindItemLink(msg)
    if type(msg) ~= "string" then return nil end
    return msg:match("(|c[^|]*|Hitem:.-|h.-|h|r)") or msg:match("(|Hitem:.-|h.-|h)")
end

local function ItemIcon(link)
    local id = link and tonumber(link:match("item:(%d+)"))
    if not id then return nil end
    if C_Item and C_Item.GetItemIconByID then return C_Item.GetItemIconByID(id) end
    return GetItemIcon and GetItemIcon(id)
end

--------------------------------------------------------------------------------
-- Safe group chat: while the game locks addon chat (mid-fight in instances) a send would throw a protected
-- error pcall can't catch, so lines wait and go out once chat is free again.
--------------------------------------------------------------------------------
local pendingChat, chatTicker = {}, nil

local function ChatLocked()
    local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
    if not f then return false end
    local ok, locked = pcall(function() return f() == true end)
    return ok and locked
end

local function GroupChannel()
    if not (IsInGroup and IsInGroup()) then return nil end
    return IsInRaid() and "RAID" or "PARTY"
end

local function RawSend(msg, channel)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    return pcall(send, msg, channel)
end

local function FlushChat()
    if ChatLocked() then return end
    while #pendingChat > 0 do
        local p = table.remove(pendingChat, 1)
        local ch = GroupChannel()
        if ch then
            if p.channel == "RAID_WARNING" and IsInRaid() then ch = "RAID_WARNING" end
            RawSend(p.msg, ch)
        end
    end
    if chatTicker then chatTicker:Cancel(); chatTicker = nil end
end

-- Sends to the group, or prints to you when solo. wantWarning = use raid warning when allowed.
local function SendGroup(msg, wantWarning)
    local ch = GroupChannel()
    if not ch then Say(msg) return end
    if wantWarning and ch == "RAID" and (IsLeader() or IsAssistant()) then ch = "RAID_WARNING" end
    if ChatLocked() then
        pendingChat[#pendingChat + 1] = { msg = msg, channel = ch }
        Say("Chat is locked mid-fight; this goes out when it ends: " .. msg)
        if not chatTicker and C_Timer.NewTicker then chatTicker = C_Timer.NewTicker(2, FlushChat) end
        return
    end
    RawSend(msg, ch)
end

-- Parse "Name rolls 45 (1-100)" in whatever language the client uses
local ROLL_PATTERN
do
    local fmt = RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)"
    fmt = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1") -- escape pattern characters
    fmt = fmt:gsub("%%s", "(.+)")
    fmt = fmt:gsub("%%d", "(%%d+)")
    ROLL_PATTERN = "^" .. fmt .. "$"
end

--------------------------------------------------------------------------------
-- Display
--------------------------------------------------------------------------------
local function UpdateHint()
    if windowEnd then
        local left = max(0, ceil(windowEnd - GetTime()))
        hint:SetText(GOLD .. format("Announcing in %ds", left) .. "|r")
    elseif IsInRaid() and not CanAnnounce() then
        hint:SetText("|cFF777777Raid: the leader, assistants and master looter announce.|r")
    elseif DB.history and DB.history[1] and not next(rolls) then
        local h = DB.history[1]
        hint:SetText(format("|cFF777777Last:|r %s |cFF777777(%d)|r%s", h.name, h.roll, h.item and (" " .. h.item) or ""))
    else
        hint:SetText("")
    end
end

local Announce -- forward declaration

local function Refresh()
    if not frame then return end

    local list = {}
    for name, roll in pairs(rolls) do list[#list + 1] = { name = name, roll = roll } end
    sort(list, function(a, b)
        if a.roll ~= b.roll then return a.roll > b.roll end
        return a.name < b.name
    end)

    local lines = {}
    if tieOnly then
        local t = {}
        for n in pairs(tieOnly) do t[#t + 1] = n end
        sort(t)
        lines[#lines + 1] = GOLD .. "TIE RE-ROLL:|r " .. table.concat(t, ", ")
        lines[#lines + 1] = ""
    end
    lines[#lines + 1] = GOLD .. "ROLLS|r"
    if #list == 0 then lines[#lines + 1] = "|cFF666666(no rolls yet)|r" end
    local top = list[1] and list[1].roll
    for _, e in ipairs(list) do
        local color = (e.roll == top) and "|cFFFFD100" or "|cFFE0E0E0"
        local extra = rerolls[e.name] and format("  |cFF666666(re-roll %d not counted)|r", rerolls[e.name]) or ""
        lines[#lines + 1] = format("|cFF4FD66B%3d|r  %s%s|r%s", e.roll, color, e.name, extra)
    end
    if next(ignored) then
        local ig = {}
        for name, txt in pairs(ignored) do ig[#ig + 1] = name .. " " .. txt end
        sort(ig)
        lines[#lines + 1] = "|cFF666666Not 1-100, not counted: " .. table.concat(ig, ", ") .. "|r"
    end

    lines[#lines + 1] = ""
    lines[#lines + 1] = GOLD .. "PASSED|r"
    local passed = {}
    for name in pairs(passes) do passed[#passed + 1] = name end
    sort(passed)
    if #passed == 0 then lines[#lines + 1] = "|cFF666666(no passes)|r" end
    for _, name in ipairs(passed) do lines[#lines + 1] = "|cFF888888" .. name .. "|r" end

    body:SetText(table.concat(lines, "\n"))
    frame.content:SetHeight(max(body:GetStringHeight(), 1))

    local responded = #list + #passed
    local need = tieOnly and Count(tieOnly) or GroupSize()
    status:SetText(format("|cFFB8860BResponded:|r |cFF4FD66B%d|r / %d", responded, need))
    local ok = CanAnnounce()
    btnAnnounce:SetAlpha(ok and 1 or 0.4)
    btnRules:SetAlpha(ok and 1 or 0.4)
    UpdateHint()

    -- everyone answered: no need to wait for the timer
    if not announced and need >= 2 and responded >= need and ok
        and (not IsInRaid() or DB.raidAutoAnnounce) then
        announced = true
        Announce(true)
    end
end

local refreshQueued = false
local function RequestRefresh()
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.1, function()
        refreshQueued = false
        Refresh()
    end)
end

--------------------------------------------------------------------------------
-- Roll window (raids): announce N seconds after the first roll of a round
--------------------------------------------------------------------------------
local function CancelWindow()
    windowToken = windowToken + 1
    windowEnd = nil
    if frame then frame:SetScript("OnUpdate", nil) end
end

local function StartWindow()
    if windowEnd then return end
    windowToken = windowToken + 1
    local token, seconds = windowToken, max(5, DB.raidWindow or 20)
    windowEnd = GetTime() + seconds
    local acc = 0
    frame:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc >= 0.25 then acc = 0; UpdateHint() end
    end)
    C_Timer.After(seconds, function()
        if token == windowToken and not announced then
            CancelWindow()
            Announce(true)
        end
    end)
end

local function ShowItem()
    if not itemRow then return end
    if roundItem then
        itemRow.icon:SetTexture(ItemIcon(roundItem) or "Interface\\Icons\\INV_Misc_QuestionMark")
        itemRow.text:SetText(roundItem)
        itemRow:Show()
        frame.scroll:SetPoint("TOPLEFT", 12, -64)
    else
        itemRow:Hide()
        frame.scroll:SetPoint("TOPLEFT", 12, -36)
    end
end

-- keepItem: a tie re-roll is still for the same item
local function ResetData(keepItem)
    rolls, passes, rerolls, ignored = {}, {}, {}, {}
    tieOnly = nil
    if not keepItem then roundItem = nil end
    announced = false
    CancelWindow()
    ShowItem()
    RequestRefresh()
end

local function AddHistory(name, roll)
    DB.history = DB.history or {}
    table.insert(DB.history, 1, { name = name, roll = roll, item = roundItem, t = time() })
    while #DB.history > 25 do table.remove(DB.history) end
end

-- New round for an item. announce = you started it by hand, so call it in group chat.
local function StartRound(link, announce)
    ResetData()
    roundItem = link
    ShowItem()
    if frame and not frame:IsShown() then frame:Show() end
    if announce and link and (IsInGroup and IsInGroup()) and CanAnnounce() then
        local secs = IsInRaid() and DB.raidAutoAnnounce and format(" (%ds)", max(5, DB.raidWindow or 20)) or ""
        SendGroup(format("[Cys's Roll Tracker] Roll for %s - /roll or type pass%s", link, secs),
            DB.startChannel == "RAID_WARNING")
    end
    RequestRefresh()
end

--------------------------------------------------------------------------------
-- Announcing
--------------------------------------------------------------------------------
Announce = function(isAuto)
    local inRaid = IsInRaid()
    if inRaid and not CanAnnounce() then
        if not isAuto then Say("In a raid only the leader, an assistant or the master looter can announce.") end
        announced = false
        return
    end

    local highest, winners = -1, {}
    for name, roll in pairs(rolls) do
        if roll > highest then
            highest, winners = roll, { name }
        elseif roll == highest then
            winners[#winners + 1] = name
        end
    end
    sort(winners)

    local prefix = isAuto and "[Cys's Roll Tracker - Auto]" or "[Cys's Roll Tracker]"
    local what = roundItem and (" for " .. roundItem) or ""

    if #winners > 1 then
        SendGroup(format("%s TIE at %d%s between %s! Only you re-roll!", prefix, highest, what, table.concat(winners, ", ")))
        ResetData(true)
        tieOnly = {}
        for _, n in ipairs(winners) do tieOnly[n] = true end
        RequestRefresh()
    elseif #winners == 1 then
        SendGroup(format("%s Winner%s: %s with a roll of %d!", prefix, roundItem and (" of " .. roundItem) or "", winners[1], highest))
        AddHistory(winners[1], highest)
        ResetData()
    else
        if not isAuto then SendGroup(prefix .. " No rolls recorded.") end
        announced = false
        CancelWindow()
    end
end

local function AnnounceRules()
    if not (IsInGroup and IsInGroup()) then
        Say("You must be in a group to announce the rules.")
        return
    end
    if IsInRaid() and not CanAnnounce() then
        Say("In a raid only the leader, an assistant or the master looter can announce.")
        return
    end
    SendGroup("[Cys's Roll Tracker] Enabled! Type /roll for loot, or pass in chat. First roll counts, 1-100 only.")
end

--------------------------------------------------------------------------------
-- Window visibility
--------------------------------------------------------------------------------
-- The window opens only when someone in the group does a /roll (raids: only for people who can announce,
-- so 40 players don't all get a popup); anyone can open it by hand with /crt. Group changes never open it.
local function CheckGroupStatus()
    if not frame then return end
    local size = GetNumGroupMembers and GetNumGroupMembers() or 0
    if size >= 2 then
        if IsInRaid() and not CanAnnounce() and not manualOpen then frame:Hide() end
    else
        manualOpen = false
        frame:Hide()
    end
    RequestRefresh()
end

local function OnActivity(isRoll)
    local inGroup = (GetNumGroupMembers and GetNumGroupMembers() or 0) >= 2
    if isRoll and inGroup and IsInRaid() and DB.raidAutoAnnounce and CanAnnounce() then StartWindow() end
    if isRoll and inGroup and frame and not frame:IsShown() and (not IsInRaid() or CanAnnounce() or manualOpen) then frame:Show() end
    RequestRefresh()
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
local function OnSystemMessage(msg)
    if type(msg) ~= "string" then return end
    local name, roll, lo, hi = msg:match(ROLL_PATTERN)
    if not name then return end
    name, roll, lo, hi = ShortName(name), tonumber(roll), tonumber(lo), tonumber(hi)
    if tieOnly and not tieOnly[name] then return end -- tie re-roll: only the tied players count
    if lo ~= 1 or hi ~= 100 then
        if not rolls[name] then ignored[name] = format("%d (%d-%d)", roll, lo or 0, hi or 0) end
        RequestRefresh()
        return
    end
    if rolls[name] then -- first roll counts
        rerolls[name] = roll
        RequestRefresh()
        return
    end
    rolls[name] = roll
    ignored[name] = nil
    passes[name] = nil -- rolling overrides an earlier pass
    OnActivity(true)
end

local function OnGroupChat(event, msg, sender)
    local name = ShortName(sender)
    if not name or type(msg) ~= "string" then return end
    -- raid: a leader, assistant or the master looter linking an item starts a round (when none is running)
    if DB.leaderLinks and IsInRaid() and event:find("RAID") then
        local link = FindItemLink(msg)
        if link and link ~= roundItem and not next(rolls) and not tieOnly then
            local rank, isML = RaidRank(name)
            if rank >= 1 or isML or event == "CHAT_MSG_RAID_WARNING" then
                StartRound(link, false)
                return
            end
        end
    end
    if tieOnly and not tieOnly[name] then return end
    local clean = strtrim(msg):lower()
    if (clean == "pass" or clean == "p" or clean == "pass chest") and name and not rolls[name] then
        passes[name] = true
        OnActivity()
    end
end

local CHAT_EVENTS = { "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
                      "CHAT_MSG_RAID_WARNING", "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER" }
local ROSTER_EVENTS = { "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED", "PARTY_LOOT_METHOD_CHANGED",
                        "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED" }

local function SafeRegister(f, event) pcall(f.RegisterEvent, f, event) end -- skip events this client doesn't have

--------------------------------------------------------------------------------
-- Guide window
--------------------------------------------------------------------------------
local guide
local function ToggleGuide()
    if not guide then
        local g = CreateFrame("Frame", "CysRollTrackerGuideFrame", UIParent)
        g:SetSize(380, 300)
        g:SetPoint("CENTER")
        g:SetFrameStrata("DIALOG")
        g:SetClampedToScreen(true)
        g:SetMovable(true)
        g:EnableMouse(true)
        g:RegisterForDrag("LeftButton")
        g:SetScript("OnDragStart", g.StartMoving)
        g:SetScript("OnDragStop", g.StopMovingOrSizing)
        g:Hide()
        Texture(g, "BACKGROUND", C.bg):SetAllPoints()
        Border(g, C.gold)

        local title = Text(g, 14, C.accent, "CENTER")
        title:SetPoint("TOP", 0, -14)
        title:SetText("Cys's Roll Tracker Guide")

        local close = CreateFrame("Button", nil, g)
        close:SetSize(24, 24)
        close:SetPoint("TOPRIGHT", -6, -6)
        close.text = CysUI.W.CloseGlyph(close, { 1, 1, 1 })
        close:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
        close:SetScript("OnLeave", function(s) s.text:SetTextColor(1, 1, 1) end)
        close:SetScript("OnClick", function() g:Hide() end)

        local text = Text(g, 11, C.text)
        text:SetPoint("TOPLEFT", 20, -46)
        text:SetWidth(340)
        text:SetJustifyV("TOP")
        text:SetSpacing(3)
        text:SetText(table.concat({
            GOLD .. "Overview|r",
            "Tracks /roll results and 'pass' in group chat, highest roll first. Only 1-100 rolls count, and only your first roll: re-rolls are shown but not counted. A tie re-rolls among the tied players only.",
            "",
            GOLD .. "Item rounds|r",
            "Drop an item on the window (or /crt start and shift-click the item) to call a roll for it. In a raid, a leader, assistant or master looter linking an item in raid chat starts a round on its own.",
            "",
            GOLD .. "Parties|r",
            "The window opens by itself and the winner is announced once everyone has rolled or passed.",
            "",
            GOLD .. "Raids|r",
            "Only the raid leader, assistants and master looter get the window automatically and can announce. The winner is announced when the roll window ends (set in /cui under Roll Tracker) or when everyone answered.",
            "",
            GOLD .. "Commands|r",
            "/crt - show or hide the window",
            "/crt start [item] - call a roll for an item",
            "/crt clear - clear the list",
            "/crt announce - announce the winner now",
            "/crt history - the last 10 winners",
            "/crt status - show why announcing is or isn't allowed",
        }, "\n"))
        g:SetHeight(46 + text:GetStringHeight() + 26)

        tinsert(UISpecialFrames, "CysRollTrackerGuideFrame")
        guide = g
    end
    if guide:IsShown() then guide:Hide() else guide:Show() end
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------
local function CreateFrames()
    local f = CreateFrame("Frame", "CysRollTrackerFrame", UIParent)
    frame = f
    f:SetSize(260, 320)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:Hide()
    if DB.pos then
        f:SetPoint(DB.pos[1], UIParent, DB.pos[2], DB.pos[3], DB.pos[4])
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
    -- With Cys's UI, position and scale come from layout mode (/cui layout)
    if CysUI and CysUI.RegisterMovable then
        CysUI:RegisterMovable(f, "rolls", "Roll Tracker", { point = "CENTER", x = 0, y = 0, freeMove = true })
    end
    Texture(f, "BACKGROUND", C.bg, 0.96):SetAllPoints()
    Border(f, C.gold)

    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(26)
    Texture(header, "BACKGROUND", C.header):SetAllPoints()
    local hline = Texture(header, "BORDER", C.gold)
    hline:SetPoint("BOTTOMLEFT"); hline:SetPoint("BOTTOMRIGHT"); hline:SetHeight(1)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    local function LayoutControlled() return CysUI and CysUI.movers and CysUI.movers.rolls end
    header:SetScript("OnDragStart", function()
        if LayoutControlled() then
            if CysUI.StartWindowDrag then CysUI:StartWindowDrag("rolls") end
        else f:StartMoving() end
    end)
    header:SetScript("OnDragStop", function()
        if LayoutControlled() then
            if CysUI.StopWindowDrag then CysUI:StopWindowDrag("rolls") end
            return
        end
        f:StopMovingOrSizing()
        local point, _, relPoint, x, y = f:GetPoint(1)
        if point then DB.pos = { point, relPoint, x, y } end
    end)

    local title = Text(header, 12, C.accent)
    title:SetPoint("LEFT", 10, 0)
    title:SetText("Cys's Roll Tracker")

    local close = CreateFrame("Button", nil, header)
    close:SetSize(22, 22)
    close:SetPoint("RIGHT", -4, 0)
    close.text = CysUI.W.CloseGlyph(close, { 1, 1, 1 })
    close:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    close:SetScript("OnLeave", function(s) s.text:SetTextColor(1, 1, 1) end)
    close:SetScript("OnClick", function() manualOpen = false; f:Hide() end)

    local gear = CreateFrame("Button", nil, header)
    gear:SetSize(16, 16)
    gear:SetPoint("RIGHT", close, "LEFT", -4, 0)
    local gearTex = gear:CreateTexture(nil, "ARTWORK")
    gearTex:SetAllPoints()
    gearTex:SetTexture("Interface\\Icons\\Trade_Engineering")
    gearTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    gearTex:SetVertexColor(0.8, 0.8, 0.8)
    gear:SetScript("OnEnter", function(s)
        gearTex:SetVertexColor(1, 1, 1)
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetText("Guide & Commands")
        GameTooltip:Show()
    end)
    gear:SetScript("OnLeave", function()
        gearTex:SetVertexColor(0.8, 0.8, 0.8)
        GameTooltip:Hide()
    end)
    gear:SetScript("OnClick", ToggleGuide)

    -- list (mouse-wheel scrolling with a thin thumb)
    -- item the round is for (hidden when none)
    itemRow = CreateFrame("Button", nil, f)
    itemRow:SetPoint("TOPLEFT", 10, -32)
    itemRow:SetPoint("TOPRIGHT", -10, -32)
    itemRow:SetHeight(26)
    Texture(itemRow, "BACKGROUND", C.dark, 0.8):SetAllPoints()
    itemRow.edges = Border(itemRow, C.line)
    itemRow.icon = itemRow:CreateTexture(nil, "ARTWORK")
    itemRow.icon:SetSize(20, 20)
    itemRow.icon:SetPoint("LEFT", 3, 0)
    itemRow.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    itemRow.text = Text(itemRow, 11, C.text)
    itemRow.text:SetPoint("LEFT", itemRow.icon, "RIGHT", 6, 0)
    itemRow.text:SetPoint("RIGHT", -4, 0)
    itemRow.text:SetWordWrap(false)
    itemRow:SetScript("OnEnter", function(s)
        if not roundItem then return end
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(roundItem)
        GameTooltip:Show()
    end)
    itemRow:SetScript("OnLeave", function() GameTooltip:Hide() end)
    itemRow:Hide()

    local scroll = CreateFrame("ScrollFrame", nil, f)
    f.scroll = scroll
    scroll:SetPoint("TOPLEFT", 12, -36)
    scroll:SetPoint("BOTTOMRIGHT", -22, 74)
    scroll:EnableMouseWheel(true)
    f.content = CreateFrame("Frame", nil, scroll)
    f.content:SetSize(226, 1)
    scroll:SetScrollChild(f.content)

    local thumb = Texture(f, "ARTWORK", C.gold, 0.5)
    thumb:Hide()
    local function UpdateThumb()
        local range = scroll:GetVerticalScrollRange()
        if not range or range <= 0 then thumb:Hide() return end
        local viewH = scroll:GetHeight()
        local thumbH = max(24, viewH * viewH / (viewH + range))
        local y = (scroll:GetVerticalScroll() / range) * (viewH - thumbH)
        thumb:ClearAllPoints()
        thumb:SetSize(3, thumbH)
        thumb:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 6, -y)
        thumb:Show()
    end
    scroll:SetScript("OnMouseWheel", function(s, delta)
        s:SetVerticalScroll(max(0, min(s:GetVerticalScroll() - delta * 28, s:GetVerticalScrollRange())))
    end)
    scroll:SetScript("OnVerticalScroll", UpdateThumb)
    scroll:SetScript("OnScrollRangeChanged", UpdateThumb)

    body = Text(f.content, 11, C.text)
    body:SetPoint("TOPLEFT", 0, 0)
    body:SetWidth(226)
    body:SetJustifyV("TOP")
    body:SetSpacing(2)

    status = Text(f, 11, C.text)
    status:SetPoint("BOTTOMLEFT", 12, 54)
    hint = Text(f, 10, C.dim)
    hint:SetPoint("BOTTOMLEFT", 12, 40)
    hint:SetWidth(236)

    local btnClear = FlatButton(f, 50, "Clear")
    btnClear:SetPoint("BOTTOMLEFT", 12, 12)
    btnClear:SetScript("OnClick", function() ResetData() end)
    btnRules = FlatButton(f, 50, "Rules")
    btnRules:SetPoint("LEFT", btnClear, "RIGHT", 5, 0)
    btnRules:SetScript("OnClick", AnnounceRules)
    btnAnnounce = FlatButton(f, 112, "Announce Winner")
    btnAnnounce:SetPoint("BOTTOMRIGHT", -12, 12)
    btnAnnounce:SetScript("OnClick", function() Announce(false) end)

    -- drop an item from your bags on the window to call a roll for it
    local function TakeCursorItem()
        local kind, _, link = GetCursorInfo()
        if kind ~= "item" or not link then return end
        ClearCursor()
        StartRound(link, true)
    end
    f:SetScript("OnReceiveDrag", TakeCursorItem)
    f:SetScript("OnMouseUp", TakeCursorItem)

    for _, e in ipairs(CHAT_EVENTS) do SafeRegister(f, e) end
    SafeRegister(f, "CHAT_MSG_SYSTEM")
    for _, e in ipairs(ROSTER_EVENTS) do SafeRegister(f, e) end
    f:SetScript("OnEvent", function(_, event, msg, sender)
        -- WoW Forever hides chat text and names from addons while in combat ("secret" values); those
        -- messages are skipped. Rolls and passes made out of combat are read as normal.
        local Plain = CysUICompat and CysUICompat.Plain
        if Plain then msg, sender = Plain(msg), Plain(sender) end
        if event == "CHAT_MSG_SYSTEM" then
            OnSystemMessage(msg)
        elseif event:find("^CHAT_MSG_") then
            OnGroupChat(event, msg, sender)
        elseif event == "PLAYER_REGEN_ENABLED" then
            if #pendingChat > 0 then C_Timer.After(0.5, FlushChat) end
        else
            CheckGroupStatus()
        end
    end)
end

function RT:Toggle()
    if not frame then return end
    if frame:IsShown() then
        manualOpen = false
        frame:Hide()
    else
        manualOpen = true
        frame:Show()
        Refresh()
    end
end

--------------------------------------------------------------------------------
-- Settings page in /cui
--------------------------------------------------------------------------------
if CysUI and CysUI.RegisterPage and CysUI.W then
    CysUI:RegisterPage("Roll Tracker", function(page)
        local W = CysUI.W
        local header = W.Header(page, "Roll Tracker", 480)
        header:SetPoint("TOPLEFT", 0, -4)
        local cb = W.Checkbox(page, "Announce the winner automatically in raids",
            function() return DB.raidAutoAnnounce end, function(on) DB.raidAutoAnnounce = on end)
        cb:SetPoint("TOPLEFT", 4, -34)
        local step = W.Stepper(page, "Raid roll window", function() return DB.raidWindow end,
            function(v) DB.raidWindow = v end, 5, 60, 5, "s")
        step:SetPoint("TOPLEFT", 4, -68)
        local cb2 = W.Checkbox(page, "Start a round when a raid leader links an item",
            function() return DB.leaderLinks end, function(on) DB.leaderLinks = on end)
        cb2:SetPoint("TOPLEFT", 4, -104)
        local lbl = W.Text(page, 12, W.T.accent)
        lbl:SetPoint("TOPLEFT", 24, -144)
        lbl:SetText("Call item rolls in")
        W.Dropdown(page, 230, { { "RAID", "raid chat" }, { "RAID_WARNING", "raid warning (lead / assist)" } },
            function() return DB.startChannel end, function(v) DB.startChannel = v end):SetPoint("TOPLEFT", 160, -140)
        W.Notes(page, 4, -180, 480, "", {
            "In a raid the winner is announced this many seconds after the first roll of a round (or sooner if everyone answered).",
            "Only the raid leader, assistants and master looter announce.",
            "Drop an item on the window or type /crt start and shift-click the item to call a roll for it.",
            "Only the first 1-100 roll counts. Ties re-roll among the tied players only.",
            "If the game locks chat mid-fight, announcements wait until the fight ends.",
        })
    end)
end

--------------------------------------------------------------------------------
-- Startup, slash command, changelog
--------------------------------------------------------------------------------
local starter = CreateFrame("Frame")
starter:SetScript("OnEvent", function(self, _, name)
    if name ~= ADDON_NAME then return end
    self:UnregisterEvent("ADDON_LOADED")
    CysRollTrackerDB = CysRollTrackerDB or {}
    for k, v in pairs(DEFAULTS) do
        if CysRollTrackerDB[k] == nil then CysRollTrackerDB[k] = v end
    end
    DB = CysRollTrackerDB
    CreateFrames()
end)

-- Cys's UI runs this file after its settings load, so start up right away
starter:GetScript("OnEvent")(starter, "ADDON_LOADED", ADDON_NAME)

SLASH_CYSROLLTRACKER1 = "/crt"
SLASH_CYSROLLTRACKER2 = "/cysrolltracker"
SlashCmdList["CYSROLLTRACKER"] = function(msg)
    msg = strtrim(msg or "")
    local link = FindItemLink(msg)
    local cmd = msg:lower():match("^(%S*)")
    if cmd == "start" then
        if link then StartRound(link, true) else Say("Type /crt start, then shift-click the item.") end
        return
    elseif cmd == "history" then
        local h = DB.history or {}
        if #h == 0 then Say("No winners yet.") return end
        for i = 1, min(10, #h) do
            Say(format("%s %s (%d)%s", date("%m/%d %H:%M", h[i].t or 0), h[i].name, h[i].roll, h[i].item and (" - " .. h[i].item) or ""))
        end
        return
    end
    msg = msg:lower()
    if msg == "clear" or msg == "reset" then
        ResetData()
        Say("Cleared.")
    elseif msg == "announce" then
        Announce(false)
    elseif msg == "status" then
        Say(format("in group: %s | raid: %s | members: %d", tostring(IsInGroup and IsInGroup() or false),
            tostring(IsInRaid()), GroupSize()))
        Say(format("leader: %s | assistant: %s | master looter: %s", tostring(IsLeader()),
            tostring(IsAssistant()), tostring(IsMasterLooter())))
        Say(format("may announce: %s | channel: %s", tostring(CanAnnounce()),
            (IsInGroup and IsInGroup()) and (IsInRaid() and "RAID" or "PARTY") or "none"))
    else
        RT:Toggle()
    end
end
end,
})
