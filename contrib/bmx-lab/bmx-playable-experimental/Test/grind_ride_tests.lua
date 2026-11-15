-- Real Ride, Mapping, Contact and ForceStage with a constructed narrow rail.
-- The transport models delayed receipts; these checks are not native grind evidence.
local Ride=require("./ride_runtime_qualified_fixture")
local Mapping=require("./ride_input_mapping")
local Contact=require("./contact_runtime")
local Stage=require("./force_stage")
local Forces=require("./forces")
local M=require("./force_math")
local G=require("./bike_geometry")
local Pegs=require("./peg_geometry")
local World=require("./sim_world")
local T={}
local h=Forces.native_seconds
local function clear() return {status="clear"} end
local function plane(from,to,y)
    if math.abs(to.y-from.y)<1e-9 then return clear() end
    local f=(y-from.y)/(to.y-from.y)
    if f<0 or f>1 then return clear() end
    return {status="hit",position=from+(to-from)*f,fraction=f,normal=vector.create(0,1,0),
        surface_velocity=vector.create(0,0,0),normal_available=true,surface_velocity_available=true,motion="measured"}
end
local function rail(side)
    local x=(Pegs.inner+Pegs.outer)*.5*(side=="right" and -1 or 1)
    return function(from,to)
        if math.abs(from.x-x)>.021 then return clear() end
        return plane(from,to,G.front_axle[2]-Pegs.radius)
    end
end
local function pose(y,speed)
    return {position={0,y or G.com[2],0},rotation={0,0,0,1},velocity={0,0,speed or 2}}
end
local function ground_pose() return pose(G.wheel_radius+G.com[2]-G.rear_axle[2]) end
-- held: models.held_score for the Ride (nil: its own held ledger).
local function harness(surface,held)
    local owner,incarnation,lease=newproxy(),newproxy(),newproxy()
    local w={serial=1000,time=1,submits={},requested={},samples={},by_serial={},batches={},acks={},
        surface=surface,adoptions=0,attempts=0}
    local api={}
    function api.probe_batch(epoch,plan,options)
        local record={serial=w.serial,count=#plan,native_casts=2*#plan}
        w.batches[#w.batches+1]=record
        assert(options.require_contact==true,"Ride requires measured contacts")
        if #plan==20 and w.peg_mode=="throw" then error("constructed peg query failure") end
        if #plan==20 and w.peg_mode=="stale" then return w.saved_peg_batch end
        local batch={status="available",epoch=epoch,native_casts=record.native_casts,budget_exhausted=false,
            local_actor_excluded=false,owned_bodies_excluded=true,requested_query_preset="camera",
            named_actor_categories_absent=true,rays={}}
        if #plan==20 and w.peg_mode=="unavailable" then
            batch.status="unavailable";batch.reason="contact_measurement_unavailable"
            return batch
        end
        for i,r in ipairs(plan) do batch.rays[i]=w.surface(r.from,r.to,#plan,i) end
        if #plan==20 then
            if w.peg_mode=="budget" then batch.budget_exhausted=true end
            if w.peg_mode=="unknown_normal" then
                for _,r in ipairs(batch.rays) do
                    if r.status=="hit" then r.normal=nil;r.normal_available=false end
                end
            end
            w.saved_peg_batch=batch
        end
        return batch
    end
    local sequence=5000
    function api.submit(epoch,command)
        w.attempts+=1
        assert(epoch==w.raw.epoch,"the command belongs to the observed body")
        if w.admission=="full" then return false,"force_pipeline_full" end
        if w.admission=="refused" then return false,"constructed_refusal" end
        if w.admission=="unknown" then error("constructed unknown admission") end
        sequence+=1
        w.submits[#w.submits+1]=command;w.by_serial[w.serial]=command
        w.requested[tostring(sequence)]=w.serial
        return true,nil,tostring(sequence)
    end
    function api.receipt(got)
        local at=assert(w.requested[got],"only exact accepted commands have receipts")
        if w.serial<=at then
            return {sequence=got,requested_serial=tostring(at),produced_serial="0",outcome="queued",
                force_attempted=false,torque_attempted=false,retained=false,quarantined=false,cleanup_disposition="none"}
        end
        -- Application is reported at N+1. Its confirming body sample only
        -- exists at N+2, so that earlier applied receipt has no successor yet.
        return {sequence=got,requested_serial=tostring(at),produced_serial=tostring(at+1),outcome="applied",
            force_attempted=true,torque_attempted=true,retained=false,quarantined=false,cleanup_disposition="none",
            successor=w.samples[at+2]}
    end
    function api.acknowledge(sequence)
        assert(w.requested[sequence] and not w.acks[sequence],"each exact receipt is acknowledged once")
        w.acks[sequence]=true
        return true
    end
    local stage=Stage.new()
    local force={hop_policy=stage.hop_policy,tuning=stage.tuning}
    function force.preview(_,...)
        w.controls=select(5,...)
        local model,candidate=stage:preview(...)
        -- Only the held-manual freshness case marks the forecast as a manual, a constructed flag Ride adopts.
        if model and model.valid and w.manual_model then model=table.clone(model);model.manual_active=true end
        -- Only the combined-cap case adds a residual after the real stage.
        -- It checks Ride's composition boundary, not a replacement force solver.
        if model and model.valid and w.extra then
            model=table.clone(model)
            for name,extra in pairs(w.extra) do
                local old=model[name]
                model[name]={old[1]+extra[1],old[2]+extra[2],old[3]+extra[3]}
            end
        end
        w.model=model
        return model,candidate
    end
    function force._adopt(_,...) w.adoptions+=1;return stage:_adopt(...) end
    function force.invalidate_continuity() return stage:invalidate_continuity() end
    function force.admit_measured(_,...) return stage:admit_measured(...) end
    function force.reset() return stage:reset() end
    w.mapping=Mapping.new()
    w.ride=Ride.new(api,{mapping=w.mapping,force=force,contact=Contact,held_score=held},{body_handle=owner,incarnation=incarnation})
    function w.step(body,quick,selection)
        w.serial+=1;w.time+=h
        local p,v,a=body.position,body.velocity or {0,0,0},body.angular_velocity or {0,0,0}
        w.raw={epoch=newproxy(),serial=tostring(w.serial),time=w.time,seconds=h,mass=G.mass,
            position=vector.create(p[1],p[2],p[3]),velocity=vector.create(v[1],v[2],v[3]),
            angular_velocity=vector.create(a[1],a[2],a[3]),inertia=vector.create(26,32,10),rotation=body.rotation}
        w.samples[w.serial]=w.raw
        local input_serial=w.serial-920
        w.source={input_ok=true,phase="capturing",generation=1,lease_handle=lease,
            sample={user=0,sequence="77",source_epoch="78",context_generation="79",observation_serial=tostring(input_serial),
                observed_ms=tostring(1000+math.floor((input_serial-80)*h*1000+.5)),packet=input_serial,
                pad={left_x=0,left_y=0,
                    right_x=(selection=="one_hand_left" or selection=="one_foot_left") and -1 or 0,
                    right_y=selection=="bar_left" and -1 or 0,
                    left_trigger=selection=="one_foot_left" and 1 or 0,right_trigger=0,
                    buttons={a=false,b=false,right_stick=quick==true,
                        lb=selection=="bar_left" or selection=="one_hand_left",rb=false}}}}
        return w.repeat_observation()
    end
    function w.repeat_observation()
        return w.ride:observe(w.source,w.raw,{now_ms=1000,focused=true,menu_open=false,loaded=true})
    end
    function w.integrate(body,quick)
        local out=w.step({position=body.center_of_mass,rotation=body.orientation,
            velocity=body.linear_velocity,angular_velocity=body.angular_velocity},quick)
        -- A command from N acts between N+1 and N+2. Current commands never
        -- move the same sample from which Ride chose them.
        local command=w.by_serial[w.serial-1]
        local packet={force={0,0,0},torque={0,0,0},hop_impulse={0,0,0}}
        if command then
            packet.force={command.force.x,command.force.y,command.force.z}
            packet.torque={command.torque.x,command.torque.y,command.torque.z}
            if command.impulse then packet.hop_impulse={command.impulse.x,command.impulse.y,command.impulse.z} end
        end
        return out,World.integrate(body,packet,Forces.tuning().gravity,h)
    end
    return w
end
function T.run()
    local cases,n=0,0
    local function check(ok,why) n+=1;assert(ok,why) end
    local function case(fn) cases+=1;fn() end
    local function riding(out) check(not out.stop_requested,"Ride continues: "..tostring(out.issue)) end
    local function no_score(out)
        check(out.mod_score and out.mod_score.banked_total==0 and out.mod_score.landed_combos==0
            and out.mod_score.pending_points==0 and not out.mod_score.active and out.mod_score.native_score==false,
            "peg support creates no catch, landing, or score")
    end
    case(function()
        local w=harness(function(from,to) return plane(from,to,0) end)
        for step=1,6 do
            local out=w.step(ground_pose());riding(out)
            -- Later forecasts include the preceding command, while this
            -- posed case keeps the measured wheel ray on the same floor.
            if step==1 then check(w.model.grounded==true,"initial wheel contact reaches the tire stage: "..tostring(out.issue)) end
            check(w.model.valid,"the tire stage remains valid: "..tostring(out.issue))
            check(not out.grind.active and out.grind.phase=="none","wheels do not become a peg grind")
        end
        for _,batch in ipairs(w.batches) do check(batch.count~=20,"grounded riding spends no peg query batch") end
    end)
    case(function()
        for _,side in ipairs({"left","right"}) do
            local w=harness(rail(side))
            local body={mass=G.mass,inertia_body={26,32,10},center_of_mass={0,G.com[2],0},
                orientation={0,0,0,1},linear_velocity={0,0,2},angular_velocity={0,0,0}}
            for step=1,3 do
                local out
                out,body=w.integrate(body);riding(out)
                check(out.grind.active and out.grind.side==side,"the measured peg pair owns support: "..side.." step "..step
                    .." phase "..tostring(out.grind.phase).." reason "..tostring(out.grind.reason).." issue "..tostring(out.issue))
                check(out.grind.support_steps==step and out.grind.phase==(step<3 and "peg_contact" or "double_peg"),
                    "the named grind needs three consecutive accepted contact steps")
                check(out.grind.accepted_sequence==tostring(5000+step) and out.grind.serial==tostring(w.serial),
                    "grind diagnostics identify the exact accepted command and observed body")
                check(out.grind.native_grind==false and out.grind.prediction_only==true and out.grind.wheel_grounded==false,
                    "authored peg support does not claim native grind or tire contact")
                check(w.model.grounded==false and not w.model.hop_applied,"the real tire stage remains airborne")
                no_score(out)
            end
        end
    end)
    case(function()
        -- A nonzero roll rate exposes airborne damping that a still peg fixture cannot.
        -- The existing transport remains constructed; this is not a native grind claim.
        for _,side in ipairs({"left","right"}) do
            local w=harness(rail(side))
            local spinning=pose();spinning.angular_velocity={0,0,.05}
            local held=w.step(spinning);riding(held)
            check(held.grind.active and held.grind.side==side,"fresh peg support owns the spinning response: "..side)
            check(not w.model.neutral_air_damping_active
                and M.length(w.model.air_damping_torque)==0,
                "the real Stage and kernel add no second damping torque to peg-owned rotation")
            check(w.controls.contact_rotation_reserved==true,"Ride marks the measured peg response as the rotation owner")
            check(not w.model.grounded and w.model.balance_support_mask==0,
                "the peg reservation never creates wheel support")
            local command=w.submits[#w.submits]
            check(vector.magnitude(command.force)<=15000 and vector.magnitude(command.torque)<=2000,
                "the combined spinning peg packet retains its existing caps")
            no_score(held)
            w.surface=clear
            local released=w.step(spinning);riding(released)
            check(not released.grind.active and w.controls.contact_rotation_reserved~=true,
                "a missing peg does not retain the contact owner's per-step reservation")
            check(w.model.neutral_air_damping_active and M.length(w.model.air_damping_torque)>0,
                "ordinary passive damping remains available on the first post-peg step")
            check(not w.model.grounded,"rail exit cannot manufacture a wheel landing")
            no_score(released)
        end
    end)
    case(function()
        local w=harness(rail());local out=w.step(pose());riding(out)
        local calls,casts,sizes=0,0,{}
        for _,batch in ipairs(w.batches) do
            calls+=1;casts+=batch.native_casts;sizes[batch.count]=true
        end
        check(sizes[2] and sizes[3] and sizes[20] and sizes[4],"wheels, rider tripwire, pegs and ahead drive all queried")
        check(calls<=4 and casts<=64,"all four owners share one native serial's query budget")
    end)
    case(function()
        for _,mode in ipairs({"unavailable","throw","unknown_normal","budget","stale"}) do
            local w=harness(rail());local first=w.step(pose());riding(first)
            check(first.grind.active,"failure containment starts from fresh measured support")
            w.peg_mode=mode
            local out=w.step(pose());riding(out)
            check(out.submitted==2 and w.adoptions==2,"a failed peg query leaves ordinary force acceptance running: "..mode)
            check(not out.grind.active and out.grind.phase=="none","old peg support is not held through "..mode)
            check(w.model.grounded==false,"a missing rail cannot manufacture tire grounding")
            no_score(out)
        end
    end)
    case(function()
        local w=harness(rail());local first=w.step(pose());riding(first)
        local calls,submits=#w.batches,#w.submits
        local repeated=w.repeat_observation();riding(repeated)
        check(#w.batches==calls and #w.submits==submits,"the same body sample cannot query or submit twice")
        check(repeated.grind.accepted_sequence==first.grind.accepted_sequence and repeated.grind.support_steps==1,
            "polling an old observation cannot advance the grind's accepted history")
    end)
    case(function()
        local w=harness(rail());riding(w.step(pose()))
        w.admission="full"
        local blocked=w.step(pose());riding(blocked)
        check(blocked.submitted==1 and w.adoptions==1,"an unaccepted force packet advances neither owner")
        check(not blocked.grind.active and blocked.grind.accepted_sequence==nil,"a refused preview is never presented as accepted support")
        w.admission=nil
        local recovered=w.step(pose());riding(recovered)
        check(recovered.grind.active and recovered.grind.support_steps==1 and recovered.grind.phase=="peg_contact",
            "a gap in accepted commands restarts the contact settling count")
    end)
    case(function()
        for _,mode in ipairs({"refused","unknown"}) do
            local w=harness(rail());w.admission=mode
            local out=w.step(pose())
            check(out.stop_requested and out.submitted==0 and w.adoptions==0,"failed force admission adopts no grind: "..mode)
            check(not out.grind.active and out.grind.accepted_sequence==nil,"failed admission exposes no accepted peg phase")
            check(out.unknown==(mode=="unknown"),"only uncertain command admission retains unknown debt")
        end
    end)
    case(function()
        local w=harness(rail())
        local body={mass=G.mass,inertia_body={26,32,10},center_of_mass={0,G.com[2],0},
            orientation={0,0,0,1},linear_velocity={0,0,2},angular_velocity={0,0,0}}
        local primed
        primed,body=w.integrate(body);riding(primed)
        check(primed.grind.active,"the independently integrated hop starts from measured peg support")
        -- The next body includes gravity while the first accepted packet is
        -- still pending. Holding the old pose would instead make its forecast
        -- open under that packet and correctly refuse a new hop.
        local popped
        popped,body=w.integrate(body,true);riding(popped)
        check(popped.grind.phase=="hop_out" and popped.grind.hop_applied==true and not popped.grind.active,
            "fresh R3 leaves the measured pegs")
        check(w.controls.contact_rotation_reserved==true and not w.model.neutral_air_damping_active
            and M.length(w.model.air_damping_torque)==0,"the peg-hop response owns rotation for this one packet")
        local hop=w.submits[#w.submits]
        check(hop.impulse_id==1 and hop.impulse and hop.impulse.y>0,"the peg pop has one receipt-owned impulse ID")
        check(w.mapping:status().pending_hop.id==1,"the accepted hop stays owned until its application receipt")
        w.surface=clear
        local out
        for _=1,5 do out,body=w.integrate(body,true);riding(out) end
        check(w.controls.contact_rotation_reserved~=true,"post-hop air steps retain no peg-contact reservation")
        local impulses=0
        for _,command in ipairs(w.submits) do if command.impulse then impulses+=1 end end
        check(impulses==1,"holding R3 through loss of support cannot send the impulse again")
        check(w.acks["5002"]==true and out.hop_disposition and out.hop_disposition.id==1
            and out.hop_disposition.disposition=="accepted" and out.hop_disposition.confirmed==true,
            "the exact peg-hop application receipt is acknowledged and retires its input")
        local mapping=w.mapping:status()
        check(mapping.pending_hop==nil and mapping.last_retired.event.id==1 and mapping.last_retired.disposition=="accepted",
            "receipt cleanup leaves no hop intent to replay")
        check(w.model.grounded==false,"peg-hop cleanup never sets tire grounding")
        no_score(out)
    end)
    case(function()
        -- Current geometric touches can coexist with an opening command-time
        -- prediction. This intentionally holds the next measured body fixed;
        -- the pending support packet, not a stale ray, makes its forecast rise.
        local w=harness(rail())
        local primed=w.step(pose());riding(primed)
        check(primed.grind.active,"the opening-forecast refusal starts with an accepted peg packet")
        local out=w.step(pose(),true);riding(out)
        local impulses=0
        for _,command in ipairs(w.submits) do if command.impulse then impulses+=1 end end
        check(impulses==0 and not out.grind.hop_applied and out.grind.phase~="hop_out",
            "fresh R3 cannot pop from a measured touch whose pending packet opens both pegs")
        check(out.hop_disposition and out.hop_disposition.id==1 and out.hop_disposition.disposition=="suppressed"
            and out.hop_disposition.confirmed==true and w.mapping:status().pending_hop==nil,
            "the normal input owner retires the refused hop without an impulse receipt")
        no_score(out)
    end)
    case(function()
        local w=harness(function(from,to) return plane(from,to,0) end)
        local body={mass=G.mass,inertia_body={26,32,10},center_of_mass=ground_pose().position,
            orientation={0,0,0,1},linear_velocity={0,0,2},angular_velocity={0,0,0}}
        local out
        out,body=w.integrate(body);riding(out)
        out,body=w.integrate(body,true);riding(out)
        local command=w.submits[#w.submits]
        check(command.impulse and command.impulse_id==1 and w.model.hop_applied,"ordinary wheel R3 still reaches the tire hop: "
            ..tostring(out.issue).." disposition "..tostring(out.hop_disposition and out.hop_disposition.disposition))
        check(not out.grind.active and out.grind.phase=="none","wheel hopping creates no peg phase")
        no_score(out)
    end)
    case(function()
        -- Unlike the posed acceptance cases above, these bodies move under
        -- the actual accepted packets with the same one-interval command delay.
        for _,descent in ipairs({1,2,3}) do
            local w=harness(rail())
            local body={mass=G.mass,inertia_body={26,32,10},center_of_mass={0,G.com[2]+.12,0},
                orientation={0,0,0,1},linear_velocity={0,-descent,2},angular_velocity={0,0,0}}
            local touched,named,minimum=false,false,math.huge
            for step=1,60 do
                local out
                out,body=w.integrate(body);riding(out)
                touched=touched or out.grind.phase=="peg_contact"
                named=named or out.grind.phase=="double_peg"
                if step<=35 then
                    local pegs=Pegs.world(body,out.presentation_pose)
                    minimum=math.min(minimum,pegs.front_left.center[2]-G.front_axle[2],pegs.rear_left.center[2]-G.rear_axle[2])
                end
                no_score(out)
            end
            check(touched and named,"real Ride catches and settles a delayed "..descent.." m/s descent")
            check(minimum>=-.0041,"the delayed peg descent stays clear of native frame penetration: "..tostring(minimum))
        end
    end)
    case(function()
        for _,extra in ipairs({{force={15001,0,0}},{torque={2001,0,0}}}) do
            local w=harness(rail());w.extra=extra
            local out=w.step(pose());riding(out)
            check(w.model.valid,"the real stage produced the residual used at the composition boundary")
            check(w.attempts==0 and out.submitted==0 and w.adoptions==0,
                "the complete peg command above its force or torque cap never reaches native admission")
            check(not out.grind.active and out.grind.accepted_sequence==nil,
                "discarding the combined packet does not adopt its peg support")
        end
    end)
    case(function()
        for _,selection in ipairs({"one_hand_left","one_foot_left"}) do
            local w=harness(function(from,to) return plane(from,to,0) end)
            for _=1,4 do riding(w.step(ground_pose())) end
            w.surface=clear
            local air=pose(G.com[2]+.2)
            riding(w.step(air));riding(w.step(air))
            local released
            for _=1,13 do released=w.step(air,nil,selection);riding(released) end
            local release=selection=="one_hand_left" and "release_left_hand" or "release_left_foot"
            check((released.presentation_pose[release] or 0)>0,
                "an accepted authored release exists before peg contact: "..selection)
            local sequence=released.model.accepted_barspin.accepted_sequence
            local function cleared(out)
                for _,name in ipairs({"barspin_release","tailwhip_release","release_left_hand",
                    "release_right_hand","release_left_foot","release_right_foot"}) do
                    if out.presentation_pose[name]~=nil and out.presentation_pose[name]~=0 then return false end
                end
                return out.presentation_pose.barspin==0 and out.presentation_pose.tailwhip==0
                    and out.presentation_trick==nil
            end
            w.surface=rail();w.admission="full"
            local blocked=w.step(pose());riding(blocked)
            check(cleared(blocked),"a measured peg candidate clears releases even before force admission")
            check(blocked.model.barspin_issue=="peg_support_interrupts_air_tricks"
                and blocked.model.accepted_barspin.accepted_sequence==sequence,
                "peg interruption preserves the accepted-sequence high-water mark without adopting a trick")
            no_score(blocked)
            w.admission=nil
            -- Keep the measured body moving under accepted packets. Holding its
            -- velocity at zero would turn prior support into an opening forecast.
            local rail_body={mass=G.mass,inertia_body={26,32,10},center_of_mass={0,G.com[2],0},
                orientation={0,0,0,1},linear_velocity={0,0,2},angular_velocity={0,0,0}}
            for _=1,3 do
                local on_rail
                on_rail,rail_body=w.integrate(rail_body);riding(on_rail)
                check(on_rail.grind.active and cleared(on_rail),
                    "accepted peg support cannot retain a release or manufacture an authored catch")
                no_score(on_rail)
            end
            w.surface=clear
            local left=w.step(air);riding(left)
            check(left.model.barspin_issue=="neutral_ground_prime_required" and cleared(left),
                "the first post-rail successor waits for a wheel prime instead of refusing an old frame gap")
            no_score(left)
            for _=1,3 do
                local unprimed=w.step(air,nil,"bar_left");riding(unprimed)
                check(unprimed.model.barspin_issue=="neutral_ground_prime_required" and cleared(unprimed),
                    "rail exit alone cannot rearm an authored air trick")
                no_score(unprimed)
            end
            w.surface=function(from,to) return plane(from,to,0) end
            for _=1,4 do
                local grounded=w.step(ground_pose());riding(grounded)
                check(grounded.model.barspin_issue=="predictive_accepted",
                    "fresh neutral wheel support can adopt the new prime")
                no_score(grounded)
            end
            w.surface=clear
            riding(w.step(air));riding(w.step(air));riding(w.step(air,nil,"bar_left"))
            local caught=false
            for _=1,40 do
                local out=w.step(air);riding(out)
                local event=out.presentation_trick and out.presentation_trick.authored_events
                if event then
                    check(event[1].channel=="barspin" and event[1].native_catch==false,
                        "a separately primed post-grind air interval may complete a fresh authored catch")
                    caught=true;break
                end
            end
            check(caught,"peg support does not permanently disable later authored catches: "..selection)
        end
    end)
    case(function()
        -- Peg support held on the rail shows a held grind on Ride's own held ledger, while the air points stay at
        -- nothing. The body slides along the rail at about 2 m/s, integrated as in the case above.
        local w=harness(rail())
        local body={mass=G.mass,inertia_body={26,32,10},center_of_mass={0,G.com[2],0},
            orientation={0,0,0,1},linear_velocity={0,0,2},angular_velocity={0,0,0}}
        local shown
        for step=1,40 do
            local out
            out,body=w.integrate(body);riding(out)
            check(out.grind.active,"the pegs carry the bike: step "..step)
            no_score(out)
            check(type(out.held_score)=="table" and out.held_score.native_score==false,"Ride's status has the held view")
            if not shown and out.held_score.started==1 then shown=step end
        end
        local held=w.ride:status().held_score
        -- The first step's grind is adopted with its command, and the held ledger sees it from the second step on.
        check(shown==16 and held.kind_name=="Double Peg Grind" and held.rows[1].name=="Double Peg Grind"
            and held.pending_points>=60 and held.holding and held.banked_count==0,
            "peg support makes held_score.started rise 15 steps after the first: "..tostring(shown))
    end)
    -- A held ledger that records what Ride gives it each frame.
    local function spy(w_of)
        local s={frames={}}
        function s.step(_,time,seconds,grounded,front,rear,gspeed,manual,nose,touch,rspeed,peg_hop,crash,verdict)
            local w=w_of()
            s.frames[#s.frames+1]={touch=touch,manual=manual,nose=nose,rspeed=rspeed,peg_hop=peg_hop,grounded=grounded,
                crash=crash,verdict=verdict,serial=w.raw and w.raw.serial,grind_reason=w.ride:status().grind.reason}
            return true
        end
        function s.lose() end
        function s.view() return {scope="authored_mod_held_score_only",native_score=false} end
        return s
    end
    case(function()
        -- held_sees_adopted_grind: the accepted grind of the step before reaches the held ledger as touch, although
        -- Ride's grind_state has already been reset to awaiting_acceptance when score_frame runs.
        local w
        local s=spy(function() return w end)
        w=harness(rail(),s)
        local body={mass=G.mass,inertia_body={26,32,10},center_of_mass={0,G.com[2],0},
            orientation={0,0,0,1},linear_velocity={0,0,2},angular_velocity={0,0,0}}
        for _=1,6 do
            local out
            out,body=w.integrate(body);riding(out)
        end
        check(#s.frames==6,"one held frame a step: "..#s.frames)
        check(s.frames[1].touch==false,"the first step has no accepted grind before it")
        for i=2,6 do
            local frame=s.frames[i]
            check(frame.touch==true and frame.grind_reason=="awaiting_acceptance" and not frame.grounded
                and frame.rspeed>1 and frame.rspeed<=12 and frame.manual==false and frame.crash==false,
                "step "..i.." sees the adopted grind")
        end
        -- The landing producer has seen no ground yet, so it answers landed on these airborne frames (its air
        -- observations have failed); Ride passes no verdict for them.
        for i=1,6 do check(s.frames[i].verdict==0,"no verdict on airborne frame "..i) end
        -- held_stale_adoption_ignored: steps that send nothing adopt nothing; past 2 of them the old touch is stale.
        w.admission="full"
        for i=1,3 do
            local out
            out,body=w.integrate(body);riding(out)
            local frame=s.frames[#s.frames]
            if i<=2 then check(frame.touch==true,"unsent step "..i..": the last adoption is still fresh")
            else check(frame.touch==false and frame.manual==false and frame.nose==false,"unsent step 3: stale, so no touch") end
        end
        -- The same for the accepted step's manual flag (constructed on the forecast here): fresh for two unsent
        -- steps, then stale.
        local m
        local t=spy(function() return m end)
        m=harness(rail(),t);m.manual_model=true
        body={mass=G.mass,inertia_body={26,32,10},center_of_mass={0,G.com[2],0},
            orientation={0,0,0,1},linear_velocity={0,0,2},angular_velocity={0,0,0}}
        for _=1,3 do
            local out
            out,body=m.integrate(body);riding(out)
        end
        check(t.frames[1].manual==false and t.frames[2].manual==true and t.frames[3].manual==true,"the adopted manual flag reaches the ledger")
        m.admission="full"
        for i=1,3 do
            local out
            out,body=m.integrate(body);riding(out)
            check(t.frames[#t.frames].manual==(i<=2),"unsent step "..i..": the manual flag is "..(i<=2 and "fresh" or "stale"))
        end
    end)
    return {cases=cases,assertions=n,native_authority=false,constructed=true}
end
return T
