-- The public physics API returns a plain row with eight fields, plus a
-- measured successor only after an applied command reaches a later step.
local Ride = require("./ride_runtime")
local Forces = require("./forces")
local Contact = require("./contact_runtime")
local Tests = {}

local function fixture()
    local sequence = "9007199254741005"
    local function sample(n)
        return {epoch=newproxy(),serial=tostring(100+n),seconds=Forces.native_seconds,
            time=1+n*Forces.native_seconds,mass=106,inertia=vector.create(26,32,10),
            position=vector.create(0,.9,-.05),velocity=vector.zero,angular_velocity=vector.zero,rotation={0,0,0,1}}
    end
    local f = {acks=0,row={sequence=sequence,requested_serial="100",produced_serial="0",
        outcome="queued",force_attempted=false,torque_attempted=false,retained=false,quarantined=false}}
    local api = {}
    function api.probe_batch(epoch,rays,options)
        local hits = {}
        for i=1,#rays do hits[i]={status="clear"} end
        return {status="available",epoch=epoch,native_casts=#rays,budget_exhausted=false,
            owned_bodies_excluded=true,local_actor_excluded=false,requested_query_preset=options.query_preset,
            named_actor_categories_absent=true,rays=hits}
    end
    function api.submit() return true,nil,sequence end
    function api.receipt(which)
        assert(which==sequence)
        return table.clone(f.row)
    end
    function api.acknowledge(which)
        assert(which==sequence)
        f.acks+=1
        return true
    end
    function f.applied(step)
        f.row.outcome="applied"
        f.row.produced_serial="101"
        f.row.force_attempted=true
        f.row.torque_attempted=true
        f.row.successor=step and sample(step)
    end
    f.ride=Ride.new(api,{contact=Contact},{body_handle=newproxy(),incarnation=newproxy()})
    local source={input_ok=true,phase="capturing",generation=1,lease_handle=newproxy(),
        sample={user=0,sequence="7",source_epoch="8",context_generation="9",observation_serial="500",observed_ms="1000",
            packet=1,pad={left_x=0,left_y=0,right_x=0,right_y=0,left_trigger=0,right_trigger=0,playstation=false,
                buttons={a=false,b=false,right_stick=false,lb=false,rb=false}}}}
    local state=f.ride:observe(source,sample(0),{now_ms=1,focused=true,menu_open=false,loaded=true})
    assert(state.pending_sequence==sequence,state.issue)
    return f
end

function Tests.run()
    local assertions=0
    local function check(value,why) assertions+=1;assert(value,why) end
    local f=fixture()
    local state=f.ride:drain()
    check(state.pending_count==1 and not state.unknown and f.acks==0,"queued command cannot be acknowledged")
    f.applied()
    f.ride:stop("dismount")
    state=f.ride:drain()
    check(state.force_pending and not state.unknown and f.acks==0,"dismount still waits for a measured successor")
    f.applied(2)
    state=f.ride:drain()
    check(not state.force_pending and not state.unknown and state.acknowledged==1 and f.acks==1,"stock measured application drains")
    f.ride:drain()
    check(f.acks==1,"no replay of native acknowledgements")

    f=fixture()
    f.applied(1)
    state=f.ride:drain()
    check(state.stop_requested and state.unknown and f.acks==0,"the producer's own epoch is not a successor")

    f=fixture()
    f.applied()
    f.row.retained=true
    state=f.ride:drain()
    check(state.stop_requested and state.force_pending and f.acks==0,"retention does not invent a successor")

    f=fixture()
    f.applied()
    f.row.retained=true
    f.row.cleanup_disposition="parked_without_successor"
    state=f.ride:drain()
    check(state.stop_requested and state.unknown and f.acks==0,"no private parking shortcut")

    f=fixture()
    f.applied(2)
    f.row.sequence="9007199254741004"
    state=f.ride:drain()
    check(state.stop_requested and state.unknown and f.acks==0,"sequence stays exact beyond integer double precision")

    f=fixture()
    f.row.outcome="expired"
    state=f.ride:drain()
    check(state.stop_requested and not state.force_pending and f.acks==1,"expired command is retired without an applied successor")
    return {cases=6,assertions=assertions}
end

return Tests
