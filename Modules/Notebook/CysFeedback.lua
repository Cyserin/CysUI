--------------------------------------------------------------------------------
-- Cys's UI - Feedback: bugs and ideas from the Notebook to Cys, the author
--
-- An addon can't go online, so feedback travels inside the guild, as hidden addon messages on the guild channel:
--   Q[:id,id]     "is Cys on, is this his guild, and are these delivered?"
--   H             answer of Cys's own addon (not public): he is on
--   K             answer of anybody who has seen him in this guild before
--   O:tok:id,id   "I have these" -> G:id:tok "send me that one" -> D:id:i:n:data the pieces
--   A:id,id       Cys has these: everybody drops their copies, the sender sees Delivered
--   P:id:i:n:data Cys isn't on: guildmates' addons keep a copy and hand it over when they see him
-- Copies are never shown anywhere, are scrambled in the saved file (that only stops a casual look, it is no real
-- encryption) and go away once delivered or after 30 days. Second way: by mail, one click per mail.
--
-- This file never looks at the notes. It only ever gets the text the player presses Send on (F.Send).
-- Saved in CysFeedbackDB: mine[] (what this account sent), relay (copies carried), acked, guilds, to (his name).
--------------------------------------------------------------------------------
local CUI = CysUI
local F = {}
CUI.Feedback = F

local floor, max, min, format = math.floor, math.max, math.min, string.format
F.PREFIX = "CYSFB"
F.MAX_TEXT = 1000  -- letters (bytes) in one feedback
F.PER_DAY = 5
local PIECE = 190           -- a message holds 255 at most
local MAX_DATA = 2800       -- one feedback, packed
local KEEP = 30 * 86400     -- how long a copy waits for Cys
local MAX_RELAY, MAX_PER_SENDER = 60, 6
local FIELDS = { "kind", "text", "ver", "class", "level", "zone", "who", "at", "err" }

--------------------------------------------------------------------------------
-- Packing: the fields in one line, scrambled, as letters and numbers only. Also used by Cys's own addon.
--------------------------------------------------------------------------------
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local BACK = {}
for i = 1, 64 do BACK[B64:byte(i)] = i - 1 end

local function To64(s)
    local out = {}
    for i = 1, #s, 3 do
        local a, b, c = s:byte(i, i + 2)
        local n = a * 65536 + (b or 0) * 256 + (c or 0)
        local w = { floor(n / 262144), floor(n / 4096) % 64, floor(n / 64) % 64, n % 64 }
        for k = 1, c and 4 or b and 3 or 2 do out[#out + 1] = B64:sub(w[k] + 1, w[k] + 1) end
    end
    return table.concat(out)
end
local function From64(s)
    local out = {}
    for i = 1, #s, 4 do
        local a, b, c, d = s:byte(i, i + 3)
        a, b = BACK[a], BACK[b or 0]
        if not (a and b) then return nil end
        c, d = c and (BACK[c] or -1), d and (BACK[d] or -1)
        if c == -1 or d == -1 then return nil end
        local n = a * 262144 + b * 4096 + (c or 0) * 64 + (d or 0)
        out[#out + 1] = string.char(floor(n / 65536))
        if c then out[#out + 1] = string.char(floor(n / 256) % 256) end
        if d then out[#out + 1] = string.char(n % 256) end
    end
    return table.concat(out)
end

local function Scramble(id, s, back)
    local n = 7
    for i = 1, #id do n = (n * 31 + id:byte(i)) % 65537 end
    local out = {}
    for i = 1, #s do
        n = (n * 75 + 74) % 65537
        out[i] = string.char((s:byte(i) + (back and -1 or 1) * (n % 256)) % 256)
    end
    return table.concat(out)
end
local function Sum(s)
    local n = 1
    for i = 1, #s do n = (n * 33 + s:byte(i)) % 1048573 end
    return format("%05x", n)
end

-- cuts at a letter, never in the middle of one like é
function F.Cut(s, most)
    if #s <= most then return s end
    while most > 0 and (s:byte(most + 1) or 0) >= 128 and (s:byte(most + 1) or 0) < 192 do most = most - 1 end
    return s:sub(1, most)
end
local function Clean(v) -- plain text: no colors, links or control characters
    v = tostring(v or "")
    v = v:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn.-:", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|[TA].-|[ta]", "")
    return (v:gsub("|", "/"):gsub("\r", ""):gsub("[%z\1-\9\11-\31]", " "))
end
F.Clean = Clean

function F.Pack(id, item)
    local t = {}
    for i, k in ipairs(FIELDS) do t[i] = Clean(item[k]) end
    local body = To64(Scramble(id, table.concat(t, "\31")))
    return Sum(body) .. body
end
function F.Whole(data) return type(data) == "string" and #data > 5 and #data <= MAX_DATA and Sum(data:sub(6)) == data:sub(1, 5) end
function F.Unpack(id, data)
    if not F.Whole(data) then return nil end
    local s = From64(data:sub(6))
    if not s then return nil end
    s = Scramble(id, s, true)
    local item, i = {}, 0
    for part in (s .. "\31"):gmatch("(.-)\31") do
        i = i + 1
        if FIELDS[i] then item[FIELDS[i]] = Clean(part) end
    end
    if i ~= #FIELDS or (item.kind ~= "bug" and item.kind ~= "idea") or item.text == "" then return nil end
    item.at, item.level = tonumber(item.at), tonumber(item.level)
    if item.err == "" then item.err = nil end
    return item
end

-- Pieces of one feedback, put back together. Returns the data once it is complete.
function F.Collector()
    local open = {}
    return function(from, id, i, n, data)
        i, n = tonumber(i), tonumber(n)
        if not (i and n) or n < 1 or n > 16 or i < 1 or i > n then return end
        local now = GetTime()
        local held = 0
        for k, o in pairs(open) do if now - o.t > 180 then open[k] = nil else held = held + 1 end end
        local key = tostring(from) .. " " .. id
        local o = open[key]
        if not o or o.n ~= n then
            if held >= 20 then return end
            o = { n = n, have = 0, p = {} }
            open[key] = o
        end
        o.t = now
        if not o.p[i] then o.p[i] = data; o.have = o.have + 1 end
        if o.have < n then return end
        open[key] = nil
        local all = table.concat(o.p)
        return F.Whole(all) and all or nil
    end
end
function F.IsID(id) return type(id) == "string" and id:match("^%w+$") ~= nil and #id >= 6 and #id <= 16 end

local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function To36(n)
    local s = ""
    repeat local d = n % 36; s = DIGITS:sub(d + 1, d + 1) .. s; n = floor(n / 36) until n == 0
    return s
end
local function NewID() return To36(time()) .. To36(math.random(46656, 1679615)) end

--------------------------------------------------------------------------------
-- By mail: readable text, in parts of 480 letters (a mail holds 500). Subject "CysUI <id> 1/2"
--------------------------------------------------------------------------------
local MAIL = 480
function F.MailParts(item)
    local head = format("%s;%s;%s;%s;%s;%s;%s", item.kind, Clean(item.ver):gsub(";", ","), Clean(item.class), tostring(item.level or ""),
        (Clean(item.zone):gsub(";", ",")), (Clean(item.who):gsub(";", ",")), tostring(item.at or ""))
    local rest = head .. "\n" .. Clean(item.text) .. (item.err and item.err ~= "" and "\n\nError: " .. Clean(item.err) or "")
    local parts = {}
    while rest ~= "" do
        local p = F.Cut(rest, MAIL)
        parts[#parts + 1] = p
        rest = rest:sub(#p + 1)
    end
    return parts
end
function F.MailSubject(id, i, n) return format("CysUI %s %d/%d", id, i, n) end
function F.ReadMail(body) -- the parts joined again
    local head, text = body:match("^([^\n]*)\n(.*)$")
    if not head then return nil end
    local kind, ver, class, level, zone, who, at = head:match("^(%a+);([^;]*);([^;]*);([^;]*);([^;]*);([^;]*);(%d*)$")
    if (kind ~= "bug" and kind ~= "idea") or text == "" then return nil end
    return { kind = kind, ver = ver, class = class, level = tonumber(level), zone = zone, who = who, at = tonumber(at), text = Clean(text) }
end

--------------------------------------------------------------------------------
-- Everything below only runs while the Notebook module is on (F.Start)
--------------------------------------------------------------------------------
local db, started
local function Secret(v) return CysUICompat.Secret and CysUICompat.Secret(v) end
local function Changed() if F.onChange then F.onChange() end end
local function Guild()
    if not IsInGuild() then return nil end
    local g = GetGuildInfo and GetGuildInfo("player")
    if Secret(g) or type(g) ~= "string" or g == "" then return nil end
    return g
end
local function Local() -- Cys's own addon on this PC takes it straight from here
    local dev = _G.CysDev
    return dev and type(dev.TakeFeedback) == "function" and dev or nil
end

-- One message every 1.2 seconds: the game drops an addon's messages when they come faster
local queue, pumping = {}, false
local function Locked()
    if InCombatLockdown() then return true end
    local ask = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
    if not ask then return false end
    local ok, v = pcall(ask)
    return ok and (Secret(v) or v == true) or false
end
local function Pump()
    local m = queue[1]
    if not m or not IsInGuild() then wipe(queue); pumping = false; return end
    if Locked() then C_Timer.After(10, Pump) return end
    table.remove(queue, 1)
    if m.still and not m.still() then C_Timer.After(0.05, Pump) return end
    local ok, res = pcall(C_ChatInfo.SendAddonMessage, F.PREFIX, m.text, "GUILD")
    local wait = 1.2
    if ok and (res == 3 or res == 8 or res == 11) then -- 3, 8: too fast. 11: not allowed right now (a boss fight)
        m.tries = (m.tries or 0) + 1
        if m.tries <= 20 then table.insert(queue, 1, m); wait = res == 11 and 15 or 3 end
    end
    C_Timer.After(wait, Pump)
end
local function Post(text, still)
    if #queue > 200 then return end
    queue[#queue + 1] = { text = text, still = still }
    if not pumping then pumping = true; C_Timer.After(0.1, Pump) end
end
local function PostData(letter, id, data, still)
    local n = math.ceil(#data / PIECE)
    for i = 1, n do Post(format("%s:%s:%d:%d:%s", letter, id, i, n, data:sub((i - 1) * PIECE + 1, i * PIECE)), still) end
end
local function PostList(head, ids) -- as many messages as the ids need
    local line = ""
    for _, id in ipairs(ids) do
        if #head + #line + #id + 1 > 240 then Post(head .. line); line = "" end
        line = line == "" and id or line .. "," .. id
    end
    if line ~= "" then Post(head .. line) end
end

local token = To36(math.random(1679616, 60466175)) -- who is who on the channel: names can have spaces, this can't
local hereAt, askedAt, knownAt = -1e6, -1e6, -1e6 -- last word from Cys's addon, last question of ours, last K
local busy = {} -- [id] = time somebody offered or asked for it: others stand back for a moment

local function Mine(id) for _, m in ipairs(db.mine) do if m.id == id then return m end end end
local function Waiting()
    local ids = {}
    for _, m in ipairs(db.mine) do if m.state == "waiting" then ids[#ids + 1] = m.id end end
    return ids
end
local function DataOf(id)
    local m = Mine(id)
    if m then return m.state == "waiting" and F.Pack(id, m) or nil end
    return db.relay[id] and db.relay[id].d
end

local function Delivered(id)
    db.acked[id] = time()
    db.relay[id] = nil
    local m = Mine(id)
    if m and m.state ~= "done" then m.state, m.doneAt = "done", time(); Changed() end
end

local function Offer()
    local ids, now = {}, GetTime()
    for _, id in ipairs(Waiting()) do ids[#ids + 1] = id end
    for id in pairs(db.relay) do if now - (busy[id] or -1e6) > 40 then ids[#ids + 1] = id end end
    PostList("O:" .. token .. ":", ids)
end
local offering
local function OfferSoon()
    if offering then return end
    offering = true
    -- the sender first, the carriers a little later, each at another moment
    C_Timer.After(#Waiting() > 0 and 0.5 + math.random() * 2 or 4 + math.random() * 10, function() offering = nil; Offer() end)
    C_Timer.After(75, function() if next(db.relay) and GetTime() - hereAt < 120 then Offer() end end)
end

-- Cys isn't on: hand a copy to whoever is. Again on another day while it is still waiting.
local function Hand()
    for _, m in ipairs(db.mine) do
        if m.state == "waiting" and time() - (m.handed or 0) > 20 * 3600 then
            m.handed = time()
            PostData("P", m.id, F.Pack(m.id, m), function() return m.state == "waiting" end)
        end
    end
end

local function Ask()
    askedAt = GetTime()
    local ids = Waiting()
    if #ids == 0 then Post("Q") else PostList("Q:", ids) end
end
function F.Ask() -- the Feedback page opens: is this Cys's guild?
    if started and Guild() and not F.Reachable() and GetTime() - askedAt > 20 then Ask() end
end
local function AskAndHand()
    Ask()
    C_Timer.After(12, function()
        if GetTime() - hereAt > 20 then
            if F.Reachable() then Hand() end
        else
            C_Timer.After(60, function() if #Waiting() > 0 and F.Reachable() then Hand() end end) -- he heard it but it didn't arrive
        end
    end)
end

-- can feedback get to Cys from here at all? (his own PC, or a guild he has been seen in)
function F.Reachable()
    if Local() then return true end
    local g = Guild()
    return g ~= nil and db ~= nil and db.guilds[g] ~= nil
end
function F.IsHere() return Local() ~= nil or GetTime() - hereAt < 600 end
function F.List() return db and db.mine or {} end

local function Today()
    local day = date("%Y%m%d")
    if not db.today or db.today.day ~= day then db.today = { day = day, n = 0 } end
    return db.today
end
function F.LeftToday() return Local() and 99 or max(0, F.PER_DAY - Today().n) end

-- What goes with the text: version, class, level, zone, name, and the last error of CysUI (24 hours) if wanted
function F.LastError()
    local ok, list = pcall(function() return CysUIBugs and CysUIBugs.List and CysUIBugs.List() end)
    if not ok or type(list) ~= "table" then return nil end
    for _, e in ipairs(list) do
        if type(e) == "table" and type(e.msg) == "string" and not Secret(e.msg) and e.msg:find("CysUI", 1, true)
            and time() - (tonumber(e.time) or 0) < 86400 then
            return F.Cut(Clean(e.msg:match("^[^\n]*") or ""), 300)
        end
    end
end
function F.Make(kind, text, withError)
    local class = UnitClass("player")
    local zone, level, who = GetRealZoneText(), UnitLevel("player"), UnitName("player")
    return {
        kind = kind == "idea" and "idea" or "bug", text = F.Cut(strtrim(Clean(text)), F.MAX_TEXT), ver = CUI:GetVersion("CysUI") or "?",
        class = not Secret(class) and class or "", level = not Secret(level) and level or "", zone = not Secret(zone) and zone or "",
        who = not Secret(who) and who or "", at = time(), err = withError and F.LastError() or nil,
    }
end
function F.CopyText(m)
    local s = format("[CysUI %s] %s (CysUI %s, %s %s, %s)", m.kind, m.text, m.ver, m.class, tostring(m.level), m.zone)
    return ((s .. (m.err and m.err ~= "" and " Error: " .. m.err or "")):gsub("%s*\n%s*", " / "))
end

-- Sends what F.Make built. Returns true, or nil and why not.
function F.Send(item)
    if not started then return nil, "Feedback is not running." end
    if item.text == "" then return nil, "Write something first." end
    if F.LeftToday() <= 0 then return nil, "That was " .. F.PER_DAY .. " for today. Send the next one tomorrow, or copy it." end
    if not F.Reachable() then return nil, "Cys hasn't been seen in this guild. Copy it instead." end
    item.id, item.state = NewID(), "waiting"
    local dev = Local()
    if dev then
        if not dev.TakeFeedback(item.id, item, true) then return nil, "The Idea Box didn't take it." end
        item.state, item.doneAt = "done", time()
    end
    table.insert(db.mine, 1, item)
    while #db.mine > 40 do
        local last = db.mine[#db.mine]
        if last.state == "waiting" then break end
        table.remove(db.mine)
    end
    Today().n = Today().n + 1
    if not dev then AskAndHand() end
    Changed()
    return true
end
function F.Forget(id) -- off the player's own list (what was sent already can't be taken back)
    for i, m in ipairs(db.mine) do if m.id == id then table.remove(db.mine, i) Changed() return end end
end

--------------------------------------------------------------------------------
-- Mail
--------------------------------------------------------------------------------
local mailing -- the mail on its way: { m = item, part = n }
function F.MailOpen() return MailFrame ~= nil and MailFrame:IsShown() end
function F.MailTo() local g = Guild() return g and db and db.to[g] or nil end
function F.MailNext(m) return (m.mailed or 0) + 1, #F.MailParts(m) end -- which part is next, of how many
function F.MailPrice() local ok, p = pcall(GetSendMailPrice) return ok and not Secret(p) and tonumber(p) or 30 end
function F.Mail(m)
    local to = F.MailTo()
    if not to then return nil, "Cys's character isn't known here yet." end
    if not F.MailOpen() then return nil, "Open a mailbox first." end
    if mailing then return nil, "One mail is still on its way." end
    -- the game sends along whatever is on the Send page: never somebody's items or gold
    for i = 1, ATTACHMENTS_MAX_SEND or 12 do
        if HasSendMailItem and HasSendMailItem(i) then return nil, "There are items on your Send Mail page. Take them off first." end
    end
    local gold, cod = GetSendMailMoney and GetSendMailMoney() or 0, GetSendMailCOD and GetSendMailCOD() or 0
    if Secret(gold) or Secret(cod) or gold ~= 0 or cod ~= 0 then return nil, "There is gold on your Send Mail page. Take it off first." end
    local part, n = F.MailNext(m)
    local parts = F.MailParts(m)
    if not parts[part] then return nil, "It was mailed already." end
    if GetMoney() < F.MailPrice() then return nil, "You don't have enough money for the postage." end
    mailing = { m = m, part = part }
    local ok = pcall(SendMail, to, F.MailSubject(m.id, part, n), parts[part])
    if not ok then mailing = nil return nil, "The game didn't let the mail out." end
    local mine = mailing
    C_Timer.After(15, function() if mailing == mine then mailing = nil; Changed() end end)
    return true
end

--------------------------------------------------------------------------------
-- What comes in
--------------------------------------------------------------------------------
local Collect = F.Collector()
local function KnowGuild(sender)
    local g = Guild()
    if not g then return end
    local new = not db.guilds[g]
    db.guilds[g] = time()
    if sender then db.to[g] = sender end
    if new then Changed() end
end

local function Heard(text, sender)
    local letter, rest = text:match("^(%u):?(.*)$")
    if letter == "H" then
        hereAt = GetTime()
        KnowGuild(sender)
        if #Waiting() > 0 or next(db.relay) then OfferSoon() end
        Changed()
    elseif letter == "K" then
        knownAt = GetTime()
        KnowGuild()
    elseif letter == "Q" then
        if GetTime() - askedAt < 3 then return end -- our own question comes back to us
        local tell = {}
        for id in rest:gmatch("%w+") do if db.acked[id] then tell[#tell + 1] = id end end
        local at, g = GetTime(), Guild()
        C_Timer.After(2 + math.random() * 5, function()
            if hereAt >= at then return end -- Cys's addon answers for itself
            if g and db.guilds[g] and knownAt < at then Post("K", function() return knownAt < at and hereAt < at end) end
            local still = {}
            for _, id in ipairs(tell) do if (busy["A" .. id] or -1e6) < at then still[#still + 1] = id end end
            PostList("A:", still)
        end)
    elseif letter == "A" then
        for id in rest:gmatch("%w+") do if F.IsID(id) then busy["A" .. id] = GetTime(); Delivered(id) end end
    elseif letter == "O" then
        for id in (rest:match("^%w+:(.*)$") or ""):gmatch("%w+") do busy[id] = GetTime() end
    elseif letter == "G" then
        local id, tok = rest:match("^(%w+):(%w+)$")
        if not id then return end
        busy[id] = GetTime()
        if tok ~= token then return end
        local data = DataOf(id)
        if data then PostData("D", id, data, function() return not db.acked[id] end) end
    elseif letter == "P" then
        local id, i, n, data = rest:match("^(%w+):(%d+):(%d+):(.+)$")
        if not (id and F.IsID(id)) or Mine(id) or db.relay[id] or Local() then return end
        if db.acked[id] then
            if tonumber(i) == 1 then
                local at = GetTime()
                C_Timer.After(1 + math.random() * 4, function() if (busy["A" .. id] or -1e6) < at then Post("A:" .. id) end end)
            end
            return
        end
        local whole = Collect(sender, id, i, n, data)
        if not whole then return end
        local all, his = 0, 0
        for _, r in pairs(db.relay) do all = all + 1; if r.by == sender then his = his + 1 end end
        if all < MAX_RELAY and his < MAX_PER_SENDER then db.relay[id] = { d = whole, t = time(), by = sender } end
    end
end

local function Tidy()
    local now = time()
    for id, r in pairs(db.relay) do if type(r) ~= "table" or now - (r.t or 0) > KEEP then db.relay[id] = nil end end
    for id, t in pairs(db.acked) do if now - t > KEEP + 15 * 86400 then db.acked[id] = nil end end
    for _, m in ipairs(db.mine) do if m.state == "waiting" and now - (m.at or 0) > KEEP then m.state = "late" end end
end

function F.Start()
    if started or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    CysFeedbackDB = type(CysFeedbackDB) == "table" and CysFeedbackDB or {}
    db = CysFeedbackDB
    for _, k in ipairs({ "mine", "relay", "acked", "guilds", "to" }) do if type(db[k]) ~= "table" then db[k] = {} end end
    started = true
    Tidy()
    pcall(C_ChatInfo.RegisterAddonMessagePrefix, F.PREFIX)
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "CHAT_MSG_ADDON", "PLAYER_ENTERING_WORLD", "MAIL_SHOW", "MAIL_CLOSED", "MAIL_SEND_SUCCESS", "MAIL_FAILED" }) do pcall(ev.RegisterEvent, ev, e) end
    ev:SetScript("OnEvent", function(_, e, a, b, c, d)
        if e == "CHAT_MSG_ADDON" then
            if Secret(a) or a ~= F.PREFIX or Secret(b) or type(b) ~= "string" or Secret(c) or c ~= "GUILD" then return end
            if Secret(d) or type(d) ~= "string" then d = nil end
            Heard(b, d)
        elseif e == "PLAYER_ENTERING_WORLD" then
            if not (a or b) then return end -- login or /reload only
            C_Timer.After(15, function()
                if Local() or not Guild() then return end
                if #Waiting() > 0 then AskAndHand() elseif next(db.relay) then Ask() end
            end)
        elseif e == "MAIL_SEND_SUCCESS" then
            if mailing then
                mailing.m.mailed = mailing.part
                mailing = nil
                Changed()
            end
        elseif e == "MAIL_FAILED" then
            if mailing then mailing = nil; CUI:Print("The feedback mail didn't go out."); Changed() end
        else Changed() end
    end)
end
