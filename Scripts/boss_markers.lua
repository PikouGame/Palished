-- Compass: field bosses and bounties near the player, drawn with the world map's own boss icon.
-- The list is the map's own (DT_BossSpawnerLoactionData, read as WBP_Map_Base "Setup Boss Icon" does); each boss
-- in range gets the map's WBP_Map_IconBoss, so it shows exactly what the map shows: "?" while its place is hidden,
-- the boss's picture once found, the game's blue check once defeated. A horned-skull badge (the game's
-- T_icon_compass_boss) sits at the check's corner while the boss is found and not defeated.
-- The compass places it: the icon goes into its CustomMarkerMap, whose entries the compass shows within their own
-- distance (GetVisibleIcons, every second) and slides along the bar (Update Icon). The distance is the
-- fast-travel statue's: DT_LocationUIData gives PointFastTravel a displayLength of 300 m.
-- Holder: WBP_IngameCompass_BossTower (the compass arrow and the distance text; its tower picture is hidden).
-- Not handled: oil rigs (no boss picture on the map), and a randomizer world's substitutes (the map's
-- GetRandomSpawnerGroupInfo branch): such a world shows the table's boss.
local LIST = "/Game/Pal/DataTable/UI/DT_BossSpawnerLoactionData.DT_BossSpawnerLoactionData"
local COMPASS = "/Game/Pal/Blueprint/UI/UserInterface/InGame/Compass/WBP_Ingame_Compass.WBP_Ingame_Compass_C"
local HOLDER = "/Game/Pal/Blueprint/UI/UserInterface/InGame/Compass/WBP_IngameCompass_BossTower.WBP_IngameCompass_BossTower_C"
local ICON = "/Game/Pal/Blueprint/UI/UserInterface/Map/WBP_Map_IconBoss.WBP_Map_IconBoss_C"
local SKULL = "/Game/Pal/Texture/UI/InGame/T_icon_compass_boss.T_icon_compass_boss"
local WIDGETS = "/Script/UMG.Default__WidgetBlueprintLibrary"
local UTILITY = "/Script/Pal.Default__PalUtility"
local IMAGE = "/Script/UMG.Image"
local RANGE = 300 -- m: the statue's compass distance; the compass hides the icon beyond it
local NEAR, FAR = 35000, 45000 -- cm: an icon is made inside NEAR and given back beyond FAR
local SCALE = 0.75 -- the map icon's 64-unit frame in the compass's 48-unit icon box
local EVERY = 1000 -- ms
local COLLAPSED, SEEN = 1, 3 -- ESlateVisibility: Collapsed, HitTestInvisible

local bosses -- {name, character, level, at={X,Y,Z}, map, id} for each row, read once
local compass, made, failure = nil, {}, nil -- made: boss index -> {holder, icon, badge, done, mark}
local utility, widgets, skull
local function valid(o) return o and o:IsValid() end
local function log(s) print("[Palished] " .. tostring(s) .. "\n") end
local function text(v) if type(v) == "string" then return v end return v:ToString() end
local function vector(v) return {X=v.X, Y=v.Y, Z=v.Z} end
local function asset(path)
    local o = StaticFindObject(path)
    if not valid(o) then o = LoadAsset(path) end
    assert(valid(o), "Unavailable: " .. path)
    return o
end

-- The map's list, once. The map name filters out bosses of another map layer at the same coordinates.
local function read(context)
    local list, data = {}, nil
    local ok = pcall(function() data = utility:GetLocalWorldMapData(context) end)
    if not ok or not valid(data) then data = nil end
    asset(LIST):ForEachRow(function(_, row)
        local name = text(row.SpawnerID)
        if not name:lower():find("oilrig", 1, true) then
            local at = vector(row.Location)
            local map = data and text(data:GetMapNameByWorldLocation(at)) or nil
            list[#list + 1] = {name=name, character=text(row.CharacterID), level=row.Level, at=at, map=map}
        end
    end)
    for i, b in ipairs(list) do b.id = {A=0x50616C69, B=0x73686564, C=0x426F7373, D=i} end -- "Palished Boss" + row
    log("Compass: " .. #list .. " bosses read from the map's list")
    return list
end

local function drop(i)
    local m = made[i]
    made[i] = nil
    if valid(compass) then compass.CustomMarkerMap:Remove(bosses[i].id) end
    if valid(m.holder) then m.holder:RemoveFromParent() end
end

-- Asks the map icon its state, then shows the badge on a found boss not yet defeated. Writes only on a change.
local function refresh(m)
    if m.done then return end
    m.icon:UpdateBossIconState()
    local done = m.icon["Is Defeated"] == true
    local hidden = m.icon.Image_HiddenLocation:GetVisibility() ~= COLLAPSED
    local mark = not done and not hidden
    if m.mark ~= mark then
        m.badge:SetVisibility(mark and SEEN or COLLAPSED)
        m.mark = mark
    end
    m.done = done -- the defeat record is kept for good: the icon is not asked again
end

local function make(i)
    local b = bosses[i]
    local pc = utility:GetLocalPlayerController(compass)
    local holder = widgets:Create(compass, asset(HOLDER), pc)
    local icon = widgets:Create(compass, asset(ICON), pc)
    assert(valid(holder) and valid(icon), "Could not create the boss icon")
    local m = {holder=holder, icon=icon}
    made[i] = m
    -- the holder, set up as the compass sets up a custom marker ("Add Custom Marker")
    holder:SetTargetLocation(b.at, false)
    holder:SetLocationID(b.id)
    holder:SetVisibility(COLLAPSED)
    holder:SetDisplayDistance(RANGE)
    compass.CustomMarkerMap:Add(b.id, holder)
    local slot = compass.IconCanvas:AddChildToCanvas(holder)
    slot:SetAnchors({Minimum={X=0.5, Y=0}, Maximum={X=0.5, Y=0}})
    slot:SetPosition({X=0, Y=0})
    -- the map icon, in the holder's picture box
    local picture = holder.Image_Icon
    local box = picture.Slot
    local inner = picture:GetParent():AddChildToCanvas(icon)
    inner:SetPosition(box:GetPosition())
    inner:SetSize(box:GetSize())
    picture:SetVisibility(COLLAPSED)
    icon:SetBoss(FName(b.character), b.level, FName(b.name), FName(b.character), FName(b.name), b.at, FName(b.map or "None"))
    icon:SetRenderScale({X=SCALE, Y=SCALE})
    icon:SetVisibility(SEEN)
    -- the badge, at the place and size of the map icon's own check
    local check = icon.Image_ClearMark
    local badge = StaticConstructObject(StaticFindObject(IMAGE), icon.WidgetTree, FName("PalishedBossBadge"))
    assert(valid(badge), "Could not create the boss badge")
    m.badge = badge
    -- The texture is held only by our badges: the game collects it at the title screen and once every badge is given
    -- back. A dead handle here would write into freed memory (client crashes of 2026-11-28), so it is taken again.
    if not valid(skull) then skull = asset(SKULL) end
    badge:SetBrushFromTexture(skull, false)
    badge:SetVisibility(COLLAPSED)
    local corner, place = check:GetParent():AddChildToCanvas(badge), check.Slot
    corner:SetAnchors(place:GetAnchors())
    corner:SetAlignment(place:GetAlignment())
    corner:SetPosition(place:GetPosition())
    corner:SetSize(place:GetSize())
    refresh(m)
    log("Compass: boss icon made for " .. b.name .. (m.done and " (defeated)" or m.mark and "" or " (hidden)"))
end

local function tick()
    if failure then return end -- stopped after an error, until the next compass
    if not valid(compass) then
        compass, made = nil, {}
        return
    end
    local me = utility:GetPalmi(compass)
    if not valid(me) then return end
    local here = me:K2_GetActorLocation()
    local map
    for i, b in ipairs(bosses) do
        local dx, dy, dz = b.at.X - here.X, b.at.Y - here.Y, b.at.Z - here.Z
        local d = dx * dx + dy * dy + dz * dz
        local m = made[i]
        if m and (not valid(m.holder) or not valid(m.icon) or d > FAR * FAR) then
            drop(i)
        elseif m then
            refresh(m)
        elseif d < NEAR * NEAR then
            if map == nil then
                local data = utility:GetLocalWorldMapData(compass)
                map = valid(data) and text(data:GetCurrentPlayMapName()) or false
            end
            if not map or not b.map or b.map == map then make(i) end
        end
    end
end
local function guarded()
    local ok, err = pcall(tick)
    if ok then return end
    for i in pairs(made) do pcall(drop, i) end
    made = {}
    failure = tostring(err)
    log("ERROR compass bosses, off until the next world load: " .. failure)
end

local function adopt(o)
    if not valid(o) or o:HasAnyFlags(0x30) then return end -- not a class default or archetype
    if valid(compass) and compass:GetAddress() == o:GetAddress() then return end
    for i in pairs(made) do pcall(drop, i) end
    compass, made, failure = o, {}, nil
    utility = utility or asset(UTILITY)
    widgets = widgets or asset(WIDGETS)
    if not valid(skull) then skull = asset(SKULL) end
    bosses = bosses or read(o)
    guarded()
end

return function(later)
    NotifyOnNewObject(COMPASS, function(o)
        later(1000, function() adopt(o) end) -- after its Construct has bound its own markers
    end)
    -- A mod loaded in the middle of a game finds the compass that already exists (one second after load: see main.lua).
    later(1000, function()
        for _, o in ipairs(FindAllOf("WBP_Ingame_Compass_C") or {}) do adopt(o) end
    end)
    LoopInGameThreadWithDelay(EVERY, guarded)
    log("Loaded: compass boss icons within " .. RANGE .. " m (the map's own icon; skull until defeated)")
end
