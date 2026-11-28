-- Base panel: the Pal bed count leaves out the Pals that never sleep.
-- The game's panel (WBP_IngameMenu_Task_Simple, "Set Camp Pal and Bed Num") writes "beds/Pals" for every Pal of the
-- base, in red with "Pals without Pal beds will get stressed!" when the Pals outnumber the beds. A Pal for which the
-- game's own IsNocturnal() is true never sleeps (the Insomnia passive: "Does not sleep and continues to work even at
-- night"), so it needs no bed. After the game's "Set Pal Slots", this writes "beds/Pals that sleep", and takes the red
-- and the warning away when the beds are enough.
-- Seen in game on 2026-11-28: IsNocturnal() is true for Insomnia Pals only. Dark Pals (Bastet, NightLady,
-- Manticore_Dark), whose species carries the Nocturnal flag of DT_PalMonsterParameter, answer false and stay counted.
-- Writes only those two widgets of the panel, and only when the base has a Pal that never sleeps.
local helpers = require("UEHelpers")
local PATH = "/Game/Pal/Blueprint/UI/UserInterface/IngameMenu/Task/WBP_IngameMenu_Task_Simple.WBP_IngameMenu_Task_Simple_C"
local HOOK = PATH .. ":Set Pal Slots"
local WHITE = "/Game/Pal/Material/UI/Fontcolor/MI_UI_Color_White_01.MI_UI_Color_White_01" -- the panel's own "enough"
local COLLAPSED = 1

local hooked, failure, last, white = false, nil, nil, nil
local told = {} -- character id -> true once its line is in the log
local function valid(o) return o and o:IsValid() end
local function log(s) print("[Palished] " .. tostring(s) .. "\n") end

-- Pals in the slots, and how many of them never sleep. The log names each kind of Pal once, with both of the game's
-- night answers, so a game session shows which Pals were left out.
local function count(slots)
    local all, awake = 0, 0
    slots:ForEach(function(_, element)
        local slot = element:get()
        if not valid(slot) or slot:IsEmpty() then return end
        local handle = slot:GetHandle()
        local pal = valid(handle) and handle:TryGetIndividualParameter() or nil
        if not valid(pal) then return end
        all = all + 1
        local nocturnal = pal:IsNocturnal() == true
        if nocturnal then awake = awake + 1 end
        local id = pal:GetCharacterID():ToString()
        if not told[id] then
            told[id] = true
            local ok, owl = pcall(function() return pal:IsNightOwl() end)
            log("Beds: " .. id .. (nocturnal and " never sleeps" or " sleeps") .. " (IsNocturnal " .. tostring(nocturnal)
                .. ", IsNightOwl " .. (ok and tostring(owl) or "unavailable") .. ")")
        end
    end)
    return all, awake
end

local function rewrite(panel, slots, beds)
    local all, awake = count(slots)
    if awake == 0 then return end -- the game's count is already right
    local sleepers = all - awake
    panel.Text_BedNum:SetText(helpers.GetKismetTextLibrary():Conv_StringToText(beds .. "/" .. sleepers))
    if sleepers <= beds then
        if not valid(white) then white = StaticFindObject(WHITE) end
        if valid(white) then panel.Text_BedNum:SetFontMaterial(white) end
        panel.Text_BedInsufficient:SetVisibility(COLLAPSED)
    end
    local line = beds .. "/" .. sleepers .. " (" .. awake .. " of " .. all .. " Pals never sleep)"
    if line ~= last then last = line; log("Beds: " .. line) end
end

local function after(context, slots, _, beds)
    local ok, err = pcall(function()
        local panel = context:get()
        if not valid(panel) then return end
        rewrite(panel, slots:get(), beds:get())
    end)
    if not ok and failure ~= tostring(err) then
        failure = tostring(err)
        log("ERROR bed count: " .. failure)
    end
end

return function(later)
    local function hook()
        -- Blueprint functions exist only after their package has loaded.
        if hooked or not valid(StaticFindObject(HOOK)) then return end
        RegisterHook(HOOK, after)
        hooked = true
    end
    NotifyOnNewObject(PATH, function()
        if not hooked then later(100, hook) end
    end)
    -- A mod loaded in the middle of a game finds the function already there (one second after load: see main.lua).
    later(1000, hook)
    log("Loaded: base bed count leaves out the Pals that never sleep (the game's IsNocturnal: Insomnia)")
end
