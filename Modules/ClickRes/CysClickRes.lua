--------------------------------------------------------------------------------
-- Cys's UI - Click to Res
--
-- Left-click a dead friendly player's frame (party, raid, target, focus) and your resurrection spell goes
-- on them. Left-click anyone alive and it still just targets them, same as before.
--   Priest: Resurrection   Paladin: Redemption   Shaman: Ancestral Spirit   Druid: Rebirth (works in combat)
--
-- How: plain left click on every Cys unit frame becomes a tiny macro:
--     /target [@mouseover]
--     /cast [@mouseover,help,dead,nocombat] Redemption(Rank 5)
-- The game checks "dead" and "help" at the moment you click, so nothing has to change in combat.
-- Only the plain left click is touched: Shift/Ctrl/Alt clicks and right click stay as they were.
-- Left-click heals bound in Click-Casting (any modifier) get the res put in front of them: a dead friend
-- gets the res, a live one gets the heal. Always your highest rank of the res.
-- With Clique: Clique keeps all its bindings; a left click on a dead friendly player is sent to the res
-- just before Clique would act (see "With Clique" below). Alive players get Clique's binding as normal.
--------------------------------------------------------------------------------
local CUI = CysUI

local CR = {}
CUI.ClickRes = CR

-- the first rank's spell ID; /cast by name always uses your highest rank
local RES = {
    PRIEST = { id = 2006 },                -- Resurrection
    PALADIN = { id = 7328 },               -- Redemption
    SHAMAN = { id = 2008 },                -- Ancestral Spirit
    DRUID = { id = 20484, combat = true }, -- Rebirth (a battle res)
}

local pending = false
local touched = {} -- frames we wrote to, so turning off can put them back

local function CliqueLoaded()
    local f = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    return f and f("Clique") and true or false
end

local function SpellName(id)
    local n = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    if not n and GetSpellInfo then n = GetSpellInfo(id) end
    return n
end

-- your highest known rank of a spell, from the spellbook: "Redemption(Rank 5)" (or just the name if it has
-- no ranks). Written out in full so the click never falls back to a lower rank.
local function HighestRank(name)
    local best
    local function Look(n, sub)
        if n ~= name then return end
        local r = tonumber(tostring(sub or ""):match("(%d+)")) or 0
        if not best or r > best then best = r end
    end
    if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and Enum and Enum.SpellBookSpellBank then
        local bank = Enum.SpellBookSpellBank.Player
        local SPELL = Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
        for s = 1, C_SpellBook.GetNumSpellBookSkillLines() do
            local line = C_SpellBook.GetSpellBookSkillLineInfo(s)
            if line and not line.isGuild then
                for i = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
                    local ok, info = pcall(C_SpellBook.GetSpellBookItemInfo, i, bank)
                    if ok and info and (not SPELL or info.itemType == SPELL) then Look(info.name, info.subName) end
                end
            end
        end
    elseif GetNumSpellTabs and GetSpellBookItemName then
        for t = 1, GetNumSpellTabs() do
            local _, _, offset, num = GetSpellTabInfo(t)
            for i = offset + 1, offset + num do Look(GetSpellBookItemName(i, BOOKTYPE_SPELL or "spell")) end
        end
    end
    if not best then return end
    if best > 0 then return name .. "(Rank " .. best .. ")" end
    return name
end

-- the res for this character: spell text ("Redemption(Rank 5)") and its macro condition, or nil when
-- there is nothing to cast (not learned yet, other class, module off, Clique running)
local cache
function CR.Res()
    if not CUI:IsModuleEnabled("clickres") then return end
    if cache ~= nil then return cache or nil end
    cache = false
    local _, class = UnitClass("player")
    local res = RES[class]
    local name = res and SpellName(res.id)
    local spell = name and HighestRank(name)
    if spell then
        cache = { spell = spell, cond = res.combat and "[@mouseover,help,dead]" or "[@mouseover,help,dead,nocombat]" }
    end
    return cache or nil
end

-- macro lines that res a dead friend and stop there. Click-Casting puts these in front of every
-- left-click heal, so a dead player gets the res instead of a heal that can't land.
function CR.ResLines()
    if CliqueLoaded() then return end
    local r = CR.Res()
    if not r then return end
    return "/cast " .. r.cond .. " " .. r.spell .. "\n/stopmacro [@mouseover,help,dead]\n"
end

-- plain left click when it is still "target": target, then res if they're dead
local function MacroText()
    if CliqueLoaded() then return end
    local r = CR.Res()
    if not r then return end
    return "/target [@mouseover]\n/cast " .. r.cond .. " " .. r.spell
end

local function Write(f, text)
    if type(f) ~= "table" or not f.SetAttribute or (f.IsForbidden and f:IsForbidden()) then return end
    if not f.GetAttribute or not f:GetAttribute("unit") then return end -- only unit frames
    if text then
        f:SetAttribute("type1", "macro")
        f:SetAttribute("macrotext1", text)
        touched[f] = true
    elseif touched[f] then
        -- back to the plain left click the frame had (its "*type1" = target still applies)
        f:SetAttribute("type1", nil)
        f:SetAttribute("macrotext1", nil)
        touched[f] = nil
    end
end

--------------------------------------------------------------------------------
-- With Clique: Clique owns every click on the frames, so we don't touch its bindings. Instead each frame
-- gets a small secure check that runs just before the click: a left click (any modifier) on a dead
-- friendly player is turned into our own made-up button "cysres", which casts the res. Every other
-- click goes on to Clique untouched. Works on every frame Clique handles (CysUI's, Blizzard's, others').
--------------------------------------------------------------------------------
local header
local PRE_CLICK = [=[
    if button ~= "LeftButton" then return end
    local cond = self:GetAttribute("cys-res-cond")
    local unit = self:GetAttribute("unit")
    if not cond or not unit then return end
    if SecureCmdOptionParse("[@" .. unit .. "," .. cond .. "] res") == "res" then return "cysres" end
]=]

local function CliqueFrames()
    local out = {}
    for f, on in pairs(_G.ClickCastFrames or {}) do if on then out[f] = true end end
    local C = _G.Clique
    if type(C) == "table" then
        for _, list in ipairs({ C.ccframes, C.hccframes }) do
            if type(list) == "table" then
                for f, on in pairs(list) do if on and type(f) == "table" then out[f] = true end end
            end
        end
    end
    return out
end

local function WriteClique(f, r)
    if type(f) ~= "table" or not f.SetAttribute or (f.IsForbidden and f:IsForbidden()) then return end
    if not f.GetAttribute or not f:GetAttribute("unit") then return end
    if r then
        if not f.cysResWrapped then
            header = header or CreateFrame("Frame", "CysClickResHeader", UIParent, "SecureHandlerBaseTemplate")
            SecureHandlerWrapScript(f, "OnClick", header, PRE_CLICK)
            f.cysResWrapped = true
        end
        f:SetAttribute("cys-res-cond", r.cond:match("^%[@mouseover,(.+)%]$"))
        f:SetAttribute("*type-cysres", "spell")
        f:SetAttribute("*spell-cysres", r.spell)
        touched[f] = true
    elseif touched[f] then
        f:SetAttribute("cys-res-cond", nil) -- the check stays but does nothing
        f:SetAttribute("*type-cysres", nil)
        f:SetAttribute("*spell-cysres", nil)
        touched[f] = nil
    end
end

function CR.Apply()
    if InCombatLockdown() then pending = true; return end
    pending = false
    if CliqueLoaded() then
        local r = CR.Res()
        for f in pairs(CliqueFrames()) do pcall(WriteClique, f, r) end
        if not r then for f in pairs(touched) do pcall(WriteClique, f, nil) end end
        return
    end
    local text = MacroText()
    local frames = _G.ClickCastFrames or {}
    for f, on in pairs(frames) do
        if on then pcall(Write, f, text) end
    end
    -- frames that left the table since last time
    if not text then for f in pairs(touched) do pcall(Write, f, nil) end end
end

function CR.Enable()
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    ev:RegisterEvent("PLAYER_REGEN_ENABLED")
    ev:RegisterEvent("GROUP_ROSTER_UPDATE")
    ev:RegisterEvent("SPELLS_CHANGED")
    ev:SetScript("OnEvent", function(_, event)
        if event == "SPELLS_CHANGED" then
            local before = cache and cache.spell
            cache = nil
            local r = CR.Res()
            -- a new rank learned: Click-Casting's left-click heals carry the res line too
            if (r and r.spell) ~= before and CUI.ClickCast and CUI.ClickCast.Apply then CUI.ClickCast.Apply() end
            if (r and r.spell) ~= before then pending = true end
        end
        if event == "PLAYER_REGEN_ENABLED" and not pending then return end
        -- raid frames are made a moment after the roster changes: look once they exist
        C_Timer.After(0.5, CR.Apply)
    end)
    C_Timer.After(1, CR.Apply)
end

CUI:RegisterModule({
    key = "clickres",
    name = "Click to Res",
    addon = "CysUI",
    class = { "PRIEST", "PALADIN", "SHAMAN", "DRUID" },
    desc = "Left-click a dead group member's frame to resurrect them with your highest rank (Rebirth for Druids). Alive players get your normal left click. Works with Clique too.",
    onEnable = CR.Enable,
})
