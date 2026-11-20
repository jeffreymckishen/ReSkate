-- One constructed gentle-grade regression. No native/game support is inferred.
local Survey=require("./ride_r1_record")
local Entry=require("./bmx_playable_entry")
local Spawn=require("./bike_spawn")
local M=require("./force_math")
local G=require("./bike_geometry")
local LongSurface=require("./mount_surface")
local Surface=LongSurface.legacy_v2
local Parked=require("./parked_bike")
local ActualRuntime=require("./bike_runtime")
local Tests={}
local function copy(v)
    if type(v)~="table" then return v end
    local out={} for k,x in pairs(v) do out[k]=copy(x) end return out
end
local function cleaned()
    return {phase="done",bike_cleanup_complete=true,bike_authority=false,cleanup_pending=false,
        cleanup_unknown=false,stock_toggle_blocked=false,unloaded=false,stop_latched=true}
end
local function entry_fixture(check,options)
        options=options or {}
        local f={now=0,slot=0,focused=true,gameplay=true,overlay=true,game_menu=false,stock=504,
            position=vector.create(0,.5,0),heading=0,slope=0,new_calls=0,steps=0,mounts=0,stops=0,toggles=0,
            unloads=0,prepares=0,probes=0,probe_tick=0,probe_peak=0,events={},keys=options.keys or {},latest=cleaned()}
        f.latest.phase="idle";f.latest.stop_latched=false
        if options.surface or options.long_platform then f.latest=ActualRuntime.new({},{qualification_only=true}):status() end
        local R={time={},input={},menu={},skater={},storage={},world={physics={}}}
        function R.time.now() return f.now end
        function R.input.focus()
            if f.on_focus then f.on_focus() end
            return {focused=f.focused,gameplay=f.gameplay,interface_open=f.overlay}
        end
        function R.menu.game() if f.on_menu then f.on_menu() end;return {open=f.game_menu} end
        function R.skater.get()
            if f.on_actor then f.on_actor() end
            return {position=f.position,heading=f.heading}
        end
        function R.skater.telemetry()
            if f.on_telemetry then f.on_telemetry() end
            return {watch={state=f.stock}}
        end
        function R.storage.keys() if f.keys_raise then error("keys unavailable") end;return f.keys end
        function R.world.physics.prepare()
            f.prepares+=1;f.events[#f.events+1]="prepare"
            if f.on_prepare then return f.on_prepare(f.prepares) end
            return true
        end
        function R.world.probe(from,to)
            f.probes+=1;f.probe_tick+=1;f.probe_peak=math.max(f.probe_peak,f.probe_tick)
            if f.on_probe then f.on_probe(from,to) end
            if options.long_platform then
                local packet
                if from.y-to.y>1 then
                    local y=0
                    if f.long_ground then y=f.long_ground(from.x,from.z,f.probes) end
                    if y==nil then packet={status="clear"}
                    else
                        local at=vector.create(from.x,y,from.z)
                        packet={status="hit",position=at,fraction=(from.y-at.y)/(from.y-to.y)}
                    end
                elseif f.obstacle=="hit" then
                    packet={status="hit",position=to,fraction=1}
                elseif f.obstacle then packet={status=f.obstacle}
                else packet={status="clear"} end
                if f.long_packet then return f.long_packet(packet,from,to,f.probes) end
                return packet
            end
            if from.y-to.y>1 then
                local radius=math.sqrt(from.x*from.x+from.z*from.z)
                local y=math.tan(math.rad(f.slope))*from.x
                if f.outer_variation and radius>.750001 then y+=f.outer_variation end
                return {status="hit",position=vector.create(from.x,y,from.z)}
            end
            if f.obstacle then return {status=f.obstacle,position=vector.create(to.x,to.y,to.z)} end
            return {status="clear"}
        end
        local owner={}
        function owner:status() return copy(f.latest) end
        function owner:step(dt)
            f.steps+=1;f.events[#f.events+1]="step"
            if f.step_raise then error("constructed step failure") end
            if f.on_step then f.on_step(dt) end
            return copy(f.latest)
        end
        function owner:request_mount(slot,grade)
            f.grade=grade;f.mounts+=1;f.events[#f.events+1]="mount";check(slot==0,"selected slot is preserved")
            if f.on_mount then return f.on_mount() end
            f.latest={phase="following",bike_cleanup_complete=false,bike_authority=true,cleanup_pending=false,
                cleanup_unknown=false,stock_toggle_blocked=true,unloaded=false,stop_latched=false}
            return true
        end
        function owner:request_stop(why)
            f.stops+=1;f.events[#f.events+1]="stop";check(type(why)=="string","stop reason remains explicit")
            f.latest={phase="cleanup",bike_cleanup_complete=false,bike_authority=true,cleanup_pending=true,
                cleanup_unknown=false,stock_toggle_blocked=true,unloaded=false,stop_latched=true}
            if f.on_stop then f.on_stop() end
            return true
        end
        function owner:request_stock_toggle(slot)
            f.toggles+=1;f.events[#f.events+1]="stock";check(slot==0,"stock transaction uses selected slot")
            if f.on_stock then return f.on_stock() end
            f.latest=cleaned();f.latest.stock_toggle_blocked=true;f.latest.cleanup_pending=true
            return true
        end
        function owner:unload()
            f.unloads+=1;f.events[#f.events+1]="unload"
            if f.on_unload then f.on_unload() end
            f.latest=cleaned();f.latest.unloaded=true;return copy(f.latest)
        end
        local Runtime={}
        function Runtime.new(services,config)
            f.new_calls+=1;check(services==R and config.qualification_only==true,"existing private lifecycle contract is preserved")
            return owner
        end
        if options.gentle then function owner:playable_grade_policy() return Survey.PLAYABLE_GRADE_POLICY end end
        f.R=R;f.owner=owner
        f.entry=Entry.new(R,Runtime,options.long_platform and LongSurface or options.surface and Surface or Survey,{admitted=options.admitted~=false,slot=0,session_renewable=options.gentle==true})
        function f.tick(count)
            for _=1,count or 1 do f.now+=16;f.probe_tick=0;f.entry:step(16) end
        end
        function f.await_mount()
            for _=1,200 do f.tick();if f.entry:status().mount_requested or f.entry:status().phase=="blocked" then return end end
            error("bounded fixture did not reach mount or refusal")
        end
        function f.riding()
            f.overlay=false;check(f.entry:mount(),"explicit mount intent accepted")
            f.await_mount();check(f.mounts==1,"exactly one lifecycle mount requested");f.tick()
            check(f.entry:status().phase=="riding","actual supplied following status drives visible riding phase")
        end
        return f
    end
local function spawn_fixture(grade,options)
    options=options or {}
    local f={now=grade and grade.at_ms or 1000,rays=0,creates=0,removes=0,releases=0,sets=0,
        actor={position=vector.create(0,.5,0),heading=grade and grade.heading or 0}}
    local api={time={},input={},skater={},entities={},world={physics={}}}
    function api.time.now() return f.now end
    function api.input.focus() return {focused=true,gameplay=true,interface_open=false} end
    function api.skater.get() return f.actor end
    function api.world.raycast(from,to)
        f.rays+=1
        if options.long_platform then
            f.long_queries=f.long_queries or {}
            f.long_queries[#f.long_queries+1]={x=from.x,z=from.z}
        end
        if options.cancel_at==f.rays then f.owner:stop("constructed ray cancellation") end
        if options.missing_at==f.rays then return nil end
        local g=grade
        local y=g and g.origin[2]+g.b*(from.x-g.origin[1])+g.c*(from.z-g.origin[3]) or 0
        if options.ground then y=options.ground(from.x,from.z,f.rays) end
        if options.long_platform and y==nil then return nil end
        if options.cross_at==f.rays then y+=.0031 end
        return vector.create(from.x,y,from.z)
    end
    function api.entities.bounds(name)
        if options.bounds then return options.bounds(name) end
        return vector.create(-.02,-G.wheel_radius,-G.wheel_radius),vector.create(.02,G.wheel_radius,G.wheel_radius)
    end
    function api.entities.set() f.sets+=1;return true end
    function api.entities.status()
        if options.expire_during_status then f.now=(grade and grade.expires_ms or f.now)+1 end
        return "ready"
    end
    function api.entities.remove() f.removes+=1 end
    function api.world.physics.create(...)
        f.creates+=1;f.create_args=table.pack(...);f.definition=...
        if options.create then
            local out=table.pack(options.create(...))
            f.body=out[1];return table.unpack(out,1,out.n)
        end
        f.body=newproxy();return f.body
    end
    function api.world.physics.read(body)
        assert(body==f.body)
        return {epoch=newproxy(),serial="1",time=1/60,seconds=1/60,mass=G.mass,position=f.definition.position,
            rotation=f.definition.rotation,velocity=vector.create(0,0,0),angular_velocity=vector.create(0,0,0),inertia=vector.create(unpack(G.inertia))}
    end
    function api.world.physics.release(body) assert(body==f.body);f.releases+=1;return true end
    -- options.limits: this runtime's reskate.world.physics.limits, or anything else in its place; none by default.
    if options.limits~=nil then api.world.physics.limits=options.limits end
    f.owner=Spawn.new(api,{session_renewable=true,parked_bike=options.parked_bike})
    function f.drive()
        assert(f.owner:request())
        for _=1,30 do
            f.now+=16;f.owner:update(16)
            local phase=f.owner:status().phase
            if phase=="spawned" or phase=="closed" or phase=="cleanup_unknown" then break end
        end
        return f.owner:status()
    end
    return f
end
function Tests.run()
    local assertions=0
    local function check(v,why) assertions+=1;assert(v,why) end
    check(Survey.SURVEY_SLOPE_DEG==.5 and Survey.SURVEY_DOWNHILL_DEG==.5 and Survey.SURVEY_UPHILL_DEG==.75,
        "R1 lab defaults stay unchanged")
    local entry=entry_fixture(check,{gentle=true})
    entry.slope=1.59;entry.overlay=false
    check(entry.entry:mount(),"one explicit playable Mount intent")
    entry.await_mount()
    check(entry.mounts==1 and type(entry.grade)=="table" and table.isfrozen(entry.grade),
        "measured1.59degree survey reaches one immutable plane handoff")
    local grade=entry.grade
    check(math.abs(math.deg(math.atan(math.sqrt(grade.b^2+grade.c^2)))-1.59)<.001,
        "handoff retains actual fitted grade, not a level substitute")
    check(grade.expires_ms-grade.at_ms==Survey.SURVEY_MAX_AGE_MS,"survey deadline is not extended")
    local floor={}
    for _,ray in ipairs(Survey.survey_floor_rays({0,.5,0},0)) do floor[#floor+1]={dx=ray.dx,dz=ray.dz,y=grade.b*ray.dx+grade.c*ray.dz} end
    local plane=Survey.survey_plane(floor)
    check(not Survey.survey_judge(0,floor,0,plane,0).pass,"same measured grade stays refused by legacy lab judge")
    check(Survey.playable_survey_judge(0,floor,0,plane,0).pass,"closed playable judge accepts measured gentle plane")
    check(not Survey.playable_survey_judge(0,floor,1,plane,0).pass,"missing floor sample still refuses")
    check(not Survey.playable_survey_judge(0,floor,0,plane,1).pass,"obstacle hit/unavailable still refuses")
    local steep=copy(plane);steep.b=math.tan(math.rad(5.01));steep.c=0
    check(not Survey.playable_survey_judge(0,floor,0,steep,0).pass,"over5degree grade stays closed")
    local rough=copy(plane);rough.residual=.0031
    check(not Survey.playable_survey_judge(0,floor,0,rough,0).pass,"new grade cannot bypass3mm agreement")
    local varied=entry_fixture(check,{gentle=true})
    varied.slope=1.59;varied.outer_variation=.02;varied.overlay=false
    check(varied.entry:mount(),"one Mount surveys the entire outer clearance area")
    varied.await_mount()
    check(varied.mounts==1 and varied.grade~=nil,"outer2cm terrain variation does not tilt or reject the local support plane")
    check(varied.probes==Survey.survey_counts().probes and varied.probe_peak<=Survey.SURVEY_RAYS_PER_TICK,
        "all180floor and1080obstacle rays plus each check ray remain mandatory at unchanged cadence")
    check(math.abs(varied.grade.origin[2])<1e-6 and math.abs(varied.grade.b-grade.b)<1e-6,
        "measured local footprint retains actual1.59degree normal and center height")
    local varied_floor=copy(floor)
    for _,q in ipairs(varied_floor) do if q.dx*q.dx+q.dz*q.dz>.750001^2 then q.y+=.02 end end
    local all_plane=Survey.survey_plane(varied_floor)
    local local_plane=Survey.playable_survey_plane(varied_floor)
    check(all_plane.residual>.003 and local_plane.residual<1e-6,"constructed outer variation reproduces the obsolete global3mm refusal")
    local local_verdict=Survey.playable_survey_judge(0,varied_floor,0,local_plane,0)
    check(local_verdict.pass and local_verdict.grade_required and math.abs(local_verdict.outer_residual_mm-20)<1e-6,
        "accepted verdict truthfully separates local3mm support and original40mm outer clearance")
    check(not Survey.playable_survey_judge(0,varied_floor,1,local_plane,0).pass,
        "even an outer missing ray still refuses the whole survey")
    check(not Survey.playable_survey_judge(0,varied_floor,0,local_plane,1).pass,
        "outer obstacle hit or unavailable remains fatal")
    local curb=copy(varied_floor);curb[1].y+=.012
    local curb_plane=Survey.playable_survey_plane(curb)
    local curb_verdict=Survey.playable_survey_judge(0,curb,0,curb_plane,0)
    check(not curb_verdict.pass and curb_verdict.why:find("footprint plane residual",1,true)
        and curb_verdict.why:find("slope",1,true),"true local curb refuses with actual residual and slope values")
    local far=copy(varied_floor)
    for _,q in ipairs(far) do if q.dx*q.dx+q.dz*q.dz>.750001^2 then q.y+=.0201 end end
    local far_verdict=Survey.playable_survey_judge(0,far,0,Survey.playable_survey_plane(far),0)
    check(not far_verdict.pass and far_verdict.why:find("outer clearance residual",1,true),
        "outer variation beyond original40mm stays closed")
    local check_ray=Survey.survey_check_ray({0,.5,0},0)
    check(not Survey.playable_survey_on_plane(local_plane,check_ray,{0,.0031,.75}),
        "during obstacle work a changed local check hit over3mm still refuses")
    local near_flat=entry_fixture(check,{gentle=true})
    near_flat.outer_variation=.02;near_flat.overlay=false
    check(near_flat.entry:mount(),"near-level local area retains explicit mount intent")
    near_flat.await_mount()
    check(near_flat.mounts==1 and near_flat.grade~=nil,"outer variation on near-level support still requires measured three-ray placement")
    local f=spawn_fixture(varied.grade)
    check(f.owner:set_playable_grade(varied.grade),"fresh local plane admitted before one spawn despite outer variation")
    check(f.owner:actor_floor_clearance()==nil,"no actor-root height is invented before an actual floor measurement")
    local status=f.drive()
    check(math.abs(f.owner:actor_floor_clearance()-(varied.grade.actor_position[2]-varied.grade.origin[2]))<1e-6,
        "actual Spawn exposes its measured actor-root-to-center-floor height without changing floor_height")
    check(status.phase=="spawned" and f.rays==3 and f.creates==1,"center and two wheel measurements precede one body creation")
    local n=M.unit({-grade.b,1,-grade.c})
    local up=M.turn(f.definition.rotation,{0,1,0})
    check(M.length(M.sub(up,n))<1e-6,"spawn body up aligns to measured plane normal")
    check(math.abs(f.owner:floor_height()-grade.origin[2])<1e-6,"floor_height remains the actual center hit")
    check(status.grade.native_collision_contact==false and status.grade.queries==3,"placement does not claim native collision contact")
    for _,gap in ipairs(status.grade.clearances) do check(gap>=0 and gap<=.02,"both measured wheel gaps stay within original2cm bounds") end
    f.owner:stop("constructed cleanup")
    check(f.releases==1 and f.removes==8 and not f.owner:status().cleanup_unknown,"known body and visuals retain normal cleanup")
    for _,options in ipairs({{missing_at=2},{cross_at=3},{cancel_at=2},{expire_during_status=true}}) do
        local bad=spawn_fixture(grade,options);check(bad.owner:set_playable_grade(grade),"counterexample binds same source plane")
        local denied=bad.drive()
        check(denied.phase=="closed" and bad.creates==0 and not denied.cleanup_unknown,
            "missing/cross-plane/cancel/expiry never allocates or invents ownership")
        check(bad.rays<=3,"grade refusal never repeats or exceeds its bounded query transaction")
        local before=bad.rays;bad.owner:update(16)
        check(bad.rays==before and not bad.owner:retry_after_clock_warmup(),"consumed floor observations never replay")
    end
    local drift=spawn_fixture(grade);check(drift.owner:set_playable_grade(grade),"drift counterexample binds")
    drift.actor.position=vector.create(.251,.5,0)
    check(drift.drive().phase=="closed" and drift.rays==0 and drift.creates==0,"actor drift beyond original25cm stops before floor query")
    local turn=spawn_fixture(grade);check(turn.owner:set_playable_grade(grade),"heading counterexample binds")
    turn.actor.heading=grade.heading+math.rad(5.01)
    check(turn.drive().phase=="closed" and turn.rays==0,"heading drift beyond original5degrees stops before floor query")
    local flat_entry=entry_fixture(check,{gentle=true});flat_entry.overlay=false
    check(flat_entry.entry:mount(),"ordinary flat mount intent accepted")
    flat_entry.await_mount()
    check(flat_entry.mounts==1 and flat_entry.grade==nil,"normal truly flat survey keeps the existing one-ray placement branch")
    local flat=spawn_fixture(nil)
    check(flat.drive().phase=="spawned" and flat.rays==1 and flat.owner:status().grade==nil,"ordinary flat spawn retains its one-ray branch")
    check(math.abs(flat.definition.rotation[1])+math.abs(flat.definition.rotation[2])+math.abs(flat.definition.rotation[3])==0,
        "ordinary heading-zero flat orientation stays byte-equivalent yaw-only")
    flat.owner:stop("constructed flat cleanup")
    -- The bike's model comes with the mod's own pack. Before the game has loaded it (a mod turned on but not yet
    -- applied) the bounds never arrive, and the spawn says what to do instead of a bare timeout.
    local function settle(f,ticks)
        assert(f.owner:request())
        for _=1,ticks do
            f.now+=16;f.owner:update(16)
            local phase=f.owner:status().phase
            if phase=="spawned" or phase=="closed" or phase=="cleanup_unknown" then break end
        end
        return f.owner:status()
    end
    local unloaded=spawn_fixture(nil,{bounds=function() return nil,nil end})
    local missing=settle(unloaded,400)
    check(missing.phase=="closed" and unloaded.creates==0 and unloaded.sets==0,"a bike model that never loads allocates nothing")
    check(missing.detail:find("bike's model is not loaded",1,true) and missing.detail:find("apply mods or restart",1,true)
        and missing.detail:find("reskate/bmx/frame",1,true),"the timeout names the unloaded model and how to load it")
    local calls=0
    local late=spawn_fixture(nil,{bounds=function()
        calls+=1
        if calls<=3 then return nil,nil end
        return vector.create(-.02,-G.wheel_radius,-G.wheel_radius),vector.create(.02,G.wheel_radius,G.wheel_radius)
    end})
    check(settle(late,60).phase=="spawned" and late.creates==1,"a model that loads during the preflight still spawns")
    late.owner:stop("constructed late-load cleanup")
    -- A wheel drawn about the bike's origin, not its hub, is what an old separate BMX_Prototype pack placed above
    -- this mod supplies: it is refused, and the message says how to fix it.
    local r=G.wheel_radius
    local old=spawn_fixture(nil,{bounds=function(name)
        if name=="reskate/bmx/rear_wheel" then
            return vector.create(-.02,G.rear_axle[2]-r,G.rear_axle[3]-r),vector.create(.02,G.rear_axle[2]+r,G.rear_axle[3]+r)
        end
        return vector.create(-.02,-r,-r),vector.create(.02,r,r)
    end})
    local refused=settle(old,60)
    check(refused.phase=="closed" and old.creates==0,"an off-hub wheel is refused before any allocation")
    check(refused.detail:find("not centred on its hub",1,true) and refused.detail:find("BMX_Prototype",1,true)
        and refused.detail:find("reskate/bmx/rear_wheel",1,true),"the refusal names the wheel and the old pack")
    -- Spawn asks the SDK to re-activate its parked bike, and keeps where the body came from.
    local asked=spawn_fixture(nil)
    check(asked.drive().phase=="spawned" and asked.create_args.n==2 and asked.create_args[1]==asked.definition
        and type(asked.create_args[2])=="table" and asked.create_args[2].reuse==true,"create gets the definition and {reuse=true}")
    check(asked.owner:status().origin==nil and asked.owner:status().reuse_miss==nil,"a body alone reports no origin")
    asked.owner:stop("constructed reuse cleanup")
    local reported=spawn_fixture(nil,{create=function() return newproxy(),nil,"allocated","definition_differs" end})
    local made=reported.drive()
    check(made.phase=="spawned" and made.origin=="allocated" and made.reuse_miss=="definition_differs",
        "the SDK's origin and why it did not reuse are kept")
    reported.owner:stop("constructed reuse cleanup")
    -- The bike asks for the "camera" collision preset (the game's camera filter: the static world and traffic among
    -- what the camera treats as solid) only when the runtime's limits() lists it. Anything else leaves the definition
    -- exactly as it was before the preset existed. Tests only here.
    local collide_cases=0
    local function collide_case(name,fn)
        collide_cases+=1
        local ok,why=pcall(fn);assert(ok,name..": "..tostring(why))
    end
    local function same_value(a,b)
        if typeof(a)~=typeof(b) then return false end
        if type(a)~="table" then return a==b end
        for k,x in pairs(a) do if not same_value(x,b[k]) then return false end end
        for k in pairs(b) do if a[k]==nil then return false end end
        return true
    end
    local function without_preset(d)
        local out={} for k,x in pairs(d) do if k~="collision_preset" then out[k]=x end end return out
    end
    local today=spawn_fixture(nil)
    check(today.drive().phase=="spawned" and today.definition.collision_preset==nil,"with no limits the definition has no preset")
    today.owner:stop("constructed preset cleanup")
    local function reading(answer)
        local reads={n=0,arguments=0}
        return reads,function(...)
            reads.n+=1;reads.arguments+=select("#",...)
            return answer(...)
        end
    end
    collide_case("a runtime whose limits lists camera gets the camera preset, the definition otherwise today's",function()
        local reads,limits=reading(function() return {pending_commands=2,collision_presets={"world","camera"}} end)
        local f=spawn_fixture(nil,{limits=limits})
        check(f.drive().phase=="spawned" and f.creates==1,"the camera bike spawns with one create")
        check(f.definition.collision_preset=="camera","limits lists camera: the definition asks for the camera preset")
        check(reads.n==1 and reads.arguments==0,"limits is read once for the one create, with no argument: "..reads.n)
        check(same_value(without_preset(f.definition),today.definition),
            "apart from the preset the camera definition is today's, field for field")
        check(f.create_args.n==2 and f.create_args[1]==f.definition and type(f.create_args[2])=="table"
            and f.create_args[2].reuse==true,"the preset keeps create's {reuse=true}")
        local only={} for k in pairs(f.create_args[2]) do only[#only+1]=k end
        check(#only==1,"the options still hold reuse alone")
        f.owner:stop("constructed preset cleanup")
    end)
    collide_case("a runtime with a parked bike to reuse still gets the camera preset and keeps where the body came from",function()
        local _,limits=reading(function() return {collision_presets={"camera","world"}} end)
        local f=spawn_fixture(nil,{limits=limits,create=function() return newproxy(),nil,"reused" end})
        local s=f.drive()
        check(s.phase=="spawned" and s.origin=="reused" and f.definition.collision_preset=="camera"
            and f.create_args[2].reuse==true,"a reused body is asked for with the camera preset and reports reused")
        f.owner:stop("constructed preset cleanup")
    end)
    collide_case("any other answer leaves the definition today's, field for field",function()
        local answers={
            ["limits that is not a function"]="camera",
            ["limits that is a callable table"]=setmetatable({},{__call=function() return {collision_presets={"camera"}} end}),
            ["limits that raises"]=function() error("limits unavailable",0) end,
            ["limits that raises true"]=function() error(true) end,
            ["limits answering no table"]=function() return "camera" end,
            ["limits answering nothing"]=function() return nil end,
            ["collision_presets missing"]=function() return {pending_commands=2} end,
            ["collision_presets not a table"]=function() return {pending_commands=2,collision_presets="camera"} end,
            ["collision_presets listing only world"]=function() return {pending_commands=2,collision_presets={"world"}} end,
            ["collision_presets naming camera as a key"]=function() return {collision_presets={camera=true}} end,
            ["collision_presets listing Camera"]=function() return {collision_presets={"world","Camera"}} end,
            ["camera beside the list, not in it"]=function() return {collision_presets={"world",extra="camera"}} end,
        }
        for name,answer in pairs(answers) do
            local f=spawn_fixture(nil,{limits=answer})
            check(f.drive().phase=="spawned" and f.creates==1,"the bike still spawns: "..name)
            check(f.definition.collision_preset==nil,"no preset: "..name)
            check(same_value(f.definition,today.definition),"the definition is today's, field for field: "..name)
            check(f.create_args.n==2 and f.create_args[2].reuse==true,"create still gets {reuse=true}: "..name)
            f.owner:stop("constructed preset cleanup")
        end
    end)
    collide_case("a create the SDK refuses still behaves as today with the camera preset",function()
        for _,why in ipairs({"body_preallocation_unavailable","body_reuse_pending","body_slots_exhausted",
            "native body creation failed closed"}) do
            local plain=spawn_fixture(nil,{create=function() return nil,why end})
            local was=plain.drive()
            local reads,limits=reading(function() return {collision_presets={"world","camera"}} end)
            local f=spawn_fixture(nil,{limits=limits,create=function() return nil,why end})
            local s=f.drive()
            check(f.definition.collision_preset=="camera" and reads.n==f.creates,"the refused create asked for camera: "..why)
            check(s.phase==was.phase and s.detail==was.detail and s.creation_unknown==was.creation_unknown
                and s.creation_refusal==was.creation_refusal and s.clock_retry_available==was.clock_retry_available
                and s.creation_attempts==was.creation_attempts,"the refusal's phase, words and retry are today's: "..why)
            check(f.creates==plain.creates and f.releases==plain.releases and f.removes==plain.removes,
                "the refusal creates, releases and removes as today: "..why)
        end
    end)
    collide_case("the manifest asks for world.physics.collide",function()
        local text=require("./reskate_plugin_manifest_fixture")
        local list=type(text)=="string" and text:match('"permissions"%s*:%s*(%b[])')
        check(type(list)=="string","the manifest has a permissions list")
        local names={} for name in list:gmatch('"([^"]+)"') do names[#names+1]=name end
        check(table.concat(names,",")=="input,input.control,input.lease,input.capture,skater.read,skater.teleport,"
            .."skater.animation,menu,overlay,storage,world.physics,world.physics.follow,world.physics.follow.renew,"
            .."world.physics.reuse,world.physics.collide,world.entities,world.raycast,board,hud.score",
            "the manifest lists world.physics.collide beside the permissions it had: "..table.concat(names,","))
    end)
    -- A refusal that leaves no body and nothing to clean up is clean; any other leaves the body unknown.
    for why,class in pairs({body_preallocation_unavailable="retry",body_reuse_pending="retry",
        body_slots_exhausted="restart",body_allocation_prohibited="change_level",
        ["the eight retained body slots are exhausted; native destruction is unproven"]="restart",
        ["a previous partial allocation in this world prohibits another native allocation"]="change_level",
        ["partial native body creation retained in quarantine; allocation retry prohibited"]="change_level",
        ["partial native body creation retained and parked; allocation retry prohibited"]="change_level",
        body_reactivation_failed="change_level",["native body creation failed closed"]=false}) do
        local g=spawn_fixture(nil,{create=function() return nil,why end})
        local s=g.drive()
        if class then
            check(s.phase=="closed" and s.creation_unknown==false and s.creation_refusal==class and not s.cleanup_unknown
                and g.releases==0 and g.removes==8,"a clean refusal removes the visuals and owes nothing: "..why)
        else
            check(s.phase=="cleanup_unknown" and s.creation_unknown==true and s.creation_refusal==nil,"an unknown refusal stays unknown")
        end
    end
    -- The playable survey no longer demands a millimetre-flat surrounding
    -- clearing. The actual wheel positions still need fresh measured support.
    local surface_entry=entry_fixture(check,{gentle=true,surface=true})
    surface_entry.overlay=false;surface_entry.slope=20;surface_entry.outer_variation=.12
    check(surface_entry.entry:mount(),"current-position surface mount accepted")
    surface_entry.await_mount()
    check(surface_entry.mounts==1 and surface_entry.grade.surface==Surface.PLAYABLE_SURFACE_POLICY,
        "steep ordinary terrain reaches explicit wheel support placement")
    check(surface_entry.probes==Surface.survey_counts().probes and surface_entry.probe_peak<=32,
        "short surface check retains the per-tick ray budget")
    check(Surface.survey_counts().probes<Survey.survey_counts().probes/5,"mounting checks need less than one fifth as many rays")
    local retry=entry_fixture(check,{gentle=true,surface=true})
    retry.overlay=false;retry.obstacle="hit"
    for _=1,12 do
        check(retry.entry:mount(),"blocked surface can be retried without spending a native mount")
        retry.tick(200)
        check(retry.entry:status().phase=="preflight_refused" and retry.mounts==0,
            "terrain refusal retains an unused lifecycle: "..retry.entry:status().phase.." "..retry.entry:status().detail)
    end
    check(#retry.entry:status().terrain_refusals==8,"repeated terrain retries retain only a bounded history")
    check(retry.entry:help_line()=="Something is too close to the bike. Step away from it and try again.",
        "the HUD identifies the actual obstruction and next action")
    retry.obstacle=nil;check(retry.entry:mount(),"moving away can retry after twelve refusals")
    retry.await_mount();check(retry.mounts==1,"a clear spot finally requests exactly one native mount")
    local rays=Surface.survey_floor_rays({0,.5,0},0)
    local uneven={}
    for _,ray in ipairs(rays) do uneven[#uneven+1]={dx=ray.dx,dz=ray.dz,y=ray.dz>0 and .15 or 0} end
    local uneven_plane=Surface.playable_survey_plane(uneven)
    check(Surface.playable_survey_judge(0,uneven,0,uneven_plane,0).pass,"curb across the footprint is measured without a flatness refusal")
    check(not Surface.playable_survey_judge(0,uneven,1,uneven_plane,0).pass,"missing ground remains explicit")
    check(not Surface.playable_survey_judge(0,uneven,0,uneven_plane,1).pass,"obstructed or unavailable space remains refused")
    for _,terrain in ipairs({{b=0,c=0},{b=math.tan(math.rad(30)),c=0},
        {b=0,c=math.tan(math.rad(25))},{b=.15,c=.2},{b=0,c=0,curb=true}}) do
        local packet=copy(grade)
        packet.surface=Surface.PLAYABLE_SURFACE_POLICY;packet.b=terrain.b;packet.c=terrain.c;packet.residual=.15
        local landed=spawn_fixture(packet,{ground=function(x,z)
            return terrain.curb and (z>0 and .12 or 0) or terrain.b*x+terrain.c*z
        end})
        check(landed.owner:set_playable_grade(packet),"measured surface packet binds")
        local placed=landed.drive()
        check(placed.phase=="spawned" and landed.rays==7 and landed.creates==1,
            "flat, side slope, uphill, compound slope and curb each use seven bounded measurements before one create: "..placed.detail)
        check(placed.grade.policy==Surface.PLAYABLE_SURFACE_POLICY and placed.grade.queries==7,
            "receipt distinguishes wheel support from a rigid measured plane")
        for _,gap in ipairs(placed.grade.clearances) do check(gap>=0 and gap<=.04,"both wheels have measured near-ground support") end
        local before=landed.rays;landed.owner:update(16)
        check(landed.rays==before,"finished placement does not repeat support queries")
        landed.owner:stop("surface regression cleanup")
        check(landed.releases==1 and landed.removes==8,"surface support leaves normal body and visual cleanup intact")
    end
    for _,options in ipairs({{missing_at=2},{missing_at=7},{cancel_at=4},
        {ground=function(x,z) return z>0 and 1 or 0 end}}) do
        local packet=copy(grade);packet.surface=Surface.PLAYABLE_SURFACE_POLICY
        local denied=spawn_fixture(packet,options)
        check(denied.owner:set_playable_grade(packet),"negative surface packet binds before observations")
        check(denied.drive().phase=="closed" and denied.creates==0 and denied.rays<=7,
            "missing wheel, cancelled callback and excessive wheel step never allocate")
    end
    local world,sets,removes,queries="test world",{},{},0
    local now,clock_error=0,false
    local unavailable,refuse=false,false
    local missing_fifth=false
    local R={level={},entities={},world={},time={}}
    function R.time.now() if clock_error then error("clock unavailable") end;return now end
    function R.level.current() return {name=world} end
    function R.entities.set(id,asset,transform,_,_,options)
        check(id>=9 and id<=16 and options.solid==true,"parked visuals never take riding IDs, and are set solid=true so the SDK ghosts nothing for them")
        sets[id]=copy(transform.matrix)
        return not (refuse and id==12)
    end
    function R.entities.remove(id) removes[#removes+1]=id;sets[id]=nil end
    function R.world.raycast(from,to)
        queries+=1
        if unavailable or missing_fifth and queries%5==0 then return nil end
        return vector.create(from.x,0,from.z)
    end
    local parked=Parked.new(R)
    local sample={position=vector.create(4,1,6),rotation={0,0,0,1}}
    -- leave reads the level itself (step reads none while nothing is parked): a name it cannot read is no known world.
    world=nil
    check(not parked:leave(sample,nil,"test world"),"no parked publication before a known world")
    world="test world"
    parked:step()
    check(queries==0 and next(sets)==nil,"inert parked owner does no ground or entity work")
    for part=1,8 do parked:set_bounds(part,vector.create(-.1,-.2,-.3),vector.create(.1,.2,.3)) end
    check(parked:leave(sample,nil,world) and parked:status().visible,"a measured stopped bike remains visible")
    unavailable=true;parked:step()
    check(parked:status().visible and not parked:status().settled,"unavailable floor preserves the measured bike instead of deleting it")
    unavailable=false;now+=500;parked:step()
    check(parked:status().visible and parked:status().settled,"available ground settles the parked model")
    local lowest=math.huge
    for _,matrix in pairs(sets) do
        for _,x in ipairs({-.1,.1}) do for _,y in ipairs({-.2,.2}) do for _,z in ipairs({-.3,.3}) do
            lowest=math.min(lowest,matrix[2]*x+matrix[6]*y+matrix[10]*z+matrix[14])
        end end end
    end
    check(math.abs(lowest-.015)<1e-6,"parked mesh bounds rest just above the measured floor")
    local before=queries
    for _=1,300 do parked:step() end
    check(queries==before and parked:status().visible,"parked bike persists without repeated queries or a timeout")
    parked:suspend();parked:step()
    check(#removes==8 and not parked:status().visible,"new allocation can remove the prop before its body lifetime starts")
    parked:resume()
    check(parked:status().visible and parked:status().settled,"a refused mount restores the same settled bike")
    world="another world";parked:step()
    check(not parked:status().visible and #removes==16,"level change clears only the eight parked IDs")
    check(not parked:leave(sample,nil,"test world"),"a stopped old-world body cannot publish in the new world")
    refuse=true
    check(not parked:leave(sample,nil,world) and parked:status().visible and parked:status().pending,"partial visual publication retains its accepted prefix and pending complete candidate")
    refuse=false;now+=500;parked:step();check(parked:status().visible and not parked:status().pending,"the same candidate recovers on its bounded publication retry")
    parked:unload();parked:step()
    check(not parked:status().visible and not parked:leave(sample,nil,world),"unload clears parked parts and blocks late callbacks")
    local function waiting_bike()
        local owner=Parked.new(R)
        owner:step()
        for part=1,8 do owner:set_bounds(part,vector.create(-.1,-.2,-.3),vector.create(.1,.2,.3)) end
        check(owner:leave(sample,nil,world),"another measured bike starts waiting for ground")
        return owner
    end
    queries=0;missing_fifth=true
    local delayed=waiting_bike()
    local began=now
    -- 150 frames, 2.4 s: five attempts, one fewer than parked_bike's GIVE_UP_ATTEMPTS (it was 600 frames before
    -- that limit; 600 frames now give up, below).
    for _=1,150 do now+=16;delayed:step() end
    check(delayed:status().visible and not delayed:status().settled,
        "more than 120 unavailable frames retain the measured bike")
    -- Each round's first attempt tries the two side places (seven rays each) and in place (five), each refused at its
    -- fifth here, 15 rays; its two moved-back attempts on the next two ticks (parked_bike.lua, round seven) the two
    -- sides only, 10 each.
    check(queries>35 and queries<=35*(1+math.floor((now-began)/500)),
        "even failures at the fifth ray use at most one bounded round of 15, 10 and 10 rays per half second")
    missing_fifth=false;now+=500;delayed:step()
    check(delayed:status().settled and delayed:status().visible,"ground can settle the bike after a long streaming delay")
    local finished_queries=queries
    now+=10000;delayed:step()
    check(queries==finished_queries,"settled bike needs no continued ground polling")
    delayed:unload()
    queries=0;missing_fifth=true
    local given=waiting_bike()
    local removed=#removes
    for _=1,600 do now+=16;given:step() end
    check(not given:status().visible and not given:status().settled and #removes==removed+8 and queries==6*35,
        "600 unavailable frames give up at the sixth round: the eight parts removed, 15, 10 and 10 rays each, then no query")
    missing_fifth=false;given:unload()

    unavailable=true
    local waiting=waiting_bike()
    waiting:step()
    -- The round's two moved-back attempts on the next two steps read no clock: one ray a side each, the first refused.
    local first_queries=queries
    waiting:step();waiting:step()
    check(queries==first_queries+4,"the round's two moved-back attempts follow on the next two steps, two rays each")
    local waiting_queries=queries
    for _=1,200 do waiting:step() end
    check(queries==waiting_queries,"a stalled clock cannot turn a failed attempt into per-frame queries")
    local valid_now=now
    for _,bad_now in ipairs({-1,0/0,math.huge,-math.huge,valid_now-1}) do
        now=bad_now
        for _=1,20 do waiting:step() end
        check(queries==waiting_queries,"invalid or reversed clock retains the bike without ground queries")
    end
    now=valid_now;clock_error=true
    for _=1,20 do waiting:step() end
    check(queries==waiting_queries and waiting:status().visible,"unavailable clock preserves the bike and retry bound")
    clock_error=false
    waiting:suspend()
    for _=1,200 do now+=16;waiting:step() end
    check(queries==waiting_queries and not waiting:status().visible,"a waiting suspended bike does not query or republish")
    unavailable=false;waiting:resume();waiting:step()
    check(waiting:status().settled and waiting:status().visible,"resume can immediately settle a delayed bike from fresh ground")
    waiting:unload()

    unavailable=true
    local travelling=waiting_bike();travelling:step()
    local travel_queries=queries
    world="next world";travelling:step()
    check(not travelling:status().visible and queries==travel_queries,"known travel clears the waiting model without waiting for its retry")
    travelling:unload()
    local ending=waiting_bike();ending:step()
    local end_queries=queries
    ending:unload();unavailable=false;now+=10000;ending:step()
    check(not ending:status().visible and queries==end_queries,"unload during a ground delay cannot revive a later model")
    local parked_slope_cases=0
    do
        local function slope_fixture(b,c,yaw)
            local f={now=0,queries=0,set_calls=0,b=b,c=c,yaw=yaw,sets={},center_bump=0}
            f.root={4,.1,6}
            local api={level={},time={},world={},entities={}}
            function api.level.current() return {name="parked slope"} end
            function api.time.now() return f.now end
            function api.world.raycast(from,to)
                f.queries+=1
                if f.missing_fifth and f.queries%5==0 then return nil end
                local dx,dz=from.x-f.root[1],from.z-f.root[3]
                local y=f.b*dx+f.c*dz
                -- The centre of every place: each place's first ray (two side places of seven rays, then in place), and
                -- of the two side places of each of the round's two moved-back attempts after them (parked_bike.lua,
                -- round seven), so the ground behind is refused too.
                if f.queries==1 or f.queries==8 or f.queries==15 or f.queries==20 or f.queries==27 or f.queries==34
                    or f.queries==41 then y+=f.center_bump end
                if f.invalid_y then y=0/0 end
                return vector.create(from.x,y,from.z)
            end
            function api.entities.set(id,_,transform,_,_,options)
                check(id>=9 and id<=16 and options.solid==true,"slope placement remains a prop set solid=true on its own IDs")
                f.set_calls+=1;f.sets[id]=copy(transform.matrix);return true
            end
            function api.entities.remove(id) f.sets[id]=nil end
            f.owner=Parked.new(api);f.owner:step()
            for part=1,8 do f.owner:set_bounds(part,vector.create(-.1,-.2,-.3),vector.create(.1,.2,.3)) end
            local q={0,math.sin(yaw/2),0,math.cos(yaw/2)}
            local center=M.add(f.root,M.turn(q,G.com))
            check(f.owner:leave({position=vector.create(unpack(center)),rotation=q},nil,"parked slope"),
                "a measured bike is retained before slope placement")
            f.original=copy(f.sets)
            return f
        end
        local function same_visible(a,b)
            for id=9,16 do
                if not a[id] or not b[id] then return false end
                for i=1,16 do if a[id][i]~=b[id][i] then return false end end
            end
            return true
        end
        local function plane_clearance(f)
            local normal=M.unit({-f.b,1,-f.c})
            local minimum=math.huge
            for id=9,16 do
                local m=f.sets[id]
                for _,x in ipairs({-.1,.1}) do for _,y in ipairs({-.2,.2}) do for _,z in ipairs({-.3,.3}) do
                    local px=m[1]*x+m[5]*y+m[9]*z+m[13]
                    local py=m[2]*x+m[6]*y+m[10]*z+m[14]
                    local pz=m[3]*x+m[7]*y+m[11]*z+m[15]
                    local gap=(py-f.b*(px-f.root[1])-f.c*(pz-f.root[3]))*normal[2]
                    minimum=math.min(minimum,gap)
                    check(gap>=.015-1e-6,"every parked bound stays above the measured bank")
                end end end
            end
            check(math.abs(minimum-.015)<1e-6,"one parked bound meets the bank at 15 mm instead of floating above its highest sample")
            local m=f.sets[9]
            local forward={math.sin(f.yaw),0,math.cos(f.yaw)}
            forward=M.unit(M.sub(forward,M.mul(normal,M.dot(forward,normal))))
            check(M.length(M.sub({m[9],m[10],m[11]},forward))<1e-6,
                "the stopped heading follows its projection onto the bank")
            check(math.abs(M.dot({m[5],m[6],m[7]},normal)-math.cos(math.rad(75)))<1e-6,
                "the bike reclines 75 degrees from the bank normal")
        end
        local k=math.tan(math.rad(20))
        local limit=math.tan(math.rad(35))
        for _,surface in ipairs({
            {0,0,0},{0,0,math.rad(127)},
            {k,0,0},{-k,0,0},{0,k,math.rad(90)},{0,-k,math.rad(90)},
            {limit,0,0},{-limit,0,math.pi},
            {limit/math.sqrt(2),limit/math.sqrt(2),math.rad(127)},
            {-limit/math.sqrt(2),-limit/math.sqrt(2),math.rad(-145)},
        }) do
            parked_slope_cases+=1
            local f=slope_fixture(unpack(surface));f.owner:step()
            check(f.owner:status().visible and f.owner:status().settled and f.queries==7,
                "flat ground, either bank direction and the accepted 35 degree edge settle from seven hits")
            plane_clearance(f)
            local queries,calls,matrices=f.queries,f.set_calls,copy(f.sets)
            for _=1,300 do f.now+=16;f.owner:step() end
            check(f.queries==queries and f.set_calls==calls and same_visible(f.sets,matrices),
                "a settled bank placement persists without repeated queries or movement")
            f.owner:unload()
        end
        for _,bad in ipairs({
            {name="missing_fifth",value=true,repair=false},
            {name="center_bump",value=.04,repair=0},
            {name="b",value=math.tan(math.rad(35.01)),repair=k},
            {name="invalid_y",value=true,repair=false},
        }) do
            parked_slope_cases+=1
            local f=slope_fixture(k,0,.7)
            f[bad.name]=bad.value;f.owner:step()
            check(f.owner:status().visible and not f.owner:status().settled and same_visible(f.sets,f.original),
                "missing, conflicting, too-steep or non-finite floor retains the measured visual")
            local queries,calls=f.queries,f.set_calls
            check(queries>=1 and queries<=19 and calls==8,"failed slope placement never partly replaces the retained bike")
            -- The round's two moved-back attempts run on the next two steps, reading no clock, and find no place
            -- either.
            f.owner:step();f.owner:step()
            check(f.queries>queries and f.set_calls==calls and not f.owner:status().settled and same_visible(f.sets,f.original),
                "the round's two moved-back attempts on the next two steps find no place either")
            queries=f.queries
            for _=1,18 do f.owner:step() end
            f.now=499;f.owner:step()
            check(f.queries==queries and f.set_calls==calls,"invalid floor still respects the half-second retry bound")
            f[bad.name]=bad.repair;f.now=500;f.owner:step()
            check(f.owner:status().visible and f.owner:status().settled and f.queries==queries+7,
                "the same retained bike can settle when streaming or floor data recovers")
            plane_clearance(f)
            f.owner:unload()
        end
    end
    local parked_persistence_cases=0
    do
        local function persistent_fixture(initial_unknown)
            local f={now=0,world="persistent world",sets={},set_calls=0,remove_calls=0,removed={},
                queries=0,clock_reads=0,level_reads=0}
            local api={level={},time={},entities={},world={}}
            local function hook(name)
                local fn=f[name];f[name]=nil
                if fn then fn() end
            end
            function api.level.current()
                f.level_reads+=1;hook("on_level")
                if f.level_mode=="error" then error("level unavailable") end
                if f.level_mode=="nil" then return nil end
                if f.level_mode=="non_table" then return "unavailable" end
                if f.level_mode=="empty" then return {name=""} end
                if f.level_mode=="bad_name" then return {name=false} end
                if f.level_mode=="metatable" then return setmetatable({name=f.world},{}) end
                return {name=f.world}
            end
            function api.time.now() f.clock_reads+=1;hook("on_time");return f.now end
            function api.entities.set(id,_,transform,_,_,options)
                check(id>=9 and id<=16 and options.solid==true,"persistent publication keeps separate IDs, set solid=true")
                f.set_calls+=1
                if id==(f.hook_id or 12) then hook("on_set") end
                if f.refuse_id==id then return false,"constructed refusal" end
                f.sets[id]=copy(transform.matrix)
                if f.throw_id==id then error("constructed exception after request") end
                return true
            end
            function api.entities.remove(id)
                f.remove_calls+=1;f.removed[id]=(f.removed[id] or 0)+1
                if f.remove_error==id then error("constructed removal unavailable") end
                f.sets[id]=nil
            end
            function api.world.raycast(from,to)
                f.queries+=1;hook("on_ray")
                if f.missing_floor then return nil end
                return vector.create(from.x,0,from.z)
            end
            if initial_unknown then f.level_mode="nil" end
            f.owner=Parked.new(api);f.owner:step()
            for part=1,8 do f.owner:set_bounds(part,vector.create(-.1,-.2,-.3),vector.create(.1,.2,.3)) end
            f.sample={position=vector.create(4,1,6),rotation={0,0,0,1}}
            function f.leave() return f.owner:leave(f.sample,nil,f.world) end
            return f
        end
        parked_persistence_cases+=1
        local unbound=persistent_fixture(true)
        for _,bad in ipairs({{},{world=""},{world=false},{world=7},{world={name="persistent world"}}}) do
            check(not unbound.owner:leave(unbound.sample,nil,bad.world),
                "an unbound owner rejects nil, empty and malformed world identity even with working entity/clock APIs")
        end
        unbound.owner:step()
        check(unbound.set_calls==0 and unbound.remove_calls==0 and unbound.queries==0 and unbound.clock_reads==0
            and not unbound.owner:status().visible and not unbound.owner:status().pending,
            "unknown identity cannot become a matching nil-world candidate or perform placement work")
        unbound.level_mode=nil;unbound.owner:step()
        check(unbound.leave() and unbound.owner:status().visible,"fresh valid identity still permits ordinary parking after rejected worlds")
        unbound.owner:unload()
        for _,settled in ipairs({false,true}) do
            for _,mode in ipairs({"nil","error","non_table","empty","bad_name","metatable"}) do
                local f=persistent_fixture();check(f.leave(),"known level starts the retained bike")
                f.missing_floor=not settled;f.owner:step()
                local queries,sets,removes,clocks=f.queries,f.set_calls,f.remove_calls,f.clock_reads
                f.level_mode=mode
                for _=1,40 do f.now+=16;f.owner:step() end
                check(f.queries==queries and f.set_calls==sets and f.remove_calls==removes and f.clock_reads==clocks,
                    "unknown level performs only identity reads, without entities, ground or clock work")
                check(f.owner:status().visible and f.owner:status().settled==settled,
                    "unknown level retains both waiting and settled accepted visual requests")
                f.level_mode=nil;f.missing_floor=false;f.now+=500;f.owner:step()
                check(f.owner:status().visible and f.owner:status().settled,"fresh matching level can finish the retained placement")
                f.owner:suspend();f.level_mode=mode
                sets,queries,clocks=f.set_calls,f.queries,f.clock_reads
                check(not f.owner:resume() and f.owner:status().pending,"unknown-level resume retains restoration intent")
                f.owner:step()
                check(f.set_calls==sets and f.queries==queries and f.clock_reads==clocks,"unknown resume cannot publish or query")
                f.level_mode=nil;f.now+=500;f.owner:step()
                check(f.owner:status().visible and not f.owner:status().pending,"matching level restores the retained resume intent")
                f.owner:unload()
            end
        end
        -- The level known before the leave, as a Mount's model check reads it (step reads none while nothing is parked).
        local unknown=persistent_fixture();unknown.owner:bounds_checked();unknown.level_mode="nil"
        check(not unknown.leave() and unknown.owner:status().pending and unknown.set_calls==0 and unknown.clock_reads==0,
            "a one-shot leave during unknown identity retains its complete initial candidate without publication")
        unknown.level_mode=nil;unknown.now=500;unknown.owner:step()
        check(unknown.owner:status().visible and not unknown.owner:status().pending,"the one-shot candidate recovers when identity returns")
        local queries=unknown.queries;unknown.world="different world";unknown.owner:step()
        check(not unknown.owner:status().visible and not unknown.owner:status().pending and unknown.queries==queries,
            "a confirmed different name clears the candidate without a ground query")
        unknown.owner:resume();check(not unknown.owner:leave(unknown.sample,nil,"persistent world"),"old-world leave cannot revive after confirmed travel")
        unknown.owner:unload()

        parked_persistence_cases+=1
        for _,id in ipairs({9,12}) do
            local f=persistent_fixture();f.refuse_id=id
            check(not f.leave() and f.owner:status().pending,"first/partial refusal keeps the complete pending candidate")
            check(f.owner:status().visible==(id~=9) and f.remove_calls==0,
                "visibility records accepted Lua requests; a refusal removes no accepted prefix")
            local calls=f.set_calls
            for _=1,29 do f.now+=17;f.owner:step() end
            f.now=499;f.owner:step()
            check(f.set_calls==calls and f.queries==0,"publication failure cannot retry before500ms")
            f.refuse_id=nil;f.now=500;f.owner:step()
            check(f.set_calls==calls+8 and f.queries==0 and f.owner:status().visible and not f.owner:status().pending,
                "one bounded retry republishes the same eight IDs before any ground work")
            f.now=999;f.owner:step();check(f.queries==0,"successful recovery does not busy-retry settlement")
            f.now=1000;f.owner:step()
            check(f.queries==7 and f.owner:status().settled,"later ground placement settles on the first side's seven rays")
            f.owner:unload();check(next(f.sets)==nil and not f.owner:status().cleanup_pending,"unload removes every attempted ID")
        end
        local uncertain=persistent_fixture();uncertain.throw_id=12
        check(not uncertain.leave() and uncertain.owner:status().pending,"an exception after a request still retains retry intent")
        uncertain.owner:unload()
        check(uncertain.removed[12]~=nil and next(uncertain.sets)==nil,"cleanup includes the setter that raised after a possible request")

        parked_persistence_cases+=1
        local settling=persistent_fixture();check(settling.leave(),"settling starts with a complete measured request")
        settling.refuse_id=12;settling.owner:step()
        check(settling.owner:status().visible and settling.owner:status().pending and not settling.owner:status().settled
            and settling.remove_calls==0,"partial settlement keeps the accepted model and target without claiming atomic rollback")
        local calls,queries=settling.set_calls,settling.queries
        settling.now=499;settling.owner:step();check(settling.set_calls==calls and settling.queries==queries,"settlement retry is also500ms bounded")
        settling.refuse_id=nil;settling.now=500;settling.owner:step()
        check(settling.set_calls==calls+8 and settling.queries==queries and settling.owner:status().settled,
            "pending settlement republishes its retained matrices without another ground query")
        local saved=copy(settling.sets)
        settling.owner:suspend();settling.refuse_id=9
        check(not settling.owner:resume() and settling.owner:status().pending and not settling.owner:status().visible,
            "resume refusal retains the settled placement instead of abandoning it")
        calls=settling.set_calls
        for _=1,30 do settling.owner:resume();settling.owner:step() end
        check(settling.set_calls==calls,"repeated resume calls cannot busy-retry a failed publication")
        for _=1,10 do settling.owner:suspend();check(not settling.owner:resume(),"suspend/resume retains the pending retry deadline") end
        check(settling.set_calls==calls,"callback changes cannot shorten the500ms publication retry")
        settling.refuse_id=nil;settling.now=1000;settling.owner:step()
        check(settling.owner:status().visible and settling.owner:status().settled and not settling.owner:status().pending,
            "resume publication can recover on the next bounded attempt")
        for id=9,16 do for i=1,16 do check(settling.sets[id][i]==saved[id][i],"resume recovery uses the exact retained settled matrices") end end
        settling.owner:unload()

        parked_persistence_cases+=1
        local cleanup=persistent_fixture();check(cleanup.leave(),"cleanup fixture starts with a retained bike")
        cleanup.remove_error=12
        local blocked=spawn_fixture(nil,{parked_bike=cleanup.owner})
        check(blocked.drive().phase=="closed" and blocked.creates==0,"actual Spawn catches failed suspend cleanup before native create")
        blocked.now+=16;blocked.owner:update(16)
        check(blocked.owner:status().phase=="closed" and blocked.creates==0,"the next Spawn update stays closed rather than retrying creation")
        cleanup.owner:unload()
        check(cleanup.owner:status().cleanup_pending and cleanup.sets[12]~=nil,"a removal exception keeps its ID owed after unload")
        cleanup.remove_error=nil;cleanup.owner:unload()
        check(not cleanup.owner:status().cleanup_pending and next(cleanup.sets)==nil,"later explicit cleanup can discharge the retained removal request")
        local closed_calls=cleanup.set_calls
        local refused=spawn_fixture(nil,{parked_bike=cleanup.owner,create=function()return nil,"body_preallocation_unavailable"end})
        check(refused.drive().phase=="closed" and refused.creates==1,"actual refused creation takes its existing stop/resume path")
        check(cleanup.set_calls==closed_calls and not cleanup.owner:resume() and not cleanup.leave(),
            "Spawn stop/resume and late leave cannot reopen an unloaded parked owner")

        parked_persistence_cases+=1
        for _,boundary in ipairs({"on_level","on_time","on_set","on_ray"}) do
            for _,action in ipairs({"clear","suspend","unload"}) do
                local f=persistent_fixture()
                if boundary=="on_ray" then check(f.leave(),"ray cancellation begins after measured publication") end
                f[boundary]=function()
                    f.owner[action](f.owner)
                    if action=="suspend" then
                        check(not f.owner:resume() and not f.leave(),"reentrant callbacks cannot resume or replace a suspended candidate")
                        f.owner:step()
                    end
                end
                if boundary=="on_ray" then f.owner:step() else check(not f.leave(),"callback cancellation refuses the in-flight publication") end
                local calls,rays=f.set_calls,f.queries
                for _=1,20 do f.now+=500;f.owner:step() end
                check(f.set_calls==calls and f.queries==rays and next(f.sets)==nil,
                    "clear/suspend/unload cancellation cannot publish a stale suffix or later replay a candidate")
                f.owner:unload()
            end
        end

        parked_persistence_cases+=1
        local replaced=persistent_fixture();check(replaced.leave(),"remount starts with the old visual")
        local fresh=spawn_fixture(nil,{parked_bike=replaced.owner})
        check(fresh.drive().phase=="spawned" and fresh.creates==1 and not replaced.owner:status().visible,
            "actual successful Spawn suspends then clears the old parked candidate")
        local calls=replaced.set_calls
        fresh.owner:stop("constructed remount cleanup");replaced.owner:resume();replaced.now+=1000;replaced.owner:step()
        check(replaced.set_calls==calls and not replaced.owner:status().visible and not replaced.owner:status().pending,
            "later stop/resume cannot resurrect the model replaced by a successful mount")
        replaced.owner:unload()
    end
    local long_platform_cases=0
    local function long_case(name,fn)
        long_platform_cases+=1
        local ok,why=pcall(fn);assert(ok,name..": "..tostring(why))
    end
    local function strip_ground(terrain)
        local heading=terrain.heading or 0
        return function(x,z)
            local cross=x*math.cos(heading)-z*math.sin(heading)
            local along=x*math.sin(heading)+z*math.cos(heading)
            local y=(terrain.b or 0)*x+(terrain.c or 0)*z
            if math.abs(cross)>(terrain.width or .25)/2 or math.abs(along)>(terrain.length or 1.6)/2 then
                if terrain.lower then return y-.7 end
                return nil
            end
            return y
        end
    end
    local function long_entry(terrain,attach_spawn)
        local f=entry_fixture(check,{gentle=true,long_platform=true})
        f.heading=terrain.heading or 0;f.overlay=false
        f.long_ground=strip_ground(terrain)
        if attach_spawn~=false then
            function f.on_mount()
                f.spawn=spawn_fixture(f.grade,{long_platform=true,ground=f.long_ground})
                local accepted,why=f.spawn.owner:set_playable_grade(f.grade)
                check(accepted,"actual Spawn consumes the actual Entry packet: "..tostring(why))
                f.spawn_status=f.spawn.drive()
                return f.spawn_status.phase=="spawned"
            end
        end
        return f
    end
    local function long_request(f)
        check(f.entry:mount(),"one explicit current-position long-platform mount intent")
        f.await_mount()
    end
    local long_reference
    long_case("actual Entry and Spawn retain measured long-strip support across headings and banks",function()
        for _,terrain in ipairs({
            {b=0,c=0},{b=0,c=0,lower=true},
            {b=0,c=math.tan(math.rad(25))},
            {b=math.tan(math.rad(25)),c=0,heading=math.pi/2},
            {b=math.tan(math.rad(30)),c=0,width=.40},
            {b=.15,c=.20,heading=math.pi/3,width=.40},
        })do
            local f=long_entry(terrain);long_request(f)
            check(f.mounts==1 and f.spawn~=nil and f.spawn_status.phase=="spawned" and f.spawn.creates==1,
                "flat clear/lower edges, along banks and wider side/compound banks reach exactly one actual create")
            check(f.probes==175 and f.probe_peak<=32,"actual Entry retains16floor144clearance15closing queries and the32-ray tick cap")
            check(f.grade.policy=="measured_plane_grade_v1" and f.grade.surface==LongSurface.PLAYABLE_SURFACE_POLICY,
                "the grade policy stays distinct from version3 support")
            check(table.isfrozen(f.grade) and table.isfrozen(f.grade.support)
                and f.grade.support.version==3 and #f.grade.support.floor==16 and #f.grade.support.closing==5
                and f.grade.support.clearance_count==144,"actual Entry supplies immutable complete version3 evidence")
            local placed=f.spawn_status
            check(f.spawn.rays==7 and placed.grade.policy=="long_platform_support_v3" and placed.grade.queries==7
                and placed.grade.native_collision_contact==false,"actual wheel support retains seven measurements and truthful receipt scope")
            check(placed.grade.support.known_floor_queries==16 and placed.grade.support.required_hits==6
                and placed.grade.support.closing_queries==15 and placed.grade.support.clearance_count==144,
                "the consumer receipt preserves the measured support and clearance counts")
            for _,gap in ipairs(placed.grade.clearances)do check(gap>=0 and gap<=.04,"both final wheel gaps remain bounded")end
            local root=M.sub({f.spawn.definition.position.x,f.spawn.definition.position.y,f.spawn.definition.position.z},
                M.turn(f.spawn.definition.rotation,G.com))
            check(math.abs(root[1])<1e-6 and math.abs(root[3])<1e-6,"placement never moves the bike sideways or forward to find support")
            if not long_reference then long_reference=f.grade end
            local rays=f.spawn.rays;f.spawn.owner:update(16)
            check(f.spawn.rays==rays,"accepted support is not queried again after creation")
            f.spawn.owner:stop("constructed long-platform cleanup")
            check(f.spawn.releases==1 and f.spawn.removes==8,"new support policy retains actual body and visual cleanup")
        end
    end)
    long_case("actual Entry refuses incomplete unknown changing and cancelled long-platform surveys",function()
        for _,fault in ipairs({"required_clear","optional_unknown","missing_fraction","inconsistent_fraction",
            "extra_raw_field","obstacle_unknown","closing_clear","cancel"})do
            local f=long_entry({})
            function f.long_packet(packet,from,to,index)
                if index==1 then
                    if fault=="required_clear"then return {status="clear"}end
                    if fault=="missing_fraction"or fault=="inconsistent_fraction"then
                        check(packet.status=="hit" and type(packet.fraction)=="number","fraction faults amend an actual required hit")
                        if fault=="missing_fraction"then packet.fraction=nil else packet.fraction+=.1 end
                    end
                end
                if index==2 then
                    if fault=="optional_unknown"then return {status="unavailable"}end
                    if fault=="extra_raw_field"then packet.guessed=true end
                end
                if index==17 and fault=="obstacle_unknown"then return {status="unavailable"}end
                if index==46 and fault=="closing_clear"then return {status="clear"}end
                return packet
            end
            if fault=="cancel"then function f.on_probe()if f.probes==46 then f.entry:cancel()end end end
            check(f.entry:mount(),"negative fixture begins with one explicit intent")
            f.tick(200)
            check(f.mounts==0 and f.grade==nil and f.spawn==nil,"unsafe observation stops before any lifecycle mount or native create: "..fault)
            check(f.probe_peak<=32,"a refused observation never expands the query budget")
            -- A closing check that reads the ground off its floor is the spot, not a fault: since t53 (2026-11-15) the
            -- next Mount surveys again, and nothing is stopped because nothing was started.
            if fault=="closing_clear" then
                check(f.entry:status().phase=="preflight_refused" and f.stops==0,
                    "a changed closing check waits for the next Mount: "..f.entry:status().phase)
            end
        end
    end)
    long_case("actual Entry retries a measured raised optional edge without charging another mount",function()
        local f=long_entry({})
        function f.long_packet(packet,from,to,index)
            if index==2 then
                check(packet.status=="clear","fixture replaces a genuinely optional off-strip ray")
                local at=vector.create(from.x,.31,from.z)
                return {status="hit",position=at,fraction=(from.y-at.y)/(from.y-to.y)}
            end
            return packet
        end
        check(f.entry:mount(),"one explicit intent starts the raised-edge survey")
        f.tick(200)
        local refused=f.entry:status()
        check(refused.phase=="preflight_refused" and refused.preflight_retry_available and refused.terrain_refusal_count==1,
            "a validated raised optional edge returns to terrain retry")
        check(f.mounts==0 and f.spawn==nil and f.grade==nil and not refused.mount_requested
            and not refused.bike_authority and not refused.cleanup_pending and not refused.cleanup_unknown,
            "raised terrain requests no lifecycle mount, native allocation or ownership")
        check(f.stops==0 and f.toggles==0 and refused.attempts_used==1,
            "the original intent remains reserved without a stop, toggle or extra charged attempt")
        local blocked=long_entry({});blocked.long_packet=f.long_packet
        function blocked.on_probe()
            if blocked.probes==16 then blocked.latest.bike_authority=true end
        end
        check(blocked.entry:mount(),"ownership counterexample starts before the last floor callback")
        blocked.tick(200)
        check(blocked.entry:status().phase=="blocked" and not blocked.entry:status().preflight_retry_available
            and blocked.mounts==0 and blocked.spawn==nil,
            "the raised-edge marker cannot bypass a fresh preflight ownership refusal")
        local clean_strip=strip_ground({})
        f.position=vector.create(3,.5,0);f.long_packet=nil
        function f.long_ground(x,z)return clean_strip(x-3,z)end
        function f.on_mount()
            f.spawn=spawn_fixture(f.grade,{long_platform=true,ground=f.long_ground})
            f.spawn.actor.position=f.position
            check(f.spawn.owner:set_playable_grade(f.grade),"retry hands actual fresh Entry evidence to actual Spawn")
            f.spawn_status=f.spawn.drive()
            return f.spawn_status.phase=="spawned"
        end
        check(f.entry:mount(),"a new explicit Mount at the moved clear spot is accepted")
        f.await_mount()
        local retried=f.entry:status()
        check(f.mounts==1 and f.spawn_status.phase=="spawned" and f.spawn.creates==1 and f.spawn.rays==7,
            "only the successful fresh survey reaches one actual Spawn allocation")
        check(retried.attempts_used==refused.attempts_used and retried.terrain_refusal_count==1,
            "terrain retry reuses the same reserved intent and retains its refusal history")
        check(f.grade.origin[1]==3 and f.probes==16+175 and f.probe_peak<=32,
            "the retry surveys the moved origin rather than replaying prior evidence")
        f.spawn.owner:stop("constructed raised-terrain retry cleanup")
    end)
    long_case("actual Spawn requires strict version3 support without a legacy fallback",function()
        local bad_packets={
            {"missing support",function(p)p.support=nil end},
            {"wrong version",function(p)p.support.version=2 end},
            {"missing clearance",function(p)p.support.clearance_count=nil end},
            {"short clearance",function(p)p.support.clearance_count=143 end},
            {"missing floor",function(p)p.support.floor[16]=nil end},
            {"missing closing",function(p)p.support.closing[5]=nil end},
            {"unknown support field",function(p)p.support.guessed=true end},
            {"unknown row field",function(p)p.support.floor[2].guessed=true end},
            {"unavailable optional observation",function(p)p.support.floor[2].status="unavailable"end},
            {"tampered fraction",function(p)p.support.floor[13].fraction+=.1 end},
            {"tampered position",function(p)p.support.floor[13].position[1]+=.05 end},
            {"duplicated closing",function(p)p.support.closing[2]=copy(p.support.closing[1])end},
            {"nested row metatable",function(p)setmetatable(p.support.floor[1],{})end},
            {"support metatable",function(p)setmetatable(p.support,{})end},
            {"nonsequential floor key",function(p)p.support.floor.extra=true end},
            {"origin extra field",function(p)p.origin.extra=true end},
            {"origin metatable",function(p)setmetatable(p.origin,{})end},
            {"origin hole",function(p)p.origin={[1]=0,[3]=0}end},
            {"actor extra field",function(p)p.actor_position.extra=true end},
            {"actor metatable",function(p)setmetatable(p.actor_position,{})end},
            {"actor hole",function(p)p.actor_position={[1]=0,[3]=0}end},
            {"different grade policy",function(p)p.policy="long_platform_support_v3"end},
            {"unknown surface",function(p)p.surface="long_platform_support_v4"end},
            {"unknown grade field",function(p)p.guessed=true end},
            {"support on legacy packet",function(p)p.surface=Surface.PLAYABLE_SURFACE_POLICY end},
        }
        for _,bad in ipairs(bad_packets)do
            local packet=copy(long_reference);bad[2](packet)
            local denied=spawn_fixture(packet,{long_platform=true})
            check(not denied.owner:set_playable_grade(packet),"strict consumer refuses "..bad[1])
            denied.owner:update(16)
            check(denied.rays==0 and denied.creates==0,"malformed v3 evidence never falls back to a floor-only placement")
        end
        local legacy=copy(long_reference);legacy.surface=Surface.PLAYABLE_SURFACE_POLICY;legacy.support=nil;legacy.guessed=true
        local denied=spawn_fixture(legacy)
        check(not denied.owner:set_playable_grade(legacy),"legacy packets still refuse their own unknown fields")
    end)
    long_case("actual Spawn freezes its accepted snapshot and never replays failed wheel transactions",function()
        local packet=copy(long_reference)
        local accepted=spawn_fixture(packet,{long_platform=true,ground=function()return 0 end})
        check(accepted.owner:set_playable_grade(packet),"mutable caller input is admitted only after strict validation")
        check(accepted.owner.grade~=packet and table.isfrozen(accepted.owner.grade)
            and accepted.owner.grade.support~=packet.support and table.isfrozen(accepted.owner.grade.support.floor[1].position),
            "consumer keeps a detached deeply frozen support snapshot")
        packet.origin[1]=77;packet.actor_position[1]=77;packet.b=99;packet.support.floor[1].status="unavailable"
        check(accepted.drive().phase=="spawned" and accepted.rays==7 and accepted.creates==1,
            "caller mutations cannot rewrite admitted geometry or support")
        accepted.owner:stop("constructed immutable-snapshot cleanup")
        for _,options in ipairs({{missing_at=2},{missing_at=7},{cancel_at=4},{expire_during_status=true},
            {ground=function(_,z)return z>0 and 1 or 0 end}})do
            options.long_platform=true
            local denied=spawn_fixture(long_reference,options)
            check(denied.owner:set_playable_grade(long_reference),"negative wheel case starts with exact accepted survey evidence")
            local stopped=denied.drive()
            check(stopped.phase=="closed" and denied.creates==0 and denied.rays<=7,
                "missing2/missing7/cancel/expiry/excessive step stops before allocation")
            if options.missing_at then check(denied.rays==options.missing_at,"the missing measurement terminates its actual bounded pass")end
            local rays=denied.rays;denied.owner:update(16)
            check(denied.rays==rays and not denied.owner:retry_after_clock_warmup(),"failed version3 wheel observations are consumed without replay")
        end
    end)
    long_case("actual tilted wheel can refuse a narrow sidebank that passed its support survey",function()
        local f=long_entry({b=math.tan(math.rad(30)),width=.25});long_request(f)
        check(f.mounts==1 and f.grade~=nil and f.grade.support.version==3,"the measured six-point sidebank preflight genuinely passes")
        check(f.probes==175 and f.spawn~=nil and f.spawn_status.phase=="closed" and f.spawn.creates==0,
            "actual wheel placement still refuses instead of treating survey points as wheel contact")
        check(f.spawn.rays>=2 and f.spawn.rays<=7 and math.abs(f.spawn.long_queries[2].x)>.125,
            "the rotated hub reaches the unsupported side beyond the .25m strip")
        check(f.spawn.long_queries[1].x==0 and f.spawn.long_queries[1].z==0
            and f.spawn_status.detail:find("No ground under both wheels",1,true),
            "a missing wheel is reported without relocating the actor or bike to rescue the mount")
    end)
    long_case("actual tilted geometry remains inside the surveyed radius despite allowed actor drift",function()
        local b=math.tan(math.rad(34.5))
        local f=long_entry({b=b,width=10,length=10});long_request(f)
        check(f.spawn_status.phase=="spawned" and f.spawn.rays==7 and f.spawn.creates==1,
            "the original broad measured bank admits the real unchanged geometry without drift")
        f.spawn.owner:stop("constructed broad-bank cleanup")
        local drift=spawn_fixture(f.grade,{long_platform=true,ground=function(x)return b*x end})
        check(drift.owner:set_playable_grade(f.grade),"same broad-bank evidence admits the consumer before actor drift")
        drift.actor.position=vector.create(-.25,.5,0)
        local stopped=drift.drive()
        check(stopped.phase=="closed" and drift.rays==7 and drift.creates==0,
            "actual seven wheel hits cannot waive the rotated frame/rider envelope relative to the survey origin")
        check(stopped.detail:find("checked mounting area",1,true) and drift.long_queries[1].x==-.25,
            "allowed25cm drift plus actual head-capsule tilt refuses at the checked-area boundary without new geometry")
    end)
    return {cases=7+collide_cases+parked_slope_cases+parked_persistence_cases+long_platform_cases,assertions=assertions,constructed=true,native_qualified=false}
end
return table.freeze(Tests)
