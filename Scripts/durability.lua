-- Read-only equipped-tool durability, inside the existing weapon HUD tile; its timer also drives unarmed.update.
local helpers = require("UEHelpers")
local unarmed = require("unarmed")
local settings = require("settings") -- durabilityBar, unarmedTile
local CLASS = "WBP_Ingame_PlayerGauge_Separated_C"
local PATH = "/Game/Pal/Blueprint/UI/UserInterface/InGame/PlayerGauge/WBP_Ingame_PlayerGauge_Separated.WBP_Ingame_PlayerGauge_Separated_C"
local RED, BLUE = {R=1,G=0.12,B=0.08,A=1}, {R=0.35,G=0.85,B=1,A=1}
-- ratio, color and last are what the widgets show, nil when that is not known (after a hide, a remove or an error);
-- shown is false while hidden, nil before the first write.
local state = {hud=nil, bar=nil, text=nil, last=nil, ratio=nil, color=nil, shown=nil, error=nil}
local system -- the Kismet system library lives as long as the game: UEHelpers is asked once, the first time it is needed
local function valid(x) return x and x:IsValid() end
local function log(s) print("[Palished] "..tostring(s).."\n") end
-- Every way of hiding forgets what was written, so the next good tick writes it all again.
local function hide()
    if state.shown~=false then
        if valid(state.bar) then state.bar:SetVisibility(1) end
        if valid(state.text) then state.text:SetVisibility(1) end
    end
    state.shown=false;state.ratio=nil;state.color=nil;state.last=nil
end
local function remove()
    unarmed.clear()
    if valid(state.bar) then state.bar:RemoveFromParent() end
    if valid(state.text) then state.text:RemoveFromParent() end
    state.bar=nil;state.text=nil;state.last=nil;state.ratio=nil;state.color=nil;state.shown=nil
end
local function create(hud)
    remove()
    assert(valid(hud.WidgetTree) and valid(hud.Canvas_WeaponInfo),"HUD tree unavailable")
    local iconSlot=hud.Icon_Weapon.Slot
    local pos,size,anchors=iconSlot:GetPosition(),iconSlot:GetSize(),iconSlot:GetAnchors()
    local bar=StaticConstructObject(StaticFindObject("/Script/UMG.ProgressBar"),hud.WidgetTree,FName("PalishedDurabilityBar"))
    local text=StaticConstructObject(StaticFindObject("/Script/UMG.TextBlock"),hud.WidgetTree,FName("PalishedDurabilityText"))
    assert(valid(bar) and valid(text),"Could not construct durability widgets")
    state.bar=bar;state.text=text
    bar.WidgetStyle=hud.ProgressBar_CoolProgress.WidgetStyle
    bar.BorderPadding={X=0,Y=0}
    local bs=hud.Canvas_WeaponInfo:AddChildToCanvas(bar)
    bs:SetAnchors(anchors);bs:SetAlignment({X=1,Y=0})
    bs:SetPosition({X=pos.X+size.X-2,Y=pos.Y+size.Y*0.5-5});bs:SetSize({X=size.X*0.50,Y=3});bs:SetZOrder(20)
    bar:SetPercent(0)
    local ts=hud.Canvas_WeaponInfo:AddChildToCanvas(text)
    ts:SetAnchors(anchors);ts:SetAlignment({X=1,Y=1})
    ts:SetPosition({X=pos.X+size.X-2,Y=pos.Y+size.Y*0.5-7});ts:SetSize({X=46,Y=14});ts:SetZOrder(21)
    text:SetFont(hud.Text_WeaponName.Font)
    text.Font.Size=9;text.Font.FontMaterial=nil;text:SetFont(text.Font);text:SetJustification(2)
    text:SetShadowColorAndOpacity({R=0,G=0,B=0,A=1});text:SetShadowOffset({X=1,Y=1})
    bar:SetVisibility(3);text:SetVisibility(3);state.shown=true
    log("Widgets created inside weapon tile")
end
local function update()
    local hud=state.hud
    if not valid(hud) then return end
    if settings.durabilityBar and (not valid(state.bar) or not valid(state.text)) then create(hud) end
    if settings.unarmedTile and unarmed.update(hud) then hide();return end
    if not settings.durabilityBar then return end
    if hud.isRiding or not hud.Canvas_WeaponInfo:IsVisible() or not hud.Icon_Weapon:IsVisible() then hide();return end
    system=system or helpers.GetKismetSystemLibrary()
    local weapon=system:Conv_SoftObjectReferenceToObject(hud.nowHasWeapon)
    if not valid(weapon) then hide();return end
    local dynamic=weapon.ownWeaponDynamicData
    if not valid(dynamic) then hide();return end
    local current,maximum=dynamic:GetDurability(),dynamic:GetMaxDurability()
    if maximum<=0 or current~=current or maximum~=maximum then hide();return end
    local ratio=math.max(0,math.min(1,current/maximum))
    local percent=math.floor(ratio*100+0.5)
    local color=ratio<0.20 and RED or BLUE -- red under 20 %, as the game's own item gauge
    if state.ratio~=ratio then state.bar:SetPercent(ratio);state.ratio=ratio end
    if state.color~=color then
        state.bar:SetFillColorAndOpacity(color)
        state.text:SetColorAndOpacity({SpecifiedColor=color,ColorUseRule=0})
        state.color=color
    end
    if state.last~=percent then
        state.text:SetText(helpers.GetKismetTextLibrary():Conv_StringToText(tostring(percent).." %"))
        state.last=percent
    end
    if not state.shown then state.shown=true;state.bar:SetVisibility(3);state.text:SetVisibility(3) end
end
local function guarded()
    local ok,err=pcall(update)
    if not ok then
        hide()
        if state.error~=tostring(err) then state.error=tostring(err);log("ERROR "..tostring(err)) end
    end
end
local function adopt(hud)
    if not valid(hud) or hud:HasAnyFlags(0x30) then return end
    if not hud:GetFullName():find("/Engine/Transient.",1,true) then return end
    if valid(state.hud) and state.hud:GetAddress()==hud:GetAddress() then return end
    remove();state.hud=hud;state.error=nil;guarded()
end
NotifyOnNewObject(PATH,function(hud)
    ExecuteInGameThreadWithDelay(500,function()adopt(hud)end)
end)
-- A mod loaded in the middle of a game finds the HUD that already exists (one second after load: see main.lua).
ExecuteInGameThreadWithDelay(1000,function()
    for _,hud in ipairs(FindAllOf(CLASS) or {}) do adopt(hud) end
end)
LoopInGameThreadWithDelay(250,guarded)
log("Loaded: equipped-tool durability only; no item/stat writes")
