-- Thin, actuator-inert entry owner. Cold chunks load only after explicit intent.
-- Source-only candidate: unchanged VM budgets; no performance result is claimed.
local BikeRuntime={}
local vm_attempt_used=false
local Admission
local stock_modules={"./equipment_transition","./equipment_runtime","./stock_follow","./bike_runtime_core"}
-- One cold module per startup tick, each after everything it requires. The
-- two middle rows are Ride and Contact with their dependencies, so
-- prepare_backend binds them from cache and the first following tick imports nothing.
-- The accepted-step barspin adapter is staged before Ride; Core need not bind it.
local mount_modules={"./lease_identity","./lease_source","./force_math","./bike_geometry","./bike_visual","./bike_spawn",
    "./tire","./brake","./pump","./force_solver","./forces","./force_stage","./catalog","./input","./ride_input_mapping",
    "./frame_identity","./contact_runtime","./ride_inflight","./trick_adapter","./ride_runtime",
    "./equipment_transition","./equipment_runtime",
    "./bones","./mounted_pose", -- S2 declared change: the mounted pose, staged before Core binds it
    "./stock_follow","./bike_runtime_core"}
local function finite(v) return type(v)=="number" and v==v and math.abs(v)<math.huge end
local function valid_slot(v) return finite(v) and v>=0 and v<=3 and v%1==0 end
local function new_runtime(services,options,two_cycle)
    local R=services or reskate
    local qualification_only=type(options)=="table" and options.qualification_only==true
    local session_renewable=type(options)=="table" and options.session_renewable==true
    local function core_options()
        -- tick_cost goes to Spawn, which tells it when it checks the rider (main.lua's tick cost, tick_cost.lua).
        return {qualification_only=qualification_only,session_renewable=session_renewable,parked_bike=type(options)=="table" and options.parked_bike or nil,
            tick_cost=type(options)=="table" and options.tick_cost or nil,
            ride_settings=type(options)=="table" and options.ride_settings or nil}
    end
    -- A two-cycle chain sets no mount limit of its own: the Entry keeps one only for an SDK that cannot reuse a
    -- parked body. The marker records that, as "entry".
    local function first_state()
        return {phase="idle",detail=two_cycle and session_renewable and "Waiting for a mount request."
                or "Stock switching and inspection only; native bike qualification unavailable.",
            generation=0,cancel_version=0,calls={},counts={},receipts={},omitted_calls=0,omitted_receipts=0,
            remove_attempted={},remove_accepted={},experimental_attempt_limit=two_cycle and "entry" or nil}
    end
    local T=first_state()
    local object={}
    local core,api,pending,running,cancelling
    local session_owner,mounts_burned,next_preparation,next_admitted_at= nil,0,false,nil
    local next_onfoot=false
    local loaded={}
    -- A first Mount the rider was not standing ready for, while no Core exists, is given back rather than spent:
    -- the record this intent stored is removed and the owner is as it was before the press, so the Entry's own
    -- proof (preflight_clear in bmx_playable_entry.lua) finds it inert and the next Mount is admitted afresh. Until
    -- then such a Mount latched this owner for the launch, and every later Mount was told the bike was stuck: a
    -- reviewer's constructed cases (V10 and V13 of the survey retry's review, 2026-11-15) pressed it ragdolled or in
    -- the air. Nothing native was asked for by then: with no Core there is no Source, Spawn, lease, capture, pulse,
    -- body, Follow or pose, and this owner's only writes were its own record. observed must be a read in its shape:
    -- one that is not, or one in another level than the intent's, is not the rider's and still ends the intent.
    -- reason is what the rider did, in words true of the read that refused, and becomes the detail the Entry reads:
    -- RIDER_NOT_READY matches Core's, and the two others are read only at a startup tick (startup_reason). With no
    -- reason the intent ends as before. Only the two-cycle chain, which the Entry drives, gives back; the single-cycle
    -- owner still ends such a refusal at admission. The review of this give-back (2026-11-15, constructed cases R1 to
    -- R3; not a game trial) found it given a Mount whose record write had failed with the rider standing ready, a
    -- removal that answered false taken as done, and a rider who had stepped onto the board told to stand still.
    local RIDER_NOT_READY="Rider is not standing ready"
    local RIDER_ON_BOARD="Rider got on the skateboard while the bike got ready"
    local RIDER_WIPED_OUT="Rider wiped out while the bike got ready"
    local function give_back(kind,observed,reason)
        if not two_cycle or kind~="mount" or core or type(observed)~="table" or T.level~=nil and observed.level~=T.level
            or reason==nil then return false end
        -- The SDK's storage.set answers nothing when it stored and raises when it did not (storage_set in
        -- Extension/Plugins/plugin_api.cpp). Admission's persist takes any other answer as a failed write, and so does
        -- this: pcall gives back true alone only for a call that neither raised nor answered anything.
        local removed=table.pack(pcall(function() return R.storage.set("bmx_bike_lifecycle_v1",nil) end))
        if removed.n~=1 then T.storage_fault=true;return false end
        -- With no Core this is the launch's first Mount, which admission takes only while vm_attempt_used is false.
        T=first_state();T.detail=reason
        api=nil;pending=nil;vm_attempt_used=false
        return true
    end
    local function status()
        if core then return core:status() end
        if Admission then return Admission.snapshot(T,qualification_only) end
        return {schema=1,kind="bike-lifecycle-v1",storage_key="bmx_bike_lifecycle_v1",phase=T.phase,detail=T.detail,
            mount_enabled=false,qualification_only=qualification_only,used=T.used==true,bike_authority=false,
            cleanup_pending=false,cleanup_unknown=false,stock_toggle_blocked=T.unloaded==true,
            unloaded=T.unloaded==true,equipment={phase="idle",retained=false,unloaded=false},qualification_ms=500,
            startup={pending=false,loaded=0,core_ready=false,backend_ready=false}}
    end
    local function cancel(why,unloading)
        if next_preparation and session_owner then session_owner:abort_preparation() end
        if pending and pending.kind=="stock" then T.startup_closed=true end
        T.cancel_version+=1;T.generation+=1
        -- A second-intent callback may cancel the old clean owner. Keep that
        -- owner's original stop/deadline history; this is not a new bike stop.
        if not (two_cycle and next_preparation and T.stop_at~=nil) then T.stop_at=T.now end
        next_preparation=false
        T.stop_latched=true;T.stop_reason=why
        pending=nil;T.startup_pending=false
        if unloading and not core then T.unloaded=true end
        if core then
            if cancelling then return end
            cancelling=true
            if unloading then core:unload() else core:request_stop(why) end
            if not T.used and not T.gear_requested then
                T.phase="done";T.detail=why;T.bike_cleanup_complete=true
            end
            cancelling=false
        else
            T.phase="done"
            if T.marker_unknown or T.storage_fault or T.reload_blocked then T.phase="blocked" end
            T.detail=why;T.bike_cleanup_complete=true
            if api and T.ledger_owned and not cancelling then
                cancelling=true;api.persist();cancelling=false
            end
        end
    end
    local function admission(kind,slot,grade)
        if not valid_slot(slot) then return false,"Choose an XInput slot from0 to3" end
        if kind=="mount" and not qualification_only then return false,"Native bike lifecycle qualification unavailable" end
        if running then
            cancel("reentrant lifecycle intent during startup")
            return false,"Bike lifecycle operation already in progress"
        end
        if core and core:status().stock_toggle_blocked then
            return false,"Bike, input, equipment or retained reload cleanup blocks startup"
        end
        local clean_new_stock=kind=="stock" and T.used==true and T.bike_cleanup_complete and not T.marker_unknown
            and not T.reload_blocked and not T.storage_fault and not T.clock_unknown
        if pending or T.unloaded or T.startup_closed or T.stop_latched and not clean_new_stock or kind=="mount" and (T.used or vm_attempt_used and not (two_cycle and mounts_burned>=1 and (T.experimental_session or 0)>=2)) then
            return false,"One attempt per VM; busy or retained duty prevents rearm"
        end
        -- Burn private admission and latch before require or any service callback.
        running=true;T.startup_pending=true
        if kind=="mount" then mounts_burned+=1;T.used=true;vm_attempt_used=true end
        local generation=T.generation
        if not Admission then
            local ok,value=pcall(require,"./bike_admission")
            if ok then Admission=value;T.startup_loaded=1;T.startup_last="./bike_admission"
            else cancel("admission module unavailable; no retry");running=false;return false,T.detail end
        end
        api=api or Admission.bind(T,R,qualification_only)
        local clear=api.marker_clear()
        if clear and generation==T.generation and not T.unloaded then
            if kind=="mount" then
                T.ledger_owned=true;T.phase="armed";T.detail="One explicit zero-force qualification intent; no native acquisition yet."
                clear=api.persist() and generation==T.generation
            end
        end
        local ok,missing=true,nil
        if kind=="mount" then ok,missing=api.available() end
        local now=clear and ok and api.clock() or nil
        T.startup_fact_read=nil -- A diagnostic may describe only this intent's existing reads.
        local observed=clear and ok and (kind=="stock" or now) and api.facts() or nil
        if now then now=api.clock() end
        local ready=Admission.ready(observed) -- Pure policy; no additional SDK observation.
        local arm_at=kind=="mount" and two_cycle and (T.experimental_session or 0)>=2 and next_admitted_at or now
        -- Everything the intent needs but the rider. It is read before the record's second write below, which only a
        -- rider read standing ready reaches, so a give-back also needs the rider not ready: that write failing is a
        -- storage fault and ends the intent (case R1 of the review).
        local others=clear and ok and generation==T.generation and not T.unloaded and not T.storage_fault
            and not T.clock_unknown and now~=nil and finite(arm_at) and arm_at<=now and now-arm_at<60000
        local accepted=others and ready
        T.startup_admission={kind=kind,clear=clear==true,api_available=ok==true,missing_api=missing,
            clock_present=now~=nil,generation_match=generation==T.generation,unloaded=T.unloaded==true,
            storage_fault=T.storage_fault==true,clock_unknown=T.clock_unknown==true,ready=ready==true,
            facts_present=observed~=nil,accepted=accepted==true,facts=observed,fact_read=T.startup_fact_read}
        if accepted then
            T.admitted_facts=observed;T.startup_admitted_at=arm_at
            if kind=="mount" then
                T.arm_at=arm_at;T.level=observed.level;T.wipeouts=observed.wipeouts
                T.initial_facts=observed;T.facts=observed
                accepted=api.persist() and generation==T.generation and not T.unloaded
            end
        end
        if accepted then
            pending={kind=kind,slot=slot,grade=grade,generation=generation,modules=kind=="mount" and mount_modules or stock_modules,index=1}
            T.phase="startup";T.detail="Request accepted; preparing. Stop cancels it before acquisition."
        elseif kind=="stock" and clear and generation==T.generation and not T.stop_latched
            and not T.unloaded and not T.storage_fault and not T.clock_unknown then
            -- No transaction or authority was started. A later explicit click may try fresh readiness.
            T.startup_pending=false;T.phase=T.used and T.bike_cleanup_complete and "done" or "idle"
            T.detail="Stock request refused by fresh readiness; no transaction started."
        elseif not ready and others and give_back(kind,observed,RIDER_NOT_READY) then
            running=false;return false,T.detail
        elseif not T.reload_blocked and not T.marker_unknown then
            cancel(not ok and "Required API unavailable: "..tostring(missing) or "Startup intent refused, cancelled or readiness lost")
        else T.startup_pending=false end
        running=false
        return accepted==true,accepted and nil or T.detail
    end
    function object:status() return status() end
    function object:playable_grade_policy()
        return qualification_only and session_renewable and "measured_plane_grade_v1" or nil
    end
    function object:observed_onfoot_policy()
        return two_cycle and qualification_only and session_renewable and "observed_onfoot_v1" or nil
    end
    function object:request_mount(slot,grade)
        if grade~=nil and (not qualification_only or not session_renewable or type(grade)~="table"
            or getmetatable(grade)~=nil or not table.isfrozen(grade) or grade.policy~="measured_plane_grade_v1"
            or type(grade.origin)~="table" or not table.isfrozen(grade.origin)
            or type(grade.actor_position)~="table" or not table.isfrozen(grade.actor_position)) then
            return false,"Closed immutable playable grade required"
        end
        if not valid_slot(slot) then return false,"Choose an XInput slot from0 to3" end
        if not qualification_only then return false,"Native bike lifecycle qualification unavailable" end
        if core and T.backend_ready and not pending then
            if running then cancel("reentrant mount request");return false,"Bike lifecycle operation already in progress" end
            if two_cycle and mounts_burned>=1 and next_preparation and session_owner then
                local version=T.generation
                local now=next_admitted_at~=nil and api.clock() or nil
                if T.unloaded or T.startup_closed or T.generation~=version or not next_preparation or
                    next_admitted_at~=nil and (not now or now<next_admitted_at or now-next_admitted_at>=60000) then
                    next_preparation=false;return false,"Second Mount admission expired or changed"
                end
                running=true
                local next_session=(T.experimental_session or 1)+1
                local next_state={phase="idle",detail="Next fresh-allocation session.",generation=0,cancel_version=0,
                    calls={},counts={},receipts={},omitted_calls=0,omitted_receipts=0,remove_attempted={},remove_accepted={},
                    experimental_session=next_session,experimental_attempt_limit="entry"}
                local successor,why=session_owner:successor(R,core_options(),next_state)
                if not successor then running=false;next_preparation=false;return false,why end
                T=next_state;core=successor;api=Admission.bind(T,R,qualification_only)
                T.core_ready=true;T.backend_ready=false;next_preparation=false
                running=false
            elseif vm_attempt_used then return false,"One attempt per VM; busy or retained duty prevents rearm" end
        end
        return admission("mount",slot,grade)
    end
    -- Core's answer goes back as it is, reason and all: Entry reads the reason to tell a rider who is only not standing
    -- ready from an old ride that cannot be proven clean (RIDER_NOT_READY in bike_runtime_core.lua).
    function object:can_prepare_next_mount(expected)
        if not two_cycle or running or pending or T.unloaded or T.startup_closed or mounts_burned<1
            or next_preparation or not session_owner then return false,"No clean successor available" end
        if expected==504 then
            if not qualification_only or not session_renewable then return false,"Observed on-foot preparation unavailable" end
            return session_owner:can_archive_onfoot()
        end
        return session_owner:can_archive_return()
    end
    local function prepare_next(slot,admitted_at_ms,onfoot)
        if not two_cycle or not valid_slot(slot) or running or pending or T.unloaded or T.startup_closed
            or mounts_burned<1 or next_preparation or not session_owner or not core then
            return false,"Second preparation unavailable"
        end
        if onfoot and (not qualification_only or not session_renewable) then return false,"Observed on-foot preparation unavailable" end
        -- Entry may wait for its Mount chord to release before admission. Keep
        -- that same intent's original arm deadline rather than starting it again.
        if admitted_at_ms~=nil then
            local now=api.clock()
            if not finite(admitted_at_ms) or admitted_at_ms<0 or admitted_at_ms%1~=0
                or not now or admitted_at_ms>now or now-admitted_at_ms>=60000 then
                return false,"Second Mount admission expired"
            end
        end
        -- A preparation that fails has spent nothing native, so the next Mount from the board can ask again.
        next_preparation=true;next_admitted_at=admitted_at_ms;next_onfoot=onfoot;running=true
        local ok,why
        if onfoot then ok,why=session_owner:archive_onfoot() else ok,why=session_owner:archive_return() end
        if not ok then next_preparation=false;running=false;return false,why end
        if onfoot then running=false;return true end
        local previous=T.gear_admission_at
        T.gear_admission_at=admitted_at_ms
        local called,accepted,reason=pcall(core.request_stock_toggle,core,slot)
        T.gear_admission_at=previous;running=false
        if not called or accepted~=true then
            next_preparation=false
            if not called then T.startup_closed=true end
            return false,called and reason or "Second preparation raised; cleanup required"
        end
        return true
    end
    function object:prepare_next_mount(slot,admitted_at_ms) return prepare_next(slot,admitted_at_ms,false) end
    function object:prepare_next_onfoot(slot,admitted_at_ms) return prepare_next(slot,admitted_at_ms,true) end
    function object:next_mount_ready()
        if not two_cycle or not next_preparation or running or pending or T.unloaded or T.startup_closed then
            return false,"Second preparation unavailable"
        end
        running=true
        local ok,why=session_owner:ready()
        running=false
        -- A step-off that failed (something pressed during it) can be asked for again from the board.
        if not ok and why~="pending" then next_preparation=false end
        return ok,why
    end
    -- A terrain retry is a new explicit Mount press, so it arms its own 60 s, as the press that began the cycle did.
    -- The step-off already finished under the old time; only the mount still to come (its equipment request and
    -- acquisition) uses the new one. ready() keeps the real equipment attempt
    -- number, or rechecks the direct lane's observed on-foot proof.
    function object:renew_second_admission(admitted_at_ms,renewed_at_ms)
        if not two_cycle or running or pending or T.unloaded or T.startup_closed or mounts_burned<1
            or not next_preparation or not finite(next_admitted_at) or admitted_at_ms~=next_admitted_at or not api then
            return false,"No second preparation to renew"
        end
        local now=api.clock()
        if not finite(renewed_at_ms) or renewed_at_ms%1~=0 or renewed_at_ms<next_admitted_at
            or not now or renewed_at_ms>now or now-renewed_at_ms>=60000 then
            return false,"Renewed Mount time is not current"
        end
        next_admitted_at=renewed_at_ms
        return true
    end
    function object:second_preflight_ready(admitted_at_ms)
        if not two_cycle or not qualification_only or running or pending or T.unloaded or T.startup_closed
            or mounts_burned<1 or not next_preparation or not session_owner or not core or not api
            or not finite(next_admitted_at) or admitted_at_ms~=next_admitted_at then
            return false,"No unrequested second terrain preflight remains"
        end
        local version=T.generation
        running=true
        local out=table.pack(pcall(function()
            local now=api.clock()
            if not now or now<next_admitted_at or now-next_admitted_at>=60000 then
                return false,"Second Mount admission expired"
            end
            -- ready() retains full old body/Follow/Source/pose/board cleanup.
            -- The chosen lane must still prove its newer504 terminal ACK or a
            -- current on-foot observation, plus the same clean owner context.
            local ok,why=session_owner:ready()
            if not ok then return false,why end
            local after=api.clock()
            if T.generation~=version or T.unloaded or T.startup_closed or pending or mounts_burned<1 or not next_preparation
                or not after or after<next_admitted_at or after-next_admitted_at>=60000 then
                return false,"Second terrain preflight changed or expired"
            end
            return true,why
        end))
        running=false
        local proof=next_onfoot and out[3]=="observed_onfoot"
            or not next_onfoot and finite(out[3]) and out[3]%1==0 and out[3]>=2
        if not out[1] or out.n~=3 or out[2]~=true or not proof then
            if not out[1] then T.startup_closed=true elseif out[3]~="pending" then next_preparation=false end
            return false,out[1] and out[3] or "Second terrain proof raised; no retry"
        end
        return true,out[3]
    end
    function object:request_stock_toggle(slot)
        if core and not pending then
            if running then cancel("reentrant stock request");return false,"Bike lifecycle operation already in progress" end
            running=true;local result=table.pack(core:request_stock_toggle(slot));running=false
            return table.unpack(result,1,result.n)
        end
        return admission("stock",slot)
    end
    function object:request_return()
        if T.unloaded or running or pending or not core or type(core.request_return)~="function" then
            return false,"Live Return owner unavailable"
        end
        running=true;local result=table.pack(pcall(core.request_return,core));running=false
        if not result[1] then return false,"Live Return raised; ordinary cleanup is still required" end
        return table.unpack(result,2,result.n)
    end
    function object:request_stop(why)
        if next_preparation and session_owner then session_owner:abort_preparation();next_preparation=false end
        if T.unloaded then return false,"Runtime is unloaded; SDK retains cleanup" end
        if core and not pending then
            local outer=running;running=true;local result=table.pack(core:request_stop(why));running=outer
            return table.unpack(result,1,result.n)
        end
        if pending or T.startup_pending then cancel(type(why)=="string" and #why>0 and #why<=200 and why or "explicit Stop") end
        return true
    end
    -- What the rider did, when a startup tick's read is refused for that alone; nil for anything else, which ends the
    -- intent as before. The Entry admits the first Mount on foot (504), so a rider read still standing ready at 100
    -- has got on the board (a read at 100 before as well differs only in its level, which give_back refuses), and a
    -- wipeout count that went up was counted by the game since. A count that went down or could not be read, or a
    -- change of both, is not known to be the rider's. Admission.facts gives wipeouts as a whole number or nil.
    local function startup_reason(observed)
        if not Admission.ready(observed) then return RIDER_NOT_READY end
        local before=T.admitted_facts
        if observed.state==100 and observed.wipeouts==before.wipeouts then return RIDER_ON_BOARD end
        if observed.state==before.state and before.wipeouts~=nil and observed.wipeouts~=nil
            and observed.wipeouts>before.wipeouts then return RIDER_WIPED_OUT end
        return nil
    end
    local function startup_tick(dt)
        local intent=pending
        if not finite(dt) or dt<=0 or dt>250 then cancel("invalid startup wall tick") end
        if pending then
            local now=api.clock()
            if not now or now-T.startup_admitted_at>=60000 then cancel("startup intent expired before acquisition")
            elseif T.startup_last_step_at and now<=T.startup_last_step_at then cancel("stalled or reversed startup wall tick")
            else T.startup_last_step_at=now end
        end
        if pending then
            local observed=api.facts()
            if not Admission.ready(observed) or not Admission.matches(T.admitted_facts,observed) then
                -- Down, off the ground, on the board or after a wipeout before Core is made: given back, as at admission.
                -- A Stop or an unload made from inside those reads (a call back into this owner) has already ended the
                -- intent and moved its generation on, and that end is kept. Every other end of it before here (the
                -- tick, the clock, a write in cancel) also goes through cancel, which moves the generation on.
                if intent.generation==T.generation and give_back(intent.kind,observed,startup_reason(observed)) then return end
                cancel("sampled startup readiness or bound direction changed")
            end
        end
        if pending and intent.generation==T.generation and not T.unloaded then
            while intent.index<=#intent.modules and loaded[intent.modules[intent.index]] do intent.index+=1 end
            local name=intent.modules[intent.index]
            if name then
                local ok,value=pcall(require,name)
                if not ok then cancel("startup dependency unavailable; no retry")
                elseif pending and intent.generation==T.generation then
                    loaded[name]=value;intent.index+=1
                    T.startup_loaded=(T.startup_loaded or 0)+1;T.startup_last=name
                    if name=="./bike_runtime_core" and not core then
                        if two_cycle then
                            session_owner=value.experimental_two_cycle_owner()
                            if not session_owner then cancel("private two-cycle owner unavailable");return end
                            T.experimental_session=1
                            core=session_owner:first(R,core_options(),T)
                            if not core then cancel("first private Core unavailable");return end
                        else core=value.new(R,core_options(),T) end
                        T.core_ready=true
                        T.core_instances=(T.core_instances or 0)+1
                    end
                end
            elseif intent.kind=="mount" and not T.backend_ready then
                if core:prepare_backend() then T.backend_ready=true else cancel("private backend preparation refused") end
            else
                pending=nil;T.startup_pending=false;T.startup_handoff=true
                T.gear_admission_at=math.floor(T.startup_admitted_at)
                local accepted,why
                if intent.kind=="mount" then
                    if intent.grade then accepted,why=core:request_mount(intent.slot,T,intent.grade)
                    else accepted,why=core:request_mount(intent.slot,T) end
                else accepted,why=core:request_stock_toggle(intent.slot,T) end
                T.startup_handoff=false;T.gear_admission_at=nil
                if not accepted and T.phase=="startup" then
                    T.phase=T.used and T.bike_cleanup_complete and "done" or "idle"
                    T.detail=why or "Deferred request refused"
                end
            end
        end
    end
    function object:step(dt)
        if running then cancel("reentrant lifecycle step");return status() end
        if not pending then
            if core then running=true;local result=core:step(dt);running=false;return result end
            return status()
        end
        running=true
        local ok=pcall(startup_tick,dt)
        if not ok then
            T.startup_handoff=false;T.gear_admission_at=nil
            cancel("startup exception; no retry")
        end
        running=false
        local result=status()
        result.startup=result.startup or {}
        result.startup.work_this_tick=true -- Detached scheduling fact: this step began with a pending intent.
        return result
    end
    function object:unload()
        if next_preparation and session_owner then session_owner:abort_preparation() end
        if T.unloaded then return status() end
        if core and not pending then local outer=running;running=true;local result=core:unload();running=outer;return result end
        cancel("unload before startup; no game authority acquired",true)
        return status()
    end
    return table.freeze(object)
end
function BikeRuntime.new(services,options)
    return new_runtime(services,options,false)
end
local experimental_manager_created=false
function BikeRuntime.new_experimental_two_cycle(services,options)
    if experimental_manager_created or vm_attempt_used then return nil,"VM already has a manager or consumed mount" end
    experimental_manager_created=true
    return new_runtime(services,options,true)
end
return table.freeze(BikeRuntime)
