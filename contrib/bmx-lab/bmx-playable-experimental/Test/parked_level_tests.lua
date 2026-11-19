-- The parked bike (plugin/parked_bike.lua) across a level's unloading. Trial t161 (2026-11-18, TRIAL_HELD log lines)
-- found that the SDK fires level_unloading for the Splash level about 3 s after the plugin loads and over a minute
-- before the first Mount; main.lua's handler then closed the parked bike for the launch, so the bike a ride leaves
-- behind was never drawn in the game. The first cases replay that order on the real main.lua, Entry, facade, Core,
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
    for k,v in pairs(P) do
        if type(v)=="function" then
            P[k]=function(...)
                g.depth+=1
                local r=table.pack(pcall(v,...))
                g.depth-=1
                if not r[1] then error(r[2],0) end
                return table.unpack(r,2,r.n)
            end
        end
    end
    local function note(text) if g.depth>0 then g.rows[#g.rows+1]={tick=w.tick_n,call=text} end end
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
    -- Plugin::level_changed (plugin_vm.cpp).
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
            g.level_changed(SPLASH,PLAY);w.level=PLAY
        else
            g.level_changed(SPLASH,"");w.level=nil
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
                    g.level_changed(previous,next_name);w.level=next_name
                else
                    g.level_changed(previous,"");w.level=nil;w.tick(3);w.level=next_name;g.level_changed("",next_name)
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
        -- A whole check that ends after the unloading and before the next name is read, which is the same name: the
        -- unloading forgot the name, so that read is a change and forgets the set too.
        f.owner:level_unloading()
        f.boxes()
        check(f.owner:bounds_checked() and f.owner:held_box(3)~=nil,"a whole check between the unloading and the next read holds a set")
        f.owner:step()
        check(f.owner:held_box(3)==nil,"the next read of the same name forgets it")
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
