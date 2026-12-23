--------------------------------------------------------------------------------
-- Cys's UI - Click-Casting
--
-- Bind mouse buttons (with Shift / Ctrl / Alt) on Cys's unit frames to spells, macros or Target. Click a party
-- member's frame with Shift + right button and your heal lands on them, no targeting needed.
--
-- How: every Cys unit frame is a secure unit button. Out of combat we write the binding into the frame's own
-- attributes (shift-type2 = "spell", shift-spell2 = "Healing Wave"); the game then casts it on that frame's unit.
-- Frames are found through the ClickCastFrames table (the same one Clique uses), so raid frames that appear later
-- are picked up too. Bindings are saved per character. Changes made during a fight wait until it ends.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local CC = {}
CUI.ClickCast = CC

local BUTTONS = { "Left", "Right", "Middle", "Button 4", "Button 5" }
local MOUSE = { LeftButton = 1, RightButton = 2, MiddleButton = 3, Button4 = 4, Button5 = 5 }

local function DB()
    CysUICharDB = CysUICharDB or {}
    local db = CysUICharDB.clickcast
    if type(db) ~= "table" then
        db = { binds = {}, down = false }
        CysUICharDB.clickcast = db
    end
    db.binds = db.binds or {}
    -- older saves: "this exact rank" (max = false) becomes the rank number it stood for
    for _, b in ipairs(db.binds) do
        if b.kind == "spell" and b.max == false and b.rank == nil and b.id then
            local s = C_Spell and C_Spell.GetSpellSubtext and C_Spell.GetSpellSubtext(b.id)
            if (not s or s == "") and GetSpellSubtext then s = GetSpellSubtext(b.id) end
            b.rank = tonumber((s or ""):match("(%d+)"))
        end
        b.max = nil
    end
    -- the game's two built-in clicks, as fixed rows at the top: give them another click to free left / right
    if not db.defaults then
        db.defaults = true
        table.insert(db.binds, 1, { kind = "menu", btn = 2, mods = "", fixed = true })
        table.insert(db.binds, 1, { kind = "target", btn = 1, mods = "", fixed = true })
    end
    return db
end

-- Clique does the same job: if it is running, we stay out of its way
local function CliqueLoaded()
    local f = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    return f and f("Clique") and true or false
end

-- "alt-ctrl-shift-" in the order the game builds it
local function ModsNow()
    local m = ""
    if IsAltKeyDown() then m = m .. "alt-" end
    if IsControlKeyDown() then m = m .. "ctrl-" end
    if IsShiftKeyDown() then m = m .. "shift-" end
    return m
end

local function ComboText(b)
    local t = {}
    if b.mods:find("alt%-") then t[#t + 1] = "Alt" end
    if b.mods:find("ctrl%-") then t[#t + 1] = "Ctrl" end
    if b.mods:find("shift%-") then t[#t + 1] = "Shift" end
    t[#t + 1] = (BUTTONS[b.btn] or "?") .. (b.btn <= 3 and " click" or "")
    return table.concat(t, " + ")
end

local function SpellName(id)
    local n = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    if not n and GetSpellInfo then n = GetSpellInfo(id) end
    return n
end

local function SpellRank(id)
    local s = C_Spell and C_Spell.GetSpellSubtext and C_Spell.GetSpellSubtext(id)
    if (not s or s == "") and GetSpellSubtext then s = GetSpellSubtext(id) end
    return s ~= "" and s or nil
end

local function SpellIcon(id)
    return (C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)) or (GetSpellTexture and GetSpellTexture(id))
end

-- "Rank %d" in the game's own language
local RANK_FMT = (type(_G.RANK) == "string" and _G.RANK ~= "" and _G.RANK or "Rank") .. " %d"

-- the highest rank of a spell you know (0 = the spell has no ranks), read from the spellbook
local function TopRank(b)
    local name = b.name or SpellName(b.id)
    local top = 0
    if name and C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and Enum and Enum.SpellBookSpellBank then
        local bank = Enum.SpellBookSpellBank.Player
        local SPELL = Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
        for s = 1, C_SpellBook.GetNumSpellBookSkillLines() do
            local line = C_SpellBook.GetSpellBookSkillLineInfo(s)
            if line then
                for i = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
                    local ok, info = pcall(C_SpellBook.GetSpellBookItemInfo, i, bank)
                    if ok and info and info.name == name and (not SPELL or info.itemType == SPELL) then
                        local r = tonumber((info.subName or ""):match("(%d+)")) or 0
                        if r > top then top = r end
                    end
                end
            end
        end
    end
    if top == 0 and b.id then top = tonumber((SpellRank(b.id) or ""):match("(%d+)")) or 0 end
    return top
end

-- what the game is told to cast: "Healing Wave" (highest rank) or "Healing Wave(Rank 3)"
local function CastName(b)
    local spell = b.name or SpellName(b.id)
    if spell and b.rank then spell = spell .. "(" .. RANK_FMT:format(b.rank) .. ")" end
    return spell
end

--------------------------------------------------------------------------------
-- Writing the bindings into the frames
--------------------------------------------------------------------------------
local pending = false
local frames -- the ClickCastFrames table

-- attribute name -> value for one binding (nil when the binding sets nothing)
--
-- How a click reaches us on Forever: the game first reads the plain click's type. On a modified click with
-- nothing there it falls back to target / menu and, with no click binding of its own for that, stops. So every
-- modified click gets a harmless placeholder; then the game swaps the button for one of our made-up names
-- (helpbutton on units you can help, harmbutton on enemies) and reads the real action from that.
local function AttrsFor(b, out)
    local sfx = tostring(b.btn)
    local plain = b.mods == "" and b.btn <= 2 -- the game's own left / right clicks
    local nav = b.kind == "target" or b.kind == "menu"
    -- target on plain left / menu on plain right: that is what the game does already
    if nav and plain and ((b.kind == "target" and b.btn == 1) or (b.kind == "menu" and b.btn == 2)) then return end
    local alias = (nav and "cys" .. b.kind or "cyshelp") .. sfx
    local key = "-" .. alias
    out[b.mods .. "helpbutton" .. sfx] = alias
    if nav then out[b.mods .. "harmbutton" .. sfx] = alias end -- target / menu work on enemies too
    if not plain and out[b.mods .. "type" .. sfx] == nil then
        if b.kind == "target" then
            -- neutral units (neither friend nor foe) get no swap: target them with a one-line macro
            out[b.mods .. "type" .. sfx] = "macro"
            out[b.mods .. "macrotext" .. sfx] = "/target [@mouseover]"
        else
            out[b.mods .. "type" .. sfx] = "spell"
        end
    end
    local resLines = b.kind == "spell" and b.id and b.btn == 1 and CUI.ClickRes and CUI.ClickRes.ResLines
        and CUI.ClickRes.ResLines()
    if resLines then
        -- a left-click heal with Click to Res on: a dead friend gets your res instead (a heal can't land on
        -- them anyway), anyone alive gets the heal. The game checks "dead" at the moment you click.
        out[b.mods .. "type" .. key] = "macro"
        out[b.mods .. "macrotext" .. key] = resLines .. "/cast [@mouseover] " .. (CastName(b) or "")
    elseif b.kind == "spell" and b.id then
        -- by name, never by spell ID: an ID can point at rank 1 whatever rank you picked
        out[b.mods .. "type" .. key] = "spell"
        out[b.mods .. "spell" .. key] = CastName(b) or b.id
    elseif b.kind == "macro" and b.macro then
        out[b.mods .. "type" .. key] = "macro"
        out[b.mods .. "macro" .. key] = b.macro
    elseif b.kind == "target" then
        out[b.mods .. "type" .. key] = "target"
    elseif b.kind == "menu" then
        out[b.mods .. "type" .. key] = "togglemenu"
    end
end

local function Wanted()
    local out = {}
    if not CUI:IsModuleEnabled("clickcast") or CliqueLoaded() then return out, false end
    local any = false
    for _, b in ipairs(DB().binds) do
        if b.btn then AttrsFor(b, out); any = true end
    end
    return out, any
end

local function ApplyFrame(f, want, any)
    if type(f) ~= "table" or not f.SetAttribute or (f.IsForbidden and f:IsForbidden()) then return end
    local had = f.cysCC
    if had then for name in pairs(had) do f:SetAttribute(name, nil) end end
    local set = {}
    for name, v in pairs(want) do f:SetAttribute(name, v); set[name] = true end
    f.cysCC = set
    if f.RegisterForClicks then
        if any then
            -- one press, one cast: the frames used to listen to both the press and the release
            f:RegisterForClicks(DB().down and "AnyDown" or "AnyUp")
            f.cysCCClicks = true
        elseif f.cysCCClicks then
            f:RegisterForClicks("AnyUp", "AnyDown")
            f.cysCCClicks = nil
        end
    end
end

function CC.Apply()
    if InCombatLockdown() then pending = true; return end
    pending = false
    if not frames then return end
    local want, any = Wanted()
    for f, v in pairs(frames) do if v then pcall(ApplyFrame, f, want, any) end end
    if CC.Repaint then CC.Repaint() end
end

local function Watch()
    _G.ClickCastFrames = _G.ClickCastFrames or {}
    frames = _G.ClickCastFrames
    if getmetatable(frames) then return end -- someone else (Clique) already manages it
    setmetatable(frames, { __newindex = function(t, f, v)
        rawset(t, f, v)
        -- a frame made later (raid members): set it up once its own setup has finished
        C_Timer.After(0, function()
            if InCombatLockdown() then pending = true return end
            local want, any = Wanted()
            pcall(ApplyFrame, f, want, any)
        end)
    end })
end

function CC.Enable()
    Watch()
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_REGEN_ENABLED")
    ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    ev:RegisterEvent("SPELLS_CHANGED")
    ev:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_ENABLED" then
            if pending then CC.Apply() end
        elseif event == "SPELLS_CHANGED" then
            -- a new rank learned: the rank lists and "highest rank" casts pick it up
            if not InCombatLockdown() then CC.Apply() else pending = true end
        else
            CC.Apply()
        end
    end)
    CC.Apply()
    if CC.AttachIfLoaded then CC.AttachIfLoaded() end
end

CUI:RegisterModule({
    key = "clickcast",
    name = "Click-Casting",
    addon = "CysUI",
    desc = "Click Cys's unit frames with a mouse button (plus Shift, Ctrl or Alt) to cast a spell or macro on that unit.",
    onEnable = CC.Enable,
    open = function() CUI:OpenConfig("Click-Casting") end,
})

--------------------------------------------------------------------------------
-- Changing the bindings
--------------------------------------------------------------------------------
local MOD_ORDER = { [""] = 0, ["shift-"] = 1, ["ctrl-"] = 2, ["alt-"] = 3, ["ctrl-shift-"] = 4,
    ["alt-shift-"] = 5, ["alt-ctrl-"] = 6, ["alt-ctrl-shift-"] = 7 }
local BASIC = { "", "shift-", "ctrl-", "alt-" }

local status, undo -- the line on top of the list, and the list as it was before the last change

local function BindName(b)
    if b.kind == "spell" then
        return (b.name or SpellName(b.id) or "Spell") .. (b.rank and (" " .. RANK_FMT:format(b.rank)) or "")
    elseif b.kind == "macro" then return b.macro or "Macro"
    elseif b.kind == "menu" then return "The menu" end
    return "Target"
end

local function Remember()
    undo = {}
    for i, b in ipairs(DB().binds) do
        undo[i] = {}
        for k, v in pairs(b) do undo[i][k] = v end
    end
end

function CC.Undo()
    if not undo then return end
    DB().binds, undo = undo, nil
    status = "Undone."
    CC.Apply()
    CC.Repaint()
end

local function At(btn, mods, except)
    for _, b in ipairs(DB().binds) do
        if b ~= except and b.btn == btn and b.mods == mods then return b end
    end
end

-- Puts a binding (a new one, or one from the list) on a click. What was there: a moved binding changes places with it;
-- a new one replaces it, except Target and the menu, which go to the next free click of the same button.
function CC.Put(b, btn, mods)
    Remember()
    local binds, listed = DB().binds, false
    for _, o in ipairs(binds) do if o == b then listed = true end end
    if b.btn == btn and b.mods == mods then undo = nil return end
    local text = BindName(b) .. ": " .. ComboText({ btn = btn, mods = mods }) .. "."
    local old = At(btn, mods, b)
    while old do -- a list from an older version can hold two on one click
        if listed and b.btn and not At(b.btn, b.mods, b) then
            old.btn, old.mods = b.btn, b.mods
            text = text .. " " .. BindName(old) .. " moved to " .. ComboText(old) .. "."
        elseif old.fixed then
            old.btn = nil
            for i = 2, #BASIC do
                if not At(btn, BASIC[i], old) and BASIC[i] ~= mods then old.btn, old.mods = btn, BASIC[i] break end
            end
            text = text .. " " .. BindName(old) .. (old.btn and (" moved to " .. ComboText(old) .. ".") or " has no click now.")
        else
            for i, o in ipairs(binds) do if o == old then table.remove(binds, i) break end end
            text = text .. " " .. BindName(old) .. " is off."
        end
        -- never look at the one just moved again
        old = At(btn, mods, b)
    end
    if not listed then binds[#binds + 1] = b end
    b.btn, b.mods = btn, mods
    status = text
    CC.Apply()
    CC.Repaint()
end

local function Remove(b)
    Remember()
    for i, o in ipairs(DB().binds) do if o == b then table.remove(DB().binds, i) break end end
    status = BindName(b) .. " is off."
    CC.Apply()
    CC.Repaint()
end

local function Holding()
    local kind = GetCursorInfo and GetCursorInfo()
    return kind == "spell" or kind == "macro"
end

-- the spell or macro on the cursor, as a new binding (not in the list yet)
local function TakeCursor()
    local kind, a, _, d = GetCursorInfo()
    if kind == "spell" then
        local id = type(d) == "number" and d or nil
        if not id and type(a) == "number" and C_SpellBook and C_SpellBook.GetSpellBookItemInfo then
            local info = C_SpellBook.GetSpellBookItemInfo(a, Enum.SpellBookSpellBank.Player)
            id = info and info.spellID
        end
        if not id then return end
        ClearCursor()
        return { kind = "spell", mods = "", id = id, name = SpellName(id) }
    elseif kind == "macro" and a then
        local name = GetMacroInfo(a)
        if not name then return end
        ClearCursor()
        return { kind = "macro", mods = "", macro = name }
    end
end

local editors = {} -- every open list (settings page, spellbook panel) repaints after a change
CC.Repaint = function() for _, f in ipairs(editors) do f() end end

--------------------------------------------------------------------------------
-- The list: one line for every click, grouped by mouse button. Used on the settings page and beside the spellbook.
--------------------------------------------------------------------------------
local ROW_H, HEAD_H = 24, 24

local function ModText(mods)
    local t = {}
    if mods:find("alt%-") then t[#t + 1] = "Alt" end
    if mods:find("ctrl%-") then t[#t + 1] = "Ctrl" end
    if mods:find("shift%-") then t[#t + 1] = "Shift" end
    return #t > 0 and table.concat(t, " + ") or "Plain"
end

-- every line to show: { head = text } or { btn, mods, b = binding or nil, dup }
local function Lines()
    local out, slots, loose = {}, {}, {}
    for i = 1, #BUTTONS do slots[i] = {} end
    for _, b in ipairs(DB().binds) do
        if b.btn and slots[b.btn] then
            local s = slots[b.btn]
            s[b.mods] = s[b.mods] or {}
            table.insert(s[b.mods], b)
        else
            loose[#loose + 1] = b
        end
    end
    for btn = 1, #BUTTONS do
        local s, order = slots[btn], {}
        if btn <= 3 or next(s) then
            for _, m in ipairs(BASIC) do s[m] = s[m] or {} end
        end
        for m in pairs(s) do order[#order + 1] = m end
        table.sort(order, function(a, c) return (MOD_ORDER[a] or 9) < (MOD_ORDER[c] or 9) end)
        if #order > 0 then out[#out + 1] = { head = BUTTONS[btn] .. (btn <= 3 and " click" or "") } end
        for _, m in ipairs(order) do
            if #s[m] == 0 then out[#out + 1] = { btn = btn, mods = m } end
            for _, b in ipairs(s[m]) do out[#out + 1] = { btn = btn, mods = m, b = b, dup = #s[m] > 1 } end
        end
    end
    if #loose > 0 then
        out[#out + 1] = { head = "No click yet" }
        for _, b in ipairs(loose) do out[#out + 1] = { b = b } end
    end
    return out
end

local function RowTip(row)
    local line = row.line
    local b = line and line.b
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if not b then
        GameTooltip:AddLine("Free", T.accent[1], T.accent[2], T.accent[3])
        GameTooltip:AddLine("Drag a spell or macro onto this line to put it on this click.", 1, 1, 1, true)
    elseif b.kind == "spell" and b.id then
        GameTooltip:SetSpellByID(b.id)
    elseif b.kind == "macro" then
        GameTooltip:AddLine("Macro: " .. tostring(b.macro), 1, 1, 1)
        GameTooltip:AddLine("Use [@mouseover] in it to aim at the frame you click.", 0.6, 0.6, 0.6, true)
    else
        GameTooltip:AddLine(b.kind == "menu" and "Opens the unit's right-click menu." or "Targets the unit you click.", 1, 1, 1)
    end
    GameTooltip:Show()
end

-- compact = beside the spellbook: no notes, and the button to bind straight from the book
local function BuildEditor(page, width, compact)
    local top = compact and -6 or -10
    local Rebuild

    if compact then
        local cap = W.Button(page, 150, 24, "Bind from spellbook")
        cap:SetPoint("TOPLEFT", 4, top)
        cap:SetScript("OnClick", function() CC.Capture(not CC.capturing) end)
        page.capture = cap
    end
    local back = W.Button(page, 54, 24, "Undo")
    back:SetPoint("TOPRIGHT", page, "TOPLEFT", width + 4, top)
    back:SetScript("OnClick", CC.Undo)

    local info = W.Text(page, 11, T.desc)
    if compact then info:SetPoint("TOPLEFT", 4, top - 30) else info:SetPoint("TOPLEFT", 4, top - 2) end
    info:SetWidth(compact and width or width - 64)
    info:SetHeight(28)
    info:SetJustifyV("TOP")

    local listTop = top - 62
    if not compact then listTop = top - 36 end
    local rows, heads = {}, {}

    local function Drop(row)
        local line = row.line
        if not (line and Holding()) then return false end
        local b = TakeCursor()
        if b and line.btn then CC.Put(b, line.btn, line.mods) end
        return true
    end

    local function MakeRow(i)
        local r = CreateFrame("Button", nil, page)
        r:SetSize(width, ROW_H - 2)
        r.bg = W.Texture(r, "BACKGROUND", T.field)
        r.bg:SetAllPoints()
        r.glow = W.Border(r, 1, T.glow, "BORDER")
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18)
        r.icon:SetPoint("LEFT", 104, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = W.Text(r, 12, T.text)
        r.name:SetPoint("LEFT", 128, 0)
        r.name:SetWidth(width - 128 - 142)
        r.name:SetWordWrap(false)
        r:RegisterForClicks("AnyUp")
        r:SetScript("OnReceiveDrag", Drop)
        r:SetScript("OnClick", Drop)
        r:SetScript("OnEnter", RowTip)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)

        -- which click it is; press it with another click to move the binding there
        r.combo = W.Button(r, 96, ROW_H - 2, "")
        r.combo:SetPoint("LEFT", 0, 0)
        r.combo:RegisterForClicks("AnyUp")
        r.combo:SetScript("OnReceiveDrag", function() Drop(r) end)
        r.combo:SetScript("OnClick", function(_, mouse)
            if Drop(r) then return end
            local b, n = r.line and r.line.b, MOUSE[mouse]
            if not (b and n) then return end
            if b.btn == n and b.mods == ModsNow() then
                status = BindName(b) .. " is on that click already. Press here with another button, or hold Shift, Ctrl or Alt."
                CC.Repaint()
            else
                CC.Put(b, n, ModsNow())
            end
        end)
        r.combo:HookScript("OnEnter", function(self)
            if not (r.line and r.line.b) then return RowTip(r) end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("Move it", T.accent[1], T.accent[2], T.accent[3])
            GameTooltip:AddLine("Press here with the click you want instead, holding Shift, Ctrl or Alt if you like.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        r.combo:HookScript("OnLeave", function() GameTooltip:Hide() end)

        -- spells: which rank to cast (Highest, or any rank you know)
        r.rankDD = W.Dropdown(r, 104, function()
            local b = r.line and r.line.b
            local opts = { { 0, "Highest rank" } }
            if b and b.kind == "spell" then
                for n = 1, math.max(TopRank(b), b.rank or 0) do opts[#opts + 1] = { n, RANK_FMT:format(n) } end
            end
            return opts
        end, function() return r.line and r.line.b and r.line.b.rank or 0 end, function(v)
            local b = r.line and r.line.b
            if not b then return end
            b.rank = (v and v > 0) and v or nil
            CC.Apply(); CC.Repaint()
        end)
        r.rankDD:SetPoint("RIGHT", -28, 0)

        -- Target and the menu: pick another click from a list, with what is on each now
        r.clickDD = W.Dropdown(r, 170, function()
            local opts, me = {}, r.line and r.line.b
            for n = 1, #BUTTONS do
                for _, m in ipairs(BASIC) do
                    local on = At(n, m, me)
                    opts[#opts + 1] = { m .. n, ComboText({ btn = n, mods = m }) .. (on and ("  |cFF808080" .. BindName(on) .. "|r") or "") }
                end
            end
            if me and me.btn and (MOD_ORDER[me.mods] or 9) > 3 then
                table.insert(opts, 1, { me.mods .. me.btn, ComboText(me) })
            end
            if me and not me.btn then table.insert(opts, 1, { "", "Pick a click" }) end
            return opts
        end, function()
            local b = r.line and r.line.b
            return b and b.btn and (b.mods .. b.btn) or ""
        end, function(v)
            local b = r.line and r.line.b
            local m, n = tostring(v or ""):match("^(.-)(%d)$")
            if b and n then CC.Put(b, tonumber(n), m) end
        end)
        r.clickDD:SetPoint("RIGHT", 0, 0)

        r.del = W.Button(r, 22, ROW_H - 2, "x")
        r.del:SetPoint("RIGHT", 0, 0)
        r.del:SetScript("OnClick", function() if r.line and r.line.b then Remove(r.line.b) end end)
        rows[i] = r
        return r
    end

    local downBox = W.Checkbox(page, "Cast when the mouse button goes down (faster)", function() return DB().down end,
        function(on) DB().down = on; CC.Apply() end)

    local notes
    function Rebuild()
        local held = Holding()
        local y, nr, nh, dups = listTop, 0, 0, false
        for _, line in ipairs(Lines()) do
            if line.head then
                nh = nh + 1
                local h = heads[nh] or W.Text(page, 11, T.accent)
                heads[nh] = h
                h:ClearAllPoints()
                h:SetPoint("TOPLEFT", 4, y - 7)
                h:SetText(line.head)
                h:Show()
                y = y - HEAD_H
            else
                nr = nr + 1
                local r = rows[nr] or MakeRow(nr)
                local b = line.b
                r.line = line
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", 4, y)
                r:Show()
                y = y - ROW_H
                if line.dup then dups = true end
                local combo = line.btn and ModText(line.mods) or "Set click"
                r.combo:SetLabel(line.dup and ("|cFFFF6650" .. combo .. "|r") or combo)
                r.combo:SetAlpha(b and 1 or 0.5)
                r.bg:SetAlpha(b and 1 or 0.4)
                for _, e in ipairs(r.glow) do e:SetShown(held and line.btn and true or false) end
                r.icon:SetShown(b and true or false)
                r.del:SetShown(b and not b.fixed or false) -- Target and the menu stay; only their click changes
                local ranked = b and b.kind == "spell" and (b.rank or TopRank(b) > 0)
                r.rankDD:SetShown(ranked and true or false)
                if ranked then r.rankDD:Refresh() end
                local own = b and (b.kind == "target" or b.kind == "menu")
                r.clickDD:SetShown(own and true or false)
                r.del:ClearAllPoints()
                r.del:SetPoint("RIGHT", own and -176 or 0, 0) -- a second Target of your own can still be removed
                if own then r.clickDD:Refresh() end
                local c = b and T.text or T.dim
                r.name:SetTextColor(c[1], c[2], c[3])
                if not b then
                    -- the game still does its own thing on a plain left or right click with nothing on it
                    r.name:SetText(line.mods == "" and line.btn == 1 and "free (targets)"
                        or line.mods == "" and line.btn == 2 and "free (opens the menu)" or "free")
                elseif b.kind == "spell" then
                    r.icon:SetTexture(SpellIcon(b.id) or 134400)
                    local name, best = b.name or SpellName(b.id) or ("Spell " .. tostring(b.id)), TopRank(b)
                    r.name:SetText(b.rank and best > 0 and b.rank > best and ("|cFFFF6650" .. name .. " (rank not known)|r") or name)
                elseif b.kind == "macro" then
                    local _, icon = GetMacroInfo(b.macro or "")
                    r.icon:SetTexture(icon or 134400)
                    r.name:SetText((b.macro or "?") .. (icon and "" or " (not found)"))
                elseif b.kind == "menu" then
                    r.icon:SetTexture(134331)
                    r.name:SetText("Open the menu")
                else
                    r.icon:SetTexture(132212)
                    r.name:SetText("Target")
                end
            end
        end
        for i = nr + 1, #rows do rows[i]:Hide(); rows[i].line = nil end
        for i = nh + 1, #heads do heads[i]:Hide() end
        downBox:ClearAllPoints()
        downBox:SetPoint("TOPLEFT", 4, y - 10)
        local bottom = y - 38
        if notes then notes:ClearAllPoints(); notes:SetPoint("TOPLEFT", 4, bottom) end
        page.contentHeight = -bottom + (notes and notes:GetHeight() + 20 or 0)
        if page.OnHeight then page.OnHeight(page.contentHeight) end

        local clique = CliqueLoaded()
        if page.capture then
            page.capture:SetActive(not clique and not InCombatLockdown())
            page.capture:SetPrimary(CC.capturing)
            page.capture:SetLabel(CC.capturing and "Done" or "Bind from spellbook")
        end
        back:SetShown(undo and true or false)
        local msg, bad
        if clique then
            msg, bad = "Clique is running, so Cys's click-casting stays off. Turn one of them off.", true
        elseif not CUI:IsModuleEnabled("clickcast") then
            msg, bad = "Click-Casting is switched off in Modules.", true
        elseif held then
            msg = "Drop it on the click you want."
        elseif status then
            msg = status .. ((InCombatLockdown() or pending) and " Works when this fight ends." or "")
        elseif InCombatLockdown() or pending then
            msg, bad = "Changes apply when this fight ends.", true
        elseif dups then
            msg, bad = "Two bindings use the same click (red): only one of them will work.", true
        elseif CC.capturing then
            msg = "Point at a spell in the book and press the click you want, with Shift, Ctrl or Alt if you like."
        elseif compact then
            msg = "Press the button to bind from the book, or drag a spell or macro onto a line."
        else
            msg = "Drag a spell or macro onto a line. Easier: open your spellbook and press Click-casting beside it."
        end
        local c = bad and { 1, 0.4, 0.3 } or T.desc
        info:SetText(msg)
        info:SetTextColor(c[1], c[2], c[3])
    end
    editors[#editors + 1] = function() if page:IsVisible() then Rebuild() end end

    if not compact then notes = W.Notes(page, 4, listTop - 400, width, "", {
        { "Bind", "open your spellbook, press Click-casting beside it, then Bind from spellbook. Point at a spell and press the click you want. Press Done when you're finished." },
        { "Drag", "or drag a spell or macro onto a line. That works for macros too." },
        { "Move", "press the name of the click (Plain, Shift and so on) with the click you want instead. If something is there, the two change places." },
        { "Target and menu", "are the game's left and right click. Pick another click for them in the box on their line. A plain left or right click with nothing on it keeps doing what the game does. Put a spell there and it does the spell on friendly units." },
        { "Where", "works on Cys's player, target, focus, pet, party and raid frames." },
        { "Ranks", "spells cast your highest rank. Pick any rank you know in the box beside a spell to cast that one instead (handy for cheap downranked heals)." },
        { "Friendly only", "spells and macros work on frames of units you can help. On an enemy (your target frame) plain left and right still target and open the menu." },
        { "Game bindings", "spells bound in the game's own Click Casting window win over these on the same click." },
        { "Combat", "you can edit any time; changes made in a fight apply when it ends." },
    }) end
    Rebuild()
    page:HookScript("OnShow", Rebuild)
    return Rebuild
end

CUI:RegisterPage("Click-Casting", function(page)
    page.cysOwnLayout = true -- the list grows and shrinks: this page places its own lines
    BuildEditor(page, 500)
end)

--------------------------------------------------------------------------------
-- Bind from spellbook: while it is on, a clear button lies over every spell you can cast in the open book and takes
-- the click. It never casts, and it is off again with Done, when the book or the panel closes, and in a fight.
--------------------------------------------------------------------------------
local covers = {}

local function BookSpell(it)
    local i = type(it) == "table" and it.spellBookItemInfo
    local kinds = Enum and Enum.SpellBookItemType
    if not i or not i.spellID or i.isPassive or it.isOffSpec or it.isUnlearned then return end
    if kinds and i.itemType ~= kinds.Spell then return end
    return i
end

local function CoverTip(c)
    local i = BookSpell(c.item)
    if not i then return end
    W.SetBorder(c.edges, T.glow)
    c.fill:SetAlpha(0.16)
    GameTooltip:SetOwner(c, "ANCHOR_RIGHT")
    GameTooltip:SetSpellByID(i.spellID)
    GameTooltip:AddLine(" ")
    for _, b in ipairs(DB().binds) do
        if b.btn and b.kind == "spell" and b.name == i.name then
            GameTooltip:AddLine("On " .. ComboText(b) .. (b.rank and (" (" .. RANK_FMT:format(b.rank) .. ")") or ""), T.green[1], T.green[2], T.green[3])
        end
    end
    GameTooltip:AddLine("Press the click you want for this spell.", T.accent[1], T.accent[2], T.accent[3])
    GameTooltip:Show()
end

local function CoverClick(c, mouse)
    local i, n = BookSpell(c.item), MOUSE[mouse]
    if not (i and n and CC.capturing) then return end
    local b = { kind = "spell", mods = "", id = i.spellID, name = i.name or SpellName(i.spellID) }
    -- a lower rank picked in the book (Show all ranks) stays that rank; your best one follows new ranks
    local r = tonumber((i.subName or SpellRank(i.spellID) or ""):match("(%d+)"))
    if r and r < TopRank(b) then b.rank = r end
    local btn, mods = n, ModsNow()
    local there = At(btn, mods)
    if there and there.kind == "spell" and there.name == b.name and there.rank == b.rank then
        status = BindName(b) .. " is already on " .. ComboText(there) .. "."
        CC.Repaint()
    else
        CC.Put(b, btn, mods)
    end
    CoverTip(c)
end

local function Cover()
    for _, c in pairs(covers) do c:Hide() end
    if not CC.capturing then return end
    local book = _G.PlayerSpellsFrame and _G.PlayerSpellsFrame.SpellBookFrame
    local pages = book and book.PagedSpellsFrame
    if not (pages and pages.EnumerateFrames) then return end
    for a, b in pages:EnumerateFrames() do
        local it = type(b) == "table" and b or a
        if BookSpell(it) then
            local c = covers[it]
            if not c then
                c = CreateFrame("Button", nil, it)
                c.cysOwn = true
                c.item = it
                c:SetPoint("TOPLEFT", -4, -4)
                c:SetPoint("BOTTOMRIGHT", -6, 4)
                c:SetFrameLevel(it:GetFrameLevel() + 20)
                c.fill = W.Texture(c, "BACKGROUND", T.glow)
                c.fill:SetAllPoints()
                c.edges = W.Border(c, 1, T.tint, "BORDER")
                c:RegisterForClicks("AnyUp")
                c:SetScript("OnClick", CoverClick)
                c:SetScript("OnEnter", CoverTip)
                c:SetScript("OnLeave", function(s)
                    W.SetBorder(s.edges, T.tint)
                    s.fill:SetAlpha(0.05)
                    GameTooltip:Hide()
                end)
                covers[it] = c
            end
            W.SetBorder(c.edges, T.tint)
            c.fill:SetAlpha(0.05)
            c:Show()
        end
    end
end

local hookedPages
function CC.Capture(on)
    on = on and not InCombatLockdown() and not CliqueLoaded() and true or false
    if on == (CC.capturing or false) then return end
    CC.capturing = on
    status = nil
    local book = _G.PlayerSpellsFrame and _G.PlayerSpellsFrame.SpellBookFrame
    local pages = book and book.PagedSpellsFrame
    if on and pages and not hookedPages and pages.DisplayViewsForCurrentPage then
        hookedPages = true -- another page or tab: other spells
        hooksecurefunc(pages, "DisplayViewsForCurrentPage", function() if CC.capturing then Cover() end end)
    end
    Cover()
    CC.Repaint()
end

local curEv = CreateFrame("Frame")
for _, e in ipairs({ "CURSOR_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do pcall(curEv.RegisterEvent, curEv, e) end
curEv:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then CC.Capture(false) end
    CC.Repaint()
end)

--------------------------------------------------------------------------------
-- Beside the spellbook: a Click-casting button, and the list in a panel docked to the spellbook's right (or to
-- the right of the Spell Ranks window when that is open). Blizzard's frames are only used as anchors.
--------------------------------------------------------------------------------
local PANEL_W = 470
local panel, opener, bookUp, hookedBook, hookedRanks

local function BuildPanel()
    if panel then return end
    panel = CreateFrame("Frame", "CysClickCastFrame", UIParent)
    panel:SetScript("OnHide", function() CC.Capture(false); status, undo = nil, nil end)
    panel:SetSize(PANEL_W, 200)
    panel:SetFrameStrata("HIGH")
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    panel:Hide()
    W.Texture(panel, "BACKGROUND", T.bg):SetAllPoints()
    W.Border(panel, 2, T.border, "BORDER")
    local strip = W.Texture(panel, "ARTWORK", T.header)
    strip:SetPoint("TOPLEFT", 2, -2)
    strip:SetPoint("TOPRIGHT", -2, -2)
    strip:SetHeight(24)
    local line = W.Texture(panel, "ARTWORK", T.brand)
    line:SetPoint("TOPLEFT", 2, -26)
    line:SetPoint("TOPRIGHT", -2, -26)
    line:SetHeight(2)
    local title = W.Text(panel, 12, T.accent)
    title:SetPoint("TOPLEFT", 12, -9)
    title:SetText("CLICK-CASTING")
    local close = W.Button(panel, 18, 18, "x")
    close:SetPoint("TOPRIGHT", -6, -5)
    close:SetScript("OnClick", function() DB().panel = false; CC.Sync() end)
    local more = W.Button(panel, 70, 18, "Settings")
    more:SetPoint("RIGHT", close, "LEFT", -6, 0)
    more:SetScript("OnClick", function() CUI:OpenConfig("Click-Casting") end)

    local body = CreateFrame("Frame", nil, panel)
    body:SetPoint("TOPLEFT", 6, -30)
    body:SetSize(PANEL_W - 12, 160)
    body.OnHeight = function(h)
        body:SetHeight(h)
        panel:SetHeight(h + 34)
    end
    BuildEditor(body, PANEL_W - 24, true)
end

local function BuildOpener()
    if opener then return end
    opener = W.Button(UIParent, 96, 22, "Click-casting")
    opener:SetFrameStrata("HIGH")
    opener:Hide()
    opener:SetScript("OnClick", function() DB().panel = true; CC.Sync() end)
end

-- where we dock: right of Spell Ranks' window if it is up, else right of the spellbook (under Spell Ranks' button)
local function Dock()
    local host = _G.PlayerSpellsFrame
    local rk = _G.CysRanksFrame
    if rk and not hookedRanks and rk.HookScript then
        hookedRanks = true
        rk:HookScript("OnShow", function() CC.Sync() end)
        rk:HookScript("OnHide", function() CC.Sync() end)
    end
    if rk and rk:IsShown() then return rk, 0 end
    local ranksOn = CUI.modules and CUI.modules.ranks and CUI.modules.ranks.ran
    return host, ranksOn and -28 or 0
end

function CC.Sync()
    local host = _G.PlayerSpellsFrame
    if not (bookUp and host) then
        if panel then panel:Hide() end
        if opener then opener:Hide() end
        return
    end
    local anchor, y = Dock()
    if DB().panel then
        BuildPanel()
        if opener then opener:Hide() end
        panel:ClearAllPoints()
        panel:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 6, y)
        panel:Show()
    else
        BuildOpener()
        if panel then panel:Hide() end
        opener:ClearAllPoints()
        opener:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 6, y - 2)
        opener:Show()
    end
end

local function AttachBook()
    if hookedBook then return end
    local host = _G.PlayerSpellsFrame
    local book = host and host.SpellBookFrame
    if not (book and book.HookScript) then return end
    hookedBook = true
    -- a frame later, so Spell Ranks has placed itself first
    book:HookScript("OnShow", function() bookUp = true; DB().panel = false; C_Timer.After(0, CC.Sync) end)
    -- closed again each time the spellbook closes: it opens with just the button, the panel on request
    book:HookScript("OnHide", function() bookUp = false; DB().panel = false; CC.Sync() end)
    local ok, vis = pcall(function() return book:IsVisible() and true or false end)
    bookUp = ok and vis or false
    CC.Sync()
end

local bookEv = CreateFrame("Frame")
bookEv:RegisterEvent("ADDON_LOADED")
bookEv:SetScript("OnEvent", function(_, _, name)
    if name == "Blizzard_PlayerSpells" and CUI:IsModuleEnabled("clickcast") then AttachBook() end
end)
function CC.AttachIfLoaded()
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if loaded and loaded("Blizzard_PlayerSpells") then AttachBook() end
end

SLASH_CYSUICLICK1 = "/cuiclick"
SlashCmdList.CYSUICLICK = function() CUI:OpenConfig("Click-Casting") end
