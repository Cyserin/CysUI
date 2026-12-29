--------------------------------------------------------------------------------
-- Cys's UI - Achievements: round numbers and firsts from the game's own statistics (character window, Statistics)
--
-- A reached step is a highlight of kind "ach" (CysNotebook.lua) with a pop-up, and the steps marked `guild` can be
-- told in guild chat. What the Legacy window already rewards (class levels, professions, zones, ranks) isn't here.
-- Only the last seen numbers are saved: chars[name].stat[id]. A step counts when a number goes past it, so everything
-- from before is simply done: no pop-up, no guild line, no date. The same goes for steps added in a later version.
-- To add one: a line in LIST. id = the statistic, steps = { number, ... }, guild = from which number on it is told,
-- say / one = the highlight (one = for step 1), pop / popOne = the pop-up. gold = the steps are in gold.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T
local NB, Home = CUI.Notebook, CUI.Home
local Compat = CysUICompat
local max, min, format = math.max, math.min, string.format

local A = {}
NB.Ach = A
local ICON = "Interface\\Icons\\"
local LIST = {
    { key = "kills", id = 107, name = "Creatures killed", icon = "INV_Misc_Bone_HumanSkull_01", steps = { 1000, 10000, 25000, 50000 }, guild = 25000,
      say = "%s has killed %s creatures", pop = "%s creatures killed" },
    { key = "quests", id = 98, name = "Quests done", icon = "INV_Misc_Book_08", steps = { 100, 500, 1000, 2000 }, guild = 1000,
      say = "%s has finished %s quests", pop = "%s quests done" },
    { key = "dungeons", id = 932, name = "Dungeons entered", icon = "INV_Misc_Key_10", steps = { 25, 100, 250 }, guild = 250,
      say = "%s has entered %s dungeons", pop = "%s dungeons entered" },
    { key = "raids", id = 933, name = "10-player raids entered", icon = "INV_Misc_Head_Dragon_01", steps = { 10, 25, 50 }, guild = 50,
      say = "%s has entered 10-player raids %s times", pop = "%s times in a 10-player raid" },
    { key = "boss", name = "Same dungeon boss killed", icon = "Ability_Creature_Cursed_03", steps = { 25, 50 }, guild = 50,
      say = "%s has killed %s %s times", pop = "%s killed %s times",
      ids = { [63570] = "Edwin VanCleef", [15028] = "Mutanus the Devourer", [1092] = "Archmage Arugal", [63571] = "Rath'mael",
              [63572] = "Shade of the Archmage", [6139] = "Charlga Razorflank", [1093] = "Scarlet Commander Mograine",
              [1094] = "Chief Ukorz Sandscalp", [6143] = "Princess Theradras", [6144] = "Shade of Eranikus",
              [1095] = "Emperor Dagran Thaurissan", [6145] = "Overlord Wyrmthalak", [1096] = "General Drakkisath",
              [6146] = "King Gordok", [15030] = "Darkmaster Gandling", [15031] = "Baron Rivendare" } },
    { key = "honor", id = 588, name = "Honorable kills", icon = "INV_Sword_27", steps = { 100, 1000, 5000 }, guild = 1000,
      say = "%s has %s honorable kills", pop = "%s honorable kills" },
    { key = "bgwins", id = 840, name = "Battlegrounds won", icon = "INV_BannerPVP_02", steps = { 1, 10, 50 }, guild = 50,
      say = "%s has won %s battlegrounds", pop = "%s battlegrounds won", one = "%s wins a first battleground", popOne = "First battleground won" },
    { key = "bgblows", id = 1491, name = "Battleground killing blows", icon = "Ability_Warrior_Savageblow", steps = { 50, 250 }, guild = 250,
      say = "%s has landed %s killing blows in battlegrounds", pop = "%s battleground killing blows" },
    { key = "duels", id = 319, name = "Duels won", icon = "Ability_DualWield", steps = { 1, 25 },
      say = "%s has won %s duels", pop = "%s duels won", one = "%s wins a first duel", popOne = "First duel won" },
    { key = "gold", id = 334, name = "Most gold owned", icon = "INV_Misc_Coin_01", gold = true, steps = { 100, 500, 1000 }, guild = 1000,
      say = "%s has owned %s gold at once", pop = "%s gold owned at once" },
    { key = "sale", id = 332, name = "Highest auction sale", icon = "INV_Misc_Coin_05", gold = true, steps = { 10, 100, 500 }, guild = 500,
      say = "%s has sold something at auction for %s gold", pop = "Auction sold for %s gold" },
    { key = "epics", id = 927, name = "Epics worn at once", icon = "INV_Chest_Plate16", steps = { 8, 16 }, guild = 16,
      say = "%s wears %s epics at once", pop = "%s epics worn at once" },
    { key = "legendary", id = 336, name = "First legendary", icon = "INV_Hammer_Unique_Sulfuras", steps = { 1 }, guild = 1,
      one = "%s gets a first legendary item", popOne = "First legendary item" },
    { key = "critters", id = 108, name = "Critters killed", icon = "INV_Misc_Food_24", steps = { 100, 500, 1000 },
      say = "%s has killed %s critters", pop = "%s critters killed" },
    { key = "fish", id = 1518, name = "Fish caught", icon = "INV_Misc_Fish_02", steps = { 100, 500, 1000 },
      say = "%s has caught %s fish", pop = "%s fish caught" },
    { key = "camps", id = 64222, name = "Times camped", icon = "Spell_Fire_Fire", steps = { 100, 500 },
      say = "%s has camped %s times", pop = "Camped %s times" },
    { key = "flights", id = 349, name = "Flights taken", icon = "Ability_Hunter_EagleEye", steps = { 100, 500 },
      say = "%s has taken %s flights", pop = "%s flights taken" },
    { key = "falls", id = 114, name = "Deaths from falling", icon = "Spell_Magic_FeatherFall", steps = { 10 },
      say = "%s has died from falling %s times", pop = "%s deaths from falling" },
    { key = "hogger", id = 594, name = "Killed by Hogger", icon = "INV_Misc_MonsterClaw_04", steps = { 1 },
      one = "%s was killed by Hogger", popOne = "Killed by Hogger" },
    { key = "deaths", id = 60, name = "Total deaths", icon = "Ability_Creature_Cursed_02", steps = { 100, 250 },
      say = "%s has died %s times", pop = "%s deaths" },
}

local function Commas(n)
    local s, k = tostring(math.floor(n)), nil
    repeat s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2") until k == 0
    return s
end
local function Digits(s) return tonumber((s:gsub("%D", ""))) or 0 end

-- The number in a statistic's text: "24492", "--" for none, money as "12<gold icon> 5<silver icon>" or "12g 5s".
-- nil = hidden by the game or not there. Money comes back in copper.
local function Read(id, money)
    local ok, v = pcall(GetStatistic, id)
    if not ok or Compat.Secret(v) then return nil end
    if type(v) == "number" then return v end
    if type(v) ~= "string" then return nil end
    if not money then return Digits(v) end
    local sum, found = 0, false
    for n, kind in v:gmatch("([%d,%.]+)%s*|T[^|]-UI%-(%a+)Icon") do
        local worth = kind == "Gold" and 10000 or kind == "Silver" and 100 or kind == "Copper" and 1
        if worth then sum, found = sum + Digits(n) * worth, true end
    end
    if found then return sum end
    for n, kind in v:gmatch("([%d,%.]+)%s*([gsc])") do
        sum = sum + Digits(n) * (kind == "g" and 10000 or kind == "s" and 100 or 1)
    end
    return sum
end
A.Read = Read

local function Goal(a, step) return a.gold and step * 10000 or step end

--------------------------------------------------------------------------------
-- The pop-up: between the Level-up pop-up and Kill Streak, which can show at the same time
--------------------------------------------------------------------------------
local pop, box, icon, head, line, shown
local queue = {}
local HOLD, P_W, P_H = 5, 440, 52
local function Fade(parent, layer, level, c, a, right) -- solid in the middle, gone at the outer end
    local t = parent:CreateTexture(nil, layer, nil, level)
    t:SetColorTexture(1, 1, 1, 1)
    local full, none = CreateColor(c[1], c[2], c[3], a), CreateColor(c[1], c[2], c[3], 0)
    t:SetGradient("HORIZONTAL", right and full or none, right and none or full)
    return t
end
local function Draw(e)
    head:SetFont(Compat.Font(), Compat.FontSize(13), "")
    line:SetFont(Compat.Font(), Compat.FontSize(21), "")
    head:SetText("ACHIEVEMENT")
    line:SetText(e.text)
    icon:SetTexture(ICON .. e.icon)
    line:SetWidth(0)
    local tw = min(P_W - 70, max(line:GetStringWidth() or 0, head:GetStringWidth() or 0)) + 1
    line:SetWidth(tw)
    local x = -(38 + 14 + tw) / 2
    icon:ClearAllPoints(); icon:SetPoint("LEFT", box, "CENTER", x, 0)
    head:ClearAllPoints(); head:SetPoint("LEFT", box, "CENTER", x + 52, 13)
    line:ClearAllPoints(); line:SetPoint("LEFT", box, "CENTER", x + 52, -6)
    shown = { born = GetTime(), still = e.still }
    box:SetAlpha(e.still and 1 or 0)
    box:Show()
    if e.still then return end
    if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_QUEST_LIST_COMPLETE or 878) end
end
local function Tick()
    if not shown then box:Hide() return end
    if shown.still then return end
    local t = GetTime() - shown.born
    box:SetAlpha(t < HOLD and min(1, t / 0.15) or max(0, 1 - (t - HOLD) / 0.5))
    if t < HOLD + 0.5 then return end
    shown = nil
    if queue[1] then Draw(table.remove(queue, 1)) else box:Hide() end
end
local function BuildPop()
    if pop then return end
    pop = CreateFrame("Frame", "CysAchievementPopFrame", UIParent)
    pop:SetSize(320, P_H)
    pop:SetPoint("CENTER", UIParent, "CENTER", 0, 328)
    pop:SetFrameStrata("HIGH")
    CUI:RegisterMovable(pop, "achpop", "Achievement pop-up", { point = "CENTER", x = 0, y = 328 })
    box = CreateFrame("Frame", nil, pop) -- hidden when nothing shows, so nothing runs
    box:SetSize(P_W, P_H)
    box:SetPoint("CENTER")
    box:Hide()
    local GOLD, INK = { 0.910, 0.710, 0.290 }, { 0.043, 0.051, 0.063 }
    for side = 0, 1 do
        local right = side == 1
        local at, to = right and "LEFT" or "RIGHT", "TOP"
        local ink = Fade(box, "BACKGROUND", 0, INK, 0.9, right)
        ink:SetPoint("TOP" .. at, box, to, 0, 0)
        ink:SetPoint("BOTTOM" .. at, box, "BOTTOM", 0, 0)
        ink:SetWidth(P_W / 2)
        local l = Fade(box, "ARTWORK", 2, GOLD, 1, right)
        l:SetHeight(2)
        l:SetWidth(P_W / 2 - 60)
        l:SetPoint("BOTTOM" .. at, box, "BOTTOM", 0, 0)
    end
    icon = box:CreateTexture(nil, "ARTWORK")
    icon:SetSize(38, 38)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    head = W.Text(box, 13, GOLD, "LEFT")
    line = W.Text(box, 21, { 1, 1, 1 }, "LEFT")
    for _, fs in ipairs({ head, line }) do fs:SetShadowColor(0, 0, 0, 1); fs:SetShadowOffset(1.5, -1.5); fs:SetWordWrap(false) end
    box:SetScript("OnUpdate", Tick)
end
local function Show(text, ico)
    BuildPop()
    local e = { text = text, icon = ico }
    if shown and not shown.still then
        if #queue < 5 then queue[#queue + 1] = e end
    else Draw(e) end
end
function A.Example() Show("10,000 creatures killed", LIST[1].icon) end

--------------------------------------------------------------------------------
-- Looking at the numbers. Never in a fight, and not more than once in 10 seconds
--------------------------------------------------------------------------------
local started, quiet, dirty, waits = false, false, false, false

local function Reached(a, id, was, now) -- the highest step just passed
    for i = #a.steps, 1, -1 do
        local step = a.steps[i]
        if now >= Goal(a, step) then return was < Goal(a, step) and step or nil end
    end
end
local function Earn(me, a, id, step)
    local text, words
    if a.ids then
        text, words = format(a.say, me, a.ids[id], Commas(step)), format(a.pop, a.ids[id], Commas(step))
    elseif step == 1 and a.one then
        text, words = format(a.one, me), a.popOne
    else
        text, words = format(a.say, me, Commas(step)), format(a.pop, Commas(step))
    end
    NB.Mark("ach", text, { ach = id, step = step }, not (a.guild and step >= a.guild))
    if NB.db.opts.achPop then Show(words, a.icon) end
end

function A.Check()
    dirty = false
    local s, me = NB.State()
    if not s or not GetStatistic then return end
    local now, any = {}, false
    for _, a in ipairs(LIST) do
        if a.ids then for id in pairs(a.ids) do now[id] = Read(id) end else now[a.id] = Read(a.id, a.gold) end
    end
    for _, v in pairs(now) do if v > 0 then any = true break end end
    if not any then return end -- not loaded yet: taking that as zero would make everything look new later
    if type(s.stat) ~= "table" then s.stat = {} end
    for _, a in ipairs(LIST) do
        for id in pairs(a.ids or { [a.id] = true }) do
            local v, was = now[id], s.stat[id]
            if v and (not was or v > was) then
                s.stat[id] = v
                local step = was and not quiet and NB.db.opts.ach and Reached(a, id, was, v)
                if step then Earn(me, a, id, step) end
            end
        end
    end
    quiet = false
    if A.painted then NB.Changed("ach") end
end

local function Soon(wait)
    dirty = true
    if waits or not started then return end
    waits = true
    C_Timer.After(wait, function()
        waits = false
        if dirty and not InCombatLockdown() then A.Check() end -- in a fight: PLAYER_REGEN_ENABLED looks again
    end)
end
local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, e) Soon(e == "PLAYER_REGEN_ENABLED" and 3 or 10) end)

function A.Start(old) -- old = the module was off for a while: what changed since then is only noted
    if started then return end
    started, quiet = true, old
    BuildPop()
    hooksecurefunc(CUI, "SetLayoutMode", function(_, on)
        if on then Draw({ text = "10,000 creatures killed", icon = LIST[1].icon, still = true })
        elseif shown and shown.still then shown = nil; box:Hide() end
    end)
    for _, e in ipairs({ "CRITERIA_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD" }) do pcall(ev.RegisterEvent, ev, e) end
    Soon(4)
end

--------------------------------------------------------------------------------
-- The list, for the Notebook and the Legacy window: this character, how far each one is
--------------------------------------------------------------------------------
local GREEN, WHITE, SOFT = { 0.31, 0.84, 0.42 }, { 0.95, 0.95, 0.95 }, { 0.79, 0.81, 0.84 }
local function Amount(a, v)
    if not a.gold then return Commas(v) end
    if v % 10000 ~= 0 and v < 1000000 then return format("%dg %ds", math.floor(v / 10000), math.floor(v / 100) % 100) end
    return Commas(v / 10000) .. "g"
end
function A.Rows(find)
    local out = {}
    local s = NB.State()
    local stat = s and s.stat
    if type(stat) ~= "table" then return out end
    for _, a in ipairs(LIST) do
        if (find or "") == "" or a.name:lower():find(find, 1, true) then
            local v, id = stat[a.id] or 0, a.id
            for i in pairs(a.ids or {}) do if (stat[i] or 0) > v then v, id = stat[i], i end end
            local n = 0
            for _, step in ipairs(a.steps) do if v >= Goal(a, step) then n = n + 1 end end
            out[#out + 1] = { a = a, v = v, id = id, done = n, next = a.steps[n + 1] }
        end
    end
    return out
end
local function When(e, step) -- the day, for the ones we saw happen
    local me = NB.Me()
    for _, m in ipairs(NB.db.marks) do
        if m.kind == "ach" and m.ach == e.id and m.step == step and m.who == me then return date("%d %b %Y", m.at) end
    end
end
local function Tip(r, e)
    local a = e.a
    GameTooltip:SetOwner(r, "ANCHOR_TOP")
    GameTooltip:AddLine(a.name, T.accent[1], T.accent[2], T.accent[3])
    if a.ids and e.v > 0 then GameTooltip:AddLine("Your most: " .. a.ids[e.id], 1, 1, 1) end
    for _, step in ipairs(a.steps) do
        local on = e.v >= Goal(a, step)
        local c = on and GREEN or SOFT
        GameTooltip:AddDoubleLine(Amount(a, Goal(a, step)) .. (a.guild and step >= a.guild and "  (guild chat)" or ""),
            on and (When(e, step) or "Completed") or "Not yet", 1, 1, 1, c[1], c[2], c[3])
    end
    GameTooltip:Show()
end
function A.List(parent, x, y, wide, rowH, count)
    local Text = Home.Kit.Text
    local barW = wide - 560
    local l = Home.Kit.List(parent, x, y, wide, rowH, count, function(r)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(22, 22); r.icon:SetPoint("LEFT", 8, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = Text(r, 15, WHITE, "LEFT", 226); r.name:SetPoint("LEFT", 40, 0)
        r.back = W.Texture(r, "BORDER", T.field)
        r.back:SetPoint("LEFT", 274, 0); r.back:SetSize(barW, 8)
        r.fill = W.Texture(r, "ARTWORK", T.tint)
        r.fill:SetPoint("LEFT", r.back, "LEFT", 0, 0); r.fill:SetHeight(8)
        r.num = Text(r, 14, SOFT, "LEFT", 160); r.num:SetPoint("LEFT", 274 + barW + 14, 0)
        r.state = Text(r, 14, SOFT, "RIGHT", 100); r.state:SetPoint("RIGHT", -8, 0)
        r.Tip = Tip
    end, function(r, e)
        local a = e.a
        r.icon:SetTexture(ICON .. a.icon)
        r.name:SetText(a.name)
        local share = e.next and min(1, e.v / Goal(a, e.next)) or 1
        r.fill:SetShown(share > 0)
        r.fill:SetWidth(max(1, barW * share))
        local c = e.next and T.tint or GREEN
        r.fill:SetColorTexture(c[1], c[2], c[3], 1)
        r.num:SetText(e.next and Amount(a, e.v) .. " / " .. Amount(a, Goal(a, e.next)) or Amount(a, e.v))
        r.state:SetText(e.next and format("%d of %d", e.done, #a.steps) or "|cFF4FD66BCompleted|r")
    end)
    A.painted = true
    return l
end
A.NONE = "The game's statistics are read a few seconds after you log in."
