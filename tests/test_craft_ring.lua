-- Behavioral harness: the craft ring, driven through the real craft_ring.lua on a fake engine.
-- The fake game does what the Blueprints do, in the loader's order within a frame: the delayed Lua actions first,
-- then the game's own events (SetWorkProgressRate writes the ring's target, and the hook runs after it), then
-- the ring's tick, which moves the shown value toward its target at the game's speed and paints it.
local root=arg[1] or './'
package.path=root..'Scripts/?.lua;'..package.path
local realprint=print
local PATH='/Game/Pal/Blueprint/UI/UserInterface/InGame/CampInfo/WBP_PalCraftInfo.WBP_PalCraftInfo_C'
local HOOK=PATH..':SetWorkProgressRate'
local function f32(v) return (string.unpack('f',string.pack('f',v))) end -- the game keeps both ring values as floats
local W

-- Any use of a dead object other than IsValid is the crash that pcall does not catch in the game.
local function object(fields)
    local state={alive=true}
    return setmetatable({},{
        __index=function(_,k)
            if k=='IsValid' then return function() return state.alive end end
            assert(state.alive,'a dead object was used: '..tostring(k))
            assert(W.thread=='game','UObject used off the game thread')
            assert(fields[k]~=nil,'unknown member '..tostring(k))
            return fields[k]
        end,
        __newindex=function(_,k) error('the mod may not write '..tostring(k),2) end,
        state=state})
end
local function kill(o) getmetatable(o).state.alive=false end
local function newBench(address,opts)
    opts=opts or {}
    local bench={store={CurrentValue=f32(opts.shown or 0),TargetValue=f32(opts.shown or 0),bDirectionPositive=true},
        writes=0,history={},samples={}}
    local calculator=setmetatable({},{
        __index=function(_,k)
            assert(not bench.dead,'the calculator of a dead ring was read')
            assert(bench.store[k]~=nil,'unknown calculator field '..tostring(k))
            W.reads=W.reads+1
            return bench.store[k]
        end,
        __newindex=function(_,k,v)
            assert(not bench.dead,'the calculator of a dead ring was written')
            assert(k=='CurrentValue' or k=='TargetValue','only the two display values may be written, not '..tostring(k))
            assert(type(v)=='number' and v==v and v>=0 and v<=1,'bad ring value '..tostring(v))
            bench.store[k]=f32(v);bench.writes=bench.writes+1
        end})
    bench.gauge=object({GaugeInterpolationCalculator=not opts.broken and calculator or nil,GetAddress=function() return address+1 end})
    bench.info=object({CircularGauge_Progress=bench.gauge,GetAddress=function() return address end})
    W.benches[#W.benches+1]=bench
    return bench
end
local function die(bench) bench.dead=true;kill(bench.gauge);kill(bench.info) end
-- WBP_PalCraftInfo:SetWorkProgressRate -> the ring's SetTargetValue, then the loader's hook (a post hook)
local function setRate(bench,rate,plain)
    local s=bench.store
    s.TargetValue=f32(rate);s.bDirectionPositive=s.TargetValue>=s.CurrentValue
    bench.samples[#bench.samples+1]={t=W.now,v=rate}
    if W.hook then W.hook({get=function() return bench.info end},plain and rate or {get=function() return rate end}) end
end
-- the ring's own tick: TickGaugeInterpolation, then the shown value goes to the material
local function paint()
    local move=W.speed*W.frame/1000
    for _,bench in ipairs(W.benches) do
        if not bench.dead then
            local s=bench.store
            if s.CurrentValue<s.TargetValue then s.CurrentValue=f32(math.min(s.TargetValue,s.CurrentValue+move))
            elseif s.CurrentValue>s.TargetValue then s.CurrentValue=f32(math.max(s.TargetValue,s.CurrentValue-move)) end
            bench.history[#bench.history+1]={t=W.now,v=s.CurrentValue}
        end
    end
end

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
local function loopsAlive() local n=0;for _,j in ipairs(W.jobs) do if j.every then n=n+1 end end;return n end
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
        paint()
    end
end
local function at(ms,fn) sched(W.events,ms,fn) end
local function work(bench,start,every,values)
    for i,v in ipairs(values) do at(start+(i-1)*every,function() setRate(bench,v) end) end
end

-- the loader's async-thread callbacks can be lost: only the game-thread timers are allowed
function ExecuteWithDelay() error('ExecuteWithDelay: use ExecuteInGameThreadWithDelay',2) end
function ExecuteInGameThread() error('ExecuteInGameThread: use ExecuteInGameThreadWithDelay',2) end
function LoopAsync() error('LoopAsync: use LoopInGameThreadWithDelay',2) end
function ExecuteInGameThreadWithDelay(ms,fn) W.delays=W.delays+1;return sched(W.jobs,ms,fn) end
function LoopInGameThreadWithDelay(ms,fn) assert(ms>0,'loop needs a delay');W.loops=W.loops+1;return sched(W.jobs,ms,fn,ms) end
local function cancel(handle)
    assert(math.type(handle)=='integer','bad handle')
    for i,job in ipairs(W.jobs) do
        if job.id==handle then table.remove(W.jobs,i);W.cancels=W.cancels+1;return true end
    end
    return false
end
CancelDelayedAction=cancel
function FindAllOf(class) error('the craft ring searches for nothing: '..tostring(class),2) end
function StaticFindObject(path)
    assert(path==HOOK,'unexpected lookup '..tostring(path))
    if W.loaded then return object({}) end
end
function RegisterHook(path,fn)
    assert(path==HOOK and W.loaded and type(fn)=='function','bad hook');assert(not W.hook,'hooked twice')
    W.hook=fn
end
function NotifyOnNewObject(path,fn) assert(path==PATH and type(fn)=='function' and not W.notify);W.notify=fn end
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

-- opts.vanilla: the game alone, without the mod; opts.loaded: the craft info package is already loaded at mod load
local function boot(opts)
    opts=opts or {}
    W={now=0,frame=opts.frame or 16,speed=opts.speed or 2,jobs={},events={},id=0,benches={},logs={},
        loops=0,cancels=0,delays=0,reads=0,thread='game',loaded=opts.loaded or false}
    package.loaded.craft_ring=nil
    if not opts.vanilla then
        local init=require('craft_ring')
        assert(type(init)=='function','the module hands main.lua one function')
        init(later)
        assert(count('Loaded: smooth craft ring')==1 and #W.logs==1,'one line at load')
    end
    return W
end
-- a game where the hook is in place (a bench was seen), nothing else pending
local function ready(opts)
    opts=opts or {};opts.loaded=true
    boot(opts);advance(1100)
    if not opts.vanilla then assert(W.hook and #W.jobs==0 and W.loops==0,'after the load pass: hook in place, no timer left') end
    return W
end

local function shown(bench,from,to) -- what was painted in the frames of ]from,to]
    local out={}
    for _,h in ipairs(bench.history) do if h.t>from and h.t<=to then out[#out+1]=h end end
    return out
end
local function stall(h) -- the longest time the painted value stayed the same
    local longest,since=0,h[1].t
    for i=2,#h do
        if h[i].v~=h[i-1].v then since=h[i].t else longest=math.max(longest,h[i].t-since) end
    end
    return longest
end
local function moves(h)
    local up,down={},{}
    for i=2,#h do
        local d=h[i].v-h[i-1].v
        if d>0 then up[#up+1]=d elseif d<0 then down[#down+1]={before=h[i-1].v,after=h[i].v,t=h[i].t} end
    end
    return up,down
end
local function median(list) local s={table.unpack(list)};table.sort(s);return s[(#s+1)//2] end
local function highest(list) local m=-math.huge;for _,v in ipairs(list) do m=math.max(m,v) end;return m end
local function truthAt(bench,t) local v;for _,s in ipairs(bench.samples) do if s.t<=t then v=s.v end end;return v end
local function near(a,b,eps) return math.abs(a-b)<=(eps or 1e-6) end

-- 0. the loader check, and what loading does
do
    CancelDelayedAction=nil;package.loaded.craft_ring=nil
    local ok,err=pcall(require,'craft_ring')
    CancelDelayedAction=cancel
    assert(not ok and tostring(err):find('the craft ring needs a UE4SS loader with CancelDelayedAction',1,true),'loading without CancelDelayedAction')
    boot()
    assert(W.delays==1 and #W.jobs==1 and W.loops==0 and not W.hook,'loading: one pass scheduled, no loop, no hook yet')
    advance(1100)
    assert(not W.hook and #W.jobs==0,'the craft info package is not loaded: nothing to hook, nothing left running')
    local bench=newBench(100)
    setRate(bench,0.5);advance(3000)
    assert(bench.writes==0 and W.loops==0,'without the hook the mod does nothing')
    -- the package loads with the first craft info; every creation notice before the hook asks for it again
    W.loaded=true;W.notify(bench.info);W.notify(bench.info)
    advance(96);assert(not W.hook,'hooked before the 100 ms');advance(16);assert(W.hook,'hook missing 100 ms after the first craft info')
    local delays=W.delays
    for _=1,50 do W.notify(bench.info) end
    assert(W.delays==delays and #W.jobs==0,'once hooked, a creation notice costs no timer')
    assert(count('ERROR')==0,W.logs[#W.logs])
    boot({loaded=true});advance(992);assert(not W.hook,'nothing before the load pass, a second after load')
    advance(16);assert(W.hook and #W.jobs==0,'a mod loaded in mid-game hooks at its load pass')
    assert(count('ERROR')==0,W.logs[#W.logs])
end

-- 1. the complaint, in the game alone: the ring jumps at each sample, then waits for the next
local STEP,EVERY,N=0.07,1000,10
local IDLE=6500 -- longer than the 120 steps a ring is kept after its last sample, at any frame rate used here
local function steady(opts)
    ready(opts)
    local bench,t0=newBench(100),W.now
    local values={}
    for i=1,N do values[i]=STEP*i end
    work(bench,100,EVERY,values)
    advance(100+(N-1)*EVERY)
    return bench,shown(bench,W.now-(N-3)*EVERY,W.now),t0 -- from the third sample to the last
end
do
    local _,h=steady({vanilla=true})
    assert(stall(h)>=800,'the fake game must reproduce the jumps: longest wait '..stall(h)..' ms')
end

-- 2. with the mod: an even glide, never ahead of the game, whatever the frame rate and the game's own speed
for _,frame in ipairs({7,16,33}) do
    for _,speed in ipairs({0.5,2,1000}) do
        local why=' (frame '..frame..' ms, game speed '..speed..')'
        local bench,h,t0=steady({frame=frame,speed=speed})
        assert(stall(h)<=150,'the ring waited '..stall(h)..' ms'..why)
        local up,down=moves(h)
        assert(#down==0,'the ring went back'..why)
        assert(highest(up)<=1.6*median(up),'uneven steps: '..highest(up)..' against '..median(up)..why)
        for _,p in ipairs(h) do assert(p.v<=truthAt(bench,p.t)+1e-6,'the ring is ahead of the game'..why) end
        -- a sample and a quarter late, no more: when a sample comes, the ring is nearly on the one before
        for k=4,N do
            local due=t0+100+(k-1)*EVERY
            local before=shown(bench,due-2*frame,due-frame)[1]
            assert(before.v>=STEP*(k-1)-0.40*STEP,'late on sample '..(k-1)..why)
        end
        -- after the first sample of a ring, following it reads nothing from the game
        assert(W.reads==1,'the loop or a sample read the game '..W.reads..' times'..why)
        -- the work stops: the ring ends on the game's value, then the mod has no timer and writes nothing
        advance(1500)
        local arrived=bench.writes
        advance(300);assert(bench.writes==arrived,'a ring that has arrived was written again'..why)
        advance(IDLE-1800)
        assert(bench.store.CurrentValue==f32(STEP*N) and bench.store.TargetValue==f32(STEP*N),'the ring must end on the game\'s value'..why)
        assert(#W.jobs==0 and W.loops==1 and W.cancels==1,'an idle ring must leave no timer'..why)
        local writes=bench.writes
        advance(5000);assert(bench.writes==writes,'writes on an idle ring'..why)
        -- the same value handed again by the game changes nothing and starts nothing
        setRate(bench,STEP*N);advance(1000)
        assert(bench.writes==writes and W.loops==1,'an unchanged idle ring was touched'..why)
        -- the work resumes: one new loop, and a glide again
        setRate(bench,STEP*(N+1));advance(frame)
        assert(W.loops==2 and bench.store.CurrentValue<f32(STEP*(N+1)),'the work resumed: the ring must glide again'..why)
        advance(IDLE)
        assert(bench.store.CurrentValue==f32(STEP*(N+1)) and #W.jobs==0 and W.cancels==2,'second stop'..why)
        assert(count('ERROR')==0,W.logs[#W.logs])
    end
end

-- 3. the game hands the same rate again in mid-glide: the glide is not disturbed
do
    ready()
    local bench=newBench(100)
    for i=1,N do
        at(100+(i-1)*EVERY,function() setRate(bench,STEP*i) end)
        for _,offset in ipairs({250,500,750}) do at(100+(i-1)*EVERY+offset,function() setRate(bench,STEP*i,true) end) end
    end
    advance(100+(N-1)*EVERY)
    local h=shown(bench,W.now-(N-3)*EVERY,W.now)
    local up,down=moves(h)
    assert(#down==0 and highest(up)<=1.6*median(up) and stall(h)<=150,'a repeated sample disturbed the glide')
    for _,p in ipairs(h) do assert(p.v<=truthAt(bench,p.t)+1e-6,'a repeated sample put the ring ahead') end
end

-- 3b. two samples in a row at each work tick (a second source of the same progress): still one even glide
for _,frame in ipairs({7,16,33}) do
    ready({frame=frame})
    local bench=newBench(100)
    for i=1,N do
        at(100+(i-1)*EVERY,function() setRate(bench,STEP*i-0.03) end)
        at(100+(i-1)*EVERY+frame,function() setRate(bench,STEP*i) end)
    end
    advance(100+(N-1)*EVERY)
    local h=shown(bench,W.now-(N-3)*EVERY,W.now-2*frame)
    local up,down=moves(h)
    assert(#down==0 and stall(h)<=150 and highest(up)<=1.6*median(up),'paired samples: uneven glide (frame '..frame..' ms), longest wait '..stall(h)..' ms')
    assert(count('ERROR')==0,W.logs[#W.logs])
end

-- 3c. on a dedicated server the samples are the server's: an uneven pace, slow or quick. Still one glide.
do
    local seed
    local function random() seed=(seed*1103515245+12345)%2147483648;return seed/2147483648 end
    for _,frame in ipairs({7,16,33}) do
        for _,pace in ipairs({250,1000,3000}) do
            local why=' (frame '..frame..' ms, a sample every '..pace..' ms, 20 % earlier or later)'
            seed=12345
            ready({frame=frame})
            local bench,t0=newBench(100),W.now
            local t,v,times=100,0,{}
            while v<0.9 do
                local gap=pace*(0.8+0.4*random())
                t,v=t+gap,v+0.02*gap/pace -- the server gives more work for more time
                local value=v
                times[#times+1]=math.floor(t)
                at(math.floor(t),function() setRate(bench,value) end)
            end
            advance(math.floor(t)+100)
            local h=shown(bench,t0+times[3],t0+times[#times])
            local up,down=moves(h)
            assert(stall(h)<=150,'the ring waited '..stall(h)..' ms for the server'..why)
            assert(#down==0 and highest(up)<=1.6*median(up),'uneven glide'..why)
            for _,p in ipairs(h) do assert(p.v<=truthAt(bench,p.t)+1e-6,'the ring is ahead of the server'..why) end
            advance(pace*2+IDLE)
            assert(bench.store.CurrentValue==f32(v) and #W.jobs==0 and count('ERROR')==0,'after the work'..why)
        end
    end
end

-- 4. one turn per item: the ring finishes its turn, then starts the next from empty
for _,frame in ipairs({16,33}) do
    for _,speed in ipairs({0.5,2,1000}) do
        local why=' (frame '..frame..' ms, game speed '..speed..')'
        -- the game reports the full ring, then the empty one right after
        ready({frame=frame,speed=speed})
        local bench,t0=newBench(100),W.now
        work(bench,100,EVERY,{0.70,0.80,0.90,1.00})
        at(100+3*EVERY+frame,function() setRate(bench,0) end)
        work(bench,100+4*EVERY,EVERY,{0.10,0.20})
        advance(100+7*EVERY)
        local _,down=moves(shown(bench,t0+100+2*EVERY,W.now))
        assert(#down==1 and down[1].before>=0.97 and down[1].after<=0.05,'full then empty: '..#down..' moves back'..why)
        assert(stall(shown(bench,t0+100+2*EVERY,t0+6*EVERY))<=150,'full then empty: the ring waited during the turn'..why)
        assert(bench.store.CurrentValue==f32(0.20),'after the turn'..why)
        -- the game goes straight from near the end to the start of the next item
        ready({frame=frame,speed=speed})
        bench,t0=newBench(100),W.now
        work(bench,100,EVERY,{0.65,0.75,0.85,0.95,0.05,0.15})
        advance(100+7*EVERY)
        _,down=moves(shown(bench,t0+100+2*EVERY,W.now))
        assert(#down==1 and down[1].before>=0.97 and down[1].after<=0.05,'straight to the next item: '..#down..' moves back'..why)
        assert(stall(shown(bench,t0+100+2*EVERY,t0+6*EVERY))<=150,'straight to the next item: the ring waited during the turn'..why)
        assert(bench.store.CurrentValue==f32(0.15),'after the turn'..why)
        -- a second item finished while the first turn is not done yet: still forward only
        ready({frame=frame,speed=speed})
        bench,t0=newBench(100),W.now
        work(bench,100,EVERY,{0.30,0.60,0.90})
        work(bench,100+3*EVERY,300,{0.20,0.50,0.80,0.10})
        advance(100+7*EVERY)
        local h=shown(bench,t0+100+2*EVERY,W.now)
        _,down=moves(h)
        for _,d in ipairs(down) do assert(d.before>=0.9 and d.after<=0.2,'a move back that is not the end of a turn'..why) end
        assert(#down>=1 and #down<=2 and bench.store.CurrentValue==f32(0.10),'fast items'..why)
        assert(count('ERROR')==0,W.logs[#W.logs])
    end
end
do -- what the mod removes: in the game alone the ring unwinds, frame after frame
    ready({vanilla=true})
    local bench,t0=newBench(100),W.now
    work(bench,100,EVERY,{0.65,0.75,0.85,0.95,0.05,0.15})
    advance(100+7*EVERY)
    local _,down=moves(shown(bench,t0+100+2*EVERY,W.now))
    assert(#down>5,'the fake game must reproduce the ring that unwinds')
end
do -- a full ring left idle, then a new batch: empty at once, then a glide
    ready()
    local bench=newBench(100,{shown=1})
    work(bench,100,EVERY,{0,0.10,0.20})
    advance(100+5*EVERY)
    local _,down=moves(shown(bench,0,W.now))
    assert(#down==1 and down[1].before==1 and down[1].after==0,'a new batch on a full ring')
    assert(bench.store.CurrentValue==f32(0.20))
end

-- 5. the work starts over with no item finished (cancelled order): no turn is invented
do
    ready()
    local bench,t0=newBench(100),W.now
    work(bench,100,EVERY,{0.20,0.30,0.40})
    at(2600,function() setRate(bench,0) end)
    advance(2600+IDLE)
    for _,p in ipairs(shown(bench,t0+2600,W.now)) do assert(p.v==0,'a cancelled order must empty the ring at once') end
    for _,p in ipairs(bench.history) do assert(p.v<=f32(0.40),'a turn was invented') end
    assert(#W.jobs==0 and count('ERROR')==0)
end

-- 6. the game already refreshes the ring nearly every frame: its own easing is left alone
do
    local function fast(opts)
        ready(opts)
        local bench=newBench(100)
        for i=1,200 do at(100+i*16,function() setRate(bench,0.002*i) end) end
        advance(100+200*16)
        return bench
    end
    local alone,with=fast({vanilla=true}),fast()
    local writes=with.writes
    assert(writes<=8,'the mod wrote '..writes..' times on a ring the game keeps fluid')
    for i=#with.history-100,#with.history do
        assert(with.history[i].v==alone.history[i].v,'a ring the game keeps fluid must look as in the game alone')
    end
    -- the pace slows down to the work tick: the mod takes the ring again
    work(with,1000,EVERY,{0.47,0.54,0.61,0.68})
    advance(1000+3*EVERY)
    local h=shown(with,W.now-EVERY,W.now)
    assert(with.writes>writes and stall(h)<=150,'the mod must take the ring again when the samples slow down')
end

-- 7. at most eight rings at once; the ninth stays as the game draws it
do
    ready()
    local benches={}
    for i=1,9 do
        benches[i]=newBench(100*i)
        work(benches[i],100+i,EVERY,{0.1,0.2,0.3,0.4})
    end
    advance(100+4*EVERY)
    for i=1,8 do assert(benches[i].writes>0,'ring '..i..' not followed') end
    assert(benches[9].writes==0,'a ninth ring was followed')
    advance(IDLE)
    assert(#W.jobs==0 and count('ERROR')==0)
    -- a place freed by an idle ring serves the next one
    setRate(benches[9],0.5);advance(16)
    assert(benches[9].writes>0,'the ninth ring must be followed once the others are idle')
end

-- 8. objects that die
do
    ready()
    local bench=newBench(100)
    work(bench,100,EVERY,{0.1,0.2,0.3})
    advance(2600)
    local writes=bench.writes
    die(bench);advance(200)
    assert(#W.jobs==0 and bench.writes==writes,'a dead ring must be dropped, and its loop with it')
    -- a sample for a craft info that is already dead
    W.hook({get=function() return bench.info end},{get=function() return 0.9 end})
    assert(W.loops==1,'a dead craft info started a loop')
    -- a new craft info at the address of a dead one, hit while the old ring is still followed
    local old=newBench(700)
    work(old,0,EVERY,{0.1,0.2});advance(1500)
    die(old)
    local new=newBench(700,{shown=0.5})
    setRate(new,0.6);advance(16)
    assert(new.history[#new.history].v>=f32(0.5) and new.history[#new.history].v<f32(0.6),'the new ring must glide from its own value')
    advance(IDLE);assert(new.store.CurrentValue==f32(0.6) and #W.jobs==0)
    -- a craft info whose ring is gone, a rate that is not a number
    local bare=newBench(900);kill(bare.gauge);bare.dead=true
    W.hook({get=function() return bare.info end},{get=function() return 0.3 end})
    W.hook({get=function() return new.info end},{get=function() return 0/0 end})
    assert(#W.jobs==0 and count('ERROR')==0,W.logs[#W.logs])
end

-- 9. an error: said once, and every ring goes back to the game
do
    ready()
    local good,broken=newBench(100),newBench(300,{broken=true})
    work(good,100,EVERY,{0.1,0.2,0.3})
    advance(2400)
    local writes=good.writes
    setRate(broken,0.4)
    assert(count('ERROR craft ring: ')==1,'the error must be logged')
    advance(500)
    assert(good.writes==writes and #W.jobs==0,'after an error every ring is released and the loop ends')
    setRate(broken,0.5);setRate(broken,0.6)
    assert(count('ERROR')==1,'the same error must be said once')
    -- the game still owns the released ring, and the mod follows it again at its next sample
    setRate(good,0.4);advance(IDLE)
    assert(good.store.CurrentValue==f32(0.4) and good.writes>writes and #W.jobs==0)
end
realprint('PASS: craft ring glides between the game\'s samples at any frame rate, a dedicated server\'s uneven pace, never ahead, one turn per item, cancelled orders, fluid rings left alone, eight rings at most, dead objects, idle cost zero, one hook, errors said once.')
