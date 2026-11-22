-- Palished: the time left on a workbench's queue, written after the count of its craft panel ("48 /110  0:32").
-- Once a second the mod reads values the game already has on the client: how many crafts are left in the queue,
-- how far the current one is, and how much work a craft needs and gets a second. With the game's own pace the time
-- is a clock that counts down every second; without it, the pace is measured and the time is said in rounder
-- words ("~4 min"). Nothing is asked of the server, and nothing is written but that one text.
assert(type(CancelDelayedAction) == "function", "the craft time needs a UE4SS loader with CancelDelayedAction")
assert(type(os) == "table" and type(os.time) == "function", "the craft time needs os.time from the loader's Lua")
local helpers = require("UEHelpers")
local UI = "/Game/Pal/Blueprint/UI/"
local INDICATOR = UI .. "CovertItemMenu/StatusIndicator/WBP_ConvertItemStatusIndicator.WBP_ConvertItemStatusIndicator_C"
local INFO = UI .. "UserInterface/InGame/CampInfo/WBP_PalCraftInfo.WBP_PalCraftInfo_C"
local PROGRESS = INDICATOR .. ":OnReflectWorkProgress"
local COUNT = INFO .. ":SetProductNum"
local EVERY = 250   -- ms between two looks at the panels that are followed: a clock must not miss a second
local MIN = 6       -- seconds of progress before a pace is believed
local WINDOW = 45   -- seconds of progress a pace is measured over
local STALL = 10    -- seconds without a word from the game: the time is taken off the panel
local STILL = 6     -- seconds the game says the same thing: nothing moves, the time is taken off too
local DOUBT = 3     -- seconds a jump of the queue must last before it is believed
local COAST = 4     -- seconds a clock runs on without news from the game; then it waits
local SLIP = 1.5    -- seconds: a clock keeps its own count until a reading puts it this far off (a reading is known to a second)
local TRUST = 0.2   -- the game's pace is dropped when what it promised is this share off what was measured...
local WAIT = 10     -- ...for this many seconds in a row
local JUMP = 0.5    -- crafts: a reading this far from where the pace puts it is a jump
local LOOSE = 3     -- seconds of progress a reading may be off its line: the clock counts whole seconds, Pals work in strokes
local MOST = 8      -- panels followed at once
local LONGEST = 360000 -- seconds: nothing is shown from a hundred hours up
local GAP = "  "

local panels, count = {}, 0
local running, handle, failure, told = false, nil, nil, false
local hooked = {}

local function valid(object) return object and object:IsValid() end

-- Seconds left, as a few words: steps of 5 s under a minute, then 1, 5, 15 and 30 minutes, then the hour, each
-- step a twelfth of the time or more. `unsure` is the share the measure may be wrong by: the words change only
-- when the time has passed the middle between two steps by more than that, so that they never hop back and forth.
local STEPS = {{57.5, 5}, {570, 60}, {3450, 300}, {10350, 900}, {35100, 1800}, {LONGEST, 3600}}
local function tell(seconds, shown, unsure)
    if seconds >= LONGEST then return nil end
    local step
    for _, range in ipairs(STEPS) do
        if seconds < range[1] then step = range[2] break end
    end
    local value = math.max(1, math.floor(seconds / step + 0.5)) * step
    if shown then
        local middle, margin = (value + shown.value) / 2, seconds * unsure
        if value == shown.value or value > shown.value and seconds < middle + margin
            or value < shown.value and seconds > middle - margin then return shown end
    end
    local text
    if step == 5 then
        text = ("~%d s"):format(value)
    elseif value < 3600 then
        text = ("~%d min"):format(value // 60)
    else
        local minutes = value // 60 % 60
        text = minutes == 0 and ("~%d h"):format(value // 3600) or ("~%d h %02d"):format(value // 3600, minutes)
    end
    return {value = value, text = text}
end

-- A clock, like the game's own for eggs and buildings: 0:32, 4:05, 1:05:32.
local function clock(seconds)
    seconds = math.max(0, math.floor(seconds + 0.5))
    if seconds >= LONGEST then return nil end
    local minutes = seconds // 60 % 60
    if seconds < 3600 then return ("%d:%02d"):format(minutes, seconds % 60) end
    return ("%d:%02d:%02d"):format(seconds // 3600, minutes, seconds % 60)
end

-- The game's own text stays as it is, in its language; ours comes after it. What is ours is known by its shape,
-- not by memory: a time left behind by a failure or by a reload of the scripts is taken off like any other.
local SHAPES = {"~%d+ s", "~%d+ min", "~%d+ h", "~%d+ h %d%d", "%d+:%d%d", "%d+:%d%d:%d%d"}
local function own(text)
    while true do
        local game
        for _, shape in ipairs(SHAPES) do
            game = text:match("^(.-)" .. GAP .. shape .. "$")
            if game then break end
        end
        if not game then return text end
        text = game
    end
end
local function paint(panel)
    local label = panel.info.Text_MaxItemNum
    if not valid(label) then return end
    local now = label:GetText():ToString()
    local game = own(now)
    local wanted = panel.words and game ~= "" and game .. GAP .. panel.words or game
    if wanted ~= now then label:SetText(helpers.GetKismetTextLibrary():Conv_StringToText(wanted)) end
end

-- What a panel says at second t: its clock, which runs on a few seconds without news and then waits, or its words.
local function words(panel, t)
    if panel.till then return clock(panel.till - math.min(t, panel.moved + COAST)) end
    return panel.shown and panel.shown.text
end

-- Seconds a craft takes at the pace of the moment, from the game's own fields: the work a craft needs over the work
-- it gets a second. nil when the fields are not there; false when they say that nobody works.
local function craft(work)
    local seconds
    pcall(function()
        local need, speed = work.RequiredWorkAmount, work.ReplicatedWorkAmountBySec
        if type(need) == "number" and type(speed) == "number" and need > 0 then seconds = speed > 0 and need / speed end
    end)
    return seconds
end

-- Crafts left in the queue, the one in progress included; nil when there is no end to wait for.
local function queue(model)
    local crafts = model:GetRemainCreateNum()
    if type(crafts) ~= "number" or crafts <= 0 or model:IsProductNumInfinite(crafts) then return nil end
    return crafts
end

-- The pace, in crafts a second, over the readings kept, and the share it may be wrong by: the clock counts whole
-- seconds, so each end of the measure is known to a second. A measure whose middle is off its line has a pace that
-- changed on the way (a Pal came or left) or a wrong first reading: its oldest reading goes, until the rest agrees.
local function pace(points)
    while true do
        local first, last = points[1], points[#points]
        local span = last.t - first.t
        if span < MIN or first.left <= last.left then return nil end
        local speed = (first.left - last.left) / span
        local middle = points[(#points + 1) // 2]
        if math.abs(first.left - speed * (middle.t - first.t) - middle.left) <= speed * LOOSE then return speed, 1 / span end
        table.remove(points, 1)
    end
end

-- Seconds left for the craft in progress, as the game itself predicts them: the function behind its own clocks
-- for eggs and buildings. nil when it cannot be asked. (Below zero is its way of having nothing to say.)
local function predicted(work)
    local seconds
    pcall(function()
        local answer = work:GetRemainWorkPredicateTime()
        if type(answer) == "number" then seconds = answer end
    end)
    return seconds
end

local function restart(panel, left, t) -- the pace is measured again, from this reading if there is one
    panel.points, panel.pace, panel.doubt = left and {{t = t, left = left, due = 0}} or {}, nil, nil
end

local function say(panel, t) -- the label follows what the panel has to say
    local now = words(panel, t)
    if now ~= panel.words then
        panel.words = now
        paint(panel)
    end
end

local function guard(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if ok then return end
        panels, count = {}, 0 -- every panel goes back to the game
        if failure ~= tostring(err) then
            failure = tostring(err)
            print("[Palished] ERROR craft time: " .. failure .. "\n")
        end
    end
end

local tick = guard(function()
    local t = os.time()
    for address, panel in pairs(panels) do
        if not valid(panel.info) then
            panels[address], count = nil, count - 1
        elseif t - panel.at > STALL or t < panel.at then
            panel.shown, panel.till = nil, nil
            say(panel, t)
            panels[address], count = nil, count - 1
        elseif panel.till then
            say(panel, t)
        end
    end
    -- No panel left: no timer left either.
    if count == 0 and handle ~= nil then
        CancelDelayedAction(handle)
        running, handle = false, nil
    end
end)

-- Once a second for each panel: the reading, the pace, and what the panel says.
local function measure(panel, model, work, t)
    local rate = work:GetProgressRate()
    if type(rate) ~= "number" or rate ~= rate then return end
    rate = math.max(0, math.min(1, rate))
    local crafts = queue(model)
    local left = crafts and crafts - rate
    local each = craft(work)            -- seconds a craft, as the game says; false: nobody works
    local game = each and 1 / each      -- the same as a pace, in crafts a second
    local known = game or panel.pace
    local points = panel.points
    local last = points[#points]
    local still = false
    if left and left == panel.read then
        if t - panel.moved < STILL then return end -- nothing new: the panel keeps what it says
        restart(panel, left, t)
        still = true
    elseif not left or not last then
        panel.read, panel.moved = left, t
        restart(panel, left, t)
    else
        panel.read, panel.moved = left, t
        -- The queue and the progress do not always change in the same instant, and the player can change the
        -- queue: a reading that is not where the pace puts it waits before it is believed.
        local expected = last.left - (known or 0) * (t - last.t)
        local off = left - expected
        local slack = math.max(JUMP, (known or 0) * LOOSE)
        local fine = off <= slack and (not known or -off <= slack)
        if fine then
            panel.doubt = nil
            -- due: the crafts the game's pace has promised since the measure began, to hold against those made
            points[#points + 1] = {t = t, left = left, due = last.due + (game or 0) * (t - last.t)}
            while #points > 2 and t - points[2].t >= WINDOW do table.remove(points, 1) end
        else
            panel.doubt = panel.doubt or t
            if t - panel.doubt >= DOUBT then restart(panel, left, t) else left = math.max(0, expected) end
        end
    end
    local unsure
    if #panel.points > 0 then panel.pace, unsure = pace(panel.points) else panel.pace = nil end
    -- The game's pace makes a clock, unless what is measured says that this pace is not the real one.
    local made, due = 0, 0
    if game and panel.pace then
        local first, newest = panel.points[1], panel.points[#panel.points]
        made, due = first.left - newest.left, newest.due - first.due
    end
    if math.abs(made - due) > made * math.max(TRUST, 2 * (unsure or 0)) then
        panel.odd = panel.odd or t
        if t - panel.odd >= WAIT then game = nil end
    else
        panel.odd = nil
    end
    if still or not left or each == false then
        panel.till, panel.shown = nil, nil
    elseif game then
        -- The whole queue: the craft in progress as the game predicts it, when it does and its answer is the
        -- same story as the progress (to two seconds or a quarter), then the crafts after it at the game's pace.
        local after = math.max(0, math.ceil(left) - 1)
        local now, own = (left - after) * each, predicted(work)
        if own and math.abs(own - now) <= math.max(2, now / 4) then now = own end
        local till = t + now + after * each
        if panel.till and math.abs(till - panel.till) < SLIP then till = panel.till end
        panel.till, panel.shown = till, nil
    else
        panel.till = nil
        panel.shown = panel.pace and tell(left / panel.pace, panel.shown, unsure) or nil
    end
    panel.words = words(panel, t)
    paint(panel) -- at every reading, changed or not: a time left on the label by older scripts goes the same way

    if panel.pace and not told then
        told = true
        -- Said once, to compare the measure with what the game itself says: its fields, and its own prediction.
        local own = predicted(work)
        print(("[Palished] Craft time: first pace measured, %.1f s per craft (the game's own fields say %s; "
            .. "for the craft in progress the game predicts %s, the measure %.0f s)\n")
            :format(1 / panel.pace, each and ("%.1f s"):format(each) or "nothing",
                own and ("%d s"):format(own) or "nothing", (1 - rate) / panel.pace))
    end
end

-- Runs after the game's own OnReflectWorkProgress, which has just sent the progress to the panel.
local sample = guard(function(context, progress)
    local indicator, work = context:get(), progress and progress:get()
    if not valid(indicator) or not valid(work) then return end
    local info = indicator.WBP_PalCraftInfo
    if not valid(info) then return end
    local address, t = info:GetAddress(), os.time()
    local panel = panels[address]
    if panel and not valid(panel.info) then panels[address], count, panel = nil, count - 1, nil end
    if not panel then
        if count >= MOST then return end
        panel = {}
        restart(panel)
        panels[address], count = panel, count + 1
    end
    panel.info, panel.at = info, t
    if panel.second ~= t then
        panel.second = t
        local model = indicator.Model
        if valid(model) then
            panel.model = model
            measure(panel, model, work, t)
        end
    end
    if not running then
        running = true
        handle = LoopInGameThreadWithDelay(EVERY, tick)
    end
end)

-- Runs after the game's own SetProductNum, which has just written the count again, without our words.
local rewritten = guard(function(context)
    local info = context:get()
    if not valid(info) then return end
    local panel = panels[info:GetAddress()]
    if not panel then return end
    panel.info = info
    if not valid(panel.model) or not queue(panel.model) then panel.shown, panel.till, panel.words = nil, nil, nil end
    paint(panel)
end)

return function(later)
    local function hook()
        -- Blueprint functions exist only after their package has loaded.
        for path, fn in pairs({[PROGRESS] = sample, [COUNT] = rewritten}) do
            if not hooked[path] and valid(StaticFindObject(path)) then
                RegisterHook(path, fn)
                hooked[path] = true
            end
        end
    end
    NotifyOnNewObject(INDICATOR, function()
        if not (hooked[PROGRESS] and hooked[COUNT]) then later(100, hook) end
    end)
    -- A mod loaded in the middle of a game finds the functions already there (one second after load: see main.lua).
    later(1000, hook)
    print("[Palished] Loaded: craft time; reads the game's own progress and pace and writes one text only\n")
end
