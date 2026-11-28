-- Behavioral harness: config.lua and the feature switches.
-- settings.lua reads config.lua from the mod folder (found from its own path): false turns a feature off; a missing
-- file, a missing line, a broken file or a value other than true/false keeps it on and says so. main.lua starts only
-- the features that are on. The shipped config.lua names every feature, all on.
local root=arg[1] or './'
local realprint=print
local SRC=assert(io.open(root..'Scripts/settings.lua')):read('a')
local NAMES={'repairKeys','durabilityBar','unarmedTile','equipmentLayout','craftRing','craftTime','compassSupplyDrops',
    'compassBosses','bedCount'}
local logs
local function capture() logs={};print=function(s) logs[#logs+1]=tostring(s):gsub('\n$','') end end
local function logged(text) local n=0 for _,l in ipairs(logs) do if l:find(text,1,true) then n=n+1 end end return n end
local dir=os.tmpname();os.remove(dir);assert(os.execute('mkdir -p "'..dir..'/Scripts"'))
local function config(text)
    os.remove(dir..'/config.lua')
    if text then local f=assert(io.open(dir..'/config.lua','w'));f:write(text);f:close() end
end
local function read() capture();return assert(load(SRC,'@'..dir..'/Scripts/settings.lua'))() end
local function allOn(s) for _,n in ipairs(NAMES) do if s[n]~=true then return false end end return true end

-- 1. the shipped config.lua: every feature named, every one on
do
    local shipped=assert(io.open(root..'config.lua')):read('a')
    for _,n in ipairs(NAMES) do assert(shipped:find('\n    '..n..' = true,',1,true),'shipped config names '..n) end
    config(shipped);local s=read()
    assert(allOn(s) and logged('[Palished] Config: every feature on')==1,'shipped: all on')
end

-- 2. no file: all on, one line
do config(nil);local s=read();assert(allOn(s) and logged('config.lua not found')==1,'missing file') end

-- 3. one feature off; a missing line stays on; a wrong value stays on and is named; an unknown name is named
do
    config('return { compassBosses = false, bedCount = "no", craftRing = false, shiny = true }')
    local s=read()
    assert(s.compassBosses==false and s.craftRing==false,'false turns off')
    assert(s.bedCount==true and s.repairKeys==true,'wrong value and missing line stay on')
    assert(logged('Config: bedCount must be true or false; kept on')==1 and logged('unknown setting shiny')==1)
    assert(logged('Config: off: craftRing, compassBosses')==1,'the off list, in feature order')
end

-- 4. a broken file or a file that is not a table: all on, one line
do
    config('return {');local s=read();assert(allOn(s) and logged('could not be read')==1,'syntax error')
    config('return 5');s=read();assert(allOn(s) and logged('could not be read (not a table)')==1,'not a table')
end

-- 5. main.lua starts only what is on
local MAIN=assert(io.open(root..'Scripts/main.lua')):read('a')
local function boot(off)
    capture()
    local started,keys,notices={},0,0
    local s={};for _,n in ipairs(NAMES) do s[n]=not off[n] end
    package.loaded.settings=nil;package.preload.settings=function() return s end
    package.preload.UEHelpers=function() return {} end
    for _,m in ipairs({'durability','equipment_layout','craft_ring','craft_time','supply_markers','boss_markers','bed_count'}) do
        package.loaded[m]=nil
        package.preload[m]=function() started[m]=true;return function() end end
    end
    ExecuteInGameThreadWithDelay=function() end;LoopInGameThreadWithDelay=function() end
    NotifyOnNewObject=function() notices=notices+1 end
    RegisterKeyBind=function() keys=keys+1 end
    Key={R=82};ModifierKey={CONTROL=17}
    assert(load(MAIN,'@main.lua'))()
    return started,keys,notices
end
do
    local started,keys,notices=boot({})
    assert(keys==2 and notices==1,'repair keys on')
    for _,m in ipairs({'durability','equipment_layout','craft_ring','craft_time','supply_markers','boss_markers','bed_count'}) do
        assert(started[m],m..' started')
    end
    local off={};for _,n in ipairs(NAMES) do off[n]=true end
    started,keys,notices=boot(off)
    assert(keys==0 and notices==0 and next(started)==nil,'everything off: no key, no notice, no module')
    started=boot({durabilityBar=true});assert(started.durability,'the HUD timer still runs for the Unarmed tile alone')
    started=boot({durabilityBar=true,unarmedTile=true});assert(not started.durability,'no HUD timer when both are off')
    started=boot({compassBosses=true});assert(not started.boss_markers and started.bed_count,'one module off, the rest on')
end

os.execute('rm -rf "'..dir..'"')
print=realprint
print('PASS: shipped config names all nine features, all on; false turns off; missing file or line, broken file and wrong'
    ..' values keep features on and are logged; main.lua starts only what is on (HUD timer kept for the Unarmed tile).')
