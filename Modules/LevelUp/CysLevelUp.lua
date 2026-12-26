--------------------------------------------------------------------------------
-- Cys's UI - Level-Up Spells
--
-- When you level up a pop-up shows once: your level, talent points and the spells new at that level.
-- The box (/cuilevel, CysUI Home, and at your trainer if you want) lists everything worth buying right now, with
-- the reason for each. It reads your spellbook, so spells you already have are left out, and anything you
-- skipped on an earlier visit stays on the list. The guides are one file per class.
--
--   /cuilevel        show the box now          /cuilevel 30   preview what you would buy at level 30
--   /cuilevel pop    an example of the pop-up
--   /cuiscan         at a class trainer: save the trainer's spells (levels, costs) to SavedVariables and
--                    check the guide's levels against the real ones
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local DEFAULTS = { onLevel = true, onTrainer = false, hold = 5, popSize = "medium", showNotes = false, char = {}, follow = {}, asked = {}, askedDual = {} } -- char / follow / asked / askedDual: per character

local function DB()
    CysUIDB = CysUIDB or {}
    CysUIDB.levelup = CysUIDB.levelup or {}
    local db = CysUIDB.levelup
    -- 0.58.67: the box no longer opens by itself (once; the switch for the trainer is still there)
    if not db.popup then db.popup = 1; db.onTrainer = false end
    -- 0.58.70: 5 seconds instead of 8 (once; pick another time on the page)
    if db.popup < 2 then db.popup = 2; if db.hold == 8 then db.hold = 5 end end
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then
            if type(v) == "table" then db[k] = {} else db[k] = v end
        end
    end
    return db
end

--------------------------------------------------------------------------------
-- Guides
--------------------------------------------------------------------------------
-- A class with no written guide yet (WoW Forever): every spell its trainer teaches, from the spell ranks the
-- class trainer showed (Cys's Spell Ranks saves them) plus the spells the spellbook lists as still to come.
-- No reasons and no skips, but the right levels for every class.
local function TrainerGuide(cls)
    local g = { key = "trainer", name = "Every trainer spell", spec = "All", client = "Forever", spells = {}, skips = {},
                generated = true }
    local seen = {}
    local function Add(name, rank, level)
        if not name or not level or level < 1 then return end
        local k = name .. ":" .. (rank or 0)
        if seen[k] then return end
        seen[k] = true
        g.spells[#g.spells + 1] = { level = level, spell = name, rank = rank }
    end
    local saved = CysUIDB and CysUIDB.ranks and CysUIDB.ranks.trainer and CysUIDB.ranks.trainer[cls]
    for _, row in pairs(saved and saved.rows or {}) do
        if type(row) == "table" then Add(row.n, row.r, tonumber(row.l)) end
    end
    if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook.GetSpellBookItemLevelLearned
        and Enum and Enum.SpellBookSpellBank and Enum.SpellBookItemType then
        local bank, FUTURE = Enum.SpellBookSpellBank.Player, Enum.SpellBookItemType.FutureSpell
        for s = 1, C_SpellBook.GetNumSpellBookSkillLines() do
            local line = C_SpellBook.GetSpellBookSkillLineInfo(s)
            if line and not line.isGuild and not line.offSpecID then
                for i = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
                    local ok, info = pcall(C_SpellBook.GetSpellBookItemInfo, i, bank)
                    if ok and info and info.itemType == FUTURE and info.name and info.name ~= "" then
                        local okL, lvl = pcall(C_SpellBook.GetSpellBookItemLevelLearned, i, bank)
                        Add(info.name, tonumber((info.subName or ""):match("(%d+)")), okL and tonumber(lvl))
                    end
                end
            end
        end
    end
    return g
end

local function ClassGuides()
    local _, cls = UnitClass("player")
    local list = (CUI.LevelGuides and CUI.LevelGuides[cls]) or {}
    if #list == 0 then list = { TrainerGuide(cls) } end
    return list, cls
end

local function CharKey()
    return (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
end

local function GuideLabel(g)
    return g.name .. (g.role and (" (" .. g.role .. ")") or "")
end

-- The talent tree with the most points in it, as the guides name it ("Feral"); nil = no points, a tie, or the game
-- doesn't say. With two talent specs this is the active one. Read once per frame at most.
local SPECS = { -- the trees in order, for a game language where their names don't match ours
    DRUID = { "Balance", "Feral", "Restoration" }, HUNTER = { "Beast Mastery", "Marksmanship", "Survival" },
    MAGE = { "Arcane", "Fire", "Frost" }, PALADIN = { "Holy", "Protection", "Retribution" },
    PRIEST = { "Discipline", "Holy", "Shadow" }, ROGUE = { "Assassination", "Combat", "Subtlety" },
    SHAMAN = { "Elemental", "Enhancement", "Restoration" }, WARLOCK = { "Affliction", "Demonology", "Destruction" },
    WARRIOR = { "Arms", "Fury", "Protection" },
}
local function ReadLead(cls)
    local specs = SPECS[cls]
    local cfg = C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_ClassTalents.GetActiveConfigID()
    local ci = specs and cfg and C_Traits.GetConfigInfo(cfg)
    local tree = ci and ci.treeIDs and ci.treeIDs[1]
    if not tree then return end
    local groups, byID = {}, {}
    for _, d in ipairs(C_Traits.GetGroupDisplayInfoByTreeID(tree) or {}) do
        local t = { name = (d.displayName or ""):lower(), order = d.orderIndex or 0, points = 0 }
        groups[#groups + 1] = t
        byID[d.groupID] = t
    end
    table.sort(groups, function(a, b) return a.order < b.order end)
    for _, id in ipairs(C_Traits.GetTreeNodes(tree) or {}) do
        local n = C_Traits.GetNodeInfo(cfg, id)
        if n and (n.ranksPurchased or 0) > 0 then
            for _, gid in ipairs(n.groupIDs or {}) do
                if byID[gid] then byID[gid].points = byID[gid].points + n.ranksPurchased break end
            end
        end
    end
    local best, second = nil, 0
    for i, t in ipairs(groups) do
        t.index = i
        if not best or t.points > best.points then
            second = best and best.points or 0
            best = t
        elseif t.points > second then second = t.points end
    end
    if not best or best.points <= second then return end
    for _, s in ipairs(specs) do
        if best.name:find(s:lower(), 1, true) then return s end -- "Feral Combat" is Feral
    end
    return #groups == #specs and specs[best.index] or nil
end
local leadAt, leadIs
local function LeadSpec(cls)
    local now = GetTime()
    if leadAt ~= now then
        local ok, s = pcall(ReadLead, cls)
        leadAt, leadIs = now, ok and s or nil
    end
    return leadIs
end

-- the guide for a talent tree: the one you picked when a tree has two (Feral: cat or bear), else the plain one
local function GuideFor(list, spec, pick)
    local plain, any
    for _, g in ipairs(list) do
        if g.spec == spec then
            if g.key == pick then return g end
            if not g.role then plain = plain or g end
            any = any or g
        end
    end
    return plain or any
end

-- Does the guide go by your talents? `follow` = "talents" or "fixed". A pick from before this existed stays fixed
-- only if it differs from your talents (a Shadow Priest who starts in Discipline picked Shadow for a reason).
local function ByTalents(list, cls)
    local db, key = DB(), CharKey()
    if list[1].generated then return false end
    if not db.follow[key] then
        local pick, lead = db.char[key], LeadSpec(cls)
        if not lead then return pick == nil end -- can't tell yet: decide once the talents are there
        local fixed = false
        for _, g in ipairs(list) do if g.key == pick and g.spec ~= lead then fixed = true end end
        db.follow[key] = fixed and "fixed" or "talents"
    end
    return db.follow[key] == "talents"
end

-- the guide this character follows: by its talents, or always the one picked; the first one until then
local function CurrentGuide()
    local list, cls = ClassGuides()
    if #list == 0 then return nil, cls end
    local want = DB().char[CharKey()]
    if ByTalents(list, cls) then
        local lead = LeadSpec(cls)
        local g = lead and GuideFor(list, lead, want)
        if g then return g, cls end
    end
    for _, g in ipairs(list) do
        if g.key == want then return g, cls end
    end
    return list[1], cls
end

-- The choices for the dropdown (Level-Up Spells page and the Spell Ranks window), as { value, text }: "talents" or
-- "talents:<guide>" when a tree has two guides, then "always this guide".
CUI.GuideChoice = {}
local GC = CUI.GuideChoice
local function Twins(list) -- the guides that share a talent tree
    local twins = {}
    for _, g in ipairs(list) do
        for _, o in ipairs(list) do
            if o ~= g and o.spec == g.spec then twins[#twins + 1] = g break end
        end
    end
    return twins
end
function GC.Options()
    local list = ClassGuides()
    local opts = {}
    if #list == 0 or list[1].generated then
        for _, g in ipairs(list) do opts[#opts + 1] = { g.key, GuideLabel(g) } end
        return opts
    end
    local twins = Twins(list)
    if #twins == 0 then opts[1] = { "talents", "By my talents" } end
    for _, g in ipairs(twins) do
        opts[#opts + 1] = { "talents:" .. g.key, "By my talents (" .. g.spec .. " tree = " .. GuideLabel(g) .. ")" }
    end
    for _, g in ipairs(list) do opts[#opts + 1] = { g.key, "Always " .. GuideLabel(g) } end
    return opts
end
function GC.Get()
    local list, cls = ClassGuides()
    if #list == 0 then return end
    if not ByTalents(list, cls) then local g = CurrentGuide() return g and g.key end
    local twins = Twins(list)
    if #twins == 0 then return "talents" end
    return "talents:" .. GuideFor(list, twins[1].spec, DB().char[CharKey()]).key
end
function GC.Set(v)
    local db, key = DB(), CharKey()
    local twin = v:match("^talents:(.+)$")
    if twin or v == "talents" then
        db.follow[key] = "talents"
        if twin then db.char[key] = twin end
    else
        db.follow[key], db.char[key] = "fixed", v
    end
end
-- short, for a small box: what is in use now
function GC.Short()
    local list, cls = ClassGuides()
    local g = CurrentGuide()
    if not g or g.generated then return end
    return (ByTalents(list, cls) and "My talents: " or "Always: ") .. g.name
end

-- name -> highest rank you have (rankless spells count as 1)
local function KnownSpells()
    local known = {}
    -- WoW Forever's spellbook also lists spells you have not learned yet ("future" spells): only learned ones count
    if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook.GetSpellBookItemInfo
        and Enum and Enum.SpellBookSpellBank and Enum.SpellBookItemType then
        local bank, SPELL = Enum.SpellBookSpellBank.Player, Enum.SpellBookItemType.Spell
        for s = 1, C_SpellBook.GetNumSpellBookSkillLines() do
            local line = C_SpellBook.GetSpellBookSkillLineInfo(s)
            if line and not line.isGuild then
                for i = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
                    local ok, info = pcall(C_SpellBook.GetSpellBookItemInfo, i, bank)
                    if ok and info and info.itemType == SPELL and info.name and info.name ~= "" then
                        local rank = tonumber((info.subName or ""):match("(%d+)")) or 1
                        if (known[info.name] or 0) < rank then known[info.name] = rank end
                    end
                end
            end
        end
        return known
    end
    local getName = GetSpellBookItemName
    local bank = "spell"
    if not getName and C_SpellBook and C_SpellBook.GetSpellBookItemName then
        getName = C_SpellBook.GetSpellBookItemName
        bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or "spell"
    end
    if not getName then return known end
    for i = 1, 1500 do
        local ok, name, sub = pcall(getName, i, bank)
        if not ok or not name then break end
        local rank = tonumber((sub or ""):match("(%d+)")) or 1
        if (known[name] or 0) < rank then known[name] = rank end
    end
    return known
end

-- the level the class trainer really teaches a rank at, once Cys's Spell Ranks has seen it there (guides are a fallback)
local function EffLevel(e) return e.buyAt or e.real or e.level end

local function TrainerLevels()
    local _, cls = UnitClass("player")
    local saved = CysUIDB and CysUIDB.ranks and CysUIDB.ranks.trainer and CysUIDB.ranks.trainer[cls]
    return saved and saved.rows or {}
end

-- What your guide says about one rank, for Spell Ranks beside the spellbook. Returns a tag ("optional" / "wait" /
-- "unlisted" / "skip", nil = buy it), the reason, and the level to wait for.
function CUI.SpellAdvice(name, rank)
    local guide = CurrentGuide()
    if not guide or guide.generated then return end
    rank = rank or 1
    local lv = UnitLevel("player")
    local mine, first, higher, top
    for _, e in ipairs(guide.spells) do
        if e.spell == name then
            local r = e.rank or 1
            first = first or e
            if r == rank then mine = e
            elseif r > rank then
                -- the rank above that wants this one first: one to buy beats an optional one, then the earliest
                if not higher or (higher.optional and not e.optional)
                    or (not higher.optional == not e.optional and EffLevel(e) < EffLevel(higher)) then higher = e end
            else top = math.max(top or 0, r) end
        end
    end
    if mine then
        -- its own note, else the one of the closest rank below it (notes sit on the first rank they are about)
        local why, from = mine.note, 0
        for _, e in ipairs(guide.spells) do
            local r = e.rank or 1
            if not mine.note and e.spell == name and e.note and r < rank and r > from then why, from = e.note, r end
        end
        if mine.optional then return "optional", why end
        if mine.buyAt and mine.buyAt > lv then return "wait", why, mine.buyAt end
        return nil, why
    end
    if higher then
        local why = "The trainer wants this rank before Rank " .. (higher.rank or rank + 1) .. "."
        if higher.optional then return "optional", why end
        if EffLevel(higher) > lv then return "wait", why, EffLevel(higher) end
        return nil, why
    end
    for _, sk in ipairs(guide.skips or {}) do
        if sk.spell == name and rank >= (sk.rank or 1) then return "skip", sk.why end
    end
    -- the guide doesn't name it: do the other guides of your class?
    local others = {}
    for _, g in ipairs((ClassGuides())) do
        if g ~= guide then
            for _, e in ipairs(g.spells) do
                if e.spell == name and (not top or (e.rank or 1) == rank) then others[#others + 1] = g.name break end
            end
        end
    end
    if top then
        -- lower ranks are in it. No guide knows this rank = our list is behind the game: keep the spell up to date
        if #others == 0 then
            if first.optional then return "optional", first.note end
            return nil, first.note
        end
        return "skip", "The " .. guide.name .. " guide stops at Rank " .. top .. "."
    end
    if #others == 0 then return "unlisted", "No guide for your class mentions it." end
    return "unlisted", "It is in the " .. table.concat(others, " and ") .. " guide" .. (#others > 1 and "s" or "") .. ", not in yours."
end
-- the guide's name, when your class has one
function CUI.SpellGuideName()
    local guide = CurrentGuide()
    return guide and not guide.generated and guide.name or nil
end

-- buy = worth buying at `level` and not yet learned; later = still ahead of you
local function Evaluate(guide, level)
    local known = KnownSpells()
    local rows = TrainerLevels()
    local buy, later = {}, {}
    local faction = UnitFactionGroup("player")
    for _, e in ipairs(guide.spells) do
      if not e.faction or e.faction == faction then
        local row = rows[e.spell .. ":" .. (e.rank or 0)]
        local real = type(row) == "table" and tonumber(row.l)
        e.real = (real and real > 0 and real ~= e.level) and real or nil
        local have = known[e.spell] and (not e.rank or known[e.spell] >= e.rank)
        -- higher ranks of a talent spell only count once you have the talent (rank 1)
        if e.talent and not known[e.spell] then have = true end
        if not have then
            if EffLevel(e) <= level then buy[#buy + 1] = e else later[#later + 1] = e end
        end
      end
    end
    -- the trainer only teaches a rank once you know the one before it, so every rank you're missing below
    -- one you should buy is listed too (a rank the guide skipped earlier comes back here when it's needed)
    local inBuy = {}
    for _, e in ipairs(buy) do
        if e.rank then inBuy[e.spell .. ":" .. e.rank] = true end
    end
    local extra = {}
    for _, e in ipairs(buy) do
        if e.rank then
            for r = (known[e.spell] or 0) + 1, e.rank - 1 do
                local k = e.spell .. ":" .. r
                if not inBuy[k] then
                    inBuy[k] = true
                    local row = rows[k]
                    local lv = type(row) == "table" and tonumber(row.l)
                    extra[#extra + 1] = { level = (lv and lv > 0) and lv or EffLevel(e), spell = e.spell, rank = r,
                                          note = "Needed first: the trainer only teaches Rank " .. (r + 1) .. " once you know Rank " .. r }
                end
            end
        end
    end
    for _, e in ipairs(extra) do buy[#buy + 1] = e end
    table.sort(buy, function(a, b)
        local la, lb = EffLevel(a), EffLevel(b)
        if la ~= lb then return la > lb end -- this level's spells first, older misses after
        return (a.spell .. (a.rank or 0)) < (b.spell .. (b.rank or 0))
    end)
    return buy, later
end

local function Label(e)
    return e.rank and (e.spell .. "  |cFFB0B0B0Rank " .. e.rank .. "|r") or e.spell
end

--------------------------------------------------------------------------------
-- The box
--------------------------------------------------------------------------------
local box
local MAXROWS = 8
local ROW_W = 232       -- inner width; the box is ROW_W + 16
local ROW_H = 17
local shownLevel, shownBy, shownGuide

-- drag anything on the box (rows included) to move it; same saved position as layout mode
local function DragStart()
    local m = CUI.movers and CUI.movers.levelup
    if m and m.mover then m.mover:StartMoving() end
end
local function DragStop()
    local m = CUI.movers and CUI.movers.levelup
    if not (m and m.mover) then return end
    m.mover:StopMovingOrSizing()
    local cx, cy = m.mover:GetCenter()
    local ux, uy = UIParent:GetCenter()
    if not (cx and ux) then return end
    CysUIDB.layout = CysUIDB.layout or {}
    local e = CysUIDB.layout.levelup or {}
    CysUIDB.layout.levelup = e
    e.point, e.x, e.y = "CENTER", math.floor(cx - ux + 0.5), math.floor(cy - uy + 0.5)
    CUI:ApplyLayout("levelup")
end
local function Draggable(f)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", DragStart)
    f:SetScript("OnDragStop", DragStop)
end

-- hover: the reason for a spell (or the skip list) in a tooltip, so the box itself stays one line per spell
local function ShowTip(owner, title, lines)
    GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
    GameTooltip:AddLine(title, T.accent[1], T.accent[2], T.accent[3])
    for _, l in ipairs(lines) do GameTooltip:AddLine(l, 1, 1, 1, true) end
    GameTooltip:Show()
end
local function HideTip() GameTooltip:Hide() end

local function Build()
    if box then return box end
    box = CreateFrame("Frame", "CysLevelUpBox", UIParent)
    box:SetSize(ROW_W + 16, 80)
    box:SetPoint("RIGHT", UIParent, "RIGHT", -60, 60)
    box:SetFrameStrata("DIALOG")
    box:SetClampedToScreen(true)
    W.Texture(box, "BACKGROUND", T.bg):SetAllPoints()
    W.Border(box, 2, T.border, "BORDER") -- two pixels so no edge is lost after the box is moved

    -- header strip: module name on the left, the level on the right; hover it for the guide's name
    local strip = CreateFrame("Frame", nil, box)
    strip:SetPoint("TOPLEFT", 2, -2)
    strip:SetPoint("TOPRIGHT", -2, -2)
    strip:SetHeight(20)
    W.Texture(strip, "ARTWORK", T.header):SetAllPoints()
    local line = W.Texture(box, "ARTWORK", T.brand)
    line:SetPoint("TOPLEFT", 2, -22)
    line:SetPoint("TOPRIGHT", -2, -22)
    line:SetHeight(1)
    box.header = W.Text(strip, 11, T.accent)
    box.header:SetPoint("LEFT", 8, 0)
    box.header:SetText("SPELL SCOUT")
    box.sub = W.Text(strip, 10, T.text, "RIGHT") -- "Level 24"
    box.sub:SetPoint("RIGHT", -24, 0)
    box.sub:SetWordWrap(false)
    Draggable(strip)
    strip:SetScript("OnEnter", function(s)
        if box.guideName then ShowTip(s, box.guideName, { "Left-drag to move. /cui -> Settings -> Level-Up Spells for options." }) end
    end)
    strip:SetScript("OnLeave", HideTip)

    local close = W.Button(box, 16, 16, "x")
    close:SetPoint("TOPRIGHT", -5, -4)
    close:SetFrameLevel(strip:GetFrameLevel() + 2)
    close:SetScript("OnClick", function() box:Hide() end)
    box.cysHide, box.cysTrim = { close, strip, line }, 23 -- inside CysUI Home, which shows the name and your level

    box.rows = {}
    for i = 1, MAXROWS do
        local r = CreateFrame("Frame", nil, box)
        r:SetSize(ROW_W, ROW_H)
        local hl = W.Texture(r, "BACKGROUND", { 1, 1, 1, 0.06 }, 1)
        hl:SetAllPoints()
        hl:Hide()
        r.name = W.Text(r, 11, T.accent)
        r.name:SetPoint("TOPLEFT", 0, -3)
        r.name:SetWordWrap(false)
        r.tag = W.Text(r, 10, T.desc, "RIGHT")
        r.tag:SetPoint("TOPRIGHT", -2, -3)
        r.name:SetPoint("RIGHT", r.tag, "LEFT", -6, 0)
        r.note = W.Text(r, 10, T.desc)
        r.note:SetPoint("TOPLEFT", 8, -ROW_H)
        r.note:SetWidth(ROW_W - 10)
        r.note:SetJustifyV("TOP")
        Draggable(r)
        r:SetScript("OnEnter", function(s)
            hl:Show()
            if s.tipTitle then ShowTip(s, s.tipTitle, s.tipLines) end
        end)
        r:SetScript("OnLeave", function() hl:Hide(); HideTip() end)
        box.rows[i] = r
    end
    -- skips and the footer: one short line each; the skip reasons are in the line's tooltip
    local function InfoLine(color)
        local f = CreateFrame("Frame", nil, box)
        f:SetSize(ROW_W, 14)
        f.text = W.Text(f, 10, color)
        f.text:SetPoint("TOPLEFT")
        f.text:SetWidth(ROW_W)
        f.text:SetJustifyV("TOP")
        f.text:SetSpacing(2)
        Draggable(f)
        f:SetScript("OnEnter", function(s) if s.tipTitle then ShowTip(s, s.tipTitle, s.tipLines) end end)
        f:SetScript("OnLeave", HideTip)
        return f
    end
    box.skip = InfoLine({ 0.69, 0.69, 0.69 })
    box.foot = InfoLine(T.desc)

    CUI:RegisterMovable(box, "levelup", "Level-up spells", { point = "RIGHT", x = -60, y = 60, freeMove = true })
    Draggable(box)
    box:Hide()
    return box
end

-- override: show a guide other than the one this character follows (a preview from /cuilevel)
local function Render(level, override)
    shownGuide = override
    local guide = override or CurrentGuide()
    if not guide then return false end
    local buy, later = Evaluate(guide, level)
    Build()
    shownLevel = level
    local full = DB().showNotes -- reasons written out under each spell (off = hover for them)

    box.sub:SetText("Level " .. level .. (override and " (preview)" or ""))
    box.guideName = guide.generated and "All trainer spells (no guide for your class yet)" or guide.name

    local y = -27
    local shown = math.min(#buy, MAXROWS)
    for i = 1, MAXROWS do
        local r, e = box.rows[i], buy[i]
        if i <= shown then
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", box, "TOPLEFT", 8, y)
            r.name:SetText(Label(e))
            local tags = {}
            if e.optional then tags[#tags + 1] = "|cFF8FC8FFoptional|r" end
            if EffLevel(e) < level then tags[#tags + 1] = "|cFFFF9040from " .. EffLevel(e) .. "|r" end
            r.tag:SetText(table.concat(tags, " "))
            local tip = {}
            if e.note then tip[#tip + 1] = e.note end
            if EffLevel(e) < level then tip[#tip + 1] = "|cFFFF9040Skipped at level " .. EffLevel(e) .. ": still worth buying.|r" end
            if e.optional then tip[#tip + 1] = "|cFF8FC8FFOptional: buy it if you have gold to spare.|r" end
            r.tipTitle, r.tipLines = (#tip > 0) and Label(e) or nil, tip
            local h = ROW_H
            if full and e.note then
                r.note:SetText(e.note)
                r.note:Show()
                h = ROW_H + math.ceil(r.note:GetStringHeight() or 12) + 2
            else
                r.note:Hide()
            end
            r:SetHeight(h)
            r:Show()
            y = y - h
        else
            r:Hide()
        end
    end
    y = y - 4

    -- spells the guide says not to spend gold on at this stage (this level and the one before it)
    local skips = {}
    for _, sk in ipairs(guide.skips or {}) do
        if sk.level <= level and sk.level >= level - 1 then
            skips[#skips + 1] = "|cFFFFFFFF" .. sk.spell .. (sk.rank and (" R" .. sk.rank) or "") .. "|r: " .. sk.why
        end
    end
    local s = box.skip
    s:ClearAllPoints()
    if #skips > 0 then
        s:SetPoint("TOPLEFT", box, "TOPLEFT", 8, y)
        if full then
            s.text:SetText("Skip " .. table.concat(skips, "\nSkip "))
            s.tipTitle = nil
        else
            s.text:SetText("Skip " .. #skips .. " spell" .. (#skips == 1 and "" or "s") .. " for now  |cFF808080(hover)|r")
            s.tipTitle, s.tipLines = "Not worth the gold yet", skips
        end
        local h = math.ceil(s.text:GetStringHeight() or 12)
        s:SetHeight(h)
        s:Show()
        y = y - h - 4
    else
        s:Hide()
    end

    -- one footer line: what didn't fit, or nothing to buy, plus when the next spells come
    local parts = {}
    if #buy > MAXROWS then parts[#parts + 1] = "+" .. (#buy - MAXROWS) .. " more (/cui)"
    elseif #buy == 0 then parts[#parts + 1] = "Nothing to buy right now." end
    local nextLevel
    for _, e in ipairs(later) do
        local l = EffLevel(e)
        if not nextLevel or l < nextLevel then nextLevel = l end
    end
    if nextLevel then
        local n = 0
        for _, e in ipairs(later) do if EffLevel(e) == nextLevel then n = n + 1 end end
        parts[#parts + 1] = "Next: " .. n .. " at level " .. nextLevel
    end
    local f = box.foot
    f:ClearAllPoints()
    if #parts > 0 then
        f:SetPoint("TOPLEFT", box, "TOPLEFT", 8, y)
        f.text:SetText(table.concat(parts, "  -  "))
        local h = math.ceil(f.text:GetStringHeight() or 12)
        f:SetHeight(h)
        f:Show()
        y = y - h - 4
    else
        f:Hide()
    end
    box:SetHeight(math.max(48, math.ceil((-y + 4) / 2) * 2)) -- whole, even height keeps the edges on whole pixels
    if CUI.ApplyLayout then CUI:ApplyLayout("levelup") end -- keep the layout-mode box the same size
    return #buy
end

-- who: "level" (leveled up), "trainer" (opened a trainer), "manual"
local function Show(level, who, override)
    level = level or UnitLevel("player")
    local guide, cls = override or CurrentGuide()
    if not guide then
        if who == "manual" then
            local name = UnitClass("player")
            CUI:Print("Cys's Spell Scout doesn't support " .. tostring(name) .. " yet. The guides it has so far are listed under /cui -> Settings -> Class -> General.")
        end
        return
    end
    local n = Render(level, override)
    if n == 0 and who ~= "manual" then
        if box then box:Hide() end
        return
    end
    shownBy = who
    box:Show()
end

--------------------------------------------------------------------------------
-- Trainer scan: saves the trainer's list and checks the guide's levels
--------------------------------------------------------------------------------
-- quiet = the automatic scan when a class trainer opens: saves without the chat report
local function Scan(quiet)
    if not (GetNumTrainerServices and GetTrainerServiceInfo) or (GetNumTrainerServices() or 0) == 0 then
        if not quiet then CUI:Print("Open your class trainer first, then type /cuiscan.") end
        return
    end
    if IsTradeskillTrainer and IsTradeskillTrainer() then
        if not quiet then CUI:Print("That's a profession trainer. Open your class trainer for /cuiscan.") end
        return
    end
    -- make sure the trainer's own filters hide nothing
    local keep = {}
    if GetTrainerServiceTypeFilter and SetTrainerServiceTypeFilter then
        for _, k in ipairs({ "available", "unavailable", "used" }) do
            keep[k] = GetTrainerServiceTypeFilter(k)
            pcall(SetTrainerServiceTypeFilter, k, 1)
        end
    end
    local rows = {}
    for i = 1, GetNumTrainerServices() do
        local name, rank, category = GetTrainerServiceInfo(i)
        if name and category ~= "header" then
            local cost = GetTrainerServiceCost and select(1, GetTrainerServiceCost(i)) or 0
            rows[#rows + 1] = {
                name = name,
                rank = tonumber((rank or ""):match("(%d+)")),
                req = GetTrainerServiceLevelReq and GetTrainerServiceLevelReq(i) or 0,
                cost = cost,
                state = category,
            }
        end
    end
    for k, v in pairs(keep) do pcall(SetTrainerServiceTypeFilter, k, v and 1 or 0) end

    local _, cls = UnitClass("player")
    CysUIDB.trainerScan = CysUIDB.trainerScan or {}
    local old = CysUIDB.trainerScan[cls]
    -- keep the fullest list (a trainer can hide spells it doesn't teach yet, depending on filters)
    if quiet and old and old.rows and #old.rows > #rows and old.build == select(4, GetBuildInfo()) then return end
    CysUIDB.trainerScan[cls] = {
        date = date("%Y-%m-%d"),
        build = select(4, GetBuildInfo()),
        level = UnitLevel("player"),
        rows = rows,
    }
    if quiet then return end
    CUI:Print("Saved " .. #rows .. " trainer spells for " .. cls .. " (CysUIDB.trainerScan).")

    -- compare with the guide
    local guide = CurrentGuide()
    if guide then
        local byKey = {}
        for _, r in ipairs(rows) do byKey[r.name .. ":" .. (r.rank or 0)] = r end
        local bad, checked = 0, 0
        for _, e in ipairs(guide.spells) do
            local r = byKey[e.spell .. ":" .. (e.rank or 0)]
            if r and r.req and r.req > 0 then
                checked = checked + 1
                if r.req ~= e.level then
                    bad = bad + 1
                    CUI:Print(string.format("|cFFFFD100%s|r%s: guide says level %d, trainer says %d", e.spell, e.rank and (" rank " .. e.rank) or "", e.level, r.req))
                end
            end
        end
        CUI:Print(string.format("%s guide: %d spells checked against this trainer, %d with a different level.", guide.name, checked, bad))
    end
end

--------------------------------------------------------------------------------
-- The pop-up when you level: once, in the look of the Kill Streak pop-up, gone by itself. Your new level, talent
-- points, and the spells that are new at exactly that level (what you skipped before is only in the box).
-- The Talent Planner puts its question here too (CUI.LevelPop.Ask): one line with Learn / Not now under the rest. The
-- pop-up leaves by itself with the question on it too: no answer counts as Not now. In a fight the question steps
-- aside and comes back after it.
--------------------------------------------------------------------------------
local Pop -- Pop(from, to, points, o): o.all = also spells you know (examples), o.still = stays (Layout mode)
local popShown
local popFrame
local ask -- the open question: { name, sub, icon, yes, no, sample }
local gained -- { from, to, points }: levels not shown yet (you were fighting, or the guide question is up)
do
    local POP_H, POP_W, GAP, POP_ROWS, POP_ROW_H = 58, 420, 14, 6, 27
    local GOLD, INK, GREEN = { 0.910, 0.710, 0.290 }, { 0.043, 0.051, 0.063 }, "|cFF4FD66B"
    local SIZES = { small = 0.8, medium = 1, large = 1.3 }
    local box2, words, num, title, sub, bar, spot, numBox, lines, rows, askRow

    local function Fade(parent, layer, level, c, a, right) -- solid in the middle, gone at the outer end
        local t = parent:CreateTexture(nil, layer, nil, level)
        t:SetColorTexture(1, 1, 1, 1)
        local full, none = CreateColor(c[1], c[2], c[3], a), CreateColor(c[1], c[2], c[3], 0)
        t:SetGradient("HORIZONTAL", right and full or none, right and none or full)
        return t
    end
    local function Strip(f, a)
        for side = 0, 1 do
            local right = side == 1
            local ink = Fade(f, "BACKGROUND", 0, INK, a, right)
            ink:SetPoint("TOP" .. (right and "LEFT" or "RIGHT"), f, "TOP", 0, 0)
            ink:SetPoint("BOTTOM" .. (right and "LEFT" or "RIGHT"), f, "BOTTOM", 0, 0)
            ink:SetWidth(POP_W / 2)
        end
    end
    local function Shadow(fs) fs:SetShadowColor(0, 0, 0, 1); fs:SetShadowOffset(1.5, -1.5); fs:SetWordWrap(false) end

    local function RowTip(r)
        local e = r.e
        if not e or (popShown and popShown.gone) then return end
        GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
        local own = r.id and GameTooltip.SetSpellByID and pcall(GameTooltip.SetSpellByID, GameTooltip, r.id)
        if own then GameTooltip:AddLine(" ") else GameTooltip:SetText(Label(e), T.accent[1], T.accent[2], T.accent[3]) end
        if e.optional then GameTooltip:AddLine("Optional: buy it if you have gold to spare.", 0.56, 0.78, 1, true) end
        if e.note then GameTooltip:AddLine(e.note, 1, 1, 1, true) end
        GameTooltip:Show()
    end

    local function Tick()
        local s = popShown
        if not s then box2:Hide() return end
        local t = GetTime() - s.born
        local k = math.min(1, t / 0.16)
        numBox:SetScale(1 + 0.7 * (1 - k) * (1 - k)) -- the number lands
        for i, r in ipairs(rows) do -- the spells come in one after another
            if r:IsShown() then r:SetAlpha(s.still and 1 or math.max(0, math.min(1, (t - 0.25 - 0.12 * (i - 1)) / 0.2))) end
        end
        if s.still then return end
        words:SetAlpha(math.min(1, t / 0.1))
        -- about to click: it doesn't fade under your mouse (5 seconds more at most, for a mouse that just rests there)
        if not s.gone and askRow:IsShown() and t > s.hold - 0.5 and (askRow.yes:IsMouseOver() or askRow.no:IsMouseOver()) then
            s.last = s.last or s.hold + 5
            s.hold = math.min(s.last, t + 0.5)
        end
        if t > s.hold then
            s.gone = true
            box2:SetAlpha(math.max(0, 1 - (t - s.hold) / 0.6))
            if t >= s.hold + 0.6 then
                -- the question was up and got no answer: Not now (hidden by a fight it stays open)
                local a = ask and (ask.sample or askRow:IsShown()) and ask or nil
                if a then ask = nil end
                popShown = nil
                askRow:Hide()
                box2:Hide()
                if a and a.no then a.no() end
            end
        end
    end

    local function Answer(yes)
        local a = ask
        ask = nil
        askRow:Hide()
        if popShown and not popShown.still then -- the level part leaves soon, a question on its own right away
            popShown.hold = popShown.alone and 0 or math.max(popShown.first, GetTime() - popShown.born + 1)
        end
        local f = a and (yes and a.yes or not yes and a.no)
        if f then f() end
    end

    local function BuildPop()
        if popFrame then return end
        popFrame = CreateFrame("Frame", "CysLevelPopFrame", UIParent)
        popFrame:SetSize(300, POP_H)
        popFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 270)
        popFrame:SetFrameStrata("HIGH")
        CUI:RegisterMovable(popFrame, "levelpop", "Level-up pop-up", { point = "CENTER", x = 0, y = 270 })

        box2 = CreateFrame("Frame", nil, popFrame) -- hidden when nothing shows, so nothing runs
        box2:SetSize(POP_W, POP_H)
        box2:SetPoint("CENTER")
        box2:Hide()
        words = CreateFrame("Frame", nil, box2)
        words:SetAllPoints()
        Strip(words, 0.88)
        title = W.Text(words, 24, GOLD, "LEFT"); Shadow(title)
        sub = W.Text(words, 15, { 0.95, 0.95, 0.95 }, "LEFT"); Shadow(sub)
        bar = W.Texture(words, "ARTWORK", GOLD, 1); bar:SetSize(2, 36)
        spot = CreateFrame("Frame", nil, box2); spot:SetSize(2, 2)
        numBox = CreateFrame("Frame", nil, box2); numBox:SetSize(60, POP_H); numBox:SetPoint("CENTER", spot, "CENTER")
        num = W.Text(numBox, 42, GOLD, "CENTER"); Shadow(num); num:SetPoint("CENTER")
        lines = {}
        for side = 0, 1 do
            local right = side == 1
            local l = Fade(words, "ARTWORK", 2, GOLD, 1, right)
            l:SetHeight(2)
            l:SetWidth(POP_W / 2 - 60)
            l:SetPoint("BOTTOM" .. (right and "LEFT" or "RIGHT"), words, "BOTTOM", 0, 0)
            lines[side + 1] = l
        end
        rows = {}
        for i = 1, POP_ROWS do
            local r = CreateFrame("Frame", nil, box2)
            r:SetSize(POP_W, POP_ROW_H - 2)
            r:SetPoint("TOP", box2, "BOTTOM", 0, -3 - (i - 1) * POP_ROW_H)
            Strip(r, 0.7)
            r.icon = r:CreateTexture(nil, "ARTWORK")
            r.icon:SetSize(21, 21)
            r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            r.name = W.Text(r, 15, { 0.95, 0.95, 0.95 }, "LEFT"); Shadow(r.name)
            -- point at a spell for its tooltip; clicks go through to the world
            local hit = CreateFrame("Frame", nil, r)
            hit:SetPoint("TOPLEFT", r.icon, "TOPLEFT", -2, 2)
            hit:SetPoint("BOTTOMRIGHT", r.name, "RIGHT", 4, -12)
            if hit.SetMouseMotionEnabled and hit.SetMouseClickEnabled then
                hit:SetMouseClickEnabled(false)
                hit:SetMouseMotionEnabled(true)
                hit:SetScript("OnEnter", function() RowTip(r) end)
                hit:SetScript("OnLeave", HideTip)
                hit:SetScript("OnHide", function(s) if GameTooltip:IsOwned(r) then HideTip() end end)
            end
            r:Hide()
            rows[i] = r
        end
        askRow = CreateFrame("Frame", nil, box2)
        askRow:SetSize(POP_W, 40)
        Strip(askRow, 0.88)
        askRow.icon = askRow:CreateTexture(nil, "ARTWORK")
        askRow.icon:SetSize(28, 28)
        askRow.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        askRow.name = W.Text(askRow, 15, { 0.95, 0.95, 0.95 }, "LEFT"); Shadow(askRow.name)
        askRow.sub = W.Text(askRow, 11, { 0.69, 0.69, 0.69 }, "LEFT"); Shadow(askRow.sub)
        askRow.yes = W.Button(askRow, 64, 24, "Learn", true)
        askRow.no = W.Button(askRow, 64, 24, "Not now")
        askRow.yes:SetScript("OnClick", function() Answer(true) end)
        askRow.no:SetScript("OnClick", function() Answer(false) end)
        askRow:Hide()
        box2:SetScript("OnUpdate", Tick)
    end

    -- the spell's ID and picture: the spellbook lists spells still to come, the trainer's list is saved per class
    local function Looks()
        local find = {}
        local trained = TrainerLevels()
        if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook.GetSpellBookItemInfo and Enum and Enum.SpellBookSpellBank then
            local bank = Enum.SpellBookSpellBank.Player
            for s = 1, C_SpellBook.GetNumSpellBookSkillLines() do
                local line = C_SpellBook.GetSpellBookSkillLineInfo(s)
                if line and not line.isGuild then
                    for i = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
                        local ok, info = pcall(C_SpellBook.GetSpellBookItemInfo, i, bank)
                        if ok and info and info.name then
                            local v = { id = info.spellID or info.actionID, icon = info.iconID }
                            find[info.name .. ":" .. (tonumber((info.subName or ""):match("(%d+)")) or 1)] = v
                            find[info.name] = find[info.name] or v
                        end
                    end
                end
            end
        end
        return function(e)
            local v = find[e.spell .. ":" .. (e.rank or 1)]
            local t = trained[e.spell .. ":" .. (e.rank or 0)]
            t = type(t) == "table" and t or nil
            local id = v and v.id or t and t.id
            local icon = v and v.icon or t and t.i
            if not icon and id and C_Spell and C_Spell.GetSpellTexture then
                local ok, tex = pcall(C_Spell.GetSpellTexture, id)
                icon = ok and tex or nil
            end
            return id, icon or (find[e.spell] and find[e.spell].icon) or "Interface\\Icons\\INV_Misc_Book_09"
        end
    end

    -- spells that are new from level `from` to `to`, and the level the next ones come at
    local function NewSpells(from, to, all)
        local guide = CurrentGuide()
        if not guide then return {} end
        Evaluate(guide, to) -- fills in the trainer's own levels
        local known, faction = KnownSpells(), UnitFactionGroup("player")
        local list, nextLevel = {}, nil
        for _, e in ipairs(guide.spells) do
            local lv = EffLevel(e)
            local have = not all and known[e.spell] and (not e.rank or known[e.spell] >= e.rank)
            if (not e.faction or e.faction == faction) and not (e.talent and not known[e.spell]) and not have then
                if lv >= from and lv <= to then list[#list + 1] = e
                elseif lv > to and (not nextLevel or lv < nextLevel) then nextLevel = lv end
            end
        end
        table.sort(list, function(a, b)
            if (a.optional or false) ~= (b.optional or false) then return not a.optional end
            if a.spell ~= b.spell then return a.spell < b.spell end
            return (a.rank or 0) < (b.rank or 0)
        end)
        return list, nextLevel
    end

    -- the question's line, under the spells that show
    local function DrawAsk()
        if not (ask and popShown and not popShown.still) or InCombatLockdown() then askRow:Hide() return end
        local Compat = CysUICompat
        local n = 0
        for _, r in ipairs(rows) do if r:IsShown() then n = n + 1 end end
        askRow:ClearAllPoints()
        askRow:SetPoint("TOP", box2, "BOTTOM", 0, -3 - n * POP_ROW_H)
        askRow.icon:SetTexture(ask.icon)
        for fs, size in pairs({ [askRow.name] = 15, [askRow.sub] = 11 }) do
            fs:SetFont(Compat.Font(), Compat.FontSize(size), "")
            fs:SetWidth(0)
        end
        askRow.name:SetText(ask.name)
        askRow.sub:SetText(ask.sub)
        local tw = math.min(POP_W - 28 - 8 - 14 - 134, math.max(askRow.name:GetStringWidth(), askRow.sub:GetStringWidth())) + 1
        askRow.name:SetWidth(tw)
        askRow.sub:SetWidth(tw)
        local x = -(28 + 8 + tw + 14 + 134) / 2
        askRow.icon:ClearAllPoints(); askRow.icon:SetPoint("LEFT", askRow, "CENTER", x, 0)
        askRow.name:ClearAllPoints(); askRow.name:SetPoint("LEFT", askRow, "CENTER", x + 36, 7)
        askRow.sub:ClearAllPoints(); askRow.sub:SetPoint("LEFT", askRow, "CENTER", x + 36, -9)
        askRow.yes:ClearAllPoints(); askRow.yes:SetPoint("LEFT", askRow, "CENTER", x + 36 + tw + 14, 0)
        askRow.no:ClearAllPoints(); askRow.no:SetPoint("LEFT", askRow.yes, "RIGHT", 6, 0)
        askRow:Show()
    end

    -- the question came later than the pop-up it sits in: it gets its full time too
    local function AskNow()
        DrawAsk()
        if askRow:IsShown() then popShown.hold = math.max(popShown.hold, GetTime() - popShown.born + popShown.first) end
    end

    -- the big number, the title and the line under it
    local function Header(number, head, parts)
        local Compat = CysUICompat
        box2:SetScale(SIZES[DB().popSize] or 1)
        num:SetFont(Compat.Font(), Compat.FontSize(42), "")
        title:SetFont(Compat.Font(), Compat.FontSize(24), "")
        sub:SetFont(Compat.Font(), Compat.FontSize(15), "")
        num:SetText(number)
        title:SetText(head)
        sub:SetText(table.concat(parts, "   "))
        sub:SetShown(#parts > 0)

        local nw = math.max(40, num:GetStringWidth())
        local tw = math.min(POP_W - nw - 60, math.max(title:GetStringWidth(), sub:GetStringWidth() or 0, 120))
        local x = -(nw + 2 * GAP + 2 + tw) / 2
        spot:ClearAllPoints(); spot:SetPoint("CENTER", box2, "CENTER", x + nw / 2, 1)
        bar:ClearAllPoints(); bar:SetPoint("CENTER", box2, "CENTER", x + nw + GAP, 1)
        title:ClearAllPoints(); title:SetPoint("LEFT", box2, "CENTER", x + nw + 2 * GAP, #parts > 0 and 10 or 1)
        sub:ClearAllPoints(); sub:SetPoint("LEFT", box2, "CENTER", x + nw + 2 * GAP, -12)
    end

    local function Start(o)
        local hold = DB().hold
        popShown = { born = GetTime(), hold = hold, first = hold, still = o.still, alone = o.alone }
        words:SetAlpha(o.still and 1 or 0); box2:SetAlpha(1)
        DrawAsk()
        box2:Show()
        Tick()
    end

    -- the question without a level-up: points left at login, or after a fight
    local function AskAlone()
        BuildPop()
        Header(UnitLevel("player") or 1, "TALENT POINTS", { "Your next planned talents" })
        for _, r in ipairs(rows) do r.e = nil; r:Hide() end
        Start({ alone = true })
    end

    function Pop(from, to, points, o)
        BuildPop()
        o = o or {}
        if ask and ask.sample and not o.all then ask = nil end
        local list, nextLevel = NewSpells(from, to, o.all)
        local Compat = CysUICompat
        local parts = {}
        if points > 0 then parts[1] = GREEN .. "+" .. points .. " talent point" .. (points == 1 and "" or "s") .. "|r" end
        if #list > 0 then parts[#parts + 1] = #list .. " new spell" .. (#list == 1 and "" or "s")
        elseif nextLevel then parts[#parts + 1] = (points > 0 and "next spells at " or "Next spells at level ") .. nextLevel end
        Header(to, "LEVEL UP", parts)

        local look = Looks()
        local fit = #list > POP_ROWS and POP_ROWS - 1 or #list -- the last line says how many more
        local wide = 0 -- all rows start at the same spot, the widest one in the middle
        for i, r in ipairs(rows) do
            local e = i <= fit and list[i] or nil
            r.e, r.id = e, nil
            r.icon:SetShown(e ~= nil)
            r.name:SetFont(Compat.Font(), Compat.FontSize(15), "")
            r.name:ClearAllPoints()
            if e then
                local icon
                r.id, icon = look(e)
                r.icon:SetTexture(icon)
                r.name:SetText(Label(e) .. (e.optional and "  |cFF8FC8FFoptional|r" or ""))
                wide = math.max(wide, 21 + 8 + r.name:GetStringWidth())
                r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
                r:Show()
            elseif i == POP_ROWS and #list > POP_ROWS then
                r.name:SetText("|cFFB0B0B0" .. (#list - fit) .. " more: /cuilevel|r")
                r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
                r:Show()
            else
                r:Hide()
            end
        end
        for _, r in ipairs(rows) do
            r.icon:ClearAllPoints(); r.icon:SetPoint("LEFT", r, "CENTER", -wide / 2, 0)
        end
        Start(o)
        return #list
    end

    -- an example: your level, or the next one your guide has something for
    local function Example(still)
        local lv = UnitLevel("player") or 1
        local list, nextLevel = NewSpells(lv, lv, true)
        if #list == 0 and nextLevel then lv = nextLevel end
        if not ask and not still and CUI.TalentPlan then -- how the Talent Planner's question looks; it leaves with the rest
            ask = { name = "Your next talent", sub = "An example, nothing is learned", icon = "Interface\\Icons\\Ability_Marksmanship", sample = true }
        end
        Pop(lv, lv, 1, { all = true, still = still })
    end
    CUI.LevelPop = { Example = Example, Build = BuildPop }

    -- a = { name, sub, icon, yes = fn, no = fn }. true = the question shows here, now or with the level-up pop-up that
    -- is on its way; false = this module is off, ask some other way.
    function CUI.LevelPop.Ask(a)
        if not CUI.LevelPop.on then return false end
        BuildPop()
        ask = a
        if gained or InCombatLockdown() then return true end
        if popShown and not popShown.still and not popShown.gone then AskNow() elseif not popShown or popShown.gone then AskAlone() end
        return true
    end
    -- the pop-up tells about talent points itself, so Warnings can leave it out (leveled = you just gained a level)
    function CUI.LevelPop.Tells(leveled)
        return CUI.LevelPop.on and (leveled and DB().onLevel or CUI.LevelPop.Asking()) and true or false
    end
    function CUI.LevelPop.Asking() return ask ~= nil and not ask.sample end
    function CUI.LevelPop.CloseAsk()
        if not CUI.LevelPop.Asking() then return end
        ask = nil
        if not popShown or popShown.still then return end
        askRow:Hide()
        popShown.hold = popShown.alone and 0 or math.max(popShown.first, GetTime() - popShown.born + 1)
    end
    function CUI.LevelPop.Fight(on) -- no buttons in a fight; the question comes back after it
        if not popFrame then return end
        if on then
            if askRow:IsShown() then
                askRow:Hide()
                if popShown and popShown.alone then popShown = nil; box2:Hide()
                elseif popShown and not popShown.still then popShown.hold = math.max(popShown.first, GetTime() - popShown.born) end
            end
        elseif CUI.LevelPop.Asking() and not gained then
            if popShown and not popShown.gone then AskNow() else AskAlone() end
        end
    end
    hooksecurefunc(CUI, "SetLayoutMode", function(_, on)
        if not popFrame then return end
        if on then Example(true) elseif popShown and popShown.still then
            popShown = nil; box2:Hide()
            if CUI.LevelPop.Asking() and not gained and not InCombatLockdown() then AskAlone() end
        end
    end)
end

-- talent points a level brings: the game says so with the level-up, else by the level your first point comes at
local function PointsAt(level, said)
    said = tonumber(CysUICompat.Plain(said))
    if said and said > 0 then return said end
    local TP = CUI.TalentPlan
    return level >= (TP and TP.FirstPointLevel and TP.FirstPointLevel() or 10) and 1 or 0
end

local function PopGained()
    local g = gained
    gained = nil
    if g then Pop(g.from, g.to, g.points) end
end

--------------------------------------------------------------------------------
-- "Which are you leveling as?" - asked at level 10, and again at 40
--------------------------------------------------------------------------------
local chooser

local function BuildChooser()
    if chooser then return chooser end
    chooser = CreateFrame("Frame", "CysLevelUpChoose", UIParent)
    chooser:SetSize(340, 120)
    chooser:SetPoint("CENTER", UIParent, "CENTER", 0, 140)
    chooser:SetFrameStrata("DIALOG")
    chooser:SetClampedToScreen(true)
    chooser:SetMovable(true)
    chooser:EnableMouse(true)
    chooser:RegisterForDrag("LeftButton")
    chooser:SetScript("OnDragStart", chooser.StartMoving)
    chooser:SetScript("OnDragStop", chooser.StopMovingOrSizing)
    W.Texture(chooser, "BACKGROUND", T.bg):SetAllPoints()
    W.Border(chooser, 2, T.border, "BORDER")
    local strip = W.Texture(chooser, "ARTWORK", T.header)
    strip:SetPoint("TOPLEFT", 2, -2)
    strip:SetPoint("TOPRIGHT", -2, -2)
    strip:SetHeight(20)
    local line = W.Texture(chooser, "ARTWORK", T.brand)
    line:SetPoint("TOPLEFT", 2, -22)
    line:SetPoint("TOPRIGHT", -2, -22)
    line:SetHeight(2)
    local head = W.Text(chooser, 11, T.accent, "CENTER")
    head:SetPoint("TOP", chooser, "TOP", 0, -7)
    head:SetText("CYS'S SPELL SCOUT")
    chooser.title = W.Text(chooser, 13, T.accent)
    chooser.title:SetPoint("TOPLEFT", 10, -32)
    chooser.text = W.Text(chooser, 11, T.desc)
    chooser.text:SetPoint("TOPLEFT", 10, -52)
    chooser.text:SetWidth(320)
    chooser.text:SetJustifyV("TOP")
    chooser.src = W.Text(chooser, 10, { 0.69, 0.69, 0.69 })
    chooser.src:SetWidth(320)
    chooser.src:SetJustifyV("TOP")
    chooser.src:SetText("Picks come from Wowhead's leveling recommendations and community guides.")
    chooser.btns = {}
    chooser:Hide()
    return chooser
end

local function Choose(v)
    GC.Set(v)
    if chooser then chooser:Hide() end
    local g = CurrentGuide()
    if g then CUI:Print("Spell Scout will follow: " .. GuideLabel(g) .. ". Change it any time under /cui -> Settings -> Level-Up Spells.") end
    PopGained()
end

local function HasDualAPI()
    return GetNumTalentGroups ~= nil or (C_SpecializationInfo and C_SpecializationInfo.GetNumSpecGroups ~= nil)
end

local function DualSpec()
    local n
    if GetNumTalentGroups then
        local ok, v = pcall(GetNumTalentGroups)
        n = ok and v
    elseif C_SpecializationInfo and C_SpecializationInfo.GetNumSpecGroups then
        local ok, v = pcall(C_SpecializationInfo.GetNumSpecGroups)
        n = ok and v
    end
    return (n or 1) >= 2
end

-- kind: "level" (reached 10) or "dual" (a second talent spec exists)
local function AskNow(kind)
    local list = GC.Options()
    BuildChooser()
    if kind == "level" then
        chooser.title:SetText("Which are you leveling as?")
        chooser.text:SetText("Pick the guide Spell Scout follows for your spell recommendations. You can change it any time under /cui -> Settings -> Level-Up Spells.")
    elseif kind == "forty" then
        chooser.title:SetText("Level 40: still on the same guide?")
        chooser.text:SetText("At 40 you can buy a second talent spec. If your plan changed, pick the guide to follow from here; you can change it any time under /cui -> Settings -> Level-Up Spells.")
    else
        chooser.title:SetText("Dual spec: which guide now?")
        chooser.text:SetText("You have a second talent spec. Pick the guide to follow from here; you can change it any time under /cui -> Settings -> Level-Up Spells.")
    end
    chooser.src:ClearAllPoints()
    chooser.src:SetPoint("TOPLEFT", chooser, "TOPLEFT", 10, -90)
    local y = -118
    for i, g in ipairs(list) do
        local b = chooser.btns[i]
        if not b then
            b = W.Button(chooser, 320, 24, "")
            chooser.btns[i] = b
        end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", chooser, "TOPLEFT", 10, y)
        b:SetLabel(g[2])
        b:SetScript("OnClick", function() Choose(g[1]) end)
        b:Show()
        y = y - 28
    end
    for i = #list + 1, #chooser.btns do chooser.btns[i]:Hide() end
    local skip = chooser.skip
    if not skip then
        skip = W.Button(chooser, 320, 20, "Ask me later (keep the current guide)")
        chooser.skip = skip
        skip:SetScript("OnClick", function() chooser:Hide(); PopGained() end)
    end
    skip:ClearAllPoints()
    skip:SetPoint("TOPLEFT", chooser, "TOPLEFT", 10, y - 2)
    chooser:SetHeight(-y + 36)
    chooser:Show()
    return true
end

-- asks once at level 10, and once more when the character gets a second talent spec; true when the question is up
local function MaybeAsk(level)
    local list, cls = ClassGuides()
    if #list < 2 then return false end
    local db = DB()
    local key = CharKey()
    -- a second spec is no question when the guide goes by your talents: it switches with them
    if ByTalents(list, cls) and LeadSpec(cls) then
        if DualSpec() then db.askedDual[key] = true end
        if (level or 0) >= 40 then db.asked[key] = 40 end
    end
    if DualSpec() and not db.askedDual[key] then
        db.askedDual[key] = true
        db.asked[key] = math.max(db.asked[key] or 0, 10) -- no need for the level-10 question after this one
        return AskNow("dual")
    end
    -- a client that can't report talent specs: ask at 40, when dual spec becomes available
    if not HasDualAPI() and (level or 0) >= 40 and (db.asked[key] or 0) < 40 then
        db.asked[key] = 40
        return AskNow("forty")
    end
    if (level or 0) >= 10 and (db.asked[key] or 0) < 10 then
        db.asked[key] = 10
        return AskNow("level")
    end
    return false
end

--------------------------------------------------------------------------------
-- Events and commands
--------------------------------------------------------------------------------
local frame

-- The game's own level-up banner ("You've Reached Level 20", new spells, dungeons) sits in the same spot. While our
-- pop-up is on it plays off the screen: the game puts the banner back in place for each one it shows (UpdateAnchor in
-- DisplayToast), so quest, flight point and other banners are never touched and the ones waiting still come.
local function HideGameBanner()
    local banner = EventToastManagerFrame
    local E = Enum and Enum.EventToastEventType
    if not (banner and banner.DisplayToast and E and hooksecurefunc) then return end
    local ours = {}
    for _, k in ipairs({ "LevelUp", "LevelUpSpell", "LevelUpDungeon", "LevelUpRaid", "LevelUpPvP", "LevelUpOther" }) do
        if E[k] then ours[E[k]] = true end
    end
    hooksecurefunc(banner, "DisplayToast", function(f)
        local toast = f.currentDisplayingToast
        local kind = toast and toast.toastInfo and CysUICompat.Plain(toast.toastInfo.eventType)
        if not (kind and ours[kind] and DB().onLevel) then return end
        f:ClearAllPoints()
        f:SetPoint("BOTTOM", UIParent, "TOP", 0, 3000)
    end)
end

local function Enable()
    if frame then return end
    HideGameBanner()
    Build() -- so both show up in layout mode
    CUI.LevelPop.Build()
    CUI.LevelPop.on = true
    frame = CreateFrame("Frame")
    frame:RegisterEvent("PLAYER_LEVEL_UP")
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    -- these only exist on clients with dual spec; an unknown event name would raise an error, so each is tried safely
    for _, ev in ipairs({ "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_TALENT_UPDATE" }) do
        pcall(frame.RegisterEvent, frame, ev)
    end
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterEvent("TRAINER_SHOW")
    frame:RegisterEvent("TRAINER_CLOSED")
    frame:RegisterEvent("SPELLS_CHANGED")
    local pending
    frame:SetScript("OnEvent", function(_, event, arg1, _, _, arg4)
        local db = DB()
        if event == "PLAYER_REGEN_DISABLED" then CUI.LevelPop.Fight(true) return end
        if event == "PLAYER_REGEN_ENABLED" then CUI.LevelPop.Fight(false) end -- (levels gained in the fight follow below)
        if event == "PLAYER_LEVEL_UP" then
            if not db.onLevel then return end
            local lv = tonumber(CysUICompat.Plain(arg1)) or UnitLevel("player")
            gained = gained or { from = lv, points = 0 }
            gained.to = lv
            gained.points = gained.points + PointsAt(lv, arg4)
            C_Timer.After(1.5, function() -- in a fight it waits until the fight is over
                if gained and not InCombatLockdown() and not MaybeAsk(gained.to) and not (chooser and chooser:IsShown()) then PopGained() end
            end)
        elseif event == "ACTIVE_TALENT_GROUP_CHANGED" or event == "PLAYER_TALENT_UPDATE" then
            -- buying dual spec (or swapping to the second spec for the first time) both mean a second spec exists
            if db.onLevel and not InCombatLockdown() then MaybeAsk(UnitLevel("player")) end
        elseif event == "PLAYER_ENTERING_WORLD" then
            -- already past 10 (or 40) on a character that was never asked
            if db.onLevel and C_Timer and C_Timer.After then
                C_Timer.After(4, function()
                    if not InCombatLockdown() then MaybeAsk(UnitLevel("player")) end
                end)
            end
        elseif event == "PLAYER_REGEN_ENABLED" then
            if gained and not MaybeAsk(gained.to) and not (chooser and chooser:IsShown()) then PopGained() end
        elseif event == "TRAINER_SHOW" then
            -- record what this class trainer teaches (levels, ranks, costs) for building the guides
            if db.autoScan ~= false then C_Timer.After(0.2, function() pcall(Scan, true) end) end
            if db.onTrainer then Show(UnitLevel("player"), "trainer") end
        elseif event == "TRAINER_CLOSED" then
            if box and box:IsShown() and shownBy == "trainer" then box:Hide() end
        elseif event == "SPELLS_CHANGED" then
            -- you just bought something: drop it from the list
            if box and box:IsShown() and shownLevel and not pending then
                pending = true
                C_Timer.After(0.3, function()
                    pending = false
                    if box:IsShown() then
                        local n = Render(shownLevel, shownGuide)
                        if n == 0 and shownBy ~= "manual" then box:Hide() end
                    end
                end)
            end
        end
    end)
end

SLASH_CYSLEVELUP1 = "/cuilevel"
SlashCmdList["CYSLEVELUP"] = function(msg)
    -- /cuilevel                       the box for you now
    -- /cuilevel 30                    what your guide buys at level 30
    -- /cuilevel 24 restoration        what another guide buys at 24 (a preview; your own guide is not changed)
    -- /cuilevel list                  the guides you can name
    msg = strtrim(msg or "")
    local list = ClassGuides()
    if msg:lower() == "pop" then CUI.LevelPop.Example() return end
    if msg:lower() == "list" then
        local names = {}
        for _, g in ipairs(list) do names[#names + 1] = g.key .. " (" .. GuideLabel(g) .. ")" end
        CUI:Print("Guides: " .. (#names > 0 and table.concat(names, ", ") or "none for your class yet") .. ". Example: /cuilevel 24 " .. (list[1] and list[1].key or "name"))
        return
    end
    local lvl, rest = msg:match("^(%d+)%s*(.-)$")
    if not lvl then lvl, rest = nil, msg end
    lvl = tonumber(lvl)
    if lvl and (lvl < 1 or lvl > 60) then lvl = nil end
    local override
    rest = (rest or ""):lower()
    if rest ~= "" then
        for _, g in ipairs(list) do
            if g.key:lower() == rest or g.name:lower() == rest then override = g break end
        end
        if not override then
            for _, g in ipairs(list) do
                if g.key:lower():find(rest, 1, true) or g.name:lower():find(rest, 1, true) then override = g break end
            end
        end
        if not override then
            CUI:Print("No guide called '" .. rest .. "'. Type /cuilevel list to see them.")
            return
        end
    end
    Show(lvl, "manual", override)
end
SLASH_CYSSCAN1 = "/cuiscan"
SlashCmdList["CYSSCAN"] = function() Scan() end

CUI:RegisterModule({
    key = "levelup",
    name = "Level-Up Spells",
    addon = "CysUI",
    desc = "A pop-up when you level up: your new level, talent points and the spells new at that level. The Spell Scout box (/cuilevel) lists everything worth buying now (hover one for why; skipped ranks stay on the list). Guides for every class: Druid, Hunter, Mage, Paladin, Priest, Rogue, Shaman, Warlock and Warrior.",
    onEnable = Enable,
    open = function() CUI:OpenConfig("Level-Up Spells") end,
})

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
local CLASS_NAMES = {
    DRUID = "Druid", HUNTER = "Hunter", MAGE = "Mage", PALADIN = "Paladin", PRIEST = "Priest",
    ROGUE = "Rogue", SHAMAN = "Shaman", WARLOCK = "Warlock", WARRIOR = "Warrior",
}
local CLASS_ORDER = { "DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR" }

CUI:RegisterPage("Level-Up Spells", function(page)
    local db = DB()
    local width = 480
    W.Header(page, "Level-up spells", width):SetPoint("TOPLEFT", 0, -4)

    local intro = W.Text(page, 12, T.text)
    intro:SetPoint("TOPLEFT", 4, -34)
    intro:SetWidth(width - 8)
    intro:SetJustifyV("TOP")
    intro:SetSpacing(3)
    intro:SetText("Level up and a pop-up shows once: your new level, talent points and the spells new at that level. Then it leaves. The Spell Scout box, with /cuilevel or in CysUI Home, lists everything worth buying now, also what you skipped, with the reasons.")

    local y = -92
    local function Check(label, key)
        local c = W.Checkbox(page, label, function() return db[key] end, function(on) db[key] = on end)
        c:SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    Check("Show a pop-up when I level up", "onLevel")
    local function Pick(label, key, opts)
        local l = W.Text(page, 12, T.text)
        l:SetPoint("TOPLEFT", 4, y - 4)
        l:SetText(label)
        W.Dropdown(page, 230, opts, function() return db[key] end, function(v) db[key] = v; CUI.LevelPop.Example() end):SetPoint("TOPLEFT", 206, y)
        y = y - 28
    end
    Pick("Pop-up stays on screen", "hold", { { 3, "3 seconds" }, { 5, "5 seconds" }, { 8, "8 seconds" }, { 12, "12 seconds" }, { 20, "20 seconds" } })
    Pick("Pop-up size", "popSize", { { "small", "Small" }, { "medium", "Medium" }, { "large", "Large" } })
    y = y - 4
    Check("Open the Spell Scout box at my trainer", "onTrainer")
    local notes = W.Checkbox(page, "Write the reasons in the box (off: hover a spell)",
        function() return db.showNotes end,
        function(on) db.showNotes = on; if box and box:IsShown() and shownLevel then Render(shownLevel, shownGuide) end end)
    notes:SetPoint("TOPLEFT", 4, y)
    y = y - 26
    local scan = W.Checkbox(page, "Record what my class trainer teaches (helps build class guides)",
        function() return db.autoScan ~= false end, function(on) db.autoScan = on end)
    scan:SetPoint("TOPLEFT", 4, y)
    y = y - 26

    -- which guide
    local list, cls = ClassGuides()
    local gl = W.Text(page, 12, T.accent)
    gl:SetPoint("TOPLEFT", 4, y - 6)
    gl:SetText("Guide this character follows")
    local opts = GC.Options()
    local tipsHolder, tipsY
    local function BuildTips() end -- filled in below
    if #opts > 0 then
        local gb = W.Dropdown(page, 300, opts, GC.Get, function(v) GC.Set(v); BuildTips() end)
        gb:SetPoint("TOPLEFT", 4, y - 26)
    else
        local none = W.Text(page, 12, T.desc)
        none:SetPoint("TOPLEFT", 4, y - 26)
        none:SetText("Cys's Spell Scout doesn't have a guide for your class yet. On WoW Forever the box lists every spell your trainer teaches instead.")
        none:SetWidth(width - 8)
        none:SetJustifyH("LEFT")
    end
    y = y - 62

    local show = W.Button(page, 150, 22, "Show the box now", true)
    show:SetPoint("TOPLEFT", 4, y)
    show:SetScript("OnClick", function() Show(UnitLevel("player"), "manual") end)
    local example = W.Button(page, 170, 22, "Show the pop-up")
    example:SetPoint("LEFT", show, "RIGHT", 10, 0)
    example:SetScript("OnClick", function() CUI.LevelPop.Example() end)
    y = y - 40

    -- support table, built from whatever guides are loaded
    local lines = {}
    for _, c in ipairs(CLASS_ORDER) do
        local gs = CUI.LevelGuides and CUI.LevelGuides[c]
        if gs then
            for _, g in ipairs(gs) do
                local detail = g.role and (g.role .. " (" .. g.spec .. ")") or g.spec
                lines[#lines + 1] = { CLASS_NAMES[c] .. " - " .. g.name, detail .. ", " .. g.client }
            end
        end
    end
    local cmdItems = {
        { "/cuilevel pop", "an example of the level-up pop-up. Move it in Layout mode (Level-up pop-up)" },
        { "/cuilevel", "show the box now; /cuilevel 30 previews level 30; /cuilevel 24 restoration previews another guide (yours is not changed); /cuilevel list names the guides" },
        { "/cuiscan", "at your class trainer: saves the trainer's spells and checks the guide's levels (helps fix the guides)" },
        "Earth Warden is a community tank build; the other guides follow Wowhead's leveling guides for each spec. By my talents picks the guide of the talent tree with the most points and switches when you change talents. Spell Scout asks once at level 10.",
        "Once you have visited your class trainer, the levels it showed are used over the guide's.",
        "Every class has its own guides now.",
    }

    -- Which spell to use sits first (it is what you look at most); the lists below it move down
    -- when the quick reference changes height with the guide.
    local tipsY = y
    local tipsHead = W.Text(page, 12, T.accent)
    tipsHead:SetPoint("TOPLEFT", 4, tipsY)
    local lower = {}
    function BuildTips()
        if tipsHolder then tipsHolder:Hide() end
        for _, o in ipairs(lower) do o:Hide() end
        wipe(lower)
        local g = CurrentGuide()
        tipsHead:SetText(g and ("Which spell to use: " .. g.name) or "Which spell to use")
        local items = (g and g.tips) or { "No quick reference for this guide yet." }
        tipsHolder = W.Notes(page, 4, tipsY - 22, width, "", items)
        local ly = tipsY - 22 - tipsHolder:GetHeight() - 16
        local supported = W.Text(page, 12, T.accent)
        supported:SetPoint("TOPLEFT", 4, ly)
        supported:SetText("Guides included")
        local sbox = W.Notes(page, 4, ly - 22, width, "", lines)
        ly = ly - 22 - sbox:GetHeight() - 16
        local cbox = W.Notes(page, 4, ly, width, "", cmdItems)
        lower[1], lower[2], lower[3] = supported, sbox, cbox
    end
    BuildTips()
end)
