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
    -- t12 (2026-11-14): a rider run over after a stopped mount pressed Mount lying on the road and was told the bike
    -- was stuck. The on-foot gate reads the rider as they are now, and until then it answered a rider who was only not
    -- standing ready in the same words as an old ride it cannot prove. The two have their own reasons, and a refusal
    -- of either kind stores and retires nothing.
    local NOT_READY="Rider is not standing ready"
    local CHANGED="Cycle archive/readiness changed or storage failed"
    local saves=#f.saves
    local function refused(ask)
        local ok,why=f.owner[ask or "can_archive_onfoot"](f.owner)
        check(ok==false and #f.saves==saves and not f.T.session_retired and f.T.busy~=true,"refused, with nothing stored or retired")
        return why
    end
    check(refused()==NOT_READY,"on the board the rider is not where a mount on foot starts")
    f.stock=504
    local R=f.R
    local telemetry,get,focus,level=R.skater.telemetry,R.skater.get,R.input.focus,R.level.current
    local function with(change,want,name)
        change()
        check(refused()==want,name..": the gate says "..tostring(refused()))
        check(refused("archive_onfoot")==want,name..": and so does the archive")
        R.skater.telemetry,R.skater.get,R.input.focus,R.level.current=telemetry,get,focus,level
    end
    with(function() R.skater.telemetry=function() local t=telemetry();t.watch.ragdoll=true;return t end end,NOT_READY,"down")
    with(function() R.skater.telemetry=function() local t=telemetry();t.airborne=true;return t end end,NOT_READY,"in the air")
    with(function() R.skater.get=function() local a=get();a.airborne=true;return a end end,NOT_READY,"off the ground")
    with(function() R.skater.telemetry=function() local t=telemetry();t.teleport_pending=true;return t end end,NOT_READY,"being placed")
    with(function() R.skater.telemetry=function() local t=telemetry();t.skater=false;return t end end,NOT_READY,"no skater to read")
    -- What the SDK answers while the game has no live skater: skater.get nil, every other answer in its shape.
    with(function()
        R.skater.get=function() return nil end
        R.skater.telemetry=function() local t=telemetry();t.skater=false;t.watch.valid=false;return t end
    end,NOT_READY,"no live skater")
    with(function() R.input.focus=function() local s=focus();s.gameplay=false;return s end end,NOT_READY,"not in play")
    with(function() R.input.focus=function() local s=focus();s.focused=false;return s end end,NOT_READY,"not in front")
    -- Not the rider's: another level than the old ride's, or answers the game did not give.
    with(function() R.level.current=function() return {name="elsewhere"} end end,CHANGED,"another level")
    with(function()
        R.level.current=function() return {name="elsewhere"} end
        R.skater.telemetry=function() local t=telemetry();t.watch.ragdoll=true;return t end
    end,CHANGED,"down in another level")
    with(function() R.skater.telemetry=function() error("constructed telemetry fault",0) end end,CHANGED,"an unreadable rider")
    with(function() R.skater.get=function() return nil,"constructed second value" end end,CHANGED,"a skater answer of another arity")
    with(function() R.skater.get=function() return nil end;R.input.focus=function() return nil end end,CHANGED,
        "no skater and no focus answer either")
    with(function() R.skater.get=function() return nil end;R.level.current=function() return {name=""} end end,CHANGED,
        "no skater and no level name")
    -- Nor an old ride that cannot be proven clean, whether the rider stands ready or not.
    f.T.completed_ack=false
    check(refused()=="Prior lifecycle is not fully clean","an unproven old ride has its own reason")
    with(function() R.skater.telemetry=function() local t=telemetry();t.watch.ragdoll=true;return t end end,
        "Prior lifecycle is not fully clean","down over an unproven old ride")
    f.T.completed_ack=true
    check(f.owner:can_archive_onfoot()==true and #f.saves==saves,"standing ready over a proven old ride, the gate opens and stores nothing")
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
