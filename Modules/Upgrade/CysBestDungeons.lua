--------------------------------------------------------------------------------
-- Cys's UI - Best Dungeons
--
-- Which dungeon has the most upgrades for you: every dungeon (or raid) with the pieces in it that beat what you
-- wear, the best places on top. Opened with /cysbest or the button on the Upgrade page.
--
-- Where items drop and what they are worth to you both come from Forever Leveling BiS, asked through its public API
-- (ForeverLevelingBiS_API: GetSources, GetGain). Nothing of its data is stored here: the drop list is asked for once
-- per session, a few milliseconds per frame while the window is open, and the scores again when your gear changes.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local BD = {}
CUI.BestDungeons = BD

local floor, max, min, format = math.floor, math.max, math.min, string.format
local WIDTH, HEADER_H, BAR_H, ROW_H, ROWS, FOOT_H = 700, 44, 42, 36, 11, 28
local LIST_W = 262
local HEIGHT = HEADER_H + BAR_H + ROWS * ROW_H + FOOT_H
local STEP_MS = 4 -- work per frame while it reads
-- item numbers that exist on Forever: Classic's own, and the new ones
local RANGES = { { 1, 33000 }, { 180000, 310000 } }

local function DB()
    CysUIDB.bestDungeons = CysUIDB.bestDungeons or {}
    local db = CysUIDB.bestDungeons
    db.show = db.show or "dungeon"
    if db.sort ~= "total" then db.sort = "count" end
    return db
end

local function API()
    local a = _G.ForeverLevelingBiS_API
    if type(a) == "table" and (a.version or 1) >= 6 and a.GetSources and a.GetGain then return a end
end
BD.API = API

--------------------------------------------------------------------------------
-- Data
--------------------------------------------------------------------------------
local zones       -- [name] = { id, name, raid, items = { [itemID] = { pct, who = { names }, boe, quests } } }; a wing is its own entry
local results     -- the list the window shows
local reading     -- "drops" | "scores" while it works
local progress = 0
local questItems  -- quest rewards, put with their dungeon once every dungeon's name is known

local function Zone(id, name, raid)
    local z = zones[name]
    if not z then z = { id = id, name = name, items = {} }; zones[name] = z end
    if raid then z.raid = true end
    return z
end
local function ZoneItem(z, id)
    local it = z.items[id]
    if not it then it = { who = {} }; z.items[id] = it end
    return it
end

local function ReadItem(api, id)
    local ok, sources = pcall(api.GetSources, "item:" .. id) -- as a link: the addon then asks the game nothing
    if not ok or type(sources) ~= "table" then return end
    for _, s in ipairs(sources) do
        if s.zoneId and s.zone and (s.type == "drop" or (s.type == "boe" and s.dungeon)) then
            local it = ZoneItem(Zone(s.zoneId, s.zone, s.raid), id)
            local pct = tonumber(s.pct)
            if pct and pct > (it.pct or 0) then it.pct = pct end
            if s.type == "boe" or s.boe then it.boe = true end
            if s.npc and s.npc ~= "" and #it.who < 3 then it.who[#it.who + 1] = s.npc end
        elseif s.type == "quest" and s.zoneId and s.id then
            questItems[#questItems + 1] = { zone = s.zoneId, item = id, quest = s.id, name = s.name }
        end
    end
end

local EQUIP_GROUP = { INVTYPE_ROBE = "INVTYPE_CHEST", INVTYPE_WEAPON = "hands", INVTYPE_WEAPONMAINHAND = "hands",
    INVTYPE_WEAPONOFFHAND = "hands", INVTYPE_2HWEAPON = "hands", INVTYPE_SHIELD = "hands", INVTYPE_HOLDABLE = "hands",
    INVTYPE_RANGEDRIGHT = "INVTYPE_RANGED", INVTYPE_THROWN = "INVTYPE_RANGED" }
local function EquipLoc(id)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get then return end
    local ok, _, _, _, loc = pcall(get, id)
    return ok and loc or nil
end
local function Owned(id)
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not get then return false end
    local ok, n = pcall(get, id, true)
    return ok and type(n) == "number" and n > 0
end
local function QuestDone(id)
    return C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(id) or false
end

-- the spec line picked in the window; the main spec when that line is gone
local function Line(api)
    local want = DB().line or 1
    if want == 1 or not api.GetSpecLines then return 1 end
    local ok, lines = pcall(api.GetSpecLines)
    return ok and type(lines) == "table" and lines[want] and want or 1
end

-- What a dungeon is worth: its upgrades, and for every slot only the best one counts toward the totals
local function Rate(z, gains)
    local ups, best = {}, {}
    for id, it in pairs(z.items) do
        local gain = gains[id]
        if gain then
            it.quest = nil
            local open = it.pct or it.boe or #it.who > 0 -- a drop; a quest reward counts only until the quest is done
            for _, q in ipairs(it.quests or {}) do if not QuestDone(q.id) then open = true; it.quest, it.wings = q.name or true, q.wings end end
            if open and not Owned(id) then
                local loc = EquipLoc(id)
                local group = EQUIP_GROUP[loc or ""] or loc or "?"
                ups[#ups + 1] = { id = id, gain = gain, loc = loc, src = it }
                best[group] = max(best[group] or 0, gain)
            end
        end
    end
    if #ups == 0 then return end
    table.sort(ups, function(a, b) if a.gain ~= b.gain then return a.gain > b.gain end return a.id < b.id end)
    local total = 0
    for _, v in pairs(best) do total = total + v end
    return { name = z.name, raid = z.raid, ups = ups, count = #ups, total = total }
end

local worker = CreateFrame("Frame")
worker:Hide()
local job
worker:SetScript("OnUpdate", function()
    local stop = debugprofilestop() + STEP_MS
    repeat
        local ok, done = xpcall(job, geterrorhandler())
        if not ok or done then
            job = nil
            worker:Hide()
            if not ok then reading = nil end
            BD.Paint()
            return
        end
    until debugprofilestop() >= stop
    BD.PaintProgress()
end)
local function Work(kind, fn)
    reading, progress, job = kind, 0, fn
    worker:Show()
end

-- score every item once for the spec in use, then rank the dungeons
local dirty
function BD.Score()
    local api = API()
    if not (api and zones) then return end
    dirty = nil
    local line, list, seen, gains = Line(api), {}, {}, {}
    for _, z in pairs(zones) do
        for id in pairs(z.items) do if not seen[id] then seen[id] = true; list[#list + 1] = id end end
    end
    local least = tonumber(api.UPGRADE_GAIN) or 0.05
    local i, waiting = 0, false
    Work("scores", function()
        i = i + 1
        local id = list[i]
        if id then
            progress = i / #list
            local gain, loading = api.GetGain(id, line)
            if type(gain) == "number" and gain >= least then gains[id] = gain end
            if loading then waiting = true end
            return
        end
        local out = {}
        for _, z in pairs(zones) do
            local r = Rate(z, gains)
            if r then out[#out + 1] = r end
        end
        results, reading = out, nil
        -- something wasn't loaded yet (right after login): once more in a moment
        if waiting and not BD.retried then
            BD.retried = true
            C_Timer.After(2, function() if BD.IsOpen() then BD.Score() end end)
        end
        return true
    end)
end

function BD.Read()
    local api = API()
    if not api or reading then return end
    if zones then return BD.Score() end
    zones, questItems = {}, {}
    local r, id, total, did = 1, RANGES[1][1] - 1, 0, 0
    for _, x in ipairs(RANGES) do total = total + x[2] - x[1] + 1 end
    Work("drops", function()
        for _ = 1, 50 do
            id = id + 1
            if id > RANGES[r][2] then
                r = r + 1
                if not RANGES[r] then
                    -- quests filed under a dungeon belong to its loot too
                    -- (a dungeon with wings gets them in every wing: which one a quest is for isn't known)
                    local byID = {}
                    for _, z in pairs(zones) do
                        byID[z.id] = byID[z.id] or {}
                        table.insert(byID[z.id], z)
                    end
                    for _, q in ipairs(questItems) do
                        for _, z in ipairs(byID[q.zone] or {}) do
                            local it = ZoneItem(z, q.item)
                            it.quests = it.quests or {}
                            it.quests[#it.quests + 1] = { id = q.quest, name = q.name, wings = #byID[q.zone] > 1 }
                        end
                    end
                    questItems, reading = nil, nil
                    if not next(zones) then zones = nil; results = {}; return true end -- not ready: read again next time
                    C_Timer.After(0, BD.Score)
                    return true
                end
                id = RANGES[r][1]
            end
            did = did + 1
            ReadItem(api, id)
        end
        progress = did / total
    end)
end

local hooked
local function Listen()
    local api = API()
    if hooked or not (api and api.OnChanged) then return end
    hooked = true
    local queued
    api.OnChanged(function()
        dirty = true
        if queued or not BD.IsOpen() then return end
        queued = true
        C_Timer.After(1, function()
            queued = nil
            if dirty and BD.IsOpen() and not reading and not InCombatLockdown() then BD.Score() end
        end)
    end)
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------
local frame
local left, right = {}, {}
local offL, offR, picked = 0, 0, nil
function BD.IsOpen() return frame ~= nil and frame:IsShown() end

local SHOW = { { "dungeon", "Dungeons" }, { "raid", "Raids" }, { "all", "Dungeons and raids" } }
local SORT = { { "count", "Most upgrades" }, { "total", "Biggest gain" } }
local SORT_TIP = {
    { "Most upgrades", "how many pieces beat what you wear" },
    { "Biggest gain", "what you gain with the best piece for every slot" },
}

local function List()
    local db, out = DB(), {}
    for _, r in ipairs(results or {}) do
        if db.show == "all" or (db.show == "raid") == (r.raid == true) then out[#out + 1] = r end
    end
    local key = db.sort
    table.sort(out, function(a, b)
        if a[key] ~= b[key] then return a[key] > b[key] end
        if a.total ~= b.total then return a.total > b.total end
        return a.name < b.name
    end)
    return out, key
end

local function ItemText(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, link, quality = get(id)
    if not name then return "|cFF999999Loading...|r" end
    local q = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality or 1]
    return q and q.hex and (q.hex .. name .. "|r") or name, link
end

local function SourceText(e)
    local parts, s = {}, e.src
    local slot = e.loc and _G[e.loc]
    if type(slot) == "string" and slot ~= "" then parts[1] = slot end
    if s.quest then parts[#parts + 1] = "|cFFFFD100Quest|r" .. (type(s.quest) == "string" and (" " .. s.quest) or "") .. (s.wings and "  |cFF999999(some wing)|r" or "")
    elseif #s.who > 0 then parts[#parts + 1] = s.who[1] .. (#s.who > 1 and (" +" .. (#s.who - 1)) or "") end
    if s.boe then parts[#parts + 1] = "|cFF4FD66BBind on Equip|r" end
    return table.concat(parts, "  |cFF555555-|r  ")
end

local function LeftRow(i)
    local r = CreateFrame("Button", nil, frame)
    r:SetSize(LIST_W, ROW_H)
    r:SetPoint("TOPLEFT", 1, -(HEADER_H + BAR_H + (i - 1) * ROW_H))
    r.sel = W.Texture(r, "BACKGROUND", T.selected); r.sel:SetAllPoints()
    r.hl = W.Texture(r, "BACKGROUND", T.cardHover, 1); r.hl:SetAllPoints(); r.hl:Hide()
    r.tick = W.Texture(r, "ARTWORK", T.tint)
    r.tick:SetPoint("TOPLEFT"); r.tick:SetPoint("BOTTOMLEFT"); r.tick:SetWidth(2)
    r.name = W.Text(r, 13, { 1, 1, 1 })
    r.name:SetPoint("TOPLEFT", 12, -5)
    r.name:SetPoint("RIGHT", -58, 0)
    r.name:SetWordWrap(false)
    r.num = W.Text(r, 13, T.accent, "RIGHT")
    r.num:SetPoint("TOPRIGHT", -12, -5)
    r.track = W.Texture(r, "BORDER", T.card)
    r.track:SetPoint("BOTTOMLEFT", 12, 7); r.track:SetSize(LIST_W - 24, 4)
    r.bar = W.Texture(r, "ARTWORK", T.brand)
    r.bar:SetPoint("LEFT", r.track, "LEFT"); r.bar:SetHeight(4)
    r:SetScript("OnEnter", function(s)
        s.hl:Show()
        local e = s.entry
        if not e then return end
        GameTooltip:SetOwner(s, "ANCHOR_LEFT")
        GameTooltip:AddLine(e.name, 1, 0.82, 0)
        GameTooltip:AddDoubleLine("Upgrades", tostring(e.count), 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:AddDoubleLine("With the best for every slot", format("+%.1f", e.total), 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
    r:SetScript("OnClick", function(s) if s.entry then picked, offR = s.entry.name, 0; BD.Paint() end end)
    left[i] = r
    return r
end

local function RightRow(i)
    local r = CreateFrame("Button", nil, frame)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", LIST_W + 2, -(HEADER_H + BAR_H + (i - 1) * ROW_H))
    r:SetPoint("RIGHT", frame, "RIGHT", -1, 0)
    r.hl = W.Texture(r, "BACKGROUND", T.cardHover); r.hl:SetAllPoints(); r.hl:Hide()
    r.line = W.Texture(r, "BORDER", T.line)
    r.line:SetPoint("BOTTOMLEFT", 12, 0); r.line:SetPoint("BOTTOMRIGHT", -12, 0); r.line:SetHeight(1)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(26, 26)
    r.icon:SetPoint("LEFT", 12, 0)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.gain = W.Text(r, 13, T.green, "RIGHT")
    r.gain:SetPoint("TOPRIGHT", -12, -4)
    r.pct = W.Text(r, 11, W.GREY, "RIGHT")
    r.pct:SetPoint("BOTTOMRIGHT", -12, 5)
    r.name = W.Text(r, 13, { 1, 1, 1 })
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 10, 1)
    r.name:SetPoint("RIGHT", -74, 0)
    r.name:SetWordWrap(false)
    r.src = W.Text(r, 11, W.GREY)
    r.src:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 10, -1)
    r.src:SetPoint("RIGHT", -64, 0)
    r.src:SetWordWrap(false)
    r:SetScript("OnEnter", function(s)
        s.hl:Show()
        if not s.entry then return end
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink("item:" .. s.entry.id)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
    r:SetScript("OnClick", function(s)
        local _, link = ItemText(s.entry and s.entry.id or 0)
        if not link then return end
        if IsControlKeyDown() and DressUpItemLink then DressUpItemLink(link)
        elseif IsShiftKeyDown() then
            local put = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
            if put then put(link) end
        end
    end)
    right[i] = r
    return r
end

local function Build()
    local db = DB()
    local f = CreateFrame("Frame", "CysBestDungeonsFrame", UIParent)
    frame = f
    f:SetSize(WIDTH, HEIGHT)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:Hide()
    if db.pos then f:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4]) else f:SetPoint("CENTER", 0, 60) end
    tinsert(UISpecialFrames, "CysBestDungeonsFrame")
    W.Texture(f, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.97 }):SetAllPoints()
    W.Border(f, 1, T.border, "BORDER")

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
        local p, _, rp, x, y = f:GetPoint(1)
        if p then db.pos = { p, rp, x, y } end
    end)
    local crest = header:CreateTexture(nil, "ARTWORK")
    crest:SetTexture("Interface\\AddOns\\CysUI\\Media\\CysLogo")
    crest:SetSize(30, 30)
    crest:SetPoint("LEFT", 10, 0)
    local title = W.Text(header, 15, T.accent)
    title:SetPoint("TOPLEFT", crest, "TOPRIGHT", 10, 1)
    title:SetText("Best Dungeons")
    local sub = W.Text(header, 11, W.GREY)
    sub:SetPoint("BOTTOMLEFT", crest, "BOTTOMRIGHT", 10, -1)
    sub:SetText("Where your upgrades drop")
    local close = CreateFrame("Button", nil, header)
    close:SetSize(22, 22)
    close:SetPoint("RIGHT", -10, 0)
    close.text = W.CloseGlyph(close, { 1, 1, 1 })
    close:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    close:SetScript("OnLeave", function(s) s.text:SetTextColor(1, 1, 1) end)
    close:SetScript("OnClick", function() f:Hide() end)

    -- which spec, which places, in which order
    local function Specs()
        local api, out = API(), {}
        local ok, lines
        if api and api.GetSpecLines then ok, lines = pcall(api.GetSpecLines) end
        for i, l in ipairs(ok and type(lines) == "table" and lines or {}) do out[i] = { i, l.label or l.spec or "Spec " .. i } end
        if #out == 0 then out[1] = { 1, "My spec" } end
        return out
    end
    f.spec = W.Dropdown(f, 226, Specs, function() local a = API(); return a and Line(a) or 1 end,
        function(v) db.line = v; if zones and not reading then BD.Score() end; BD.Paint() end)
    f.spec:SetPoint("TOPLEFT", 12, -(HEADER_H + 10))
    f.show = W.Dropdown(f, 150, SHOW, function() return db.show end, function(v) db.show = v; offL, picked = 0, nil; BD.Paint() end)
    f.show:SetPoint("LEFT", f.spec, "RIGHT", 8, 0)
    f.sort = W.Dropdown(f, 150, SORT, function() return db.sort end, function(v) db.sort = v; offL, picked = 0, nil; BD.Paint() end)
    f.sort:SetPoint("LEFT", f.show, "RIGHT", 8, 0)
    f.sort:HookScript("OnEnter", function(s)
        if s.open then return end
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        for _, t in ipairs(SORT_TIP) do GameTooltip:AddLine("|cFFFFD100" .. t[1] .. ":|r " .. t[2], 1, 1, 1) end
        GameTooltip:Show()
    end)
    f.sort:HookScript("OnLeave", function() GameTooltip:Hide() end)
    f.sort:HookScript("OnClick", function() GameTooltip:Hide() end)

    local top = W.Texture(f, "BORDER", T.line)
    top:SetPoint("TOPLEFT", 1, -(HEADER_H + BAR_H - 1)); top:SetPoint("TOPRIGHT", -1, -(HEADER_H + BAR_H - 1)); top:SetHeight(1)
    local mid = W.Texture(f, "BORDER", T.line)
    mid:SetPoint("TOPLEFT", LIST_W + 1, -(HEADER_H + BAR_H)); mid:SetPoint("BOTTOMLEFT", LIST_W + 1, FOOT_H); mid:SetWidth(1)
    local low = W.Texture(f, "BORDER", T.line)
    low:SetPoint("BOTTOMLEFT", 1, FOOT_H - 1); low:SetPoint("BOTTOMRIGHT", -1, FOOT_H - 1); low:SetHeight(1)
    f.foot = W.Text(f, 11, T.dim)
    f.foot:SetPoint("BOTTOMLEFT", 12, 8)
    f.more = W.Text(f, 11, T.dim, "RIGHT")
    f.more:SetPoint("BOTTOMRIGHT", -12, 8)
    f.empty = W.Text(f, 13, W.GREY, "CENTER")
    f.empty:SetPoint("CENTER", 0, -20)
    f.empty:SetWidth(420)
    f.empty:SetWordWrap(true)
    f.empty:SetSpacing(4)

    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        local x = GetCursorPosition() / (f:GetEffectiveScale() or 1)
        if x < (f:GetLeft() or 0) + LIST_W then offL = offL - delta else offR = offR - delta end
        BD.Paint()
    end)
    f:SetScript("OnShow", function()
        Listen()
        if not zones then BD.Read() elseif dirty and not reading then BD.Score() end
        f.spec:Refresh()
        BD.Paint()
    end)
    f:SetScript("OnHide", function() GameTooltip:Hide() end)
    -- names of items the game hadn't loaded yet
    f:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    local queued
    f:SetScript("OnEvent", function()
        if queued or not f:IsShown() then return end
        queued = true
        C_Timer.After(0.3, function() queued = nil; BD.Paint() end)
    end)
end

function BD.PaintProgress()
    if not BD.IsOpen() then return end
    if reading and not results then
        frame.empty:SetText((reading == "drops" and "Reading what drops where...  " or "Comparing with what you wear...  ")
            .. floor(progress * 100) .. "%")
    end
end

function BD.Paint()
    if not BD.IsOpen() then return end
    local api = API()
    local list, key = List()
    offL = max(0, min(offL, #list - ROWS))
    local sel
    for _, r in ipairs(list) do if r.name == picked then sel = r end end
    sel = sel or list[1]
    local best = list[1] and list[1][key] or 1
    for i = 1, ROWS do
        local e = list[i + offL]
        local r = left[i] or (e and LeftRow(i))
        if r then
            r.entry = e
            r:SetShown(e ~= nil)
            if e then
                r.name:SetText(e.name)
                r.num:SetText(key == "count" and tostring(e.count) or format("+%.1f", e[key]))
                r.bar:SetWidth(max(1, (LIST_W - 24) * (best > 0 and e[key] / best or 0)))
                r.sel:SetShown(e == sel); r.tick:SetShown(e == sel)
            end
        end
    end
    local ups = sel and sel.ups or {}
    offR = max(0, min(offR, #ups - ROWS))
    for i = 1, ROWS do
        local e = ups[i + offR]
        local r = right[i] or (e and RightRow(i))
        if r then
            r.entry = e
            r:SetShown(e ~= nil)
            if e then
                local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(e.id)
                r.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                r.name:SetText((ItemText(e.id)))
                r.src:SetText(SourceText(e))
                r.gain:SetText(format("+%.1f", e.gain))
                r.pct:SetText(e.src.pct and format(e.src.pct < 10 and "%.1f%%" or "%.0f%%", e.src.pct) or "")
            end
        end
    end
    frame.empty:SetShown(#list == 0)
    if #list == 0 then
        if not api then
            frame.empty:SetText("This list needs the addon Forever Leveling BiS: it knows what drops where and scores it for your spec.")
        elseif reading then BD.PaintProgress()
        elseif results then
            frame.empty:SetText(DB().show == "raid" and "No raid has an upgrade for you." or "Nothing here beats what you wear. Nice.")
        else frame.empty:SetText("") end
    end
    frame.foot:SetText(#list > 0 and "Drops and scores: Forever Leveling BiS.  Pieces you own are left out." or "")
    frame.more:SetText(#ups > ROWS and ((offR + 1) .. "-" .. (offR + ROWS) .. " of " .. #ups) or "")
end

function BD.Toggle()
    if not frame then Build() end
    frame:SetShown(not frame:IsShown())
end

SLASH_CYSBEST1 = "/cysbest"
SlashCmdList.CYSBEST = function() BD.Toggle() end
