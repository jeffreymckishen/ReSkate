-- Constructed per-read body/ray/receipt records only, not native qualification.
-- The producer, rather than this fixture, computes every landing-quality field.
local Landing=require("./measured_landing")
local Score=require("./score_runtime")
local Forces=require("./forces")
local G=require("./bike_geometry")
local M=require("./force_math")
local Frame=require("./frame_identity")
local Tests={}
local H=Forces.native_seconds
local function fixture()
    local owner,lease=newproxy(),newproxy()
    local f={producer=Landing.new(),score=Score.new()}
    function f:at(n,height,steer,options)
        options=options or {}
        steer=steer or 0 -- Fixture choice only; producer has no default.
        local tangent=options.tangent or {0,0,2}
        local angular=options.angular or {0,0,0}
        local surface=options.surface or {0,0,0}
        local epoch=newproxy()
        local y=G.com[2]-math.min(G.front_axle[2],G.rear_axle[2])+G.wheel_radius+(height or 0)
        local body={mass=106,inertia_body={26,32,10},center_of_mass={tangent[1]*n*H,y,tangent[3]*n*H},orientation={0,0,0,1},
            linear_velocity=M.copy(tangent),angular_velocity=M.copy(angular)}
        local sample={epoch=epoch,serial=tostring(100+n),time=10+n*H,seconds=H,mass=106,
            inertia={x=26,y=32,z=10},position={x=body.center_of_mass[1],y=y,z=body.center_of_mass[3]},
            velocity={x=tangent[1],y=tangent[2],z=tangent[3]},
            angular_velocity={x=angular[1],y=angular[2],z=angular[3]},rotation={0,0,0,1}}
        local source={lease_handle=lease,generation=1,user=0,sequence="7",source_epoch="8",context_generation="9",
            observation_serial=tostring(500+n),observed_ms=tostring(1000+n),packet=n}
        local frame={valid=true,fresh=true,body_handle=owner,physics_epoch=epoch,serial=sample.serial,time=sample.time,
            seconds=H,sample=sample,body=body,source=source,
            owner={body_handle=owner,lease_handle=lease},gates={focused=true,menu_open=false}}
        local contact={samples={},decoded={valid=true,status="available",binding={body_handle=owner,physics_epoch=epoch,lease_handle=lease},
            frame={serial=frame.serial,time=frame.time,seconds=H,source=source},rays={},
            query={epoch_matches=true,measurements_complete=true,owned_bodies_excluded=true,budget_exhausted=false,
                actor_lane="identity",local_actor_excluded=true}},grounded=false}
        for i,axle in ipairs({G.front_axle_at(G,steer),G.rear_axle})do
            local center=M.add(body.center_of_mass,M.sub(axle,G.com))
            local point={center[1],0,center[3]}
            contact.samples[i]={contact={status="hit",point=point,normal={0,1,0},forward={0,0,1},surface_velocity=M.copy(surface)},
                separation=center[2]-G.wheel_radius,wheel_center=center,wheel_radius=G.wheel_radius,
                verified_plane=false,balance_normal_available=false}
            contact.decoded.rays[i]={status="hit",position=point,normal={0,1,0},surface_velocity=M.copy(surface),
                normal_available=true,surface_velocity_available=true,motion="measured"}
            contact.grounded=contact.grounded or Forces.eligible_support(body,contact.samples[i],.005,.10)
        end
        contact.support={known=true,grounded_known=true,grounded=contact.grounded,epoch=epoch,
            provenance="measured_rays_authored_wheel_geometry",native_collision_contact=false,
            actor_lane="identity",actor_tripwire="not_required_identity_lane",landing_quality_available=false}
        -- A different per-read token is expected. Serial/time and all physical
        -- values, not token equality, correlate this observation to the frame.
        local successor=table.clone(sample);successor.epoch=newproxy()
        local request={sequence=tostring(1000+n-2),serial=tostring(100+n-2),time=10+(n-2)*H,seconds=H}
        local row={sequence=request.sequence,requested_serial=request.serial,produced_serial=tostring(100+n-1),
            outcome="applied",force_attempted=true,torque_attempted=true,retained=false,quarantined=false,
            cleanup_disposition="none",successor=successor}
        return frame,contact,{authored_steer=steer,applied_successors={{request=request,receipt=row}}}
    end
    function f:catch(frame)
        return {valid=true,scope="predictive_accepted_ray_barspin_only",realized=false,completion_qualified=false,
            serial=frame.serial,accepted_sequence="1002",authored_events={{kind="authored_channel_catch",
                scope="mod_authored_accepted_step",channel="barspin",direction=1,catch_phase="regrip_complete",
                authored_completion=true,body_serial=frame.serial,accepted_sequence="1002",
                source_observation_serial=frame.source.observation_serial,prediction_only=true,
                native_application="unobserved",native_application_observed=false,native_catch=false,native_landing=false,
                landing_quality_available=false,completion_qualified=false}}}
    end
    return f
end
function Tests.run()
    local n,cases=0,0
    local function check(ok,why)n+=1;assert(ok,why)end
    -- The unchanged RED draft is kept beside this candidate. These cases
    -- specify the v2 near-rest policy against the actual producer.
    for _,speed in ipairs({0,1e-10,.1}) do
        cases+=1
        local f=fixture()
        local quality
        for i=0,7 do
            local frame,contact,proofs=f:at(i,(i==1 or i==2) and .2 or 0,0,{tangent={0,0,speed}})
            local result=f.producer:step(frame,contact,proofs)
            if i<7 then check(not (result.quality and result.quality.qualified),"low-speed landing cannot qualify before the original settle interval") end
            if result.quality and result.quality.qualified then quality=result.quality end
        end
        check(quality~=nil,"a fully measured quiet landing at tangent speed "..tostring(speed).." must qualify")
        check(quality.scope=="measured_mod_landing_v2" and quality.heading_available==false
            and quality.heading_source=="not_applicable_low_tangent_speed" and quality.heading_cos==nil,
            "low-speed qualification explicitly makes travel alignment unavailable without inventing a cosine")
        check(math.abs(quality.tangent_speed-speed)<1e-12 and quality.settled_peak_angular_speed==0,
            "low-speed quality retains measured tangent speed and the whole stable-window angular bound")
        check(quality.settled_samples==5 and math.abs(quality.settled_seconds-4*H)<1e-6,
            "zero and negligible speed retain the original five-sample 60ms settle")
    end
    for _,speed in ipairs({.100001,2}) do
        cases+=1
        local f=fixture()
        local refused=false
        for i=0,8 do
            local frame,contact,proofs=f:at(i,(i==1 or i==2) and .2 or 0,0,{tangent={speed,0,0}})
            local result=f.producer:step(frame,contact,proofs)
            check(not (result.quality and result.quality.qualified),"sideways travel above the low-speed boundary cannot qualify")
            if result.issue=="measured_landing_outside_mod_thresholds" then refused=true end
        end
        check(refused,"sideways travel above .1m/s retains the original measured heading refusal")
    end
    cases+=1 do
        local f=fixture()
        local qualified
        for i=0,11 do
            local spinning=i>=3 and i<=6
            local frame,contact,proofs=f:at(i,(i==1 or i==2) and .2 or 0,0,
                {tangent={0,0,0},angular={0,spinning and .250001 or 0,0}})
            local result=f.producer:step(frame,contact,proofs)
            if spinning then
                check(result.phase=="settling" and not result.landed,"near-stationary spin resets settlement without losing the tracked air interval")
            end
            if i<11 then check(not (result.quality and result.quality.qualified),"a fast spin cannot donate quiet samples to a later stable window") end
            if result.quality and result.quality.qualified then qualified=result.quality end
        end
        check(qualified and qualified.settled_samples==5 and math.abs(qualified.settled_seconds-4*H)<1e-6
            and qualified.settled_peak_angular_speed==0,"five new quiet samples qualify only after the spin ends")
    end
    cases+=1 do
        local f=fixture()
        local quality
        for i=0,7 do
            local frame,contact,proofs=f:at(i,(i==1 or i==2) and .2 or 0,0,
                {tangent={0,0,0},angular={0,.25,0}})
            local result=f.producer:step(frame,contact,proofs)
            if result.quality and result.quality.qualified then quality=result.quality end
        end
        check(quality and math.abs(quality.settled_peak_angular_speed-.25)<1e-12,
            "the exact .25rad/s angular boundary remains eligible with every other measured gate")
    end
    cases+=1 do
        local f=fixture()
        local unavailable=false
        for i=0,8 do
            local frame,contact,proofs=f:at(i,(i==1 or i==2) and .2 or 0,0,{tangent={0,0,.05}})
            if i==4 then proofs.applied_successors={} end
            local result=f.producer:step(frame,contact,proofs)
            check(not (result.quality and result.quality.qualified),"low speed cannot replace a missing actual application witness")
            if i==4 then
                unavailable=result.landed and result.quality and not result.quality.available
                    and result.issue=="current_applied_successor_unavailable"
            end
        end
        check(unavailable,"low-speed settlement preserves the exact missing-application refusal")
    end
    cases+=1 do
        local f=fixture()
        local quality
        for i=0,7 do
            local frame,contact,proofs=f:at(i,(i==1 or i==2) and .2 or 0,0,
                {tangent={0,0,2},surface={0,0,2}})
            local result=f.producer:step(frame,contact,proofs)
            if result.quality and result.quality.qualified then quality=result.quality end
        end
        check(quality and quality.heading_available==false and quality.heading_cos==nil and quality.tangent_speed==0,
            "the near-rest branch uses measured support-relative travel rather than world speed")
    end
    cases+=1 do
        local f=fixture()
        local quality
        for i=0,7 do
            local frame,contact,proofs=f:at(i,(i==1 or i==2) and .2 or 0,0,
                {tangent={0,0,2},angular={0,.5,0}})
            local result=f.producer:step(frame,contact,proofs)
            if result.quality and result.quality.qualified then quality=result.quality end
        end
        check(quality and quality.heading_available==true and quality.heading_cos==1
            and math.abs(quality.settled_peak_angular_speed-.5)<1e-12,
            "moving measured alignment retains its original eligibility during a turn above the near-rest quiet threshold")
    end
    cases+=1 do
        local f=fixture()
        local quality
        for i=0,7 do
            local frame,contact,proofs=f:at(i,(i==1 or i==2) and .2 or 0,0,
                {tangent={0,0,i==3 and 2 or 0},angular={0,i==3 and .2 or 0,0}})
            local result=f.producer:step(frame,contact,proofs)
            if result.quality and result.quality.qualified then quality=result.quality end
        end
        check(quality and quality.heading_available==false and math.abs(quality.settled_peak_angular_speed-.2)<1e-12,
            "the quiet stable-window peak includes earlier measured moving samples")
    end
    cases+=1 do
        local f=fixture()
        local quality
        for i=0,9 do
            local frame,contact,proofs=f:at(i,(i==1 or i==2) and .2 or 0,0,
                {tangent={0,0,i==3 and 2 or 0},angular={0,i==3 and .3 or 0,0}})
            local result=f.producer:step(frame,contact,proofs)
            if i<9 then check(not (result.quality and result.quality.qualified),"entering near-rest cannot forget an earlier fast stable-window sample") end
            if result.quality and result.quality.qualified then quality=result.quality end
        end
        check(quality and quality.settled_samples==5 and quality.settled_peak_angular_speed==0,
            "crossing from a moving spin starts a wholly new quiet stable window")
    end
    cases+=1 do
        local f=fixture()
        local expired=false
        for i=0,40 do
            local frame,contact,proofs=f:at(i,(i==1 or i==2) and .2 or 0,0,
                {tangent={0,0,0},angular={0,i>=3 and i<=35 and .3 or 0,0}})
            local result=f.producer:step(frame,contact,proofs)
            check(not (result.quality and result.quality.qualified),"spin resets and later quiet ground cannot extend or resurrect the original settle window")
            if result.issue=="landing_settle_window_expired" then expired=true end
        end
        check(expired,"the unchanged first-contact .5s deadline still expires a continuous near-rest spin")
    end
    cases+=1 do
        for _,missing in ipairs({"velocity","angular_velocity"}) do
            local f=fixture()
            local frame,contact,proofs=f:at(0,0,0,{tangent={0,0,0}})
            if missing=="velocity" then frame.body.linear_velocity=nil else frame.body.angular_velocity=nil end
            local result=f.producer:step(frame,contact,proofs)
            check(result.phase=="unavailable" and result.landed and result.quality
                and result.quality.available==false and result.quality.qualified==false
                and result.issue=="body_alias_mismatch",
                "near-rest qualification still refuses missing measured "..missing)
            frame,contact,proofs=f:at(1,0,0,{tangent={0,0,0}})
            result=f.producer:step(frame,contact,proofs)
            check(result.phase=="stopped" and not result.landed and result.quality==nil,
                "a fresh valid frame cannot resume the owner after missing measured "..missing)
        end
    end
    cases+=1 do
        local f=fixture()
        local last_frame,last_contact,last_proofs,qualified
        for i=0,7 do
            local frame,contact,proofs=f:at(i,(i==1 or i==2) and .2 or 0,.4)
            if i==4 then check(f.score:observe(frame,proofs.applied_successors[1].receipt),"exact observed command successor confirms catch's underlying command") end
            local result=f.producer:step(frame,contact,proofs)
            if i==2 then
                check(result.accepting_catches,"only current fully tracked air admits authored catches")
                check(f.score:queue(frame,f:catch(frame)),"queue one authored catch during measured air")
            end
            if i<7 then check(not result.landed,"air/recontact/pending settle cannot credit early at sample"..i) end
            if result.landed then
                check(result.phase=="landed" and result.quality.available and result.quality.qualified,"producer concludes only after bounded measured settle")
                check(f.score:land(frame,result.quality),"the producer's actual computed record satisfies the frozen ledger contract")
                qualified=result.quality
            end
            check(contact.support.landing_quality_available==false,"producer never relabels the original ray adapter's quality flag")
            last_frame,last_contact,last_proofs=frame,contact,proofs
        end
        check(qualified and qualified.settled_samples==5 and math.abs(qualified.settled_seconds-4*H)<1e-6,
            "five distinct supported observations provide four actual intervals over60ms")
        check(qualified.body_up_alignment==1 and qualified.support_up_alignment==1 and qualified.heading_cos==1
            and qualified.closing_normal_speed==0 and qualified.native_landing==false,"quality derives measured body/normal/travel values")
        check(qualified.scope=="measured_mod_landing_v2" and qualified.heading_available==true
            and qualified.heading_source=="measured_support_relative_tangent" and qualified.tangent_speed==2,
            "moving quality explicitly retains its measured heading and support-relative tangent speed")
        check(f.score:view().banked_total==300 and f.score:view().landed_combos==1,"one authored local credit, never native score")
        check(not f.producer:step(last_frame,last_contact,last_proofs).landed,"duplicate body cannot emit a second landing")
        check(f.score:view().banked_total==300,"no duplicate or time-only credit")
    end
    cases+=1 do
        local f=fixture()
        local saw_unavailable=false
        for i=0,8 do
            local frame,contact,proofs=f:at(i,(i>=1 and i<=3) and .2 or 0)
            if i==3 then proofs={authored_steer=0,applied_successors={}} end
            local result=f.producer:step(frame,contact,proofs)
            if i==2 then
                check(result.accepting_catches and f.score:queue(frame,f:catch(frame)),"tracked air queues a pending edge before observation loss")
            end
            if i>=3 then check(not result.accepting_catches,"failed air and recontact cannot admit a later catch") end
            if result.landed then
                check(result.quality.available==false,"missing applied successor cannot be replaced by prediction or later proof")
                f.score:land(frame,result.quality);saw_unavailable=true
            end
            if i==4 then check(not f.score:observe(frame,proofs.applied_successors[1].receipt),"late observed command cannot resurrect lost air") end
        end
        check(saw_unavailable and f.score:view().banked_total==0 and not f.score:view().active,
            "incomplete air is lost and later stable contact cannot resurrect it")
    end
    cases+=1 do
        local f=fixture()
        local frame,contact,proofs=f:at(0,0);f.producer:step(frame,contact,proofs)
        frame,contact,proofs=f:at(1,.2)
        proofs.applied_successors[1].receipt.successor.velocity={x=1,y=0,z=2}
        local changed=f.producer:step(frame,contact,proofs)
        check(changed.landed and changed.quality.available==false and changed.issue=="application_successor_changed",
            "applied flags and matching serial cannot hide a different measured body")
        check(f.producer:cancel("recovery"),"actual owner recovery permanently cancels producer")
        frame,contact,proofs=f:at(2,0)
        local stopped=f.producer:step(frame,contact,proofs)
        check(stopped.phase=="stopped" and not stopped.landed,"cancelled owner never credits a later contact")
    end
    cases+=1 do
        local f=fixture()
        local frame,contact,proofs=f:at(0,0,.4)
        proofs.authored_steer=nil
        local missing=f.producer:step(frame,contact,proofs)
        check(missing.landed and not missing.quality.available and missing.issue=="authored_probe_geometry_unavailable",
            "missing current accepted steer cannot silently become neutral geometry")
        frame,contact,proofs=f:at(1,0,.4)
        proofs.authored_steer=0
        local wrong=f.producer:step(frame,contact,proofs)
        check(wrong.landed and not wrong.quality.available and wrong.issue=="measured_geometry_mismatch",
            "a straight-center assertion cannot qualify a current steered-center query")
    end
    cases+=1 do
        -- A row Ride holds at a depth the kernel admits still answers to the ray it came from.
        local f=fixture()
        local frame,contact,proofs=f:at(0,-.15)
        for _,sample in ipairs(contact.samples)do
            sample.ray_point,sample.ray_separation=sample.contact.point,sample.separation
            sample.separation=-.095
            sample.contact.point=M.sub(sample.wheel_center,{0,G.wheel_radius-.095,0})
        end
        contact.grounded=true;contact.support.grounded=true
        local result=f.producer:step(frame,contact,proofs)
        check(result.issue=="none" and not result.landed,"a wheel held on a kerb is measured, not a broken geometry: "..tostring(result.issue))
    end
    cases+=1 do
        local f=fixture()
        local raw=f:at(0,0)
        local projected=assert(Frame.copy(raw))
        check(not rawequal(projected,raw) and not table.isfrozen(raw),"a caller frame is projected without freezing its owner")
        check(table.isfrozen(projected) and table.isfrozen(projected.sample.position)
            and table.isfrozen(projected.body.center_of_mass) and table.isfrozen(projected.source)
            and table.isfrozen(projected.owner) and table.isfrozen(projected.gates),"the retained projection is immutable through its contract fields")
        check(rawequal(Frame.copy(projected),projected),"an owned immutable projection can be retained without changing its identity")
        raw.body.center_of_mass[1]=42;raw.sample.position.x=42
        local changed=assert(Frame.copy(raw))
        check(projected.body.center_of_mass[1]==0 and changed.body.center_of_mass[1]==42,
            "a later caller mutation cannot alter a retained projection or reuse its old values")
    end
    cases+=1 do
        local f=fixture()
        local raw=f:at(0,0)
        raw.canonical=true;raw.validated=true;raw.produced=true
        table.freeze(raw)
        local first=assert(Frame.copy(raw))
        check(not rawequal(first,raw) and first.canonical==nil and first.validated==nil and first.produced==nil,
            "caller flags and a frozen outer table do not establish projection provenance")
        raw.body.linear_velocity[3]=7;raw.sample.velocity.z=7
        local changed=assert(Frame.copy(raw))
        check(first.body.linear_velocity[3]==2 and changed.body.linear_velocity[3]==7,
            "mutable children of a frozen caller frame are revalidated and detached")
        raw.body.mass=105
        local invalid,why=Frame.copy(raw)
        check(invalid==nil and why=="body_alias_mismatch","a retained outer identity cannot hide a later invalid body alias")
    end
    cases+=1 do
        local function frozen_tree(value)
            if type(value)=="table" then
                for _,child in value do frozen_tree(child) end
                table.freeze(value)
            end
            return value
        end
        local f=fixture()
        local raw=frozen_tree(f:at(0,0))
        check(not rawequal(assert(Frame.copy(raw)),raw),"even a fully frozen arbitrary frame still receives the contract projection")
        local forged=f:at(0,0)
        forged.canonical=true;forged.sample.time+=H
        frozen_tree(forged)
        local invalid,why=Frame.copy(forged)
        check(invalid==nil and why=="sample_alias_mismatch","fully frozen forged provenance cannot bypass sample alias validation")
    end
    cases+=1 do
        local f=fixture()
        local previous=assert(Frame.copy(f:at(0,0)))
        local current=assert(Frame.copy(f:at(1,0)))
        local step=Frame.classify(previous,current)
        check(step.kind=="successor" and step.serial_delta==1 and math.abs(step.physical_elapsed-H)<1e-6,
            "retained projections preserve measured successor chronology")
        local reread=assert(Frame.copy(f:at(1,0)))
        check(Frame.classify(current,reread).kind=="duplicate","a fresh read token alone does not manufacture another body step")
        local changed=f:at(1,0)
        changed.body.linear_velocity[3]=3;changed.sample.velocity.z=3
        check(Frame.classify(current,changed).reason=="body_duplicate_changed","retention cannot hide a changed duplicate measurement")
        local relabelled=f:at(2,0)
        relabelled.physics_epoch=current.physics_epoch;relabelled.sample.epoch=current.physics_epoch
        check(Frame.classify(current,relabelled).reason=="read_credential_relabelled","retention cannot relabel an old read credential as a successor")
        local unfocused=f:at(2,0);unfocused.gates.focused=false
        check(Frame.classify(current,unfocused).reason=="gate_facts_changed","current focus facts remain part of continuity classification")
    end
    -- Frame.copy keeps the projection of a raw frame whose every table it reads is frozen. Each part left open in turn:
    -- a change to it after a copy is read by the next copy, never answered from the kept projection.
    cases+=1 do
        local function seal(value,open)
            if type(value)=="table" then
                for _,child in value do seal(child,open) end
                if not rawequal(value,open) then table.freeze(value) end
            end
            return value
        end
        local parts={
            {"frame",function(r) return r end,function(r) r.fresh=false end,function(c) return c and c.fresh==false end},
            {"sample",function(r) return r.sample end,function(r) r.sample.time+=H end,function(c,why) return c==nil and why=="sample_alias_mismatch" end},
            {"sample.rotation",function(r) return r.sample.rotation end,function(r) r.sample.rotation[2]=1;r.sample.rotation[4]=0 end,
                function(c,why) return c==nil and why=="body_alias_mismatch" end},
            {"sample.velocity",function(r) return r.sample.velocity end,function(r) r.sample.velocity.z=9 end,
                function(c,why) return c==nil and why=="body_alias_mismatch" end},
            {"body",function(r) return r.body end,function(r) r.body.mass=105 end,function(c,why) return c==nil and why=="body_alias_mismatch" end},
            {"body.linear_velocity",function(r) return r.body.linear_velocity end,function(r) r.body.linear_velocity[3]=9 end,
                function(c,why) return c==nil and why=="body_alias_mismatch" end},
            {"source",function(r) return r.source end,function(r) r.source.packet=-1 end,function(c,why) return c==nil and why=="invalid_source" end},
            {"owner",function(r) return r.owner end,function(r) r.owner.lease_handle=newproxy() end,
                function(c,why) return c==nil and why=="owner_alias_mismatch" end},
            {"gates",function(r) return r.gates end,function(r) r.gates.focused=false end,function(c) return c and c.gates.focused==false end},
        }
        for _,part in ipairs(parts) do
            local f=fixture()
            local raw=f:at(0,0)
            seal(raw,part[2](raw))
            local first=assert(Frame.copy(raw))
            check(first.fresh==true and first.gates.focused==true,"the "..part[1].." case starts from a valid frame")
            part[3](raw)
            local again,why=Frame.copy(raw)
            check(part[4](again,why),"a change to an open "..part[1].." after a copy is read again, not kept")
        end
    end
    -- Sealed all through, a raw frame cannot change: its one projection is answered again, equal to a fresh copy
    -- of the same values, and a sealed frame that fails is refused every time.
    cases+=1 do
        local function seal(value)
            if type(value)=="table" then
                for _,child in value do seal(child) end
                table.freeze(value)
            end
            return value
        end
        local f=fixture()
        local raw=seal(f:at(3,0))
        local first=assert(Frame.copy(raw))
        check(rawequal(Frame.copy(raw),first) and table.isfrozen(first),"a sealed raw frame's projection is kept")
        local open=f:at(3,0)
        open.physics_epoch=raw.physics_epoch;open.sample.epoch=raw.sample.epoch;open.owner=raw.owner;open.source=raw.source
        open.body_handle=raw.body_handle
        local fresh=assert(Frame.copy(open))
        check(not rawequal(fresh,first) and fresh.serial==first.serial and fresh.time==first.time
            and fresh.body.linear_velocity[3]==first.body.linear_velocity[3] and fresh.sample.position.x==first.sample.position.x
            and fresh.source.observation_serial==first.source.observation_serial and fresh.gates.focused==first.gates.focused,
            "the kept projection equals a fresh copy of the same values")
        local bad=f:at(4,0);bad.sample.time+=H;seal(bad)
        local a,why_a=Frame.copy(bad)
        local b,why_b=Frame.copy(bad)
        check(a==nil and b==nil and why_a=="sample_alias_mismatch" and why_b==why_a,"a sealed invalid frame is refused every time")
    end
    return {cases=cases,assertions=n,native_actions=0,game_evidence=false,calibration="C0_UNRUN"}
end
return table.freeze(Tests)
