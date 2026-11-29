-- Behavioral harness: compass boss icons, driven through the real boss_markers.lua on a fake engine.
-- A boss of the map's list gets the map's own boss icon on the compass when the player comes within 350 m, on the
-- same map layer; the compass is told to show it within 300 m (the fast-travel statue's distance). The icon is given
-- back beyond 450 m. The skull badge shows on a found boss not yet defeated, never on a "?" and never after the
-- defeat; once defeated the icon is not asked again. Oil rigs are left out.
local root=arg[1] or './'
local realprint=print
local SRC=assert(io.open(root..'Scripts/boss_markers.lua')):read('a')
local LIST='/Game/Pal/DataTable/UI/DT_BossSpawnerLoactionData.DT_BossSpawnerLoactionData'
local COMPASS='/Game/Pal/Blueprint/UI/UserInterface/InGame/Compass/WBP_Ingame_Compass.WBP_Ingame_Compass_C'
local HOLDER='/Game/Pal/Blueprint/UI/UserInterface/InGame/Compass/WBP_IngameCompass_BossTower.WBP_IngameCompass_BossTower_C'
local ICON='/Game/Pal/Blueprint/UI/UserInterface/Map/WBP_Map_IconBoss.WBP_Map_IconBoss_C'
local SKULL='/Game/Pal/Texture/UI/InGame/T_icon_compass_boss.T_icon_compass_boss'
local WIDGETS='/Script/UMG.Default__WidgetBlueprintLibrary'
local UTILITY='/Script/Pal.Default__PalUtility'
local IMAGE='/Script/UMG.Image'
local LOADED='[Palished] Loaded: compass boss icons within 300 m (the map\'s own icon; skull until defeated)'

local E
local nextId=0
local function obj(t)
    t=t or {};nextId=nextId+1;t.id=nextId;t.alive=true;t.flags=t.flags or 0
    function t:IsValid() return self.alive end
    function t:GetAddress() assert(self.alive,'address of a dead object') return self.id end
    function t:HasAnyFlags(m) return self.flags&m~=0 end
    return t
end
local function name(s) return {s=s,ToString=function(self) return self.s end} end
local function canvas()
    local c=obj({children={}})
    function c:AddChildToCanvas(w)
        assert(self.alive and w.alive);self.children[#self.children+1]=w;w.parent=self
        local slot={}
        function slot:SetAnchors(a) self.anchors=a end
        function slot:SetAlignment(a) self.alignment=a end
        function slot:SetPosition(p) self.position=p end
        function slot:SetSize(s) self.size=s end
        w.Slot=slot;return slot
    end
    return c
end
local function widget(t)
    t=obj(t)
    function t:SetVisibility(v) assert(self.alive);E.writes[#E.writes+1]='visibility';self.visibility=v end
    function t:GetVisibility() return self.visibility end
    function t:GetParent() return self.parent end
    function t:RemoveFromParent() self.removed=true end
    return t
end
local function placed(w,c,p,s,a,al)
    c:AddChildToCanvas(w);w.Slot.position=p;w.Slot.size=s;w.Slot.anchors=a;w.Slot.alignment=al
    function w.Slot:GetPosition() return self.position end
    function w.Slot:GetSize() return self.size end
    function w.Slot:GetAnchors() return self.anchors end
    function w.Slot:GetAlignment() return self.alignment end
end

-- the compass holder (WBP_IngameCompass_BossTower) and the map's boss icon, as the game builds them
local function holder()
    local h=widget({kind='holder'})
    local box=canvas();local picture=widget({visibility=4});placed(picture,box,{X=-24,Y=8},{X=48,Y=48})
    h.Image_Icon=picture
    function h:SetTargetLocation(at,xy) self.target=at;self.xy=xy end
    function h:SetLocationID(id) self.locationId=id end
    function h:SetDisplayDistance(m) self.distance=m end
    return h
end
local function icon()
    local i=widget({kind='icon'})
    local inner=canvas();i.WidgetTree=obj({})
    i.Image_ClearMark=widget({visibility=1});placed(i.Image_ClearMark,inner,{X=14,Y=14},{X=22,Y=22},{Minimum={X=0.5,Y=0.5},Maximum={X=0.5,Y=0.5}},{X=0.5,Y=0.5})
    i.Image_HiddenLocation=widget({visibility=1})
    i['Is Defeated']=false
    function i:SetBoss(character,level,spawner,ocharacter,ospawner,at,map)
        self.boss={character=character:ToString(),level=level,spawner=spawner:ToString(),ocharacter=ocharacter:ToString(),
            ospawner=ospawner:ToString(),at=at,map=map:ToString()}
    end
    function i:SetRenderScale(s) self.scale=s end
    -- the game's own state: defeat record by spawner, hidden map place by original spawner
    function i:UpdateBossIconState()
        E.asked=E.asked+1
        self['Is Defeated']=E.defeated[self.boss.spawner]==true
        self.Image_ClearMark.visibility=self['Is Defeated'] and 4 or 1
        self.Image_HiddenLocation.visibility=E.hidden[self.boss.ospawner] and 3 or 1
    end
    return i
end
local function compass(flags)
    local c=widget({flags=flags})
    c.IconCanvas=canvas()
    local map={}
    c.CustomMarkerMap={
        Add=function(self,k,v) map[k.A..'/'..k.B..'/'..k.C..'/'..k.D]=v end,
        Remove=function(self,k) map[k.A..'/'..k.B..'/'..k.C..'/'..k.D]=nil end,
        entries=map}
    return c
end
local function count(t) local n=0 for _ in pairs(t) do n=n+1 end return n end
local function holders(c) local r={} for _,h in pairs(c.CustomMarkerMap.entries) do r[#r+1]=h end return r end

-- rows as the data table gives them; x in metres along X
local function row(spawner,character,x,y) return {SpawnerID=name(spawner),CharacterID=name(character),Location={X=x*100,Y=(y or 0)*100,Z=1000},Level=40} end
local ROWS={row('field_A_BOSS','BOSS_Horus',100),row('field_B_BOSS','None',380),row('Oilrig_C_BOSS','None',50),
    row('other_D_BOSS','BOSS_Anubis',-200),row('far_E_BOSS','BOSS_GrimGirl',5000)}

local function load(opts)
    opts=opts or {}
    E={now=0,jobs={},notify={},all={},writes={},logs={},asked=0,defeated={},hidden={},creates=0,me={X=0,Y=0,Z=1000},
       maps={other_D_BOSS='Tree'},current='Main',rows=opts.rows or ROWS}
    print=function(s) E.logs[#E.logs+1]=tostring(s):gsub('\n$','') end
    FName=function(s) assert(type(s)=='string');return name(s) end
    NotifyOnNewObject=function(path,fn) assert(path==COMPASS and not E.notify[path]);E.notify[path]=fn end
    FindAllOf=function(n) assert(n=='WBP_Ingame_Compass_C');return E.all[n] end
    local list=obj({});function list:ForEachRow(fn) for i,r in ipairs(E.rows) do fn(name('row'..i),r) end end
    local player=obj({});function player:K2_GetActorLocation() return {X=E.me.X,Y=E.me.Y,Z=E.me.Z} end
    local data=obj({})
    function data:GetMapNameByWorldLocation(at)
        for _,r in ipairs(E.rows) do if r.Location==at or (r.Location.X==at.X and r.Location.Y==at.Y) then
            return name(E.maps[r.SpawnerID.s] or 'Main') end end
        return name('Main')
    end
    function data:GetCurrentPlayMapName() return name(E.current) end
    local utility=obj({})
    function utility:GetLocalPlayerController(c) assert(c.alive);return E.pc end
    function utility:GetPalmi(c) assert(c.alive);if opts.nobody then return nil end return player end
    function utility:GetLocalWorldMapData(c) assert(c.alive);if opts.nomap then return nil end return data end
    local widgets=obj({})
    function widgets:Create(context,class,pc)
        assert(context.alive and pc==E.pc);E.creates=E.creates+1
        if opts.boom then error('Create refused') end
        if class==E.holderClass then return holder() end
        assert(class==E.iconClass,'unexpected class');return icon()
    end
    E.pc=obj({});E.holderClass=obj({});E.iconClass=obj({});E.skull=obj({});E.imageClass=obj({})
    local found={[LIST]=list,[HOLDER]=E.holderClass,[ICON]=E.iconClass,[SKULL]=E.skull,[WIDGETS]=widgets,[UTILITY]=utility,[IMAGE]=E.imageClass}
    StaticFindObject=function(path) -- an asset not loaded comes back as an invalid object, as in UE4SS
        if path==SKULL and not found[path] then return {IsValid=function() return false end} end
        assert(found[path],'unexpected find '..path);return found[path] end
    E.found=found
    LoadAsset=function(path) -- the skull can be loaded again once collected (E.reload: the new texture)
        if path==SKULL and E.reload then local t=E.reload;E.reload=nil;E.skull=t;found[SKULL]=t;E.loads=(E.loads or 0)+1;return t end
        error('nothing to load: '..path)
    end
    StaticConstructObject=function(class,outer,fname)
        assert(class==E.imageClass and outer.alive and fname:ToString()=='PalishedBossBadge')
        local b=widget({kind='badge',visibility=4})
        function b:SetBrushFromTexture(t,match) assert(t.alive,'SetBrushFromTexture on a collected texture');assert(t==E.skull and match==false);self.texture=t end
        return b
    end
    LoopInGameThreadWithDelay=function(ms,fn) assert(ms==1000 and not E.loop);E.loop=fn end
    local later=function(ms,fn) E.jobs[#E.jobs+1]={t=E.now+ms,fn=fn,seq=#E.jobs} end
    local mod=assert(_G.load(SRC,'@boss_markers.lua'))()
    mod(later)
    return E
end
local function advance(ms)
    local stop=E.now+ms
    while true do
        table.sort(E.jobs,function(a,b) if a.t~=b.t then return a.t<b.t end return a.seq<b.seq end)
        local j=E.jobs[1]
        local tick=math.floor(E.now/1000)*1000+1000
        if j and j.t<=stop and j.t<=tick then
            table.remove(E.jobs,1);E.now=j.t
            local ok,err=pcall(j.fn);if not ok then E.logs[#E.logs+1]='[Palished] ERROR '..tostring(err) end
        elseif tick<=stop then
            E.now=tick;E.loop()
        else break end
    end
    E.now=stop
end
local function logged(text) local n=0 for _,l in ipairs(E.logs) do if l:find(text,1,true) then n=n+1 end end return n end
local function walk(x,y) E.me.X=x*100;E.me.Y=(y or 0)*100 end
local function iconOf(h) return h.Image_Icon.parent.children[2] end
local function badgeOf(h) local i=iconOf(h);return i.Image_ClearMark.parent.children[2] end

-- 1. load: one line, the list read once at the first compass; oil rigs out; nothing made far away
do
    load();assert(logged(LOADED)==1,'load line')
    walk(2000)
    local c=compass();E.all.WBP_Ingame_Compass_C={compass(0x10),c} -- a class default first, then the live one
    advance(1500)
    assert(logged('Compass: 4 bosses read from the map\'s list')==1,'four bosses, the oil rig left out')
    assert(count(c.CustomMarkerMap.entries)==0 and E.creates==0,'nothing within 350 m')
end

-- 2. a found field boss within 350 m: the map icon in the holder, the compass told 300 m, the skull shown
do
    load();walk(0);local c=compass();E.notify[COMPASS](c);advance(1500)
    local hs=holders(c);assert(#hs==1,'only the boss at 100 m (380 m is too far, the other layer is skipped)')
    local h=hs[1];local i=iconOf(h);local b=badgeOf(h)
    assert(h.distance==300 and h.xy==false and h.target.X==10000,'compass distance and place')
    assert(h.locationId.A==0x50616C69 and h.locationId.D==1,'our own marker id')
    assert(h.parent==c.IconCanvas and h.Slot.anchors.Minimum.X==0.5 and h.Slot.position.X==0,'placed like a custom marker')
    assert(h.visibility==1,'collapsed until the compass shows it')
    assert(h.Image_Icon.visibility==1,'tower picture hidden')
    assert(i.Slot.position.X==-24 and i.Slot.size.X==48,'map icon in the picture box')
    assert(i.scale.X==0.75 and i.visibility==3,'scaled to the box, never hit')
    assert(i.boss.character=='BOSS_Horus' and i.boss.spawner=='field_A_BOSS' and i.boss.ospawner=='field_A_BOSS'
        and i.boss.level==40 and i.boss.map=='Main','the map\'s SetBoss arguments')
    assert(b.texture==E.skull and b.Slot.position.X==14 and b.Slot.size.X==22 and b.Slot.anchors.Minimum.X==0.5,'skull at the check\'s corner')
    assert(b.visibility==3,'skull shown on a found boss')
    assert(logged('Compass: boss icon made for field_A_BOSS')==1,'one line')
    -- nothing changes: the state is asked, nothing written
    E.writes={};advance(3000);assert(#E.writes==0,'no write without a change')
end

-- 3. "?": no skull; found later: skull; defeated: no skull, and the icon is not asked again
do
    load();E.hidden.field_A_BOSS=true;walk(0);local c=compass();E.notify[COMPASS](c);advance(1500)
    local h=holders(c)[1];local b=badgeOf(h)
    assert(b.visibility==1,'no skull on a hidden boss');assert(logged('field_A_BOSS (hidden)')==1)
    E.hidden.field_A_BOSS=nil;advance(1000);assert(b.visibility==3,'skull once found')
    E.defeated.field_A_BOSS=true;advance(1000);assert(b.visibility==1,'skull gone once defeated')
    assert(iconOf(h).Image_ClearMark.visibility==4,'the game\'s check')
    local asked=E.asked;advance(5000);assert(E.asked==asked,'a defeated boss is not asked again')
end

-- 4. walking: made inside 350 m, kept to 450 m, given back beyond; a human boss too
do
    load();walk(0);local c=compass();E.notify[COMPASS](c);advance(1500)
    walk(60);advance(1000);assert(count(c.CustomMarkerMap.entries)==2,'the bounty at 380 m comes in at 320 m')
    local bounty;for _,h in pairs(holders(c)) do if iconOf(h).boss.spawner=='field_B_BOSS' then bounty=h end end
    assert(iconOf(bounty).boss.character=='None','a human boss is passed as None, like the map')
    walk(-340);advance(1000)
    assert(count(c.CustomMarkerMap.entries)==1 and bounty.removed,'the bounty given back at 720 m, the boss kept at 440 m')
    walk(-360);advance(1000);assert(count(c.CustomMarkerMap.entries)==0,'the boss given back at 460 m')
end

-- 5. a new compass (new HUD): the old icons go, the new compass gets its own; a dead holder is remade
do
    load();walk(0);local c=compass();E.notify[COMPASS](c);advance(1500)
    local old=holders(c)[1];local d=compass();E.notify[COMPASS](d);advance(1500)
    assert(old.removed and count(c.CustomMarkerMap.entries)==0 and count(d.CustomMarkerMap.entries)==1,'moved to the new compass')
    local h=holders(d)[1];h.alive=false;advance(1000);advance(1000)
    assert(count(d.CustomMarkerMap.entries)==1 and holders(d)[1]~=h,'remade after its holder died')
    d.alive=false;advance(1000);assert(logged('ERROR')==0,'a dead compass is let go quietly')
end

-- 6. an error: logged once, icons given back, off until the next compass; no map data: no layer filter; no player: nothing
do
    load({boom=true});walk(0);local c=compass();E.notify[COMPASS](c);advance(4500)
    assert(logged('ERROR compass bosses, off until the next world load: ')==1,'one error line')
    assert(count(c.CustomMarkerMap.entries)==0 and E.creates==1,'icons given back, not tried again')
    load({nomap=true});walk(-300);c=compass();E.notify[COMPASS](c);advance(1500)
    assert(count(c.CustomMarkerMap.entries)==1,'without map data, the other layer\'s boss is shown')
    load({nobody=true});c=compass();E.notify[COMPASS](c);advance(3500);assert(E.creates==0 and logged('ERROR')==0,'no player, nothing')
end

-- 7. the skull texture collected (the game unloads it at each return to the title screen, and when no badge holds it):
--    the next badge takes the texture again, never the dead handle (a dead one is written into freed memory: crash of 2026-11-28)
do
    load();walk(0);local c=compass();E.notify[COMPASS](c);advance(1500)
    local first=E.skull;assert(badgeOf(holders(c)[1]).texture==first,'first badge')
    -- the title screen: the compass and the texture go; the next world brings a new compass
    c.alive=false;first.alive=false;E.found[SKULL]=nil;E.reload=obj({})
    advance(1000);local d=compass();E.notify[COMPASS](d);advance(1500)
    assert(#holders(d)==1,'the new world\'s icon is made ('..tostring(E.logs[#E.logs])..')')
    local b=badgeOf(holders(d)[1]);assert(b.texture==E.skull and E.skull~=first and E.skull.alive,'the new world\'s badge has a live texture')
    assert(logged('ERROR')==0,'no error')
    -- mid-world: every badge given back, the texture collected, a boss comes near again
    walk(-460);advance(1000);assert(count(d.CustomMarkerMap.entries)==0,'all given back')
    local second=E.skull;second.alive=false;E.found[SKULL]=nil;E.reload=obj({})
    walk(0);advance(1000);assert(#holders(d)==1,'remade ('..tostring(E.logs[#E.logs])..')');b=badgeOf(holders(d)[1])
    assert(b.texture==E.skull and E.skull~=second and E.skull.alive,'remade with a live texture')
    assert(E.loads==2 and logged('ERROR')==0,'loaded again twice, no error')
end

print=realprint
print('PASS: map list once, oil rigs out; made within 350 m on the same layer, given back beyond 450 m; compass told 300 m;'
    ..' map icon with its SetBoss arguments, 0.75 in the picture box; skull only on a found boss not defeated; defeated asked no more;'
    ..' new compass, dead holder, error, no map data, no player; a collected skull texture is taken again.')
