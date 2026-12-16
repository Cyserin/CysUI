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
-- Item rounds: drop an item on the window, alt-click it, or /crt start [item]; in a raid a leader, assistant
-- or the master looter linking an item in raid chat starts a round too. MS (/roll) beats OS (/roll 99).
-- First roll counts, ties re-roll among the tied players only. Chat lines wait while the game locks addon
-- chat (mid-fight).
--
-- Master looter: a loot list sits next to the window with Roll / Give buttons. Winners you hold get put
-- in the trade window when you trade them.
--
-- Soft Res: paste a softres.it CSV (/crt sr); reserved items roll only among their reservers, one reserver gets it.
-- Disenchanter (/crt de <name>): items nobody rolls on go to them; right-click Roll in the loot list sends one there.
-- Several group members running Cys's UI: only one copy auto-announces (addon messages, prefix CysRT).
--
-- Commands: /crt (toggle) | /crt start [item] | /crt clear | /crt announce | /crt history | /crt export | /crt status
--           /crt sr [clear] | /crt de [name | clear]
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "rolls", name = "Cys's Roll Tracker",
    desc = "Tracks /roll and pass results for loot and announces the winner. In raids only the leader, assistants and master looter announce.",
    open = function() if CysRollTracker then CysRollTracker:Toggle() end end,
    body = function(...)
local ADDON_NAME = ...


CysRollTracker = CysRollTracker or {}
local RT = CysRollTracker
RT.version = "1.5.0"

local format, sort, ceil = string.format, table.sort, math.ceil
local max, min = math.max, math.min

local DEFAULTS = { raidAutoAnnounce = true, raidWindow = 20, leaderLinks = true, startChannel = "RAID",
                   msOs = true, osMax = 99, countdown = true, altClick = true, lootPanel = true, lootQuality = 2,
                   autoTrade = true, srOn = true }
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

-- Edges are sized to one real screen pixel (PixelUtil), so they don't blur or vanish at odd UI / layout scales.
local edgeList = setmetatable({}, { __mode = "k" }) -- [texture] = true for top/bottom, false for the sides
local function Px(t, horiz)
    if PixelUtil and PixelUtil.SetHeight then
        if horiz then PixelUtil.SetHeight(t, 1, 1) else PixelUtil.SetWidth(t, 1, 1) end
    elseif horiz then t:SetHeight(1) else t:SetWidth(1) end
end
local function RepixelEdges() for t, horiz in pairs(edgeList) do Px(t, horiz) end end

local function Border(parent, color, alpha)
    local e = {}
    for i = 1, 4 do e[i] = Texture(parent, "BORDER", color, alpha) end
    e[1]:SetPoint("TOPLEFT");     e[1]:SetPoint("TOPRIGHT")
    e[2]:SetPoint("BOTTOMLEFT");  e[2]:SetPoint("BOTTOMRIGHT")
    e[3]:SetPoint("TOPLEFT");     e[3]:SetPoint("BOTTOMLEFT")
    e[4]:SetPoint("TOPRIGHT");    e[4]:SetPoint("BOTTOMRIGHT")
    for i = 1, 4 do edgeList[e[i]] = i <= 2; Px(e[i], i <= 2) end
    return e
end

-- Window frame: the colored edge sits on a child frame above everything inside the window (so the header
-- and rows can't cover it), with a thin black outline outside it so the window stands off the game world.
local function Outline(f, color)
    local over = CreateFrame("Frame", nil, f)
    over:SetAllPoints()
    over:SetFrameLevel(f:GetFrameLevel() + 20)
    local e = Border(over, color or C.gold)
    local shade = CreateFrame("Frame", nil, f)
    shade:SetPoint("TOPLEFT", -1, 1)
    shade:SetPoint("BOTTOMRIGHT", 1, -1)
    shade:SetFrameLevel(max(0, f:GetFrameLevel() - 1))
    Border(shade, { 0, 0, 0 }, 0.8)
    f:HookScript("OnShow", RepixelEdges)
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

-- Loot method: newer clients (Forever) have C_PartyInfo.GetLootMethod with an Enum number (2 = master
-- looter), older ones GetLootMethod with "master". Returns isMaster, partyID, raidID.
local function LootMethod()
    local f = (C_PartyInfo and C_PartyInfo.GetLootMethod) or GetLootMethod
    if not f then return false end
    local ok, method, partyID, raidID = pcall(f)
    if not ok then return false end
    return (method == "master" or method == 2), partyID, raidID
end

local function IsMasterLooter()
    local isMaster, partyID, raidID = LootMethod()
    if not isMaster then return false end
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

local function PlainV(v)
    if CysUICompat and CysUICompat.Plain then return CysUICompat.Plain(v) end
    return v
end

local function MyName() return ShortName(PlainV((UnitName("player")))) end

-- Raid rank of a sender (2 leader, 1 assistant, 0 member) and whether they are the master looter
local function RaidRank(short)
    if not (IsInRaid() and GetRaidRosterInfo) then return 0, false end
    local mlRaid
    local isMaster, _, raidID = LootMethod()
    if isMaster then mlRaid = raidID end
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
local rollType = {}             -- [shortName] = "MS" / "OS"
local tieOnly                   -- set of names during a tie re-roll; nil otherwise
local srOnly                    -- soft reserved item: [lower name] = name of each reserver; nil otherwise
local roundItem                 -- item link the current round is for, if any
local roundMine, roundLoot      -- you called this round / it came from the open loot window
local announced = false
local windowToken, windowEnd = 0, nil
local manualOpen = false
local frame, body, status, hint, btnAnnounce, btnRules, itemRow
local RefreshLoot, OnWinner -- loot list (master looter), set further down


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

-- Same item? Links from chat, bags and the trade window can differ in color codes, so compare the item part.
local function ItemKey(link) return type(link) == "string" and link:match("|H(item:[^|]+)|h") or nil end
local function ItemID(link) return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil end
local function SameItem(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    if a == b then return true end
    local ka, kb = ItemKey(a), ItemKey(b)
    if ka and ka == kb then return true end
    return ItemID(a) ~= nil and ItemID(a) == ItemID(b)
end

local function OsMax() return DB.osMax or 99 end

--------------------------------------------------------------------------------
-- Soft Res: a softres.it CSV export pasted in game. DB.softres = { items = { [itemID] = { names } }, n, t }
--------------------------------------------------------------------------------
local function Reservers(link)
    if not (DB.srOn and DB.softres and DB.softres.items) then return nil end
    local id = ItemID(link)
    local list = id and DB.softres.items[id]
    return (list and #list > 0) and list or nil
end

-- one CSV line into fields ("quoted, values" and "" inside quotes handled)
local function SplitCSV(line)
    local out, pos, n = {}, 1, #line
    while pos <= n + 1 do
        if line:sub(pos, pos) == '"' then
            local val, i = {}, pos + 1
            while i <= n do
                local ch = line:sub(i, i)
                if ch == '"' then
                    if line:sub(i + 1, i + 1) == '"' then val[#val + 1] = '"'; i = i + 2
                    else i = i + 1 break end
                else val[#val + 1] = ch; i = i + 1 end
            end
            out[#out + 1] = table.concat(val)
            local comma = line:find(",", i, true)
            pos = comma and comma + 1 or n + 2
        else
            local comma = line:find(",", pos, true)
            out[#out + 1] = line:sub(pos, (comma or n + 1) - 1)
            pos = comma and comma + 1 or n + 2
        end
    end
    return out
end

-- Uses the header's ItemId and Name columns. Without a header: first number = item, first one-word field = player.
local function ParseSoftRes(text)
    local items, rows = {}, 0
    local function add(id, name)
        id, name = tonumber(id), ShortName(name)
        if not id or id <= 0 or not name or name == "" then return end
        items[id] = items[id] or {}
        for _, n in ipairs(items[id]) do if n:lower() == name:lower() then return end end
        items[id][#items[id] + 1] = name
        rows = rows + 1
    end
    local colID, colName
    for line in (text or ""):gmatch("[^\r\n]+") do
        local f = SplitCSV(line)
        for i = 1, #f do f[i] = strtrim(f[i]) end
        local isHeader = false
        if not colID then
            local cI, cN
            for i, v in ipairs(f) do
                local k = v:lower():gsub("[%s_]", "")
                if k == "itemid" then cI = i
                elseif not cN and (k == "name" or k == "player" or k == "character") then cN = i end
            end
            if cI and cN then colID, colName, isHeader = cI, cN, true end
        end
        if not isHeader then
            if colID then
                add(f[colID], f[colName])
            else
                local id, name
                for _, v in ipairs(f) do
                    if not id and v:match("^%d+$") then id = v
                    elseif not name and v:match("^[^%d%s%p][^%s%d]*$") then name = v end
                end
                add(id, name)
            end
        end
    end
    return items, rows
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
local WIN_W = 340
local ROW_W, ROW_H, BAR_W = WIN_W - 34, 24, WIN_W - 24
local LIST_MIN, LIST_MAX = 52, 286 -- list area grows with the rolls, then scrolls
local LIST_TOP, FOOT_H = 164, 64     -- where the list starts / footer height (hint + buttons)
local KIND_RGB = { MS = { 0.31, 0.84, 0.42 }, OS = { 0.56, 0.72, 1 }, SR = { 0.75, 0.55, 1 } }
local lastResp, lastNeed = 0, 1
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

-- class color for a short name in your group (white when unknown or locked mid-fight)
local classByName = {}
local function ScanClasses()
    wipe(classByName)
    local Plain = (CysUICompat and CysUICompat.Plain) or function(v) return v end
    local units = { "player" }
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if IsInRaid() then
        for i = 1, n do units[#units + 1] = "raid" .. i end
    else
        for i = 1, max(n - 1, 0) do units[#units + 1] = "party" .. i end
    end
    for _, u in ipairs(units) do
        local nm = Plain((UnitName(u)))
        local _, cls = UnitClass(u)
        cls = Plain(cls)
        if type(nm) == "string" and type(cls) == "string" then classByName[ShortName(nm)] = cls end
    end
end

local function ClassRGB(name)
    local cls = classByName[name]
    local c = cls and ((C_ClassColor and C_ClassColor.GetClassColor and C_ClassColor.GetClassColor(cls))
        or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]))
    if c then return c.r, c.g, c.b end
    return C.text[1], C.text[2], C.text[3]
end

--------------------------------------------------------------------------------
-- One announcer: when several group members run Cys's UI, only one copy auto-announces.
-- The player who called the round announces it. Otherwise (rolls with no called item, or a round started by
-- someone without Cys's UI) the copy whose player name sorts first among those allowed to announce does.
-- Addon messages: "H:1" / "H:0" = hello (may announce or not), "C:<itemID>" = I called this round.
--------------------------------------------------------------------------------
local PREFIX = "CysRT"
local peers, claim, helloQueued = {}, nil, false -- peers[shortName] = may announce (bool)

local function SendAddon(msg)
    local ch = GroupChannel()
    local f = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
    if ch and f then pcall(f, PREFIX, msg, ch) end
end

local function QueueHello()
    if helloQueued or not (IsInGroup and IsInGroup()) then return end
    helloQueued = true
    C_Timer.After(2, function()
        helloQueued = false
        SendAddon("H:" .. (CanAnnounce() and 1 or 0))
    end)
end

local function OnAddonMessage(prefix, text, from)
    if PlainV(prefix) ~= PREFIX then return end
    text, from = PlainV(text), ShortName(PlainV(from))
    if type(text) ~= "string" or not from or from == MyName() then return end
    local tag, val = text:match("^(%a):(.*)$")
    if tag == "H" then
        local known = peers[from] ~= nil
        peers[from] = val == "1"
        if not known then QueueHello() end -- answer newcomers so both sides know each other
    elseif tag == "C" then
        claim = { name = from, id = tonumber(val) or 0, t = GetTime() }
    end
end

-- Should this copy send the automatic announcement / countdown?
local function IsDesignated()
    if roundMine then return true end
    if not CanAnnounce() then return false end
    local me = MyName()
    if claim and GetTime() - claim.t < 180 and (not roundItem or claim.id == (ItemID(roundItem) or 0)) then return false end
    if not me then return true end
    ScanClasses()
    for name, can in pairs(peers) do
        if can and classByName[name] and name < me then return false end
    end
    return true
end

-- quality color from an item link (old |cffRRGGBB or the newer quality codes)
local function QualityRGB(link)
    if type(link) == "string" then
        local hex = link:match("|c[fF][fF](%x%x%x%x%x%x)")
        if hex then
            return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
        end
        local q = tonumber(link:match("|cnIQ(%d)"))
        local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
        if c then return c.r, c.g, c.b end
    end
    return C.accent[1], C.accent[2], C.accent[3]
end

-- footer: responded bar, or the raid countdown draining in gold
local function UpdateHint()
    if not frame then return end
    local bar = frame.progress
    local w
    if windowEnd then
        local total = max(5, DB.raidWindow or 20)
        local left = max(0, windowEnd - GetTime())
        bar.fill:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.5)
        w = (BAR_W - 2) * min(1, left / total)
        bar.text:SetText(format("|cFFFFD100Announcing in %ds|r", ceil(left)))
    else
        bar.fill:SetColorTexture(0.31, 0.84, 0.42, 0.4)
        w = (BAR_W - 2) * (lastNeed > 0 and min(1, lastResp / lastNeed) or 0)
        bar.text:SetText(format("Responded  |cFFFFFFFF%d|r |cFF777777/|r %d", lastResp, lastNeed))
    end
    bar.fill:SetWidth(max(1, w))
    bar.fill:SetShown(w >= 1)

    if IsInRaid() and not CanAnnounce() then
        hint:SetText("|cFF777777Raid: the leader, assistants and master looter announce.|r")
    elseif DB.history and DB.history[1] and not next(rolls) then
        local h = DB.history[1]
        hint:SetText(format("|cFF777777Last winner:|r %s |cFF777777(%d)|r%s", h.name, h.roll, h.item and ("  " .. h.item) or ""))
    else
        hint:SetText("")
    end
end

local function ShowItem()
    if not itemRow then return end
    if roundItem then
        itemRow.icon:SetTexture(ItemIcon(roundItem) or QUESTION)
        itemRow.icon:Show()
        itemRow.plus:Hide()
        SetBorder(itemRow.iconEdges, { QualityRGB(roundItem) })
        itemRow.text:SetText(roundItem)
        local sr = {}
        if srOnly then for _, n in pairs(srOnly) do sr[#sr + 1] = n end; sort(sr) end
        itemRow.sub:SetText(tieOnly and "|cFFFFD100Tie re-roll|r"
            or (#sr > 0 and ("|cFF8FB8FFSoft res:|r " .. table.concat(sr, ", ")))
            or (DB.msOs and format("MS /roll  -  OS /roll %d  -  or pass", OsMax()) or "Rolling now  -  /roll or type pass"))
    else
        itemRow.icon:Hide()
        itemRow.plus:Show()
        SetBorder(itemRow.iconEdges, C.line)
        itemRow.text:SetText("|cFF9A9A9ANo item|r")
        itemRow.sub:SetText("Drop or alt-click an item to call a roll")
    end
    if RefreshLoot then RefreshLoot() end
end

local function NewRow(i)
    local r = CreateFrame("Frame", nil, frame.content)
    r:SetSize(ROW_W, ROW_H)
    local base = Texture(r, "BACKGROUND", C.dark, 0.55)
    base:SetAllPoints()
    r.bar = r:CreateTexture(nil, "BORDER")
    r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT")
    r.mark = Texture(r, "ARTWORK", C.accent)
    r.mark:SetPoint("TOPLEFT"); r.mark:SetPoint("BOTTOMLEFT"); r.mark:SetWidth(2)
    r.rank = Text(r, 11, C.dim, "CENTER")
    r.rank:SetPoint("LEFT", 4, 0); r.rank:SetWidth(14)
    r.name = Text(r, 12, C.text)
    r.name:SetPoint("LEFT", 22, 0)
    r.note = Text(r, 10, C.dim)
    r.note:SetPoint("LEFT", r.name, "RIGHT", 6, 0)
    r.roll = Text(r, 14, C.text, "RIGHT")
    r.roll:SetPoint("RIGHT", -8, 0)
    -- roll type tag (MS / OS / SR)
    r.pill = r:CreateTexture(nil, "ARTWORK")
    r.pill:SetSize(26, 15)
    r.pill:SetPoint("RIGHT", -48, 0)
    r.kind = Text(r, 10, C.text, "CENTER")
    r.kind:SetPoint("CENTER", r.pill, "CENTER", 0, 0)
    frame.rows[i] = r
    return r
end

local Announce -- forward declaration

local function Refresh()
    if not frame then return end
    ScanClasses()

    local list = {}
    for name, roll in pairs(rolls) do list[#list + 1] = { name = name, roll = roll, kind = rollType[name] or "MS" } end
    sort(list, function(a, b) -- main spec above off spec, then highest roll
        if a.kind ~= b.kind then return a.kind == "MS" end
        if a.roll ~= b.roll then return a.roll > b.roll end
        return a.name < b.name
    end)

    -- section title: count, or who is in a tie re-roll
    if tieOnly then
        local t = {}
        for n in pairs(tieOnly) do t[#t + 1] = n end
        sort(t)
        frame.section:SetText(GOLD .. "TIE RE-ROLL|r  |cFFE0E0E0" .. table.concat(t, ", ") .. "|r")
    elseif srOnly then
        frame.section:SetText(GOLD .. "SOFT RES ROLLS|r")
    else
        frame.section:SetText(GOLD .. "ROLLS|r")
    end
    frame.count:SetText(#list > 0 and tostring(#list) or "")

    local top, topKind = list[1] and list[1].roll, list[1] and list[1].kind
    local y = 0
    for i, e in ipairs(list) do
        local r = frame.rows[i] or NewRow(i)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -y)
        y = y + ROW_H + 2
        local cr, cg, cb = ClassRGB(e.name)
        local win = e.roll == top and e.kind == topKind
        r.bar:SetWidth(max(2, ROW_W * e.roll / 100))
        if win then
            r.bar:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.2)
            r.mark:Show()
            r.roll:SetTextColor(C.accent[1], C.accent[2], C.accent[3])
        else
            r.bar:SetColorTexture(cr, cg, cb, 0.13)
            r.mark:Hide()
            r.roll:SetTextColor(C.text[1], C.text[2], C.text[3])
        end
        r.rank:SetText(i)
        r.name:SetText(e.name)
        r.name:SetTextColor(cr, cg, cb)
        local k = srOnly and "SR" or e.kind
        local kc, showKind = KIND_RGB[k] or KIND_RGB.MS, (DB.msOs or srOnly) and true or false
        r.pill:SetColorTexture(kc[1], kc[2], kc[3], 0.18)
        r.kind:SetText(k)
        r.kind:SetTextColor(kc[1], kc[2], kc[3])
        r.pill:SetShown(showKind)
        r.kind:SetShown(showKind)
        local notes = {}
        if rerolls[e.name] then notes[#notes + 1] = format("re-roll %d", rerolls[e.name]) end
        r.note:SetText(table.concat(notes, "  "))
        r.roll:SetText(e.roll)
        r:Show()
    end
    for i = #list + 1, #frame.rows do frame.rows[i]:Hide() end
    frame.empty:SetShown(#list == 0)
    frame.colType:SetShown((DB.msOs or srOnly) and true or false)
    if #list == 0 then y = 30 end

    -- passes and wrong-range rolls under the list
    local passed = {}
    for name in pairs(passes) do passed[#passed + 1] = name end
    sort(passed)
    local extra = {}
    if #passed > 0 then extra[#extra + 1] = "|cFF9A9A9APassed:|r |cFF777777" .. table.concat(passed, ", ") .. "|r" end
    if next(ignored) then
        local ig = {}
        for name, txt in pairs(ignored) do ig[#ig + 1] = name .. " " .. txt end
        sort(ig)
        extra[#extra + 1] = "|cFF9A9A9ANot counted:|r |cFF777777" .. table.concat(ig, ", ") .. "|r"
    end
    frame.extra:ClearAllPoints()
    frame.extra:SetPoint("TOPLEFT", 2, -(y + 4))
    frame.extra:SetText(table.concat(extra, "\n"))
    local contentH = max(y + 8 + (#extra > 0 and frame.extra:GetStringHeight() or 0), 1)
    frame.content:SetHeight(contentH)
    -- window fits the list: short when empty, taller as rolls come in (scrolls past LIST_MAX)
    frame:SetHeight(LIST_TOP + min(LIST_MAX, max(LIST_MIN, contentH)) + FOOT_H)

    local responded = #list + #passed
    local need = tieOnly and Count(tieOnly) or (srOnly and Count(srOnly)) or GroupSize()
    lastResp, lastNeed = responded, need
    local ok = CanAnnounce()
    btnAnnounce:SetActive(ok)
    btnRules:SetActive(ok)
    ShowItem()
    UpdateHint()

    -- everyone answered: no need to wait for the timer
    if not announced and (need >= 2 or (srOnly and need >= 1)) and responded >= need and ok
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
    -- count the last seconds down in chat (skipped while chat is locked: a late countdown is useless)
    if DB.countdown and IsInRaid() and CanAnnounce() then
        for _, s in ipairs({ 5, 3, 2, 1 }) do
            if seconds > s then
                C_Timer.After(seconds - s, function()
                    if token == windowToken and not announced and not ChatLocked() and IsDesignated() then
                        SendGroup(s == 5 and "Rolls close in 5" or tostring(s), DB.startChannel == "RAID_WARNING")
                    end
                end)
            end
        end
    end
end

-- keepItem: a tie re-roll is still for the same item
local function ResetData(keepItem)
    rolls, passes, rerolls, ignored, rollType = {}, {}, {}, {}, {}
    tieOnly = nil
    if not keepItem then roundItem, roundMine, roundLoot, srOnly = nil, nil, nil, nil end
    announced = false
    CancelWindow()
    ShowItem()
    RequestRefresh()
end

local function AddHistory(name, roll, kind)
    DB.history = DB.history or {}
    table.insert(DB.history, 1, { name = name, roll = roll, item = roundItem, t = time(), kind = kind })
    while #DB.history > 100 do table.remove(DB.history) end
end

-- New round for an item. announce = you started it by hand, so call it in group chat.
local function StartRound(link, announce)
    ResetData()
    roundItem, roundMine = link, announce and true or false
    local res = Reservers(link)
    if res then
        srOnly = {}
        for _, n in ipairs(res) do srOnly[n:lower()] = n end
    end
    ShowItem()
    if frame and not frame:IsShown() then frame:Show() end
    if announce and link and (IsInGroup and IsInGroup()) and CanAnnounce() then
        SendAddon("C:" .. (ItemID(link) or 0)) -- other Cys's UI copies leave this round's announcing to you
        if res and #res == 1 then
            -- one reserver: no roll needed
            SendGroup(format("[Cys's Roll Tracker] %s is soft reserved by %s - it's theirs!", link, res[1]),
                DB.startChannel == "RAID_WARNING")
            AddHistory(res[1], 0, "SR")
            ResetData()
            if OnWinner then OnWinner(res[1], link) end
            return
        end
        local secs = IsInRaid() and DB.raidAutoAnnounce and format(" (%ds)", max(5, DB.raidWindow or 20)) or ""
        local how = DB.msOs and format("/roll for MS, /roll %d for OS", OsMax()) or "/roll or type pass"
        if res then how = "soft reserved: only " .. table.concat(res, ", ") .. " /roll" end
        SendGroup(format("[Cys's Roll Tracker] Roll for %s - %s%s", link, how, secs),
            DB.startChannel == "RAID_WARNING")
        -- the timer runs from the call (not the first roll) when you start the round yourself
        if IsInRaid() and DB.raidAutoAnnounce then StartWindow() end
    end
    RequestRefresh()
end

-- Starting a round by alt-click or the loot list: don't wipe a roll that is still running
local function TryStartRound(link)
    if roundItem and not announced and (next(rolls) or windowEnd) then
        Say(format("Still rolling for %s: announce the winner or Clear first.", roundItem))
        return
    end
    StartRound(link, true)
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

    -- main spec beats off spec: only the best roll type present competes
    local kind
    for name in pairs(rolls) do
        if (rollType[name] or "MS") == "MS" then kind = "MS" break end
        kind = "OS"
    end
    local highest, winners = -1, {}
    for name, roll in pairs(rolls) do
        if (rollType[name] or "MS") ~= kind then
            -- off spec roll while someone rolled main spec: not in the running
        elseif roll > highest then
            highest, winners = roll, { name }
        elseif roll == highest then
            winners[#winners + 1] = name
        end
    end
    sort(winners)

    local prefix = isAuto and "[Cys's Roll Tracker - Auto]" or "[Cys's Roll Tracker]"
    local what = roundItem and (" for " .. roundItem) or ""
    -- another Cys's UI copy announces this round: do the same bookkeeping without chat
    local Out = SendGroup
    if isAuto and not IsDesignated() then Out = function() end end
    local sr = srOnly and true or false

    if #winners > 1 then
        Out(format("%s TIE at %d%s%s between %s! Only you re-roll!", prefix, highest,
            DB.msOs and (" " .. kind) or "", what, table.concat(winners, ", ")))
        ResetData(true)
        tieOnly = {}
        for _, n in ipairs(winners) do tieOnly[n] = true end
        RequestRefresh()
    elseif #winners == 1 then
        Out(format("%s Winner%s: %s with %s %d!", prefix, roundItem and (" of " .. roundItem) or "", winners[1],
            sr and "a soft res roll of" or (DB.msOs and (kind == "OS" and "an OS roll of" or "an MS roll of") or "a roll of"),
            highest))
        AddHistory(winners[1], highest, sr and "SR" or kind)
        local link, mine, fromLoot = roundItem, roundMine, roundLoot
        ResetData()
        if OnWinner and mine then OnWinner(winners[1], link, fromLoot) end
    elseif roundItem and roundMine and DB.disenchanter then
        -- nobody rolled on an item you called: it goes to the disenchanter
        local de, link, fromLoot = DB.disenchanter, roundItem, roundLoot
        SendGroup(format("%s Nobody rolled on %s - it goes to %s to disenchant.", prefix, link, de))
        AddHistory(de, 0, "DE")
        ResetData()
        if OnWinner then OnWinner(de, link, fromLoot) end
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
    if DB.msOs then
        SendGroup(format("[Cys's Roll Tracker] Enabled! /roll for main spec, /roll %d for off spec, or type pass. MS beats OS. First roll counts.", OsMax()))
    else
        SendGroup("[Cys's Roll Tracker] Enabled! Type /roll for loot, or pass in chat. First roll counts, 1-100 only.")
    end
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
        QueueHello() -- joined, roster or rank changed: tell other Cys's UI copies
    else
        manualOpen = false
        wipe(peers); claim = nil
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
    if srOnly and not srOnly[name:lower()] then -- soft reserved: only the reservers count
        if not rolls[name] then ignored[name] = format("%d (no reserve)", roll) end
        RequestRefresh()
        return
    end
    local kind
    if lo == 1 and hi == 100 then kind = "MS"
    elseif DB.msOs and lo == 1 and hi == OsMax() then kind = srOnly and "MS" or "OS" end -- reservers all compete
    if not kind then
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
    rollType[name] = kind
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
    if srOnly and not srOnly[name:lower()] then return end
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
-- Loot list (master looter): the open loot window's items with Roll / Give buttons
--------------------------------------------------------------------------------
local lootPanel, lootOpen = nil, false
local lootWinners, giving = {}, {} -- [loot slot] = { link, name } / winner name while GiveMasterLoot runs
local LOOT_ROW_H, LOOT_W = 30, 290

-- GiveMasterLoot isn't in Forever's API list: the Give button only works when the client has it
local function MLGiveAvailable()
    return type(GiveMasterLoot) == "function" and type(GetMasterLootCandidate) == "function"
end

local function SlotQuality(slot, link)
    local q
    if GetLootSlotInfo then q = select(5, GetLootSlotInfo(slot)) end
    if type(q) ~= "number" then
        local id = ItemID(link)
        q = id and C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
    end
    return type(q) == "number" and q or 0
end

local function LootItems()
    local list = {}
    if not (lootOpen and GetNumLootItems and GetLootSlotLink) then return list end
    for slot = 1, GetNumLootItems() or 0 do
        local link = GetLootSlotLink(slot)
        if link and SlotQuality(slot, link) >= (DB.lootQuality or 2) then list[#list + 1] = { slot = slot, link = link } end
    end
    return list
end

-- first loot slot holding this item that has no winner yet
local function SlotForLink(link)
    if not (lootOpen and GetNumLootItems and GetLootSlotLink) then return nil end
    for slot = 1, GetNumLootItems() or 0 do
        if not lootWinners[slot] and SameItem(GetLootSlotLink(slot), link) then return slot end
    end
end

-- Won items you still have to hand over (trades), kept 2 hours like the BoP trade window
local function PruneTrades()
    DB.trades = DB.trades or {}
    local now = time()
    for i = #DB.trades, 1, -1 do
        if now - (DB.trades[i].t or 0) > 7200 then table.remove(DB.trades, i) end
    end
    while #DB.trades > 40 do table.remove(DB.trades, 1) end
end

-- an award was handed over: drop it from the trade list, mark it in the history
local function SettleAward(name, link, how)
    for i, t in ipairs(DB.trades or {}) do
        if t.name == name and SameItem(t.link, link) then table.remove(DB.trades, i) break end
    end
    for _, h in ipairs(DB.history or {}) do
        if h.name == name and SameItem(h.item, link) and not h.how then h.how = how break end
    end
end

-- only for rounds you called (in a party everyone's copy announces; only the caller holds the item)
OnWinner = function(name, link, fromLoot)
    if not link then return end
    local slot = SlotForLink(link)
    if slot then lootWinners[slot] = { link = link, name = name } end
    if name ~= MyName() then
        PruneTrades()
        DB.trades[#DB.trades + 1] = { name = name, link = link, t = time(), loot = (fromLoot or slot) and true or nil }
    end
    RefreshLoot()
end

local function GiveTo(slot, link, name)
    if not MLGiveAvailable() then return end
    if not SameItem(GetLootSlotLink(slot), link) then Say("That item isn't in the loot window anymore.") return end
    for i = 1, 40 do
        local cand = PlainV(GetMasterLootCandidate(slot, i))
        if type(cand) == "string" and ShortName(cand) == name then
            giving[slot] = name
            GiveMasterLoot(slot, i)
            return
        end
    end
    Say(format("%s can't get %s right now (out of range or not on the loot list).", name, link))
end

StaticPopupDialogs["CYSUI_RT_GIVE"] = {
    text = "Give %s to %s?",
    button1 = "Give",
    button2 = CANCEL,
    OnAccept = function(_, data) if data then GiveTo(data.slot, data.link, data.name) end end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function LootRow(i)
    local r = CreateFrame("Frame", nil, lootPanel)
    r:SetSize(LOOT_W - 16, LOOT_ROW_H)
    r:SetPoint("TOPLEFT", 8, -36 - (i - 1) * (LOOT_ROW_H + 2))
    Texture(r, "BACKGROUND", C.dark, 0.55):SetAllPoints()
    local box = CreateFrame("Frame", nil, r)
    box:SetSize(22, 22)
    box:SetPoint("LEFT", 3, 0)
    Texture(box, "BACKGROUND", C.bg):SetAllPoints()
    r.iconEdges = Border(box, C.line)
    r.icon = box:CreateTexture(nil, "ARTWORK")
    r.icon:SetPoint("TOPLEFT", 1, -1); r.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    box:EnableMouse(true)
    box:SetScript("OnEnter", function(s)
        if not r.link then return end
        GameTooltip:SetOwner(s, "ANCHOR_LEFT")
        GameTooltip:SetHyperlink(r.link)
        local res = Reservers(r.link)
        if res then GameTooltip:AddLine("Soft reserved: " .. table.concat(res, ", "), 0.56, 0.72, 1, true) end
        GameTooltip:Show()
    end)
    box:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.name = Text(r, 11, C.text)
    r.name:SetPoint("LEFT", box, "RIGHT", 6, 0)
    r.name:SetPoint("RIGHT", -90, 0)
    r.name:SetWordWrap(false)
    r.btn = CysUI.W.Button(r, 84, 20, "Roll")
    r.btn:SetPoint("RIGHT", -3, 0)
    r.btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.btn:SetScript("OnClick", function(_, button)
        if r.state == "roll" and button == "RightButton" then
            -- straight to the disenchanter, no roll
            local de = DB.disenchanter
            if not de then Say("No disenchanter set: /crt de <name>, or /crt de with them targeted.") return end
            SendGroup(format("[Cys's Roll Tracker] %s goes to %s to disenchant.", r.link, de))
            local saved = roundItem
            roundItem = r.link
            AddHistory(de, 0, "DE")
            roundItem = saved
            OnWinner(de, r.link, true)
        elseif r.state == "roll" then
            TryStartRound(r.link)
            if roundItem == r.link then roundLoot = true end
        elseif r.state == "give" then
            local w = lootWinners[r.slot]
            if w then StaticPopup_Show("CYSUI_RT_GIVE", r.link, w.name, { slot = r.slot, link = r.link, name = w.name }) end
        end
    end)
    r.btn:HookScript("OnEnter", function(s)
        if r.state == "roll" then
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:SetText("Roll")
            GameTooltip:AddLine("Left-click: call a roll for it.", 1, 1, 1, true)
            GameTooltip:AddLine(DB.disenchanter and ("Right-click: give it to " .. DB.disenchanter .. " to disenchant.")
                or "Right-click: send to a disenchanter (set one with /crt de <name>).", 1, 1, 1, true)
            GameTooltip:Show()
            return
        end
        if r.state ~= "give" and r.state ~= "won" then return end
        local w = lootWinners[r.slot]
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetText(w and ("Won by " .. w.name) or "Won")
        GameTooltip:AddLine(r.state == "give" and "Click to give it to them." or "Loot it and trade it to them.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    r.btn:HookScript("OnLeave", function() GameTooltip:Hide() end)
    lootPanel.rows[i] = r
    return r
end

local function CreateLootPanel()
    local p = CreateFrame("Frame", "CysRollTrackerLootFrame", UIParent)
    lootPanel = p
    p.rows = {}
    p:SetSize(LOOT_W, 80)
    p:SetFrameStrata("HIGH")
    p:SetClampedToScreen(true)
    p:EnableMouse(true)
    p:Hide()
    Texture(p, "BACKGROUND", C.bg, 0.96):SetAllPoints()
    Outline(p)
    local title = Text(p, 11, C.accent)
    title:SetPoint("TOPLEFT", 10, -10)
    title:SetText(GOLD .. "LOOT|r")
    p.count = Text(p, 11, C.dim, "RIGHT")
    p.count:SetPoint("TOPRIGHT", -10, -10)
    local rule = Texture(p, "BORDER", C.line)
    rule:SetPoint("TOPLEFT", 8, -28); rule:SetPoint("TOPRIGHT", -8, -28); edgeList[rule] = true; Px(rule, true)
end

-- beside the roll window, on whichever side has room
local function PlaceLootPanel()
    lootPanel:ClearAllPoints()
    local right, edge = frame:GetRight(), UIParent:GetRight()
    local scale = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    if right and edge and right * scale + LOOT_W + 8 > edge then
        lootPanel:SetPoint("TOPRIGHT", frame, "TOPLEFT", -4, 0)
    else
        lootPanel:SetPoint("TOPLEFT", frame, "TOPRIGHT", 4, 0)
    end
end

RefreshLoot = function()
    if not (lootPanel and lootPanel:IsShown()) then return end
    local list = LootItems()
    if #list == 0 then lootPanel:Hide() return end
    local canGive = MLGiveAvailable()
    for i, e in ipairs(list) do
        local r = lootPanel.rows[i] or LootRow(i)
        r.slot, r.link = e.slot, e.link
        r.icon:SetTexture(ItemIcon(e.link) or QUESTION)
        SetBorder(r.iconEdges, { QualityRGB(e.link) })
        local res = Reservers(e.link)
        r.name:SetText((res and ("|cFF8FB8FFSR " .. #res .. "|r ") or "") .. e.link)
        local w = lootWinners[e.slot]
        if w and SameItem(w.link, e.link) then
            r.state = canGive and "give" or "won"
            r.btn:SetLabel(canGive and ("Give " .. w.name) or w.name)
            r.btn:SetPrimary(true)
            r.btn:SetActive(true)
        elseif roundItem and SameItem(roundItem, e.link) and not announced then
            r.state = "rolling"
            r.btn:SetLabel("Rolling...")
            r.btn:SetPrimary(false)
            r.btn:SetActive(false)
        else
            r.state = "roll"
            r.btn:SetLabel("Roll")
            r.btn:SetPrimary(false)
            r.btn:SetActive(true)
        end
        r:Show()
    end
    for i = #list + 1, #lootPanel.rows do lootPanel.rows[i]:Hide() end
    lootPanel.count:SetText((DB.disenchanter and ("|cFF9A9A9ADE:|r " .. DB.disenchanter .. "  ") or "") .. #list)
    lootPanel:SetHeight(36 + #list * (LOOT_ROW_H + 2) + 6)
end

local function OnLootOpened()
    lootOpen = true
    wipe(lootWinners); wipe(giving)
    if not (DB.lootPanel and IsInGroup and IsInGroup() and IsMasterLooter()) then return end
    if #LootItems() == 0 then return end
    -- winners rolled while the loot window was closed: match them back to their slots
    -- (recent loot-window rounds only, so an older win of the same item doesn't claim a new drop)
    PruneTrades()
    for _, t in ipairs(DB.trades) do
        local slot = t.loot and time() - (t.t or 0) < 600 and SlotForLink(t.link)
        if slot then lootWinners[slot] = { link = t.link, name = t.name } end
    end
    if not lootPanel then CreateLootPanel() end
    if not frame:IsShown() then frame:Show(); Refresh() end
    PlaceLootPanel()
    lootPanel:Show()
    RefreshLoot()
end

local function OnLootClosed()
    lootOpen = false
    wipe(lootWinners); wipe(giving)
    if lootPanel then lootPanel:Hide() end
end

local function OnLootSlotCleared(slot)
    slot = tonumber(slot)
    if not slot then return end
    local w = lootWinners[slot]
    if w and giving[slot] == w.name then SettleAward(w.name, w.link, "given") end
    lootWinners[slot], giving[slot] = nil, nil
    RefreshLoot()
end

--------------------------------------------------------------------------------
-- Trading won items (group loot, or master loot without a Give button)
--------------------------------------------------------------------------------
local tradePartner, tradeLinks = nil, {}

local function FindInBags(link, skip)
    local CC = C_Container
    local numSlots = (CC and CC.GetContainerNumSlots) or GetContainerNumSlots
    local getLink = (CC and CC.GetContainerItemLink) or GetContainerItemLink
    if not (numSlots and getLink) then return nil end
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, numSlots(bag) or 0 do
            if not skip[bag * 100 + slot] and SameItem(getLink(bag, slot), link) then return bag, slot end
        end
    end
end

local function OnTradeShow()
    wipe(tradeLinks)
    tradePartner = ShortName(PlainV((UnitName("NPC"))))
    if not tradePartner then return end
    PruneTrades()
    local due = {}
    for _, t in ipairs(DB.trades) do
        if t.name == tradePartner then due[#due + 1] = t.link end
    end
    if #due == 0 then return end
    local partner = tradePartner
    C_Timer.After(0.3, function() -- give the trade window a moment to be ready
        if tradePartner ~= partner then return end
        local used, skip = 0, {}
        local pick = (C_Container and C_Container.PickupContainerItem) or PickupContainerItem
        for _, link in ipairs(due) do
            local bag, slot = FindInBags(link, skip)
            local note = " - it's not in your bags."
            if bag then
                skip[bag * 100 + slot] = true
                note = " - trade it to them."
                if DB.autoTrade and pick and ClickTradeButton and not InCombatLockdown() and used < 6 then
                    used = used + 1
                    ClearCursor()
                    pick(bag, slot)
                    ClickTradeButton(used)
                    ClearCursor()
                    note = " - put in the trade window."
                end
            end
            Say(format("%s won %s%s", partner, link, note))
        end
    end)
end

local function CaptureTrade()
    wipe(tradeLinks)
    if not GetTradePlayerItemLink then return end
    for i = 1, 6 do
        local l = GetTradePlayerItemLink(i)
        if l then tradeLinks[#tradeLinks + 1] = l end
    end
end

local function OnInfoMessage(text)
    if not (tradePartner and ERR_TRADE_COMPLETE and text == ERR_TRADE_COMPLETE) then return end
    for _, l in ipairs(tradeLinks) do SettleAward(tradePartner, l, "traded") end
    wipe(tradeLinks)
    tradePartner = nil
end

-- Alt-click an item (loot window, bags, chat link) to call a roll for it
local function InstallHooks()
    if not (hooksecurefunc and HandleModifiedItemClick) then return end
    hooksecurefunc("HandleModifiedItemClick", function(link)
        if not (DB.altClick and IsAltKeyDown() and not IsShiftKeyDown() and not IsControlKeyDown()) then return end
        if GetMouseButtonClicked and GetMouseButtonClicked() == "RightButton" then return end
        link = PlainV(link)
        if type(link) ~= "string" or not link:find("|Hitem:") then return end
        if not (IsInGroup and IsInGroup()) or not CanAnnounce() then return end
        link = FindItemLink(link) or link
        TryStartRound(link)
        if roundItem == link and SlotForLink(link) then roundLoot = true end
    end)
end

-- Award history as comma-separated lines to copy into a sheet
local function ExportHistory()
    local h = DB.history or {}
    if #h == 0 then Say("No winners yet.") return end
    local lines = { "Date,Item,Winner,Roll,Type,Handed over" }
    for _, e in ipairs(h) do
        local item = e.item and (e.item:match("%[(.-)%]") or "") or ""
        lines[#lines + 1] = format("%s,%s,%s,%d,%s,%s", date("%Y-%m-%d %H:%M", e.t or 0), (item:gsub(",", "")),
            e.name or "?", e.roll or 0, e.kind or "MS", e.how or "")
    end
    CysUI:ShowCopyBox(table.concat(lines, "\n"))
end

--------------------------------------------------------------------------------
-- Soft Res import window (paste box) and disenchanter
--------------------------------------------------------------------------------
local srBox
local function SoftResStatus()
    local sr = DB.softres
    if not (sr and sr.items and next(sr.items)) then return "No soft reserves loaded." end
    return format("%d reserves on %d items, loaded %s.", sr.n or 0, Count(sr.items), date("%m/%d %H:%M", sr.t or 0))
end

local function ClearSoftRes()
    DB.softres = nil
    srOnly = nil
    ShowItem()
    RequestRefresh()
    Say("Soft reserves cleared.")
end

local function ShowSoftResImport()
    if not srBox then
        local W = CysUI.W
        local g = CreateFrame("Frame", "CysRollTrackerSoftResFrame", UIParent)
        g:SetSize(440, 320)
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
        Outline(g)
        local title = Text(g, 14, C.accent)
        title:SetPoint("TOPLEFT", 14, -12)
        title:SetText("Import Soft Res")
        local close = CreateFrame("Button", nil, g)
        close:SetSize(24, 24)
        close:SetPoint("TOPRIGHT", -6, -6)
        close.text = W.CloseGlyph(close, { 1, 1, 1 })
        close:SetScript("OnEnter", function(c) c.text:SetTextColor(1, 0.3, 0.3) end)
        close:SetScript("OnLeave", function(c) c.text:SetTextColor(1, 1, 1) end)
        close:SetScript("OnClick", function() g:Hide() end)
        local how = Text(g, 11, C.text)
        how:SetPoint("TOPLEFT", 14, -36)
        how:SetPoint("RIGHT", -14, 0)
        how:SetText("On softres.it open your raid, export it as CSV, copy it, click the box and press Ctrl+V.")
        g.status = Text(g, 11, C.dim)
        g.status:SetPoint("TOPLEFT", 14, -54)
        g.status:SetPoint("RIGHT", -14, 0)

        local box = CreateFrame("Frame", nil, g)
        box:SetPoint("TOPLEFT", 14, -74)
        box:SetPoint("BOTTOMRIGHT", -14, 46)
        Texture(box, "BACKGROUND", C.dark, 0.9):SetAllPoints()
        Border(box, C.line)
        local sf = CreateFrame("ScrollFrame", nil, box)
        sf:SetPoint("TOPLEFT", 6, -6)
        sf:SetPoint("BOTTOMRIGHT", -6, 6)
        local eb = CreateFrame("EditBox", nil, sf)
        eb:SetMultiLine(true)
        eb:SetMaxLetters(0)
        eb:SetAutoFocus(false)
        eb:SetFontObject(ChatFontNormal)
        eb:SetWidth(396)
        eb:SetHeight(200)
        sf:SetScrollChild(eb)
        eb:SetScript("OnEscapePressed", function() g:Hide() end)
        sf:EnableMouseWheel(true)
        sf:SetScript("OnMouseWheel", function(sc, d)
            sc:SetVerticalScroll(max(0, min(sc:GetVerticalScroll() - d * 30, sc:GetVerticalScrollRange())))
        end)
        box:EnableMouse(true)
        box:SetScript("OnMouseDown", function() eb:SetFocus() end)
        g.eb = eb

        local imp = W.Button(g, 110, 24, "Import", true)
        imp:SetPoint("BOTTOMRIGHT", -14, 12)
        imp:SetScript("OnClick", function()
            local items, rows = ParseSoftRes(eb:GetText())
            if rows == 0 then Say("No reserves found. Paste the CSV export from softres.it.") return end
            DB.softres = { items = items, n = rows, t = time() }
            eb:SetText("")
            g:Hide()
            ShowItem()
            Say(format("Soft Res loaded: %d reserves on %d items.%s", rows, Count(items),
                DB.srOn and "" or " Soft Res is switched off in /cui Roll Tracker."))
        end)
        local clr = W.Button(g, 110, 24, "Clear reserves")
        clr:SetPoint("BOTTOMLEFT", 14, 12)
        clr:SetScript("OnClick", function() ClearSoftRes(); g.status:SetText(SoftResStatus()) end)
        tinsert(UISpecialFrames, "CysRollTrackerSoftResFrame")
        srBox = g
    end
    srBox.status:SetText(SoftResStatus())
    srBox:Show()
    srBox.eb:SetFocus()
end

-- /crt de <name>, /crt de (your target), /crt de clear
local function SetDisenchanter(arg)
    arg = strtrim(arg or "")
    if arg:lower() == "clear" or arg:lower() == "off" then
        DB.disenchanter = nil
        Say("Disenchanter cleared.")
    else
        local name = arg ~= "" and arg or nil
        if not name and UnitExists("target") and UnitIsPlayer("target") then name = PlainV((UnitName("target"))) end
        name = ShortName(name)
        if not name then Say("Usage: /crt de <name>, or target them and type /crt de. /crt de clear removes it.") return end
        DB.disenchanter = name:sub(1, 1):upper() .. name:sub(2)
        Say("Disenchanter: " .. DB.disenchanter .. ". Items nobody rolls on go to them.")
    end
    if RefreshLoot then RefreshLoot() end
end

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
        Outline(g)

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
            "Tracks /roll results and 'pass' in group chat, highest roll first. /roll is main spec (MS), /roll 99 is off spec (OS): MS always beats OS. Only your first roll counts: re-rolls are shown but not counted. A tie re-rolls among the tied players only.",
            "",
            GOLD .. "Item rounds|r",
            "Alt-click an item (loot window, bags or a chat link), drop it on the window, or /crt start and shift-click it to call a roll. In a raid, a leader, assistant or master looter linking an item in raid chat starts a round on its own.",
            "",
            GOLD .. "Master looter|r",
            "When you loot as master looter, a loot list opens next to the window: Roll calls a roll, and after the winner is announced Give hands it straight to them. Won items you loot yourself go in the trade window when you trade the winner.",
            "",
            GOLD .. "Soft Res|r",
            "/crt sr opens a box: paste the CSV export from softres.it. A reserved item rolls only among its reservers (MS and OS count the same); with one reserver it's simply theirs. The loot list marks reserved items SR.",
            "",
            GOLD .. "Disenchanter|r",
            "/crt de <name> (or /crt de with them targeted). An item you called that nobody rolls on goes to them, and right-click Roll in the loot list sends an item straight to them.",
            "",
            GOLD .. "Parties|r",
            "The window opens by itself and the winner is announced once everyone has rolled or passed. If several of you run Cys's UI, only one of you announces: whoever called the roll.",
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
            "/crt export - copy the award history",
            "/crt status - show why announcing is or isn't allowed",
            "/crt sr - import soft reserves (/crt sr clear removes them)",
            "/crt de <name> - set the disenchanter (/crt de clear)",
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
    local W = CysUI.W
    local f = CreateFrame("Frame", "CysRollTrackerFrame", UIParent)
    frame = f
    f.rows = {}
    f:SetSize(WIN_W, 300)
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
    Outline(f)
    hooksecurefunc(f, "SetScale", function() C_Timer.After(0, RepixelEdges) end) -- layout mode scale

    -- header: dice, title, guide, close
    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(30)
    Texture(header, "BACKGROUND", C.header):SetAllPoints()
    local hline = Texture(header, "BORDER", C.gold)
    hline:SetPoint("BOTTOMLEFT"); hline:SetPoint("BOTTOMRIGHT"); edgeList[hline] = true; Px(hline, true)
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

    local dice = header:CreateTexture(nil, "ARTWORK")
    dice:SetSize(18, 18)
    dice:SetPoint("LEFT", 10, 0)
    dice:SetTexture("Interface\\Icons\\INV_Misc_Dice_02")
    dice:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local title = Text(header, 14, C.accent)
    title:SetPoint("LEFT", dice, "RIGHT", 8, 0)
    title:SetText("Cys's Roll Tracker")

    local close = CreateFrame("Button", nil, header)
    close:SetSize(22, 22)
    close:SetPoint("RIGHT", -4, 0)
    close.text = W.CloseGlyph(close, { 1, 1, 1 })
    close:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    close:SetScript("OnLeave", function(s) s.text:SetTextColor(1, 1, 1) end)
    close:SetScript("OnClick", function() manualOpen = false; f:Hide() end)

    local guideBtn = CreateFrame("Button", nil, header)
    guideBtn:SetSize(20, 20)
    guideBtn:SetPoint("RIGHT", close, "LEFT", -2, 0)
    guideBtn.text = Text(guideBtn, 13, C.dim, "CENTER")
    guideBtn.text:SetPoint("CENTER", 0, 0)
    guideBtn.text:SetText("?")
    guideBtn:SetScript("OnEnter", function(s)
        s.text:SetTextColor(C.accent[1], C.accent[2], C.accent[3])
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetText("Guide & Commands")
        GameTooltip:Show()
    end)
    guideBtn:SetScript("OnLeave", function(s)
        s.text:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
        GameTooltip:Hide()
    end)
    guideBtn:SetScript("OnClick", ToggleGuide)

    local histBtn = CreateFrame("Button", nil, header)
    histBtn:SetSize(20, 20)
    histBtn:SetPoint("RIGHT", guideBtn, "LEFT", -2, 0)
    histBtn.icon = histBtn:CreateTexture(nil, "ARTWORK")
    histBtn.icon:SetSize(14, 14)
    histBtn.icon:SetPoint("CENTER")
    histBtn.icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
    histBtn.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    histBtn.icon:SetAlpha(0.6)
    histBtn:SetScript("OnEnter", function(s)
        s.icon:SetAlpha(1)
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetText("Award History")
        GameTooltip:AddLine("Copy every winner (date, item, roll, MS / OS).", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    histBtn:SetScript("OnLeave", function(s) s.icon:SetAlpha(0.6); GameTooltip:Hide() end)
    histBtn:SetScript("OnClick", ExportHistory)

    -- item slot: the item being rolled for, or a drop target
    itemRow = CreateFrame("Button", nil, f)
    itemRow:SetPoint("TOPLEFT", 12, -42)
    itemRow:SetPoint("TOPRIGHT", -12, -42)
    itemRow:SetHeight(50)
    Texture(itemRow, "BACKGROUND", C.dark, 0.85):SetAllPoints()
    itemRow.edges = Border(itemRow, C.line)
    local iconBox = CreateFrame("Frame", nil, itemRow)
    iconBox:SetSize(40, 40)
    iconBox:SetPoint("LEFT", 5, 0)
    Texture(iconBox, "BACKGROUND", C.bg):SetAllPoints()
    itemRow.iconEdges = Border(iconBox, C.line)
    itemRow.icon = iconBox:CreateTexture(nil, "ARTWORK")
    itemRow.icon:SetPoint("TOPLEFT", 1, -1); itemRow.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    itemRow.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    itemRow.plus = Text(iconBox, 20, C.dim, "CENTER")
    itemRow.plus:SetPoint("CENTER", 0, 1)
    itemRow.plus:SetText("+")
    itemRow.text = Text(itemRow, 14, C.text)
    itemRow.text:SetPoint("TOPLEFT", iconBox, "TOPRIGHT", 10, -4)
    itemRow.text:SetPoint("RIGHT", -6, 0)
    itemRow.text:SetWordWrap(false)
    itemRow.sub = Text(itemRow, 11, C.dim)
    itemRow.sub:SetPoint("BOTTOMLEFT", iconBox, "BOTTOMRIGHT", 10, 4)
    itemRow.sub:SetPoint("RIGHT", -6, 0)
    itemRow.sub:SetWordWrap(false)
    itemRow:SetScript("OnEnter", function(s)
        SetBorder(s.edges, C.accent)
        if not roundItem then return end
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(roundItem)
        GameTooltip:Show()
    end)
    itemRow:SetScript("OnLeave", function(s) SetBorder(s.edges, C.line); GameTooltip:Hide() end)

    -- section title + rule
    f.section = Text(f, 12, C.accent)
    f.section:SetPoint("TOPLEFT", 12, -126)
    f.section:SetPoint("RIGHT", -40, 0)
    f.section:SetWordWrap(false)
    f.count = Text(f, 11, C.dim, "RIGHT")
    f.count:SetPoint("TOPRIGHT", -14, -126)
    -- column labels, lined up with the rows below
    local colP = Text(f, 10, C.dim)
    colP:SetPoint("TOPLEFT", 34, -144)
    colP:SetText("PLAYER")
    f.colType = Text(f, 10, C.dim, "CENTER")
    f.colType:SetPoint("TOP", f, "TOPLEFT", 12 + ROW_W - 61, -144)
    f.colType:SetText("TYPE")
    local colR = Text(f, 10, C.dim, "RIGHT")
    colR:SetPoint("TOPRIGHT", f, "TOPLEFT", 12 + ROW_W - 8, -144)
    colR:SetText("ROLL")
    local rule = Texture(f, "BORDER", C.line)
    rule:SetPoint("TOPLEFT", 12, -158); rule:SetPoint("TOPRIGHT", -12, -158); edgeList[rule] = true; Px(rule, true)

    -- list (mouse-wheel scrolling with a thin thumb)
    local scroll = CreateFrame("ScrollFrame", nil, f)
    f.scroll = scroll
    scroll:SetPoint("TOPLEFT", 12, -LIST_TOP)
    scroll:SetPoint("BOTTOMRIGHT", -22, FOOT_H)
    scroll:EnableMouseWheel(true)
    f.content = CreateFrame("Frame", nil, scroll)
    f.content:SetSize(ROW_W, 1)
    scroll:SetScrollChild(f.content)

    local thumb = Texture(f, "ARTWORK", CysUI.W.T.tint, 0.5)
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

    f.empty = Text(f.content, 12, C.dim, "CENTER")
    f.empty:SetPoint("TOP", 0, -8)
    f.empty:SetWidth(ROW_W)
    f.empty:SetText("No rolls yet  -  type /roll or pass")
    f.extra = Text(f.content, 11, C.text)
    f.extra:SetWidth(ROW_W - 4)
    f.extra:SetJustifyV("TOP")
    f.extra:SetSpacing(2)
    body = f.extra -- kept for older code paths

    -- footer: responded / countdown bar, last winner, buttons
    local bar = CreateFrame("Frame", nil, f)
    f.progress = bar
    bar:SetSize(BAR_W, 18)
    bar:SetPoint("TOPLEFT", 12, -100) -- right under the item: responded count / raid countdown
    Texture(bar, "BACKGROUND", C.dark, 0.9):SetAllPoints()
    Border(bar, C.line)
    bar.fill = bar:CreateTexture(nil, "BORDER")
    bar.fill:SetPoint("TOPLEFT", 1, -1); bar.fill:SetPoint("BOTTOMLEFT", 1, 1)
    bar.fill:SetWidth(1)
    bar.text = Text(bar, 11, C.text, "CENTER")
    bar.text:SetPoint("CENTER", 0, 0)
    status = bar.text

    hint = Text(f, 11, C.dim)
    hint:SetPoint("BOTTOMLEFT", 12, 46)
    hint:SetWidth(BAR_W)
    hint:SetWordWrap(false)

    local btnClear = W.Button(f, 74, 26, "Clear")
    btnClear:SetPoint("BOTTOMLEFT", 12, 12)
    btnClear:SetScript("OnClick", function() ResetData() end)
    btnRules = W.Button(f, 74, 26, "Rules")
    btnRules:SetPoint("LEFT", btnClear, "RIGHT", 6, 0)
    btnRules:SetScript("OnClick", AnnounceRules)
    btnAnnounce = W.Button(f, BAR_W - 74 - 74 - 12, 26, "Announce Winner", true)
    btnAnnounce:SetPoint("BOTTOMRIGHT", -12, 12)
    btnAnnounce:SetScript("OnClick", function() Announce(false) end)

    -- drop an item from your bags on the window or the slot to call a roll for it
    local function TakeCursorItem()
        local kind, _, link = GetCursorInfo()
        if kind ~= "item" or not link then return end
        ClearCursor()
        StartRound(link, true)
    end
    f:SetScript("OnReceiveDrag", TakeCursorItem)
    f:SetScript("OnMouseUp", TakeCursorItem)
    itemRow:SetScript("OnReceiveDrag", TakeCursorItem)
    itemRow:SetScript("OnClick", TakeCursorItem)
    ShowItem()

    for _, e in ipairs(CHAT_EVENTS) do SafeRegister(f, e) end
    SafeRegister(f, "CHAT_MSG_SYSTEM")
    SafeRegister(f, "CHAT_MSG_ADDON")
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    elseif RegisterAddonMessagePrefix then pcall(RegisterAddonMessagePrefix, PREFIX) end
    for _, e in ipairs(ROSTER_EVENTS) do SafeRegister(f, e) end
    for _, e in ipairs({ "LOOT_OPENED", "LOOT_CLOSED", "LOOT_SLOT_CLEARED", "TRADE_SHOW", "TRADE_PLAYER_ITEM_CHANGED",
                         "TRADE_ACCEPT_UPDATE", "UI_INFO_MESSAGE", "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" }) do SafeRegister(f, e) end
    f:SetScript("OnEvent", function(_, event, msg, sender, a3, a4)
        if event == "CHAT_MSG_ADDON" then OnAddonMessage(msg, sender, a4) return end
        -- WoW Forever hides chat text and names from addons while in combat ("secret" values); those
        -- messages are skipped. Rolls and passes made out of combat are read as normal.
        local Plain = CysUICompat and CysUICompat.Plain
        if Plain then msg, sender = Plain(msg), Plain(sender) end
        if event == "CHAT_MSG_SYSTEM" then
            OnSystemMessage(msg)
        elseif event == "UI_INFO_MESSAGE" then
            OnInfoMessage(sender)
        elseif event == "LOOT_OPENED" then
            OnLootOpened()
        elseif event == "LOOT_CLOSED" then
            OnLootClosed()
        elseif event == "LOOT_SLOT_CLEARED" then
            OnLootSlotCleared(msg)
        elseif event == "TRADE_SHOW" then
            OnTradeShow()
        elseif event == "TRADE_PLAYER_ITEM_CHANGED" or event == "TRADE_ACCEPT_UPDATE" then
            CaptureTrade()
        elseif event:find("^CHAT_MSG_") then
            OnGroupChat(event, msg, sender)
        elseif event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then
            C_Timer.After(0, RepixelEdges)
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
        local y = -176
        local function Row(widget, h) widget:SetPoint("TOPLEFT", 4, y); y = y - (h or 34) end
        Row(W.Checkbox(page, "Main spec / off spec rolls (MS beats OS)",
            function() return DB.msOs end, function(on) DB.msOs = on; ShowItem() end))
        Row(W.Stepper(page, "Off spec roll: /roll", function() return DB.osMax end,
            function(v) DB.osMax = v; ShowItem() end, 50, 99, 1, ""), 36)
        Row(W.Checkbox(page, "Count down the last seconds (5, 3, 2, 1)",
            function() return DB.countdown end, function(on) DB.countdown = on end))
        Row(W.Checkbox(page, "Alt-click an item to call a roll for it",
            function() return DB.altClick end, function(on) DB.altClick = on end))
        Row(W.Checkbox(page, "Loot list with Roll / Give buttons (master looter)",
            function() return DB.lootPanel end, function(on) DB.lootPanel = on end))
        local lbl2 = W.Text(page, 12, W.T.accent)
        lbl2:SetPoint("TOPLEFT", 24, y - 4)
        lbl2:SetText("Loot list shows")
        W.Dropdown(page, 230, { { 2, "uncommon (green) and better" }, { 3, "rare (blue) and better" },
            { 4, "epic (purple) and better" } },
            function() return DB.lootQuality end, function(v) DB.lootQuality = v; RefreshLoot() end):SetPoint("TOPLEFT", 160, y)
        y = y - 36
        Row(W.Checkbox(page, "Put won items in the trade window for the winner",
            function() return DB.autoTrade end, function(on) DB.autoTrade = on end))
        Row(W.Checkbox(page, "Soft Res: reserved items roll only among their reservers",
            function() return DB.srOn end, function(on) DB.srOn = on; ShowItem() end))
        local srInfo = W.Text(page, 12, W.T.text or C.text)
        srInfo:SetPoint("TOPLEFT", 24, y - 4)
        local imp = W.Button(page, 120, 22, "Import Soft Res")
        imp:SetPoint("TOPLEFT", 4, y - 24)
        imp:SetScript("OnClick", ShowSoftResImport)
        local clr = W.Button(page, 70, 22, "Clear")
        clr:SetPoint("LEFT", imp, "RIGHT", 6, 0)
        y = y - 58
        local deInfo = W.Text(page, 12, W.T.text or C.text)
        deInfo:SetPoint("TOPLEFT", 24, y - 4)
        local deT = W.Button(page, 120, 22, "Use my target")
        deT:SetPoint("TOPLEFT", 4, y - 24)
        local deC = W.Button(page, 70, 22, "Clear")
        deC:SetPoint("LEFT", deT, "RIGHT", 6, 0)
        y = y - 58
        local function Paint()
            srInfo:SetText(GOLD .. "Soft Res:|r " .. SoftResStatus())
            deInfo:SetText(GOLD .. "Disenchanter:|r " .. (DB.disenchanter or "none"))
        end
        clr:SetScript("OnClick", function() ClearSoftRes(); Paint() end)
        deT:SetScript("OnClick", function() SetDisenchanter(""); Paint() end)
        deC:SetScript("OnClick", function() SetDisenchanter("clear"); Paint() end)
        page:HookScript("OnShow", Paint)
        Paint()
        W.Notes(page, 4, y - 6, 480, "", {
            "In a raid the winner is announced this many seconds after the round starts (or sooner if everyone answered).",
            "Only the raid leader, assistants and master looter announce.",
            "Alt-click an item, drop it on the window, or type /crt start and shift-click it to call a roll for it.",
            "/roll is main spec, the off spec range is off spec. Only the first roll counts. Ties re-roll among the tied players only.",
            "Master looter: after the winner is announced, the loot list's Give button hands the item over (if the game allows it).",
            "Award history: the note button in the window header, or /crt export.",
            "Soft Res: paste the CSV export from softres.it (/crt sr). One reserver gets the item without a roll.",
            "Disenchanter: items you call that nobody rolls on go to them. Right-click Roll in the loot list sends one straight there. Or /crt de <name>.",
            "If several group members run Cys's UI, only one announces: whoever called the roll.",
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
    InstallHooks()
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
            Say(format("%s %s (%d %s)%s", date("%m/%d %H:%M", h[i].t or 0), h[i].name, h[i].roll, h[i].kind or "MS",
                h[i].item and (" - " .. h[i].item) or ""))
        end
        return
    elseif cmd == "export" then
        ExportHistory()
        return
    elseif cmd == "sr" then
        if msg:lower():match("^sr%s+clear") then ClearSoftRes() else ShowSoftResImport() end
        return
    elseif cmd == "de" then
        SetDisenchanter(msg:match("^%S+%s*(.*)$"))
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
        local f = (C_PartyInfo and C_PartyInfo.GetLootMethod) or GetLootMethod
        Say(format("loot method: %s | master loot Give button: %s | waiting trades: %d",
            f and tostring((select(2, pcall(f)))) or "?", tostring(MLGiveAvailable()), #(DB.trades or {})))
        local others = {}
        for n, can in pairs(peers) do others[#others + 1] = n .. (can and "" or " (can't announce)") end
        sort(others)
        Say(format("auto-announce here: %s | other Cys's UI copies: %s", tostring(IsDesignated()),
            #others > 0 and table.concat(others, ", ") or "none"))
        Say(format("soft res: %s | %s | disenchanter: %s", DB.srOn and "on" or "off", SoftResStatus(),
            DB.disenchanter or "none"))
    else
        RT:Toggle()
    end
end
end,
})
