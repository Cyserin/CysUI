--------------------------------------------------------------------------------
-- Cys's Roll Tracker - tracks /roll and "pass" for loot and announces the winner.
--
--   Party (2-5):  the window opens by itself; the winner is announced automatically once everyone has rolled
--                 or passed.
--   Raid:         the raid leader, an assistant or the master looter call an item. Rolls close on a timer (20s
--                 by default) or when everyone answered, then the top roll waits for the Announce Winner click. A /roll
--                 with no item called is tracked too: no chat, no timer, you press Announce Winner.
--                 Everybody else can open the window with /crt to watch.
--
-- A round is idle, open, closed (waiting for the award) or done, and rolls only count while it is open. Right
-- after an award rolls are listed as too late; after that a new roll starts the next round.
--
-- Item rounds: drop an item on the window, alt-click it, or /crt start [item]; in a raid a leader, assistant or
-- the master looter typing "roll [item]" starts one too. MS (/roll) beats OS (/roll 99). First roll counts, ties
-- re-roll among the tied players only. Chat lines wait while the game locks addon chat (mid-fight).
--
-- +1 (raids, switch on the window): fewest main spec wins tonight first, then the highest roll.
-- Attendance: who was in the raid on each boss pull (/crt att).
--
-- Master looter: a loot list sits next to the window with Roll / Give buttons. Winners you hold get put
-- in the trade window when you trade them.
--
-- Soft Res: paste a softres.it CSV (/crt sr); reserved items roll only among their reservers, one reserver gets it.
-- Disenchanter (/crt de <name>): items nobody rolls on go to them; right-click Roll in the loot list sends one there.
-- Several group members running Cys's UI: only one copy auto-announces (addon messages, prefix CysRT).
--
-- Commands: /crt (toggle) | /crt start [item] | /crt clear | /crt announce | /crt history | /crt export | /crt status | /crt att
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
RT.version = "2.0.1"

local format, sort, ceil = string.format, table.sort, math.ceil
local max, min, floor = math.max, math.min, math.floor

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
    shade.cysUnder = true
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

local function PlainV(v)
    if CysUICompat and CysUICompat.Plain then return CysUICompat.Plain(v) end
    return v
end

--------------------------------------------------------------------------------
-- Names. Everyone on Forever is "First Last", and two people in a raid can share a first name, so every table
-- here is keyed by the full name as the group roster has it. Events write it as "First Last", "First-Last" or
-- just "First": Canon() turns any of those into the roster's spelling.
--------------------------------------------------------------------------------
local function ShortName(name) return type(name) == "string" and (name:match("^([^%- ]+)") or name) or nil end

local function Norm(name)
    if type(name) ~= "string" then return nil end
    name = strtrim(name)
    local first, rest = name:match("^([^%s%-]+)%-(.+)$")
    if first then name = first .. " " .. rest end
    name = name:gsub("%-.*$", ""):gsub("%s+", " ") -- "First Last-Realm"
    return name ~= "" and name or nil
end

local function JoinName(first, last)
    first, last = PlainV(first), PlainV(last)
    if type(first) ~= "string" or first == "" then return nil end
    if type(last) == "string" and last ~= "" and not first:find("[%s%-]") then first = first .. " " .. last end
    return Norm(first)
end
local function UnitFull(unit) return JoinName(UnitName(unit)) end

local roster, byLower, byFirst = {}, {}, {} -- { name, unit, class } per member / lookups
local classByName = {}
local function ScanRoster()
    local units, list = { "player" }, {}
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if IsInRaid() then
        units = {}
        for i = 1, n do units[i] = "raid" .. i end
    else
        for i = 1, n - 1 do units[#units + 1] = "party" .. i end
    end
    for _, u in ipairs(units) do
        local name = UnitFull(u)
        if name then
            local _, cls = UnitClass(u)
            cls = PlainV(cls)
            list[#list + 1] = { name = name, unit = u, class = type(cls) == "string" and cls or classByName[name] }
        elseif #roster > 0 then
            return -- names are hidden mid-fight: keep the last full list
        end
    end
    roster = list
    wipe(byLower); wipe(byFirst); wipe(classByName)
    for _, m in ipairs(roster) do
        local first = ShortName(m.name):lower()
        byLower[m.name:lower()] = m
        byFirst[first] = byFirst[first] or {}
        table.insert(byFirst[first], m)
        classByName[m.name] = m.class
    end
end

-- the roster's spelling of a name; second return is false when it could be several people
local function Canon(name, guid)
    name = Norm(name)
    if not name then return nil, false end
    if #roster == 0 then ScanRoster() end
    local m = byLower[name:lower()]
    local same = byFirst[ShortName(name):lower()]
    local bare = not name:find(" ")
    if m and not (bare and same and #same > 1) then return m.name, true end
    if not same then return name, true end
    if bare or not same[1].name:find(" ") then
        if #same == 1 then return same[1].name, true end
        if type(guid) == "string" and UnitGUID then
            for _, c in ipairs(same) do if PlainV(UnitGUID(c.unit)) == guid then return c.name, true end end
        end
        return name, false
    end
    return name, true
end

-- Same person? A first name on its own matches a full one while only one member has it (loose: always).
local function SamePerson(a, b, loose)
    a, b = Norm(a), Norm(b)
    if not a or not b then return false end
    a, b = a:lower(), b:lower()
    if a == b then return true end
    if a:find(" ") and b:find(" ") then return false end
    local first = ShortName(a)
    if first ~= ShortName(b) then return false end
    return loose or not byFirst[first] or #byFirst[first] < 2
end

local function MyName() return (UnitFull("player")) end

-- Raid rank of a sender (2 leader, 1 assistant, 0 member) and whether they are the master looter
local function RaidRank(who)
    if not (IsInRaid() and GetRaidRosterInfo) then return 0, false end
    local isMaster, _, raidID = LootMethod()
    for i = 1, GetNumGroupMembers() do
        local name, rank = GetRaidRosterInfo(i)
        local full, sure = Canon(PlainV(name))
        if not sure then full = UnitFull("raid" .. i) end
        if full and full == who then return rank or 0, (isMaster and raidID == i) and true or false end
    end
    return 0, false
end

-- "Ann Hill, Bob Vale +12 more": a list of names that fits in a chat line
local function NameList(names, room)
    local out, len = {}, 0
    for i, n in ipairs(names) do
        len = len + #n + 2
        if len > room and i > 1 then return table.concat(out, ", ") .. format(" +%d more", #names - i + 1) end
        out[i] = n
    end
    return table.concat(out, ", ")
end

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------
-- A round goes idle -> open -> closed -> done. Rolls only count while it is open.
--   open    people are rolling
--   closed  raids: rolling is over, the top roll waits for the Announce Winner click
--   done    awarded. Only the Re-roll button brings it back; a new call, or a /roll a bit later, starts the next one.
local S = { phase = "idle", late = {}, finished = {} }
-- S.mine      you called this round
-- S.caller    who did, if not you
-- S.free      nobody called it: it started from a /roll; S.lastRoll = when the last roll came in
-- S.plus      +1 counts for this round (set when it starts, so switching it mid-roll waits for the next item)
-- S.selected  the row picked to award instead of the top roll
-- S.late      [name] = { roll, kind } rolled after it closed
-- S.result    { name, roll, kind, text } once done; S.undo = what Re-roll takes back
-- S.finished  [itemID] = time it was last awarded
local rolls, passes = {}, {} -- [name] = roll / true
local rerolls, ignored = {}, {} -- [name] = later roll (not counted) / "54 (1-50)" (wrong range)
local rollType = {}             -- [name] = "MS" / "OS"
local tieOnly                   -- set of names during a tie re-roll; nil otherwise
local srOnly                    -- soft reserved item: list of its reservers; nil otherwise
local roundItem                 -- item link the current round is for, if any
local roundLoot                 -- it came from the open loot window
local windowToken, windowEnd, windowSecs = 0, nil, 20
local manualOpen = false
local frame, status, hint, btnMain, btnRules, itemRow
local RefreshLoot, OnWinner, UndoWinner -- loot list (master looter), set further down

local function Running() return S.phase == "open" or S.phase == "closed" end
local function Reserved(name)
    for _, n in ipairs(srOnly or {}) do if SamePerson(n, name, true) then return true end end
    return false
end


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
    return (list and #list > 0) and list or nil -- names as softres.it has them: compare with SamePerson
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
        id, name = tonumber(id), Norm(name)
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

-- A chat line holds 255 characters: cut a longer one at the last space that isn't inside an item link.
-- The rest goes out right behind it.
local SendGroup
do
local function SplitLong(msg)
    local cut, depth, i = nil, 0, 1
    while i <= 255 do
        local two = msg:sub(i, i + 1)
        if two == "|H" then depth = 1 elseif two == "|r" then depth = 0 end
        if depth == 0 and msg:sub(i, i) == " " then cut = i end
        i = i + 1
    end
    cut = cut or 255
    return msg:sub(1, cut - 1), msg:sub(cut + 1)
end

-- Sends to the group, or prints to you when solo. wantWarning = use raid warning when allowed.
SendGroup = function(msg, wantWarning)
    local ch = GroupChannel()
    if not ch then Say(msg) return end
    if wantWarning and ch == "RAID" and (IsLeader() or IsAssistant()) then ch = "RAID_WARNING" end
    if #msg > 255 then
        local a, b = SplitLong(msg)
        SendGroup(a, wantWarning)
        SendGroup(b, wantWarning)
        return
    end
    if ChatLocked() then
        pendingChat[#pendingChat + 1] = { msg = msg, channel = ch }
        Say("Chat is locked mid-fight; this goes out when it ends: " .. msg)
        if not chatTicker and C_Timer.NewTicker then chatTicker = C_Timer.NewTicker(2, FlushChat) end
        return
    end
    RawSend(msg, ch)
end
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

-- class color for someone in your group (white when unknown or locked mid-fight)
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
local peers, claim, helloQueued = {}, nil, false -- peers[name] = may announce (bool)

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
    local sure
    text = PlainV(text)
    from, sure = Canon(PlainV(from))
    if type(text) ~= "string" or not from or not sure or from == MyName() then return end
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
    if S.mine then return true end
    if not CanAnnounce() then return false end
    local me = MyName()
    -- someone else's copy called this very round (the claim comes just before their line in chat)
    if claim and claim.t >= (S.started or 0) - 5 and claim.id == (ItemID(roundItem) or 0) then return false end
    if not me then return true end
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
        local left = max(0, windowEnd - GetTime())
        bar.fill:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.5)
        w = (BAR_W - 2) * min(1, left / windowSecs)
        bar.text:SetText(format("|cFFFFD100Rolls close in %ds|r", ceil(left)))
    elseif S.phase == "open" then
        bar.fill:SetColorTexture(0.31, 0.84, 0.42, 0.4)
        w = (BAR_W - 2) * (lastNeed > 0 and min(1, lastResp / lastNeed) or 0)
        bar.text:SetText(format("Responded  |cFFFFFFFF%d|r |cFF777777/|r %d", lastResp, lastNeed))
    elseif S.phase == "closed" then
        bar.fill:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.18)
        w = BAR_W - 2
        bar.text:SetText("|cFFFFD100Rolls closed|r  -  " .. (CanAnnounce() and "waiting for your award" or "waiting for the award"))
    elseif S.phase == "done" then
        bar.fill:SetColorTexture(0.31, 0.84, 0.42, 0.22)
        w = BAR_W - 2
        bar.text:SetText(S.result and S.result.text or "Done")
    else
        w = 0
        bar.text:SetText("|cFF9A9A9ANo roll running|r")
    end
    bar.fill:SetWidth(max(1, w))
    bar.fill:SetShown(w >= 1)

    if IsInRaid() and not CanAnnounce() then
        hint:SetText("|cFF9A9A9ARaid: the leader, assistants and master looter award.|r")
    elseif Running() and S.caller then
        hint:SetText("|cFF9A9A9ACalled by|r " .. S.caller)
    elseif CanAnnounce() and IsInRaid() and S.phase == "closed" and next(rolls) then
        hint:SetText("|cFF9A9A9AClick a row to give it to someone else.|r")
    elseif DB.history and DB.history[1] and not Running() then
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
        for i, n in ipairs(srOnly or {}) do sr[i] = n end
        sort(sr)
        itemRow.sub:SetText(S.phase == "done" and "|cFF9A9A9AAwarded|r"
            or tieOnly and "|cFFFFD100Tie re-roll|r"
            or (#sr > 0 and ("|cFF8FB8FFSoft res:|r " .. table.concat(sr, ", ")))
            or (DB.msOs and format("MS /roll  -  OS /roll %d  -  or pass", OsMax()) or "Rolling now  -  /roll or type pass"))
    else
        itemRow.icon:Hide()
        itemRow.plus:Show()
        SetBorder(itemRow.iconEdges, C.line)
        itemRow.text:SetText(Running() and "Rolling, no item set" or "|cFF9A9A9ANo item|r")
        itemRow.sub:SetText("Drop or alt-click an item to call a roll")
    end
    if RefreshLoot then RefreshLoot() end
end

--------------------------------------------------------------------------------
-- Raid night: +1 counts and attendance. A gap of 4 hours starts a new night.
--------------------------------------------------------------------------------
local NIGHT_GAP = 4 * 3600
local TouchNight, OnBossPull, OnBossEnd
do

TouchNight = function()
    if not IsInRaid() then return end
    local now = time()
    if now - (DB.nightLast or 0) > NIGHT_GAP then DB.wins = {} end
    DB.nightLast = now
end

local function InRaidInstance()
    if not (IsInRaid() and IsInInstance) then return false end
    local _, kind = IsInInstance()
    return kind == "raid"
end

-- who is here and online, added to a pull as "1,4,7" (places in the night's name list, to keep the file small)
local function MarkPresent(night, pull)
    local index, here = {}, {}
    for i, n in ipairs(night.names) do index[n] = i end
    for id in (pull.who or ""):gmatch("%d+") do here[tonumber(id)] = true end
    ScanRoster()
    for _, m in ipairs(roster) do
        if Connected(m.unit) then
            if not index[m.name] then
                night.names[#night.names + 1] = m.name
                index[m.name] = #night.names
            end
            here[index[m.name]] = true
        end
    end
    local ids = {}
    for id in pairs(here) do ids[#ids + 1] = id end
    sort(ids)
    pull.who = table.concat(ids, ",")
end

OnBossPull = function(id, boss)
    if not InRaidInstance() then return end
    TouchNight()
    DB.nights = DB.nights or {}
    local now, night = time(), DB.nights[1]
    if not night or now - (night.last or night.start) > NIGHT_GAP then
        night = { start = now, zone = GetInstanceInfo and PlainV((GetInstanceInfo())) or nil, names = {}, pulls = {} }
        table.insert(DB.nights, 1, night)
        while #DB.nights > 40 do table.remove(DB.nights) end
    end
    night.last = now
    local pull = { t = now, id = id, boss = boss or "Boss" }
    night.pulls[#night.pulls + 1] = pull
    MarkPresent(night, pull)
    return pull
end

OnBossEnd = function(id, boss, success)
    if not InRaidInstance() then return end
    local night = DB.nights and DB.nights[1]
    local pull = night and night.pulls[#night.pulls]
    if not pull or pull.over or pull.id ~= id or time() - pull.t > 3600 then
        pull = OnBossPull(id, boss) -- logged in or reloaded mid-fight
        night = DB.nights[1]
    end
    pull.over = true
    pull.kill = (success == 1 or success == true) or nil
    night.last = time()
    MarkPresent(night, pull)
end
end

local function Wins(name) return DB.wins and DB.wins[name] or 0 end

--------------------------------------------------------------------------------
-- Standing: main spec first, then (+1 on) fewest main spec wins tonight, then the highest roll
--------------------------------------------------------------------------------
local function Better(a, b) -- nil when they are level
    if a.kind ~= b.kind then return a.kind == "MS" end
    if S.plus and a.kind == "MS" and a.wins ~= b.wins then return a.wins < b.wins end
    if a.roll ~= b.roll then return a.roll > b.roll end
end

local function Standing()
    local list = {}
    for name, roll in pairs(rolls) do
        list[#list + 1] = { name = name, roll = roll, kind = rollType[name] or "MS", wins = Wins(name) }
    end
    sort(list, function(a, b)
        local r = Better(a, b)
        if r == nil then return a.name < b.name end
        return r
    end)
    local top = 0
    for i, e in ipairs(list) do
        if i > 1 and Better(list[1], e) ~= nil then break end
        top = i
    end
    return list, top -- top = how many share first place
end

--------------------------------------------------------------------------------
-- Rows
--------------------------------------------------------------------------------
-- click a row while a raid roll waits for the award: that person gets it instead of the top roll
local function CanPick() return Running() and IsInRaid() and CanAnnounce() end

StaticPopupDialogs["CYSUI_RT_WINS"] = {
    text = "Main spec wins tonight for %s:",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL,
    hasEditBox = true,
    OnShow = function(self, data)
        local eb = self.GetEditBox and self:GetEditBox() or self.editBox or self.EditBox
        data = data or self.data
        if eb then eb:SetNumeric(true); eb:SetText(tostring(Wins(data))); eb:HighlightText() end
    end,
    OnAccept = function(self, data)
        local eb = self.GetEditBox and self:GetEditBox() or self.editBox or self.EditBox
        local n = eb and tonumber(eb:GetText())
        if n and data then RT.SetWins(data, n) end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

local function NewRow(i)
    local r = CreateFrame("Button", nil, frame.content)
    r:SetSize(ROW_W, ROW_H)
    local base = Texture(r, "BACKGROUND", C.dark, 0.55)
    base:SetAllPoints()
    r.bar = r:CreateTexture(nil, "BORDER")
    r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT")
    r.mark = Texture(r, "ARTWORK", C.accent)
    r.mark:SetPoint("TOPLEFT"); r.mark:SetPoint("BOTTOMLEFT"); r.mark:SetWidth(2)
    r.hover = Texture(r, "BORDER", { 1, 1, 1 }, 0.06)
    r.hover:SetAllPoints()
    r.hover:Hide()
    r.rank = Text(r, 11, C.dim, "CENTER")
    r.rank:SetPoint("LEFT", 4, 0); r.rank:SetWidth(14)
    r.name = Text(r, 12, C.text)
    r.name:SetPoint("LEFT", 22, 0)
    r.note = Text(r, 10, C.dim)
    r.note:SetPoint("LEFT", r.name, "RIGHT", 6, 0)
    r.note:SetPoint("RIGHT", -78, 0)
    r.note:SetWordWrap(false)
    r.roll = Text(r, 14, C.text, "RIGHT")
    r.roll:SetPoint("RIGHT", -8, 0)
    -- roll type tag (MS / OS / SR)
    r.pill = r:CreateTexture(nil, "ARTWORK")
    r.pill:SetSize(26, 15)
    r.pill:SetPoint("RIGHT", -48, 0)
    r.kind = Text(r, 10, C.text, "CENTER")
    r.kind:SetPoint("CENTER", r.pill, "CENTER", 0, 0)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", function(s, button)
        if button == "RightButton" then
            if IsInRaid() and CanAnnounce() then StaticPopup_Show("CYSUI_RT_WINS", s.who, nil, s.who) end
        elseif CanPick() then
            S.selected = S.selected ~= s.who and s.who or nil
            RT.Refresh()
        end
    end)
    r:SetScript("OnEnter", function(s)
        if not (IsInRaid() and CanAnnounce()) then return end
        s.hover:Show()
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetText(s.who)
        GameTooltip:AddLine(format("Main spec wins tonight: %d", Wins(s.who)), 1, 1, 1)
        if CanPick() then GameTooltip:AddLine("Click: pick them for the award.", 1, 0.82, 0, true) end
        GameTooltip:AddLine("Right-click: correct their wins.", 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(s) s.hover:Hide(); GameTooltip:Hide() end)
    frame.rows[i] = r
    return r
end

local Announce, CloseRolls -- forward declarations

-- what the big button does right now: label, usable, highlighted
local function MainAction(list, top)
    local ok, raid = CanAnnounce(), IsInRaid()
    if S.phase == "idle" then return "Start Roll", ok, false end
    if S.phase == "done" then return "Re-roll", ok, false end
    if S.phase == "open" then
        if raid and not next(rolls) then return "Close Rolls", ok, false end
        if raid and ok and S.selected then return "Award " .. (#S.selected > 18 and ShortName(S.selected) or S.selected), true, true end
        return "Announce Winner", ok, true
    end
    if not ok then return "Waiting", false, false end
    local pick = S.selected
    if not pick and top == 1 then return "Announce Winner", true, true end
    if pick then return "Award " .. (#pick > 18 and ShortName(pick) or pick), true, true end
    if top > 1 then return "Re-roll the Tie", true, true end
    if roundItem and DB.disenchanter then return "Disenchant", true, true end
    return "Roll Again", true, false
end

local function Refresh()
    if not frame then return end
    ScanRoster()

    local list, top = Standing()
    local counted = #list
    local lateList = {}
    for name, l in pairs(S.late) do
        if not rolls[name] then lateList[#lateList + 1] = { name = name, roll = l.roll, kind = l.kind, late = true } end
    end
    sort(lateList, function(a, b) if a.roll ~= b.roll then return a.roll > b.roll end return a.name < b.name end)
    for _, e in ipairs(lateList) do list[#list + 1] = e end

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
    -- +1 is a raid rule: the switch is only there in a raid
    local showPlus = IsInRaid() and true or false
    frame.plus:SetShown(showPlus)
    frame.plus:SetActive(CanAnnounce())
    if frame.plus.on ~= (DB.plusOn and true or false) then frame.plus:Refresh() end
    frame.count:ClearAllPoints()
    if showPlus then frame.count:SetPoint("RIGHT", frame.plus, "LEFT", -12, 0)
    else frame.count:SetPoint("TOPRIGHT", -14, -126) end
    frame.count:SetText(counted > 0 and tostring(counted) or "")

    local won = S.phase == "done" and S.result and S.result.name
    local lead = won or S.selected
    local y = 0
    for i, e in ipairs(list) do
        local r = frame.rows[i] or NewRow(i)
        r.who = e.name
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -y)
        y = y + ROW_H + 2
        local cr, cg, cb = ClassRGB(e.name)
        local win
        if lead then win = e.name == lead else win = i <= top and S.phase ~= "done" end
        r.bar:SetWidth(max(2, ROW_W * min(e.roll, 100) / 100))
        r.mark:SetShown(win)
        if win then
            r.bar:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.2)
            r.roll:SetTextColor(C.accent[1], C.accent[2], C.accent[3])
        elseif e.late then
            r.bar:SetColorTexture(0.5, 0.5, 0.5, 0.08)
            r.roll:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
        else
            r.bar:SetColorTexture(cr, cg, cb, 0.13)
            r.roll:SetTextColor(C.text[1], C.text[2], C.text[3])
        end
        r.rank:SetText(e.late and "-" or i)
        r.name:SetText(e.name)
        if e.late and not win then r.name:SetTextColor(C.dim[1], C.dim[2], C.dim[3]) else r.name:SetTextColor(cr, cg, cb) end
        local k = srOnly and "SR" or e.kind
        local kc, showKind = KIND_RGB[k] or KIND_RGB.MS, (DB.msOs or srOnly) and not e.late and true or false
        r.pill:SetColorTexture(kc[1], kc[2], kc[3], 0.18)
        r.kind:SetText(k)
        r.kind:SetTextColor(kc[1], kc[2], kc[3])
        r.pill:SetShown(showKind)
        r.kind:SetShown(showKind)
        local notes = {}
        if S.plus and Wins(e.name) > 0 then notes[#notes + 1] = format("|cFFFFD100+%d|r", Wins(e.name)) end
        if e.name == won then notes[#notes + 1] = "|cFFFFD100won|r" end
        if e.late then notes[#notes + 1] = "too late" end
        if rerolls[e.name] then notes[#notes + 1] = format("re-roll %d", rerolls[e.name]) end
        r.note:SetText(table.concat(notes, "  "))
        r.roll:SetText(e.roll)
        r:Show()
    end
    for i = #list + 1, #frame.rows do frame.rows[i]:Hide() end
    frame.empty:SetShown(#list == 0)
    frame.empty:SetText(S.phase == "open" and "No rolls yet  -  type /roll or pass" or S.phase == "closed" and "Nobody rolled"
        or S.phase == "done" and "" or "No rolls yet  -  type /roll or pass")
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

    local responded = counted + #passed
    local need = tieOnly and Count(tieOnly) or (srOnly and #srOnly) or GroupSize()
    lastResp, lastNeed = responded, need
    local label, usable, primary = MainAction(list, top)
    btnMain:SetLabel(label)
    btnMain:SetActive(usable)
    btnMain:SetPrimary(primary)
    btnRules:SetActive(CanAnnounce())
    ShowItem()
    UpdateHint()

    -- everyone answered: no need to wait for the timer
    if S.phase == "open" and (need >= 2 or (srOnly and need >= 1)) and responded >= need then
        if IsInRaid() then
            if DB.raidAutoAnnounce then CloseRolls(true) end
        else
            Announce(true)
        end
    end
end
RT.Refresh = Refresh

function RT.SetWins(name, n)
    DB.wins = DB.wins or {}
    DB.wins[name] = n > 0 and n or nil
    Say(format("%s: %d main spec wins tonight.", name, n))
    Refresh()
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
-- Roll timer (raids): closes the rolls, the award waits for your click
--------------------------------------------------------------------------------
local function CancelWindow()
    windowToken = windowToken + 1
    windowEnd = nil
    if frame then frame:SetScript("OnUpdate", nil) end
end

local function StartWindow(seconds)
    CancelWindow()
    seconds = seconds or max(5, DB.raidWindow or 20)
    local token = windowToken
    windowEnd, windowSecs = GetTime() + seconds, seconds
    local acc = 0
    frame:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc >= 0.25 then acc = 0; UpdateHint() end
    end)
    C_Timer.After(seconds, function()
        if token == windowToken and S.phase == "open" then CloseRolls() end
    end)
    -- count the last seconds down in chat (skipped while chat is locked: a late countdown is useless)
    if DB.countdown and S.mine and CanAnnounce() then
        for _, s in ipairs({ 5, 3, 2, 1 }) do
            if seconds > s then
                C_Timer.After(seconds - s, function()
                    if token == windowToken and S.phase == "open" and not ChatLocked() then
                        SendGroup(s == 5 and "Rolls close in 5" or tostring(s), DB.startChannel == "RAID_WARNING")
                    end
                end)
            end
        end
    end
end

-- quiet: everyone answered, so there is nothing to tell them
CloseRolls = function(quiet)
    if S.phase ~= "open" then return end
    S.phase, S.selected = "closed", nil
    CancelWindow()
    if S.mine and not quiet and not ChatLocked() then SendGroup("[Cys's Roll Tracker] Rolls are closed.") end
    RequestRefresh()
end

local function WipeRolls()
    rolls, passes, rerolls, ignored, rollType = {}, {}, {}, {}, {}
    S.late, S.selected, S.result, S.undo = {}, nil, nil, nil
    tieOnly = nil
    CancelWindow()
end

-- back to nothing running
local function ClearRound()
    WipeRolls()
    S.phase, S.mine, S.caller, S.plus, S.free, S.lastRoll = "idle", false, nil, false, nil, nil
    roundItem, roundLoot, srOnly = nil, nil, nil
    ShowItem()
    RequestRefresh()
end

local function EndRound(result)
    CancelWindow()
    S.phase, S.selected, S.result, S.doneAt = "done", nil, result, GetTime()
    local id = ItemID(roundItem)
    if id then S.finished[id] = GetTime() end
    RequestRefresh()
end

local function AddHistory(name, roll, kind, link)
    DB.history = DB.history or {}
    local h = { name = name, roll = roll, item = link, t = time(), kind = kind }
    table.insert(DB.history, 1, h)
    while #DB.history > 100 do table.remove(DB.history) end
    return h
end

-- The round has a winner: history, +1 count, and (when you hold the item) the give / trade list
local function FinishAward(name, roll, kind, holder)
    local link, fromLoot = roundItem, roundLoot
    TouchNight()
    local counts = kind == "MS" and IsInRaid()
    if counts then
        DB.wins = DB.wins or {}
        DB.wins[name] = Wins(name) + 1
    end
    local text = kind == "DE" and format("Goes to %s to disenchant", name)
        or roll > 0 and format("Won by %s with %d", name, roll) or format("Soft reserved by %s", name)
    EndRound({ name = name, roll = roll, kind = kind, text = text })
    S.undo = { name = name, link = link, counts = counts, h = AddHistory(name, roll, kind, link) }
    if holder and OnWinner then OnWinner(name, link, fromLoot) end
end

-- Re-roll: the last award no longer stands (unless the item was already handed over)
local function UndoAward()
    local u = S.undo
    S.undo = nil
    if not u or u.h.how then return end
    u.h.how = "re-rolled"
    if u.counts and DB.wins and DB.wins[u.name] then
        DB.wins[u.name] = DB.wins[u.name] > 1 and DB.wins[u.name] - 1 or nil
    end
    if u.link and UndoWinner then UndoWinner(u.name, u.link) end
end

-- New round, for an item or (link = nil) for whatever is being rolled on.
-- announce = you started it by hand, so call it in group chat.
-- o: again (Re-roll), mine (you typed the call yourself), caller, secs (their timer), plus (their +1 setting)
local function StartRound(link, announce, o)
    o = o or {}
    local grouped = IsInGroup and IsInGroup()
    if announce and IsInRaid() and not CanAnnounce() then
        Say("In a raid only the leader, an assistant or the master looter can call a roll.")
        return false
    end
    if o.again then UndoAward() end
    ClearRound()
    ScanRoster()
    TouchNight()
    S.phase, S.started = "open", GetTime()
    roundItem = link
    S.mine = (announce or o.mine) and true or false
    S.caller = not S.mine and o.caller or nil
    if o.plus ~= nil then S.plus = o.plus else S.plus = (DB.plusOn and IsInRaid()) and true or false end
    local res = Reservers(link)
    if res then srOnly, S.plus = res, false end -- a soft res roll has its own rule
    if frame and not frame:IsShown() and (not IsInRaid() or CanAnnounce()) and (grouped or announce) then frame:Show() end
    if grouped and S.mine then
        SendAddon("C:" .. (ItemID(link) or 0)) -- other Cys's UI copies leave this round's announcing to you
        if announce and res and #res == 1 then
            -- one reserver: no roll needed
            local who = Canon(res[1])
            SendGroup(format("[Cys's Roll Tracker] %s is soft reserved by %s - it's theirs!", link, who),
                DB.startChannel == "RAID_WARNING")
            FinishAward(who, 0, "SR", true)
            return true
        end
        local timed = IsInRaid() and DB.raidAutoAnnounce
        if announce then
            local how = DB.msOs and format("/roll for MS, /roll %d for OS", OsMax()) or "/roll or type pass"
            if S.plus then how = how .. ", +1 on" end
            if res then how = "soft reserved: only " .. NameList(res, 90) .. " /roll" end
            SendGroup(format("[Cys's Roll Tracker] %s - %s%s",
                link and ((o.again and "Roll again for " or "Roll for ") .. link) or "Roll now", how,
                timed and format(" (%ds)", max(5, DB.raidWindow or 20)) or ""), DB.startChannel == "RAID_WARNING")
        end
        if timed then StartWindow() end -- runs from the call, not from the first roll
    elseif o.secs and IsInRaid() then
        StartWindow(o.secs)
    end
    RequestRefresh()
    return true
end

-- Starting a round by hand (alt-click, drop, loot list, /crt start): don't wipe one that is still going
local function TryStartRound(link)
    if S.phase == "closed" or (S.phase == "open" and (next(rolls) or windowEnd)) then
        Say(format("Still rolling for %s: award it or press Clear first.", roundItem or "the last item"))
        return false
    end
    return StartRound(link, true)
end

--------------------------------------------------------------------------------
-- Announcing
--------------------------------------------------------------------------------
-- only the people sharing first place roll again, for the same item
local function BeginTie(names, secs)
    WipeRolls()
    S.phase = "open"
    tieOnly = {}
    for _, n in ipairs(names) do tieOnly[n] = true end
    if secs then StartWindow(secs) end
    RequestRefresh()
end

local function RollWords(kind)
    if srOnly then return "a soft res roll of" end
    if not DB.msOs then return "a roll of" end
    return kind == "OS" and "an OS roll of" or "an MS roll of"
end

local function AwardTo(name, out, prefix)
    local l = S.late[name]
    local roll, kind = rolls[name] or l.roll, rolls[name] and rollType[name] or l and l.kind or "MS"
    out(format("%s Winner%s: %s with %s %d!", prefix, roundItem and (" of " .. roundItem) or "", name, RollWords(kind), roll))
    FinishAward(name, roll, srOnly and "SR" or kind, S.mine or (IsInRaid() and IsMasterLooter()))
end

local function CallTie(list, top, out, prefix)
    local names = {}
    for i = 1, top do names[i] = list[i].name end
    local secs = IsInRaid() and DB.raidAutoAnnounce and max(5, DB.raidWindow or 20) or nil
    out(format("%s TIE at %d%s%s between %s! Only you re-roll!%s", prefix, list[1].roll,
        DB.msOs and not srOnly and (" " .. list[1].kind) or "", roundItem and (" for " .. roundItem) or "",
        NameList(names, 80), secs and format(" (%ds)", secs) or ""))
    BeginTie(names, secs)
end

local function GiveToDisenchanter(prefix)
    local de = Canon(DB.disenchanter)
    SendGroup(format("%s Nobody rolled on %s - it goes to %s to disenchant.", prefix, roundItem, de))
    FinishAward(de, 0, "DE", true)
end

-- Raids: one press closes the rolls and announces the top one (or the row you picked). Parties: announced as soon as everyone answered.
Announce = function(isAuto)
    if not Running() then
        if not isAuto then Say("No roll is running.") end
        return
    end
    local prefix = isAuto and "[Cys's Roll Tracker - Auto]" or "[Cys's Roll Tracker]"
    local list, top = Standing()
    if IsInRaid() then
        if not CanAnnounce() then
            if not isAuto then Say("In a raid only the leader, an assistant or the master looter can announce.") end
            return
        end
        if S.phase == "open" then
            local pick = S.selected
            CloseRolls(next(rolls) ~= nil) -- with rolls in, the winner line says it all
            if not next(rolls) then return end
            S.selected = pick
        end
        if S.selected then AwardTo(S.selected, SendGroup, prefix)
        elseif top > 1 then CallTie(list, top, SendGroup, prefix)
        elseif top == 1 then AwardTo(list[1].name, SendGroup, prefix)
        elseif roundItem and DB.disenchanter then GiveToDisenchanter(prefix)
        else StartRound(roundItem, true, { again = true }) end
        return
    end
    -- another Cys's UI copy announces this round: do the same bookkeeping without chat
    local out = SendGroup
    if isAuto and not IsDesignated() then out = function() end end
    if top > 1 then CallTie(list, top, out, prefix)
    elseif top == 1 then AwardTo(list[1].name, out, prefix)
    elseif roundItem and S.mine and DB.disenchanter then GiveToDisenchanter(prefix)
    elseif isAuto then EndRound({ text = "Everyone passed" })
    else SendGroup(prefix .. " No rolls recorded.") end
end

local function MainClick()
    if S.phase == "idle" then StartRound(nil, true)
    elseif S.phase == "done" and GetTime() - (S.doneAt or 0) < 1.5 then return -- a double click on Announce Winner isn't a Re-roll
    elseif S.phase == "done" then StartRound(roundItem, true, { again = true })
    else Announce(false) end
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
    local plus = (DB.plusOn and IsInRaid()) and " +1 is on: main spec winners go behind people who haven't won tonight." or ""
    if DB.msOs then
        SendGroup(format("[Cys's Roll Tracker] /roll for main spec, /roll %d for off spec, or type pass. MS beats OS. First roll counts.%s", OsMax(), plus))
    else
        SendGroup("[Cys's Roll Tracker] Type /roll for loot, or pass in chat. First roll counts, 1-100 only." .. plus)
    end
end

--------------------------------------------------------------------------------
-- Window visibility
--------------------------------------------------------------------------------
-- The window opens when a round starts or someone rolls in one (raids: only for people who can announce, so 40
-- players don't all get a popup); anyone can open it by hand with /crt. Group changes never open it.
local function CheckGroupStatus()
    if not frame then return end
    ScanRoster()
    local size = GetNumGroupMembers and GetNumGroupMembers() or 0
    if size >= 2 then
        if IsInRaid() and not CanAnnounce() and not manualOpen then frame:Hide() end
        QueueHello() -- joined, roster or rank changed: tell other Cys's UI copies
    else
        manualOpen = false
        wipe(peers); claim = nil
        if S.phase ~= "idle" then ClearRound() end
        frame:Hide()
    end
    RequestRefresh()
end

local function OnActivity()
    local inGroup = (GetNumGroupMembers and GetNumGroupMembers() or 0) >= 2
    if inGroup and frame and not frame:IsShown() and (not IsInRaid() or CanAnnounce() or manualOpen) then frame:Show() end
    RequestRefresh()
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
-- Is there a round for this roll or pass? One with no item called starts by itself, but not in the moments after an
-- award: that roll belongs to the item that just went. In a raid only a roll starts one (somebody's "p" doesn't), it
-- says nothing in chat and has no timer, and one nobody touched for 2 minutes makes room for the next.
local function RoundFor(isPass)
    local now, raid = GetTime(), IsInRaid()
    local stale = raid and S.free and Running() and now - (S.lastRoll or now) > 120
    if not stale then
        if S.phase == "open" then return "open" end
        local since = S.phase == "done" and now - (S.doneAt or 0) or nil
        if S.phase == "closed" or (since and since < (not roundItem and 10 or raid and 20 or 30)) then return "late" end
    end
    if raid and isPass then return nil end
    ClearRound()
    S.phase, S.started, S.free = "open", now, true
    S.plus = (raid and DB.plusOn) and true or false
    return "open"
end

local OnSystemMessage, OnGroupChat
do
OnSystemMessage = function(msg)
    if type(msg) ~= "string" then return end
    local name, roll, lo, hi = msg:match(ROLL_PATTERN)
    if not name then return end
    name, roll, lo, hi = Canon(name), tonumber(roll), tonumber(lo), tonumber(hi)
    local state = name and RoundFor()
    if not state then return end
    S.lastRoll = GetTime()
    if tieOnly and not tieOnly[name] then return end -- tie re-roll: only the tied players count
    if rolls[name] then -- first roll counts
        if state == "open" then rerolls[name] = roll; RequestRefresh() end
        return
    end
    local kind
    if lo == 1 and hi == 100 then kind = "MS"
    elseif DB.msOs and lo == 1 and hi == OsMax() then kind = srOnly and "MS" or "OS" end -- reservers all compete
    if srOnly and not Reserved(name) then -- soft reserved: only the reservers count
        ignored[name] = format("%d (no reserve)", roll)
    elseif not kind then
        ignored[name] = format("%d (%d-%d)", roll, lo or 0, hi or 0)
    elseif state == "late" then
        if not S.late[name] then S.late[name] = { roll = roll, kind = kind } end
    else
        rolls[name], rollType[name] = roll, kind
        ignored[name], passes[name] = nil, nil -- rolling overrides an earlier pass
        OnActivity()
        return
    end
    RequestRefresh()
end

-- [link] in a line -> nothing, everything else in lower case with single spaces around the words
local function PlainWords(msg)
    msg = msg:gsub("|c[^|]*|Hitem:.-|h.-|h|r", " "):gsub("|Hitem:.-|h.-|h", " ")
    return " " .. msg:lower():gsub("[^%w/]+", " ") .. " "
end
local START_WORDS = { "roll", "rolls", "rolling", "/roll", "/rnd", "ms", "os", "mainspec", "offspec", "main spec", "off spec", "need", "start" }
local AWARD_WORDS = { "award", "awarded", "awards", "awarding", "winner", "winners", "won", "wins", "grats", "gratz", "gz", "congrats",
                      "congratulations", "goes to", "given to", "rolled", "disenchant", "disenchanted" }
local function HasWord(words, list)
    for _, w in ipairs(list) do if words:find(" " .. w .. " ", 1, true) then return true end end
    return false
end

local function SameRound(link) return (not link and not roundItem) or SameItem(link, roundItem) end

-- a line from another Cys's UI copy: follow what it says
local function OnTrackerLine(text, from)
    local link = FindItemLink(text)
    local bare = text:gsub("|c[^|]*|Hitem:.-|h.-|h|r", "ITEM"):gsub("|Hitem:.-|h.-|h", "ITEM")
    local secs = tonumber(bare:match("%((%d+)s%)"))
    if bare:find("^Roll for ITEM") or bare:find("^Roll again for ITEM") or bare:find("^Roll now") then
        if S.mine and Running() then return end
        local again = bare:find("^Roll again") and S.phase == "done" and SameRound(link)
        StartRound(link, false, { caller = from, secs = secs, again = again, plus = bare:find("+1 on", 1, true) and true or false })
        return
    end
    local theirs = bare:match("reserved by (.+) %- it's theirs")
    if theirs and link then
        if S.mine and Running() then return end
        StartRound(link, false, { caller = from })
        FinishAward((Canon(theirs)), 0, "SR", false)
        return
    end
    if not Running() or S.mine then return end
    if bare:find("^Rolls are closed") then CloseRolls(true) return end
    if not SameRound(link) then return end
    if bare:find("^TIE at") then
        local list, top = Standing()
        if top > 1 then
            local names = {}
            for i = 1, top do names[i] = list[i].name end
            BeginTie(names, IsInRaid() and secs or nil)
        end
        return
    end
    local who, words, roll = bare:match("^Winner[^:]*: (.-) with (.-) (%d+)!")
    if who then
        FinishAward((Canon(who)), tonumber(roll), words:find("soft res") and "SR" or words:find("OS") and "OS" or "MS", false)
        return
    end
    who = bare:match("goes to (.+) to disenchant")
    if who then FinishAward((Canon(who)), 0, "DE", false) end
end

OnGroupChat = function(event, msg, sender, guid)
    if type(msg) ~= "string" then return end
    local name, sure = Canon(sender, guid)
    if not name then return end
    local me = name == MyName()
    local inRaidChat = IsInRaid() and event:find("RAID") and true or false
    local own = msg:match("^%[Cys's Roll Tracker[^%]]*%]%s*(.*)$")
    local link = FindItemLink(msg)
    local mayCall = not IsInRaid() or event == "CHAT_MSG_RAID_WARNING"
    if not mayCall and sure and (own or link) then
        local rank, isML = RaidRank(name)
        mayCall = rank >= 1 or isML
    end
    if own then -- our own lines never start or restart anything here
        if not me and mayCall then OnTrackerLine(own, name) end
        return
    end
    -- raid: a leader, assistant or the master looter calling an item ("roll [item]") starts a round. A link on its
    -- own doesn't, and lines about who got something (ours, a loot council addon's, a gz) never do.
    if link and inRaidChat and mayCall then
        local words = PlainWords(msg)
        if HasWord(words, AWARD_WORDS) then
            if Running() and not S.mine and SameItem(link, roundItem) then EndRound({ text = "Awarded by " .. name }) end
            return
        end
        if DB.leaderLinks and HasWord(words, START_WORDS) then
            if Running() and (S.mine or SameItem(link, roundItem)) then return end
            local id = ItemID(link)
            local done = id and S.finished[id]
            if done and GetTime() - done < 600 then
                if me then Say(format("%s was already awarded. Press Re-roll, or alt-click it for a second one.", link)) end
                return
            end
            StartRound(link, false, { caller = name, mine = me })
            return
        end
    end
    if tieOnly and not tieOnly[name] then return end
    if srOnly and not Reserved(name) then return end
    local clean = strtrim(msg):lower()
    if (clean == "pass" or clean == "p" or clean == "pass chest") and not rolls[name] and RoundFor(true) == "open" then
        passes[name] = true
        OnActivity()
    end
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
        if SamePerson(t.name, name) and SameItem(t.link, link) then table.remove(DB.trades, i) break end
    end
    for _, h in ipairs(DB.history or {}) do
        if SamePerson(h.name, name) and SameItem(h.item, link) and not h.how then h.how = how break end
    end
end

-- Re-roll: they don't get it after all
UndoWinner = function(name, link)
    for slot, w in pairs(lootWinners) do
        if w.name == name and SameItem(w.link, link) then lootWinners[slot] = nil break end
    end
    for i = #(DB.trades or {}), 1, -1 do -- the newest one is the award being taken back
        local t = DB.trades[i]
        if t.name == name and SameItem(t.link, link) then table.remove(DB.trades, i) break end
    end
    RefreshLoot()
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
    -- the full name decides; a first name alone only counts when one candidate has it
    local exact, near, nearCount = nil, nil, 0
    for i = 1, 40 do
        local cand = JoinName(GetMasterLootCandidate(slot, i))
        if cand then
            if cand:lower() == name:lower() then exact = i break end
            if (not cand:find(" ") or not name:find(" ")) and ShortName(cand):lower() == ShortName(name):lower() then
                near, nearCount = i, nearCount + 1
            end
        end
    end
    if not exact and nearCount == 1 then exact = near end
    if exact then
        giving[slot] = name
        GiveMasterLoot(slot, exact)
        return
    end
    if nearCount > 1 then
        Say(format("Several people here are called %s: give %s by hand.", ShortName(name), link))
        return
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
            de = Canon(de)
            SendGroup(format("[Cys's Roll Tracker] %s goes to %s to disenchant.", r.link, de))
            AddHistory(de, 0, "DE", r.link)
            OnWinner(de, r.link, true)
        elseif r.state == "roll" then
            if TryStartRound(r.link) and roundItem == r.link then roundLoot = true end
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
    lootPanel:SetFrameStrata(frame.cysInHome and "DIALOG" or "HIGH") -- over CysUI Home, not behind it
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
            r.btn:SetLabel(canGive and ("Give " .. ShortName(w.name)) or ShortName(w.name))
            r.btn:SetPrimary(true)
            r.btn:SetActive(true)
        elseif Running() and SameItem(roundItem, e.link) then
            r.state = "rolling"
            r.btn:SetLabel(S.phase == "closed" and "Award it" or "Rolling...")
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
    tradePartner = Canon(UnitFull("NPC"))
    if not tradePartner then return end
    PruneTrades()
    local due = {}
    for _, t in ipairs(DB.trades) do
        if SamePerson(t.name, tradePartner) then due[#due + 1] = t.link end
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
        if TryStartRound(link) and roundItem == link and SlotForLink(link) then roundLoot = true end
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
        if not name and UnitExists("target") and UnitIsPlayer("target") then name = UnitFull("target") end
        name = Norm(name)
        if not name then Say("Usage: /crt de <name>, or target them and type /crt de. /crt de clear removes it.") return end
        DB.disenchanter = Canon(name:sub(1, 1):upper() .. name:sub(2))
        Say("Disenchanter: " .. DB.disenchanter .. ". Items nobody rolls on go to them.")
    end
    if RefreshLoot then RefreshLoot() end
end

--------------------------------------------------------------------------------
-- Attendance: who was in the raid on each boss pull, per night
--------------------------------------------------------------------------------
local ToggleAttendance, PaintAttendance
do
local attBox
local attPick = 1 -- place in DB.nights, or "all"

local function NightLabel(night)
    local kills = 0
    for _, p in ipairs(night.pulls) do if p.kill then kills = kills + 1 end end
    return format("%s  %s  (%d %s, %d %s)", date("%m/%d", night.start), night.zone or "Raid",
        #night.pulls, #night.pulls == 1 and "pull" or "pulls", kills, kills == 1 and "kill" or "kills")
end

-- rows { name, here, total, nights, note } best attendance first; plus the totals
local function AttendanceRows(pick)
    local nights = DB.nights or {}
    local list = pick == "all" and nights or { nights[pick] }
    local by, rows, pulls = {}, {}, 0
    for _, night in ipairs(list) do
        local n = #night.pulls
        pulls = pulls + n
        local first, last, here = {}, {}, {}
        for i, p in ipairs(night.pulls) do
            for id in (p.who or ""):gmatch("%d+") do
                local name = night.names[tonumber(id)]
                if name then first[name] = first[name] or i; last[name] = i; here[name] = (here[name] or 0) + 1 end
            end
        end
        for name, count in pairs(here) do
            local r = by[name]
            if not r then r = { name = name, here = 0, nights = 0, note = "" }; by[name] = r; rows[#rows + 1] = r end
            r.here, r.nights = r.here + count, r.nights + 1
            if pick ~= "all" then
                local notes = {}
                if first[name] > 1 then notes[#notes + 1] = "late" end
                if last[name] < n then notes[#notes + 1] = "left early" end
                r.note = table.concat(notes, ", ")
            else
                r.note = format("%d of %d nights", r.nights, #list)
            end
        end
    end
    for _, r in ipairs(rows) do r.total = pulls; r.pct = pulls > 0 and floor(r.here / pulls * 100 + 0.5) or 0 end
    sort(rows, function(a, b)
        if a.here ~= b.here then return a.here > b.here end
        return a.name < b.name
    end)
    return rows, pulls
end

local function CopyAttendance()
    local rows = AttendanceRows(attPick)
    if #rows == 0 then Say("No attendance yet.") return end
    local lines = { "Player,Pulls here,Pulls,Percent," .. (attPick == "all" and "Nights" or "Note") }
    for _, r in ipairs(rows) do
        lines[#lines + 1] = format("%s,%d,%d,%d,%s", r.name, r.here, r.total, r.pct, (r.note:gsub(",", " /")))
    end
    CysUI:ShowCopyBox(table.concat(lines, "\n"))
end

local ATT_ROWS, ATT_H = 16, 21
PaintAttendance = function()
    local g = attBox
    if not (g and g:IsShown()) then return end
    if attPick ~= "all" and not (DB.nights and DB.nights[attPick]) then attPick = 1 end
    local rows = AttendanceRows(attPick)
    g.offset = max(0, min(g.offset or 0, #rows - ATT_ROWS))
    for i = 1, ATT_ROWS do
        local r, e = g.rows[i], rows[i + g.offset]
        r:SetShown(e and true or false)
        if e then
            r.name:SetText(e.name)
            r.name:SetTextColor(ClassRGB(e.name))
            r.note:SetText(e.note)
            r.pulls:SetText(format("%d / %d", e.here, e.total))
            r.pct:SetText(e.pct .. "%")
            local c = e.pct >= 90 and KIND_RGB.MS or e.pct >= 60 and C.accent or { 0.9, 0.4, 0.35 }
            r.pct:SetTextColor(c[1], c[2], c[3])
            r.bar:SetWidth(max(1, r:GetWidth() * e.pct / 100))
        end
    end
    g.empty:SetShown(#rows == 0)
    g.foot:SetText(#rows > 0 and format("%d players%s", #rows, #rows > ATT_ROWS and "  -  scroll for more" or "") or "")
    g.copy:SetActive(#rows > 0)
end

ToggleAttendance = function()
    if not attBox then
        local W = CysUI.W
        local g = CreateFrame("Frame", "CysRollTrackerAttendanceFrame", UIParent)
        attBox = g
        g:SetSize(420, 112 + ATT_ROWS * ATT_H + 44)
        g:SetPoint("CENTER")
        g:SetFrameStrata("DIALOG")
        g:SetClampedToScreen(true)
        g:SetMovable(true)
        g:EnableMouse(true)
        g:RegisterForDrag("LeftButton")
        g:SetScript("OnDragStart", g.StartMoving)
        g:SetScript("OnDragStop", g.StopMovingOrSizing)
        g:Hide()
        Texture(g, "BACKGROUND", C.bg, 0.97):SetAllPoints()
        Outline(g)
        local title = Text(g, 14, C.accent)
        title:SetPoint("TOPLEFT", 14, -12)
        title:SetText("Raid Attendance")
        local close = CreateFrame("Button", nil, g)
        close:SetSize(24, 24)
        close:SetPoint("TOPRIGHT", -6, -6)
        close.text = W.CloseGlyph(close, { 1, 1, 1 })
        close:SetScript("OnEnter", function(c) c.text:SetTextColor(1, 0.3, 0.3) end)
        close:SetScript("OnLeave", function(c) c.text:SetTextColor(1, 1, 1) end)
        close:SetScript("OnClick", function() g:Hide() end)
        g.pick = W.Dropdown(g, 392, function()
            local opts = {}
            for i, n in ipairs(DB.nights or {}) do opts[i] = { i, NightLabel(n) } end
            if #opts > 1 then table.insert(opts, 1, { "all", format("All nights (%d)", #opts) }) end
            if #opts == 0 then opts[1] = { 1, "No raid nights yet" } end
            return opts
        end, function() return attPick end, function(v) attPick = v; g.offset = 0; PaintAttendance() end)
        g.pick:SetPoint("TOPLEFT", 14, -42)
        local function Col(text, justify, point, x)
            local t = Text(g, 10, C.dim, justify)
            t:SetPoint(point, x, -78)
            t:SetText(text)
        end
        Col("PLAYER", "LEFT", "TOPLEFT", 22)
        Col("PULLS", "RIGHT", "TOPRIGHT", -76)
        Col("HERE", "RIGHT", "TOPRIGHT", -22)
        local rule = Texture(g, "BORDER", C.line)
        rule:SetPoint("TOPLEFT", 14, -94); rule:SetPoint("TOPRIGHT", -14, -94); edgeList[rule] = true; Px(rule, true)
        g.rows = {}
        for i = 1, ATT_ROWS do
            local r = CreateFrame("Frame", nil, g)
            r:SetSize(392, ATT_H - 2)
            r:SetPoint("TOPLEFT", 14, -100 - (i - 1) * ATT_H)
            Texture(r, "BACKGROUND", C.dark, 0.55):SetAllPoints()
            r.bar = Texture(r, "BORDER", C.accent, 0.08)
            r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT")
            r.name = Text(r, 12, C.text)
            r.name:SetPoint("LEFT", 8, 0)
            r.note = Text(r, 11, { 0.75, 0.75, 0.75 })
            r.note:SetPoint("LEFT", 170, 0)
            r.pulls = Text(r, 12, C.text, "RIGHT")
            r.pulls:SetPoint("RIGHT", -62, 0)
            r.pct = Text(r, 12, C.text, "RIGHT")
            r.pct:SetPoint("RIGHT", -8, 0)
            g.rows[i] = r
        end
        g.empty = Text(g, 12, C.text, "CENTER")
        g.empty:SetPoint("TOP", 0, -130)
        g.empty:SetWidth(340)
        g.empty:SetText("Nothing recorded yet. Every boss pull in a raid instance is saved here by itself.")
        g.foot = Text(g, 11, C.dim)
        g.foot:SetPoint("BOTTOMLEFT", 14, 18)
        g.copy = W.Button(g, 110, 24, "Copy as CSV", true)
        g.copy:SetPoint("BOTTOMRIGHT", -14, 12)
        g.copy:SetScript("OnClick", CopyAttendance)
        g:EnableMouseWheel(true)
        g:SetScript("OnMouseWheel", function(_, d) g.offset = (g.offset or 0) - d * 3; PaintAttendance() end)
        tinsert(UISpecialFrames, "CysRollTrackerAttendanceFrame")
    end
    if attBox:IsShown() then attBox:Hide() return end
    ScanRoster()
    attPick = 1
    attBox.offset = 0
    attBox:Show()
    if attBox.pick.Refresh then attBox.pick:Refresh() end
    PaintAttendance()
end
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
            "Alt-click an item (loot window, bags or a chat link), drop it on the window, or /crt start and shift-click it to call a roll. In a raid, a leader, assistant or master looter typing roll and an item link in raid chat starts a round too. A link on its own does not.",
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
            "Only the raid leader, assistants and master looter get the window automatically. Rolls close on a timer (set in /cui under Roll Tracker), then the top roll waits for Announce Winner; click another row to pick someone else. After that the round is over and late rolls are greyed out. The +1 switch puts tonight's main spec winners behind everyone else.",
            "",
            GOLD .. "Commands|r",
            "/crt - show or hide the window",
            "/crt start [item] - call a roll for an item",
            "/crt clear - clear the list",
            "/crt announce - close the rolls, then award (parties: announce now)",
            "/crt history - the last 10 winners",
            "/crt export - copy the award history",
            "/crt att - raid attendance",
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
    f.cysHide = { close } -- inside CysUI Home
    f.cysOnHome = function() C_Timer.After(0, RepixelEdges) end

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

    local attBtn = CreateFrame("Button", nil, header)
    attBtn:SetSize(20, 20)
    attBtn:SetPoint("RIGHT", histBtn, "LEFT", -2, 0)
    attBtn.icon = attBtn:CreateTexture(nil, "ARTWORK")
    attBtn.icon:SetSize(14, 14)
    attBtn.icon:SetPoint("CENTER")
    attBtn.icon:SetTexture("Interface\\Icons\\INV_Misc_GroupLooking")
    attBtn.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    attBtn.icon:SetAlpha(0.6)
    attBtn:SetScript("OnEnter", function(s)
        s.icon:SetAlpha(1)
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetText("Raid Attendance")
        GameTooltip:AddLine("Who was here on each boss pull, per night.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    attBtn:SetScript("OnLeave", function(s) s.icon:SetAlpha(0.6); GameTooltip:Hide() end)
    attBtn:SetScript("OnClick", ToggleAttendance)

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
    f.section:SetPoint("RIGHT", -110, 0)
    f.section:SetWordWrap(false)
    f.count = Text(f, 11, C.dim, "RIGHT")
    f.count:SetPoint("TOPRIGHT", -14, -126)
    -- +1 switch (raids): people who already won main spec tonight go behind those who haven't
    f.plus = W.Checkbox(f, "+1", function() return DB.plusOn end, function(on)
        DB.plusOn = on
        if Running() and S.plus ~= on and not srOnly then Say("+1 is " .. (on and "on" or "off") .. " from the next item.") end
    end)
    f.plus:SetWidth(54)
    f.plus:SetPoint("TOPRIGHT", -14, -123)
    f.plus:HookScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetText("+1")
        GameTooltip:AddLine("Main spec winners go behind people who haven't won tonight: fewest wins first, then the highest roll.", 1, 1, 1, true)
        GameTooltip:AddLine("Off spec, soft res and disenchants don't count. Starts over each raid night.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.plus:HookScript("OnLeave", function() GameTooltip:Hide() end)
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
    btnClear:SetScript("OnClick", function() ClearRound() end)
    btnRules = W.Button(f, 74, 26, "Rules")
    btnRules:SetPoint("LEFT", btnClear, "RIGHT", 6, 0)
    btnRules:SetScript("OnClick", AnnounceRules)
    btnMain = W.Button(f, BAR_W - 74 - 74 - 12, 26, "Start Roll", true)
    btnMain:SetPoint("BOTTOMRIGHT", -12, 12)
    btnMain:SetScript("OnClick", MainClick)

    -- drop an item from your bags on the window or the slot to call a roll for it
    local function TakeCursorItem()
        local kind, _, link = GetCursorInfo()
        if kind ~= "item" or not link then return end
        ClearCursor()
        TryStartRound(link)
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
                         "TRADE_ACCEPT_UPDATE", "UI_INFO_MESSAGE", "ENCOUNTER_START", "ENCOUNTER_END", "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" }) do SafeRegister(f, e) end
    f:SetScript("OnEvent", function(_, event, msg, sender, a3, a4, a5, ...)
        if event == "CHAT_MSG_ADDON" then OnAddonMessage(msg, sender, a4) return end
        -- WoW Forever hides chat text and names from addons while in combat ("secret" values); those
        -- messages are skipped. Rolls and passes made out of combat are read as normal.
        local Plain = CysUICompat and CysUICompat.Plain
        if Plain then msg, sender = Plain(msg), Plain(sender) end
        if event == "CHAT_MSG_SYSTEM" then
            if msg == nil then S.hidden, S.hiddenAt = (S.hidden or 0) + 1, time() end -- for /crt status
            OnSystemMessage(msg)
        elseif event == "ENCOUNTER_START" then
            OnBossPull(msg, sender)
        elseif event == "ENCOUNTER_END" then
            OnBossEnd(msg, sender, PlainV(a5))
            PaintAttendance()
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
            OnGroupChat(event, msg, sender, PlainV((select(7, ...)))) -- 12th value: the sender's GUID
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
        local cb = W.Checkbox(page, "Close the rolls on a timer in raids (the award waits for your click)",
            function() return DB.raidAutoAnnounce end, function(on) DB.raidAutoAnnounce = on end)
        cb:SetPoint("TOPLEFT", 4, -34)
        local step = W.Stepper(page, "Raid roll window", function() return DB.raidWindow end,
            function(v) DB.raidWindow = v end, 5, 60, 5, "s")
        step:SetPoint("TOPLEFT", 4, -68)
        local cb2 = W.Checkbox(page, "Start a round when a raid leader types roll and an item link",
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
            "In a raid the rolls close this many seconds after the call, then the top roll waits for Announce Winner. You can also press it earlier. Click another row first to give it to them.",
            "A /roll with no item called is tracked too, also in raids: nothing is said in chat until you press Announce Winner.",
            "After an award, rolls show as too late for a few seconds (20 in a raid). The next roll after that starts a new round. Re-roll takes the award back and calls it again.",
            "+1 (switch on the window, raids): main spec winners go behind people who haven't won tonight. Right-click a row to correct their count.",
            "Attendance: every boss pull in a raid instance is saved with who was there. The people button in the window header, or /crt att.",
            "Only the raid leader, assistants and master looter call and award.",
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
        TryStartRound(link) -- no item: a roll for whatever you say it is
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
    elseif cmd == "att" or cmd == "attendance" then
        ToggleAttendance()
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
        ClearRound()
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
        local kind = IsInInstance and select(2, IsInInstance()) or "?"
        Say(format("round: %s%s | you are: %s | instance: %s | raid nights saved: %d", S.phase, S.mine and " (yours)" or "",
            tostring(MyName()), tostring(kind), #(DB.nights or {})))
        Say(format("chat locked now: %s | system lines the game hid from addons: %d%s", tostring(ChatLocked() and true or false),
            S.hidden or 0, S.hiddenAt and date(" (last %H:%M:%S)", S.hiddenAt) or ""))
        Say(format("soft res: %s | %s | disenchanter: %s", DB.srOn and "on" or "off", SoftResStatus(),
            DB.disenchanter or "none"))
    else
        RT:Toggle()
    end
end
end,
})
