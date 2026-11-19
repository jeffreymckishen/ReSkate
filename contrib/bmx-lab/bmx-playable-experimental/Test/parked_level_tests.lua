-- The parked bike (plugin/parked_bike.lua) across a level's unloading. Trial t161 (2026-11-18, TRIAL_HELD log lines)
-- found that the SDK fires level_unloading for the Splash level about 3 s after the plugin loads and over a minute
-- before the first Mount; main.lua's handler then closed the parked bike for the launch, so the bike a ride leaves
-- behind was not drawn in the trials on record; once the handler left it open it was first drawn in trials t176 to
-- t178 (2026-11-19, the plugin at bd622e22). The first cases replay that order on the real main.lua, Entry, facade, Core,
-- Spawn and parked bike (remount_chain_fixture.lua with options.main, for the SDK and the game); the level events are
-- fired as the SDK's Plugin::level_changed fires them: level_unloading with the previous name when it was not empty,
-- then, in the same call, level_loaded with the new name when that is not empty. The rest are the parked bike alone on
-- a constructed SDK. CONSTRUCTED: the SDK, the game and the play level's name.
local Chain=require("./remount_chain_fixture")
local Parked=require("./parked_bike")
local T={}
-- The Splash level's name as the parked bike read it in trial t161 (its TRIAL_HELD "level name" line).
local SPLASH="levels/Game/DingoLevel_Splash/DingoLevel_Splash"
local PLAY="the play level"
local function copy(v)
    if type(v)~="table" then return v end
    local out={};for k,c in pairs(v) do out[k]=copy(c) end;return out
end
-- One launch of the plugin on the chain's SDK: main.lua loads, and every SDK call the parked bike makes (inside one of
-- its methods) is kept by tick in g.rows; g.seq keeps the parked bike's removals and every native create in order.
local function game()
    local w=Chain.new({main=true,survey=require("./mount_surface"),log=function() end,
        storage={bmx_settings_v1={schema=1,bike_mode=true}},
        create=function(x)
            if x.refuse_create then return nil,"body_preallocation_unavailable" end
            if x.body==nil then return newproxy(),nil,"allocated","none_parked" end
            return newproxy(),nil,"reused"
        end})
    local g={w=w,depth=0,rows={},seq={},parked_sets={},creates=0}
    local R=w.R
    R.world.probe=function(from,to)
        if from.y-to.y<=1 then return {status="clear"} end
        return {status="hit",position=vector.create(from.x,0,from.z),fraction=from.y/(from.y-to.y)}
    end
    R.skater.get=function() return {airborne=w.airborne,position=vector.create(0,.5,0),heading=0} end
    local P=w.parked
    -- g.method: the parked bike's outermost method in progress. g.parked: whether a bike is parked (shown, pending,
    -- settled or suspended by a Mount): from a leave that kept a candidate to the clear, unloading or unload after it.
    g.parked=false
    for k,v in pairs(P) do
        if type(v)=="function" then
            P[k]=function(...)
                g.depth+=1
                local outer=g.method;g.method=g.method or k
                local r=table.pack(pcall(v,...))
                g.method=outer
                g.depth-=1
                if not r[1] then error(r[2],0) end
                -- A clear inside another method (a name change read by step) ends the parked bike too.
                if k=="leave" then local st=P.status(P);if st.visible or st.pending then g.parked=true end
                elseif k=="clear" or k=="level_unloading" or k=="unload" then g.parked=false end
                return table.unpack(r,2,r.n)
            end
        end
    end
    local function note(text)
        if g.depth>0 then g.rows[#g.rows+1]={tick=w.tick_n,call=text,method=g.method,parked=g.parked} end
    end
    local set,remove,current,now,raycast,create=R.entities.set,R.entities.remove,R.level.current,R.time.now,R.world.raycast,R.world.physics.create
    function R.entities.set(id,blueprint,transform,a,b,options)
        if g.depth>0 then
            note("entities.set "..id.." "..tostring(blueprint).." solid="..tostring(type(options)=="table" and options.solid))
            g.parked_sets[id]=(g.parked_sets[id] or 0)+1
        end
        return set(id,blueprint,transform,a,b,options)
    end
    function R.entities.remove(id)
        if g.depth>0 then note("entities.remove "..id);g.seq[#g.seq+1]="remove "..id end
        return remove(id)
    end
    function R.level.current() note("level.current");return current() end
    function R.time.now() note("time.now");return now() end
    function R.world.raycast(...) note("world.raycast");return raycast(...) end
    function R.world.physics.create(...) g.creates+=1;g.seq[#g.seq+1]="create";return create(...) end
    -- Spawn's reads of the bike's model boxes, by tick: a Mount's whole check reads a part a tick, its one-tick check
    -- all eight in one tick (bike_spawn.lua Runtime:_assets).
    local bounds=R.entities.bounds
    g.bounds={}
    function R.entities.bounds(...) g.bounds[#g.bounds+1]=w.tick_n;return bounds(...) end
    -- The kind of check made by the reads a+1 to b.
    function g.check_kind(a,b)
        local ticks,n={},0
        for i=a+1,b do if not ticks[g.bounds[i]] then ticks[g.bounds[i]]=true;n+=1 end end
        local count=b-a
        if count==8 and n==1 then return "one tick" end
        if count==8 and n==8 then return "whole" end
        return count.." reads on "..n.." ticks"
    end
    -- Plugin::level_changed (plugin_vm.cpp). Host::set_level has already exchanged the level's name when it calls this
    -- (plugin_host.cpp), so level.current reads the new name inside both events: callers set w.level first.
    function g.level_changed(previous,current_name)
        if previous~="" and w.callbacks.level_unloading then w.callbacks.level_unloading(previous) end
        if current_name~="" and w.callbacks.level_loaded then w.callbacks.level_loaded(current_name) end
    end
    function g.sets() local n=0;for id=9,16 do n+=g.parked_sets[id] or 0 end;return n end
    -- Each of the eight parked IDs set by the parked bike since row i, solid=true: the SDK then does not search the new
    -- object's memory for physics bodies to ghost (world_entities.cpp bodies_for; see parked_bike.lua publish).
    function g.all_set(i)
        local seen={}
        for n=i+1,#g.rows do
            local id,solid=string.match(g.rows[n].call,"^entities.set (%d+) .* solid=(%a+)$")
            if id and solid=="true" then seen[tonumber(id)]=true end
        end
        for id=9,16 do if not seen[id] then return false end end
        return true
    end
    function g.mount(label)
        w.callbacks.action("bmx_mount_pad")
        local reached,why=w.until_phase("riding")
        assert(reached,tostring(label).." rides: "..tostring(why))
    end
    -- A ride of half a second, then F8 back to the skateboard; ticks until the Entry is on the board.
    function g.ride_and_return()
        w.ride_ms(500)
        w.callbacks.action("bmx_return")
        for _=1,4000 do w.tick();if w.entry:status().phase=="skateboard" then return end end
        error("not back on the skateboard: "..w.entry:status().phase)
    end
    -- The game's start as trial t161 logged it: the plugin loads, the level reads as Splash (0.8 s later), the SDK
    -- fires level_unloading for Splash 3 s after the load, the play level reads after a few ticks, and the first
    -- Mount is pressed 67 s after the unloading.
    function g.start(same_call)
        w.level=SPLASH
        w.tick(186)
        if same_call then
            w.level=PLAY;g.level_changed(SPLASH,PLAY)
        else
            w.level=nil;g.level_changed(SPLASH,"")
            w.tick(3)
            w.level=PLAY;g.level_changed("",PLAY)
        end
        w.tick(4188)
    end
    function g.rows_since(i)
        local out={}
        for n=i+1,#g.rows do out[#out+1]=g.rows[n] end
        return out
    end
    return g
end
-- The parked bike alone on a constructed SDK: flat ground, a level name, a clock, entities that record what is drawn.
-- f.on_level, f.on_time, f.on_set (at ID f.hook_id, 12 unless given), f.on_ray and f.on_remove each run once, inside
-- that call, for a case to reenter the parked bike there. f.remove_error makes removing that ID raise.
local function lone()
    local f={now=0,world="first level",sets={},set_calls=0,remove_calls=0,removed={},queries=0,clock_reads=0,level_reads=0}
    local api={level={},time={},entities={},world={}}
    local function hook(name) local fn=f[name];f[name]=nil;if fn then fn() end end
    function api.level.current() f.level_reads+=1;hook("on_level");return {name=f.world} end
    function api.time.now() f.clock_reads+=1;hook("on_time");return f.now end
    function api.entities.set(id,_,transform,_,_,options)
        assert(id>=9 and id<=16 and type(options)=="table" and options.solid==true,"the parked IDs, published solid=true")
        f.set_calls+=1
        if id==(f.hook_id or 12) then hook("on_set") end
        if f.refuse_set==id then return false end
        f.sets[id]=copy(transform.matrix)
        return true
    end
    function api.entities.remove(id)
        f.remove_calls+=1;f.removed[id]=(f.removed[id] or 0)+1
        hook("on_remove")
        if f.remove_error==id then error("constructed removal unavailable") end
        f.sets[id]=nil
    end
    function api.world.raycast(from) f.queries+=1;hook("on_ray");return vector.create(from.x,0,from.z) end
    f.owner=Parked.new(api);f.owner:step()
    function f.boxes() for part=1,8 do f.owner:set_bounds(part,vector.create(-.1,-.2,-.3),vector.create(.1,.2,.3)) end end
    f.boxes()
    f.sample={position=vector.create(4,1,6),rotation={0,0,0,1}}
    function f.leave(world) return f.owner:leave(f.sample,nil,world or f.world) end
    -- A Mount as Spawn makes it: suspend before the create, clear once spawned.
    function f.mount() f.owner:suspend();f.owner:clear() end
    function f.drawn() return next(f.sets)~=nil end
    -- Twenty steps half a second apart: nothing drawn, set or queried in them.
    function f.quiet(why)
        local sets,rays=f.set_calls,f.queries
        for _=1,20 do f.now+=500;f.owner:step() end
        assert(f.set_calls==sets and f.queries==rays and not f.drawn(),why..": sets "..(f.set_calls-sets).." rays "..(f.queries-rays))
    end
    return f
end
-- The eight parked IDs each removed in seq from index a, before the first create after a.
local function removed_before_create(seq,a)
    local seen={}
    for i=a+1,#seq do
        if seq[i]=="create" then break end
        local id=tonumber(string.match(seq[i],"^remove (%d+)$"))
        if id then seen[id]=true end
    end
    for id=9,16 do if not seen[id] then return false end end
    return true
end
function T.run()
    local cases,assertions=0,0
    local function check(ok,why) assertions+=1;assert(ok,why) end
    local function case(name,fn) cases+=1;local ok,why=pcall(fn);assert(ok,name..": "..tostring(why)) end

    case("the game's order: a level unloads before play, and the bike a ride leaves behind is drawn, removed by the next Mount and restored by a refused one",function()
        for _,same_call in {false,true} do
            local how=same_call and "unloading and loaded in one call" or "unloading, then loaded later"
            local g=game()
            local w,P=g.w,g.w.parked
            check(type(w.callbacks.level_unloading)=="function" and w.callbacks.level_loaded==nil,"main subscribes to level_unloading only")
            g.start(same_call)
            check(g.sets()==0 and not P:status().visible,how..": nothing parked before the first ride")
            g.mount("Mount 1")
            g.ride_and_return()
            check(g.all_set(0) and not P:status().cleanup_pending,how..": the ride's end sets the eight parked parts: "..g.sets())
            check(P:status().visible,how..": the parked bike is drawn where the ride ended")
            w.tick(70)
            check(P:status().settled and g.sets()==16,how..": and settled on the ground, the eight set once more: "..g.sets())
            local seq=#g.seq
            g.mount("Mount 2")
            check(removed_before_create(g.seq,seq),how..": the second Mount removes the eight parked parts before it creates the riding bike: "
                ..table.concat(g.seq," ",seq+1))
            check(not P:status().visible,how..": nothing parked while riding")
            local before=#g.rows
            g.ride_and_return()
            check(g.all_set(before) and P:status().visible,how..": the second ride's end sets them again")
            w.tick(70)
            -- A Mount the SDK refuses a body: Spawn suspends the parked bike before its create, and resumes it when the
            -- create is refused.
            w.refuse_create=true
            seq=#g.seq;before=#g.rows
            local creates=g.creates
            w.callbacks.action("bmx_mount_pad")
            for _=1,600 do w.tick();if g.creates>creates and P:status().visible then break end end
            check(g.creates==creates+1 and removed_before_create(g.seq,seq),how..": the refused Mount removed the parts before its create")
            check(P:status().visible and g.all_set(before),how..": and the refused Mount restores them")
            w.refuse_create=false
            w.tick(200)
            -- The play level unloads and loads again under the same name (Host::set_level passes through no level, as
            -- it ignores a name equal to the last): the unloading removes the parked bike, which does not come back,
            -- and a ride there leaves one again.
            local function unloads(previous,next_name)
                local at=#g.rows
                if same_call then
                    w.level=next_name;g.level_changed(previous,next_name)
                else
                    w.level=nil;g.level_changed(previous,"");w.tick(3);w.level=next_name;g.level_changed("",next_name)
                end
                check(not P:status().visible and not P:status().cleanup_pending,how..": the level's unloading removes the parked bike")
                local removed={}
                for _,row in g.rows_since(at) do local id=string.match(row.call,"^entities.remove (%d+)$");if id then removed[tonumber(id)]=true end end
                for id=9,16 do check(removed[id],how..": part "..id.." removed at the unloading") end
                w.tick(200)
                check(not P:status().visible and not g.all_set(at),how..": nothing comes back in the next level by itself")
            end
            unloads(PLAY,PLAY)
            before=#g.rows
            g.mount("the reloaded level's Mount")
            g.ride_and_return()
            check(g.all_set(before) and P:status().visible,how..": a ride in the reloaded level leaves its bike")
            w.tick(200)
            -- Another level: the parked bike is removed as before. Core refuses a Mount there (bike_runtime_core.lua,
            -- rider_not_ready: rides do not carry on past a level change in this launch), so nothing is parked there.
            unloads(PLAY,"another level")
            before=#g.rows
            w.callbacks.action("bmx_mount_pad")
            local reached,why=w.until_phase("riding")
            check(not reached and why=="blocked: Cycle archive/readiness changed or storage failed",
                how..": Core refuses the Mount in another level, as before: "..tostring(why))
            w.tick(200)
            check(not P:status().visible and not g.all_set(before),how..": and nothing is parked there")
            w.callbacks.unload()
            check(not P:status().visible and not P:leave({position=vector.create(0,1,0),rotation={0,0,0,1}},nil,"another level"),
                how..": the plugin's unload removes it and closes it for good")
        end
    end)

    case("a level's unloading removes the parked bike and leaves it open, for another name or the same, over three levels",function()
        for _,names in {{"second level","third level"},{"first level","first level"}} do
            local f=lone()
            check(f.leave() and f.drawn(),"the first level's bike is drawn")
            f.now+=500;f.owner:step()
            check(f.owner:status().settled,"and settled")
            for i,name in names do
                local removes=f.remove_calls
                check(f.owner:level_unloading()==true,"the unloading's removal is accepted")
                check(f.remove_calls-removes==8 and not f.drawn() and not f.owner:status().visible
                    and not f.owner:status().pending and not f.owner:status().cleanup_pending,
                    name..": the eight parts are removed and nothing is owed")
                -- With or without the next name read in the same tick (level_loaded follows in the same call).
                if i==1 then f.world=name;f.owner:step() else f.owner:step();f.world=name end
                f.quiet(name..": the old candidate is not shown again")
                check(not f.leave(),name..": a ride whose Mount suspended before the unloading is refused, the same name or not")
                f.mount()
                check(f.leave() and f.drawn(),name..": a ride in the level leaves its bike")
                f.now+=500;f.owner:step()
                check(f.owner:status().settled,name..": settled there")
            end
            f.owner:unload()
        end
    end)

    case("the held set is forgotten at each unloading, and held again after the next whole check",function()
        local f=lone()
        for level=1,3 do
            check(f.owner:bounds_checked() and f.owner:held_box(3)~=nil,"level "..level..": a whole check holds the set")
            f.owner:level_unloading()
            check(f.owner:held_box(3)==nil,"level "..level..": the unloading forgets it")
            f.world="level "..(level+1);f.owner:step()
            check(f.owner:held_box(3)==nil,"level "..level..": the next level holds none")
        end
        -- A whole check that ends after the unloading: it reads the level's name itself before it holds the set, so
        -- the set is held under the name it was checked under (the unloading forgot the old one). A step with nothing
        -- parked reads nothing and keeps it, and the one-tick check's read of the same name keeps it.
        f.owner:level_unloading()
        f.boxes()
        local reads=f.level_reads
        check(f.owner:bounds_checked() and f.owner:held_box(3)~=nil,"a whole check after the unloading holds a set")
        check(f.level_reads==reads+1,"the whole check read the level once: "..(f.level_reads-reads))
        f.owner:step()
        check(f.level_reads==reads+1 and f.owner:held_box(3)~=nil,"a step with nothing parked reads no level and keeps it")
        check(f.owner:held_box(1)~=nil and f.owner:held_box(3)~=nil,"the same name read for part 1 keeps it")
        -- Another name with no level event: part 1's read forgets the set before a Mount uses it.
        f.world="a level with no event"
        check(f.owner:held_box(1)==nil and f.owner:held_box(3)==nil,"another name read for part 1 forgets it")
        f.owner:unload()
    end)

    case("an unloading inside any of the parked bike's own SDK calls drops what was in flight and leaves it open",function()
        -- Each boundary is a call the parked bike makes: the level read and clock read of a leave's publication, a
        -- set in its publish loop, a ray of the settling, a removal of a clear. The unloading runs inside that call.
        for _,boundary in {"on_level","on_time","on_set","on_ray","on_remove","on_settle_set"} do
            for _,same in {false,true} do
                local f=lone()
                local fired=false
                local function unload_here() fired=true;check(f.owner:level_unloading()~=nil,"reentrant unloading returns") end
                if boundary=="on_ray" then
                    check(f.leave(),"the bike is drawn before its settling")
                    f.now+=500;f.on_ray=unload_here;f.owner:step()
                elseif boundary=="on_settle_set" then
                    check(f.leave(),"the bike is drawn before its settling")
                    f.now+=500;f.on_set=unload_here;f.owner:step()
                elseif boundary=="on_remove" then
                    check(f.leave(),"the bike is drawn before the clear")
                    f.on_remove=unload_here;f.owner:clear()
                else
                    f[boundary]=unload_here
                    check(not f.leave(),boundary..": the publication in flight is refused")
                end
                check(fired,boundary..": the unloading ran inside the call")
                check(not f.drawn() and not f.owner:status().visible and not f.owner:status().pending,
                    boundary..": nothing of the old world is drawn or pending")
                if not same then f.world="next level" end
                f.quiet(boundary..": no later step publishes or settles the old candidate")
                check(not f.leave(),boundary..": nor does a leave of the ride from before")
                check(not f.owner:resume(),boundary..": nor a resume")
                f.mount()
                check(f.leave() and f.drawn(),boundary..": still open: a later ride leaves its bike")
                f.owner:unload()
            end
        end
    end)

    case("an unloading between a Mount's suspend and its resume or clear: nothing old comes back",function()
        for _,ending in {"resume","clear then leave","same name"} do
            local f=lone()
            check(f.leave() and f.drawn(),"the bike is drawn")
            f.owner:suspend()
            check(not f.drawn(),ending..": the Mount removed it")
            f.owner:level_unloading()
            if ending~="same name" then f.world="next level" end
            f.owner:step()
            if ending=="resume" then
                check(not f.owner:resume(),"a refused Mount after the unloading restores nothing")
            else
                f.owner:clear()
                -- The ride this Mount began ends: Core passes the level read at the Mount's arm.
                check(not f.leave("first level"),ending..": its leave with the old level's name is refused")
                check(not f.leave(f.world),ending..": and with the next level's name too, as its Mount suspended before")
            end
            f.quiet(ending..": nothing is drawn later")
            f.mount()
            check(f.leave() and f.drawn(),ending..": the next Mount's ride leaves its bike")
            f.owner:unload()
        end
    end)

    case("a level unloads while riding, then the ride stops: its leave is refused",function()
        -- Core sets T.level when the Mount arms (bike_runtime_core.lua) and passes it to leave when the ride stops.
        for _,order in {"no read","another name","same name"} do
            local f=lone()
            f.mount()
            f.owner:level_unloading()
            if order=="another name" then f.world="next level";f.owner:step()
            elseif order=="same name" then f.owner:step() end
            check(not f.leave("first level") and not f.drawn(),order..": the ride's bike is not parked")
            f.quiet(order..": nor later")
            f.owner:unload()
        end
    end)

    case("a removal that raises at the unloading stays owed, and step retries it at most once a RETRY_MS",function()
        local f=lone()
        check(f.leave() and f.drawn(),"the bike is drawn")
        f.remove_error=12
        check(f.owner:level_unloading()==false,"the unloading says a removal is owed")
        check(f.sets[12]~=nil and f.owner:status().cleanup_pending and f.owner:status().visible,
            "the part whose removal raised is still drawn, and owed")
        -- The first step retries at once, and the next name read clears again.
        local tries=f.removed[12]
        f.world="next level";f.now+=16;f.owner:step()
        check(f.removed[12]>tries,"the first step after the unloading retries it")
        tries=f.removed[12]
        for _=1,30 do f.now+=16;f.owner:step() end
        check(f.removed[12]==tries and f.owner:status().cleanup_pending,"no retry inside the next 500 ms: "..(f.removed[12]-tries))
        f.now+=20;f.owner:step()
        check(f.removed[12]==tries+1 and f.owner:status().cleanup_pending,"one retry after 500 ms")
        -- A clock that goes back further than the bound does not stop the retries.
        f.now-=5000;f.owner:step()
        check(f.removed[12]==tries+2,"a clock gone back retries at once")
        f.remove_error=nil;f.now+=500;f.owner:step()
        check(f.sets[12]==nil and not f.drawn() and not f.owner:status().cleanup_pending,"the retry that succeeds discharges it")
        local calls=f.remove_calls
        for _=1,40 do f.now+=500;f.owner:step() end
        check(f.remove_calls==calls,"nothing owed: no more removals")
        f.mount()
        check(f.leave() and f.drawn(),"the next level's ride leaves its bike")
        f.owner:unload()
    end)

    case("owed removals block nothing old: a Mount's suspend refuses while one is owed, as before",function()
        local f=lone()
        check(f.leave(),"drawn")
        f.remove_error=12
        f.owner:level_unloading()
        f.owner:step()
        check(not pcall(f.owner.suspend,f.owner),"Spawn's suspend raises while an old part is owed, so it creates nothing")
        f.remove_error=nil;f.now+=500;f.owner:step()
        check(pcall(f.owner.suspend,f.owner) and not f.owner:status().cleanup_pending,"once removed, the Mount goes on")
        f.owner:unload()
    end)

    case("the plugin's unload still closes the parked bike for good, also after unloadings",function()
        local f=lone()
        f.owner:level_unloading();f.world="next level";f.owner:step();f.mount()
        check(f.leave() and f.drawn(),"drawn in the next level")
        f.owner:unload()
        check(not f.drawn() and not f.owner:status().visible,"unload removes it")
        local reads,clocks,rays,sets=f.level_reads,f.clock_reads,f.queries,f.set_calls
        f.owner:level_unloading();f.owner:step();f.mount()
        check(not f.leave() and not f.owner:resume(),"a leave or resume after unload is refused, an unloading in between or not")
        for _=1,20 do f.now+=500;f.owner:step() end
        check(f.level_reads==reads and f.clock_reads==clocks and f.queries==rays and f.set_calls==sets,
            "a closed parked bike reads no level or clock and casts and sets nothing")
        -- A removal owed at unload is still discharged only by another unload, as before.
        local g=lone()
        check(g.leave(),"drawn")
        g.remove_error=12;g.owner:unload()
        check(g.owner:status().cleanup_pending,"owed after unload")
        local tries,clocks_at=g.removed[12],g.clock_reads
        g.owner:step()
        check(g.removed[12]==tries and g.clock_reads==clocks_at,"a closed parked bike's step retries nothing and reads no clock")
        g.owner:level_unloading()
        check(g.removed[12]==tries+1 and g.sets[12]~=nil and g.owner:status().cleanup_pending,
            "an unloading after unload asks for the owed removal again, which raised, and leaves it closed")
        g.remove_error=nil
        for _=1,3 do g.now+=500;g.owner:step() end
        check(g.removed[12]==tries+1 and g.sets[12]~=nil and g.owner:status().cleanup_pending,"steps of a closed object still retry nothing")
        g.owner:unload()
        check(not g.owner:status().cleanup_pending and g.sets[12]==nil,"the next unload discharges it")
    end)

    case("owed removals: retried while a Mount's suspend left the candidate suspended, fenced by an unload in the retry's clock read, and retried at once after an unloading",function()
        -- A suspend whose removal raised leaves the candidate suspended and an ID owed; step retries it.
        local f=lone()
        check(f.leave() and f.drawn(),"drawn")
        f.remove_error=12
        check(not pcall(f.owner.suspend,f.owner),"the suspend raises while part 12 is owed")
        check(f.owner:status().cleanup_pending,"owed while suspended")
        local tries=f.removed[12]
        f.now+=16;f.owner:step()
        check(f.removed[12]==tries+1,"step retries the owed removal while the candidate is suspended")
        f.remove_error=nil;f.now+=500;f.owner:step()
        check(f.sets[12]==nil and not f.owner:status().cleanup_pending,"and the retry that works discharges it")
        f.owner:unload()
        -- The plugin's unload inside the retry's clock read: the retry makes no removal of its own after it.
        local g=lone()
        check(g.leave(),"drawn")
        g.remove_error=12
        g.owner:level_unloading()
        tries=g.removed[12]
        g.on_time=function() g.owner:unload() end
        g.now+=16;g.owner:step()
        check(g.removed[12]==tries+1,"only the unload's own removal of part 12, none from the fenced retry: "..(g.removed[12]-tries))
        -- An unloading while a retry window is open, and then no level name for a while (as between the Splash level's
        -- unloading and the play level): with no name read there is no clear, so only retry_owed retries, and the
        -- step after the unloading retries at once, not 500 ms after the earlier retry.
        local h=lone()
        check(h.leave(),"drawn")
        h.remove_error=12
        h.owner:level_unloading()
        h.world=nil
        h.now+=16;h.owner:step()
        tries=h.removed[12]
        h.now+=100
        h.owner:level_unloading()
        check(h.removed[12]==tries+1,"the second unloading asks again")
        h.owner:step()
        check(h.removed[12]==tries+2,"the step after it retries at once: "..(h.removed[12]-tries))
        h.now+=16;h.owner:step()
        check(h.removed[12]==tries+2,"and then waits its 500 ms again")
        h.owner:unload()
    end)

    case("inside the unloading's removals the old candidate and the held set are already gone",function()
        local f=lone()
        check(f.owner:bounds_checked(),"a set is held")
        check(f.leave() and f.drawn(),"drawn")
        local seen
        f.on_remove=function()
            local st=f.owner:status()
            seen={cleanup_pending=st.cleanup_pending,pending=st.pending,settled=st.settled,held=f.owner:held_box(3)~=nil,
                leave=f.leave(),resume=f.owner:resume()}
        end
        f.owner:level_unloading()
        check(seen~=nil,"the hook ran inside a removal")
        check(seen.cleanup_pending and not seen.pending and not seen.settled,"no candidate is current while the removals run")
        check(not seen.held,"the held set is forgotten before the removals")
        check(not seen.leave and not seen.resume,"a leave or resume from inside a removal is refused")
        f.world="next level";f.owner:step()
        f.quiet("nothing old later")
        f.owner:unload()
    end)

    -- The game's order from the plugin's load on the real main.lua: the Splash level and its unloading, 4188 idle ticks,
    -- Mount 1, a ride and its end, idle, Mount 2, a ride and its end, a refused Mount, the play level's unloading with a
    -- bike parked and its loading under the same name, then Mount 3, a ride and its end, and Mount 4 (Core refuses a
    -- Mount after another name; see the first case). Each span keeps the parked bike's SDK calls and Spawn's box reads.
    local function full_order(same_call)
        local g=game()
        local w=g.w
        local spans,by={},{}
        local function span(label,fn)
            local s={label=label,from=#g.rows,bounds=#g.bounds,tick=w.tick_n}
            fn()
            s.to,s.bounds_to,s.tick_to=#g.rows,#g.bounds,w.tick_n
            spans[#spans+1]=s;by[label]=s
        end
        local function back() for _=1,4000 do w.tick();if w.entry:status().phase=="skateboard" then return end end;error("no Return") end
        local function ride(n)
            span("ride "..n,function() w.ride_ms(500) end)
            span("ride "..n.."'s end",function() w.callbacks.action("bmx_return");back() end)
        end
        span("load to Mount 1",function() g.start(same_call) end)
        span("Mount 1",function() g.mount("Mount 1") end)
        ride(1)
        span("idle 1",function() w.tick(400) end)
        span("Mount 2",function() g.mount("Mount 2") end)
        ride(2)
        span("idle 2",function() w.tick(70) end)
        span("refused Mount",function()
            w.refuse_create=true
            local creates=g.creates
            w.callbacks.action("bmx_mount_pad")
            for _=1,600 do w.tick();if g.creates>creates and w.parked:status().visible then break end end
            w.refuse_create=false
        end)
        span("idle 3",function() w.tick(200) end)
        span("the level's unloading",function()
            if same_call then w.level=PLAY;g.level_changed(PLAY,PLAY)
            else w.level=nil;g.level_changed(PLAY,"");w.tick(3);w.level=PLAY;g.level_changed("",PLAY) end
        end)
        span("idle in the next level",function() w.tick(4188) end)
        span("Mount 3",function() g.mount("Mount 3") end)
        ride(3)
        span("idle 4",function() w.tick(70) end)
        span("Mount 4",function() g.mount("Mount 4") end)
        return g,spans,by
    end
    local function rows_of(g,s) local out={};for n=s.from+1,s.to do out[#out+1]=g.rows[n] end;return out end
    -- "method: call" counts of a span's rows, in first-seen order.
    local function tally(rows)
        local n,order={},{}
        for _,r in rows do
            local key=r.method..": "..string.gsub(string.gsub(r.call,"^entities%.set (%d+) .*$","entities.set"),"^entities%.remove (%d+)$","entities.remove")
            if not n[key] then n[key]=0;order[#order+1]=key end
            n[key]+=1
        end
        local parts={}
        for _,k in order do parts[#parts+1]=n[k].."x "..k end
        return table.concat(parts,", "),n
    end

    case("P1 quiet: in the game's order the parked bike makes no SDK call while no bike is parked, but its model check's and leave's reads",function()
        for _,same_call in {false,true} do
            local how=same_call and "unloading and loaded in one call" or "unloading, then loaded later"
            local g,spans,by=full_order(same_call)
            local trace={}
            for _,s in spans do
                local rows=rows_of(g,s)
                -- Ticks of the same calls in a row are printed once, relative to the span's first tick.
                local ticks,list={},{}
                for _,r in rows do if not ticks[r.tick] then ticks[r.tick]={};list[#list+1]=r.tick end;table.insert(ticks[r.tick],r) end
                local lines,prev,from_t,to_t={},nil,nil,nil
                local function flush() if prev then lines[#lines+1]="    +"..(from_t-s.tick)..(to_t~=from_t and "..+"..(to_t-s.tick) or "")..": "..prev end end
                for _,t in list do
                    local text=tally(ticks[t])
                    if text==prev and t==to_t+1 then to_t=t else flush();prev,from_t,to_t=text,t,t end
                end
                flush()
                trace[#trace+1]="  "..s.label.." (ticks "..(s.tick+1).." to "..s.tick_to.."): "..(#rows==0 and "none" or #rows.." calls\n"..table.concat(lines,"\n"))
            end
            print("parked_level_tests game order ("..how.."):\n"..table.concat(trace,"\n"))
            -- No call at all from the load to Mount 1's model check, while riding, and from the unloading's own
            -- removals to the next Mount's model check.
            for _,label in {"load to Mount 1","ride 1","ride 2","ride 3","idle in the next level"} do
                check(by[label].to==by[label].from,how..": "..label..": no SDK call: "..tally(rows_of(g,by[label])))
            end
            local unloading=tally(rows_of(g,by["the level's unloading"]))
            check(unloading=="8x level_unloading: entities.remove",how..": the unloading's own removals only: "..unloading)
            -- A Mount with no set held: its whole check's one level read, nothing else.
            for _,label in {"Mount 1","Mount 3"} do
                local text=tally(rows_of(g,by[label]))
                check(text=="1x bounds_checked: level.current",how..": "..label..": "..text)
            end
            -- A Mount with a bike parked and a set held: the one-tick check's two reads in one tick, the suspend's eight
            -- removals, and the parked bike's step reading the level each tick until Spawn's clear.
            for _,label in {"Mount 2","Mount 4"} do
                local rows=rows_of(g,by[label])
                local text,n=tally(rows)
                local held_ticks={}
                for _,r in rows do if r.method=="held_box" then held_ticks[r.tick]=true end end
                local count=0;for _ in held_ticks do count+=1 end
                check(n["held_box: level.current"]==2 and count==1 and n["suspend: entities.remove"]==8 and n["bounds_checked: level.current"]==nil,
                    how..": "..label..": "..text)
                for _,r in rows do check(r.method~="step" or r.parked,how..": "..label..": step calls only while parked") end
            end
            local refused=tally(rows_of(g,by["refused Mount"]))
            local _,rn=tally(rows_of(g,by["refused Mount"]))
            check(rn["held_box: level.current"]==2 and rn["suspend: entities.remove"]==8 and rn["resume: level.current"]==1
                and rn["resume: time.now"]==1 and rn["resume: entities.set"]==8,how..": the refused Mount: "..refused)
            -- A ride's end: leave's one read, one clock read and eight sets, then step's settle in the same tick.
            for n=1,3 do
                local rows=rows_of(g,by["ride "..n.."'s end"])
                local _,c=tally(rows)
                check(c["leave: level.current"]==1 and c["leave: time.now"]==1 and c["leave: entities.set"]==8
                    and c["step: world.raycast"]==5,how..": ride "..n.."'s end: "..tally(rows))
            end
            -- Over the whole order: step calls only while a bike is parked, and the only level reads without one are
            -- the model check's and leave's.
            local reads={}
            for _,r in g.rows do
                check(r.method~="step" or r.parked,how..": a step call with no bike parked: "..r.call.." at tick "..r.tick)
                if r.call=="level.current" and not r.parked then
                    reads[r.method]=(reads[r.method] or 0)+1
                    check(r.method=="bounds_checked" or r.method=="held_box" or r.method=="leave",
                        how..": a level read with no bike parked by "..r.method)
                end
            end
            check(reads.bounds_checked==2 and reads.leave==3 and (reads.held_box or 0)==0,
                how..": level reads with no bike parked: bounds_checked "..tostring(reads.bounds_checked).." leave "..tostring(reads.leave)
                .." held_box "..tostring(reads.held_box))
        end
    end)

    case("P2 the held set in the game's order: the whole check and the one-tick check per Mount, as at bd622e22",function()
        for _,same_call in {false,true} do
            local how=same_call and "unloading and loaded in one call" or "unloading, then loaded later"
            local g,spans,by=full_order(same_call)
            local kinds={}
            for _,label in {"Mount 1","Mount 2","refused Mount","Mount 3","Mount 4"} do
                local s=by[label]
                kinds[#kinds+1]=label.." "..g.check_kind(s.bounds,s.bounds_to)
            end
            local text=table.concat(kinds,", ")
            -- The first leave, after Mount 1's whole check, keeps the set: Mount 2 takes the one-tick check, as in trial
            -- t176 (2026-11-19: spawning 19 ms in 1 tick). The unloading forgets it: Mount 3 checks every part.
            check(text=="Mount 1 whole, Mount 2 one tick, refused Mount one tick, Mount 3 whole, Mount 4 one tick",how..": "..text)
        end
    end)

    case("P4 a parked bike, pending or settled, in a level whose name changes with no event is removed",function()
        for _,state in {"pending","settled"} do
            local f=lone()
            -- Pending: the set of part 12 refused, so 9 to 11 are drawn and 9 to 12 asked for.
            if state=="pending" then f.refuse_set=12 end
            f.leave()
            if state=="settled" then f.now+=500;f.owner:step();check(f.owner:status().settled,"settled") end
            check(state=="settled" or f.owner:status().pending and f.drawn(),state..": pending")
            local removes=f.remove_calls
            f.world="a level with no event"
            f.now+=500;f.owner:step()
            f.refuse_set=nil
            local want=state=="pending" and 4 or 8
            check(f.remove_calls-removes==want and not f.drawn() and not f.owner:status().visible and not f.owner:status().pending
                and not f.owner:status().cleanup_pending,state..": the step's read of another name removes it: "..(f.remove_calls-removes))
            f.quiet(state..": nothing comes back")
            f.owner:unload()
        end
    end)

    case("with nothing parked or owed step makes no SDK call; with removals owed it retries them and reads no level",function()
        local f=lone()
        local function counts() return f.level_reads+f.clock_reads+f.queries+f.set_calls+f.remove_calls end
        local before=counts()
        for _=1,50 do f.now+=16;f.owner:step() end
        check(counts()==before,"a new parked bike: no call in 50 steps")
        check(f.leave(),"drawn")
        f.mount()
        before=counts()
        for _=1,50 do f.now+=16;f.owner:step() end
        check(counts()==before,"after a Mount's clear: no call in 50 steps")
        check(f.leave(),"drawn again")
        f.owner:level_unloading()
        before=counts()
        for _=1,50 do f.now+=16;f.owner:step() end
        check(counts()==before,"after an unloading: no call in 50 steps")
        -- Owed: only the retry's clock read and removal, no level read.
        check(f.leave()==false,"the unloading refuses the ride from before")
        f.mount()
        check(f.leave(),"drawn in the next level")
        f.remove_error=12
        f.owner:level_unloading()
        local reads,clocks,tries=f.level_reads,f.clock_reads,f.removed[12]
        f.now+=16;f.owner:step()
        check(f.level_reads==reads and f.clock_reads==clocks+1 and f.removed[12]==tries+1,"the owed removal retried, no level read")
        f.remove_error=nil;f.now+=500;f.owner:step()
        check(not f.owner:status().cleanup_pending,"discharged")
        before=counts()
        for _=1,50 do f.now+=16;f.owner:step() end
        check(counts()==before and f.level_reads==reads,"then no call again")
        f.owner:unload()
    end)

    case("the level is read where it is needed: leave, bounds_checked and held_box for part 1",function()
        local f=lone()
        local reads=f.level_reads
        check(reads==0,"making the parked bike and its first step read no level: "..reads)
        -- held_box with no set held reads nothing; with one held, part 1 reads and the others do not.
        check(f.owner:held_box(1)==nil and f.level_reads==0,"no set held: no read")
        check(f.owner:bounds_checked() and f.level_reads==1,"the whole check reads once")
        for part=2,8 do f.owner:held_box(part) end
        check(f.level_reads==1,"parts 2 to 8 read nothing")
        check(f.owner:held_box(1)~=nil and f.level_reads==2,"part 1 reads once")
        -- A leave reads once, before it compares Core's level with its own; one refused for another reason reads nothing.
        check(not f.owner:leave(f.sample,nil,"") and f.level_reads==2,"a leave with no level from Core reads nothing")
        check(f.leave() and f.level_reads==3,"a leave reads once: "..(f.level_reads-2))
        check(not f.leave("another level"),"Core's level differs from the one read: refused")
        -- An unloading inside the leave's read refuses the leave.
        f.mount()
        f.on_level=function() f.owner:level_unloading() end
        check(not f.leave() and not f.drawn(),"an unloading inside leave's read refuses it")
        -- Closed, nothing reads the level.
        f.owner:unload()
        reads=f.level_reads
        f.boxes()
        check(f.owner:bounds_checked() and f.owner:held_box(1)~=nil and f.level_reads==reads,"a closed parked bike holds the set and reads no level")
    end)

    case("a set held while the name cannot be read is held under the last name read, and the first name read decides",function()
        -- No name read yet: held under none, so the first readable name forgets it (as when step read the level each tick).
        local f=lone()
        f.world=nil
        check(f.owner:bounds_checked() and f.owner:held_box(1)~=nil and f.owner:held_box(3)~=nil,"held; part 1's unreadable name keeps it")
        f.world="first level"
        check(f.owner:held_box(1)==nil,"the first name read forgets a set held under none")
        -- A name read, then an unreadable one at the whole check: held under the name read.
        check(f.owner:bounds_checked() and f.owner:held_box(1)~=nil,"held under first level")
        f.world=nil
        f.boxes()
        check(f.owner:bounds_checked() and f.owner:held_box(1)~=nil,"an unreadable name at the whole check holds it under the last name")
        f.world="first level"
        check(f.owner:held_box(1)~=nil,"the same name later keeps it")
        f.world="another level"
        check(f.owner:held_box(1)==nil,"another name forgets it")
        -- An unloading inside the whole check's read: the check was made in the old world, nothing is held.
        f.boxes()
        f.on_level=function() f.owner:level_unloading() end
        check(f.owner:bounds_checked()==false and f.owner:held_box(3)==nil,"an unloading inside the read holds nothing")
        f.owner:unload()
    end)

    case("the parked bike's SDK calls tick by tick through one cycle in the game's order, printed for the trial",function()
        -- What the parked bike asks of the SDK that the closed one of trials t158 to t173 never asked: from the end of
        -- the first ride to the second Mount, then a refused Mount. Ticks of the same calls in a row are printed once.
        local g=game()
        local w=g.w
        g.start(false)
        local idle_from=#g.rows
        local idle_ticks=w.tick_n
        g.mount("Mount 1")
        w.ride_ms(500)
        local ride_from=#g.rows
        w.callbacks.action("bmx_return")
        for _=1,4000 do w.tick();if w.entry:status().phase=="skateboard" then break end end
        w.tick(400)
        local mount_from=#g.rows
        g.mount("Mount 2")
        g.ride_and_return()
        w.tick(70)
        local refused_from=#g.rows
        w.refuse_create=true
        local creates=g.creates
        w.callbacks.action("bmx_mount_pad")
        for _=1,600 do w.tick();if g.creates>creates and w.parked:status().visible then break end end
        w.tick(70)
        local function summary(a,b,label)
            local by,first,last={},nil,nil
            for n=a+1,b do
                local r=g.rows[n]
                by[r.tick]=by[r.tick] or {}
                table.insert(by[r.tick],r.call)
                first=first or r.tick;last=r.tick
            end
            if not first then return label..": none" end
            local out,prev,run_from,run_to={},nil,nil,nil
            local function flush()
                if prev==nil then return end
                local span=run_from==run_to and ("+"..(run_from-first)) or ("+"..(run_from-first).."..+"..(run_to-first))
                out[#out+1]="  "..span..": "..prev
            end
            for t=first,last do
                local calls=by[t]
                local text
                if calls then
                    local counts,order={},{}
                    for _,c in calls do
                        local key=string.gsub(c,"^entities%.(%a+) (%d+) ","entities.%1 id ")
                        key=string.gsub(key,"^entities%.remove (%d+)$","entities.remove id")
                        if not counts[key] then counts[key]=0;order[#order+1]=key end
                        counts[key]+=1
                    end
                    local parts={}
                    for _,k in order do parts[#parts+1]=(counts[k]>1 and counts[k].."x " or "")..k end
                    text=table.concat(parts,", ")
                else text="(nothing)" end
                if text==prev then run_to=t else flush();prev,run_from,run_to=text,t,t end
            end
            flush()
            return label.." (first at tick "..first..")\n"..table.concat(out,"\n")
        end
        local text=table.concat({
            summary(idle_from,ride_from,"idle in the play level and Mount 1 (from tick "..idle_ticks..")"),
            summary(ride_from,mount_from,"ride 1's end and the ticks after it"),
            summary(mount_from,refused_from,"Mount 2, its ride and its end"),
            summary(refused_from,#g.rows,"a refused Mount")},"\n")
        print("parked_level_tests trace:\n"..text)
        check(#g.rows>0,"the trace has the parked bike's calls")
    end)

    return {cases=cases,assertions=assertions,native_authority=false,constructed=true}
end
return T
