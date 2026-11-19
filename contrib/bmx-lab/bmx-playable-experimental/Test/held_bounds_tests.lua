-- The bike's model checked once a level (plugin/parked_bike.lua's held set, plugin/bike_spawn.lua's _assets): the
-- first Mount of a level, or the first after the level's unloading, checks the eight parts one a tick, as before,
-- whether or not the parked bike is open; a later Mount re-reads all eight boxes on its
-- arm tick and, each the same, goes on in that tick to the floor query and placement. REAL: Spawn and the parked bike.
-- CONSTRUCTED: the SDK (flat ground, every part loaded and ready unless a case says otherwise), and the ticks.
local Spawn=require("./bike_spawn")
local Parked=require("./parked_bike")
local G=require("./bike_geometry")
local Chain=require("./remount_chain_fixture")
local MountSurface=require("./mount_surface")
local T={}
local WHEEL=3
-- One SDK for a launch: its calls are counted by tick, and the parked bike and every Spawn share it.
local function launch(options)
    options=options or {}
    local f={now=1000,tick=0,level=options.level or "constructed",calls={},log={},state={}}
    local R={time={},input={},skater={},entities={},world={physics={}},level={}}
    local function note(name) local n=f.calls[f.tick] or {};n[#n+1]=name;f.calls[f.tick]=n end
    function R.time.now() return f.now end
    function R.level.current() return {name=f.level} end
    function R.input.focus() note("focus");return {focused=f.focused~=false,gameplay=true,interface_open=false} end
    function R.skater.get() note("skater");return {position=vector.create(0,.5,0),heading=0} end
    function R.world.raycast(from) note("raycast");return vector.create(from.x,0,from.z) end
    f.box={}
    for part=1,#G.blueprints do
        -- Each part its own box: the wheels at the wheels' size about their hubs, the rest a small box of their own.
        if part==3 or part==4 then
            f.box[part]={vector.create(-.02,-G.wheel_radius,-G.wheel_radius),vector.create(.02,G.wheel_radius,G.wheel_radius)}
        else
            f.box[part]={vector.create(-.1*part,-.05,-.2),vector.create(.1*part,.05,.2)}
        end
    end
    local index={}
    for part,name in ipairs(G.blueprints) do index[name]=part end
    function R.entities.bounds(name)
        note("bounds "..index[name])
        if f.bounds then return f.bounds(index[name]) end
        local b=f.box[index[name]]
        return b[1],b[2]
    end
    function R.entities.set(id) note("set "..id);return true end
    function R.entities.status(id) note("status");return f.state[id] or "ready" end
    function R.entities.remove(id) note("remove "..id) end
    function R.world.physics.create(definition)
        note("create");f.definition=definition;f.body=newproxy();return f.body
    end
    function R.world.physics.read(body)
        note("read")
        return {epoch=newproxy(),serial="1",time=1/60,seconds=1/60,mass=G.mass,position=f.definition.position,
            rotation=f.definition.rotation,velocity=vector.create(0,0,0),angular_velocity=vector.create(0,0,0),inertia=vector.create(unpack(G.inertia))}
    end
    function R.world.physics.release() note("release");return true end
    f.R=R
    f.parked=not options.no_parked and Parked.new(R) or nil
    -- main.lua's parked bike step, run after the Spawn's update each tick, as the Entry's step comes first.
    function f.step_parked() if f.parked then f.parked:step() end end
    f.step_parked()
    -- One Mount: a new Spawn (each Mount has its own), asked once, updated a tick at a time until it spawns or stops.
    -- Returns its status and the tick it was asked on.
    function f.mount(limit,each)
        local s=Spawn.new(R,{session_renewable=true,parked_bike=f.parked})
        f.spawn=s
        assert(s:request())
        local first=f.tick+1
        for i=1,limit or 400 do
            f.tick+=1;f.now+=16
            if each then each(f,i,s) end
            s:update(16)
            f.step_parked()
            local phase=s:status().phase
            if phase=="spawned" or phase=="closed" or phase=="cleanup_unknown" then break end
        end
        return s:status(),first
    end
    -- The bounds reads from tick a to tick b, as "tick:part" each.
    function f.reads(a,b)
        local out={}
        for t=a,b or f.tick do
            for _,c in ipairs(f.calls[t] or {}) do
                local part=string.match(c,"^bounds (%d+)$")
                if part then out[#out+1]=(t-a+1)..":"..part end
            end
        end
        return table.concat(out," ")
    end
    function f.count(t,prefix)
        local n=0
        for _,c in ipairs(f.calls[t] or {}) do if string.sub(c,1,#prefix)==prefix then n+=1 end end
        return n
    end
    return f
end
local FULL="1:1 2:2 3:3 4:4 5:5 6:6 7:7 8:8"
-- A later Mount holding the set: all eight boxes on its arm tick.
local LATER="1:1 1:2 1:3 1:4 1:5 1:6 1:7 1:8"
function T.run()
    local cases,assertions=0,0
    local function check(ok,why) assertions+=1;assert(ok,why) end
    local function case(name,fn) cases+=1;local ok,why=pcall(fn);assert(ok,name..": "..tostring(why)) end
    local function spawned(s,why) check(s.phase=="spawned",why..": "..tostring(s.phase).." "..tostring(s.detail)) end

    case("the first Mount of a level checks a part a tick; a later one reads all eight and places in its arm tick",function()
        local f=launch()
        local s,first=f.mount()
        spawned(s,"the first Mount")
        check(f.reads(first)==FULL,"eight parts on eight ticks from the arm tick: "..f.reads(first))
        check(f.count(first+7,"raycast")==1 and f.count(first+7,"set")==8,"the floor query and placement on the eighth")
        local s2,second=f.mount()
        spawned(s2,"the second Mount")
        check(f.reads(second)==LATER,"all eight boxes read, on the arm tick: "..f.reads(second))
        check(f.count(second,"skater")==1 and f.count(second,"raycast")==1 and f.count(second,"set")==8,
            "the arm, the floor query and the placement in that same tick")
        check(f.count(second+1,"status")==8 and f.count(second+1,"create")==1,"the next tick checks the parts drawn and creates")
        local s3,third=f.mount()
        spawned(s3,"the third Mount")
        check(f.reads(third)==LATER,"and the next: "..f.reads(third))
    end)

    case("a wheel's box that is missing, invalid or different: the set is forgotten and the whole check runs from part 1",function()
        for _,kind in {"missing","invalid","different","other wheel"} do
            local f=launch()
            spawned(f.mount(),kind..": first")
            local changed=false
            f.bounds=function(part)
                local b=f.box[part]
                if part==WHEEL and not changed then
                    changed=true
                    if kind=="missing" then return nil,nil end
                    if kind=="invalid" then return b[2],b[1] end
                    if kind=="different" then return b[1],b[2]+vector.create(0,0,1e-6) end
                end
                if kind=="other wheel" and part==WHEEL then
                    -- The wheel now reads differently every time: the full check then refuses it as today.
                    return vector.create(-.02,-.4,-.4),vector.create(.02,.4,.4)
                end
                return b[1],b[2]
            end
            local s,second=f.mount()
            if kind=="other wheel" then
                check(s.phase=="closed" and string.find(s.detail,"wheel geometry mismatch",1,true)~=nil,kind..": today's refusal: "..s.detail)
                check(f.reads(second)=="1:1 1:2 1:3 2:1 3:2 4:3","parts 1 to 3 on the arm tick, then 1 to 3 again: "..f.reads(second))
                f.bounds=nil
                local s3,third=f.mount()
                spawned(s3,kind..": the Mount after the refusal")
                check(f.reads(third)==FULL,kind..": the refusal held no set: "..f.reads(third))
            else
                spawned(s,kind..": the second Mount still rides")
                check(f.reads(second)=="1:1 1:2 1:3 "..string.gsub(FULL,"(%d+):",function(t) return (tonumber(t)+1)..":" end),
                    kind..": parts 1 to 3 on the arm tick, then every part from the next: "..f.reads(second))
                local s3,third=f.mount()
                spawned(s3,kind..": third")
                check(f.reads(third)==LATER,kind..": the whole check held a set again: "..f.reads(third))
            end
        end
    end)

    case("any part changed after the set is held: the whole check runs and refuses what it refused before",function()
        -- The review's fixture (verify-mesh, 'another part changed'): with a set held, the front wheel moved off its
        -- hub or made larger, or another part's box made invalid or larger. Each is read on the arm tick, found
        -- different, and the whole check from part 1 then gives today's words; the larger frame passes it and rides.
        for _,kind in {"front off its hub","front larger","part 7 invalid","frame larger"} do
            local f=launch()
            spawned(f.mount(),kind..": first")
            local b4,b7,b1=f.box[4],f.box[7],f.box[1]
            if kind=="front off its hub" then f.box[4]={b4[1]+vector.create(0,0,.1),b4[2]+vector.create(0,0,.1)}
            elseif kind=="front larger" then f.box[4]={vector.create(-.02,-.4,-.4),vector.create(.02,.4,.4)}
            elseif kind=="part 7 invalid" then f.box[7]={b7[2],b7[1]}
            else f.box[1]={b1[1]*2,b1[2]*2} end
            local s,second=f.mount()
            local part=kind=="part 7 invalid" and 7 or kind=="frame larger" and 1 or 4
            local quick={}
            for p=1,part do quick[#quick+1]="1:"..p end
            check(string.sub(f.reads(second),1,#table.concat(quick," ")+1)==table.concat(quick," ").." ",
                kind..": the arm tick reads the parts up to the changed one: "..f.reads(second))
            if kind=="front off its hub" then
                check(s.phase=="closed" and string.find(s.detail,"is not centred on its hub",1,true)~=nil,kind..": "..tostring(s.detail))
            elseif kind=="front larger" then
                check(s.phase=="closed" and string.find(s.detail,"wheel geometry mismatch "..G.blueprints[4],1,true)~=nil,kind..": "..tostring(s.detail))
            elseif kind=="part 7 invalid" then
                check(s.phase=="closed" and s.detail=="invalid loaded mesh bounds: "..G.blueprints[7],kind..": "..tostring(s.detail))
            else
                spawned(s,kind..": a larger frame passes the whole check, as before")
                check(string.find(f.reads(second),"9:8",1,true)~=nil,kind..": every part checked from the next tick: "..f.reads(second))
                local s3,third=f.mount()
                spawned(s3,kind..": third")
                check(f.reads(third)==LATER,kind..": the new boxes are held: "..f.reads(third))
            end
        end
    end)

    case("a whole check after a changed wheel, stopped part-way, holds no set",function()
        local f=launch()
        spawned(f.mount(),"first")
        local changed=false
        f.bounds=function(part)
            local b=f.box[part]
            if part==WHEEL and not changed then changed=true;return b[1],b[2]+vector.create(0,0,1e-6) end
            return b[1],b[2]
        end
        -- The wheel differs on the arm tick; the whole check then reads parts 1 to 3 and the menu opens.
        local s,second=f.mount(nil,function(x,i) if i==5 then x.focused=false end end)
        check(s.phase=="closed" and s.detail=="focus/menu/gameplay changed","stopped: "..tostring(s.detail))
        check(f.reads(second)=="1:1 1:2 1:3 2:1 3:2 4:3","parts 1 to 3 on the arm tick, then three parts: "..f.reads(second))
        f.focused=true;f.bounds=nil
        local _,third=f.mount()
        check(f.reads(third)==FULL,"the next Mount checks every part: "..f.reads(third))
        -- The parked bike holds a set only when all eight parts' boxes were given it.
        local p=Parked.new(f.R)
        p:step()
        check(p:bounds_checked()==false and p:held_box(WHEEL)==nil,"a parked bike given no boxes holds none")
    end)

    case("a model gone after the first Mount: the same 5 s and today's words",function()
        local f=launch()
        spawned(f.mount(),"first")
        f.bounds=function() return nil,nil end
        local s,second=f.mount()
        check(s.phase=="closed" and s.detail=="the bike's model is not loaded ("..G.blueprints[1].."): apply mods or restart the game",
            "today's stop: "..tostring(s.detail))
        local ticks=f.tick-second+1
        check(ticks>=313 and ticks<=315,"the stop comes after 5 s of loading, counted from the arm: "..ticks)
        f.bounds=nil
        local _,third=f.mount()
        check(f.reads(third)==FULL,"the stop held no set: "..f.reads(third))
    end)

    case("the set is forgotten on a change of level, the level's unloading and unload, and a later whole check holds it again",function()
        local f=launch()
        spawned(f.mount(),"first")
        f.level="another"
        f.step_parked()
        local _,second=f.mount()
        check(f.reads(second)==FULL,"a new level checks every part: "..f.reads(second))
        local _,third=f.mount()
        check(f.reads(third)==LATER,"then holds the set for that level: "..f.reads(third))
        -- An unavailable level name is not a change: the set is kept.
        local name=f.level
        f.level=""
        f.step_parked()
        f.level=name
        local _,fourth=f.mount()
        check(f.reads(fourth)==LATER,"an unread level keeps it: "..f.reads(fourth))
        -- main.lua's level_unloading handler: the level's unloading, which leaves the parked bike open.
        f.parked:level_unloading()
        local _,fifth=f.mount()
        check(f.reads(fifth)==FULL,"after unloading: "..f.reads(fifth))
        local _,sixth=f.mount()
        check(f.reads(sixth)==LATER,"the whole check after unloading holds a set again: "..f.reads(sixth))
        -- The plugin's unload closes the parked bike, which forgets the set and holds the one a later whole check passed.
        f.parked:unload()
        local _,seventh=f.mount()
        check(f.reads(seventh)==FULL,"after unload: "..f.reads(seventh))
        local _,eighth=f.mount()
        check(f.reads(eighth)==LATER,"a closed parked bike holds the set a later whole check passed: "..f.reads(eighth))
    end)

    case("the game's order: a level unloads before play, and later Mounts still read all eight in their arm tick",function()
        -- Trial t161 (2026-11-18, TRIAL_HELD log lines): the plugin loads while the game loads its Splash level, the
        -- parked bike reads the Splash name, and the SDK fires level_unloading 3 s after the load and 67 s before the
        -- first Mount begins; main.lua passes that to the parked bike. Replayed here in that order on the real parked
        -- bike and Spawn.
        local f=launch({level="levels/Game/DingoLevel_Splash/DingoLevel_Splash"})
        f.step_parked()
        f.parked:level_unloading() -- main.lua's level_unloading handler
        f.level="the play level"
        for _=1,5 do f.tick+=1;f.now+=16;f.step_parked() end
        local s,first=f.mount()
        spawned(s,"the first Mount")
        check(f.reads(first)==FULL,"the first Mount checks a part a tick: "..f.reads(first))
        for n=2,3 do
            local sn,at=f.mount()
            spawned(sn,"Mount "..n)
            check(f.reads(at)==LATER,"Mount "..n.." reads all eight on its arm tick: "..f.reads(at))
            check(f.count(at,"raycast")==1 and f.count(at,"set")==8,"Mount "..n.." queries the floor and places in that tick")
        end
        -- No ride ends here (Spawn alone, no Core leaves the bike), so the parked bike draws nothing.
        check(f.parked:status().visible==false,"the parked bike draws nothing")
        -- A level change as the game delivers it: level_unloading, then the next level's name.
        f.parked:level_unloading()
        f.level="another level"
        local _,fourth=f.mount()
        check(f.reads(fourth)==FULL,"after the level's unloading the first Mount checks every part: "..f.reads(fourth))
        local _,fifth=f.mount()
        check(f.reads(fifth)==LATER,"and holds the set for the next: "..f.reads(fifth))
    end)

    case("after a level unload, a new level's changed box gets the whole check's verdict on the new boxes",function()
        for _,kind in {"frame larger","front off its hub","part 7 invalid"} do
            local f=launch({level="levels/Game/DingoLevel_Splash/DingoLevel_Splash"})
            f.parked:level_unloading()
            f.level="the play level"
            spawned(f.mount(),kind..": first")
            local _,second=f.mount()
            check(f.reads(second)==LATER,kind..": held before the change: "..f.reads(second))
            f.parked:level_unloading()
            f.level="another level"
            local b1,b4,b7=f.box[1],f.box[4],f.box[7]
            if kind=="frame larger" then f.box[1]={b1[1]*2,b1[2]*2}
            elseif kind=="front off its hub" then f.box[4]={b4[1]+vector.create(0,0,.1),b4[2]+vector.create(0,0,.1)}
            else f.box[7]={b7[2],b7[1]} end
            local s,third=f.mount()
            if kind=="frame larger" then
                spawned(s,kind..": the whole check passes the larger frame")
                check(f.reads(third)==FULL,kind..": every part checked: "..f.reads(third))
                local _,fourth=f.mount()
                check(f.reads(fourth)==LATER,kind..": the new boxes are held: "..f.reads(fourth))
                -- The old frame back: it differs from the held new one, so the set held is the new level's.
                f.box[1]=b1
                local s5,fifth=f.mount()
                spawned(s5,kind..": the old frame passes the whole check again")
                check(f.reads(fifth)=="1:1 "..string.gsub(FULL,"(%d+):",function(t) return (tonumber(t)+1)..":" end),
                    kind..": the old frame differs from the held one: "..f.reads(fifth))
            else
                check(f.reads(third)==(kind=="front off its hub" and "1:1 2:2 3:3 4:4" or "1:1 2:2 3:3 4:4 5:5 6:6 7:7"),
                    kind..": a part a tick up to the refused one: "..f.reads(third))
                local want=kind=="front off its hub" and "is not centred on its hub" or "invalid loaded mesh bounds: "..G.blueprints[7]
                check(s.phase=="closed" and string.find(s.detail,want,1,true)~=nil,kind..": today's refusal: "..tostring(s.detail))
            end
        end
    end)

    case("a first Mount stopped part-way holds no set",function()
        local f=launch()
        local s,first=f.mount(nil,function(x,i) if i==4 then x.focused=false end end)
        check(s.phase=="closed" and s.detail=="focus/menu/gameplay changed","stopped at its fourth tick: "..tostring(s.detail))
        check(f.reads(first)=="1:1 2:2 3:3","three parts checked: "..f.reads(first))
        f.focused=true
        local _,second=f.mount()
        check(f.reads(second)==FULL,"the next checks every part: "..f.reads(second))
    end)

    case("a part missing or hidden, or the parts never ready: the set is forgotten",function()
        for _,kind in {"missing","hidden","timeout"} do
            local f=launch()
            spawned(f.mount(),kind..": first")
            f.state[5]=kind=="timeout" and "loading" or kind
            -- The floor hit's 100 ms lifetime ends a wait for the parts long before the 5 s readiness bound, so the
            -- timeout case keeps the hit fresh each tick (CONSTRUCTED state) to reach that bound.
            local s=f.mount(nil,kind=="timeout" and function(_,_,sp) if sp.floor_query_wall then sp.floor_query_wall=sp.wall+16 end end or nil)
            local want=kind=="timeout" and "bike entity readiness timed out" or "bike part is unavailable: 5"
            check(s.phase=="closed" and s.detail==want,kind..": today's stop: "..tostring(s.detail))
            f.state[5]=nil
            local s3,third=f.mount()
            spawned(s3,kind..": then")
            check(f.reads(third)==FULL,kind..": checks every part again: "..f.reads(third))
        end
    end)

    case("an invalid part in the whole check holds no set, and a set held is kept by the parked bike's clear",function()
        local f=launch()
        f.bounds=function(part) local b=f.box[part];if part==6 then return b[2],b[1] end;return b[1],b[2] end
        local s=f.mount()
        check(s.phase=="closed" and s.detail=="invalid loaded mesh bounds: "..G.blueprints[6],"today's words: "..tostring(s.detail))
        f.bounds=nil
        spawned(f.mount(),"then")
        -- Spawn clears the parked bike as it spawns (above); a clear on its own keeps the set too.
        f.parked:clear()
        local _,third=f.mount()
        check(f.reads(third)==LATER,"clear keeps the set: "..f.reads(third))
    end)

    case("with no parked bike every Mount checks every part, as before",function()
        local f=launch({no_parked=true})
        for i=1,3 do
            local s,at=f.mount()
            spawned(s,"Mount "..i)
            check(f.reads(at)==FULL,"Mount "..i..": "..f.reads(at))
        end
    end)

    case("a parked bike without the held set's methods (an older one): every Mount checks every part",function()
        local f=launch()
        local real=f.parked
        f.parked={set_bounds=function(_,...) return real:set_bounds(...) end,suspend=function() return real:suspend() end,
            resume=function() return real:resume() end,clear=function() return real:clear() end,step=function() return real:step() end}
        for i=1,2 do
            local s,at=f.mount()
            spawned(s,"Mount "..i)
            check(f.reads(at)==FULL,"Mount "..i..": "..f.reads(at))
        end
    end)

    case("a first Mount makes the SDK calls, tick by tick, that one makes with a parked bike that holds no set",function()
        local function first_mount(older)
            local f=launch()
            if older then
                local real=f.parked
                f.parked={set_bounds=function(_,...) return real:set_bounds(...) end,suspend=function() return real:suspend() end,
                    resume=function() return real:resume() end,clear=function() return real:clear() end,step=function() return real:step() end}
            end
            local _,first=f.mount()
            local out={}
            for t=first,f.tick do out[#out+1]=table.concat(f.calls[t] or {},",") end
            return table.concat(out," | ")
        end
        local now,before=first_mount(false),first_mount(true)
        check(now==before,"the same calls:\n  "..now.."\n  "..before)
        check(#now>0 and string.find(now,"bounds 8",1,true)~=nil,"a whole check made: "..now)
    end)

    case("in the chain: the later Mount's arm tick beside the heaviest Spawn tick of the first Mount",function()
        -- REAL here: the Entry, facade, Core, Spawn, the parked bike and mount_surface's graded survey (remount_chain_fixture
        -- for the SDK). Each Spawn update's SDK calls are counted and its time read on os.clock; ten launches, two Mounts
        -- each (on foot, then on the board after a Return).
        local heavy_calls,heavy_us,arm_calls,arm_us,heavy_what,arm_what=0,0,0,0,"",""
        local launches=10
        for _=1,launches do
            local holder={}
            local parked=setmetatable({},{__index=function(_,k) return function(_,...) return holder.p[k](holder.p,...) end end})
            local w
            local updates={}
            local current
            local SpawnMarked=setmetatable({new=function(...)
                local real=Spawn.new(...)
                if not real then return real end
                return setmetatable({},{__index=function(_,k)
                    local v=real[k]
                    if type(v)~="function" then return v end
                    return function(_,...)
                        if k~="update" then return v(real,...) end
                        current={calls={},phase=real.phase}
                        local t0=os.clock()
                        local out=table.pack(v(real,...))
                        current.us=(os.clock()-t0)*1e6
                        updates[#updates+1]=current
                        current=nil
                        return table.unpack(out,1,out.n)
                    end
                end})
            end},{__index=Spawn})
            w=Chain.new({create=function(x) if x.body==nil then return newproxy(),nil,"allocated","none_parked" end;return newproxy(),nil,"reused" end,
                survey=MountSurface,entry={auto_recover=false,parked_bike=parked,auto_return=true},
                overrides={["./bike_spawn"]=SpawnMarked},log=function() end})
            holder.p=Parked.new(w.R)
            local R=w.R
            R.world.probe=function(from,to)
                if current then current.calls[#current.calls+1]="probe" end
                if from.y-to.y<=1 then return {status="clear"} end
                return {status="hit",position=vector.create(from.x,0,from.z),fraction=from.y/(from.y-to.y)}
            end
            for _,name in {"bounds","set","status"} do
                local fn=R.entities[name]
                R.entities[name]=function(...) if current then current.calls[#current.calls+1]=name end;return fn(...) end
            end
            local raycast=R.world.raycast
            R.world.raycast=function(...) if current then current.calls[#current.calls+1]="raycast" end;return raycast(...) end
            local get=R.skater.get
            R.skater.get=function(...) if current then current.calls[#current.calls+1]="skater" end;return get(...) end
            w.after_entry=function() pcall(holder.p.step,holder.p) end
            assert(w.entry:set_controls("y"))
            w.mount_and_ride()
            local first=updates
            updates={}
            w.ride_ms(500)
            check(w.entry:return_to_skateboard(),"the Return")
            for _=1,4000 do w.tick();if w.entry:status().phase=="skateboard" then break end end
            w.tick(70)
            check(w.entry:mount(),"the second Mount")
            local reached,why=w.until_phase("riding")
            check(reached,"the second Mount rides: "..tostring(why))
            local second=updates
            local function summary(u)
                local n={}
                for _,c in ipairs(u.calls) do n[c]=(n[c] or 0)+1 end
                local parts={}
                for _,c in {"skater","bounds","raycast","probe","set","status"} do if n[c] then parts[#parts+1]=c.."="..n[c] end end
                return table.concat(parts," "),n
            end
            local heaviest
            for _,u in ipairs(first) do if not heaviest or #u.calls>#heaviest.calls then heaviest=u end end
            local arm
            for _,u in ipairs(second) do if u.phase=="armed" and #u.calls>0 then arm=arm or u end end
            local ha,hn=summary(heaviest)
            local aa,an=summary(arm)
            check(an.bounds==8 and (an.set or 0)==8 and (hn.bounds or 0)==1,"the arm tick reads eight boxes and places: "..aa.." | heaviest "..ha)
            heavy_calls+=#heaviest.calls;heavy_us+=heaviest.us;arm_calls+=#arm.calls;arm_us+=arm.us
            heavy_what,arm_what=ha,aa
        end
        print(string.format("held_bounds_tests chain, %d launches: the first Mount's heaviest Spawn tick %s (%d SDK calls, %.1f us mean);"
            .." the later Mount's arm tick %s (%d SDK calls, %.1f us mean)",launches,heavy_what,heavy_calls/launches,heavy_us/launches,
            arm_what,arm_calls/launches,arm_us/launches))
    end)

    return {cases=cases,assertions=assertions,native_authority=false,constructed=true}
end
return T
