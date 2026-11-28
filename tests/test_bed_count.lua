-- Behavioral harness: the base bed count, driven through the real bed_count.lua on a fake engine.
-- After the game's "Set Pal Slots", the panel reads "beds/Pals that sleep": a Pal whose IsNocturnal() is true
-- (Insomnia) or whose species carries the Nocturnal flag (Dark Pals, the game's GetNocturnal) is left out. When the beds are enough for the Pals that sleep, the red goes and the warning line is hidden. A base without
-- such a Pal is never written. The hook waits for the panel's class; each kind of Pal is logged once.
local root=arg[1] or './'
local realprint=print
local SRC=assert(io.open(root..'Scripts/bed_count.lua')):read('a')
local PATH='/Game/Pal/Blueprint/UI/UserInterface/IngameMenu/Task/WBP_IngameMenu_Task_Simple.WBP_IngameMenu_Task_Simple_C'
local HOOK=PATH..':Set Pal Slots'
local WHITE='/Game/Pal/Material/UI/Fontcolor/MI_UI_Color_White_01.MI_UI_Color_White_01'
local LOADED='[Palished] Loaded: base bed count leaves out the Pals that never sleep (Insomnia, Dark Pals)'
local UTILITY='/Script/Pal.Default__PalUtility'

local E
local function obj(t) t=t or {};t.alive=true;function t:IsValid() return self.alive end return t end
local function param(v) return {get=function() return v end} end
-- a Pal: its Insomnia answer; its species' night flag lives in the fake database (E.dark)
local function pal(id,insomnia)
    local p=obj({})
    function p:IsNocturnal() return insomnia end
    function p:GetCharacterID() return {ToString=function() return id end} end
    local h=obj({});function h:TryGetIndividualParameter() return p end
    local s=obj({});function s:IsEmpty() return false end;function s:GetHandle() return h end
    return s
end
local function empty() local s=obj({});function s:IsEmpty() return true end return s end
local function slots(list)
    return {ForEach=function(self,fn) for i,s in ipairs(list) do fn(i,param(s)) end end}
end
-- the panel as the game has just left it: "beds/Pals", red and warning when Pals > beds
local function panel(beds,pals)
    local p=obj({})
    p.Text_BedNum={text=beds..'/'..pals,material=pals>beds and 'red' or E.white}
    function p.Text_BedNum:SetText(t) E.writes=E.writes+1;self.text=t end
    function p.Text_BedNum:SetFontMaterial(m) E.writes=E.writes+1;self.material=m end
    p.Text_BedInsufficient={visibility=pals>beds and 4 or 1}
    function p.Text_BedInsufficient:SetVisibility(v) E.writes=E.writes+1;self.visibility=v end
    return p
end

local function load(opts)
    opts=opts or {}
    E={jobs={},logs={},writes=0,white=obj({name='white'}),loaded=opts.loaded~=false,dark={},asked=0}
    FName=function(s) return {ToString=function() return s end} end
    local database=obj({})
    function database:GetNocturnal(name) E.asked=E.asked+1;return E.dark[name:ToString()]==true end
    local utility=obj({})
    function utility:GetDatabaseCharacterParameter(context) assert(context.alive);return database end
    print=function(s) E.logs[#E.logs+1]=tostring(s):gsub('\n$','') end
    package.preload.UEHelpers=function() return {GetKismetTextLibrary=function() return {Conv_StringToText=function(_,s) return s end} end} end
    package.loaded.UEHelpers=nil
    StaticFindObject=function(path)
        if path==HOOK then return E.loaded and obj({}) or nil end
        if path==UTILITY then return utility end
        assert(path==WHITE,'unexpected find '..path);return E.white
    end
    NotifyOnNewObject=function(path,fn) assert(path==PATH);E.notify=fn end
    RegisterHook=function(path,fn) assert(path==HOOK and not E.hook,'one hook');E.hook=fn end
    local later=function(ms,fn) E.jobs[#E.jobs+1]=fn end
    assert(_G.load(SRC,'@bed_count.lua'))()(later)
    return E
end
local function run() local j=E.jobs;E.jobs={};for _,fn in ipairs(j) do fn() end end
local function call(p,list,beds) E.hook(param(p),param(slots(list)),param(22),param(beds)) end
local function logged(text) local n=0 for _,l in ipairs(E.logs) do if l:find(text,1,true) then n=n+1 end end return n end

-- 1. PK's base: 19 Pals, 14 beds, 5 never sleep: "14/14", white, no warning
do
    load();assert(logged(LOADED)==1,'load line');run();assert(E.hook,'hooked one second after load')
    local list={empty()}
    E.dark.NightLady=true
    for i=1,14 do list[#list+1]=pal('Sheep'..(i%3),false) end
    for i=1,3 do list[#list+1]=pal('Bee'..(i%2),true) end
    for i=1,2 do list[#list+1]=pal('NightLady',false) end
    local p=panel(14,19);call(p,list,14)
    assert(p.Text_BedNum.text=='14/14','beds over the Pals that sleep')
    assert(p.Text_BedNum.material==E.white and p.Text_BedInsufficient.visibility==1,'no red, no warning')
    assert(logged('Beds: 14/14 (5 of 19 Pals never sleep)')==1,'result line')
    assert(logged('Beds: Bee1 never sleeps (Insomnia true, night species false)')==1,'each kind once')
    assert(logged('Beds: NightLady never sleeps (Insomnia false, night species true)')==1,'a Dark Pal left out')
    assert(logged('Beds: Sheep1 sleeps (Insomnia false, night species false)')==1)
    assert(E.asked==6,'the species flag asked once per kind (six kinds)')
    local lines=#E.logs;call(p,list,14);assert(#E.logs==lines,'nothing logged again for the same count')
end

-- 2. still short of beds for the Pals that sleep: the number changes, the red and the warning stay
do
    load();run()
    local list={pal('A',false),pal('B',false),pal('C',false),pal('D',true)}
    local p=panel(2,4);call(p,list,2)
    assert(p.Text_BedNum.text=='2/3' and p.Text_BedNum.material=='red' and p.Text_BedInsufficient.visibility==4,'still warned')
end

-- 3. no Pal that never sleeps: not one write
do
    load();run()
    local p=panel(1,3);call(p,{pal('A',false),pal('B',false),pal('C',false)},1)
    assert(E.writes==0 and p.Text_BedNum.text=='1/3','the game\'s panel left as it is')
end

-- 4. the panel's class not loaded yet: hooked when it appears; an error is logged once and never thrown
do
    load({loaded=false});run();assert(not E.hook,'no hook before the class')
    E.loaded=true;E.notify();run();assert(E.hook,'hooked once the panel exists')
    local bad=obj({});call(bad,{pal('A',true)},0);call(bad,{pal('A',true)},0)
    assert(logged('ERROR bed count: ')==1,'one error line')
end

print=realprint
print('PASS: beds over the Pals that sleep (Insomnia and Dark species left out); red and warning only while still short;'
    ..' untouched without such a Pal; each kind logged and its species asked once; hook waits for the class; one error line.')
