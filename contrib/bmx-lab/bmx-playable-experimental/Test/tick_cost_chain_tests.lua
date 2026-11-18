-- The tick cost (plugin/tick_cost.lua) told by the real Entry, facade, Core and Spawn, with the parked bike and the
-- survey main.lua uses, ticked in main.lua's order: begin, the Entry's step, lap 1, the parked bike's step, laps 2 to 5,
-- finish. REAL: the chain and the timer. CONSTRUCTED: the SDK and the game (remount_chain_fixture.lua), and what each
-- section costs: the timer gets its own clock, the chain's clock plus the ms a case gives each section, so the chain's
-- own clock and its SDK calls are as without it.
local Chain=require("./remount_chain_fixture")
local ParkedBike=require("./parked_bike")
local MountSurface=require("./mount_surface")
local BikeSpawn=require("./bike_spawn")
local TickCost=require("./tick_cost")
local T={}
local COSTS={1,.25,.125,.5,.125,0}
local function reusing_sdk(w)
    if w.body==nil then return newproxy(),nil,"allocated","none_parked" end
    return newproxy(),nil,"reused"
end
-- The real Spawn, its update marked while it runs (w.in_spawn), so a case can tell Spawn's reads of the rider from
-- Core's and the Entry's.
local function marked_spawn(get_w)
    return setmetatable({new=function(...)
        local real=BikeSpawn.new(...)
        if not real then return real end
        return setmetatable({},{__index=function(_,k)
            local v=real[k]
            if type(v)~="function" then return v end
            return function(_,...)
                local w=get_w()
                if k=="update" then w.in_spawn=true end
                local out=table.pack(v(real,...))
                w.in_spawn=false
                return table.unpack(out,1,out.n)
            end
        end})
    end},{__index=BikeSpawn})
end
local function session()
    local lines={}
    local holder={}
    local parked=setmetatable({},{__index=function(_,k) return function(_,...) return holder.p[k](holder.p,...) end end})
    local w
    local spent=0
    local cost=TickCost.new({log=function(line) lines[#lines+1]=line end},function() return w.now+spent end)
    w=Chain.new({create=reusing_sdk,survey=MountSurface,
        entry={auto_recover=false,parked_bike=parked,auto_return=true,tick_cost=cost},
        overrides={["./bike_spawn"]=marked_spawn(function() return w end)},
        log=function(line) lines[#lines+1]=line end})
    w.lines,w.parked,w.cost=lines,ParkedBike.new(w.R),cost
    holder.p=w.parked
    local R=w.R
    R.world.probe=function(from,to)
        if from.y-to.y<=1 then return {status="clear"} end
        return {status="hit",position=vector.create(from.x,0,from.z),fraction=from.y/(from.y-to.y)}
    end
    R.skater.get=function() return {airborne=w.airborne,position=vector.create(0,.5,0),heading=0} end
    -- main.lua's tick around the Entry's step: the chain's world tick runs first, then begin; the Entry's step; then
    -- the laps, each section's cost added to the timer's clock before its lap.
    w.on_tick=function() spent=0;cost:begin() end
    w.after_entry=function()
        spent+=COSTS[1];cost:lap(1)
        pcall(w.parked.step,w.parked)
        for i=2,5 do spent+=COSTS[i];cost:lap(i) end
        spent+=COSTS[6];cost:finish()
    end
    assert(w.entry:set_controls("y"),"controls")
    return w,lines
end
local function timing_lines(lines)
    local out={}
    for _,line in ipairs(lines) do
        if string.find(line,"^%[BMX%] Mount %d+ ") or string.find(line,"^%[BMX%] Tick cost") then out[#out+1]=line end
    end
    return out
end
local function settled(w)
    for _=1,4000 do
        w.tick()
        local p=w.entry:status().phase
        if p=="skateboard" or p=="spent" or p=="blocked" then return p end
    end
    return w.entry:status().phase
end
-- The parts of a Mount line, their ticks summed, and the total's ticks.
local function part_ticks(line)
    local sum,parts=0,0
    local body=string.match(line,"from its first line: (.-); total")
    for _,ticks in string.gmatch(body,"[%a%- ]+ (%d+)/(%d+)") do sum+=tonumber(ticks);parts+=1 end
    return sum,parts,tonumber(string.match(line,"; total %d+/(%d+);"))
end
function T.run()
    local cases,assertions=0,0
    local function check(ok,why) assertions+=1;assert(ok,why) end
    local function case(name,fn) cases+=1;local ok,why=pcall(fn);assert(ok,name..": "..tostring(why)) end

    case("a Mount on foot, a ride, a Return and a Mount on the board: one line at each end and none in between",function()
        local w,lines=session()
        w.mount_and_ride()
        local t=timing_lines(lines)
        -- On foot the Entry's first lifecycle line is already surveying: the SDK's prepare answered ready in the tick
        -- after the press, so preparing never had a line of its own.
        check(#t==1 and string.find(t[1],"^%[BMX%] Mount 1 rode; ms/ticks from its first line: step%-off %-, preparing %-, survey ")~=nil,
            "the first Mount's line, on foot: "..tostring(t[1]))
        for _,name in {"survey","wait for Mount","startup","Core armed","capturing","spawning"} do
            check(string.find(t[1],name.." %d+/%d+")~=nil,name.." reached: "..t[1])
        end
        local sum,parts,total=part_ticks(t[1])
        check(parts==6 and sum==total,"the parts' ticks are the total: "..sum.." "..tostring(total))
        local window=tonumber(string.match(t[1],"last rider check (%d+) ms%."))
        check(window and window>0 and window<5000,"the survey-to-Spawn window is measured: "..t[1])
        check(string.find(t[1],"mounting "..(total+1).." ticks, mean 2.000 ms",1,true)~=nil,"the Mount's ticks and the last one: "..t[1])
        print("tick_cost_chain_tests first Mount: "..t[1])
        -- Ten seconds of riding say nothing.
        w.ride_ms(10000)
        check(#timing_lines(lines)==1,"no line while riding")
        check(w.entry:return_to_skateboard(),"the Return is accepted")
        local phase=settled(w)
        check(phase=="skateboard","back on the board: "..phase)
        t=timing_lines(lines)
        check(#t==2 and string.find(t[2],"^%[BMX%] Tick cost, ride 1 ended %(entry=returning; sections entry/parked/y/score/help/rest%): riding %d+ ticks, mean 2%.000 ms, longest 2%.000 ms, worst 1 s 2%.000 ms of %d+, sections 1%.000/0%.250/0%.125/0%.500/0%.125/0%.000 ms$")~=nil,
            "the ride's line with each section: "..tostring(t[2]))
        local ride_ticks=tonumber(string.match(t[2],"riding (%d+) ticks"))
        check(ride_ticks>=625 and ride_ticks<=640,"about ten seconds of ticks: "..ride_ticks)
        print("tick_cost_chain_tests ride: "..t[2])
        w.tick(70)
        check(w.entry:mount(),"the second Mount starts on the board")
        local reached,why=w.until_phase("riding")
        check(reached,"the second Mount rides: "..tostring(why))
        t=timing_lines(lines)
        check(#t==3 and string.find(t[3],"^%[BMX%] Mount 2 rode; ms/ticks from its first line: step%-off %d+/%d+,")~=nil,
            "the second Mount's line has its step-off: "..tostring(t[3]))
        check(string.find(t[3],"since the last Mount line: returning %d+ ticks, mean 2%.000 ms")~=nil
            and string.find(t[3],"| rest %d+ ticks, mean 2%.000 ms")~=nil,"the Return and the board since: "..t[3])
        sum,parts,total=part_ticks(t[3])
        check(parts>=7 and sum==total,"the step-off and the stages after it: "..parts.." "..sum.." "..tostring(total))
        print("tick_cost_chain_tests second Mount: "..t[3])
        for _,line in ipairs(t) do check(#line<=TickCost.MAX_LINE,"line length "..#line) end
    end)

    case("the window starts at the survey's read of the rider and ends at Spawn's last check of it",function()
        local w,lines=session()
        local reads,survey_at,last_check={},nil,nil
        -- Which reads of the rider came when: the Entry's in preparing is the survey's (the press reads none here), and
        -- Spawn's are the ones made inside its update. Core reads the rider every tick of the Mount as well.
        local get=w.R.skater.get
        w.R.skater.get=function(...)
            reads[#reads+1]={now=w.now,phase=w.entry:status().phase,spawn=w.in_spawn}
            return get(...)
        end
        w.mount_and_ride()
        local line=timing_lines(lines)[1]
        local window=tonumber(string.match(line,"last rider check (%d+) ms%."))
        for _,r in ipairs(reads) do
            if r.phase=="preparing" then survey_at=r.now end
            if r.spawn then last_check=r.now end
        end
        check(survey_at and last_check,"reads seen")
        check(window==last_check-survey_at,"the line's window is the reads' gap: "..tostring(window).." "..tostring(last_check-survey_at))
        print(string.format("tick_cost_chain_tests window: survey read at %d, Spawn's last rider check at %d: %d ms",survey_at,last_check,window))
    end)

    return {cases=cases,assertions=assertions,native_authority=false,constructed=true}
end
return T
