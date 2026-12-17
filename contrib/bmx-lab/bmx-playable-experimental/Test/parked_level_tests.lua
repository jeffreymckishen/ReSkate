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
local M=require("./force_math")
local G=require("./bike_geometry")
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
    -- g.drawn: the matrix each parked ID is drawn with now; g.left: the sample the last leave was given.
    g.drawn={}
    for k,v in pairs(P) do
        if type(v)=="function" then
            P[k]=function(...)
                g.depth+=1
                local outer=g.method;g.method=g.method or k
                if k=="leave" then g.left=select(2,...) end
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
            g.drawn[id]=table.clone(transform.matrix)
        end
        return set(id,blueprint,transform,a,b,options)
    end
    function R.entities.remove(id)
        if g.depth>0 then note("entities.remove "..id);g.seq[#g.seq+1]="remove "..id;g.drawn[id]=nil end
        return remove(id)
    end
    -- g.blank_check: the name cannot be read inside the parked bike's bounds_checked (Spawn's whole check), and only
    -- there. CONSTRUCTED: the SDK gives an empty name only between an unloading and the next load (plugin_api.cpp level).
    function R.level.current()
        note("level.current")
        if g.blank_check and g.method=="bounds_checked" then return {name=""} end
        return current()
    end
    function R.time.now() note("time.now");return now() end
    local get=R.skater.get
    function R.skater.get(...) note("skater.get");return get(...) end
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
-- The parked bike alone on ground y = b*dx + c*dz about root (4,0,6), unless f.ground(x,z,y,n) says otherwise (nil: a
-- miss; n counts the rays of the current step). Every ray's x,z is kept in f.rays and each step's ray count in
-- f.per_step; f.on_ray(n) runs inside the step's n-th ray. The eight parts' boxes are constructed (o.boxes: one
-- {low,high} a part instead), the bike stopped at root (o.root, unless given) with yaw o.yaw. CONSTRUCTED: all of it.
local function laid(o)
    o=o or {}
    local f={now=0,rays={},per_step={},sets={},set_calls=0,removes=0,world="flat level",b=o.b or 0,c=o.c or 0,yaw=o.yaw or 0,n=0}
    f.root=o.root and table.clone(o.root) or {4,0,6}
    local api={level={},time={},entities={},world={}}
    -- f.trace: when a case sets it to a list, every SDK call is added to it in order, as text (round eight).
    local function note(text) if f.trace then f.trace[#f.trace+1]=text end end
    -- o.skater(f): what the SDK's skater.get gives, each read counted in f.rider_reads; f.on_rider runs once inside
    -- it. Without o.skater there is no skater table, as before.
    f.rider_reads=0
    if o.skater then
        api.skater={get=function()
            note("skater.get")
            f.rider_reads+=1
            local hook=f.on_rider;f.on_rider=nil
            if hook then hook() end
            return o.skater(f)
        end}
    end
    -- Each level and clock read counted, in f.level_reads and f.clock_reads.
    f.level_reads,f.clock_reads=0,0
    function api.level.current() note("level.current");f.level_reads+=1;return {name=f.world} end
    function api.time.now() note("time.now");f.clock_reads+=1;return f.now end
    function api.world.raycast(from)
        note(string.format("raycast %.4f %.4f",from.x,from.z))
        f.n+=1
        f.rays[#f.rays+1]={from.x,from.z}
        if f.on_ray then f.on_ray(f.n) end
        local y=f.b*(from.x-f.root[1])+f.c*(from.z-f.root[3])
        if f.ground then y=f.ground(from.x,from.z,y,f.n) end
        if y==nil then return nil end
        -- f.off(n): how far off its x the n-th ray's hit is reported.
        return vector.create(from.x+(f.off and f.off(f.n) or 0),y,from.z)
    end
    -- f.refuse_set: an ID whose set gives false.
    function api.entities.set(id,_,transform)
        note("entities.set "..id)
        f.set_calls+=1
        if f.refuse_set==id then return false end
        f.sets[id]=table.clone(transform.matrix);return true
    end
    -- f.removed: each ID's removals; f.remove_error: an ID whose removal raises.
    f.removed={}
    function api.entities.remove(id)
        note("entities.remove "..id)
        f.removes+=1;f.removed[id]=(f.removed[id] or 0)+1
        if f.remove_error==id then error("constructed removal unavailable") end
        f.sets[id]=nil
    end
    f.owner=Parked.new(api)
    f.low,f.high=o.low or {-.1,-.2,-.3},o.high or {.1,.2,.3}
    f.boxes=o.boxes
    for part=1,8 do
        local low,high=f.low,f.high
        if o.boxes then low,high=o.boxes[part][1],o.boxes[part][2] end
        f.owner:set_bounds(part,vector.create(unpack(low)),vector.create(unpack(high)))
    end
    local q={0,math.sin(f.yaw/2),0,math.cos(f.yaw/2)}
    local centre=M.add(f.root,M.turn(q,G.com))
    f.sample={position=vector.create(centre[1],centre[2],centre[3]),rotation=q}
    f.heading={math.sin(f.yaw),0,math.cos(f.yaw)}
    -- The side the bike has always reclined to: its top falls along -(up x heading) (heading +z: towards -x).
    f.side={-f.heading[3],0,f.heading[1]}
    function f.leave() return f.owner:leave(f.sample,nil,f.world) end
    function f.step() f.n=0;f.owner:step();f.per_step[#f.per_step+1]=f.n end
    -- Whether the n-th ray of a step was cast at one of the in-place spots, the ride's end and 0.6 m along x and z.
    function f.in_place(x,z)
        for _,o in {{0,0},{.6,0},{-.6,0},{0,.6},{0,-.6}} do
            if math.abs(x-f.root[1]-o[1])<1e-4 and math.abs(z-f.root[3]-o[2])<1e-4 then return true end
        end
        return false
    end
    function f.copy() local out={};for id=9,16 do out[id]=table.clone(f.sets[id]) end;return out end
    return f
end
-- Every box corner of the eight parked parts drawn by sets (boxes low, high), as {x,y,z}.
local function each_corner(sets,low,high,fn)
    for id=9,16 do
        local m=sets[id]
        for _,x in {low[1],high[1]} do for _,y in {low[2],high[2]} do for _,z in {low[3],high[3]} do
            fn({m[1]*x+m[5]*y+m[9]*z+m[13],m[2]*x+m[6]*y+m[10]*z+m[14],m[3]*x+m[7]*y+m[11]*z+m[15]})
        end end end
    end
end
-- The nearest and farthest corner from the upright plane through root along the heading, measured towards side, and
-- the lowest corner's height over the plane y = b*dx + c*dz through root, along its normal.
local function lying(sets,low,high,root,side,b,c)
    local near,far,gap=math.huge,-math.huge,math.huge
    local normal=M.unit({-(b or 0),1,-(c or 0)})
    each_corner(sets,low,high,function(p)
        local d=M.sub(p,root)
        local t=d[1]*side[1]+d[3]*side[3]
        near,far=math.min(near,t),math.max(far,t)
        gap=math.min(gap,(d[2]-(b or 0)*d[1]-(c or 0)*d[3])*normal[2])
    end)
    return near,far,gap
end
-- The eight parts' boxes of the shipped mesh in the bike's frame, as the review of 3caf45fb took them for its geometry
-- harness (night 7, checked there: the wheel boxes' radius is G.wheel_radius), less each part's origin, as Spawn's
-- whole check gives them to set_bounds. With them a side place's corners lie 0.0101 m (side 1) and 0.0111 m (side -1)
-- behind the ride's end to 1.0247 m beyond it across, and 0.7288 m either way along.
local SHIPPED={}
do
    local frame={
        {{-0.1544,0.2414,-0.4879},{0.1544,0.7026,0.3479}},{{-0.1544,0.2428,0.2684},{0.1544,0.7786,0.4873}},
        {{-0.0430,0.0,-0.7288},{0.0389,0.5261,-0.2028}},{{-0.0389,0.0001,0.2028},{0.0389,0.5260,0.7288}},
        {{-0.0694,0.1537,-0.2302},{0.0694,0.4667,0.0185}},{{-0.3296,0.7191,0.2315},{0.3296,0.9725,0.3557}},
        {{0.0668,0.1554,-0.0284},{0.1497,0.1717,0.0458}},{{-0.1497,0.4487,-0.2575},{-0.0668,0.4651,-0.1833}}}
    for part=1,8 do
        local origin=G.part_origins[part] or {0,0,0}
        SHIPPED[part]={M.sub(frame[part][1],origin),M.sub(frame[part][2],origin)}
    end
end
-- Every box corner of the eight parked parts drawn by sets, each part with its own box, as {x,y,z}.
local function each_box_corner(sets,boxes,fn)
    for id=9,16 do
        local m,box=sets[id],boxes[id-8]
        for _,x in {box[1][1],box[2][1]} do for _,y in {box[1][2],box[2][2]} do for _,z in {box[1][3],box[2][3]} do
            fn({m[1]*x+m[5]*y+m[9]*z+m[13],m[2]*x+m[6]*y+m[10]*z+m[14],m[3]*x+m[7]*y+m[11]*z+m[15]})
        end end end
    end
end
-- On flat ground at height floor: the corners' extent from root towards side (near, far) and along heading (back,
-- front), and the lowest corner's height over the ground.
local function lying_on(sets,boxes,root,side,heading,floor)
    local near,far,back,front,low=math.huge,-math.huge,math.huge,-math.huge,math.huge
    each_box_corner(sets,boxes,function(p)
        local dx,dz=p[1]-root[1],p[3]-root[3]
        local t,a=dx*side[1]+dz*side[3],dx*heading[1]+dz*heading[3]
        near,far,back,front=math.min(near,t),math.max(far,t),math.min(back,a),math.max(front,a)
        low=math.min(low,p[2]-floor)
    end)
    return near,far,back,front,low
end
-- How many of the rays i to j (all, unless given) were cast at the ride's end's own x,z, and the index of the first.
local function root_rays(f,i,j)
    local n,first=0,nil
    for k=i or 1,j or #f.rays do
        local r=f.rays[k]
        if math.abs(r[1]-f.root[1])<1e-3 and math.abs(r[2]-f.root[3])<1e-3 then n+=1;first=first or k end
    end
    return n,first
end
-- Trial t207 (2026-11-19, the plugin at 194a94b4, ReSkate.log): the ride ended by a crash ("Ride ended: hit something
-- at 5.9 m/s", line 634); the leave's root 620.931,199.342,1074.125, yaw 1.472 (line 642); all nineteen rays of the
-- settle, the one at the root among them, met level ground 0.598 m under the root (lines 645, 648, 651); the Return's
-- look found the rider at 621.092,199.586,1075.014 (line 643).
local T207={root={620.931,199.342,1074.125},yaw=1.472,floor=199.342-.598,rider={621.092,199.586,1075.014}}
-- Trial t361 (2026-11-19, the plugin at 2442bdf1 with the trial copy's log lines, ReSkate.log): "Ride ended: rider was
-- knocked down" (line 635); the leave's root 611.119,198.797,1102.947, yaw -0.232 (line 643); the seven rays met flat
-- ground 0.054 m under the root (line 647); the rider read at the lay at 611.018,199.633,1103.108 (line 645), and 60
-- ticks later at 610.148,198.852,1102.653 (line 651), lying on the ground to the first side.
local T361={root={611.119,198.797,1102.947},yaw=-.232,floor=198.797-.054,rider={611.018,199.633,1103.108},
    later={610.148,198.852,1102.653}}
-- Trial t359 (2026-11-19, the same plugin): "Ride ended: hit something at 4.6 m/s" (line 635); the leave's root
-- 621.822,199.377,1076.194, yaw -0.286 (line 643); level ground 0.634 m under it (lines 648, 649); the rider read at the
-- lay at 621.494,199.620,1077.027 (line 646).
local T359={root={621.822,199.377,1076.194},yaw=-.286,floor=199.377-.634,rider={621.494,199.620,1077.027}}
-- Trial t363's second ride (2026-11-19, the same plugin): the leave's root 623.362,198.739,1069.480, yaw 2.898 (line
-- 706); the rider read at the lay at 623.346,199.694,1069.544, on the line (line 708); the first side's ray at its far
-- front corner met a top 0.205 m over the root and its six others 0.005 m (line 710), so its plane was not taken
-- (residual 0.0770, line 711); the other side's seven met 0.005 m (line 712). 180 ticks after the lay the rider was
-- 0.118 m to the other side's side (line 728).
local T363={root={623.362,198.739,1069.480},yaw=2.898,floor=198.739+.005,rider={623.346,199.694,1069.544},step=.118}
-- Trial t374 (2026-11-19, the plugin at 5d05c995 with the trial copy's log lines, ReSkate.log): "Ride ended: rider was
-- knocked down" (line 634); the leave's root 603.504,199.632,1122.390, yaw -0.387 (line 642). The first attempt read
-- the rider on the line (line 644); each place's rays met the road 0.029 to 0.093 m under the ride's end but one or two
-- at 1.000 m, the height the rays start at (lines 646, 648, 650). The second, 0.5 s later, read the rider 0.052 m to
-- the first side and 2.422 m behind (line 653); every ray met 1.000 m but the first side's 1.02 m out and 0.73 m back,
-- 0.087 m under the ride's end (lines 655, 656). The screenshot chop-fall-05-020s shows a white box truck and the
-- rider lying on the road in front of it; that something was over the ride's end is from the rays, not the picture.
-- The 1.000 m the log gives, here 0.1 mm under where the rays start: step's ray takes no hit over its start, so a hit
-- the game reported there was at or under it.
local START=.9999
local T374={root={603.504,199.632,1122.390},yaw=-.387,
    first={{-.029,-.089,-.086,.036,START,-.030,-.029},{-.034,-.091,-.093,.028,START,-.033,-.035},{-.032,-.051,START,START,-.075}},
    -- Where each ray of the first attempt was cast, (across, along) from the ride's end as the log gives them (across
    -- negative to the first side).
    spots={{{-.94,0},{-.42,-.73},{-1.45,-.73},{-1.45,.73},{-.42,.73},{-.68,0},{-1.20,0}},
        {{.94,0},{.42,-.73},{1.46,-.73},{1.46,.73},{.42,.73},{.68,0},{1.20,0}},{{0,0},{.56,-.23},{-.56,.23},{.23,.56},{-.23,-.56}}}}
-- Trial t369 (the same plugin): "rider was knocked down" (line 638); the leave's root 618.799,198.721,1084.171, yaw
-- -0.298 (line 646); the rider read 0.351 m to the other side and 0.116 m behind (line 648); five of the first side's
-- rays met 1.000 m and the two at its back corners 0.023 m over the ride's end (line 650), the other side's seven
-- 0.023 m (line 652). The screenshot chop-fall-05-019s shows a bus with the rider lying under its front.
local T369={root={618.799,198.721,1084.171},yaw=-.298}
-- Trial t370 (the same plugin): "Ride ended: hit something at 4.3 m/s" (line 632); the leave's root
-- 622.396,199.424,1075.111, yaw -0.061 (line 640); every ray met level ground 0.680 m under it (lines 645, 646); the
-- rider read 0.209 m to the other side and 0.908 m behind as the bike was laid (line 643), then at the watch's reads 1
-- to 5 to the first side (lines 652, 656, 662 to 664), at rest at read 5.
local T370={root={622.396,199.424,1075.111},yaw=-.061,floor=199.424-.680,
    rider={{-.209,-.908},{.402,-.872},{.685,-.766},{.712,-.577},{.640,-.539},{.640,-.539}}}
-- parked_bike.lua's constants for where the bike is laid from the rider (LAY_CLEAR_M is set further down).
local ALONG_CLEAR_M,RIDER_AT_END_M,SIDE_PREFER_M=.42,.02,.05
-- A skater.get that reads a plain rider r_s towards the first side and r_a along the heading from the ride's end.
local function rider_at(r_s,r_a)
    return function(f)
        return {position=vector.create(f.root[1]+f.side[1]*r_s+f.heading[1]*r_a,f.root[2]+.5,f.root[3]+f.side[3]*r_s+f.heading[3]*r_a),heading=0}
    end
end
-- The rider position p from the ride's end as the parked bike works it out: the leave's root and heading from the
-- sample (parked_bike.lua leave), (rx,rz), and whether it is within RIDER_AT_END_M of the line along the heading.
local function as_read(f,p)
    local q,s=f.sample.rotation,f.sample.position
    local root=M.sub({s.x,s.y,s.z},M.turn(q,G.com))
    local forward=M.turn(q,{0,0,1})
    local yaw=math.atan2(forward[1],forward[3])
    local h={math.sin(yaw),0,math.cos(yaw)}
    local rx,rz=p.x-root[1],p.z-root[3]
    return rx,rz,root,h,math.abs(rx*h[3]-rz*h[1])<=RIDER_AT_END_M
end
-- The same box for all eight parts, as a list.
local function same_boxes(low,high) local out={};for part=1,8 do out[part]={low,high} end;return out end
-- The parked bike's settled matrices at commit 1 (the in-place settle the game ran in trials t176 to t178), for the
-- laid fixture in four cases, each number in full: the in-place fallback must give these exactly.
local GOLDEN={
    ["flat"]={{0.25881904510252074,0.96592582628906831,0,0,-0.96592582628906831,0.25881904510252074,0,0,0,0,1,0,4,0.16335639386009349,5.9999998092651365,1},{0.25881904510252074,0.96592582628906831,0,0,-0.96592582628906831,0.25881904510252074,0,0,0,0,1,0,4,0.16335639386009349,5.9999998092651365,1},{0.25881904510252068,0.96592582628906831,0,0,-0.96592582628906842,0.25881904510252074,0,0,0,0,1,0,3.7459348727146229,0.23143293954112068,5.5342090406567745,1},{0.25881904510252068,0.96592582628906842,0,0,-0.96592582628906842,0.25881904510252074,0,0,0,0,1,0,3.7459348047786811,0.23143295774450137,6.4657905778734985,1},{0.25881904510252079,0.9659258262890682,0,0,-0.96592582628906842,0.25881904510252074,0,0,0,0,0.99999999999999989,0,3.7003531652983925,0.24364652123293126,5.8941712320861699,1},{0.25881904510252074,0.96592582628906831,0,0,-0.96592582628906831,0.25881904510252074,0,0,0,0,1,0,4,0.16335639386009349,5.9999998092651365,1},{0.25881904510252074,0.96592582628906831,0,0,-0.96592582628906831,0.25881904510252074,0,0,0,0,1,0,4,0.16335639386009349,5.9999998092651365,1},{0.25881904510252074,0.96592582628906831,0,0,-0.96592582628906831,0.25881904510252074,0,0,0,0,1,0,4,0.16335639386009349,5.9999998092651365,1}},
    ["flat 127"]={{-0.1557611896205644,0.9659258262890682,-0.20670208009540497,0,0.5813086735113171,0.25881904510252074,0.7714226649462228,0,0.79863551004729283,-5.5511151231257827e-17,-0.60181502315204827,0,4.0000000013629604,0.16335639386009349,6.0000000577108059,1},{-0.1557611896205644,0.9659258262890682,-0.20670208009540497,0,0.5813086735113171,0.25881904510252074,0.7714226649462228,0,0.79863551004729283,-5.5511151231257827e-17,-0.60181502315204827,0,4.0000000013629604,0.16335639386009349,6.0000000577108059,1},{-0.15576118962056459,0.96592582628906831,-0.20670208009540492,0,0.58130867351131699,0.25881904510252085,0.77142266494622302,0,0.79863551004729272,-2.7755575615628914e-17,-0.60181502315204827,0,3.7809031637594779,0.23143293954112065,6.4832253724196454,1},{-0.15576118962056462,0.96592582628906842,-0.20670208009540492,0,0.58130867351131732,0.25881904510252074,0.77142266494622302,0,0.79863551004729261,0,-0.60181502315204871,0,4.5248973007700677,0.23143295774450134,5.922585662287597,1},{-0.15576118962056457,0.9659258262890682,-0.20670208009540497,0,0.58130867351131721,0.25881904510252052,0.7714226649462228,0,0.79863551004729261,-5.5511151231257827e-17,-0.60181502315204827,0,4.0958135084134426,0.24364652123293129,6.3029978880018893,1},{-0.1557611896205644,0.9659258262890682,-0.20670208009540497,0,0.5813086735113171,0.25881904510252074,0.7714226649462228,0,0.79863551004729283,-5.5511151231257827e-17,-0.60181502315204827,0,4.0000000013629604,0.16335639386009349,6.0000000577108059,1},{-0.1557611896205644,0.9659258262890682,-0.20670208009540497,0,0.5813086735113171,0.25881904510252074,0.7714226649462228,0,0.79863551004729283,-5.5511151231257827e-17,-0.60181502315204827,0,4.0000000013629604,0.16335639386009349,6.0000000577108059,1},{-0.1557611896205644,0.9659258262890682,-0.20670208009540497,0,0.5813086735113171,0.25881904510252074,0.7714226649462228,0,0.79863551004729283,-5.5511151231257827e-17,-0.60181502315204827,0,4.0000000013629604,0.16335639386009349,6.0000000577108059,1}},
    ["bank"]={{-0.13966183874114524,0.97708404183631659,-0.16062797386585517,0,-0.80023927683731289,-0.015833801435438222,0.59947175958421761,0,0.5831909383781072,0.21226414186317616,0.78411240487110789,0,4.0000000574881049,0.17384026420418755,5.999999769276334,1},{-0.13966183874114524,0.97708404183631659,-0.16062797386585517,0,-0.80023927683731289,-0.015833801435438222,0.59947175958421761,0,0.5831909383781072,0.21226414186317616,0.78411240487110789,0,4.0000000574881049,0.17384026420418755,5.999999769276334,1},{-0.13966183874114529,0.9770840418363167,-0.1606279738658552,0,-0.80023927683731277,-0.015833801435438055,0.59947175958421761,0,0.58319093837810709,0.21226414186317616,0.78411240487110789,0,3.5178701060082442,0.070804860030252423,5.79244505247157,1},{-0.13966183874114524,0.97708404183631647,-0.1606279738658552,0,-0.800239276837313,-0.015833801435438,0.5994717595842175,0,0.5831909383781072,0.21226414186317616,0.784112404871108,0,4.0611599605905866,0.26854621448950872,6.5229097341144247,1},{-0.13966183874114518,0.9770840418363167,-0.16062797386585514,0,-0.800239276837313,-0.015833801435438388,0.59947175958421761,0,0.58319093837810709,0.21226414186317619,0.78411240487110789,0,3.6900337780566077,0.1464647340550754,6.1029847381427347,1},{-0.13966183874114524,0.97708404183631659,-0.16062797386585517,0,-0.80023927683731289,-0.015833801435438222,0.59947175958421761,0,0.5831909383781072,0.21226414186317616,0.78411240487110789,0,4.0000000574881049,0.17384026420418755,5.999999769276334,1},{-0.13966183874114524,0.97708404183631659,-0.16062797386585517,0,-0.80023927683731289,-0.015833801435438222,0.59947175958421761,0,0.5831909383781072,0.21226414186317616,0.78411240487110789,0,4.0000000574881049,0.17384026420418755,5.999999769276334,1},{-0.13966183874114524,0.97708404183631659,-0.16062797386585517,0,-0.80023927683731289,-0.015833801435438222,0.59947175958421761,0,0.5831909383781072,0.21226414186317616,0.78411240487110789,0,4.0000000574881049,0.17384026420418755,5.999999769276334,1}},
    ["bank z"]={{-0.20753784841870604,0.85478137327093473,0.47568565816386543,0,0.77454179479213925,0.44060596643757099,-0.45381867575033324,0,-0.59750569000964882,0.27425387189366984,-0.75350631328305728,0,4.0000000722254168,0.17384029966305942,5.9999998486522497,1},{-0.20753784841870604,0.85478137327093473,0.47568565816386543,0,0.77454179479213925,0.44060596643757099,-0.45381867575033324,0,-0.59750569000964882,0.27425387189366984,-0.75350631328305728,0,4.0000000722254168,0.17384029966305942,5.9999998486522497,1},{-0.20753784841870615,0.85478137327093462,0.47568565816386527,0,0.77454179479213903,0.44060596643757094,-0.4538186757503333,0,-0.5975056900096487,0.27425387189366984,-0.75350631328305706,0,4.482038556495751,0.16198689656484044,6.2316093078988768,1},{-0.20753784841870598,0.85478137327093473,0.4756856581638656,0,0.77454179479213936,0.44060596643757099,-0.45381867575033324,0,-0.59750569000964893,0.2742538718936699,-0.75350631328305773,0,3.9254133417762538,0.41747677112008647,5.5296567063499547,1},{-0.20753784841870604,0.85478137327093484,0.47568565816386549,0,0.77454179479213947,0.44060596643757105,-0.45381867575033324,0,-0.5975056900096487,0.27425387189366984,-0.75350631328305728,0,4.3035094597438253,0.28149996526558474,5.9389599769410779,1},{-0.20753784841870604,0.85478137327093473,0.47568565816386543,0,0.77454179479213925,0.44060596643757099,-0.45381867575033324,0,-0.59750569000964882,0.27425387189366984,-0.75350631328305728,0,4.0000000722254168,0.17384029966305942,5.9999998486522497,1},{-0.20753784841870604,0.85478137327093473,0.47568565816386543,0,0.77454179479213925,0.44060596643757099,-0.45381867575033324,0,-0.59750569000964882,0.27425387189366984,-0.75350631328305728,0,4.0000000722254168,0.17384029966305942,5.9999998486522497,1},{-0.20753784841870604,0.85478137327093473,0.47568565816386543,0,0.77454179479213925,0.44060596643757099,-0.45381867575033324,0,-0.59750569000964882,0.27425387189366984,-0.75350631328305728,0,4.0000000722254168,0.17384029966305942,5.9999998486522497,1}},
}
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
            -- A ride's end: leave's one read, one clock read and eight sets, then step's settle in the same tick, which
            -- reads the rider once, in that tick; the watch's reads after it cast no ray.
            local settles={}
            for n=1,3 do
                local rows=rows_of(g,by["ride "..n.."'s end"])
                local _,c=tally(rows)
                check(c["leave: level.current"]==1 and c["leave: time.now"]==1 and c["leave: entities.set"]==8
                    and c["step: world.raycast"]==7 and (c["step: skater.get"] or 0)>=1,how..": ride "..n.."'s end: "..tally(rows))
                local ray_ticks,at={},nil
                for _,r in rows do if r.call=="world.raycast" then ray_ticks[r.tick]=true;at=at or r.tick end end
                local in_settle=0
                for _,r in rows do if r.call=="skater.get" and ray_ticks[r.tick] then in_settle+=1 end end
                check(in_settle==1 and next(ray_ticks,next(ray_ticks))==nil,how..": ride "..n.."'s end: one settle tick, one rider read in it")
                settles[n]=at
            end
            -- The rider is read in the settles and by the watch only (the chain's rider does not move, clear of the bike):
            -- after each settle one read every WATCH_TICKS ticks, from 30 to 480 ticks after it, or up to the next
            -- suspend (a Mount's) when that comes first, none after, and no ray but the settles'.
            local suspends={}
            for _,r in g.rows do if r.method=="suspend" and r.call~=nil then suspends[#suspends+1]=r.tick end end
            local reads,rays={},{}
            for _,r in g.rows do
                if r.call=="skater.get" then check(r.method=="step",how..": a rider read by "..r.method);reads[#reads+1]=r.tick end
                if r.call=="world.raycast" then rays[r.tick]=true end
            end
            local want={}
            for n=1,3 do
                local s=settles[n]
                local until_tick=math.huge
                for _,u in suspends do if u>s then until_tick=math.min(until_tick,u) end end
                want[#want+1]=s
                local k=0
                for i=1,16 do if s+30*i<until_tick then want[#want+1]=s+30*i;k+=1 end end
                print(how..": ride "..n.."'s end: settle at tick "..s..", "..k.." watch reads, the next suspend at tick "..tostring(until_tick))
                check(k>=2,how..": ride "..n.."'s end: the watch read before the next Mount: "..k)
            end
            check(#reads==#want,how..": rider reads "..#reads.." against "..#want..": "..table.concat(reads," "))
            for i,t in want do check(reads[i]==t,how..": rider read "..i.." at tick "..tostring(reads[i]).." against "..t) end
            for t in rays do
                check(t==settles[1] or t==settles[2] or t==settles[3],how..": a ray outside the settles at tick "..t)
            end
            local per={}
            for _,r in g.rows do if r.call=="skater.get" then per[r.tick]=(per[r.tick] or 0)+1;check(per[r.tick]==1,how..": one rider read a tick") end end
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
        -- No name read since the load: held under none. The set was checked since the load (an unloading would have
        -- forgotten it), so the first readable name is not evidence that it came from another level: kept.
        local f=lone()
        f.world=nil
        check(f.owner:bounds_checked() and f.owner:held_box(1)~=nil and f.owner:held_box(3)~=nil,"held; part 1's unreadable name keeps it")
        f.world="first level"
        check(f.owner:held_box(1)~=nil,"the first name read keeps a set held under none")
        f.world="another level"
        check(f.owner:held_box(1)==nil,"a second name read forgets it")
        f.world="first level"
        f.boxes()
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

    -- The lying bike beside where the ride ended (parked_bike.lua's settle): trials t176 to t178 (2026-11-19) showed it
    -- drawn through the rider's foot and board, who stands where the bike stood.
    local LAY_CLEAR_M=.42
    case("on the real main.lua, a ride's end on flat ground lays the bike beside it on its reclining side, every corner 0.42 m clear",function()
        for _,same_call in {false,true} do
            local how=same_call and "unloading and loaded in one call" or "unloading, then loaded later"
            local g=game()
            local w,P=g.w,g.w.parked
            g.start(same_call)
            g.mount("Mount 1")
            local at=#g.rows
            g.ride_and_return()
            check(P:status().settled and g.left,how..": settled after the ride's end")
            local q=g.left.rotation
            local root=M.sub({g.left.position.x,g.left.position.y,g.left.position.z},M.turn(q,G.com))
            local forward=M.turn(q,{0,0,1})
            local yaw=math.atan2(forward[1],forward[3])
            local heading={math.sin(yaw),0,math.cos(yaw)}
            local side={-heading[3],0,heading[1]}
            -- The chain's model: every part's box the wheels' size about its origin (remount_chain_fixture.lua).
            local r=G.wheel_radius
            -- Across from the ride's end; up from the chain's ground, y=0 everywhere.
            local near,far,gap=lying(g.drawn,{-.02,-r,-r},{.02,r,r},{root[1],0,root[3]},side)
            check(near>=LAY_CLEAR_M-1e-6 and near<=LAY_CLEAR_M+1e-6,how..": the nearest corner is 0.42 m across, on the reclining side: "..near)
            check(far>near,how..": the rest beyond it: "..far)
            -- Lying on that ground with the clearance.
            check(math.abs(gap-.015)<1e-6,how..": the lowest corner 15 mm over the ground: "..gap)
            local m=g.drawn[9]
            check(m[5]*side[1]+m[7]*side[3]>.9 and math.abs(m[6]-math.cos(math.rad(75)))<1e-6,how..": its top towards that side, reclined 75 degrees")
            local per={}
            for n=at+1,#g.rows do local row=g.rows[n];if row.call=="world.raycast" then per[row.tick]=(per[row.tick] or 0)+1 end end
            for tick,n in per do check(n<=19,how..": at most 19 rays in tick "..tick..": "..n) end
        end
    end)

    case("the other side is taken when the first side's ground is refused, a step, a miss or something high, and is its mirror image",function()
        for _,yaw in {0,math.rad(127),math.rad(-145)} do
            local first=laid({yaw=yaw})
            check(first.leave(),"drawn upright")
            first.now+=500;first.step()
            check(first.owner:status().settled and first.per_step[#first.per_step]==7,"flat ground: the first side on seven rays")
            local m1=first.copy()
            for _,kind in {"step","miss","high"} do
                local f=laid({yaw=yaw})
                f.ground=function(x,z,y,n)
                    local t=(x-f.root[1])*f.side[1]+(z-f.root[3])*f.side[3]
                    -- A 10 cm step under the far half of the first side; a miss at its third ray; something 0.5 m high
                    -- under its first, the footprint's centre. Nothing on the other side.
                    if kind=="step" and t>.8 then return y+.10 end
                    if kind=="miss" and n==3 then return nil end
                    if kind=="high" and n==1 then return y+.5 end
                    return y
                end
                check(f.leave(),kind..": drawn upright")
                f.now+=500;f.step()
                check(f.owner:status().settled,kind..": settled")
                local other={-f.side[1],0,-f.side[3]}
                local near,_,gap=lying(f.sets,f.low,f.high,f.root,other)
                check(math.abs(near-LAY_CLEAR_M)<1e-6 and math.abs(gap-.015)<1e-6,kind..": on the other side, 0.42 m across and 15 mm up: "..near.." "..gap)
                -- The mirror image: the heading kept, the top on the other side at the same height.
                local a,b=m1[9],f.sets[9]
                check(math.abs(a[9]-b[9])<1e-9 and math.abs(a[10]-b[10])<1e-9 and math.abs(a[11]-b[11])<1e-9,kind..": the heading is kept")
                local u1,u2={a[5],a[6],a[7]},{b[5],b[6],b[7]}
                local s=f.side
                local reflected=M.sub(u1,M.mul(s,2*M.dot(u1,s)))
                check(M.length(M.sub(u2,reflected))<1e-9 and M.dot(u2,s)<-.9,kind..": the top is the mirror of the first side's")
                check(f.per_step[#f.per_step]<=14,kind..": no in-place rays: "..f.per_step[#f.per_step])
            end
        end
    end)

    case("in place when both sides are refused, with exactly the matrices the in-place settle gave before",function()
        for name,o in {["flat"]={yaw=0},["flat 127"]={yaw=math.rad(127)},["bank"]={b=math.tan(math.rad(20)),yaw=.7},
            ["bank z"]={c=-math.tan(math.rad(20)),yaw=math.rad(-145)}} do
            local f=laid(o)
            f.ground=function(x,z,y) if f.in_place(x,z) then return y end;return nil end
            check(f.leave(),name..": drawn upright")
            local sets=f.set_calls
            f.now+=500;f.step()
            -- Round eight: in place passes within its limits of before, but no rider is read, so the rider is taken to be
            -- at the ride's end, at its feet: the first attempt lays nothing and keeps the place. The round's two
            -- moved-back attempts on the next two ticks find no ground under either side's first ray (none off the
            -- in-place spots), and the second lays the kept place: the same matrices, two ticks later.
            check(not f.owner:status().settled and f.per_step[#f.per_step]==7 and f.set_calls==sets,name..": each side refused at its first ray, then five in place, kept: "..f.per_step[#f.per_step])
            f.now+=16;f.step()
            check(not f.owner:status().settled and f.per_step[#f.per_step]==2 and f.set_calls==sets,name..": the half-length attempt, two rays, nothing laid")
            f.now+=16;f.step()
            check(f.owner:status().settled and f.per_step[#f.per_step]==2 and f.set_calls==sets+8,name..": the whole-length attempt, two rays, then the kept place laid: "..(f.set_calls-sets))
            local want=GOLDEN[name]
            for i,id in {9,10,11,12,13,14,15,16} do
                for k=1,16 do check(f.sets[id][k]==want[i][k],name..": part "..id.." entry "..k..": "..f.sets[id][k].." against "..want[i][k]) end
            end
        end
    end)

    case("nothing is settled when all three places are refused, the two moved-back attempts come on the next two ticks, and the next first attempt RETRY_MS later",function()
        local f=laid()
        f.ground=function() return nil end
        check(f.leave(),"drawn upright")
        local upright=f.copy()
        f.now+=500;f.step()
        check(not f.owner:status().settled and f.owner:status().visible and f.per_step[#f.per_step]==3,"one ray each, none passes: "..f.per_step[#f.per_step])
        for id=9,16 do for k=1,16 do check(f.sets[id][k]==upright[id][k],"the upright bike stays as it was") end end
        local rays=#f.rays
        -- Round seven: the next two ticks are the round's moved-back attempts, the two sides only, each refused at its
        -- first ray: two rays a tick, none of them in place's. Then nothing until RETRY_MS after the first attempt.
        for k=1,2 do
            f.now+=16;f.step()
            check(f.per_step[#f.per_step]==2 and not f.in_place(f.rays[#f.rays][1],f.rays[#f.rays][2])
                and not f.in_place(f.rays[#f.rays-1][1],f.rays[#f.rays-1][2]),"moved-back attempt "..k..": the two sides' first rays: "..f.per_step[#f.per_step])
        end
        for _=1,29 do f.now+=16;f.step() end
        check(#f.rays==rays+4,"no further ray inside the next 500 ms: "..(#f.rays-rays))
        f.now+=4;f.step()
        check(#f.rays==rays+4+3,"the next first attempt 500 ms after the last: "..(#f.rays-rays))
        f.ground=nil;f.now+=500;f.step()
        check(f.owner:status().settled,"ground that comes back settles it")
    end)

    case("each place refused at its fifth ray: 15 rays a first attempt, 10 a moved-back one",function()
        for _,yaw in {0,1.1} do
            local f=laid({yaw=yaw})
            f.ground=function(_,_,y,n) if n%5==0 then return nil end;return y end
            check(f.leave(),"drawn")
            -- Four rounds: a first attempt (two sides and in place, five rays each), then on each of the next two ticks
            -- a moved-back attempt (the two sides only, five rays each).
            for _=1,4 do f.now+=500;f.step();f.now+=16;f.step();f.now+=16;f.step() end
            for i,n in f.per_step do local want=(i-1)%3==0 and 15 or 10;check(n==want,"step "..i..": "..want.." rays: "..n) end
            check(#f.per_step==12 and not f.owner:status().settled,"nothing settled")
        end
    end)

    case("a sloped plane on each side: the side place lies on it, reclined 75 degrees from its normal, 15 mm over it",function()
        local k=math.tan(math.rad(20))
        for _,o in {{b=k,yaw=.7},{c=-k,yaw=math.rad(-145)},{b=k*.7,c=k*.7,yaw=2.2}} do
            for _,which in {"first","other"} do
                local f=laid(o)
                if which=="other" then f.ground=function(_,_,y,n) if n==1 then return nil end;return y end end
                check(f.leave(),"drawn")
                f.now+=500;f.step()
                check(f.owner:status().settled and f.per_step[1]==(which=="first" and 7 or 8),which..": settled on its side: "..f.per_step[1])
                local side=which=="first" and f.side or {-f.side[1],0,-f.side[3]}
                local near,_,gap=lying(f.sets,f.low,f.high,f.root,side,f.b,f.c)
                check(math.abs(gap-.015)<1e-6,which..": 15 mm over the slope: "..gap)
                -- The plane is fitted where the bike lies; the bike tilts with the slope, so its nearest corner moves
                -- off 0.42 m by what the tilt makes of the boxes' height across: 0.399 to 0.426 m in these six (0.279
                -- to 0.306 m while LAY_CLEAR_M was 0.30 m: the side is moved 0.12 m further, the tilt is the same).
                check(near>.39 and near<.44,which..": clear of the ride's end across: "..near)
                local normal=M.unit({-f.b,1,-f.c})
                local m=f.sets[9]
                check(math.abs(M.dot({m[5],m[6],m[7]},normal)-math.cos(math.rad(75)))<1e-6,which..": reclined 75 degrees from the slope's normal")
                local forward=M.unit(M.sub(f.heading,M.mul(normal,M.dot(f.heading,normal))))
                check(M.length(M.sub({m[9],m[10],m[11]},forward))<1e-6,which..": the heading follows the slope")
                check(M.dot({m[5],0,m[7]},side)>0,which..": its top towards its side")
            end
        end
    end)

    case("the level's unloading during either side's rays: nothing is settled or drawn, and no later ray",function()
        for _,which in {"first","other"} do
            local f=laid()
            local at=which=="first" and 3 or 4
            if which=="other" then f.ground=function(_,_,y,n) if n==1 then return nil end;return y end end
            f.on_ray=function(n) if n==at then f.owner:level_unloading() end end
            check(f.leave(),"drawn")
            f.now+=500;f.step()
            check(f.per_step[1]==at and next(f.sets)==nil and not f.owner:status().settled
                and not f.owner:status().pending,which..": stopped at the unloading's ray: "..f.per_step[1])
            f.on_ray=nil
            for _=1,20 do f.now+=500;f.step() end
            check(#f.rays==at and next(f.sets)==nil,which..": nothing later")
            f.owner:unload()
        end
    end)

    case("a refused Mount's resume restores the side place",function()
        for _,which in {"first","other"} do
            local f=laid({yaw=.4})
            if which=="other" then f.ground=function(_,_,y,n) if n==1 then return nil end;return y end end
            check(f.leave(),"drawn")
            f.now+=500;f.step()
            check(f.owner:status().settled,which..": settled")
            local placed=f.copy()
            f.owner:suspend()
            check(next(f.sets)==nil,which..": the Mount removed it")
            local rays=#f.rays
            check(f.owner:resume() and f.owner:status().settled,which..": resumed")
            for id=9,16 do for k=1,16 do check(f.sets[id][k]==placed[id][k],which..": the same side place") end end
            check(#f.rays==rays,which..": with no ray")
        end
    end)

    case("the mirrored recline: the bike's up axis on the other side, the heading kept",function()
        for _,yaw in {0,.7,math.rad(-145)} do
            local a,b=laid({yaw=yaw}),laid({yaw=yaw})
            b.ground=function(_,_,y,n) if n==1 then return nil end;return y end
            a.leave();b.leave();a.now+=500;b.now+=500;a.step();b.step()
            local ma,mb=a.sets[9],b.sets[9]
            check(M.dot({ma[5],ma[6],ma[7]},a.side)>.9 and M.dot({mb[5],mb[6],mb[7]},a.side)<-.9,"up axes on opposite sides")
            check(math.abs(ma[6]-mb[6])<1e-12,"the same recline from vertical")
            check(math.abs(ma[9]-mb[9])<1e-12 and math.abs(ma[10]-mb[10])<1e-12 and math.abs(ma[11]-mb[11])<1e-12,"the heading kept")
        end
    end)

    case("P2 with the name unreadable at every whole check: the next Mount still takes the one-tick check, as at bd622e22",function()
        -- bd622e22's step read the name on idle ticks, so a whole check that could not read it held the set under the
        -- name read before; here the set is held under none since the unloading, and the leave's first read keeps it.
        for _,same_call in {false,true} do
            local how=same_call and "unloading and loaded in one call" or "unloading, then loaded later"
            local g=game()
            g.blank_check=true
            local w=g.w
            local kinds={}
            local function mount(label)
                local from=#g.bounds
                g.mount(label)
                kinds[#kinds+1]=label.." "..g.check_kind(from,#g.bounds)
            end
            g.start(same_call)
            mount("Mount 1");g.ride_and_return();w.tick(70)
            mount("Mount 2");g.ride_and_return();w.tick(70)
            if same_call then w.level=PLAY;g.level_changed(PLAY,PLAY)
            else w.level=nil;g.level_changed(PLAY,"");w.tick(3);w.level=PLAY;g.level_changed("",PLAY) end
            w.tick(200)
            mount("Mount 3");g.ride_and_return();w.tick(70)
            mount("Mount 4")
            local text=table.concat(kinds,", ")
            check(text=="Mount 1 whole, Mount 2 one tick, Mount 3 whole, Mount 4 one tick",how..": "..text)
        end
    end)

    case("a set checked after an unloading while the name could not be read is kept by the first name read after it",function()
        local f=lone()
        check(f.leave(),"drawn in the first level")
        f.owner:level_unloading()
        f.world=nil
        f.mount()
        check(f.owner:bounds_checked(),"the next Mount's whole check holds the set, the name unreadable")
        f.world="next level"
        check(f.leave("next level") and f.drawn(),"its ride's end, the name read again, leaves its bike")
        check(f.owner:held_box(1)~=nil and f.owner:held_box(3)~=nil,"and the set is still held for the next Mount")
        f.owner:unload()
    end)

    case("a suspended bike's step still reads the level each tick: a name change while suspended removes it before any resume",function()
        local f=lone()
        check(f.leave() and f.drawn(),"drawn")
        f.owner:suspend()
        local reads=f.level_reads
        for _=1,3 do f.now+=16;f.owner:step() end
        check(f.level_reads==reads+3,"three steps, three level reads: "..(f.level_reads-reads))
        f.world="a level with no event"
        f.now+=16;f.owner:step()
        check(not f.owner:resume() and not f.drawn() and not f.owner:status().visible,"the name change cleared it: nothing to resume")
        f.owner:unload()
    end)

    case("a leave whose name cannot be read is compared with the last name read, and refused when Core's differs",function()
        local f=lone()
        check(f.owner:bounds_checked(),"the model check read the first level")
        f.world=nil
        check(not f.leave("second level"),"Core's level is another: refused")
        local st=f.owner:status()
        check(not st.pending and not st.visible and not f.drawn(),"and no candidate is kept")
        f.owner:unload()
    end)

    case("a side place's ground rays: the centre, the four corners and two more across the middle of the lying bike's footprint",function()
        for _,yaw in {0,.7,math.rad(-145)} do
            local f=laid({yaw=yaw})
            check(f.leave(),"drawn")
            f.now+=500;f.step()
            check(f.owner:status().settled and f.per_step[1]==7,"the first side on seven rays")
            -- The footprint from the drawn boxes: flat ground, so the lying bike is the flat recline moved up only.
            local t0,t1,a0,a1=math.huge,-math.huge,math.huge,-math.huge
            each_corner(f.sets,f.low,f.high,function(p)
                local d=M.sub(p,f.root)
                local t,a=d[1]*f.side[1]+d[3]*f.side[3],d[1]*f.heading[1]+d[3]*f.heading[3]
                t0,t1,a0,a1=math.min(t0,t),math.max(t1,t),math.min(a0,a),math.max(a1,a)
            end)
            check(math.abs(t0-LAY_CLEAR_M)<1e-6,"its near edge 0.42 m across: "..t0)
            local tm,am=(t0+t1)/2,(a0+a1)/2
            local want={{tm,am},{t0,a0},{t1,a0},{t1,a1},{t0,a1},{t0+(t1-t0)/4,am},{t0+3*(t1-t0)/4,am}}
            for i,s in want do
                local r=f.rays[i]
                local d={r[1]-f.root[1],0,r[2]-f.root[3]}
                local t,a=d[1]*f.side[1]+d[3]*f.side[3],d[1]*f.heading[1]+d[3]*f.heading[3]
                check(math.abs(t-s[1])<1e-6 and math.abs(a-s[2])<1e-6,"ray "..i.." at across "..t.." along "..a.." against "..s[1].." "..s[2])
            end
        end
    end)

    case("a side place's ray whose hit is reported off its x,z refuses that place only",function()
        local f=laid({yaw=.4})
        f.off=function(n) return n==2 and .03 or 0 end
        check(f.leave(),"drawn")
        f.now+=500;f.step()
        check(f.owner:status().settled and f.per_step[1]==2+7,"the first side refused at its second ray, the other side taken: "..f.per_step[1])
        local near=lying(f.sets,f.low,f.high,f.root,{-f.side[1],0,-f.side[3]})
        check(math.abs(near-LAY_CLEAR_M)<1e-6,"on the other side: "..near)
    end)

    case("a side place lower or higher than the ride's end, a ledge, stairs or a raised top, is refused; a kerb's height is not",function()
        for _,o in {{yaw=0},{yaw=.7},{b=math.tan(math.rad(15)),yaw=-1.2}} do
            -- 0.21 and 0.25 m either way are refused and 0.19 m is not, so SIDE_STEP_M is pinned between 0.19 and
            -- 0.21 (a review of 194a94b4 found SIDE_STEP_M = 0.35 passed every suite, one of d5fa4602 found 0.22).
            for _,drop in {-.5,-3,-15,.6,.95,-.15,.15,-.25,.25,-.19,.19,-.21,.21} do
                local f=laid(o)
                -- The ground more than 0.25 m to the first side is drop higher; flat elsewhere.
                f.ground=function(x,z,y)
                    local t=(x-f.root[1])*f.side[1]+(z-f.root[3])*f.side[3]
                    if t>.25 then return y+drop end
                    return y
                end
                check(f.leave(),drop..": drawn")
                f.now+=500;f.step()
                check(f.owner:status().settled,drop..": settled")
                local kerb=math.abs(drop)<=.2
                local side=kerb and f.side or {-f.side[1],0,-f.side[3]}
                local near=lying(f.sets,f.low,f.high,f.root,side,f.b,f.c)
                check(near>.39 and near<.44,drop..": "..(kerb and "the first side, a kerb's step" or "refused, the other side taken")..": "..near)
                -- Refused after its seven rays and the ray at the ride's end, which finds the ground there at the ride's
                -- end's own height, or at a ray that meets ground over 1 m above the ride's end (on the bank); a kerb's
                -- step casts no ray at the ride's end.
                local at_root=root_rays(f)
                check(kerb and f.per_step[1]==7 and at_root==0 or not kerb and f.per_step[1]>7 and f.per_step[1]<=15
                    and at_root<=1,drop..": rays "..f.per_step[1].." at the ride's end "..at_root)
            end
        end
        -- Both sides over a drop (the top of a narrow wall): the in-place rays 0.6 m out meet the drop too, nothing settles.
        local f=laid()
        f.ground=function(x,z,y) if math.abs(x-f.root[1])>.25 then return y-1 end;return y end
        check(f.leave(),"drawn")
        f.now+=500;f.step()
        check(not f.owner:status().settled and f.owner:status().visible,"on a narrow top the upright bike stays")
    end)

    case("t207: a ride that ends 0.598 m over level ground lays its bike to the first side, on eight rays, on the ground",function()
        local f=laid({root=T207.root,yaw=T207.yaw,boxes=SHIPPED})
        f.ground=function() return T207.floor end
        check(f.leave(),"drawn upright")
        f.now+=500;f.step()
        check(f.owner:status().settled and f.per_step[1]==8,"settled on eight rays: "..f.per_step[1])
        local n,first=root_rays(f)
        check(n==1 and first==8,"the eighth ray, and only it, at the ride's end's own x,z: "..n.." "..tostring(first))
        local floor=vector.create(0,T207.floor,0).y
        local near,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,f.side,f.heading,floor)
        check(math.abs(near-LAY_CLEAR_M)<1e-4,"on the first side, its nearest corner 0.42 m across: "..near)
        check(math.abs(low-.015)<1e-4,"its lowest corner 15 mm over the ground, not over the ride's end: "..low)
    end)

    case("the ground under a ride's end in the air decides: a side at that ground's level passes, one at another is refused",function()
        for _,yaw in {0,.7,math.rad(-145)} do
            -- 0.6 m in the air over the upper level of a ledge; beyond 0.25 m to one side the ground drops 1 m.
            for _,over in {1,-1} do
                local f=laid({yaw=yaw})
                f.ground=function(x,z,y)
                    local t=(x-f.root[1])*f.side[1]+(z-f.root[3])*f.side[3]
                    if t*over>.25 then return y-1.6 end
                    return y-.6
                end
                check(f.leave(),"drawn")
                f.now+=500;f.step()
                check(f.owner:status().settled,over..": settled")
                local side=over==1 and {-f.side[1],0,-f.side[3]} or f.side
                local near,_,gap=lying(f.sets,f.low,f.high,f.root,side)
                -- over 1: the first side over the drop is refused, the other on the upper level taken (7, the ride's
                -- end, 7); over -1: the first side is on the upper level and is taken (7 and the ride's end).
                check(math.abs(near-LAY_CLEAR_M)<1e-6 and math.abs(gap-(.015-.6))<1e-6,
                    over..": "..(over==1 and "the other side" or "the first side").." on the upper level: "..near.." "..gap)
                local want=over==1 and 15 or 8
                check(f.per_step[1]==want and root_rays(f)==1 and select(2,root_rays(f))==8,over..": rays "..f.per_step[1])
            end
        end
    end)

    case("a ride's end with no ground under it: the sides that would need it are refused and in place is not tried again",function()
        local f=laid({root=T207.root,yaw=T207.yaw,boxes=SHIPPED})
        f.ground=function(x,z)
            if math.abs(x-f.root[1])<1e-3 and math.abs(z-f.root[3])<1e-3 then return nil end
            return T207.floor
        end
        check(f.leave(),"drawn upright")
        f.now+=500;f.step()
        check(not f.owner:status().settled and f.owner:status().visible,"nothing settles; the upright bike stays")
        local n,first=root_rays(f)
        check(f.per_step[1]==15 and n==1 and first==8,"seven, the ride's end's miss, seven, and no in-place ray: "..f.per_step[1].." "..n)
        f.ground=function() return T207.floor end
        f.now+=500;f.step()
        check(f.owner:status().settled and f.per_step[2]==8,"ground there later: the next attempt casts it again and settles: "..f.per_step[2])
    end)

    case("the ray at the ride's end is cast once an attempt, reused by the other side and by in place: at most 19 rays",function()
        for name,o in {["flat"]={yaw=0},["flat 127"]={yaw=math.rad(127)},["bank"]={b=math.tan(math.rad(20)),yaw=.7},
            ["bank z"]={c=-math.tan(math.rad(20)),yaw=math.rad(-145)}} do
            -- Both sides' ground 0.30 m under the ride's end, which is on its ground: both refused after the ray there.
            -- It was 0.30 m over it; ground that high is now refused with no ray there, 7, 7 and 5 (t374's case below).
            local f=laid(o)
            f.ground=function(x,z,y) if f.in_place(x,z) then return y end;return y-.30 end
            check(f.leave(),name..": drawn upright")
            f.now+=500;f.step()
            local n,first=root_rays(f)
            check(not f.owner:status().settled and f.per_step[1]==19 and n==1 and first==8,
                name..": seven, the ride's end, seven, then in place's four others: "..f.per_step[1].." "..n.." "..tostring(first))
            -- Round eight: no rider is read, so in place is at the rider's feet and kept, not laid; the two moved-back
            -- attempts find both sides 0.30 m under the ride's end and the ray at the ride's end at its height (seven,
            -- the ride's end, seven), and the second lays the kept place.
            f.now+=16;f.step()
            check(not f.owner:status().settled and f.per_step[2]==15 and root_rays(f)==2,name..": the half-length attempt, 15 rays")
            f.now+=16;f.step()
            check(f.owner:status().settled and f.per_step[3]==15 and root_rays(f)==3,name..": the whole-length attempt, 15 rays, then the kept place laid")
            -- In place on the reused hit: exactly the matrices of the in-place settle.
            local want=GOLDEN[name]
            for i,id in {9,10,11,12,13,14,15,16} do
                for k=1,16 do check(f.sets[id][k]==want[i][k],name..": part "..id.." entry "..k..": "..f.sets[id][k].." against "..want[i][k]) end
            end
        end
        -- The worst case: each place refused at its last ray, the ride's end cast once: 19. Each round's two moved-back
        -- attempts on the next two ticks find the moved places 0.30 m under the ride's end too: seven, the ride's end
        -- and seven, both refused after the ray there (in place not tried), 15.
        local f=laid({yaw=1.1})
        f.ground=function(x,z,y,n) if n==19 then return nil end;if f.in_place(x,z) then return y end;return y-.30 end
        check(f.leave(),"drawn")
        for _=1,9 do f.now+=500;f.step() end
        for i,n in f.per_step do local want=(i-1)%3==0 and 19 or 15;check(n==want,"attempt "..i..": "..want.." rays: "..n) end
        check(not f.owner:status().settled and root_rays(f)==9,"nothing settled, one ray at the ride's end an attempt")
    end)

    case("the level's unloading inside the ray at the ride's end: nothing is settled or drawn, and no later ray",function()
        local f=laid({root=T207.root,yaw=T207.yaw,boxes=SHIPPED})
        f.ground=function() return T207.floor end
        f.on_ray=function(n) if n==8 then f.owner:level_unloading() end end
        check(f.leave(),"drawn")
        f.now+=500;f.step()
        check(f.per_step[1]==8 and select(2,root_rays(f))==8 and next(f.sets)==nil and not f.owner:status().settled
            and not f.owner:status().pending,"stopped at the ray at the ride's end: "..f.per_step[1])
        f.on_ray=nil
        for _=1,20 do f.now+=500;f.step() end
        check(#f.rays==8 and next(f.sets)==nil,"nothing later")
        f.owner:unload()
    end)

    case("a ride that ends on its ground casts no ray at the ride's end: the trace is the side's seven rays",function()
        -- On the ground, a kerb's height either way, or on a bank: the first test passes and nothing more is cast; 0.25 m
        -- over level ground fails it, and the ray at the ride's end then finds the side's level.
        for _,o in {{lift=0,yaw=0},{lift=.19,yaw=.7},{lift=-.19,yaw=-1.2},{lift=0,b=math.tan(math.rad(20)),yaw=.7},
            {lift=.25,yaw=.3}} do
            local f=laid({yaw=o.yaw,b=o.b})
            f.ground=function(_,_,y) return y-o.lift end
            check(f.leave(),"drawn")
            f.now+=500;f.step()
            local want=o.lift==.25 and 8 or 7
            check(f.owner:status().settled and f.per_step[1]==want and root_rays(f)==(want-7),
                o.lift..": the first side on "..want.." rays: "..f.per_step[1])
            local near,_,gap=lying(f.sets,f.low,f.high,f.root,f.side,f.b,f.c)
            check(near>.39 and near<.44 and math.abs(gap+o.lift-.015)<1e-6,o.lift..": laid 15 mm over its ground: "..near.." "..gap)
        end
    end)

    -- Where the bike is laid from the rider's place (parked_bike.lua side_frame). The extent [t0,t1] across of each
    -- side's corners from the ride's end and [a0,a1] along, measured from that side laid with the rider unread.
    local function extents(o)
        local out={}
        for _,s in {1,-1} do
            local f=laid(o)
            -- No ground more than 0.25 m to the other side: that side is refused whichever is tried first.
            f.ground=function(x,z,y)
                local t=(x-f.root[1])*f.side[1]+(z-f.root[3])*f.side[3]
                if t*s<-.25 then return nil end
                return y
            end
            f.leave();f.now+=500;f.step()
            assert(f.owner:status().settled,"the reference place settles")
            local u=s==1 and f.side or {-f.side[1],0,-f.side[3]}
            local m=f.sets[9]
            local shift=(m[13]-f.root[1])*u[1]+(m[15]-f.root[3])*u[3]
            local near,far,back,front=lying_on(f.sets,o.boxes or same_boxes(f.low,f.high),f.root,u,f.heading,0)
            out[s]={t0=near-shift,t1=far-shift,a0=back,a1=front}
        end
        return out
    end
    -- The rule: how far a side is moved along its own way for a rider r_s along it and r_a along the heading.
    local function rule_shift(r_s,r_a,e)
        if r_a<e.a0-ALONG_CLEAR_M or r_a>e.a1+ALONG_CLEAR_M or r_s>=e.t1+LAY_CLEAR_M then return 0 end
        return math.max(0,LAY_CLEAR_M+r_s-e.t0)
    end
    -- The side a settled bike lies to (1: the first) and how far its root was moved that way from the ride's end root.
    local function laid_side(f,root)
        local m=f.sets[9]
        local s=M.dot({m[5],0,m[7]},f.side)>0 and 1 or -1
        local u=s==1 and f.side or {-f.side[1],0,-f.side[3]}
        return s,(m[13]-root[1])*u[1]+(m[15]-root[3])*u[3],u
    end

    case("t207's rider, 0.869 m to the first side and 0.248 m ahead: the mirror image at the ride's end, clear of them",function()
        local f=laid({root=T207.root,yaw=T207.yaw,boxes=SHIPPED,skater=function() return {position=vector.create(unpack(T207.rider)),heading=0} end})
        f.ground=function() return T207.floor end
        check(f.leave(),"drawn upright")
        f.now+=500;f.step()
        check(f.owner:status().settled and f.per_step[1]==8 and f.rider_reads==1,"settled on eight rays, the rider read once: "..f.per_step[1].." "..f.rider_reads)
        local p=vector.create(unpack(T207.rider))
        local rx,rz,root,h=as_read(f,p)
        check(math.abs(rx*f.side[1]+rz*f.side[3]-.869)<.001 and math.abs(rx*h[1]+rz*h[3]-.248)<.001,"the rider where the log puts them")
        local s,shift,u=laid_side(f,root)
        check(s==-1 and math.abs(shift)<1e-4,"the other side, not moved: "..s.." "..shift)
        local m=f.sets[9]
        check(math.abs(m[6]-math.cos(math.rad(75)))<1e-6 and M.length(M.sub({m[9],m[10],m[11]},f.heading))<1e-6,"reclined 75 degrees, the heading kept")
        local floor=vector.create(0,T207.floor,0).y
        local near,far,_,_,low=lying_on(f.sets,SHIPPED,root,u,h,floor)
        local r=rx*u[1]+rz*u[3]
        check(near-r>=LAY_CLEAR_M and near-r>.85 and near-r<.87,"every corner 0.42 m or more beyond the rider along the other side's way, about 0.86 m: "..(near-r))
        local near1,far1=lying_on(f.sets,SHIPPED,root,f.side,h,floor)
        check((rx*f.side[1]+rz*f.side[3])-far1>=LAY_CLEAR_M,"and as measured towards the first side: "..far1.." "..near1)
        check(math.abs(low-.015)<1e-4,"its lowest corner 15 mm over the ground 0.598 m below the ride's end: "..low)
        -- The first side would have needed the rider's 0.869 m and 0.42 m and its t0 (1.179 m with 0.30 m).
        local e=extents({yaw=T207.yaw,boxes=SHIPPED})
        check(math.abs(rule_shift(.869,.248,e[1])-1.299)<.002 and rule_shift(-.869,.248,e[-1])==0,"side 1 needs 1.299 m, the other none")
    end)

    case("the rider at the ride's end, unread, or within RIDER_AT_END_M of its line: commit 1's place, and one skater.get",function()
        local readers={
            {"at the ride's end",rider_at(0,0)},
            {"nil",function() return nil end},
            {"a throw",function() error("constructed rider unavailable") end},
            {"a metatable",function(f) return setmetatable({position=vector.create(f.root[1]+.6,f.root[2],f.root[3]+.6)},{}) end},
            {"a non-finite position",function(f) return {position=vector.create(0/0,f.root[2],f.root[3])} end},
            {"an infinite position",function(f) return {position=vector.create(f.root[1]+.6,math.huge,f.root[3])} end},
            {"a position that is no vector",function(f) return {position={f.root[1]+.6,f.root[2],f.root[3]+.6}} end},
            {"0.019 m to the first side",rider_at(.019,.05)},
            {"0.019 m to the other side, 0.40 m behind",rider_at(-.019,-.40)},
            {"0.0195 m to the first side, 0.6 m ahead",rider_at(.0195,.6)},
        }
        for i,o in {{yaw=.7,boxes=SHIPPED},{yaw=0},{b=math.tan(math.rad(20)),yaw=.7},
            {yaw=T207.yaw,root=T207.root,boxes=SHIPPED,floor=T207.floor}} do
            local function run(skater)
                local f=laid({yaw=o.yaw,b=o.b,root=o.root,boxes=o.boxes,skater=skater})
                if o.floor then f.ground=function() return o.floor end end
                f.leave();f.now+=500;f.step()
                return f
            end
            local base=run(nil)
            check(base.owner:status().settled,i..": the place without a rider read settles")
            for _,reader in readers do
                local f=run(reader[2])
                local why=i..", "..reader[1]
                check(f.rider_reads==1 and f.owner:status().settled,why..": one rider read, settled")
                check(#f.rays==#base.rays,why..": the same rays: "..#f.rays.." against "..#base.rays)
                for k,r in base.rays do check(f.rays[k][1]==r[1] and f.rays[k][2]==r[2],why..": ray "..k.." at the same x,z") end
                for id=9,16 do for k=1,16 do check(f.sets[id][k]==base.sets[id][k],why..": part "..id.." entry "..k) end end
            end
        end
    end)

    case("a rider read 0.03 m off the line, either way: no longer on it, the side and shift the rule gives",function()
        -- Trials t359 and t360 (2026-11-19) read the rider 0.000 m across at four upright stops, so the band is 0.02 m; a
        -- read just outside it is taken as it is.
        for i,o in {{yaw=.7,boxes=SHIPPED},{yaw=0},{yaw=T207.yaw,root=T207.root,boxes=SHIPPED,floor=T207.floor}} do
            local e=extents({yaw=o.yaw,boxes=o.boxes})
            local on=rule_shift(0,0,e[1])
            for _,r_s in {.03,-.03,.021,-.021} do
                for _,r_a in {0,.3,-.5} do
                    local f=laid({yaw=o.yaw,root=o.root,boxes=o.boxes,skater=rider_at(r_s,r_a)})
                    local floor=o.floor
                    if floor then f.ground=function() return floor end end
                    local rx,rz,root,h,on_line=as_read(f,rider_at(r_s,r_a)(f).position)
                    local r1,along=rx*f.side[1]+rz*f.side[3],rx*h[1]+rz*h[3]
                    local s1,s2=rule_shift(r1,along,e[1]),rule_shift(-r1,along,e[-1])
                    local want=s2<s1-SIDE_PREFER_M and -1 or 1
                    f.leave();f.now+=500;f.step()
                    local why=string.format("%d, the rider %.3f to the first side, %.1f along",i,r_s,r_a)
                    check(not on_line and f.owner:status().settled and f.rider_reads==1,why..": off the line, settled")
                    local s,shift=laid_side(f,root)
                    check(s==want and math.abs(shift-(want==1 and s1 or s2))<1e-5,why..": side "..s.." shift "..shift.." against "..want.." "..s1.." "..s2)
                    -- Towards the first side the other side's shift is smaller by about 2*r_s, so it is taken first from
                    -- about 0.025 m; the other way the first side is kept and moved less than for a rider on the line.
                    if r_s>=.03 then check(want==-1,why..": the other side first") end
                    if r_s>0 and r_s<.025 then check(want==1 and shift>on+.015,why..": the first side, moved further: "..shift) end
                    if r_s<0 then check(want==1 and shift<on-.015,why..": the first side, moved less: "..shift.." against "..on) end
                end
            end
        end
    end)

    case("t361: a knock-down read 0.062 m to the first side lays the bike to the other side, clear of where the rider then lay",function()
        local f=laid({root=T361.root,yaw=T361.yaw,boxes=SHIPPED,skater=function() return {position=vector.create(unpack(T361.rider)),heading=0} end})
        f.ground=function() return T361.floor end
        check(f.leave(),"drawn upright")
        f.now+=500;f.step()
        check(f.owner:status().settled and f.per_step[1]==7 and f.rider_reads==1 and root_rays(f)==0,
            "settled on seven rays, the rider read once: "..f.per_step[1].." "..f.rider_reads)
        local rx,rz,root,h,on_line=as_read(f,vector.create(unpack(T361.rider)))
        local r1,along=rx*f.side[1]+rz*f.side[3],rx*h[1]+rz*h[3]
        check(not on_line and math.abs(r1-.062)<.002 and math.abs(along-.180)<.002,"the rider where the log puts them: "..r1.." "..along)
        local e=extents({yaw=T361.yaw,boxes=SHIPPED})
        local s1,s2=rule_shift(r1,along,e[1]),rule_shift(-r1,along,e[-1])
        check(math.abs(s1-.492)<.002 and math.abs(s2-.369)<.002 and s2<s1-SIDE_PREFER_M,"the rule: side 1 "..s1.." side -1 "..s2)
        local s,shift,u=laid_side(f,root)
        check(s==-1 and math.abs(shift-s2)<1e-5,"the other side first and taken, at its shift: "..s.." "..shift)
        local floor=vector.create(0,T361.floor,0).y
        local near,_,_,_,low=lying_on(f.sets,SHIPPED,root,u,h,floor)
        check(near>=.35 and near<.37,"every corner on the other side of the line, the nearest "..near.." m from it")
        check(math.abs(low-.015)<1e-4,"its lowest corner 15 mm over the ground: "..low)
        -- Where the rider lay 60 ticks later (line 651): 1.013 m to the first side.
        local lx,lz=as_read(f,vector.create(unpack(T361.later)))
        local l=lx*u[1]+lz*u[3]
        check(math.abs(l+1.013)<.002 and near-l>1,"every corner more than 1 m from where the rider then lay, across: "..(near-l))
    end)

    case("t359: a crash read 0.080 m to the first side, 0.634 m over level ground: the other side, on eight rays",function()
        local f=laid({root=T359.root,yaw=T359.yaw,boxes=SHIPPED,skater=function() return {position=vector.create(unpack(T359.rider)),heading=0} end})
        f.ground=function() return T359.floor end
        check(f.leave(),"drawn upright")
        f.now+=500;f.step()
        local n,first=root_rays(f)
        check(f.owner:status().settled and f.per_step[1]==8 and n==1 and first==8,
            "seven rays and the ray at the ride's end, the eighth: "..f.per_step[1].." "..n.." "..tostring(first))
        local rx,rz,root,h,on_line=as_read(f,vector.create(unpack(T359.rider)))
        local r1,along=rx*f.side[1]+rz*f.side[3],rx*h[1]+rz*h[3]
        check(not on_line and math.abs(r1-.080)<.002 and math.abs(along-.892)<.002,"the rider where the log puts them: "..r1.." "..along)
        local e=extents({yaw=T359.yaw,boxes=SHIPPED})
        local s1,s2=rule_shift(r1,along,e[1]),rule_shift(-r1,along,e[-1])
        check(math.abs(s1-.510)<.002 and math.abs(s2-.351)<.002 and s2<s1-SIDE_PREFER_M,"the rule: side 1 "..s1.." side -1 "..s2)
        local s,shift,u=laid_side(f,root)
        check(s==-1 and math.abs(shift-s2)<1e-5,"the other side, at its shift: "..s.." "..shift)
        local near,_,_,_,low=lying_on(f.sets,SHIPPED,root,u,h,vector.create(0,T359.floor,0).y)
        check(math.abs(near-(LAY_CLEAR_M-r1))<1e-4 and math.abs(low-.015)<1e-4,"0.42 m beyond the rider, 15 mm over the ground: "..near.." "..low)
    end)

    case("t363's second ride: the first side refused by a top under its far front corner, the other taken, clear of the game's step",function()
        local f=laid({root=T363.root,yaw=T363.yaw,boxes=SHIPPED,skater=function() return {position=vector.create(unpack(T363.rider)),heading=0} end})
        -- Flat ground 0.005 m over the root, and a top 0.20 m higher under the first side's far front corner only.
        local e=extents({yaw=T363.yaw,boxes=SHIPPED})
        local corner=rule_shift(0,0,e[1])+e[1].t1
        f.ground=function(x,z)
            local dx,dz=x-f.root[1],z-f.root[3]
            local t,a=dx*f.side[1]+dz*f.side[3],dx*f.heading[1]+dz*f.heading[3]
            if t>corner-.1 and a>e[1].a1-.1 then return T363.floor+.20 end
            return T363.floor
        end
        check(f.leave(),"drawn upright")
        f.now+=500;f.step()
        local rx,rz,root,h,on_line=as_read(f,vector.create(unpack(T363.rider)))
        check(on_line,"the rider read on the line")
        check(f.owner:status().settled and f.per_step[1]==14 and root_rays(f)==0,"seven rays a side, no ray at the ride's end: "..f.per_step[1])
        local s,shift,u=laid_side(f,root)
        check(s==-1 and math.abs(shift-rule_shift(0,0,e[-1]))<1e-5 and math.abs(shift-.431)<.001,"the other side at the rule's shift: "..s.." "..shift)
        local near=lying_on(f.sets,SHIPPED,root,u,h,vector.create(0,T363.floor,0).y)
        -- 180 ticks later the game had stepped the rider 0.118 m toward that side (line 728).
        local r=rx*u[1]+rz*u[3]+T363.step
        check(near-r>=.30 and near-r<.31,"every corner at least 0.30 m beyond the stepped rider: "..(near-r))
    end)

    -- (t, a) of x,z from the ride's end: t towards the first side, a along the heading.
    local function t_a(f,x,z) local dx,dz=x-f.root[1],z-f.root[3];return dx*f.side[1]+dz*f.side[3],dx*f.heading[1]+dz*f.heading[3] end
    -- parked_bike.lua's constants for the ground a place may lie on and for giving up (night 13).
    local PLANE_RESIDUAL_M,SIDE_STEP_M,SINK_M,GIVE_UP_ATTEMPTS,RETRY_MS=.010,.20,.32,6,500

    case("t374's first attempt: each place's rays meet the road but one or two 1.000 m up, all three refused by their planes, 19 rays",function()
        local f=laid({root=T374.root,yaw=T374.yaw,boxes=SHIPPED,skater=rider_at(-.005,-.018)})
        local heights={}
        for _,place in T374.first do for _,h in place do heights[#heights+1]=h end end
        local off={}
        f.ground=function(x,z,_,n)
            local spot=n<=7 and T374.spots[1][n] or n<=14 and T374.spots[2][n-7] or T374.spots[3][n-14]
            local t,a=t_a(f,x,z)
            if not (spot and math.abs(-t-spot[1])<=.006 and math.abs(a-spot[2])<=.006) then off[#off+1]=n..": "..(-t).." "..a end
            return f.root[2]+heights[n]
        end
        check(f.leave(),"drawn upright")
        f.now+=500;f.step()
        check(#off==0,"every ray where the log has it, to its 0.01 m: "..table.concat(off,", "))
        check(not f.owner:status().settled and f.owner:status().visible and f.per_step[1]==19 and root_rays(f)==1,
            "nothing laid, the bike upright, 7, 7 and 5 rays: "..f.per_step[1])
    end)

    case("t374's second attempt: a top 1.000 m over the ride's end refuses both sides and in place, no ray at the ride's end; laid once it has gone",function()
        local f=laid({root=T374.root,yaw=T374.yaw,boxes=SHIPPED,skater=rider_at(.052,-2.422)})
        -- The road 0.087 m under the ride's end at the first side's ray 1.02 m out and 0.73 m back; the top elsewhere.
        f.ground=function(x,z)
            local t,a=t_a(f,x,z)
            if t>.9 and a<-.6 then return f.root[2]-.087 end
            return f.root[2]+START
        end
        check(f.leave(),"drawn upright")
        local upright=f.copy()
        f.now+=500;f.step()
        local n,first=root_rays(f)
        check(not f.owner:status().settled and not f.owner:status().pending and f.owner:status().visible,"nothing laid, the bike drawn")
        for id=9,16 do for k=1,16 do check(f.sets[id][k]==upright[id][k],"part "..id.." still upright where the ride left it") end end
        check(f.per_step[1]==19 and n==1 and first==15,"7, 7 and 5 rays, the only one at the ride's end in place's first: "..f.per_step[1].." "..n.." "..tostring(first))
        -- Round seven: the top still there at the round's two moved-back attempts, on the next two ticks, each reading
        -- the rider once. The first side's moved places have one or more rays on the road among rays on the top,
        -- refused by their planes; the other side's all on the top, more than SINK_M over the ride's end, refused with
        -- no ray at the ride's end: 14 rays a tick. (The top kept for these two ticks, so the case is still about the
        -- next first attempt.)
        for k=1,2 do
            f.now+=16;f.step()
            check(not f.owner:status().settled and f.per_step[#f.per_step]==14 and f.rider_reads==1+k and root_rays(f)==1,
                "moved-back attempt "..k..": 14 rays, no ray at the ride's end, nothing laid: "..f.per_step[#f.per_step])
        end
        -- The top gone: the road 0.03 m under the ride's end. No ray and no read until RETRY_MS after the first
        -- attempt.
        f.ground=function() return f.root[2]-.03 end
        for _=1,29 do f.now+=16;f.step() end
        check(#f.rays==19+28 and f.rider_reads==3,"no ray or read before RETRY_MS: "..#f.rays.." "..f.rider_reads)
        f.now+=4;f.step()
        check(f.owner:status().settled and f.per_step[#f.per_step]==7 and f.rider_reads==4,"laid at the next attempt on seven rays: "..f.per_step[#f.per_step])
        -- The rider 2.422 m behind, beyond the bike's back end by more than 0.42 m: neither side is moved, so the first.
        local e=extents({yaw=T374.yaw,boxes=SHIPPED})
        check(rule_shift(.052,-2.422,e[1])==0 and rule_shift(-.052,-2.422,e[-1])==0,"the rule: both shifts 0")
        local s,shift,u=laid_side(f,f.root)
        check(s==1 and math.abs(shift)<1e-4,"the first side, not moved: "..s.." "..shift)
        local _,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,u,f.heading,f.root[2]-.03)
        check(math.abs(low-.015)<1e-3,"15 mm over the road: "..low)
        -- The watch starts at this lay: its first read 30 ticks later.
        for _=1,29 do f.now+=16;f.step() end
        check(f.rider_reads==4,"no read for 29 ticks")
        f.now+=16;f.step()
        check(f.rider_reads==5,"the watch's first read at the 30th tick")
    end)

    case("t369: five of the first side's rays 1.000 m up, refused by its plane; the other side taken at 0.782 m, 14 rays",function()
        local f=laid({root=T369.root,yaw=T369.yaw,boxes=SHIPPED,skater=rider_at(-.351,-.116)})
        local tops=0
        f.ground=function(x,z,_,n)
            local t,a=t_a(f,x,z)
            if t>0 and a>-.4 then if n<=7 then tops+=1 end;return f.root[2]+START end
            return f.root[2]+.023
        end
        check(f.leave(),"drawn upright")
        f.now+=500;f.step()
        check(f.owner:status().settled and f.per_step[1]==14 and root_rays(f)==0 and tops==5,
            "the first side's five 1.000 m up, 14 rays, none at the ride's end: "..f.per_step[1].." "..tops)
        local e=extents({yaw=T369.yaw,boxes=SHIPPED})
        check(math.abs(rule_shift(-.351,-.116,e[1])-.079)<.002 and math.abs(rule_shift(.351,-.116,e[-1])-.782)<.002,"the rule: 0.079 and 0.782 m")
        local s,shift,u=laid_side(f,f.root)
        check(s==-1 and math.abs(shift-.782)<.002,"the other side at 0.782 m: "..s.." "..shift)
        local near,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,u,f.heading,f.root[2]+.023)
        check(math.abs(near-.351-LAY_CLEAR_M)<1e-3 and math.abs(low-.015)<1e-3,"0.42 m from the rider, 15 mm over the road: "..(near-.351).." "..low)
    end)

    case("a low top over the ride's end and the first side: 0.50 or 0.33 m up refused with no ray at the ride's end; 0.30 or 0.21 m up laid on; 0.19 m is a kerb",function()
        -- Night 13: a top up to SINK_M over the ride's end that the ray at the ride's end meets too is taken as the
        -- ground a ride ended under (t398), so 0.30 and 0.21 m, refused with no ray there at 9883be2a, are laid on.
        for _,h in {.50,.33,.30,.21,.19} do
            local f=laid({yaw=.7,boxes=SHIPPED})
            -- The top from 0.05 m to the other side of the ride's end on to the first side; level ground beyond it.
            f.ground=function(x,z) if t_a(f,x,z)>-.05 then return f.root[2]+h end;return f.root[2] end
            check(f.leave(),h..": drawn upright")
            f.now+=500;f.step()
            local s,shift=laid_side(f,f.root)
            local n,first=root_rays(f)
            check(f.owner:status().settled and (h>SIDE_STEP_M and h<=SINK_M and n==1 and first==8 or n==0),h..": settled; a ray at the ride's end only in the band: "..n)
            if h>SINK_M then
                check(f.per_step[1]==14 and s==-1 and math.abs(shift-.431)<.001,h..": the first side refused on its seven rays, the other taken: "..f.per_step[1].." "..s)
            elseif h>SIDE_STEP_M then
                local _,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,f.side,f.heading,f.root[2]+h)
                check(f.per_step[1]==8 and s==1 and math.abs(shift-.430)<.001 and math.abs(low-.015)<1e-4,h..": the first side on the top, on eight rays: "..f.per_step[1].." "..s.." "..low)
            else
                check(f.per_step[1]==7 and s==1 and math.abs(shift-.430)<.001,h..": the first side on the top, on seven rays: "..f.per_step[1].." "..s)
            end
        end
    end)

    case("in place over the ride's end: 0.50 or 0.33 m up is not laid and is tried again RETRY_MS later; 0.30, 0.21 and 0.19 m up and 0.60 m down are laid",function()
        -- Night 13: in place is refused only beyond SINK_M over the ride's end; 0.21 m was refused at 9883be2a. Over
        -- SIDE_STEP_M it is taken only clear of the rider read: here 0.60 m to the other side (below, at the ride's end).
        for _,h in {.50,.33,.30,.21,.19,-.60} do
            local f=laid({skater=rider_at(-.60,0)})
            -- No ground under either side's first ray; in place's five on a top h over the ride's end.
            f.ground=function(x,z,y) if f.in_place(x,z) then return y+h end;return nil end
            check(f.leave(),h..": drawn upright")
            f.now+=500;f.step()
            check(f.per_step[1]==7,h..": one ray a side and five in place: "..f.per_step[1])
            if h>SINK_M then
                check(not f.owner:status().settled and f.owner:status().visible,h..": not laid, the upright bike stays")
                f.ground=function(x,z,y) if f.in_place(x,z) then return y end;return nil end
                -- Round seven: the round's two moved-back attempts on the next two ticks try the two sides only, each
                -- refused at its first ray, and not in place; then nothing before RETRY_MS.
                f.now+=16;f.step();f.now+=16;f.step()
                check(f.per_step[2]==2 and f.per_step[3]==2 and not f.owner:status().settled,h..": the moved-back attempts, two rays each, in place not tried")
                f.now+=467;f.step()
                check(f.per_step[4]==0,h..": nothing before RETRY_MS")
                f.now+=1;f.step()
                check(f.owner:status().settled and f.per_step[5]==7,h..": the top gone, laid in place at the next attempt")
                for i,id in {9,10,11,12,13,14,15,16} do
                    for k=1,16 do check(f.sets[id][k]==GOLDEN.flat[i][k],h..": part "..id.." entry "..k.." as the in-place settle") end
                end
            else
                local _,_,gap=lying(f.sets,f.low,f.high,f.root,f.side)
                check(f.owner:status().settled and math.abs(gap-(h+.015))<1e-6,h..": laid in place, 15 mm over its ground: "..gap)
            end
        end
        -- The rider read at the ride's end, or none read (taken to be there): in place over SIDE_STEP_M would lie over
        -- them, so it is no place, and nothing is kept: the two moved-back attempts find nothing and the round is a
        -- miss. At its own level, 0.19 m up or under it, it was laid at the first attempt at 9883be2a; round eight keeps
        -- it there, at the rider's feet, and lays it at the round's last moved-back attempt, two ticks later, as no
        -- ground is under either moved-back side's first ray.
        for _,skater in {rider_at(0,0),false} do
            for _,h in {.30,.21,.19,-.60} do
                local f=laid({skater=skater or nil})
                f.ground=function(x,z,y) if f.in_place(x,z) then return y+h end;return nil end
                check(f.leave(),h..": drawn upright")
                local sets=f.set_calls
                f.now+=500;f.step()
                local why=h..(skater and ", the rider at the ride's end" or ", no rider read")
                check(not f.owner:status().settled and f.owner:status().visible and f.set_calls==sets and f.per_step[1]==7,
                    why..": not laid at the first attempt, the upright bike stays")
                f.now+=16;f.step()
                check(not f.owner:status().settled and f.set_calls==sets and f.per_step[2]==2,why..": the half-length attempt lays nothing")
                f.now+=16;f.step()
                check(f.per_step[3]==2,why..": the whole-length attempt, two rays: "..f.per_step[3])
                if h>SIDE_STEP_M then
                    check(not f.owner:status().settled and f.owner:status().visible and f.set_calls==sets,why..": nothing kept, nothing laid")
                else
                    local _,_,gap=lying(f.sets,f.low,f.high,f.root,f.side)
                    check(f.owner:status().settled and f.set_calls==sets+8 and math.abs(gap-(h+.015))<1e-6,
                        why..": the kept place laid in place, 15 mm over its ground: "..gap)
                end
            end
        end
    end)

    case("a ride that ended in the air under a top: the ray at the ride's end, cast for a side under it, meets the top; nothing is laid on it",function()
        local f=laid({yaw=.7,boxes=SHIPPED})
        -- Level ground 0.60 m under the ride's end, and a top 0.50 m over it within 0.62 m of the ride's end and over
        -- the other side. The first side's seven rays meet the ground, so the ray at the ride's end is cast, and meets
        -- the top: the ground under the ride's end does not pass that side. The other side's seven and in place's five
        -- (the ray at the ride's end used again) meet the top, a flat plane 0.50 m over the ride's end, level with what
        -- the ray at the ride's end met: refused for being over the ride's end, whatever that ray met. Not seen in a
        -- trial; added after review, because two wrong versions of the rule passed every other case: one letting a
        -- side over the ride's end through when a ray at the ride's end, already cast, met ground level with it, and
        -- one measuring in place from what that ray met and not from the ride's end.
        f.ground=function(x,z)
            local t,a=t_a(f,x,z)
            if t<-.3 or t*t+a*a<=.62^2 then return f.root[2]+.50 end
            return f.root[2]-.60
        end
        check(f.leave(),"drawn upright")
        local upright=f.copy()
        f.now+=500;f.step()
        local n,first=root_rays(f)
        check(not f.owner:status().settled and not f.owner:status().pending and f.owner:status().visible,"nothing laid, the bike drawn")
        for id=9,16 do for k=1,16 do check(f.sets[id][k]==upright[id][k],"part "..id.." still where the ride left it") end end
        check(f.per_step[1]==19 and n==1 and first==8,
            "7 rays and the one at the ride's end, 7, and in place's 4 more: "..f.per_step[1].." "..n.." "..tostring(first))
    end)

    case("a sweep of rider places, 1.8 m round the ride's end: the side, its shift and the clearance by the rule, on flat ground",function()
        local yaw=.7
        local e=extents({yaw=yaw,boxes=SHIPPED})
        check(math.abs(e[1].t0+.0101)<2e-4 and math.abs(e[1].t1-1.0247)<2e-4 and math.abs(e[-1].t0+.0111)<2e-4
            and math.abs(e[1].a1-.7288)<2e-4 and math.abs(e[1].a0+.7288)<2e-4,"the shipped boxes' extents")
        local kinds={}
        for _,refuse in {false,true} do
            for i=-18,18 do for j=-18,18 do
                local r_s,r_a=i/10,j/10
                local f=laid({yaw=yaw,boxes=SHIPPED,skater=rider_at(r_s,r_a)})
                local p=rider_at(r_s,r_a)(f).position
                local rx,rz,root,h,on_line=as_read(f,p)
                local r1=rx*f.side[1]+rz*f.side[3]
                local along=rx*h[1]+rz*h[3]
                local s1=rule_shift(on_line and 0 or r1,along,e[1])
                local s2=rule_shift(on_line and 0 or -r1,along,e[-1])
                local want=s2<s1-SIDE_PREFER_M and -1 or 1
                -- refuse: the side the rule takes first has no ground at its first ray; the other is taken at its own shift.
                if refuse then
                    local first=want
                    f.ground=function(x,z,y,n) if n==1 then return nil end;return y end
                    want=-first
                end
                f.leave();f.now+=500;f.step()
                local why=string.format("rider %.1f across %.1f along%s",r_s,r_a,refuse and ", the first refused" or "")
                check(f.owner:status().settled and f.per_step[1]==(refuse and 8 or 7),why..": settled on its rays: "..f.per_step[1])
                local s,shift,u=laid_side(f,root)
                local want_shift=want==1 and s1 or s2
                check(s==want and math.abs(shift-want_shift)<1e-5,why..": side "..s.." shift "..shift.." against "..want.." "..want_shift)
                local ex=e[want]
                local r=rx*u[1]+rz*u[3]
                local near,far=lying_on(f.sets,SHIPPED,root,u,h,0)
                local need=on_line and LAY_CLEAR_M-RIDER_AT_END_M or LAY_CLEAR_M
                local kind
                if along<ex.a0-ALONG_CLEAR_M or along>ex.a1+ALONG_CLEAR_M then kind="beyond its ends"
                elseif r-far>=LAY_CLEAR_M-1e-6 then kind="beyond its far side"
                elseif near-r>=need-1e-6 then kind=on_line and "on the line" or "clear"
                end
                check(kind~=nil,why..": the corners clear of the rider: near "..(near-r).." far "..(r-far))
                check((kind~="beyond its ends" and kind~="beyond its far side") or shift<1e-5,why..": "..tostring(kind).." not moved: "..shift)
                kinds[kind or "none"]=(kinds[kind or "none"] or 0)+1
            end end
        end
        check(kinds["beyond its ends"] and kinds["beyond its far side"] and kinds["on the line"] and kinds.clear,"every kind of place is in the sweep")
    end)

    case("the other side first only when its shift is smaller by more than SIDE_PREFER_M",function()
        -- Boxes moved along the bike's own x make the two sides' t0 differ; the rider on the line.
        local below,above=0,0
        for i=-40,40 do
            local dx=i*.005
            local o={yaw=.7,low={-.1+dx,-.2,-.3},high={.1+dx,.2,.3}}
            local e=extents(o)
            local s1,s2=LAY_CLEAR_M-e[1].t0,LAY_CLEAR_M-e[-1].t0
            o.skater=rider_at(0,0)
            local f=laid(o)
            f.leave();f.now+=500;f.step()
            local s,shift=laid_side(f,{f.root[1],0,f.root[3]})
            local want=s2<s1-SIDE_PREFER_M and -1 or 1
            check(f.owner:status().settled and s==want,"dx "..dx..": shifts "..s1.." "..s2..": side "..s.." against "..want)
            check(math.abs(shift-(want==1 and s1 or s2))<1e-5,"dx "..dx..": at its own shift: "..shift)
            if s1-s2>.03 and s1-s2<=SIDE_PREFER_M then below+=1 end
            if s1-s2>SIDE_PREFER_M and s1-s2<.07 then above+=1 end
        end
        check(below>0 and above>0,"both sides of the threshold tried: "..below.." "..above)
    end)

    case("the first side refused by its ground: the other at its own shift; beyond the far side, none",function()
        -- r_s along the first side; the side taken first by the rule is refused at its first ray.
        -- 1.52 m: beyond either side's far corner by more than LAY_CLEAR_M (1.4 m while it was 0.30 m), both shifts 0.
        for _,o in {{r=.5,first=-1},{r=-.5,first=1},{r=1.52,first=1},{r=-1.52,first=1}} do
            local f=laid({yaw=.4,boxes=SHIPPED,skater=rider_at(o.r,.1)})
            f.ground=function(_,_,y,n) if n==1 then return nil end;return y end
            local e=extents({yaw=.4,boxes=SHIPPED})
            local p=rider_at(o.r,.1)(f).position
            local rx,rz,root,h=as_read(f,p)
            local r1=rx*f.side[1]+rz*f.side[3]
            local s1,s2=rule_shift(r1,rx*h[1]+rz*h[3],e[1]),rule_shift(-r1,rx*h[1]+rz*h[3],e[-1])
            local want=-o.first
            f.leave();f.now+=500;f.step()
            local s,shift,u=laid_side(f,root)
            check(f.owner:status().settled and f.per_step[1]==8 and s==want,o.r..": the second side taken: "..s.." "..f.per_step[1])
            check(math.abs(shift-(want==1 and s1 or s2))<1e-5,o.r..": at its own shift "..shift)
            local near,far=lying_on(f.sets,SHIPPED,root,u,h,0)
            local r=rx*u[1]+rz*u[3]
            check(near-r>=LAY_CLEAR_M-1e-6 or r-far>=LAY_CLEAR_M-1e-6,o.r..": clear of the rider: "..(near-r).." "..(r-far))
        end
        -- 1.52 m to the first side: the first side, at the ride's end, the rider 0.495 m past its far corner (1.4 m and
        -- 0.375 m while LAY_CLEAR_M was 0.30 m).
        local f=laid({yaw=.4,boxes=SHIPPED,skater=rider_at(1.52,0)})
        f.ground=function(x,z,y) local t=(x-f.root[1])*f.side[1]+(z-f.root[3])*f.side[3];if t<-.2 then return nil end;return y end
        f.leave();f.now+=500;f.step()
        local s,shift=laid_side(f,{f.root[1],0,f.root[3]})
        check(s==1 and math.abs(shift)<1e-4,"beyond the far side: not moved: "..s.." "..shift)
    end)

    case("both sides refused with the rider read: in place, with exactly the matrices the in-place settle gave before",function()
        for name,o in {["flat"]={yaw=0},["flat 127"]={yaw=math.rad(127)},["bank"]={b=math.tan(math.rad(20)),yaw=.7},
            ["bank z"]={c=-math.tan(math.rad(20)),yaw=math.rad(-145)}} do
            o.skater=rider_at(.5,.2)
            local f=laid(o)
            f.ground=function(x,z,y) if f.in_place(x,z) then return y end;return nil end
            check(f.leave(),name..": drawn upright")
            f.now+=500;f.step()
            -- The rider read 0.5 m to the first side and 0.2 m ahead, inside in place's footprint (the first side's at
            -- shift 0): round eight keeps in place at the first attempt and lays it at the round's last moved-back
            -- attempt, two ticks later (no ground under either moved-back side's first ray), each reading the rider once.
            check(not f.owner:status().settled and f.per_step[1]==7 and f.rider_reads==1,name..": one ray a side, five in place, kept: "..f.per_step[1])
            f.now+=16;f.step();f.now+=16;f.step()
            check(f.owner:status().settled and f.per_step[2]==2 and f.per_step[3]==2 and f.rider_reads==3,name..": laid at the whole-length attempt: "..f.rider_reads)
            local want=GOLDEN[name]
            for i,id in {9,10,11,12,13,14,15,16} do
                for k=1,16 do check(f.sets[id][k]==want[i][k],name..": part "..id.." entry "..k..": "..f.sets[id][k].." against "..want[i][k]) end
            end
        end
    end)

    case("the rider 0.01 m inside and beyond either end of the bike and its far side: moved, and not moved",function()
        -- A review of b6126ee9 found ALONG_CLEAR_M at 0.38 or 0.45, the far-side test 0.05 m wider and the sign of r_a
        -- flipped each passed every suite. So each side is taken at its own shift for a rider just either side of each
        -- edge of the rule, with the shipped boxes and with boxes reaching further ahead than behind (a0 not -a1). The
        -- side the rule tries first is refused at its first ray when it is not the side under test.
        for name,o in {["shipped"]={yaw=.7,boxes=SHIPPED},["ahead"]={yaw=-.4,low={-.1,-.2,-.05},high={.1,.2,.55}}} do
            local e=extents(o)
            check(name=="shipped" or math.abs(e[1].a0+e[1].a1)>.1,name..": the boxes reach further one way along: "..e[1].a0.." "..e[1].a1)
            for _,s in {1,-1} do
                local ex=e[s]
                local probes={}
                for _,d in {-.01,.01} do
                    probes[#probes+1]={r=.5,a=ex.a1+ALONG_CLEAR_M+d,moved=d<0,edge="ahead"}
                    probes[#probes+1]={r=.5,a=ex.a0-ALONG_CLEAR_M-d,moved=d<0,edge="behind"}
                    probes[#probes+1]={r=ex.t1+LAY_CLEAR_M+d,a=0,moved=d<0,edge="the far side"}
                end
                for _,p in probes do
                    o.skater=rider_at(s*p.r,p.a)
                    local f=laid(o)
                    local rx,rz,root,h,on_line=as_read(f,rider_at(s*p.r,p.a)(f).position)
                    local r1,along=rx*f.side[1]+rz*f.side[3],rx*h[1]+rz*h[3]
                    local s1=rule_shift(on_line and 0 or r1,along,e[1])
                    local s2=rule_shift(on_line and 0 or -r1,along,e[-1])
                    local first=s2<s1-SIDE_PREFER_M and -1 or 1
                    if first~=s then f.ground=function(_,_,y,n) if n==1 then return nil end;return y end end
                    f.leave();f.now+=500;f.step()
                    local why=string.format("%s side %d, the rider %.3f along it and %.3f along, %s",name,s,p.r,p.a,p.edge)
                    local got,shift=laid_side(f,root)
                    local want=s==1 and s1 or s2
                    check(f.owner:status().settled and got==s,why..": that side: "..got)
                    check(math.abs(shift-want)<1e-5 and (p.moved and shift>.5 or not p.moved and shift<1e-5),
                        why..": "..(p.moved and "moved" or "not moved")..": "..shift.." against "..want)
                end
            end
        end
    end)

    case("a publish that fails stays pending: its retries publish again and read no rider",function()
        -- A review of b6126ee9 found a rider read added on step's retry of a pending publish passed every suite.
        local f=laid({skater=rider_at(.5,0)})
        f.refuse_set=12
        check(f.leave()==false and f.owner:status().pending,"the upright bike's publish fails: pending")
        for _=1,5 do f.now+=500;f.step() end
        check(f.rider_reads==0 and #f.rays==0 and f.owner:status().pending,"the upright bike pending: retried with no rider read or ray")
        f.refuse_set=nil;f.now+=500;f.step()
        check(f.rider_reads==0 and not f.owner:status().pending and not f.owner:status().settled,"the upright bike published, no read")
        f.refuse_set=12;f.now+=500;f.step()
        check(f.rider_reads==1 and #f.rays==7 and f.owner:status().pending,"the settle attempt reads once and its publish fails: "..f.rider_reads.." "..#f.rays)
        for _=1,5 do f.now+=500;f.step() end
        check(f.rider_reads==1 and #f.rays==7 and f.owner:status().pending,"the settled bike pending: retried with no rider read or ray: "..f.rider_reads)
        f.refuse_set=nil;f.now+=500;f.step()
        check(f.rider_reads==1 and f.owner:status().settled and not f.owner:status().pending,"settled")
        for _=1,5 do f.now+=500;f.step() end
        check(f.rider_reads==1 and #f.rays==7,"settled: no read")
    end)

    case("a ride that ends in the air level with a raised top beside it: the bike is laid on that top, on seven rays",function()
        -- 0.30 m over its ground; beyond 0.25 m to the first side a top 0.25 m high, 0.05 m under the ride's end. The
        -- first test, kept from 194a94b4, takes that side with no ray at the ride's end (found by a review of b6126ee9;
        -- the README says so).
        for _,yaw in {0,.7} do
            local f=laid({yaw=yaw})
            f.ground=function(x,z,y)
                local t=(x-f.root[1])*f.side[1]+(z-f.root[3])*f.side[3]
                if t>.25 then return y-.05 end
                return y-.30
            end
            check(f.leave(),"drawn")
            f.now+=500;f.step()
            local near,_,gap=lying(f.sets,f.low,f.high,f.root,f.side)
            check(f.owner:status().settled and f.per_step[1]==7 and root_rays(f)==0,yaw..": the first side on seven rays: "..f.per_step[1])
            check(math.abs(near-LAY_CLEAR_M)<1e-6 and math.abs(gap-(.015-.05))<1e-6,yaw..": on the top, 15 mm over it: "..near.." "..gap)
        end
    end)

    case("on a bank the nearest corner comes nearer the line than 0.42 m, least where it falls diagonally to the heading",function()
        -- The README's figures: the shipped boxes, the rider unread, the bank falling in 16 directions about the heading.
        -- Measured again with LAY_CLEAR_M 0.42 m (with 0.30 m: 0.245 to 0.25 and 0.285 to 0.29 m on 20 degrees, 0.16 to
        -- 0.165 and 0.28 to 0.285 m on 34).
        for _,o in {{deg=20,least={.365,.37},axes={.405,.41}},{deg=34,least={.295,.30},axes={.40,.405}}} do
            local least,at,axes=math.huge,nil,math.huge
            for d=0,15 do
                local th=d*math.pi/8
                local g=math.tan(math.rad(o.deg))
                local f=laid({yaw=0,boxes=SHIPPED,b=g*math.cos(th),c=g*math.sin(th)})
                f.leave();f.now+=500;f.step()
                check(f.owner:status().settled,o.deg..", "..d..": settled")
                local s=laid_side(f,f.root)
                local u=s==1 and f.side or {-f.side[1],0,-f.side[3]}
                local near=math.huge
                each_box_corner(f.sets,SHIPPED,function(p) near=math.min(near,(p[1]-f.root[1])*u[1]+(p[3]-f.root[3])*u[3]) end)
                if near<least then least,at=near,d end
                if d%4==0 then axes=math.min(axes,near) end
            end
            check(least>=o.least[1] and least<o.least[2] and at%4==2,o.deg..": least "..least.." at "..at.."/16")
            check(axes>=o.axes[1] and axes<o.axes[2],o.deg..": along or across the heading "..axes)
        end
    end)

    case("the level's unloading or the plugin's unload inside the rider read: no ray, nothing drawn or settled later",function()
        for _,what in {"unloading","unload"} do
            local f=laid({skater=rider_at(.5,0)})
            f.on_rider=function() if what=="unloading" then f.owner:level_unloading() else f.owner:unload() end end
            check(f.leave(),"drawn")
            f.now+=500;f.step()
            check(f.rider_reads==1 and #f.rays==0 and next(f.sets)==nil and not f.owner:status().settled
                and not f.owner:status().pending,what..": stopped at the rider read")
            for _=1,20 do f.now+=500;f.step() end
            check(#f.rays==0 and next(f.sets)==nil and f.rider_reads==1,what..": nothing later")
        end
    end)

    case("the rider is read only in a settle attempt and by the watch: not while nothing is parked, nor between attempts",function()
        local f=laid({skater=rider_at(0,0)})
        for _=1,10 do f.now+=16;f.step() end
        check(f.rider_reads==0,"nothing parked: no read")
        f.ground=function() return nil end
        check(f.leave(),"drawn")
        f.now+=16;f.step()
        check(f.rider_reads==1,"the first attempt reads once")
        -- Round seven: each of the round's two moved-back attempts, on the next two ticks, reads once more.
        f.now+=16;f.step()
        check(f.rider_reads==2,"the half-extent attempt reads once")
        f.now+=16;f.step()
        check(f.rider_reads==3,"the whole-extent attempt reads once")
        for _=1,28 do f.now+=16;f.step() end
        check(f.rider_reads==3,"no read between rounds: "..f.rider_reads)
        f.now+=20;f.step()
        check(f.rider_reads==4,"the next first attempt reads once more")
        f.ground=nil;f.now+=16;f.step()
        check(f.rider_reads==5 and f.owner:status().settled,"the half-extent attempt after it settles")
        -- Settled: the watch's one read in 50 ticks, at the 30th (no read here before the watch).
        for _=1,50 do f.now+=500;f.step() end
        check(f.rider_reads==6,"settled: the watch's one read in 50 ticks: "..f.rider_reads)
        f.owner:suspend();f.now+=500;f.step()
        check(f.rider_reads==6,"suspended: no read")
        f.owner:resume()
        for _=1,600 do f.now+=16;f.step() end
        check(f.rider_reads==6 and f.owner:status().settled,"resumed settled: no read, the watch not started again: "..f.rider_reads)
        for _,n in f.per_step do check(n<=19,"at most 19 rays a step: "..n) end
    end)

    -- The watch after the lay (parked_bike.lua step), with parked_bike.lua's constants for it.
    local WATCH_TICKS,WATCH_READS,KEEP_CLEAR_M=30,16,.25
    -- A skater.get whose read k (1: the settle attempt's) is places[k], the last one after the list ends: {r_s, r_a} as
    -- rider_at takes them, or a function of f giving a position.
    local function path(places)
        return function(f)
            local p=places[math.min(f.rider_reads,#places)]
            if type(p)=="function" then return {position=p(f),heading=0} end
            return rider_at(p[1],p[2])(f)
        end
    end
    -- The ticks of the first k watch reads after the lay.
    local function every(k) local out={};for i=1,k do out[i]=i*WATCH_TICKS end;return out end
    local function same(a,b) if #a~=#b then return false end;for i=1,#a do if a[i]~=b[i] then return false end end;return true end
    local function list(a) return "{"..table.concat(a," ").."}" end
    -- The laid fixture (o; before(f) runs first) laid by its leave and one step, then n ticks more 16 ms apart, by tick
    -- after the lay: the ticks with a rider read, a ray or a set (w.read_at, w.ray_at, w.set_at) and each tick's counts.
    -- Every tick: at most 19 rays and one skater.get. w.run(m, hook) steps m ticks more, hook(t) before tick t's step.
    local function watched(o,n,before)
        local f=laid(o)
        if o.floor then f.ground=function() return o.floor end end
        if before then before(f) end
        local upright
        check(f.leave(),"drawn upright")
        upright=f.copy()
        f.now+=500;f.step()
        -- o.kept (round eight): in place at the rider's feet is kept by the first attempt and laid by the round's last
        -- moved-back attempt, two ticks later, which finds no place behind; the ticks below count from that lay.
        if o.kept then
            check(not f.owner:status().settled and f.rider_reads==1,"kept by the first attempt, the rider read once")
            f.now+=16;f.step();f.now+=16;f.step()
            check(f.owner:status().settled and f.rider_reads==3,"laid by the whole-length attempt, the rider read three times")
        else
            check(f.owner:status().settled and f.rider_reads==1,"laid by the first attempt, the rider read once")
        end
        local w={f=f,upright=upright,laid=f.copy(),read_at={},ray_at={},set_at={},per={}}
        function w.run(m,hook)
            for _=1,m do
                local t=#w.per+1
                if hook then hook(t) end
                local reads,rays,sets=f.rider_reads,#f.rays,f.set_calls
                f.now+=16;f.step()
                local p={reads=f.rider_reads-reads,rays=#f.rays-rays,sets=f.set_calls-sets}
                w.per[t]=p
                check(p.rays<=19 and p.reads<=1,"tick "..t..": at most 19 rays and one rider read: "..p.rays.." "..p.reads)
                if p.reads>0 then w.read_at[#w.read_at+1]=t end
                if p.rays>0 then w.ray_at[#w.ray_at+1]=t end
                if p.sets>0 then w.set_at[#w.set_at+1]=t end
            end
        end
        w.run(n)
        return w
    end
    -- Whether every part is drawn with exactly the matrices of a.
    local function drawn_as(f,a)
        for id=9,16 do
            if not f.sets[id] then return false end
            for k=1,16 do if f.sets[id][k]~=a[id][k] then return false end end
        end
        return true
    end
    local WO={yaw=.7,boxes=SHIPPED}
    local function wo(skater) return {yaw=WO.yaw,boxes=WO.boxes,skater=skater} end

    case("the watch: a rider who never moves is read sixteen times, 30 to 480 ticks after the lay, and nothing moves",function()
        for _,o in {wo(path({{0,-.05}})),{yaw=0,skater=path({{0,0}})},{yaw=T363.yaw,root=T363.root,boxes=SHIPPED,floor=T363.floor,skater=path({{0,-.066}})}} do
            local w=watched(o,700)
            check(same(w.read_at,every(WATCH_READS)),"one read every 30 ticks, sixteen, none from 510: "..list(w.read_at))
            check(#w.ray_at==0 and #w.set_at==0 and drawn_as(w.f,w.laid),"no ray and nothing published: "..list(w.ray_at).." "..list(w.set_at))
            check(w.f.owner:status().settled and not w.f.owner:status().pending,"settled throughout")
        end
    end)

    case("the watch: the game's step after a Return, 0.12 m to the other side and 0.2 m ahead, moves nothing, with the bike on either side",function()
        -- On the line at the lay and at two reads, then stepped (trials t359, t360, t363 and t364, "rider later" lines).
        local places={{0,-.066},{0,-.066},{0,-.066},{-.12,.134}}
        for _,which in {"first","other"} do
            local o={yaw=T363.yaw,root=T363.root,boxes=SHIPPED,skater=path(places)}
            local e=extents({yaw=T363.yaw,boxes=SHIPPED})
            local w=watched(o,600,function(f)
                -- Flat ground 0.005 m over the root; for the other side, t363's second ride: a top 0.20 m higher under the
                -- first side's far front corner refuses it.
                local corner=rule_shift(0,0,e[1])+e[1].t1
                f.ground=function(x,z)
                    local dx,dz=x-f.root[1],z-f.root[3]
                    if which=="other" and dx*f.side[1]+dz*f.side[3]>corner-.1 and dx*f.heading[1]+dz*f.heading[3]>e[1].a1-.1 then
                        return T363.floor+.20
                    end
                    return T363.floor
                end
            end)
            local f=w.f
            local p=rider_at(-.12,.134)(f).position
            local rx,rz,root,h=as_read(f,p)
            local s,_,u=laid_side(f,root)
            check(s==(which=="first" and 1 or -1),which..": laid on that side: "..s)
            local near=lying_on(f.sets,SHIPPED,root,u,h,0)
            local gap=near-(rx*u[1]+rz*u[3])
            if which=="other" then check(gap>.295 and gap<.305,"stepped toward the bike, 0.30 m from its nearest corner: "..gap)
            else check(gap>.53,"stepped away from the bike: "..gap) end
            check(same(w.read_at,every(WATCH_READS)) and #w.ray_at==0 and #w.set_at==0 and drawn_as(f,w.laid),
                which..": sixteen reads, nothing moves: "..list(w.read_at).." "..list(w.ray_at))
        end
    end)

    case("the watch: a rider at rest 0.24 m from where the bike lies is too near, 0.26 m is not, across, beyond its far side and beyond either end",function()
        local e=extents({yaw=WO.yaw,boxes=SHIPPED})
        for _,s in {1,-1} do
            local ex=e[s]
            local near=rule_shift(0,0,ex)+ex.t0
            -- The far side of the bike laid with the rider on the line. A rider at rest beyond it has the bike laid once
            -- more with no shift, the place the rule gives a rider that far out: it moves back toward the ride's end.
            local far=rule_shift(0,0,ex)+ex.t1
            -- Read 0.30 m to the other side as the bike is laid, so that side s is moved less than on the line, 0.13 m.
            local off=rule_shift(-.3,0,ex)+ex.t0
            for _,d in {.24,.26} do
                local places={
                    {r=near-d,a=0,edge="its nearest corner"},
                    {r=far+d,a=0,edge="beyond its far side"},
                    {r=.8,a=ex.a1+d,edge="beyond its front end"},
                    {r=.8,a=ex.a0-d,edge="beyond its back end"},
                    {r=off-d,a=0,lay=-.3,edge="its nearest corner, laid 0.13 m out"}}
                for _,p in places do
                    -- r_s along side s; laid on side s with the rider on the line (side 1 refused at its first ray for
                    -- s = -1), or p.lay along it (side s then first by the rule).
                    local w=watched(wo(path({{s*(p.lay or 0),0},{s*p.r,p.a}})),600,function(f)
                        if s==-1 and not p.lay then f.ground=function(_,_,y,n) if n==1 and #f.per_step==0 then return nil end;return y end end
                    end)
                    local why=string.format("side %d, %.2f m from %s",s,d,p.edge)
                    check(laid_side({sets=w.laid,side=w.f.side},w.f.root)==s,why..": laid on that side")
                    if d<.25 then
                        check(same(w.read_at,every(3)) and same(w.ray_at,{90}) and same(w.set_at,{90}),
                            why..": at rest at the third read, laid again then: "..list(w.read_at).." "..list(w.ray_at).." "..list(w.set_at))
                    else
                        check(same(w.read_at,every(WATCH_READS)) and #w.ray_at==0 and #w.set_at==0,why..": clear, nothing moves: "..list(w.ray_at))
                    end
                end
            end
        end
    end)

    case("the watch: still at the first read and moved 0.5 m at the second is not at rest there, nor at the third",function()
        local w=watched(wo(path({{0,0},{0,0},{.5,0}})),600)
        check(same(w.read_at,every(4)) and same(w.ray_at,{120}) and same(w.set_at,{120}),
            "nothing at reads 2 and 3; at rest at the fourth, laid again: "..list(w.read_at).." "..list(w.ray_at).." "..list(w.set_at))
    end)

    case("the watch: the first guess wrong, the rider at rest 1.0 m to the first side: laid once more on the other side, clear of them",function()
        local w=watched(wo(path({{0,0},{.5,0},{1,0}})),600)
        local f=w.f
        check(same(w.read_at,every(4)),"reads 30 to 120, none after the one more attempt: "..list(w.read_at))
        check(same(w.ray_at,{120}) and w.per[120].rays==7 and same(w.set_at,{120}) and w.per[120].sets==8,
            "one more attempt at the fourth read, seven rays, published once: "..list(w.ray_at).." "..list(w.set_at))
        local p=rider_at(1,0)(f).position
        local rx,rz,root,h=as_read(f,p)
        local e=extents({yaw=WO.yaw,boxes=SHIPPED})
        local s,shift,u=laid_side(f,root)
        local r1=rx*f.side[1]+rz*f.side[3]
        check(s==-1 and math.abs(shift-rule_shift(-r1,rx*h[1]+rz*h[3],e[-1]))<1e-5 and math.abs(shift)<1e-4,"the other side at the rule's shift, 0: "..s.." "..shift)
        local near=lying_on(f.sets,SHIPPED,root,u,h,0)
        check(near-(rx*u[1]+rz*u[3])>=.95,"every corner at least 0.95 m from the rider across: "..(near-(rx*u[1]+rz*u[3])))
        check(f.owner:status().settled and not f.owner:status().pending,"settled")
    end)

    case("the watch: t361 as it would now go, laid on the other side, the rider at rest where they fell: nothing moves",function()
        local function at(p) return function() return vector.create(unpack(p)) end end
        local mid={(T361.rider[1]+T361.later[1])/2,T361.later[2],(T361.rider[3]+T361.later[3])/2}
        local places={at(T361.rider),at(mid),at(T361.later),at(T361.later),at(T361.later),at({610.150,198.845,1102.628})}
        local w=watched({root=T361.root,yaw=T361.yaw,boxes=SHIPPED,floor=T361.floor,skater=path(places)},600)
        local f=w.f
        check(laid_side(f,f.root)==-1,"laid on the other side")
        check(same(w.read_at,every(WATCH_READS)) and #w.ray_at==0 and #w.set_at==0 and drawn_as(f,w.laid),
            "sixteen reads, at rest and clear: nothing moves: "..list(w.ray_at).." "..list(w.set_at))
    end)

    case("the watch: a rider crossing the lying bike while moving, at rest beyond it, or moving at every read: nothing moves",function()
        local crossing=wo(path({{0,0},{.3,0},{.8,0},{1.3,0},{1.8,0},{2.3,0}}))
        local moving={{0,0}}
        for i=1,20 do moving[#moving+1]=i%2==1 and {.6,.1} or {.9,-.1} end
        for name,o in {["crossing"]=crossing,["moving"]=wo(path(moving)),
            ["crossing along"]=wo(path({{0,0},{.8,-1.2},{.8,-.6},{.8,0},{.8,.6},{.8,1.2},{.8,1.6}}))} do
            local w=watched(o,600)
            check(same(w.read_at,every(WATCH_READS)) and #w.ray_at==0 and #w.set_at==0 and drawn_as(w.f,w.laid),
                name..": sixteen reads, then none, nothing moves: "..list(w.read_at).." "..list(w.ray_at))
        end
    end)

    case("the watch: at rest and clear, then moved into where the bike lies and at rest there: laid again once, unless too late",function()
        -- Reads 1 to 5 on the line, at rest and clear from the second; moved at 6 and 7, at rest inside from the ninth.
        local places={{0,0},{0,0},{0,0},{0,0},{0,0},{0,0},{.5,0},{.9,0}}
        local w=watched(wo(path(places)),600)
        check(same(w.read_at,every(9)) and same(w.ray_at,{270}) and same(w.set_at,{270}),
            "the one more attempt at the ninth read, then no read: "..list(w.read_at).." "..list(w.ray_at).." "..list(w.set_at))
        local f=w.f
        local p=rider_at(.9,0)(f).position
        local rx,rz,root,h=as_read(f,p)
        local s,shift,u=laid_side(f,root)
        local near=lying_on(f.sets,SHIPPED,root,u,h,0)
        check(s==-1 and math.abs(shift)<1e-4 and near-(rx*u[1]+rz*u[3])>=.85,"moved clear by the rule: "..s.." "..shift)
        -- The same move at reads 15 and 16: at rest would be at a seventeenth read, after the watch ends.
        local late={{0,0}}
        for _=1,14 do late[#late+1]={0,0} end
        late[#late+1]={.9,0}
        local v=watched(wo(path(late)),600)
        check(same(v.read_at,every(WATCH_READS)) and #v.ray_at==0 and #v.set_at==0 and drawn_as(v.f,v.laid),
            "too late: nothing moves: "..list(v.read_at).." "..list(v.ray_at))
    end)

    case("the watch: the one more attempt that finds no place, or the place the bike lies in, publishes nothing",function()
        -- At rest inside the footprint, every ray then missing: three rays, the bike exactly where it lies, no later attempt.
        local w=watched(wo(path({{0,0},{.8,0}})),0)
        w.run(600,function(t) if t==1 then w.f.ground=function() return nil end end end)
        check(same(w.read_at,every(3)) and same(w.ray_at,{90}) and w.per[90].rays==3 and #w.set_at==0 and drawn_as(w.f,w.laid),
            "no place: nothing published, no read or ray after: "..list(w.read_at).." "..list(w.ray_at))
        check(w.f.owner:status().settled and w.f.owner:status().visible,"still settled and drawn")
        -- Laid in place (both sides' ground missing) and the rider at rest on the line: in place again, nothing published.
        -- Round eight: the rider read at the ride's end is at in place's feet, so it is kept by the first attempt and laid
        -- two ticks later, when neither moved-back attempt finds ground under its sides' first rays.
        local v=watched({yaw=WO.yaw,boxes=SHIPPED,kept=true,skater=path({{0,0}})},600,function(f)
            f.ground=function(x,z,y) if f.in_place(x,z) then return y end;return nil end
        end)
        check(v.f.per_step[1]==7 and v.f.per_step[2]==2 and v.f.per_step[3]==2,"laid in place: "..v.f.per_step[1])
        check(same(v.read_at,every(2)) and same(v.ray_at,{60}) and v.per[60].rays==7 and #v.set_at==0 and drawn_as(v.f,v.laid),
            "at rest at the second read, in place again: nothing published, nothing after: "..list(v.read_at).." "..list(v.ray_at))
    end)

    case("the watch: the one more attempt never lays the bike in place over a rider at rest beside it when both sides are refused",function()
        -- Found by the review of 3bb9bae7 in constructed worlds: ground 0.10 m lower beyond 0.70 m to the other side (a
        -- kerb down) and 0.02 m higher beyond 1.60 m to the first side (a lip). On the line at the lay the bike lies to the
        -- first side, 0.42 m out, clear of both; the rider then at rest d from its nearest corner is too near, and the
        -- rule's two sides then reach the kerb and the lip and are refused by their planes. In place, on the five rays
        -- within 0.6 m of the ride's end, passes, and lies on the first side's footprint at shift 0, over the rider.
        for _,yaw in {WO.yaw,T361.yaw} do
            local e=extents({yaw=yaw,boxes=SHIPPED})
            local near=rule_shift(0,0,e[1])+e[1].t0
            for _,d in {.05,.10,.20,.24} do
                local w=watched({yaw=yaw,boxes=SHIPPED,skater=path({{0,0},{near-d,0}})},600,function(f)
                    f.ground=function(x,z,y)
                        local t=(x-f.root[1])*f.side[1]+(z-f.root[3])*f.side[3]
                        if t<-.70 then return y-.10 elseif t>1.60 then return y+.02 end
                        return y
                    end
                end)
                local why=string.format("yaw %.3f, at rest %.2f m from the nearest corner",yaw,d)
                check(laid_side({sets=w.laid,side=w.f.side},w.f.root)==1,why..": laid on the first side")
                check(same(w.read_at,every(3)) and same(w.ray_at,{90}) and w.per[90].rays==19,
                    why..": the one more attempt at the third read, both sides and in place tried: "..list(w.read_at).." "..list(w.ray_at).." "..(w.per[90] and w.per[90].rays or "-"))
                check(#w.set_at==0 and drawn_as(w.f,w.laid) and w.f.owner:status().settled,
                    why..": nothing published, the bike where it lies: "..list(w.set_at))
            end
        end
    end)

    case("the watch: t370, laid to the first side 0.680 m under the ride's end, the rider at rest in its footprint: laid once more to the other side",function()
        local w=watched({root=T370.root,yaw=T370.yaw,boxes=SHIPPED,floor=T370.floor,skater=path(T370.rider)},600)
        local f=w.f
        local e=extents({yaw=T370.yaw,boxes=SHIPPED})
        check(f.per_step[1]==8 and select(2,root_rays(f,1,8))==8,"laid on eight rays, the eighth at the ride's end: "..f.per_step[1])
        local s,shift=laid_side({sets=w.laid,side=f.side},f.root)
        check(s==1 and math.abs(shift-.221)<.002 and math.abs(shift-rule_shift(-.209,-.908,e[1]))<1e-5,"the first side at 0.221 m: "..s.." "..shift)
        check(same(w.read_at,every(5)) and same(w.ray_at,{150}) and w.per[150].rays==8 and same(w.set_at,{150}) and w.per[150].sets==8,
            "at rest at read 5, the one more attempt then on eight rays, published once, no read after: "..list(w.read_at).." "..list(w.ray_at).." "..list(w.set_at))
        local s2,shift2,u=laid_side(f,f.root)
        check(s2==-1 and math.abs(shift2)<1e-4 and rule_shift(-.640,-.539,e[-1])==0 and math.abs(rule_shift(.640,-.539,e[1])-1.070)<.002,
            "the other side first, not moved: "..s2.." "..shift2)
        local near,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,u,f.heading,vector.create(0,T370.floor,0).y)
        check(near+.640>=.62 and near+.640<.64 and math.abs(low-.015)<1e-4,"every corner at least 0.62 m from the rider, 15 mm over the ground: "..(near+.640).." "..low)
        check(f.owner:status().settled and not f.owner:status().pending,"settled")
    end)

    case("the watch: the one more attempt whose in place is over a top 0.50 or 0.33 m up publishes nothing; at its own level, 0.21 or 0.19 m up it is laid",function()
        -- Laid to the other side (the first refused at its first ray), the rider then at rest 0.10 m from its nearest
        -- corner, on the first side's side of it but clear of the first side's footprint at shift 0. Both sides then have
        -- no ground under their first rays, and in place's five are on a top h over the ride's end.
        local e=extents({yaw=WO.yaw,boxes=SHIPPED})
        local r=rule_shift(0,0,e[-1])+e[-1].t0-.10
        -- Night 13: refused only beyond SINK_M (0.21 m was refused at 9883be2a).
        for _,h in {.50,.33,.21,.19,0} do
            local w=watched(wo(path({{0,0},{-r,0}})),0,function(f)
                f.ground=function(_,_,y,n) if n==1 and #f.per_step==0 then return nil end;return y end
            end)
            local f=w.f
            check(laid_side({sets=w.laid,side=f.side},f.root)==-1,h..": laid to the other side")
            w.run(600,function(t) if t==1 then f.ground=function(x,z,y) if f.in_place(x,z) then return y+h end;return nil end end end)
            check(same(w.read_at,every(3)) and same(w.ray_at,{90}) and w.per[90].rays==7,h..": the one more attempt at read 3, 1, 1 and 5 rays: "..list(w.read_at).." "..list(w.ray_at))
            if h>SINK_M then
                check(#w.set_at==0 and drawn_as(f,w.laid) and f.owner:status().settled,h..": nothing published, the bike where it lies: "..list(w.set_at))
            else
                check(same(w.set_at,{90}) and w.per[90].sets==8 and laid_side(f,f.root)==1 and f.owner:status().settled,h..": laid in place: "..list(w.set_at))
                local _,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,f.side,f.heading,f.root[2]+h)
                check(math.abs(low-.015)<1e-4,h..": 15 mm over its ground: "..low)
            end
        end
    end)

    case("the watch: rest is counted from the lay's own read, and REST_M's edge: 0.095 and 0.06 m a read are still, 0.105 m is not",function()
        -- The lay read 0.9 m ahead on the line (as t359's was 0.89 m ahead, ReSkate.log line 646): the first read 0.095 m
        -- from it is still, so the rider who comes 0.19 m to the first side is at rest at the second read, 0.23 m from the
        -- nearest corner; a watch counted from the ride's end would see 0.9 m at the first read.
        local w=watched(wo(path({{0,.9},{.095,.9},{.19,.9}})),600)
        check(same(w.read_at,every(2)) and same(w.ray_at,{60}),"0.095 m a read: at rest at the second read: "..list(w.read_at).." "..list(w.ray_at))
        -- t359's rider getting up moved about 0.06 m a half second (lines 658, 664): rest.
        local v=watched(wo(path({{0,.9},{.06,.9},{.12,.9},{.18,.9}})),600)
        check(same(v.read_at,every(3)) and same(v.ray_at,{90}),"0.06 m a read: at rest at the third read: "..list(v.read_at).." "..list(v.ray_at))
        -- 0.105 m at every read inside the footprint: never at rest, nothing moves.
        local moving={{0,0}}
        for i=1,20 do moving[#moving+1]=i%2==1 and {.6,0} or {.705,0} end
        local u=watched(wo(path(moving)),600)
        check(same(u.read_at,every(WATCH_READS)) and #u.ray_at==0 and #u.set_at==0,"0.105 m a read: never at rest: "..list(u.ray_at))
    end)

    case("the watch: a bike laid in place counts as the first side at shift 0: at rest 1.1 m to that side is too near, to the other is not",function()
        for _,s in {1,-1} do
            -- Round eight: the rider read at the ride's end at the first attempt and at its two moved-back attempts, so in
            -- place is kept and laid at the third of them, the watch counting from there as before from the first.
            local v=watched({yaw=WO.yaw,boxes=SHIPPED,kept=true,skater=path({{0,0},{0,0},{0,0},{s*1.1,0}})},600,function(f)
                f.ground=function(x,z,y) if f.in_place(x,z) then return y end;return nil end
            end)
            check(v.f.per_step[1]==7 and v.f.per_step[2]==2 and v.f.per_step[3]==2,"laid in place: "..v.f.per_step[1])
            if s==1 then
                check(same(v.read_at,every(3)) and same(v.ray_at,{90}) and #v.set_at==0 and drawn_as(v.f,v.laid),
                    "the first side: too near at the third read, in place again, nothing published: "..list(v.read_at).." "..list(v.ray_at))
            else
                check(same(v.read_at,every(WATCH_READS)) and #v.ray_at==0 and #v.set_at==0,"the other side: clear, sixteen reads: "..list(v.ray_at))
            end
        end
    end)

    case("the watch: a bike first laid after a refused Mount's resume starts no watch",function()
        local f=laid({yaw=WO.yaw,boxes=SHIPPED,skater=path({{0,0}})})
        f.ground=function() return nil end
        check(f.leave(),"drawn upright")
        f.now+=500;f.step()
        check(not f.owner:status().settled and f.rider_reads==1,"the first attempt finds no place")
        f.owner:suspend()
        check(f.owner:resume(),"a refused Mount restores it")
        f.ground=nil;f.now+=500;f.step()
        check(f.owner:status().settled and f.rider_reads==2,"laid by the next attempt")
        for _=1,600 do f.now+=16;f.step() end
        check(f.rider_reads==2,"no watch read: "..f.rider_reads)
    end)

    case("the watch: an unreadable read ends it",function()
        for _,bad in {"nil","a throw","a metatable","no vector"} do
            local function skater(f)
                if f.rider_reads==4 then
                    if bad=="nil" then return nil elseif bad=="a throw" then error("constructed rider unavailable")
                    elseif bad=="a metatable" then return setmetatable({position=vector.create(f.root[1],0,f.root[3])},{}) end
                    return {position={f.root[1],0,f.root[3]}}
                end
                return rider_at(0,0)(f)
            end
            local w=watched(wo(skater),600)
            check(same(w.read_at,every(3)) and #w.ray_at==0 and #w.set_at==0,bad..": three reads, then none: "..list(w.read_at))
        end
    end)

    case("the watch ends at suspend, the level's unloading, unload and clear, and a resume does not start it again",function()
        for _,ending in {"suspend","level_unloading","unload","clear"} do
            local w=watched(wo(path({{0,0}})),45)
            local f=w.f
            check(same(w.read_at,{30}),ending..": one read before")
            f.owner[ending](f.owner)
            if ending=="suspend" then check(f.owner:resume() and f.owner:status().settled and drawn_as(f,w.laid),"a refused Mount restores it") end
            w.run(700)
            check(same(w.read_at,{30}) and #w.ray_at==0,ending..": no read after: "..list(w.read_at))
            if ending~="suspend" then check(next(f.sets)==nil and not f.owner:resume(),ending..": nothing drawn or restored") end
        end
        -- Inside a watch read, and inside the one more attempt's rays.
        for _,what in {"level_unloading","unload"} do
            local w=watched(wo(path({{0,0}})),0)
            local f=w.f
            f.on_rider=function() f.owner[what](f.owner) end
            w.run(700)
            check(same(w.read_at,{30}) and #w.ray_at==0 and next(f.sets)==nil and not f.owner:resume(),what.." inside the watch's read: nothing after")
            local v=watched(wo(path({{0,0},{.5,0},{1,0}})),0)
            local g=v.f
            v.run(700,function(t) if t==120 then g.on_ray=function(n) if n==3 then g.on_ray=nil;g.owner[what](g.owner) end end end end)
            check(same(v.read_at,every(4)) and same(v.ray_at,{120}) and v.per[120].rays==3 and next(g.sets)==nil and not g.owner:resume(),
                what.." inside the one more attempt's third ray: nothing drawn or restored, nothing after: "..list(v.ray_at))
        end
    end)

    case("the watch: a publish of the new place that fails part-way stays pending, retried with no read or ray, never upright",function()
        local ref=watched(wo(path({{0,0},{.5,0},{1,0}})),130)
        local moved=ref.f.copy()
        local w=watched(wo(path({{0,0},{.5,0},{1,0}})),0)
        local f=w.f
        local retries=0
        w.run(300,function(t)
            if t==120 then f.refuse_set=12 end
            if t==250 then f.refuse_set=nil end
            if t>120 then
                local st=f.owner:status()
                check(st.settled and st.visible,"tick "..t..": settled and drawn")
                for id=9,16 do
                    local m=f.sets[id]
                    local same_as=function(a) for k=1,16 do if m[k]~=a[id][k] then return false end end;return true end
                    check(same_as(w.laid) or same_as(moved),"tick "..t..": part "..id.." drawn lying, where it lay or where it goes")
                    check(not same_as(w.upright),"tick "..t..": part "..id.." never upright")
                end
                if t<250 then check(st.pending,"tick "..t..": pending") end
            end
        end)
        for _,t in w.set_at do if t>120 and t<250 then retries+=1 end end
        check(same(w.read_at,every(4)) and same(w.ray_at,{120}),"no read or ray after the attempt: "..list(w.read_at).." "..list(w.ray_at))
        check(retries>=3,"retried while pending: "..retries)
        check(not f.owner:status().pending and f.owner:status().settled and drawn_as(f,moved),"the retry that works publishes the new place")
        w.run(600)
        check(same(w.read_at,every(4)),"and nothing after")
    end)

    case("a first attempt whose publish fails part-way starts the watch once the retry completes",function()
        local f=laid({yaw=WO.yaw,boxes=SHIPPED,skater=path({{0,0}})})
        check(f.leave(),"drawn")
        f.refuse_set=12;f.now+=500;f.step()
        check(f.owner:status().pending and f.rider_reads==1,"the lay pending")
        local reads={}
        for t=1,700 do
            if t==100 then f.refuse_set=nil end
            local n=f.rider_reads
            f.now+=16;f.step()
            if f.rider_reads>n then reads[#reads+1]=t end
        end
        check(#reads==WATCH_READS and reads[1]>100,"no read while pending; sixteen after: "..list(reads))
        for i=2,#reads do check(reads[i]-reads[i-1]==WATCH_TICKS,"30 ticks apart: "..list(reads)) end
    end)

    case("a bench or low wall 0.30 m wide along the heading anywhere in a side's footprint refuses that side",function()
        for _,yaw in {0,1.9} do
            local base=laid({yaw=yaw})
            base.leave();base.now+=500;base.step()
            local _,far=lying(base.sets,base.low,base.high,base.root,base.side)
            local width=far-LAY_CLEAR_M
            check((width/4)<.30,"the middle rays split the footprint into spans under 0.30 m: "..width)
            local count=0
            local from=LAY_CLEAR_M-.29
            while from<=far do
                local f=laid({yaw=yaw})
                f.ground=function(x,z,y)
                    local t=(x-f.root[1])*f.side[1]+(z-f.root[3])*f.side[3]
                    if t>from and t<from+.30 then return y+.45 end
                    return y
                end
                f.leave();f.now+=500;f.step()
                check(f.owner:status().settled,"settled")
                local near=lying(f.sets,f.low,f.high,f.root,{-f.side[1],0,-f.side[3]})
                check(math.abs(near-LAY_CLEAR_M)<1e-6,"a bench from "..from.." m: the other side: "..near)
                count+=1;from+=.02
            end
            check(count>40,"benches tried: "..count)
        end
    end)

    case("never more than 19 rays in a step: each place refused at its last ray",function()
        for _,yaw in {0,1.1} do
            local f=laid({yaw=yaw})
            f.ground=function(_,_,y,n) if n==7 or n==14 or n==19 then return nil end;return y end
            check(f.leave(),"drawn")
            -- Four rounds: the first attempt 19 rays; each moved-back attempt on the next two ticks the two sides, each
            -- refused at its seventh ray, 14 (no in place, and no ray at the ride's end as neither plane is fitted).
            for _=1,4 do f.now+=500;f.step();f.now+=16;f.step();f.now+=16;f.step() end
            for i,n in f.per_step do local want=(i-1)%3==0 and 19 or 14;check(n==want,"step "..i..": "..want.." rays: "..n) end
            check(#f.per_step==12 and not f.owner:status().settled,"nothing settled")
        end
    end)

    -- Ground a centimetre uneven, a ride's end under the ground, and giving up when no place is found (night 13, after
    -- the trials of 9883be2a).
    local Survey=require("./ride_r1_record")
    -- Trial t395 (2026-11-19, the plugin at 9883be2a with the trial copy's log lines, ReSkate.log): "Ride ended: hit
    -- something at 4.2 m/s" (line 632); the leave's root 595.054,199.701,1097.869, yaw -0.052 (line 639); the rider read
    -- 0.448 m to the first side and 0.622 m ahead (line 641), so the other side tried first, not moved, and the first at
    -- 0.878 m (line 642). The heights from the ride's end of the other side's seven rays (line 643, residual 0.0230), the
    -- first side's (line 645, 0.0038) and in place's five (line 647, 0.0055), in the order cast, and where each was cast
    -- (across, along, as the log gives them: across negative to the first side); all three were refused by their planes
    -- (line 648), as at every attempt to the log's end. CONSTRUCTED: the bike's lean (y 0.274 there, line 639; the
    -- fixture's bike is upright), which changes only the leave's draw.
    local T395={root={595.054,199.701,1097.869},yaw=-.052,rider={.448,.622},
        rays={-.869,-.867,-.838,-.800,-.891,-.881,-.847,-.881,-.885,-.878,-.890,-.891,-.881,-.881,-.883,-.862,-.882,-.889,-.871},
        spots={{.51,0},{-.01,-.73},{1.02,-.73},{1.02,.73},{-.01,.73},{.25,0},{.77,0},{-1.39,0},{-.87,-.73},{-1.90,-.73},
            {-1.90,.73},{-.87,.73},{-1.13,0},{-1.64,0},{0,0},{.60,-.03},{-.60,.03},{.03,.60},{-.03,-.60}}}
    -- The t373 spot (trials t373, t383, t387, t391 and t397, 2026-11-19, the plugin at 5d05c995 and 9883be2a), as t391's
    -- first attempt logged it: the leave's root 629.572,199.218,1056.772, yaw -0.496, the bike upright (y 0.989, line
    -- 659); the rider read 0.033 m to the other side and 0.073 m ahead (line 665), the first side at 0.397 m and the
    -- other at 0.464 m (line 666); the heights of the first side's seven rays (line 667, residual 0.1497), the other's
    -- (line 669, 0.1413) and in place's five (line 671, 0.1108): something raised 0.34 to 0.52 m over the ride's end
    -- behind the bike on both sides. All three refused (line 672), at every attempt to the log's end.
    local T373={root={629.572,199.218,1056.772},yaw=-.496,rider={-.033,.073},
        rays={-.048,.339,.520,-.069,-.073,-.049,-.048,-.055,.337,-.035,-.080,-.076,-.054,-.056,-.052,-.045,-.059,-.069,.335}}
    -- Trial t398 (the same plugin): "rider was knocked down" (line 629); the leave's root 612.604,198.545,1092.984, yaw
    -- -0.866 (line 637); the rider read 0.196 m to the other side and 0.186 m ahead (line 639), the first side at 0.234 m
    -- and the other at 0.627 m (line 640); the first side's rays met 0.198 m over the ride's end but its far front
    -- corner's, 1.000 m (lines 641, 642); the other side's seven met 0.198 m, a level plane (line 643), and the bike was
    -- laid on it, 14 rays (lines 644, 645). The road there reads 198.744 in the Return looks of t376, t384, t392 and t396:
    -- the ride ended 0.198 m under it.
    local T398={root={612.604,198.545,1092.984},yaw=-.866,rider={-.196,.186},road=.198}
    -- Trial t394 (the same plugin): "rider was knocked down" (line 636); the leave's root 603.539,199.629,1122.290, yaw
    -- -0.385 (line 644), t374's spot. The second attempt read the rider 0.126 m to the first side and 2.391 m behind (line
    -- 655), neither side moved (line 656); the first side's rays met 1.000 m but its far back corner's, 0.092 m under the
    -- ride's end (line 657); the other side's seven and in place's five met 1.000 m (lines 658, 660), both refused above
    -- (lines 659, 661).
    local T394={root={603.539,199.629,1122.290},yaw=-.385,rider={.126,-2.391}}
    -- Every SDK call the laid fixture has seen, as one string.
    local function calls(f)
        return string.format("rays %d reads %d sets %d removes %d clock %d level %d",#f.rays,f.rider_reads,f.set_calls,f.removes,
            f.clock_reads,f.level_reads)
    end
    -- Whether nothing of the parked bike is drawn, settled, pending or owed.
    local function gone(f)
        local st=f.owner:status()
        return not st.visible and not st.settled and not st.pending and not st.cleanup_pending and next(f.sets)==nil
    end
    -- Ticks 16 ms apart, n of them (or until stop() is true after a tick): the ticks with rays, with removals and with
    -- sets, counted from 1.
    local function ticks(f,n,stop)
        local out={rays={},removes={},sets={}}
        for t=1,n do
            local rays,removes,sets=#f.rays,f.removes,f.set_calls
            f.now+=16;f.step()
            if #f.rays>rays then out.rays[#out.rays+1]=t end
            if f.removes>removes then out.removes[#out.removes+1]=t end
            if f.set_calls>sets then out.sets[#out.sets+1]=t end
            if stop and stop() then break end
        end
        return out
    end
    -- The attempt ticks of k rounds with no place, 16 ms ticks, the first at tick 1: each round's first attempt
    -- RETRY_MS after the last first attempt (1, 33, 65, ...) and its two moved-back attempts on the next two ticks
    -- (round seven): 1 2 3 33 34 35 ...; and the tick of the k-th round's last attempt.
    local function rounds(k) local out={};for i=1,k do local t=1+(i-1)*32;out[#out+1]=t;out[#out+1]=t+1;out[#out+1]=t+2 end;return out end
    local function round_end(k) return (k-1)*32+3 end
    -- One round on the laid fixture: a first attempt RETRY_MS on, then the next two ticks.
    local function round(f) f.now+=500;f.step();f.now+=16;f.step();f.now+=16;f.step() end

    case("t395: ground 4 to 6 mm uneven, refused for good at 0.003 m, now lays the bike at the first attempt: the first side at 0.878 m, 15 rays",function()
        local f=laid({root=T395.root,yaw=T395.yaw,boxes=SHIPPED,skater=rider_at(T395.rider[1],T395.rider[2])})
        local off={}
        f.ground=function(x,z,_,n)
            local spot=T395.spots[n]
            local t,a=t_a(f,x,z)
            if not (spot and math.abs(-t-spot[1])<=.006 and math.abs(a-spot[2])<=.006) then off[#off+1]=n..": "..(-t).." "..a end
            return T395.rays[n] and f.root[2]+T395.rays[n]
        end
        check(f.leave(),"drawn as the ride left it")
        f.now+=500;f.step()
        check(#off==0,"every ray where the log has it, to its 0.01 m: "..table.concat(off,", "))
        local n,first=root_rays(f)
        check(f.owner:status().settled and not f.owner:status().pending and f.per_step[1]==15 and n==1 and first==15,
            "laid at the first attempt: the other side's 7, the first side's 7 and the ray at the ride's end: "..f.per_step[1].." "..n.." "..tostring(first))
        local e=extents({yaw=T395.yaw,boxes=SHIPPED})
        check(rule_shift(-T395.rider[1],T395.rider[2],e[-1])==0 and math.abs(rule_shift(T395.rider[1],T395.rider[2],e[1])-.878)<.002,"the rule: 0 and 0.878 m")
        local s,shift,u=laid_side(f,f.root)
        check(s==1 and math.abs(shift-.878)<.002,"the first side at 0.878 m: "..s.." "..shift)
        -- The plane of the first side's seven hits about where the bike lies: uneven by more than 0.003 m and less than
        -- PLANE_RESIDUAL_M, 0.886 m under the ride's end where the bike lies (the log's a); the ray at the ride's end met
        -- 0.883 m under it.
        local m=f.sets[9]
        local points={}
        for k=8,14 do points[#points+1]={dx=f.rays[k][1]-m[13],dz=f.rays[k][2]-m[15],y=f.root[2]+T395.rays[k]} end
        local plane=Survey.survey_plane(points)
        check(plane.residual>.003 and plane.residual<.004 and math.abs(plane.a-f.root[2]+.886)<.002,"the first side's ground: "..plane.residual.." "..(plane.a-f.root[2]))
        -- Its lowest box corner 15 mm over that plane, and every ray of that ground within 0.004 m of the plane.
        local low=math.huge
        each_box_corner(f.sets,SHIPPED,function(p) low=math.min(low,p[2]-(plane.a+plane.b*(p[1]-m[13])+plane.c*(p[3]-m[15]))) end)
        check(math.abs(low-.015)<1e-4,"its lowest corner 15 mm over the ground's plane: "..low)
        local near=lying_on(f.sets,SHIPPED,f.root,u,f.heading,0)
        check(math.abs(near-T395.rider[1]-LAY_CLEAR_M)<.002,"0.42 m beyond the rider: "..(near-T395.rider[1]))
        -- The watch starts at this lay: its first read 30 ticks later.
        local reads=f.rider_reads
        for _=1,29 do f.now+=16;f.step() end
        check(f.rider_reads==reads,"no read for 29 ticks")
        f.now+=16;f.step()
        check(f.rider_reads==reads+1,"the watch's first read at the 30th tick")
    end)

    case("PLANE_RESIDUAL_M's edge: rays 0.009 m off their plane pass and 0.011 m do not, for a side and for in place; a kerb under one corner is refused",function()
        -- Offsets that leave the least-squares plane where it was, so the residual is the largest of them: a side's
        -- centre ray -r, its four corners +r/2 and its two middle rays -r/2; in place's ray at the ride's end -r and its
        -- four others +r/4.
        for _,r in {.009,.011} do
            local f=laid({yaw=.7,boxes=SHIPPED})
            local off={-r,r/2,r/2,r/2,r/2,-r/2,-r/2}
            f.ground=function(_,_,y,n) if #f.per_step==0 and n<=7 then return y+off[n] end;return y end
            check(f.leave(),r..": drawn")
            f.now+=500;f.step()
            local s=laid_side(f,f.root)
            if r<PLANE_RESIDUAL_M then
                check(f.owner:status().settled and f.per_step[1]==7 and s==1,r..": the first side on its seven rays: "..f.per_step[1].." "..s)
                local _,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,f.side,f.heading,0)
                check(math.abs(low-.015)<1e-4,r..": 15 mm over the plane: "..low)
            else
                check(f.owner:status().settled and f.per_step[1]==14 and s==-1,r..": the first side refused, the other taken: "..f.per_step[1].." "..s)
            end
        end
        -- In place over 0.003 m uneven is taken only clear of the rider read: here 0.60 m to the other side; the rider at
        -- the ride's end it is not (IN_PLACE_NEAR_RESIDUAL_M, below: 0.0031 m), and 0.0029 m is laid wherever they are.
        for _,r in {.009,.011} do
            local f=laid({yaw=.7,boxes=SHIPPED,skater=rider_at(-.60,0)})
            local off={-r,r/4,r/4,r/4,r/4}
            -- No ground under either side's first ray; in place's five as above.
            f.ground=function(_,_,y,n) if n<=2 then return nil end;return y+off[n-2] end
            check(f.leave(),r..": drawn")
            local upright=f.copy()
            f.now+=500;f.step()
            check(f.per_step[1]==7,r..": one ray a side and five in place: "..f.per_step[1])
            if r<PLANE_RESIDUAL_M then
                local _,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,f.side,f.heading,0)
                check(f.owner:status().settled and laid_side(f,f.root)==1 and math.abs(low-.015)<1e-4,r..": laid in place, 15 mm over the plane: "..low)
            else
                check(not f.owner:status().settled and drawn_as(f,upright),r..": not laid, drawn as the ride left it")
            end
        end
        for _,r in {.0029,.0031,.009} do
            local f=laid({yaw=.7,boxes=SHIPPED,skater=rider_at(0,0)})
            local off={-r,r/4,r/4,r/4,r/4}
            f.ground=function(_,_,y,n) if n<=2 then return nil end;return y+off[n-2] end
            check(f.leave(),r..": drawn")
            local upright=f.copy()
            f.now+=500;f.step()
            -- Round eight: the rider at the ride's end is at in place's feet, so the first attempt lays nothing; within
            -- the limits of before (0.0029 m) the place is kept and laid at the round's last moved-back attempt (both of
            -- whose sides' first rays have no ground), beyond them nothing is kept.
            check(not f.owner:status().settled and drawn_as(f,upright),r..", the rider at the ride's end: not laid at the first attempt")
            f.now+=16;f.step()
            check(not f.owner:status().settled and drawn_as(f,upright),r..", the rider at the ride's end: not laid at the half-length attempt")
            f.now+=16;f.step()
            if r<=.003 then
                check(f.owner:status().settled and laid_side(f,f.root)==1,r..", the rider at the ride's end: laid in place at the whole-length attempt")
            else
                check(not f.owner:status().settled and drawn_as(f,upright),r..", the rider at the ride's end: not laid")
            end
        end
        -- A kerb 0.10 m high under the first side's far front corner, as t363's top (0.20 m, residual 0.0770 there).
        local e=extents({yaw=.7,boxes=SHIPPED})
        local f=laid({yaw=.7,boxes=SHIPPED})
        local corner=rule_shift(0,0,e[1])+e[1].t1
        f.ground=function(x,z,y) local t,a=t_a(f,x,z);if t>corner-.1 and a>e[1].a1-.1 then return y+.10 end;return y end
        check(f.leave(),"kerb: drawn")
        f.now+=500;f.step()
        check(f.owner:status().settled and f.per_step[1]==14 and laid_side(f,f.root)==-1,"kerb: the first side refused, the other taken: "..f.per_step[1])
        -- The t373 spot's three places, at 0.11 to 0.15 m: all refused, the bike as the ride left it.
        local g=laid({root=T373.root,yaw=T373.yaw,boxes=SHIPPED,skater=rider_at(T373.rider[1],T373.rider[2])})
        g.ground=function(_,_,_,n) return g.root[2]+T373.rays[n] end
        check(g.leave(),"t373: drawn")
        local upright=g.copy()
        g.now+=500;g.step()
        check(not g.owner:status().settled and g.per_step[1]==19 and drawn_as(g,upright),"t373: all three refused, 19 rays: "..g.per_step[1])
    end)

    case("t398: a ride's end 0.198 m under the road lays its bike on it; 0.25 and 0.31 m under it now too, with the ray at the ride's end; 0.33 m not",function()
        for _,d in {.198,.25,.31,.33} do
            local f=laid({root=T398.root,yaw=T398.yaw,boxes=SHIPPED,skater=rider_at(T398.rider[1],T398.rider[2])})
            -- The road d over the ride's end; the first side's far front corner's ray at 1.000 m.
            f.ground=function(_,_,_,n) if #f.per_step==0 and n==4 then return f.root[2]+START end;return f.root[2]+d end
            check(f.leave(),d..": drawn")
            local upright=f.copy()
            f.now+=500;f.step()
            local n,first=root_rays(f)
            if d<=SIDE_STEP_M then
                check(f.owner:status().settled and f.per_step[1]==14 and n==0,d..": laid on 14 rays, none at the ride's end: "..f.per_step[1].." "..n)
            elseif d<=SINK_M then
                check(f.owner:status().settled and f.per_step[1]==15 and n==1 and first==15,
                    d..": laid on 15 rays, the 15th at the ride's end: "..f.per_step[1].." "..n.." "..tostring(first))
            else
                check(not f.owner:status().settled and drawn_as(f,upright) and f.per_step[1]==19 and n==1 and first==15,
                    d..": not laid, no ray at the ride's end for a side, in place's first there: "..f.per_step[1].." "..n.." "..tostring(first))
            end
            if d<=SINK_M then
                local e=extents({yaw=T398.yaw,boxes=SHIPPED})
                check(math.abs(rule_shift(T398.rider[1],T398.rider[2],e[1])-.234)<.002 and math.abs(rule_shift(-T398.rider[1],T398.rider[2],e[-1])-.627)<.002,d..": the rule: 0.234 and 0.627 m")
                local s,shift,u=laid_side(f,f.root)
                local _,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,u,f.heading,vector.create(0,f.root[2]+d,0).y)
                check(s==-1 and math.abs(shift-.627)<.002 and math.abs(low-.015)<1e-3,d..": the other side at 0.627 m, 15 mm over the road: "..s.." "..shift.." "..low)
            end
        end
        -- In place, both sides refused at their first rays, at the same depths: the rider read 0.60 m to the other side,
        -- clear of in place; and t398's own read, 0.196 m to the other side, within KEEP_CLEAR_M of its footprint, so over
        -- SIDE_STEP_M it is no place.
        for _,read in {{-.60,.186},T398.rider} do for _,d in {.198,.25,.31,.33} do
            local f=laid({root=T398.root,yaw=T398.yaw,boxes=SHIPPED,skater=rider_at(read[1],read[2])})
            f.ground=function(_,_,_,n) if n<=2 then return nil end;return f.root[2]+d end
            check(f.leave(),d..": drawn")
            local upright=f.copy()
            f.now+=500;f.step()
            check(f.per_step[1]==7,d..": in place: "..f.per_step[1])
            -- Round eight: at 0.198 m, within the limits of before, t398's rider read is at in place's feet: the first
            -- attempt keeps it, and it is laid at the round's last moved-back attempt (both sides' first rays have no
            -- ground there either). The floor is the road in place's first ray met, so nothing is refused for it.
            if read==T398.rider and d<=SIDE_STEP_M then
                check(not f.owner:status().settled and drawn_as(f,upright),d..": kept, not laid at the first attempt")
                f.now+=16;f.step();f.now+=16;f.step()
                check(f.per_step[2]==2 and f.per_step[3]==2,d..": the two moved-back attempts, two rays each")
            end
            if read==T398.rider and d>SIDE_STEP_M then
                check(not f.owner:status().settled and drawn_as(f,upright),d..": in place not laid over t398's rider read")
            elseif d<=SINK_M then
                local _,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,f.side,f.heading,vector.create(0,f.root[2]+d,0).y)
                check(f.owner:status().settled and math.abs(low-.015)<1e-3,d..": in place on the road, 15 mm over it: "..low)
            else
                check(not f.owner:status().settled and drawn_as(f,upright),d..": in place not laid")
            end
        end end
    end)

    case("t394's second attempt: 1.000 m over the ride's end refuses all three, no ray there for a side; a top 0.25 m up beside a ride that ended on its ground is refused",function()
        local f=laid({root=T394.root,yaw=T394.yaw,boxes=SHIPPED,skater=rider_at(T394.rider[1],T394.rider[2])})
        f.ground=function(_,_,_,n) if n==3 then return f.root[2]-.092 end;return f.root[2]+START end
        check(f.leave(),"drawn")
        local upright=f.copy()
        f.now+=500;f.step()
        local n,first=root_rays(f)
        check(not f.owner:status().settled and drawn_as(f,upright) and f.per_step[1]==19 and n==1 and first==15,
            "nothing laid, 7, 7 and 5, the only ray at the ride's end in place's first: "..f.per_step[1].." "..n.." "..tostring(first))
        -- A top beside the ride's end, from 0.30 m to the first side on: the first side's footprint on it, the ride's end
        -- on the ground. 0.25 m up: in the band, the ray at the ride's end meets the ground at the ride's end's height, so
        -- the first side is refused after it and the other taken, 7, 1 and 7. 0.33 m up: refused with no ray there.
        for _,h in {.25,.33} do
            local g=laid({yaw=.7,boxes=SHIPPED})
            g.ground=function(x,z,y) if t_a(g,x,z)>.30 then return y+h end;return y end
            check(g.leave(),h..": drawn")
            g.now+=500;g.step()
            local k,at=root_rays(g)
            local s=laid_side(g,g.root)
            if h<=SINK_M then
                check(g.owner:status().settled and s==-1 and g.per_step[1]==15 and k==1 and at==8,h..": refused after the ray at the ride's end, the other side taken: "..g.per_step[1].." "..k.." "..tostring(at))
            else
                check(g.owner:status().settled and s==-1 and g.per_step[1]==14 and k==0,h..": refused with no ray at the ride's end: "..g.per_step[1].." "..k)
            end
        end
    end)

    case("giving up: the t373 spot at every attempt: six rounds RETRY_MS apart, 19, 14 and 14 rays, then the parts removed and no SDK call; the next ride's end lays its bike",function()
        local f=laid({root=T373.root,yaw=T373.yaw,boxes=SHIPPED,skater=rider_at(T373.rider[1],T373.rider[2])})
        -- By the ray's order in its step: the moved-back attempts' two sides get the heights the logged first attempt's
        -- two sides got (CONSTRUCTED: what lies behind the t373 spot was not logged), so both are refused by their
        -- planes, with no ray at the ride's end: 14 rays.
        f.ground=function(_,_,_,n) return f.root[2]+T373.rays[n] end
        check(f.leave(),"drawn as the ride left it")
        local upright=f.copy()
        local seen=ticks(f,round_end(GIVE_UP_ATTEMPTS),function() if f.removes==0 then check(drawn_as(f,upright),"drawn as the ride left it") end;return false end)
        check(same(seen.rays,rounds(GIVE_UP_ATTEMPTS)),"six rounds RETRY_MS apart, each three ticks running: "..list(seen.rays))
        local at={}
        for _,t in rounds(GIVE_UP_ATTEMPTS) do at[t]=true end
        for i,n in f.per_step do
            local want=not at[i] and 0 or (i-1)%32==0 and 19 or 14
            check(n==want,"step "..i..": "..want.." rays: "..n)
        end
        check(same(seen.removes,{round_end(GIVE_UP_ATTEMPTS)}) and #seen.sets==0,"removed at the sixth round's last tick, nothing set: "..list(seen.removes))
        for id=9,16 do check(f.removed[id]==1,"part "..id.." removed once: "..tostring(f.removed[id])) end
        check(f.removes==8 and gone(f),"nothing drawn, settled, pending or owed")
        local before=calls(f)
        ticks(f,600)
        check(calls(f)==before,"600 more ticks: no SDK call: "..before.." against "..calls(f))
        -- The next ride's end: drawn, and laid on flat ground at its first attempt, with its watch.
        f.ground=function() return f.root[2]-.03 end
        check(f.leave() and f.owner:status().visible,"the next ride's end is drawn")
        local reads=f.rider_reads
        f.now+=16;f.step()
        check(f.owner:status().settled and f.per_step[#f.per_step]==7 and f.rider_reads==reads+1,"and laid at its first attempt: "..f.per_step[#f.per_step])
        ticks(f,30)
        check(f.rider_reads==reads+2,"its watch's first read 30 ticks later")
        -- Every ray missing counts too: three rays a first attempt and two a moved-back one, given up at the sixth
        -- round.
        local g=laid({yaw=.7,boxes=SHIPPED})
        g.ground=function() return nil end
        check(g.leave(),"no ground: drawn")
        local got=ticks(g,400)
        check(same(got.rays,rounds(GIVE_UP_ATTEMPTS)) and same(got.removes,{round_end(GIVE_UP_ATTEMPTS)}) and #g.rays==(3+2+2)*GIVE_UP_ATTEMPTS and gone(g),
            "no ground: six rounds of three, two and two rays, then removed: "..list(got.rays).." "..list(got.removes))
    end)

    case("giving up: a place that passes at the sixth attempt is laid; attempts that end because the candidate went, or with a publication pending, do not count",function()
        local function spot(o) local f=laid(o or {yaw=.7,boxes=SHIPPED});f.ground=function() return nil end;check(f.leave(),"drawn");return f end
        local f=spot()
        for _=1,GIVE_UP_ATTEMPTS-1 do round(f) end
        check(not f.owner:status().settled and f.owner:status().visible and f.removes==0,"five rounds with no place: still drawn")
        f.ground=nil;f.now+=500;f.step()
        check(f.owner:status().settled and f.removes==0 and f.per_step[#f.per_step]==7,"the sixth round's first attempt lays it: "..f.per_step[#f.per_step])
        ticks(f,600)
        check(f.removes==0 and f.owner:status().settled and f.owner:status().visible,"and it stays")
        -- The candidate gone inside the fifth round's first attempt's second ray or its rider read (a Mount's suspend),
        -- then a refused Mount's resume: that attempt is not counted and does not advance the round, so the next round
        -- is the fifth counted and the one after the sixth.
        for _,where in {"ray","rider"} do
            local g=spot({yaw=.7,boxes=SHIPPED,skater=rider_at(0,0)})
            for _=1,GIVE_UP_ATTEMPTS-2 do round(g) end
            if where=="ray" then g.on_ray=function(n) if n==2 then g.on_ray=nil;g.owner:suspend() end end
            else g.on_rider=function() g.owner:suspend() end end
            g.now+=500;g.step()
            check(next(g.sets)==nil and g.owner:resume() and g.owner:status().visible,where..": suspended inside the fifth round's first attempt, resumed: drawn")
            local removes,reads=g.removes,g.rider_reads
            g.now+=500;g.step()
            check(g.per_step[#g.per_step]==3 and g.rider_reads==reads+1,where..": the next step is a first attempt again, three rays: "..g.per_step[#g.per_step])
            g.now+=16;g.step();g.now+=16;g.step()
            check(g.removes==removes and g.owner:status().visible,where..": that round is the fifth counted: still drawn")
            round(g)
            check(g.removes==removes+8 and gone(g),where..": the one after it is the sixth: given up: "..(g.removes-removes))
        end
        -- A refused Mount's resume whose publication fails part-way after three rounds: its retries while pending are
        -- no attempts, so the bike is given up at the third round after the publication, not before.
        local h=spot()
        for _=1,GIVE_UP_ATTEMPTS-3 do round(h) end
        h.owner:suspend();h.refuse_set=12
        check(h.owner:resume()==false and h.owner:status().pending,"the resume's publication pending")
        local rays=#h.rays
        for _=1,6 do h.now+=500;h.step() end
        check(#h.rays==rays and h.owner:status().pending and h.removed[9]==1,"pending: retried, no ray, not given up")
        h.refuse_set=nil;h.now+=500;h.step()
        check(not h.owner:status().pending and h.owner:status().visible and #h.rays==rays,"published")
        for k=1,2 do round(h);check(#h.rays==rays+7*k and h.owner:status().visible and h.removed[9]==1,"round "..k.." after it: still drawn") end
        round(h)
        check(#h.rays==rays+21 and gone(h) and h.removed[9]==2,"the third after it is the sixth counted: given up")
    end)

    case("giving up across a Mount: the count kept through a suspend and a refused Mount's resume; given up after the attempts left, at least one",function()
        for _,before in {3,GIVE_UP_ATTEMPTS-1} do
            local f=laid({yaw=.7,boxes=SHIPPED})
            f.ground=function() return nil end
            check(f.leave(),before..": drawn")
            for _=1,before do round(f) end
            f.owner:suspend()
            check(next(f.sets)==nil and f.removes==8,before..": the Mount removed it")
            check(f.owner:resume() and f.owner:status().visible,before..": a refused Mount restores it")
            local seen=ticks(f,400)
            check(same(seen.rays,rounds(GIVE_UP_ATTEMPTS-before)) and same(seen.removes,{round_end(GIVE_UP_ATTEMPTS-before)}) and gone(f),
                before..": given up after "..(GIVE_UP_ATTEMPTS-before).." more rounds: "..list(seen.rays).." "..list(seen.removes))
        end
    end)

    case("after giving up: suspend, resume, the level's unloading and unload find nothing to remove, raise nothing and draw nothing; the held set is kept",function()
        for _,what in {"suspend","resume","level_unloading","unload","mount"} do
            local f=laid({yaw=.7,boxes=SHIPPED})
            check(f.owner:bounds_checked(),what..": the set held")
            f.ground=function() return nil end
            check(f.leave(),what..": drawn")
            ticks(f,200)
            check(gone(f) and f.removes==8,what..": given up")
            for part=1,8 do check(f.owner:held_box(part)~=nil,what..": part "..part.."'s box still held") end
            local sets=f.set_calls
            local ok,r
            if what=="mount" then ok,r=pcall(function() f.owner:suspend();return f.owner:resume() end)
            else ok,r=pcall(f.owner[what],f.owner) end
            check(ok,what..": no raise: "..tostring(r))
            if what=="resume" or what=="mount" then check(r==false,what..": resume returns false") end
            check(f.removes==8 and f.set_calls==sets and gone(f),what..": nothing removed twice, nothing drawn, nothing owed")
            local before=calls(f)
            ticks(f,100)
            check(calls(f)==before,what..": no SDK call after it")
        end
    end)

    case("giving up: a removal that raises stays owed and is retried as after any clear",function()
        local f=laid({yaw=.7,boxes=SHIPPED})
        f.ground=function() return nil end
        f.remove_error=12
        check(f.leave(),"drawn")
        local seen=ticks(f,round_end(GIVE_UP_ATTEMPTS))
        check(same(seen.removes,{round_end(GIVE_UP_ATTEMPTS)}) and f.removed[12]==1 and f.removed[9]==1,"given up at the sixth round's last attempt")
        local st=f.owner:status()
        check(st.cleanup_pending and not st.settled and not st.pending and f.sets[12]~=nil and next(f.sets,nil)~=nil,"part 12 owed")
        -- retry_owed: at the next tick, then once a RETRY_MS by the clock.
        local again=ticks(f,64)
        check(same(again.removes,{1,33}) and #again.rays==0 and #again.sets==0,"retried at the next tick and RETRY_MS later: "..list(again.removes))
        f.remove_error=nil
        local last=ticks(f,64)
        check(same(last.removes,{1}) and gone(f),"removed once it can be: "..list(last.removes))
        local before=calls(f)
        ticks(f,100)
        check(calls(f)==before,"nothing after")
        check(f.leave() and f.owner:status().visible,"the next ride's end is drawn")
    end)

    case("giving up in the game's order: no place for the first ride's bike, given up; the next Mount takes the one-tick check and rides",function()
        local g=game()
        local w,R=g.w,g.w.R
        local raycast=R.world.raycast
        -- No ground for the parked bike's rays only.
        R.world.raycast=function(...) if g.method=="step" then g.rows[#g.rows+1]={tick=w.tick_n,call="world.raycast",method="step",parked=g.parked};return nil end;return raycast(...) end
        g.start(false)
        local from=#g.bounds
        g.mount("Mount 1")
        check(g.check_kind(from,#g.bounds)=="whole","Mount 1's whole check")
        g.ride_and_return()
        local P=w.parked
        for _=1,400 do w.tick();if not P:status().visible and not P:status().pending then break end end
        check(not P:status().visible and not P:status().settled and not P:status().pending and not P:status().cleanup_pending,"given up")
        local rows=#g.rows
        w.tick(300)
        check(#g.rows==rows,"no parked SDK call after giving up: "..(#g.rows-rows))
        from=#g.bounds
        g.mount("Mount 2")
        check(g.check_kind(from,#g.bounds)=="one tick","Mount 2 takes the one-tick check: "..g.check_kind(from,#g.bounds))
        local rows2=#g.rows
        g.ride_and_return()
        check(g.all_set(rows2),"the second ride's end draws its bike")
    end)

    case("the one more attempt is untouched by giving up: laid at the sixth attempt, no place for the one more: nothing published or removed",function()
        -- Five rounds of three reads each, then the sixth round's first attempt's read: all at the ride's end.
        local reads=3*(GIVE_UP_ATTEMPTS-1)+1
        local places={}
        for k=1,reads do places[k]={0,0} end
        places[#places+1]={.8,0}
        local f=laid({yaw=WO.yaw,boxes=SHIPPED,skater=path(places)})
        f.ground=function() return nil end
        check(f.leave(),"drawn")
        for _=1,GIVE_UP_ATTEMPTS-1 do round(f) end
        f.ground=nil;f.now+=500;f.step()
        check(f.owner:status().settled and f.rider_reads==reads,"laid at the sixth round's first attempt")
        local lay=f.copy()
        -- The rider at rest inside its footprint at the watch's third read; no ground for the one more attempt.
        f.ground=function() return nil end
        local seen=ticks(f,700)
        check(f.rider_reads==reads+3 and same(seen.rays,{90}) and #seen.sets==0 and #seen.removes==0,
            "the one more attempt at the third read, nothing published or removed: "..list(seen.rays).." "..list(seen.removes))
        check(f.owner:status().settled and f.owner:status().visible and drawn_as(f,lay),"the bike lies where it lay")
    end)

    case("t395's attempts 2 and 5 as a first attempt: both sides refused, in place 0.0055 m uneven over the rider's read is no place; given up at the sixth",function()
        -- Found by the review of night 13's change (replays of the logged rays, not the game): the second and fifth
        -- attempts of t395 (lines 653 to 656 and 676 to 679; in place as line 647, repeated at them, line 703) read the
        -- rider 0.419 and 0.415 m to the first side, 0.613 and 0.653 m ahead; the other side 0.0232 m uneven, the first
        -- with one ray 0.453 or 0.204 m under the ride's end among rays 0.88 m under it. In place passed at 0.010 m and
        -- was laid over the rider's read, and the watch's one more attempt found it again, so it lay there for good.
        local IN={-.883,-.862,-.882,-.889,-.871}
        for _,c in {{rider={.419,.613},rays={-.868,-.867,-.838,-.799,-.891,-.881,-.846,-.881,-.885,-.878,-.890,-.891,-.453,-.881}},
                {rider={.415,.653},rays={-.868,-.867,-.838,-.798,-.891,-.881,-.845,-.881,-.885,-.878,-.890,-.891,-.204,-.881}}} do
            local f=laid({root=T395.root,yaw=T395.yaw,boxes=SHIPPED,skater=rider_at(c.rider[1],c.rider[2])})
            f.ground=function(_,_,_,n) local k=(n-1)%19+1;return f.root[2]+(c.rays[k] or IN[k-14]) end
            check(f.leave(),c.rider[1]..": drawn as the ride left it")
            local upright=f.copy()
            -- By the ray's order in its step, the moved-back attempts' two sides get the first attempt's two sides'
            -- heights (CONSTRUCTED: what lay behind was not logged): refused by their planes, 14 rays each.
            local seen=ticks(f,round_end(GIVE_UP_ATTEMPTS),function() if f.removes==0 then check(drawn_as(f,upright),"drawn as the ride left it") end;return false end)
            local at={}
            for _,t in rounds(GIVE_UP_ATTEMPTS) do at[t]=true end
            for i,n in f.per_step do
                local want=not at[i] and 0 or (i-1)%32==0 and 19 or 14
                check(n==want,c.rider[1]..": step "..i..": "..want.." rays: "..n)
            end
            check(same(seen.rays,rounds(GIVE_UP_ATTEMPTS)) and #seen.sets==0 and same(seen.removes,{round_end(GIVE_UP_ATTEMPTS)}) and gone(f),
                c.rider[1]..": nothing laid at six rounds, then removed: "..list(seen.rays).." "..list(seen.sets).." "..list(seen.removes))
        end
    end)

    case("giving up is for one ride's end: the next one's misses are its own, five then a place: laid at its sixth attempt and not removed",function()
        local f=laid({yaw=.7,boxes=SHIPPED})
        f.ground=function() return nil end
        check(f.leave(),"drawn")
        ticks(f,round_end(GIVE_UP_ATTEMPTS))
        check(gone(f) and f.removes==8,"the first ride's end given up")
        for k=1,GIVE_UP_ATTEMPTS-1 do
            check(f.leave() and f.owner:status().visible,k..": the next ride's end drawn")
            for _=1,k-1 do round(f) end
            check(f.removes==8 and f.owner:status().visible,k..": "..(k-1).." misses: still drawn")
            f.ground=nil;f.now+=500;f.step()
            check(f.owner:status().settled and f.removes==8,k..": laid at its round "..k)
            ticks(f,600)
            check(f.removes==8 and f.owner:status().settled and f.owner:status().visible,k..": and it stays")
            f.ground=function() return nil end
        end
        -- Five misses and the sixth round laying it.
        check(f.leave(),"six: drawn")
        for _=1,GIVE_UP_ATTEMPTS-1 do round(f) end
        check(f.removes==8 and f.owner:status().visible,"six: five misses, still drawn")
        f.ground=nil;f.now+=500;f.step()
        check(f.owner:status().settled and f.removes==8,"six: laid at its sixth round")
    end)

    -- Round seven (2026-11-20, after trials t431 to t438): a first attempt that finds no place is followed, on the next
    -- two ticks, by the two sides tried again with the whole place moved back against the heading, by half the lying
    -- bike's extent along the heading and then by the whole of it (parked_bike.lua BEHIND); none passing, the round is
    -- one miss.
    local BEHIND={.5,1}
    -- Trial t438 (2026-11-20, the plugin at 52f04a8e with the trial copy's log lines, ReSkate.log): the bike ridden
    -- slowly up to a concrete block's long face and stopped upright against it, the ride ended by the Return ("explicit
    -- return to skateboard", line 637); the leave's root 590.382,198.990,1104.269, yaw 1.182, the bike upright (line
    -- 641); the rider read 0.001 m to the other side and 0.043 m behind, on the line (line 643). The first attempt's
    -- nineteen rays (lines 645, 647, 649), heights from the ride's end in the order cast and where each was cast
    -- (across, along as the log gives them, across negative to the first side): both sides' two rays 0.73 m ahead met
    -- the block's top 0.713 m up and the sides were refused by their planes; in place's five met the paving, its plane
    -- a 0.002, b -0.031, c 0.022 (world dx, dz), residual 0.0031, refused with the rider too near (line 650); so at all
    -- six attempts, and the bike was removed (lines 652 to 682). The ride's end's ray is 0.0051 here for the log's
    -- 0.005: to the log's millimetre the five give a residual of 0.0030, on the limit, where the log has 0.0031.
    -- CONSTRUCTED: the block's face 0.645 m ahead (the rays put it between 0.56 and 0.73 m) and the paving everywhere
    -- short of it on in place's plane; no ray of t438 measured the ground behind the ride's end.
    local T438={root={590.382,198.990,1104.269},yaw=1.182,rider={-.001,-.043},face=.645,top=.713,paving={a=.002,b=-.031,c=.022},
        rays={.016,.021,.021,.713,.713,.016,.016,-.033,.005,-.036,.713,.713,-.022,-.043,.0051,-.017,.020,.014,-.012},
        spots={{-.94,0},{-.42,-.73},{-1.45,-.73},{-1.45,.73},{-.42,.73},{-.68,0},{-1.20,0},{.94,0},{.42,-.73},{1.46,-.73},
            {1.46,.73},{.42,.73},{.68,0},{1.20,0},{0,0},{.23,.56},{-.23,-.56},{-.56,.23},{.56,-.23}}}
    -- A side's extents (from extents) with the footprint moved back by stage k.
    local function moved(e,k) local h=BEHIND[k]*(e.a1-e.a0);return {t0=e.t0,t1=e.t1,a0=e.a0-h,a1=e.a1-h} end
    -- Where a settled bike's origin lies from the ride's end: the side, the shift along that side's way, and how far
    -- along the heading (negative: behind). Part 1's origin is the bike's root (bike_geometry.lua part_origins), so its
    -- matrix's translation is the place's x,z.
    local function placed(f)
        local s,shift,u=laid_side(f,f.root)
        local m=f.sets[9]
        return s,shift,(m[13]-f.root[1])*f.heading[1]+(m[15]-f.root[3])*f.heading[3],u
    end
    -- The lowest box corner's height over the plane y = root + a + b*dx + c*dz, along its normal.
    local function low_over(f,boxes,p)
        local normal=M.unit({-p.b,1,-p.c})
        local low=math.huge
        each_box_corner(f.sets,boxes,function(q)
            low=math.min(low,(q[2]-(f.root[2]+p.a+p.b*(q[1]-f.root[1])+p.c*(q[3]-f.root[3])))*normal[2])
        end)
        return low
    end
    -- The rays of one step on the laid fixture: the count, how many at the ride's end's own x,z, how many at in place's
    -- four other spots (the ride's end's own is a side's ray too), and the step's clock and rider reads.
    local function stepped(f,dt)
        local rays,clock,reads=#f.rays,f.clock_reads,f.rider_reads
        f.now+=dt or 16;f.step()
        local at_end=root_rays(f,rays+1,#f.rays)
        local inplace=0
        for k=rays+1,#f.rays do if f.in_place(f.rays[k][1],f.rays[k][2]) then inplace+=1 end end
        return {rays=#f.rays-rays,at_end=at_end,in_place=inplace-at_end,clock=f.clock_reads-clock,reads=f.rider_reads-reads}
    end
    -- Every step of f so far: at most 19 rays.
    local function budget(f,why) for i,n in f.per_step do check(n<=19,why..": step "..i..": at most 19 rays: "..n) end end
    -- A block ahead (CONSTRUCTED, as t438's): from FACE along the heading on, a top 0.713 m over the ride's end; short
    -- of it level ground at the ride's end's height, unless behind(t,a) gives another height from the ride's end. With
    -- yaw 0.7 the first attempt's sides have their front corners on it and in place its ray 0.6 m along z.
    local FACE=.40
    local function blocked(f,behind)
        f.ground=function(x,z)
            local t,a=t_a(f,x,z)
            if a>FACE then return f.root[2]+.713 end
            return f.root[2]+(behind and behind(t,a) or 0)
        end
    end
    local function wb(skater) return {yaw=.7,boxes=SHIPPED,skater=skater} end

    case("round seven, t438: the first attempt's nineteen rays as logged lay nothing; the next tick lays the bike half its length back on the paving, clear of the block",function()
        local f=laid({root=T438.root,yaw=T438.yaw,boxes=SHIPPED,skater=rider_at(T438.rider[1],T438.rider[2])})
        local p=T438.paving
        local off={}
        f.ground=function(x,z,_,n)
            local t,a=t_a(f,x,z)
            if #f.per_step==0 then
                local spot=T438.spots[n]
                if not (spot and math.abs(-t-spot[1])<=.006 and math.abs(a-spot[2])<=.006) then off[#off+1]=n..": "..(-t).." "..a end
                return f.root[2]+T438.rays[n]
            end
            if a>T438.face then return f.root[2]+T438.top end
            return f.root[2]+p.a+p.b*(x-f.root[1])+p.c*(z-f.root[3])
        end
        check(f.leave(),"drawn upright")
        local upright=f.copy()
        local first=stepped(f,500)
        check(#off==0,"every ray where the log has it, to its 0.01 m: "..table.concat(off,", "))
        check(not f.owner:status().settled and drawn_as(f,upright) and first.rays==19 and first.at_end==1 and first.reads==1 and first.clock==1,
            "nothing laid, the bike upright, 7, 7 and 5 rays, one at the ride's end (in place's first): "..first.rays.." "..first.at_end)
        -- The next tick: the half-extent attempt, no clock read, the rider read once, the first side's seven rays.
        local half=stepped(f)
        check(f.owner:status().settled and half.rays==7 and half.at_end==0 and half.in_place==0 and half.clock==0 and half.reads==1,
            "laid at the next tick on seven rays, no ray at the ride's end, no clock read, one rider read: "..half.rays.." "..half.clock)
        local e=extents({yaw=T438.yaw,boxes=SHIPPED})
        local eh=moved(e[1],1)
        local want=rule_shift(0,T438.rider[2],eh)
        check(math.abs(want-(LAY_CLEAR_M-e[1].t0))<1e-9,"the rule: on the line, inside the moved footprint's ends: LAY_CLEAR_M - t0, "..want)
        local s,shift,along=placed(f)
        -- To a millimetre: on the paving's tilt the bike's rotation is not the flat one the place is found with, which
        -- moves part 1's drawn origin by 0.05 mm.
        check(s==1 and math.abs(shift-want)<1e-3,"the first side at the rule's shift: "..s.." "..shift.." "..want)
        check(math.abs(along+(e[1].a1-e[1].a0)/2)<1e-3 and math.abs(along+.7288)<1e-3,"its origin half the extent back, 0.729 m: "..along)
        check(math.abs(low_over(f,SHIPPED,p)-.015)<1e-4,"its lowest box corner 15 mm over the paving: "..low_over(f,SHIPPED,p))
        local _,_,_,front=lying_on(f.sets,SHIPPED,f.root,f.side,f.heading,0)
        -- On flat ground the front-most corner would be at the ride's end; the paving's tilt reclines the bike a little
        -- differently and puts it 3.4 mm ahead. The block's face is 0.56 m or more ahead.
        check(front<=.005 and front<T438.face,"no box corner more than 5 mm ahead of the ride's end along the heading, short of the block's face: "..front)
        -- The watch starts at this lay, from this attempt's read.
        for _=1,29 do f.now+=16;f.step() end
        check(f.rider_reads==2,"no read for 29 ticks")
        f.now+=16;f.step()
        check(f.rider_reads==3 and f.owner:status().settled,"the watch's first read at the 30th tick")
        budget(f,"t438")
    end)

    case("round seven: half refused by a top under its front corners, the whole extent taken on the third tick, 1.458 m back, not moved across",function()
        local f=laid(wb(rider_at(0,0)))
        -- A top 0.50 m up from 0.30 m behind the ride's end on: under the first attempt's places and in place, and
        -- under the half-extent places' front corners (at the ride's end), not under the whole-extent places.
        f.ground=function(x,z) local _,a=t_a(f,x,z);if a>-.30 then return f.root[2]+.50 end;return f.root[2] end
        check(f.leave(),"drawn")
        local a,b,c=stepped(f,500),stepped(f),stepped(f)
        check(a.rays==19 and b.rays==14 and b.at_end==0 and b.in_place==0 and b.clock==0 and b.reads==1,"19, then 14 for the two half places, refused by their planes: "..a.rays.." "..b.rays)
        check(f.owner:status().settled and c.rays==7 and c.clock==0 and c.reads==1 and c.in_place==0,"the whole extent laid on seven rays: "..c.rays)
        local e=extents({yaw=.7,boxes=SHIPPED})
        local s,shift,along=placed(f)
        check(rule_shift(0,0,moved(e[1],2))==0 and rule_shift(0,0,moved(e[1],1))>.4,"the rule: the rider at the ride's end is beyond the whole place's front end by more than ALONG_CLEAR_M")
        check(s==1 and math.abs(shift)<1e-6 and math.abs(along+(e[1].a1-e[1].a0))<1e-6 and math.abs(along+1.4576)<2e-4,"the first side, not moved across, 1.458 m back: "..s.." "..shift.." "..along)
        local _,_,_,front,low=lying_on(f.sets,SHIPPED,f.root,f.side,f.heading,f.root[2])
        check(front<-.30 and math.abs(low-.015)<1e-6,"clear of the top, 15 mm over the ground: "..front.." "..low)
        budget(f,"whole")
    end)

    case("round seven: nothing passes anywhere: six rounds of 19, 15 and 15 rays, RETRY_MS apart, removed on the sixth round's third tick; then no SDK call, and the next ride's end lays",function()
        local f=laid(wb(rider_at(0,0)))
        -- Ground 0.30 m under the ride's end everywhere but in place's spots, at the ride's end's height; in place's
        -- last ray misses. Each side's plane fits and is refused after the ray at the ride's end: 7, 1, 7 and in
        -- place's four, 19; at each moved-back attempt 7, 1 and 7, 15, in place not tried.
        f.ground=function(x,z,y,n) if n==19 then return nil end;if f.in_place(x,z) then return y end;return y-.30 end
        check(f.leave(),"drawn")
        local upright=f.copy()
        local seen=ticks(f,round_end(GIVE_UP_ATTEMPTS),function() if f.removes==0 then check(drawn_as(f,upright),"drawn as the ride left it") end;return false end)
        check(same(seen.rays,rounds(GIVE_UP_ATTEMPTS)),"six rounds of three ticks running, RETRY_MS apart: "..list(seen.rays))
        local at={}
        for _,t in rounds(GIVE_UP_ATTEMPTS) do at[t]=true end
        for i,n in f.per_step do check(n==(not at[i] and 0 or (i-1)%32==0 and 19 or 15),"step "..i..": "..n) end
        check(root_rays(f)==3*GIVE_UP_ATTEMPTS,"one ray at the ride's end an attempt")
        check(same(seen.removes,{round_end(GIVE_UP_ATTEMPTS)}) and #seen.sets==0 and f.removes==8 and gone(f),"removed at the sixth round's third tick: "..list(seen.removes))
        local before=calls(f)
        ticks(f,600)
        check(calls(f)==before,"no SDK call after: "..before.." against "..calls(f))
        f.ground=function() return f.root[2] end
        check(f.leave(),"the next ride's end drawn")
        local n=stepped(f)
        check(f.owner:status().settled and n.rays==7 and n.clock==1,"laid at its first attempt on seven rays")
        budget(f,"nothing passes")
        -- Every ray missing: three, two and two rays a round.
        local g=laid(wb(rider_at(0,0)))
        g.ground=function() return nil end
        check(g.leave(),"no ground: drawn")
        local got=ticks(g,400)
        check(same(got.rays,rounds(GIVE_UP_ATTEMPTS)) and same(got.removes,{round_end(GIVE_UP_ATTEMPTS)}) and #g.rays==7*GIVE_UP_ATTEMPTS and gone(g),
            "no ground: six rounds, then removed: "..list(got.rays).." "..list(got.removes))
    end)

    case("round seven: a moved-back place's ground against the ride's end: the ray at the ride's end once an attempt, SIDE_STEP_M and SINK_M as for a side",function()
        -- The block ahead refuses the first attempt; here (t,a) within 0.2 m of the ride's end is end_h from the ride's
        -- end, the rest short of the block behind_h. kind: what the half-extent attempt does.
        for _,c in {{end_h=-.40,behind_h=-.65,kind="refused at the ray"},{end_h=-.40,behind_h=-.55,kind="taken at the ray"},
                {end_h=0,behind_h=.40,kind="refused above"},{end_h=.15,behind_h=.25,kind="taken at the ray"},
                {end_h=0,behind_h=.25,kind="refused at the ray"},{end_h=0,behind_h=.19,kind="taken"}} do
            local why=c.end_h.." "..c.behind_h
            local f=laid(wb(rider_at(0,0)))
            blocked(f,function(t,a) if math.abs(t)<.2 and math.abs(a)<.2 then return c.end_h end;return c.behind_h end)
            check(f.leave(),why..": drawn")
            local a=stepped(f,500)
            check(not f.owner:status().settled and a.rays==19,why..": the first attempt lays nothing: "..a.rays)
            local b=stepped(f)
            if c.kind=="refused at the ray" then
                check(not f.owner:status().settled and b.rays==15 and b.at_end==1 and b.in_place==0,why..": both refused, 7, 1 and 7: "..b.rays.." "..b.at_end)
            elseif c.kind=="refused above" then
                check(not f.owner:status().settled and b.rays==14 and b.at_end==0,why..": both refused with no ray at the ride's end: "..b.rays.." "..b.at_end)
            else
                local want=c.kind=="taken" and 7 or 8
                check(f.owner:status().settled and b.rays==want and b.at_end==want-7,why..": laid on "..want.." rays: "..b.rays.." "..b.at_end)
                local s,_,along=placed(f)
                local _,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,f.side,f.heading,f.root[2]+c.behind_h)
                check(s==1 and math.abs(along+.7288)<2e-4 and math.abs(low-.015)<1e-4,why..": the first side half back, 15 mm over its ground: "..along.." "..low)
            end
            budget(f,why)
        end
    end)

    case("round seven: the rider and the moved footprint: the shift and the order of the sides from it, the rider read again at each moved-back attempt",function()
        local e=extents({yaw=.7,boxes=SHIPPED})
        -- 0.1 m to the first side and 1.3 m behind: beside the half-moved footprint, beyond the unmoved one's back end
        -- by more than ALONG_CLEAR_M, so only the moved footprint moves the place; the other side's shift is smaller by
        -- more than SIDE_PREFER_M. At 0.024 m it is smaller by less, and the first side is kept. The first attempt
        -- reads the rider at the ride's end; the half-extent attempt reads them where they are on the next tick.
        for _,r_s in {.1,.024} do
            local f=laid(wb(path({{0,0},{r_s,-1.3}})))
            blocked(f)
            check(f.leave(),r_s..": drawn")
            stepped(f,500)
            local b=stepped(f)
            check(f.owner:status().settled and b.reads==1 and f.rider_reads==2 and b.rays==7,r_s..": laid by the half-extent attempt with its own read")
            local one,other=rule_shift(r_s,-1.3,moved(e[1],1)),rule_shift(-r_s,-1.3,moved(e[-1],1))
            check(rule_shift(r_s,-1.3,e[1])==0 and rule_shift(-r_s,-1.3,e[-1])==0 and one>0 and other>0,r_s..": the rule moves only the moved footprint")
            local want_s=other<one-SIDE_PREFER_M and -1 or 1
            check(want_s==(r_s==.1 and -1 or 1),r_s..": the order the rule gives")
            local s,shift,along=placed(f)
            check(s==want_s and math.abs(shift-(want_s==1 and one or other))<1e-6 and math.abs(along+.7288)<2e-4,
                r_s..": the side and shift by the rule: "..s.." "..shift.." "..along)
            budget(f,"rider "..r_s)
        end
        -- The rider who moved between the half-extent and the whole-extent attempt: the whole place (the half refused
        -- by a top under its front corners, as above) is moved for the third read, 0.1 m to the first side and 1.8 m
        -- behind.
        local f=laid(wb(path({{0,0},{0,0},{.1,-1.8}})))
        f.ground=function(x,z) local _,a=t_a(f,x,z);if a>-.30 then return f.root[2]+.50 end;return f.root[2] end
        check(f.leave(),"moved: drawn")
        stepped(f,500);stepped(f)
        local c=stepped(f)
        check(f.owner:status().settled and c.reads==1 and f.rider_reads==3,"moved: laid by the whole-extent attempt with its own read")
        local one,other=rule_shift(.1,-1.8,moved(e[1],2)),rule_shift(-.1,-1.8,moved(e[-1],2))
        local s,shift,along=placed(f)
        check(other<one-SIDE_PREFER_M and s==-1 and math.abs(shift-other)<1e-6 and math.abs(along+1.4576)<2e-4,
            "moved: the other side at its shift for the third read, 1.458 m back: "..s.." "..shift.." "..along)
    end)

    case("round seven: the watch after a moved-back lay: the one more attempt at the same offset only, the two sides, never in place",function()
        -- Laid half back to the first side at 0.430 m (its footprint 0.42 to 1.45 m across, 1.458 m behind to the
        -- ride's end); the rider at rest from the watch's first read at (0.8, -1.2), inside it, and beyond the unmoved
        -- footprint's back end by more than KEEP_CLEAR_M: the one more attempt at the half extent, the other side not
        -- moved, laid half back.
        for _,o in {{stage=1,places={{0,0},{0,0},{.8,-1.2}},world="block",along=-.7288},{stage=2,places={{0,0},{0,0},{0,0},{.8,-1.5}},world="top",along=-1.4576},
                {stage=1,places={{0,0},{0,0},{.8,-1.2}},world="block",refuse=true},{stage=1,places={{0,0}},world="block",clear=true}} do
            local why=o.stage..(o.refuse and " refused" or o.clear and " clear" or "")
            local f=laid(wb(path(o.places)))
            if o.world=="block" then blocked(f)
            else f.ground=function(x,z) local _,a=t_a(f,x,z);if a>-.30 then return f.root[2]+.50 end;return f.root[2] end end
            check(f.leave(),why..": drawn")
            for _=1,o.stage+1 do stepped(f,500) end
            check(f.owner:status().settled,why..": laid by moved-back attempt "..o.stage)
            local s,_,along=placed(f)
            check(s==1 and math.abs(along+.7288*o.stage)<2e-4,why..": the first side, "..o.stage.." half extents back: "..along)
            local lay=f.copy()
            if o.refuse then f.ground=function() return nil end end
            local per={}
            for t=1,700 do per[t]=stepped(f) end
            local moved_at={}
            for t,p in per do if p.rays>0 then moved_at[#moved_at+1]=t end end
            if o.clear then
                check(#moved_at==0 and drawn_as(f,lay),why..": a rider at rest at the ride's end, clear of the moved footprint: nothing moves")
            else
                check(same(moved_at,{90}) and per[90].in_place==0 and per[90].reads==1,why..": the one more attempt at the third read, no in place: "..list(moved_at))
                if o.refuse then
                    check(per[90].rays==2 and drawn_as(f,lay),why..": both sides refused at their first ray, nothing published")
                else
                    check(per[90].rays==7 and not drawn_as(f,lay),why..": seven rays and the bike moved")
                    local s2,shift2,along2=placed(f)
                    check(s2==-1 and math.abs(shift2)<1e-6 and math.abs(along2-o.along)<2e-4,why..": the other side, not moved across, at the same offset: "..s2.." "..shift2.." "..along2)
                end
            end
            budget(f,why)
        end
    end)

    case("round seven: between the ticks of a round: suspend and resume, the candidate going, a publication failing, unloading, a second leave",function()
        -- Suspend and a refused Mount's resume after the first attempt: the round goes on where it stood, the
        -- half-extent attempt on the next step with no clock read, as with no Mount.
        local f=laid(wb(rider_at(0,0)))
        blocked(f)
        check(f.leave(),"drawn")
        stepped(f,500)
        f.owner:suspend()
        check(next(f.sets)==nil,"the Mount removed it")
        check(f.owner:resume() and f.owner:status().visible,"a refused Mount restores it")
        local b=stepped(f)
        local _,_,along=placed(f)
        check(f.owner:status().settled and b.clock==0 and b.rays==7 and math.abs(along+.7288)<2e-4,"resumed: laid by the half-extent attempt: "..b.clock.." "..along)
        -- The resume's publication failing part-way: it is retried first, clock-gated, then the round goes on.
        local p=laid(wb(rider_at(0,0)))
        blocked(p)
        check(p.leave(),"pending: drawn")
        stepped(p,500)
        p.owner:suspend();p.refuse_set=12
        check(p.owner:resume()==false and p.owner:status().pending,"pending: the resume's publication pending")
        local q1=stepped(p,16)
        check(q1.rays==0 and q1.reads==0 and q1.clock==1 and p.owner:status().pending,"pending: no moved-back attempt while the publication is pending")
        p.refuse_set=nil
        local q2=stepped(p,500)
        check(q2.rays==0 and not p.owner:status().pending and not p.owner:status().settled,"pending: retried RETRY_MS later and published, no ray")
        local q3=stepped(p)
        local _,_,palong=placed(p)
        check(p.owner:status().settled and q3.clock==0 and q3.rays==7 and math.abs(palong+.7288)<2e-4,"pending: then the half-extent attempt lays it")
        -- The miss count and where the round stands through a suspend and resume: three misses, the fourth round's
        -- first attempt, a Mount, then the round's moved-back attempts on the next two ticks; given up at the sixth
        -- round.
        local g=laid(wb(rider_at(0,0)))
        g.ground=function() return nil end
        check(g.leave(),"count: drawn")
        for _=1,3 do round(g) end
        stepped(g,500)
        g.owner:suspend()
        check(g.owner:resume(),"count: resumed")
        local seen=ticks(g,200)
        -- The resume's publication clears the retry time, as before round seven, so the next round comes on the tick
        -- after this one's last.
        check(same(seen.rays,{1,2,3,4,5,35,36,37}) and same(seen.removes,{37}) and gone(g),"count: the round finished, two more, given up: "..list(seen.rays).." "..list(seen.removes))
        -- The candidate going inside a moved-back attempt's rider read or second ray (a Mount's suspend): that attempt
        -- neither advances the round nor counts; after the resume the half-extent attempt runs again and lays it half
        -- back.
        for _,where in {"rider","ray"} do
            local h=laid(wb(rider_at(0,0)))
            blocked(h)
            check(h.leave(),where..": drawn")
            stepped(h,500)
            if where=="rider" then h.on_rider=function() h.owner:suspend() end
            else h.on_ray=function(n) if n==2 then h.on_ray=nil;h.owner:suspend() end end end
            local x=stepped(h)
            check(next(h.sets)==nil and not h.owner:status().settled and x.rays==(where=="ray" and 2 or 0),where..": suspended inside the half-extent attempt")
            check(h.owner:resume(),where..": resumed")
            local y=stepped(h)
            local _,_,halong=placed(h)
            check(h.owner:status().settled and y.rays==7 and math.abs(halong+.7288)<2e-4,where..": the half-extent attempt again, laid half back: "..halong)
            budget(h,where)
        end
        -- The level's unloading inside a moved-back attempt's ray: nothing settled or drawn, and no later call.
        local u=laid(wb(rider_at(0,0)))
        blocked(u)
        check(u.leave(),"unloading in a ray: drawn")
        stepped(u,500)
        u.on_ray=function(n) if n==3 then u.on_ray=nil;u.owner:level_unloading() end end
        stepped(u)
        local before=calls(u)
        ticks(u,100)
        check(gone(u) and calls(u)==before,"unloading in a ray: nothing drawn and no SDK call after")
        -- A publication of the moved-back lay that fails part-way: retried RETRY_MS after the first attempt with no ray
        -- or read, then settled, and the watch counts from the completed publication.
        local r=laid(wb(rider_at(0,0)))
        blocked(r)
        check(r.leave(),"lay pending: drawn")
        stepped(r,500)
        r.refuse_set=12
        local z=stepped(r)
        check(z.rays==7 and r.owner:status().pending and not r.owner:status().settled,"lay pending: the half-extent lay failed part-way")
        r.refuse_set=nil
        local reads,rays=r.rider_reads,#r.rays
        local done
        for t=1,40 do stepped(r);if r.owner:status().settled and not r.owner:status().pending then done=t;break end end
        check(done==31 and r.rider_reads==reads and #r.rays==rays,"lay pending: published at the tick RETRY_MS after the first attempt: "..tostring(done))
        local _,_,ralong=placed(r)
        check(math.abs(ralong+.7288)<2e-4,"lay pending: half back")
        for _=1,29 do stepped(r) end
        check(r.rider_reads==reads,"lay pending: no read for 29 ticks after the publication")
        stepped(r)
        check(r.rider_reads==reads+1,"lay pending: the watch's first read 30 ticks after it")
        -- The level's unloading, a clear or the plugin's unload between the ticks: the round goes with the candidate.
        for _,what in {"level_unloading","clear","unload"} do
            local k=laid(wb(rider_at(0,0)))
            blocked(k)
            check(k.leave(),what..": drawn")
            stepped(k,500)
            k.owner[what](k.owner)
            local before2=calls(k)
            ticks(k,100)
            check(gone(k) and calls(k)==before2,what..": nothing drawn and no SDK call after")
            -- After a clear (as a Mount's) the next ride's end leaves its bike; after an unloading a leave needs a
            -- Mount since it (leave), and after unload nothing does.
            if what=="clear" then
                check(k.leave(),what..": the next ride's end drawn")
                local n1=stepped(k,500)
                check(n1.clock==1 and n1.rays==19 and not k.owner:status().settled,what..": its own first attempt")
            end
        end
        -- A second leave between the ticks: the new ride's end starts its own round, a first attempt read by the clock.
        local l=laid(wb(rider_at(0,0)))
        blocked(l)
        check(l.leave(),"second leave: drawn")
        stepped(l,500)
        check(l.leave(),"second leave: the next ride's end drawn")
        local m1,m2=stepped(l),stepped(l)
        check(m1.clock==1 and m1.rays==19 and m2.clock==0 and m2.rays==7 and l.owner:status().settled,"second leave: a first attempt, then its own half-extent attempt: "..m1.rays.." "..m2.rays)
        budget(l,"second leave")
    end)

    -- Night 14's review of a27ccf6a: each case below fails with one change to parked_bike.lua that every case above
    -- let through (named in each).
    case("round seven: laid by the sixth round's whole-extent attempt after five misses, the watch's one more attempt there finds no place: no miss is counted and the bike stays",function()
        -- Five rounds with no ground; then the sixth round's half places refused by a top under their front corners and
        -- the whole-extent place taken; the rider at rest from the watch's second read, inside the moved footprint
        -- (0.8 m to the first side, 1.5 m behind), and no ground for the one more attempt. A one more attempt never
        -- counts: counted, it would be the sixth miss and remove the bike lying there (the stage block's own "if again
        -- then return end" taken out).
        local places={}
        for k=1,3*GIVE_UP_ATTEMPTS do places[k]={0,0} end
        places[#places+1]={.8,-1.5}
        local f=laid(wb(path(places)))
        f.ground=function() return nil end
        check(f.leave(),"drawn")
        for _=1,GIVE_UP_ATTEMPTS-1 do round(f) end
        check(f.removes==0 and f.owner:status().visible and f.rider_reads==3*(GIVE_UP_ATTEMPTS-1),"five misses, still drawn, three reads a round")
        f.ground=function(x,z) local _,a=t_a(f,x,z);if a>-.30 then return f.root[2]+.50 end;return f.root[2] end
        local a,b,c=stepped(f,500),stepped(f),stepped(f)
        local s,_,along=placed(f)
        check(f.owner:status().settled and a.rays==19 and b.rays==14 and c.rays==7 and s==1 and math.abs(along+1.4576)<2e-4,
            "laid by the sixth round's whole-extent attempt, the first side 1.458 m back: "..a.rays.." "..b.rays.." "..c.rays.." "..along)
        local lay=f.copy()
        f.ground=function() return nil end
        local per={}
        for t=1,700 do per[t]=stepped(f) end
        local at={}
        for t,p in per do if p.rays>0 then at[#at+1]=t end end
        check(same(at,{90}) and per[90].rays==2 and per[90].in_place==0 and per[90].reads==1,
            "the one more attempt at the third read, each side refused at its first ray, no in place: "..list(at))
        check(f.removes==0 and drawn_as(f,lay) and f.owner:status().settled and f.owner:status().visible,"nothing published, nothing removed: removes "..f.removes)
        budget(f,"the last round")
    end)

    case("round seven: the level's name between the ticks of a round: a change drops the round with the candidate, a name that cannot be read holds it",function()
        -- A change read at the half-extent tick, or at the whole-extent tick after a refused half: the candidate is
        -- cleared there, before any rider read, ray or clock read, and no SDK call follows. Fails when a moved-back tick
        -- skips the level read (the old level's candidate then searched in the new level).
        for _,at in {1,2} do
            local f=laid(wb(rider_at(0,0)))
            f.ground=function(x,z) local _,a=t_a(f,x,z);if a>-.30 then return f.root[2]+.50 end;return f.root[2] end
            check(f.leave(),at..": drawn")
            local a=stepped(f,500)
            check(a.rays==19 and not f.owner:status().settled,at..": the first attempt lays nothing")
            if at==2 then local b=stepped(f);check(b.rays==14 and not f.owner:status().settled,at..": the half refused: "..b.rays) end
            f.world="another level"
            local c=stepped(f)
            check(c.rays==0 and c.reads==0 and c.clock==0 and gone(f),at..": the name change drops the round: "..c.rays.." "..c.reads)
            local before=calls(f)
            ticks(f,100)
            check(calls(f)==before,at..": no SDK call after: "..before.." against "..calls(f))
        end
        -- A name that cannot be read at the half-extent tick is not evidence of travel: nothing is read or cast, and the
        -- half-extent attempt runs at the next tick that reads the name, with no clock read, alone on it.
        local f=laid(wb(rider_at(0,0)))
        blocked(f)
        check(f.leave(),"unreadable: drawn")
        stepped(f,500)
        f.world=""
        local b=stepped(f)
        check(b.rays==0 and b.reads==0 and b.clock==0 and not f.owner:status().settled and f.owner:status().visible,"unreadable: no read and no ray")
        f.world="flat level"
        local c=stepped(f)
        local _,_,along=placed(f)
        check(f.owner:status().settled and c.rays==7 and c.clock==0 and c.reads==1 and math.abs(along+.7288)<2e-4,"unreadable: then the half-extent attempt: "..c.rays)
        budget(f,"unreadable")
    end)

    case("round seven: the candidate going inside the whole-extent attempt neither counts nor moves the round on: given up at the sixth whole round",function()
        -- As the nothing-passes case: 19, 15 and 15 rays a round. Four misses; round five's whole-extent attempt is cut by
        -- a Mount's suspend at its third ray; after the refused Mount's resume the whole-extent attempt runs again (15
        -- rays, no clock read) and is round five's miss. The resume cleared the retry time (as at 52f04a8e), so round
        -- six's first attempt follows on the next tick; it is given up at its whole-extent attempt. Fails when a
        -- candidate gone in a whole-extent ray counts a miss (given up a round early).
        local f=laid(wb(rider_at(0,0)))
        f.ground=function(x,z,y,n) if n==19 then return nil end;if f.in_place(x,z) then return y end;return y-.30 end
        check(f.leave(),"drawn")
        for _=1,4 do round(f) end
        check(f.removes==0 and f.owner:status().visible,"four misses, drawn")
        stepped(f,500);stepped(f)
        f.on_ray=function(n) if n==3 then f.on_ray=nil;f.owner:suspend() end end
        local w=stepped(f)
        check(w.rays==3 and f.removes==8 and not f.owner:status().settled,"suspended inside the whole-extent attempt: "..w.rays)
        check(f.owner:resume(),"resumed")
        local again=stepped(f)
        check(again.rays==15 and again.clock==0 and again.in_place==0 and again.reads==1,"the whole-extent attempt again: "..again.rays.." "..again.clock)
        check(f.owner:status().visible and not f.owner:status().settled,"five misses: still drawn")
        local removes=f.removes
        local r1,r2=stepped(f),stepped(f)
        check(r1.rays==19 and r1.clock==1 and r2.rays==15 and f.removes==removes and f.owner:status().visible,"round six's first and half-extent attempts: "..r1.rays.." "..r2.rays)
        local r3=stepped(f)
        check(r3.rays==15 and f.removes==removes+8 and gone(f),"given up at round six's whole-extent attempt: "..r3.rays)
        budget(f,"gone in the whole")
    end)

    case("round seven: a moved-back place on ground sloping along the heading: its plane carried back to the ride's end's own x,z",function()
        -- Ground rising 0.55 along the heading (29 degrees) through the ride's end, the bike upright on it; every ray of
        -- the first attempt (and, for the whole extent, of the half-extent attempt) misses. Carried back to the ride's
        -- end the moved place's plane is the ride's end's ground: laid on seven rays, none at the ride's end. Carried
        -- from the unmoved place, or not carried, it is 0.40 m (half) or 0.80 m (whole) off it, the ray at the ride's
        -- end finds the ride's end's ground and the place is refused. Downhill (ground rising 0.55 behind) the half
        -- place is laid the same way; the whole place's back corners would be 1.20 m over the ride's end, above where the
        -- rays start (1 m up), so it has no ground and is refused at each side's second ray.
        for _,o in {{sa=.55,k=1},{sa=.55,k=2},{sa=-.55,k=1},{sa=-.55,k=2,refused=true}} do
            local why=o.sa.." "..o.k
            local h={math.sin(.7),0,math.cos(.7)}
            local f=laid({yaw=.7,boxes=SHIPPED,skater=rider_at(0,0),b=o.sa*h[1],c=o.sa*h[3]})
            f.ground=function(_,_,y) if #f.per_step<o.k then return nil end;return y end
            check(f.leave(),why..": drawn")
            stepped(f,500)
            for _=2,o.k do stepped(f) end
            local last=stepped(f)
            if o.refused then
                check(not f.owner:status().settled and last.rays==4 and last.at_end==0,why..": no ground over the rays' start: "..last.rays)
            else
                check(f.owner:status().settled and last.rays==7 and last.at_end==0 and last.in_place==0,why..": laid on seven rays, none at the ride's end: "..last.rays.." "..last.at_end)
                local s,_,along=placed(f)
                check(s==1 and math.abs(along+.7288*o.k)<2e-3,why..": the first side, moved back by the stage: "..along)
                check(math.abs(low_over(f,SHIPPED,{a=0,b=f.b,c=f.c})-.015)<1e-4,why..": its lowest box corner 15 mm over the slope")
            end
            budget(f,why)
        end
        -- A bike ridden up a slope to a block: a top 0.90 m up from 0.30 m behind the ride's end on, and behind it ground
        -- rising 0.25 m a metre to the ride's end's height (review of a27ccf6a). The first attempt and the half places
        -- meet the top; the whole-extent place lies on the slope and is laid there.
        local f=laid(wb(rider_at(0,0)))
        f.ground=function(x,z) local _,a=t_a(f,x,z);if a>-.30 then return f.root[2]+.90 end;return f.root[2]+.25*a end
        check(f.leave(),"up to a block: drawn")
        local a,b,c=stepped(f,500),stepped(f),stepped(f)
        local _,_,along=placed(f)
        check(f.owner:status().settled and c.rays==7 and c.at_end==0 and math.abs(along+1.4576)<2e-3,
            "up to a block: laid by the whole-extent attempt on seven rays, 1.458 m back: "..a.rays.." "..b.rays.." "..c.rays)
        budget(f,"up to a block")
    end)

    case("round seven: a moved-back place's rays and the bike's origin move back by the same share of the frame's own extent, with the shipped boxes and with longer ones",function()
        -- The rider at the ride's end; every ray of the attempts before the stage misses. At stage k the seven rays are at
        -- the seven spots of the side frame's footprint moved back by BEHIND[k] of its own extent along the heading (the
        -- centre, the four corners, two across the middle), shifted by the rule from the moved footprint, and part 1's
        -- origin is moved back by the same; at the half extent on flat ground the front-most box corner is at the ride's
        -- end. The longer boxes (every part 1.2 m long) give the frame an extent other than the shipped 1.458 m. Fails
        -- when the footprint moves back by less than the origin, and when the offset is a fixed length.
        for _,boxes in {SHIPPED,same_boxes({-.1,0,-.6},{.1,.4,.6})} do
            local e=extents({yaw=.7,boxes=boxes})[1]
            local long=boxes~=SHIPPED
            if long then check(math.abs((e.a1-e.a0)-1.4576)>.5,"the longer boxes' extent: "..(e.a1-e.a0)) end
            for _,k in {1,2} do
                local why=(long and "longer " or "shipped ")..k
                local f=laid({yaw=.7,boxes=boxes,skater=rider_at(0,0)})
                f.ground=function(_,_,y) if #f.per_step<k then return nil end;return y end
                check(f.leave(),why..": drawn")
                stepped(f,500)
                for _=2,k do stepped(f) end
                local from=#f.rays
                local last=stepped(f)
                check(f.owner:status().settled and last.rays==7,why..": laid on seven rays: "..last.rays)
                local m=moved(e,k)
                local shift=rule_shift(0,0,m)
                local am=(m.a0+m.a1)/2
                local want={{(m.t0+m.t1)/2,am},{m.t0,m.a0},{m.t1,m.a0},{m.t1,m.a1},{m.t0,m.a1},{m.t0+(m.t1-m.t0)/4,am},{m.t0+3*(m.t1-m.t0)/4,am}}
                for i,spot in want do
                    local t,a=t_a(f,f.rays[from+i][1],f.rays[from+i][2])
                    check(math.abs(t-shift-spot[1])<1e-5 and math.abs(a-spot[2])<1e-5,why..": ray "..i.." at its spot of the moved footprint: "..(t-shift).." "..a.." against "..spot[1].." "..spot[2])
                end
                local s,got,along=placed(f)
                check(s==1 and math.abs(got-shift)<1e-5 and math.abs(along+BEHIND[k]*(e.a1-e.a0))<1e-5,why..": the origin back by "..BEHIND[k].." of "..(e.a1-e.a0)..": "..along)
                -- The drawn boxes' ends along the heading are the moved footprint's; both sets of boxes are as long ahead of
                -- the root as behind it, so at the half extent the front end is at the ride's end.
                local _,_,back,front=lying_on(f.sets,boxes,f.root,f.side,f.heading,f.root[2])
                check(math.abs(back-m.a0)<1e-5 and math.abs(front-m.a1)<1e-5,why..": the drawn boxes' ends are the moved footprint's: "..back.." "..front)
                if k==1 then check(math.abs(front)<1e-5,why..": the front-most box corner at the ride's end: "..front) end
                budget(f,why)
            end
        end
    end)

    case("round seven: the rider against the moved footprint's far side and on the line",function()
        -- The block ahead refuses the first attempt. A rider 1.6 m to the first side and 1.0 m behind is beside the
        -- half-moved footprint along the heading but beyond its far side by more than LAY_CLEAR_M: neither side is
        -- moved, and the first side is laid half back at shift 0 (fails when the far-side test is left out at a
        -- moved-back attempt: the first side's shift is then 2.03 m, so the other side is tried first and laid). A
        -- rider 0.015 m across is on the line (RIDER_AT_END_M): the shift is LAY_CLEAR_M - t0, as at an upright stop
        -- (fails when on_line is taken at first attempts only: 0.445 m).
        local e=extents({yaw=.7,boxes=SHIPPED})
        local f=laid(wb(rider_at(1.6,-1.0)))
        blocked(f)
        check(f.leave(),"far side: drawn")
        stepped(f,500)
        local b=stepped(f)
        local m=moved(e[1],1)
        check(-1.0>m.a0-ALONG_CLEAR_M and -1.0<m.a1+ALONG_CLEAR_M and 1.6>=m.t1+LAY_CLEAR_M and rule_shift(1.6,-1.0,m)==0 and rule_shift(-1.6,-1.0,moved(e[-1],1))==0,
            "far side: the rule moves neither side")
        local s,shift,along=placed(f)
        check(f.owner:status().settled and b.rays==7 and s==1 and math.abs(shift)<1e-6 and math.abs(along+.7288)<2e-4,
            "far side: the first side at shift 0, half back: "..s.." "..shift.." "..along)
        budget(f,"far side")
        local g=laid(wb(rider_at(.015,-.043)))
        blocked(g)
        check(g.leave(),"on the line: drawn")
        stepped(g,500)
        local c=stepped(g)
        local s2,shift2,along2=placed(g)
        check(g.owner:status().settled and c.rays==7 and s2==1 and math.abs(shift2-(LAY_CLEAR_M-e[1].t0))<1e-6 and math.abs(along2+.7288)<2e-4,
            "on the line: the first side at LAY_CLEAR_M - t0, half back: "..s2.." "..shift2.." "..along2)
        budget(g,"on the line")
    end)

    -- Round eight (night 15): the floor and the place kept at the rider's feet (parked_bike.lua step), after the game
    -- trials of 2026-11-20 (the plugin at 96a2cdde with the trial copy's TRIAL_PARK log lines, ReSkate.log, as each case
    -- says). In TRIAL_PARK lines heights are from the leave's root, "across" is negative to the first side and the
    -- rider's place is given as rider_at takes it (towards the first side, along the heading).
    local function at_end_xz(f,x,z) return math.abs(x-f.root[1])<1e-3 and math.abs(z-f.root[3])<1e-3 end
    -- The try (1, 2, ...) and the attempt in it (0 the first, 1 and 2 the moved-back ones) of the step in progress, on
    -- the laid fixture stepped three ticks a try.
    local function attempt_of(f) local s=#f.per_step;return math.floor(s/3)+1,s%3 end
    -- Whether the n-th ray (at x,z) is where the log has it, (across, along), to its 0.01 m; the misses go in off. A
    -- spot given as false is not in the log.
    local function where_logged(f,spots,x,z,n,off)
        local spot=spots[n]
        if spot==false then return end
        local t,a=t_a(f,x,z)
        if not (spot and math.abs(-t-spot[1])<=.006 and math.abs(a-spot[2])<=.006) then off[#off+1]=n..": "..(-t).." "..a end
    end
    -- Trial t463: "Ride ended: following body observation unavailable" (line 641); the leave's root
    -- 617.853,199.317,1084.992, yaw -0.898 (line 649). The first try's first attempt read the rider 0.429 m to the first
    -- side and 0.346 m behind (line 652), tried the other side first at 0.002 m and the first at 0.859 m (line 653); the
    -- heights of the other side's seven rays (line 654), the first side's (line 656) and where it stood's five (line
    -- 658), in the order cast: where it stood's first ray, at the ride's end's own x,z, read 0.574 m under the ride's end.
    -- No place (lines 659 to 661). Its two moved-back attempts read the rider and the heights of each side's seven rays in
    -- the order cast (lines 663 to 677); no place. The fifth try's first attempt read the rider 0.327 m to the other side
    -- and 1.308 m ahead (line 726), tried the first side first, neither moved (line 727); the heights of its rays (lines
    -- 728 to 730): where it stood's five 0.207 to 0.423 m over the ride's end, 0.313 m at its own x,z, a plane 0.314 m
    -- over it; taken, the rider 0.660 m from its footprint (line 731), and the bike laid there (lines 732, 733).
    -- CONSTRUCTED: the bike's lean (y 0.581, line 649; the fixture's bike is upright); tries 2 to 4 read what the first
    -- did and every moved-back attempt what the first try's did, by ray order (the log has other readings for some and
    -- none for others; all of them found no place); try 6 reads what try 5 did.
    local T463={root={617.853,199.317,1084.992},yaw=-.898,
        first={rider={.429,-.346},rays={-.574,.160,-.574,-.574,-.574,-.574,-.574,-.574,.141,-.574,-.574,-.574,-.574,-.574,-.574,-.574,-.574,-.574,.035},
            spots={{.51,0},{-.01,-.73},{1.03,-.73},{1.03,.73},{-.01,.73},{.25,0},{.77,0},{-1.37,0},{-.85,-.73},{-1.88,-.73},{-1.88,.73},
                {-.85,.73},{-1.11,0},{-1.63,0},{0,0},{.37,-.47},{-.37,.47},{.47,.37},{-.47,-.37}}},
        fifth={rider={-.327,1.308},rays={.316,.582,.457,-.079,.133,.326,.302,.267,.583,-.574,-.574,.135,.300,-.574,.313,.395,.230,.207,.423},
            spots={{-.51,0},{.01,-.73},{-1.02,-.73},{-1.02,.73},{.01,.73},{-.25,0},{-.77,0},{.51,0},{-.01,-.73},{1.02,-.73},{1.02,.73},
                {-.01,.73},{.25,0},{.77,0},{0,0},{.37,-.47},{-.37,.47},{.47,.37},{-.47,-.37}}},
        back={{rider={.419,-.291},rays={-.574,.345,-.574,-.574,-.574,.164,-.574,-.082,.312,-.574,-.574,-.574,.128,-.574}},
            {rider={.408,-.237},rays={.375,.707,.626,.152,.188,.384,.345,-.574,.708,-.574,-.574,.189,.320,-.574}}}}

    case("round eight, t463: where it stood read 0.887 m over what its first ray there read at the first try is not laid on at the fifth; given up at the sixth",function()
        -- At 9ec90eef the fifth try's first attempt laid the bike there, as in the game (shown on a scratch copy of
        -- 9ec90eef, not here). Now the floor, 0.574 m under the ride's end from the first try's ray there, refuses it,
        -- as the fifth try's own first ray there has come up 0.887 m over it (its plane 0.888 m): the try goes on, and
        -- with those readings lasting the sixth try's last attempt removes the bike. Back on the first try's ground
        -- from the fifth try on (every ray 0.574 m under the ride's end), it is laid there.
        for _,later in {false,true} do
            local why=later and "back on the ground" or "as logged"
            local f
            f=laid({root=T463.root,yaw=T463.yaw,boxes=SHIPPED,skater=function(g)
                local try,kind=attempt_of(g)
                local p=try>=5 and T463.fifth.rider or kind==0 and T463.first.rider or T463.back[kind].rider
                return rider_at(p[1],p[2])(g)
            end})
            local off={}
            f.ground=function(x,z,_,n)
                local try,kind=attempt_of(f)
                if later and try>=5 then return f.root[2]-.574 end
                local h
                if kind==0 then
                    local t=try>=5 and T463.fifth or T463.first
                    if try==1 or try==5 then where_logged(f,t.spots,x,z,n,off) end
                    h=t.rays[n]
                else h=T463.back[kind].rays[n] end
                return h and f.root[2]+h
            end
            check(f.leave(),why..": drawn as the ride left it")
            local upright=f.copy()
            for try=1,4 do
                local a,b,c=stepped(f,500),stepped(f),stepped(f)
                check(a.rays==19 and a.at_end==1 and a.clock==1 and b.rays==14 and c.rays==14 and b.clock==0 and c.clock==0
                    and not f.owner:status().settled and drawn_as(f,upright),why..": try "..try..": 19, 14 and 14 rays, no place: "..a.rays.." "..b.rays.." "..c.rays)
            end
            check(#off==0,why..": the first try's rays where the log has them, to its 0.01 m: "..table.concat(off,", "))
            local a=stepped(f,500)
            if later then
                local s,shift=laid_side(f,f.root)
                local _,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,f.side,f.heading,vector.create(0,f.root[2]-.574,0).y)
                -- To a millimetre: the leave's root is taken from the sample's 32-bit position, not from T463.root.
                check(f.owner:status().settled and a.rays==8 and a.at_end==1 and s==1 and math.abs(shift)<1e-3 and math.abs(low-.015)<1e-3,
                    why..": laid at the fifth try's first attempt on the first side, not moved, on the ground: "..a.rays.." "..s.." "..shift.." "..low)
            else
                check(#off==0,why..": the fifth try's rays where the log has them, to its 0.01 m: "..table.concat(off,", "))
                check(not f.owner:status().settled and drawn_as(f,upright) and a.rays==19 and a.at_end==1,
                    why..": the fifth try's first attempt lays nothing, on the rays the log has: "..a.rays)
                local b,c=stepped(f),stepped(f)
                check(b.rays==14 and c.rays==14 and f.removes==0 and drawn_as(f,upright),why..": the fifth try's moved-back attempts, no place")
                local d,e,g=stepped(f,500),stepped(f),stepped(f)
                check(d.rays==19 and e.rays==14 and g.rays==14 and f.removes==8 and gone(f),why..": removed at the sixth try's whole-length attempt: "..f.removes)
            end
            budget(f,why)
        end
    end)

    -- The laid fixture (o) whose sides' rays all miss and whose moved-back attempts' rays miss; where it stood's five read,
    -- at try k, tries[k] (the last one after the list ends): {e, l, u=}, its ray at the ride's end e over the ride's end
    -- (nil: a miss) and its four others l, one of them l+0.5 when u (so its plane is uneven). Three ticks a try.
    local function in_place_tries(o,tries)
        local f=laid(o)
        f.ground=function(x,z,_,n)
            local s=#f.per_step
            if s%3~=0 or not f.in_place(x,z) then return nil end
            local t=tries[math.min(math.floor(s/3)+1,#tries)]
            if at_end_xz(f,x,z) then return t[1] and f.root[2]+t[1] end
            if t.u and n==4 then return f.root[2]+t[2]+.5 end
            return f.root[2]+t[2]
        end
        return f
    end
    -- The rider read 3 m ahead: beyond every footprint's ends by more than ALONG_CLEAR_M and KEEP_CLEAR_M, so no side is
    -- moved and nothing is kept at the rider's feet.
    local CLEAR=rider_at(0,3)
    local function try_of(f,why,want)
        local a,b,c=stepped(f,500),stepped(f),stepped(f)
        check(a.rays==want and b.rays==2 and c.rays==2 and b.clock==0 and c.clock==0,why..": "..want..", 2 and 2 rays: "..a.rays.." "..b.rays.." "..c.rays)
        return a
    end

    case("round eight: the floor is the lowest reading of where it stood's first ray: a place more than SIDE_STEP_M over it is refused, on lower ground laid",function()
        -- A low reading first, higher ground later: refused at every try, also after a Mount's suspend and a refused
        -- Mount's resume between the ticks or the tries; ground within SIDE_STEP_M of the floor later is laid. In every
        -- world of this case where it stood's own first ray, at the ride's end, reads the ground it lies on, so a place
        -- over the floor is one whose reading there has come up as far, and it is refused for that. Fails when
        -- where it stood's first ray does not feed the floor, when the floor is the highest reading, when the test is
        -- left out for where it stood, and when a suspend drops the floor.
        for _,mount in {"none","inside","between"} do
            local why="low first, mount "..mount
            local f=in_place_tries(wb(CLEAR),{{-.60,0,u=true},{0,0},{0,0},{-.45,-.45}})
            check(f.leave(),why..": drawn")
            local upright=f.copy()
            local a=stepped(f,500)
            check(a.rays==7 and a.at_end==1 and not f.owner:status().settled,why..": try 1: one ray a side, five in place, uneven")
            if mount=="inside" then f.owner:suspend();check(f.owner:resume(),why..": resumed") end
            stepped(f);stepped(f)
            if mount=="between" then f.owner:suspend();check(f.owner:resume(),why..": resumed") end
            for try=2,3 do
                try_of(f,why..": try "..try,7)
                check(not f.owner:status().settled and drawn_as(f,upright),why..": try "..try..": level ground at the ride's end's height, 0.60 m over the floor: not laid")
            end
            local d=stepped(f,500)
            check(d.rays==7 and f.owner:status().settled,why..": try 4: ground 0.15 m over the floor laid")
            local _,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,f.side,f.heading,vector.create(0,f.root[2]-.45,0).y)
            check(math.abs(low-.015)<1e-4,why..": in place, 15 mm over its ground: "..low)
            budget(f,why)
        end
        -- A high reading first and a lower one later: the floor is the lower, so ground at the first reading's height is
        -- refused and ground at the lower laid. Fails when the floor is the first reading.
        local f=in_place_tries(wb(CLEAR),{{0,0,u=true},{-.60,0,u=true},{0,0},{-.60,-.60}})
        check(f.leave(),"high first: drawn")
        try_of(f,"high first: try 1",7);try_of(f,"high first: try 2",7)
        check(not f.owner:status().settled,"high first: two tries, no place")
        try_of(f,"high first: try 3",7)
        check(not f.owner:status().settled,"high first: try 3: ground at the first reading's height, 0.60 m over the lower: not laid")
        local d=stepped(f,500)
        local _,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,f.side,f.heading,vector.create(0,f.root[2]-.60,0).y)
        check(d.rays==7 and f.owner:status().settled and math.abs(low-.015)<1e-4,"high first: try 4: laid on the lower ground: "..low)
        -- The edge: 0.199 and 0.1999 m over the floor laid, 0.2001 and 0.201 m not (the SDK's hits are vectors of
        -- 32-bit floats, so the edge is pinned to a tenth of a millimetre, not exactly). The reading at the ride's end
        -- comes up with the place, by as much; the two edges apart are in "the floor's two edges to 0.1 mm".
        for _,over in {.199,.1999,.2001,.201} do
            local g=in_place_tries(wb(CLEAR),{{-.60,0,u=true},{-.60+over,-.60+over}})
            check(g.leave(),over..": drawn")
            try_of(g,over..": try 1",7)
            local b=stepped(g,500)
            check(b.rays==7 and g.owner:status().settled==(over<SIDE_STEP_M),over..": "..(over<SIDE_STEP_M and "laid" or "not laid"))
        end
        -- A reading only a little lower lowers the floor too: 0.600 then 0.605 m under the ride's end (both uneven), then
        -- level ground 0.402 m under it, 0.198 m over the first reading and 0.203 m over the second, the reading there
        -- come up as far: not laid at the third try. Fails when the floor takes only a reading lower by a centimetre
        -- or more.
        local k=in_place_tries(wb(CLEAR),{{-.60,-.60,u=true},{-.605,-.605,u=true},{-.402,-.402}})
        check(k.leave(),"a little lower: drawn")
        local as_left=k.copy()
        try_of(k,"a little lower: try 1",7);try_of(k,"a little lower: try 2",7)
        local c=stepped(k,500)
        check(c.rays==7 and not k.owner:status().settled and drawn_as(k,as_left),"a little lower: try 3: ground 0.203 m over the lower reading: not laid")
        -- The next ride's end starts with no floor: after a first attempt that read 0.60 m under the ride's end, a second
        -- leave at the same place, with level ground at the ride's end's height, lays its bike at its first attempt.
        -- Fails when the floor is carried to the next ride's end.
        local h=in_place_tries(wb(CLEAR),{{-.60,0,u=true}})
        check(h.leave(),"next ride's end: drawn")
        stepped(h,500)
        check(h.leave(),"next ride's end: the second leave drawn")
        h.ground=function(x,z,y) if h.in_place(x,z) then return y end;return nil end
        local n=stepped(h)
        check(n.rays==7 and n.clock==1 and h.owner:status().settled,"next ride's end: laid at its first attempt: "..n.rays)
    end)

    case("round eight: the floor fed by the ray at the ride's end of the SIDE_STEP_M rule, in a first and a moved-back attempt; sides and moved-back sides over it refused when the reading there has come up, the one more attempt too",function()
        -- A ride's end 0.60 m over level ground, the rider on the line (both sides moved 0.43 m): at the first try the
        -- first side's seven rays on a top 0.35 m under the ride's end, the other side's missing, where it stood's four
        -- others uneven. The first side casts the ray at the ride's end, which reads the ground, and is refused (0.25 m
        -- off it); that ray makes the floor. At the second try the other side's rays read a top 0.15 m under the ride's
        -- end, within SIDE_STEP_M of its height, 0.45 m over the floor. Its first attempt's ray at the ride's end (cast
        -- again for the first side) reads the ride's end's height, 0.60 m over the floor: the reading there has come
        -- up, so the other side is refused, on 19 rays with one at the ride's end; at 9ec90eef it was laid there. With
        -- that ray still reading the floor it is laid there on 15 rays, as at 9ec90eef (the first build of the floor
        -- refused it whatever the reading). Fails when that ray does not feed the floor, when the test is against the
        -- ride's end's height, and when it is left out for sides at the ride's end.
        local function tops(f,first,other,at)
            return function(x,z)
                if at_end_xz(f,x,z) then return f.root[2]+at end
                if f.in_place(x,z) then return f.root[2]+(x>f.root[1]+.5 and 0 or -.60) end
                local t=t_a(f,x,z)
                if t>.2 then return first and f.root[2]+first end
                if t<-.2 then return other and f.root[2]+other end
                return f.root[2]
            end
        end
        for _,up in {true,false} do
            local why=up and "first attempt, come up" or "first attempt, the floor again"
            local f=laid(wb(rider_at(0,0)))
            local try1,try2=tops(f,-.35,nil,-.60),tops(f,-.35,-.15,up and 0 or -.60)
            f.ground=function(x,z)
                local s=#f.per_step
                if s==0 then return try1(x,z) elseif s<3 then return nil end
                return try2(x,z)
            end
            check(f.leave(),why..": drawn")
            local upright=f.copy()
            local a,b,c=stepped(f,500),stepped(f),stepped(f)
            local _,first=root_rays(f)
            check(not f.owner:status().settled and drawn_as(f,upright) and a.rays==13 and a.at_end==1 and first==8 and b.rays==2 and c.rays==2,
                why..": the first try: 7, the ride's end, 1 and in place's four, nothing laid or kept: "..a.rays.." "..tostring(first))
            local d=stepped(f,500)
            if up then
                check(not f.owner:status().settled and drawn_as(f,upright) and d.rays==19 and d.at_end==1,
                    why..": the second try: 7, the ride's end, 7 and in place's four, nothing laid: "..d.rays.." "..d.at_end)
            else
                local s,shift=laid_side(f,f.root)
                check(f.owner:status().settled and d.rays==15 and d.at_end==1 and s==-1 and math.abs(shift-.431)<.002,
                    why..": the second try: the other side laid on 15 rays: "..d.rays.." "..s.." "..shift)
            end
            budget(f,why)
        end
        -- In a moved-back attempt: the first attempt's rays all miss (no floor yet); at the half-length attempt the
        -- first side's moved rays on the top 0.35 m under the ride's end cast the ray there, which reads the ground
        -- 0.60 m under it, the floor, and the other side's miss; at the whole-length attempt both sides lie on ground
        -- at the ride's end's height, 0.60 m over the floor, and the ray at the ride's end, cast for the first side's
        -- test, reads that height too: come up, both refused, 15 rays with one there. With that ray reading the floor
        -- the first side is laid a whole length back on 8 rays, not moved (the rider is beyond its front end), where
        -- 9ec90eef laid it on 7. A moved-back side within SIDE_STEP_M of the ride's end's height over a known floor:
        -- fails when the test is left out for moved-back sides.
        for _,up in {true,false} do
            local why=up and "moved back, come up" or "moved back, the floor again"
            local g=laid(wb(rider_at(0,0)))
            local behind=tops(g,-.35,nil,-.60)
            g.ground=function(x,z)
                local s=#g.per_step
                if s==0 then return nil end
                if s==1 then return behind(x,z) end
                if at_end_xz(g,x,z) then return g.root[2]+(up and 0 or -.60) end
                return g.root[2]
            end
            check(g.leave(),why..": drawn")
            local upright2=g.copy()
            local a2,b2,c2=stepped(g,500),stepped(g),stepped(g)
            check(a2.rays==3 and b2.rays==9 and b2.at_end==1 and b2.clock==0 and c2.clock==0,
                why..": 3, then 7, the ride's end and 1: "..a2.rays.." "..b2.rays)
            if up then
                check(c2.rays==15 and c2.at_end==1 and not g.owner:status().settled and drawn_as(g,upright2) and g.removes==0,
                    why..": the whole-length attempt, 7, the ride's end and 7, nothing laid: "..c2.rays.." "..c2.at_end)
            else
                local s,shift,along=placed(g)
                check(c2.rays==8 and c2.at_end==1 and g.owner:status().settled and s==1 and math.abs(shift)<1e-6 and math.abs(along+1.4576)<2e-3,
                    why..": the first side laid a whole length back, 8 rays: "..c2.rays.." "..s.." "..shift.." "..along)
            end
            budget(g,why)
        end
        -- The floor from the first attempt's ray at the ride's end (where it stood's first, 0.60 m under it), then
        -- everything at the ride's end's height, or 0.10 m over it, the ray there too: come up, 0.60 or 0.70 m over the
        -- floor, so both moved-back attempts are refused, each casting the ray at the ride's end once for its first
        -- side and reusing it for the other: 15 rays each (14, none there, when the first build refused them unread).
        for _,top in {0,.10} do
            local k=in_place_tries(wb(rider_at(0,0)),{{-.60,0,u=true}})
            local w=k.ground
            k.ground=function(x,z,y,n) if #k.per_step==0 then return w(x,z,y,n) end;return k.root[2]+top end
            check(k.leave(),top..": drawn")
            local upright3=k.copy()
            local a3,b3,c3=stepped(k,500),stepped(k),stepped(k)
            check(a3.rays==7 and b3.rays==15 and c3.rays==15 and b3.at_end==1 and c3.at_end==1 and not k.owner:status().settled
                and drawn_as(k,upright3),top..": both moved-back attempts refused, 15 rays each: "..b3.rays.." "..c3.rays)
        end
        -- The one more attempt: laid on the first side at the first attempt on the ground 0.30 m under the ride's end,
        -- by the ray there, which makes the floor (8 rays); the rider read 3 m ahead, then at rest in its footprint 0.5
        -- m to the first side. For the one more attempt the other side (tried first, not moved) and the first side
        -- (moved) lie on ground 0.05 m under the ride's end, 0.25 m over the floor, and where it stood is uneven. With
        -- the ray at the ride's end reading the ride's end's height (0.30 m over the floor, come up) both are refused:
        -- nothing published, on 19 rays, one there; with it reading the floor the other side is laid there on 8 rays,
        -- where 9ec90eef laid it on 7.
        for _,up in {true,false} do
            local why=up and "one more, come up" or "one more, the floor again"
            local v=watched(wo(path({{0,3},{.5,0}})),0,function(f) f.ground=function() return f.root[2]-.30 end end)
            local vf=v.f
            check(vf.per_step[1]==8 and root_rays(vf)==1 and laid_side(vf,vf.root)==1,why..": laid on eight rays, one at the ride's end")
            v.run(600,function(t) if t==1 then vf.ground=function(x,z)
                if at_end_xz(vf,x,z) then return vf.root[2]+(up and 0 or -.30) end
                if vf.in_place(x,z) then return vf.root[2]+(x>vf.root[1]+.5 and 0 or -.05) end
                return vf.root[2]-.05
            end end end)
            check(same(v.read_at,every(3)) and same(v.ray_at,{90}),why..": at rest at the third read: "..list(v.read_at).." "..list(v.ray_at))
            if up then
                check(v.per[90].rays==19 and #v.set_at==0 and drawn_as(vf,v.laid),why..": 19 rays, nothing published: "..v.per[90].rays.." "..list(v.set_at))
                check(root_rays(vf)==2,why..": one ray at the ride's end in the one more attempt")
            else
                check(v.per[90].rays==8 and same(v.set_at,{90}) and laid_side(vf,vf.root)==-1,why..": the other side laid, 8 rays: "..v.per[90].rays.." "..list(v.set_at))
            end
        end
        -- No usable ray at the ride's end: no floor, everything as at 9ec90eef. The first side on the top 0.35 m under
        -- the ride's end is refused when the ray there misses; the other side on the one 0.15 m under it is laid, 15
        -- rays.
        local e=laid(wb(rider_at(0,0)))
        local none=tops(e,-.35,-.15,0)
        e.ground=function(x,z) if at_end_xz(e,x,z) then return nil end;return none(x,z) end
        check(e.leave(),"no ray at the ride's end: drawn")
        local ea=stepped(e,500)
        local s,shift=laid_side(e,e.root)
        check(e.owner:status().settled and ea.rays==15 and ea.at_end==1 and s==-1 and math.abs(shift-.431)<.002,"no ray at the ride's end: the other side laid on 15 rays: "..ea.rays.." "..s)
    end)

    -- Trial t443: a paved square, the ride ended upright at a bike rack by the Return; the leave's root
    -- 594.324,198.807,1098.417, yaw -0.910, the bike upright (line 645). The first attempt read the rider 0.052 m to the
    -- other side and 0.165 m behind (line 647) and tried the first side first at 0.378 m, the other at 0.483 m (line 648).
    -- The first side's sixth ray, at across -0.627, read 1.000 m and was refused (line 649); the heights of the other
    -- side's seven (line 651, 0.3295 m off its plane) and where it stood's five (line 653, its plane 0.005 m over the
    -- ride's end, 0.0000 m off it), in the order cast; where it stood was taken within its limits of before, the rider read
    -- 0.042 m from its footprint, the bike laid there, 18 rays (lines 654 to 656). At the watch's second read the rider
    -- was at rest too near and the one more attempt gave the same place, 18 rays: nothing moved (lines 664 to 667).
    -- CONSTRUCTED: the first side's five rays before the refused one (not in the log; here the paving, 0.005 m up), and
    -- the refused ray's hit, here 0.4 mm over where the rays start, which ray() refuses; what lies behind (the cases).
    local T443={root={594.324,198.807,1098.417},yaw=-.910,rider={-.052,-.165},
        rays={.005,.005,.005,.005,.005,1.0004,.005,.006,.095,.896,-.006,-.002,.028,.005,.005,.005,-.003,.013},
        spots={false,false,false,false,false,{-.627,0},{.99,0},{.47,-.73},{1.51,-.73},{1.51,.73},{.47,.73},{.73,0},{1.25,0},
            {0,0},{.37,-.47},{-.37,.47},{.47,.37},{-.47,-.37}}}
    -- t443's ride's end: the first attempt (and any attempt after the round's moved-back ones) as logged; the half-length
    -- attempt's rays read half(n), the whole-length's whole(n), over the ride's end (nil: a miss); rider o.rider or
    -- t443's read.
    local function t443(half,whole,skater,off)
        local f
        f=laid({root=T443.root,yaw=T443.yaw,boxes=SHIPPED,skater=skater or rider_at(T443.rider[1],T443.rider[2])})
        f.ground=function(x,z,_,n)
            local s=#f.per_step
            local h
            if s==1 then h=half(n) elseif s==2 then h=whole(n)
            else
                if s==0 and off then where_logged(f,T443.spots,x,z,n,off) end
                h=T443.rays[n]
            end
            return h and f.root[2]+h
        end
        return f
    end
    -- The paving behind, level 0.005 m over the ride's end, and uneven ground: a side's second ray (a back corner) 0.20 m
    -- higher. Offline, not the game: sim7.py on t431's survey of that square (facts of night 15, item 2) found the two
    -- sides half a length back 0.2141 and 0.0119 m off their planes and the first side a whole length back 0.0065 m.
    local function paving() return .005 end
    local function uneven(n) if n==2 or n==9 then return .205 end;return .005 end

    case("round eight, t443: where it stood at the rider's feet is kept, not laid; laid behind when a moved-back side passes, else where it stood at the round's last attempt",function()
        -- The matrices 9ec90eef published at that first attempt: rest() of where it stood's plane, which does not depend on
        -- the rider; the same world with the rider read 3 m ahead lays them at its first attempt.
        local r=t443(paving,paving,CLEAR)
        check(r.leave(),"reference: drawn")
        local ra=stepped(r,500)
        check(r.owner:status().settled and ra.rays==18 and laid_side(r,r.root)==1,"reference: laid where it stood at the first attempt, 18 rays")
        local want=r.copy()
        for _,c in {{name="half",half=paving,whole=paving},{name="whole",half=uneven,whole=paving},{name="neither",half=uneven,whole=uneven}} do
            local off={}
            local f=t443(c.half,c.whole,nil,off)
            check(f.leave(),c.name..": drawn as the ride left it")
            local upright=f.copy()
            local sets=f.set_calls
            local a=stepped(f,500)
            check(#off==0,c.name..": the rays the log has where it has them, to its 0.01 m: "..table.concat(off,", "))
            check(a.rays==18 and a.at_end==1 and a.reads==1 and a.clock==1 and f.set_calls==sets and drawn_as(f,upright)
                and not f.owner:status().settled,c.name..": the first attempt lays nothing, on the 18 rays of line 656: "..a.rays)
            local b=stepped(f)
            if c.name=="half" then
                -- The first side half a length back at the rule's shift from the moved footprint (0.378 m, the rider
                -- inside its ends), clear of the rider by LAY_CLEAR_M; the kept place dropped; the watch holds the moved
                -- footprint, which the rider at rest where they were read is clear of: sixteen reads, nothing moves.
                local e=extents({yaw=T443.yaw,boxes=SHIPPED})
                local s,shift,along=placed(f)
                check(f.owner:status().settled and b.rays==7 and b.clock==0 and f.set_calls==sets+8 and s==1
                    and math.abs(shift-rule_shift(T443.rider[1],T443.rider[2],moved(e[1],1)))<1e-3 and math.abs(along+.7288)<1e-3,
                    c.name..": laid half back on the next tick: "..b.rays.." "..s.." "..shift.." "..along)
                local per={}
                for t=1,600 do per[t]=stepped(f) end
                local reads,rays=0,0
                for _,p in per do reads+=p.reads;rays+=p.rays end
                check(reads==WATCH_READS and rays==0 and f.set_calls==sets+8,c.name..": the watch on the moved footprint, sixteen reads, nothing moves: "..reads.." "..rays)
            else
                check(not f.owner:status().settled and b.rays==14 and b.clock==0 and f.set_calls==sets,c.name..": the half-length attempt lays nothing: "..b.rays)
                local d=stepped(f)
                if c.name=="whole" then
                    local s,shift,along=placed(f)
                    check(f.owner:status().settled and d.rays==7 and f.set_calls==sets+8 and s==1 and math.abs(along+1.4576)<1e-3,
                        c.name..": laid a whole length back on the third tick: "..d.rays.." "..along)
                else
                    -- The whole-length attempt's 14 rays, then the kept place laid on that tick: the eight sets, exactly
                    -- the matrices 9ec90eef published at the first attempt, no clock read, no further ray or read.
                    check(f.owner:status().settled and not f.owner:status().pending and d.rays==14 and d.reads==1 and d.clock==0
                        and f.set_calls==sets+8 and drawn_as(f,want),c.name..": laid where it stood on the third tick, as 9ec90eef laid it: "..d.rays)
                    -- The watch from that lay, as a lay where it stood: in place at shift 0 on the first side's unmoved
                    -- footprint, no stage. The rider at rest where read is too near it at the second read, and the one
                    -- more attempt, at the ride's end on t443's rays again (lines 664 to 667), gives the same place, 18
                    -- rays: nothing published, nothing removed or counted.
                    local per={}
                    for t=1,700 do per[t]=stepped(f) end
                    local at={}
                    for t,p in per do if p.rays>0 then at[#at+1]=t end end
                    check(same(at,{60}) and per[60].rays==18 and per[60].in_place==4 and per[60].reads==1,
                        c.name..": the one more attempt at the second read, t443's 18 rays: "..list(at).." "..(per[60] and per[60].rays or "-"))
                    check(drawn_as(f,want) and f.set_calls==sets+8 and f.removes==0 and f.owner:status().settled,c.name..": nothing moves")
                end
            end
            budget(f,c.name)
        end
    end)

    -- Trial t450: "Ride ended: following body observation unavailable" (line 638); the leave's root
    -- 606.545,199.539,1114.368, yaw -0.256 (line 645). The first attempt read the rider 0.083 m to the other side and
    -- 0.393 m ahead (line 647), tried the first side first at 0.347 m and the other at 0.514 m (line 648); the heights of
    -- the first side's seven rays (line 649), the other's (line 651), each with one ray 0.73 m ahead over the ride's end
    -- and the rest 0.53 to 0.65 m under it, and where it stood's five (line 653), 0.591 m under the ride's end at its own
    -- x,z, its plane a -0.591, b -0.023, c 0.050, 0.0000 m off it: taken within its limits of before, the rider read 0.073
    -- m from its footprint (line 654), 19 rays (line 656). CONSTRUCTED: the bike's lean (y 0.641, line 645), and the ground
    -- behind, which here goes on as where it stood's plane; the rider read at the half-length attempt as at the first.
    local T450={root={606.545,199.539,1114.368},yaw=-.256,rider={-.083,.393},plane={a=-.591,b=-.023,c=.050},
        rays={-.583,-.627,-.618,-.535,.171,-.585,-.580,-.600,-.635,-.645,-.565,.325,-.598,-.603,-.591,-.604,-.577,-.560,-.621},
        spots={{-.85,0},{-.34,-.73},{-1.37,-.73},{-1.37,.73},{-.34,.73},{-.60,0},{-1.11,0},{1.02,0},{.50,-.73},{1.54,-.73},{1.54,.73},
            {.50,.73},{.76,0},{1.28,0},{0,0},{.58,-.15},{-.58,.15},{.15,.58},{-.15,-.58}}}

    case("round eight, t450: a ride's end 0.591 m over the ground, the rider read 0.073 m from where it stood: kept; the half-length side on the ground under it, by the ray there, is laid clear of the rider",function()
        local f=laid({root=T450.root,yaw=T450.yaw,boxes=SHIPPED,skater=rider_at(T450.rider[1],T450.rider[2])})
        local off={}
        f.ground=function(x,z,_,n)
            if #f.per_step==0 then where_logged(f,T450.spots,x,z,n,off);return f.root[2]+T450.rays[n] end
            local p=T450.plane
            return f.root[2]+p.a+p.b*(x-f.root[1])+p.c*(z-f.root[3])
        end
        check(f.leave(),"drawn as the ride left it")
        local upright=f.copy()
        local a=stepped(f,500)
        check(#off==0,"every ray where the log has it, to its 0.01 m: "..table.concat(off,", "))
        check(a.rays==19 and a.at_end==1 and not f.owner:status().settled and drawn_as(f,upright),"the first attempt lays nothing, 19 rays: "..a.rays)
        -- The half-length attempt: the first side's plane 0.59 m under the ride's end, more than SIDE_STEP_M, so the ray at
        -- the ride's end decides; it reads that ground (the floor too, where it stood's first ray read it), 7, 1 rays.
        local b=stepped(f)
        local e=extents({yaw=T450.yaw,boxes=SHIPPED})
        local want=rule_shift(T450.rider[1],T450.rider[2],moved(e[1],1))
        local s,shift,along=placed(f)
        check(f.owner:status().settled and b.rays==8 and b.at_end==1 and b.clock==0 and s==1 and math.abs(shift-want)<1e-3
            and math.abs(along+.7288)<2e-3,"laid half back on the first side at the rule's shift: "..b.rays.." "..s.." "..shift.." "..want.." "..along)
        check(math.abs(want-(LAY_CLEAR_M+T450.rider[1]-e[1].t0))<1e-9,"the rule: the nearest corner LAY_CLEAR_M beyond the rider: "..want)
        check(math.abs(low_over(f,SHIPPED,T450.plane)-.015)<1e-3,"15 mm over the ground: "..low_over(f,SHIPPED,T450.plane))
        budget(f,"t450")
    end)

    -- The calls a scratch copy of 9ec90eef made in the three worlds of the case below (night 15), the eight sets of a
    -- publication written once as SETS: the leave's level and clock reads and publication, the first attempt's level,
    -- clock and rider reads, its rays (x and z to 0.1 mm) and publication, then the watch's level read each tick and
    -- rider read every 30.
    local SETS="entities.set 9; entities.set 10; entities.set 11; entities.set 12; entities.set 13; entities.set 14; entities.set 15; entities.set 16"
    local LEFT="level.current; time.now; "..SETS.."; level.current; time.now; skater.get; "
    local WATCHED=SETS.."; level.current x30; skater.get; level.current x30; skater.get; level.current x30; skater.get; level.current x10"
    local TRACE9EC={
        side=LEFT.."raycast 3.2831 6.6039; raycast 3.2093 5.7132; raycast 2.4178 6.3798; raycast 3.3569 7.4946; raycast 4.1483 6.8280; "
            .."raycast 3.4809 6.4372; raycast 3.0852 6.7705; "..WATCHED,
        clear=LEFT.."raycast 3.6120 6.3268; raycast 4.3876 5.6735; raycast 4.0000 6.0000; raycast 4.6000 6.0000; raycast 3.4000 6.0000; "
            .."raycast 4.0000 6.6000; raycast 4.0000 5.4000; "..WATCHED,
        beyond=LEFT.."raycast 4.3876 5.6735; raycast 2.3005 7.4315; raycast 4.0000 6.0000; raycast 4.6000 6.0000; raycast 3.4000 6.0000; "
            .."raycast 4.0000 6.6000; raycast 4.0000 5.4000; "..WATCHED}
    case("round eight: where it stood clear of the rider is laid at the first attempt, with the same SDK calls in the same order as 9ec90eef; the deferral does not start",function()
        -- The calls from the leave to 100 ticks after it, consecutive equal ones counted, against those a scratch copy of
        -- 9ec90eef made (night 15): a side on flat ground, the rider on the line; where it stood (both sides' first rays
        -- missing), the rider read 3 m ahead, and 0.26 m beyond the far side of its footprint (just clear of KEEP_CLEAR_M).
        local function trace(f)
            f.trace={}
            check(f.leave(),"drawn")
            f.now+=500;f.step()
            check(f.owner:status().settled,"laid at the first attempt")
            for _=1,100 do f.now+=16;f.step() end
            local out,prev,n={},nil,0
            for _,c in f.trace do
                if c==prev then n+=1 else if prev then out[#out+1]=prev..(n>1 and " x"..n or "") end;prev,n=c,1 end
            end
            out[#out+1]=prev..(n>1 and " x"..n or "")
            return table.concat(out,"; ")
        end
        local e=extents({yaw=.7,boxes=SHIPPED})
        local side=laid(wb(rider_at(0,0)))
        local clear=laid(wb(CLEAR))
        clear.ground=function(x,z,y) if clear.in_place(x,z) then return y end;return nil end
        local beyond=laid(wb(rider_at(e[1].t1+KEEP_CLEAR_M+.01,0)))
        beyond.ground=function(x,z,y) if beyond.in_place(x,z) then return y end;return nil end
        local got={side=trace(side),clear=trace(clear),beyond=trace(beyond)}
        for name,text in got do check(text==TRACE9EC[name],name..": "..text) end
        check(laid_side(clear,clear.root)==1 and laid_side(beyond,beyond.root)==1,"where it stood")
    end)

    case("round eight: where it stood beyond its limits of before: at the rider's feet nothing is kept and six misses remove the bike; clear of them it is laid, unless the floor refuses it",function()
        -- Where it stood level 0.25 m over the ride's end (over SIDE_STEP_M, within SINK_M), the sides' rays missing, the
        -- rider at the ride's end. Fails when a place beyond the limits is kept.
        local f=laid(wb(rider_at(0,0)))
        f.ground=function(x,z,y) if f.in_place(x,z) then return y+.25 end;return nil end
        check(f.leave(),"near: drawn")
        local upright=f.copy()
        local seen=ticks(f,round_end(GIVE_UP_ATTEMPTS),function() if f.removes==0 then check(drawn_as(f,upright),"near: drawn as the ride left it") end;return false end)
        check(same(seen.rays,rounds(GIVE_UP_ATTEMPTS)) and #seen.sets==0 and same(seen.removes,{round_end(GIVE_UP_ATTEMPTS)}) and gone(f),
            "near: six rounds of 7, 2 and 2 rays, nothing laid, removed: "..list(seen.rays).." "..list(seen.removes))
        for i,n in f.per_step do if n>0 then check(n==((i-1)%32==0 and 7 or 2),"near: step "..i..": "..n) end end
        -- Clear of the rider: laid at the first attempt, 15 mm over it.
        local g=in_place_tries(wb(CLEAR),{{.25,.25}})
        check(g.leave(),"clear: drawn")
        local a=stepped(g,500)
        local _,_,_,_,low=lying_on(g.sets,SHIPPED,g.root,g.side,g.heading,vector.create(0,g.root[2]+.25,0).y)
        check(a.rays==7 and g.owner:status().settled and math.abs(low-.015)<1e-4,"clear: laid at the first attempt on it: "..low)
        -- Clear, after a first try whose ray at the ride's end read 0.20 m under it: 0.45 m over the floor, refused, as
        -- its own first ray there has come up as far.
        local h=in_place_tries(wb(CLEAR),{{-.20,0,u=true},{.25,.25}})
        check(h.leave(),"floor: drawn")
        try_of(h,"floor: try 1",7);try_of(h,"floor: try 2",7)
        check(not h.owner:status().settled,"floor: not laid")
    end)

    -- World K (CONSTRUCTED): no ground under any ray but where it stood's five, level at the ride's end's height; the
    -- rider read at the ride's end, at where it stood's feet (unless skater). So the first attempt keeps where it stood,
    -- each moved-back attempt casts each side's first ray only, and the whole-length attempt lays the kept place.
    local function kworld(skater)
        local f=laid(wb(skater or rider_at(0,0)))
        f.ground=function(x,z,y) if f.in_place(x,z) then return y end;return nil end
        return f
    end

    case("round eight: the kept place through the round: suspend and resume, the candidate going, a publication failing, unloading, unload, a second leave; never a miss",function()
        local r=kworld(CLEAR)
        r.leave();stepped(r,500)
        check(r.owner:status().settled,"reference laid")
        local want=r.copy()
        -- A Mount's suspend and a refused Mount's resume after the first attempt or after the half-length attempt: the
        -- round goes on, the kept place laid at the whole-length attempt, with no clock read.
        for _,at in {1,2} do
            local f=kworld()
            check(f.leave(),at..": drawn")
            stepped(f,500)
            if at==2 then stepped(f) end
            f.owner:suspend()
            check(next(f.sets)==nil,at..": the Mount removed it")
            check(f.owner:resume() and f.owner:status().visible and not f.owner:status().settled,at..": a refused Mount restores it as the ride left it")
            local last
            for _=at,2 do last=stepped(f) end
            check(f.owner:status().settled and last.rays==2 and last.clock==0 and drawn_as(f,want),at..": laid where it stood at the whole-length attempt")
            budget(f,"resume "..at)
        end
        -- The candidate going inside the half-length attempt's rider read, or the whole-length attempt's second ray: that
        -- attempt neither advances the round nor drops the kept place; after the resume it runs again.
        for _,where in {"rider","ray"} do
            local f=kworld()
            check(f.leave(),where..": drawn")
            stepped(f,500)
            if where=="ray" then stepped(f) end
            if where=="rider" then f.on_rider=function() f.owner:suspend() end
            else f.on_ray=function(n) if n==2 then f.on_ray=nil;f.owner:suspend() end end end
            local x=stepped(f)
            check(next(f.sets)==nil and not f.owner:status().settled and x.rays==(where=="ray" and 2 or 0),where..": suspended inside the attempt")
            check(f.owner:resume(),where..": resumed")
            local n=0
            repeat n+=1;stepped(f) until f.owner:status().settled or n==5
            check(n==(where=="rider" and 2 or 1) and drawn_as(f,want),where..": laid where it stood after "..n.." more ticks")
        end
        -- The kept place's publication failing part-way: pending, retried RETRY_MS after the first attempt with no ray or
        -- read, then settled; the watch counts from the completed publication.
        local p=kworld()
        check(p.leave(),"lay pending: drawn")
        stepped(p,500);stepped(p)
        p.refuse_set=12
        local z=stepped(p)
        check(z.rays==2 and p.owner:status().pending and not p.owner:status().settled,"lay pending: the kept place's publication failed part-way")
        p.refuse_set=nil
        local reads,rays=p.rider_reads,#p.rays
        local done
        for t=1,40 do stepped(p);if p.owner:status().settled and not p.owner:status().pending then done=t;break end end
        check(done==30 and p.rider_reads==reads and #p.rays==rays and drawn_as(p,want),"lay pending: published at the tick RETRY_MS after the first attempt: "..tostring(done))
        for _=1,29 do stepped(p) end
        check(p.rider_reads==reads,"lay pending: no read for 29 ticks after the publication")
        stepped(p)
        check(p.rider_reads==reads+1,"lay pending: the watch's first read 30 ticks after it")
        -- The level's unloading, a clear or the plugin's unload between the ticks: the kept place goes with the candidate.
        for _,what in {"level_unloading","clear","unload"} do
            local k=kworld()
            check(k.leave(),what..": drawn")
            stepped(k,500)
            k.owner[what](k.owner)
            local before=calls(k)
            ticks(k,100)
            check(gone(k) and calls(k)==before,what..": nothing drawn and no SDK call after")
        end
        -- A second leave between the ticks, where no ray finds ground: the new ride's end keeps nothing from the old, so
        -- its round is a miss and nothing is laid; six of them remove it. Fails when the kept place is carried over.
        local l=kworld()
        check(l.leave(),"second leave: drawn")
        stepped(l,500)
        l.ground=function() return nil end
        check(l.leave(),"second leave: the next ride's end drawn")
        local sets=l.set_calls
        local seen=ticks(l,round_end(GIVE_UP_ATTEMPTS))
        check(same(seen.rays,rounds(GIVE_UP_ATTEMPTS)) and l.set_calls==sets and same(seen.removes,{round_end(GIVE_UP_ATTEMPTS)}) and gone(l),
            "second leave: six misses of its own, nothing laid, removed: "..list(seen.rays).." "..list(seen.removes))
        -- Five misses, then a round whose first attempt keeps where it stood: laid at its last attempt and not removed, as
        -- a lay of the kept place is not a miss. Fails when it counts as one.
        local g=kworld()
        local w=g.ground
        g.ground=function(x,z,y) if #g.per_step<3*(GIVE_UP_ATTEMPTS-1) then return nil end;return w(x,z,y) end
        check(g.leave(),"sixth: drawn")
        for _=1,GIVE_UP_ATTEMPTS-1 do round(g) end
        check(g.removes==0 and not g.owner:status().settled,"sixth: five misses")
        round(g)
        check(g.owner:status().settled and drawn_as(g,want),"sixth: laid where it stood at the sixth round's last attempt")
        ticks(g,700)
        check(g.removes==0 and g.owner:status().settled and g.owner:status().visible,"sixth: never removed: "..g.removes)
        budget(g,"sixth")
    end)

    -- Round eight's review (night 15): what the committed cases left unpinned.
    case("round eight: the kept place's watch starts from the rider the round's last attempt read, not the first attempt's",function()
        -- World K, the rider read at the ride's end at the first attempt and then inside where it stood's footprint, at
        -- rest: from the half-length attempt on 0.15 m to the first side, or from the whole-length attempt on 0.5 m to
        -- it. The watch from the whole-length attempt's read finds the rider still at its first read and at rest at its
        -- second, too near: the one more attempt 60 ticks after the lay, which gives the place the bike lies in (both
        -- sides' first rays miss, in place's five), so nothing is published. From the first attempt's read the first
        -- watch read is a move of more than REST_M and the one more attempt comes at the third, 90 ticks after the lay.
        for _,c in {{name="0.15 m from the half-length attempt",places={{0,0},{.15,0}}},
            {name="0.5 m from the whole-length attempt",places={{0,0},{0,0},{.5,0}}}} do
            local v=watched({yaw=WO.yaw,boxes=SHIPPED,kept=true,skater=path(c.places)},200,function(f)
                f.ground=function(x,z,y) if f.in_place(x,z) then return y end;return nil end
            end)
            local p=v.f.per_step
            check(p[1]==7 and p[2]==2 and p[3]==2,c.name..": kept, then laid where it stood at the whole-length attempt: "..p[1].." "..p[2].." "..p[3])
            check(same(v.read_at,{30,60}) and same(v.ray_at,{60}) and v.per[60].rays==7 and #v.set_at==0 and drawn_as(v.f,v.laid),
                c.name..": the one more attempt at the watch's second read, the same place, nothing published: "..list(v.read_at).." "..list(v.ray_at))
        end
    end)

    case("round eight: the floor test takes a side's ground carried back to the ride's end's own x,z, not its plane where the side lies",function()
        -- A bank rising 30 degrees to the first side, the ride's end on it, the rider on the line (each side moved 0.43 m
        -- across, at the first and the half-length attempts). The first try finds nothing: the sides' first rays miss and
        -- where it stood is uneven, its first ray reading the bank at the ride's end, which is the floor, at the ride's
        -- end's height; its moved-back attempts' rays miss. At the second try every ray reads the bank: the first side's
        -- plane, 0.25 m over the floor about its own origin 0.43 m up the bank but on it carried back, is laid on, on its
        -- seven rays; the other side, 0.25 m under the floor about its origin, is not reached. Taken about the side's own
        -- origin the first side is refused and the bike laid on the other. moved: the second try's first attempt finds
        -- nothing either, and the half-length attempt lays the first side the same way.
        local g=math.tan(math.rad(30))
        for _,moved in {false,true} do
            local why=moved and "moved back" or "first attempt"
            local f=laid(wb(rider_at(0,0)))
            f.ground=function(x,z,_,n)
                local s=#f.per_step
                local y=f.root[2]+g*t_a(f,x,z)
                if s<3 or moved and s==3 then
                    if s%3~=0 or not f.in_place(x,z) then return nil end
                    if n==4 then return y+.5 end
                end
                return y
            end
            check(f.leave(),why..": drawn")
            local a,b,c=stepped(f,500),stepped(f),stepped(f)
            check(a.rays==7 and a.at_end==1 and b.rays==2 and c.rays==2 and not f.owner:status().settled,why..": the first try finds nothing")
            local d=stepped(f,500)
            if moved then
                check(d.rays==7 and not f.owner:status().settled,why..": the second try's first attempt finds nothing")
                d=stepped(f)
            end
            local s,shift,along=placed(f)
            check(f.owner:status().settled and d.rays==7 and d.at_end==0 and s==1 and math.abs(shift-.431)<.002
                and math.abs(along+(moved and .7288 or 0))<2e-3,why..": laid on the first side up the bank, 7 rays: "..d.rays.." "..s.." "..shift.." "..along)
            budget(f,why)
        end
        -- The other way about: the floor 0.30 m under the ride's end (where it stood's first ray at the first try, its
        -- plane uneven); at the second try the first side's ground falls 0.3 a metre across from 0.05 m under the
        -- ride's end at its line: carried back 0.25 m over the floor, refused; about the side's own origin 0.43 m out
        -- it is 0.18 m under the ride's end, 0.12 m over the floor, which would pass. Nothing else reads ground: 7, 1
        -- and 1 rays. The ray at the ride's end gives no hit at the second try (come up), cast for the floor's test and
        -- reused by where it stood. On the bank above that ray reads the floor at every try, and nothing over it is
        -- refused.
        local f=laid(wb(rider_at(0,0)))
        f.ground=function(x,z,_,n)
            local s=#f.per_step
            if s<3 then
                if s~=0 or not f.in_place(x,z) then return nil end
                if n==4 then return f.root[2]+.2 end
                return f.root[2]-.30
            end
            local t=t_a(f,x,z)
            if t>-.05 and not f.in_place(x,z) then return f.root[2]-.05-.3*t end
            return nil
        end
        check(f.leave(),"falling: drawn")
        stepped(f,500);stepped(f);stepped(f)
        local b=stepped(f,500)
        check(not f.owner:status().settled and b.rays==9 and b.at_end==1,"falling: the side refused by the floor, carried back, 9 rays: "..b.rays)
        budget(f,"falling")
    end)

    case("round eight: the one more attempt holds where it stood to the floor too",function()
        -- The first try: where it stood's first ray reads 0.60 m under the ride's end (the floor), its plane uneven,
        -- the sides' rays missing, the rider read 3 m ahead. The second try: the other side on ground 0.50 m under the
        -- ride's end, passed by the ray there (0.60 m under it), laid at its first attempt on 9 rays (the first side's
        -- first ray missing). The rider then comes to rest 0.6 m to the other side, in its footprint: at rest and too
        -- near at the watch's third read (the first is a move of 3 m), so the one more attempt runs 90 ticks after the
        -- lay. Then only where it stood reads ground, level, at the ride's end's height or 0.45 m under it (its first
        -- ray feeding the floor, which stays 0.60 m under the ride's end): at the ride's end's height it is 0.60 m over
        -- the floor, and that first ray has come up as far, so it is refused, nothing published; 0.45 m under it, 0.15
        -- m over the floor and clear of the rider (who is on the other side), it is laid there.
        for _,level in {0,-.45} do
            local why="where it stood "..level.." over the ride's end"
            local f=laid(wb(path({{0,3},{0,3},{0,3},{0,3},{-.6,0}})))
            f.ground=function(x,z)
                local s=#f.per_step
                local at=at_end_xz(f,x,z)
                if s==0 then
                    if at then return f.root[2]-.6 end
                    if f.in_place(x,z) then return f.root[2]+(x>f.root[1]+.5 and .2 or -.6) end
                    return nil
                elseif s<3 then return nil
                elseif s==3 then
                    if at then return f.root[2]-.6 end
                    if t_a(f,x,z)<.05 and not f.in_place(x,z) then return f.root[2]-.5 end
                    return nil
                end
                if f.in_place(x,z) then return f.root[2]+level end
                return nil
            end
            check(f.leave(),why..": drawn")
            stepped(f,500);stepped(f);stepped(f)
            local d=stepped(f,500)
            check(f.owner:status().settled and d.rays==9 and laid_side(f,f.root)==-1,why..": laid on the other side at the second try, 9 rays: "..d.rays)
            local laid_as,sets=f.copy(),f.set_calls
            local at,per={},{}
            for t=1,200 do per[t]=stepped(f);if per[t].rays>0 then at[#at+1]=t end end
            check(same(at,{90}) and per[90].rays==7 and per[90].at_end==1,why..": the one more attempt at the third read, 7 rays: "..list(at))
            if level==0 then
                check(f.set_calls==sets and drawn_as(f,laid_as),why..": refused, 0.60 m over the floor: nothing published")
            else
                local _,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,f.side,f.heading,vector.create(0,f.root[2]-.45,0).y)
                check(f.set_calls==sets+8 and laid_side(f,f.root)==1 and math.abs(low-.015)<1e-4,why..": laid where it stood, 15 mm over it: "..low)
            end
            budget(f,why)
        end
    end)

    case("round eight: a ride's end in the air beyond an edge: the drop read under it makes the floor, and the top it came off is laid on a whole length back on the third tick, as at 9ec90eef, for drops of 0.15, 0.25 and 0.50 m",function()
        -- The ride rolled off a top along the heading: from 0.10 m behind the ride's end back, a top 0.05 m under it;
        -- short of that, ground drop m lower. The sides at the ride's end and half a length back lie across the edge
        -- and are uneven; where it stood's five, across it too, are uneven, and its first ray reads the lower ground:
        -- the floor, drop m under the top. A whole length back both sides lie on the top, 0.05 m under the ride's end
        -- (no ray at the ride's end for the SIDE_STEP_M rule), drop m over the floor. Nothing in this world changes, so
        -- the reading at the ride's end never comes up: for a drop of 0.15 m the first side is within SIDE_STEP_M of
        -- the floor and taken on 7 rays; for 0.25 and 0.50 m the floor's test casts the ray at the ride's end, which
        -- reads the floor again, and the first side is taken on 8 rays. Rays a tick: 19, 14 and 7 (0.15 m), 19, 14 and
        -- 8 (0.25, 0.50 m). A scratch copy of 9ec90eef (night 15) laid all three in the same place on the third tick,
        -- on 19, 14 and 7 rays; the first build of the floor removed the bike for 0.25 and 0.50 m at the sixth round's
        -- last attempt.
        for _,drop in {.15,.25,.50} do
            local why="a drop of "..drop
            local f=laid(wb(rider_at(0,0)))
            f.ground=function(x,z) local _,a=t_a(f,x,z);if a<-.10 then return f.root[2]-.05 end;return f.root[2]-.05-drop end
            check(f.leave(),why..": drawn")
            local upright=f.copy()
            local a,b=stepped(f,500),stepped(f)
            check(a.rays==19 and a.at_end==1 and b.rays==14 and b.at_end==0 and not f.owner:status().settled and drawn_as(f,upright),
                why..": the first two ticks, 19 and 14 rays, nothing laid: "..a.rays.." "..b.rays)
            local c=stepped(f)
            local over=drop>SIDE_STEP_M
            local s,shift,along=placed(f)
            check(c.rays==(over and 8 or 7) and c.at_end==(over and 1 or 0) and f.owner:status().settled and s==1 and math.abs(shift)<1e-6
                and math.abs(along+1.4576)<2e-4,why..": laid a whole length back on the top on the third tick: "..c.rays.." "..c.at_end.." "..s.." "..along)
            local _,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,f.side,f.heading,vector.create(0,f.root[2]-.05,0).y)
            check(math.abs(low-.015)<1e-4,why..": 15 mm over the top: "..low)
            budget(f,why)
        end
    end)

    -- Round eight's floor as rebuilt (night 15): a place more than SIDE_STEP_M over the floor is refused only when this
    -- attempt's own reading at the ride's end's own x,z has come up (no usable hit, or a hit more than SIDE_STEP_M over
    -- the floor). CONSTRUCTED worlds, three ticks a try (stepped 500 ms, then 16 and 16 ms). The floor from the first
    -- try: where it stood's first ray reads floor (default 0.60 m) under the ride's end, its four others uneven (the
    -- one 0.6 m along world x at the ride's end's height, the rest at the floor), every other ray of the try missing;
    -- from the second try on later(f,s,x,z) gives the ground, s the step (3: the second try's first attempt).
    local function come(o,later,floor)
        local f=laid(o)
        local h=floor or -.60
        f.ground=function(x,z)
            local s=#f.per_step
            if s==0 then
                if at_end_xz(f,x,z) then return f.root[2]+h end
                if f.in_place(x,z) then return f.root[2]+(x>f.root[1]+.5 and 0 or h) end
                return nil
            elseif s<3 then return nil end
            return later(f,s,x,z)
        end
        return f
    end
    -- The first try on come's world: 1, 1 and where it stood's five, then two moved-back attempts of 2 rays; nothing.
    local function first_try(f,why)
        local a,b,c=stepped(f,500),stepped(f),stepped(f)
        check(a.rays==7 and a.at_end==1 and b.rays==2 and c.rays==2 and not f.owner:status().settled,why..": the first try, 7, 2 and 2 rays, nothing: "..a.rays.." "..b.rays.." "..c.rays)
    end
    -- Every step of a try at most 19 rays at its first attempt and 15 at a moved-back one (three ticks a try).
    local function budgets(f,why)
        for i,n in f.per_step do check(n<=((i-1)%3==0 and 19 or 15),why..": step "..i..": "..n.." rays") end
    end
    -- A flat top at the ride's end's height everywhere, the ray at the ride's end too unless at gives another height
    -- from the ride's end there (false: no ground there).
    local function top(at) return function(f,_,x,z) if at~=nil and at_end_xz(f,x,z) then return at and f.root[2]+at end;return f.root[2] end end

    case("round eight: a narrow gap 0.3 or 1.0 m deep under the ride's end, level ground at its height everywhere else: laid a whole length back on the third tick, as at 9ec90eef",function()
        -- A gap 0.06 or 0.20 m wide across the heading through the ride's end (rev-place's crack world, night 15). The
        -- sides at the ride's end and half a length back have rays in it and are uneven, and so is where it stood,
        -- whose first ray reads the gap's floor: the floor. A whole length back the sides lie on the level ground at
        -- the ride's end's height, depth m over the floor; the floor's test casts the ray at the ride's end, which
        -- reads the gap's floor again, not come up, so the first side is taken on 8 rays. A scratch copy of 9ec90eef
        -- laid each in the same place on the third tick on 19, 14 and 7 rays; the first build of the floor removed the
        -- bike at the sixth round's last attempt.
        for _,depth in {.3,1.0} do for _,w in {.06,.20} do for _,rd in {{0,0},{0,1}} do for _,yaw in {0,.7} do
            local why="depth "..depth.." width "..w.." rider "..rd[1]..","..rd[2].." yaw "..yaw
            local f=laid({yaw=yaw,boxes=SHIPPED,skater=rider_at(rd[1],rd[2])})
            f.ground=function(x,z) local _,a=t_a(f,x,z);if math.abs(a)<w/2 then return f.root[2]-depth end;return f.root[2] end
            check(f.leave(),why..": drawn")
            local upright=f.copy()
            local a,b=stepped(f,500),stepped(f)
            check(a.rays==19 and a.at_end==1 and b.rays==14 and b.at_end==0 and not f.owner:status().settled and drawn_as(f,upright),
                why..": the first two ticks, 19 and 14 rays, nothing laid: "..a.rays.." "..b.rays)
            local c=stepped(f)
            local s,shift,along=placed(f)
            check(c.rays==8 and c.at_end==1 and f.owner:status().settled and s==1 and math.abs(shift)<1e-6 and math.abs(along+1.4576)<2e-4,
                why..": laid a whole length back on the third tick, 8 rays: "..c.rays.." "..s.." "..shift.." "..along)
            local _,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,f.side,f.heading,vector.create(0,f.root[2],0).y)
            check(math.abs(low-.015)<1e-4,why..": 15 mm over the ground: "..low)
            budgets(f,why)
        end end end end
    end)

    case("round eight: the reading at the ride's end come up more than SIDE_STEP_M over the floor refuses a side, a moved-back side and where it stood over the floor; left at the floor, each is judged as at 9ec90eef",function()
        -- come's world, the rider read 3 m ahead (no side moved, nothing kept). From the second try a flat top at the
        -- ride's end's height, 0.60 m over the floor, covers the place, and the ride's end's own x,z too (come up) or
        -- not (that ray still reads the floor). (a) Sides at the ride's end: the top everywhere. The first side passes
        -- the tests of 9ec90eef (its plane at the ride's end's height); the floor's test casts the ray at the ride's
        -- end, which reads the top: refused, and the other side on the same ray, and where it stood on it (its plane
        -- 0.60 m over the floor): 7, 1, 7 and 4 rays, one ray there; each moved-back attempt 7, 1 and 7. Left at the
        -- floor there: the first side taken on 8 rays, where 9ec90eef laid it on 7.
        local f=come(wb(CLEAR),top())
        check(f.leave(),"(a): drawn")
        local upright=f.copy()
        first_try(f,"(a)")
        local a,b,c=stepped(f,500),stepped(f),stepped(f)
        check(a.rays==19 and a.at_end==1 and b.rays==15 and b.at_end==1 and c.rays==15 and c.at_end==1 and not f.owner:status().settled
            and drawn_as(f,upright),"(a): come up: 19, 15 and 15 rays, one at the ride's end in each, nothing laid: "..a.rays.." "..b.rays.." "..c.rays)
        budgets(f,"(a)")
        local g=come(wb(CLEAR),top(-.60))
        check(g.leave(),"(a) open: drawn")
        first_try(g,"(a) open")
        local d=stepped(g,500)
        local s,shift,along=placed(g)
        check(g.owner:status().settled and d.rays==8 and d.at_end==1 and s==1 and math.abs(shift)<1e-6 and math.abs(along)<1e-3,
            "(a) open: the first side laid at the second try's first attempt, 8 rays: "..d.rays.." "..s.." "..shift)
        -- (b) A moved-back side: at the second try's first attempt only the ray at the ride's end reads ground (the
        -- top, come up, or the floor), so no place there (1, 1, and where it stood's first two); at the half-length
        -- attempt the top everywhere but there. Come up: both moved-back sides refused, 7, 1 and 7; left at the floor,
        -- the first side laid half a length back on 8 rays, where 9ec90eef laid it on 7.
        for _,up in {true,false} do
            local why=up and "(b) come up" or "(b) open"
            local at=up and 0 or -.60
            local k=come(wb(CLEAR),function(k,s,x,z)
                if at_end_xz(k,x,z) then return k.root[2]+at end
                if s==4 then return k.root[2] end
                return nil
            end)
            check(k.leave(),why..": drawn")
            local upright2=k.copy()
            first_try(k,why)
            local a2,b2=stepped(k,500),stepped(k)
            check(a2.rays==4 and a2.at_end==1,why..": the second try's first attempt, 4 rays: "..a2.rays)
            if up then
                local c2=stepped(k)
                check(b2.rays==15 and b2.at_end==1 and c2.rays==2 and not k.owner:status().settled and drawn_as(k,upright2),
                    why..": the half-length attempt refused, 15 rays, one at the ride's end: "..b2.rays.." "..b2.at_end)
            else
                local s2,shift2,along2=placed(k)
                check(k.owner:status().settled and b2.rays==8 and b2.at_end==1 and s2==1 and math.abs(shift2)<1e-6 and math.abs(along2+.7288)<2e-3,
                    why..": laid half a length back, 8 rays: "..b2.rays.." "..s2.." "..along2)
            end
            budgets(k,why)
        end
        -- (c) Where it stood: from the second try its five read the top (come up: its plane 0.60 m over the floor, its
        -- own first ray there too): refused, and nothing kept, 7 rays. Left at the floor: its first ray 0.60 m under
        -- the other four, no plane, refused for its residual, as at 9ec90eef; so this open part never reaches the
        -- floor's test. It cannot: where it stood's own first ray is one of its plane's five points, so its plane more
        -- than SIDE_STEP_M over the floor with that ray not come up leaves a window about its residual wide. The edges
        -- case's where it stood rows pin that window (r 0.1997, o 0.2004: laid).
        for _,up in {true,false} do
            local why=up and "(c) come up" or "(c) open"
            local at=up and 0 or -.60
            local k=come(wb(CLEAR),function(k,_,x,z)
                if at_end_xz(k,x,z) then return k.root[2]+at end
                if k.in_place(x,z) then return k.root[2] end
                return nil
            end)
            check(k.leave(),why..": drawn")
            local upright3=k.copy()
            first_try(k,why)
            for try=2,3 do
                local a3,b3,c3=stepped(k,500),stepped(k),stepped(k)
                check(a3.rays==7 and a3.at_end==1 and b3.rays==2 and c3.rays==2 and not k.owner:status().settled and drawn_as(k,upright3),
                    why..": try "..try..": 7, 2 and 2 rays, nothing laid or kept: "..a3.rays)
            end
        end
        -- Come and gone: the top over everything, the ride's end's own x,z too, for the second and third tries, then
        -- gone: every ray reads the floor's ground, and the first side is laid on it at the fourth try's first attempt
        -- (the ray at the ride's end cast for the SIDE_STEP_M rule), 15 mm over it.
        local q=come(wb(CLEAR),function(q,s,x,z) if s<9 then return q.root[2] end;return q.root[2]-.60 end)
        check(q.leave(),"come and gone: drawn")
        first_try(q,"come and gone")
        for try=2,3 do
            local a4,b4,c4=stepped(q,500),stepped(q),stepped(q)
            check(a4.rays==19 and b4.rays==15 and c4.rays==15 and not q.owner:status().settled,"come and gone: try "..try..": refused")
        end
        local e=stepped(q,500)
        local _,_,_,_,low=lying_on(q.sets,SHIPPED,q.root,q.side,q.heading,vector.create(0,q.root[2]-.60,0).y)
        check(q.owner:status().settled and e.rays==8 and e.at_end==1 and laid_side(q,q.root)==1 and math.abs(low-.015)<1e-4,
            "come and gone: laid at the fourth try's first attempt on the ground, 8 rays: "..e.rays.." "..low)
        budgets(q,"come and gone")
    end)

    case("round eight: no usable hit at the ride's end where the floor is known, a miss or a reading over where the rays start: a place over the floor is refused; a usable hit just under where they start too",function()
        -- come's world, the rider read 3 m ahead; from the second try the first side's footprint on a top at the ride's
        -- end's height, 0.60 m over the floor, the other side's rays missing. The ray at the ride's end misses, or
        -- reads 0.4 mm over where the rays start (t374's rays read 1.000 m; here over it, so ray() takes no
        -- hit): no usable hit, so the reading has come up and the first side is refused, at the first attempt and at
        -- each moved-back attempt: 7, 1 and 1 rays (where it stood reuses the missing ray: none).
        for _,at in {false,1.0004} do
            local why=at and "1.0004 m up" or "a miss"
            local f=come(wb(CLEAR),function(f,_,x,z)
                if at_end_xz(f,x,z) then return at and f.root[2]+at end
                local t=t_a(f,x,z)
                if t>-.05 then return f.root[2] end
                return nil
            end)
            check(f.leave(),why..": drawn")
            local upright=f.copy()
            first_try(f,why)
            local a,b,c=stepped(f,500),stepped(f),stepped(f)
            check(a.rays==9 and a.at_end==1 and b.rays==9 and b.at_end==1 and c.rays==9 and c.at_end==1 and not f.owner:status().settled
                and drawn_as(f,upright),why..": 9, 9 and 9 rays, one at the ride's end each, nothing laid: "..a.rays.." "..b.rays.." "..c.rays)
            budgets(f,why)
        end
        -- A usable hit 0.9999 m over the ride's end, just under where the rays start: 1.5999 m over the floor, come up,
        -- so the first side is refused as before; where it stood now reuses a hit and casts its second ray, which
        -- misses: 7, 1, 1 and 1 rays at the first attempt, 7, 1 and 1 at each moved-back one.
        local f=come(wb(CLEAR),function(f,_,x,z)
            if at_end_xz(f,x,z) then return f.root[2]+.9999 end
            if t_a(f,x,z)>-.05 then return f.root[2] end
            return nil
        end)
        check(f.leave(),"0.9999 m up: drawn")
        local upright=f.copy()
        first_try(f,"0.9999 m up")
        local a,b,c=stepped(f,500),stepped(f),stepped(f)
        check(a.rays==10 and a.at_end==1 and a.in_place==1 and b.rays==9 and b.at_end==1 and c.rays==9 and c.at_end==1
            and not f.owner:status().settled and drawn_as(f,upright),"0.9999 m up: 10, 9 and 9 rays, nothing laid: "..a.rays.." "..b.rays.." "..c.rays)
        budgets(f,"0.9999 m up")
    end)

    case("round eight: where it stood at the rider's feet refused by the floor's test, the reading there come up, is no place: nothing is kept and six misses remove the bike",function()
        -- come's world, the rider read at the ride's end. From the second try only where it stood's five rays read
        -- ground, level at the ride's end's height: its own first ray 0.60 m over the floor (come up) and its plane as
        -- far, so the floor's test refuses it, within its limits of before and at the rider's feet though it is. A place
        -- the floor's test refused is no place, as one SINK_M refused: nothing is kept, the round's last attempt lays
        -- nothing, and the misses run to GIVE_UP_ATTEMPTS: 7, 2 and 2 rays a try (the sides' first rays miss). A scratch
        -- copy of 9ec90eef (night 15) laid it at the rider's feet at the second try's first attempt; keeping it here
        -- would lay it there at the second try's last.
        local f=come(wb(rider_at(0,0)),function(f,_,x,z)
            if f.in_place(x,z) then return f.root[2] end
            return nil
        end)
        check(f.leave(),"drawn")
        local upright,sets=f.copy(),f.set_calls
        first_try(f,"kept refused")
        local a,b,c=stepped(f,500),stepped(f),stepped(f)
        check(a.rays==7 and a.at_end==1 and b.rays==2 and c.rays==2 and not f.owner:status().settled and f.set_calls==sets
            and drawn_as(f,upright),"the second try: 7, 2 and 2 rays, nothing laid at its last attempt: "..a.rays.." "..b.rays.." "..c.rays)
        local seen=ticks(f,200)
        check(same(seen.rays,{30,31,32,62,63,64,94,95,96,126,127,128}) and same(seen.removes,{128}) and #seen.sets==0
            and f.removes==8 and gone(f),"the third to sixth tries lay nothing; removed at the sixth's last attempt: "..list(seen.rays).." "..list(seen.removes))
        budget(f,"kept refused")
    end)

    case("round eight: after a ride off a top, a reading come up at the ride's end's own x,z alone refuses the top behind though nothing has come over it; laid on the top as at 9ec90eef once it goes",function()
        -- The ledge case's world (a top 0.05 m under the ride's end from 0.10 m behind it, ground drop m lower short of
        -- that), and from the first tick's end something read over the ride's end's own x,z only, u m over the floor
        -- (the lower ground): every other ray reads as before. The whole length back both sides lie on the unchanged
        -- top, drop m over the floor; the floor's test casts the ray at the ride's end, which reads the thing, come up,
        -- so both sides are refused (7, 1 and 7 rays), and so at every round while it lasts: the bike stays as the ride
        -- left it and is removed at the sixth round's last attempt. A scratch copy of 9ec90eef (night 15) laid each on
        -- the top a whole length back on the third tick, on 7 rays, as the ledge case. Lasting three rounds, then gone:
        -- laid on the top at the fourth round's last attempt, on 8 rays (the reading the floor again). Constructed worlds,
        -- tests only; this is the rule as asked (night 15), not a finding that it is right.
        for _,drop in {.25,.50} do for _,u in {.25,.60,1.2} do for _,lasts in {false,true} do
            local why="drop "..drop.." thing "..u..(lasts and " lasting" or " three rounds")
            local f=laid(wb(rider_at(0,0)))
            local gone_from=math.huge
            f.ground=function(x,z)
                if #f.per_step>=1 and #f.per_step<gone_from and at_end_xz(f,x,z) then return f.root[2]-.05-drop+u end
                local _,a=t_a(f,x,z);if a<-.10 then return f.root[2]-.05 end;return f.root[2]-.05-drop
            end
            check(f.leave(),why..": drawn")
            local upright=f.copy()
            local a,b,c=stepped(f,500),stepped(f),stepped(f)
            check(a.rays==19 and a.at_end==1 and b.rays==14 and b.at_end==0 and c.rays==15 and c.at_end==1
                and not f.owner:status().settled and drawn_as(f,upright),why..": 19, 14 and 15 rays, nothing laid: "..a.rays.." "..b.rays.." "..c.rays)
            if lasts then
                local seen=ticks(f,200)
                check(same(seen.removes,{160}) and #seen.sets==0 and f.removes==8 and gone(f),why..": removed at the sixth round's last attempt: "..list(seen.removes))
            else
                -- The thing goes after the third round's last attempt, the 67th step (rounds start 32 steps apart).
                gone_from=67
                local seen=ticks(f,200,function() return f.owner:status().settled end)
                local s,shift,along=placed(f)
                check(f.owner:status().settled and seen.rays[#seen.rays]==96 and f.per_step[#f.per_step]==8 and s==1
                    and math.abs(shift)<1e-6 and math.abs(along+1.4576)<2e-4,why..": laid a whole length back at the fourth round's last attempt, 8 rays: "
                    ..list(seen.rays).." "..f.per_step[#f.per_step].." "..tostring(s).." "..tostring(along))
                local _,_,_,_,low=lying_on(f.sets,SHIPPED,f.root,f.side,f.heading,vector.create(0,f.root[2]-.05,0).y)
                check(math.abs(low-.015)<1e-4,why..": 15 mm over the top: "..low)
            end
            budget(f,why)
        end end end
    end)

    case("round eight: the floor's two edges to 0.1 mm: the place 0.1999 and 0.2001 m over the floor, and the reading at the ride's end come up by 0.1999 and 0.2001 m",function()
        -- (i) A side 0.1999 m over the floor (0.30 m under the ride's end), within SIDE_STEP_M of the ride's end's
        -- height, the ray at the ride's end reading 0.40 m over the floor (come up): 0.1999 is not over the floor, no
        -- test and no ray, laid on 7; 0.2001 is, the ray cast, refused (7, 1, the other side's 1 and where it stood's
        -- second, 1).
        for _,over in {.1999,.2001} do
            local f=come(wb(CLEAR),function(f,_,x,z)
                if at_end_xz(f,x,z) then return f.root[2]+.10 end
                if f.in_place(x,z) then return nil end
                if t_a(f,x,z)>-.05 then return f.root[2]-.30+over end
                return nil
            end,-.30)
            check(f.leave(),over..": drawn")
            first_try(f,over.." over the floor")
            local a=stepped(f,500)
            if over<SIDE_STEP_M then
                check(f.owner:status().settled and a.rays==7 and a.at_end==0,over..": laid on 7 rays, none at the ride's end: "..a.rays)
            else
                check(not f.owner:status().settled and a.rays==10 and a.at_end==1,over..": refused, 10 rays: "..a.rays)
            end
        end
        -- (ii) A side at the ride's end's height, 0.60 m over the floor, the ray at the ride's end reading 0.1999 or
        -- 0.2001 m over the floor: the first not come up, laid on 8 rays; the second come up, refused on 10.
        for _,up in {.1999,.2001} do
            local f=come(wb(CLEAR),function(f,_,x,z)
                if at_end_xz(f,x,z) then return f.root[2]-.60+up end
                if f.in_place(x,z) then return nil end
                if t_a(f,x,z)>-.05 then return f.root[2] end
                return nil
            end)
            check(f.leave(),"come up "..up..": drawn")
            first_try(f,"come up "..up)
            local a=stepped(f,500)
            if up<SIDE_STEP_M then
                check(f.owner:status().settled and a.rays==8 and a.at_end==1,"come up "..up..": laid on 8 rays: "..a.rays)
            else
                check(not f.owner:status().settled and a.rays==10 and a.at_end==1,"come up "..up..": refused, 10 rays: "..a.rays)
            end
        end
        -- (iii) Where it stood, its plane about the ride's end the mean of its five (they are symmetric about it): its
        -- first ray r and its four others o over the floor. 0.19982 over the floor with r 0.2003: no test, laid.
        -- 0.20032 with r 0.2008: refused. 0.20026 with r 0.1997: not come up, laid. 0.2007 with r 0.2003: refused.
        for _,row in {{.2003,.1997,true},{.2008,.2002,false},{.1997,.2004,true},{.2003,.2008,false}} do
            local why="where it stood, r "..row[1].." o "..row[2]
            local f=come(wb(CLEAR),function(f,_,x,z)
                if at_end_xz(f,x,z) then return f.root[2]-.60+row[1] end
                if f.in_place(x,z) then return f.root[2]-.60+row[2] end
                return nil
            end)
            check(f.leave(),why..": drawn")
            first_try(f,why)
            local a=stepped(f,500)
            check(a.rays==7 and a.at_end==1 and f.owner:status().settled==row[3],why..": "..(row[3] and "laid" or "refused").." on 7 rays: "..a.rays)
        end
    end)

    case("round eight: the floor's test casts the ray at the ride's end only for a place otherwise passing over a known floor, at most once an attempt, and that ray feeds the floor",function()
        -- No floor yet: a gap 0.06 m square and 0.3 m deep under the ride's end, level ground at its height elsewhere,
        -- the rider on the line: the first side laid at the first attempt on its 7 rays, none at the ride's end,
        -- exactly the calls of 9ec90eef (the trace case of round eight's first build covers flat ground).
        local f=laid(wb(rider_at(0,0)))
        f.ground=function(x,z) local t,a=t_a(f,x,z);if math.abs(t)<.03 and math.abs(a)<.03 then return f.root[2]-.3 end;return f.root[2] end
        check(f.leave(),"no floor: drawn")
        local a=stepped(f,500)
        check(f.owner:status().settled and a.rays==7 and a.at_end==0 and laid_side(f,f.root)==1,"no floor: laid on 7 rays, none at the ride's end: "..a.rays.." "..a.at_end)
        -- Feeds the floor: the floor 0.30 m under the ride's end from the first try; at the second the first side (the
        -- rider read 3 m ahead, not moved) lies on ground at the ride's end's height, 0.30 m over it, and the floor's
        -- test casts the ray at the ride's end, which reads 0.60 m under it: lower, the floor now, so not come up, and
        -- the side is laid on 8 rays. The rider then at rest 0.5 m to the first side, in its footprint: the one more
        -- attempt at the watch's third read, the ray at the ride's end reading 0.35 m under it, everything else at its
        -- height. Over the floor that ray made, 0.25 m, it has come up, and both sides and where it stood (uneven) are
        -- refused: nothing published, 19 rays. Over the floor of 0.30 m it would be under it: the other side laid.
        -- Fails when the ray cast for the floor's test does not lower the floor.
        local g=come({yaw=.7,boxes=SHIPPED,skater=path({{0,3},{0,3},{0,3},{0,3},{.5,0}})},function(g,_,x,z)
            if at_end_xz(g,x,z) then return g.root[2]-.60 end
            if g.in_place(x,z) then return nil end
            return g.root[2]
        end,-.30)
        check(g.leave(),"feeds: drawn")
        first_try(g,"feeds")
        local d=stepped(g,500)
        check(g.owner:status().settled and d.rays==8 and d.at_end==1 and laid_side(g,g.root)==1,"feeds: laid on the first side, 8 rays: "..d.rays)
        g.ground=function(x,z)
            if at_end_xz(g,x,z) then return g.root[2]-.35 end
            return g.root[2]
        end
        local laid_as,sets=g.copy(),g.set_calls
        local at,per={},{}
        for t=1,200 do per[t]=stepped(g);if per[t].rays>0 then at[#at+1]=t end end
        check(same(at,{90}) and per[90].rays==19 and per[90].at_end==1 and g.set_calls==sets and drawn_as(g,laid_as),
            "feeds: the one more attempt at the third read, 19 rays, one at the ride's end, nothing published: "..list(at).." "..(per[90] and per[90].rays or "-"))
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
