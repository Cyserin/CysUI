--------------------------------------------------------------------------------
-- Cys's UI - New features spotlight
--
-- So new things are easy to find after an update:
--   * a "New" page at the top of the settings: one card per new feature, what it does, where its settings
--     are, and a button that takes you there (or turns the module on);
--   * a small NEW tag beside those pages in the settings sidebar until you open them;
--   * a one-time pop-up after the update (after the What's New window, if that is showing).
-- Each release: replace SPOTLIGHT below with that version's new features. Bug-fix releases can leave it alone
-- (the pop-up only shows once per spotlight version).
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local SPOTLIGHT = {
    version = "0.58.61",
    items = {
        { title = "A cleaner look", page = "Skins",
          icon = "Interface\\Icons\\INV_Misc_Gem_Sapphire_02",
          text = "Near-black panels with thin dark edges everywhere, chat tabs in one strip, and the zone name inside the minimap. The settings window is rebuilt to match: every setting on one line, and search shows the setting it found. Your Border color marks what is selected or switched on.",
          where = "Interface: Skins, Window style. Warm brings the brown look back."},
        { title = "Weapon Swap, easier to read", page = "Weapon Swap", module = "weaponswap",
          icon = "Interface\\Icons\\INV_Sword_27",
          text = "The set you wear is in color inside a gold frame. Drop a weapon on the box to change a set. Sets that share a weapon swap right every time.",
          where = "Frames & Combat: Handy Extras, Weapon Swap."},
        { title = "Warnings", page = "Warnings", module = "alerts",
          icon = "Interface\\Icons\\Spell_Nature_Reincarnation",
          text = "One spot for everything that warns you: loose mobs, failed taunts, pulling aggro, kicks, Battle Shout, healer mana, deaths, raid warnings. Big means act now, the rest is a small line.",
          where = "Frames & Combat: Warnings. Try Show examples."},
        { title = "Missing list", page = "Warnings", module = "missingbuffs",
          icon = "Interface\\Icons\\INV_Potion_62",
          text = "Between pulls and on a ready check: the buffs, flask, food, potions and repairs you are missing. Nothing missing, nothing on screen.",
          where = "Frames & Combat: Warnings, under Missing list."},
        { title = "Combat Text", page = "Combat Text", module = "combattext",
          icon = "Interface\\Icons\\Ability_Warrior_SavageBlow",
          text = "Three modules became one. Rising numbers, one still number, both or off, for hits on you and hits on your target. New colors, and the numbers stay clear of names, trinkets and buffs.",
          where = "Frames & Combat: Combat Text. Try Show examples."},
        { title = "Cooldown bars by form and talent", page = "Cooldown Manager", module = "cooldowns",
          icon = "Interface\\Icons\\Ability_Druid_CatForm",
          text = "Give a whole bar its own rule: only in Cat Form, only with your secondary talents, only with a talent you picked. It comes and goes by itself, also in a fight.",
          where = "Cooldown Manager: the Shows box beside each of your bars."},
        { title = "Land button on the flight card", page = "Flight Timer", module = "flight",
          icon = "Interface\\Icons\\Ability_Mount_Gryphon_01",
          text = "Vehicle Exit moved into the Flight Timer. The card has a Land button at its end, and in a vehicle the same spot shows a Leave button.",
          where = "Frames & Combat: Handy Extras, Flight Timer. Try Show a test flight."},
        { title = "Kill Streak", page = "Kill Streak", module = "killstreak",
          icon = "Interface\\Icons\\Ability_Warrior_Challange",
          text = "Land a killing blow on an enemy player and it pops up with the name. Every kill without dying raises the multiplier, and quick ones get their own name: Double Kill, Triple Kill and up.",
          where = "Frames & Combat: PvP, Kill Streak tab. Try Show examples."},
        { title = "PvP Timers, rebuilt", page = "PvP Timers", module = "pvptimers",
          icon = "Interface\\Icons\\INV_BannerPVP_02",
          text = "Who wins, when and with what score, how many bases you need, when the flags are back, and every base and tower being taken, read from the map. Darkspear Islands too.",
          where = "Frames & Combat: PvP. Try Show sample bars."},
        { title = "Reputation bar at 60", page = "XP Bar", module = "xpbar",
          icon = "Interface\\Icons\\INV_Misc_Note_02",
          text = "At level 60 the XP bar turns into a reputation bar in the same spot, colored by your standing. Click it to pick a faction.",
          where = "Items & Leveling: XP & Reputation."},
        { title = "Leveling tools step aside at 60", page = "Modules",
          icon = "Interface\\Icons\\INV_Misc_Book_09",
          text = "Kill Tracker, Dungeon Runs, Level-Up Spells, Spell Ranks, Talent Planner and Quest Starter no longer load on your level 60 characters. Alts keep them, and you can keep any of them at 60.",
          where = "Modules: Leveling tools."},
    },
}

local function SeenDB()
    CysUIDB.spotlight = CysUIDB.spotlight or {}
    local s = CysUIDB.spotlight
    if s.version ~= SPOTLIGHT.version then
        s.version, s.pages, s.popup = SPOTLIGHT.version, {}, false
    end
    s.pages = s.pages or {}
    return s
end

local newPages = { New = true }
for _, it in ipairs(SPOTLIGHT.items) do if it.page then newPages[it.page] = true end end

-- for the settings sidebar (Config.lua)
function CUI:IsNewPage(title) return newPages[title] and not SeenDB().pages[title] end
function CUI:MarkPageSeen(title) if newPages[title] then SeenDB().pages[title] = true end end

--------------------------------------------------------------------------------
-- The "New" page
--------------------------------------------------------------------------------
CUI:RegisterPage("New", function(page)
    local width = W.SETTINGS_W
    W.Header(page, "New in Cys's UI " .. SPOTLIGHT.version, width):SetPoint("TOPLEFT", 0, -4)
    local intro = W.Text(page, 11, T.desc)
    intro:SetPoint("TOPLEFT", 4, -32)
    intro:SetWidth(width - 8)
    intro:SetText("What this update adds and where to find it. Everything has its own switch; the full list of changes is under Home > View changelog.")
    local y = -32 - intro:GetStringHeight() - 14

    for _, it in ipairs(SPOTLIGHT.items) do
        local card = CreateFrame("Frame", nil, page)
        card:SetPoint("TOPLEFT", 0, y)
        card:SetWidth(width)
        local line = W.Texture(card, "ARTWORK", T.line)
        line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT"); line:SetHeight(1)

        local icon = card:CreateTexture(nil, "ARTWORK")
        icon:SetSize(32, 32)
        icon:SetPoint("TOPLEFT", 0, -10)
        icon:SetTexture(it.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        if (it.icon or ""):find("Icons\\") then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end

        local title = W.Text(card, 13, T.accent)
        title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 12, 1)
        title:SetText(it.title)
        local text = W.Text(card, 12, T.text)
        text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
        text:SetWidth(width - 44 - 130)
        text:SetSpacing(2)
        text:SetText(it.text)
        local where = W.Text(card, 11, W.GREY)
        where:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -4)
        where:SetWidth(width - 44 - 130)
        where:SetText(it.where or "")

        local btn = W.Button(card, 110, 24, "Open settings")
        local function Paint()
            if it.module and not CUI:IsModuleEnabled(it.module) then
                btn:SetLabel(btn.turned and "On after /reload" or "Turn it on")
            else
                btn:SetLabel("Open settings")
            end
        end
        btn:SetScript("OnClick", function()
            if it.module and not CUI:IsModuleEnabled(it.module) then
                CUI:SetModuleEnabled(it.module, true)
                btn.turned = true
                Paint()
            elseif it.page then
                CUI:OpenConfig(it.page)
            end
        end)
        Paint()

        btn:SetPoint("TOPRIGHT", 0, -11)
        function card:Reflow() -- (the settings window runs this once the text is on screen)
            self:SetHeight(math.max(10 + title:GetStringHeight() + 4 + text:GetStringHeight() + 4 + where:GetStringHeight() + 11, 54))
        end
        card:Reflow()
        y = y - card:GetHeight() - 4
    end
    page.contentHeight = -y + 20
end)

--------------------------------------------------------------------------------
-- One-time pop-up after an update
--------------------------------------------------------------------------------
local popup
local function ShowPopup()
    local s = SeenDB()
    if s.popup or InCombatLockdown() then return end
    s.popup = true
    if not popup then
        local f = CreateFrame("Frame", "CysUINewFeaturesFrame", UIParent)
        popup = f
        f:SetSize(340, 80)
        f:SetPoint("CENTER", 0, 120)
        f:SetFrameStrata("DIALOG")
        f:SetClampedToScreen(true)
        f:EnableMouse(true)
        W.Texture(f, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.97 }):SetAllPoints()
        W.Border(f, 1, T.border, "BORDER")
        local title = W.Text(f, 14, T.accent)
        title:SetPoint("TOP", 0, -14)
        title:SetText("New in Cys's UI " .. SPOTLIGHT.version)
        local y = -42
        for _, it in ipairs(SPOTLIGHT.items) do
            if it.module then -- the headline features
                local icon = f:CreateTexture(nil, "ARTWORK")
                icon:SetSize(20, 20)
                icon:SetPoint("TOPLEFT", 24, y)
                icon:SetTexture(it.icon)
                if (it.icon or ""):find("Icons\\") then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
                local t = W.Text(f, 12, T.text)
                t:SetPoint("LEFT", icon, "RIGHT", 8, 0)
                t:SetText(it.title)
                y = y - 26
            end
        end
        local more = W.Text(f, 10, T.dim, "CENTER")
        more:SetPoint("TOP", 0, y - 4)
        more:SetText("and more: see What's new in /cui")
        y = y - 24
        local show = W.Button(f, 120, 24, "Show me", true)
        show:SetPoint("TOPRIGHT", f, "TOP", -6, y - 6)
        show:SetScript("OnClick", function() f:Hide(); CUI:OpenConfig("New") end)
        local close = W.Button(f, 120, 24, "Close")
        close:SetPoint("TOPLEFT", f, "TOP", 6, y - 6)
        close:SetScript("OnClick", function() f:Hide() end)
        f:SetHeight(-y + 44)
        tinsert(UISpecialFrames, "CysUINewFeaturesFrame")
    end
    popup:Show()
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
    C_Timer.After(4, function()
        if SeenDB().popup then return end
        -- wait for the What's New window to be closed, if it is up
        local cl = _G.CysChangelogFrame
        if cl and cl:IsShown() then
            local hooked = false
            cl:HookScript("OnHide", function()
                if hooked then return end
                hooked = true
                C_Timer.After(0.3, ShowPopup)
            end)
        else
            ShowPopup()
        end
    end)
end)
