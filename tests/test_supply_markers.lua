-- Behavioral harness: compass supply markers, driven through the real supply_markers.lua on a fake engine.
-- A marker gets the crate picture when a crate model carries its LocationId, or a crate or a falling capsule
-- lies within 15 m; the meteorite picture when a meteorite or a falling meteor lies within 15 m; otherwise it
-- is never written. The pictures are the real files of Icons/, opened from the script's own path.
local root=arg[1] or './'
local realprint,realopen=print,io.open
local PATHFILE=root..'Scripts/supply_markers.lua'
local SRC=assert(realopen(PATHFILE)):read('a')
local ICON='/Game/Pal/Blueprint/UI/UserInterface/InGame/Compass/WBP_IngameCompass_Supply.WBP_IngameCompass_Supply_C'
local CRATE='/Game/Pal/Blueprint/MapObject/Supply/BP_MapObject_SupplyDrop.BP_MapObject_SupplyDrop_C'
local CAPSULE='/Game/Pal/Blueprint/Supply/BP_SupplyDropActor_Capsule.BP_SupplyDropActor_Capsule_C'
local ROCK='/Game/Pal/Blueprint/MapObject/Object/BP_MapObject_MeteorDrop_Damagable.BP_MapObject_MeteorDrop_Damagable_C'
local FALLING='/Game/Pal/Blueprint/Supply/BP_SupplyDropActor_Meteor.BP_SupplyDropActor_Meteor_C'
local MODEL='/Script/Pal.PalMapObjectSupplyStorageModel'
local BOXPATH='/Game/Pal/Texture/UI/InGame/T_icon_compass_02.T_icon_compass_02'
local RENDERING='/Script/Engine.Default__KismetRenderingLibrary'
local LOADED='[Palished] Loaded: compass pictures for supply drops (bandit crate, meteorite)'
local CRATE_LINE='[Palished] Compass: supply crate marker drawn'
local ROCK_LINE='[Palished] Compass: meteorite marker drawn'

local function copy(t) local c={} for k,v in pairs(t) do c[k]=type(v)=='table' and copy(v) or v end return c end

local E -- the fake engine of the running case
local nextId=0
local function obj(t)
    t=t or {};nextId=nextId+1;t.id=nextId;t.alive=true;t.flags=t.flags or 0
    function t:IsValid() return self.alive end
    function t:GetAddress() assert(self.alive,'address of a dead object') return self.id end
    function t:HasAnyFlags(m) assert(self.alive and math.type(m)=='integer') return self.flags&m~=0 end
    return t
end
local function guid(a,b,c,d) return {A=a,B=b,C=c,D=d} end
local function at(x,y) return {X=x,Y=y,Z=500} end

-- a marker as the game builds it: native icon, meteor texture
local function marker(id,place,flags)
    local image=obj({Brush={ResourceObject=E.meteor}})
    function image:SetBrushFromTexture(t,match)
        assert(self.alive and t and t.alive,'bad texture');assert(match==false,'icon size must be kept')
        E.writes[#E.writes+1]='brush';self.Brush.ResourceObject=t
    end
    local m=obj({flags=flags,MyLocationID=id,Image_Icon=image})
    m['Target Location']=place or {X=0,Y=0,Z=0}
    return m
end
local function actor(place)
    local c=obj({place=place})
    function c:K2_GetActorLocation() assert(self.alive);return copy(self.place) end
    return c
end

-- load the real module on a fresh fake engine. opts.chunk: the script path the module sees;
-- opts.refuse: the engine refuses the pictures; opts.nobox: the game's box cannot be found
local function load(opts)
    opts=opts or {}
    E={now=0,jobs={},notify={},all={},writes={},logs={},imports={},opened={},meteor=obj({name='T_icon_compass_16'}),
       box=obj({name='T_icon_compass_02'}),loads=0}
    print=function(s) E.logs[#E.logs+1]=tostring(s):gsub('\n$','') end
    io.open=function(path,mode)
        E.opened[#E.opened+1]=path
        return realopen((path:gsub('\\','/')),mode)
    end
    NotifyOnNewObject=function(path,fn) assert(not E.notify[path],'one notice per class');E.notify[path]=fn end
    FindAllOf=function(name) E.finds=(E.finds or 0)+1;return E.all[name] end
    local lib=obj({})
    function lib:ImportFileAsTexture2D(context,file)
        assert(context and context.alive,'world context');assert(type(file)=='string')
        E.imports[#E.imports+1]=file
        if opts.refuse then return nil end
        local t=obj({file=file});E.pictures=E.pictures or {};E.pictures[file:match('[^/\\]+$')]=t;return t
    end
    StaticFindObject=function(path)
        if path==RENDERING then return lib end
        assert(path==BOXPATH,'unexpected find '..path)
        if opts.nobox then return nil end
        return E.box
    end
    LoadAsset=function(path) assert(path==BOXPATH);E.loads=E.loads+1;return nil end
    local later=function(ms,fn)
        assert(math.type(ms)=='integer' and ms>=0)
        E.jobs[#E.jobs+1]={t=E.now+ms,fn=fn,seq=#E.jobs}
    end
    local mod=assert(_G.load(SRC,'@'..(opts.chunk or PATHFILE)))()
    mod(later)
    return E
end
local function advance(ms)
    local stop=E.now+ms
    while true do
        table.sort(E.jobs,function(a,b) if a.t~=b.t then return a.t<b.t end return a.seq<b.seq end)
        local j=E.jobs[1]
        if not j or j.t>stop then break end
        table.remove(E.jobs,1);E.now=j.t
        -- main.lua's later(): an error is logged, never thrown into the game
        local ok,err=pcall(j.fn)
        if not ok then E.logs[#E.logs+1]='[Palished] ERROR '..tostring(err) end
    end
    E.now=stop
end
local function announce(path,o) E.notify[path](o) end
local function logged(line) local n=0 for _,l in ipairs(E.logs) do if l==line then n=n+1 end end return n end
local function loggedLike(text) local n=0 for _,l in ipairs(E.logs) do if l:find(text,1,true) then n=n+1 end end return n end
local function shows(m,name) local r=m.Image_Icon.Brush.ResourceObject return r and r.file and r.file:match('[^/\\]+$')==name end
local function isCrate(m) return shows(m,'supply-crate.png') end
local function isRock(m) return shows(m,'supply-meteorite.png') end
local function isGame(m) return m.Image_Icon.Brush.ResourceObject==E.meteor end
local function clean() E.writes={} end

-- 0. the shipped pictures exist, 64 x 64 PNG, next to the scripts
for _,name in ipairs({'supply-crate.png','supply-meteorite.png'}) do
    local f=assert(realopen(root..'Icons/'..name,'rb'),'missing Icons/'..name);local head=f:read(24);f:close()
    assert(head:sub(1,8)=='\137PNG\r\n\26\n','not a PNG: '..name)
    local w=head:byte(17)<<24|head:byte(18)<<16|head:byte(19)<<8|head:byte(20)
    local h=head:byte(21)<<24|head:byte(22)<<16|head:byte(23)<<8|head:byte(24)
    assert(w==64 and h==64,name..' is 64 x 64')
end

-- 1. crate by its model's LocationId, meteorite by the rock at its place; a third marker is never written
do
    load()
    assert(logged(LOADED)==1,'load line')
    local crate=marker(guid(1,2,3,4));local rock=marker(guid(9,9,9,9),at(50000,50000))
    local other=marker(guid(7,7,7,7),at(-90000,10000))
    announce(ICON,crate);announce(ICON,rock);announce(ICON,other)
    announce(MODEL,obj({LocationId=guid(1,2,3,4)}))
    announce(ROCK,actor(at(50000+800,50000-900)))
    advance(2000)
    assert(isCrate(crate),'crate picture');assert(isRock(rock),'meteorite picture');assert(isGame(other),'no match: game icon')
    assert(#E.writes==2,'one write per matched marker')
    assert(logged(CRATE_LINE)==1 and logged(ROCK_LINE)==1,'one line each')
    assert(#E.imports==2 and E.imports[1]:find('/Icons/supply-crate.png',1,true) and E.imports[2]:find('/Icons/supply-meteorite.png',1,true),'pictures read from the mod folder')
    assert(loggedLike('Compass: picture loaded')==2,'one load line per picture')
    clean();announce(MODEL,obj({LocationId=guid(5,5,5,5)}));advance(2000)
    assert(#E.writes==0,'nothing rewritten')
    assert(E.finds==6,'FindAllOf only in the load pass')
end

-- 2. a crate actor near the marker; the marker learns its place on the compass's first tick
do
    load()
    local m=marker(guid(0,0,0,0))
    announce(ICON,m);advance(200)
    m['Target Location']=at(100000,-20000)
    announce(CRATE,actor(at(100000+1000,-20000+1100)));advance(400) -- 14.9 m flat
    assert(isGame(m),'not before the actor is ready (500 ms)')
    advance(100)
    assert(isCrate(m),'crate actor within 15 m')
end

-- 3. falling: a capsule makes a crate, a falling meteor a meteorite; 15.01 m is too far
do
    load()
    local a=marker(guid(1,0,0,0),at(10,10));local b=marker(guid(2,0,0,0),at(200000,10))
    announce(ICON,a);announce(ICON,b)
    announce(CRATE,actor(at(10+1500,10+60)));announce(ROCK,actor(at(200000+1500,10+60)))
    advance(2000)
    assert(isGame(a) and isGame(b) and #E.writes==0,'15.01 m away does not count')
    announce(CAPSULE,obj({TargetLocation=at(-1000,600)}));announce(FALLING,obj({TargetLocation=at(200000,-1400)}))
    advance(500)
    assert(isCrate(a) and isRock(b),'falling capsule and falling meteor')
end

-- 4. what fell is known first, the marker later: the marker's own pass paints it
do
    load()
    announce(MODEL,obj({LocationId=guid(3,1,4,1)}));announce(ROCK,actor(at(700,700)));advance(600)
    local m=marker(guid(3,1,4,1));local r=marker(guid(8,0,0,0),at(0,700))
    announce(ICON,m);announce(ICON,r);advance(199)
    assert(isGame(m) and isGame(r),'not before 200 ms')
    advance(1)
    assert(isCrate(m) and isRock(r),'painted at the marker pass')
end

-- 5. a gone crate or rock, a dead model, mark nothing new
do
    load()
    local c=actor(at(500,500));local r=actor(at(-500,-500));local model=obj({LocationId=guid(8,8,8,8)})
    announce(CRATE,c);announce(ROCK,r);announce(MODEL,model);advance(600)
    c.alive=false;r.alive=false;model.alive=false
    local a=marker(guid(8,8,8,8),at(500,500));local b=marker(guid(6,0,0,0),at(-500,-500))
    announce(ICON,a);announce(ICON,b);advance(2000)
    assert(isGame(a) and isGame(b) and #E.writes==0,'dead things are forgotten')
end

-- 6. the game puts its meteor back: painted again once, no second line, no second import
do
    load()
    local m=marker(guid(4,4,4,4));announce(ICON,m);announce(MODEL,obj({LocationId=guid(4,4,4,4)}))
    advance(2000);assert(isCrate(m))
    m.Image_Icon.Brush.ResourceObject=E.meteor;clean()
    announce(MODEL,obj({LocationId=guid(6,6,6,6)}));advance(600)
    assert(isCrate(m) and #E.writes==1,'repainted with one write')
    assert(logged(CRATE_LINE)==1 and #E.imports==1,'no second line, no second import')
end

-- 7. mod loaded mid-game: the load pass finds markers, models and all four kinds of things
do
    load()
    local ms={}
    for i,p in ipairs({{-300,-300},{3000,0},{6000,0},{9000,0},{12000,0}}) do ms[i]=marker(guid(i,9,9,9),at(p[1],p[2])) end
    E.all.WBP_IngameCompass_Supply_C=ms
    E.all.PalMapObjectSupplyStorageModel={obj({LocationId=guid(1,9,9,9)})}
    E.all.BP_MapObject_SupplyDrop_C={actor(at(3000,100))}
    E.all.BP_SupplyDropActor_Capsule_C={obj({TargetLocation=at(6000,100)})}
    E.all.BP_MapObject_MeteorDrop_Damagable_C={actor(at(9000,100))}
    E.all.BP_SupplyDropActor_Meteor_C={obj({TargetLocation=at(12000,100)})}
    advance(999);for _,m in ipairs(ms) do assert(isGame(m),'not before one second') end
    advance(1)
    assert(isCrate(ms[1]) and isCrate(ms[2]) and isCrate(ms[3]) and isRock(ms[4]) and isRock(ms[5]),'found by the load pass')
end

-- 8. class default objects and archetypes are ignored, whatever they hold
do
    load()
    announce(ICON,marker(guid(1,2,3,4),nil,0x10));announce(ICON,marker(guid(1,2,3,4),nil,0x20))
    announce(MODEL,obj({LocationId=guid(1,2,3,4)}))
    announce(MODEL,obj({LocationId=guid(5,6,7,8),flags=0x10}))
    local m=marker(guid(5,6,7,8));announce(ICON,m)
    local cdoRock=actor(at(40,40));cdoRock.flags=0x10;announce(ROCK,cdoRock)
    local n=marker(guid(2,0,0,0),at(40,40));announce(ICON,n)
    advance(2000)
    assert(#E.writes==0,'nothing written for a default object, nor from a default model or actor')
end

-- 9. blank ids never match; an unknown place is not the world origin
do
    load()
    local m=marker(guid(0,0,0,0),at(0,0))
    announce(ICON,m);announce(MODEL,obj({LocationId=guid(0,0,0,0)}))
    announce(ROCK,actor(at(100,-100)));advance(2000)
    assert(isGame(m) and #E.writes==0,'blank id and unknown place: untouched')
    m['Target Location']=at(300,-300);announce(MODEL,obj({LocationId=guid(1,0,0,0)}));advance(600)
    assert(isRock(m),'once the place is known, the rock counts')
end

-- 10. pictures missing from the mod folder: crate falls back to the game's box, the meteorite keeps the game's
-- meteor; each absence is said once and the disk is not asked again
do
    load({chunk='/nowhere/Palished/Scripts/supply_markers.lua'})
    local a=marker(guid(1,2,3,4));local b=marker(guid(4,3,2,1));local r=marker(guid(5,0,0,0),at(1,1))
    announce(ICON,a);announce(ICON,b);announce(ICON,r)
    announce(MODEL,obj({LocationId=guid(1,2,3,4)}));announce(MODEL,obj({LocationId=guid(4,3,2,1)}));announce(ROCK,actor(at(1,1)))
    advance(2000)
    assert(a.Image_Icon.Brush.ResourceObject==E.box and b.Image_Icon.Brush.ResourceObject==E.box,'game box for crates')
    assert(isGame(r),'meteorite keeps the game meteor')
    assert(#E.imports==0,'nothing imported')
    assert(loggedLike('supply-crate.png not found')==1 and loggedLike('supply-meteorite.png not found')==1,'said once each')
    assert(#E.opened==2,'the disk is asked once per picture')
    assert(logged(CRATE_LINE)==2 and logged(ROCK_LINE)==0,'lines')
end

-- 11. the engine refuses the pictures: same fallbacks, said once
do
    load({refuse=true})
    local a=marker(guid(1,2,3,4));local r=marker(guid(5,0,0,0),at(1,1))
    announce(ICON,a);announce(ICON,r);announce(MODEL,obj({LocationId=guid(1,2,3,4)}));announce(ROCK,actor(at(1,1)))
    advance(2000)
    announce(ICON,marker(guid(1,2,3,4)));advance(2000)
    assert(a.Image_Icon.Brush.ResourceObject==E.box and isGame(r),'fallbacks')
    assert(#E.imports==2 and loggedLike('the engine refused')==2,'one try per picture')
end

-- 12. no picture and no box: an error line naming the box, no write
do
    load({refuse=true,nobox=true})
    local a=marker(guid(1,2,3,4));announce(ICON,a);announce(MODEL,obj({LocationId=guid(1,2,3,4)}))
    advance(2000)
    assert(isGame(a) and #E.writes==0 and E.loads>0,'no write')
    assert(loggedLike('ERROR')>0 and loggedLike('Box texture unavailable')>0,'error names the texture')
end

-- 13. a picture collected by the engine is imported again from the same file, without a new load line
do
    load()
    local a=marker(guid(1,2,3,4));announce(ICON,a);announce(MODEL,obj({LocationId=guid(1,2,3,4)}))
    advance(2000);assert(isCrate(a) and #E.imports==1)
    E.pictures['supply-crate.png'].alive=false
    local b=marker(guid(2,2,2,2));announce(ICON,b);announce(MODEL,obj({LocationId=guid(2,2,2,2)}))
    advance(2000)
    assert(isCrate(b) and #E.imports==2 and E.imports[1]==E.imports[2],'same file again')
    assert(loggedLike('Compass: picture loaded')==1,'one load line')
    clean();advance(2000);assert(#E.writes==0,'nothing more without a new notice')
end

-- 14. a marker that dies is forgotten; its address may come back as a new marker and be judged anew
do
    load()
    local m=marker(guid(1,2,3,4));announce(ICON,m);announce(MODEL,obj({LocationId=guid(1,2,3,4)}))
    advance(2000);assert(isCrate(m))
    m.alive=false
    local again=marker(guid(1,2,3,4));again.id=m.id
    announce(ICON,again);advance(2000)
    assert(isCrate(again) and logged(CRATE_LINE)==2,'new marker at a reused address is painted and logged')
end

-- 15. a Windows script path gives a Windows picture path
do
    local dir=root:gsub('/+$','')
    load({chunk=dir..'\\Scripts\\supply_markers.lua'})
    local a=marker(guid(1,2,3,4));announce(ICON,a);announce(MODEL,obj({LocationId=guid(1,2,3,4)}))
    advance(2000)
    assert(isCrate(a) and E.imports[1]==dir..'\\Icons\\supply-crate.png','backslashes kept: '..tostring(E.imports[1]))
end

print,io.open=realprint,realopen
print('PASS: shipped 64x64 PNGs; crate by LocationId, actor or falling capsule; meteorite by rock or falling meteor; 15 m limit; other markers untouched; order of arrival; gone things forgotten; repaint once; load pass over all kinds; default objects; blank ids and unknown place; missing or refused pictures fall back (box / game meteor) and are asked once; collected picture re-imported; reused address; Windows paths.')
