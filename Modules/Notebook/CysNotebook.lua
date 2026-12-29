--------------------------------------------------------------------------------
-- Cys's UI - Notebook: Notes, Highlights and Feedback (the page itself: CysNotebookPage.lua)
--
-- Notes are the player's own. They are saved in CysNotebookDB, a saved variable of their own: profiles, Export / Import
-- and Reset everything only know CysUIDB, so a note can't end up in a shared settings line and can't be wiped by one.
-- Nothing sends them. The only way out is "Send as feedback" on a note, which fills the Feedback tab with a COPY that
-- the player reads and sends there (CysFeedback.lua).
--
-- Highlights are milestones and firsts, written down once: every 10 levels, professions at 75 / 150 / 225 / 300, the
-- first kill of each boss, finished Legacy challenges, the first epic, the first mount, Exalted, achievements (CysAchievements.lua). No polling: events only. Each character has a
-- state (chars[name]) of what it had already. The first time it is filled in silently, so nothing from before the
-- Notebook is written down as new.
--
--   notes[] = { id, text, at, edited, who, class, level, zone }
--   marks[] = { id, kind, text, at, who, class, level, zone, boss, tell = still has to be said in guild chat }
--   chars[name] = { base, seen, level, prof = { [name] = 0-4 }, rep = { [id] = reaction }, boss = { [id] = true }, epic, mount, stat = { [id] = number } }
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "notebook", name = "Notebook",
    desc = "Your own notes, saved with date, character and zone, and your highlights written down for you: levels, professions, first boss kills, first epic, first mount, Exalted, achievements. Also sends bugs and ideas to Cys. Opens in CysUI Home, with /note or your own key.",
    open = function() CysUI.Notebook.Open() end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T
local Compat = CysUICompat
local Plain = Compat.Plain
local floor, max, min, format = math.floor, math.max, math.min, string.format

CysNotebookDB = type(CysNotebookDB) == "table" and CysNotebookDB or {}
local db = CysNotebookDB
for _, k in ipairs({ "notes", "marks", "chars", "view", "opts" }) do if type(db[k]) ~= "table" then db[k] = {} end end
db.nextID = db.nextID or 1
for k, v in pairs({ level = true, prof = true, boss = "all", epic = true, mount = true, rep = true, legacy = true, legacyTab = true, guild = false, ach = true, achPop = true }) do if db.opts[k] == nil then db.opts[k] = v end end
for k, v in pairs({ tab = "notes", notes = "all", marks = "all" }) do if db.view[k] == nil then db.view[k] = v end end

local NB = CUI.Notebook
NB.db, NB.on = db, true

local function Changed(what) if NB.Changed then NB.Changed(what) end end
local function Me() return Plain((UnitName("player"))) end
NB.Me = Me
function NB.First(name) return name and name:match("^[^%s%-]+") or name end -- "Shama" of "Shama Rainwielder"
local function Stamp(t) -- who, where and when
    local _, class = UnitClass("player")
    t.id, t.at = db.nextID, t.at or time()
    db.nextID = db.nextID + 1
    t.who, t.class = t.who or Me() or "?", t.class or Plain(class)
    if t.level == nil then t.level = Plain(UnitLevel("player")) end
    if t.zone == nil then t.zone = Plain(GetRealZoneText()) end
    return t
end

--------------------------------------------------------------------------------
-- Notes
--------------------------------------------------------------------------------
function NB.Find(list, id) for i, n in ipairs(list) do if n.id == id then return n, i end end end
function NB.NewNote(text)
    local n = Stamp({ text = text or "" })
    table.insert(db.notes, 1, n)
    return n
end
function NB.DropEmpty(keep) -- a note nobody wrote in isn't kept
    for i = #db.notes, 1, -1 do
        local n = db.notes[i]
        if n.id ~= keep and strtrim(n.text or "") == "" then table.remove(db.notes, i) end
    end
end
function NB.Delete(list, id)
    local _, i = NB.Find(list, id)
    if i then table.remove(list, i) end
end
function NB.List(list, whose, search) -- newest first; whose = "me" | "all"
    local out, me = {}, Me()
    for _, n in ipairs(list) do
        if (whose == "all" or n.who == me) and (search == "" or (n.text or ""):lower():find(search, 1, true)
            or (n.who or ""):lower():find(search, 1, true) or (n.zone or ""):lower():find(search, 1, true)) then out[#out + 1] = n end
    end
    table.sort(out, function(a, b) if a.at ~= b.at then return a.at > b.at end return a.id > b.id end)
    return out
end

--------------------------------------------------------------------------------
-- Highlights
--------------------------------------------------------------------------------
local FIRST = " for the first time"

-- Guild chat (opts.guild, off by default). A new highlight carries `tell` until its line is out, so one from a boss
-- fight survives a /reload. The game locks addon chat in some fights and instances: sending then is an error pcall
-- can't catch, so ask first and look again later. The text is read when it goes out: edited or deleted counts.
local Tell
do
    local KEEP = 86400 -- older than a day is no news
    local waits = false
    local function Locked()
        local ask = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
        if not ask then return false end
        local ok, v = pcall(ask)
        return ok and (Compat.Secret(v) or v == true) or false
    end
    local function Next() -- the oldest one of this character
        local me, now = Me(), time()
        for i = #db.marks, 1, -1 do
            local m = db.marks[i]
            if m.tell and (not db.opts.guild or now - m.at > KEEP) then m.tell = nil end
            if m.tell and m.who == me then return m end
        end
    end
    -- Level 60 or 300 in a profession can also finish a Legacy challenge: that is one line, not two
    local PAIR = { level = true, prof = true }
    local function Joined(m)
        for _, o in ipairs(db.marks) do
            if o ~= m and o.tell and o.who == m.who and math.abs(o.at - m.at) <= 20
                and (PAIR[m.kind] and o.kind == "legacy" or PAIR[o.kind] and m.kind == "legacy") then
                local a, b = PAIR[m.kind] and m or o, PAIR[m.kind] and o or m
                local who = (NB.First(m.who) or "") .. " "
                if a.text:sub(1, #who) == who and b.text:sub(1, #who) == who then
                    o.tell = nil
                    return a.text .. " and " .. b.text:sub(#who + 1)
                end
            end
        end
        return m.text
    end
    local function Step()
        waits = false
        local m = Next()
        if not m then return end
        if not IsInGuild() then m.tell = nil Tell(0.1) return end
        if Locked() then Tell(10) return end
        m.tell = nil
        local text = strtrim((Joined(m) or ""):gsub("|", ""):gsub("%c", " ")):sub(1, 250)
        if text ~= "" then pcall(SendChatMessage or C_ChatInfo.SendChatMessage, text, "GUILD") end
        Tell(2)
    end
    function Tell(wait)
        if waits then return end
        waits = true
        C_Timer.After(wait, Step)
    end
end
function NB.Mark(kind, text, more, hush) -- hush = never told in guild chat
    local m = more or {}
    m.kind, m.text = kind, text
    Stamp(m)
    table.insert(db.marks, 1, m)
    if kind ~= "own" and not hush and db.opts.guild and IsInGuild() then -- "own" = typed in by hand
        m.tell = true
        Tell(4) -- time for a Legacy challenge that comes with it
    end
    Changed("marks")
    return m
end
function NB.CanUnfirst(m) return m.kind == "boss" and m.text:find(FIRST, 1, true) ~= nil end
function NB.Unfirst(m) -- "Not my first": the kill stays, the word goes
    local a, b = m.text:find(FIRST, 1, true)
    if a then m.text = m.text:sub(1, a - 1) .. m.text:sub(b + 1) end
end

local function State()
    local me = Me()
    if not me or me == "" or me == UNKNOWNOBJECT then return nil end
    local s = db.chars[me]
    if type(s) ~= "table" then s = {}; db.chars[me] = s end
    for _, k in ipairs({ "prof", "rep", "boss" }) do if type(s[k]) ~= "table" then s[k] = {} end end
    return s, NB.First(me) -- the name as the highlights write it
end

NB.State = State

-- Each check compares with the state and brings it up to date. quiet = only the state, nothing is written down.
local function CheckLevel(s, me, quiet, level)
    level = level or Plain(UnitLevel("player"))
    if type(level) ~= "number" or level < 1 then return end
    local was = s.level
    if was and level <= was then return end
    s.level = level
    local ten = floor(level / 10) * 10
    if quiet or not was or not db.opts.level or ten <= was or ten < 10 then return end
    NB.Mark("level", format("%s reaches level %d", me, ten), { level = ten })
end

local STEP = 75
local function CheckProfs(s, me, quiet)
    if not (GetProfessions and GetProfessionInfo) then return end
    local slots = { pcall(GetProfessions) }
    if not slots[1] then return end
    for i = 2, 8 do -- some of the slots can be empty
        local ok, name, _, rank
        if slots[i] then ok, name, _, rank = pcall(GetProfessionInfo, slots[i]) end
        name, rank = Plain(name), Plain(rank)
        if ok and type(name) == "string" and type(rank) == "number" then
            local at, was = min(4, floor(rank / STEP)), s.prof[name]
            -- a profession never seen before that is already past a step isn't new, only unknown here
            if not was then s.prof[name] = at
            elseif at > was then
                s.prof[name] = at
                if not quiet and db.opts.prof then NB.Mark("prof", format("%s reaches %d %s", me, at * STEP, name)) end
            end
        end
    end
end

local EXALTED = 8
local function OneFaction(s, me, quiet, d)
    if type(d) ~= "table" then return end
    local id, now, name = Plain(d.factionID), Plain(d.reaction), Plain(d.name)
    if type(id) ~= "number" or id == 0 or type(now) ~= "number" then return end
    if Plain(d.isHeader) == true and Plain(d.isHeaderWithRep) ~= true then return end
    local was = s.rep[id]
    s.rep[id] = now
    -- first time seen = we don't know when it got there (it can sit under a closed header in the list)
    if was and was < EXALTED and now >= EXALTED and not quiet and db.opts.rep and type(name) == "string" then
        NB.Mark("rep", format("%s is Exalted with %s", me, name))
    end
end
local function CheckReps(s, me, quiet)
    local C = C_Reputation
    if not (C and C.GetNumFactions and C.GetFactionDataByIndex) then return end
    local ok, n = pcall(C.GetNumFactions)
    n = ok and Plain(n) or 0
    for i = 1, min(n, 200) do
        local fine, d = pcall(C.GetFactionDataByIndex, i)
        if fine then OneFaction(s, me, quiet, d) end
    end
end

local function Boss(s, me, id, name)
    id, name = Plain(id), Plain(name)
    if type(id) ~= "number" or type(name) ~= "string" or name == "" then return end
    if s.boss[id] then return end -- both events tell the same kill
    s.boss[id] = true
    if db.opts.boss == "off" then return end
    if db.opts.boss == "raid" and select(2, IsInInstance()) ~= "raid" then return end
    NB.Mark("boss", format("%s kills %s%s", me, name, FIRST), { boss = name })
end

local function WornEpic()
    for slot = 1, 18 do
        if slot ~= 4 then -- not the shirt
            local q = Plain(GetInventoryItemQuality and GetInventoryItemQuality("player", slot))
            if type(q) == "number" and q >= 4 then return GetInventoryItemLink("player", slot) or true end
        end
    end
end
local function CheckEpic(s, me, quiet)
    if s.epic then return end
    local link = WornEpic()
    if not link then return end
    s.epic = true
    if quiet or not db.opts.epic then return end
    local item = type(link) == "string" and not Compat.Secret(link) and link:match("|h%[(.-)%]|h")
    NB.Mark("epic", item and format("%s wears a first epic: %s", me, item) or format("%s wears a first epic", me))
end

local function MountsKnown() -- how many the game's own list has, nil if it doesn't say
    local C = C_MountJournal
    if not (C and C.GetMountIDs and C.GetMountInfoByID) then return nil end
    local ok, ids = pcall(C.GetMountIDs)
    if not ok or type(ids) ~= "table" then return nil end
    local n = 0
    for _, id in ipairs(ids) do
        local fine, _, _, _, _, _, _, _, _, _, _, got = pcall(C.GetMountInfoByID, id)
        if fine and Plain(got) == true then n = n + 1 end
    end
    return n
end
local function Riding() return IsMounted and Plain(IsMounted()) == true and not (UnitOnTaxi and Plain(UnitOnTaxi("player")) ~= false) end
local function FirstMount(s, me, id)
    if s.mount then return end
    s.mount = true
    if not db.opts.mount then return end
    local ok, name
    if id and C_MountJournal and C_MountJournal.GetMountInfoByID then ok, name = pcall(C_MountJournal.GetMountInfoByID, id) end
    name = ok and Plain(name)
    NB.Mark("mount", type(name) == "string" and name ~= "" and format("%s gets a first mount: %s", me, name) or format("%s gets a first mount", me))
end

-- a finished Legacy challenge. The game only sends this for a new one, so what you had before stays quiet
local function Earned(me, id, had)
    id = Plain(id)
    if not db.opts.legacy or Plain(had) == true or type(id) ~= "number" or not GetAchievementInfo then return end
    local ok, _, name, points = pcall(GetAchievementInfo, id)
    name, points = Plain(name), Plain(points)
    if not ok or type(name) ~= "string" or name == "" then return end
    for _, m in ipairs(db.marks) do if m.legacy == id and m.who == Me() then return end end
    points = type(points) == "number" and points > 0 and format(" (%d Legacy %s)", points, points == 1 and "point" or "points") or ""
    NB.Mark("legacy", format("%s completes %s%s", me, name, points), { legacy = id })
end

local ready = false
local function CheckAll(quiet)
    local s, me = State()
    if not s then return false end
    if not s.base then
        quiet = true
        -- from level 40 on a character may well have a mount the game's list doesn't tell us about
        if (MountsKnown() or 0) > 0 or Riding() or (Plain(UnitLevel("player")) or 0) >= 40 then s.mount = true end
    end
    CheckLevel(s, me, quiet)
    CheckProfs(s, me, quiet)
    CheckReps(s, me, quiet)
    CheckEpic(s, me, quiet)
    s.base, s.seen = true, time()
    return true
end

-- a burst of events is one look, a moment later
local waiting = {}
local function Soon(key, wait, fn)
    if waiting[key] then return end
    waiting[key] = true
    C_Timer.After(wait, function()
        waiting[key] = nil
        local s, me = State()
        if s and ready then fn(s, me) end
    end)
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, e, a, b, _, _, won)
    if e == "PLAYER_ENTERING_WORLD" then
        if ready or waiting.start then return end
        waiting.start = true
        C_Timer.After(6, function() -- skills and reputations are there by now
            local s = State()
            -- The state can be behind after a crash: then what is missing is from today and gets written down. After a
            -- longer time (the module was off) nobody knows the day, so it is only noted as known.
            local fresh = s and s.seen and time() - s.seen < 86400
            ready = CheckAll(not fresh)
            if ready then NB.Ach.Start(not fresh) end
            waiting.start = nil
            Tell(4) -- what a locked chat kept back before a /reload
        end)
        return
    end
    if not ready then return end
    if e == "PLAYER_LEVEL_UP" then
        local s, me = State()
        if s then CheckLevel(s, me, false, Plain(a)) end
    elseif e == "SKILL_LINES_CHANGED" then Soon("prof", 1, CheckProfs)
    elseif e == "UPDATE_FACTION" then Soon("rep", 3, CheckReps)
    elseif e == "FACTION_STANDING_CHANGED" then
        local s, me = State()
        a = Plain(a)
        if s and a and C_Reputation and C_Reputation.GetFactionDataByID then
            local ok, d = pcall(C_Reputation.GetFactionDataByID, a)
            if ok then OneFaction(s, me, false, d) end
        end
    elseif e == "BOSS_KILL" or (e == "ENCOUNTER_END" and Plain(won) == 1) then
        local s, me = State()
        if s then Boss(s, me, a, b) end
    elseif e == "ACHIEVEMENT_EARNED" then
        local s, me = State()
        if s then Earned(me, a, b) end
    elseif e == "PLAYER_EQUIPMENT_CHANGED" then
        local s = State()
        if s and not s.epic then Soon("epic", 0.5, CheckEpic) end
    elseif e == "NEW_MOUNT_ADDED" then
        local s, me = State()
        if s then FirstMount(s, me, Plain(a)) end
    elseif e == "PLAYER_MOUNT_DISPLAY_CHANGED" then
        local s = State()
        if s and not s.mount then Soon("mount", 1, function(st, me) if Riding() then FirstMount(st, me) end end) end
    elseif e == "PLAYER_LOGOUT" then
        local s = State()
        if s then s.seen = time() end
        NB.DropEmpty()
    end
end)
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED", "UPDATE_FACTION", "FACTION_STANDING_CHANGED",
    "BOSS_KILL", "ENCOUNTER_END", "ACHIEVEMENT_EARNED", "PLAYER_EQUIPMENT_CHANGED", "NEW_MOUNT_ADDED", "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_LOGOUT" }) do
    pcall(ev.RegisterEvent, ev, e)
end

CUI.Feedback.Start()
NB.StartLegacy()

--------------------------------------------------------------------------------
-- /note, /cysnote
--------------------------------------------------------------------------------
local function Slash(msg)
    msg = strtrim(msg or "")
    if msg == "" then NB.WriteNew() return end
    NB.NewNote(msg)
    Changed("notes")
    CUI:Print("Saved in your notes.")
end
SLASH_CYSNOTEBOOK1 = "/cysnote"
SlashCmdList.CYSNOTEBOOK = Slash
-- /note too, unless another addon has it
local taken = false
for key in pairs(SlashCmdList) do
    if type(key) == "string" and key ~= "CYSNOTEBOOK" then
        for i = 1, 5 do
            local word = rawget(_G, "SLASH_" .. key .. i)
            if type(word) == "string" and word:lower() == "/note" then taken = true end
        end
    end
end
if not taken then SLASH_CYSNOTEBOOK2 = "/note" end

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Notebook", function(page)
    local width = 480
    W.Header(page, "Highlights to write down", width):SetPoint("TOPLEFT", 0, -4)
    local y = -34
    for _, c in ipairs({ { "level", "Every 10 levels" }, { "prof", "Professions at 75, 150, 225 and 300" }, { "epic", "My first epic" },
                         { "mount", "My first mount" }, { "rep", "Reaching Exalted" }, { "legacy", "Finished Legacy challenges" },
                         { "ach", "Achievements (creatures, quests, gold, battlegrounds and more)" }, { "achPop", "Pop-up for an achievement" } }) do
        W.Checkbox(page, c[2], function() return db.opts[c[1]] end, function(on) db.opts[c[1]] = on end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    W.Dropdown(page, 230, { { "all", "First boss kills: dungeons and raids" }, { "raid", "First boss kills: raids only" }, { "off", "First boss kills: off" } },
        function() return db.opts.boss end, function(v) db.opts.boss = v end):SetPoint("TOPLEFT", 4, y - 2)
    W.Checkbox(page, "Highlights tab in the Legacy window (after a /reload)", function() return db.opts.legacyTab end, function(on) db.opts.legacyTab = on end):SetPoint("TOPLEFT", 4, y - 34)
    W.Checkbox(page, "Tell my guild about new highlights", function() return db.opts.guild end, function(on) db.opts.guild = on end):SetPoint("TOPLEFT", 4, y - 60)
    y = y - 54
    local open = W.Button(page, 150, 24, "Open the Notebook", true)
    open:SetPoint("TOPLEFT", 4, y - 40)
    open:SetScript("OnClick", function() NB.Open() end)
    local example = W.Button(page, 170, 24, "Show the pop-up")
    example:SetPoint("LEFT", open, "RIGHT", 8, 0)
    example:SetScript("OnClick", function() NB.Ach.Example() end)
    W.Notes(page, 4, y - 80, width, "", {
        { "Notes", "/note opens a new one, /note and your text saves it right away. A key for it: the game's Keybindings, AddOns." },
        { "Private", "your notes stay on your PC and are not part of profiles, Export or Reset everything. Send as feedback on a note sends a copy, and only after you press Send." },
        { "Highlights", "written down once per character, on the day it happens. What you had before is not on the list: add it yourself with its date." },
        { "Achievements", "round numbers and firsts from the game's statistics, with how far you are, on the Notebook's Achievements tab. What you reached before counts as completed." },
        { "Guild chat", "one line for each new highlight, from every character. Of the achievements only the big ones. What you had before or add yourself is never announced. If the game locks chat in a fight, the line comes after it." },
        { "Saving", "the game writes everything to your PC at a /reload or when you log out. A crash loses what came after the last one." },
        { "Feedback", "sends a bug or an idea to Cys, only when you press Send. While the Notebook is on, your addon can also carry a guildmate's feedback until Cys is online." },
    })
end)

    end,
})
CysUI.Notebook = {} -- filled in by the module and by CysNotebookPage.lua
