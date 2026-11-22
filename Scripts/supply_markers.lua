-- Compass: the two supply drops get pictures of what really fell, a bandit crate or a meteorite.
-- The game gives both one marker type (SupplyMarker, texture T_icon_compass_16, DT_LocationUIData).
-- What lies at the marker tells them apart:
--   crate: BP_MapObject_SupplyDrop, whose model (PalMapObjectSupplyStorageModel) carries the marker's
--          LocationId; or BP_SupplyDropActor_Capsule still falling, aimed at the marker;
--   meteorite: BP_MapObject_MeteorDrop_Damagable at the marker; or BP_SupplyDropActor_Meteor still falling.
-- A marker that matches neither keeps the game's icon. Writes only into the supply markers' own icon.
-- Pictures: Icons/supply-crate.png and Icons/supply-meteorite.png, rendered from the game's own models
-- (SM_supplyBox_A, SM_Meteor), loaded with the engine's ImportFileAsTexture2D. Without them the crate
-- falls back to the game's box (T_icon_compass_02) and the meteorite keeps the game's meteor.
local ICON = "/Game/Pal/Blueprint/UI/UserInterface/InGame/Compass/WBP_IngameCompass_Supply.WBP_IngameCompass_Supply_C"
local WATCH = { -- path, short class name for the load pass, kind, how to read its place
    {"/Game/Pal/Blueprint/MapObject/Supply/BP_MapObject_SupplyDrop.BP_MapObject_SupplyDrop_C", "BP_MapObject_SupplyDrop_C", "crate", "actor"},
    {"/Game/Pal/Blueprint/Supply/BP_SupplyDropActor_Capsule.BP_SupplyDropActor_Capsule_C", "BP_SupplyDropActor_Capsule_C", "crate", "target"},
    {"/Game/Pal/Blueprint/MapObject/Object/BP_MapObject_MeteorDrop_Damagable.BP_MapObject_MeteorDrop_Damagable_C", "BP_MapObject_MeteorDrop_Damagable_C", "meteor", "actor"},
    {"/Game/Pal/Blueprint/Supply/BP_SupplyDropActor_Meteor.BP_SupplyDropActor_Meteor_C", "BP_SupplyDropActor_Meteor_C", "meteor", "target"},
}
local MODEL = "/Script/Pal.PalMapObjectSupplyStorageModel"
local BOX = "/Game/Pal/Texture/UI/InGame/T_icon_compass_02.T_icon_compass_02"
local RENDERING = "/Script/Engine.Default__KismetRenderingLibrary"
local FILES = {crate="supply-crate.png", meteor="supply-meteorite.png"}
local RADIUS = 1500 -- cm, flat distance from the marker to what fell there

local icons, models, things = {}, {}, {} -- entries {o=object, key=its address when found[, kind, how]}
local painted = {} -- marker address -> kind drawn
local pictures = {} -- kind -> {tex=texture, file=path} or {file=false} once absent or refused
local function valid(o) return o and o:IsValid() end
local function live(o) return valid(o) and not o:HasAnyFlags(0x30) end -- not a class default or archetype
local function log(s) print("[Palished] " .. tostring(s) .. "\n") end
-- A dead entry goes before anything is added: an address freed by the engine can come back as a new object.
local function prune(list)
    for i = #list, 1, -1 do
        if not live(list[i].o) then
            if list == icons then painted[list[i].key] = nil end
            table.remove(list, i)
        end
    end
end
local function remember(list, o, kind, how)
    prune(list)
    if not live(o) then return end
    local key = o:GetAddress()
    for _, x in ipairs(list) do if x.key == key then return end end
    list[#list + 1] = {o=o, key=key, kind=kind, how=how}
end
local function blank(g) return g.A == 0 and g.B == 0 and g.C == 0 and g.D == 0 end
local function same(a, b) return a.A == b.A and a.B == b.B and a.C == b.C and a.D == b.D end
local function near(a, b)
    local dx, dy = a.X - b.X, a.Y - b.Y
    return dx * dx + dy * dy <= RADIUS * RADIUS
end

local function kindOf(icon)
    local id = icon.MyLocationID
    if not blank(id) then
        for _, model in ipairs(models) do
            if same(model.o.LocationId, id) then return "crate" end
        end
    end
    local at = icon["Target Location"] -- the compass copies the marker's place here on its first tick
    if at.X == 0 and at.Y == 0 then return nil end
    for _, t in ipairs(things) do
        local place = t.how == "actor" and t.o:K2_GetActorLocation() or t.o.TargetLocation
        if near(place, at) then return t.kind end
    end
end

-- The mod's folder, from this script's own path (…/Palished/Scripts/supply_markers.lua).
local function iconFile(kind)
    local source = debug.getinfo(1, "S").source:gsub("^@", "")
    local root, sep = source:match("^(.*)([/\\])[Ss]cripts[/\\][^/\\]+$")
    if not root then return nil end
    return root .. sep .. "Icons" .. sep .. FILES[kind]
end
local function picture(kind, context)
    local p = pictures[kind]
    if p and valid(p.tex) then return p.tex end
    if p and p.file == false then return nil end -- absent or refused once: not asked again this session
    local file = p and p.file or iconFile(kind)
    local f = file and io.open(file, "rb")
    if not f then
        pictures[kind] = {file=false}
        log("Compass: " .. FILES[kind] .. " not found next to the scripts (" .. tostring(file) .. ")")
        return nil
    end
    f:close()
    local lib = StaticFindObject(RENDERING)
    local tex = valid(lib) and lib:ImportFileAsTexture2D(context, file)
    if not valid(tex) then
        pictures[kind] = {file=false}
        log("Compass: the engine refused " .. file)
        return nil
    end
    if not p then log("Compass: picture loaded " .. file) end
    pictures[kind] = {tex=tex, file=file} -- imported again from the same file if the engine collects it
    return tex
end
local box
local function texture(kind, context)
    local tex = picture(kind, context)
    if tex or kind ~= "crate" then return tex end
    if not valid(box) then
        box = StaticFindObject(BOX)
        if not valid(box) then box = LoadAsset(BOX) end
    end
    assert(valid(box), "Box texture unavailable: " .. BOX)
    return box
end

local function paint(entry, kind)
    local icon, key = entry.o, entry.key
    local image = icon.Image_Icon
    if not valid(image) then return end
    local tex = texture(kind, icon)
    if not tex then return end
    local current = image.Brush.ResourceObject
    if painted[key] == kind and valid(current) and current:GetAddress() == tex:GetAddress() then return end
    image:SetBrushFromTexture(tex, false) -- keep the native 48-unit icon size and tint
    if painted[key] ~= kind then
        log(kind == "crate" and "Compass: supply crate marker drawn" or "Compass: meteorite marker drawn")
    end
    painted[key] = kind
end

local function refresh()
    prune(icons); prune(models); prune(things)
    for _, entry in ipairs(icons) do
        local kind = kindOf(entry.o)
        if kind then paint(entry, kind) end
    end
end

return function(later)
    NotifyOnNewObject(ICON, function(icon)
        -- The compass names the marker's place on its next tick; look then, and once more later.
        later(200, function() remember(icons, icon); refresh() end)
        later(1500, refresh)
    end)
    NotifyOnNewObject(MODEL, function(o)
        -- A model's LocationId and an actor's place are set after construction.
        later(500, function() remember(models, o); refresh() end)
    end)
    for _, w in ipairs(WATCH) do
        NotifyOnNewObject(w[1], function(o)
            later(500, function() remember(things, o, w[3], w[4]); refresh() end)
        end)
    end
    -- A mod loaded in the middle of a game finds what already exists (one second after load: see main.lua).
    later(1000, function()
        for _, o in ipairs(FindAllOf("WBP_IngameCompass_Supply_C") or {}) do remember(icons, o) end
        for _, o in ipairs(FindAllOf("PalMapObjectSupplyStorageModel") or {}) do remember(models, o) end
        for _, w in ipairs(WATCH) do
            for _, o in ipairs(FindAllOf(w[2]) or {}) do remember(things, o, w[3], w[4]) end
        end
        refresh()
    end)
    log("Loaded: compass pictures for supply drops (bandit crate, meteorite)")
end
