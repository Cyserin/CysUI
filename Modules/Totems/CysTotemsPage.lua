--------------------------------------------------------------------------------
-- Cys's UI - Totem Bar settings page (listed under Class > Shaman)
-- The bar itself is in CysTotems.lua and is mostly run from its right-click menus; this page holds the
-- switches and explains the clicks. It is listed for every class so the Class section shows what Shamans have.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T
local _, myClass = UnitClass("player")

CUI:RegisterPage("Totem Bar", function(page)
    local width = 480
    W.Header(page, "Totem bar", width):SetPoint("TOPLEFT", 0, -4)

    local intro = W.Text(page, 12, T.text)
    intro:SetPoint("TOPLEFT", 4, -34)
    intro:SetWidth(width - 8)
    intro:SetJustifyV("TOP")
    intro:SetSpacing(3)
    if myClass ~= "SHAMAN" then
        intro:SetText("Shaman only: a bar with a button for each totem element. There is nothing to set on your class; log in on a Shaman to see the options.")
        page.contentHeight = 120
        return
    end
    intro:SetText("A bar with one button per totem element, Drop All and a weapon-imbue button. Switch it off under Modules; move it with the button below or /cui layout.")

    local db = CysTotemsDB or {}
    local look = CUI.TotemLook -- nil while the module is off
    local y = -92
    local demo -- the preview under Style; every setting that changes the look repaints it
    local function Changed()
        if look then look.Refresh() end
        if demo then demo:Paint() end
    end
    local function Check(label, key, onByDefault, after)
        local c = W.Checkbox(page, label, function() if onByDefault then return db[key] ~= false end return db[key] end,
            function(on) db[key] = on and true or false; if after then after() end end)
        c:SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    local function Pick(options, get, set, prefix)
        local d = W.Dropdown(page, 320, options, get, set, prefix)
        d:SetPoint("TOPLEFT", 4, y)
        y = y - 32
        return d
    end

    W.Header(page, "Look", width):SetPoint("TOPLEFT", 0, y)
    y = y - 34
    Pick({ { "strip", "Strip: joined icons, a thin line runs down" }, { "bars", "Strip with timers: the time under each icon" },
        { "list", "Named list: which totem is set" }, { "classic", "Classic: the look before 0.58.90" } },
        function() return db.style or "strip" end, function(v) db.style = v; Changed() end, "Style: ")
    if look and look.Demo then
        demo = look.Demo(page, W.SETTINGS_W, 128)
        demo:SetPoint("TOPLEFT", 0, y)
        y = y - 128 - 12
    end
    Pick({ { "gold", "Gold, like the Cooldown Manager" }, { "element", "The totem's element" } },
        function() return db.line or "gold" end, function(v) db.line = v; Changed() end, "Line color: ")
    Pick({ { "dark", "Dark, like the windows" }, { "color", "Border color, like the Cooldown Manager" } },
        function() return db.edge or "dark" end, function(v) db.edge = v; Changed() end, "Edges: ")
    W.Stepper(page, "Icon height", function() return db.size or 34 end, function(v) db.size = v; Changed() end, 24, 48, 1, "")
        :SetPoint("TOPLEFT", 4, y)
    y = y - 34
    Check("Names under the icons", "names", false, Changed)
    Check("Show the Drop all button", "showDrop", true, Changed)
    Check("Show the weapon button", "showImbue", true, Changed)
    y = y - 10

    if look and CUI.AttachTargets and CUI.movers and CUI.movers.totems then
        W.Header(page, "Place", width):SetPoint("TOPLEFT", 0, y)
        y = y - 34
        local targets = {}
        for _, o in ipairs(CUI:AttachTargets()) do
            if o[1] ~= "totems" then targets[#targets + 1] = o end
        end
        local spot
        Pick(targets, function() return (CUI:GetAttach("totems")) end,
            function(v) CUI:SetAttach("totems", v); if spot and spot.Refresh then spot:Refresh() end Changed() end, "Attach to: ")
        spot = Pick(CUI:AttachSpots(), function() local _, s = CUI:GetAttach("totems"); return s end,
            function(v) CUI:SetAttach("totems", nil, v); Changed() end, "Where it sits: ")
        Check("As wide as what it is attached to", "match", true, Changed)
        y = y - 10
    end

    W.Header(page, "Alerts and macros", width):SetPoint("TOPLEFT", 0, y)
    y = y - 34
    Check("Warn before a totem runs out", "alertExpiring")
    Check("Tell me when a totem is gone", "alertGone")
    -- the action-bar macros (also in Drop All's right-click menu)
    local mac = W.Checkbox(page, "Keep the action-bar macros in step (CT_Earth, CT_Fire and so on)",
        function() return db.macros end,
        function(on)
            db.macros = on and true or false
            if on and _G.CysTotemsSyncMacros then
                _G.CysTotemsSyncMacros(true)
                CUI:Print("Totem macros are ready in /macro (character macros). Drag them onto your bars; they follow your picks.")
            end
        end)
    mac:SetPoint("TOPLEFT", 4, y)
    y = y - 26

    y = y - 8
    local move = W.Button(page, 240, 22, "Move the bar (layout mode)")
    move:SetPoint("TOPLEFT", 4, y)
    move:SetScript("OnClick", function() CUI:ToggleLayout() end)
    y = y - 40

    W.Notes(page, 4, y, width, "", {
        { "Left-click", "a totem button drops the totem you picked for that element." },
        { "Right-click", "a totem button to pick a different totem (only totems you know are listed)." },
        { "Drop All", "drops your four picks in order, one per press. Right-click it for loadouts and options, including keeping action-bar macros in step with your picks." },
        { "Classic", "keeps its own size. Line color, edges, icon height, names and the matching width are for the other three styles." },
        { "Cooldown Manager", "pick one of its bars under Attach to and Border color under Edges, and the totems sit there as one more row." },
        { "/cystotems", "load <name> switches to a saved loadout and works in a macro." },
    })
end, nil, "SHAMAN")
