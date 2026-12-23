--------------------------------------------------------------------------------
-- Cys's Damage Meter - Fight Report (WoW Forever)
--
-- The big window behind the meter: everything the game counted in a fight, for every player, on one screen.
--
--   Overview   every player with DPS, damage, HPS, healing, absorbs, taken, avoidable, interrupts, dispels, deaths
--   Spells     one player's spells (casts and average for your own), click a spell for who it hit
--   Targets    who a player hit and how much of each enemy's damage was theirs (or who hit them, with the spells)
--   Compare    two players side by side, or yourself against an earlier try on the same boss
--   Timeline   damage, healing, damage taken or threat over the fight, with deaths and your big cooldowns marked, and
--              a tank view (damage taken with who had aggro, everyone's threat below it)
--   Hits       every ability that hit the group, who took it and what was avoidable
--   Enemies    every enemy and who damaged it
--   Deaths     the last hits before each death
--   Bosses     saved boss tries (kept between sessions) with your personal bests
--
-- Where the numbers come from: the game's own meter (C_DamageMeter). During a fight its numbers are locked, so a
-- report is read once the fight is over, a few milliseconds per frame. Boss tries are packed into short strings
-- and kept per character.
--
-- The timeline: an addon can't subtract two locked numbers, but the game can draw them. Every two seconds the
-- running totals are noted as they are (locked); later each slice of the graph is two bars drawn by the game, one
-- hanging below the baseline by the old total and one standing on its end by the new total. What sticks out above
-- the baseline is exactly the damage done in that slice.
--
-- Loaded by CysMeter.lua, which hands over its helpers (M). Nothing here runs when the meter is switched off.
--------------------------------------------------------------------------------
CysUI.MeterReportBody = function(M)
local CUI = CysUI
local W = CUI.W
local T = W.T
local Secret = CysUICompat.Secret
local db = M.db
local DT, ST = M.DT, M.ST
local Plain, PlainText, IsTrue, Short, Length = M.Plain, M.PlainText, M.IsTrue, M.Short, M.Length
local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local FLAT = "Interface\\Buttons\\WHITE8X8"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local PET_ICON = "Interface\\Icons\\Ability_Hunter_Pet_Wolf"
local GREY, SOFT, WHITE = { 0.66, 0.62, 0.55 }, { 0.78, 0.74, 0.67 }, { 1, 1, 1 }
local RED, GREEN, ORANGE = { 1, 0.48, 0.42 }, { 0.38, 0.86, 0.48 }, { 0.94, 0.66, 0.28 }

local R = { live = {}, timelines = {} }
CUI.MeterReport = R

CysUICharDB = CysUICharDB or {}
CysUICharDB.meterFights = CysUICharDB.meterFights or {} -- saved boss tries, newest first (packed)
CysUICharDB.meterBest = CysUICharDB.meterBest or {}     -- [boss] = { dps, hps }

-- the lists a report reads. spells = also read every player's own spells for it
local LISTS = {
    { k = "dmg",   label = "Damage",       type = DT.DamageDone,           per = "DPS", spells = true },
    { k = "heal",  label = "Healing",      type = DT.HealingDone,          per = "HPS", spells = true },
    { k = "abs",   label = "Absorbs",      type = DT.Absorbs,              per = "per sec", spells = true },
    { k = "taken", label = "Damage taken", type = DT.DamageTaken,          per = "per sec", spells = true },
    { k = "avoid", label = "Avoidable",    type = DT.AvoidableDamageTaken },
    { k = "ints",  label = "Interrupts",   type = DT.Interrupts,           spells = true, count = true },
    { k = "disp",  label = "Dispels",      type = DT.Dispels,              spells = true, count = true },
}
local LIST = {}
for _, l in ipairs(LISTS) do LIST[l.k] = l end
R.LISTS = LISTS

--------------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------------
local function Hex(c) return string.format("%02X%02X%02X", c[1] * 255, c[2] * 255, c[3] * 255) end
local function ClassHex(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if not c then return "E0E0E0" end
    return Hex({ c.r, c.g, c.b })
end
local function ClassText(p) return "|cFF" .. ClassHex(p.c) .. (p.n or "?") .. "|r" end
local function Pct(part, whole, digits)
    if not (part and whole) or whole <= 0 then return "" end
    return string.format(digits == 0 and "%.0f%%" or "%.1f%%", part / whole * 100)
end
local function Num(v) return v and v ~= 0 and (Short(v)) or "0" end
local function SpellName(id)
    if not id or id == 0 or id == 88163 then return "Melee" end
    local ok, name = pcall(C_Spell.GetSpellName, id)
    return ok and type(name) == "string" and name or ("Spell " .. id)
end
local function SpellRank(id) -- "  Rank 8" in grey, where the spell has ranks
    if not id or id == 0 or not C_Spell.GetSpellSubtext then return "" end
    local ok, sub = pcall(C_Spell.GetSpellSubtext, id)
    return ok and type(sub) == "string" and sub ~= "" and ("  |cFFB9AE99" .. sub .. "|r") or ""
end
local function SpellIcon(id)
    if not id or id == 0 or id == 88163 then return "Interface\\Icons\\INV_Sword_04" end
    local ok, tex = pcall(C_Spell.GetSpellTexture, id)
    return ok and tex or QUESTION
end
local function Busy() return InCombatLockdown() and true or false end

--------------------------------------------------------------------------------
-- Reading a fight from the game (out of combat), spread over frames
--   sel = { kind = "id", id = n, name = s } / { kind = "current" } / { kind = "overall" }
-- gives a fight table F with plain values only:
--   F.players[i] = { n, c, me, g, dmg, dps, heal, hps, abs, taken, avoid, ints, disp, deaths,
--                    sp = { dmg = { { id, a, pet, u, av, ok } ... }, heal = ..., ... } }
--   F.enemies[i] = { n, a, by = { { p = player or nil, n, c, pet, id, a } ... } }
--   F.deathList[i] = { n, c, t, ev = { { dt, id, n, u, a, hp, av, ok } ... } }
--------------------------------------------------------------------------------
local function GetList(sel, dt)
    if dt == nil then return nil end
    local ok, s
    if sel.kind == "id" then ok, s = pcall(C_DamageMeter.GetCombatSessionFromID, sel.id, dt)
    else ok, s = pcall(C_DamageMeter.GetCombatSessionFromType, sel.kind == "overall" and ST.Overall or ST.Current, dt) end
    if ok then M.FixRates(s, M.OwnSecs(sel.kind == "id" and sel.id or nil, sel.kind ~= "overall" and ST.Current or nil)) end
    s = ok and type(s) == "table" and s or nil
    -- battlegrounds: without the enemy players the game counts too
    return s and M.OurSide(s, dt, sel.kind == "id" and sel.id or nil, sel.kind == "overall" and ST.Overall or ST.Current)
end
local function GetSource(sel, dt, guid, creature)
    local ok, s
    if sel.kind == "id" then ok, s = pcall(C_DamageMeter.GetCombatSessionSourceFromID, sel.id, dt, guid, creature)
    else ok, s = pcall(C_DamageMeter.GetCombatSessionSourceFromType, sel.kind == "overall" and ST.Overall or ST.Current, dt, guid, creature) end
    return ok and type(s) == "table" and s or nil
end
local function Key(src)
    local g = PlainText(src.sourceGUID)
    if g then return g end
    local n = PlainText(src.name)
    return n and ("n:" .. n) or nil
end

-- one spell list into short rows, the same spell from the same pet / unit added up
local function Spells(detail)
    local out, by = {}, {}
    for _, sp in ipairs(detail and type(detail.combatSpells) == "table" and detail.combatSpells or {}) do
        local id, amount = sp.spellID, sp.totalAmount
        if Plain(id) and Plain(amount) and amount > 0 then
            local d = type(sp.combatSpellDetails) == "table" and (sp.combatSpellDetails[1] or sp.combatSpellDetails) or nil
            local pet = PlainText(sp.creatureName)
            local unit = d and PlainText(d.unitName) or nil
            local k = id .. "|" .. (pet or "") .. "|" .. (unit or "")
            local row = by[k]
            if not row then
                row = { id = id, a = 0, pet = pet, u = unit, av = IsTrue(sp.isAvoidable) or nil, ok = 0 }
                by[k] = row
                out[#out + 1] = row
            end
            row.a = row.a + amount
            if Plain(sp.overkillAmount) then row.ok = row.ok + sp.overkillAmount end
        end
    end
    table.sort(out, function(a, b) if a.a ~= b.a then return a.a > b.a end return a.id < b.id end)
    return out
end

local function ReadFight(sel, Pause)
    local F = { players = {}, enemies = {}, deathList = {}, name = sel.name, live = true }
    local byKey = {}
    local function Player(src)
        local k = Key(src)
        if not k then return nil end
        local p = byKey[k]
        if not p then
            local class = PlainText(src.classFilename)
            p = { n = PlainText(src.name) or "?", c = class, me = src.isLocalPlayer == true or nil, g = k, deaths = 0, sp = {} }
            if M.NameKey then p.n = M.NameKey(p.n) or p.n end
            byKey[k] = p
            F.players[#F.players + 1] = p
        end
        return p
    end
    local any = false
    for _, l in ipairs(LISTS) do
        local s = GetList(sel, l.type)
        local sources = s and type(s.combatSources) == "table" and s.combatSources or {}
        if s and s.noFoes then F.noFoes = true end
        if s and not F.dur and Plain(s.durationSeconds) and s.durationSeconds > 0 then F.dur = s.durationSeconds end
        for _, src in ipairs(sources) do
            if not Plain(src.totalAmount) then return nil, "locked" end
            any = true
            local p = src.totalAmount > 0 and Player(src)
            if p then
                p[l.k] = src.totalAmount
                if l.k == "dmg" and Plain(src.amountPerSecond) then p.dps = src.amountPerSecond end
                if l.k == "heal" and Plain(src.amountPerSecond) then p.hps = src.amountPerSecond end
                if l.spells then
                    p.sp[l.k] = Spells(GetSource(sel, l.type, src.sourceGUID, src.sourceCreatureID))
                    Pause()
                end
            end
        end
        Pause()
    end
    -- enemies and who hit them
    local s = GetList(sel, DT.EnemyDamageTaken)
    local names = {}
    for _, p in ipairs(F.players) do names[p.n] = names[p.n] or p end
    for i, src in ipairs(s and type(s.combatSources) == "table" and s.combatSources or {}) do
        if i > 40 then break end
        if not Plain(src.totalAmount) then return nil, "locked" end
        local detail = GetSource(sel, DT.EnemyDamageTaken, src.sourceGUID, src.sourceCreatureID)
        local e = { n = PlainText(src.name) or "Enemy", a = src.totalAmount, by = {} }
        for _, sp in ipairs(detail and type(detail.combatSpells) == "table" and detail.combatSpells or {}) do
            local each = M.Casters(sp)
            for _, c in ipairs(each or {}) do
                local who = type(c) == "table" and M.NameKey(c.unitName)
                local amount = type(c) == "table" and ((Plain(c.amount) and c.amount > 0 and c.amount)
                    or (#each == 1 and Plain(sp.totalAmount) and sp.totalAmount)) or nil
                if who and amount and amount > 0 and Plain(sp.spellID) then
                    e.by[#e.by + 1] = { p = names[who], n = who, c = PlainText(c.unitClassFilename), pet = IsTrue(c.isPet) or nil, id = sp.spellID, a = amount }
                end
            end
        end
        if e.a > 0 then F.enemies[#F.enemies + 1] = e end
        Pause()
    end
    -- deaths, in the order they happened
    s = GetList(sel, DT.Deaths)
    for _, src in ipairs(s and type(s.combatSources) == "table" and s.combatSources or {}) do
        local name = PlainText(src.name)
        if name then
            local d = { n = M.NameKey(name) or name, c = PlainText(src.classFilename), t = Plain(src.deathTimeSeconds) and src.deathTimeSeconds >= 0 and src.deathTimeSeconds or nil, ev = {} }
            local recap, maxHP = M.Recap(src)
            if recap then
                local last = Plain(recap[#recap].timestamp) and recap[#recap].timestamp or nil
                for i = max(1, #recap - 14), #recap do
                    local e = recap[i]
                    local hp = Plain(e.currentHP) and maxHP and maxHP > 0 and min(100, floor(e.currentHP / maxHP * 100 + 0.5)) or nil
                    if i == #recap then hp = 0 end
                    d.ev[#d.ev + 1] = { dt = last and Plain(e.timestamp) and e.timestamp - last or nil, id = Plain(e.spellId) and e.spellId or nil,
                        n = M.RecapSpell(e), u = PlainText(e.sourceName), a = Plain(e.amount) and e.amount or 0, hp = hp,
                        av = IsTrue(e.avoidable) or nil, ok = Plain(e.overkill) and e.overkill > 0 and e.overkill or nil }
                end
            end
            F.deathList[#F.deathList + 1] = d
            any = true
            local p = Player(src)
            if p then p.deaths = p.deaths + 1 end
            Pause()
        end
    end
    table.sort(F.deathList, function(a, b) if (a.t or 0) ~= (b.t or 0) then return (a.t or 0) < (b.t or 0) end return a.n < b.n end)
    if not any then return nil, "empty" end
    return F
end

-- totals, per second where the game gave none, and the order everyone is listed in
local function Finish(F)
    F.tot = {}
    for _, l in ipairs(LISTS) do F.tot[l.k] = 0 end
    for _, p in ipairs(F.players) do
        for _, l in ipairs(LISTS) do
            p[l.k] = p[l.k] or 0
            F.tot[l.k] = F.tot[l.k] + p[l.k]
        end
        p.deaths = p.deaths or 0
        local d = F.dur and F.dur > 0 and F.dur or nil
        p.dps = p.dps or (d and p.dmg / d) or 0
        p.hps = p.hps or (d and p.heal / d) or 0
        if p.me then F.me = p end
    end
    return F
end

local jobs, worker = {}, CreateFrame("Frame")
worker:Hide()
worker:SetScript("OnUpdate", function(self)
    local job = jobs[1]
    if not job then self:Hide() return end
    job.t0 = debugprofilestop()
    local ok, F, why = coroutine.resume(job.co)
    if coroutine.status(job.co) == "dead" then
        table.remove(jobs, 1)
        if not ok then geterrorhandler()(F); F, why = nil, "error" end
        job.done(F and Finish(F) or nil, why)
    end
end)
local function Read(sel, done)
    local job = { done = done }
    job.co = coroutine.create(function()
        return ReadFight(sel, function()
            if debugprofilestop() - job.t0 > 3 then coroutine.yield() end -- about 3 ms a frame
        end)
    end)
    jobs[#jobs + 1] = job
    worker:Show()
end

--------------------------------------------------------------------------------
-- Saved boss tries: lists are packed into strings ("a~b~c^a~b~c") so 25 raids stay small on disk and in memory
--------------------------------------------------------------------------------
local function Clean(v)
    if v == nil then return "" end
    if v == true then return "1" end
    if type(v) == "number" then return v % 1 == 0 and string.format("%d", v) or string.format("%.1f", v) end
    return (tostring(v):gsub("[~%^]", " "))
end
local function PackRows(list, fields, limit)
    local rows = {}
    for i = 1, min(#list, limit or #list) do
        local r = {}
        for j, f in ipairs(fields) do r[j] = Clean(list[i][f]) end
        rows[i] = table.concat(r, "~")
    end
    return table.concat(rows, "^")
end
local NUMERIC = { id = true, a = true, ok = true, dt = true, hp = true, t = true, p = true, deaths = true, dps = true, hps = true,
    dmg = true, heal = true, abs = true, taken = true, avoid = true, ints = true, disp = true, hold = true }
local FLAG = { me = true, pet1 = true, av = true }
local function UnpackRows(str, fields)
    local out = {}
    if type(str) ~= "string" or str == "" then return out end
    for row in str:gmatch("[^%^]+") do
        local r, j = {}, 0
        for v in (row .. "~"):gmatch("([^~]*)~") do
            j = j + 1
            local f = fields[j]
            if f and v ~= "" then
                if NUMERIC[f] then r[f] = tonumber(v) elseif FLAG[f] then r[f] = true else r[f] = v end
            end
        end
        out[#out + 1] = r
    end
    return out
end
local P_FIELDS = { "n", "c", "me", "dmg", "dps", "heal", "hps", "abs", "taken", "avoid", "ints", "disp", "deaths", "hold" }
local S_FIELDS = { "id", "a", "pet", "u", "av", "ok" }
local B_FIELDS = { "p", "n", "c", "pet1", "id", "a" }
local D_FIELDS = { "dt", "id", "n", "u", "a", "hp", "av", "ok" }
local S_LIMIT = { dmg = 20, heal = 16, abs = 8, taken = 14, ints = 6, disp = 6 }

local function Pack(F)
    local S = { v = 1, name = F.name, kill = F.kill or nil, t = F.t, dur = F.dur, zone = F.zone, size = F.size }
    S.P = PackRows(F.players, P_FIELDS)
    S.S, S.E, S.D = {}, {}, {}
    local index = {}
    for i, p in ipairs(F.players) do
        index[p] = i
        local e = {}
        for k, lim in pairs(S_LIMIT) do
            if p.sp[k] and #p.sp[k] > 0 then e[k] = PackRows(p.sp[k], S_FIELDS, p.me and 40 or lim) end
        end
        S.S[i] = e
    end
    for i = 1, min(#F.enemies, 12) do
        local e, by = F.enemies[i], {}
        for _, b in ipairs(e.by) do
            local at = b.p and index[b.p]
            by[#by + 1] = { p = at, n = not at and b.n or nil, c = not at and b.c or nil, pet1 = b.pet, id = b.id, a = b.a }
        end
        table.sort(by, function(a, b) return a.a > b.a end)
        S.E[i] = { n = e.n, a = e.a, by = PackRows(by, B_FIELDS, 160) }
    end
    for i, d in ipairs(F.deathList) do S.D[i] = { n = d.n, c = d.c, t = d.t, ev = PackRows(d.ev, D_FIELDS) } end
    if F.casts then
        local list = {}
        for id, n in pairs(F.casts) do list[#list + 1] = { id = id, a = n } end
        table.sort(list, function(a, b) return a.id < b.id end)
        S.C = PackRows(list, { "id", "a" })
    end
    return S
end
local function Unpack(S)
    local F = { name = S.name, kill = S.kill, t = S.t, dur = S.dur, zone = S.zone, size = S.size, boss = true, saved = S, enemies = {}, deathList = {} }
    F.players = UnpackRows(S.P, P_FIELDS)
    for i, p in ipairs(F.players) do
        p.sp = {}
        p.g = "n:" .. (p.n or "?")
        for k, str in pairs(S.S and S.S[i] or {}) do
            p.sp[k] = UnpackRows(str, S_FIELDS)
            for _, r in ipairs(p.sp[k]) do r.a, r.ok = r.a or 0, r.ok or 0 end
        end
    end
    for i, e in ipairs(S.E or {}) do
        local by = UnpackRows(e.by, B_FIELDS)
        for _, b in ipairs(by) do
            local p = b.p and F.players[b.p]
            b.p, b.pet, b.a = p, b.pet1, b.a or 0
            if p then b.n, b.c = p.n, p.c end
        end
        F.enemies[i] = { n = e.n, a = e.a, by = by }
    end
    for i, d in ipairs(S.D or {}) do F.deathList[i] = { n = d.n, c = d.c, t = d.t, ev = UnpackRows(d.ev, D_FIELDS) } end
    if S.C then
        F.casts = {}
        for _, r in ipairs(UnpackRows(S.C, { "id", "a" })) do F.casts[r.id] = r.a end
    end
    return Finish(F)
end
R.Pack, R.Unpack = Pack, Unpack -- (kept reachable for testing)

local function SaveFight(F)
    local list = CysUICharDB.meterFights
    table.insert(list, 1, Pack(F))
    local keep = db.histKeep or 25
    while #list > keep do table.remove(list) end
end

--------------------------------------------------------------------------------
-- Recording while a fight runs: the running totals every two seconds (for the timeline) and your own casts.
-- Totals are stored as the game hands them out, locked or not; nothing here reads them.
--------------------------------------------------------------------------------
local TL_KEYS = { "dmg", "heal", "taken" }
local rec -- the fight being recorded
local lastTL -- the newest finished one
local function NewestID()
    local ok, list = pcall(C_DamageMeter.GetAvailableCombatSessions)
    local s = ok and type(list) == "table" and list[#list]
    return s and Plain(s.sessionID) and s.sessionID or 0, ok and type(list) == "table" and list or {}
end
local roster, unitOf -- ids of the group, for the few cases where the game locks who a row belongs to (and id -> unit)
local function Roster()
    if roster then return roster end
    roster, unitOf = {}, {}
    local function Add(unit)
        local ok, g = pcall(UnitGUID, unit)
        if ok and PlainText(g) then roster[#roster + 1] = g; unitOf[g] = unit end
    end
    if IsInRaid and IsInRaid() then for i = 1, 40 do if UnitExists("raid" .. i) then Add("raid" .. i) end end
    else Add("player"); for i = 1, 4 do if UnitExists("party" .. i) then Add("party" .. i) end end end
    return roster
end
local function Yes(fn, ...) -- true only for a plain yes (a locked answer counts as no)
    if not fn then return false end
    local ok, v = pcall(fn, ...)
    return ok and IsTrue(v)
end
local function IsTank(unit)
    if not unit then return false end
    local ok, role = pcall(UnitGroupRolesAssigned or function() end, unit)
    return (ok and PlainText(role) == "TANK") or Yes(GetPartyAssignment, "MAINTANK", unit)
end
-- whose threat list to note: the boss, else what you are fighting, else what someone in your group is fighting
local function Mob()
    local function Good(u) return Yes(UnitExists, u) and Yes(UnitCanAttack, "player", u) and not Yes(UnitIsDead, u) end
    for i = 1, 5 do if Good("boss" .. i) then return "boss" .. i end end
    if Good("target") then return "target" end
    for _, g in ipairs(Roster()) do if Good(unitOf[g] .. "target") then return unitOf[g] .. "target" end end
end
-- everyone's threat in % (100 = has the mob; on a boss the number is locked, so it is only kept and drawn, never read)
-- and who had the mob, which the game does tell
local function SampleThreat(n)
    if not UnitDetailedThreatSituation then return end
    local mob = Mob()
    if not mob then return end
    local th = rec.thr
    local okN, name = pcall(UnitName, mob)
    th.mob[n] = okN and PlainText(name) or nil
    for _, g in ipairs(Roster()) do
        local u = unitOf[g]
        local ok, tanking, _, scaled = pcall(UnitDetailedThreatSituation, u, mob)
        if ok and type(scaled) == "number" then
            local d = th.by[g]
            if not d then
                d = {}
                th.by[g] = d
                local okU, un = pcall(UnitName, u)
                un = okU and M.NameKey(un)
                if un then th.names[un] = g end
            end
            d[n] = scaled
            local okS, status = pcall(UnitThreatSituation or function() end, u, mob)
            if (okS and Plain(status) and status >= 2) or IsTrue(tanking) then th.hold[n] = g end
        end
    end
end
local CUR = { kind = "current" }
local function Sample()
    if not rec then return end
    local now = GetTime() - rec.start
    local n = #rec.times
    -- long fights: every 2 s at first, 4 s after 200 samples, 8 s after 400
    if n > 0 and now - rec.times[n] < (n > 400 and 7.5 or n > 200 and 3.5 or 1.5) then return end
    n = n + 1
    rec.times[n] = now
    SampleThreat(n)
    for _, k in ipairs(TL_KEYS) do
        local s = GetList(CUR, LIST[k].type)
        if s then
            rec.tot[k][n] = s.totalAmount
            local data, unknown = rec.src[k], false
            for _, src in ipairs(type(s.combatSources) == "table" and s.combatSources or {}) do
                local key = Key(src)
                if not key then key = PlainText(M.WhoIs(src)) end
                if key then
                    data[key] = data[key] or {}
                    data[key][n] = src.totalAmount
                else
                    unknown = true
                end
            end
            if unknown and (n % 2 == 1 or #Roster() <= 5) then -- names locked: ask for each group member by id instead
                local many = #Roster() > 5
                for _, g in ipairs(Roster()) do
                    -- damage taken in a raid: only the tanks and whoever has the mob
                    if not (data[g] and data[g][n] ~= nil) and (k ~= "taken" or not many or rec.thr.hold[n] == g or IsTank(unitOf[g])) then
                        local d = GetSource(CUR, LIST[k].type, g)
                        if d and d.totalAmount ~= nil then data[g] = data[g] or {}; data[g][n] = d.totalAmount end
                    end
                end
            end
        end
    end
end
local function StartRec()
    rec = { start = GetTime(), times = {}, tot = { dmg = {}, heal = {}, taken = {} }, src = { dmg = {}, heal = {}, taken = {} },
        thr = { by = {}, hold = {}, mob = {}, names = {} }, casts = {}, log = {}, before = (NewestID()) }
    lastTL = rec
end
local function StopRec()
    if not rec then return end
    if db.timeline then Sample() end
    rec.stop = GetTime() - rec.start
    rec = nil
end
C_Timer.NewTicker(2, function()
    if rec and db.timeline and GetTime() - rec.start > 1.5 then Sample() end
end)
local cdCache = {}
local function BigCooldown(id) -- seconds, for spells with a cooldown of 45 s or more
    if cdCache[id] == nil then
        local ok, ms = pcall(GetSpellBaseCooldown or function() end, id)
        cdCache[id] = ok and Plain(ms) and ms >= 45000 and ms / 1000 or false
    end
    return cdCache[id]
end
-- tie the recording to the game's fight id once the fight is in its list
local function Attach(tl, id)
    if not (tl and id and id > 0) then return end
    tl.sid = id
    R.timelines[#R.timelines + 1] = tl
    while #R.timelines > 12 do table.remove(R.timelines, 1) end
end
-- is this fight in the game's list the one just recorded? (about the same length, and not taken by another recording)
local function Fits(tl, s)
    if not (tl and s and Plain(s.sessionID)) then return false end
    for _, o in ipairs(R.timelines) do if o.sid == s.sessionID then return false end end
    local len = M.OwnSecs(s.sessionID) or s.durationSeconds
    -- a length hours past ours is the game's clock running on, not another fight
    if not Plain(len) or not tl.stop or len > tl.stop + 1800 then return s.sessionID > tl.before end
    return abs(len - tl.stop) < max(10, tl.stop * 0.35)
end
local function TimelineOf(sid)
    for i = #R.timelines, 1, -1 do if R.timelines[i].sid == sid then return R.timelines[i] end end
    return nil
end
-- a player's own list of threat samples, and how much of the fight they had the mob (0-100, nil = not known)
local function ThreatKey(tl, p)
    local th = tl and tl.thr
    if not (th and p) then return nil end
    return th.by[p.g] and p.g or th.names[p.n]
end
local function HoldOf(tl, p)
    local key = ThreatKey(tl, p)
    if not (tl and tl.thr and next(tl.thr.hold)) then return nil end
    local all, mine = 0, 0
    for _, g in pairs(tl.thr.hold) do all = all + 1; if g == key then mine = mine + 1 end end
    return floor(mine / all * 100 + 0.5)
end
-- your casts for the fight a meter window shows (nil when not recorded)
function R.CastsFor(segmentID, overall)
    if overall then return nil end
    local tl
    if segmentID then tl = TimelineOf(segmentID) else tl = lastTL end
    return tl and tl.casts or nil
end

--------------------------------------------------------------------------------
-- After a boss: read the try, save it, keep your best, one line in your own chat
--------------------------------------------------------------------------------
local enc, pending, used = nil, {}, {} -- used = fight ids already saved as a boss try
local function Rank(F, p, key)
    local r = 1
    for _, o in ipairs(F.players) do if o ~= p and (o[key] or 0) > (p[key] or 0) then r = r + 1 end end
    return r
end
local function AfterBoss(F)
    SaveFight(F)
    local me = F.me
    local best = CysUICharDB.meterBest[F.name] or {}
    CysUICharDB.meterBest[F.name] = best
    local key = me and me.heal > me.dmg and "hps" or "dps"
    local old = best[key]
    local newBest = false
    if me and (F.dur or 0) >= 30 then
        for _, k in ipairs({ "dps", "hps" }) do
            if me[k] > 0 and me[k] > (best[k] or 0) then
                best[k] = me[k]
                best[k .. "T"] = F.t
                if k == key then newBest = true end
            end
        end
    end
    if db.bossLine then
        local line = "|cFFFFD100" .. F.name .. "|r " .. (F.kill and "|cFF61DB7Akill|r" or "|cFFFF7B6Bwipe|r") .. " " .. (Length(F.dur) or "")
        if me then
            line = line .. " - you: " .. Num(me[key]) .. " " .. key:upper() .. " (#" .. Rank(F, me, key) .. " of " .. #F.players .. ")"
            if newBest and old then line = line .. ", |cFFFFD100new best|r (was " .. Num(old) .. ")"
            elseif newBest then line = line .. ", first one on record"
            elseif old then line = line .. ", best " .. Num(old) end
        end
        line = line .. " - " .. #F.deathList .. (#F.deathList == 1 and " death" or " deaths")
        CUI:Print(line .. "  |cFF4FC3F7|Haddon:CysUI:meterfight:" .. (F.t or 0) .. "|h[Fight report]|h|r")
    end
    if R.frame and R.frame:IsShown() then R.Paint() end
end
local function Pump() -- saves the waiting boss tries once their numbers are unlocked
    local p = pending[1]
    if not p or p.busy or Busy() then return end
    p.tries = p.tries + 1
    if not p.sel then
        local newest, list = NewestID()
        for i = #list, max(1, #list - 5), -1 do -- the fight named after the boss, else the newest one since the pull
            local s = list[i]
            if Plain(s.sessionID) and s.sessionID >= p.before and not used[s.sessionID] and PlainText(s.name) and s.name:find(p.name, 1, true) then p.sel = { kind = "id", id = s.sessionID } break end
        end
        if not p.sel and newest > p.before then p.sel = { kind = "id", id = newest } end
        if not p.sel and p.tries >= 8 then p.sel = { kind = "current" } end
        if p.sel then
            local id = p.sel.id or (Fits(p.tl, list[#list]) and newest) or nil
            if id then used[id] = true; Attach(p.tl, id) end
        end
    end
    if not p.sel then return end
    if p.sel.id and not M.OwnSecs(p.sel.id) then -- pulled on without leaving combat while the game's clock is hours off
        local _, list = NewestID()
        for _, s in ipairs(list) do
            if Plain(s.sessionID) and s.sessionID == p.sel.id and Plain(s.durationSeconds) and s.durationSeconds > p.dur + 1800 then M.SetSecs(p.sel.id, max(1, p.dur)) end
        end
    end
    p.busy = true
    Read(p.sel, function(F, why)
        p.busy = nil
        if F and F.tot.dmg + F.tot.heal + F.tot.taken > 0 then
            table.remove(pending, 1)
            F.name, F.kill, F.t, F.zone, F.size, F.boss = p.name, p.kill, p.t, p.zone, p.size, true
            F.dur = F.dur or p.dur
            F.casts = p.tl and p.tl.casts
            if p.tl then p.tl.keys = {}; for _, o in ipairs(F.players) do p.tl.keys[o.n] = o.g; o.hold = HoldOf(p.tl, o) end end -- name -> id, for the saved copy
            AfterBoss(F)
        elseif why ~= "locked" and p.tries > 12 then
            table.remove(pending, 1) -- the game has nothing for this one
        end
    end)
end
C_Timer.NewTicker(1, Pump)

local ev = CreateFrame("Frame")
for _, e in ipairs({ "ENCOUNTER_START", "ENCOUNTER_END", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "GROUP_ROSTER_UPDATE", "DAMAGE_METER_RESET" }) do
    pcall(ev.RegisterEvent, ev, e)
end
pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_SUCCEEDED", "player", "pet")
ev:SetScript("OnEvent", function(_, event, ...)
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        local _, _, id = ...
        if rec and Plain(id) then
            rec.casts[id] = (rec.casts[id] or 0) + 1
            if #rec.log < 60 and BigCooldown(id) then rec.log[#rec.log + 1] = { t = GetTime() - rec.start, id = id } end
        end
    elseif event == "ENCOUNTER_START" then
        local _, name, _, size = ...
        name = PlainText(name)
        if not name then return end
        if not rec or GetTime() - rec.start > 10 then StopRec(); StartRec() end -- a boss pulled out of trash gets its own recording
        enc = { name = name, size = Plain(size) and size or nil, start = GetTime(), before = rec.before, tl = rec }
    elseif event == "ENCOUNTER_END" then
        local _, name, _, size, success = ...
        local e = enc
        enc = nil
        if not e then return end
        local zone = GetInstanceInfo and GetInstanceInfo()
        e.kill = success == 1 or success == true or nil
        e.t, e.dur = (time or os.time)(), GetTime() - e.start
        e.size, e.zone, e.tries = e.size or (Plain(size) and size) or nil, PlainText(zone), 0
        if e.tl then e.tl.t = e.t end
        if rec == e.tl then StopRec() end
        pending[#pending + 1] = e
        if not e.kill and M.OnWipe then M.OnWipe() end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if not rec then StartRec() end
        if R.frame and R.frame:IsShown() and db.reportClose then R.frame:Hide() end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if rec and not enc then -- a fight without a boss (while a boss is up you may just have died: keep recording)
            local tl = rec
            StopRec()
            C_Timer.After(2, function()
                local id, list = NewestID()
                if not tl.sid and Fits(tl, list[#list]) then Attach(tl, id) end
            end)
        end
    elseif event == "GROUP_ROSTER_UPDATE" then
        roster = nil
    elseif event == "DAMAGE_METER_RESET" then
        wipe(R.timelines)
        wipe(R.live)
        wipe(used)
    end
end)

--------------------------------------------------------------------------------
-- Sending lines to chat (also used by the meter windows' own report)
--------------------------------------------------------------------------------
local SendNow = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
function R.Send(lines, channel, target)
    if not channel then
        for _, l in ipairs(lines) do CUI:Print(l) end
        return
    end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
        if ok and locked then CUI:Print("The game blocks chat from addons right now (boss fight or PvP match). Try again after it.") return end
    end
    for i, l in ipairs(lines) do
        l = l:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):sub(1, 250)
        -- Say needs your click, so it goes out at once; the rest is spaced out so the server doesn't drop lines
        if channel == "SAY" or i == 1 then pcall(SendNow, l, channel, nil, target)
        else C_Timer.After((i - 1) * 0.25, function() pcall(SendNow, l, channel, nil, target) end) end
    end
end
function R.Channels() -- where a report can go right now
    local out = {}
    if IsInRaid and IsInRaid() then out[#out + 1] = { "RAID", "Raid" } end
    if IsInGroup and IsInGroup() then
        local inst = LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE)
        out[#out + 1] = inst and { "INSTANCE_CHAT", "Instance" } or { "PARTY", "Party" }
    end
    if IsInGuild and IsInGuild() then
        out[#out + 1] = { "GUILD", "Guild" }
        out[#out + 1] = { "OFFICER", "Officers" }
    end
    if UnitIsPlayer and UnitExists("target") and IsTrue(UnitIsPlayer("target")) and not UnitIsUnit("target", "player") then
        local ok, name = pcall(GetUnitName, "target", true)
        if ok and PlainText(name) then out[#out + 1] = { "WHISPER", "Whisper " .. name, name } end
    end
    out[#out + 1] = { "SAY", "Say" }
    out[#out + 1] = { "ME", "Just me" }
    return out
end

--------------------------------------------------------------------------------
-- The table: one widget for every tab. Rows are real filled bars (class colored) with columns on the right;
-- click a heading to sort, a row with more under it to open it.
--   cols = { { k, label, w, f = function(row) return text, color end, s = sort value or function(row) } ... }
--   rows = { { name, icon, coords, bar = 0..1, color, sub = { rows }, key, click, tip = spell id, mark } ... }
--------------------------------------------------------------------------------
local ROW = 21
local CLASS_SHEET = M.CLASS_SHEET
local function ClassIcon(row, class)
    local c = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
    if c then row.icon, row.coords = CLASS_SHEET, { c[1] + 0.01, c[2] - 0.01, c[3] + 0.01, c[4] - 0.01 } end
    return row
end
local function ClassColor(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return { c.r, c.g, c.b } end
    return { 0.55, 0.45, 0.35 }
end

local Grid = {}
Grid.__index = Grid
local function NewGrid(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:EnableMouseWheel(true)
    local g = setmetatable({ frame = f, rows = {}, heads = {}, offset = 0, open = {}, sorts = {} }, Grid)
    f:SetScript("OnMouseWheel", function(_, delta)
        local was = g.offset
        g.offset = max(0, min(g.offset - delta * 3, #(g.flat or {}) - g.fit))
        if g.offset ~= was then g:Draw() end
    end)
    g.nameHead = W.Text(f, 10, GREY)
    g.nameHead:SetPoint("TOPLEFT", 8, -5)
    g.line = W.Texture(f, "ARTWORK", T.line)
    g.line:SetPoint("TOPLEFT", 0, -20); g.line:SetPoint("TOPRIGHT", 0, -20); g.line:SetHeight(1)
    g.empty = W.Text(f, 12, SOFT, "CENTER")
    g.empty:SetPoint("TOPLEFT", 20, -60); g.empty:SetPoint("TOPRIGHT", -20, -60)
    g.empty:SetWordWrap(true)
    g.track = W.Texture(f, "ARTWORK", T.line)
    g.track:SetPoint("TOPRIGHT", -1, -23); g.track:SetPoint("BOTTOMRIGHT", -1, 0); g.track:SetWidth(3)
    g.thumb = W.Texture(f, "OVERLAY", T.brand)
    g.thumb:SetWidth(3)
    return g
end
function Grid:Row(i)
    local r = self.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, self.frame)
    r:SetHeight(ROW - 1)
    r:SetPoint("TOPLEFT", 0, -23 - (i - 1) * ROW)
    r:SetPoint("TOPRIGHT", -7, -23 - (i - 1) * ROW)
    r.back = r:CreateTexture(nil, "BACKGROUND")
    r.back:SetAllPoints()
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(ROW - 3, ROW - 3)
    r.bar = CreateFrame("StatusBar", nil, r)
    r.bar:SetStatusBarTexture(M.BarTexture())
    r.bar:SetMinMaxValues(0, 1)
    r.bar:SetPoint("TOPRIGHT", 0, 0)
    r.bar:SetPoint("BOTTOMRIGHT", 0, 0)
    r.top = CreateFrame("Frame", nil, r) -- texts sit above the bar
    r.top:SetAllPoints()
    r.top:SetFrameLevel(r.bar:GetFrameLevel() + 2)
    r.mark = W.Texture(r.top, "OVERLAY", T.accent)
    r.mark:SetPoint("TOPLEFT", 0, 0); r.mark:SetPoint("BOTTOMLEFT", 0, 0); r.mark:SetWidth(2)
    r.arrow = W.Glyph(r.top, "right", 6, T.accent, 1.5)
    r.name = W.Text(r.top, 12, WHITE)
    r.name:SetShadowOffset(1, -1)
    r.name:SetWordWrap(false)
    r.cells = {}
    r.hl = r.top:CreateTexture(nil, "ARTWORK")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 1, 1, 0.07)
    r.hl:Hide()
    local g = self
    r:SetScript("OnEnter", function(s)
        s.hl:Show()
        local d = s.data
        if d and d.tip then
            GameTooltip:SetOwner(s, "ANCHOR_NONE")
            GameTooltip:ClearAllPoints()
            GameTooltip:SetPoint("BOTTOMLEFT", R.frame, "BOTTOMRIGHT", 4, 0)
            if pcall(GameTooltip.SetSpellByID, GameTooltip, d.tip) then GameTooltip:Show() else GameTooltip:Hide() end
        end
    end)
    r:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
    r:SetScript("OnClick", function(s)
        local d = s.data
        if not d then return end
        if d.click then d.click() return end
        if d.sub and #d.sub > 0 and d.key then
            g.open[d.key] = not g.open[d.key] or nil
            g:Flatten()
            g:Draw()
        end
    end)
    self.rows[i] = r
    return r
end
local function SortValue(col, row)
    local s = col.s
    if type(s) == "function" then return s(row) end
    return row[s or col.k]
end
function Grid:Set(id, nameLabel, cols, rows, opts)
    opts = opts or {}
    if id ~= self.id then self.offset = 0 end
    self.id, self.cols, self.data, self.opts = id, cols, rows, opts
    self.nameLabel = nameLabel
    for i, r in ipairs(rows) do r.at = i end -- the order the tab gave: the tie-break (and the order when nothing is picked)
    self:Sort()
    self:Flatten()
    self:Draw()
end
function Grid:Sort()
    local st = self.sorts[self.id:match("^[^:]+")]
    local col
    for _, c in ipairs(self.cols) do if st and c.k == st.k then col = c end end
    self.sortCol = col
    local list = self.data
    table.sort(list, function(a, b)
        if (a.pin or 0) ~= (b.pin or 0) then return (a.pin or 0) > (b.pin or 0) end
        if col then
            local x, y = SortValue(col, a), SortValue(col, b)
            if x == nil then x = -math.huge end
            if y == nil then y = -math.huge end
            if type(x) == type(y) and x ~= y then
                if st.up then return x < y else return x > y end
            end
        end
        return a.at < b.at
    end)
end
function Grid:Flatten()
    local flat = {}
    for _, r in ipairs(self.data) do
        flat[#flat + 1] = r
        if r.sub and r.key and self.open[r.key] then
            for _, s in ipairs(r.sub) do s.child = true; flat[#flat + 1] = s end
        end
    end
    self.flat = flat
end
function Grid:Draw()
    local cols, flat = self.cols, self.flat
    local st = self.sorts[self.id:match("^[^:]+")]
    self.fit = max(1, floor((self.frame:GetHeight() - 23) / ROW))
    self.offset = max(0, min(self.offset, #flat - self.fit))
    self.nameHead:SetText((self.nameLabel or ""):upper())
    self.empty:SetText(#flat == 0 and (self.opts.empty or "Nothing here for this fight.") or "")
    self.empty:SetShown(#flat == 0)
    -- headings
    local x = -11
    for j = #cols, 1, -1 do
        local c = cols[j]
        local h = self.heads[j]
        if not h then
            h = CreateFrame("Button", nil, self.frame)
            h:SetHeight(18)
            h.text = W.Text(h, 10, GREY, "RIGHT")
            h.text:SetAllPoints()
            h.text:SetWordWrap(false)
            h:SetScript("OnEnter", function(s)
                s.text:SetTextColor(1, 1, 1)
                if s.col and s.col.tipText then
                    GameTooltip:SetOwner(s, "ANCHOR_TOP"); GameTooltip:SetText(s.col.tipText, 1, 1, 1); GameTooltip:Show()
                end
            end)
            h:SetScript("OnLeave", function() GameTooltip:Hide(); self:Draw() end)
            h:SetScript("OnClick", function(s)
                if s.col.nosort then return end
                local key = self.id:match("^[^:]+")
                local cur = self.sorts[key]
                if cur and cur.k == s.col.k then
                    if cur.up then self.sorts[key] = nil else cur.up = true end -- big to small, small to big, off
                else self.sorts[key] = { k = s.col.k } end
                self:Sort(); self:Flatten(); self:Draw()
            end)
            self.heads[j] = h
        end
        h.col = c
        h:ClearAllPoints()
        h:SetPoint("TOPRIGHT", x, -1)
        h:SetWidth(c.w - 6)
        local on = st and st.k == c.k
        h.text:SetText(c.label:upper())
        local hc = on and T.accent or c.color or GREY
        h.text:SetTextColor(hc[1], hc[2], hc[3])
        h:Show()
        x = x - c.w
    end
    for j = #cols + 1, #self.heads do self.heads[j]:Hide() end
    local used = -x - 7 -- what the columns take from the right edge of a row
    for i = 1, self.fit do
        local d = flat[i + self.offset]
        local r = self:Row(i)
        r.data = d
        if d then
            local indent = d.child and 22 or 0
            local z = (i + self.offset) % 2 == 0 and 0.05 or 0.025
            r.back:SetColorTexture(1, 1, 1, d.child and 0.015 or z)
            local left = indent
            if d.icon then
                r.icon:ClearAllPoints()
                r.icon:SetPoint("LEFT", indent + 2, 0)
                r.icon:SetTexture(d.icon)
                local c = d.coords
                if c then r.icon:SetTexCoord(c[1], c[2], c[3], c[4]) else r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
                r.icon:Show()
                left = indent + ROW + 1
            else
                r.icon:Hide()
            end
            r.bar:SetPoint("TOPLEFT", left, 0)
            r.bar:SetStatusBarTexture(M.BarTexture())
            local c = d.color or T.brand
            r.bar:SetStatusBarColor(c[1], c[2], c[3], d.child and 0.32 or d.fade or 0.5)
            r.bar:SetValue(d.bar or 0)
            -- two players in one row (Compare): the first one's bar is the upper half, the second one's the lower half
            r.bar:SetPoint("BOTTOMRIGHT", 0, d.bar2 and floor(ROW / 2) or 0)
            if d.bar2 and not r.bar2 then
                r.bar2 = CreateFrame("StatusBar", nil, r)
                r.bar2:SetFrameLevel(r.bar:GetFrameLevel())
                r.bar2:SetStatusBarTexture(M.BarTexture())
                r.bar2:SetMinMaxValues(0, 1)
                r.bar2:SetPoint("TOPLEFT", r.bar, "BOTTOMLEFT", 0, -1)
                r.bar2:SetPoint("BOTTOMRIGHT", 0, 0)
            end
            if r.bar2 then r.bar2:SetShown(d.bar2 and true or false) end
            if d.bar2 then
                r.bar2:SetStatusBarTexture(M.BarTexture())
                r.bar2:SetStatusBarColor(d.color2[1], d.color2[2], d.color2[3], d.fade or 0.5)
                r.bar2:SetValue(d.bar2)
            end
            r.mark:SetShown(d.mark and true or false)
            local openable = d.sub and #d.sub > 0 and d.key
            r.arrow:SetShown(openable and true or false)
            if openable then
                r.arrow:SetKind(self.open[d.key] and "down" or "right")
                r.arrow:ClearAllPoints()
                r.arrow:SetPoint("LEFT", left + 6, 0)
            end
            r.name:ClearAllPoints()
            r.name:SetPoint("LEFT", left + (openable and 18 or 6), 0)
            r.name:SetPoint("RIGHT", -used, 0)
            r.name:SetText(d.name or "")
            local cx = -4
            for j = #cols, 1, -1 do
                local fs = r.cells[j]
                if not fs then
                    fs = W.Text(r.top, 12, WHITE, "RIGHT")
                    fs:SetShadowOffset(1, -1)
                    fs:SetWordWrap(false)
                    r.cells[j] = fs
                end
                fs:ClearAllPoints()
                fs:SetPoint("RIGHT", cx, 0)
                fs:SetWidth(cols[j].w - 6)
                local text, tc = cols[j].f(d)
                tc = tc or (d.child and SOFT or WHITE)
                fs:SetText(text or "")
                fs:SetTextColor(tc[1], tc[2], tc[3])
                fs:Show()
                cx = cx - cols[j].w
            end
            for j = #cols + 1, #r.cells do r.cells[j]:Hide() end
            r:Show()
        else
            r:Hide()
        end
    end
    for i = self.fit + 1, #self.rows do self.rows[i].data = nil; self.rows[i]:Hide() end
    -- scroll marker
    local over = #flat > self.fit
    self.track:SetShown(over)
    self.thumb:SetShown(over)
    if over then
        local h = self.frame:GetHeight() - 23
        local th = max(18, h * self.fit / #flat)
        self.thumb:SetHeight(th)
        self.thumb:ClearAllPoints()
        self.thumb:SetPoint("TOPRIGHT", -1, -23 - (h - th) * self.offset / (#flat - self.fit))
    end
end

--------------------------------------------------------------------------------
-- The graph (see the note at the top): pts = { { t, v } ... } running totals, whole = the plain final total
--------------------------------------------------------------------------------
local MAXCOL = 110
local WhoHad -- player of the fight on screen behind an id (set further down)
local function NewGraph(parent)
    local f = CreateFrame("Frame", nil, parent)
    W.Texture(f, "BACKGROUND", T.field):SetAllPoints()
    W.Border(f, 1, T.line, "BORDER")
    f.title = W.Text(f, 12, WHITE)
    f.title:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 2, 5)
    f.note = W.Text(f, 11, SOFT, "RIGHT")
    f.note:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -2, 5)
    f.canvas = CreateFrame("Frame", nil, f)
    f.canvas:SetPoint("TOPLEFT", 1, -1)
    f.canvas:SetPoint("BOTTOMRIGHT", -1, 1)
    f.canvas:SetClipsChildren(true) -- only what rises above the baseline is seen
    f.over = CreateFrame("Frame", nil, f)
    f.over:SetAllPoints()
    f.over:SetFrameLevel(f.canvas:GetFrameLevel() + 20)
    f.avg = W.Texture(f.over, "ARTWORK", { 1, 1, 1, 0.35 })
    f.avg:SetHeight(1)
    f.avgText = W.Text(f.over, 10, WHITE)
    local chip = W.Texture(f.over, "BACKGROUND", { 0, 0, 0, 0.65 })
    chip:SetPoint("TOPLEFT", f.avgText, "TOPLEFT", -3, 1)
    chip:SetPoint("BOTTOMRIGHT", f.avgText, "BOTTOMRIGHT", 3, -1)
    f.chip = chip
    f.topText = W.Text(f.over, 10, GREY)
    f.topText:SetPoint("TOPLEFT", 4, -3)
    f.empty = W.Text(f.over, 12, SOFT, "CENTER")
    f.empty:SetPoint("LEFT", 20, 0); f.empty:SetPoint("RIGHT", -20, 0)
    f.empty:SetWordWrap(true)
    f.cols, f.marks, f.icons, f.ticks = {}, {}, {}, {}
    f.segs, f.lines = {}, {} -- the aggro strip, and one list of bars per threat line
    f.caps = CreateFrame("Frame", nil, f.canvas)
    f.caps:SetAllPoints()
    f.caps:SetFrameLevel(f.canvas:GetFrameLevel() + 10)
    return f
end
local function GraphCol(f, i)
    local c = f.cols[i]
    if c then return c end
    c = {}
    for _, k in ipairs({ "down", "up" }) do
        local b = CreateFrame("StatusBar", nil, f.canvas)
        b:SetOrientation("VERTICAL")
        b:SetStatusBarTexture(FLAT)
        c[k] = b
    end
    c.down:SetReverseFill(true)
    c.down:SetAlpha(0)
    f.cols[i] = c
    return c
end
local function Ticks(f, dur, wd)
    -- minutes along the bottom
    local every = dur > 600 and 120 or dur > 150 and 60 or 30
    local k = 0
    for t = every, dur - every * 0.25, every do
        k = k + 1
        local m = f.ticks[k]
        if not m then
            m = CreateFrame("Frame", nil, f.over)
            m:SetSize(1, 5)
            W.Texture(m, "ARTWORK", { 1, 1, 1, 0.4 }):SetAllPoints()
            m.text = W.Text(m, 10, WHITE)
            m.text:SetPoint("BOTTOMLEFT", 3, 0)
            f.ticks[k] = m
        end
        m:ClearAllPoints()
        m:SetPoint("BOTTOMLEFT", 1 + t / dur * wd, 1)
        m.text:SetText(string.format("%d:%02d", floor(t / 60), t % 60))
        m:Show()
    end
end
local function DeathMarks(f, list, dur, wd)
    -- deaths: thin red lines (point at one for who)
    for i, d in ipairs(list or {}) do
        if d.t and d.t <= dur then
            local m = f.marks[i]
            if not m then
                m = CreateFrame("Frame", nil, f.over)
                m:SetWidth(7)
                m.line = W.Texture(m, "ARTWORK", { 1, 0.3, 0.25, 0.9 })
                m.line:SetPoint("TOP"); m.line:SetPoint("BOTTOM"); m.line:SetWidth(1)
                m:EnableMouse(true)
                m:SetScript("OnEnter", function(s)
                    GameTooltip:SetOwner(s, "ANCHOR_TOP")
                    GameTooltip:SetText(s.who, 1, 1, 1)
                    GameTooltip:Show()
                end)
                m:SetScript("OnLeave", function() GameTooltip:Hide() end)
                f.marks[i] = m
            end
            m.who = ClassText(d) .. " died at " .. (Length(d.t) or "0:00")
            m:ClearAllPoints()
            m:SetPoint("TOP", f, "TOPLEFT", 1 + d.t / dur * wd, -1)
            m:SetPoint("BOTTOM", f, "BOTTOMLEFT", 1 + d.t / dur * wd, 1)
            m:Show()
        end
    end
end
-- who had the mob: a thin strip along the top in their class color (point at it for who and when)
local function AggroStrip(f, tl, dur, wd)
    local hold, times, n = tl.thr.hold, tl.times, 0
    local a = 1
    while a <= #times do
        local g, b = hold[a], a
        while b < #times and hold[b + 1] == g do b = b + 1 end
        local t0, t1 = a > 1 and times[a - 1] or 0, min(times[b], dur)
        local p = g and WhoHad(tl, g)
        if g and t1 > t0 then
            n = n + 1
            local m = f.segs[n]
            if not m then
                m = CreateFrame("Frame", nil, f.over)
                m:SetHeight(9)
                m.tex = W.Texture(m, "ARTWORK", WHITE)
                m.tex:SetPoint("TOPLEFT"); m.tex:SetPoint("TOPRIGHT"); m.tex:SetHeight(5)
                m:EnableMouse(true)
                m:SetScript("OnEnter", function(s)
                    GameTooltip:SetOwner(s, "ANCHOR_TOP")
                    GameTooltip:SetText(s.who, 1, 1, 1)
                    GameTooltip:Show()
                end)
                m:SetScript("OnLeave", function() GameTooltip:Hide() end)
                f.segs[n] = m
            end
            local c = ClassColor(p and p.c)
            m.tex:SetColorTexture(c[1], c[2], c[3], 1)
            local function At(t) return string.format("%d:%02d", floor(t / 60), floor(t % 60)) end
            m.who = (p and ClassText(p) or "Someone") .. " had " .. (tl.thr.mob[a] or "the mob") .. ", " .. At(t0) .. " to " .. At(t1)
            m:ClearAllPoints()
            m:SetPoint("TOPLEFT", 1 + t0 / dur * wd, -1)
            m:SetWidth(max(1, (t1 - t0) / dur * wd))
            m:Show()
        end
        a = b + 1
    end
end
local function ClearGraph(f)
    f.note:SetText("")
    for _, list in ipairs({ f.marks, f.icons, f.ticks, f.segs }) do for _, m in ipairs(list) do m:Hide() end end
    for _, l in ipairs(f.lines) do for _, c in ipairs(l) do c.bar:Hide(); c.cap:Hide() end end
end
local function DrawGraph(f, opt)
    local pts, whole, dur = opt.pts, opt.whole, opt.dur
    f.title:SetText(opt.title or "")
    ClearGraph(f)
    local has = pts and #pts > 1 and whole and whole > 0 and dur and dur > 4
    f.avg:SetShown(has and true or false)
    f.avgText:SetShown(has and true or false)
    f.chip:SetShown(has and true or false)
    f.topText:SetShown(has and true or false)
    f.empty:SetText(has and "" or (opt.empty or "No timeline for this one."))
    local n = 0
    if has then
        local wd, ht = f:GetWidth() - 2, f:GetHeight() - 2
        local avg = whole / dur
        local room = opt.room or 2.6 -- how far above the average the top edge is
        local ceiling = avg * room
        f.note:SetText(opt.note or "")
        f.avg:ClearAllPoints()
        f.avg:SetPoint("BOTTOMLEFT", 1, 1 + ht / room)
        f.avg:SetPoint("BOTTOMRIGHT", -1, 1 + ht / room)
        f.avgText:ClearAllPoints()
        f.avgText:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 4, 2 + ht / room)
        f.avgText:SetText("average " .. Num(avg))
        f.topText:SetText(Num(ceiling) .. " per second")
        f.topText:SetPoint("TOPLEFT", 4, opt.strip and -8 or -3)
        local step = max(1, ceil((#pts - 1) / MAXCOL))
        local a = 1
        while a < #pts do
            local b = min(a + step, #pts)
            local t0, t1 = pts[a][1], min(pts[b][1], dur)
            local dt = t1 - t0
            if dt >= 0.8 and n < MAXCOL + 5 then
                n = n + 1
                local c = GraphCol(f, n)
                local full = ht * whole / (dt * ceiling) -- how tall the whole total would be at this slice's scale
                local x, w = t0 / dur * wd, max(1, dt / dur * wd - 1)
                c.down:SetSize(w, full)
                c.up:SetSize(w, full)
                c.down:ClearAllPoints()
                c.down:SetPoint("TOPLEFT", f.canvas, "BOTTOMLEFT", x, 0)
                c.down:SetMinMaxValues(0, whole)
                c.up:SetMinMaxValues(0, whole)
                c.up:ClearAllPoints()
                if a == 1 then -- the first slice starts from nothing
                    c.down:SetValue(0)
                    c.up:SetPoint("BOTTOMLEFT", f.canvas, "BOTTOMLEFT", x, 0)
                else
                    c.down:SetValue(pts[a][2])
                    c.up:SetPoint("BOTTOMLEFT", c.down:GetStatusBarTexture(), "BOTTOMLEFT", 0, 0)
                end
                c.up:SetValue(pts[b][2])
                c.up:SetStatusBarColor(opt.color[1], opt.color[2], opt.color[3], 0.85)
                c.down:Show()
                c.up:Show()
            end
            a = b
        end
        Ticks(f, dur, wd)
        DeathMarks(f, opt.deaths, dur, wd)
        if opt.strip then AggroStrip(f, opt.strip, dur, wd) end
        -- your big cooldowns along the top
        local lastX = -99
        local k = 0
        for _, e in ipairs(opt.log or {}) do
            local x = e.t / dur * wd
            if e.t <= dur and x - lastX >= 17 then
                lastX = x
                k = k + 1
                local m = f.icons[k]
                if not m then
                    m = CreateFrame("Frame", nil, f.over)
                    m:SetSize(16, 16)
                    m.tex = m:CreateTexture(nil, "ARTWORK")
                    m.tex:SetAllPoints()
                    m.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                    m:EnableMouse(true)
                    m:SetScript("OnEnter", function(s)
                        GameTooltip:SetOwner(s, "ANCHOR_TOP")
                        GameTooltip:SetText(SpellName(s.id) .. " at " .. (Length(s.t) or "0:00"), 1, 1, 1)
                        GameTooltip:Show()
                    end)
                    m:SetScript("OnLeave", function() GameTooltip:Hide() end)
                    f.icons[k] = m
                end
                m.id, m.t = e.id, max(1, e.t)
                m.tex:SetTexture(SpellIcon(e.id))
                m:ClearAllPoints()
                m:SetPoint("TOPLEFT", min(1 + x, wd - 16), -16)
                m:Show()
            end
        end
    end
    for i = n + 1, #f.cols do f.cols[i].down:Hide(); f.cols[i].up:Hide() end
end
-- Threat: each sample is a bar the game fills (its number may be locked). One player (opt.fill) shows the bars,
-- several show only the top edge of each bar, which makes a line per player.
local THREAT_TOP = 116 -- % at the top edge of the graph
local function DrawThreat(f, opt)
    local tl, dur = opt.tl, opt.dur
    f.title:SetText(opt.title or "")
    ClearGraph(f)
    for _, c in ipairs(f.cols) do c.down:Hide(); c.up:Hide() end
    f.topText:Hide()
    local has = #opt.list > 0 and tl and #tl.times > 1 and dur and dur > 4
    f.avg:SetShown(has and true or false)
    f.avgText:SetShown(has and true or false)
    f.chip:SetShown(has and true or false)
    f.empty:SetText(has and "" or (opt.empty or ""))
    if not has then return end
    f.note:SetText(opt.note or "")
    local wd, ht = f:GetWidth() - 2, f:GetHeight() - 2
    local full = ht * 100 / THREAT_TOP
    f.avg:ClearAllPoints()
    f.avg:SetPoint("BOTTOMLEFT", 1, 1 + full)
    f.avg:SetPoint("BOTTOMRIGHT", -1, 1 + full)
    f.avgText:ClearAllPoints()
    f.avgText:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 4, -3 + full)
    f.avgText:SetText("100% = has the mob")
    local step = max(1, ceil(#tl.times / MAXCOL))
    for i, e in ipairs(opt.list) do
        local line = f.lines[i] or {}
        f.lines[i] = line
        local k, from = 0, 0
        for n = min(step, #tl.times), #tl.times, step do
            local v, t1 = e.data[n], min(tl.times[n], dur)
            if v ~= nil and t1 > from then
                k = k + 1
                local c = line[k]
                if not c then
                    c = { bar = CreateFrame("StatusBar", nil, f.canvas) }
                    c.bar:SetOrientation("VERTICAL")
                    c.bar:SetStatusBarTexture(FLAT)
                    c.bar:SetMinMaxValues(0, 100)
                    c.cap = f.caps:CreateTexture(nil, "ARTWORK", nil, min(7, i - 1))
                    c.cap:SetPoint("TOPLEFT", c.bar:GetStatusBarTexture(), "TOPLEFT", 0, 1)
                    line[k] = c
                end
                local w = max(1, (t1 - from) / dur * wd)
                c.bar:ClearAllPoints()
                c.bar:SetPoint("BOTTOMLEFT", f.canvas, "BOTTOMLEFT", from / dur * wd, 0)
                c.bar:SetSize(opt.fill and max(1, w - 1) or w, full)
                c.bar:SetValue(v)
                c.bar:SetAlpha(opt.fill and 1 or 0)
                c.bar:SetStatusBarColor(e.color[1], e.color[2], e.color[3], tl.thr.hold[n] == e.key and 0.85 or 0.4)
                c.bar:Show()
                c.cap:SetSize(w, e.thick and 4 or 3)
                c.cap:SetColorTexture(e.color[1], e.color[2], e.color[3], 1)
                c.cap:SetShown(not opt.fill)
            end
            from = t1
        end
    end
    Ticks(f, dur, wd)
    DeathMarks(f, opt.deaths, dur, wd)
    AggroStrip(f, tl, dur, wd)
end
-- the running totals of one player (or the group) as points
local function Points(tl, list, key)
    if not tl then return nil end
    local data
    if key then data = tl.src[list] and tl.src[list][key] else data = tl.tot[list] end
    if not data then return nil end
    local pts = { { 0, 0 } }
    for i, t in ipairs(tl.times) do if data[i] ~= nil then pts[#pts + 1] = { t, data[i] } end end
    return #pts > 2 and pts or nil
end

--------------------------------------------------------------------------------
-- What the window shows
--------------------------------------------------------------------------------
local MODES = { "dmg", "heal", "taken", "abs", "ints", "disp" }
local view = { tab = "overview", mode = "dmg", sel = { kind = "current" } } -- tv = the timeline's own view: "threat" / "tank"
R.view = view
local F -- the fight on screen
local ui
local Open, Paint, Load

WhoHad = function(tl, g)
    for _, p in ipairs(F and F.players or {}) do if ThreatKey(tl, p) == g then return p end end
end
-- the fight's tank: who had the mob the longest, else who took the most
local function TankOf()
    local best, bh
    for _, p in ipairs(F and F.players or {}) do
        local h = p.hold or HoldOf(F.tl, p) or 0
        if not best or h > bh or (h == bh and p.taken > best.taken) then best, bh = p, h end
    end
    return best
end
local function Picked()
    if not F then return nil end
    for _, p in ipairs(F.players) do if p.n == view.player then return p end end
    local best = F.me
    if not best then for _, p in ipairs(F.players) do if not best or p[view.mode] > best[view.mode] then best = p end end end
    return best
end
local function Ordered(mode) -- players by the chosen list, biggest first
    local list = {}
    for i, p in ipairs(F.players) do list[i] = p end
    table.sort(list, function(a, b) if a[mode] ~= b[mode] then return a[mode] > b[mode] end return a.n < b.n end)
    return list
end
local function FightName()
    if not F then return "" end
    return (F.name or (view.sel.kind == "overall" and "Overall" or "Current fight")) .. (Length(F.dur) and (", " .. Length(F.dur)) or "")
end
-- the same spell under one row, with who it hit as the rows below
local function GroupSpells(p, mode)
    local out, by = {}, {}
    for _, s in ipairs(p.sp[mode] or {}) do
        local k = s.id .. "|" .. (s.pet or "")
        local g = by[k]
        if not g then g = { id = s.id, pet = s.pet, a = 0, ok = 0, units = {} }; by[k] = g; out[#out + 1] = g end
        g.a, g.ok = g.a + s.a, g.ok + (s.ok or 0)
        g.av = g.av or s.av
        if s.u and s.u ~= p.n then g.units[#g.units + 1] = { n = s.u, a = s.a } end
    end
    if mode == "dmg" then -- targets come from the enemies' side
        for _, e in ipairs(F.enemies) do
            for _, b in ipairs(e.by) do
                if (b.p == p or (not b.p and b.n == p.n)) and not b.pet then
                    local g = b.id > 0 and by[b.id .. "|"] -- (no spell id: the game only gave one number for the player)
                    if g then
                        local at
                        for _, u in ipairs(g.units) do if u.n == e.n then at = u end end
                        if at then at.a = at.a + b.a else g.units[#g.units + 1] = { n = e.n, a = b.a } end
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b) if a.a ~= b.a then return a.a > b.a end return a.id < b.id end)
    for _, g in ipairs(out) do table.sort(g.units, function(a, b) if a.a ~= b.a then return a.a > b.a end return a.n < b.n end) end
    return out
end
-- your casts of a spell: by id, else every rank with the same name
local function CastsOf(id)
    local casts = F.casts
    if not casts or not id or id == 0 then return nil end
    if casts[id] then return casts[id] end
    local name, n = SpellName(id), 0
    for cid, c in pairs(casts) do if SpellName(cid) == name then n = n + c end end
    return n > 0 and n or nil
end

local TABS = {}
local function Tab(key, label, group, build) TABS[#TABS + 1] = { key = key, label = label, group = group, build = build } end

Tab("overview", "Overview", true, function(g)
    local function Amount(k, label, w, color, tip)
        return { k = k, label = label, w = w, tipText = tip, s = function(r) return r.p[k] end,
            f = function(r) local v = r.p[k] return v > 0 and Num(v) or "-", v > 0 and color or GREY end }
    end
    local cols = { Amount("dps", "DPS", 56, WHITE), Amount("dmg", "Damage", 64, SOFT), Amount("hps", "HPS", 54, GREEN), Amount("heal", "Healing", 62, GREEN),
        Amount("abs", "Absorb", 58, GREEN, "Damage absorbed by shields"), Amount("taken", "Taken", 60, WHITE, "Damage taken"),
        Amount("avoid", "Avoid", 56, ORANGE, "Avoidable damage taken"), Amount("ints", "Ints", 38, WHITE, "Interrupts"),
        Amount("disp", "Disp", 38, WHITE, "Dispels"), Amount("deaths", "Deaths", 52, RED) }
    local key = view.mode
    local rows, list = {}, Ordered(key)
    local top = list[1] and list[1][key] or 0
    for i, p in ipairs(list) do
        rows[i] = ClassIcon({ p = p, name = i .. ". " .. p.n, bar = top > 0 and p[key] / top or 0, color = ClassColor(p.c), mark = p.me,
            click = function() view.player = p.n; view.tab = "spells"; Paint() end }, p.c)
    end
    g:Set("overview", "Player", cols, rows)
    return "Click a player for their spells. Click a heading to sort."
end)

Tab("spells", "Spells", false, function(g)
    local p, mode = Picked(), view.mode
    local L = LIST[mode]
    if not p then g:Set("spells", "Spell", {}, {}) return end
    local list = GroupSpells(p, mode)
    local whole = p[mode]
    local mine = p.me and F.casts and not L.count and mode ~= "taken"
    local cols = { { k = "a", label = L.count and "Count" or "Amount", w = 70, f = function(r) return Num(r.a) end } }
    if not L.count then
        cols[#cols + 1] = { k = "per", label = L.per, w = 62, s = "a", f = function(r) return F.dur and Num(r.a / F.dur) or "", SOFT end }
    end
    cols[#cols + 1] = { k = "pct", label = "Share", w = 56, s = "a", f = function(r) return Pct(r.a, r.whole or whole), T.accent end }
    if mine then
        cols[#cols + 1] = { k = "n", label = "Casts", w = 50, tipText = "How often you cast it", f = function(r) return r.n and tostring(r.n) or (not r.child and "-" or ""), r.n and WHITE or GREY end }
        cols[#cols + 1] = { k = "avg", label = "Per cast", w = 66, tipText = "Amount divided by your casts",
            s = function(r) return r.n and r.a / r.n end, f = function(r) return r.n and Num(r.a / r.n) or (not r.child and "-" or ""), r.n and WHITE or GREY end }
    end
    if mode == "dmg" then
        cols[#cols + 1] = { k = "ok", label = "Overkill", w = 64, f = function(r) return (r.ok or 0) > 0 and Num(r.ok) or "", SOFT end }
    end
    local rows, top = {}, list[1] and list[1].a or 0
    local color = ClassColor(p.c)
    for i, s in ipairs(list) do
        local row = { a = s.a, ok = s.ok, n = mine and not s.pet and CastsOf(s.id) or nil, icon = SpellIcon(s.id), tip = s.id > 0 and s.id or nil,
            name = SpellName(s.id) .. SpellRank(s.id) .. (s.pet and ("  |cFFB9AE99" .. s.pet .. "|r") or "") .. (s.av and "  |cFFF0A848AVOIDABLE|r" or ""),
            bar = top > 0 and s.a / top or 0, color = color, key = "sp" .. s.id .. (s.pet or ""), sub = {} }
        for j, u in ipairs(s.units) do
            row.sub[j] = { name = u.n, a = u.a, whole = s.a, bar = s.a > 0 and min(1, u.a / s.a) or 0, color = { 0.6, 0.25, 0.22 } }
        end
        rows[i] = row
    end
    g:Set("spells:" .. mode .. p.n, "Spell", cols, rows, { empty = "No " .. L.label:lower() .. " from " .. p.n .. " in this fight." })
    local under = false
    for _, r in ipairs(rows) do if #r.sub > 0 then under = true end end
    local note = mode == "dmg" and (under and "Click a spell for the enemies it hit." or "") or mode == "taken" and "Click a spell for who cast it." or ""
    if mine and mode == "dmg" then note = (note ~= "" and note .. " " or "") .. "Casts are counted for you only; the game doesn't give crits or other players' casts." end
    return note
end)

Tab("targets", "Targets", false, function(g)
    local p, mode = Picked(), view.mode
    local L = LIST[mode]
    if not p then g:Set("targets", "Target", {}, {}) return end
    local list, by = {}, {}
    local function Add(unit, id, a)
        local t = by[unit]
        if not t then t = { n = unit, a = 0, sp = {}, ids = {} }; by[unit] = t; list[#list + 1] = t end
        t.a = t.a + a
        local s = t.ids[id]
        if not s then s = { id = id, a = 0 }; t.ids[id] = s; t.sp[#t.sp + 1] = s end
        s.a = s.a + a
    end
    local all = {} -- [enemy] = everything the group did to it
    if mode == "dmg" then
        for _, e in ipairs(F.enemies) do
            all[e.n] = (all[e.n] or 0) + e.a
            for _, b in ipairs(e.by) do if b.p == p or (not b.p and b.n == p.n) then Add(e.n, b.id, b.a) end end
        end
        -- The game gives one number per player and enemy, without the spells. They are only known when there was one enemy.
        for _, t in ipairs(list) do
            local known = {}
            for _, s in ipairs(t.sp) do if s.id > 0 then known[#known + 1] = s end end
            if #known == 0 and #list == 1 then known = GroupSpells(p, mode) end
            t.sp = known
        end
    else
        for _, s in ipairs(p.sp[mode] or {}) do if s.u then Add(s.u, s.id, s.a) end end
    end
    local function Big(a, b) if a.a ~= b.a then return a.a > b.a end return (a.n or a.id) < (b.n or b.id) end
    table.sort(list, Big)
    local whole = 0
    for _, t in ipairs(list) do whole = whole + t.a; table.sort(t.sp, Big) end
    local cols = { { k = "a", label = L.count and "Count" or "Amount", w = 74, f = function(r) return Num(r.a) end } }
    if not L.count then cols[2] = { k = "per", label = "Per sec", w = 66, s = "a", f = function(r) return F.dur and Num(r.a / F.dur) or "", SOFT end } end
    cols[#cols + 1] = { k = "pct", label = "Share", w = 60, s = "a", tipText = mode == "dmg" and ("How much of " .. p.n .. "'s damage went into this enemy") or nil,
        f = function(r) return Pct(r.a, r.whole or whole), T.accent end }
    if mode == "dmg" then
        cols[#cols + 1] = { k = "of", label = "Of group", w = 74, tipText = "How much of everything the group did to this enemy came from " .. p.n,
            s = function(r) return r.of and r.of > 0 and r.a / r.of or 0 end, f = function(r) return r.of and Pct(r.a, r.of) or "", WHITE end }
    end
    local rows, top, under = {}, list[1] and list[1].a or 0, false
    for i, t in ipairs(list) do
        if #t.sp > 0 then under = true end
        local row = { name = t.n, a = t.a, of = all[t.n], bar = top > 0 and t.a / top or 0, color = { 0.62, 0.24, 0.21 }, key = "tg" .. t.n, sub = {} }
        for j, s in ipairs(t.sp) do
            row.sub[j] = { name = SpellName(s.id) .. (s.pet and ("  |cFFB9AE99" .. s.pet .. "|r") or ""), icon = SpellIcon(s.id), tip = s.id > 0 and s.id or nil, a = s.a, whole = t.a,
                bar = t.a > 0 and min(1, s.a / t.a) or 0, color = ClassColor(p.c) }
        end
        rows[i] = row
    end
    g:Set("targets:" .. mode .. p.n, mode == "taken" and "Hit by" or "Target", cols, rows,
        { empty = (mode == "heal" or mode == "abs") and "The game doesn't hand out who was healed, only the totals per spell."
            or "No targets for " .. p.n .. " in this fight." })
    if mode == "dmg" and #list > 0 then
        return "Who " .. p.n .. " hit. " .. (under and "Click a line for the spells." or "With several enemies the game doesn't say which spell hit which.")
    end
    return under and "Click a line for the spells." or ""
end)

-- Compare: the second player, or one of your earlier tries on this boss. view.cmp = "p:Name" / "t:<time of the try>"
local tries = {}
local function Tries() -- earlier saved tries on the boss on screen
    local out = {}
    if not (F and F.name) then return out end
    for _, S in ipairs(CysUICharDB.meterFights) do
        if S.name == F.name and S.t ~= F.t and #out < 8 then out[#out + 1] = S end
    end
    return out
end
local function CompareOptions()
    local p = Picked()
    if not p then return { { "", "nobody" } } end
    local same, rest = {}, {}
    for _, o in ipairs(Ordered(view.mode)) do
        if o ~= p then
            local t = o.c == p.c and same or rest
            t[#t + 1] = { "p:" .. o.n, ClassText(o) .. (o.c == p.c and "  |cFFB9AE99same class|r" or "") }
        end
    end
    local out = {}
    for i, S in ipairs(Tries()) do
        if i <= 5 then out[#out + 1] = { "t:" .. S.t, p.n .. ", " .. (S.kill and "kill" or "try") .. " " .. date("%b %d %H:%M", S.t) .. " (" .. (Length(S.dur) or "?") .. ")" } end
    end
    for _, o in ipairs(same) do out[#out + 1] = o end
    for _, o in ipairs(rest) do if #out < 24 then out[#out + 1] = o end end
    if #out == 0 then out[1] = { "", "nobody to compare with" } end
    return out
end
local function Other() -- returns the other side: player table, its fight, a label
    local p = Picked()
    local opts = CompareOptions()
    local pick = view.cmp
    local found = false
    for _, o in ipairs(opts) do if o[1] == pick then found = true end end
    if not found then
        pick = opts[1][1]
        for _, o in ipairs(opts) do if o[1]:sub(1, 2) == "p:" then pick = o[1] break end end
        view.cmp = pick
    end
    local kind, what = pick:match("^(%a):(.+)$")
    if kind == "p" then
        for _, o in ipairs(F.players) do if o.n == what and o ~= p then return o, F, o.n end end
    elseif kind == "t" then
        for _, S in ipairs(CysUICharDB.meterFights) do
            if S.t == tonumber(what) then
                if not tries[S.t] then wipe(tries); tries[S.t] = Unpack(S) end
                local OF = tries[S.t]
                for _, o in ipairs(OF.players) do if o.n == p.n then return o, OF, o.n .. " " .. date("%b %d", S.t) end end
            end
        end
    end
end
Tab("compare", "Compare", false, function(g)
    local p, mode = Picked(), view.mode
    local L = LIST[mode]
    local o, OF, label = nil, nil, nil
    if p then o, OF, label = Other() end
    if not (p and o) then g:Set("compare", "Spell", {}, {}, { empty = "Nobody to compare with in this fight." }) return end
    local dA, dB = L.count and 1 or max(1, F.dur or 1), L.count and 1 or max(1, OF.dur or 1)
    local rows, by = {}, {}
    local function Side(pl, side)
        for _, s in ipairs(GroupSpells(pl, mode)) do -- ranks of one spell count as the same spell
            local name = SpellName(s.id) .. (s.pet and " (pet)" or "")
            local r = by[name]
            if not r then r = { name = name, icon = SpellIcon(s.id), tip = s.id > 0 and s.id or nil, A = 0, B = 0 }; by[name] = r; rows[#rows + 1] = r end
            r[side] = r[side] + s.a
        end
    end
    Side(p, "A")
    local keep = F
    F = OF -- GroupSpells reads targets from the fight on screen; only the totals matter here
    Side(o, "B")
    F = keep
    table.sort(rows, function(a, b) local x, y = max(a.A / dA, a.B / dB), max(b.A / dA, b.B / dB) if x ~= y then return x > y end return a.name < b.name end)
    local top = rows[1] and max(rows[1].A / dA, rows[1].B / dB) or 1
    if top <= 0 then top = 1 end
    local ca, cb = ClassColor(p.c), ClassColor(o.c)
    if p.c == o.c then for i = 1, 3 do cb[i] = cb[i] + (1 - cb[i]) * 0.5 end end -- the same class (or your earlier try): a lighter shade
    for _, r in ipairs(rows) do -- a spell only one of them has: that player's bar takes the whole row
        if r.A > 0 and r.B > 0 then r.bar, r.color, r.bar2, r.color2 = r.A / dA / top, ca, r.B / dB / top, cb
        elseif r.B > 0 then r.bar, r.color = r.B / dB / top, cb
        else r.bar, r.color = r.A / dA / top, ca end
    end
    local all = max(p[mode] / dA, o[mode] / dB, 0.001)
    table.insert(rows, 1, { name = "Everything", A = p[mode], B = o[mode], pin = 1, bar = p[mode] / dA / all, color = ca, bar2 = o[mode] / dB / all, color2 = cb })
    local unit = L.count and "" or (L.per == "per sec" and "/s" or " " .. L.per)
    local SHARE = { 0.9, 0.88, 0.83 } -- readable on both colors
    local function Short12(n) return #n > 12 and n:sub(1, 11) .. "." or n end
    local cols = {
        { k = "A", label = Short12(p.n) .. unit, w = 112, color = ca, s = function(r) return r.A / dA end, f = function(r) return r.A > 0 and Num(r.A / dA) or "-", r.A > 0 and WHITE or GREY end },
        { k = "Ap", label = "Share", w = 54, s = "A", f = function(r) return r.A > 0 and Pct(r.A, p[mode], 0) or "", SHARE end },
        { k = "B", label = Short12(label) .. unit, w = 112, color = cb, s = function(r) return r.B / dB end, f = function(r) return r.B > 0 and Num(r.B / dB) or "-", r.B > 0 and WHITE or GREY end },
        { k = "Bp", label = "Share", w = 54, s = "B", f = function(r) return r.B > 0 and Pct(r.B, o[mode], 0) or "", SHARE end },
        { k = "d", label = "Difference", w = 84, s = function(r) return r.A / dA - r.B / dB end, f = function(r)
            local d = r.A / dA - r.B / dB
            if abs(d) < 0.5 then return "0", GREY end
            local good = d > 0
            if mode == "taken" then good = not good end
            return (d > 0 and "+" or "-") .. Num(abs(d)), good and GREEN or RED
        end },
    }
    g:Set("compare:" .. mode .. p.n .. view.cmp, "Spell", cols, rows)
    return "Split rows: " .. p.n .. " on top, " .. label .. " below. Per second."
end)

Tab("timeline", "Timeline", false, nil) -- drawn in Paint

Tab("hits", "Group hits", true, function(g)
    local list, by, whole = {}, {}, 0
    for _, p in ipairs(F.players) do
        for _, s in ipairs(p.sp.taken or {}) do
            local k = s.id .. "|" .. (s.u or "")
            local h = by[k]
            if not h then h = { id = s.id, u = s.u, a = 0, who = {}, n = 0 }; by[k] = h; list[#list + 1] = h end
            h.a, whole = h.a + s.a, whole + s.a
            h.av = h.av or s.av
            if h.who[p] then h.who[p] = h.who[p] + s.a else h.who[p] = s.a; h.n = h.n + 1 end
        end
    end
    table.sort(list, function(a, b) if a.a ~= b.a then return a.a > b.a end return a.id < b.id end)
    local cols = {
        { k = "a", label = "Amount", w = 74, f = function(r) return Num(r.a) end },
        { k = "pct", label = "Share", w = 60, s = "a", f = function(r) return Pct(r.a, r.whole or whole), T.accent end },
        { k = "n", label = "Players", w = 60, tipText = "How many players it hit", f = function(r) return r.n and tostring(r.n) or "", SOFT end },
    }
    local rows, top = {}, list[1] and list[1].a or 0
    for i, h in ipairs(list) do
        local row = { name = SpellName(h.id) .. (h.u and ("  |cFFB9AE99" .. h.u .. "|r") or "") .. (h.av and "  |cFFF0A848AVOIDABLE|r" or ""), icon = SpellIcon(h.id),
            tip = h.id > 0 and h.id or nil, a = h.a, n = h.n, bar = top > 0 and h.a / top or 0, color = h.av and { 0.75, 0.42, 0.12 } or { 0.6, 0.24, 0.21 }, key = "hit" .. h.id .. (h.u or ""), sub = {} }
        for p, a in pairs(h.who) do
            row.sub[#row.sub + 1] = ClassIcon({ name = p.n, a = a, whole = h.a, bar = h.a > 0 and a / h.a or 0, color = ClassColor(p.c), mark = p.me }, p.c)
        end
        table.sort(row.sub, function(a, b) if a.a ~= b.a then return a.a > b.a end return a.name < b.name end)
        rows[i] = row
    end
    g:Set("hits", "Ability", cols, rows, { empty = "Nobody took damage in this fight." })
    return "Damage the whole group took, by ability. Click one for who took it."
end)

Tab("enemies", "Enemies", true, function(g)
    local whole = 0
    for _, e in ipairs(F.enemies) do whole = whole + e.a end
    local cols = {
        { k = "a", label = "Damage", w = 74, f = function(r) return Num(r.a) end },
        { k = "per", label = "Per sec", w = 66, s = "a", f = function(r) return F.dur and Num(r.a / F.dur) or "", SOFT end },
        { k = "pct", label = "Share", w = 60, s = "a", f = function(r) return Pct(r.a, r.whole or whole), T.accent end },
    }
    local rows, top = {}, 0
    for _, e in ipairs(F.enemies) do top = max(top, e.a) end
    for i, e in ipairs(F.enemies) do
        local row = { name = e.n, icon = M.SKULL, coords = { 0, 1, 0, 1 }, a = e.a, bar = top > 0 and e.a / top or 0, color = { 0.62, 0.24, 0.21 }, key = "en" .. i .. e.n, sub = {} }
        local by = {}
        for _, b in ipairs(e.by) do
            local k = b.n .. (b.pet and "|pet" or "")
            local s = by[k]
            if not s then
                s = ClassIcon({ name = b.n .. (b.pet and "  |cFFB9AE99pet|r" or ""), a = 0, whole = e.a, color = ClassColor(b.c), mark = b.p and b.p.me and not b.pet }, b.c)
                if b.pet then s.icon, s.coords = PET_ICON, nil end
                by[k] = s
                row.sub[#row.sub + 1] = s
            end
            s.a = s.a + b.a
        end
        table.sort(row.sub, function(a, b) if a.a ~= b.a then return a.a > b.a end return a.name < b.name end)
        for _, s in ipairs(row.sub) do s.bar = row.sub[1].a > 0 and s.a / row.sub[1].a or 0 end
        rows[i] = row
    end
    g:Set("enemies", "Enemy", cols, rows, { empty = "No enemies on record for this fight." })
    return "Damage the group did to each enemy. Click an enemy for everyone who hit it."
end)

Tab("deaths", "Deaths", true, function(g)
    local cols = {
        { k = "t", label = "Time", w = 70, nosort = true, f = function(r)
            if r.child then return r.dt and string.format("%.1fs", r.dt) or "", SOFT end
            return r.t and (Length(max(1, r.t)) or "") or "", WHITE
        end },
        { k = "a", label = "Amount", w = 80, nosort = true, f = function(r) return r.a and r.a > 0 and ("-" .. Num(r.a)) or "", RED end },
        { k = "hp", label = "Health", w = 64, nosort = true, f = function(r)
            if not r.hp then return "" end
            return r.hp .. "%", r.hp > 50 and GREEN or r.hp > 25 and T.accent or RED
        end },
        { k = "ok", label = "Overkill", w = 70, nosort = true, f = function(r) return r.ok and Num(r.ok) or "", SOFT end },
    }
    local rows = {}
    for i, d in ipairs(F.deathList) do
        local last = d.ev[#d.ev]
        local row = ClassIcon({ t = d.t, bar = 1, fade = 0.24, color = ClassColor(d.c), key = "dead" .. i, sub = {}, ok = last and last.ok, a = last and last.a,
            name = i .. ". " .. d.n .. (last and ("  |cFFFF8A7E" .. last.n .. "|r" .. (last.u and ("  |cFFB9AE99" .. last.u .. "|r") or "")) or "") }, d.c)
        for j, e in ipairs(d.ev) do
            row.sub[j] = { dt = e.dt, a = e.a, hp = e.hp, ok = e.ok, icon = SpellIcon(e.id or 0), tip = e.id and e.id > 0 and e.id or nil,
                name = e.n .. (e.u and ("  |cFFB9AE99" .. e.u .. "|r") or "") .. (e.av and "  |cFFF0A848AVOIDABLE|r" or ""),
                bar = (e.hp or 0) / 100, color = (e.hp or 0) > 50 and { 0.2, 0.5, 0.26 } or (e.hp or 0) > 25 and { 0.6, 0.48, 0.12 } or { 0.62, 0.2, 0.17 } }
        end
        rows[i] = row
    end
    g:Set("deaths", "Who and what killed them", cols, rows, { empty = "Nobody died." })
    return #rows > 0 and "Click a death for the hits before it, newest at the bottom. The bar is the health left." or ""
end)

Tab("bosses", "Bosses", true, function(g)
    local rows = {}
    local top = 0
    local list = CysUICharDB.meterFights
    for i, S in ipairs(list) do
        local me
        local players = UnpackRows(S.P, P_FIELDS)
        local group, deaths = 0, 0
        for _, p in ipairs(players) do
            group = group + (p.dmg or 0)
            deaths = deaths + (p.deaths or 0)
            if p.me then me = p end
        end
        local best = CysUICharDB.meterBest[S.name] or {}
        local healer = me and (me.heal or 0) > (me.dmg or 0)
        local mine = me and (healer and me.hps or me.dps) or 0
        local isBest = mine > 0 and (healer and best.hpsT or best.dpsT) == S.t
        local dur = S.dur and S.dur > 0 and S.dur or 1
        top = max(top, group / dur)
        rows[i] = { name = S.name .. (S.kill and "  |cFF61DB7AKILL|r" or "  |cFFFF7B6BWIPE|r") .. (isBest and "  |cFFFFD100YOUR BEST|r" or ""), bname = S.name, t = S.t, dur = S.dur or 0, rdps = group / dur,
            mine = mine, healer = healer, deaths = deaths, color = S.kill and { 0.2, 0.46, 0.26 } or { 0.5, 0.22, 0.19 }, mark = view.saved == S,
            click = function() view.saved, view.sel = S, { kind = "saved", S = S }; view.tab = "overview"; Load() end }
    end
    for _, r in ipairs(rows) do r.bar = top > 0 and r.rdps / top or 0 end
    local cols = {
        { k = "t", label = "When", w = 96, f = function(r) return date("%b %d %H:%M", r.t), SOFT end },
        { k = "dur", label = "Length", w = 58, f = function(r) return Length(r.dur) or "" end },
        { k = "rdps", label = "Group DPS", w = 76, f = function(r) return Num(r.rdps) end },
        { k = "mine", label = "You", w = 84, f = function(r) return r.mine > 0 and (Num(r.mine) .. (r.healer and " HPS" or " DPS")) or "-", T.accent end },
        { k = "deaths", label = "Deaths", w = 56, f = function(r) return tostring(r.deaths), r.deaths > 0 and RED or GREY end },
    }
    g:Set("bosses", "Boss", cols, rows, { empty = "No boss tries saved yet. Every boss you fight from now on is kept here, also after you log out." })
    return #rows > 0 and ("Click a try to open it. The last " .. (db.histKeep or 25) .. " are kept for this character.") or ""
end)

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------
local WIDTH, HEIGHT, SIDE = 930, 580, 186

local function FightOptions()
    local out = { { "current", "Current fight" }, { "overall", "Overall" } }
    local _, list = NewestID()
    for i = #list, 1, -1 do
        local s = list[i]
        if Plain(s.sessionID) and #out < 16 then
            local name = PlainText(s.name) or ("Fight " .. s.sessionID)
            out[#out + 1] = { "id:" .. s.sessionID, name .. (Length(M.OwnSecs(s.sessionID) or s.durationSeconds) and ("  |cFFB9AE99" .. Length(M.OwnSecs(s.sessionID) or s.durationSeconds) .. "|r") or "") }
        end
    end
    if view.saved then
        local S = view.saved
        table.insert(out, 1, { "saved", S.name .. " " .. (S.kill and "kill" or "wipe") .. "  |cFFB9AE99" .. date("%b %d %H:%M", S.t) .. "|r" })
    end
    return out
end
local function FightValue()
    local s = view.sel
    if s.kind == "id" then return "id:" .. s.id end
    return s.kind
end
local function PickFight(v)
    if v == "saved" then view.sel = { kind = "saved", S = view.saved }
    elseif v == "current" or v == "overall" then view.sel = { kind = v }
    else
        local id = tonumber(v:match("^id:(%d+)"))
        local _, list = NewestID()
        local name
        for _, s in ipairs(list) do if s.sessionID == id then name = PlainText(s.name) end end
        view.sel = { kind = "id", id = id, name = name }
    end
    Load()
end

local function ShareLines()
    local tab
    for _, t in ipairs(TABS) do if t.key == view.tab then tab = t end end
    local g = ui.grid
    if not (F and tab and tab.build and g.data and #g.data > 0) then return nil end
    local p = Picked()
    local head = (tab.group and tab.label or ((p and p.n or "") .. ", " .. LIST[view.mode].label:lower() .. " " .. tab.label:lower())) .. " - " .. FightName()
    if view.tab == "overview" then head = LIST[view.mode].label .. " - " .. FightName() end
    if view.tab == "bosses" then head = "Boss tries" end
    local lines = { head .. ":" }
    for i, r in ipairs(g.data) do
        if i > (db.reportN or 5) then break end
        local text
        if view.tab == "overview" then
            local k = view.mode
            text = i .. ". " .. r.p.n .. "  " .. Num(r.p[k]) .. ((k == "dmg" or k == "heal") and (" (" .. Num(r.p[k == "dmg" and "dps" or "hps"]) .. "/s)") or "") .. "  " .. Pct(r.p[k], F.tot[k])
        else
            local parts = {}
            for j, c in ipairs(g.cols) do
                local t = c.f(r)
                if t and t ~= "" and t ~= "-" and j <= 3 then parts[#parts + 1] = c.k == "per" and (t .. "/s") or t end
            end
            text = (r.name:match("^%d+%. ") and "" or (i .. ". ")) .. r.name .. "  " .. table.concat(parts, "  ")
        end
        lines[#lines + 1] = text
    end
    return lines
end

local function SideRow(i)
    local r = ui.side.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, ui.side)
    r:SetHeight(21)
    r:SetPoint("TOPLEFT", 1, -22 - (i - 1) * 22)
    r:SetPoint("TOPRIGHT", -1, -22 - (i - 1) * 22)
    r.sel = r:CreateTexture(nil, "BACKGROUND")
    r.sel:SetAllPoints()
    r.sel:SetColorTexture(T.selected[1], T.selected[2], T.selected[3], 1)
    r.edge = W.Texture(r, "BORDER", T.accent)
    r.edge:SetPoint("TOPLEFT"); r.edge:SetPoint("BOTTOMLEFT"); r.edge:SetWidth(2)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.icon:SetPoint("LEFT", 8, 0)
    r.icon:SetTexture(CLASS_SHEET)
    r.amt = W.Text(r, 11, SOFT, "RIGHT")
    r.amt:SetPoint("RIGHT", -8, 0)
    r.name = W.Text(r, 12, WHITE)
    r.name:SetPoint("LEFT", 29, 0)
    r.name:SetPoint("RIGHT", r.amt, "LEFT", -4, 0)
    r.name:SetWordWrap(false)
    r.bar = CreateFrame("StatusBar", nil, r) -- a thin line under the name: this player next to the top one
    r.bar:SetPoint("BOTTOMLEFT", 29, 1)
    r.bar:SetPoint("BOTTOMRIGHT", -8, 1)
    r.bar:SetHeight(1)
    r.bar:SetStatusBarTexture(FLAT)
    r.bar:SetMinMaxValues(0, 1)
    r.hl = r:CreateTexture(nil, "BORDER")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 1, 1, 0.05)
    r.hl:Hide()
    r:SetScript("OnEnter", function(s) s.hl:Show() end)
    r:SetScript("OnLeave", function(s) s.hl:Hide() end)
    r:SetScript("OnClick", function(s)
        view.player = s.pname
        for _, t in ipairs(TABS) do if t.key == view.tab and t.group then view.tab = "spells" end end
        Paint()
    end)
    ui.side.rows[i] = r
    return r
end
local function PaintSide()
    local side = ui.side
    local list = F and Ordered(view.mode) or {}
    local fit = floor((side:GetHeight() - 24) / 22)
    side.fit, side.count = fit, #list
    side.offset = max(0, min(side.offset, #list - fit))
    local picked = Picked()
    local top = list[1] and list[1][view.mode] or 0
    for i = 1, fit do
        local p = list[i + side.offset]
        local r = SideRow(i)
        if p then
            r.pname = p.n
            local on = p == picked
            r.sel:SetShown(on)
            r.edge:SetShown(on)
            local c = p.c and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[p.c]
            if c then r.icon:SetTexCoord(c[1] + 0.01, c[2] - 0.01, c[3] + 0.01, c[4] - 0.01) end
            r.icon:SetShown(c and true or false)
            r.name:SetText(ClassText(p))
            r.amt:SetText(Num(p[view.mode]))
            local cc = ClassColor(p.c)
            r.bar:SetStatusBarColor(cc[1], cc[2], cc[3], 0.8)
            r.bar:SetValue(top > 0 and p[view.mode] / top or 0)
            r:Show()
        else
            r:Hide()
        end
    end
    for i = fit + 1, #side.rows do side.rows[i]:Hide() end
    side.more:SetText(#list > fit and "Scroll for more" or "")
end

local function PaintTiles(group)
    local t, p, mode = {}, Picked(), view.mode
    local L = LIST[mode]
    if F and group then
        local d = F.dur and F.dur > 0 and F.dur or nil
        t = { { "Group damage", Num(F.tot.dmg) }, { "Group DPS", d and Num(F.tot.dmg / d) or "-" }, { "Group HPS", d and Num(F.tot.heal / d) or "-", GREEN },
            { "Avoidable taken", Num(F.tot.avoid) .. (F.tot.taken > 0 and F.tot.avoid > 0 and "  |cFFB9AE99" .. Pct(F.tot.avoid, F.tot.taken, 0) .. "|r" or ""), F.tot.avoid > 0 and ORANGE or WHITE },
            { "Deaths", tostring(#F.deathList), #F.deathList > 0 and RED or WHITE }, { "Fight length", Length(F.dur) or "-" } }
    elseif F and p then
        local d = F.dur and F.dur > 0 and F.dur or nil
        local per = mode == "dmg" and p.dps or mode == "heal" and p.hps or (d and p[mode] / d or 0)
        local last
        if p.me and F.casts and d then
            local n = 0
            for _, c in pairs(F.casts) do n = n + c end
            last = { "Casts per minute", string.format("%.1f", n / d * 60) }
        else
            last = { "Deaths", tostring(p.deaths), p.deaths > 0 and RED or WHITE }
        end
        t = { { L.label, Num(p[mode]), ClassColor(p.c) }, { L.count and "Per minute" or (L.per == "per sec" and "Per second" or L.per), L.count and (d and string.format("%.1f", p[mode] / d * 60) or "-") or Num(per) },
            { "Group share", p[mode] > 0 and Pct(p[mode], F.tot[mode]) or "-", T.accent }, { "Rank", p[mode] > 0 and (Rank(F, p, mode) .. " of " .. #F.players) or "-" },
            { "Fight length", Length(F.dur) or "-" }, last }
        if view.tab == "timeline" and view.tv then -- tanks care about this more than about their rank
            local h = p.hold or HoldOf(F.tl, p)
            t[4] = { "Had aggro", h and (h .. "%") or "-" }
        end
    end
    for i, tile in ipairs(ui.tiles) do
        local v = t[i]
        tile.label:SetText(v and v[1]:upper() or "")
        tile.value:SetText(v and v[2] or "")
        local c = v and v[3] or WHITE
        tile.value:SetTextColor(c[1], c[2], c[3])
    end
end

local SUB = "  |cFFC7BDAB"
local function PaintTimeline()
    local a, b = ui.graphs[1], ui.graphs[2]
    local mode, tv = view.mode, view.tv
    local p = Picked()
    if mode ~= "dmg" and mode ~= "heal" and mode ~= "taken" then mode = "dmg" end
    if tv == "tank" then mode = "taken" end
    local tl = F and F.tl
    local why = "No timeline for this fight. One is recorded for every fight from now on and kept until you log out or reload (the game doesn't let an addon save it)."
    if F and F.saved and not tl then why = "Saved boss tries keep every number, but not the timeline: the game doesn't let an addon save it." end
    if view.sel.kind == "overall" then why = "Overall has no timeline. Pick a single fight at the top." end
    if not db.timeline then why = "The timeline is switched off (Damage Meter settings: Record a timeline of every fight)." end
    local dur = F and F.dur
    local held = tl and tl.thr and next(tl.thr.hold) and tl or nil
    local function Unit(m) local L = LIST[m] return L.per == "per sec" and (L.label:lower() .. " per second") or L.per end
    local function DeathsOf(q)
        local own = {}
        for _, d in ipairs(F and F.deathList or {}) do if q and d.n == q.n then own[#own + 1] = d end end
        return own
    end
    local function One(g, q, m, extra) -- one player's bars
        local log = q and q.me and tl and tl.log or nil
        local note = "Line: the average"
        if extra and held then note = note .. "   Strip on top: who had aggro" end
        if log and #log > 0 then note = note .. "   Icons: your long cooldowns" end
        DrawGraph(g, { title = q and (ClassText(q) .. SUB .. Unit(m) .. "|r") or "", pts = q and Points(tl, m, q.g), whole = q and q[m], dur = dur,
            color = q and ClassColor(q.c) or WHITE, deaths = DeathsOf(q), log = log, strip = extra and held or nil, note = note,
            empty = q and tl and q[m] == 0 and (q.n .. " has no " .. LIST[m].label:lower() .. " in this fight.") or why })
    end
    local function Group(g, m)
        local title = "Whole group" .. SUB .. Unit(m) .. "|r"
        if F and F.noFoes then -- the recorded group line still has the enemy players in it (locked while it was recorded)
            DrawGraph(g, { title = title, empty = "No group line for a battleground: the game counts enemy players in it. Pick a player instead." })
            return
        end
        DrawGraph(g, { title = title, pts = Points(tl, m), whole = F and F.tot[m], dur = dur, color = { 0.72, 0.57, 0.24 }, room = 1.9,
            deaths = F and F.deathList, empty = why, note = F and #F.deathList > 0 and "Red lines: deaths" or "" })
    end
    local thrWhy = tl and "No threat on record for this fight. It is noted from the next fight on." or why
    -- which enemy the threat is on (the boss, or what you were fighting)
    local on
    for _, n in pairs(tl and tl.thr and tl.thr.mob or {}) do if not on then on = n elseif on ~= n then on = "what you fought" break end end
    on = " on " .. (on or "the boss")
    local function ThreatOne(g, q)
        local key = ThreatKey(tl, q)
        DrawThreat(g, { title = q and (ClassText(q) .. SUB .. "threat" .. on .. "|r") or "", tl = tl, dur = dur, fill = true, deaths = DeathsOf(q),
            list = key and { { data = tl.thr.by[key], key = key, color = ClassColor(q.c) } } or {},
            note = "Bright bars: had aggro   Strip on top: who had it", empty = tl and tl.thr and next(tl.thr.by) and q and (q.n .. " was not on its threat list.") or thrWhy })
    end
    local function ThreatAll(g)
        local list, names, seen = {}, {}, {}
        local order = {}
        for i, q in ipairs(F and F.players or {}) do order[i] = q end
        local function W8(q) return (q == p and 1e15 or 0) + ((q.hold or HoldOf(tl, q) or 0) > 0 and 1e14 or 0) + q.dmg + q.heal * 0.5 end
        table.sort(order, function(x, y) local u, v = W8(x), W8(y) if u ~= v then return u > v end return x.n < y.n end)
        for _, q in ipairs(order) do
            local key = ThreatKey(tl, q)
            if key and #list < 8 then
                local c = ClassColor(q.c)
                local same = seen[q.c or ""] or 0 -- a second player of the same class gets a lighter shade
                seen[q.c or ""] = same + 1
                if same > 0 then local f = min(0.75, same * 0.45); c = { c[1] + (1 - c[1]) * f, c[2] + (1 - c[2]) * f, c[3] + (1 - c[3]) * f } end
                table.insert(list, 1, { data = tl.thr.by[key], key = key, color = c, thick = q == p }) -- the picked player is drawn last, on top
                names[#names + 1] = "|cFF" .. Hex(c) .. (q.n:match("^%S+") or q.n) .. "|r"
            end
        end
        DrawThreat(g, { title = "Threat" .. SUB .. on:sub(2) .. "|r", tl = tl, dur = dur, list = list, deaths = F and F.deathList, note = table.concat(names, "   "), empty = thrWhy })
    end
    -- the upper graph is the picked player, the lower one whatever the second picker says
    if tv == "threat" then ThreatOne(a, p) else One(a, p, mode, tv == "tank") end
    local pick = view.graph2 or "group"
    if tv then pick = view.graph2T or "threat" end
    local o
    for _, q in ipairs(F and F.players or {}) do if q.n == pick then o = q end end
    if tv and (pick == "threat" or (not o and pick ~= "heal" and pick ~= "group")) then ThreatAll(b)
    elseif tv and pick == "heal" then Group(b, "heal")
    elseif o then if tv == "threat" then ThreatOne(b, o) else One(b, o, mode) end
    else Group(b, tv and "taken" or mode) end
end

function Paint()
    if not (ui and R.frame:IsShown()) then return end
    local tab = TABS[1]
    for _, t in ipairs(TABS) do if t.key == view.tab then tab = t end end
    for _, b in ipairs(ui.tabs) do b:SetActive(b.key == tab.key) end
    ui.fight:Refresh(); ui.mode:Refresh()
    ui.cmp:SetShown(tab.key == "compare" and F ~= nil)
    ui.cmpLabel:SetShown(tab.key == "compare" and F ~= nil)
    ui.g2:SetShown(tab.key == "timeline" and F ~= nil)
    ui.g2Label:SetShown(tab.key == "timeline" and F ~= nil)
    ui.tv:SetShown(tab.key == "timeline" and F ~= nil)
    ui.tvLabel:SetShown(tab.key == "timeline" and F ~= nil)
    local isGraph = tab.key == "timeline" and F ~= nil
    for _, g in ipairs(ui.graphs) do g:SetShown(isGraph) end
    ui.grid.frame:SetShown(not isGraph)
    ui.title:SetText(F and F.boss and F.name and (F.name .. (F.kill and "  |cFF61DB7AKILL|r" or "  |cFFFF7B6BWIPE|r")) or "Fight Report")
    PaintSide()
    PaintTiles(tab.group)
    local note
    if not F and tab.key ~= "bosses" then
        ui.grid:Set("none", "", {}, {}, { empty = ui.message or "" })
    elseif isGraph then
        ui.g2:Refresh(); ui.tv:Refresh()
        PaintTimeline()
    else
        if tab.key == "compare" then Other(); ui.cmp:Refresh() end
        note = tab.build(ui.grid)
    end
    ui.note:ClearAllPoints() -- the pickers share this line
    ui.note:SetPoint("BOTTOMLEFT", SIDE + 12, 10)
    ui.note:SetPoint("BOTTOMRIGHT", (isGraph or (F and tab.key == "compare")) and -300 or -12, 10)
    ui.note:SetText(note or "")
    ui.share:SetActive(F ~= nil and not isGraph)
end
R.Paint = function() Paint() end

function Load()
    local sel = view.sel
    ui.message = nil
    if sel.kind == "saved" then
        F = Unpack(sel.S)
        for _, tl in ipairs(R.timelines) do
            if tl.t == sel.S.t and tl.keys then
                F.tl = tl
                for _, p in ipairs(F.players) do p.g = tl.keys[p.n] or p.g end
            end
        end
        Paint()
        return
    end
    if sel.kind == "id" and R.live[sel.id] then F = R.live[sel.id]; Paint() return end
    F = nil
    if Busy() then
        ui.message = "The game locks the numbers during a fight. Pick a saved try under Bosses, or come back when the fight is over."
        Paint()
        return
    end
    ui.message = "Reading the fight..."
    Paint()
    local asked = sel
    Read(sel, function(got, why)
        if view.sel ~= asked then return end -- another fight was picked meanwhile
        if got then
            F = got
            local tl
            if sel.kind == "id" then tl = TimelineOf(sel.id) elseif sel.kind == "current" then tl = lastTL ~= rec and lastTL or nil end
            F.tl = tl
            F.casts = tl and tl.casts
            if sel.kind == "id" then
                for _, S in ipairs(CysUICharDB.meterFights) do -- a boss try we know the result of
                    if tl and tl.t == S.t then F.boss, F.kill, F.t, F.name = true, S.kill, S.t, S.name end
                end
                local n = 0
                for _ in pairs(R.live) do n = n + 1 end
                if n >= 6 then wipe(R.live) end
                R.live[sel.id] = F
            end
        else
            ui.message = why == "locked" and "The numbers are still locked. Try again in a moment."
                or "Nothing here yet. Fight something, then come back."
        end
        Paint()
    end)
end

local function Build()
    local f = CreateFrame("Frame", "CysMeterReportFrame", UIParent)
    R.frame = f
    ui = f
    f:SetSize(WIDTH, HEIGHT)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:Hide()
    local pos = db.reportPos
    if type(pos) == "table" then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("CENTER", 0, 20) end
    tinsert(UISpecialFrames, "CysMeterReportFrame")
    W.Texture(f, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.99 }):SetAllPoints()
    local edge = CreateFrame("Frame", nil, f)
    edge:SetAllPoints()
    edge:SetFrameLevel(f:GetFrameLevel() + 30)
    W.Border(edge, 1, T.border, "OVERLAY")

    -- title strip
    local head = CreateFrame("Frame", nil, f)
    head:SetPoint("TOPLEFT", 1, -1); head:SetPoint("TOPRIGHT", -1, -1); head:SetHeight(34)
    W.Texture(head, "BACKGROUND", T.header):SetAllPoints()
    local line = W.Texture(head, "BORDER", T.line)
    line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT"); line:SetHeight(1)
    head:EnableMouse(true)
    head:RegisterForDrag("LeftButton")
    head:SetScript("OnDragStart", function() f:StartMoving() end)
    head:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local point, _, rel, x, y = f:GetPoint(1)
        if point then db.reportPos = { point, rel, x, y } end
    end)
    local close = CreateFrame("Button", nil, head)
    close:SetSize(24, 24)
    close:SetPoint("RIGHT", -6, 0)
    W.CloseGlyph(close, WHITE)
    close:SetScript("OnClick", function() f:Hide() end)
    f.cysHide = { close } -- inside CysUI Home
    local shareTo
    f.share = W.Dropdown(head, 128, function()
        local o = { { "", "Send to chat" } }
        shareTo = R.Channels()
        for i, c in ipairs(shareTo) do o[#o + 1] = { i, c[2] } end
        return o
    end, function() return "" end, function(v)
        local c = shareTo and shareTo[v]
        if not c then return end
        local lines = ShareLines()
        if not lines then CUI:Print("Nothing to send from this tab.") return end
        R.Send(lines, c[1] ~= "ME" and c[1] or nil, c[3])
    end)
    f.share:SetPoint("RIGHT", close, "LEFT", -8, 0)
    local modes = {}
    for _, k in ipairs(MODES) do if LIST[k].type ~= nil then modes[#modes + 1] = { k, LIST[k].label } end end
    f.mode = W.Dropdown(head, 128, modes, function() return view.mode end, function(v) view.mode, view.tv = v, nil; Paint() end)
    f.mode:SetPoint("RIGHT", f.share, "LEFT", -8, 0)
    f.fight = W.Dropdown(head, 236, FightOptions, FightValue, PickFight)
    f.fight:SetPoint("RIGHT", f.mode, "LEFT", -8, 0)
    f.title = W.Text(head, 15, T.accent)
    f.title:SetPoint("LEFT", 12, 0)
    f.title:SetPoint("RIGHT", f.fight, "LEFT", -10, 0)
    f.title:SetWordWrap(false)

    -- players
    local side = CreateFrame("Frame", nil, f)
    f.side = side
    side:SetPoint("TOPLEFT", 1, -35)
    side:SetSize(SIDE, HEIGHT - 36)
    W.Texture(side, "BACKGROUND", T.sidebar):SetAllPoints()
    local sl = W.Texture(side, "BORDER", T.line)
    sl:SetPoint("TOPRIGHT"); sl:SetPoint("BOTTOMRIGHT"); sl:SetWidth(1)
    local sh = W.Text(side, 10, GREY)
    sh:SetPoint("TOPLEFT", 9, -7)
    sh:SetText("PLAYERS")
    side.more = W.Text(side, 9, GREY, "RIGHT")
    side.more:SetPoint("TOPRIGHT", -9, -8)
    side.rows, side.offset = {}, 0
    side:EnableMouseWheel(true)
    side:SetScript("OnMouseWheel", function(s, d)
        local was = s.offset
        s.offset = max(0, min(s.offset - d * 3, (s.count or 0) - (s.fit or 0)))
        if s.offset ~= was then PaintSide() end
    end)

    -- tabs
    f.tabs = {}
    local x = SIDE + 8
    for i, t in ipairs(TABS) do
        local b = CreateFrame("Button", nil, f)
        b.key = t.key
        b.text = W.Text(b, 12, SOFT, "CENTER")
        b.text:SetPoint("CENTER", 0, 0)
        b.text:SetText(t.label)
        b:SetSize(max(44, (b.text:GetStringWidth() or 50) + 20), 26)
        b:SetPoint("TOPLEFT", x, -36)
        x = x + b:GetWidth()
        b.line = W.Texture(b, "ARTWORK", T.brand)
        b.line:SetPoint("BOTTOMLEFT", 6, 0); b.line:SetPoint("BOTTOMRIGHT", -6, 0); b.line:SetHeight(2)
        function b:SetActive(on)
            self.on = on
            self.line:SetShown(on)
            local c = on and T.accent or SOFT
            self.text:SetTextColor(c[1], c[2], c[3])
        end
        b:SetScript("OnEnter", function(s) if not s.on then s.text:SetTextColor(1, 1, 1) end end)
        b:SetScript("OnLeave", function(s) s:SetActive(s.on) end)
        b:SetScript("OnClick", function(s) view.tab = s.key; Paint() end)
        f.tabs[i] = b
    end
    local tl = W.Texture(f, "BORDER", T.line)
    tl:SetPoint("TOPLEFT", SIDE + 1, -62); tl:SetPoint("TOPRIGHT", -1, -62); tl:SetHeight(1)

    -- big numbers
    f.tiles = {}
    local tw = floor((WIDTH - SIDE - 2) / 6)
    for i = 1, 6 do
        local t = CreateFrame("Frame", nil, f)
        t:SetSize(tw, 46)
        t:SetPoint("TOPLEFT", SIDE + 1 + (i - 1) * tw, -63)
        t.label = W.Text(t, 10, GREY)
        t.label:SetPoint("TOPLEFT", 12, -8)
        t.value = W.Text(t, 17, WHITE)
        t.value:SetPoint("TOPLEFT", 12, -21)
        if i > 1 then
            local v = W.Texture(t, "BORDER", T.line)
            v:SetPoint("TOPLEFT", 0, -8); v:SetPoint("BOTTOMLEFT", 0, 8); v:SetWidth(1)
        end
        f.tiles[i] = t
    end
    local l2 = W.Texture(f, "BORDER", T.line)
    l2:SetPoint("TOPLEFT", SIDE + 1, -110); l2:SetPoint("TOPRIGHT", -1, -110); l2:SetHeight(1)

    -- note line with the two small pickers on its right
    f.note = W.Text(f, 11, SOFT)
    f.note:SetPoint("BOTTOMLEFT", SIDE + 12, 10)
    f.note:SetWordWrap(false)
    local function Picker(label, opts, get, set)
        local d = W.Dropdown(f, 200, opts, get, set)
        d:SetPoint("BOTTOMRIGHT", -10, 5)
        local t = W.Text(f, 11, GREY, "RIGHT")
        t:SetPoint("RIGHT", d, "LEFT", -8, 0)
        t:SetText(label)
        return d, t
    end
    f.cmp, f.cmpLabel = Picker("Against", function() return F and CompareOptions() or {} end, function() return view.cmp end, function(v) view.cmp = v; Paint() end)
    f.g2, f.g2Label = Picker("Second graph", function()
        local o = view.tv and { { "threat", "Everyone's threat" }, { "group", "Group damage taken" }, { "heal", "Group healing" } } or { { "group", "Whole group" } }
        local p = F and Picked()
        for _, q in ipairs(F and Ordered(view.mode) or {}) do if q ~= p and #o < 24 then o[#o + 1] = { q.n, ClassText(q) } end end
        return o
    end, function()
        if view.tv then return view.graph2T or "threat" end
        return view.graph2 or "group"
    end, function(v) if view.tv then view.graph2T = v else view.graph2 = v end Paint() end)
    -- what the timeline shows: the lists that have one, or the two threat views
    f.tv = W.Dropdown(f, 200, { { "dmg", LIST.dmg.label }, { "heal", LIST.heal.label }, { "taken", LIST.taken.label }, { "threat", "Threat" }, { "tank", "Tank: taken + threat" } },
        function() return view.tv or ((view.mode == "heal" or view.mode == "taken") and view.mode or "dmg") end,
        function(v)
            if v == "tank" or v == "threat" then
                view.tv = v
                if v == "tank" then
                    view.mode = "taken"
                    local t = TankOf()
                    if t then view.player = t.n end
                end
            else
                view.tv, view.mode = nil, v
            end
            Paint()
        end)
    f.tvLabel = W.Text(f, 11, GREY)
    f.tvLabel:SetPoint("BOTTOMLEFT", SIDE + 12, 10)
    f.tvLabel:SetText("Show")
    f.tv:SetPoint("LEFT", f.tvLabel, "RIGHT", 8, 0)

    f.grid = NewGrid(f)
    f.grid.frame:SetPoint("TOPLEFT", SIDE + 9, -112)
    f.grid.frame:SetSize(WIDTH - SIDE - 18, HEIGHT - 112 - 32)
    f.graphs = {}
    local gh = floor((HEIGHT - 112 - 32 - 60) / 2)
    for i = 1, 2 do
        local g = NewGraph(f)
        g:SetSize(WIDTH - SIDE - 24, gh)
        g:SetPoint("TOPLEFT", SIDE + 12, -112 - 26 - (i - 1) * (gh + 30))
        g:Hide()
        f.graphs[i] = g
    end
end

-- sel = which fight (nil keeps the one on screen), player = a name, mode = a list key, tab = a tab key
function Open(sel, player, mode, tab)
    if not ui then Build() end
    if sel then view.sel = sel; if sel.kind == "saved" then view.saved = sel.S end end
    if player then view.player = player end
    if mode then
        if mode ~= view.mode then view.tv = nil end
        view.mode = mode
    end
    if tab then view.tab = tab end
    R.frame:Show()
    if R.frame.Raise then R.frame:Raise() end
    Load()
end
R.Open = Open
function R.Toggle()
    if R.frame and R.frame:IsShown() then R.frame:Hide() return end
    if Busy() and #CysUICharDB.meterFights > 0 then Open(nil, nil, nil, "bosses") else Open() end
end

-- from a meter window: its fight, what it shows and (right-click on a row) that player
local WIN_MODE = { damage = "dmg", dps = "dmg", healing = "heal", hps = "heal", absorbs = "abs", taken = "taken", avoidable = "taken",
    interrupts = "ints", dispels = "disp" }
function R.OpenFrom(win, modeKey, src)
    local sel
    if win.segmentID then sel = { kind = "id", id = win.segmentID, name = win.segmentName }
    else sel = { kind = win.cfg.segment == "overall" and "overall" or "current" } end
    local tab = src and "spells" or "overview"
    if modeKey == "deaths" then tab = "deaths" elseif modeKey == "enemy" then tab = "enemies" end
    if modeKey == "avoidable" and not src then tab = "hits" end
    if Busy() then CUI:Print("The fight report opens once the fight is over (the game locks the numbers during it).") return end
    local player = src and tab == "spells" and M.NameKey(src.name) or nil
    Open(sel, player, WIN_MODE[modeKey], tab)
end

-- the [Fight report] link in chat
local function OnLink(link)
    local t = type(link) == "string" and link:match("^addon:CysUI:meterfight:(%d+)")
    if not t then return end
    for _, S in ipairs(CysUICharDB.meterFights) do
        if S.t == tonumber(t) then Open({ kind = "saved", S = S }, nil, nil, "overview") return end
    end
    CUI:Print("That try is no longer saved.")
end
if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("SetItemRef", function(_, link) OnLink(link) end, R)
end

StaticPopupDialogs["CYSUI_METER_HISTORY"] = {
    text = "Delete all saved boss tries and personal bests of this character?",
    button1 = "Delete", button2 = "Cancel",
    OnAccept = function()
        wipe(CysUICharDB.meterFights)
        wipe(CysUICharDB.meterBest)
        view.saved = nil
        if view.sel.kind == "saved" then view.sel = { kind = "current" } end
        if ui and R.frame:IsShown() then Load() end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

SLASH_CYSMETER1 = "/cysmeter"
SLASH_CYSMETER2 = "/fightreport"
SlashCmdList.CYSMETER = function() R.Toggle() end
R.AfterBoss, R.Read, R.Sample = AfterBoss, Read, Sample
return R
end
