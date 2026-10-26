-- Takes the place of the eight spawn scenarios of the Host test
-- bmx_lua_spawn_uses_owned_chassis_and_measured_part_placement (Extension/Plugins/Test/plugin_tests.cpp,
-- the bike-spawn-case loop at 8136-8219 at cb1c246) that create, read, move and release an owned
-- body: 0 and 4-10. bike_spawn.lua gets fake_host's reskate-shaped services with the test's constructed
-- meshes, skater and focus, and is ticked every 16.7 ms as the Host ticked it, and fake_host's owned
-- body answers as FakeGame's did. As in the Host test, a scenario moves the body by changing its sample
-- and reads what the Lua did from its status, the counted calls, the body and the placed parts. The
-- assertions are the Host's, in its order. Where the Host ran a console command, the runner calls what
-- the command called; where the Host unloaded the plugin, the runner calls what the unload handler
-- called and then closes the VM's bodies as Plugin::close does. The other five spawn scenarios and the
-- seven bounded preflight scenarios are in spawn_preflight_tests.
local Spawn=require("./bike_spawn")
local G=require("./bike_geometry")
local FakeHost=require("./fake_host")
local suite={}

local TICK_MS=16.7
local SPAWN_CALLS={"input.focus","skater.get","entities.bounds","entities.set","entities.status","entities.remove",
    "world.physics.create","world.physics.read","world.physics.release"}
local PERMISSIONS={"console","world.entities","world.physics","skater.read","input"}

function suite.run()
    local cases,assertions=0,0
    local function check(value,why) assertions+=1 assert(value,why) end
    local radius=G.wheel_radius
    -- The Host test's assets(): every part loaded, a skater at (1, 2, 3) facing .3 rad, gameplay focused.
    local function new_host()
        local host=FakeHost.new({permissions=PERMISSIONS})
        host.forbid_blueprint_enumeration=true
        host.skater={position={1,2,3},heading=FakeHost.float(.3),speed=0,vertical=0,airborne=false,air_time=0}
        host.focus={focused=true,interface_open=false,gameplay=true}
        for _,name in G.blueprints do host.entity_boxes[name]={{-.2,-radius,-radius},{.2,radius,radius}} end
        return host
    end
    local function bounded_ticks(host,bike,count)
        for _=1,count do
            local before=host.game.bounds_lookups
            host.now+=TICK_MS
            bike:update(TICK_MS)
            check(host.game.bounds_lookups-before<=1,"preflight made more than one exact bounds lookup in a tick")
            check(host.game.blueprint_enumerations==0,"spawn attempted forbidden global asset enumeration")
        end
    end
    -- The Host test's ++serial and time += seconds on FakeGame's body: its next native epoch.
    local function next_epoch(body)
        body.sample.epoch.serial=FakeHost.add_u64(body.sample.epoch.serial,1)
        body.sample.epoch.time+=body.sample.epoch.seconds
    end
    -- The Host test's position[0] += .125f: the body moved along x within the same or a new epoch.
    local function shift_x(body) body.sample.position[1]=FakeHost.float(body.sample.position[1]+FakeHost.float(.125)) end
    local function no_driving(host)
        local outside=host:calls_outside(SPAWN_CALLS)
        check(#outside==0,"spawn diagnostics must never drive the rider, input, contacts or body: "..table.concat(outside,", "))
        -- bike_spawn catches a raise from create, so a definition the API refused would show only as a stopped spawn.
        check((host.calls["world.physics.create"] or 0)==host.game.body_create_calls,
            "every body definition the Lua sent passed the API's checks and reached the game")
    end

    for _,scenario in {0,4,5,6,7,8,9,10} do
        local why="bike-spawn-case-"..scenario..": "
        local host=new_host()
        if scenario==10 then host.body_create_refusal="waiting for a fresh qualified 60 Hz physics step" end
        local bike=Spawn.new(host.services)
        bounded_ticks(host,bike,3)
        check(host.game.body_creates==0 and host:entity_count()==0,why.."startup must not spawn")
        check(bike:request()==true,why.."the explicit request reaches the actual Lua")
        if scenario==10 then
            bounded_ticks(host,bike,9)
            local state=bike:status()
            check(state.phase=="clock_prepared" and host.game.body_creates==0 and host:entity_count()==0,
                why.."only exact preallocation readiness refusal makes a separate retry available")
            bounded_ticks(host,bike,10)
            check(bike:status().creation_attempts==1,why.."readiness does not silently retry")
            host.body_create_refusal=""
            check(bike:retry_after_clock_warmup()==true,why.."explicit readiness retry action")
            bounded_ticks(host,bike,9)
            state=bike:status()
            check(state.phase=="spawned" and state.creation_attempts==2 and host.game.body_creates==1,
                why.."separate explicit request creates after explicit readiness wait")
        else
            bounded_ticks(host,bike,8)
            check(host.game.body_creates==0 and host:entity_count()==8,why.."eight separate exact mesh probes precede chassis allocation")
            bounded_ticks(host,bike,1)
            local state=bike:status()
            check(state.phase=="spawned" and state.visual_updates==1 and host.game.body_creates==1 and host:entity_count()==8,
                why.."one measured chassis spawns after visual readiness")
            local body=host.owned[1]
            check(body.definition.count==8 and body.definition.mass==106,why.."authored bounded combined-body definition reached actual API")
            local frame=table.clone(host.entities[1].matrix)
            if scenario==0 then
                bounded_ticks(host,bike,1)
                check(bike:status().visual_updates==1,why.."same immutable native epoch is not another visual step")
                shift_x(body) next_epoch(body)
                bounded_ticks(host,bike,1)
                state=bike:status()
                check(state.phase=="spawned" and state.visual_updates==2
                    and math.abs(host.entities[1].matrix[13]-frame[13]-FakeHost.float(.125))<FakeHost.float(.00001),
                    why.."actual body read moves all visuals from measured COM")
                bike:stop("explicit test stop")
                state=bike:status()
                check(state.phase=="closed" and state.body_release_accepted==true and state.visual_remove_requested==true
                    and host.game.body_release_calls==1 and body.released and host:entity_count()==0,
                    why.."release acceptance and visual removal requests are separately reported")
                check(bike:request()==false,why.."rearm request consumed")
                bounded_ticks(host,bike,2)
                check(host.game.body_creates==1 and host.game.body_release_calls==1,why.."one shot does not recreate retained allocations")
            elseif scenario==4 then
                host.focus={focused=false,interface_open=false,gameplay=true}
                bounded_ticks(host,bike,1)
                check(bike:status().phase=="closed" and body.released and host:entity_count()==0,why.."focus loss releases and removes")
            elseif scenario==5 then
                shift_x(body)
                bounded_ticks(host,bike,1)
                check(bike:status().phase=="closed" and body.released and host:entity_count()==0,why.."mutable pose in identical epoch is refused")
            elseif scenario==6 then
                body.sample.epoch.serial="9007199254740994" body.sample.epoch.time+=body.sample.epoch.seconds
                bounded_ticks(host,bike,1)
                check(bike:status().serial=="9007199254740994",why.."epoch serial above 2^53 stays exact")
                next_epoch(body)
                bounded_ticks(host,bike,1)
                check(bike:status().serial=="9007199254740995" and bike:status().visual_updates==3,why.."adjacent large serials remain distinct")
            elseif scenario==7 then
                host.body_release_refused=true
                bike:stop("explicit test stop")
                state=bike:status()
                check(state.phase=="cleanup_unknown" and state.body==true and state.cleanup_unknown==true
                    and not body.released and host:entity_count()==0,why.."unknown park retains explicit ownership debt")
                bounded_ticks(host,bike,10)
                bike:stop("explicit test stop")
                check(bike:request()==false,why.."retry remains inert")
                check(host.game.body_release_calls==1 and host.game.body_creates==1,why.."unknown cleanup cannot silently retry or rearm")
            elseif scenario==8 then
                -- The test plugin's unload handler, then the VM's close. The close would release the body
                -- anyway, so the body is checked once before it as well as where the Host checked it.
                bike:stop("unload")
                check(body.released and host.game.body_release_calls==1 and host:entity_count()==0,
                    why.."the unload handler itself releases the body and removes the visuals")
                host:release_all_bodies()
                check(body.released and host.game.body_release_calls==1 and host:entity_count()==0,
                    why.."active unload requests release exactly once before VM cleanup")
            elseif scenario==9 then
                bounded_ticks(host,bike,8)
                check(bike:status().phase=="closed" and body.released,why.."stalled native observation stops before 5 second watchdog")
            end
        end
        no_driving(host)
        cases+=1
    end
    return {cases=cases,assertions=assertions,native_actions=0}
end

return suite
