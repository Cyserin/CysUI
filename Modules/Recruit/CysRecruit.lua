--------------------------------------------------------------------------------
-- Cys's UI - Guild Recruiter (WoW Forever)
--
-- Searches /who for players without a guild in your level range and whispers them your message, one step per
-- key press or click (the game only allows /who from a real key press or click). Nobody is whispered twice
-- within the days you pick. Players who answer show in a small box: interested ones in gold, questions in white.
-- Click a player to read and answer in a chat panel beside the window (ready-made answers, /ginvite line to copy).
-- Follow up: players who said yes but aren't in the guild yet, with a reminder you send yourself.
-- Invites are never sent by themselves: Invite shows /ginvite Name to copy into chat (the game allows no other way).
-- Optional: welcome new members in guild chat (one welcome per new member when several guildies run Cys's UI).
-- Left the guild: players who left or were removed show in the window until the days you pick have passed
-- (also the ones who left while you were offline, found by comparing the guild roster with your last login).
-- Guild levels: how many members sit in each level bracket (from the same roster snapshot), so thin brackets
-- stand out (with their share of the guild in %); click a bracket to recruit those levels.
-- Also recruiting: guildies running this recruiter right now, and their levels (guild addon channel).
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "recruit", name = "Guild Recruiter",
    desc = "Finds players without a guild with /who, whispers them your message and lists the ones who answer so you can invite them.",
    open = function() CysUI:OpenConfig("Guild Recruiter") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T

local R = {}
CUI.Recruit = R

CysUIDB.recruit = CysUIDB.recruit or {}
local db = CysUIDB.recruit
local DEFAULT_MSG = "Hi {first}! {guild} is a friendly guild looking for new members. Want to join us? Just reply and I'll send you an invite. :)"
local DEFAULT_WELCOME = "Welcome to {guild}, {first}! Glad to have you with us."
R.DEFAULT_REMIND = "Hi {first}, do you still want to join {guild}? Just reply and I'll send you an invite."
function R.DefaultAnswers()
    return {
        "Great! I'll send you an invite now.",
        "Is there anything you'd like to know about {guild}?",
        "No rush. Whisper me any time if you'd like to join.",
        "The invite didn't work. Are you still in another guild?",
        "",
    }
end
if type(db.answers) ~= "table" then db.answers = R.DefaultAnswers() end
if db.remind == nil then db.remind = R.DEFAULT_REMIND end
if db.followShow == nil then db.followShow = true end
db.followDays = db.followDays or 14
if db.msg == nil then db.msg = DEFAULT_MSG end
if db.welcomeMsg == nil then db.welcomeMsg = DEFAULT_WELCOME end
-- Looking for: everyone, or only the classes that can heal / tank / deal damage, or a pick of your own.
-- Each choice keeps its own classes and its own message (db.msg is the one for everyone).
R.TARGETS = { { "any", "Everyone" }, { "healer", "Healers" }, { "tank", "Tanks" }, { "dps", "DPS" }, { "own", "Classes I pick" } }
R.TARGET_MSG = {
    healer = "Hi {first}! {guild} is looking for healers for our raid team. Would you like to heal with us on your {class}? Just reply and I'll send you an invite.",
    tank = "Hi {first}! {guild} is looking for tanks for our raid team. Would you like to tank with us on your {class}? Just reply and I'll send you an invite.",
    dps = "Hi {first}! {guild} is looking for DPS for our raid team. Would you like to raid with us on your {class}? Just reply and I'll send you an invite.",
    own = "Hi {first}! {guild} is looking for a {class}. Want to join us? Just reply and I'll send you an invite.",
}
R.TARGET_CLASSES = {
    healer = { PRIEST = true, PALADIN = true, SHAMAN = true, DRUID = true },
    tank = { WARRIOR = true, PALADIN = true, DRUID = true },
    dps = { WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, PRIEST = true, SHAMAN = true, MAGE = true, WARLOCK = true, DRUID = true },
    own = { WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, PRIEST = true, SHAMAN = true, MAGE = true, WARLOCK = true, DRUID = true },
}
db.targets = db.targets or {} -- [healer / tank / dps / own] = { msg, classes = { [CLASS] = true } }
for key, classes in pairs(R.TARGET_CLASSES) do
    local t = db.targets[key] or {}
    db.targets[key] = t
    if t.msg == nil then t.msg = R.TARGET_MSG[key] end
    if type(t.classes) ~= "table" or not next(t.classes) then
        t.classes = {}
        for c in pairs(classes) do t.classes[c] = true end
    end
end
if not db.targets[db.target or ""] then db.target = "any" end
db.lo = db.lo or 5
db.hi = db.hi or 60
db.gap = db.gap or 20
db.cap = db.cap or 50
db.days = db.days or 7
if db.hideSent == nil then db.hideSent = true end
if db.chatNote == nil then db.chatNote = true end
if db.welcome == nil then db.welcome = false end -- talks in guild chat: off by default
db.contacted = db.contacted or {} -- [realm-faction] = { [lower name] = time() }
db.box = db.box or {}             -- [realm-faction] = { { name, lvl, class, g = guild key, text, t, kind, invited, declinedAt, reminded, unread, log = { { m, t, o = mine } } } }
db.left = db.left or {}           -- [realm-faction|guild] = { { name, key, lvl, class, rank, t, by, offline } }
db.removed = db.removed or {}     -- [realm-faction|guild] = { { k = first name, f = full name or nil, n, by, t } }: every removal, kept
db.roster = db.roster or {}       -- [realm-faction|guild] = { guild, n, m = { [key] = { n, l, c, r } } }
db.leftDays = db.leftDays or 3
if db.leftShow == nil then db.leftShow = true end
if db.levelsShow == nil then db.levelsShow = true end
db.levelsDays = db.levelsDays or 14 -- only members seen within this many days count

local floor, max, min, time, GetTime = math.floor, math.max, math.min, time, GetTime
local PREFIX = "CysUIRec"
local WHO_GAP, SWEEP_REST, WHO_TIMEOUT, BOX_DAYS = 7, 120, 6, 3
local MAX_WHO = MAX_WHOS_FROM_SERVER or 50
local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }

local function RealmKey()
    return (GetRealmName() or "?") .. "-" .. (UnitFactionGroup("player") or "?")
end
-- Guild data (roster snapshot, left list, level brackets) belongs to one guild, not the realm:
-- a toon without a guild gets none, and a toon in another guild gets that guild's.
local function GuildKey()
    if not IsInGuild() then return nil end
    local g = GetGuildInfo("player")
    if not g or g == "" or (CysUICompat and CysUICompat.Secret and CysUICompat.Secret(g)) then return nil end
    return RealmKey() .. "|" .. g
end
do -- older saves kept one roster / left list per realm-faction: move them under the guild they belong to
    local move = {}
    for k, snap in pairs(db.roster) do
        if type(k) == "string" and not k:find("|", 1, true) then move[#move + 1] = k end
    end
    for _, k in ipairs(move) do
        local snap = db.roster[k]
        if type(snap) == "table" and type(snap.guild) == "string" then
            local nk = k .. "|" .. snap.guild
            db.roster[nk] = db.roster[nk] or snap
            if db.left[k] then db.left[nk] = db.left[nk] or db.left[k] end
        end
        db.roster[k] = nil
        db.left[k] = nil
    end
    for k in pairs(db.left) do
        if type(k) == "string" and not k:find("|", 1, true) then move[#move + 1] = k end
    end
    for _, k in ipairs(move) do db.left[k] = nil end
end
local function Contacted()
    local k = RealmKey()
    db.contacted[k] = db.contacted[k] or {}
    return db.contacted[k]
end
local function Box()
    local k = RealmKey()
    db.box[k] = db.box[k] or {}
    return db.box[k]
end
local function Key(name) return (name or ""):lower() end
local function Short(name) return Ambiguate and Ambiguate(name or "", "none") or (name or "") end
local function Secret(v) return CysUICompat and CysUICompat.Secret and CysUICompat.Secret(v) end
local function Print(msg) DEFAULT_CHAT_FRAME:AddMessage("|cFFFFD100Cys's UI|r " .. msg) end
-- names compared without spaces or dashes, so "Cys Valorguard", "Cys-Valorguard" and "Cys" + realm all match
local function Norm(name) return type(name) == "string" and (name:lower():gsub("[%s%-]", "")) or "" end
local function IsMe(name)
    if type(name) ~= "string" or name == "" or Secret(name) then return false end
    local n, me = Norm(name), UnitName("player") or ""
    if n == Norm(me) then return true end
    if GetUnitName and n == Norm(GetUnitName("player", true)) then return true end
    return n == Norm(me .. (GetRealmName() or ""))
end
local function MaxLevel()
    local m = GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion()
    return (type(m) == "number" and m >= 60) and m or 60
end
local function Fill(text, name, class)
    local guild = GetGuildInfo("player") or "our guild"
    local first = (name or ""):match("^(%S+)") or name or ""
    text = (text or ""):gsub("{name}", function() return name or "" end)
    text = text:gsub("{first}", function() return first end)
    text = text:gsub("{class}", function() return R.ClassName(class) or "character" end)
    return (text:gsub("{guild}", function() return guild end))
end
function R.ClassName(class)
    if type(class) ~= "string" or Secret(class) then return nil end
    return LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]
end
function R.ClassFile(label) -- "Priest" -> "PRIEST"
    if type(label) ~= "string" or Secret(label) then return nil end
    for _, c in ipairs(CLASSES) do if R.ClassName(c) == label then return c end end
end
function R.Msg()
    local t = db.targets[db.target]
    return (t and t.msg or not t and db.msg) or ""
end
function R.TargetName() -- "everyone", "healers", "tanks", "DPS", "classes I pick"
    for _, o in ipairs(R.TARGETS) do
        if o[1] == db.target then return o[1] == "dps" and o[2] or (o[2]:gsub("^%u", string.lower)) end
    end
end
-- is this class one we are looking for?
function R.Wants(class)
    local t = db.targets[db.target]
    return not t or (type(class) == "string" and not Secret(class) and t.classes[class] == true)
end
-- The game takes 255 characters per chat line; a longer one is refused with "Chat message limits exceeded", which
-- reads like a block. A message that fits as typed can grow past it once names are filled in, so it is made to
-- fit: whole name, first name, no name, and only then cut (at a sentence, else at a word).
local MAX_CHAT = 255
local WELCOME_LATE = 120 -- seconds after joining that a welcome still makes sense
local function Trim(text) return (text:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")) end
function R.Fit(template, name, class)
    template = template or ""
    local text = Trim(Fill(template, name, class))
    if #text <= MAX_CHAT then return text end
    text = Trim(Fill((template:gsub("{name}", "{first}")), name, class))
    if #text <= MAX_CHAT then return text end
    text = Trim(Fill((template:gsub("%s*{name}", ""):gsub("%s*{first}", "")), name, class))
    if #text <= MAX_CHAT then return text end
    text = text:sub(1, MAX_CHAT)
    return text:match("^(.+[%.!%?])%s") or text:match("^(.+)%s") or text
end
-- a Blizzard format string ("%s has joined the guild.") as a pattern that catches the name
local function Pattern(fmt)
    if type(fmt) ~= "string" then return nil end
    fmt = fmt:gsub("%%%d%$s", "\001"):gsub("%%s", "\001")
    fmt = fmt:gsub("([%%%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    return "^" .. fmt:gsub("\001", "(.+)") .. "$"
end

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------
R.running = false
local queue = {}        -- players found by /who, waiting for their whisper: { name, lvl, class }
local queued = {}       -- [lower name] = true
local searches = {}     -- { filter, class } in sweep order
local searchIdx = 0
local foundThisSweep = 0
local nextWho, nextWhisper = 0, 0
local inFlight          -- the /who we are waiting on: { filter, class, sent = GetTime() }
local session = { whispered = 0, replies = 0, joined = 0, failed = 0 }
local skip = {}         -- [lower name] = true: a whisper to them failed this session, don't queue them again
local errShown          -- the first failed whisper of the session is explained in chat once
local whisperBlocked    -- set when the game blocks our whisper while it is being sent
local failStreak = 0     -- failed whispers since the last one that went out
-- WoW Forever can refuse whispers sent by addons ("Chat message limits exceeded") while still letting you whisper
-- yourself. Then the recruiter switches to hand-send: the next line in the window becomes "Click to whisper Name",
-- the click opens your chat box with the whisper typed, and your Enter sends it. Every 10 minutes it tries sending
-- one by itself again and goes back to normal if the game allows it.
local manual             -- true once the game refused an addon whisper this session
local manualRetryAt = 0  -- when to try an addon whisper again
local awaiting           -- { name, key, t }: chat box opened for this player, waiting for your Enter
local manualShown        -- hand-send is explained in chat once per session
R.known = {}            -- [name] = { text, t, lvl, class }: whispered this session, starts the conversation when they answer
local sentText = {}     -- [lower name] = { text, t } for hiding our own whispers
local pendingWelcome    -- { name, t }: the game refused it by itself, waiting for the next key press
local welcomeTimers = {} -- [lower name] = cancelled flag table
local lastNote = ""      -- one-line status for the window
local frame, kb

-- Who else in the guild is recruiting: each Cys's UI tells the guild addon channel "R:lo:hi" while it runs
-- (again every minute), "X" when it stops; "Q" (sent at login) asks everyone running to answer.
local others = {}       -- [name] = { lo, hi, t = GetTime() }
local OTHERS_TTL = 150  -- no word for this long: they stopped (or logged off)
local announceTicker
local function Send(msg)
    if IsInGuild() and C_ChatInfo and C_ChatInfo.SendAddonMessage then pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, "GUILD") end
end
local function Announce()
    if R.running then Send("R:" .. min(db.lo, db.hi) .. ":" .. max(db.lo, db.hi)) else Send("X") end
end
local function Others()
    local out, now = {}, GetTime()
    for n, o in pairs(others) do
        if now - o.t > OTHERS_TTL then others[n] = nil
        else out[#out + 1] = { name = n, lo = o.lo, hi = o.hi } end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end
R.Others = Others

local function BuildSearches()
    wipe(searches)
    local lo, hi = max(1, db.lo), min(MaxLevel(), db.hi)
    if hi < lo then lo, hi = hi, lo end
    -- looking for one class only: ask for that class right away
    local only, count
    for _, c in ipairs(CLASSES) do
        if R.Wants(c) and R.ClassName(c) then only, count = c, (count or 0) + 1 end
    end
    if count ~= 1 then only = nil end
    local label = only and R.ClassName(only)
    local a = lo
    while a <= hi do
        local b = min(hi, a + 4)
        searches[#searches + 1] = { range = a .. "-" .. b, class = label, classLabel = label, file = only }
        a = b + 1
    end
    searchIdx, foundThisSweep = 0, 0
    if R.running then Announce() end -- new levels: tell the guild
end

local function Recent(name)
    local t = Contacted()[Key(name)]
    return t and (time() - t) < db.days * 86400
end

local function InBox(name)
    local k = Norm(name)
    for _, e in ipairs(Box()) do if Norm(e.name) == k then return e end end
end

local function Eligible(name)
    if not name or name == "" or Secret(name) then return false end
    if IsMe(name) then return false end
    if not name:find("%a") then return false end -- names only in another alphabet are passed by
    if queued[Key(name)] or skip[Key(name)] or Recent(name) or InBox(name) then return false end
    return true
end

-- guild members by first name part (roster names are "Name Realm" or "Name-Realm" on Forever)
local function BaseKey(name)
    if type(name) ~= "string" then return nil end
    local b = name:match("^[^%s%-]+")
    return b and b:lower()
end
local function Left()
    local k = GuildKey()
    if not k then return {} end -- not in a guild: nothing to show
    db.left[k] = db.left[k] or {}
    return db.left[k]
end
local function PruneLeft()
    local list, now = Left(), time()
    local keep = (db.leftDays or 3) * 86400
    for i = #list, 1, -1 do
        if now - (list[i].t or 0) > keep then table.remove(list, i) end
    end
end

--------------------------------------------------------------------------------
-- Removed before: every "kicked out of the guild" line this account saw is kept, so a player who asks
-- to come back (or gets a whisper) is recognized after their name has cleared from the Left list.
--------------------------------------------------------------------------------
function R.Removed()
    local k = GuildKey()
    if not k then return {} end
    if not db.removed[k] then
        db.removed[k] = {}
        -- names already on the Left list
        for _, e in ipairs(db.left[k] or {}) do
            if e.by then table.insert(db.removed[k], { k = e.key, n = e.name, by = e.by, t = e.t }) end
        end
    end
    return db.removed[k]
end
local function FullName(name)
    local a, b = (name or ""):lower():match("^([^%s%-]+)[%s%-]+(%S+)$")
    return a and (a .. " " .. b)
end
-- the last removal of this player (before a time), and whether it is surely them: first names are not
-- unique on Forever, so without both last names it is only a "maybe"
function R.RemovedBefore(name, before)
    local key, full = BaseKey(name), FullName(name)
    local sure, maybe
    for _, r in ipairs(key and R.Removed() or {}) do
        if r.k == key and (not before or r.t < before) then
            if r.f and full then
                if r.f == full and (not sure or r.t > sure.t) then sure = r end
            elseif not maybe or r.t > maybe.t then
                maybe = r
            end
        end
    end
    if sure then return sure, true end
    return maybe, false
end
function R.NoteRemoved(name, by)
    local key = BaseKey(name)
    if not key then return end
    local list = R.Removed()
    table.insert(list, { k = key, f = FullName(name), n = Short(name), by = by and Short(by) or nil, t = time() })
    if #list > 300 then table.remove(list, 1) end
end
function R.ForgetRemoved(name)
    local key, full = BaseKey(name), FullName(name)
    local list = R.Removed()
    for i = #list, 1, -1 do
        if list[i].k == key and (not full or not list[i].f or list[i].f == full) then table.remove(list, i) end
    end
end
-- "Removed by Bob, 3 Dec 2026" (sure) or "Someone named Stabby was removed ..." (maybe)
function R.RemovedText(r, sure)
    local when = (r.by and ("by " .. r.by .. ", ") or "") .. date("%d %b %Y", r.t):gsub("^0", "")
    if sure then return "Removed from the guild before: " .. when end
    return "Someone named " .. (r.n or "?") .. " was removed before: " .. when
end

local function PruneBox()
    local box, now = Box(), time()
    for i = #box, 1, -1 do
        local e = box[i]
        local last = max(e.t or 0, e.invited or 0, e.reminded or 0)
        local days = (db.followShow and e.kind == "yes") and db.followDays or BOX_DAYS
        if now - last > days * 86400 then table.remove(box, i) end
    end
end
-- 60 at most: the oldest goes, players who said yes last
local function TrimBox()
    local box = Box()
    while #box > 60 do
        local at
        for i, e in ipairs(box) do
            local o = at and box[at]
            local yes, oyes = e.kind == "yes", o and o.kind == "yes"
            if not o or (oyes and not yes) or (yes == oyes and (e.t or 0) < (o.t or 0)) then at = i end
        end
        table.remove(box, at)
    end
end

--------------------------------------------------------------------------------
-- /who without the Who window popping open: while OUR search is out, the frames that would show the
-- results stop listening to WHO_LIST_UPDATE; they listen again as soon as the answer (or the timeout) comes.
--------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
local detached = {}
local function Detach()
    if not GetFramesRegisteredForEvent then return end
    local ok, list = pcall(function() return { GetFramesRegisteredForEvent("WHO_LIST_UPDATE") } end)
    if not ok then return end
    for _, f in ipairs(list) do
        if f ~= ev and f.UnregisterEvent and pcall(f.UnregisterEvent, f, "WHO_LIST_UPDATE") then
            detached[#detached + 1] = f
        end
    end
end
local function Reattach()
    for i = #detached, 1, -1 do
        pcall(detached[i].RegisterEvent, detached[i], "WHO_LIST_UPDATE")
        detached[i] = nil
    end
    if C_FriendList and C_FriendList.SetWhoToUi then pcall(C_FriendList.SetWhoToUi, false) end
end

local function WhoWindowOpen()
    local ok, shown = pcall(function()
        local f = LFGParentFrame or (FriendsFrame and WhoFrame and FriendsFrame)
        return f and f:IsShown() and true or false
    end)
    return ok and shown == true
end

local function Blocked()
    if InCombatLockdown() then return "paused in combat" end
    local _, it = IsInInstance()
    if it == "pvp" or it == "arena" then return "paused in battlegrounds and arenas" end
    return nil
end

-- "55-59", "55 Warrior", "55 Warrior (a)"
function R.Where(s)
    local a, b = s.range:match("^(%d+)%-(%d+)$")
    return (a == b and a or s.range) .. (s.classLabel and (" " .. s.classLabel) or "") .. (s.letter and (" (" .. s.letter .. ")") or "")
end
local function DoWho()
    if #searches == 0 then BuildSearches() end
    searchIdx = searchIdx + 1
    if searchIdx > #searches then
        -- a full sweep is done: rest longer when it found nobody new
        local quiet = foundThisSweep == 0
        searchIdx, foundThisSweep = 0, 0
        -- drop class searches added for a crowded range; they are added again if still needed
        for i = #searches, 1, -1 do if searches[i].part then table.remove(searches, i) end end
        if quiet then nextWho = GetTime() + SWEEP_REST; lastNote = "Nobody new in range, searching again soon"; return end
        searchIdx = 1
    end
    local s = searches[searchIdx]
    local filter = 'g-"" ' .. s.range
    if s.class then filter = filter .. ' c-"' .. s.class .. '"' end
    if s.letter then filter = filter .. ' n-"' .. s.letter .. '"' end
    inFlight = { filter = filter, s = s, sent = GetTime() }
    nextWho = GetTime() + WHO_GAP
    Detach()
    if C_FriendList.SetWhoToUi then pcall(C_FriendList.SetWhoToUi, true) end
    local ok = pcall(C_FriendList.SendWho, filter)
    if not ok then inFlight = nil; Reattach(); lastNote = "The game refused the search, trying again" ; return end
    lastNote = "Searching " .. R.Where(s)
    C_Timer.After(WHO_TIMEOUT, function()
        if inFlight and GetTime() - inFlight.sent >= WHO_TIMEOUT - 0.1 then inFlight = nil; Reattach() end
    end)
end

local function OnWho()
    if not inFlight then return end
    local s = inFlight.s
    inFlight = nil
    local n, total = C_FriendList.GetNumWhoResults()
    n, total = n or 0, total or 0
    local lo, hi = min(db.lo, db.hi), max(db.lo, db.hi)
    local added, free, fit = 0, 0, 0 -- free = players without a guild on this list, fit = those of a class we want
    for i = 1, n do
        local info = C_FriendList.GetWhoInfo(i)
        local name = info and info.fullName
        local class = info and (info.filename or R.ClassFile(info.classStr) or s.file)
        if info and not Secret(info.fullGuildName) and (info.fullGuildName or "") == "" then
            free = free + 1
            if R.Wants(class) then fit = fit + 1 end
        end
        local _, removed
        if name and not Secret(name) then _, removed = R.RemovedBefore(name) end -- never whisper someone the guild removed
        if name and not removed and (info.fullGuildName or "") == "" and info.level and info.level >= lo and info.level <= hi
            and R.Wants(class) and Eligible(name) then
            queue[#queue + 1] = { name = name, lvl = info.level, class = class }
            queued[Key(name)] = true
            added = added + 1
        end
    end
    Reattach()
    foundThisSweep = foundThisSweep + added
    -- A full answer (the game lists 50 at most, and Forever never says how many more there are) hides people, and the
    -- same search keeps bringing the same 50. Search it again in smaller parts: one class at a time, then that class
    -- one level at a time, and when that is still full, by the vowels in the name. A class whose whole list of 50 is
    -- in a guild is left at that: the parts would take minutes and bring almost nobody.
    -- (searches[searchIdx] ~= s: the levels or classes were changed while this search was out)
    if (n >= MAX_WHO or total > MAX_WHO) and (free > 0 or not s.class) and searches[searchIdx] == s then
        local at = searchIdx
        local function Part(range, letter)
            at = at + 1
            table.insert(searches, at, { range = range, class = s.class, classLabel = s.classLabel, file = s.file, letter = letter, part = true })
        end
        local a, b = s.range:match("^(%d+)%-(%d+)$")
        if not s.class then
            for _, c in ipairs(CLASSES) do
                local label = R.Wants(c) and R.ClassName(c)
                if label then
                    at = at + 1
                    table.insert(searches, at, { range = s.range, class = label, classLabel = label, file = c, part = true })
                end
            end
        elseif a ~= b then
            for l = tonumber(a), tonumber(b) do Part(l .. "-" .. l) end
        elseif not s.letter then
            for v in ("aeiou"):gmatch(".") do Part(s.range, v) end
        end
    end
    local where = R.Where(s)
    if added > 0 then lastNote = "Found " .. added .. " to whisper: " .. where
    elseif n == 0 then lastNote = where .. ": nobody online"
    elseif free == 0 then lastNote = where .. ": all " .. n .. " have a guild"
    elseif fit == 0 then lastNote = where .. ": " .. free .. " guildless, not your classes"
    else lastNote = where .. ": " .. free .. " of " .. n .. " guildless, none new" end
    if R.Refresh then R.Refresh() end
end

--------------------------------------------------------------------------------
-- One step per real key press or click
--------------------------------------------------------------------------------
local function SendChat(text, kind, target)
    if C_ChatInfo and C_ChatInfo.SendChatMessage then
        return pcall(C_ChatInfo.SendChatMessage, text, kind, nil, target)
    end
    return pcall(SendChatMessage, text, kind, nil, target)
end

-- Whisper one player. Returns true, or false, why and whether it was the game's chat limit.
-- Two-part names ("Name Surname") are tried as written, then as Name-Surname, in case the game rejects the
-- first spelling; never after a chat-limit error, since a second try only uses up the limit faster.
local function Whisper(text, name)
    local tries = { name }
    if name:find(" ", 1, true) then tries[2] = (name:gsub(" +", "-")) end
    local why
    for _, target in ipairs(tries) do
        whisperBlocked = nil
        local ok, err = SendChat(text, "WHISPER", target)
        if ok and not whisperBlocked then return true end
        why = whisperBlocked and "the game blocked it" or tostring(err or "unknown error")
        if why:lower():find("limit", 1, true) then return false, why, true end
    end
    return false, why
end

local UpdateListeners -- defined below (Step needs it)

function R.Step()
    if pendingWelcome and not InCombatLockdown() then
        local w = pendingWelcome
        pendingWelcome = nil
        if IsInGuild() and GetTime() - w.t < WELCOME_LATE then -- a late welcome is worse than none
            local text = R.Fit(db.welcomeMsg, w.name)
            if text ~= "" then SendChat(text, "GUILD") end
        end
        UpdateListeners()
        return
    end
    if not R.running then return end
    local why = Blocked()
    if why then lastNote = "Paused: " .. why; return end
    local now = GetTime()
    if awaiting and now - awaiting.t > 60 then
        -- chat box closed without sending: skip them for this session
        skip[awaiting.key] = true
        awaiting = nil
    end
    if #queue > 0 then
        if now < nextWhisper then return end
        if manual and (awaiting or now < manualRetryAt) then
            if R.Refresh then R.Refresh() end
            return
        end
        local p = table.remove(queue, 1)
        queued[Key(p.name)] = nil
        if Recent(p.name) or InBox(p.name) then return R.Step() end
        local text = R.Fit(R.Msg(), p.name, p.class)
        if text == "" then R.Stop("Your message is empty"); return end
        local ok, why, limited = Whisper(text, p.name)
        if limited then
            -- the game refuses addon whispers: back in line, you send them by hand from the window
            table.insert(queue, 1, p)
            queued[Key(p.name)] = true
            manual = true
            manualRetryAt = now + 600
            lastNote = "The game is refusing addon whispers, send them by hand"
            if not manualShown then
                manualShown = true
                Print("Guild Recruiter: the game is refusing whispers sent by addons right now, so you send them yourself: "
                    .. "click |cFFFFD100Click to whisper Name|r in the recruiter window, then press Enter. "
                    .. "It tries sending by itself again every 10 minutes.")
            end
            if R.Refresh then R.Refresh() end
            return
        end
        if ok then
            Contacted()[Key(p.name)] = time()
            sentText[Key(p.name)] = { text = text, t = now }
            R.known[Norm(p.name)] = { text = text, t = time(), lvl = p.lvl, class = p.class }
            session.whispered = session.whispered + 1
            lastNote = "Whispered " .. p.name
            nextWhisper = now + db.gap
            failStreak = 0
            manual = nil
            if session.whispered >= db.cap then R.Stop("Reached " .. db.cap .. " whispers this session") end
        else
            -- don't let a failed player come back on every /who (that kept the same names cycling)
            skip[Key(p.name)] = true
            session.failed = session.failed + 1
            why = (why or ""):gsub("^.-:%d+: ", "")
            lastNote = "Couldn't whisper " .. p.name
            nextWhisper = now + 2
            if not errShown then
                errShown = true
                Print("Guild Recruiter: a whisper to " .. p.name .. " didn't go out (" .. why .. "). Players it can't whisper are skipped for this session.")
            end
            failStreak = failStreak + 1
            if failStreak >= 10 then R.Stop("10 whispers in a row didn't go out (" .. why .. ")") end
        end
        if R.Refresh then R.Refresh() end
        return
    end
    if not inFlight and now >= nextWho then
        if WhoWindowOpen() then lastNote = "Waiting for the Who window to close"; return end
        DoWho()
        if R.Refresh then R.Refresh() end
    end
end

-- Hand-send: opens your chat box with the whisper to the next player typed; your Enter sends it (counted when the
-- game confirms the whisper went out).
function R.SendByHand()
    if not (R.running and manual) or awaiting or #queue == 0 then return end
    local now = GetTime()
    if now < nextWhisper then return end
    local p = table.remove(queue, 1)
    queued[Key(p.name)] = nil
    if Recent(p.name) or InBox(p.name) then if R.Refresh then R.Refresh() end return end
    local text = R.Fit(R.Msg(), p.name, p.class)
    if text == "" then R.Stop("Your message is empty"); return end
    awaiting = { name = p.name, key = Key(p.name), t = now }
    R.known[Norm(p.name)] = { text = text, t = time(), lvl = p.lvl, class = p.class }
    local open = ChatFrame_OpenChat or (ChatFrameUtil and ChatFrameUtil.OpenChat)
    if open then open("/w " .. p.name .. " " .. text) end
    if R.Refresh then R.Refresh() end
end

-- the game confirmed a whisper you sent: count it if it's the one the recruiter typed for you
function R.OnWhisperSent(target)
    if not awaiting or Secret(target) then return end
    if Norm(target) ~= Norm(awaiting.name) and Norm(Short(target)) ~= Norm(awaiting.name) then return end
    Contacted()[awaiting.key] = time()
    session.whispered = session.whispered + 1
    lastNote = "Whispered " .. awaiting.name
    awaiting = nil
    nextWhisper = GetTime() + db.gap
    failStreak = 0
    if session.whispered >= db.cap then R.Stop("Reached " .. db.cap .. " whispers this session") end
    if R.Refresh then R.Refresh() end
end

local held, lastKey = {}, {}
local function EnsureListeners()
    if kb then return true end
    if InCombatLockdown() then return false end
    kb = CreateFrame("Frame", "CysRecruitKeys")
    kb:SetFrameStrata("TOOLTIP") -- above other addons' keyboard frames
    kb:EnableKeyboard(true)
    kb:SetPropagateKeyboardInput(true) -- never swallow the player's keys
    -- a held key repeats; only its first press counts. Key-up doesn't always arrive, so a key also counts
    -- as released when the game says it is up, or when it comes again after a short pause.
    kb:SetScript("OnKeyDown", function(_, key)
        local now = GetTime()
        local prev = lastKey[key]
        lastKey[key] = now
        if held[key] and prev and now - prev < 0.6 then return end
        held[key] = true
        R.Step()
    end)
    kb:SetScript("OnKeyUp", function(_, key) held[key] = nil end)
    kb:SetScript("OnUpdate", function()
        for k in pairs(held) do
            local ok, down = pcall(IsKeyDown, k)
            if not ok or not down then held[k] = nil end
        end
    end)
    kb:SetScript("OnHide", function() wipe(held) end)
    kb:Hide()
    WorldFrame:HookScript("OnMouseDown", function() if kb:IsShown() then R.Step() end end)
    return true
end
function UpdateListeners()
    if kb then kb:SetShown(R.running or pendingWelcome ~= nil) end
end

function R.Start()
    if R.running then return end
    if not IsInGuild() then Print("You need to be in a guild to recruit."); return end
    if InCombatLockdown() then Print("Start the Guild Recruiter out of combat."); return end
    if not EnsureListeners() then return end
    if Trim(R.Msg()) == "" then Print("Your recruiting message for " .. R.TargetName() .. " is empty (Guild Recruiter page)."); return end
    if session.whispered >= db.cap then session.whispered = 0 end
    BuildSearches()
    R.running = true
    Announce()
    if announceTicker then announceTicker:Cancel() end
    announceTicker = C_Timer.NewTicker(60, Announce)
    nextWho, nextWhisper = 0, 0
    lastNote = "Press any key or click to take the next step"
    UpdateListeners()
    R.closed = false
    if R.Refresh then R.Refresh(true) end
end

function R.Stop(reason)
    local was = R.running
    R.running = false
    if announceTicker then announceTicker:Cancel(); announceTicker = nil end
    if was then Announce() end
    wipe(queue); wipe(queued)
    awaiting = nil
    if inFlight then inFlight = nil; Reattach() end
    lastNote = reason or "Stopped"
    if reason then Print("Guild Recruiter stopped: " .. reason .. ".") end
    UpdateListeners()
    if R.Refresh then R.Refresh() end
end

--------------------------------------------------------------------------------
-- Replies
--------------------------------------------------------------------------------
local NEG = { "no", "nah", "nope", "no thanks", "no thank you", "no ty", "no thx", "nty", "not interested", "not looking",
    "already", "stop", "pass", "dont", "don't", "leave me", "im good", "i'm good", "im ok", "i'm ok", "im fine", "i'm fine",
    "im set", "i'm set", "not now", "maybe later", "have a guild", "got a guild", "in a guild", "found a guild", "joined", "decline" }
-- a yes word next to one of these is not a yes ("appreciate the invite but im not going to play"): listed as a reply to read
local SOFT = { "not", "but", "sorry", "joining", "later", "maybe", "busy", "solo", "just checking", "thanks though", "ty though" }
local POS = { "yes", "yeah", "yea", "yep", "yup", "ya", "ye", "y", "sure", "ok", "okay", "k", "invite", "inv", "ginv",
    "join", "interested", "please", "pls", "plz", "why not", "count me in", "im in", "i'm in", "absolutely", "definitely", "send it" }
local function Has(text, word)
    return text:find("%f[%w']" .. word:gsub("([%p])", "%%%1") .. "%f[^%w']") ~= nil
end
local function Classify(text)
    local t = " " .. text:lower() .. " "
    if Has(t, "why not") then return "yes" end
    for _, w in ipairs(NEG) do if Has(t, w) then return "no" end end
    for _, w in ipairs(SOFT) do if Has(t, w) then return "ask" end end
    for _, w in ipairs(POS) do if Has(t, w) then return "yes" end end
    return "ask"
end

local function NameLink(name)
    return "|Hplayer:" .. name .. "|h|cFFFFD100[" .. name .. "]|r|h"
end

--------------------------------------------------------------------------------
-- Conversations: every player who answered keeps the messages both ways (yours too, also typed in the normal chat)
--------------------------------------------------------------------------------
R.sends = {}  -- answers on their way: { e, text, remind }, until the game confirms them
function R.History(e)
    if not e.log then e.log = e.text and { { m = e.text, t = e.t or time() } } or {} end -- lists from older versions
    return e.log
end
function R.Log(e, text, mine, extra)
    local log = R.History(e)
    log[#log + 1] = { m = text, t = time(), o = mine or nil, s = extra == "sys" or nil, u = extra == "unsure" or nil }
    while #log > 60 do table.remove(log, 1) end
end
function R.Answers()
    local out = {}
    for i = 1, 5 do
        local a = db.answers[i]
        if type(a) == "string" and Trim(a) ~= "" then out[#out + 1] = a end
    end
    return out
end

-- Send an answer (from your Enter or click). Returns true, or false and what to tell you.
function R.Say(e, text, remind)
    text = Trim(text or "")
    if text == "" then return false end
    if #text > MAX_CHAT then return false, "Too long: " .. #text .. " of " .. MAX_CHAT end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        return false, "No chat right now, try after the fight"
    end
    local p = { e = e, text = text, remind = remind }
    table.insert(R.sends, p)
    local ok = Whisper(text, e.name)
    if not ok then R.Settle(p); return false, "The game refused it, try again" end
    -- the confirmation can be hidden from addons: write it down anyway, marked as such
    C_Timer.After(6, function()
        if R.Settle(p) then
            R.Log(e, text, true, "unsure")
            if remind then e.reminded = time() end
            if R.Refresh then R.Refresh() end
        end
    end)
    return true
end
function R.Settle(p)
    for i, q in ipairs(R.sends) do if q == p then table.remove(R.sends, i); return true end end
end
local function Pending(name)
    for _, p in ipairs(R.sends) do if Norm(p.e.name) == Norm(name) then return p end end
end
-- the game confirmed a whisper of yours
function R.Sent(text, target)
    if Secret(text) or Secret(target) or type(text) ~= "string" then return end
    local p = Pending(Short(target))
    local e = p and p.e or InBox(Short(target))
    if p then R.Settle(p); if p.remind then e.reminded = time() end end
    if not e then return end
    R.Log(e, text, true)
    if R.Refresh then R.Refresh() end
end
-- "No player named ..." for an answer of ours
function R.NotOnline(name)
    local p = Pending(name)
    if not p then return end
    R.Settle(p)
    R.Log(p.e, "Not online, so this didn't arrive: " .. p.text, false, "sys")
    if R.Refresh then R.Refresh() end
end

-- Follow up: said yes, and either invited (or turned the invite down) since, or an hour went by. A new whisper from
-- them puts them back among the replies.
R.FOLLOW_AFTER = 3600
function R.Ours(e) return e.g == nil or e.g == GuildKey() end -- said yes to this guild, not to an alt's
function R.Following(e)
    if not db.followShow or e.kind ~= "yes" then return false end
    local spoke = e.t or 0
    if (e.invited or 0) >= spoke or (e.declinedAt or 0) >= spoke then return true end
    return time() - spoke > R.FOLLOW_AFTER
end
-- the last thing that happened with them, and when
function R.StateOf(e)
    local text, t = e.kind == "yes" and "|cFFFFD100wants to join|r" or "|cFFFFFFFFreplied|r", e.t or 0
    if e.invited and e.invited >= t then text, t = "|cFF33FF66invited|r", e.invited end
    if e.declinedAt and e.declinedAt >= t then text, t = "|cFFFF7373declined the invite|r", e.declinedAt end
    if e.reminded and e.reminded >= t then text, t = "|cFF999999reminded|r", e.reminded end
    return text, t
end
-- full = { ["first last"] = true }, first = { [first] = class } from the roster: joined while nobody was looking
function R.CheckJoined(full, first)
    local box = Box()
    for i = #box, 1, -1 do
        local e = box[i]
        if R.Ours(e) then
            local f, b = FullName(e.name), BaseKey(e.name)
            local cls = b and first[b]
            if f and full[f] then table.remove(box, i)
            else e.maybeIn = cls and (not e.class or cls == true or cls == e.class) or nil end
        end
    end
end

local function OnWhisper(text, sender)
    if Secret(text) or Secret(sender) then return end
    local name = Short(sender)
    if not name or name == "" then return end
    local ours = Contacted()[Key(name)] and (time() - Contacted()[Key(name)]) < 3 * 86400
    local kind = Classify(text or "")
    local e = InBox(name)
    if not e then
        -- someone we never whispered still counts when they ask for a guild invite outright
        if not ours and not (kind == "yes" and (text or ""):lower():find("guild")) then return end
        if kind == "no" then return end
        local k = R.known[Norm(name)]
        e = { name = name, g = GuildKey(), lvl = k and k.lvl, class = k and k.class, log = {} }
        if k then e.log[1] = { m = k.text, t = k.t, o = true } end
        table.insert(Box(), 1, e)
        session.replies = session.replies + 1
    end
    R.History(e)
    R.Log(e, text)
    local wanted = e.kind == "yes"
    e.text, e.t = text, time()
    e.declined, e.declinedAt = nil, nil
    if kind == "yes" then e.kind = "yes"
    elseif not wanted then e.kind = "ask" end -- a "no" later in the talk stays there to read; x takes them off
    TrimBox()
    if not (R.ChatOn and R.ChatOn(e)) then e.unread = true end
    if db.chatNote and kind == "yes" and not wanted then
        Print(NameLink(name) .. " wants to join. Click Invite in the Guild Recruiter.")
    end
    PlaySound(SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081)
    R.closed = false
    if R.Refresh then R.Refresh(true) end
end

-- hide our own recruiting whispers (and "no player named ...") so they don't fill the chat
local NOTFOUND = Pattern(ERR_CHAT_PLAYER_NOT_FOUND_S)
if ChatFrame_AddMessageEventFilter then
    ChatFrame_AddMessageEventFilter("CHAT_MSG_WHISPER_INFORM", function(_, _, msg, target)
        if not db.hideSent or Secret(msg) or Secret(target) then return false end
        local s = sentText[Key(Short(target))]
        return s and s.text == msg and (GetTime() - s.t) < 15 or false
    end)
    ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, msg)
        if not db.hideSent or not NOTFOUND or Secret(msg) then return false end
        local who = msg:match(NOTFOUND)
        local s = who and sentText[Key(who)]
        return s and (GetTime() - s.t) < 15 or false
    end)
end

--------------------------------------------------------------------------------
-- Invites (only from your click) and joins
--------------------------------------------------------------------------------
local INVITED = Pattern(ERR_GUILD_INVITE_S)
local JOINED = Pattern(ERR_GUILD_JOIN_S)
local DECLINED = Pattern(ERR_GUILD_DECLINE_S)
local pendingInvite = {} -- [lower name] = GetTime()

-- The game sends guild invites only from its own code (even a chat box opened by an addon is blocked):
-- Invite shows /ginvite Name in a small box to copy and paste into chat.
function R.Invite(name)
    if not (CanGuildInvite and CanGuildInvite()) then Print("Your guild rank can't invite."); return end
    local was, sure = R.RemovedBefore(name)
    if was then Print("|cFFFF7373" .. name .. ": " .. R.RemovedText(was, sure) .. ".|r") end
    local e = InBox(name)
    if e and frame then R.OpenChat(e); R.FocusInvite()
    elseif CUI.GuildInviteChat then CUI.GuildInviteChat(name)
    else Print("Type /ginvite " .. name .. " to invite them.") end
end

function R.Remove(name)
    local box = Box()
    for i = #box, 1, -1 do if Norm(box[i].name) == Norm(name) then table.remove(box, i) end end
    if R.Refresh then R.Refresh() end
end

-- Goes out by itself (guild chat needs no key press on Forever). While the game holds chat back (boss fights) it
-- tries again, for two minutes. Refused: your next key press sends it, inside the same two minutes.
local function SendWelcome(name, since)
    if not db.welcome or not IsInGuild() or GetTime() - since > WELCOME_LATE then return end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        C_Timer.After(10, function() SendWelcome(name, since) end)
        return
    end
    local text = R.Fit(db.welcomeMsg, name)
    if text == "" then return end
    whisperBlocked = nil
    local ok = SendChat(text, "GUILD")
    if ok and not whisperBlocked then return end
    pendingWelcome = { name = name, t = since }
    EnsureListeners()
    UpdateListeners()
end

local function StartWelcome(name)
    if not db.welcome then return end
    local k = Key(name)
    local token = {}
    welcomeTimers[k] = token
    -- wait a moment: if another guildie's Cys's UI says it is welcoming them, stay quiet
    C_Timer.After(1 + math.random() * 4, function()
        if welcomeTimers[k] ~= token then return end
        welcomeTimers[k] = nil
        if C_ChatInfo and C_ChatInfo.SendAddonMessage then pcall(C_ChatInfo.SendAddonMessage, PREFIX, "W:" .. k, "GUILD") end
        SendWelcome(name, GetTime())
    end)
end

--------------------------------------------------------------------------------
-- Left the guild
--------------------------------------------------------------------------------
local LEFT = Pattern(ERR_GUILD_LEAVE_S)
local KICKED = Pattern(ERR_GUILD_REMOVE_SS)
local loginAt = GetTime()

function R.RemoveLeft(key)
    local list = Left()
    for i = #list, 1, -1 do if list[i].key == key then table.remove(list, i) end end
    if R.Refresh then R.Refresh() end
end

local function AddLeft(name, by, offline)
    local key = BaseKey(name)
    if not key or key == BaseKey(UnitName("player")) then return end
    local list, now = Left(), time()
    for _, e in ipairs(list) do
        if e.key == key then
            if by and not e.by then e.by = Short(by); e.offline = nil end
            return
        end
    end
    local gk = GuildKey()
    local snap = gk and db.roster[gk]
    local m = snap and snap.m and snap.m[key]
    table.insert(list, 1, {
        name = m and m.n or Short(name):match("^[^%s%-]+") or name, key = key, full = FullName(name) and Short(name) or nil,
        lvl = m and m.l, class = m and m.c, rank = m and m.r,
        t = now, by = by and Short(by) or nil, offline = offline or nil,
    })
    if R.Refresh then R.Refresh() end
end

-- Compare the guild roster with the last one we saw: members gone since then left while we were away.
local function ReadRoster()
    if not IsInGuild() or GetTime() - loginAt < 5 then return end
    local gname = GetGuildInfo("player")
    if not gname or Secret(gname) then return end
    local total = GetNumGuildMembers and GetNumGuildMembers() or 0
    if Secret(total) or type(total) ~= "number" or total <= 0 then return end
    local m, count = {}, 0
    local full, first = {}, {}
    for i = 1, total do
        local ok, name, rank, _, level, _, _, _, _, online, _, class = pcall(GetGuildRosterInfo, i)
        if not ok or Secret(name) then return end
        local key = BaseKey(name)
        if key then
            -- days since last online (0 = online now); nil when the game won't say
            local days
            if online then days = 0
            elseif GetGuildRosterLastOnline then
                local okL, yr, mo, dy = pcall(GetGuildRosterLastOnline, i)
                if okL and type(yr) == "number" and not Secret(yr) then days = yr * 365 + (mo or 0) * 30 + (dy or 0) end
            end
            if FullName(name) then full[FullName(name)] = true end
            first[key] = class or true
            m[key] = { n = name:match("^[^%s%-]+"), l = level, c = class, r = rank, o = days }
            count = count + 1
        end
    end
    if count == 0 then return end
    R.CheckJoined(full, first)
    local rk = GuildKey()
    if not rk then return end
    local snap = db.roster[rk]
    if snap and snap.guild == gname and snap.m then
        if count < (snap.n or 0) * 0.5 then return end -- roster not fully loaded yet
        local gone = {}
        for key, old in pairs(snap.m) do
            if not m[key] then gone[#gone + 1] = old.n or key end
        end
        -- a big chunk missing at once is a roster that hasn't fully loaded, not players leaving
        if #gone > 10 and #gone > (snap.n or 0) * 0.25 then return end
        table.sort(gone)
        for _, n in ipairs(gone) do AddLeft(n, nil, true) end
    end
    db.roster[rk] = { guild = gname, n = count, m = m }
    if R.Refresh and frame and frame:IsShown() then R.Refresh() end
end

-- Members per level bracket from the last roster snapshot: { { lo, hi, n, list = { {n, l, c} } } }, counted, low.
-- Only members seen within db.levelsDays count (alts too: the roster can't tell them apart).
local BRACKETS = { { 1, 9 } }
for a = 10, 55, 5 do BRACKETS[#BRACKETS + 1] = { a, a + 4 } end
BRACKETS[#BRACKETS + 1] = { 60, 60 }
function R.Levels()
    local gk = GuildKey()
    local snap = gk and db.roster[gk]
    local out, total = {}, 0
    for i, b in ipairs(BRACKETS) do out[i] = { lo = b[1], hi = b[2], n = 0, list = {} } end
    if not (snap and snap.m) then return out, 0, 0 end
    local keep = db.levelsDays or 14
    for _, e in pairs(snap.m) do
        local l = tonumber(e.l)
        if l and (not e.o or e.o <= keep) then
            for _, b in ipairs(out) do
                if l >= b.lo and l <= b.hi then
                    b.n = b.n + 1
                    b.list[#b.list + 1] = e
                    total = total + 1
                    break
                end
            end
        end
    end
    -- a bracket under half the average (below max level) is "few"
    local sum, cnt = 0, 0
    for i = 2, #out - 1 do sum = sum + out[i].n; cnt = cnt + 1 end
    local avg = cnt > 0 and sum / cnt or 0
    for i = 1, #out - 1 do out[i].few = out[i].n < avg * 0.5 end
    return out, total, avg
end

function R.RecruitBracket(lo, hi)
    db.lo, db.hi = lo, hi
    BuildSearches()
    Print("Guild Recruiter: now looking for levels " .. lo .. "-" .. hi .. ".")
    if R.Refresh then R.Refresh() end
end

-- after a change of who we look for: players in line who no longer fit are let go (not marked as whispered)
function R.Retarget()
    for i = #queue, 1, -1 do
        if not R.Wants(queue[i].class) then
            queued[Key(queue[i].name)] = nil
            table.remove(queue, i)
        end
    end
    BuildSearches()
    nextWho = min(nextWho, GetTime() + WHO_GAP) -- no long rest left over from the last search
    if frame and frame.target then frame.target:Refresh() end
    if R.PaintTarget then R.PaintTarget() end
    if R.Refresh then R.Refresh() end
end
function R.SetTarget(key)
    if key == db.target then return end
    db.target = db.targets[key] and key or "any"
    if R.running and Trim(R.Msg()) == "" then R.Stop("Your message for " .. R.TargetName() .. " is empty") end
    R.Retarget()
end
-- switch a class on or off for the current choice; the last one stays on
function R.ToggleClass(class)
    local t = db.targets[db.target]
    if not t then return end
    if t.classes[class] then
        local n = 0
        for _ in pairs(t.classes) do n = n + 1 end
        if n < 2 then return end
        t.classes[class] = nil
    else
        t.classes[class] = true
    end
    R.Retarget()
end

local rosterPending
local function RosterSoon()
    if rosterPending then return end
    rosterPending = true
    C_Timer.After(2, function() rosterPending = nil; pcall(ReadRoster) end)
end

local function OnSystem(msg)
    if Secret(msg) then return end
    local off = NOTFOUND and msg:match(NOTFOUND)
    if off then R.NotOnline(off); return end
    local gone, by = nil, nil
    if KICKED then gone, by = msg:match(KICKED) end
    if not gone and LEFT then gone = msg:match(LEFT) end
    if gone then
        if by then R.NoteRemoved(gone, by) end
        AddLeft(gone, by)
        return
    end
    local who = INVITED and msg:match(INVITED)
    if who then pendingInvite[Key(who)] = nil; local e = InBox(who); if e then e.invited = time() end; if R.Refresh then R.Refresh() end; return end
    who = JOINED and msg:match(JOINED)
    if who then
        if InBox(who) or Contacted()[Key(who)] then session.joined = session.joined + 1 end
        local bk = BaseKey(who)
        if bk then R.RemoveLeft(bk) end
        R.Remove(who)
        local was, sure = R.RemovedBefore(who)
        if was and CanGuildInvite and CanGuildInvite() then Print("|cFFFF7373" .. Short(who) .. " joined. " .. R.RemovedText(was, sure) .. ".|r") end
        StartWelcome(who)
        return
    end
    who = DECLINED and msg:match(DECLINED)
    if who then local e = InBox(who); if e then e.declined, e.declinedAt = true, time(); if R.Refresh then R.Refresh() end end end
end

--------------------------------------------------------------------------------
-- The window: status, Start / Stop, and the players who answered
--------------------------------------------------------------------------------
local WIDTH, HEADER_H, STRIP_H, ROW_H, MAX_ROWS = 340, 26, 74, 36, 8
local LEFT_HEAD, LEFT_ROW, MAX_LEFT = 24, 20, 8
local LV_ROW, LV_BAR = 15, 170
local rows, leftRows, lvRows = {}, {}, {}

local function Ago(t)
    local s = time() - (t or time())
    if s < 60 then return "now" elseif s < 3600 then return floor(s / 60) .. "m" elseif s < 86400 then return floor(s / 3600) .. "h" end
    return floor(s / 86400) .. "d"
end

local function AgoText(t)
    local a = Ago(t)
    return a == "now" and "just now" or (a .. " ago")
end

local function ClassColored(name, class)
    local c = class and C_ClassColor and C_ClassColor.GetClassColor(class)
    return c and c:WrapTextInColorCode(name) or name
end
R.ClassColored = ClassColored

local function MakeRow(i)
    local r = CreateFrame("Frame", nil, frame)
    r:SetHeight(ROW_H)
    r:EnableMouse(true)
    r.hl = W.Texture(r, "BACKGROUND", T.hover); r.hl:SetAllPoints(); r.hl:Hide()
    r.line = W.Texture(r, "BORDER", T.line)
    r.line:SetPoint("BOTTOMLEFT", 8, 0); r.line:SetPoint("BOTTOMRIGHT", -8, 0); r.line:SetHeight(1)
    r.new = W.Texture(r, "ARTWORK", T.accent) -- not read yet
    r.new:SetPoint("TOPLEFT", 2, -5); r.new:SetPoint("BOTTOMLEFT", 2, 5); r.new:SetWidth(2)
    r.name = W.Text(r, 12, { 1, 1, 1 })
    r.name:SetPoint("TOPLEFT", 10, -4)
    r.age = W.Text(r, 10, T.dim, "RIGHT")
    r.say = W.Text(r, 11, T.desc)
    r.say:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
    r.say:SetWordWrap(false)
    r.x = CreateFrame("Button", nil, r)
    r.x:SetSize(18, 18)
    r.x:SetPoint("RIGHT", -6, 0)
    r.x.text = CysUI.W.CloseGlyph(r.x, T.dim, true)
    r.x:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    r.x:SetScript("OnLeave", function(s) s.text:SetTextColor(T.dim[1], T.dim[2], T.dim[3]) end)
    r.x:SetScript("OnClick", function() if r.entry then R.Remove(r.entry.name) end end)
    r.inv = W.Button(r, 58, 20, "Invite", true)
    r.inv:SetPoint("RIGHT", r.x, "LEFT", -4, 0)
    r.inv:SetScript("OnClick", function() if r.entry then R.Invite(r.entry.name) end end)
    r.age:SetPoint("RIGHT", r.inv, "LEFT", -8, 0)
    r.age:SetPoint("TOP", r.name, "TOP")
    r.say:SetPoint("RIGHT", r.inv, "LEFT", -8, 0)
    r:SetScript("OnEnter", function(s)
        s.hl:Show()
        if not s.entry then return end
        GameTooltip:SetOwner(s, "ANCHOR_LEFT")
        GameTooltip:AddLine(s.entry.name, 1, 0.82, 0)
        GameTooltip:AddLine(s.entry.text or "", 1, 1, 1, true)
        local was, sure = R.RemovedBefore(s.entry.name)
        if was then GameTooltip:AddLine(R.RemovedText(was, sure), 1, 0.45, 0.45, true) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click to read and answer. Invite opens the /ginvite line to copy: Ctrl+C, Enter, Ctrl+V, Enter. x takes them off the list.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
    r:SetScript("OnMouseUp", function(s, b) if b == "LeftButton" and s.entry then R.ToggleChat(s.entry) end end)
    r:SetPoint("TOPLEFT", 1, -(HEADER_H + STRIP_H + (i - 1) * ROW_H))
    r:SetPoint("TOPRIGHT", -1, -(HEADER_H + STRIP_H + (i - 1) * ROW_H))
    rows[i] = r
    return r
end

local function MakeLeftRow(i)
    local r = CreateFrame("Frame", nil, frame)
    r:SetHeight(LEFT_ROW)
    r:EnableMouse(true)
    r.hl = W.Texture(r, "BACKGROUND", T.hover); r.hl:SetAllPoints(); r.hl:Hide()
    r.name = W.Text(r, 11, { 1, 1, 1 })
    r.name:SetPoint("LEFT", 10, 0)
    r.name:SetWordWrap(false)
    r.x = CreateFrame("Button", nil, r)
    r.x:SetSize(18, 18)
    r.x:SetPoint("RIGHT", -6, 0)
    r.x.text = CysUI.W.CloseGlyph(r.x, T.dim, true)
    r.x:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    r.x:SetScript("OnLeave", function(s) s.text:SetTextColor(T.dim[1], T.dim[2], T.dim[3]) end)
    r.x:SetScript("OnClick", function()
        if not r.entry then return end
        if IsShiftKeyDown() then R.ForgetRemoved(r.entry.full or r.entry.name) end
        R.RemoveLeft(r.entry.key)
    end)
    r.age = W.Text(r, 10, T.dim, "RIGHT")
    r.age:SetPoint("RIGHT", r.x, "LEFT", -4, 0)
    r.name:SetPoint("RIGHT", r.age, "LEFT", -8, 0)
    r:SetScript("OnEnter", function(s)
        s.hl:Show()
        local e = s.entry
        if not e then return end
        GameTooltip:SetOwner(s, "ANCHOR_LEFT")
        GameTooltip:AddLine(ClassColored(e.name, e.class))
        if e.lvl then GameTooltip:AddLine("Level " .. e.lvl .. (e.rank and ("  -  " .. e.rank) or ""), 1, 1, 1) end
        if e.by then GameTooltip:AddLine("Removed by " .. e.by, 1, 0.45, 0.45)
        elseif e.offline then GameTooltip:AddLine("Left while you were offline (noticed " .. AgoText(e.t) .. ")", T.desc[1], T.desc[2], T.desc[3], true)
        else GameTooltip:AddLine("Left the guild " .. AgoText(e.t), T.desc[1], T.desc[2], T.desc[3]) end
        local was, sure = R.RemovedBefore(e.full or e.name, e.t - 60)
        if was then GameTooltip:AddLine(R.RemovedText(was, sure), 1, 0.45, 0.45, true) end
        if e.by or was then GameTooltip:AddLine("Shift-click x: take off the list and forget they were removed.", T.dim[1], T.dim[2], T.dim[3], true) end
        local days = db.leftDays or 3
        GameTooltip:AddLine("Clears from this list after " .. days .. (days == 1 and " day" or " days") .. ".", T.dim[1], T.dim[2], T.dim[3])
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
    leftRows[i] = r
    return r
end

local function LeftLine(e)
    local s = ClassColored(e.name, e.class)
    if e.lvl then s = s .. "  |cFF999999" .. e.lvl .. "|r" end
    if e.by then s = s .. "  |cFFFF7373removed by " .. e.by .. "|r"
    elseif e.offline then s = s .. "  |cFF999999left while you were away|r"
    else s = s .. "  |cFF999999left|r" end
    local was, sure = R.RemovedBefore(e.full or e.name, (e.t or 0) - 60)
    if was then s = s .. (sure and "  |cFFFF7373(removed before)|r" or "  |cFFFF7373(removed before?)|r") end
    return s
end

local function StatusText()
    if R.running then
        local s = "|cFF33FF66Recruiting|r"
        return s .. "  |cFF999999" .. session.whispered .. " whispered, " .. session.replies .. " replies, " .. session.joined .. " joined|r"
    end
    return "|cFF999999Stopped|r  |cFF999999" .. session.whispered .. " whispered this session|r"
end

local NextLine
local function NextText()
    local t = NextLine()
    if R.running and session.failed > 0 then t = "|cFFFF7373" .. session.failed .. " failed|r  " .. t end
    return t
end
function NextLine()
    if not R.running then return lastNote ~= "" and lastNote or "Press Start, then play as usual" end
    local why = Blocked()
    if why then return "Paused: " .. why end
    local now = GetTime()
    if manual and awaiting then return "|cFFFFD100Press Enter in chat|r to whisper " .. awaiting.name end
    if #queue > 0 then
        local wait = nextWhisper - now
        if manual then
            return wait > 0.5 and ("Next whisper ready in " .. floor(wait + 0.5) .. "s")
                or ("|cFFFFD100\194\187 Click to whisper " .. queue[1].name .. "|r")
        end
        return wait > 0.5 and ("Next: whisper " .. queue[1].name .. " in " .. floor(wait + 0.5) .. "s")
            or ("Next key press or click whispers " .. queue[1].name)
    end
    if inFlight then return "Searching..." end
    local wait = nextWho - now
    if wait > 0.5 then return lastNote .. "  |cFF999999(" .. floor(wait + 0.5) .. "s)|r" end
    return "Next key press or click searches /who"
end

local function BuildWindow()
    local f = CreateFrame("Frame", "CysRecruitFrame", UIParent)
    frame = f
    f:SetSize(WIDTH, HEADER_H + STRIP_H + 30)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:Hide()
    if db.pos then f:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4])
    else f:SetPoint("LEFT", UIParent, "LEFT", 40, 80) end
    W.Texture(f, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.94 }):SetAllPoints()
    W.Border(f, 1, T.border, "BORDER")

    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", 1, -1); header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(HEADER_H)
    W.Texture(header, "BACKGROUND", T.header):SetAllPoints()
    local hline = W.Texture(header, "BORDER", T.border)
    hline:SetPoint("BOTTOMLEFT"); hline:SetPoint("BOTTOMRIGHT"); hline:SetHeight(1)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() f:StartMoving() end)
    header:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local p, _, rp, x, y = f:GetPoint(1)
        if p then db.pos = { p, rp, x, y } end
        R.PlaceChat()
    end)
    local icon = header:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT", 8, 0)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Note_02")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local title = W.Text(header, 12, T.accent)
    title:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    title:SetText("Guild Recruiter")
    local close = CreateFrame("Button", nil, header)
    close:SetSize(22, 22)
    close:SetPoint("RIGHT", -4, 0)
    close.text = CysUI.W.CloseGlyph(close, { 1, 1, 1 })
    close:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    close:SetScript("OnLeave", function(s) s.text:SetTextColor(1, 1, 1) end)
    close:SetScript("OnClick", function() f:Hide(); R.closed = true end)
    local gear = CreateFrame("Button", nil, header)
    gear:SetSize(54, 22)
    gear:SetPoint("RIGHT", close, "LEFT", -2, 0)
    gear.text = W.Text(gear, 10, T.dim, "RIGHT")
    gear.text:SetPoint("RIGHT")
    gear.text:SetText("Settings")
    gear:SetScript("OnEnter", function(s) s.text:SetTextColor(T.accent[1], T.accent[2], T.accent[3]) end)
    gear:SetScript("OnLeave", function(s) s.text:SetTextColor(T.dim[1], T.dim[2], T.dim[3]) end)
    gear:SetScript("OnClick", function() CUI:OpenConfig("Guild Recruiter") end)

    f.status = W.Text(f, 11, { 1, 1, 1 })
    f.status:SetPoint("TOPLEFT", 10, -(HEADER_H + 7))
    f.status:SetPoint("RIGHT", f, "RIGHT", -90, 0)
    f.status:SetWordWrap(false)
    f.next = W.Text(f, 11, T.desc)
    f.next:SetPoint("TOPLEFT", f.status, "BOTTOMLEFT", 0, -5)
    f.next:SetPoint("RIGHT", f, "RIGHT", -90, 0)
    f.next:SetWordWrap(false)
    -- in hand-send mode the line is a button: click it to open chat with the next whisper typed
    f.nextBtn = CreateFrame("Button", nil, f)
    f.nextBtn:SetPoint("TOPLEFT", f.next, "TOPLEFT", -2, 3)
    f.nextBtn:SetPoint("BOTTOMRIGHT", f.next, "BOTTOMRIGHT", 2, -3)
    f.nextBtn:SetScript("OnClick", function() R.SendByHand() end)
    f.nextBtn:SetScript("OnEnter", function(s)
        if not manual then return end
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Send by hand")
        GameTooltip:AddLine("The game is refusing whispers sent by addons, so click to open chat with the whisper typed, then press Enter.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.nextBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.toggle = W.Button(f, 70, 22, "Start", true)
    f.toggle:SetPoint("TOPRIGHT", -8, -(HEADER_H + 10))
    f.toggle:SetScript("OnClick", function()
        if R.running then R.Stop() else R.Start() end
    end)
    -- who to look for (the same choice as on the settings page)
    local lf = W.Text(f, 11, T.dim)
    lf:SetPoint("TOPLEFT", 10, -(HEADER_H + 49))
    lf:SetText("Looking for")
    f.target = W.Dropdown(f, 150, R.TARGETS, function() return db.target end, R.SetTarget)
    f.target:SetPoint("LEFT", lf, "RIGHT", 8, 0)
    f.target:HookScript("OnEnter", function(s)
        if s.open then return end
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine("Looking for " .. R.TargetName(), 1, 0.82, 0)
        if db.targets[db.target] then
            local list = {}
            for _, c in ipairs(CLASSES) do
                if R.Wants(c) and R.ClassName(c) then list[#list + 1] = R.ClassColored(R.ClassName(c), c) end
            end
            GameTooltip:AddLine(table.concat(list, ", "), 1, 1, 1, true)
        end
        GameTooltip:AddLine(R.Msg(), 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine("Classes and message: Settings", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    f.target:HookScript("OnClick", function() GameTooltip:Hide() end)
    local sline = W.Texture(f, "BORDER", T.line)
    sline:SetPoint("TOPLEFT", 8, -(HEADER_H + STRIP_H - 1)); sline:SetPoint("TOPRIGHT", -8, -(HEADER_H + STRIP_H - 1)); sline:SetHeight(1)
    f.empty = W.Text(f, 11, T.dim, "CENTER")
    f.empty:SetPoint("TOP", 0, -(HEADER_H + STRIP_H + 8))
    f.empty:SetText("Players who answer show here.")
    f.more = W.Text(f, 10, T.dim, "CENTER")
    f.others = W.Text(f, 10, T.desc)
    f.others:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    f.others:SetWordWrap(true)

    -- Follow up: header line (click folds it) + small rows
    local fh = CreateFrame("Button", nil, f)
    f.followHead = fh
    fh:SetHeight(LEFT_HEAD)
    fh.line = W.Texture(fh, "BORDER", T.line)
    fh.line:SetPoint("TOPLEFT", 7, 0); fh.line:SetPoint("TOPRIGHT", -7, 0); fh.line:SetHeight(1)
    fh.text = W.Text(fh, 11, T.accent)
    fh.text:SetPoint("LEFT", 10, -1)
    fh.fold = W.Text(fh, 10, T.dim, "RIGHT")
    fh.fold:SetPoint("RIGHT", -10, -1)
    fh:SetScript("OnEnter", function(s) s.fold:SetTextColor(T.accent[1], T.accent[2], T.accent[3]) end)
    fh:SetScript("OnLeave", function(s) s.fold:SetTextColor(T.dim[1], T.dim[2], T.dim[3]) end)
    fh:SetScript("OnClick", function() db.followFolded = not db.followFolded; R.Refresh() end)
    f.followMore = W.Text(f, 10, T.dim, "CENTER")

    -- Left the guild: header line (click folds it) + small rows
    local lh = CreateFrame("Button", nil, f)
    f.leftHead = lh
    lh:SetHeight(LEFT_HEAD)
    lh.line = W.Texture(lh, "BORDER", T.line)
    lh.line:SetPoint("TOPLEFT", 7, 0); lh.line:SetPoint("TOPRIGHT", -7, 0); lh.line:SetHeight(1)
    lh.text = W.Text(lh, 11, T.accent)
    lh.text:SetPoint("LEFT", 10, -1)
    lh.fold = W.Text(lh, 10, T.dim, "RIGHT")
    lh.fold:SetPoint("RIGHT", -10, -1)
    lh:SetScript("OnEnter", function(s) s.fold:SetTextColor(T.accent[1], T.accent[2], T.accent[3]) end)
    lh:SetScript("OnLeave", function(s) s.fold:SetTextColor(T.dim[1], T.dim[2], T.dim[3]) end)
    lh:SetScript("OnClick", function() db.leftFolded = not db.leftFolded; R.Refresh() end)
    f.leftMore = W.Text(f, 10, T.dim, "CENTER")

    -- Guild levels: header line (click folds it) + one row per level bracket
    local vh = CreateFrame("Button", nil, f)
    f.lvHead = vh
    vh:SetHeight(LEFT_HEAD)
    vh.line = W.Texture(vh, "BORDER", T.line)
    vh.line:SetPoint("TOPLEFT", 7, 0); vh.line:SetPoint("TOPRIGHT", -7, 0); vh.line:SetHeight(1)
    vh.text = W.Text(vh, 11, T.accent)
    vh.text:SetPoint("LEFT", 10, -1)
    vh.fold = W.Text(vh, 10, T.dim, "RIGHT")
    vh.fold:SetPoint("RIGHT", -10, -1)
    vh:SetScript("OnEnter", function(s) s.fold:SetTextColor(T.accent[1], T.accent[2], T.accent[3]) end)
    vh:SetScript("OnLeave", function(s) s.fold:SetTextColor(T.dim[1], T.dim[2], T.dim[3]) end)
    vh:SetScript("OnClick", function() db.levelsFolded = not db.levelsFolded; R.Refresh() end)
    vh:Hide()

    local acc, slow = 0, 0
    f:SetScript("OnUpdate", function(_, el)
        acc, slow = acc + el, slow + el
        if slow > 30 then slow = 0; R.Refresh() end -- ages, and yes answers moving to Follow up
        if acc < 0.5 then return end
        acc = 0
        f.status:SetText(StatusText())
        f.next:SetText(NextText())
    end)
end

--------------------------------------------------------------------------------
-- The chat: a panel beside the window with the whole conversation with one player. You read and answer in it,
-- pick a ready-made answer (it goes into the box, nothing is sent until you press Enter or Send), and the
-- /ginvite line to copy sits at the bottom.
--------------------------------------------------------------------------------
local CHAT_W, CHAT_H = 320, 350
local chat, menu
local drafts = setmetatable({}, { __mode = "k" }) -- typed but not sent, per player

local function Field(parent, height)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(height)
    W.Texture(holder, "BACKGROUND", T.field):SetAllPoints()
    holder.edges = W.Border(holder, 1, T.line, "BORDER")
    local eb = CreateFrame("EditBox", nil, holder)
    eb:SetPoint("TOPLEFT", 6, 0); eb:SetPoint("BOTTOMRIGHT", -6, 0)
    eb:SetFontObject(ChatFontNormal)
    eb:SetAutoFocus(false)
    eb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    eb:SetScript("OnEditFocusGained", function() W.SetBorder(holder.edges, T.border) end)
    eb:SetScript("OnEditFocusLost", function(s) W.SetBorder(holder.edges, T.line); s:HighlightText(0, 0) end)
    holder.eb = eb
    return holder
end

-- the list of ready-made answers, opening upward from its button
local function ShowAnswers(btn)
    if menu and menu:IsShown() then menu:Hide(); return end
    if not menu then
        menu = CreateFrame("Frame", nil, chat)
        menu:SetFrameStrata("DIALOG")
        menu:EnableMouse(true)
        W.Texture(menu, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 1 }):SetAllPoints()
        W.Border(menu, 1, T.border, "BORDER")
        menu.rows = {}
        -- a click anywhere else closes it
        menu.catch = CreateFrame("Button", nil, chat)
        menu.catch:SetFrameStrata("HIGH")
        menu.catch:SetAllPoints(UIParent)
        menu.catch:RegisterForClicks("AnyUp")
        menu.catch:SetScript("OnClick", function() menu:Hide() end)
        menu.catch:Hide()
        menu:SetScript("OnShow", function() menu.catch:Show() end)
        menu:SetScript("OnHide", function() menu.catch:Hide() end)
        menu:Hide()
    end
    local list = {}
    for _, a in ipairs(R.Answers()) do list[#list + 1] = { text = R.Fit(a, chat.entry.name, chat.entry.class) } end
    if Trim(db.remind) ~= "" then list[#list + 1] = { text = R.Fit(db.remind, chat.entry.name, chat.entry.class), remind = true } end
    list[#list + 1] = { text = "|cFFFFD100Change these in Settings|r", settings = true }
    for i = 1, max(#list, #menu.rows) do
        local r = menu.rows[i]
        if not r then
            r = CreateFrame("Button", nil, menu)
            r:SetHeight(22)
            r:SetPoint("TOPLEFT", 1, -(3 + (i - 1) * 22)); r:SetPoint("TOPRIGHT", -1, -(3 + (i - 1) * 22))
            r.hl = W.Texture(r, "BACKGROUND", T.selected); r.hl:SetAllPoints(); r.hl:Hide()
            r.label = W.Text(r, 11, T.desc)
            r.label:SetPoint("LEFT", 8, 0); r.label:SetPoint("RIGHT", -8, 0)
            r.label:SetWordWrap(false)
            r:SetScript("OnEnter", function(s)
                s.hl:Show()
                if s.item.settings then return end
                GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
                GameTooltip:AddLine(s.item.text, 1, 1, 1, true)
                GameTooltip:Show()
            end)
            r:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
            r:SetScript("OnClick", function(s)
                menu:Hide()
                if s.item.settings then CUI:OpenConfig("Guild Recruiter") else R.Draft(s.item.text, s.item.remind) end
            end)
            menu.rows[i] = r
        end
        r.item = list[i]
        r:SetShown(list[i] ~= nil)
        if list[i] then r.label:SetText(list[i].text) end
    end
    menu:SetSize(CHAT_W - 16, #list * 22 + 6)
    menu:ClearAllPoints()
    menu:SetPoint("BOTTOMLEFT", btn, "TOPLEFT", 0, 2)
    menu:Show()
end

local function BuildChat()
    local c = CreateFrame("Frame", nil, frame)
    chat = c
    c:SetSize(CHAT_W, CHAT_H)
    c:EnableMouse(true)
    c:Hide()
    W.Texture(c, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.94 }):SetAllPoints()
    W.Border(c, 1, T.border, "BORDER")
    local header = CreateFrame("Frame", nil, c)
    header:SetPoint("TOPLEFT", 1, -1); header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(HEADER_H)
    W.Texture(header, "BACKGROUND", T.header):SetAllPoints()
    local hline = W.Texture(header, "BORDER", T.border)
    hline:SetPoint("BOTTOMLEFT"); hline:SetPoint("BOTTOMRIGHT"); hline:SetHeight(1)
    c.title = W.Text(header, 12, { 1, 1, 1 })
    c.title:SetPoint("LEFT", 10, 0); c.title:SetPoint("RIGHT", -30, 0)
    c.title:SetWordWrap(false)
    local close = CreateFrame("Button", nil, header)
    close:SetSize(22, 22)
    close:SetPoint("RIGHT", -4, 0)
    close.text = W.CloseGlyph(close, { 1, 1, 1 })
    close:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    close:SetScript("OnLeave", function(s) s.text:SetTextColor(1, 1, 1) end)
    close:SetScript("OnClick", function() R.CloseChat() end)
    c.state = W.Text(c, 11, T.desc)
    c.state:SetPoint("TOPLEFT", 10, -(HEADER_H + 7)); c.state:SetPoint("RIGHT", c, "RIGHT", -10, 0)
    c.state:SetWordWrap(false)

    -- the conversation, newest at the bottom; the mouse wheel scrolls it
    local scroll = CreateFrame("ScrollFrame", nil, c)
    c.scroll = scroll
    scroll:SetPoint("TOPLEFT", 10, -(HEADER_H + 26))
    scroll:SetPoint("BOTTOMRIGHT", -10, 112)
    c.page = CreateFrame("Frame", nil, scroll)
    c.page:SetSize(CHAT_W - 20, 10)
    scroll:SetScrollChild(c.page)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(s, delta)
        s:SetVerticalScroll(max(0, min(c.range or 0, (s:GetVerticalScroll() or 0) - delta * 30)))
    end)
    c.lines = {}

    local line = W.Texture(c, "BORDER", T.line)
    line:SetPoint("BOTTOMLEFT", 8, 107); line:SetPoint("BOTTOMRIGHT", -8, 107); line:SetHeight(1)

    -- your answer
    c.send = W.Button(c, 50, 24, "Send", true)
    c.send:SetPoint("BOTTOMRIGHT", -8, 78)
    c.input = Field(c, 24)
    c.input:SetPoint("BOTTOMLEFT", 8, 78)
    c.input:SetPoint("RIGHT", c.send, "LEFT", -6, 0)
    local eb = c.input.eb
    eb:SetMaxLetters(MAX_CHAT)
    local function SendIt()
        local e = c.entry
        if not e then return end
        local ok, why = R.Say(e, eb:GetText() or "", c.remind)
        if ok then
            eb:SetText(""); drafts[e] = nil; c.remind = nil; c.problem = nil
            eb:ClearFocus()
        elseif why then
            c.problem = why
        end
        R.PaintChat()
    end
    c.send:SetScript("OnClick", SendIt)
    eb:SetScript("OnEnterPressed", SendIt)
    eb:SetScript("OnTextChanged", function(s, user)
        local text = s:GetText() or ""
        if c.entry then drafts[c.entry] = text ~= "" and text or nil end
        if text == "" then c.remind = nil end
        if user then c.problem = nil end
        R.PaintNote()
    end)
    local ready = W.Button(c, 124, 20, "Ready answers")
    c.ready = ready
    ready:SetPoint("BOTTOMLEFT", 8, 53)
    ready.label:ClearAllPoints()
    ready.label:SetPoint("LEFT", 10, 0)
    ready:SetScript("OnMouseDown", nil); ready:SetScript("OnMouseUp", nil) -- the label stays left here
    W.Glyph(ready, "up", 9, T.accent, 1.5):SetPoint("RIGHT", -9, 0)
    ready:SetScript("OnClick", ShowAnswers)
    c.note = W.Text(c, 10, T.dim, "RIGHT")
    c.note:SetPoint("BOTTOMRIGHT", -10, 58)
    c.note:SetPoint("LEFT", ready, "RIGHT", 8, 0)
    c.note:SetWordWrap(false)

    -- the invite: only a line you paste into chat yourself works
    local line2 = W.Texture(c, "BORDER", T.line)
    line2:SetPoint("BOTTOMLEFT", 8, 47); line2:SetPoint("BOTTOMRIGHT", -8, 47); line2:SetHeight(1)
    c.tip = W.Text(c, 10, T.desc)
    c.tip:SetPoint("BOTTOMLEFT", 10, 32); c.tip:SetPoint("RIGHT", c, "RIGHT", -10, 0)
    c.tip:SetWordWrap(false)
    c.copy = Field(c, 22)
    c.copy:SetPoint("BOTTOMLEFT", 8, 7); c.copy:SetPoint("BOTTOMRIGHT", -8, 7)
    local cb = c.copy.eb
    cb:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
    cb:SetScript("OnTextChanged", function(s, user) if user then s:SetText(c.copyText or ""); s:HighlightText() end end)
    cb:HookScript("OnEditFocusGained", function(s) s:HighlightText() end)
    cb:SetScript("OnMouseUp", function(s) s:HighlightText() end)
    -- copied: let go of the box, so the next Enter opens the chat
    cb:SetScript("OnKeyUp", function(s, key)
        if key == "C" and IsControlKeyDown() then s:ClearFocus(); c.copied = c.entry; R.PaintChat() end
    end)
end

function R.FocusInvite()
    if not (chat and chat.copy:IsShown()) then return end
    chat.copied = nil
    R.PaintChat()
    chat.copy.eb:SetFocus()
    chat.copy.eb:HighlightText()
end
-- beside the window: on the right, or on the left when there is no room
function R.PlaceChat()
    if not chat then return end
    local right, top = frame:GetRight() or 0, frame:GetTop() or CHAT_H
    local side = right + 6 + CHAT_W <= UIParent:GetWidth()
    local v = top >= CHAT_H and "TOP" or "BOTTOM"
    chat:ClearAllPoints()
    if side then chat:SetPoint(v .. "LEFT", frame, v .. "RIGHT", 6, 0)
    else chat:SetPoint(v .. "RIGHT", frame, v .. "LEFT", -6, 0) end
end

function R.OpenChat(e)
    if not frame then R.closed = false; R.Refresh(true) end
    if not frame then return end
    if not chat then BuildChat() end
    if chat.entry ~= e then
        if menu then menu:Hide() end
        chat.entry, chat.problem, chat.remind, chat.copied, chat.count = nil, nil, nil, nil, nil
        chat.input.eb:SetText(drafts[e] or "")
        chat.entry = e
    end
    e.unread = nil
    R.PlaceChat()
    chat:Show()
    R.Refresh()
end
function R.CloseChat()
    if not chat then return end
    if menu then menu:Hide() end
    chat:Hide()
    chat.entry = nil
    R.Refresh()
end
function R.ChatOn(e) return chat ~= nil and chat.entry == e and chat:IsVisible() end

-- put a text in the answer box, ready to change or send
function R.Draft(text, remind)
    chat.input.eb:SetText(text)
    chat.remind, chat.problem = remind, nil
    chat.input.eb:SetFocus()
    chat.input.eb:SetCursorPosition(#text)
    R.PaintNote()
end
function R.Remind(e)
    R.OpenChat(e)
    R.Draft(R.Fit(db.remind, e.name, e.class), true)
end

function R.PaintNote()
    if not chat then return end
    if chat.problem then chat.note:SetText("|cFFFF7373" .. chat.problem .. "|r"); return end
    local n = #(chat.input.eb:GetText() or "")
    chat.note:SetText(n == 0 and "" or ((n > MAX_CHAT and "|cFFFF7373" or "|cFF999999") .. n .. " of " .. MAX_CHAT .. "|r"))
end

function R.PaintChat()
    local e = chat and chat.entry
    if not e then return end
    if InBox(e.name) ~= e then R.CloseChat(); return end -- joined, or taken off the list
    chat.title:SetText(ClassColored(e.name, e.class) .. (e.lvl and ("  |cFF999999" .. e.lvl .. "|r") or ""))
    local was, sure = R.RemovedBefore(e.name)
    if was then chat.state:SetText("|cFFFF7373" .. R.RemovedText(was, sure) .. "|r")
    else
        local text, t = R.StateOf(e)
        chat.state:SetText(text .. "  |cFF999999" .. AgoText(t) .. "|r")
    end
    -- the messages
    local log, y, day = R.History(e), 0, nil
    local n = 0
    local function Line(text)
        n = n + 1
        local fs = chat.lines[n]
        if not fs then
            fs = W.Text(chat.page, 12, T.desc)
            fs:SetWidth(CHAT_W - 20)
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(true)
            fs:SetSpacing(2)
            chat.lines[n] = fs
        end
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", 0, -y)
        fs:SetText(text)
        fs:Show()
        y = y + (fs:GetStringHeight() or 14) + 5
    end
    for _, m in ipairs(log) do
        local d = date("%d %b", m.t or 0):gsub("^0", "")
        if d ~= day then day = d; Line("|cFF777777" .. d .. "|r") end
        local at = "|cFF777777" .. date("%H:%M", m.t or 0) .. "|r  "
        if m.s then Line(at .. "|cFFFF7373" .. (m.m or "") .. "|r")
        elseif m.o then Line(at .. "|cFF999999You:|r " .. (m.m or "") .. (m.u and "  |cFF777777(not confirmed)|r" or ""))
        else Line(at .. "|cFFFFD100" .. ((e.name or ""):match("^(%S+)") or "?") .. ":|r " .. (m.m or "")) end
    end
    for i = n + 1, #chat.lines do chat.lines[i]:Hide() end
    chat.page:SetHeight(max(y, 10))
    chat.range = max(0, y - (chat.scroll:GetHeight() or 0))
    local newest = log[#log]
    if chat.count ~= newest then -- something new: go to the bottom
        chat.count = newest
        if chat.scroll.UpdateScrollChildRect then chat.scroll:UpdateScrollChildRect() end
        chat.scroll:SetVerticalScroll(chat.range)
    end
    -- the invite line
    local can = CanGuildInvite and CanGuildInvite()
    chat.copyText = can and ("/ginvite " .. e.name) or ""
    if chat.copy.eb:GetText() ~= chat.copyText then chat.copy.eb:SetText(chat.copyText) end
    chat.copy:SetShown(can and true or false)
    if not can then chat.tip:SetText("|cFF999999Your guild rank can't invite.|r")
    elseif chat.copied == e then chat.tip:SetText("|cFF33FF66Copied.|r  Now press Enter, Ctrl+V, Enter")
    else chat.tip:SetText("|cFFFFD100Invite:|r  click the line, Ctrl+C, then Enter, Ctrl+V, Enter") end
    R.PaintNote()
end

--------------------------------------------------------------------------------
-- Follow up: said yes, not in the guild yet
--------------------------------------------------------------------------------
local FOLLOW_ROW, MAX_FOLLOW = 22, 8
local followRows = {}
local function MakeFollowRow(i)
    local r = CreateFrame("Button", nil, frame)
    r:SetHeight(FOLLOW_ROW)
    r.hl = W.Texture(r, "BACKGROUND", T.hover); r.hl:SetAllPoints(); r.hl:Hide()
    r.x = CreateFrame("Button", nil, r)
    r.x:SetSize(18, 18)
    r.x:SetPoint("RIGHT", -6, 0)
    r.x.text = W.CloseGlyph(r.x, T.dim, true)
    r.x:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    r.x:SetScript("OnLeave", function(s) s.text:SetTextColor(T.dim[1], T.dim[2], T.dim[3]) end)
    r.x:SetScript("OnClick", function() if r.entry then R.Remove(r.entry.name) end end)
    r.ask = W.Button(r, 58, 18, "Remind")
    r.ask:SetPoint("RIGHT", r.x, "LEFT", -4, 0)
    r.ask:SetScript("OnClick", function() if r.entry then R.Remind(r.entry) end end)
    r.age = W.Text(r, 10, T.dim, "RIGHT")
    r.age:SetPoint("RIGHT", r.ask, "LEFT", -8, 0)
    r.name = W.Text(r, 11, { 1, 1, 1 })
    r.name:SetPoint("LEFT", 10, 0)
    r.name:SetPoint("RIGHT", r.age, "LEFT", -8, 0)
    r.name:SetWordWrap(false)
    r:SetScript("OnEnter", function(s)
        s.hl:Show()
        local e = s.entry
        if not e then return end
        GameTooltip:SetOwner(s, "ANCHOR_LEFT")
        GameTooltip:AddLine(e.name, 1, 0.82, 0)
        GameTooltip:AddLine('"' .. (e.text or "") .. '"  ' .. AgoText(e.t), 1, 1, 1, true)
        if e.invited then GameTooltip:AddLine("Invited " .. AgoText(e.invited), T.desc[1], T.desc[2], T.desc[3]) end
        if e.reminded then GameTooltip:AddLine("Reminded " .. AgoText(e.reminded), T.desc[1], T.desc[2], T.desc[3]) end
        if e.maybeIn then GameTooltip:AddLine("Someone with this first name is in the guild. It may be them.", 1, 0.82, 0, true) end
        local was, sure = R.RemovedBefore(e.name)
        if was then GameTooltip:AddLine(R.RemovedText(was, sure), 1, 0.45, 0.45, true) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click to open the chat. Remind types your reminder there; you send it. x takes them off the list.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
    r:SetScript("OnClick", function(s) if s.entry then R.ToggleChat(s.entry) end end)
    followRows[i] = r
    return r
end
function R.ToggleChat(e) if R.ChatOn(e) then R.CloseChat() else R.OpenChat(e) end end

-- the Follow up section under the replies; returns the new window height
function R.PaintFollow(y)
    local list = {}
    for _, e in ipairs(Box()) do if R.Ours(e) and R.Following(e) then list[#list + 1] = e end end
    -- the ones who heard nothing for longest first
    table.sort(list, function(a, b)
        local _, ta = R.StateOf(a)
        local _, tb = R.StateOf(b)
        if ta ~= tb then return ta < tb end
        return a.name < b.name
    end)
    local fh = frame.followHead
    fh:SetShown(#list > 0)
    local shown = 0
    if #list > 0 then
        fh:ClearAllPoints()
        fh:SetPoint("TOPLEFT", 1, -y); fh:SetPoint("TOPRIGHT", -1, -y)
        fh.text:SetText("Follow up  |cFF999999(" .. #list .. " said yes, not in the guild yet)|r")
        fh.fold:SetText(db.followFolded and "Show" or "Hide")
        y = y + LEFT_HEAD
        if not db.followFolded then shown = min(#list, MAX_FOLLOW) end
    end
    for i = 1, max(shown, #followRows) do
        local e = i <= shown and list[i] or nil
        local r = followRows[i] or (e and MakeFollowRow(i))
        if r then
            r.entry = e
            r:SetShown(e ~= nil)
            if e then
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", 1, -(y + (i - 1) * FOLLOW_ROW))
                r:SetPoint("TOPRIGHT", -1, -(y + (i - 1) * FOLLOW_ROW))
                local text, t = R.StateOf(e)
                r.name:SetText(ClassColored(e.name, e.class) .. "  " .. (e.maybeIn and "|cFFFFD100in the guild?|r" or text))
                r.age:SetText(Ago(t))
            end
        end
    end
    y = y + shown * FOLLOW_ROW
    if shown > 0 and #list > shown then
        frame.followMore:ClearAllPoints()
        frame.followMore:SetPoint("TOP", 0, -(y + 2))
        frame.followMore:SetText("+" .. (#list - shown) .. " more")
        frame.followMore:Show()
        y = y + 16
    else
        frame.followMore:Hide()
    end
    if #list > 0 then y = y + 4 end
    return y
end

function R.Refresh(show)
    if not frame then
        if not show and not R.running then return end
        BuildWindow()
    end
    PruneBox()
    local box = Box()
    if show and not R.closed then frame:Show() end
    if not frame:IsShown() then return end
    frame.toggle:SetLabel(R.running and "Stop" or "Start")
    frame.status:SetText(StatusText())
    frame.next:SetText(NextText())
    -- interested first, then questions; newest first inside each
    local list = {}
    for _, e in ipairs(box) do if R.Ours(e) and not R.Following(e) then list[#list + 1] = e end end
    table.sort(list, function(a, b)
        if (a.kind == "yes") ~= (b.kind == "yes") then return a.kind == "yes" end
        if (a.t or 0) ~= (b.t or 0) then return (a.t or 0) > (b.t or 0) end
        return a.name < b.name
    end)
    local canInvite = CanGuildInvite and CanGuildInvite()
    local shown = min(#list, MAX_ROWS)
    for i = 1, max(shown, #rows) do
        local e = list[i]
        local r = rows[i] or (e and MakeRow(i))
        if r then
            r.entry = e
            r:SetShown(e ~= nil and i <= shown)
            if e and i <= shown then
                local color = e.kind == "yes" and "|cFFFFD100" or "|cFFFFFFFF"
                local tag = e.declined and "  |cFFFF5555declined|r" or (e.invited and "  |cFF33FF66invited|r" or "")
                local was, sure = R.RemovedBefore(e.name)
                if was and tag == "" then tag = sure and "  |cFFFF7373removed before|r" or "  |cFFFF7373removed before?|r" end
                r.name:SetText(ClassColored(e.name, e.class) .. (e.kind == "yes" and "  " .. color .. "wants to join|r" or "  " .. color .. "replied|r") .. tag)
                r.say:SetText('"' .. (e.text or "") .. '"')
                r.new:SetShown(e.unread and true or false)
                r.age:SetText(Ago(e.t))
                r.inv:SetActive(canInvite and true or false)
            end
        end
    end
    frame.empty:SetShown(#list == 0)
    local h = HEADER_H + STRIP_H + (shown > 0 and shown * ROW_H + 6 or 30)
    if #list > shown then
        frame.more:ClearAllPoints()
        frame.more:SetPoint("TOP", 0, -(HEADER_H + STRIP_H + shown * ROW_H + 4))
        frame.more:SetText("+" .. (#list - shown) .. " more (take some off the list)")
        frame.more:Show()
        h = h + 16
    else
        frame.more:Hide()
    end
    h = R.PaintFollow(h)
    h = R.PaintOthers(h)
    h = R.PaintLeft(h)
    h = R.PaintLevels(h)
    frame:SetHeight(h)
    R.PaintChat()
end

-- "Also recruiting: Name 10-19, ..." under the replies (guildies running Cys's UI's recruiter right now)
function R.PaintOthers(y)
    local list = Others()
    if #list == 0 then frame.others:Hide(); return y end
    local parts = {}
    for _, o in ipairs(list) do parts[#parts + 1] = "|cFFFFFFFF" .. o.name .. "|r " .. o.lo .. "-" .. o.hi end
    frame.others:ClearAllPoints()
    frame.others:SetPoint("TOPLEFT", 10, -(y + 2))
    frame.others:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
    frame.others:SetText("|cFF33FF66Also recruiting:|r  " .. table.concat(parts, ",  "))
    frame.others:Show()
    return y + max(14, frame.others:GetStringHeight()) + 8
end

-- the Left the guild section under the replies; returns the new window height
function R.PaintLeft(y)
    PruneLeft()
    local list = db.leftShow and Left() or {}
    local lh = frame.leftHead
    local shown = 0
    if #list > 0 then
        lh:ClearAllPoints()
        lh:SetPoint("TOPLEFT", 1, -y); lh:SetPoint("TOPRIGHT", -1, -y)
        lh.text:SetText("Left the guild  |cFF999999(" .. #list .. ")|r")
        lh.fold:SetText(db.leftFolded and "Show" or "Hide")
        lh:Show()
        y = y + LEFT_HEAD
        if not db.leftFolded then shown = min(#list, MAX_LEFT) end
    else
        lh:Hide()
    end
    for i = 1, max(shown, #leftRows) do
        local e = i <= shown and list[i] or nil
        local r = leftRows[i] or (e and MakeLeftRow(i))
        if r then
            r.entry = e
            r:SetShown(e ~= nil)
            if e then
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", 1, -(y + (i - 1) * LEFT_ROW))
                r:SetPoint("TOPRIGHT", -1, -(y + (i - 1) * LEFT_ROW))
                r.name:SetText(LeftLine(e))
                r.age:SetText(Ago(e.t))
            end
        end
    end
    y = y + shown * LEFT_ROW
    if shown > 0 and #list > shown then
        frame.leftMore:ClearAllPoints()
        frame.leftMore:SetPoint("TOP", 0, -(y + 2))
        frame.leftMore:SetText("+" .. (#list - shown) .. " more")
        frame.leftMore:Show()
        y = y + 16
    else
        frame.leftMore:Hide()
    end
    if #list > 0 then y = y + 4 end
    return y
end

local function MakeLevelRow(i)
    local r = CreateFrame("Button", nil, frame)
    r:SetHeight(LV_ROW)
    r.hl = W.Texture(r, "BACKGROUND", T.hover); r.hl:SetAllPoints(); r.hl:Hide()
    r.label = W.Text(r, 10, T.desc, "RIGHT")
    r.label:SetPoint("LEFT", 10, 0)
    r.label:SetWidth(38)
    r.track = W.Texture(r, "BORDER", T.line)
    r.track:SetPoint("LEFT", 56, 0)
    r.track:SetSize(LV_BAR, 7)
    r.bar = r:CreateTexture(nil, "ARTWORK")
    r.bar:SetPoint("LEFT", r.track, "LEFT")
    r.bar:SetHeight(7)
    r.num = W.Text(r, 10, { 1, 1, 1 })
    r.num:SetPoint("LEFT", r.track, "RIGHT", 8, 0)
    r.tag = W.Text(r, 10, T.accent)
    r.tag:SetPoint("LEFT", r.num, "RIGHT", 6, 0)
    r:SetScript("OnEnter", function(s)
        s.hl:Show()
        local b = s.entry
        if not b then return end
        GameTooltip:SetOwner(s, "ANCHOR_LEFT")
        GameTooltip:AddLine("Levels " .. (b.lo == b.hi and b.lo or (b.lo .. "-" .. b.hi)) .. ":  " .. b.n .. (b.n == 1 and " member" or " members")
            .. (b.pct and ("  (" .. b.pct .. "%)") or ""), 1, 0.82, 0)
        table.sort(b.list, function(x, y)
            if (x.l or 0) ~= (y.l or 0) then return (x.l or 0) > (y.l or 0) end
            return (x.n or "") < (y.n or "")
        end)
        for k = 1, min(#b.list, 15) do
            local e = b.list[k]
            GameTooltip:AddDoubleLine(ClassColored(e.n or "?", e.c), tostring(e.l or ""), 1, 1, 1, 0.7, 0.7, 0.7)
        end
        if #b.list > 15 then GameTooltip:AddLine("+" .. (#b.list - 15) .. " more", 0.6, 0.6, 0.6) end
        local who = {}
        for _, o in ipairs(Others()) do
            if o.lo <= b.hi and o.hi >= b.lo then who[#who + 1] = o.name .. " (" .. o.lo .. "-" .. o.hi .. ")" end
        end
        if #who > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Also recruiting these levels: " .. table.concat(who, ", "), 0.2, 1, 0.4, true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click to recruit levels " .. b.lo .. "-" .. b.hi .. ".", T.accent[1], T.accent[2], T.accent[3])
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
    r:SetScript("OnClick", function(s) if s.entry then R.RecruitBracket(s.entry.lo, s.entry.hi) end end)
    lvRows[i] = r
    return r
end

-- the Guild levels section at the bottom; returns the new window height
function R.PaintLevels(y)
    local lh = frame.lvHead
    local list, total = R.Levels()
    local show = db.levelsShow and total > 0
    lh:SetShown(show)
    local n = 0
    if show then
        lh:ClearAllPoints()
        lh:SetPoint("TOPLEFT", 1, -y); lh:SetPoint("TOPRIGHT", -1, -y)
        local days = db.levelsDays or 14
        lh.text:SetText("Guild levels  |cFF999999(" .. total .. " seen in " .. days .. (days == 1 and " day" or " days") .. ")|r")
        lh.fold:SetText(db.levelsFolded and "Show" or "Hide")
        y = y + LEFT_HEAD
        if not db.levelsFolded then n = #list end
    end
    local top = 0
    for _, b in ipairs(list) do top = max(top, b.n) end
    -- who else is recruiting exactly a bracket's levels shows next to it
    local exact = {}
    for _, o in ipairs(Others()) do
        local k = o.lo .. "-" .. o.hi
        exact[k] = exact[k] and (exact[k] .. ", " .. o.name) or o.name
    end
    for i = 1, max(n, #lvRows) do
        local b = i <= n and list[i] or nil
        local r = lvRows[i] or (b and MakeLevelRow(i))
        if r then
            r.entry = b
            r:SetShown(b ~= nil)
            if b then
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", 1, -(y + (i - 1) * LV_ROW))
                r:SetPoint("TOPRIGHT", -1, -(y + (i - 1) * LV_ROW))
                r.label:SetText(b.lo == b.hi and tostring(b.lo) or (b.lo .. "-" .. b.hi))
                local w = top > 0 and floor(LV_BAR * b.n / top + 0.5) or 0
                r.bar:SetWidth(max(w, 1))
                r.bar:SetShown(b.n > 0)
                if b.few then r.bar:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 0.95)
                else r.bar:SetColorTexture(0.55, 0.55, 0.55, 0.8) end
                b.pct = total > 0 and floor(100 * b.n / total + 0.5) or 0
                r.num:SetText(b.n .. "  |cFF999999" .. b.pct .. "%|r")
                local here = db.lo == b.lo and db.hi == b.hi
                local them = exact[b.lo .. "-" .. b.hi]
                local tag = here and "|cFF33FF66recruiting|r" or (b.few and "few" or "")
                if them then tag = (tag ~= "" and (tag .. "  ") or "") .. "|cFF33FF66" .. them .. "|r" end
                r.tag:SetText(tag)
            end
        end
    end
    y = y + n * LV_ROW
    if show then y = y + 6 end
    return y
end

function R.Toggle()
    if frame and frame:IsShown() then frame:Hide(); R.closed = true
    else R.closed = false; R.Refresh(true); if not frame then BuildWindow(); R.Refresh(true) end end
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
ev:RegisterEvent("WHO_LIST_UPDATE")
ev:RegisterEvent("CHAT_MSG_WHISPER")
ev:RegisterEvent("CHAT_MSG_WHISPER_INFORM")
ev:RegisterEvent("CHAT_MSG_SYSTEM")
ev:RegisterEvent("CHAT_MSG_ADDON")
ev:RegisterEvent("PLAYER_GUILD_UPDATE")
ev:RegisterEvent("GUILD_ROSTER_UPDATE")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("ADDON_ACTION_FORBIDDEN")
ev:RegisterEvent("ADDON_ACTION_BLOCKED")
if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
ev:SetScript("OnEvent", function(_, e, a1, a2, a3, a4)
    if e == "WHO_LIST_UPDATE" then
        OnWho()
    elseif e == "CHAT_MSG_WHISPER_INFORM" then
        R.OnWhisperSent(a2)
        pcall(R.Sent, a1, a2)
    elseif e == "CHAT_MSG_WHISPER" then
        pcall(OnWhisper, a1, a2)
    elseif e == "CHAT_MSG_SYSTEM" then
        pcall(OnSystem, a1)
    elseif e == "CHAT_MSG_ADDON" then
        if a1 == PREFIX and type(a2) == "string" and not Secret(a2) then
            local k = a2:match("^W:(.+)$")
            if k then welcomeTimers[k] = nil end -- someone else is welcoming them
            local who = type(a4) == "string" and not Secret(a4) and Short(a4) or nil
            if who and who ~= "" and not IsMe(who) then
                local lo, hi = a2:match("^R:(%d+):(%d+)$")
                if lo then
                    others[who] = { lo = tonumber(lo), hi = tonumber(hi), t = GetTime() }
                    if R.Refresh then R.Refresh() end
                elseif a2 == "X" then
                    others[who] = nil
                    if R.Refresh then R.Refresh() end
                elseif a2 == "Q" and R.running then
                    C_Timer.After(math.random() * 3, Announce)
                end
            end
        end
    elseif e == "GUILD_ROSTER_UPDATE" then
        RosterSoon()
    elseif e == "PLAYER_ENTERING_WORLD" then
        if a1 or a2 then -- login or /reload: ask the server for the roster once we are settled
            C_Timer.After(8, function()
                if IsInGuild() and C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
                RosterSoon()
                Send("Q") -- who else is recruiting right now?
            end)
        end
    elseif e == "PLAYER_GUILD_UPDATE" then
        if R.running and not IsInGuild() then R.Stop("You left your guild") end
    elseif e == "ADDON_ACTION_FORBIDDEN" or e == "ADDON_ACTION_BLOCKED" then
        if a1 == "CysUI" and type(a2) == "string" then
            if a2:find("SendWho") then lastNote = "The game refused the search"
            elseif a2:find("SendChatMessage") then whisperBlocked = true end
        end
    end
end)

SLASH_CYSRECRUIT1 = "/cuirecruit"
SlashCmdList.CYSRECRUIT = function(msg)
    msg = (msg or ""):lower():match("^%s*(%S*)") or ""
    if msg == "start" then R.Start()
    elseif msg == "stop" then R.Stop()
    elseif msg == "next" then R.Step()
    elseif msg == "reset" then wipe(Contacted()); Print("Guild Recruiter: whisper history cleared for this realm.")
    elseif msg == "left" then
        PruneLeft()
        local list = Left()
        if #list == 0 then Print("Guild Recruiter: nobody left the guild in the last " .. db.leftDays .. " days.") end
        for _, e in ipairs(list) do Print(LeftLine(e) .. "  |cFF999999" .. AgoText(e.t) .. "|r") end
    elseif msg == "follow" then
        PruneBox()
        local n = 0
        for _, e in ipairs(Box()) do
            if R.Ours(e) and R.Following(e) then
                local text, t = R.StateOf(e)
                n = n + 1
                Print(NameLink(e.name) .. "  " .. text .. "  |cFF999999" .. AgoText(t) .. "|r")
            end
        end
        if n == 0 then Print("Guild Recruiter: nobody to follow up.") end
    elseif msg == "levels" then
        local list, total = R.Levels()
        if total == 0 then Print("Guild Recruiter: no guild roster read yet (open the guild window once).") return end
        Print("Guild Recruiter: members per level (seen in the last " .. db.levelsDays .. " days, alts included):")
        for _, b in ipairs(list) do
            Print("  " .. (b.lo == b.hi and b.lo or (b.lo .. "-" .. b.hi)) .. ": " .. b.n .. "  |cFF999999(" .. floor(100 * b.n / total + 0.5) .. "%)|r"
                .. (b.few and "  |cFFFFD100few|r" or ""))
        end
    else R.Toggle() end
end

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
local function MessageBox(page, width, height, get, set)
    local holder = CreateFrame("Frame", nil, page)
    holder:SetSize(width, height)
    W.Texture(holder, "BACKGROUND", T.field):SetAllPoints()
    W.Border(holder, 1, T.border, "BORDER")
    local eb = CreateFrame("EditBox", nil, holder)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(255)
    eb:SetFontObject(ChatFontNormal)
    eb:SetPoint("TOPLEFT", 6, -5)
    eb:SetPoint("BOTTOMRIGHT", -6, 5)
    eb:SetWidth(width - 12)
    eb:SetText(get() or "")
    eb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    eb:SetScript("OnTextChanged", function(s, user) if user then set(((s:GetText() or ""):gsub("[\r\n]+", " "))) end end)
    holder:EnableMouse(true)
    holder:SetScript("OnMouseDown", function() eb:SetFocus() end)
    holder.eb = eb
    return holder
end

-- one button per class: lit in the class color when we look for it, grey when not
function R.ClassButtons(page, width)
    local box = CreateFrame("Frame", nil, page)
    local gap, per = 4, 5
    local w = floor((width - (per - 1) * gap) / per)
    box:SetSize(width, 48)
    box.btns = {}
    for i, class in ipairs(CLASSES) do
        local b = CreateFrame("Button", nil, box)
        b:SetSize(w, 22)
        b:SetPoint("TOPLEFT", ((i - 1) % per) * (w + gap), -floor((i - 1) / per) * 26)
        b.bg = W.Texture(b, "BACKGROUND", T.field); b.bg:SetAllPoints()
        b.edges = W.Border(b, 1, T.line, "BORDER")
        b.text = W.Text(b, 11, T.dim, "CENTER")
        b.text:SetPoint("CENTER")
        b.text:SetText(R.ClassName(class) or class)
        function b:Paint()
            local on = R.Wants(class)
            local c = on and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
            local r, g, bl = T.dim[1], T.dim[2], T.dim[3]
            if on then r, g, bl = T.text[1], T.text[2], T.text[3] end
            if c then r, g, bl = c.r, c.g, c.b end
            self.text:SetTextColor(r, g, bl)
            W.SetBorder(self.edges, self.hot and T.glow or on and { r, g, bl, 0.6 } or T.line)
        end
        b:SetScript("OnEnter", function(s) s.hot = true; s:Paint() end)
        b:SetScript("OnLeave", function(s) s.hot = false; s:Paint() end)
        b:SetScript("OnClick", function() R.ToggleClass(class) end)
        box.btns[i] = b
    end
    function box:Paint()
        local pick = db.targets[db.target] ~= nil -- Everyone: nothing to pick
        self:SetAlpha(pick and 1 or 0.45)
        for _, b in ipairs(self.btns) do
            if pick then b:Enable() else b:Disable(); b.hot = false end
            b:Paint()
        end
    end
    box:Paint()
    return box
end

CUI:RegisterPage("Guild Recruiter", function(page)
    local width = 480
    local y = -4
    W.Header(page, "Guild Recruiter", width):SetPoint("TOPLEFT", 0, y)
    local open = W.Button(page, 130, 22, "Open the window", true)
    open:SetPoint("TOPLEFT", 4, y - 30)
    open:SetScript("OnClick", function() R.closed = false; if not frame then BuildWindow() end; frame:Show(); R.Refresh(true) end)
    local reset = W.Button(page, 170, 22, "Clear whisper history")
    reset:SetPoint("LEFT", open, "RIGHT", 8, 0)
    reset:SetScript("OnClick", function() wipe(Contacted()); Print("Guild Recruiter: whisper history cleared for this realm.") end)

    y = y - 66
    W.Header(page, "Who to find", width):SetPoint("TOPLEFT", 0, y)
    local target = W.Dropdown(page, 240, R.TARGETS, function() return db.target end, R.SetTarget, "Looking for: ")
    target:SetPoint("TOPLEFT", 4, y - 28)
    local ch = W.Text(page, 11, T.desc)
    ch:SetPoint("TOPLEFT", 4, y - 58)
    ch:SetWidth(width - 8); ch:SetJustifyH("LEFT")
    local classes = R.ClassButtons(page, width - 8)
    classes:SetPoint("TOPLEFT", 4, y - 76)
    y = y - 106
    W.Stepper(page, "Lowest level", function() return db.lo end, function(v) db.lo = v; BuildSearches() end, 1, MaxLevel(), 1)
        :SetPoint("TOPLEFT", 4, y - 28)
    W.Stepper(page, "Highest level", function() return db.hi end, function(v) db.hi = v; BuildSearches() end, 1, MaxLevel(), 1)
        :SetPoint("TOPLEFT", 4, y - 54)
    W.Stepper(page, "Don't whisper the same player again for", function() return db.days end, function(v) db.days = v end, 1, 30, 1, " days")
        :SetPoint("TOPLEFT", 4, y - 80)

    y = y - 116
    W.Header(page, "Your whisper", width):SetPoint("TOPLEFT", 0, y)
    local forWho = W.Text(page, 11, T.desc)
    forWho:SetPoint("TOPLEFT", 4, y - 27)
    forWho:SetWidth(width - 8); forWho:SetJustifyH("LEFT")
    y = y - 18
    local msgBox = MessageBox(page, width - 8, 58, R.Msg, function(v)
        local t = db.targets[db.target]
        if t then t.msg = v else db.msg = v end
    end)
    msgBox:SetPoint("TOPLEFT", 4, y - 26)
    local hint = W.Text(page, 11, T.desc)
    hint:SetPoint("TOPLEFT", 4, y - 90)
    hint:SetWidth(width)
    hint:SetJustifyH("LEFT")
    -- length with an ordinary name filled in; over the limit the name is shortened (R.Fit)
    local function Hint()
        local n = #Trim(Fill(R.Msg(), "Firstname Lastname", "WARLOCK"))
        hint:SetText("{first}, {name}, {class} and {guild} are filled in for you.  "
            .. (n > MAX_CHAT and "|cFFFF9F43" or "|cFF999999") .. "Length: " .. n .. " of " .. MAX_CHAT .. "|r")
    end
    Hint()
    msgBox.eb:HookScript("OnTextChanged", Hint)
    local def = W.Button(page, 110, 20, "Default text")
    def:SetPoint("TOPRIGHT", page, "TOPLEFT", width - 4, y + 16)
    def:SetScript("OnClick", function()
        local t = db.targets[db.target]
        if t then t.msg = R.TARGET_MSG[db.target] else db.msg = DEFAULT_MSG end
        msgBox.eb:SetText(R.Msg())
    end)
    function R.PaintTarget()
        local pick = db.targets[db.target] ~= nil
        target:Refresh()
        classes:Paint()
        ch:SetText(pick and "Only these classes get a whisper. Click one to switch it on or off:" or "Every class gets a whisper.")
        forWho:SetText("Used while looking for |cFFFFD100" .. R.TargetName() .. "|r. Each choice above keeps its own text.")
        if msgBox.eb:GetText() ~= R.Msg() then msgBox.eb:SetText(R.Msg()) end
        Hint()
    end
    R.PaintTarget()
    W.Stepper(page, "Seconds between whispers", function() return db.gap end, function(v) db.gap = v end, 5, 60, 1, " s")
        :SetPoint("TOPLEFT", 4, y - 112)
    W.Stepper(page, "Stop after this many whispers", function() return db.cap end, function(v) db.cap = v end, 10, 200, 10)
        :SetPoint("TOPLEFT", 4, y - 138)
    local hide = W.Checkbox(page, "Hide my recruiting whispers in chat", function() return db.hideSent end, function(v) db.hideSent = v end)
    hide:SetPoint("TOPLEFT", 4, y - 166)
    local note = W.Checkbox(page, "Tell me in chat when a player wants to join", function() return db.chatNote end, function(v) db.chatNote = v end)
    note:SetPoint("TOPLEFT", 4, y - 190)

    y = y - 224
    W.Header(page, "New members", width):SetPoint("TOPLEFT", 0, y)
    local wel = W.Checkbox(page, "Welcome new members in guild chat", function() return db.welcome end, function(v) db.welcome = v end)
    wel:SetPoint("TOPLEFT", 4, y - 26)
    MessageBox(page, width - 8, 40, function() return db.welcomeMsg end, function(v) db.welcomeMsg = v end):SetPoint("TOPLEFT", 4, y - 52)

    y = y - 104
    W.Header(page, "Your answers", width):SetPoint("TOPLEFT", 0, y)
    local boxes = {}
    local defA = W.Button(page, 110, 20, "Default text")
    defA:SetPoint("TOPRIGHT", page, "TOPLEFT", width - 4, y - 2)
    local ah = W.Text(page, 11, T.desc)
    ah:SetPoint("TOPLEFT", 4, y - 28)
    ah:SetWidth(width); ah:SetJustifyH("LEFT")
    ah:SetText("Under Ready answers in the chat beside the window. {first}, {name} and {guild} work here too; leave one empty to hide it.")
    for i = 1, 5 do
        boxes[i] = MessageBox(page, width - 8, 38, function() return db.answers[i] end, function(v) db.answers[i] = v end)
        boxes[i]:SetPoint("TOPLEFT", 4, y - 60 - (i - 1) * 44)
    end
    local rh = W.Text(page, 11, T.desc)
    rh:SetPoint("TOPLEFT", 4, y - 284)
    rh:SetText("Reminder for players who said yes (the Remind button):")
    local remBox = MessageBox(page, width - 8, 38, function() return db.remind end, function(v) db.remind = v end)
    remBox:SetPoint("TOPLEFT", 4, y - 302)
    defA:SetScript("OnClick", function()
        db.answers, db.remind = R.DefaultAnswers(), R.DEFAULT_REMIND
        for i = 1, 5 do boxes[i].eb:SetText(db.answers[i]) end
        remBox.eb:SetText(db.remind)
    end)

    y = y - 354
    W.Header(page, "Follow up", width):SetPoint("TOPLEFT", 0, y)
    W.Checkbox(page, "List players who said yes but aren't in the guild yet", function() return db.followShow end,
        function(v) db.followShow = v; if R.Refresh then R.Refresh() end end):SetPoint("TOPLEFT", 4, y - 26)
    W.Stepper(page, "Keep them on the list for", function() return db.followDays end,
        function(v) db.followDays = v; if R.Refresh then R.Refresh() end end, 1, 60, 1, " days"):SetPoint("TOPLEFT", 4, y - 52)

    y = y - 88
    W.Header(page, "Left the guild", width):SetPoint("TOPLEFT", 0, y)
    W.Checkbox(page, "Show players who left the guild in the window", function() return db.leftShow end,
        function(v) db.leftShow = v; if R.Refresh then R.Refresh() end end):SetPoint("TOPLEFT", 4, y - 26)
    W.Stepper(page, "Keep them on the list for", function() return db.leftDays end,
        function(v) db.leftDays = v; if R.Refresh then R.Refresh() end end, 1, 30, 1, " days"):SetPoint("TOPLEFT", 4, y - 52)
    local clearLeft = W.Button(page, 110, 20, "Clear the list")
    clearLeft:SetPoint("TOPLEFT", 4, y - 80)
    clearLeft:SetScript("OnClick", function() wipe(Left()); if R.Refresh then R.Refresh() end end)

    y = y - 112
    W.Header(page, "Guild levels", width):SetPoint("TOPLEFT", 0, y)
    W.Checkbox(page, "Show members per level bracket in the window", function() return db.levelsShow end,
        function(v) db.levelsShow = v; if R.Refresh then R.Refresh() end end):SetPoint("TOPLEFT", 4, y - 26)
    W.Stepper(page, "Count members seen in the last", function() return db.levelsDays end,
        function(v) db.levelsDays = v; if R.Refresh then R.Refresh() end end, 1, 90, 1, " days"):SetPoint("TOPLEFT", 4, y - 52)

    W.Notes(page, 4, y - 86, width, "", {
        { "How it runs", "Press Start, then play as usual. The game only allows /who from a real key press or click, so each key press or click on the game world takes one step: a /who search or one whisper. Your keys still work as normal. It pauses in combat, battlegrounds and arenas." },
        { "Who is whispered", "Players without a guild in your level range, never the same player twice within the days above. The game lists 50 players per search: a full range is searched again by class, then by level, then by letters in the name, as long as players without a guild turn up. The line in the window says how many it saw and how many of them have a guild." },
        { "Looking for", "Healers, Tanks and DPS start with the classes that can do it, and you can switch classes on or off. Need two roles at once? Pick Classes I pick and write a text that names both. /who doesn't show how someone plays, so your text has to ask. You can switch in the window too, also while it runs." },
        { "Filled in", "{first} = their first name, {name} = their whole name, {class} = their class, {guild} = your guild." },
        { "Length", "The game takes 255 characters per whisper, with the names filled in. If yours gets longer, the player's last name is left out, then the first name; only after that is the end cut off." },
        { "Invites", "The game only lets you invite yourself, never an addon. Click Invite, or the /ginvite line in the chat beside the window: Ctrl+C, then Enter, Ctrl+V, Enter (your guild rank must be allowed to invite)." },
        { "Chat", "Click a player in the window to read and answer beside it. Ready answers puts one of your texts in the box, so you can change it first; Enter or Send sends it. A gold line on the left means you haven't read their last message." },
        { "Follow up", "Players who said yes move here once they're invited, turned the invite down, or an hour went by. They leave the list when they join, after the days above, or with x. Remind only types your reminder; you send it. In the guild? means someone with the same first name is in it." },
        { "Left the guild", "Players who leave or are removed show under the replies in the window, with who removed them. Players who left while you were offline show after your next login. Each name clears by itself after the days above; x takes it off sooner." },
        { "Removed before", "Removals this account saw are remembered after the name clears. Those players get no whisper, and a red note shows when they answer, leave again or join. A ? means only the first name matches. Shift-click x on the Left the guild list forgets one." },
        { "Welcome", "Sent by itself a few seconds after someone joins, also while you are away. When several guildies run Cys's UI, only one of them welcomes each new member." },
        { "Guild levels", "Members per level bracket, from the guild roster (alts count too; members not seen within the days above are left out). Each bracket shows its share of the guild in %. Thin brackets are gold and marked few. Click a bracket to recruit those levels; hover it to see who is in it." },
        { "Also recruiting", "Guildies running Cys's UI's recruiter right now show under the replies with their levels (and next to a bracket when they recruit exactly those levels), so you can pick other levels." },
        "/cuirecruit opens the window; /cuirecruit start, stop, next, follow, left or levels. A key press with the chat box open doesn't count.",
    })
end, function() end)

    end,
})
