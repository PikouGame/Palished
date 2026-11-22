-- The craft ring over a workbench (WBP_PalCraftInfo: item icon, orange ring, "3/10") follows the work by jumps:
-- the game hands it a new rate only when the work amount is reflected, on its work tick. On a dedicated server
-- the server does the work and the client is sent the amount, at a pace that is the server's and not even.
-- Each new rate is a sample. The ring glides from where it is to the sample, a little longer than the samples
-- were apart, and finishes its turn before it starts the next item. It is never ahead of the game's own value.
-- Only the ring's two display values are written; the work, the items and the count stay the game's.
assert(type(CancelDelayedAction) == "function", "the craft ring needs a UE4SS loader with CancelDelayedAction")
local CLASS = "WBP_PalCraftInfo_C"
local PATH = "/Game/Pal/Blueprint/UI/UserInterface/InGame/CampInfo/WBP_PalCraftInfo." .. CLASS
local HOOK = PATH .. ":SetWorkProgressRate"
local TICK = 33     -- ms between two steps of a moving ring
local FIRST = 8     -- steps of a glide while the pace of the samples is not known yet
local SLACK = 1.25  -- a glide lasts that much longer than the pace: a sample that comes late finds the ring still moving
local LONG = 120    -- steps: longer than any pace; a ring with no new sample for that long goes back to the game
local FAST = 2      -- steps: samples this close are one refresh in several pieces, not a pace
local CLOSE = 3     -- that many close samples in a row: the game keeps the ring fluid, its own easing is left alone
local MOST = 8      -- rings followed at once; any other stays as the game draws it
local REACH = 1.5   -- a falling rate is a finished item when the last sample was within this many rises of the end
local SAME = 0.0005 -- a ring this close to its first sample has nothing to glide over

local rings, count = {}, 0 -- the rings followed, by the address of their craft info
local now, pace = 0, nil   -- steps counted while the loop runs; the last pace measured on any ring
local running, handle, hooked, failure = false, nil, false, nil
local function valid(object) return object and object:IsValid() end

local function position(ring)
    local done = (now - ring.start) / ring.span
    if done >= 1 then return ring.to end
    return ring.from + (ring.to - ring.from) * done
end

local function draw(ring, again)
    local x = position(ring)
    local value = ring.lap and x >= 1 and x - 1 or x -- past the end of a turn, the next item's turn has begun
    if again or value ~= ring.drawn then
        -- Both values equal: the game's own interpolation has nothing left to move, and paints this one.
        local calculator = ring.gauge.GaugeInterpolationCalculator
        calculator.CurrentValue = value
        calculator.TargetValue = value
        ring.drawn = value
    end
end

local function retarget(ring, rate)
    local x, lap = position(ring), false
    if ring.lap then
        if x >= 1 then x = x - 1 else lap = true end -- a turn still to finish stays to finish
    end
    local rise = rate - ring.sample
    if rise > 0 then ring.rise = rise
    elseif ring.sample + ring.rise * REACH >= 1 then lap = true end
    ring.sample = rate
    ring.free = ring.gap ~= nil and ring.gap <= FAST
    if ring.free then x, lap = rate, false
    elseif not lap and rate < x then x = rate end -- started over with no item finished: no turn to complete
    ring.from, ring.to, ring.lap = x, lap and 1 + rate or rate, lap
    ring.start, ring.span = now, math.min(LONG, math.max(1, (ring.gap or pace or FIRST) * SLACK))
    if not ring.free then draw(ring, true) end
end

local function guard(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if ok then return end
        rings, count = {}, 0 -- every ring goes back to the game
        if failure ~= tostring(err) then
            failure = tostring(err)
            print("[Palished] ERROR craft ring: " .. failure .. "\n")
        end
    end
end

local tick = guard(function()
    now = now + 1
    for address, ring in pairs(rings) do
        if not valid(ring.gauge) or now - ring.at > LONG then
            rings[address], count = nil, count - 1
        elseif not ring.free then
            draw(ring)
        end
    end
    -- No ring left: no timer left either.
    if count == 0 and handle ~= nil then
        CancelDelayedAction(handle)
        running, handle = false, nil
    end
end)

-- Runs after the game's own SetWorkProgressRate, which has just written `rate` as the ring's target.
local sample = guard(function(context, rate)
    local info = context:get()
    if type(rate) ~= "number" then rate = rate:get() end
    if not valid(info) or type(rate) ~= "number" or rate ~= rate then return end
    rate = math.max(0, math.min(1, rate))
    local address = info:GetAddress()
    local ring = rings[address]
    if ring and not valid(ring.gauge) then rings[address], count, ring = nil, count - 1, nil end
    if not ring then
        if count >= MOST then return end
        local gauge = info.CircularGauge_Progress
        if not valid(gauge) then return end
        local shown = gauge.GaugeInterpolationCalculator.CurrentValue
        if math.abs(rate - shown) < SAME then return end
        ring = {gauge = gauge, sample = shown, rise = 0, close = 0,
            from = shown, to = shown, lap = false, start = now, span = 1}
        rings[address], count = ring, count + 1
    elseif rate == ring.sample then
        if not ring.free then draw(ring, true) end
        return
    else
        local gap = now - ring.at
        if gap > FAST then
            ring.gap, ring.close = ring.gap and ring.gap > FAST and (ring.gap + gap) / 2 or gap, 0
            pace = ring.gap
        else -- the pace is kept
            ring.close = ring.close + 1
            if ring.close >= CLOSE then ring.gap = gap end
        end
    end
    ring.at = now
    retarget(ring, rate)
    if not running then
        running = true
        handle = LoopInGameThreadWithDelay(TICK, tick)
    end
end)

return function(later)
    local function hook()
        -- Blueprint functions exist only after their package has loaded.
        if hooked or not valid(StaticFindObject(HOOK)) then return end
        RegisterHook(HOOK, sample)
        hooked = true
    end
    NotifyOnNewObject(PATH, function()
        if not hooked then later(100, hook) end
    end)
    -- A mod loaded in the middle of a game finds the function already there (one second after load: see main.lua).
    later(1000, hook)
    print("[Palished] Loaded: smooth craft ring; follows the game's own progress and writes the ring only\n")
end
