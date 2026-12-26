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
-- Joined: new members and who recruited them. Whispers and invites are shared between the guild's recruiters, so
-- nobody is whispered by two of them.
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
    return t and (time() - t) < db.days * 86400 or R.ReachedByOther(name)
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
    -- Cys's Guild Hall keeps a do not invite list the officers share
    local H = not before and CysGuildHall and CysGuildHall.History
    if H and H.Banned then
        local ban, exact, full = H.Banned(name)
        if ban and (exact or not maybe) then return { ban = true, by = ban.by and Short(ban.by), t = ban.t, why = ban.why, n = Short(full) }, exact end
    end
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
    if r.ban then
        return (sure and "On the do not invite list" or "Someone named " .. (r.n or "?") .. " is on the do not invite list")
            .. ((r.why or "") ~= "" and (": " .. r.why) or "") .. " (" .. when .. ")"
    end
    if sure then return "Removed from the guild before: " .. when end
    return "Someone named " .. (r.n or "?") .. " was removed before: " .. when
end

--------------------------------------------------------------------------------
-- Shared with the guild's other recruiters (this recruiter on its own or the one in Cys's UI, same channel):
-- who whispered whom, who invited whom, and who joined. So nobody gets a whisper from two officers, and the
-- Joined tab can say who brought someone in. Everything goes over the hidden guild addon channel:
--   C:name                          I whispered this player just now
--   I:name                          I invited this player just now
--   J:t:recruiter:inviter:lvl:CLASS:name   this player joined
--   H:t                             I just logged in: what did I miss since t?
--   A:name                          I am answering name's H (everyone else stays quiet)
--   c:t:recruiter:name,name,...     part of an answer: whispered around t
-- Recruiters go by first name (that is all the game tells about who sent a message).
--------------------------------------------------------------------------------
if db.share == nil then db.share = true end
if db.joinShow == nil then db.joinShow = true end
db.joinDays = db.joinDays or 30
db.who = db.who or {}           -- [realm-faction|guild] = { [Norm(name)] = { n, t, r = who whispered, it, i = who invited } }
db.joins = db.joins or {}       -- [realm-faction|guild] = { [Norm(name)] = { n, t, r, i, l, c, away } }
db.whoReset = db.whoReset or {} -- [realm-faction|guild] = time(): history cleared, earlier whispers no longer hold anyone back
db.caughtUp = db.caughtUp or {} -- [realm-faction|guild] = time(): up to here nothing was missed
R.WHO_DAYS, R.JOIN_DAYS, R.SYNC_DAYS = 30, 90, 14

function R.FirstName(name)
    return type(name) == "string" and not Secret(name) and name:match("^[^%s%-:,|]+") or nil
end
function R.Me() return R.FirstName(UnitName("player")) or "?" end
-- a name that came over the channel: nothing that could draw or link something in our window
function R.CleanName(name)
    if type(name) ~= "string" or #name < 2 or #name > 60 or name:find("[|:,%c]") then return nil end
    return name
end
function R.CleanTime(t, days)
    t = tonumber(t)
    if not t or t ~= t then return nil end
    t = floor(t)
    return t > time() - days * 86400 and t < time() + 600 and min(t, time()) or nil
end
function R.Shared(kind)
    local k = GuildKey()
    if not k then return {} end
    db[kind][k] = db[kind][k] or {}
    return db[kind][k]
end
function R.PruneShared()
    local old = time() - R.WHO_DAYS * 86400
    for _, list in pairs(db.who) do
        for k, e in pairs(list) do if max(e.t or 0, e.it or 0) < old then list[k] = nil end end
    end
    old = time() - R.JOIN_DAYS * 86400
    for _, list in pairs(db.joins) do
        for k, e in pairs(list) do if (e.t or 0) < old then list[k] = nil end end
    end
end
R.PruneShared()

-- Outgoing messages, one every 1.2 seconds: the game drops an addon's messages when they come faster
R.out = {}
function R.Post(msg, urgent)
    if not db.share then return end
    if urgent then table.insert(R.out, 1, { m = msg }) else R.out[#R.out + 1] = { m = msg } end
    if not R.posting then R.posting = true; C_Timer.After(0.1, R.PostNext) end
end
function R.PostNext()
    local p = R.out[1]
    if not p or not IsInGuild() or not db.share then wipe(R.out); R.posting = false; return end
    table.remove(R.out, 1)
    local ok, res = pcall(C_ChatInfo.SendAddonMessage, PREFIX, p.m, "GUILD")
    -- 3, 8: sent too fast, 11: no addon messages right now (boss fight). Later again.
    local wait = 1.2
    if ok and (res == 3 or res == 8 or res == 11) then
        p.tries = (p.tries or 0) + 1
        if p.tries <= 20 then table.insert(R.out, 1, p); wait = res == 11 and 15 or 3 end
    end
    C_Timer.After(wait, R.PostNext)
end

-- somebody whispered (or invited) this player
function R.NoteReach(name, by, t, invited)
    name = R.CleanName(name)
    if not name or not by then return end
    local list, k = R.Shared("who"), Norm(name)
    local e = list[k] or { n = name }
    list[k] = e
    if invited then
        if t >= (e.it or 0) then e.i, e.it = by, t end
    elseif t >= (e.t or 0) then e.r, e.t = by, t end
end
function R.Whispered(name)
    R.NoteReach(name, R.Me(), time())
    if R.CleanName(name) then R.Post("C:" .. name, true) end
end
function R.Invited(name)
    R.NoteReach(name, R.Me(), time(), true)
    if R.CleanName(name) then R.Post("I:" .. name, true) end
end
-- another recruiter whispered them within the days you picked
function R.ReachedByOther(name)
    if not db.share then return false end
    local gk = GuildKey()
    local e = gk and db.who[gk] and db.who[gk][Norm(name)]
    local t = e and max(e.t or 0, e.it or 0) or 0
    return t > 0 and time() - t < db.days * 86400 and t > (db.whoReset[gk] or 0)
end
function R.ClearHistory()
    wipe(Contacted())
    local gk = GuildKey()
    if gk then db.whoReset[gk] = time() end
    Print("Guild Recruiter: whisper history cleared for this realm.")
end
-- what we know about how a new member was reached. The join line can hold the first name only: then it has to be the
-- only one with that first name.
function R.ReachOf(name)
    local list = R.Shared("who")
    local e = list[Norm(name)]
    if e or FullName(name) then return e end
    local key, found = BaseKey(name), nil
    for _, o in pairs(list) do
        if BaseKey(o.n) == key then
            if found then return nil end
            found = o
        end
    end
    return found
end
function R.JoinOf(name)
    local list = R.Shared("joins")
    local k = Norm(name)
    if list[k] then return list[k], k end
    local key, full = BaseKey(name), FullName(name)
    -- the same player, once by first name and once by whole name
    for ok, o in pairs(list) do
        if BaseKey(o.n) == key and (not full or not FullName(o.n)) then return o, ok end
    end
end
-- Write a join down, or fill in what an earlier note about the same join didn't know. away = only seen in the roster,
-- so the time is when we noticed.
function R.PutJoin(j)
    local list = R.Shared("joins")
    local e, k = R.JoinOf(j.n)
    if e and not e.away and not j.away and math.abs(e.t - j.t) > 3600 then
        if j.t < e.t then return e end -- an older join of someone who came back
        e = nil
    end
    if not e then
        if k then list[k] = nil end
        e = { n = j.n, t = j.t, away = j.away or nil, seen = j.seen }
    else
        if e.away and not j.away then e.t, e.away = j.t, nil end
        if FullName(j.n) and not FullName(e.n) then e.n = j.n end
        list[k] = nil
    end
    list[Norm(e.n)] = e
    e.r, e.i, e.l, e.c = e.r or j.r, e.i or j.i, e.l or j.l, e.c or j.c
    return e
end
-- away: found in the roster, joined while we were gone
function R.NoteJoin(name, away, lvl, class)
    name = R.CleanName((Short(name):gsub("%-", " ")))
    if not name then return end
    local me, box, reach = R.Me(), InBox(name), R.ReachOf(name)
    if reach and not FullName(name) then name = reach.n end -- the join line gave the first name only
    local j = { n = name, t = time(), away = away or nil, l = lvl, c = class }
    if reach then
        -- not from months ago, and not a whisper from after they joined
        if reach.r and time() - (reach.t or 0) < R.WHO_DAYS * 86400 then j.r = reach.r end
        if reach.i and time() - (reach.it or 0) < R.WHO_DAYS * 86400 then j.i = reach.i end
    end
    if box and R.Ours(box) then
        j.r = j.r or me -- answered us: whispered before this version kept track
        j.l, j.c = j.l or box.lvl, j.c or box.class
    end
    local e = R.PutJoin(j)
    if not away and (e.r == me or e.i == me) then
        C_Timer.After(1 + math.random() * 2, function() R.PostJoin(e) end)
    end
end
function R.PostJoin(e)
    R.Post(table.concat({ "J", floor(e.t), e.r or "", e.i or "", tostring(e.l or ""), e.c or "", e.n }, ":"))
end

-- the Joined tab: newest first, within the days you picked, and how many each recruiter brought in
function R.JoinList()
    local out, by, tally = {}, {}, {}
    if not db.joinShow then return out, tally end
    local from = time() - db.joinDays * 86400
    for _, e in pairs(R.Shared("joins")) do
        if e.t >= from then
            out[#out + 1] = e
            local who = e.r or e.i
            if who then by[who] = (by[who] or 0) + 1 end
        end
    end
    table.sort(out, function(a, b) if a.t ~= b.t then return a.t > b.t end return a.n < b.n end)
    for n, c in pairs(by) do tally[#tally + 1] = { n = n, c = c } end
    table.sort(tally, function(a, b) if a.c ~= b.c then return a.c > b.c end return a.n < b.n end)
    return out, tally
end

-- After login: ask what was missed. The recruiter who knows most answers first, the others then stay quiet.
function R.AskMissed()
    local gk = GuildKey()
    if not gk or not db.share then return end
    local since = max(db.caughtUp[gk] or 0, time() - R.SYNC_DAYS * 86400)
    R.asked = gk
    R.Post("H:" .. floor(since))
end
function R.Missed(since) -- joins and whispers we know about since then, newest first
    local joins, who = {}, {}
    for _, e in pairs(R.Shared("joins")) do if e.t >= since and not e.away then joins[#joins + 1] = e end end
    for _, e in pairs(R.Shared("who")) do if e.r and (e.t or 0) >= since then who[#who + 1] = e end end
    local function Newest(a, b) if a.t ~= b.t then return a.t > b.t end return a.n < b.n end
    table.sort(joins, Newest); table.sort(who, Newest)
    return joins, who
end
R.answers = {} -- [first name] = token: about to answer them
function R.AnswerSoon(asker, since)
    local joins, who = R.Missed(since)
    if #joins + #who == 0 then return end
    local token = {}
    R.answers[asker] = token
    C_Timer.After(1 + math.random() * 2 + max(0, 8 - (#joins * 3 + #who) / 10), function()
        if R.answers[asker] ~= token then return end
        R.answers[asker] = nil
        R.Answer(asker, since)
    end)
end
function R.Answer(asker, since)
    local joins, who = R.Missed(since)
    R.Post("A:" .. asker)
    for i = 1, min(#joins, 40) do R.PostJoin(joins[i]) end
    -- whispers: names of one recruiter within six hours share a line; the 400 newest at most
    local open = {}
    for i = 1, min(#who, 400) do
        local e = who[i]
        local o = open[e.r]
        if o and (o.t - e.t > 21600 or #o.m + #e.n + 1 > 250) then R.Post(o.m); o = nil end
        if o then o.m = o.m .. "," .. e.n
        else open[e.r] = { t = e.t, m = "c:" .. floor(e.t) .. ":" .. e.r .. ":" .. e.n } end
    end
    for _, o in pairs(open) do R.Post(o.m) end
end
-- one of the messages above came in; from = the sender's first name
function R.Heard(msg, from)
    if not db.share or not from or not GuildKey() then return end
    local kind, rest = msg:match("^([CIJHAc]):(.+)$")
    if not kind then return end
    if kind == "C" or kind == "I" then
        R.NoteReach(rest, from, time(), kind == "I")
    elseif kind == "J" then
        local t, r, i, l, c, n = rest:match("^(%d+):([^:]*):([^:]*):(%d*):(%u*):(.+)$")
        t, n = R.CleanTime(t, R.JOIN_DAYS), R.CleanName(n)
        if not (t and n) then return end
        local known = false
        for _, class in ipairs(CLASSES) do if class == c then known = true end end
        R.PutJoin({ n = n, t = t, r = R.CleanName(r), i = R.CleanName(i), l = tonumber(l), c = known and c or nil })
        if R.Refresh then R.Refresh() end
    elseif kind == "c" then
        local t, r, names = rest:match("^(%d+):([^:]+):(.+)$")
        t, r = R.CleanTime(t, R.WHO_DAYS), R.CleanName(r)
        if not (t and r) then return end
        for n in names:gmatch("[^,]+") do R.NoteReach(n, r, t) end
    elseif kind == "H" then
        local since = tonumber(rest)
        if since then R.AnswerSoon(from, max(since, time() - R.SYNC_DAYS * 86400)) end
    elseif kind == "A" then
        R.answers[rest] = nil -- somebody else has it
        if rest == R.Me() and R.asked then R.caught = R.asked end
    end
end
-- at logout: from here on we miss things. Nobody answered this time: ask for the same stretch again next time.
function R.Leaving()
    local gk = GuildKey() or R.asked
    if gk and (R.caught == gk) then db.caughtUp[gk] = time() end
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
            R.Whispered(p.name)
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
    R.Whispered(awaiting.name)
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
    local full, first, whole = {}, {}, {}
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
            whole[key] = name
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
        -- new since the last look: joined while we were away (the ones we saw join are noted already)
        local new = {}
        for key in pairs(m) do if not snap.m[key] then new[#new + 1] = key end end
        if #new <= 10 or #new <= count * 0.25 then
            for _, key in ipairs(new) do
                if not R.JoinOf(whole[key]) then R.NoteJoin(whole[key], true, m[key].l, m[key].c) end
            end
        end
    end
    db.roster[rk] = { guild = gname, n = count, m = m }
    for _, e in pairs(R.Shared("joins")) do -- level and class of someone we only saw the join line of
        local o = (not e.l or not e.c) and m[BaseKey(e.n)]
        if o then e.l, e.c = e.l or o.l, e.c or o.c end
    end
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
    if who then pendingInvite[Key(who)] = nil; R.Invited(who); local e = InBox(who); if e then e.invited = time() end; if R.Refresh then R.Refresh() end; return end
    who = JOINED and msg:match(JOINED)
    if who then
        if InBox(who) or Contacted()[Key(who)] then session.joined = session.joined + 1 end
        local bk = BaseKey(who)
        if bk then R.RemoveLeft(bk) end
        R.NoteJoin(who) -- before their reply goes: it knows their level and class
        R.Remove(who)
        local was, sure = R.RemovedBefore(who)
        if was and not was.ban and CanGuildInvite and CanGuildInvite() then Print("|cFFFF7373" .. Short(who) .. " joined. " .. R.RemovedText(was, sure) .. ".|r") end
        StartWelcome(who)
        return
    end
    who = DECLINED and msg:match(DECLINED)
    if who then local e = InBox(who); if e then e.declined, e.declinedAt = true, time(); if R.Refresh then R.Refresh() end end end
end

--------------------------------------------------------------------------------
-- The window: status, Start / Stop, and the players who answered
--------------------------------------------------------------------------------
local LOGO = "Interface\\AddOns\\CysUI\\Media\\CysLogo"
local WIDTH, HEADER_H, STRIP_H, TAB_H, BODY_H, FOOT_H = 400, 44, 108, 28, 264, 26
local TOP = HEADER_H + STRIP_H + TAB_H            -- where the lists start
local FULL_H = TOP + BODY_H + FOOT_H
local COMPACT_H = HEADER_H + STRIP_H + 2          -- folded to the controls
local ROW_H, MAX_ROWS = 44, 6                     -- rows of the Replies and Follow up lists
local LEFT_ROW, MAX_LEFT = 33, 8
local LV_ROW, LV_BAR = 21, 190
local CLASS_ART = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
local rows, leftRows, lvRows, followRows = {}, {}, {}, {}
local offsets = {}                                -- [tab] = rows scrolled down

-- the five lists, one tab each; unread or new things put a gold dot on their tab
R.TABS = {
    { key = "replies", label = "Replies" },
    { key = "follow",  label = "Follow up" },
    { key = "joined",  label = "Joined" },
    { key = "left",    label = "Left" },
    { key = "levels",  label = "Levels" },
}
function R.TabShown(key)
    if key == "follow" then return db.followShow end
    if key == "joined" then return db.joinShow end
    if key == "left" then return db.leftShow end
    if key == "levels" then return db.levelsShow end
    return true
end
function R.Tab() return db.tab and R.TabShown(db.tab) and db.tab or "replies" end
function R.SetTab(key)
    db.tab = key
    if key == "left" then db.leftSeen = time() elseif key == "joined" then db.joinSeen = time() end
    R.Refresh()
end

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

-- the class picture of a row; a plain grey square when the class isn't known
local function ClassIcon(parent, size)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(size, size)
    W.Texture(box, "BACKGROUND", T.field):SetAllPoints()
    box.art = box:CreateTexture(nil, "ARTWORK")
    box.art:SetPoint("TOPLEFT", 1, -1); box.art:SetPoint("BOTTOMRIGHT", -1, 1)
    box.edges = W.Border(box, 1, T.line, "OVERLAY")
    function box:Set(class)
        local c = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
        self.art:SetShown(c ~= nil)
        if not c then return end
        self.art:SetTexture(CLASS_ART)
        -- a little zoom, so the round frame painted on the picture stays outside
        local w, h = (c[2] - c[1]) * 0.08, (c[4] - c[3]) * 0.08
        self.art:SetTexCoord(c[1] + w, c[2] - w, c[3] + h, c[4] - h)
    end
    return box
end

-- the parts every list row shares: hover light, hairline, x at the right
local function BaseRow(kind, height, i, onRemove)
    local r = CreateFrame(kind, nil, frame.body)
    r:SetHeight(height)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * height)
    r:SetPoint("TOPRIGHT", 0, -(i - 1) * height)
    r:EnableMouse(true)
    r.hl = W.Texture(r, "BACKGROUND", T.cardHover); r.hl:SetAllPoints(); r.hl:Hide()
    r.line = W.Texture(r, "BORDER", T.line)
    r.line:SetPoint("BOTTOMLEFT", 12, 0); r.line:SetPoint("BOTTOMRIGHT", -12, 0); r.line:SetHeight(1)
    if onRemove then
        r.x = CreateFrame("Button", nil, r)
        r.x:SetSize(18, 18)
        r.x:SetPoint("RIGHT", -10, 0)
        r.x.text = W.CloseGlyph(r.x, T.dim, true)
        r.x:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
        r.x:SetScript("OnLeave", function(s) s.text:SetTextColor(T.dim[1], T.dim[2], T.dim[3]) end)
        r.x:SetScript("OnClick", function() if r.entry then onRemove(r.entry) end end)
    end
    return r
end

local function MakeRow(i)
    local r = BaseRow("Frame", ROW_H, i, function(e) R.Remove(e.name) end)
    r.new = W.Texture(r, "ARTWORK", T.accent) -- not read yet
    r.new:SetPoint("TOPLEFT", 0, -1); r.new:SetPoint("BOTTOMLEFT", 0, 1); r.new:SetWidth(2)
    r.icon = ClassIcon(r, 28)
    r.icon:SetPoint("LEFT", 12, 0)
    r.inv = W.Button(r, 60, 22, "Invite", true)
    r.inv:SetPoint("RIGHT", r.x, "LEFT", -6, 0)
    r.inv:SetScript("OnClick", function() if r.entry then R.Invite(r.entry.name) end end)
    r.age = W.Text(r, 11, T.dim, "RIGHT")
    r.age:SetPoint("TOPRIGHT", r.inv, "TOPLEFT", -10, 2)
    r.name = W.Text(r, 13, { 1, 1, 1 })
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 10, 1)
    r.name:SetPoint("RIGHT", r.age, "LEFT", -8, 0)
    r.name:SetWordWrap(false)
    r.say = W.Text(r, 12, W.GREY or T.desc)
    r.say:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 10, -1)
    r.say:SetPoint("RIGHT", r.inv, "LEFT", -10, 0)
    r.say:SetWordWrap(false)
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
    rows[i] = r
    return r
end

local function MakeLeftRow(i)
    local r = BaseRow("Frame", LEFT_ROW, i, function(e)
        if IsShiftKeyDown() then R.ForgetRemoved(e.full or e.name) end
        R.RemoveLeft(e.key)
    end)
    r.icon = ClassIcon(r, 22)
    r.icon:SetPoint("LEFT", 12, 0)
    r.age = W.Text(r, 11, T.dim, "RIGHT")
    r.age:SetPoint("RIGHT", r.x, "LEFT", -8, 0)
    r.name = W.Text(r, 12, { 1, 1, 1 })
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 10, 0)
    r.name:SetPoint("RIGHT", r.age, "LEFT", -8, 0)
    r.name:SetWordWrap(false)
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
    if R.running then return "|cFF33FF66Recruiting|r" end
    return "Stopped"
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
    f:SetSize(WIDTH, db.compact and COMPACT_H or FULL_H)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:Hide()
    if db.pos then f:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4])
    else f:SetPoint("LEFT", UIParent, "LEFT", 40, 80) end
    W.Texture(f, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.97 }):SetAllPoints()
    W.Border(f, 1, T.border, "BORDER")

    -- header: crest, name, what it is doing, fold / settings / close
    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", 1, -1); header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(HEADER_H)
    W.Texture(header, "BACKGROUND", T.header):SetAllPoints()
    local hline = W.Texture(header, "BORDER", T.line)
    hline:SetPoint("BOTTOMLEFT"); hline:SetPoint("BOTTOMRIGHT"); hline:SetHeight(1)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() f:StartMoving() end)
    header:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        R.HoldTop()
        R.PlaceChat()
    end)
    local icon = header:CreateTexture(nil, "ARTWORK")
    icon:SetSize(30, 30)
    icon:SetPoint("LEFT", 10, 0)
    icon:SetTexture(LOGO)
    local title = W.Text(header, 15, T.accent)
    title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, 1)
    title:SetText("Guild Recruiter")
    f.status = W.Text(header, 11, W.GREY or T.desc)
    f.status:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 10, -1)
    f.status:SetPoint("RIGHT", header, "RIGHT", -120, 0)
    f.status:SetWordWrap(false)
    local close = CreateFrame("Button", nil, header)
    close:SetSize(22, 22)
    close:SetPoint("RIGHT", -10, 0)
    close.text = W.CloseGlyph(close, { 1, 1, 1 })
    close:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    close:SetScript("OnLeave", function(s) s.text:SetTextColor(1, 1, 1) end)
    close:SetScript("OnClick", function() f:Hide(); R.closed = true end)
    f.cysHide = { close } -- inside CysUI Home
    f.fold = CreateFrame("Button", nil, header)
    f.fold:SetSize(22, 22)
    f.fold:SetPoint("RIGHT", close, "LEFT", -4, 0)
    f.fold.glyph = W.Glyph(f.fold, "up", 9, T.dim, 1.5)
    f.fold.glyph:SetPoint("CENTER")
    f.fold:SetScript("OnEnter", function(s)
        s.glyph:SetColor(T.accent)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine(db.compact and "Show the lists" or "Fold the lists away")
        GameTooltip:Show()
    end)
    f.fold:SetScript("OnLeave", function(s) s.glyph:SetColor(T.dim); GameTooltip:Hide() end)
    f.fold:SetScript("OnClick", function() db.compact = not db.compact; GameTooltip:Hide(); R.HoldTop(); R.Refresh() end)
    local gear = CreateFrame("Button", nil, header)
    gear:SetSize(48, 22)
    gear:SetPoint("RIGHT", f.fold, "LEFT", -6, 0)
    gear.text = W.Text(gear, 11, T.dim, "RIGHT")
    gear.text:SetPoint("RIGHT")
    gear.text:SetText("Settings")
    gear:SetScript("OnEnter", function(s) s.text:SetTextColor(T.accent[1], T.accent[2], T.accent[3]) end)
    gear:SetScript("OnLeave", function(s) s.text:SetTextColor(T.dim[1], T.dim[2], T.dim[3]) end)
    gear:SetScript("OnClick", function() CUI:OpenConfig("Guild Recruiter") end)

    -- this session in numbers, and Start / Stop
    f.tiles = {}
    for i, name in ipairs({ "Whispered", "Replies", "Joined" }) do
        local t = CreateFrame("Frame", nil, f)
        t:SetSize(88, 40)
        t:SetPoint("TOPLEFT", 12 + (i - 1) * 94, -(HEADER_H + 11))
        W.Texture(t, "BACKGROUND", T.card):SetAllPoints()
        W.Border(t, 1, T.line, "BORDER")
        t.num = W.Text(t, 16, { 1, 1, 1 })
        t.num:SetPoint("TOPLEFT", 9, -4)
        t.label = W.Text(t, 10, T.dim)
        t.label:SetPoint("BOTTOMLEFT", 9, 5)
        t.label:SetText(name)
        f.tiles[i] = t
    end
    f.toggle = W.Button(f, 88, 40, "Start", true)
    f.toggle:SetPoint("TOPRIGHT", -12, -(HEADER_H + 11))
    f.toggle:SetScript("OnClick", function()
        if R.running then R.Stop() else R.Start() end
    end)

    -- what happens next
    f.next = W.Text(f, 12, T.desc)
    f.next:SetPoint("TOPLEFT", 12, -(HEADER_H + 58))
    f.next:SetPoint("RIGHT", f, "RIGHT", -12, 0)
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

    -- who to look for (the same choice as on the settings page)
    local lf = W.Text(f, 11, T.dim)
    lf:SetPoint("TOPLEFT", 12, -(HEADER_H + 82))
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
    f.range = W.Text(f, 11, T.dim, "RIGHT")
    f.range:SetPoint("TOPRIGHT", -12, -(HEADER_H + 82))

    -- tabs over the lists
    local lists = CreateFrame("Frame", nil, f)
    f.lists = lists
    lists:SetPoint("TOPLEFT", 1, -(HEADER_H + STRIP_H)); lists:SetPoint("BOTTOMRIGHT", -1, 1)
    local bar = W.Texture(lists, "BACKGROUND", T.header)
    bar:SetPoint("TOPLEFT"); bar:SetPoint("TOPRIGHT"); bar:SetHeight(TAB_H)
    local tline = W.Texture(lists, "BORDER", T.line)
    tline:SetPoint("TOPLEFT", 0, 0); tline:SetPoint("TOPRIGHT", 0, 0); tline:SetHeight(1)
    local bline = W.Texture(lists, "BORDER", T.line)
    bline:SetPoint("TOPLEFT", 0, -TAB_H); bline:SetPoint("TOPRIGHT", 0, -TAB_H); bline:SetHeight(1)
    f.tabs = {}
    for _, t in ipairs(R.TABS) do
        local b = CreateFrame("Button", nil, lists)
        b:SetHeight(TAB_H)
        b.key, b.label = t.key, t.label
        b.text = W.Text(b, 12, T.dim, "CENTER")
        b.text:SetPoint("CENTER", 0, 0)
        b.line = W.Texture(b, "ARTWORK", T.tint)
        b.line:SetPoint("BOTTOMLEFT", 8, 0); b.line:SetPoint("BOTTOMRIGHT", -8, 0); b.line:SetHeight(2)
        b.dot = W.Texture(b, "ARTWORK", T.accent)
        b.dot:SetSize(5, 5)
        b.dot:SetPoint("LEFT", b.text, "RIGHT", 4, 4)
        b:SetScript("OnEnter", function(s) if not s.on then s.text:SetTextColor(1, 1, 1) end end)
        b:SetScript("OnLeave", function(s) R.PaintTab(s) end)
        b:SetScript("OnClick", function(s) R.SetTab(s.key) end)
        f.tabs[t.key] = b
    end

    -- the list of the open tab; the mouse wheel scrolls it
    f.body = CreateFrame("Frame", nil, lists)
    f.body:SetPoint("TOPLEFT", 0, -TAB_H); f.body:SetPoint("TOPRIGHT", 0, -TAB_H)
    f.body:SetHeight(BODY_H)
    f.body:EnableMouseWheel(true)
    f.body:SetScript("OnMouseWheel", function(_, delta)
        local tab = R.Tab()
        offsets[tab] = max(0, (offsets[tab] or 0) - delta)
        R.Refresh()
    end)
    f.empty = W.Text(f.body, 12, T.dim, "CENTER")
    f.empty:SetPoint("LEFT", 30, 0); f.empty:SetPoint("RIGHT", -30, 0)
    f.empty:SetWordWrap(true)
    f.empty:SetSpacing(3)

    -- footer: how far the list goes, and who else is recruiting
    local fline = W.Texture(lists, "BORDER", T.line)
    fline:SetPoint("BOTTOMLEFT", 0, FOOT_H - 1); fline:SetPoint("BOTTOMRIGHT", 0, FOOT_H - 1); fline:SetHeight(1)
    f.more = W.Text(lists, 11, T.dim, "RIGHT")
    f.more:SetPoint("BOTTOMRIGHT", -12, 7)
    f.others = W.Text(lists, 11, T.desc)
    f.others:SetPoint("BOTTOMLEFT", 12, 7)
    f.others:SetPoint("RIGHT", f.more, "LEFT", -10, 0)
    f.others:SetWordWrap(false)

    local acc, slow = 0, 0
    f:SetScript("OnUpdate", function(_, el)
        acc, slow = acc + el, slow + el
        if slow > 30 then slow = 0; R.Refresh() end -- ages, and yes answers moving to Follow up
        if acc < 0.5 then return end
        acc = 0
        R.PaintStatus()
    end)
end

-- keep the window hanging from its top left corner, so folding it doesn't make it jump
function R.HoldTop()
    local l, t = frame:GetLeft(), frame:GetTop()
    if not (l and t) then return end
    db.pos = { "TOPLEFT", "BOTTOMLEFT", l, t }
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
end

function R.PaintStatus()
    frame.status:SetText(StatusText())
    frame.next:SetText(NextText())
    frame.tiles[1].num:SetText(session.whispered)
    frame.tiles[2].num:SetText(session.replies)
    frame.tiles[3].num:SetText(session.joined)
end

function R.PaintTab(b)
    b.on = R.Tab() == b.key
    b.line:SetShown(b.on)
    local c = b.on and T.accent or W.GREY or T.desc
    b.text:SetTextColor(c[1], c[2], c[3])
end
-- the tabs, with how many are in each list; counts = { [key] = number }, news = { [key] = true }
function R.PaintTabs(counts, news)
    local x = 6
    for _, t in ipairs(R.TABS) do
        local b = frame.tabs[t.key]
        local show = R.TabShown(t.key)
        b:SetShown(show and true or false)
        if show then
            local n = counts[t.key] or 0
            b.text:SetText(t.label .. (n > 0 and t.key ~= "levels" and ("  |cFF999999" .. n .. "|r") or ""))
            b.dot:SetShown(news[t.key] and R.Tab() ~= t.key or false)
            b:SetWidth((b.text:GetStringWidth() or 40) + 26)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", x, 0)
            x = x + b:GetWidth()
            R.PaintTab(b)
        end
    end
end

-- which part of a list shows: first index - 1, rows shown. Also the "3-8 of 12" at the bottom.
local function ListPart(tab, total, fit)
    local off = max(0, min(offsets[tab] or 0, total - fit))
    offsets[tab] = off
    local shown = min(total - off, fit)
    if total > fit then frame.more:SetText((off + 1) .. "-" .. (off + shown) .. " of " .. total .. ", scroll for more") end
    return off, shown
end
-- fill a list's rows: make(i) builds one, paint(row, entry) writes it
local function FillList(pool, tab, list, fit, make, paint)
    local on = R.Tab() == tab
    local off, shown = 0, 0
    if on then off, shown = ListPart(tab, #list, fit) end
    for i = 1, max(shown, #pool) do
        local e = i <= shown and list[off + i] or nil
        local r = pool[i] or (e and make(i))
        if r then
            r.entry = e
            r:SetShown(e ~= nil)
            if e then paint(r, e) end
        end
    end
end

--------------------------------------------------------------------------------
-- The chat: a panel beside the window with the whole conversation with one player. You read and answer in it,
-- pick a ready-made answer (it goes into the box, nothing is sent until you press Enter or Send), and the
-- /ginvite line to copy sits at the bottom.
--------------------------------------------------------------------------------
local CHAT_W, CHAT_H = 340, FULL_H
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
    W.Texture(c, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.97 }):SetAllPoints()
    W.Border(c, 1, T.border, "BORDER")
    local header = CreateFrame("Frame", nil, c)
    header:SetPoint("TOPLEFT", 1, -1); header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(HEADER_H)
    W.Texture(header, "BACKGROUND", T.header):SetAllPoints()
    local hline = W.Texture(header, "BORDER", T.line)
    hline:SetPoint("BOTTOMLEFT"); hline:SetPoint("BOTTOMRIGHT"); hline:SetHeight(1)
    c.icon = ClassIcon(header, 28)
    c.icon:SetPoint("LEFT", 10, 0)
    c.title = W.Text(header, 14, { 1, 1, 1 })
    c.title:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 10, 1); c.title:SetPoint("RIGHT", -36, 0)
    c.title:SetWordWrap(false)
    local close = CreateFrame("Button", nil, header)
    close:SetSize(22, 22)
    close:SetPoint("RIGHT", -10, 0)
    close.text = W.CloseGlyph(close, { 1, 1, 1 })
    close:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    close:SetScript("OnLeave", function(s) s.text:SetTextColor(1, 1, 1) end)
    close:SetScript("OnClick", function() R.CloseChat() end)
    c.state = W.Text(header, 11, W.GREY or T.desc)
    c.state:SetPoint("BOTTOMLEFT", c.icon, "BOTTOMRIGHT", 10, -1); c.state:SetPoint("RIGHT", -36, 0)
    c.state:SetWordWrap(false)

    -- the conversation, newest at the bottom; the mouse wheel scrolls it
    local scroll = CreateFrame("ScrollFrame", nil, c)
    c.scroll = scroll
    scroll:SetPoint("TOPLEFT", 10, -(HEADER_H + 10))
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
    chat.icon:Set(e.class)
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
function R.MakeFollowRow(i)
    local r = BaseRow("Button", ROW_H, i, function(e) R.Remove(e.name) end)
    r.new = W.Texture(r, "ARTWORK", T.accent) -- not read yet
    r.new:SetPoint("TOPLEFT", 0, -1); r.new:SetPoint("BOTTOMLEFT", 0, 1); r.new:SetWidth(2)
    r.icon = ClassIcon(r, 28)
    r.icon:SetPoint("LEFT", 12, 0)
    r.ask = W.Button(r, 64, 22, "Remind")
    r.ask:SetPoint("RIGHT", r.x, "LEFT", -6, 0)
    r.ask:SetScript("OnClick", function() if r.entry then R.Remind(r.entry) end end)
    r.age = W.Text(r, 11, T.dim, "RIGHT")
    r.age:SetPoint("TOPRIGHT", r.ask, "TOPLEFT", -10, 2)
    r.name = W.Text(r, 13, { 1, 1, 1 })
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 10, 1)
    r.name:SetPoint("RIGHT", r.age, "LEFT", -8, 0)
    r.name:SetWordWrap(false)
    r.say = W.Text(r, 12, W.GREY or T.desc)
    r.say:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 10, -1)
    r.say:SetPoint("RIGHT", r.ask, "LEFT", -10, 0)
    r.say:SetWordWrap(false)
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

function R.PaintFollow(r, e)
    local text, t = R.StateOf(e)
    r.icon:Set(e.class)
    r.new:SetShown(e.unread and true or false)
    r.name:SetText(ClassColored(e.name, e.class) .. (e.lvl and ("  |cFF999999" .. e.lvl .. "|r") or ""))
    r.say:SetText(e.maybeIn and "|cFFFFD100in the guild?|r" or text)
    r.age:SetText(Ago(t))
end

R.joinRows = {}
-- the Joined tab: one row per new member, under a line with how many each recruiter brought in
function R.MakeJoinRow(i)
    local r = BaseRow("Frame", LEFT_ROW, i + 1)
    r.icon = ClassIcon(r, 22)
    r.icon:SetPoint("LEFT", 12, 0)
    r.age = W.Text(r, 11, T.dim, "RIGHT")
    r.age:SetPoint("RIGHT", -12, 0)
    r.by = W.Text(r, 11, T.desc, "RIGHT")
    r.by:SetPoint("RIGHT", r.age, "LEFT", -10, 0)
    r.name = W.Text(r, 12, { 1, 1, 1 })
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 10, 0)
    r.name:SetPoint("RIGHT", r.by, "LEFT", -8, 0)
    r.name:SetWordWrap(false)
    r:SetScript("OnEnter", function(s)
        s.hl:Show()
        local e = s.entry
        if not e then return end
        GameTooltip:SetOwner(s, "ANCHOR_LEFT")
        GameTooltip:AddLine(ClassColored(e.n, e.c))
        if e.l then GameTooltip:AddLine("Level " .. e.l .. " when they joined", 1, 1, 1) end
        if e.r then GameTooltip:AddLine("Whispered by " .. e.r, 0.2, 1, 0.4) end
        if e.i then GameTooltip:AddLine("Invited by " .. e.i, 0.2, 1, 0.4) end
        if not (e.r or e.i) then
            GameTooltip:AddLine("No recruiter known. Only whispers and invites of guildies running this recruiter or Cys's UI count.", T.desc[1], T.desc[2], T.desc[3], true)
        end
        if e.away then GameTooltip:AddLine("Joined while you were offline (noticed " .. AgoText(e.t) .. ")", T.dim[1], T.dim[2], T.dim[3], true)
        else GameTooltip:AddLine("Joined " .. AgoText(e.t), T.dim[1], T.dim[2], T.dim[3]) end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
    R.joinRows[i] = r
    return r
end
function R.PaintJoin(r, e)
    r.icon:Set(e.c)
    r.name:SetText(ClassColored(e.n, e.c) .. (e.l and ("  |cFF999999" .. e.l .. "|r") or ""))
    r.by:SetText(e.r and ("|cFF999999by|r " .. e.r) or e.i and ("|cFF999999invited by|r " .. e.i) or "")
    r.age:SetText(Ago(e.t))
end
function R.PaintTally(tally, total)
    local h = frame.tally
    if not h then
        h = CreateFrame("Frame", nil, frame.body)
        frame.tally = h
        h:SetPoint("TOPLEFT"); h:SetPoint("TOPRIGHT"); h:SetHeight(LEFT_ROW)
        h:EnableMouse(true)
        W.Texture(h, "BACKGROUND", T.card):SetAllPoints()
        h.line = W.Texture(h, "BORDER", T.line)
        h.line:SetPoint("BOTTOMLEFT"); h.line:SetPoint("BOTTOMRIGHT"); h.line:SetHeight(1)
        h.text = W.Text(h, 12, T.desc)
        h.text:SetPoint("LEFT", 12, 0); h.text:SetPoint("RIGHT", -12, 0)
        h.text:SetWordWrap(false)
        h:SetScript("OnEnter", function(s)
            GameTooltip:SetOwner(s, "ANCHOR_LEFT")
            GameTooltip:AddLine("Recruited in the last " .. db.joinDays .. (db.joinDays == 1 and " day" or " days"), 1, 0.82, 0)
            local known = 0
            for k, t in ipairs(s.list) do
                known = known + t.c
                if k <= 20 then GameTooltip:AddDoubleLine(t.n, tostring(t.c), 1, 1, 1, 1, 1, 1) end
            end
            if s.total > known then GameTooltip:AddDoubleLine("No recruiter known", tostring(s.total - known), 0.6, 0.6, 0.6, 0.6, 0.6, 0.6) end
            GameTooltip:AddLine("Counts for the one who whispered them, or else the one who invited them.", 0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end)
        h:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    h.list, h.total = tally, total
    h:SetShown(R.Tab() == "joined" and total > 0)
    local parts = {}
    for i = 1, min(#tally, 5) do parts[i] = "|cFFFFFFFF" .. tally[i].n .. "|r |cFFFFD100" .. tally[i].c .. "|r" end
    h.text:SetText("|cFF999999" .. db.joinDays .. (db.joinDays == 1 and " day:|r  " or " days:|r  ")
        .. (#parts > 0 and table.concat(parts, "   ") or "no recruiter known yet"))
end

local EMPTY = {
    joined = "Nobody joined lately.\nNew members show up here with who recruited them.",
    replies = "Nobody waiting for an answer.\nPlayers who reply to your message show up here.",
    follow = "Nobody to follow up.\nPlayers who said yes but aren't in the guild yet land here.",
    left = "Nobody left the guild lately.",
    levels = "No guild roster read yet.\nOpen the guild window once.",
}
function R.Refresh(show)
    if not frame then
        if not show and not R.running then return end
        BuildWindow()
    end
    PruneBox()
    PruneLeft()
    if show and not R.closed then frame:Show() end
    if not frame:IsShown() then return end
    frame:SetHeight(db.compact and COMPACT_H or FULL_H)
    frame.lists:SetShown(not db.compact)
    frame.fold.glyph:SetKind(db.compact and "down" or "up")
    frame.toggle:SetLabel(R.running and "Stop" or "Start")
    frame.range:SetText("Levels |cFFFFFFFF" .. (db.lo == db.hi and db.lo or (db.lo .. "-" .. db.hi)) .. "|r")
    R.PaintStatus()

    local replies, follow, news = {}, {}, {}
    for _, e in ipairs(Box()) do
        if R.Ours(e) then
            local list = R.Following(e) and follow or replies
            list[#list + 1] = e
            if e.unread then news[list == follow and "follow" or "replies"] = true end
        end
    end
    -- interested first, then questions; newest first inside each
    table.sort(replies, function(a, b)
        if (a.kind == "yes") ~= (b.kind == "yes") then return a.kind == "yes" end
        if (a.t or 0) ~= (b.t or 0) then return (a.t or 0) > (b.t or 0) end
        return a.name < b.name
    end)
    -- the ones who heard nothing for longest first
    table.sort(follow, function(a, b)
        local _, ta = R.StateOf(a)
        local _, tb = R.StateOf(b)
        if ta ~= tb then return ta < tb end
        return a.name < b.name
    end)
    local left = db.leftShow and Left() or {}
    if R.Tab() == "left" then db.leftSeen = time() end
    for _, e in ipairs(left) do if (e.t or 0) > (db.leftSeen or 0) then news.left = true end end
    local joined, tally = R.JoinList()
    if R.Tab() == "joined" then db.joinSeen = time() end
    if joined[1] and joined[1].t > (db.joinSeen or 0) then news.joined = true end
    local levels, total = R.Levels()
    if total == 0 then levels = {} end

    if not db.compact then
        frame.more:SetText("")
        R.PaintTabs({ replies = #replies, follow = #follow, joined = #joined, left = #left, levels = total }, news)
        local canInvite = CanGuildInvite and CanGuildInvite()
        FillList(rows, "replies", replies, MAX_ROWS, MakeRow, function(r, e) R.PaintReply(r, e, canInvite) end)
        FillList(followRows, "follow", follow, MAX_ROWS, R.MakeFollowRow, R.PaintFollow)
        FillList(R.joinRows, "joined", joined, MAX_LEFT - 1, R.MakeJoinRow, R.PaintJoin)
        R.PaintTally(tally, #joined)
        FillList(leftRows, "left", left, MAX_LEFT, MakeLeftRow, R.PaintLeft)
        R.PaintLevels(levels, total)
        local n = ({ replies = #replies, follow = #follow, joined = #joined, left = #left, levels = #levels })[R.Tab()]
        frame.empty:SetShown(n == 0)
        if n == 0 then frame.empty:SetText(EMPTY[R.Tab()]) end
        R.PaintOthers()
    end
    R.PaintChat()
end

function R.PaintReply(r, e, canInvite)
    local tag = e.declined and "  |cFFFF5555declined|r" or (e.invited and "  |cFF33FF66invited|r" or "")
    local was, sure = R.RemovedBefore(e.name)
    if was and tag == "" then tag = sure and "  |cFFFF7373removed before|r" or "  |cFFFF7373removed before?|r" end
    r.icon:Set(e.class)
    r.name:SetText(ClassColored(e.name, e.class) .. (e.lvl and ("  |cFF999999" .. e.lvl .. "|r") or "")
        .. (e.kind == "yes" and "  |cFFFFD100wants to join|r" or "") .. tag)
    r.say:SetText(e.text or "")
    r.new:SetShown(e.unread and true or false)
    r.age:SetText(Ago(e.t))
    r.inv:SetActive(canInvite and true or false)
end

-- "Also recruiting: Name 10-19, ..." in the footer (guildies recruiting right now)
function R.PaintOthers()
    local parts = {}
    for _, o in ipairs(Others()) do parts[#parts + 1] = "|cFFFFFFFF" .. o.name .. "|r " .. o.lo .. "-" .. o.hi end
    frame.others:SetText(#parts > 0 and ("|cFF33FF66Also recruiting:|r  " .. table.concat(parts, ",  ")) or "")
end

function R.PaintLeft(r, e)
    r.icon:Set(e.class)
    r.name:SetText(LeftLine(e))
    r.age:SetText(Ago(e.t))
end

local function MakeLevelRow(i)
    local r = CreateFrame("Button", nil, frame.body)
    r:SetHeight(LV_ROW)
    r:SetPoint("TOPLEFT", 0, -6 - (i - 1) * LV_ROW)
    r:SetPoint("TOPRIGHT", 0, -6 - (i - 1) * LV_ROW)
    r.hl = W.Texture(r, "BACKGROUND", T.cardHover); r.hl:SetAllPoints(); r.hl:Hide()
    r.label = W.Text(r, 12, W.GREY or T.desc, "RIGHT")
    r.label:SetPoint("LEFT", 12, 0)
    r.label:SetWidth(38)
    r.track = W.Texture(r, "BORDER", T.card)
    r.track:SetPoint("LEFT", 62, 0)
    r.track:SetSize(LV_BAR, 9)
    r.bar = r:CreateTexture(nil, "ARTWORK")
    r.bar:SetPoint("LEFT", r.track, "LEFT")
    r.bar:SetHeight(9)
    r.num = W.Text(r, 12, { 1, 1, 1 })
    r.num:SetPoint("LEFT", r.track, "RIGHT", 10, 0)
    r.tag = W.Text(r, 11, T.accent)
    r.tag:SetPoint("LEFT", r.num, "RIGHT", 8, 0)
    r.tag:SetPoint("RIGHT", -10, 0)
    r.tag:SetWordWrap(false)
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

-- the Levels tab: one bar per level bracket
function R.PaintLevels(list, total)
    local n = R.Tab() == "levels" and #list or 0
    if n > 0 then
        local days = db.levelsDays or 14
        frame.more:SetText(total .. " members seen in " .. days .. (days == 1 and " day" or " days"))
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
ev:RegisterEvent("PLAYER_LOGOUT")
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
                else
                    pcall(R.Heard, a2, R.FirstName(who))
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
                C_Timer.After(4, R.AskMissed)
            end)
        end
    elseif e == "PLAYER_LOGOUT" then
        R.Leaving()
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
    elseif msg == "reset" then R.ClearHistory()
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
    elseif msg == "joined" then
        local list, tally = R.JoinList()
        if #list == 0 then Print("Guild Recruiter: nobody joined in the last " .. db.joinDays .. " days.") end
        for i = 1, min(#list, 15) do
            local e = list[i]
            Print(ClassColored(e.n, e.c) .. (e.r and ("  recruited by " .. e.r) or e.i and ("  invited by " .. e.i) or "") .. "  |cFF999999" .. AgoText(e.t) .. "|r")
        end
        for _, t in ipairs(tally) do Print("  " .. t.n .. ": " .. t.c) end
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
    open:SetScript("OnClick", function()
        if CUI.Home.Tool("recruit") then return end
        R.closed = false; if not frame then BuildWindow() end; frame:Show(); R.Refresh(true)
    end)
    local reset = W.Button(page, 170, 22, "Clear whisper history")
    reset:SetPoint("LEFT", open, "RIGHT", 8, 0)
    reset:SetScript("OnClick", function() R.ClearHistory() end)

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
    W.Header(page, "Joined and other recruiters", width):SetPoint("TOPLEFT", 0, y)
    W.Checkbox(page, "Share whispers and joins with guildies who recruit", function() return db.share end,
        function(v) db.share = v; if v then R.AskMissed() end end):SetPoint("TOPLEFT", 4, y - 26)
    W.Checkbox(page, "Show who joined and who recruited them", function() return db.joinShow end,
        function(v) db.joinShow = v; if R.Refresh then R.Refresh() end end):SetPoint("TOPLEFT", 4, y - 50)
    W.Stepper(page, "Keep them on the list for", function() return db.joinDays end,
        function(v) db.joinDays = v; if R.Refresh then R.Refresh() end end, 1, R.JOIN_DAYS, 1, " days"):SetPoint("TOPLEFT", 4, y - 76)

    y = y - 112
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
        { "Joined", "New members with who whispered them, or else who invited them, and a count per recruiter on top. It knows the whispers and invites of guildies running Cys's UI's recruiter or Cys's Guild Recruiter on its own. Members who joined while you were offline show after your next login." },
        { "Shared", "Whispers go around between those recruiters over a hidden channel, so a player one of you whispered isn't whispered by the others within the days above. After login you get what you missed from a recruiter who is online. Clear whisper history only counts for you." },
        { "Left the guild", "Players who leave or are removed show under the replies in the window, with who removed them. Players who left while you were offline show after your next login. Each name clears by itself after the days above; x takes it off sooner." },
        { "Removed before", "Removals this account saw are remembered after the name clears. Those players get no whisper, and a red note shows when they answer, leave again or join. A ? means only the first name matches. Shift-click x on the Left the guild list forgets one." },
        { "Welcome", "Sent by itself a few seconds after someone joins, also while you are away. When several guildies run Cys's UI, only one of them welcomes each new member." },
        { "Guild levels", "Members per level bracket, from the guild roster (alts count too; members not seen within the days above are left out). Each bracket shows its share of the guild in %. Thin brackets are gold and marked few. Click a bracket to recruit those levels; hover it to see who is in it." },
        { "Also recruiting", "Guildies running Cys's UI's recruiter right now show under the replies with their levels (and next to a bracket when they recruit exactly those levels), so you can pick other levels." },
        "/cuirecruit opens the window; /cuirecruit start, stop, next, follow, joined, left or levels. A key press with the chat box open doesn't count.",
    })
end, function() end)

    end,
})
