-- Focused constructed settling-witness tests; no tests or APIs run on require.
-- Root supplies the current PLAYABLE transition candidate, not the legacy prototype.
local Transition=require("./equipment_transition")
local Runtime=require("./equipment_runtime")
local tests={}
function tests.run()
    local assertions,cases=0,0
    local function check(ok,why) assertions+=1;assert(ok,why) end
    local sequence="9007199254740994"
    local function frame(t,changes)
        local f={now_ms=t,context="world-a",slot=0,gesture_down=false,loaded=true,allowed=true,
            observation={focused=true,menu_closed=true,gameplay=true,local_player=true,teleport_pending=false,
                grounded=true,ragdoll_known=true,ragdoll=false,state=100,fallen=false,speed=0,vertical=0}}
        for k,v in changes or {} do
            if k=="observation" then for field,value in v do f.observation[field]=value end else f[k]=v end
        end
        return f
    end
    local function receipt(status,changes)
        local r={sequence=sequence,status=status or "warming",reason="none",user=0,button=0x8000,
            requested_ms="9007199254740997",expires_ms="9007199254741997",observed_ms="9007199254741250",source_epoch="9007199254740995",
            transport="xinput",source_identity="observed_stream",publication_scope="process_outer_xinput_buffer",
            consumption="unobserved",semantic_completion="unobserved",first_rejection_mask=0,first_rejection_stage="none",
            press_candidates="0",press_publications="0",neutral_publications="0",original_failures="0",contentions="0",
            terminal=false,report_debt=false,claim_released=false,actor_retired=false,orphaned=false,quarantined=false,
            original_result_known=false}
        if status=="released" or status=="revoked" or status=="cancelled" or status=="expired" then
            r.terminal,r.claim_released=true,true
            r.press_candidates,r.press_publications,r.neutral_publications="7","7","1"
        end
        if status=="revoked" then r.reason,r.first_rejection_mask,r.first_rejection_stage="unavailable",1280,"core_plan" end
        if status=="cancelled" then r.reason="cancelled" end
        if status=="expired" then r.reason="deadline" end
        for k,v in changes or {} do r[k]=v end
        return r
    end
    local function start(initial)
        local p=Transition.new();initial=initial or 100
        check(not p:update(frame(0,{observation={state=initial}})).intents.request,"neutral only arms")
        local o=p:update(frame(1,{gesture_down=true,observation={state=initial}}))
        check(o.phase=="baseline" and not o.intents.request,"one gesture starts independent readiness qualification")
        for t=101,201,100 do
            o=p:update(frame(t,{gesture_down=true,observation={state=initial}}))
            check(not o.intents.request,"baseline cannot request before300ms")
        end
        o=p:update(frame(301,{gesture_down=true,observation={state=initial}}))
        check(o.intents.request and o.baseline_wait=="short" and o.intents.request.attempt==1 and o.intents.request.user==0 and o.intents.request.button=="y",
            "qualified baseline emits one Y request")
        check(o.initial_state==initial and o.expected_state==(initial==100 and 504 or 100),"target freezes from initial stock state")
        return p
    end
    local function accepted(initial)
        local p=start(initial)
        local o=p:update(frame(602,{request_result={attempt=1,accepted=true,handle="pulse-a"},observation={state=initial or 100}}))
        check(o.intents.read and o.intents.read.read_id==1 and o.retained,"accepted opaque handle produces correlated read")
        return p,o.intents.read.read_id
    end
    local function read(p,t,r,read_id,changes)
        local f=frame(t,{receipt_result={attempt=1,handle="pulse-a",read_id=read_id or 1,receipt=r}})
        for k,v in changes or {} do
            if k=="observation" then for field,value in v do f.observation[field]=value end else f[k]=v end
        end
        return p:update(f)
    end
    local function saved_and_acked(p,status,initial)
        local o=read(p,603,receipt(status or "released"),1,{observation={state=initial or 100}})
        check(o.intents.store and o.intents.store.receipt.sequence==sequence and not o.intents.acknowledge,
            "complete terminal receipt is returned for storage before acknowledgement")
        check(not o.intents.read,"clean terminal does not launch a redundant in-flight read")
        o=p:update(frame(604,{store_result={attempt=1,handle="pulse-a",sequence=sequence,accepted=true},observation={state=initial or 100}}))
        check(o.intents.acknowledge and not o.intents.store,"confirmed storage emits exactly one acknowledgement")
        o=p:update(frame(605,{ack_result={attempt=1,handle="pulse-a",sequence=sequence,accepted=true},observation={state=initial or 100}}))
        check(o.phase=="settling" and o.acknowledged and not o.retained,"accepted acknowledgement starts separate wall-time observation")
        return o
    end
    -- Focused additive witness tests. Root must supply the PLAYABLE transition
    -- candidate (8848 preimage plus witness), not the old adjacent prototype.
    -- These constructed histories cannot infer any missing R84 predicate.
    do
        local p=accepted(504);local o=saved_and_acked(p,"released",504)
        check(o.acknowledged and o.phase=="settling" and not o.qualified_transition
            and o.suffix.last_failure==nil,"transport ACK starts separate observation with no invented failure")
        o=p:update(frame(705,{observation={state=504}}))
        check(o.phase=="settling" and o.suffix.last_failure=="state_mismatch" and o.suffix.qualified_samples==0
            and o.outcome=="pending","ACK is not expected100 success when state stays504")
        o=p:update(frame(805,{observation={state=100,grounded=false}}))
        check(o.suffix.last_failure=="grounded_false" and o.suffix.qualified_samples==0 and not o.qualified_transition,
            "target100 without grounded truth differs from a state mismatch")
        o=p:update(frame(905,{observation={state=100,ragdoll_known=false}}))
        check(o.suffix.last_failure=="ragdoll_unknown" and o.suffix.qualified_samples==0,
            "unknown ragdoll truth is the most recent valid nonstanding predicate")
        o=p:update(frame(1005,{observation={state=100}}))
        check(o.suffix.qualified_samples==1 and o.suffix.last_failure=="ragdoll_unknown" and not o.qualified_transition,
            "one later good sample neither completes dwell nor erases the historical failure")
        o=p:update(frame(6605,{observation={state=100}}))
        check(o.phase=="done" and o.outcome=="failed" and o.reason=="settle_deadline" and o.acknowledged
            and not o.qualified_transition and o.suffix.last_failure=="ragdoll_unknown",
            "original bounded settle deadline remains independent of acknowledged transport")
        check(not o.intents.request and not o.intents.read and not o.intents.store and not o.intents.acknowledge,
            "diagnostic and deadline never create a request/read/store/ACK retry")
        cases+=1
    end
    do
        local p=accepted(504);saved_and_acked(p,"released",504)
        p:update(frame(705,{observation={state=100}}))
        local o=p:update(frame(805,{observation={state=100}}))
        check(o.suffix.qualified_samples==2 and o.suffix.last_failure==nil and not o.qualified_transition,
            "a real qualified prefix exists before a later suffix reset")
        o=p:update(frame(805,{observation={state=504,grounded=false,ragdoll_known=false}}))
        check(o.suffix.qualified_samples==0 and o.suffix.seconds==0 and o.suffix.last_failure=="grounded_false",
            "duplicate-time negative resets original suffix and records first failing standing predicate")
        o=p:update(frame(805,{observation={state=100}}))
        check(o.suffix.qualified_samples==0 and o.suffix.last_failure=="grounded_false" and not o.qualified_transition,
            "duplicate positive cannot accrue dwell or erase the negative witness")
        o=p:update(frame(905,{observation={state=504}}))
        check(o.suffix.last_failure=="state_mismatch","later valid nonstanding frame replaces the earlier failure")
        o=p:update(frame(1005,{observation={state=100,ragdoll_known=false}}))
        check(o.suffix.last_failure=="ragdoll_unknown","most recent unknown replaces mismatch in call order")
        o.suffix.last_failure="caller_mutation"
        o=p:update(frame(1105,{observation={state=100}}))
        check(o.suffix.qualified_samples==1 and o.suffix.last_failure=="ragdoll_unknown",
            "new positive prefix retains internal historical witness despite caller copy mutation")
        for t=1155,1555,50 do
            o=p:update(frame(t,{observation={state=100}}))
            check(not o.qualified_transition,"historical failure cannot shorten the 500 ms dwell")
        end
        o=p:update(frame(1605,{observation={state=100}}))
        check(o.phase=="done" and o.outcome=="target_observed" and o.historical_transition and o.qualified_transition
            and o.suffix.last_failure=="ragdoll_unknown",
            "later actual success preserves diagnostic as history rather than a success veto")
        o=p:update(frame(3905,{observation={state=504}}))
        check(o.historical_transition and not o.qualified_transition and o.suffix.last_failure=="ragdoll_unknown",
            "afterdone witness is historical only and does not mutate with later invalid readiness")
        p:update(frame(4005,{observation={state=100}}))
        o=p:update(frame(4006,{gesture_down=true,observation={state=100}}))
        check(o.attempt==2 and o.phase=="baseline" and o.expected_state==504 and o.suffix.last_failure==nil
            and not o.intents.request,"only a fresh next_begin clears the witness and still requires baseline dwell")
        cases+=1
    end
    do
        local p=accepted(504);saved_and_acked(p,"released",504)
        local o=p:update(frame(705,{allowed=false,observation={state=100,grounded=false}}))
        check(o.phase=="done" and o.outcome=="failed" and o.reason=="readiness_lost"
            and o.suffix.last_failure=="allowed_false" and not o.qualified_transition,
            "unchanged common gate wins predicate order and remains a real failure")
        check(o.acknowledged and not o.retained and not o.intents.request and not o.intents.read
            and not o.intents.store and not o.intents.acknowledge,
            "one common-gate witness adds no transport or retained cleanup authority")
        o=p:update(frame(805,{observation={state=100}}))
        check(o.outcome=="failed" and o.suffix.last_failure=="allowed_false" and not o.qualified_transition,
            "a later positive frame cannot revive an already failed common gate")
        cases+=1
    end
    do
        -- The SDK revokes or expires a Y pulse whose controller is held in warmup, which ended both failed Returns
        -- in the user's log of 2026-11-02. The baseline's 300 ms still need the pad at rest as well as standing.
        local function at(t,rest,changes)
            local f=frame(t,changes);f.observation.state=504;f.observation.pad_rest=rest;return f
        end
        local p=Transition.new()
        p:update(at(0,true))
        local o=p:update(at(1,false,{gesture_down=true}))
        check(o.phase=="baseline" and not o.intents.request,"a held pad still lets the switch begin its baseline")
        for t=101,1501,100 do
            o=p:update(at(t,false))
            check(o.phase=="baseline" and not o.intents.request,"no Y is asked for while the pad is held")
        end
        for t=1601,1801,100 do
            o=p:update(at(t,true))
            check(not o.intents.request,"the 300 ms begin when the pad is let go")
        end
        o=p:update(at(1801,false))
        check(o.phase=="baseline" and not o.intents.request,"a held sample, even at a repeated time, asks for nothing")
        for t=1901,2101,100 do
            o=p:update(at(t,true))
            check(not o.intents.request,"and the 300 ms begin again, as after any sample that is not quiet")
        end
        o=p:update(at(2201,true))
        check(o.intents.request and o.intents.request.button=="y" and o.expected_state==100,"300 ms at rest asks for the Y")
        -- The gesture's own held sample starts no dwell either.
        p=Transition.new();p:update(at(0,true));p:update(at(1,false,{gesture_down=true}))
        for t=101,301,100 do
            o=p:update(at(t,true))
            check(not o.intents.request,"the dwell starts at the first sample at rest, not at a held gesture")
        end
        o=p:update(at(401,true))
        check(o.intents.request,"300 ms after that first sample at rest")
        -- At rest throughout, a switch asks at 300 ms, including the step-off a Mount starts with.
        p=Transition.new()
        p:update(frame(0,{observation={pad_rest=true}}))
        p:update(frame(1,{gesture_down=true,observation={pad_rest=true}}))
        for t=101,201,100 do
            o=p:update(frame(t,{observation={pad_rest=true}}))
            check(not o.intents.request,"not before 300 ms")
        end
        o=p:update(frame(301,{observation={pad_rest=true}}))
        check(o.intents.request and o.expected_state==504,"a pad at rest takes nothing longer")
        cases+=1
    end
    do
        -- A moving read during the last 300 ms chooses the old wait, even when later reads are still.
        local p=Transition.new();p:update(frame(0));p:update(frame(1,{gesture_down=true}))
        local o
        for t=101,501,100 do
            o=p:update(frame(t,{observation={speed=t==201 and .2 or 0}}))
            check(not o.intents.request and o.baseline_wait==nil,"a moving baseline cannot send Y before 600 ms")
        end
        o=p:update(frame(601))
        check(o.intents.request and o.baseline_wait=="long","a rider who moved waits exactly 600 ms")
        cases+=1
    end
    do
        -- A caller that never reports speed cannot claim the shorter wait.
        local p=Transition.new();local f=frame(0);f.observation.speed=nil;p:update(f)
        f=frame(1,{gesture_down=true});f.observation.speed=nil;p:update(f)
        local o
        for t=101,501,100 do
            f=frame(t);f.observation.speed=nil;o=p:update(f)
            check(not o.intents.request,"an unread baseline cannot send Y before 600 ms")
        end
        f=frame(601);f.observation.speed=nil;o=p:update(f)
        check(o.intents.request and o.baseline_wait=="long","missing speed keeps the 600 ms baseline")
        cases+=1
    end
    do
        local p=Transition.new();p:update(frame(0));p:update(frame(1,{gesture_down=true}))
        p:update(frame(251))
        local o=p:update(frame(401))
        check(o.phase=="baseline" and not o.intents.request,
            "two still samples in the last 300 ms do not qualify a sparse short baseline")
        o=p:update(frame(601))
        check(o.intents.request and o.baseline_wait=="long","sparse still reads retain the 600 ms fallback")
        cases+=1
    end
    do
        local p=accepted(504)
        local o=read(p,603,receipt("warming"),1,{observation={state=504}})
        check(not o.intents.read,"a pending read is not repeated before the 50 ms poll")
        o=p:update(frame(651,{observation={state=504}}))
        check(not o.intents.read,"48 ms after the prior read is still too early")
        o=p:update(frame(652,{observation={state=504}}))
        check(o.intents.read and o.intents.read.read_id==2,"50 ms after the prior read polls again")
        cases+=1
    end
    do
        local p=accepted(504);saved_and_acked(p,"released",504)
        local o
        for t=705,1155,50 do
            o=p:update(frame(t,{observation={state=100,changes=8}}))
            check(o.phase=="settling","ten standing samples short of 500 ms cannot settle")
        end
        o=p:update(frame(1205,{observation={state=100,changes=8}}))
        check(o.outcome=="target_observed" and o.suffix.qualified_samples==11,"500 ms and ten samples settle with a steady count")
        cases+=1
    end
    do
        local p=accepted(504);saved_and_acked(p,"released",504)
        for t=705,955,50 do p:update(frame(t,{observation={state=100,changes=8}})) end
        local o=p:update(frame(1005,{observation={state=100,changes=10}}))
        check(o.phase=="settling" and o.suffix.last_failure=="state_changed" and o.suffix.qualified_samples==1,
            "a between-read state flicker restarts the standing run at the changed count")
        for t=1055,1455,50 do o=p:update(frame(t,{observation={state=100,changes=10}})) end
        check(o.phase=="settling","the old standing prefix cannot count after a changed state")
        o=p:update(frame(1505,{observation={state=100,changes=10}}))
        check(o.outcome=="target_observed" and o.suffix.last_failure=="state_changed","a new full run can settle")
        p=accepted(504);saved_and_acked(p,"released",504)
        p:update(frame(705,{observation={state=100}}))
        p:update(frame(755,{observation={state=100,changes=7}}))
        o=p:update(frame(805,{observation={state=100,changes=8}}))
        check(o.suffix.last_failure=="state_changed" and o.suffix.qualified_samples==1,
            "a count first supplied after an omitted sample still guards the later run")
        cases+=1
    end
    do
        local p=accepted(504);saved_and_acked(p,"released",504)
        local o
        for t=705,1205,50 do o=p:update(frame(t,{observation={state=100}})) end
        check(o.outcome=="target_observed","a caller omitting the optional changes field keeps the standing rule")
        p=accepted(504);saved_and_acked(p,"released",504)
        o=p:update(frame(705,{observation={state=100,changes=1.5}}))
        check(o.reason=="sample_invalid" and not o.qualified_transition,"a present noninteger change count is invalid")
        cases+=1
    end
    do
        local p=accepted(100);saved_and_acked(p,"released",100)
        local o
        for t=705,1155,50 do
            o=p:update(frame(t,{observation={state=504,speed=.5}}))
        end
        check(o.phase=="settling" and o.suffix.still_ms==0,"moving on foot cannot finish at 500 ms")
        for t=1205,1405,50 do o=p:update(frame(t,{observation={state=504,speed=.05}})) end
        check(o.phase=="settling" and o.suffix.still_ms==200,"the still run waits 250 ms")
        o=p:update(frame(1455,{observation={state=504,speed=.05}}))
        check(o.outcome=="target_observed" and o.suffix.still_ms==250,"250 ms of still readings finishes step-off")
        p=accepted(100);saved_and_acked(p,"released",100)
        for t=705,1205,50 do o=p:update(frame(t,{observation={state=504,speed=.06}})) end
        check(o.phase=="settling" and o.suffix.still_ms==0,"0.06 m/s on foot is not still at 500 ms")
        p=accepted(100);saved_and_acked(p,"released",100)
        for t=705,3155,50 do o=p:update(frame(t,{observation={state=504,speed=.5}})) end
        check(o.phase=="settling","a moving rider stays until the old 2500 ms bound")
        o=p:update(frame(3205,{observation={state=504,speed=.5}}))
        check(o.outcome=="target_observed","a rider still moving passes at the old settle length")
        p=accepted(504);saved_and_acked(p,"released",504)
        for t=705,1205,50 do o=p:update(frame(t,{observation={state=100,speed=1.34}})) end
        check(o.outcome=="target_observed","a board rolling downhill has no stillness gate")
        p=accepted(100);saved_and_acked(p,"released",100)
        o=p:update(frame(705,{observation={state=504,speed=-1}}))
        check(o.reason=="sample_invalid" and not o.qualified_transition,"a present negative speed is invalid")
        cases+=1
    end
    do
        local p=accepted(100);saved_and_acked(p,"released",100)
        local o
        for t=705,1155,50 do
            o=p:update(frame(t,{observation={state=504,speed=0}}))
            check(o.phase=="settling","still on foot waits the full 500 ms and ten samples")
        end
        o=p:update(frame(1205,{observation={state=504,speed=0}}))
        check(o.outcome=="target_observed" and o.suffix.still_ms==500,"a still step-off settles at 500 ms")
        cases+=1
    end
    do
        local p=accepted(100);saved_and_acked(p,"released",100)
        local o
        for t=705,1255,50 do o=p:update(frame(t,{observation={state=504,speed=.5}})) end
        for t=1305,1505,50 do
            o=p:update(frame(t,{observation={state=504,speed=0}}))
            check(o.phase=="settling","a late stop needs 250 ms of still readings")
        end
        o=p:update(frame(1555,{observation={state=504,speed=0}}))
        check(o.outcome=="target_observed" and o.suffix.still_ms==250,"a late stop settles 250 ms after stopping")
        cases+=1
    end
    do
        local p=accepted(100);saved_and_acked(p,"released",100)
        for t=705,1005,50 do p:update(frame(t,{observation={state=504,speed=.5}})) end
        p:update(frame(1055,{observation={state=504,speed=0}}))
        p:update(frame(1305,{observation={state=504,speed=0}}))
        local o=p:update(frame(1355,{observation={state=504,speed=0}}))
        check(o.phase=="settling" and o.suffix.still_samples==2,
            "an old still sample outside the last 250 ms cannot count as the third")
        o=p:update(frame(1405,{observation={state=504,speed=0}}))
        check(o.outcome=="target_observed" and o.suffix.still_samples==3,
            "three samples within the trailing 250 ms complete the sparse step-off")
        cases+=1
    end
    do
        local p=accepted(100);saved_and_acked(p,"released",100)
        local o
        for t=705,3155,50 do o=p:update(frame(t,{observation={state=504,speed=.5}})) end
        check(o.phase=="settling","continuous motion holds the old step-off wait")
        o=p:update(frame(3205,{observation={state=504,speed=.5}}))
        check(o.outcome=="target_observed" and o.suffix.still_ms==0,"continuous motion settles at 2500 ms")
        cases+=1
    end
    do
        local p=accepted(100);saved_and_acked(p,"released",100)
        local o
        for t=705,3155,50 do
            local f=frame(t,{observation={state=504}});f.observation.speed=nil;o=p:update(f)
        end
        check(o.phase=="settling" and o.suffix.still_ms==0,"unread speed cannot take the short step-off settle")
        local f=frame(3205,{observation={state=504}});f.observation.speed=nil;o=p:update(f)
        check(o.outcome=="target_observed","missing speed settles only at the old 2500 ms")
        cases+=1
    end
    do
        for _,speed in {0,1.34} do
            local p=accepted(504);saved_and_acked(p,"released",504)
            local o
            for t=705,1155,50 do o=p:update(frame(t,{observation={state=100,speed=speed}})) end
            check(o.phase=="settling","a Return still waits 500 ms at speed "..speed)
            o=p:update(frame(1205,{observation={state=100,speed=speed}}))
            check(o.outcome=="target_observed","a Return settles at 500 ms at speed "..speed)
        end
        cases+=1
    end
    do
        local watch={valid=true,state=100,ragdoll_known=true,ragdoll=false,changes=7}
        local speed,vertical=.1,-.1
        local services={time={now=function() return 1 end},input={focus=function() return {focused=true,gameplay=true,interface_open=false} end},
            skater={get=function() return {airborne=false} end,telemetry=function() return {skater=true,airborne=false,
                teleport_pending=false,watch=watch,speed=speed,vertical=vertical} end},level={current=function() return {name="constructed"} end}}
        local adapter=Runtime.new(services)
        local o=adapter:_facts().observation
        check(o.changes==7 and o.speed==.1 and o.vertical==-.1,"the adapter forwards finite signed vertical speed")
        watch.changes=1.5;speed=-1;vertical=math.huge
        o=adapter:_facts().observation
        check(o.changes==nil and o.speed==nil and o.vertical==nil,"the adapter omits malformed optional observations")
        for _,bad in {-math.huge,0/0,"2"} do
            vertical=bad;check(adapter:_facts().observation.vertical==nil,"nonfinite or nonnumeric vertical is omitted")
        end
        adapter._output.baseline_wait="long"
        check(adapter:status().baseline_wait=="long","the adapter exposes the baseline choice to Entry's lifecycle log")
        adapter._output.baseline_why="speed:0.070"
        check(adapter:status().baseline_why=="speed:0.070","and why it was long")
        cases+=1
    end
    do
        local function baseline(speed,vertical)
            local p=Transition.new();p:update(frame(0))
            local f=frame(1,{gesture_down=true,observation={speed=speed}});f.observation.vertical=vertical;p:update(f)
            local o
            for t=101,601,100 do
                f=frame(t,{observation={speed=speed}});f.observation.vertical=vertical;o=p:update(f)
                if t< (speed<=.05 and vertical~=nil and math.abs(vertical)<=.1 and 301 or 601) then
                    check(not o.intents.request,"baseline has not reached its selected wait")
                end
                if o.intents.request then return t,o.baseline_wait end
            end
        end
        for _,row in {{0,2,601,"long"},{0,-2,601,"long"},{0,0,301,"short"},
            {0,nil,601,"long"},{.06,0,601,"long"},{.05,0,301,"short"},
            {0,.1,301,"short"},{0,-.1,301,"short"},{0,.11,601,"long"},{0,-.11,601,"long"}} do
            local at,wait=baseline(row[1],row[2])
            check(at==row[3] and wait==row[4],"horizontal and vertical bounds select the wait: "..tostring(row[1]).."/"..tostring(row[2]))
        end
        cases+=1
    end
    do -- A moving gesture sample cannot seed the short baseline.
        local p=Transition.new();p:update(frame(0))
        local o=p:update(frame(1,{gesture_down=true,observation={vertical=2}}))
        for t=101,301,100 do o=p:update(frame(t)) end
        check(not o.intents.request,"a nonlevel gesture sample cannot start the short wait")
        for t=401,601,100 do o=p:update(frame(t)) end
        check(o.intents.request and o.baseline_wait=="long","the gesture's long wait follows at 600 ms")
        cases+=1
    end
    do -- A gap restarts the quiet run with its own vertical reading.
        local p=Transition.new();p:update(frame(0))
        local o=p:update(frame(1,{gesture_down=true}))
        o=p:update(frame(101))
        o=p:update(frame(401,{observation={vertical=2}}))
        for t=501,701,100 do o=p:update(frame(t)) end
        check(not o.intents.request,"a nonlevel restart sample cannot start the short wait")
        for t=801,1001,100 do o=p:update(frame(t)) end
        check(o.intents.request and o.baseline_wait=="long","the restart's long wait follows at 600 ms")
        cases+=1
    end
    do
        local p=Transition.new();p:update(frame(0));p:update(frame(1,{gesture_down=true}))
        p:update(frame(101));p:update(frame(201))
        p:update(frame(201,{observation={speed=.06}}))
        local o=p:update(frame(301))
        check(not o.intents.request,"motion at a repeated time clears the baseline still run")
        p:update(frame(401));p:update(frame(501))
        o=p:update(frame(601))
        check(o.intents.request and o.baseline_wait=="long","repeated-time motion takes the long baseline")
        cases+=1
    end
    do
        -- baseline_why: what lost the short baseline, for the log (t702 and t729 said only baseline_wait=long). One
        -- case a reason; the same samples still decide the same wait, and a short baseline names nothing.
        local function run(gesture,samples)
            local p=Transition.new();p:update(frame(0))
            local f=frame(1,{gesture_down=true});for k,v in gesture do f.observation[k]=v end;p:update(f)
            local o
            for _,s in samples do
                f=frame(s[1]);for k,v in s[2] or {} do f.observation[k]=v end
                if s.no_speed then f.observation.speed=nil end
                if s.no_vertical then f.observation.vertical=nil end
                o=p:update(f)
                if o.intents.request then return o,s[1] end
            end
            return o,nil
        end
        -- Still samples every 100 ms, with the rows of extra in place of the ones at their times.
        local function still(from,to,extra)
            local out={}
            for t=from,to,100 do
                local row={t};for _,s in extra or {} do if s[1]==t then row=s end end
                out[#out+1]=row
            end
            return out
        end
        for _,row in {
            {"speed",{},still(101,601,{{101,{speed=.07}},{201,{speed=.2}}}),"speed:0.200"},
            {"vertical",{},still(101,601,{{201,{vertical=-2}}}),"vertical:2.000"},
            {"speed unread",{},still(101,601,{{201,no_speed=true}}),"speed_unread"},
            {"vertical unread",{},still(101,601,{{201,no_vertical=true}}),"vertical_unread"},
            {"the gesture's own sample",{vertical=2},still(101,601),"vertical:2.000"},
            {"the first of two",{},still(101,601,{{101,no_speed=true},{201,{vertical=2}}}),"speed_unread"},
            {"fewer than three still samples",{},{{251},{401},{601}},"samples:2"}} do
            local o,at=run(row[2],row[3])
            check(at==601 and o.baseline_wait=="long" and o.baseline_why==row[4],
                "the long baseline names "..row[1]..": "..tostring(o.baseline_why))
            cases+=1
        end
        do -- Motion at a repeated time clears the run as at a fresh one; the repeat is what is named.
            local p=Transition.new();p:update(frame(0));p:update(frame(1,{gesture_down=true}))
            p:update(frame(101));p:update(frame(201));p:update(frame(201,{observation={speed=.06}}))
            local o
            for t=301,601,100 do o=p:update(frame(t)) end
            check(o.intents.request and o.baseline_wait=="long" and o.baseline_why=="repeated_time",
                "the long baseline names a repeated time: "..tostring(o.baseline_why))
            cases+=1
        end
        local o,at=run({},still(101,301))
        check(at==301 and o.baseline_wait=="short" and o.baseline_why==nil,"a short baseline names nothing")
        cases+=1
    end
    do
        local p=accepted(100);saved_and_acked(p,"released",100)
        local o
        for t=705,955,50 do o=p:update(frame(t,{observation={state=504,vertical=-.28}})) end
        for t=1005,1205,50 do
            o=p:update(frame(t,{observation={state=504,vertical=0}}))
            check(o.phase=="settling","level still run has not reached 250 ms")
        end
        o=p:update(frame(1255,{observation={state=504,vertical=0}}))
        check(o.outcome=="target_observed" and o.suffix.still_ms==250 and o.suffix.still_samples>=3,
            "step-off ends 250 ms after its first level sample, beyond 500 ms standing")
        p=accepted(100);saved_and_acked(p,"released",100)
        for t=705,3155,50 do
            local f=frame(t,{observation={state=504}});f.observation.vertical=nil;o=p:update(f)
        end
        check(o.phase=="settling","unread vertical cannot finish early")
        local f=frame(3205,{observation={state=504}});f.observation.vertical=nil;o=p:update(f)
        check(o.outcome=="target_observed","unread vertical keeps the 2500 ms step-off")
        cases+=1
    end
    do
        local p=accepted(100);saved_and_acked(p,"released",100)
        for t=705,955,50 do p:update(frame(t,{observation={state=504}})) end
        local o=p:update(frame(955,{observation={state=504,vertical=.11}}))
        check(o.suffix.still_ms==0 and o.suffix.still_samples==0,"nonlevel duplicate clears the 504 still run")
        for t=1005,1205,50 do o=p:update(frame(t,{observation={state=504}})) end
        check(o.phase=="settling","the old still prefix cannot finish at 500 ms")
        o=p:update(frame(1255,{observation={state=504}}))
        check(o.outcome=="target_observed" and o.suffix.still_ms==250,"fresh level run finishes after 250 ms")
        cases+=1
    end
    do
        for _,bad in {0/0,math.huge,-math.huge,"2"} do
            local p=accepted(100);saved_and_acked(p,"released",100)
            local o=p:update(frame(705,{observation={state=504,vertical=bad}}))
            check(o.reason=="sample_invalid" and not o.qualified_transition,"malformed present vertical is refused")
        end
        local p=accepted(100);saved_and_acked(p,"released",100)
        local o=p:update(frame(705,{observation={state=504,vertical=-.1}}))
        check(o.phase=="settling" and o.suffix.still_samples==1,"finite negative vertical is accepted")
        cases+=1
    end
    do
        local p=accepted(504);saved_and_acked(p,"released",504)
        local o
        for t=705,6555,50 do o=p:update(frame(t,{observation={state=100,changes=t}})) end
        check(o.phase=="settling" and o.suffix.last_failure=="state_changed","moving count restarts each standing run")
        o=p:update(frame(6605,{observation={state=100,changes=6605}}))
        check(o.outcome=="failed" and o.reason=="settle_deadline","persistent unseen changes pay the 6 s bound")
        cases+=1
    end
    return {cases=cases,assertions=assertions,native_actions=0}
end
return tests
