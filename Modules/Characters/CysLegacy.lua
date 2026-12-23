--------------------------------------------------------------------------------
-- Cys's UI - Legacy challenges (data for the Legacy tab of Your Characters)
--
-- Every Legacy challenge you haven't finished, the ones closest to done first. Read from the game's own achievement
-- functions when the tab opens and again when progress comes in while it is open; nothing is saved.
--   * a challenge with one count (0/150) is as far as that count; one with several steps is as far as their average,
--     so a big number in one step doesn't drown the others
--   * challenges the game shows no progress for come last; other classes' challenges are left out
--------------------------------------------------------------------------------
local CUI = CysUI

local L = {}
CUI.Legacy = L

local max, min = math.max, math.min
local CURRENCY = 4225 -- Legacy points; the game's own constant is used when it has one
local FACTION = 2802  -- the reward track

local function Secret(v) return CysUICompat.Secret and CysUICompat.Secret(v) end
-- a call that may be missing, fail or answer with a locked value: nil then
local function Try(fn, ...)
    if type(fn) ~= "function" then return end
    local r = { pcall(fn, ...) }
    if not r[1] then return end
    for i = 2, 16 do if Secret(r[i]) then r[i] = nil end end
    return unpack(r, 2, 16)
end
local function Const(name, fallback)
    local c = Constants and Constants.LegacyConsts
    return c and c[name] or fallback
end

L.list, L.groups = {}, {}
L.dirty = true

local function ReadOne(category, index, group)
    local id, name, points, done, _, _, _, text, _, icon, reward = Try(GetAchievementInfo, category, index)
    if type(id) ~= "number" or type(name) ~= "string" or done then return end
    local traits = C_Traits and C_Traits.GetTraitCurrencyForAchievement
    points = Try(traits, Const("LEGACY_POINTS_TRAIT_CURRENCY_ID", CURRENCY), id)
    if points == 0 then return end -- steps of other challenges (exploring one zone, ...)
    local e = { legacy = true, id = id, name = name, text = text, icon = icon, reward = reward, points = points, group = group, steps = {} }
    local n = Try(GetAchievementNumCriteria, id) or 0
    local sum, finished, whole = 0, 0, n > 0
    for i = 1, n do
        local label, _, ok, have, need = Try(GetAchievementCriteriaInfo, id, i)
        if label == nil and have == nil then whole = false break end -- half a list would give a wrong share
        need = max(1, tonumber(need) or 1)
        have = ok and need or max(0, min(tonumber(have) or 0, need))
        if have >= need then finished = finished + 1 end
        sum = sum + have / need
        e.steps[i] = { text = label, have = have, need = need, done = have >= need }
    end
    if whole then
        e.share = sum / n
        if n == 1 then e.have, e.need = e.steps[1].have, e.steps[1].need else e.have, e.need = finished, n end
        e.tier = e.share > 0 and 1 or 2
    else
        e.steps, e.tier = {}, 3
    end
    return e
end

function L.Read()
    L.dirty = false
    local list, groups, names, parents, own = {}, {}, {}, {}, nil
    local ids = Try(GetCategoryList)
    if type(ids) ~= "table" then L.list, L.groups = list, groups; return end
    local class = UnitClass("player")
    for _, c in ipairs(ids) do
        names[c], parents[c] = Try(GetCategoryInfo, c)
        if names[c] == class and (parents[c] or -1) ~= -1 then own = c end
    end
    local seen = {}
    for _, c in ipairs(ids) do
        local parent = parents[c]
        local top = (parent and parent ~= -1) and parent or c
        -- the other classes sit beside your own class in the category tree
        if not (own and parent == parents[own] and c ~= own) then
            for i = 1, Try(GetCategoryNumAchievements, c) or 0 do
                local e = ReadOne(c, i, top)
                if e then
                    e.index = #list + 1
                    list[e.index] = e
                    if not seen[top] then
                        seen[top] = true
                        groups[#groups + 1] = { id = top, name = names[top] or Try(GetCategoryInfo, top) or "Other" }
                    end
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.tier ~= b.tier then return a.tier < b.tier end
        if a.tier == 1 and a.share ~= b.share then return a.share > b.share end
        return a.index < b.index
    end)
    L.list, L.groups = list, groups
end

-- the challenges of one category ("all", "started" or a category number)
function L.List(filter)
    if L.dirty then L.Read() end
    local out = {}
    for _, e in ipairs(L.list) do
        if filter == "all" or (filter == "started" and e.tier == 1) or e.group == filter then out[#out + 1] = e end
    end
    return out
end
function L.Options()
    if L.dirty then L.Read() end
    local out = { { "all", "All challenges" }, { "started", "Started ones" } }
    for _, g in ipairs(L.groups) do out[#out + 1] = { g.id, g.name } end
    return out
end

-- "14 points, 1 to Replica Ironforge Air Rifle"
function L.Track()
    local mf = C_MajorFactions
    if not mf then return "" end
    local id = Const("LEGACY_REWARD_TRACK_FACTION_ID", FACTION)
    local level = Try(mf.GetCurrentRenownLevel, id)
    if type(level) ~= "number" then return "" end
    local text = "|cFFFFFFFF" .. level .. "|r points"
    local levels, nextAt = Try(mf.GetRenownLevels, id), nil
    for _, l in ipairs(type(levels) == "table" and levels or {}) do
        if type(l.level) == "number" and l.level > level and (not nextAt or l.level < nextAt) then nextAt = l.level end
    end
    if nextAt then
        local rewards = Try(mf.GetRenownRewardsForLevel, id, nextAt)
        local r = type(rewards) == "table" and rewards[1]
        local name = r and (r.name or r.toastDescription)
        text = text .. ", |cFFFFFFFF" .. (nextAt - level) .. "|r to " .. (type(name) == "string" and name or "the next reward")
    end
    return text
end

local queued
local ev = CreateFrame("Frame")
for _, e in ipairs({ "ACHIEVEMENT_EARNED", "CRITERIA_UPDATE" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function()
    L.dirty = true
    -- progress can come in with every kill: the open tab follows at most every 5 seconds, and not in a fight
    if queued or not (CUI.Characters and CUI.Characters.OnLegacy and CUI.Characters.OnLegacy()) then return end
    queued = true
    C_Timer.After(5, function()
        queued = nil
        if not InCombatLockdown() and CUI.Characters.OnLegacy() then CUI.Characters.Refresh() end
    end)
end)
