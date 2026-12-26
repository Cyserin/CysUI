--------------------------------------------------------------------------------
-- Cys's UI - Ready check window
--
-- One row per player when a ready check starts: ready or not, the group buffs somebody here can cast, flask
-- (or how many elixirs) and buff food. The Missing list (CysMissingBuffs.lua) is about you, this is about everyone.
--   * opens for the leader and assistants (or everybody, or never), goes away by itself, and at once when a fight starts
--   * /cysready opens it at any time, without a ready check
--   * which buffs count: the switches of the Missing list (Warnings page)
--   * at the bottom: your own consumables that are missing or about to run out, each a button that uses it. When the
--     window isn't yours to open (you don't lead), a small one with only those opens, if there is anything to use
-- A buff the game won't let us read is a grey "?", never "missing".
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T
local Compat = CysUICompat
local Plain, Flag = Compat.Plain, Compat.Flag
local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max

local RC = {}
CUI.ReadyCheck = RC

local FLASK = { key = "flask", label = "Flask", icon = "Interface\\Icons\\INV_Potion_62",
    names = { "Flask of the Titans", "Flask of Supreme Power", "Flask of Distilled Wisdom", "Flask of Chromatic Resistance" },
    ids = { 17626, 17627, 17628, 17629 } }
local FOOD = { key = "food", label = "Buff food", icon = "Interface\\Icons\\INV_Misc_Food_64",
    names = { "Well Fed", "Mana Regeneration", "Increased Stamina", "Increased Agility", "Increased Intellect",
              "Increased Spirit", "Blessed Sunfruit", "Blessed Sunfruit Juice" },
    ids = { 19705, 19706, 19708, 19709, 19710, 19711, 24799, 25694, 25941, 18125, 18141, 18191, 18192, 18193, 18194, 22730, 25661 } }

local function DB()
    CysUIDB.readyWindow = CysUIDB.readyWindow or {}
    local db = CysUIDB.readyWindow
    if db.who == nil then db.who = "lead" end   -- lead | all | off
    if db.show == nil then db.show = "all" end  -- all | problems
    if db.mine == nil then db.mine = "check" end -- check: on every ready check | window: only in the big window | off
    db.soon = db.soon or 10                      -- minutes: a buff with less left than this is listed too
    return db
end
RC.DB = DB

-- the buff names of the elixirs, from the Consumable Bar's list
local elixirs
local function Elixirs()
    if elixirs then return elixirs end
    elixirs = {}
    for _, cat in ipairs(CUI.ConsumeBarData or {}) do
        if cat.row == "buff" and not cat.weapon and cat.key ~= "food" and cat.key ~= "flask" then
            for _, it in ipairs(cat.items or {}) do
                local name = type(it) == "table" and (it.aura or it[1]) or it
                if type(name) == "string" then elixirs[name] = true end
            end
        end
    end
    return elixirs
end

--------------------------------------------------------------------------------
-- Reading the group
--------------------------------------------------------------------------------
local answers = {}      -- [unit's name] = "ready" | "notready" | "waiting" | "afk"
local checking = false  -- a ready check is running

local function Answer(unit, name)
    if checking and GetReadyCheckStatus then
        local ok, st = pcall(GetReadyCheckStatus, unit)
        st = ok and Plain(st) or nil
        if st then answers[name] = st end
    end
    return answers[name]
end

-- everything one player has: names, ids, and whether the whole list could be read
local function ReadAll(unit)
    local names, ids, whole = {}, {}, not Compat.AurasLocked()
    for i = 1, whole and 60 or 0 do
        local a, refused = Compat.AuraEntry(unit, i, "HELPFUL")
        if not a then if refused then whole = false end break end
        if a.locked then whole = false
        else
            names[a.name] = true
            if a.spellId then ids[a.spellId] = true end
        end
    end
    return names, ids, whole
end

local function Has(unit, b, names, ids, whole)
    for _, n in ipairs(b.names) do if names[n] then return true end end
    for _, id in ipairs(b.ids) do if ids[id] then return true end end
    if whole then return false end
    return Compat.HasBuff(unit, b.names, b.ids) -- asks one by one; nil = the game won't say
end

local function Columns(units)
    local sw = CUI.MissingDB and CUI.MissingDB() or {}
    local here, cols = {}, {}
    for _, u in ipairs(units) do
        local c = CUI.Roles.Class(u)
        if c and Flag(UnitIsConnected(u)) then here[c] = true end
    end
    for _, b in ipairs(CUI.GroupBuffs or {}) do
        local cast = false
        for c in pairs(b.casters) do if here[c] then cast = true end end
        if sw[b.key] and cast then
            local info = Compat.BUFFS[b.key]
            cols[#cols + 1] = { key = b.key, label = b.label, needs = b.needs, names = info.names, ids = info.ids,
                icon = GetSpellTexture and GetSpellTexture(b.icon) or "Interface\\Icons\\INV_Misc_QuestionMark" }
        end
    end
    if sw.food ~= false then cols[#cols + 1] = FLASK; cols[#cols + 1] = FOOD end
    return cols
end

local function Collect()
    local units = CUI.GroupUnits()
    -- in a party the list starts with you; a raid keeps the raid's own order (group by group)
    local cols, list = Columns(units), {}
    for i, u in ipairs(units) do
        local name = Plain((UnitName(u)))
        if name then
            local e = { unit = u, name = name, class = CUI.Roles.Class(u), at = i, group = 1, has = {}, missing = {}, elixirs = {} }
            if IsInRaid() and GetRaidRosterInfo then
                local _, _, g = GetRaidRosterInfo(i)
                e.group = Plain(g) or 1
            end
            e.role = CUI.Roles.Get(u)
            e.state = Answer(u, name)
            if not Flag(UnitIsConnected(u)) then e.away = "offline"
            elseif Flag(UnitIsDeadOrGhost(u)) then e.away = "dead"
            elseif not Flag(UnitIsVisible(u)) then e.away = "far away" end
            if not e.away then
                local names, ids, whole = ReadAll(u)
                for n in pairs(Elixirs()) do if names[n] then e.elixirs[#e.elixirs + 1] = n end end
                table.sort(e.elixirs)
                for _, c in ipairs(cols) do
                    if not c.needs or c.needs[e.class or ""] then
                        local has = Has(u, c, names, ids, whole)
                        if has == nil then has = "?" end
                        if c == FLASK and has == false and #e.elixirs > 0 then has = #e.elixirs end
                        e.has[c.key] = has
                        if has == false then e.missing[#e.missing + 1] = c.label end
                    end
                end
            end
            e.problem = e.away or #e.missing > 0 or e.state == "notready" or e.state == "afk" or (checking and e.state ~= "ready")
            list[#list + 1] = e
        end
    end
    table.sort(list, function(a, b)
        if a.group ~= b.group then return a.group < b.group end
        return a.at < b.at
    end)
    return list, cols
end
RC.Collect = Collect

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------
local ROW, NAME_W, COL_W, TOP, PER = 18, 132, 26, 74, 20
local ART = { ready = "Interface\\RaidFrame\\ReadyCheck-Ready", notready = "Interface\\RaidFrame\\ReadyCheck-NotReady",
    waiting = "Interface\\RaidFrame\\ReadyCheck-Waiting", afk = "Interface\\RaidFrame\\ReadyCheck-NotReady" }
local WORD = { ready = "Ready", notready = "Not ready", waiting = "No answer yet", afk = "Did not answer" }
local RED, GREY = { 1, 0.36, 0.3 }, { 0.62, 0.65, 0.7 }
local frame, rows, heads = nil, {}, {}

local function CanCheck()
    return IsInGroup() and (Flag(UnitIsGroupLeader("player")) or Flag(UnitIsGroupAssistant("player")))
end

local function Build()
    if frame then return frame end
    frame = CreateFrame("Frame", "CysReadyCheckFrame", UIParent)
    frame:SetSize(280, 200)
    frame:SetFrameStrata("MEDIUM")
    frame:SetFrameLevel(40)
    frame:EnableMouse(true)
    W.Texture(frame, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.96 }):SetAllPoints()
    W.Border(frame, 1, T.border, "BORDER")
    local bar = CreateFrame("Frame", nil, frame)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", -1, -1)
    bar:SetHeight(26)
    W.Texture(bar, "BACKGROUND", T.header):SetAllPoints()
    frame.title = W.Text(bar, 13, T.accent)
    frame.title:SetPoint("LEFT", 10, 0)
    frame.count = W.Text(bar, 12, T.text, "RIGHT")
    frame.count:SetPoint("RIGHT", -30, 0)
    local x = CreateFrame("Button", nil, bar)
    x:SetSize(18, 18)
    x:SetPoint("RIGHT", -6, 0)
    W.CloseGlyph(x, T.desc, true)
    x:SetScript("OnClick", function() frame:Hide() end)
    frame.cysHide = { x } -- inside CysUI Home
    frame.dd = W.Dropdown(frame, 124, { { "all", "Everyone" }, { "problems", "Only problems" } },
        function() return DB().show end, function(v) DB().show = v; RC.Paint() end)
    frame.dd:SetPoint("TOPLEFT", 8, -33)
    frame.again = W.Button(frame, 90, 22, "Ready check")
    frame.again:SetPoint("TOPRIGHT", -8, -33)
    frame.again:SetScript("OnClick", function()
        local go = (C_PartyInfo and C_PartyInfo.DoReadyCheck) or DoReadyCheck
        if go and CanCheck() then go() end
    end)
    frame.none = W.Text(frame, 12, T.green, "CENTER")
    frame.none:SetPoint("TOP", 0, -TOP - 2)
    frame.none:SetText("Everybody has everything")
    frame.foot = W.Text(frame, 12, GREY)
    frame.foot:SetPoint("BOTTOMLEFT", 10, 8)
    frame.foot:SetJustifyH("LEFT")
    frame.foot:SetSpacing(2)
    frame:Hide()
    tinsert(UISpecialFrames, "CysReadyCheckFrame")
    CUI:RegisterMovable(frame, "readycheck", "Ready Check Window", { point = "CENTER", x = -430, y = 80, scalable = false })
    CUI:MakeDragHandle(bar, "readycheck")
    return frame
end

local function RowEnter(r)
    r.hl:Show()
    local e = r.e
    if not e then return end
    GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
    local c = e.class and RAID_CLASS_COLORS[e.class]
    GameTooltip:SetText(e.name, c and c.r or 1, c and c.g or 1, c and c.b or 1)
    if e.state then GameTooltip:AddLine(WORD[e.state] or "", 1, 1, 1) end
    if e.away then GameTooltip:AddLine("Can't be looked at: " .. e.away, GREY[1], GREY[2], GREY[3]) end
    if #e.missing > 0 then GameTooltip:AddLine("Missing: " .. table.concat(e.missing, ", "), RED[1], RED[2], RED[3], true) end
    if #e.elixirs > 0 then GameTooltip:AddLine("Elixirs: " .. table.concat(e.elixirs, ", "), 1, 1, 1, true) end
    for _, v in pairs(e.has) do
        if v == "?" then GameTooltip:AddLine("? = the game keeps this buff hidden right now", GREY[1], GREY[2], GREY[3], true) break end
    end
    GameTooltip:Show()
end

local function Row(i)
    local r = rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, frame)
    r:SetHeight(ROW)
    r:EnableMouse(true)
    r.hl = W.Texture(r, "BACKGROUND", { 1, 1, 1, 0.06 })
    r.hl:SetAllPoints()
    r.hl:Hide()
    r.state = r:CreateTexture(nil, "ARTWORK")
    r.state:SetSize(14, 14)
    r.state:SetPoint("LEFT", 2, 0)
    r.name = W.Text(r, 12, T.text)
    r.name:SetPoint("LEFT", 20, 0)
    r.name:SetWidth(NAME_W - 24)
    r.name:SetWordWrap(false)
    r.away = W.Text(r, 11, GREY)
    r.away:SetPoint("LEFT", NAME_W, 0)
    r.cells = {}
    r:SetScript("OnEnter", RowEnter)
    r:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
    rows[i] = r
    return r
end

local function Cell(r, i)
    local c = r.cells[i]
    if c then return c end
    c = CreateFrame("Frame", nil, r)
    c:SetSize(COL_W, ROW)
    c:SetPoint("LEFT", NAME_W + (i - 1) * COL_W, 0)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(14, 14)
    c.icon:SetPoint("CENTER")
    c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    c.x = W.Glyph(c, "close", 8, RED, 2)
    c.x:SetPoint("CENTER")
    c.text = W.Text(c, 12, T.text, "CENTER")
    c.text:SetPoint("CENTER")
    r.cells[i] = c
    return c
end

--------------------------------------------------------------------------------
-- Your own consumables: what you carry, like the Consumable Bar, that is missing or about to run out. Click = use it.
-- The buttons are secure, so the frame they are in would lock the window (and CysUI Home around it) in a fight:
-- the strip is taken off the window the moment a fight starts and put back with the next painting.
--------------------------------------------------------------------------------
local SIZE, STEP, CELL_H = 30, 44, 46
local strip, slots = nil, {}
local listed = {}    -- [category] = true: shown since the window opened. It keeps its place (with a check) once it is up
local only = false   -- the window shows nothing but your consumables

local function Mine() -- the list to show, and how many still want a click
    local list, need = {}, 0
    if DB().mine == "off" or not (CUI.ConsumeBar and CUI.ConsumeBar.Status) then return list, need end
    for _, e in ipairs(CUI.ConsumeBar.Status(DB().soon * 60)) do
        local wants = e.state ~= "up" and e.pickId ~= nil
        if wants then need = need + 1; listed[e.key] = true end
        if listed[e.key] then list[#list + 1] = e end
    end
    return list, need
end

local function SlotEnter(b)
    W.SetBorder(b.edges, T.glow)
    local e = b.e
    if not e then return end
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    local bag, slot
    if e.pickId then bag, slot = CUI.ConsumeBar.FindInBags(e.pickId) end
    if bag and slot then GameTooltip:SetBagItem(bag, slot) else GameTooltip:SetText(e.cat.label, 1, 1, 1) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(e.cat.label, T.accent[1], T.accent[2], T.accent[3])
    if e.state == "missing" then GameTooltip:AddLine("Missing", RED[1], RED[2], RED[3])
    elseif e.state == "?" then GameTooltip:AddLine("The game keeps this buff hidden right now", GREY[1], GREY[2], GREY[3], true)
    elseif e.left then GameTooltip:AddLine(CUI.ConsumeBar.TimeText(e.left) .. " left", 1, 1, 1)
    else GameTooltip:AddLine("Up", T.green[1], T.green[2], T.green[3]) end
    if e.pickId then GameTooltip:AddLine("Left-click: use it", GREY[1], GREY[2], GREY[3]) end
    GameTooltip:AddLine("Right-click: choose the item", GREY[1], GREY[2], GREY[3])
    GameTooltip:Show()
end

local function Slot(i)
    local b = slots[i]
    if b then return b end
    b = CreateFrame("Button", "CysReadyConsumable" .. i, strip, "SecureActionButtonTemplate")
    b:RegisterForClicks("AnyUp")
    b:SetAttribute("useOnKeyDown", false)
    b:SetSize(SIZE, SIZE)
    W.Texture(b, "BACKGROUND", T.field):SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.edges = W.Border(b, 1, T.line, "OVERLAY")
    b.count = b:CreateFontString(nil, "OVERLAY")
    b.count:SetFont(Compat.Font(), Compat.FontSize(10), "OUTLINE")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b.done = b:CreateTexture(nil, "OVERLAY")
    b.done:SetSize(16, 16)
    b.done:SetPoint("CENTER")
    b.done:SetTexture(ART.ready)
    b.text = W.Text(b, 10, T.text, "CENTER")
    b.text:SetPoint("TOP", b, "BOTTOM", 0, -2)
    b:SetScript("OnEnter", SlotEnter)
    b:SetScript("OnLeave", function(self) W.SetBorder(self.edges, self.wants and T.glow or T.line); GameTooltip:Hide() end)
    b:HookScript("OnClick", function(self, mouse)
        if mouse == "RightButton" and self.cat then CUI.ConsumeBar.ToggleMenu(self) end
    end)
    slots[i] = b
    return b
end

local function DropStrip()
    if not strip or InCombatLockdown() then return end
    strip:Hide()
    strip:ClearAllPoints()
    strip:SetParent(UIParent)
end

-- draws the strip at y inside the window; returns its height (0 = nothing to show)
local function PaintStrip(list, width, y)
    if InCombatLockdown() then return 0 end
    if #list == 0 then DropStrip() return 0 end
    if not strip then
        strip = CreateFrame("Frame", "CysReadyConsumables", UIParent)
        strip.line = W.Texture(strip, "ARTWORK", T.line)
        strip.line:SetHeight(1)
        strip.line:SetPoint("TOPLEFT")
        strip.line:SetPoint("TOPRIGHT")
        strip.head = W.Text(strip, 12, T.accent)
        strip.head:SetPoint("TOPLEFT", 0, -7)
        strip.head:SetText("Your consumables")
    end
    strip:SetParent(frame)
    strip:SetFrameStrata(frame:GetFrameStrata())
    strip:SetFrameLevel(frame:GetFrameLevel() + 3)
    strip:ClearAllPoints()
    strip:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -y)
    strip.line:SetShown(not only)
    strip.head:SetShown(not only)
    local top = only and 2 or 26
    local per = max(1, floor((width - 20) / STEP))
    for i, e in ipairs(list) do
        local b = Slot(i)
        b.e, b.cat, b.pickItem = e, e.cat, e.pickItem
        b.wants = e.state ~= "up" and e.pickId ~= nil
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", ((i - 1) % per) * STEP + (STEP - SIZE) / 2, -top - floor((i - 1) / per) * CELL_H)
        b:SetAttribute("*type1", e.pickId and "macro" or nil)
        b:SetAttribute("*macrotext1", e.pickId and CUI.ConsumeBar.Macro(e.pickId, e.cat) or nil)
        b.icon:SetTexture(e.icon)
        b.icon:SetAlpha(b.wants and 1 or 0.35)
        b.count:SetText(e.count > 0 and tostring(e.count) or "")
        b.done:SetShown(e.state == "up")
        local c = e.state == "missing" and RED or e.state == "soon" and T.accent or GREY
        b.text:SetText(e.state == "missing" and "Missing" or e.state == "?" and "?" or e.left and CUI.ConsumeBar.TimeText(e.left)
            .. (e.left < 60 and "s" or "") or "")
        b.text:SetTextColor(c[1], c[2], c[3])
        W.SetBorder(b.edges, (b.wants or b:IsMouseOver()) and T.glow or T.line)
        b:Show()
    end
    for i = #list + 1, #slots do slots[i]:Hide(); slots[i].e = nil end
    local h = top + ceil(#list / per) * CELL_H + 2
    strip:SetSize(width - 20, h)
    strip:Show()
    return h
end

local CloseLater, closing

-- the small window: only your consumables, for a ready check you don't lead
local function PaintOnly(list, need)
    frame.title:SetText("Your consumables")
    frame.count:SetText("")
    frame.dd:Hide(); frame.again:Hide(); frame.none:Hide()
    frame.foot:SetText("")
    for _, t in ipairs(heads) do t:Hide() end
    for _, r in ipairs(rows) do r:Hide(); r.e = nil end
    local width = max(190, min(#list, 6) * STEP + 20)
    frame:SetSize(width, 34 + max(PaintStrip(list, width, 32), 10))
    if need == 0 and not closing then closing = true; CloseLater(3) end
end

local function Paint()
    if not (frame and frame:IsShown()) then return end
    local mine, need = Mine()
    RC.need = need
    if only then return PaintOnly(mine, need) end
    frame.dd:Show()
    local all, cols = Collect()
    local list, lack, ready = {}, {}, 0
    local problems = DB().show == "problems"
    for _, e in ipairs(all) do
        if e.state == "ready" then ready = ready + 1 end
        for _, m in ipairs(e.missing) do lack[m] = (lack[m] or 0) + 1 end
        if not problems or e.problem then list[#list + 1] = e end
    end
    RC.allReady = #all > 0 and ready == #all
    local asked = next(answers) ~= nil
    frame.title:SetText(asked and "Ready check" or "Group check")
    frame.count:SetText(asked and (ready .. " / " .. #all .. " ready") or (#all .. " players"))
    frame.dd:Refresh()
    frame.again:SetShown(CanCheck() and true or false)

    local sides = #list > PER and 2 or 1
    local per = sides == 2 and max(PER, ceil(#list / 2)) or #list
    local sideW = NAME_W + #cols * COL_W + 6
    local width = max(sides * sideW + 14, 250)
    -- the buffs' icons over their columns
    local h = 0
    for s = 1, sides do
        for i, c in ipairs(cols) do
            h = h + 1
            local t = heads[h]
            if not t then
                t = CreateFrame("Frame", nil, frame)
                t:SetSize(16, 16)
                t.icon = t:CreateTexture(nil, "ARTWORK")
                t.icon:SetAllPoints()
                t.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                t:EnableMouse(true)
                t:SetScript("OnEnter", function(self)
                    GameTooltip:SetOwner(self, "ANCHOR_TOP")
                    GameTooltip:SetText(self.label, 1, 0.82, 0)
                    if self.label == FLASK.label then GameTooltip:AddLine("A number = that many elixirs instead", 1, 1, 1) end
                    GameTooltip:Show()
                end)
                t:SetScript("OnLeave", function() GameTooltip:Hide() end)
                heads[h] = t
            end
            t.label = c.label
            t.icon:SetTexture(c.icon)
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", 8 + (s - 1) * sideW + NAME_W + (i - 1) * COL_W + (COL_W - 16) / 2, -61)
            t:SetShown(#list > 0)
        end
    end
    for i = h + 1, #heads do heads[i]:Hide() end
    local top = TOP + 8

    for i, e in ipairs(list) do
        local r = Row(i)
        local side = floor((i - 1) / max(per, 1))
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 8 + side * sideW, -top - ((i - 1) % per) * ROW)
        r:SetWidth(sideW - 6)
        r.e = e
        r.state:SetTexture(e.state and ART[e.state] or nil)
        r.state:SetShown(e.state ~= nil)
        r.name:SetText(e.name)
        local c = e.class and RAID_CLASS_COLORS[e.class]
        if c and not e.away then r.name:SetTextColor(c.r, c.g, c.b) else r.name:SetTextColor(GREY[1], GREY[2], GREY[3]) end
        r.away:SetText(e.away or "")
        for k = 1, max(#cols, #r.cells) do
            local cell = Cell(r, k)
            local col = cols[k]
            local v = col and not e.away and e.has[col.key]
            if v == nil or not col or e.away then
                cell:Hide()
            else
                cell:Show()
                cell.icon:SetShown(v == true)
                if v == true then cell.icon:SetTexture(col.icon) end
                cell.x:SetShown(v == false)
                cell.text:SetText(type(v) == "number" and tostring(v) or v == "?" and "?" or "")
                local tc = v == "?" and GREY or T.text
                cell.text:SetTextColor(tc[1], tc[2], tc[3])
            end
        end
        r:Show()
    end
    for i = #list + 1, #rows do rows[i]:Hide(); rows[i].e = nil end
    frame.none:SetShown(#list == 0)

    local parts = {}
    for _, c in ipairs(cols) do if lack[c.label] then parts[#parts + 1] = c.label .. " " .. lack[c.label] end end
    frame.foot:SetWidth(width - 20)
    frame.foot:SetText(#parts > 0 and ("Missing: " .. table.concat(parts, ", ")) or "")
    local footH = #parts > 0 and (frame.foot:GetStringHeight() or 12) + 12 or 6
    local bodyH = top + max(#list > 0 and per or 1, 1) * ROW + 4
    frame:SetSize(width, bodyH + PaintStrip(mine, width, bodyH + 2) + footH)
end
Paint = Compat.Guard("Ready check window", Paint)
RC.Paint = Paint

--------------------------------------------------------------------------------
-- When
--------------------------------------------------------------------------------
local pending = false
local function Soon()
    if pending or not (frame and frame:IsShown()) then return end
    pending = true
    C_Timer.After(0.4, function() pending = false; Paint() end)
end

local round = 0 -- a newer check, or opening it by hand, cancels an older "close later"
local ticker
function RC.Open(small)
    if InCombatLockdown() then return end
    round = round + 1
    only, closing = small == true, false
    wipe(listed)
    Build()
    frame:Show()
    Paint()
    -- the time left on your buffs counts down
    ticker = ticker or C_Timer.NewTicker(3, function()
        if not frame:IsShown() then ticker:Cancel(); ticker = nil elseif not InCombatLockdown() then Soon() end
    end)
end

function CloseLater(wait)
    round = round + 1
    local mine = round
    local function Try()
        if mine ~= round or not frame then return end
        if frame:IsMouseOver() then C_Timer.After(2, Try) else frame:Hide() end
    end
    C_Timer.After(wait, Try)
end

local ev
local function Enable()
    if ev then return end
    DB()
    ev = CreateFrame("Frame")
    for _, e in ipairs({ "READY_CHECK", "READY_CHECK_CONFIRM", "READY_CHECK_FINISHED", "PLAYER_REGEN_DISABLED",
                         "UNIT_AURA", "GROUP_ROSTER_UPDATE", "UNIT_CONNECTION" }) do
        pcall(ev.RegisterEvent, ev, e)
    end
    ev:SetScript("OnEvent", function(_, event, a1, a2)
        if event == "UNIT_AURA" or event == "UNIT_CONNECTION" then
            Soon()
        elseif event == "READY_CHECK" then
            wipe(answers)
            checking = true
            local who = DB().who
            if who == "all" or (who == "lead" and CanCheck()) then RC.Open()
            elseif frame and frame:IsShown() and not only then Paint()
            elseif DB().mine == "check" and not InCombatLockdown() then
                wipe(listed)
                local _, need = Mine()
                if need > 0 then RC.Open(true) end
            end
        elseif event == "READY_CHECK_CONFIRM" then
            local name = type(Plain(a1)) == "string" and Plain((UnitName(a1)))
            if name then answers[name] = Flag(a2) and "ready" or "notready" end
            Soon()
        elseif event == "READY_CHECK_FINISHED" then
            for n, st in pairs(answers) do if st == "waiting" then answers[n] = "afk" end end
            checking = false
            if frame and frame:IsShown() then
                Paint()
                if not closing then CloseLater(RC.allReady and not only and (RC.need or 0) == 0 and 6 or 25) end -- time to read who is missing what
            end
        elseif event == "GROUP_ROSTER_UPDATE" then
            if not IsInGroup() then wipe(answers); checking = false end
            Soon()
        elseif event == "PLAYER_REGEN_DISABLED" then
            checking = false
            wipe(answers)
            DropStrip()
            if frame then frame:Hide() end
        end
    end)
end

SLASH_CYSREADY1 = "/cysready"
SlashCmdList.CYSREADY = function()
    if not ev then CUI:Print("The Ready Check Window is switched off (/cui > Settings > Modules).") return end
    if InCombatLockdown() then CUI:Print("Not during a fight.") return end
    if frame and frame:IsShown() and not only then frame:Hide() else RC.Open() end
end

CUI:RegisterModule({
    key = "readycheck",
    name = "Ready Check Window",
    addon = "CysUI",
    desc = "On a ready check, one row per player: ready or not, group buffs, flask or elixirs, and buff food. Your own missing consumables are listed below it, click one to use it. For the leader and assistants, or everyone. /cysready opens it any time.",
    onEnable = Enable,
    open = function() CUI:OpenConfig("Warnings") end,
})
