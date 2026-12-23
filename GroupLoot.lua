--------------------------------------------------------------------------------
-- Cys's UI - Group Loot Skin
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local max, min, floor = math.max, math.min, math.floor

local GL = {}
CUI.GroupLoot = GL

local holder

local function DB()
    if not CysUIDB then CysUIDB = {} end
    if not CysUIDB.grouploot then
        CysUIDB.grouploot = { enable = true, scale = 1.0, customWidth = 270, customHeight = 46 }
    end
    if CysUIDB.grouploot.scale == nil then CysUIDB.grouploot.scale = 1.0 end
    if CysUIDB.grouploot.customWidth == nil then CysUIDB.grouploot.customWidth = 280 end
    if CysUIDB.grouploot.customHeight == nil then CysUIDB.grouploot.customHeight = 46 end
    if CysUIDB.grouploot.roomy ~= 2 then
        CysUIDB.grouploot.roomy = 2
        local g = CysUIDB.grouploot
        if g.customWidth < 250 or (g.customWidth == 300 and g.customHeight == 64) then g.customWidth = 270 end
        if g.customHeight < 40 or g.customHeight >= 56 then g.customHeight = 46 end
    end
    if CysUIDB.grouploot.qualityColors == nil then CysUIDB.grouploot.qualityColors = true end
    if CysUIDB.grouploot.style == nil then CysUIDB.grouploot.style = "list" end   -- list | boxes
    if CysUIDB.grouploot.listWidth == nil then CysUIDB.grouploot.listWidth = 360 end
    local g = CysUIDB.grouploot
    if g.keep == nil or (g.keep == 20 and not g.keepShort) then g.keep = 8 end     -- seconds a finished item stays (was 20)
    g.keepShort = true
    if CysUIDB.grouploot.rollCounts == nil then CysUIDB.grouploot.rollCounts = true end
    return CysUIDB.grouploot
end

-- Blizzard places the icon, name, roll buttons and timer for its own box size. Lay them out again for ours:
-- icon on the left, name beside it (one line, cut short rather than wrapped), Need / Greed / Pass on the right,
-- the timer along the bottom.
local function Part(frame, key)
    local n = frame:GetName()
    return frame[key] or (n and _G[n .. key])
end

--------------------------------------------------------------------------------
-- Roll buttons. WoW Forever's loot box is the old Classic one: the dice pinned top-right, the coin stacked
-- under it and the Pass X jammed beside it. Rather than fight Blizzard over where those sit, CysUI hides them
-- and draws its own row (same RollOnLoot call Blizzard's buttons make), each with a count beside it.
--------------------------------------------------------------------------------
local ROLL_BUTTONS = {   -- left to right
    { key = "need",  roll = 1, art = "Dice", label = NEED or "Need",   color = { 0.35, 1, 0.35 }, can = 6, reason = 9 },
    { key = "greed", roll = 2, art = "Coin", label = GREED or "Greed", color = { 1, 0.82, 0 },    can = 7, reason = 10 },
    { key = "pass",  roll = 0, art = "Pass", label = PASS or "Pass",   color = { 0.8, 0.8, 0.8 } },
}
local BUTTON_GAP = 24          -- room for the count beside each button
local BUTTON_GAP_NOCOUNT = 10

local stash = CreateFrame("Frame")
stash:Hide()

local function RollButtonEnter(b)
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:SetText(b.info.label, b.info.color[1], b.info.color[2], b.info.color[3])
    if b.reasonText then GameTooltip:AddLine(b.reasonText, 1, 0.25, 0.25, true) end
    local list = GL.RollersOf and GL.RollersOf(b.owner, b.info.key)
    if list and #list > 0 and DB().rollCounts then
        GameTooltip:AddLine(table.concat(list, ", "), 1, 1, 1, true)
    end
    GameTooltip:Show()
end

local function RollButtonClick(b)
    local f = b.owner
    if f.cysPreview then
        CUI:Print("|cff00aaffCysUI Preview:|r " .. b.info.label .. " clicked.")
        return
    end
    if f.cysItem then f.cysItem.asked = b.info.key end -- counts once the game closes the roll (Bind on Pickup asks first)
    if f.rollID and RollOnLoot then RollOnLoot(f.rollID, b.info.roll) end
end

-- Park every Blizzard roll button where nothing can show it. WoW Forever's box doesn't name them all the
-- way Era's does, so besides the known names this sweeps any button on the box that isn't ours or the icon.
local function ParkBlizzardButtons(frame)
    if not frame or frame.cysPreview then return end
    local function Park(b)
        if b and b.SetParent and not b.cysOwn and b:GetParent() ~= stash then
            b:SetParent(stash)
        end
    end
    local n = frame:GetName()
    for _, key in ipairs({ "NeedButton", "RollButton", "GreedButton", "DisenchantButton", "PassButton" }) do
        Park(Part(frame, key))
        if n then Park(_G[n .. key]) end
    end
    local icon = Part(frame, "IconFrame")
    local function Sweep(parent, depth)
        for _, child in ipairs({ parent:GetChildren() }) do
            if not child.cysOwn and child ~= icon then
                if child:IsObjectType("Button") then
                    Park(child)
                elseif depth < 2 and child:IsObjectType("Frame") then
                    Sweep(child, depth + 1)
                end
            end
        end
    end
    Sweep(frame, 1)
end
GL.ParkBlizzardButtons = ParkBlizzardButtons

function GL.MakeRollButtons(frame)
    if frame.cysBtns then return frame.cysBtns end
    ParkBlizzardButtons(frame)
    -- counts sit on a layer above the buttons so a dimmed button never dims its number
    local top = CreateFrame("Frame", nil, frame)
    top:SetAllPoints(frame)
    top:SetFrameLevel(frame:GetFrameLevel() + 10)
    top.cysOwn = true
    frame.cysBtns = {}
    for _, info in ipairs(ROLL_BUTTONS) do
        local b = CreateFrame("Button", nil, frame)
        b:SetFrameLevel(frame:GetFrameLevel() + 4)
        b.cysOwn = true
        local base = "Interface\\Buttons\\UI-GroupLoot-" .. info.art
        b:SetNormalTexture(base .. "-Up")
        b:SetPushedTexture(base .. "-Down")
        b:SetHighlightTexture(base .. "-Highlight", "ADD")
        b:SetMotionScriptsWhileDisabled(true)
        b.info, b.owner = info, frame
        b:SetScript("OnClick", RollButtonClick)
        b:SetScript("OnEnter", RollButtonEnter)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        local fs = top:CreateFontString(nil, "OVERLAY")
        fs:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "OUTLINE")
        fs:SetPoint("BOTTOMLEFT", b, "BOTTOMRIGHT", 1, -1)
        fs:SetJustifyH("LEFT")
        b.cysCount = fs
        frame.cysBtns[info.key] = b
    end
    return frame.cysBtns
end

function GL.LayoutRollButtons(frame)
    local btns = GL.MakeRollButtons(frame)
    local h = frame:GetHeight() or 46
    local bsize = max(20, min(floor((h - 12) * 0.62), 28))
    local gap = DB().rollCounts and BUTTON_GAP or BUTTON_GAP_NOCOUNT
    local right = DB().rollCounts and -(8 + 16) or -8   -- leave room for Pass's own count
    local prev
    for i = #ROLL_BUTTONS, 1, -1 do
        local b = btns[ROLL_BUTTONS[i].key]
        b:ClearAllPoints()
        b:SetSize(bsize, bsize)
        if prev then
            b:SetPoint("RIGHT", prev, "LEFT", -gap, 0)
        else
            b:SetPoint("RIGHT", frame, "RIGHT", right, 3)   -- a touch up, clear of the timer bar
        end
        prev = b
    end
end

-- Which buttons this roll allows (Need on a BoP for another class is greyed, with Blizzard's reason on hover)
function GL.RefreshRollButtons(frame)
    if not frame or not frame.cysBtns or frame.cysPreview then return end
    local info = frame.rollID and GetLootRollItemInfo and { pcall(GetLootRollItemInfo, frame.rollID) }
    local ok = info and info[1]
    for _, def in ipairs(ROLL_BUTTONS) do
        local b = frame.cysBtns[def.key]
        local can, reason = true, nil
        if ok and def.can then
            can = info[def.can + 1] and true or false
            local r = info[def.reason + 1]
            reason = (not can and r) and _G["LOOT_ROLL_INELIGIBLE_REASON" .. r] or nil
        end
        b:SetEnabled(can)
        b:SetAlpha(can and 1 or 0.35)
        local nt = b:GetNormalTexture()
        if nt then nt:SetDesaturated(not can) end
        b.reasonText = reason
    end
end

local function LayoutRollFrame(frame)
    if not frame or not frame.cysSkinned then return end
    local w, h = frame:GetWidth(), frame:GetHeight()
    if not w or not h or w < 10 then return end
    local isz = max(24, min(h - 18, 36))

    local iconFrame = Part(frame, "IconFrame")
    local icon = Part(frame, "Icon") or (iconFrame and iconFrame.Icon)
    if iconFrame then
        iconFrame:ClearAllPoints()
        iconFrame:SetPoint("LEFT", frame, "LEFT", 6, 4)
        iconFrame:SetSize(isz, isz)
        local border = Part(iconFrame, "Border") or Part(frame, "IconFrameBorder")
        if border and border.SetAlpha then border:SetAlpha(0) end
        if icon then
            icon:ClearAllPoints()
            icon:SetAllPoints(iconFrame)
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        end
    end

    -- Need / Greed / Pass: our own buttons (Blizzard's are parked out of sight, see GL.MakeRollButtons)
    GL.LayoutRollButtons(frame)
    local leftmost = frame.cysBtns and frame.cysBtns.need

    local name = Part(frame, "Name")
    if name and name.SetPoint then
        name:ClearAllPoints()
        if iconFrame then
            name:SetPoint("LEFT", iconFrame, "RIGHT", 8, 0)
            name:SetPoint("TOP", iconFrame, "TOP", 0, 0)
            name:SetPoint("BOTTOM", iconFrame, "BOTTOM", 0, 0)
            name:SetJustifyV("MIDDLE")
        else
            name:SetPoint("LEFT", frame, "LEFT", isz + 14, 3)
        end
        name:SetPoint("RIGHT", leftmost or frame, leftmost and "LEFT" or "RIGHT", -8, 0)
        name:SetJustifyH("LEFT")
        if name.SetFont then name:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "OUTLINE") end
        if name.SetWordWrap then name:SetWordWrap(false) end
        if name.SetMaxLines then name:SetMaxLines(1) end
    end

    local timer = Part(frame, "Timer")
    if timer then
        timer:ClearAllPoints()
        timer:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 4, 3)
        timer:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 3)
        timer:SetHeight(5)
    end
end
GL.LayoutRollFrame = LayoutRollFrame

local function ApplyDimensions()
    if holder then
        holder:SetScale(DB().scale)
        if DB().style == "list" then holder:SetSize(DB().listWidth, 48)
        else holder:SetSize(DB().customWidth, DB().customHeight) end
    end
    -- Keep preview size synced while sliding or pushing adjustments
    if GL.previewFrame and GL.previewActive then
        GL.previewFrame:SetSize(DB().customWidth, DB().customHeight)
        GL.previewFrame:SetScale(DB().scale)
    end
    for i = 1, 4 do
        local frame = _G["GroupLootFrame" .. i]
        if frame then
            frame:SetSize(DB().customWidth, DB().customHeight)
            LayoutRollFrame(frame)
        end
    end
end



--------------------------------------------------------------------------------
-- How many people rolled Need / Greed / Pass: counted from the roll lines in chat
--------------------------------------------------------------------------------
GL.items = {}      -- the roll list: every item being rolled on, and the ones just finished (see "The roll list" below)
local rolls = {}   -- rollID -> { need = {names}, greed = {names}, de = {names}, pass = {names} }

local function PatternOf(global)
    if type(global) ~= "string" then return nil end
    -- WoW Forever's lines start with a clickable [Loot] link carrying a hidden roll number
    -- ("|HlootHistory:%d|h[Loot]|h: %s has selected Greed for: %s"), so numbers have to match too.
    local p = string.gsub(global, "%%%d%$", "%%")          -- "%1$s" style -> "%s"
    p = string.gsub(p, "([%^%$%(%)%.%[%]%*%+%-%?%%])", "%%%1")
    p = string.gsub(p, "%%%%s", "(.+)")
    p = string.gsub(p, "%%%%d", "%%d+")
    return p .. "$"
end

local ROLL_KINDS
local function BuildKinds()
    if ROLL_KINDS then return end
    ROLL_KINDS = {}
    local function Add(kind, other, self)
        local po, ps = PatternOf(other), PatternOf(self)
        if po then ROLL_KINDS[#ROLL_KINDS + 1] = { kind = kind, pat = po } end
        if ps then ROLL_KINDS[#ROLL_KINDS + 1] = { kind = kind, pat = ps, self = true } end
    end
    Add("need", LOOT_ROLL_NEED, LOOT_ROLL_NEED_SELF)
    Add("greed", LOOT_ROLL_GREED, LOOT_ROLL_GREED_SELF)
    Add("de", LOOT_ROLL_DISENCHANT, LOOT_ROLL_DISENCHANT_SELF)
    Add("pass", LOOT_ROLL_PASSED, LOOT_ROLL_PASSED_SELF)
    Add("won", LOOT_ROLL_WON, LOOT_ROLL_YOU_WON)
    Add("allpassed", nil, LOOT_ROLL_ALL_PASSED)
    -- the winner in one line with the roll ("Corvin (Greed - 87) Won: [item]"), and the item arriving in somebody's bags
    for _, k in ipairs({ "NEED", "GREED", "DE" }) do
        Add("won", _G["LOOT_ROLL_WON_NO_SPAM_" .. k], _G["LOOT_ROLL_YOU_WON_NO_SPAM_" .. k])
    end
    Add("got", LOOT_ITEM, LOOT_ITEM_SELF)
end

-- the roll a chat line is about: the same item can be up twice, then the first one this player hasn't picked on yet
local function RollIDForItem(link, name)
    local id = link and string.match(link, "item:(%d+)")
    if not id then return nil end
    local first
    local function Fits(rollID, l)
        if not l or string.match(l, "item:(%d+)") ~= id then return false end
        first = first or rollID
        local r = rolls[rollID]
        for _, k in ipairs({ "need", "greed", "de", "pass" }) do
            for _, n in ipairs(r and r[k] or {}) do if n == name then return false end end
        end
        return true
    end
    for _, it in ipairs(GL.items) do
        if not it.over and Fits(it.id, it.link) then return it.id end
    end
    for i = 1, 4 do
        local f = _G["GroupLootFrame" .. i]
        if f and f.rollID and GetLootRollItemLink and Fits(f.rollID, GetLootRollItemLink(f.rollID)) then return f.rollID end
    end
    return first
end

function GL.RollersOf(frame, kind)
    if frame and frame.cysPreview then return frame.cysSample and frame.cysSample[kind] end
    local r = frame and frame.rollID and rolls[frame.rollID]
    return r and r[kind]
end

-- The number beside each button: grey 0 until someone picks it, then the button's colour
local function PaintCounts(frame)
    if not frame or not frame.cysBtns then return end
    local on = DB().rollCounts
    for _, def in ipairs(ROLL_BUTTONS) do
        local b = frame.cysBtns[def.key]
        local list = GL.RollersOf(frame, def.key)
        local n = list and #list or 0
        if on then
            b.cysCount:SetText(n)
            if n > 0 then b.cysCount:SetTextColor(def.color[1], def.color[2], def.color[3])
            else b.cysCount:SetTextColor(0.5, 0.5, 0.5) end
            b.cysCount:Show()
        else
            b.cysCount:Hide()
        end
    end
end
GL.PaintCounts = PaintCounts

local function OnChatLoot(_, event, msg)
    if CysUICompat.Secret(msg) or type(msg) ~= "string" then return end
    BuildKinds()
    for _, k in ipairs(ROLL_KINDS) do
        local a, b = string.match(msg, k.pat)
        if a then
            local name, link
            if k.self then name, link = UnitName("player"), a else name, link = a, b end
            -- drop any "[Loot]: " style prefix, colour codes and links in front of the name
            name = string.gsub(name, "|c%x%x%x%x%x%x%x%x", "")
            name = string.gsub(name, "|r", "")
            name = string.gsub(name, "|H.-|h(.-)|h", "%1")
            name = string.gsub(name, "^.*%]:%s*", "")
            name = string.match(name, "^%s*(.-)%s*$")
            if k.kind == "won" or k.kind == "allpassed" or k.kind == "got" then
                GL.ChatResult(link, k.kind ~= "allpassed" and name or nil, k.kind == "got")
                return
            end
            local rollID = RollIDForItem(link, name)
            local r = rollID and (rolls[rollID] or {})
            if r and not r.fromGame then -- the game's own loot history knows more than chat: leave that alone
                rolls[rollID] = r
                r[k.kind] = r[k.kind] or {}
                table.insert(r[k.kind], name)
                GL.PaintRoll(rollID)
            end
            return
        end
    end
end

--------------------------------------------------------------------------------
-- The roll list: every item being rolled on in one window, one row each: your buttons, who picked what so far, then the
-- winner. Picks, rolls and winners come from the game's loot history (C_LootHistory), or from the roll lines in chat for
-- loot that isn't in it. Blizzard's own boxes stay in charge of the roll itself and are only moved off the screen, and
-- only for an item that has its row here: if a row can't be made, its box shows as before.
--   item: id, link, name, icon, quality, total, ends, asked, mine, closed (your part is done), over, overAt, win
--------------------------------------------------------------------------------
local items = GL.items
local ROW_H, HEAD_H, MAX_ROWS = 48, 22, 12
local Plain, Flag = CysUICompat.Plain, CysUICompat.Flag
local COLORS = {}
for _, def in ipairs(ROLL_BUTTONS) do COLORS[def.key] = def.color end
local LABELS = { need = NEED or "Need", greed = GREED or "Greed", pass = PASS or "Pass", de = "Disenchant" }
local list, rows = nil, {}

local function ItemOf(rollID)
    for i, it in ipairs(items) do if it.id == rollID then return it, i end end
end

local function Hex(c) return string.format("|cFF%02X%02X%02X", c[1] * 255, c[2] * 255, c[3] * 255) end
local function ClassName(name, class)
    local c = class and RAID_CLASS_COLORS[class]
    return c and (Hex({ c.r, c.g, c.b }) .. name .. "|r") or name
end

-- a real roll's box: off the screen while its item has a row in the list, else stacked on the movable anchor
function GL.PlaceBox(self)
    if self.isRepositioning or not holder then return end
    self.isRepositioning = true
    local n = tonumber((self:GetName() or ""):match("(%d+)$")) or 1
    local away = DB().style == "list" and self.rollID and ItemOf(self.rollID) and true or false
    self:SetAlpha(away and 0 or 1)
    self:ClearAllPoints()
    if away then
        self:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", 500, -500)
    elseif DB().style == "list" then -- no row for this one: beside the list
        if self.SetClampedToScreen then self:SetClampedToScreen(true) end
        self:SetPoint("BOTTOMLEFT", holder, "BOTTOMRIGHT", 6, (n - 1) * ((self:GetHeight() or 46) + 4))
    elseif n == 1 then
        self:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", 0, 0)
    else
        local prev = _G["GroupLootFrame" .. (n - 1)]
        if prev then self:SetPoint("BOTTOMLEFT", prev, "TOPLEFT", 0, 4) end
    end
    self.isRepositioning = nil
end
local function PlaceBoxes()
    for i = 1, 4 do local f = _G["GroupLootFrame" .. i]; if f and f:IsShown() then GL.PlaceBox(f) end end
end

--------------------------------------------------------------------------------
-- What the game's loot history says. Its drops don't carry the roll number, so a drop is tied to a row by its item, the
-- first free one for the first row. Drops already decided when the row was made belong to an older roll.
--------------------------------------------------------------------------------
local KIND_OF = {}
do
    local S = Enum and Enum.EncounterLootDropRollState
    if S then
        KIND_OF = { [S.NeedMainSpec] = "need", [S.NeedOffSpec] = "need", [S.Transmog] = "greed", [S.Greed] = "greed",
            [S.NoRoll] = "wait", [S.Pass] = "pass" }
    end
end
local taken = {} -- [drop] = roll it belongs to, or true for an old one

local function EachDrop(fn)
    local H = C_LootHistory
    if not (H and H.GetAllEncounterInfos and H.GetSortedDropsForEncounter) then return end
    local ok, encounters = pcall(H.GetAllEncounterInfos)
    if not ok or type(encounters) ~= "table" then return end
    for _, enc in ipairs(encounters) do
        local id = Plain(enc.encounterID)
        local okD, drops = pcall(H.GetSortedDropsForEncounter, id)
        if id and okD and type(drops) == "table" then
            -- the game sorts them its own way, and that order changes while people roll
            local byKey = {}
            for _, d in ipairs(drops) do if Plain(d.lootListKey) then byKey[#byKey + 1] = d end end
            table.sort(byKey, function(a, b) return a.lootListKey < b.lootListKey end)
            for _, d in ipairs(byKey) do fn(id .. ":" .. d.lootListKey .. ":" .. tostring(Plain(d.startTime)), d) end
        end
    end
end

local function Finish(it, win)
    if it.over then return end
    it.over, it.overAt, it.win, it.closed = true, GetTime(), win, true
end

local function ReadDrop(it, d)
    local r = { fromGame = true, info = {}, need = {}, greed = {}, pass = {}, wait = {} }
    local infos = {}
    for _, p in ipairs(type(d.rollInfos) == "table" and d.rollInfos or {}) do infos[#infos + 1] = p end
    table.sort(infos, function(a, b) return (tonumber(Plain(a.roll)) or -1) > (tonumber(Plain(b.roll)) or -1) end)
    for _, p in ipairs(infos) do
        local name, kind = Plain(p.playerName), KIND_OF[Plain(p.state) or -1]
        if type(name) == "string" and kind then
            table.insert(r[kind], name)
            r.info[name] = { class = Plain(p.playerClass), roll = Plain(p.roll) }
            if Flag(p.isSelf) and kind ~= "wait" then it.mine = kind end
        end
    end
    rolls[it.id] = r
    local w = d.winner
    local name = type(w) == "table" and Plain(w.playerName)
    if type(name) == "string" then
        if it.byChat then it.over, it.byChat = nil, nil end -- the history knows better than chat who won which one
        Finish(it, { name = name, class = Plain(w.playerClass), roll = Plain(w.roll), kind = KIND_OF[Plain(w.state) or -1] })
    elseif Flag(d.allPassed) then Finish(it, nil) end
end

local function ReadHistory()
    if #items == 0 then return end
    EachDrop(function(key, d)
        local mine = taken[key]
        if mine == true then return end
        local link = Plain(d.itemHyperlink)
        local id = type(link) == "string" and link:match("item:(%d+)")
        if not mine and id then
            for _, it in ipairs(items) do
                if not it.drop and not it.over and it.link and it.link:match("item:(%d+)") == id then
                    it.drop, taken[key], mine = key, it.id, it.id
                    break
                end
            end
        end
        local it = mine and ItemOf(mine)
        if it and it.drop == key then ReadDrop(it, d) end
    end)
end

-- "X won: [item]" / "Everyone passed on: [item]" in chat, for loot the history doesn't have or never settles.
-- got = "X receives loot": only counts for an item you have already picked on, it may be another one of the same kind
function GL.ChatResult(link, name, got)
    local id = link and link:match("item:(%d+)")
    if not id then return end
    for _, it in ipairs(items) do
        if not it.over and (it.closed or not got) and it.link and it.link:match("item:(%d+)") == id then
            local kind
            for _, k in ipairs({ "need", "greed" }) do
                for _, n in ipairs(rolls[it.id] and rolls[it.id][k] or {}) do if n == name then kind = k end end
            end
            Finish(it, name and { name = name, kind = kind } or nil)
            it.byChat = true
            GL.PaintList()
            return
        end
    end
end

--------------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------------
-- "Need Aelric 87, Dagny   Greed Corvin   Pass 4   Waiting 3"
local function PickText(it)
    local r = it.sample or rolls[it.id]
    if not r then return "|cFF8A8F98No picks yet|r" end
    local out = {}
    for _, k in ipairs({ "need", "greed", "de" }) do
        local l = r[k]
        if l and #l > 0 then
            local names = {}
            for i = 1, min(#l, 5) do
                local info = r.info and r.info[l[i]]
                names[i] = ClassName(l[i]:match("^%S+") or l[i], info and info.class) .. (info and info.roll and (" " .. info.roll) or "")
            end
            if #l > 5 then names[#names + 1] = "+" .. (#l - 5) end
            out[#out + 1] = Hex(COLORS[k] or COLORS.greed) .. LABELS[k] .. "|r " .. table.concat(names, ", ")
        end
    end
    -- while the buttons are up, the number beside Pass already says it (and the line needs the room)
    if r.pass and #r.pass > 0 and (it.closed or not DB().rollCounts) then out[#out + 1] = "|cFF8A8F98" .. LABELS.pass .. " " .. #r.pass .. "|r" end
    if r.wait and #r.wait > 0 and not it.over then out[#out + 1] = "|cFF8A8F98Waiting " .. #r.wait .. "|r" end
    return #out > 0 and table.concat(out, "   ") or "|cFF8A8F98No picks yet|r"
end

local function RowTip(row)
    local it = row.cysItem
    if not it then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(it.name or "", row.r or 1, row.g or 1, row.b or 1)
    local r = it.sample or rolls[it.id]
    local any = false
    for _, k in ipairs({ "need", "greed", "de", "pass", "wait" }) do
        local l = r and r[k]
        if l and #l > 0 then
            any = true
            local c = COLORS[k] or { 0.6, 0.62, 0.66 }
            local names = {}
            for i, n in ipairs(l) do
                local info = r.info and r.info[n]
                names[i] = ClassName(n, info and info.class) .. (info and info.roll and (" " .. info.roll) or "")
            end
            GameTooltip:AddLine((LABELS[k] or "Still to pick") .. " (" .. #l .. ")", c[1], c[2], c[3])
            GameTooltip:AddLine(table.concat(names, ", "), 1, 1, 1, true)
        end
    end
    if not any then GameTooltip:AddLine("Nobody has picked yet", 0.7, 0.7, 0.7) end
    GameTooltip:Show()
end

local function IconTip(icon)
    local it = icon:GetParent().cysItem
    if not it then return end
    GameTooltip:SetOwner(icon, "ANCHOR_RIGHT")
    if it.sample then GameTooltip:SetText(it.name) GameTooltip:Show() return end
    if not (not it.closed and GameTooltip.SetLootRollItem and pcall(GameTooltip.SetLootRollItem, GameTooltip, it.id)) and it.link then
        pcall(GameTooltip.SetHyperlink, GameTooltip, it.link)
    end
    GameTooltip:Show()
end

local function BuildList()
    if list then return end
    list = CreateFrame("Frame", "CysUI_LootRolls", UIParent)
    list:SetFrameStrata("HIGH")
    list:SetClampedToScreen(true)
    list:EnableMouse(true)
    W.Texture(list, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.95 }):SetAllPoints()
    W.Border(list, 1, T.border, "BORDER")
    list.title = W.Text(list, 12, T.accent)
    list.title:SetPoint("TOPLEFT", 8, -5)
    list.more = W.Text(list, 11, T.dim, "RIGHT")
    list.more:SetPoint("TOPRIGHT", -28, -5)
    -- the x clears what you are done with: a roll you still have to pick on never disappears by a stray click
    list.x = CreateFrame("Button", nil, list)
    list.x:SetSize(16, 16)
    list.x:SetPoint("TOPRIGHT", -5, -3)
    W.CloseGlyph(list.x, T.desc, true)
    list.x:SetScript("OnClick", function()
        for i = #items, 1, -1 do if items[i].over or items[i].closed then rolls[items[i].id] = nil; table.remove(items, i) end end
        GL.PaintList()
    end)
    list:Hide()
    GL.list = list
end

local function MakeRow(i)
    local r = rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, list)
    r:SetHeight(ROW_H)
    r:EnableMouse(true)
    local line = W.Texture(r, "BORDER", T.line)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 1, 0)
    line:SetPoint("TOPRIGHT", -1, 0)
    r.icon = CreateFrame("Frame", nil, r)
    r.icon.cysOwn = true
    r.icon:SetSize(32, 32)
    r.icon:SetPoint("TOPLEFT", 7, -7)
    r.icon:EnableMouse(true)
    r.icon.tex = r.icon:CreateTexture(nil, "ARTWORK")
    r.icon.tex:SetPoint("TOPLEFT", 1, -1)
    r.icon.tex:SetPoint("BOTTOMRIGHT", -1, 1)
    r.icon.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.icon.edges = W.Border(r.icon, 1, T.line, "OVERLAY")
    r.icon:SetScript("OnEnter", IconTip)
    r.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.icon:SetScript("OnMouseUp", function(s)
        local it = s:GetParent().cysItem
        if it and it.link and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then HandleModifiedItemClick(it.link) end
    end)
    r.name = W.Text(r, 12, T.text)
    r.name:SetPoint("TOPLEFT", 46, -8)
    r.name:SetWordWrap(false)
    r.state = W.Text(r, 12, T.text, "RIGHT") -- in place of the buttons once your part is done
    r.state:SetPoint("TOPRIGHT", -8, -8)
    r.state:SetWordWrap(false)
    r.picks = W.Text(r, 11, T.text)
    r.picks:SetPoint("TOPLEFT", 46, -28)
    r.picks:SetPoint("TOPRIGHT", -8, -28)
    r.picks:SetWordWrap(false)
    r.time = CreateFrame("StatusBar", nil, r)
    r.time.cysOwn = true
    r.time:SetPoint("BOTTOMLEFT", 1, 1)
    r.time:SetPoint("BOTTOMRIGHT", -1, 1)
    r.time:SetHeight(2)
    r.time:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    r.time:SetMinMaxValues(0, 1)
    r:SetScript("OnEnter", RowTip)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    GL.MakeRollButtons(r)
    local prev
    for n = #ROLL_BUTTONS, 1, -1 do
        local b = r.cysBtns[ROLL_BUTTONS[n].key]
        b:SetSize(20, 20)
        r.last = r.last or b
        b.cysPrev, prev = prev, b
    end
    rows[i] = r
    return r
end

local function TimeLeft(it)
    if it.sample then return it.left end
    if it.over then return 0 end
    local left = it.ends and max(0, it.ends - GetTime()) or 0
    return it.total and it.total > 0 and min(1, left / it.total) or 0
end

local function PaintRow(r, it)
    r.cysItem, r.rollID, r.cysPreview, r.cysSample = it, not it.sample and it.id or nil, it.sample and true or nil, it.sample
    local q = it.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[it.quality]
    local qr, qg, qb = 1, 1, 1
    if q then qr, qg, qb = q.r, q.g, q.b end
    r.r, r.g, r.b = qr, qg, qb
    r.icon.tex:SetTexture(it.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    r.name:SetText((it.name or "...") .. ((it.count or 1) > 1 and (" x" .. it.count) or ""))
    r.name:SetTextColor(qr, qg, qb)
    if DB().qualityColors and q then
        W.SetBorder(r.icon.edges, { qr, qg, qb })
        r.time:SetStatusBarColor(qr, qg, qb, 0.85)
    else
        W.SetBorder(r.icon.edges, T.line)
        r.time:SetStatusBarColor(T.accent[1], T.accent[2], T.accent[3], 0.8)
    end
    r.picks:SetText(PickText(it))
    r.time:SetValue(TimeLeft(it) or 0)

    local open = not it.closed
    local counts = DB().rollCounts
    for _, def in ipairs(ROLL_BUTTONS) do
        local b = r.cysBtns[def.key]
        b:SetShown(open)
        b.cysCount:SetShown(open and counts)
        b:ClearAllPoints()
        if b.cysPrev then b:SetPoint("RIGHT", b.cysPrev, "LEFT", counts and -20 or -8, 0)
        else b:SetPoint("TOPRIGHT", counts and -22 or -8, -4) end
    end
    r.state:SetShown(not open)
    if open then
        if not it.sample then GL.RefreshRollButtons(r) end
        PaintCounts(r)
        for _, def in ipairs(ROLL_BUTTONS) do if not counts then r.cysBtns[def.key].cysCount:Hide() end end
        r.name:SetWidth(max(60, r:GetWidth() - 46 - (counts and 134 or 92)))
    else
        local text
        if it.win then
            local c = COLORS[it.win.kind or ""]
            text = ClassName(it.win.name, it.win.class) .. " won"
            if it.win.roll then text = text .. (c and ("  " .. Hex(c) .. LABELS[it.win.kind] .. "|r ") or "  ") .. it.win.roll end
        elseif it.over then text = "|cFF8A8F98" .. (it.lost and "Roll is over" or "Everyone passed") .. "|r"
        else
            local c = COLORS[it.mine or ""]
            text = c and ("You: " .. Hex(c) .. LABELS[it.mine] .. "|r") or "|cFF8A8F98Waiting for the others|r"
        end
        r.state:SetText(text)
        r.name:SetWidth(max(60, r:GetWidth() - 46 - 16 - (r.state:GetStringWidth() or 80)))
    end
end

function GL.PaintList()
    if not list then return end
    local on = DB().style == "list" and holder and #items > 0
    if not on then list:Hide() return end
    local width = DB().listWidth
    list:SetScale(DB().scale)
    local n = min(#items, MAX_ROWS)
    list:SetSize(width, HEAD_H + n * ROW_H + 1)
    -- away from the nearest edge: down in the top half of the screen, up in the bottom half
    local _, y = holder:GetCenter()
    local up = y and y * (holder:GetEffectiveScale() or 1) < UIParent:GetHeight() * (UIParent:GetEffectiveScale() or 1) / 2
    list:ClearAllPoints()
    if up then list:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", 0, 0) else list:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0) end
    local open, done = 0, 0
    for _, it in ipairs(items) do
        if it.over or it.closed then done = done + 1 else open = open + 1 end
    end
    list.title:SetText(open > 0 and ("Loot rolls, " .. open .. " to pick") or "Loot rolls")
    list.more:SetText(#items > n and ("+" .. (#items - n) .. " more") or "")
    list.x:SetShown(done > 0)
    list:Show()
    for i = 1, n do
        local r = MakeRow(i)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -HEAD_H - (i - 1) * ROW_H)
        r:SetWidth(width)
        PaintRow(r, items[i])
        r:Show()
    end
    for i = n + 1, #rows do rows[i]:Hide(); rows[i].cysItem, rows[i].rollID = nil, nil end
end
GL.PaintList = CysUICompat.Guard("Loot roll list", GL.PaintList)

-- one roll changed: its row in the list, or its box
function GL.PaintRoll(rollID)
    if ItemOf(rollID) then GL.PaintList() end
    for i = 1, 4 do
        local f = _G["GroupLootFrame" .. i]
        if f and f.rollID == rollID then PaintCounts(f) end
    end
end

--------------------------------------------------------------------------------
-- Rolls coming and going
--------------------------------------------------------------------------------
local function FillItem(it)
    local ok, texture, name, count, quality = pcall(GetLootRollItemInfo, it.id)
    if ok and Plain(name) then
        it.icon, it.name, it.count, it.quality = Plain(texture), Plain(name), Plain(count), Plain(quality)
    end
    if not it.link and GetLootRollItemLink then
        local okL, link = pcall(GetLootRollItemLink, it.id)
        link = okL and Plain(link)
        if type(link) == "string" then it.link = link end
    end
end

-- nothing moves under the mouse while you point at the list. A mouse that just rests there (while you turn the camera
-- or walk) doesn't count: it used to keep the window open for good.
local mouseX, mouseY, mouseAt
local function Pointing(now)
    local x, y = GetCursorPosition()
    if x ~= mouseX or y ~= mouseY then mouseX, mouseY, mouseAt = x, y, now end
    return list and list:IsMouseOver() and now - (mouseAt or now) < 4
end
-- everybody has picked: the winner is only a moment away
local function AllPicked(it)
    local r = rolls[it.id]
    if not r then return false end
    local n = #(r.need or {}) + #(r.greed or {}) + #(r.de or {}) + #(r.pass or {})
    if r.fromGame then return n > 0 and #r.wait == 0 end
    local group = GetNumGroupMembers() or 0
    return group > 1 and n >= group
end

local ticker
local function Tick()
    local now = GetTime()
    local changed, busy = false, Pointing(now)
    for i = #items, 1, -1 do
        local it = items[i]
        if not it.sample then
            if not it.name and not it.over then FillItem(it); changed = changed or it.name ~= nil end
            -- the time ran out, or everybody picked, and no result came in
            if not it.over then it.allAt = AllPicked(it) and (it.allAt or now) or nil end
            if not it.over and (it.ends and now > it.ends + 3 or it.allAt and now - it.allAt > 4) then it.lost = true; Finish(it, nil); changed = true end
            if it.over and not busy and now - it.overAt > DB().keep then
                rolls[it.id] = nil
                table.remove(items, i)
                changed = true
            end
        end
    end
    if changed then GL.PaintList()
    else
        for _, r in ipairs(rows) do if r.cysItem and r:IsShown() then r.time:SetValue(TimeLeft(r.cysItem) or 0) end end
    end
    if #items == 0 and ticker then ticker:Cancel(); ticker = nil end
end

local function AddItem(rollID, rollTime)
    if DB().style ~= "list" or not holder or ItemOf(rollID) then return end
    if GL.previewActive then GL.TogglePreview(false) end
    -- drops the history had already decided belong to earlier rolls
    EachDrop(function(key, d) if not taken[key] and (d.winner or Flag(d.allPassed)) then taken[key] = true end end)
    local total = tonumber(Plain(rollTime)) or 60000
    local left = GetLootRollTimeLeft and tonumber(Plain(GetLootRollTimeLeft(rollID)))
    if not left or left <= 0 or left > total then left = total end
    local it = { id = rollID, total = total / 1000, ends = GetTime() + left / 1000 }
    FillItem(it)
    BuildList()
    for i = 1, #items >= MAX_ROWS and #items or 0 do -- full: a finished item makes room
        if items[i].over then rolls[items[i].id] = nil; table.remove(items, i) break end
    end
    items[#items + 1] = it
    local ok, err = pcall(function() ReadHistory(); GL.PaintList() end)
    if not ok or not list:IsShown() then -- no row, so the game's own box has to stay
        table.remove(items)
        if not ok then CUI:Print("Loot roll list: " .. tostring(err)) end
    end
    if #items > MAX_ROWS and ItemOf(rollID) then table.remove(items) end -- past the last row: its box shows instead
    PlaceBoxes()
    if not ticker and #items > 0 then ticker = C_Timer.NewTicker(0.2, Tick) end
end

local function CloseItem(it)
    if it.closed then return end
    it.closed = true
    it.mine = it.mine or it.asked
end

local reading = false
local function ReadSoon()
    if reading or #items == 0 then return end
    reading = true
    C_Timer.After(0.1, function() reading = false; ReadHistory(); GL.PaintList() end)
end

local rollEvents = CreateFrame("Frame")
rollEvents:RegisterEvent("CHAT_MSG_LOOT")
rollEvents:RegisterEvent("START_LOOT_ROLL")
for _, e in ipairs({ "CANCEL_LOOT_ROLL", "CANCEL_ALL_LOOT_ROLLS", "LOOT_HISTORY_UPDATE_DROP", "LOOT_HISTORY_UPDATE_ENCOUNTER",
                     "LOOT_HISTORY_CLEAR_HISTORY" }) do
    pcall(rollEvents.RegisterEvent, rollEvents, e)
end
rollEvents:SetScript("OnEvent", function(self, event, a1, a2)
    if event == "START_LOOT_ROLL" then
        rolls[a1] = nil
        AddItem(a1, a2)
        C_Timer.After(0.2, function()
            for i = 1, 4 do
                local f = _G["GroupLootFrame" .. i]
                if f and f.rollID == a1 then GL.RefreshRollButtons(f); PaintCounts(f) end
            end
            PlaceBoxes()
        end)
    elseif event == "CANCEL_LOOT_ROLL" then
        local it = ItemOf(a1)
        if it then CloseItem(it); ReadSoon(); GL.PaintList() end
    elseif event == "CANCEL_ALL_LOOT_ROLLS" then
        for _, it in ipairs(items) do if not it.sample then CloseItem(it) end end
        ReadSoon()
        GL.PaintList()
    elseif event == "LOOT_HISTORY_CLEAR_HISTORY" then
        wipe(taken)
        for _, it in ipairs(items) do it.drop = nil end
    elseif event == "CHAT_MSG_LOOT" then
        if DB().enable then OnChatLoot(self, event, a1) end
    else
        ReadSoon()
    end
end)

-- after a /reload in the middle of a roll
function GL.StartList()
    if not GetActiveLootRollIDs then return end
    local ok, ids = pcall(GetActiveLootRollIDs)
    for _, id in ipairs(ok and type(ids) == "table" and ids or {}) do
        local okD, total = pcall(function() return C_Loot.GetLootRollDuration(id) end)
        AddItem(id, okD and total or nil)
    end
end

-- list <-> boxes, also in the middle of a roll
function GL.ApplyStyle()
    ApplyDimensions()
    if DB().style == "list" then GL.StartList() else wipe(items) end
    GL.PaintList()
    PlaceBoxes()
end

function GL.ListPreview(on)
    for i = #items, 1, -1 do if items[i].sample then table.remove(items, i) end end
    if on and holder then
        BuildList()
        local info = { Aelric = { class = "WARRIOR", roll = 87 }, Dagny = { class = "PALADIN", roll = 41 }, Brenna = { class = "HUNTER" },
            Corvin = { class = "ROGUE" }, Fenrick = { class = "SHAMAN" }, Maelis = { class = "MAGE" }, Orsa = { class = "PRIEST" } }
        items[#items + 1] = { id = -1, name = "Wristguards of Renown", icon = "Interface\\Icons\\INV_Bracer_07", quality = 3, left = 0.65,
            sample = { info = { Dagny = { class = "PALADIN" }, Brenna = info.Brenna, Corvin = info.Corvin, Fenrick = info.Fenrick },
                need = { "Dagny" }, greed = { "Brenna", "Corvin", "Fenrick" }, pass = { "Orsa" }, wait = { "Maelis" } } }
        items[#items + 1] = { id = -2, name = "Mask of the Unforgiven", icon = "Interface\\Icons\\INV_Misc_Bandana_03", quality = 3, left = 0.4,
            closed = true, mine = "greed", sample = { info = info, need = {}, greed = { "Corvin" }, pass = { "Orsa", "Maelis" }, wait = { "Brenna", "Dagny" } } }
        items[#items + 1] = { id = -3, name = "Cape of the Black Baron", icon = "Interface\\Icons\\INV_Misc_Cape_18", quality = 4, left = 0,
            closed = true, over = true, overAt = 0, win = { name = "Aelric", class = "WARRIOR", roll = 87, kind = "need" },
            sample = { info = info, need = { "Aelric", "Dagny" }, greed = { "Fenrick" }, pass = { "Orsa", "Maelis" } } }
    end
    GL.PaintList()
end

local function SkinGroupLootFrame(frame)
    if not frame or frame.cysSkinned then return end
    frame.cysSkinned = true

    -- Strip default Blizzard textures
    for _, region in ipairs({ frame:GetRegions() }) do
        if region:GetObjectType() == "Texture" then
            region:SetTexture(nil)
        end
    end

    if frame.SetBackdrop then pcall(frame.SetBackdrop, frame, nil) end
    -- Blizzard's own corner ornaments and frame art
    for _, key in ipairs({ "Border", "NineSlice", "BorderFrame" }) do
        local piece = frame[key]
        if piece and piece.SetAlpha then piece:SetAlpha(0) end
    end
    for _, child in ipairs({ frame:GetChildren() }) do
        if child ~= frame.Timer and child ~= frame.IconFrame and child:GetObjectType() == "Frame" and not child:IsObjectType("Button") then
            for _, r in ipairs({ child:GetRegions() }) do
                if r:GetObjectType() == "Texture" and r ~= frame.Icon then r:SetAlpha(0) end
            end
        end
    end

    -- Create CysUI Panel Background & Gold Border
    local panel = CreateFrame("Frame", nil, frame)
    panel:SetAllPoints(frame)
    panel:SetFrameLevel(max(frame:GetFrameLevel() - 1, 0))
    W.Texture(panel, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.95 }):SetAllPoints()
    frame.cysEdges = W.Border(panel, 1, T.border, "BORDER")

    -- Restyle the Timer Bar
    local timer = frame.Timer or _G[frame:GetName() .. "Timer"]
    if timer then
        timer:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        timer:SetStatusBarColor(T.accent[1], T.accent[2], T.accent[3], 0.8)
        if timer.Background then timer.Background:SetAlpha(0) end
        for _, r in ipairs({ timer:GetRegions() }) do
            if r:GetObjectType() == "Texture" and r ~= timer:GetStatusBarTexture() then r:SetAlpha(0) end
        end
        local bgm = timer:CreateTexture(nil, "BACKGROUND")
        bgm:SetAllPoints(); bgm:SetColorTexture(1, 1, 1, 0.08)
        if timer.Spark then timer.Spark:SetAlpha(0) end
    end

    -- Style Item Icon
    local icon = frame.Icon or _G[frame:GetName() .. "Icon"]
    if icon then
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end

    GL.MakeRollButtons(frame)

    frame:HookScript("OnShow", function(self)
        if GL.previewActive then GL.TogglePreview(false) end -- a real roll is here: the sample steps aside
        -- Blizzard's OnShow puts its dialog backdrop and corner art back on every roll
        if self.SetBackdrop then pcall(self.SetBackdrop, self, nil) end
        local n = self:GetName()
        for _, suffix in ipairs({ "Corner", "Decoration", "SlotTexture", "NameFrame" }) do
            local t = n and _G[n .. suffix]
            if t and t.SetAlpha then t:SetAlpha(0) end
        end
        GL.PlaceBox(self)
        GL.ColorByQuality(self)
        LayoutRollFrame(self)
        GL.RefreshRollButtons(self)
        PaintCounts(self)
        ParkBlizzardButtons(self)
        C_Timer.After(0, function() ParkBlizzardButtons(self); LayoutRollFrame(self); GL.RefreshRollButtons(self) end)
    end)
end

-- Border and timer bar take the colour of the item being rolled on (green / blue / purple...)
function GL.ColorByQuality(frame)
    if not frame or not frame.cysEdges then return end
    local c
    if DB().qualityColors and frame.rollID and GetLootRollItemInfo then
        local ok, _, _, _, quality = pcall(GetLootRollItemInfo, frame.rollID)
        c = ok and quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    end
    W.SetBorder(frame.cysEdges, c and { c.r, c.g, c.b } or T.border)
    local timer = frame.Timer or _G[frame:GetName() .. "Timer"]
    if timer then
        if c then timer:SetStatusBarColor(c.r, c.g, c.b, 0.85)
        else timer:SetStatusBarColor(T.accent[1], T.accent[2], T.accent[3], 0.8) end
    end
end

function GL.RecolorAll()
    for i = 1, 4 do GL.ColorByQuality(_G["GroupLootFrame" .. i]) end
    GL.PaintList()
end

-- Toggle function to preview Group Loot frame safely out of group
function GL.TogglePreview(forceState)
    if DB().style == "list" then
        if forceState == nil then forceState = not GL.previewActive end
        if GL.previewFrame then GL.previewFrame:Hide() end
        GL.previewActive = forceState and true or false
        GL.ListPreview(GL.previewActive)
        return
    end
    if forceState ~= nil then
        GL.previewActive = forceState
    else
        GL.previewActive = not GL.previewActive
    end

    -- Create a dedicated mock preview frame if it doesn't exist yet
    if not GL.previewFrame then
        GL.previewFrame = CreateFrame("Frame", "CysUI_GroupLootPreviewBox", UIParent)
        
        -- Style background texture matching your UI's configuration
        GL.previewFrame.bg = GL.previewFrame:CreateTexture(nil, "BACKGROUND")
        GL.previewFrame.bg:SetAllPoints()
        GL.previewFrame.bg:SetColorTexture(unpack(T.bg))
        
        -- Sharp gold border
        GL.previewFrame.border = W.Border(GL.previewFrame, 1, T.border, "BORDER")
        
        -- Mock Item Icon
        GL.previewFrame.icon = GL.previewFrame:CreateTexture(nil, "ARTWORK")
        GL.previewFrame.icon:SetPoint("TOPLEFT", GL.previewFrame, "TOPLEFT", 6, -6)
        GL.previewFrame.icon:SetPoint("BOTTOMLEFT", GL.previewFrame, "BOTTOMLEFT", 6, 6)
        GL.previewFrame.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        GL.previewFrame.icon:SetTexture("Interface\\Icons\\INV_Weapon_ShortBlade_11") -- Skinned Cavern Dagger texture
        
        -- Dynamic scale setup to maintain square proportions
        GL.previewFrame:SetScript("OnSizeChanged", function(self, width, height)
            if self.icon then
                self.icon:SetWidth(height - 12)
            end
            if self.cysBtns then GL.LayoutRollButtons(self) end
        end)

        -- The same roll buttons and counts a real roll gets, with made-up rollers
        local pf = GL.previewFrame
        pf.cysPreview = true
        pf.cysSample = { need = { "Aelric", "Dagny" }, greed = { "Brenna", "Corvin", "Fenrick" }, pass = {} }
        GL.MakeRollButtons(pf)
        GL.LayoutRollButtons(pf)

        -- Mock Text Label (Set to Blue/Rare item color text)
        pf.text = pf:CreateFontString(nil, "OVERLAY")
        pf.text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "OUTLINE")
        pf.text:SetPoint("LEFT", pf.icon, "RIGHT", 8, 2)
        pf.text:SetPoint("RIGHT", pf.cysBtns.need, "LEFT", -8, 0)
        pf.text:SetJustifyH("LEFT")
        pf.text:SetWordWrap(false)
        pf.text:SetText("Wristguards of Renown")
        pf.text:SetTextColor(0.0, 0.44, 0.87) -- Rare Quality Blue

        -- Mock Timer Bar simulation
        GL.previewFrame.timer = CreateFrame("StatusBar", nil, GL.previewFrame)
        GL.previewFrame.timer:SetPoint("BOTTOMLEFT", GL.previewFrame, "BOTTOMLEFT", 4, 2)
        GL.previewFrame.timer:SetPoint("BOTTOMRIGHT", GL.previewFrame, "BOTTOMRIGHT", -4, 2)
        GL.previewFrame.timer:SetHeight(4)
        GL.previewFrame.timer:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        GL.previewFrame.timer:SetStatusBarColor(unpack(T.accent))
        GL.previewFrame.timer:SetMinMaxValues(0, 100)
        GL.previewFrame.timer:SetValue(65)
    end

    if GL.previewActive then
        -- Match exact real measurements configured in options
        GL.previewFrame:SetSize(DB().customWidth, DB().customHeight)
        GL.previewFrame:SetScale(DB().scale)
        GL.previewFrame:ClearAllPoints()
        
        -- Anchor securely to your movable container link frame
        if holder then
            GL.previewFrame:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", 0, 0)
        else
            GL.previewFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        end
        
        GL.previewFrame:Show()
        GL.LayoutRollButtons(GL.previewFrame)
        PaintCounts(GL.previewFrame)
        CUI:Print("|cFF00FF00Group Loot Preview: ENABLED|r")
    else
        if GL.previewFrame then
            GL.previewFrame:Hide()
        end
        CUI:Print("|cFFFF9F43Group Loot Preview: DISABLED|r")
    end
end




function GL.Enable()
    if not DB().enable then return end

    -- Register Layout Movable Anchor for Group Loot (Need/Greed)
    holder = CreateFrame("Frame", "CysUI_GroupLootAnchor", UIParent)
    holder:SetSize(DB().customWidth, DB().customHeight)
    CUI:RegisterMovable(holder, "grouploot_box", "Group Loot", {
        point = "TOPLEFT", x = 16, y = -120,
        scalable = false,
        resizable = true, minW = 200, maxW = 600, minH = 40, maxH = 140,
        onResize = function(_, w, h)
            if DB().style == "list" then
                -- only while you drag it: at login the saved size can be the one for the boxes
                if CUI.layoutMode then DB().listWidth = max(300, floor(w + 0.5)); GL.PaintList() end
                return
            end
            DB().customWidth, DB().customHeight = math.floor(w + 0.5), math.floor(h + 0.5)
            if GL.ApplyDims then GL.ApplyDims() end
        end,
    })
    GL.ApplyDims = ApplyDimensions
    
    ApplyDimensions()

    -- Skin existing Blizzard GroupLoot frames (1 to 4) and anchor to movable holder
    for i = 1, 4 do
        local frame = _G["GroupLootFrame" .. i]
        if frame then
            SkinGroupLootFrame(frame)
            frame:SetSize(DB().customWidth, DB().customHeight)
            LayoutRollFrame(frame)
            
            -- Hook SetPoint directly on each frame so Blizzard can't override it
            hooksecurefunc(frame, "SetPoint", GL.PlaceBox)
        end
    end

    -- Hook layout updates when roll windows appear
    if hooksecurefunc and GroupLootContainer_Update then
        hooksecurefunc("GroupLootContainer_Update", function()
            if holder and not GL.previewActive then
                for i = 1, 4 do
                    local frame = _G["GroupLootFrame" .. i]
                    if frame and frame:IsShown() then
                        frame:SetSize(DB().customWidth, DB().customHeight)
                        LayoutRollFrame(frame)
                        GL.PlaceBox(frame)
                    end
                end
            end
        end)
    end
    GL.StartList()
end

CUI:RegisterModule({
    key = "grouploot",
    name = "Group Loot",
    addon = "CysUI",
    desc = "Need / Greed rolls in one list with who picked what and who won, or Blizzard's roll boxes in the Cys look.",
    onEnable = GL.Enable,
    open = function() CUI:OpenConfig("Loot") end,
})

CUI:RegisterPage("Loot", function(page)
    local db = DB()
    local width = 480

    -- the loot window (the "Items" box you click to pick up loot)
    W.Header(page, "Loot window", width):SetPoint("TOPLEFT", 0, -4)
    local skinsDB = function() return (CUI.Skins and CUI.Skins.DB) and CUI.Skins.DB() or {} end
    W.Dropdown(page, 240, { { "default", "Blizzard's spot" }, { "cursor", "At the mouse" }, { "fixed", "Fixed spot (move it)" } },
        function() return skinsDB().lootPos or "fixed" end,
        function(v)
            skinsDB().lootPos = v
            if CUI.Skins and CUI.Skins.ApplyLootCursorSetting then CUI.Skins.ApplyLootCursorSetting() end
            if v == "fixed" then CUI:Print("Loot window: fixed spot. Move it in /cui layout (Loot Window).") end
        end, "Opens at: "):SetPoint("TOPLEFT", 4, -40)

    -- group loot: one list, or Blizzard's boxes
    W.Header(page, "Group loot", width):SetPoint("TOPLEFT", 0, -130)
    local cb = W.Checkbox(page, "Cys's group loot (requires /reload)", function() return db.enable end, function(on) db.enable = on end)
    cb:SetPoint("TOPLEFT", 4, -160)
    W.Dropdown(page, 240, { { "list", "One list" }, { "boxes", "A box per item" } }, function() return db.style end,
        function(v)
            local on = GL.previewActive
            if on then GL.TogglePreview(false) end
            db.style = v
            GL.ApplyStyle()
            if on then GL.TogglePreview(true) end
        end, "Show rolls as: "):SetPoint("TOPLEFT", 4, -188)
    local previewBtn = W.Button(page, 150, 22, "Show an example")
    previewBtn:SetPoint("TOPLEFT", 254, -188)
    previewBtn:SetScript("OnClick", function() GL.TogglePreview() end)
    local cq = W.Checkbox(page, "Color by item quality", function() return db.qualityColors end,
        function(on) db.qualityColors = on; GL.RecolorAll() end)
    cq:SetPoint("TOPLEFT", 4, -220)
    local rc = W.Checkbox(page, "Show how many people picked Need, Greed and Pass beside each button", function() return db.rollCounts end,
        function(on)
            db.rollCounts = on
            ApplyDimensions()   -- the buttons spread out to make room for the numbers, or close up without them
            for i = 1, 4 do GL.PaintCounts(_G["GroupLootFrame" .. i]) end
            if GL.previewFrame then GL.LayoutRollButtons(GL.previewFrame); GL.PaintCounts(GL.previewFrame) end
            GL.PaintList()
        end)
    rc:SetPoint("TOPLEFT", 4, -246)
    local sc = W.Stepper(page, "Scale", function() return floor(db.scale * 100 + 0.5) end,
        function(v) db.scale = v / 100; ApplyDimensions(); GL.PaintList() end, 60, 150, 5, "%")
    sc:SetPoint("TOPLEFT", 4, -274)

    W.Header(page, "One list", width):SetPoint("TOPLEFT", 0, -314)
    local lw = W.Stepper(page, "List width", function() return db.listWidth end,
        function(v) db.listWidth = v; ApplyDimensions(); GL.PaintList() end, 300, 600, 10, " px")
    lw:SetPoint("TOPLEFT", 4, -346)
    local kp = W.Stepper(page, "Keep a finished item", function() return db.keep end, function(v) db.keep = v end, 5, 120, 5, " s")
    kp:SetPoint("TOPLEFT", 4, -376)

    W.Header(page, "A box per item", width):SetPoint("TOPLEFT", 0, -416)
    local w = W.Stepper(page, "Box width", function() return db.customWidth end,
        function(v) db.customWidth = v; ApplyDimensions() end, 200, 500, 10, " px")
    w:SetPoint("TOPLEFT", 4, -448)
    local h = W.Stepper(page, "Box height", function() return db.customHeight end,
        function(v) db.customHeight = v; ApplyDimensions() end, 40, 150, 5, " px")
    h:SetPoint("TOPLEFT", 4, -478)

    W.Notes(page, 4, -516, width, "", {
        { "One list", "every item in one window: your buttons, who picked what so far, and who won with which roll. Point at an item for everyone's roll." },
        { "Move it", "in /cui layout (Group Loot). It opens downward in the top half of the screen and upward in the bottom half." },
    })
end)
