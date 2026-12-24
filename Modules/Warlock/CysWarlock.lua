--------------------------------------------------------------------------------
-- Cys's UI - Warlock
--
--   * Curse button and Bane button (on WoW Forever a target can have one of each from you). Click casts the picked
--     one. Hold Alt and point at the button: the ones you know open beside it, a click makes that one the button's
--     spell. All of it runs through the game's own secure handlers, so it works in combat too.
--     From an action bar: a macro with /click CysCurseButton or /click CysBaneButton (the settings page makes them).
--   * Soul Shard limit: a small strip at your bags, only while you carry more shards than you set. One click
--     destroys one shard. Nothing is ever destroyed without a click.
-- Settings: /cui -> Curses & Shards.
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "warlock", name = "Curses & Shards", class = "WARLOCK",
    desc = "Warlock only: a Curse button and a Bane button that change spell with Alt + mouseover, in combat too, and a Soul Shard limit for your bags with a one-click way to destroy the extra ones.",
    open = function() CysUI:OpenConfig("Curses & Shards") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T
local Compat = CysUICompat
local Secret = Compat.Secret
local floor, max, min = math.floor, math.max, math.min

CysUIDB.warlock = CysUIDB.warlock or {}
local db = CysUIDB.warlock
for k, v in pairs({ curse = true, bane = true, show = "always", size = 36, shards = true, shardMax = 20, listSide = "auto" }) do
    if db[k] == nil then db[k] = v end
end
CysUICharDB = CysUICharDB or {}
CysUICharDB.warlock = CysUICharDB.warlock or {}
local picks = CysUICharDB.warlock -- what each button casts, per character: { curse = "Curse of Weakness", bane = ... }

--------------------------------------------------------------------------------
-- Curse and Bane buttons
--------------------------------------------------------------------------------
local ORDER = { "Curse of the Elements", "Curse of Recklessness", "Curse of Weakness", "Curse of Tongues", "Curse of Exhaustion",
                "Bane of Agony", "Bane of Doom", "Bane of Havoc" }
local RANK = {}
for i, n in ipairs(ORDER) do RANK[n] = i end
local MAX_CHOICES = 8
local ROW_W, ROW_H = 168, 26

local slots = {
    { key = "curse", word = "Curse", match = "^Curse of ", button = "CysCurseButton", macro = "Cys Curse" },
    { key = "bane",  word = "Bane",  match = "^Bane of ",  button = "CysBaneButton",  macro = "Cys Bane" },
}

local anchor = CreateFrame("Frame", "CysWarlockAnchor", UIParent)
anchor:SetSize(db.size * 2 + 4, db.size)
anchor:SetPoint("CENTER", UIParent, "CENTER", -200, 40)
CUI:RegisterMovable(anchor, "warlock", "Curse & Bane", { point = "CENTER", x = -200, y = 40, pinOutOfCombat = true })

local holder = CreateFrame("Frame", "CysWarlockBar", anchor, "SecureHandlerStateTemplate")
holder:SetAllPoints()

-- opens a list and lets the game close it again shortly after the mouse has left both the button and the list
local OPEN = [=[
    local l = self:GetFrameRef("list")
    if l and l:GetAttribute("cys-count") > 1 then
        l:Show()
        l:RegisterAutoHide(0.4)
        l:AddToAutoHide(self)
    end
]=]
local ON_ENTER = "if not IsAltKeyDown() then return end\n" .. OPEN
-- Alt pressed while the mouse is already on a button
local ON_ALT = [=[
    if newstate ~= "on" then return end
    for i = 1, 2 do
        local b = self:GetFrameRef("slot" .. i)
        if b and b:IsVisible() and b:IsUnderMouse(true) then
            self:RunFor(b, self:GetAttribute("cys-open"))
        end
    end
]=]
local PICK = [=[
    self:GetFrameRef("main"):SetAttribute("*spell1", self:GetAttribute("cys-spell"))
    self:GetParent():Hide()
]=]

local function Icon(spell)
    local f = C_Spell and C_Spell.GetSpellTexture or GetSpellTexture
    local ok, tex = pcall(f, spell)
    return ok and tex or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local macrosPending, applyPending = false, false
local function SyncMacros() -- a macro on your bars shows the icon of what the button casts now
    if InCombatLockdown() then macrosPending = true return end
    macrosPending = false
    for _, s in ipairs(slots) do
        local i = GetMacroIndexByName(s.macro)
        if i and i > 0 and s.now then
            local body = "#showtooltip " .. s.now .. "\n/click " .. s.button
            local ok, _, _, now = pcall(GetMacroInfo, i)
            if ok and now ~= body then pcall(EditMacro, i, s.macro, "INV_Misc_QuestionMark", body) end
        end
    end
end

local function UpdateCD(s)
    local spell = s.now
    local dur
    if spell and C_Spell and C_Spell.GetSpellCooldownDuration then
        local ok, d = pcall(C_Spell.GetSpellCooldownDuration, spell, true)
        dur = ok and d or nil
    end
    if not (dur and s.b.cd.SetCooldownFromDurationObject and pcall(s.b.cd.SetCooldownFromDurationObject, s.b.cd, dur, true)) then
        s.b.cd:Clear()
    end
end

local function PaintSlot(s)
    s.b.icon:SetTexture(Icon(s.now))
    for _, c in ipairs(s.rows) do
        local on = c.spell == s.now
        c.name:SetTextColor(unpack(on and T.accent or T.text))
        c.mark:SetShown(on)
    end
    UpdateCD(s)
end

-- How many things you can click sit where the list would open (below or above the button)
local function Blocked(s, down)
    local x, bottom, _, high = s.b:GetRect()
    if not x or Secret(x) or Secret(bottom) then return 0 end
    local k = s.b:GetEffectiveScale()
    local w, h = s.list:GetWidth() * k, s.list:GetHeight() * k
    local x1, x2 = x * k + 2, x * k + w - 2
    local y1 = down and (bottom - 2) * k - h or (bottom + high + 2) * k
    local y2 = y1 + h - 2
    y1 = y1 + 2
    if y1 < 0 or y2 > UIParent:GetHeight() * UIParent:GetEffectiveScale() then return 1000 end -- off the screen
    local n = 0
    local function Check(f)
        if f:IsForbidden() or not f:IsVisible() or not f:IsMouseEnabled() or f:GetEffectiveAlpha() < 0.05 then return end
        local l, b, fw, fh = f:GetRect()
        if not l or Secret(l) or Secret(b) or Secret(fw) or Secret(fh) then return end
        local e = f:GetEffectiveScale()
        l, b, fw, fh = l * e, b * e, fw * e, fh * e
        if fw < 4 or fh < 4 or fw > 700 * k or fh > 500 * k then return end -- (the big ones are backgrounds)
        if l >= x2 or l + fw <= x1 or b >= y2 or b + fh <= y1 then return end
        local p = f
        while p do
            if p == anchor or p == GameTooltip then return end
            p = p:GetParent()
        end
        n = n + 1
    end
    local f = EnumerateFrames()
    while f do
        pcall(Check, f)
        f = EnumerateFrames(f)
    end
    return n
end

local function PlaceList(s, fresh) -- the side you picked; Automatic = below, or above when something is in the way below
    if InCombatLockdown() then return end
    local side = db.listSide
    if side ~= "up" and side ~= "down" then
        local now = GetTime()
        if fresh or not s.side or now > (s.sideAt or 0) + 3 then -- looking at every frame isn't free: at most every 3 seconds
            s.sideAt = now
            local below = Blocked(s, true)
            s.side = (below > 0 and Blocked(s, false) < below) and "up" or "down"
        end
        side = s.side
    end
    s.up = side == "up"
    s.list:ClearAllPoints()
    s.list:SetPoint(s.up and "BOTTOMLEFT" or "TOPLEFT", s.b, s.up and "TOPLEFT" or "BOTTOMLEFT", 0, s.up and 2 or -2)
end

-- the highest rank you know of each Curse and Bane: that is the one the buttons cast, and the one the tooltips show
local ids = {}
local function ReadIDs()
    local B, best = C_SpellBook, {}
    wipe(ids)
    if not (B and B.GetNumSpellBookSkillLines and B.GetSpellBookItemInfo) then return end
    local SPELL = Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
    for t = 1, B.GetNumSpellBookSkillLines() or 0 do
        local line = B.GetSpellBookSkillLineInfo(t)
        for i = line and line.itemIndexOffset + 1 or 1, line and line.itemIndexOffset + line.numSpellBookItems or 0 do
            local ok, info = pcall(B.GetSpellBookItemInfo, i, Enum.SpellBookSpellBank.Player)
            if ok and info and info.name and info.spellID and (not SPELL or info.itemType == SPELL)
                and (info.name:find(slots[1].match) or info.name:find(slots[2].match)) then
                local sub = info.subName
                if not sub or sub == "" then sub = C_Spell and C_Spell.GetSpellSubtext and C_Spell.GetSpellSubtext(info.spellID) end
                local rank = tonumber((sub or ""):match("(%d+)")) or 1
                if rank >= (best[info.name] or 0) then best[info.name], ids[info.name] = rank, info.spellID end
            end
        end
    end
end

-- for the Cooldown Manager's icons that follow these buttons (CysCooldowns.lua)
CUI.WarlockPicks = {
    Kind = function(name) -- "curse", "bane" or nil
        if type(name) ~= "string" or Secret(name) then return end
        for _, s in ipairs(slots) do if name:find(s.match) then return s.key end end
    end,
    -- the spell ID on that button now, and every one you know
    Now = function(kind) for _, s in ipairs(slots) do if s.key == kind then return s.now and ids[s.now] end end end,
    All = function(kind)
        local out = {}
        for _, s in ipairs(slots) do
            if s.key == kind then for _, name in ipairs(s.known) do out[#out + 1] = ids[name] end end
        end
        return out
    end,
}

-- the game's own tooltip for a spell; its name when the game has none
local function SpellTip(name)
    if not (ids[name] and pcall(GameTooltip.SetSpellByID, GameTooltip, ids[name])) then
        GameTooltip:AddLine(name, 1, 0.82, 0)
    end
end

local function RowTip(s, c) -- beside the list, so it covers none of the choices
    if not c.spell then return end
    local right = s.list:GetRight()
    local left = right and right * s.list:GetEffectiveScale() > UIParent:GetWidth() * UIParent:GetEffectiveScale() * 0.7
    GameTooltip:SetOwner(c, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    GameTooltip:SetPoint(left and "TOPRIGHT" or "TOPLEFT", c, left and "TOPLEFT" or "TOPRIGHT", left and -6 or 6, 0)
    SpellTip(c.spell)
    GameTooltip:AddLine(c.spell == s.now and "On the button now" or "Click to put it on the button", 0.63, 0.65, 0.69)
    GameTooltip:Show()
end

local function Tip(s) -- always on the other side of the button than the list, and gone while the list is open
    if not s.now or s.list:IsShown() then return end
    GameTooltip:SetOwner(s.b, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    GameTooltip:SetPoint(s.up and "TOPLEFT" or "BOTTOMLEFT", s.b, s.up and "BOTTOMLEFT" or "TOPLEFT", 0, s.up and -4 or 4)
    SpellTip(s.now)
    GameTooltip:AddLine("Click to cast on your target", 0.95, 0.95, 0.95)
    if #s.known > 1 then GameTooltip:AddLine("Hold Alt here to pick another " .. s.word, 0.63, 0.65, 0.69) end
    GameTooltip:Show()
end

for i, s in ipairs(slots) do
    s.known, s.rows = {}, {}
    local b = CreateFrame("Button", s.button, holder, "SecureActionButtonTemplate, SecureHandlerEnterLeaveTemplate")
    s.b = b
    b:RegisterForClicks("AnyUp")
    b:SetAttribute("useOnKeyDown", false)
    b:SetAttribute("*type1", "spell")
    W.Texture(b, "BACKGROUND", T.field):SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetPoint("TOPLEFT", 1, -1)
    b.cd:SetPoint("BOTTOMRIGHT", -1, 1)
    if b.cd.SetDrawEdge then b.cd:SetDrawEdge(false) end
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints(b.icon)
    b.hl:SetColorTexture(1, 1, 1, 0.12)
    W.Border(b, 1, T.tint, "OVERLAY")

    local l = CreateFrame("Frame", s.button .. "List", b, "SecureHandlerShowHideTemplate")
    s.list = l
    l:SetFrameStrata("DIALOG")
    l:SetAttribute("cys-count", 0)
    l:EnableMouse(true)
    W.Texture(l, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.95 }):SetAllPoints()
    W.Border(l, 1, T.tint, "BORDER")
    l:Hide()
    l:SetAttribute("_onhide", [=[ self:Hide() ]=]) -- the bar hid with the list open: don't come back open

    l:HookScript("OnShow", function() if GameTooltip:GetOwner() == b then GameTooltip:Hide() end end)

    SecureHandlerSetFrameRef(b, "list", l)
    SecureHandlerSetFrameRef(holder, "slot" .. i, b)
    b:SetAttribute("_onenter", ON_ENTER)
    b:HookScript("OnEnter", function() PlaceList(s); Tip(s) end)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    -- a pick, in combat or out of it, ends up here: remember it and show it
    b:HookScript("OnAttributeChanged", function(_, name, value)
        if name ~= "*spell1" or not value then return end
        s.now = value
        if not s.standIn then picks[s.key] = value end
        PaintSlot(s)
        if CUI.CooldownPicksChanged then CUI.CooldownPicksChanged() end
        if GameTooltip:IsShown() and GameTooltip:GetOwner() == b then Tip(s) end
        SyncMacros()
    end)
end
holder:SetAttribute("cys-open", OPEN)
holder:SetAttribute("_onstate-alt", ON_ALT)
RegisterStateDriver(holder, "alt", "[mod:alt] on; off")

local function Row(s, i)
    local c = s.rows[i]
    if c then return c end
    c = CreateFrame("Button", nil, s.list, "SecureHandlerClickTemplate")
    c:RegisterForClicks("AnyUp")
    c:SetSize(ROW_W - 2, ROW_H)
    c:SetPoint("TOPLEFT", 1, -1 - (i - 1) * ROW_H)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(ROW_H - 6, ROW_H - 6)
    c.icon:SetPoint("LEFT", 4, 0)
    c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    c.name = W.Text(c, 12, T.text)
    c.name:SetPoint("LEFT", c.icon, "RIGHT", 7, 0)
    c.name:SetPoint("RIGHT", -4, 0)
    c.name:SetWordWrap(false)
    c.mark = W.Texture(c, "ARTWORK", T.accent)
    c.mark:SetPoint("TOPLEFT")
    c.mark:SetPoint("BOTTOMLEFT")
    c.mark:SetWidth(2)
    c.hl = c:CreateTexture(nil, "HIGHLIGHT")
    c.hl:SetAllPoints()
    c.hl:SetColorTexture(1, 1, 1, 0.08)
    SecureHandlerSetFrameRef(c, "main", s.b)
    c:SetAttribute("_onclick", PICK)
    c:HookScript("OnEnter", function() RowTip(s, c) end)
    c:HookScript("OnLeave", function() if GameTooltip:GetOwner() == c then GameTooltip:Hide() end end)
    c:HookScript("OnHide", function() if GameTooltip:GetOwner() == c then GameTooltip:Hide() end end)
    s.rows[i] = c
    return c
end

local function Apply()
    if InCombatLockdown() then applyPending = true return end
    applyPending = false
    local spells = Compat.KnownSpells()
    pcall(ReadIDs)
    local x, S = 0, db.size
    for _, s in ipairs(slots) do
        wipe(s.known)
        for name in pairs(spells) do
            if type(name) == "string" and name:find(s.match) then s.known[#s.known + 1] = name end
        end
        table.sort(s.known, function(a, b)
            local ra, rb = RANK[a] or 99, RANK[b] or 99
            if ra ~= rb then return ra < rb end
            return a < b
        end)
        local n = min(#s.known, MAX_CHOICES)
        for i = 1, n do
            local c = Row(s, i)
            c.spell = s.known[i]
            c:SetAttribute("cys-spell", c.spell)
            c.icon:SetTexture(Icon(c.spell))
            c.name:SetText(c.spell)
            c:Show()
        end
        for i = n + 1, #s.rows do s.rows[i].spell = nil; s.rows[i]:Hide() end
        s.list:SetAttribute("cys-count", n)
        s.list:SetSize(ROW_W, max(1, n) * ROW_H + 2)

        if n > 0 then -- (the spell book can be empty for a moment at login: that never touches your pick)
            local pick = picks[s.key]
            -- your pick isn't known right now (another talent set): the first one stands in, your pick stays saved
            s.standIn = not (pick and spells[pick])
            if s.standIn then pick = s.known[1] end
            if s.b:GetAttribute("*spell1") ~= pick then s.b:SetAttribute("*spell1", pick) else PaintSlot(s) end
            s.standIn = nil
        end
        local on = db[s.key] and n > 0
        s.b:SetShown(on and true or false)
        if on then
            s.b:SetSize(S, S)
            s.b:ClearAllPoints()
            s.b:SetPoint("TOPLEFT", holder, "TOPLEFT", x, 0)
            x = x + S + 4
            PlaceList(s)
        end
    end
    anchor:SetSize(max(S, x - 4), S)
    if CUI.CooldownPicksChanged then CUI.CooldownPicksChanged() end
    RegisterStateDriver(holder, "visibility", db.show == "fight" and "[combat] show; [harm,nodead] show; hide" or "show")
end

local function MakeMacro(s)
    if InCombatLockdown() then CUI:Print("Macros can't be made in combat.") return end
    if not s.now then CUI:Print("You don't know a " .. s.word .. " yet.") return end
    local i = GetMacroIndexByName(s.macro)
    if not i or i == 0 then
        local ok, made = pcall(CreateMacro, s.macro, "INV_Misc_QuestionMark", "/click " .. s.button, true)
        if not (ok and made) then CUI:Print("Your character macros are full.") return end
    end
    SyncMacros()
    i = GetMacroIndexByName(s.macro)
    if i and i > 0 and not (CursorHasItem and CursorHasItem()) then PickupMacro(i) end
    CUI:Print("Drop the \"" .. s.macro .. "\" macro on your bar. It always casts what the " .. s.word .. " button is set to.")
end

--------------------------------------------------------------------------------
-- Soul Shard limit
--------------------------------------------------------------------------------
local SHARD = 6265
local SOUL_BAG = 4 -- the bag family of soul bags
local Cn = C_Container
local strip
local busy = 0

local function ShardCount()
    local f = C_Item and C_Item.GetItemCount or GetItemCount
    local n = f(SHARD)
    return type(n) == "number" and not Secret(n) and n or 0
end

-- the next one to go: from ordinary bags first (those cost you loot space), the last slot first
local function FindShard()
    local inSoulBag
    for bag = NUM_BAG_SLOTS or 4, 0, -1 do
        local _, family = Cn.GetContainerNumFreeSlots(bag)
        for slot = Cn.GetContainerNumSlots(bag) or 0, 1, -1 do
            local info = Cn.GetContainerItemInfo(bag, slot)
            if info and info.itemID == SHARD and not info.isLocked then
                if family ~= SOUL_BAG then return bag, slot end
                inSoulBag = inSoulBag or { bag, slot }
                break
            end
        end
    end
    if inSoulBag then return inSoulBag[1], inSoulBag[2] end
end

local function DestroyOne() -- only ever from a click on the strip: the game allows one item per click
    if InCombatLockdown() or GetTime() < busy or ShardCount() <= db.shardMax then return end
    if GetCursorInfo() then CUI:Print("Put down what is on your cursor first.") return end
    local bag, slot = FindShard()
    if not bag then return end
    Cn.PickupContainerItem(bag, slot)
    local kind, id = GetCursorInfo()
    if kind == "item" and id == SHARD then
        busy = GetTime() + 1 -- until the bags have updated
        DeleteCursorItem()
    else
        ClearCursor()
    end
end

local function PlaceStrip()
    local bags = _G.CysBagsFrame
    strip:ClearAllPoints()
    if not bags then strip:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4) return end
    -- under the bags and whatever hangs there; on top of it all when there is no room below
    local scale = bags:GetEffectiveScale()
    local bottom, top = bags:GetBottom(), bags:GetTop()
    if not (bottom and top) then strip:SetPoint("TOPLEFT", bags, "BOTTOMLEFT", 0, -4) return end
    local low, high = bottom, top
    for _, f in ipairs({ _G.CysConsumeBar or false, _G.CysConsumeBarTab or false }) do
        if f and f:IsVisible() and f:GetBottom() then
            local k = f:GetEffectiveScale() / scale
            -- only when it really sits at the bags
            if f:GetBottom() * k < top + 60 and f:GetTop() * k > bottom - 60 then
                low, high = min(low, f:GetBottom() * k), max(high, f:GetTop() * k)
            end
        end
    end
    if low * scale / UIParent:GetEffectiveScale() > 32 then
        strip:SetPoint("TOPLEFT", bags, "BOTTOMLEFT", 0, low - bottom - 4)
    else
        strip:SetPoint("BOTTOMLEFT", bags, "TOPLEFT", 0, high - top + 4)
    end
end

local function StripTip()
    GameTooltip:SetOwner(strip, "ANCHOR_TOP")
    GameTooltip:AddLine("Soul Shards", 1, 0.82, 0)
    GameTooltip:AddLine("You carry more than your limit of " .. db.shardMax .. ".", 0.95, 0.95, 0.95)
    GameTooltip:AddLine("Each click destroys one, ordinary bags first.", 0.63, 0.65, 0.69)
    GameTooltip:AddLine("Right-click: change the limit or switch this off", 0.63, 0.65, 0.69)
    GameTooltip:Show()
end

local function UpdateStrip()
    local bags = _G.CysBagsFrame
    if bags and not bags.cysShardHook then
        bags.cysShardHook = true
        bags:HookScript("OnShow", function() C_Timer.After(0, UpdateStrip) end)
    end
    local n = ShardCount()
    local want = db.shards and n > db.shardMax and not InCombatLockdown() and (not bags or bags:IsShown())
    if not want then
        if strip then strip:Hide() end
        return
    end
    if not strip then
        strip = CreateFrame("Button", "CysShardStrip", bags or UIParent)
        strip:SetSize(212, 24)
        W.Texture(strip, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.95 }):SetAllPoints()
        W.Border(strip, 1, T.tint, "OVERLAY")
        strip.icon = strip:CreateTexture(nil, "ARTWORK")
        strip.icon:SetSize(18, 18)
        strip.icon:SetPoint("LEFT", 3, 0)
        strip.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        strip.icon:SetTexture("Interface\\Icons\\INV_Misc_Gem_Amethyst_02")
        strip.text = W.Text(strip, 12, T.text)
        strip.text:SetPoint("LEFT", strip.icon, "RIGHT", 7, 0)
        strip.act = W.Text(strip, 12, { 1, 0.42, 0.37 }, "RIGHT")
        strip.act:SetPoint("RIGHT", -8, 0)
        strip.act:SetText("Destroy one")
        strip.hl = strip:CreateTexture(nil, "HIGHLIGHT")
        strip.hl:SetAllPoints()
        strip.hl:SetColorTexture(1, 1, 1, 0.07)
        strip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        strip:SetScript("OnClick", function(_, mouse)
            if mouse == "RightButton" then CUI:OpenConfig("Curses & Shards") else DestroyOne() end
        end)
        strip:SetScript("OnEnter", StripTip)
        strip:SetScript("OnLeave", function() GameTooltip:Hide() end)
        local wait = 0
        strip:SetScript("OnUpdate", function(_, e) -- the bags can be dragged, the consumable bar folds
            wait = wait + e
            if wait > 0.2 then wait = 0; PlaceStrip() end
        end)
    end
    strip.text:SetText("Soul Shards " .. n .. " / " .. db.shardMax)
    PlaceStrip()
    strip:Show()
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
local soon
local function Soon()
    if soon then return end
    soon = true
    C_Timer.After(0.3, function() soon = nil; Apply(); SyncMacros() end)
end
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "SPELL_UPDATE_COOLDOWN",
                     "BAG_UPDATE_DELAYED", "UPDATE_MACROS" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, e)
    if e == "SPELL_UPDATE_COOLDOWN" then
        for _, s in ipairs(slots) do if s.b:IsShown() then UpdateCD(s) end end
    elseif e == "BAG_UPDATE_DELAYED" then
        busy = 0
        UpdateStrip()
    elseif e == "PLAYER_REGEN_DISABLED" then
        if strip then strip:Hide() end
    elseif e == "PLAYER_REGEN_ENABLED" then
        if applyPending then Apply() end
        if macrosPending then SyncMacros() end
        UpdateStrip()
    elseif e == "UPDATE_MACROS" then
        SyncMacros()
    else
        Soon()
        if e == "PLAYER_ENTERING_WORLD" then UpdateStrip() end
    end
end)
Apply()

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Curses & Shards", function(page)
    local width = 480
    local y = -4
    local function Head(text) W.Header(page, text, width):SetPoint("TOPLEFT", 0, y) y = y - 32 end
    local function Check(text, key, after)
        W.Checkbox(page, text, function() return db[key] end, function(v) db[key] = v and true or false; after() end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    Head("Curse and Bane buttons")
    Check("Curse button", "curse", Apply)
    Check("Bane button (Agony, Doom, Havoc)", "bane", Apply)
    y = y - 4
    W.Dropdown(page, 300, { { "always", "Show: Always" }, { "fight", "Show: In combat or with an enemy targeted" } },
        function() return db.show end, function(v) db.show = v; Apply() end):SetPoint("TOPLEFT", 4, y)
    y = y - 36
    W.Dropdown(page, 300, { { "auto", "List opens: Automatic (where there is room)" }, { "down", "List opens: Below the button" }, { "up", "List opens: Above the button" } },
        function() return db.listSide end, function(v)
            db.listSide = v
            for _, s in ipairs(slots) do PlaceList(s, true) end
        end):SetPoint("TOPLEFT", 4, y)
    y = y - 36
    W.Stepper(page, "Button size", function() return db.size end, function(v) db.size = v; Apply() end, 24, 56, 2, ""):SetPoint("TOPLEFT", 4, y)
    y = y - 36
    for i, s in ipairs(slots) do
        local b = W.Button(page, 150, 24, s.word .. " macro")
        b:SetPoint("TOPLEFT", 4 + (i - 1) * 160, y)
        b:SetScript("OnClick", function() MakeMacro(s) end)
    end
    y = y - 42

    Head("Soul Shards")
    Check("Soul Shard limit on (shows at my bags when I carry too many)", "shards", UpdateStrip)
    W.Stepper(page, "Most shards to carry", function() return db.shardMax end, function(v) db.shardMax = v; UpdateStrip() end, 0, 60, 1, "")
        :SetPoint("TOPLEFT", 4, y)
    y = y - 40

    W.Notes(page, 4, y, width, "", {
        { "Change the spell", "hold Alt and point at the button, then click another Curse or Bane. Works in combat. Each character remembers its own." },
        { "On your action bars", "the macro buttons put a macro on your cursor. Drop it on a bar: it casts whatever the button is set to. In a fight its icon catches up when the fight ends." },
        { "Soul Shards", "over your limit, a strip shows at the open bags. Each click destroys one shard, from ordinary bags before the soul bag. Nothing is destroyed without a click." },
    })
end, nil, "WARLOCK")

    end,
})
