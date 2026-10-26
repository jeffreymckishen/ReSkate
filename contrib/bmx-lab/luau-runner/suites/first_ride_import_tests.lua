-- Takes the place of the Host test bmx_lua_first_ride_imports_stay_inert
-- (Extension/Plugins/Test/plugin_tests.cpp:4821-4828, bmx_first_ride_import_test.inc and
-- fixtures/bmx_first_ride_import.lua at cb1c246). The runner stages the six modules that test packaged.
-- They load cold, in the order its loader took them one tick apiece; then two Sources, two Mappings and
-- two RideInputs are built and every status assertion of that fixture is repeated. Their input API has
-- the ten lease and capture functions and counts every read and call. It runs twice: answering as the
-- Host's negative backend did (unavailable), and refusing as the Host does without input.lease and
-- input.capture. Either way construction must neither read nor call it.
local suite={}

local METHODS={"lease","lease_read","lease_renew","lease_release","lease_state","lease_acknowledge",
    "lease_capture","lease_capture_state","lease_release_capture","lease_acknowledge_capture"}

function suite.run()
    local cases,assertions=0,0
    local function check(value,why) assertions+=1 assert(value,why) end
    local loaded={}
    for _,path in {"./lease_identity","./catalog","./input","./lease_source","./ride_input_mapping","./ride_input"} do
        loaded[path]=require(path)
    end
    local Identity,Source=loaded["./lease_identity"],loaded["./lease_source"]
    local Mapping,RideInput=loaded["./ride_input_mapping"],loaded["./ride_input"]
    check(table.isfrozen(Identity) and table.isfrozen(Source) and table.isfrozen(RideInput),"the identity, Source and RideInput modules are frozen")
    cases+=1

    local function protected_instance(object)
        check(table.isfrozen(object) and getmetatable(object)=="locked","an instance is frozen behind a locked metatable")
        check(next(object)==nil,"Source/RideInput own state stays outside the instance table")
        check(not pcall(function() rawset(object,"fixture_mutation",true) end),"an instance refuses rawset")
        check(not pcall(function() setmetatable(object,{}) end),"an instance refuses a new metatable")
    end
    for _,variant in {"unavailable","denied"} do
        local reads,calls=0,0
        local functions={}
        for _,name in METHODS do
            functions[name]=function()
                calls+=1
                if variant=="denied" then
                    local permission=string.find(name,"capture",1,true) and "input.capture" or "input.lease"
                    error(string.format('reskate.input.%s needs the "%s" permission in reskate-plugin.json',name,permission),0)
                end
                return nil,"unavailable"
            end
        end
        local input_api=setmetatable({},{__index=function(_,name) reads+=1 return functions[name] end,
            __newindex=function() error("the input API is read only",2) end})
        for _,name in METHODS do check(type(functions[name])=="function","the input API offers "..name) end

        local source=Source.new(input_api)
        local mapping=Mapping.new({})
        local ride=RideInput.new(source,mapping,nil)
        local other_source=Source.new(input_api)
        local other_mapping=Mapping.new({})
        local other_ride=RideInput.new(other_source,other_mapping,nil)
        check(source~=other_source and mapping~=other_mapping and ride~=other_ride,"each construction is a new object")
        for _,object in {source,other_source,ride,other_ride} do protected_instance(object) end
        for _,object in {source,other_source} do
            local status=object:status()
            check(table.isfrozen(status),"Source status is frozen")
            check(status.phase=="idle" and status.input_ok==false and status.new_observation==false,"Source starts idle with no input")
            check(status.generation==0 and status.lease_handle==nil and status.sample==nil,"Source starts with no lease and no sample")
            check(status.lease_state==nil and status.capture_state==nil,"Source starts with no lease or capture state")
            check(status.cleanup_pending==false and status.cleanup_unknown==false,"Source starts with no cleanup duty")
        end
        for _,object in {mapping,other_mapping} do
            -- Mapping deliberately has an ordinary mutable instance and status; nothing frozen is claimed.
            local status=object:status()
            check(status.valid==false and status.active==false and status.issue=="not_primed","Mapping starts unprimed")
            check(status.source==nil and status.pending_hop==nil and status.hop_counter==0,"Mapping starts with no source or hop")
            check(status.exhausted==false and status.uncertain==nil,"Mapping starts with nothing exhausted or uncertain")
        end
        for _,object in {ride,other_ride} do
            local status=object:status()
            check(table.isfrozen(status),"RideInput status is frozen")
            check(status.phase=="idle" and status.submit_forces==false and status.force_controls==nil,"RideInput starts idle and submits no force")
            check(status.force_stop_required==false and status.cleanup_unknown==false and status.unloaded==false,"RideInput starts with no duty")
            check(status.physics_epoch==nil and status.body==nil and status.session==nil,"RideInput starts with no epoch, body or session")
            check(status.owner_record==nil and status.owner_facts==nil and status.source_frame==nil,"RideInput starts with no owner or frame")
            check(status.stop_request==nil and status.stop_outcome==nil,"RideInput starts with no stop")
            check(table.isfrozen(status.lifecycle_token) and table.isfrozen(status.permit_token),"RideInput tokens are frozen")
        end
        check(calls==0 and reads==0,"construction and status neither read nor call the "..variant.." input API")
        cases+=1
    end
    return {cases=cases,assertions=assertions,native_actions=0}
end

return suite
