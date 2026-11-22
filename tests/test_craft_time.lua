-- Behavioral harness: the craft time, driven through the real craft_time.lua on a fake engine.
-- The fake game does what the Blueprints do, in the loader's order within a frame: the delayed Lua actions first,
-- then the game's own events. A bench works at its own pace; each finished craft lowers the queue, raises the
-- stock and makes the game write the count again (SetProductNum, then the hook); the progress reaches the panel
-- at the bench's cadence (OnReflectWorkProgress, then the hook). The clock the mod reads counts whole seconds.
-- A bench made with fields=true also carries the game's own pace (the work a craft needs and gets a second) and
-- its own prediction for the craft in progress; without it, the mod has only what it can measure.
local root=arg[1] or './'
package.path=root..'Scripts/?.lua;'..package.path
local UI='/Game/Pal/Blueprint/UI/'
local INDICATOR=UI..'CovertItemMenu/StatusIndicator/WBP_ConvertItemStatusIndicator.WBP_ConvertItemStatusIndicator_C'
local INFO=UI..'UserInterface/InGame/CampInfo/WBP_PalCraftInfo.WBP_PalCraftInfo_C'
local PROGRESS=INDICATOR..':OnReflectWorkProgress'
local COUNT=INFO..':SetProductNum'
local ENDLESS=9999 -- this fake game's "no end" count: the mod has to ask the game, it cannot guess
local W

-- Any use of a dead object other than IsValid is the crash that pcall does not catch in the game.
local function object(fields)
    local state={alive=true}
    return setmetatable({},{
        __index=function(_,k)
            if k=='IsValid' then return function() return state.alive end end
            assert(state.alive,'a dead object was used: '..tostring(k))
            assert(fields[k]~=nil,'unknown member '..tostring(k))
            return fields[k]
        end,
        __newindex=function(_,k) error('the mod may not write '..tostring(k),2) end,
        state=state})
end
local function kill(o) getmetatable(o).state.alive=false end

local function sched(list,ms,fn,every)
    assert(type(ms)=='number' and ms>=0 and type(fn)=='function','Ref was not function')
    W.id=W.id+1
    list[#list+1]={id=W.id,at=W.now+ms,fn=fn,every=every}
    return W.id
end
local function due(list)
    local best
    for i,item in ipairs(list) do
        if item.at<=W.now and (not best or item.at<list[best].at or (item.at==list[best].at and item.id<list[best].id)) then best=i end
    end
    return best
end
local function at(ms,fn) sched(W.events,ms,fn) end
local function loopsAlive() local n=0;for _,j in ipairs(W.jobs) do if j.every then n=n+1 end end;return n end

-- the game writes the count again: SetProductNum, then the loader's post hook
local function rewrite(b)
    b.game=b.none and '-' or b.format(b.stock+b.per*(b.seenQueue==ENDLESS and 0 or b.seenQueue))
    b.text=b.game
    if not b.none and W.hooks[COUNT] then
        W.hooks[COUNT]({get=function() return b.info end},{get=function() return b.stock end},{get=function() return 0 end})
    end
end
-- the progress reaches the panel: OnReflectWorkProgress, then the loader's post hook
local function reflect(b)
    b.reflected=b.reflected+1
    if W.hooks[PROGRESS] then W.hooks[PROGRESS]({get=function() return b.indicator end},{get=function() return b.work end}) end
end
local function newBench(address,o)
    o=o or {}
    local b={address=address,queue=o.queue or 9,rate=o.rate or 0,turn=o.turn or 10,per=o.per or 1,stock=o.stock or 0,
        every=o.every or 0,format=o.format or function(n) return '/'..n end,working=o.working~=false,
        lagQueue=o.lagQueue or 0,lagRate=o.lagRate or 0,silent=o.silent,writes=0,asked={queue=0,rate=0},trace={},next=0,reflected=0}
    b.seenQueue,b.seenRate=o.seenQueue or b.queue,b.rate
    b.game=b.format(b.stock+b.per*(b.queue==ENDLESS and 0 or b.queue));b.text=b.game
    b.label=object({
        GetText=function() return {ToString=function() return b.text end} end,
        SetText=function(_,text)
            assert(type(text)=='table' and type(text.value)=='string','SetText wants a text made by the game\'s library')
            assert(text.value:sub(1,#b.game)==b.game,'the game\'s own text was changed: ['..text.value..']')
            assert(text.value~=b.text,'the same text was written again')
            b.text=text.value;b.writes=b.writes+1
        end})
    b.info=object({Text_MaxItemNum=o.nolabel and object({}) or b.label,GetAddress=function() return address end})
    if o.nolabel then kill(b.info.Text_MaxItemNum) end
    b.model=object({
        GetRemainCreateNum=function()
            b.asked.queue=b.asked.queue+1
            if b.throws then error('the model exploded') end
            return b.seenQueue
        end,
        IsProductNumInfinite=function(_,n) assert(n==b.seenQueue,'asked about another number');return n==ENDLESS end})
    local fields={GetProgressRate=function() b.asked.rate=b.asked.rate+1;return b.seenRate end}
    if o.fields then
        fields.RequiredWorkAmount=100;fields.ReplicatedWorkAmountBySec=100/b.turn
        -- the game's own prediction for the craft in progress: `more` seconds apart from the plain sum, or o.says
        fields.GetRemainWorkPredicateTime=function()
            b.asked.predict=(b.asked.predict or 0)+1
            if o.says then return o.says end
            return b.working and math.ceil((1-b.rate)*b.turn+(o.more or 0)) or -1
        end
        b.fields,b.lie,b.keeps=fields,o.lie or 1,o.keeps -- lie: the fields' pace over the real one; keeps: a speed is left when the work stops
    end
    b.work=object(fields)
    b.indicator=object({WBP_PalCraftInfo=b.info,Model=b.model})
    if o.nomodel then kill(b.model) end
    W.benches[#W.benches+1]=b
    return b
end
local function die(b) b.dead=true;kill(b.label);kill(b.info);kill(b.model);kill(b.work);kill(b.indicator) end

local function seconds(b) -- the time the panel shows, in seconds, and the size of its step
    local s=b.text:sub(#b.game+1)
    if s=='' then return nil end
    assert(s:sub(1,2)=='  ' and s:sub(3,3)~=' ','two spaces, then the time: ['..s..']')
    s=s:sub(3)
    local h,m,sec=s:match('^(%d+):(%d%d):(%d%d)$');if h then assert(h+0>0 and m+0<60 and sec+0<60);return h*3600+m*60+sec,1,true end
    m,sec=s:match('^(%d+):(%d%d)$');if m then assert(m+0<60 and sec+0<60);return m*60+sec,1,true end
    local n=s:match('^~(%d+) s$');if n then return tonumber(n),5 end
    n=s:match('^~(%d+) min$');if n then return n*60,n+0<10 and 60 or 300 end
    local h,m=s:match('^~(%d+) h (%d%d)$');if h then assert(tonumber(m)%15==0 and tonumber(m)>0 and tonumber(m)<60);return h*3600+m*60,h+0<3 and 900 or 1800 end
    h=s:match('^~(%d+) h$');if h then return h*3600,h+0<3 and 900 or h+0<10 and 1800 or 3600 end
    error('not a time: ['..s..']')
end
local function step(b)
    if b.dead then return end
    if b.working and b.queue>0 then
        b.rate=b.rate+W.frame/1000/b.turn
        if b.rate>=1 then
            b.rate=b.rate-1
            if b.queue~=ENDLESS then b.queue=b.queue-1 end
            b.stock=b.stock+b.per
            if b.queue==0 then b.rate,b.working,b.last=0,false,not b.silent end -- one last word from the game, or none
            local q=b.queue
            if b.lagQueue>0 then at(b.lagQueue,function() if not b.dead then b.seenQueue=q;rewrite(b) end end)
            else b.seenQueue=q;rewrite(b) end
            if b.lagRate>0 then b.held=W.now+b.lagRate end
        end
    end
    b.seenRate=(b.held and W.now<b.held) and 0.999 or b.rate
    if b.fields then b.fields.ReplicatedWorkAmountBySec=(b.working or b.keeps) and 100/b.turn*b.lie or 0 end
    if b.last or ((b.working or b.chatter) and W.now>=b.next) then
        b.last=nil
        reflect(b)
        b.next=W.now+math.max(W.frame,type(b.every)=='function' and b.every() or b.every)
    end
    local shown,size,clock=seconds(b)
    b.trace[#b.trace+1]={t=W.now,shown=shown,step=size,clock=clock,truth=b.working and (b.queue-b.rate)*b.turn or nil,text=b.text}
end
local function advance(ms)
    local target=W.now+ms
    while W.now+W.frame<=target do
        W.now=W.now+W.frame
        while true do
            local i=due(W.jobs)
            if not i then break end
            local job=W.jobs[i]
            if job.every then job.at=W.now+job.every else table.remove(W.jobs,i) end
            assert(job.fn()==nil,'a timer callback must return nothing')
        end
        while true do
            local i=due(W.events)
            if not i then break end
            table.remove(W.events,i).fn()
        end
        assert(loopsAlive()<=1,'two loops at once')
        for _,b in ipairs(W.benches) do step(b) end
    end
end

-- the loader's async-thread callbacks can be lost: only the game-thread timers are allowed
function ExecuteWithDelay() error('ExecuteWithDelay: use ExecuteInGameThreadWithDelay',2) end
function ExecuteInGameThread() error('ExecuteInGameThread: use ExecuteInGameThreadWithDelay',2) end
function LoopAsync() error('LoopAsync: use LoopInGameThreadWithDelay',2) end
function ExecuteInGameThreadWithDelay(ms,fn) W.delays=W.delays+1;return sched(W.jobs,ms,fn) end
function LoopInGameThreadWithDelay(ms,fn) assert(ms>=200,'this loop has nothing to do more than five times a second');W.loops=W.loops+1;return sched(W.jobs,ms,fn,ms) end
local function cancel(handle)
    assert(math.type(handle)=='integer','bad handle')
    for i,job in ipairs(W.jobs) do
        if job.id==handle then table.remove(W.jobs,i);W.cancels=W.cancels+1;return true end
    end
    return false
end
CancelDelayedAction=cancel
function FindAllOf(class) error('the craft time searches for nothing: '..tostring(class),2) end
function StaticFindObject(path)
    assert(path==PROGRESS or path==COUNT,'unexpected lookup '..tostring(path))
    if W.loaded then return object({}) end
end
function RegisterHook(path,fn)
    assert((path==PROGRESS or path==COUNT) and W.loaded and type(fn)=='function','bad hook');assert(not W.hooks[path],'hooked twice')
    W.hooks[path]=fn
end
function NotifyOnNewObject(path,fn) assert(path==INDICATOR and type(fn)=='function' and not W.notify);W.notify=fn end
local realtime=os.time
os.time=function(...) assert(select('#',...)==0);return 1795300000+W.now//1000 end
function print(...)
    local line=tostring((...))
    assert(select('#',...)==1 and line:find('^%[Palished%] ') and line:sub(-1)=='\n','log line: '..line)
    W.logs[#W.logs+1]=line
end
local function later(ms,fn) -- main.lua's guarded game-thread timer
    ExecuteInGameThreadWithDelay(ms,function()
        local ok,err=pcall(fn)
        if not ok then print('[Palished] ERROR '..tostring(err)..'\n') end
    end)
end
local function count(needle) local n=0;for _,l in ipairs(W.logs) do if l:find(needle,1,true) then n=n+1 end end;return n end
package.preload.UEHelpers=function()
    return {GetKismetTextLibrary=function() return {Conv_StringToText=function(_,s) assert(type(s)=='string');return {value=s} end} end}
end

-- opts.loaded: the two Blueprint packages are already loaded at mod load; opts.phase: where in a second the game starts
local function boot(opts)
    opts=opts or {}
    W={now=opts.phase or 0,frame=opts.frame or 16,jobs={},events={},id=0,benches={},logs={},hooks={},
        loops=0,cancels=0,delays=0,loaded=opts.loaded or false}
    package.loaded.craft_time=nil
    local init=require('craft_time')
    assert(type(init)=='function','the module hands main.lua one function')
    init(later)
    assert(count('Loaded: craft time')==1 and #W.logs==1,'one line at load')
    return W
end
-- a game where the hooks are in place, nothing else pending
local function ready(opts)
    opts=opts or {};opts.loaded=true
    boot(opts);advance(1100)
    assert(W.hooks[PROGRESS] and W.hooks[COUNT] and #W.jobs==0 and W.loops==0,'after the load pass: hooks in place, no timer left')
    return W
end

local function first(b) for _,p in ipairs(b.trace) do if p.shown then return p.t end end end -- when a time first shows
-- every time shown in ]from,to] is the true one, to a step and a share of it; `stale`: seconds the panel may be
-- behind, since its words only change when the game says something
local function near(b,from,to,share,stale)
    local seen=0
    for _,p in ipairs(b.trace) do
        if p.t>from and p.t<=to and p.shown then
            seen=seen+1
            assert(p.truth,'a time on a bench that does not work, at '..p.t)
            local allowed=p.step+(share or 0.15)*p.truth+(stale or 0)
            assert(math.abs(p.shown-p.truth)<=allowed,('at %d ms the panel says %d s and the truth is %.1f s'):format(p.t,p.shown,p.truth))
        end
    end
    return seen
end
local function always(b,from,to) -- a time is on the panel in every frame of ]from,to]
    for _,p in ipairs(b.trace) do
        if p.t>from and p.t<=to then assert(p.shown,'no time on the panel at '..p.t..' ms: ['..p.text..']') end
    end
end
local function never(b,from,to)
    for _,p in ipairs(b.trace) do
        if p.t>from and p.t<=to then assert(not p.shown,'a time on the panel at '..p.t..' ms: ['..p.text..']') end
    end
end
local function changes(b,from,to) -- the different times shown one after the other in ]from,to]
    local list={}
    for _,p in ipairs(b.trace) do
        if p.t>from and p.t<=to and p.shown and p.shown~=list[#list] then list[#list+1]=p.shown end
    end
    return list
end
local function falling(list) for i=2,#list do assert(list[i]<list[i-1],'the shown time went up: '..table.concat(list,' ')) end end
local function quiet() assert(#W.jobs==0 and loopsAlive()==0,'a timer is left with nothing to follow') end
local function uneven(low,high,seed) -- a dedicated server's cadence: gaps between low and high ms, the same at every run
    local x=seed or 12345
    return function() x=(x*1103515245+12345)%2147483648;return low+x%(high-low+1) end
end

-- 0. the loader check, and what loading does
do
    CancelDelayedAction=nil;package.loaded.craft_time=nil
    local ok,err=pcall(require,'craft_time')
    CancelDelayedAction=cancel
    assert(not ok and tostring(err):find('the craft time needs a UE4SS loader with CancelDelayedAction',1,true),'loading without CancelDelayedAction')
    local clock=os.time;os.time=nil;package.loaded.craft_time=nil
    ok,err=pcall(require,'craft_time')
    os.time=clock
    assert(not ok and tostring(err):find('the craft time needs os.time',1,true),'loading without a clock')
    boot()
    assert(W.notify and W.delays==1 and W.loops==0 and not next(W.hooks),'load: one notification, one delayed pass, no loop, no hook yet')
    advance(1100)
    assert(not next(W.hooks) and #W.jobs==0,'the Blueprints are not loaded: no hook, and no timer left')
    -- a first bench appears: its Blueprints are loaded now
    W.loaded=true;W.notify(object({}));W.notify(object({}))
    advance(200)
    assert(W.hooks[PROGRESS] and W.hooks[COUNT] and #W.jobs==0,'both hooks after the first bench, no timer left')
    W.notify(object({}));assert(#W.jobs==0,'once hooked, a new bench costs nothing')
    assert(count('ERROR')==0,'and nothing failed on the way')
    ready();assert(W.delays==1,'a mod loaded in the middle of a game hooks in its one load pass')
end

-- 1. solo: a bench like PK's (10 items a craft, 9 crafts, 10 s each), the progress reaching the panel every frame
do
    ready()
    local b=newBench(100,{queue=9,turn=10,per=10})
    assert(b.game=='/90')
    advance(100000)
    local t0=first(b)
    assert(t0 and t0>=7000 and t0<=8100,'the time shows once six seconds of progress are measured (the clock counts whole seconds), at '..tostring(t0))
    never(b,0,t0-16)
    assert(b.trace[#b.trace].text=='/90' and b.queue==0,'the queue is done and the count is the game\'s again')
    local done -- the frame the last craft finished
    for _,p in ipairs(b.trace) do if not p.truth then done=p.t;break end end
    always(b,t0-16,done-16)
    never(b,done-16,W.now)
    assert(near(b,t0-16,done,0.05)>4000,'the time is the true one all along')
    local list=changes(b,0,W.now)
    falling(list)
    assert(list[1]==60 and list[#list]==5,'from a minute down to five seconds: '..table.concat(list,' '))
    assert(b.writes<=#list+9+1,'one write for each new time and for each count the game wrote again, not '..b.writes)
    local lasted=(done-1100)/1000
    assert(b.asked.queue<=2*lasted+12 and b.asked.rate<=lasted+2 and b.reflected>5000,
        'the game is asked once a second, not at every progress: '..b.asked.queue..' '..b.asked.rate)
    local measured=W.logs[2]:match('^%[Palished%] Craft time: first pace measured, (%d+%.%d) s per craft %(the game\'s own fields say nothing; for the craft in progress the game predicts nothing, the measure %d+ s%)\n$')
    assert(measured and math.abs(measured-10)<=0.3,'the pace line, a whole-second clock allowing: '..W.logs[2])
    assert(#W.logs==2 and W.loops==1,'two lines in all, one loop')
    advance(12000)
    quiet();assert(W.cancels==1,'the loop is cancelled once the bench has nothing more to say')
    -- the same queue, and the game says nothing about the progress once the last craft is done
    ready()
    b=newBench(100,{queue=3,turn=10,silent=true})
    advance(40000)
    for _,p in ipairs(b.trace) do if not p.truth then done=p.t;break end end
    always(b,first(b)-16,done-16)
    never(b,done-16,W.now)
    assert(b.queue==0 and count('ERROR')==0,'the time goes with the last craft, without waiting for a word')
end

-- 2. the words: seconds by five, then steps of 1, 5, 15 and 30 minutes, then the hour; nothing from a hundred hours up
do
    local function words(queue,turn,rate,expected)
        ready();advance(912) -- the bench starts on a whole second, so that the pace is measured to a quarter of a percent
        assert(W.now==2000)
        local b=newBench(100,{queue=queue,turn=turn,rate=rate})
        advance(9000)
        local text=b.text:sub(#b.game+1)
        assert(text==expected,('%d crafts of %d s: [%s], expected [%s]'):format(queue,turn,text,expected))
        assert(count('ERROR')==0)
    end
    words(5,10,0.23,'  ~40 s')
    words(2,10,0.3,'  ~10 s')
    words(7,10,0,'  ~1 min')
    words(9,30,0,'  ~4 min')
    words(12,60,0,'  ~10 min')
    words(40,60,0,'  ~40 min')
    words(59,60,0,'  ~1 h')
    words(105,60,0,'  ~1 h 45')
    words(150,60,0,'  ~2 h 30')
    words(330,60,0,'  ~5 h 30')
    words(600,60,0,'  ~10 h')
    words(5920,60,0,'  ~99 h')
    words(7000,60,0,'')
end

-- 3. the game's text is kept as it is, whatever its language; an empty one gets nothing
do
    ready()
    local b=newBench(100,{queue=9,turn=30,per=1000,format=function(n) return '／'..(n//1000)..',000 個' end})
    local c=newBench(200,{queue=9,turn=30,format=function() return '' end})
    advance(9000)
    assert(b.text=='／9,000 個  ~4 min','after the game\'s own text: ['..b.text..']')
    assert(c.text=='' and c.writes==0,'nothing after an empty text')
    advance(60000)
    assert(b.text:find('^／9,000 個  ~%d min$') and b.game=='／9,000 個','still the game\'s text first: ['..b.text..']')
    assert(count('ERROR')==0)
end

-- 3b. a dedicated server: the progress arrives at an uneven pace, 250 ms to 3 s apart
do
    for _,case in ipairs({{250,300,10},{800,1200,10},{2400,3600,10},{250,3000,10},{250,3000,45},{250,3000,3}}) do
        for phase=0,900,300 do
            ready({phase=phase})
            local b=newBench(100,{queue=30,turn=case[3],every=uneven(case[1],case[2],case[1]+phase)})
            local whole=30*case[3]*1000
            advance(whole+5000)
            local t0=first(b)
            assert(t0 and t0<=1100+phase+13000,('gaps %d-%d, craft %d s: the time shows within thirteen seconds, not at %s'):format(case[1],case[2],case[3],tostring(t0)))
            local label=('gaps %d-%d ms, craft %d s, phase %d'):format(case[1],case[2],case[3],phase)
            local seen=near(b,t0-16,W.now,0.25,case[2]/1000+1)
            assert(seen>0.8*(whole-13000)/16,label..': the time is on the panel most of the time, '..seen..' frames')
            local list=changes(b,0,W.now)
            local ups=0
            for i=2,#list do if list[i]>list[i-1] then ups=ups+1 end end
            assert(ups<=2,label..': the time does not hop up and down: '..table.concat(list,' '))
            assert(b.queue==0 and b.text==b.game and count('ERROR')==0,label..': clean at the end')
        end
    end
end

-- 4. online, the queue and the progress do not change in the same instant
do
    for _,lag in ipairs({{lagQueue=1300},{lagRate=1300},{lagQueue=2500},{lagRate=400}}) do
        ready()
        lag.queue,lag.turn,lag.every=12,60,250
        local b=newBench(100,lag)
        advance(730000)
        local t0=first(b)
        local list=changes(b,0,W.now)
        falling(list)
        always(b,t0-16,720000-2500) -- never taken off in between
        near(b,t0-16,720000,0.05)
        never(b,724500,W.now) -- the last count may reach the client late; then the time goes
        assert(#list==21 and list[1]==600 and list[21]==5 and b.queue==0 and count('ERROR')==0,'ten minutes down to five seconds: '..table.concat(list,' '))
    end
end

-- 5. the player changes the queue: believed after three seconds, measured again, right again
do
    for _,to in ipairs({29,3}) do
        ready()
        local b=newBench(100,{queue=9,turn=30})
        advance(20000)
        assert(seconds(b)==240,'four minutes before the change, not '..tostring(seconds(b)))
        b.queue,b.seenQueue=to,to;rewrite(b)
        local changed=W.now
        assert(seconds(b)==240,'the old time holds while the jump is not believed yet')
        advance(2000)
        assert(seconds(b)==240,'still held two seconds later')
        advance(2500)
        assert(not seconds(b),'then the measure starts again, with no time shown')
        advance(8000)
        local shown=seconds(b)
        assert(shown and near(b,changed+4500,W.now,0.1)>0,'and the new time is the true one: '..tostring(shown))
        assert(count('ERROR')==0)
    end
end

-- 6. the recipe is cancelled: the game writes its own "-", and nothing of ours comes back
do
    ready()
    local b=newBench(100,{queue=9,turn=30})
    advance(20000)
    assert(seconds(b)==240)
    b.none,b.working,b.queue,b.seenQueue,b.rate=true,false,0,0,0
    rewrite(b)
    assert(b.text=='-')
    advance(15000)
    assert(b.text=='-' and b.writes==1,'the game\'s "-" is left alone')
    quiet()
end

-- 7. the work stops
do
    -- no word from the game any more: the time is taken off after ten seconds, and the loop ends
    ready()
    local b=newBench(100,{queue=9,turn=30})
    advance(20000)
    assert(seconds(b)==240)
    b.working=false
    local stopped=W.now
    advance(9000);assert(seconds(b)==240,'still there nine seconds later')
    advance(3000);assert(not seconds(b) and b.text==b.game,'taken off after ten seconds of silence')
    quiet()
    -- the work starts again: measured from nothing
    b.working=true
    advance(5000);assert(not seconds(b),'no time before the pace is measured again')
    advance(4000);assert(seconds(b) and near(b,W.now-2000,W.now,0.1)>0,'then the true time again')
    -- the game keeps talking, but nothing moves: no time is left standing
    ready()
    b=newBench(100,{queue=9,turn=30})
    advance(20000)
    b.working,b.chatter=false,true
    advance(25000)
    assert(not seconds(b),'a bench that does not move shows no time')
    for _,p in ipairs(b.trace) do if p.t>20000+1100 and p.shown then assert(p.shown<=300,'the time did not grow while nothing moved') end end
    assert(count('ERROR')==0)
end

-- 8. a bench with no end to wait for, a bench without a model, a bench without its text
do
    ready()
    local endless=newBench(100,{queue=ENDLESS,turn=10})
    local bare=newBench(200,{queue=9,turn=10,nomodel=true})
    local blind=newBench(300,{queue=9,turn=10,nolabel=true})
    advance(40000)
    assert(endless.writes==0 and bare.writes==0 and blind.writes==0 and endless.stock>=3 and endless.asked.queue>30,'nothing is written on any of them')
    assert(bare.asked.queue==0 and count('ERROR')==0,'and nothing fails')
    die(endless);die(bare);die(blind)
    advance(3000)
    quiet()
end

-- 9. the panel goes away (the player walks off) and another one takes its address
do
    ready()
    local b=newBench(100,{queue=9,turn=30})
    advance(20000)
    assert(seconds(b)==240)
    die(b)
    advance(1500)
    quiet() -- a dead panel is dropped at the next look, without being touched
    assert(count('ERROR')==0)
    ready()
    b=newBench(100,{queue=9,turn=30})
    advance(20000)
    die(b)
    local c=newBench(100,{queue=4,turn=10}) -- in the same frame: nothing has looked at the dead one yet
    advance(5000)
    assert(not seconds(c),'the new panel starts from nothing: no time yet')
    advance(4000)
    assert(seconds(c) and seconds(c)<=40 and near(c,W.now-1000,W.now,0.15)>0,'then its own time, not the old one: '..tostring(seconds(c)))
    assert(count('ERROR')==0)
end

-- 10. many benches: eight are followed, the ninth is left to the game
do
    ready()
    local list={}
    for i=1,9 do list[i]=newBench(100*i,{queue=9,turn=30}) end
    advance(9000)
    for i=1,8 do assert(seconds(list[i])==240,'bench '..i) end
    assert(not seconds(list[9]) and list[9].writes==0 and list[9].asked.queue==0,'the ninth is not touched')
    assert(W.loops==1 and loopsAlive()==1 and count('ERROR')==0,'one loop for all')
end

-- 11. a failure is said once and stops nothing else
do
    ready()
    local b=newBench(100,{queue=9,turn=30})
    local c=newBench(200,{queue=9,turn=30})
    advance(9000)
    assert(seconds(b)==240 and seconds(c)==240)
    b.throws=true
    advance(5000)
    assert(count('[Palished] ERROR craft time: ')==1 and count('the model exploded')==1,'one line for the same failure, however often')
    b.throws=false
    advance(12000)
    assert(seconds(b) and seconds(c) and near(b,W.now-1000,W.now,0.1)>0,'both benches show the true time again')
    assert(count('ERROR')==1)
end

-- 12. a first reading taken while the queue and the progress disagree does not leave a wrong pace behind
do
    ready()
    local b=newBench(100,{queue=9,turn=30,rate=0.01,seenQueue=10})
    at(600,function() b.seenQueue=9 end)
    advance(16000)
    assert(seconds(b) and near(b,W.now-4000,W.now,0.1)>0,'fifteen seconds later the time is the true one: '..tostring(seconds(b)))
end

-- 13. a Pal joins the work: the time follows the new pace
do
    ready()
    local b=newBench(100,{queue=30,turn=20})
    advance(20000)
    assert(seconds(b)==600-0 or seconds(b)==540+60,'ten minutes at the old pace: '..tostring(seconds(b)))
    b.turn=10
    advance(14000)
    assert(near(b,W.now-2000,W.now,0.12)>0,'fourteen seconds later the time is the new true one: '..tostring(seconds(b)))
    assert(count('ERROR')==0)
end

-- 14. THE CLOCK. With the game's own pace the time is there at the first reading and counts down every second.
local function ticking(b,from,to,most) -- the clock goes down one second at a time; `most` other steps are allowed
    local last,other,n=nil,0,0
    for _,p in ipairs(b.trace) do
        if p.t>from and p.t<=to and p.shown then
            assert(p.clock,'not a clock at '..p.t..' ms: ['..p.text..']')
            if last and p.shown~=last then
                n=n+1
                if p.shown~=last-1 then other=other+1;assert(math.abs(p.shown-last)<=3,('the clock jumped from %d to %d at %d ms'):format(last,p.shown,p.t)) end
            end
            last=p.shown
        end
    end
    assert(other<=(most or 0),other..' steps of the clock were not one second down')
    return n
end
do
    -- solo: 70 items left, 10 a craft, 10 s a craft, like the bench of section 1
    ready()
    local b=newBench(100,{queue=7,turn=10,per=10,stock=20,fields=true})
    advance(80000)
    local t0=first(b)
    assert(t0<=1088+32,'the clock is there at the first reading, not after six seconds: '..t0)
    local done
    for _,p in ipairs(b.trace) do if not p.truth then done=p.t;break end end
    always(b,t0-16,done-16)
    never(b,done-16,W.now)
    assert(ticking(b,t0-16,done)>=68,'it ticks every second')
    near(b,t0-16,done,0,1.5)
    assert(b.trace[#b.trace].text=='/90' and b.queue==0)
    assert(b.asked.queue<=2*70+12 and b.asked.rate<=72,'still one reading a second: '..b.asked.queue..' '..b.asked.rate)
    assert(b.writes<=72+7+2,'one write a second and one for each count the game wrote again, not '..b.writes)
    assert(count('per craft (the game\'s own fields say 10.0 s; for the craft in progress the game predicts ')==1 and count('ERROR')==0,'the pace line carries the game\'s own numbers')
    advance(12000);quiet()
    -- the shapes of a clock
    for _,case in ipairs({{3,10,'  0:29'},{7,10,'  1:09'},{9,30,'  4:29'},{60,60,'  59:59'},{61,60,'  1:00:59'},{600,60,'  9:59:59'},{6000,60,'  99:59:59'},{6002,60,''}}) do
        ready();advance(912)
        b=newBench(100,{queue=case[1],turn=case[2],fields=true})
        advance(1016)
        assert(b.text:sub(#b.game+1)==case[3],('%d crafts of %d s, one second in: [%s], expected [%s]'):format(case[1],case[2],b.text:sub(#b.game+1),case[3]))
    end
    -- a dedicated server's uneven cadence: the clock runs on between two readings
    for _,gaps in ipairs({{250,300},{800,1200},{2400,3600},{250,3000}}) do
        for phase=0,900,300 do
            ready({phase=phase})
            b=newBench(100,{queue=12,turn=15,fields=true,every=uneven(gaps[1],gaps[2],gaps[1]+phase)})
            advance(190000)
            t0=first(b)
            for _,p in ipairs(b.trace) do if not p.truth then done=p.t;break end end
            always(b,t0-16,done-16)
            local label=('gaps %d-%d ms, phase %d'):format(gaps[1],gaps[2],phase)
            assert(ticking(b,t0-16,done,2)>=170,label..': it ticks every second')
            near(b,t0-16,done,0,2.5)
            assert(b.queue==0 and b.text==b.game and count('ERROR')==0,label)
        end
    end
    -- online, the queue and the progress disagree for a moment at the end of each craft: the clock does not jump
    for _,lag in ipairs({{lagQueue=1300},{lagRate=1300},{lagQueue=2500}}) do
        ready()
        lag.queue,lag.turn,lag.every,lag.fields=6,60,250,true
        b=newBench(100,lag)
        advance(362000)
        t0=first(b)
        ticking(b,t0-16,360000-3000,0)
        near(b,t0-16,360000-3000,0,2.5)
    end
    -- the player changes the queue: three seconds later the clock has the new time, and never left the panel
    ready()
    b=newBench(100,{queue=9,turn=30,fields=true})
    advance(20000)
    b.queue,b.seenQueue=29,29;rewrite(b)
    local changed=W.now
    advance(2500);assert(seconds(b)<270,'the old time while the jump is not believed yet')
    advance(2500);assert(seconds(b)>800,'then the new one')
    always(b,changed,W.now)
    near(b,changed+4500,W.now,0,2)
    -- the work stops and the game says so (its pace falls to nothing): the clock goes at the next reading
    ready()
    b=newBench(100,{queue=9,turn=30,fields=true})
    advance(20000)
    b.working,b.chatter=false,true
    advance(1100);assert(not seconds(b),'no clock on a bench the game says is idle')
    b.working=true
    advance(2100);assert(seconds(b),'and back with the work')
    -- the work stops and the game goes silent: the clock runs four seconds more, waits, and is gone after ten
    b.working,b.chatter=false,false
    local stopped,held=W.now,nil
    advance(7000)
    for _,p in ipairs(b.trace) do if p.t>stopped+5000 and p.t<=stopped+7000 then held=held or p.shown;assert(p.shown==held,'a waiting clock does not move') end end
    advance(4500);assert(not seconds(b))
    quiet()
    -- the work stops, the game keeps saying the same thing and its fields still claim a pace: gone after six seconds
    ready()
    b=newBench(100,{queue=9,turn=30,fields=true,keeps=true})
    advance(20000)
    b.working,b.chatter=false,true
    advance(7100);assert(not seconds(b),'a bench that does not move shows no clock')
    advance(5000);assert(not seconds(b) and count('ERROR')==0)
    -- the game's fields claim twice the real pace: after ten seconds of disagreement the measure takes over, in words
    ready()
    b=newBench(100,{queue=30,turn=20,fields=true,lie=2})
    advance(30000)
    local p=b.trace[#b.trace]
    assert(p.shown and not p.clock and math.abs(p.shown-p.truth)<=60+0.15*p.truth,'words near the truth, not a wrong clock: '..p.text)
    -- a Pal joins: the game's pace changes at once, the clock follows, and the lagging measure does not push it out
    ready()
    b=newBench(100,{queue=30,turn=20,fields=true})
    advance(20000)
    b.turn=10
    changed=W.now
    advance(40000)
    for _,q in ipairs(b.trace) do if q.t>changed+2500 then assert(q.clock,'still a clock at '..q.t..': ['..q.text..']') end end
    near(b,changed+2500,W.now,0,2.5)
    assert(count('ERROR')==0)
    -- the pace changes early, with readings three seconds apart: for a moment what the game promised and what was
    -- made disagree; the clock stays, because a doubt must last ten seconds
    for phase=0,900,300 do
        ready({phase=phase})
        b=newBench(100,{queue=30,turn=20,fields=true,every=uneven(2400,3600,77+phase)})
        advance(8000)
        b.turn=8
        advance(40000)
        for _,q in ipairs(b.trace) do if q.shown then assert(q.clock,'phase '..phase..': words in place of the clock at '..q.t..': ['..q.text..']') end end
    end
    -- the craft in progress is told by the game's own prediction (the one behind its egg and building clocks)
    ready()
    b=newBench(100,{queue=3,turn=60,fields=true,more=2})
    advance(20000)
    p=b.trace[#b.trace]
    assert(p.clock and p.shown-p.truth>=1.4 and p.shown-p.truth<=3.1 and b.asked.predict>=18,('the clock is the game\'s own, two seconds over the plain sum: %d against %.1f'):format(p.shown,p.truth))
    -- unless that prediction tells another story than the progress, or has nothing to say: then the plain sum
    for _,says in ipairs({999,0,-1}) do
        ready()
        b=newBench(100,{queue=3,turn=60,fields=true,says=says})
        advance(20000)
        p=b.trace[#b.trace]
        assert(p.clock and math.abs(p.shown-p.truth)<=1.5,('a prediction of %d is left aside: %d against %.1f'):format(says,p.shown,p.truth))
        near(b,first(b)-16,W.now,0,1.5)
    end
    -- a first reading taken while the queue and the progress disagree: still a clock, and soon the right one
    ready()
    b=newBench(100,{queue=9,turn=30,rate=0.01,seenQueue=10,fields=true})
    at(600,function() b.seenQueue=9 end)
    advance(25000)
    for _,q in ipairs(b.trace) do if q.shown then assert(q.clock,'words in place of the clock at '..q.t..': ['..q.text..']') end end
    near(b,W.now-15000,W.now,0,1.5)
    assert(count('ERROR')==0)
end

-- 15. the scripts are loaded again in the middle of a game: the time the old ones left is not written twice
do
    ready()
    local b=newBench(100,{queue=9,turn=30})
    advance(9000)
    assert(seconds(b)==240)
    W.hooks,W.notify,W.jobs={},nil,{} -- the loader drops the old scripts' hooks and timers
    package.loaded.craft_time=nil
    require('craft_time')(later)
    advance(2500)
    assert(b.text==b.game and W.hooks[PROGRESS],'the new scripts take the old time off: ['..b.text..']')
    advance(8000)
    assert(seconds(b) and near(b,W.now-1000,W.now,0.15)>0 and count('ERROR')==0,'and show their own')
end

os.time=realtime
io.write('PASS: craft time: a clock from the game\'s own pace, ticking every second, solo and at a dedicated server\'s uneven pace; '
    ..'without that pace, measured words that hold still; the game\'s text kept; jumps, pauses, endings, reloads and failures; no timer left behind\n')
