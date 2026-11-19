-- The tick cost (plugin/tick_cost.lua) on a scripted fake clock: the riding line, the Mount line, the early riding
-- line, clocks that fail, a long session, line lengths and what a riding tick allocates. CONSTRUCTED: every tick here
-- is scripted (the Entry's phase as its step begins, the lifecycle changes it logs, and how long each section takes);
-- Test/tick_cost_chain_tests.lua runs it with the real Entry, Core and Spawn.
local TickCost=require("./tick_cost")
local T={}
local LEGEND="sections entry/parked/y/score/help/rest"
-- A fake clock, the log, and one tick as main.lua runs it: begin, the Entry's step (its phase, then what it logs),
-- lap 1 to lap 5, finish. costs are the six sections' ms; the next tick begins frame ms after this one began.
local function harness(options)
    options=options or {}
    local h={now=options.start or 1000,lines={},frame=options.frame or 16}
    h.R={log=function(line) h.lines[#h.lines+1]=line end,time={now=function() return h.now end}}
    if options.no_time then h.R.time=nil end
    h.tc=TickCost.new(h.R,options.clock)
    function h.tick(phase,costs,life,during)
        local start=h.now
        h.tc:begin();h.tc:began(phase)
        h.now+=costs[1]
        if during then during(h,start) end
        if life then h.tc:lifecycle(life[1],life[2]) end
        h.tc:lap(1)
        for i=2,5 do h.now+=costs[i];h.tc:lap(i) end
        h.now+=costs[6];h.tc:finish()
        h.now=start+h.frame
    end
    function h.ticks(n,phase,costs) for _=1,n do h.tick(phase,costs) end end
    return h
end
local LIGHT={1,0,0,0,0,0}
-- A quick Mount to riding: no step-off, each stage one tick.
local function quick_mount(h,costs)
    costs=costs or LIGHT
    h.tick("preparing",costs,{"preparing","done"})
    h.tick("preparing",costs,{"surveying","done"})
    h.tick("surveying",costs,{"awaiting_mount","done"})
    h.tick("awaiting_mount",costs,{"mounting","done"})
    h.tick("mounting",costs,{"mounting","armed"})
    h.tick("mounting",costs,{"mounting","capturing"})
    h.tick("mounting",costs,{"mounting","spawning"})
    h.tick("mounting",costs,{"riding","following"})
end
local function count(lines,prefix)
    local n=0
    for _,line in ipairs(lines) do if string.sub(line,1,#prefix)==prefix then n+=1 end end
    return n
end
function T.run()
    local cases,assertions=0,0
    local function check(ok,why) assertions+=1;assert(ok,why) end
    local function case(name,fn) cases+=1;local ok,why=pcall(fn);assert(ok,name..": "..tostring(why)) end
    local function same(a,b,what) check(a==b,what..":\n  got  "..tostring(a).."\n  want "..tostring(b)) end

    case("a ride's end line: ticks, mean, longest, each section and the worst 1 s window",function()
        local h=harness()
        quick_mount(h)
        local before=#h.lines
        same(count(h.lines,"[BMX] Mount 1 rode;"),1,"the Mount's line is written as riding begins")
        -- 200 riding ticks and the tick that sees the ride end. Window 2 (ticks 65 to 127) costs 4 ms a tick, the rest 3.
        local base={2,.25,.125,.5,.125,0}
        local heavy={3,.25,.125,.5,.125,0}
        for i=1,200 do h.tick("riding",i>=65 and i<=127 and heavy or base) end
        same(#h.lines,before,"no line while riding")
        h.tick("riding",base,{"stopped","stopping"})
        same(#h.lines,before+1,"one line as the ride ends")
        same(h.lines[#h.lines],"[BMX] Tick cost, ride 1 ended (entry=stopped; "..LEGEND.."): riding 201 ticks, mean 3.313 ms,"
            .." longest 4.000 ms, worst 1 s 4.000 ms of 3, sections 2.313/0.250/0.125/0.500/0.125/0.000 ms","riding line")
        h.ticks(5,"returning",LIGHT)
        same(#h.lines,before+1,"nothing more after the ride")
    end)

    case("the tick that closes a 1 s window is counted in it, as the SDK counts it",function()
        local h=harness()
        quick_mount(h)
        -- Riding tick 64 begins 1008 ms after tick 1 and closes the first window. Alone it costs 67 ms.
        for i=1,130 do h.tick("riding",i==64 and {67,0,0,0,0,0} or {3,0,0,0,0,0}) end
        h.tick("riding",{3,0,0,0,0,0},{"fallen","stopping"})
        local line=h.lines[#h.lines]
        check(string.find(line,"worst 1 s 4.000 ms of 2",1,true)~=nil,"window 1 is (63 x 3 + 67) / 64 = 4.000: "..line)
        check(string.find(line,"longest 67.000 ms",1,true)~=nil and string.find(line,"131 ticks",1,true)~=nil,line)
        check(string.find(line,"ride 1 ended (entry=fallen;",1,true)~=nil,line)
    end)

    case("a tick that begins exactly 1000 ms after its window began closes it",function()
        local h=harness({frame=10})
        quick_mount(h)
        -- Riding tick 101 begins 1000 ms after tick 1: it closes window 1 (ticks 1 to 101), alone costing 102 ms.
        for i=1,150 do h.tick("riding",i==101 and {102,0,0,0,0,0} or {1,0,0,0,0,0}) end
        h.tick("riding",{1,0,0,0,0,0},{"stopped","stopping"})
        local line=h.lines[#h.lines]
        check(string.find(line,"worst 1 s 2.000 ms of 1,",1,true)~=nil,"(100 + 102) / 101 = 2.000: "..line)
    end)

    case("a stage entered again starts its windows afresh: a part window left behind is not counted",function()
        local h=harness()
        quick_mount(h)
        h.ticks(5,"riding",LIGHT)
        h.tick("riding",LIGHT,{"fallen","stopping"})
        -- The rider lies 70 ticks (rest), the Return takes 70 (returning), then 70 more on the board (rest).
        h.ticks(70,"fallen",{3,0,0,0,0,0})
        h.ticks(70,"returning",LIGHT)
        h.ticks(70,"skateboard",{3,0,0,0,0,0})
        quick_mount(h)
        local line=h.lines[#h.lines]
        -- Each rest stint closes one window at its 64th tick; the six ticks after it in the first stint are dropped.
        check(string.find(line,"| rest 140 ticks, mean 3.000 ms, longest 3.000 ms, worst 1 s 3.000 ms of 2,",1,true)~=nil,line)
    end)

    case("the tick on which the stage changes belongs to the stage it began in",function()
        local h=harness()
        h.ticks(3,"skateboard",{.5,0,0,0,0,0})
        -- The Mount's first tick began in preparing: a mounting tick. The tick that logged riding began mounting.
        quick_mount(h,{2,0,0,0,0,0})
        local mount=h.lines[#h.lines]
        check(string.find(mount,"mounting 8 ticks, mean 2.000 ms",1,true)~=nil,"eight mounting ticks: "..mount)
        check(string.find(mount,"rest 3 ticks, mean 0.500 ms",1,true)~=nil,"three rest ticks: "..mount)
        -- The first riding tick is the one after riding was logged; the tick that sees the end began riding.
        h.tick("riding",{5,0,0,0,0,0})
        h.tick("riding",{1,0,0,0,0,0},{"stopped","stopping"})
        h.tick("stopped",{7,0,0,0,0,0})
        local ride=h.lines[#h.lines]
        check(string.find(ride,"riding 2 ticks, mean 3.000 ms, longest 5.000 ms",1,true)~=nil,ride)
        -- The stopped tick counts as rest, so the next Mount line shows it.
        quick_mount(h,LIGHT)
        local second=h.lines[#h.lines]
        check(string.find(second,"Mount 2 rode;",1,true)~=nil and string.find(second,"rest 1 ticks, mean 7.000 ms",1,true)~=nil,second)
    end)

    case("a Mount's line: each stage's ms and ticks with a step-off, the survey-to-Spawn window and the stage numbers",function()
        local h=harness({start=5000})
        h.ticks(10,"skateboard",{.5,0,0,0,0,0})
        local function at(i) return 5000+16*(10+i-1) end
        h.tick("stepping_off",LIGHT,{"stepping_off","done"})
        h.ticks(9,"stepping_off",LIGHT)
        h.tick("stepping_off",LIGHT,{"preparing","done"})
        h.tick("preparing",LIGHT,{"surveying","done"},function(x) x.tc:survey_read(at(12)+.5) end)
        h.ticks(5,"surveying",LIGHT)
        h.tick("surveying",LIGHT,{"awaiting_mount","done"})
        h.tick("awaiting_mount",LIGHT,{"mounting","done"})
        h.tick("mounting",LIGHT,{"mounting","startup"})
        h.tick("mounting",LIGHT,{"mounting","armed"})
        h.ticks(38,"mounting",LIGHT)
        h.tick("mounting",LIGHT,{"mounting","capturing"})
        h.tick("mounting",LIGHT)
        h.tick("mounting",LIGHT,{"mounting","spawning"},function(x) x.tc:rider_checked(at(62)+.5) end)
        for i=63,69 do h.tick("mounting",LIGHT,nil,i==69 and function(x) x.tc:rider_checked(at(69)+.5) end or nil) end
        same(#h.lines,0,"nothing before the Mount ends")
        h.tick("mounting",LIGHT,{"riding","following"})
        same(#h.lines,1,"one line")
        same(h.lines[1],"[BMX] Mount 1 rode; ms/ticks from its first line: step-off 160/10, preparing 16/1, survey 96/6,"
            .." wait for Mount 16/1, startup 32/2, Core armed 624/39, capturing 32/2, spawning 128/8; total 1104/69;"
            .." survey's rider read to Spawn's last rider check 912 ms. Tick cost ("..LEGEND.."): mounting 70 ticks,"
            .." mean 1.000 ms, longest 1.000 ms, worst 1 s 1.000 ms of 1, sections 1.000/0.000/0.000/0.000/0.000/0.000 ms"
            .." | since the last Mount line: returning 0 ticks | rest 10 ticks, mean 0.500 ms, longest 0.500 ms, worst 1 s"
            .." none complete, sections 0.500/0.000/0.000/0.000/0.000/0.000 ms","Mount line")
    end)

    case("a first Mount with no step-off and a long startup",function()
        local h=harness()
        h.tick("preparing",LIGHT,{"preparing","idle"})
        h.ticks(5,"preparing",LIGHT)
        h.tick("preparing",LIGHT,{"surveying","idle"})
        h.tick("surveying",LIGHT,{"awaiting_mount","idle"})
        h.tick("awaiting_mount",LIGHT,{"mounting","idle"})
        h.tick("mounting",LIGHT,{"mounting","startup"})
        h.ticks(26,"mounting",LIGHT)
        h.tick("mounting",LIGHT,{"mounting","armed"})
        h.tick("mounting",LIGHT,{"mounting","capturing"})
        h.tick("mounting",LIGHT,{"mounting","spawning"})
        h.tick("mounting",LIGHT,{"riding","following"})
        local line=h.lines[1]
        -- Core's phase idle on the Entry's mounting line is already startup: the facade is loading.
        check(string.find(line,"step-off -, preparing 96/6, survey 16/1, wait for Mount 16/1, startup 448/28, Core armed 16/1,"
            .." capturing 16/1, spawning 16/1; total 624/39;",1,true)~=nil,line)
        check(string.find(line,"last rider check not reached.",1,true)~=nil,"no survey or Spawn read reported: "..line)
    end)

    case("a Mount that stops before riding, and a Mount refused at the press",function()
        local h=harness()
        h.tick("preparing",LIGHT,{"preparing","done"})
        h.tick("preparing",LIGHT,{"surveying","done"},function(x) x.tc:survey_read(x.now) end)
        h.tick("surveying",LIGHT,{"preflight_refused","done"})
        same(#h.lines,1,"a stop ends the Mount")
        check(string.find(h.lines[1],"[BMX] Mount 1 stopped (entry=preflight_refused); ms/ticks from its first line: step-off -,"
            .." preparing 16/1, survey 16/1, wait for Mount -, startup -, Core armed -, capturing -, spawning -; total 32/2;"
            .." survey's rider read to Spawn's last rider check no Spawn check.",1,true)~=nil,h.lines[1])
        -- A press the Entry refuses never logs a Mount phase: no line.
        h.ticks(3,"preflight_refused",LIGHT)
        h.tick("preflight_refused",LIGHT,{"skateboard","done"})
        h.ticks(3,"skateboard",LIGHT)
        same(#h.lines,1,"a refused press writes nothing")
        -- A Mount that Core stops while armed, the rider going back to the board.
        h.tick("preparing",LIGHT,{"preparing","done"})
        h.tick("preparing",LIGHT,{"mounting","armed"})
        h.tick("mounting",LIGHT,{"stopped","done"})
        same(#h.lines,2,"one line for the second Mount")
        check(string.find(h.lines[2],"[BMX] Mount 2 stopped (entry=stopped);",1,true)~=nil
            and string.find(h.lines[2],"Core armed 16/1",1,true)~=nil,h.lines[2])
        check(string.find(h.lines[2],"rest 7 ticks",1,true)~=nil,"the rest since the first Mount's line: "..h.lines[2])
    end)

    case("a Mount stopped and pressed again within one tick is two Mounts",function()
        local h=harness()
        h.tick("preparing",LIGHT,{"preparing","done"})
        h.tick("surveying",LIGHT,{"preflight_refused","done"})
        -- The Y button's step pressed again after that step: the next tick begins preparing, as the last one ended mounting.
        h.tick("preparing",LIGHT,{"preparing","done"})
        h.tick("preparing",LIGHT,{"surveying","done"})
        h.tick("surveying",LIGHT,{"preflight_refused","done"})
        same(#h.lines,2,"two lines")
        check(string.find(h.lines[2],"Mount 2 stopped",1,true)~=nil and string.find(h.lines[2],"total 32/2",1,true)~=nil,h.lines[2])
    end)

    case("returning ticks are reported in the next Mount line",function()
        local h=harness()
        quick_mount(h)
        h.ticks(10,"riding",LIGHT)
        h.tick("riding",LIGHT,{"returning","stopping"})
        h.ticks(20,"returning",{2,0,0,0,0,0})
        h.tick("returning",{2,0,0,0,0,0},{"skateboard","done"})
        h.ticks(4,"skateboard",{.25,0,0,0,0,0})
        quick_mount(h)
        local line=h.lines[#h.lines]
        check(string.find(line,"returning 21 ticks, mean 2.000 ms",1,true)~=nil and string.find(line,"rest 4 ticks, mean 0.250 ms",1,true)~=nil,line)
    end)

    case("a clock that is missing, raises, goes backwards or is not a number costs only the numbers",function()
        for _,kind in {"missing","raises","nan","backwards","huge"} do
            local h
            if kind=="missing" then h=harness({no_time=true})
            elseif kind=="raises" then h=harness({clock=function() error("constructed clock fault") end})
            elseif kind=="nan" then h=harness({clock=function() return 0/0 end})
            elseif kind=="huge" then h=harness({clock=function() return math.huge end})
            else
                -- Every read of a tick goes back 1 ms: no tick can be measured.
                local value=1e6
                h=harness({clock=function() value-=1;return value end})
            end
            local ok,why=pcall(function()
                quick_mount(h)
                h.ticks(100,"riding",LIGHT)
                h.tick("riding",LIGHT,{"stopped","stopping"})
                h.tc:unload()
            end)
            check(ok,kind..": no error into the tick: "..tostring(why))
            same(#h.lines,2,kind..": the two lines are still written")
            check(string.find(h.lines[1],"total ?/7;",1,true)~=nil and string.find(h.lines[1],"mounting 8 ticks, unmeasured",1,true)~=nil,
                kind..": "..h.lines[1])
            same(h.lines[2],"[BMX] Tick cost, ride 1 ended (entry=stopped; "..LEGEND.."): riding 101 ticks, unmeasured",kind)
        end
        -- One tick read backwards in a ride: that tick alone is left out.
        local h=harness()
        quick_mount(h)
        h.ticks(10,"riding",{2,0,0,0,0,0})
        h.tick("riding",{2,0,0,0,0,0},nil,function(x) x.now-=5 end)
        h.ticks(9,"riding",{2,0,0,0,0,0})
        h.tick("riding",{2,0,0,0,0,0},{"stopped","stopping"})
        check(string.find(h.lines[#h.lines],"riding 21 ticks (20 measured), mean 2.000 ms",1,true)~=nil,h.lines[#h.lines])
    end)

    case("a clock that goes back past the last tick's first read, or stands still, leaves out what it spans, never a wrong number",function()
        -- Back an hour between two ticks of Core's armed: that stage, the Mount's total and the survey-to-Spawn
        -- window span the jump and are unmeasured; the stages after it are measured afresh.
        local h=harness({start=1e7})
        h.tick("preparing",LIGHT,{"preparing","done"})
        h.tick("preparing",LIGHT,{"surveying","done"},function(x) x.tc:survey_read(x.now) end)
        h.tick("surveying",LIGHT,{"awaiting_mount","done"})
        h.tick("awaiting_mount",LIGHT,{"mounting","startup"})
        h.tick("mounting",LIGHT,{"mounting","armed"})
        for i=1,40 do h.tick("mounting",LIGHT);if i==20 then h.now-=3.6e6 end end
        h.tick("mounting",LIGHT,{"mounting","capturing"})
        h.tick("mounting",LIGHT,{"mounting","spawning"},function(x) x.tc:rider_checked(x.now) end)
        h.ticks(6,"mounting",LIGHT)
        h.tick("mounting",LIGHT,{"riding","following"})
        local line=h.lines[1]
        check(string.find(line,"startup 16/1, Core armed ?/41, capturing 16/1, spawning 112/7; total ?/53;",1,true)~=nil,line)
        check(string.find(line,"last rider check unmeasured.",1,true)~=nil,line)
        check(string.find(line,"mounting 54 ticks (53 measured)",1,true)~=nil,line)
        check(string.find(line," %-%d")==nil,"no negative number: "..line)
        -- Back an hour in a ride at riding tick 100: that tick is left out, the window it broke is not counted, and
        -- windows close again after it. 99 ticks before it close one window; 500 after it close seven.
        for i=1,600 do h.tick("riding",{2,0,0,0,0,0});if i==99 then h.now-=3.6e6 end end
        h.tick("riding",{2,0,0,0,0,0},{"stopped","stopping"})
        same(h.lines[2],"[BMX] Tick cost, ride 1 ended (entry=stopped; "..LEGEND.."): riding 601 ticks (600 measured), mean 2.000 ms,"
            .." longest 2.000 ms, worst 1 s 2.000 ms of 8, sections 2.000/0.000/0.000/0.000/0.000/0.000 ms","riding line across the jump")
        -- A clock that stands still for 1000 ticks: a tick that begins no later than the one before is unmeasured, so
        -- only the first frozen tick (whose reads all agree: 0 ms) is counted, and no frozen tick dates a stage.
        local frozen=nil
        local f
        f=harness({clock=function() return frozen or f.now end})
        quick_mount(f)
        for i=1,1100 do
            if i==20 then frozen=f.now end
            if i==1020 then frozen=nil end
            f.tick("riding",{2,0,0,0,0,0})
        end
        f.tick("riding",{2,0,0,0,0,0},{"stopped","stopping"})
        check(string.find(f.lines[2],"riding 1101 ticks (102 measured)",1,true)~=nil,f.lines[2])
        local still=nil
        local m
        m=harness({clock=function() return still or m.now end})
        m.tick("preparing",LIGHT,{"preparing","done"})
        m.tick("preparing",LIGHT,{"mounting","armed"})
        still=m.now
        m.ticks(40,"mounting",LIGHT)
        m.tick("mounting",LIGHT,{"mounting","capturing"})
        still=nil
        m.tick("mounting",LIGHT,{"mounting","spawning"})
        m.tick("mounting",LIGHT,{"riding","following"})
        check(string.find(m.lines[1],"Core armed ?/41, capturing ?/1, spawning 16/1; total ?/44;",1,true)~=nil,m.lines[1])
    end)

    case("a long session: the sums stay finite and exact",function()
        -- A clock that has run for 30 years (about 9.5e11 ms) and 2,000,000 riding ticks of 2.75 ms. 2.75 and the 16 ms
        -- frames are whole multiples of 2^-2, so each difference and each sum is exact in a double while it stays under
        -- 2^51 (about 2.25e15): this ride sums to 5.5e6 ms. A tick's own reads differ by at most 16 ms near 9.5e11, where
        -- a double's step is 2^-13 ms, so no reading rounds either.
        local h=harness({start=9.5e11})
        quick_mount(h)
        for _=1,2000000 do h.tick("riding",{2.5,.25,0,0,0,0}) end
        h.tick("riding",{2.5,.25,0,0,0,0},{"stopped","stopping"})
        local line=h.lines[#h.lines]
        check(string.find(line,"riding 2000001 ticks, mean 2.750 ms, longest 2.750 ms, worst 1 s 2.750 ms of 31746,"
            .." sections 2.500/0.250/0.000/0.000/0.000/0.000 ms",1,true)~=nil,line)
    end)

    case("a quiet ride on a fast clock writes nothing until it ends",function()
        local h=harness()
        quick_mount(h)
        local before=#h.lines
        for _=1,10000 do h.tick("riding",{3.5,.125,.0625,.0625,0,0}) end
        same(#h.lines,before,"no line in 10,000 riding ticks at 3.75 ms")
        h.tick("riding",LIGHT,{"returning","stopping"})
        same(#h.lines,before+1,"one at the end")
    end)

    case("a ride over EARLY_MS speaks during the ride, at most once every 10 s",function()
        local h=harness()
        quick_mount(h)
        local before=#h.lines
        -- 6 ms a tick for 12 s: every window's mean is 6.0, so each is the worst so far (equal), and the line comes at
        -- the first window's close (riding tick 64) and at the first close 10 s after that (window 11, tick 694).
        for i=1,760 do
            h.tick("riding",{6,0,0,0,0,0})
            if i==63 then same(#h.lines,before,"nothing before a window closes") end
            if i==64 then same(#h.lines,before+1,"the first window's close speaks") end
            if i==693 then same(#h.lines,before+1,"nothing within 10 s") end
            if i==694 then same(#h.lines,before+2,"again 10 s on") end
        end
        same(h.lines[before+1],"[BMX] Tick cost, ride 1 so far: a 1 s window's mean 6.000 ms is the worst of this ride and"
            .." over 4.5 ms ("..LEGEND.."): riding 64 ticks, mean 6.000 ms, longest 6.000 ms, worst 1 s 6.000 ms of 1,"
            .." sections 6.000/0.000/0.000/0.000/0.000/0.000 ms","early line")
        -- A window that is not the worst so far says nothing, even past 10 s.
        local h2=harness()
        quick_mount(h2)
        local b2=#h2.lines
        for i=1,64 do h2.tick("riding",{8,0,0,0,0,0}) end
        same(#h2.lines,b2+1,"first window speaks")
        for i=65,64+63*12 do h2.tick("riding",{5,0,0,0,0,0}) end
        same(#h2.lines,b2+1,"later windows of 5 ms are over 4.5 but not the worst: no line")
        -- Under the level a window never speaks.
        local h3=harness()
        quick_mount(h3)
        local b3=#h3.lines
        for _=1,700 do h3.tick("riding",{4.5,0,0,0,0,0}) end
        same(#h3.lines,b3,"4.5 ms is not over 4.5 ms")
    end)

    case("the mod's unload ends a ride and a Mount in their lines",function()
        local h=harness()
        quick_mount(h)
        h.ticks(5,"riding",LIGHT)
        h.tc:unload()
        same(h.lines[#h.lines],"[BMX] Tick cost, ride 1 ended (unloaded; "..LEGEND.."): riding 5 ticks, mean 1.000 ms,"
            .." longest 1.000 ms, worst 1 s none complete, sections 1.000/0.000/0.000/0.000/0.000/0.000 ms","riding line at unload")
        local m=harness()
        m.tick("preparing",LIGHT,{"preparing","done"})
        m.tick("preparing",LIGHT,{"surveying","done"})
        m.tc:unload()
        check(#m.lines==1 and string.find(m.lines[1],"Mount 1 stopped (entry=unloaded);",1,true)~=nil
            and string.find(m.lines[1],"survey 16/0",1,false)==nil,tostring(m.lines[1]))
        m.tc:unload()
        same(#m.lines,1,"a second unload writes nothing")
    end)

    case("line lengths are bounded",function()
        -- Every number a line can carry at its widest: a clock 2e9 ms apart between reads.
        local h=harness({frame=4e10})
        local huge={2e9,2e9,2e9,2e9,2e9,2e9}
        h.tick("stepping_off",huge,{"stepping_off","done"})
        h.tick("stepping_off",huge,{"preparing","done"})
        h.tick("preparing",huge,{"surveying","done"},function(x) x.tc:survey_read(1) end)
        h.tick("surveying",huge,{"awaiting_mount","done"})
        h.tick("awaiting_mount",huge,{"mounting","startup"})
        h.tick("mounting",huge,{"mounting","armed"})
        h.tick("mounting",huge,{"mounting","capturing"})
        h.tick("mounting",huge,{"mounting","spawning"},function(x) x.tc:rider_checked(3e12) end)
        h.tick("mounting",huge,{"riding","following"})
        for _=1,3 do h.tick("riding",huge) end
        h.tick("riding",huge,{"stopped","stopping"})
        check(#h.lines>=2,"lines written")
        for _,line in ipairs(h.lines) do
            check(#line<=TickCost.MAX_LINE,"at most "..TickCost.MAX_LINE.." characters: "..#line)
            check(string.find(line,"\n",1,true)==nil,"one line")
        end
        check(string.find(h.lines[1],">999999999",1,true)~=nil,"wide numbers are capped: "..h.lines[1])
        -- A phase name far longer than any the Entry has: the line is cut at MAX_LINE.
        local c=harness()
        c.tick("preparing",LIGHT,{"preparing","done"})
        c.tick("preparing",LIGHT,{string.rep("x",2000),"done"})
        check(#c.lines==1 and #c.lines[1]==TickCost.MAX_LINE,"cut at "..TickCost.MAX_LINE..": "..#c.lines[1])
        -- An ordinary Mount line and riding line are whole, not cut.
        local o=harness()
        o.ticks(3000,"skateboard",{12.125,1,1,1,1,1})
        o.tick("stepping_off",LIGHT,{"stepping_off","done"})
        o.tick("stepping_off",LIGHT,{"preparing","done"})
        o.tick("preparing",LIGHT,{"surveying","done"},function(x) x.tc:survey_read(x.now) end)
        o.tick("surveying",LIGHT,{"awaiting_mount","done"})
        o.tick("awaiting_mount",LIGHT,{"mounting","startup"})
        o.tick("mounting",LIGHT,{"mounting","armed"})
        o.tick("mounting",LIGHT,{"mounting","capturing"})
        o.tick("mounting",LIGHT,{"mounting","spawning"},function(x) x.tc:rider_checked(x.now) end)
        o.tick("mounting",LIGHT,{"riding","following"})
        for _=1,3 do o.tick("riding",LIGHT) end
        o.tick("riding",LIGHT,{"stopped","stopping"})
        for _,line in ipairs(o.lines) do
            check(#line<TickCost.MAX_LINE and string.sub(line,-3)==" ms","whole: "..#line.." "..line)
            print("tick_cost_tests line ("..#line.." characters): "..line)
        end
    end)

    case("a riding tick allocates nothing, and what a tick costs here",function()
        local h=harness()
        quick_mount(h)
        local costs={3,.25,.125,.25,.125,0}
        h.tick("riding",costs)
        local tc=h.tc
        local before=gcinfo()
        for _=1,10000 do h.tick("riding",costs) end
        local after=gcinfo()
        -- Luau's collector steps only when something is allocated, so a loop that allocates nothing leaves the count
        -- (KB) exactly as it was.
        same(after-before,0,"the Luau heap over 10,000 riding ticks, in KB")
        -- A control: the same loop making one small table a tick changes the count, up as it grows or down as the
        -- collector it set off frees.
        local keep={}
        local changed=0
        for i=1,10000 do
            local c0=gcinfo()
            h.tick("riding",costs);keep[i%64+1]={i}
            if gcinfo()~=c0 then changed+=1 end
        end
        check(changed>0,"the control changes the heap")
        print(string.format("tick_cost_tests heap over 10,000 riding ticks: timer %d KB; with one table a tick the count changed on %d ticks",
            after-before,changed))
        -- The timer's own calls of a tick on a fake clock, as main.lua makes them: begin, began, five laps, finish.
        local n=100000
        local fake=0
        local quick=TickCost.new({time={now=function() fake+=.001;return fake end}})
        quick:begin();quick:began("riding");quick:lifecycle("riding","following");quick:lap(1);quick:finish()
        local t0=os.clock()
        for _=1,n do
            quick:begin();quick:began("riding")
            quick:lap(1);quick:lap(2);quick:lap(3);quick:lap(4);quick:lap(5)
            quick:finish()
        end
        local us=(os.clock()-t0)/n*1e6
        local t1=os.clock()
        for _=1,n do fake+=.001 end
        print(string.format("tick_cost_tests timer cost: %.3f us a riding tick in this harness (%d ticks; seven fake clock reads each)",us,n))
        check(us<1000,"well under a millisecond a tick: "..us)
        tc:unload()
    end)

    return {cases=cases,assertions=assertions,native_authority=false,constructed=true}
end
return T
