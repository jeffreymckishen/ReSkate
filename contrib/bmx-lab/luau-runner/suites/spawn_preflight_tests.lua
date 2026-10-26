-- Takes the place of the spawn preflight in the Host test
-- bmx_lua_spawn_uses_owned_chassis_and_measured_part_placement (Extension/Plugins/Test/plugin_tests.cpp,
-- 8045-8350 at cb1c246): bike_spawn.lua gets fake_host's reskate-shaped services with the test's
-- constructed meshes, skater and focus, and is ticked every 16.7 ms as the Host ticked it. On every tick
-- it may look up at most one exact mesh's bounds and may never enumerate blueprints. The seven bounded
-- preflight scenarios are repeated, and the five of the Host's thirteen spawn scenarios that end with no
-- owned body: a missing fork, a rear wheel of the wrong size, a part whose placement is refused, a
-- partial creation refusal and a second readiness refusal. None may create a body or reach any API but
-- focus, the skater, mesh bounds, entities and body creation. Each creation call goes through
-- fake_host's copy of the Host's definition checks first, so the Lua's definition is one the API would
-- pass to the game. Scenario 11 clears its refusal before the explicit retry, as the Host did, so a
-- retry the Lua wrongly allowed would create a body. The other eight are in spawn_body_tests.
local Spawn=require("./bike_spawn")
local G=require("./bike_geometry")
local FakeHost=require("./fake_host")
local suite={}

local TICK_MS=16.7
local SPAWN_CALLS={"input.focus","skater.get","entities.bounds","entities.set","entities.status","entities.remove",
    "world.physics.create"}
local PERMISSIONS={"console","world.entities","world.physics","skater.read","input"}

function suite.run()
    local cases,assertions=0,0
    local function check(value,why) assertions+=1 assert(value,why) end
    check(G.blueprints[1]=="reskate/bmx/frame" and G.blueprints[8]=="reskate/bmx/right_pedal" and #G.blueprints==8,
        "the eight blueprints are the Host test's, frame first and right pedal last")
    local frame,radius=G.blueprints[1],G.wheel_radius
    -- The Host test's assets(): every part loaded, a skater at (1, 2, 3) facing .3 rad, gameplay focused.
    local function new_host()
        local host=FakeHost.new({permissions=PERMISSIONS})
        host.forbid_blueprint_enumeration=true
        host.skater={position={1,2,3},heading=0.30000001192092896,speed=0,vertical=0,airborne=false,air_time=0}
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
    local function no_driving(host)
        local outside=host:calls_outside(SPAWN_CALLS)
        check(#outside==0,"spawn must never drive the rider, input, contacts or body: "..table.concat(outside,", "))
        check(host.game.body_creates==0,"no scenario here creates a body")
        -- bike_spawn catches a raise from create, so a definition the API refused would only show later.
        check((host.calls["world.physics.create"] or 0)==host.game.body_create_calls,
            "every body definition the Lua sent passed the API's checks and reached the game")
    end

    -- The bike-spawn-case scenarios that need no owned body (1, 2, 3, 11 and 12 of 0-12).
    for _,scenario in {1,2,3,11,12} do
        local why="bike-spawn-case-"..scenario..": "
        local host=new_host()
        if scenario==1 then host.entity_boxes["reskate/bmx/fork"]=nil end
        if scenario==2 then host.entity_boxes["reskate/bmx/rear_wheel"]={{-.2,-.34,-.34},{.2,.34,.34}} end
        if scenario==3 then host.entity_fail_id=3 end
        if scenario==11 then host.body_create_refusal="partial native body creation retained in quarantine; allocation retry prohibited" end
        if scenario==12 then host.body_create_refusal="waiting for a fresh qualified 60 Hz physics step" end
        local bike=Spawn.new(host.services)
        bounded_ticks(host,bike,3)
        check(host.game.body_create_calls==0 and host:entity_count()==0,why.."startup must not spawn")
        check(bike:request()==true,why.."the explicit request reaches the actual Lua")
        if scenario==1 then
            bounded_ticks(host,bike,303)
            check(bike:status().phase=="closed" and host.game.body_create_calls==0 and host:entity_count()==0,
                why.."missing asset times out without allocation")
        elseif scenario==2 or scenario==3 then
            bounded_ticks(host,bike,9)
            check(bike:status().phase=="closed" and host.game.body_create_calls==0 and host:entity_count()==0,
                why.."mismatched mesh or prefix setter failure cleans requested visuals without body retry")
            bounded_ticks(host,bike,10)
            check(host.game.body_create_calls==0,why.."no hidden body creation retry")
        else
            bounded_ticks(host,bike,9)
            local warmup=scenario~=11
            check(bike:status().phase==(warmup and "clock_prepared" or "cleanup_unknown") and host:entity_count()==0,
                why.."only exact preallocation readiness refusal makes a separate retry available")
            bounded_ticks(host,bike,10)
            check(bike:status().creation_attempts==1,why.."readiness does not silently retry")
            -- As the Host did for scenarios 10 and 11 (plugin_tests.cpp:8162 at cb1c246), the refusal is
            -- cleared before the retry, so a wrong retry in scenario 11 would create a body.
            if scenario==11 then host.body_create_refusal="" end
            check(bike:retry_after_clock_warmup()==warmup,why.."the explicit readiness retry is offered only after a readiness refusal")
            bounded_ticks(host,bike,9)
            local state=bike:status()
            if scenario==11 then
                check(state.phase=="cleanup_unknown" and state.creation_attempts==1 and host.game.body_creates==0
                    and host.game.body_create_calls==1,why.."partial/unknown create can never enter readiness retry")
            else
                check(state.phase=="closed" and state.creation_attempts==2 and host.game.body_create_calls==2,
                    why.."second exact readiness refusal closes the bounded trial")
                check(bike:retry_after_clock_warmup()==false,why.."third retry refused")
                bounded_ticks(host,bike,2)
                check(bike:status().creation_attempts==2,why.."only one explicit readiness retry allowed")
            end
        end
        no_driving(host)
        cases+=1
    end

    -- The seven bike-spawn-bounded-preflight scenarios.
    for scenario=0,6 do
        local why="bike-spawn-bounded-preflight-"..scenario..": "
        local host=new_host()
        if scenario==0 then host.entity_boxes[frame]={{1,0,0},{0,1,1}} end
        if scenario==1 then host.entity_boxes[frame]={{0,0,0},{0,0,0}} end
        if scenario==2 then host.entity_boxes[frame]={{math.huge,0,0},{1,1,1}} end
        if scenario==3 then host.entity_boxes[G.blueprints[8]]=nil end
        if scenario==4 then host.entity_boxes[frame]=nil end
        if scenario==5 then host.body_create_refusal="waiting for a fresh qualified 60 Hz physics step" end
        local bike=Spawn.new(host.services)
        check(bike:request()==true,why.."bounded preflight Arm")
        if scenario<=2 then
            bounded_ticks(host,bike,1)
            check(bike:status().phase=="closed" and host.game.bounds_lookups==1 and host.game.body_create_calls==0
                and host:entity_count()==0,why.."malformed non-wheel bounds refuse before visuals/body")
        elseif scenario==3 then
            bounded_ticks(host,bike,303)
            check(bike:status().phase=="closed" and host.game.body_create_calls==0 and host:entity_count()==0,
                why.."last missing part shares the one total preflight deadline")
            for part=1,7 do
                local queried=0
                for _,name in host.bounds_names do if name==G.blueprints[part] then queried+=1 end end
                check(queried==1,why.."qualified earlier part "..part.." is not repeatedly queried")
            end
        elseif scenario==4 then
            bounded_ticks(host,bike,295)
            host.entity_boxes[frame]={{-.2,-radius,-radius},{.2,radius,radius}}
            bounded_ticks(host,bike,10)
            check(bike:status().phase=="closed" and host.game.body_create_calls==0 and host:entity_count()==0,
                why.."late first mesh cannot reset or extend the five-second deadline for remaining parts")
        elseif scenario==5 then
            bounded_ticks(host,bike,9)
            check(bike:status().phase=="clock_prepared" and host.game.bounds_lookups==8,
                why.."first preallocation refusal completed eight exact part probes")
            host.body_create_refusal="" host.entity_boxes[frame]=nil
            check(bike:retry_after_clock_warmup()==true,why.."separate explicit readiness retry")
            bounded_ticks(host,bike,303)
            local state=bike:status()
            check(state.phase=="closed" and state.creation_attempts==1 and host.game.body_create_calls==1
                and host:entity_count()==0 and host.bounds_names[9]==frame,
                why.."explicit retry must requalify from first mesh and cannot reuse the prior preflight")
        else
            bounded_ticks(host,bike,4)
            local probes=host.game.bounds_lookups
            host.focus.focused=false
            bounded_ticks(host,bike,1)
            check(bike:status().phase=="closed" and host.game.bounds_lookups==probes and host.game.body_create_calls==0
                and host:entity_count()==0,why.."focus loss stops a partial preflight before another lookup")
        end
        no_driving(host)
        cases+=1
    end
    return {cases=cases,assertions=assertions,native_actions=0}
end

return suite
