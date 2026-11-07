local Fixture=require("./two_cycle_fixture")
local BuildCore=require("./core_session_renewable_fixture")
local Tests={}
function Tests.run()
    local n=0
    local function check(v,why) n+=1;assert(v,why) end
    local f=Fixture.new(check,{session_renewable=true})
    check(Fixture.Core.experimental_two_cycle_owner()==nil,"another experimental manager cannot reset VM ownership")
    local legacy=Fixture.Core.new(f.R,{qualification_only=true})
    check(not legacy:request_mount(f.user),"a legacy Core cannot bypass the consumed VM attempt")
    local old_stop=f.T.stop_at
    check(not f.owner:can_archive_onfoot(),"a board state is not a direct on-foot observation")
    f.stock=504
    local pulse_count=f.pulse_number
    check(f.owner:archive_onfoot(),"clean later owner can archive an observed on-foot start")
    local observed=f.records.bmx_bike_cycle_observed_onfoot_v1
    check(observed.successor_admission.kind=="observed_onfoot" and observed.successor_admission.state==504
        and observed.successor_admission.level=="constructed" and observed.successor_admission.equipment_transition_claimed==false,
        "the archive describes fresh504 observation without claiming a new equipment transition")
    check(observed.equipment.expected_state==100 and f.pulse_number==pulse_count,
        "prior real100 equipment history is preserved and no board roundtrip is requested")
    local ready,proof=f.owner:ready()
    check(ready and proof=="observed_onfoot" and not f.T.session_retired,"observed proof is distinct and does not retire early")
    f.T.completed_ack=false;check(not f.owner:ready(),"on-foot observation cannot bypass prior Follow ACK")
    f.T.completed_ack=true
    f.on_store=function(key)if key=="bmx_bike_cycle_observed_onfoot_v1" then f.stock=100 end end
    check(not f.owner:archive_onfoot() and not f.T.session_retired,"a rider changed by an archive callback cannot retire the old owner")
    f.on_store=nil;f.stock=504
    check(f.owner:archive_onfoot(),"a new explicit clean on-foot preparation can be observed again")
    f.stock=100
    f.prepare_504()
    local tests={
        {"Source pending",function(t)t.source_armed=true;t.source_record={cleanup_pending=true}end},
        {"Follow unACKed",function(t)t.acknowledged=false end},
        {"Follow incomplete",function(t)t.completed_ack=false end},
        {"pose not released",function(t)t.pose_status={state="off",stopped=true,nil_accepted=false}end},
        {"board restore unknown",function(t)t.board_status={state="restore_unknown",clear_result="raised"}end},
        {"park absent",function(t)local x=Fixture.copy(t.terminal);x.park_observed=false;t.terminal=x end},
        {"unmatched revision",function(t)local x=Fixture.copy(t.terminal);x.returned_revision="8";t.terminal=x end},
        {"pending final",function(t)local x=Fixture.copy(t.terminal);x.pending={1};t.terminal=x end},
        {"clock unknown",function(t)t.clock_unknown=true end},
        {"marker unknown",function(t)t.marker_unknown=true end},
    }
    -- Each check changes exactly one PRIVATE constructed proof, restores it,
    -- and calls only the non-consuming readiness query. Public Entry failure
    -- tests separately require irreversible intent consumption.
    for _,spec in tests do
        local before={}
        for k,v in f.T do before[k]=v end
        spec[2](f.T)
        local ok=f.owner:ready()
        -- source_record is diagnostic, not authority: the actual Source below
        -- is already ACKed. This first mutation must not forge a new debt fact.
        if spec[1]=="Source pending" then check(ok,"a forged diagnostic cannot replace actual Source proof")
        else check(not ok,"reject one missing clean conjunct: "..spec[1]) end
        for k in f.T do f.T[k]=nil end
        for k,v in before do f.T[k]=v end
    end
    check(f.owner:ready(),"all actual private clean proofs restored")
    local old_core=f.core
    local next_state=f.second_state()
    local next_core,why=f.owner:successor(f.R,{qualification_only=true},next_state)
    check(next_core~=nil,"exact two-archive private handoff succeeds: "..tostring(why))
    check(f.T.session_retired==true and f.T.stop_at==old_stop,"old session is inert without changing its watchdog")
    check(f.records.bmx_bike_cycle_1_stock100_v1.equipment.expected_state==100,"original Return100 archive retained")
    check(f.records.bmx_bike_cycle_1_onfoot504_v1.equipment.expected_state==504,"distinct post504 archive retained")
    check(f.records.bmx_bike_cycle_1_onfoot504_v1.equipment.attempt>
        f.records.bmx_bike_cycle_1_stock100_v1.equipment.attempt,"old100 ACK cannot credit the newer504 target")
    check(f.records.bmx_bike_cycle_1_stock100_v1.terminal_receipt.native_retirement_known==false,
        "archive never promotes native retirement")
    for _,key in {"bmx_bike_cycle_1_stock100_v1","bmx_bike_cycle_1_onfoot504_v1"} do
        local row=f.records[key]
        check(row.phase=="done" and row.bike_cleanup_complete and row.bike_authority==false
            and row.cleanup_pending==false and row.cleanup_unknown==false and row.stock_toggle_blocked==false,
            "actual archived row retains all clean conjuncts without busy contamination")
        check(row.native_retirement_known==false,"experimental top-level history explicitly retains unknown native retirement")
    end
    check(f.records.bmx_bike_lifecycle_v1.experimental_session==2,"successor active marker is accepted before actuation")
    local calls,saves=#f.calls,#f.saves
    old_core:step(16);old_core:request_stop("late old callback");old_core:unload()
    check(#f.calls==calls and #f.saves==saves,"old callback/step/unload cannot issue any SDK call or ledger write")
    check(f.owner:successor(f.R,{qualification_only=true},f.second_state())==nil,"third Core is denied before construction")
    check(next_core:prepare_backend(),"fresh Core binds fresh Source/Spawn/pose owners")
    check(next_core:request_mount(f.user),"second private Core consumes a distinct original mount attempt")
    check(not next_core:request_mount(f.user),"the second Core cannot request a second allocation itself")
    for _=1,42 do f.now+=16;next_core:step(16) end
    check(f.count("lease")==2 and f.handle~=nil,"second Core obtains a NEW selected lease after prior ACK")
    check(next_core:status().experimental_attempt_limit=="entry","the successor leaves the mount limit to the Entry")
    local g=Fixture.new(check,{session_renewable=true,core=BuildCore(require)})
    g.stock=504
    local g_old=g.core
    check(g.owner:archive_onfoot(),"independent renewable VM prepares current504 directly")
    g.T.gear_unknown=true;check(not g.owner:ready(),"direct504 cannot clear unknown equipment ownership")
    g.T.gear_unknown=false
    local next_g=assert(g.owner:successor(g.R,{qualification_only=true,session_renewable=true},g.second_state()))
    check(g.T.session_retired and g.records.bmx_bike_lifecycle_v1.experimental_session==2,
        "observed504 retires the old owner before initializing a distinct successor")
    local direct_row=g.records.bmx_bike_cycle_observed_onfoot_v1
    check(direct_row.successor_admission.equipment_transition_claimed==false and direct_row.equipment.expected_state==100,
        "retirement archive preserves the actual old100 ACK rather than fabricating a504 ACK")
    local g_calls,g_saves=#g.calls,#g.saves
    g_old:step(16);g_old:request_stop("late observed-onfoot callback");g_old:unload()
    check(#g.calls==g_calls and #g.saves==g_saves,"direct-retired callbacks cannot issue SDK operations or overwrite ledgers")
    check(next_g:prepare_backend() and next_g:request_mount(g.user),"successor mounts from actual504 after all old ownership is retired")
    return {cases=2,assertions=n,native_authority=false,constructed=true}
end
return Tests
