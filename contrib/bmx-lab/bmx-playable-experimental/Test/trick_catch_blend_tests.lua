-- Constructed accepted-command traces only; no game, physical catch, or score proof.
local Fixtures=require("./ride_runtime_tests")
local Identity=require("./lease_identity")
local Tests={}
local function copy(v)
    if type(v)~="table" then return v end
    local out={} for k,c in pairs(v) do out[k]=copy(c) end return out
end
local function inc(v)
    local out,carry={},1
    for i=#v,1,-1 do
        local n=string.byte(v,i)-48+carry
        out[i]=string.char(48+n%10);carry=n>=10 and 1 or 0
    end
    return (carry==1 and "1" or "")..table.concat(out)
end
local function fixture()
    local f=Fixtures.fixture({models={tricks=false}})
    local decode=f.contact.decode
    function f.contact.decode(...)
        local out=decode(...)
        out.status="available";out.query.accounting_known=true;out.query.measurements_complete=true
        return out
    end
    f.native={};f.rows={};f.commands={};f.next_sequence="9007199254745001"
    local function refresh()
        for _,r in ipairs(f.native) do
            if r.outcome=="queued" and Identity.compare(f.serial,r.produced)>=0 then r.outcome="applied" end
            if r.outcome=="applied" and not r.successor and Identity.compare(f.serial,r.produced)>0 then
                r.successor=copy(f.sample())
            end
        end
    end
    function f.api.submit(epoch,command)
        refresh();assert(epoch==f.read.epoch,"current constructed body epoch")
        if f.refusal then return false,f.refusal end
        f.next_sequence=inc(f.next_sequence)
        local r={sequence=f.next_sequence,requested=f.serial,produced=inc(f.serial),outcome="queued"}
        f.rows[r.sequence]=r;f.native[#f.native+1]=r;f.commands[#f.commands+1]=copy(command)
        return true,nil,r.sequence
    end
    function f.api.receipt(sequence)
        refresh();local r=f.rows[sequence];assert(r,"retained exact constructed sequence")
        local applied=r.outcome=="applied"
        return {sequence=r.sequence,requested_serial=r.requested,produced_serial=applied and r.produced or "0",
            outcome=r.outcome,force_attempted=applied,torque_attempted=applied,retained=false,quarantined=false,
            cleanup_disposition="none",successor=r.successor}
    end
    function f.api.acknowledge(sequence)
        refresh();assert(f.native[1] and f.native[1].sequence==sequence,"oldest exact sequence")
        table.remove(f.native,1);return true
    end
    function f.tick(grounded,selection)
        if f.started then f.advance() end
        f.started=true;f.clear=not grounded
        local tail=selection=="tail_right"
        f.pad.right_x=tail and 1 or 0;f.pad.right_y=selection=="bar_left" and -1 or 0
        f.pad.buttons.lb=selection=="bar_left";f.pad.buttons.rb=false
        f.pad.left_trigger=tail and 1 or 0;f.pad.right_trigger=tail and 1 or 0
        return f.observe()
    end
    return f
end
local function events(row)
    local p=row.presentation_trick
    return p and p.authored_events or nil
end
-- Keep the support-proof regressions in the existing registered matrix.
local SupportInvalidationTests=(function()
-- Constructed measured frames and accepted-command identities only. The actual
-- adapter owns channel timing; these checks prove no native catch or game effect.
local Adapter=require("./trick_adapter")
local Tests={}
local H=1/60
local RELEASES={"barspin_release","tailwhip_release","release_left_hand","release_right_hand",
    "release_left_foot","release_right_foot"}
local function fixture(check)
    local owner,lease=newproxy(),newproxy()
    local f={adapter=Adapter.new(),n=0,sequence=1000}
    function f:make(n,grounded,movement,options)
        options=options or {};movement=movement or 255
        local epoch=newproxy()
        local z=2*n*H
        local source=options.source or {lease_handle=lease,generation=1,user=0,sequence="7",source_epoch="8",
            context_generation="9",observation_serial=tostring(500+n),observed_ms=tostring(1000+17*n),packet=n}
        local body={mass=106,inertia_body={26,32,10},orientation={0,0,0,1},center_of_mass={0,1,z},
            linear_velocity={0,0,2},angular_velocity={0,0,0}}
        local sample={epoch=epoch,serial=tostring(100+n),time=1+n*H,seconds=H,mass=106,
            inertia={x=26,y=32,z=10},rotation={0,0,0,1},position={x=0,y=1,z=z},
            velocity={x=0,y=0,z=2},angular_velocity={x=0,y=0,z=0}}
        local support={known=true,grounded_known=true,grounded=grounded,epoch=epoch,
            provenance="measured_rays_authored_wheel_geometry",native_collision_contact=false,
            landing_quality_available=false,reason="landing_quality_not_qualified",actor_lane="identity",
            actor_tripwire="not_required_identity_lane"}
        local decoded={valid=true,status="available",binding={body_handle=owner,physics_epoch=epoch,lease_handle=lease},
            frame={serial=sample.serial,time=sample.time,seconds=H,source=source},
            query={epoch_matches=true,accounting_known=true,budget_exhausted=false,owned_bodies_excluded=true,
                measurements_complete=true,actor_lane="identity",local_actor_excluded=true}}
        local raw={valid=true,fresh=true,body_handle=owner,physics_epoch=epoch,serial=sample.serial,
            time=sample.time,seconds=H,body=body,sample=sample,source=source,
            owner={body_handle=owner,lease_handle=lease},gates={focused=true,menu_open=false},support=support,
            contact={grounded=grounded,support=support,decoded=decoded}}
        local actions={active=true,physics_epoch=epoch,h=H,source=source,movement=movement,
            handlebar=movement==34 and "left" or movement==44 and "right" or "none",
            tailwhip=movement==56 and "left" or movement==52 and "right" or "none",
            bar_neutral=movement==255,rear_neutral=movement==255}
        return raw,actions
    end
    function f:next(grounded,movement,options)
        self.n+=1
        return self:make(self.n,grounded,movement,options)
    end
    function f:commit(raw,actions,sequence)
        local out,token=self.adapter:preview(raw,actions)
        check(out.valid==true and type(token)=="table","qualified direct frame produces one candidate: "..tostring(out.issue))
        if sequence==nil then self.sequence+=1;sequence=tostring(self.sequence) end
        local accepted,receipt=self.adapter:adopt(token,sequence)
        check(accepted==true and type(receipt)=="table","current direct candidate adopts exact advancing sequence")
        self.last_raw,self.last_actions=raw,actions
        return receipt,raw,actions
    end
    function f:step(grounded,movement,options)
        local raw,actions=self:next(grounded,movement,options)
        return self:commit(raw,actions)
    end
    function f:invalidate(raw,reason)
        local ok,why=self.adapter:invalidate_support(raw,reason or "constructed_actor_support_unknown")
        check(ok==true and why=="support_invalidated","basic current frame revokes support without stopping")
    end
    return f
end
local function neutral(check,status)
    local pose=status.visual_targets
    check(status.stopped==false and status.rotation_reserved==false,"support invalidation is nonterminal and releases rotation reservation")
    check(pose.barspin==0 and pose.tailwhip==0,"invalidated channel angles return to neutral")
    for _,name in ipairs(RELEASES) do check(pose[name]==0,"invalidated release returns to zero: "..name) end
end
local function finish_bar(check,f)
    f:step(false)
    f:step(false,34)
    local count,edge=0,nil
    for _=1,32 do
        local receipt=f:step(false)
        for _,event in ipairs(receipt.authored_events or {}) do count+=1;edge=event end
    end
    check(count==1 and edge.channel=="barspin" and edge.catch_phase=="regrip_complete",
        "a fresh neutral-ground prime permits exactly one new authored catch")
    check(edge.native_catch==false and edge.native_landing==false and edge.prediction_only==true,
        "new completion remains an authored prediction only")
end
function Tests.run()
    local cases,n=0,0
    local function check(ok,why)n+=1;assert(ok,why)end
    local function case(name,body)
        cases+=1;local ok,why=pcall(body);if not ok then error(name..": "..tostring(why),0) end
    end
    case("invalidated draft cannot adopt and accepted sequence remains monotonic",function()
        local f=fixture(check)
        f:step(true);f:step(false)
        local raw,actions=f:next(false,34)
        local out,token=f.adapter:preview(raw,actions)
        check(out.valid and token~=nil,"one unadopted rotation candidate exists")
        local before=f.adapter:status()
        f:invalidate(raw)
        local lost=f.adapter:status()
        neutral(check,lost)
        check(lost.revision==before.revision+1 and lost.accepted_sequence==before.accepted_sequence
            and lost.serial==before.serial,"revocation changes no accepted command or body identity")
        local ok,why=f.adapter:adopt(token,tostring(f.sequence+1))
        check(ok==false and why=="stale_candidate","revoked draft token cannot be adopted later")
        local bad=f:next(false)
        f:invalidate(bad)
        check(f.adapter:status().revision==lost.revision,"repeated unknown observations do not repeatedly reset the channels")
        raw,actions=f:next(true)
        out,token=f.adapter:preview(raw,actions)
        check(out.valid and token~=nil,"known neutral ground can propose a fresh prime")
        ok,why=f.adapter:adopt(token,before.accepted_sequence)
        check(ok==false and why=="invalid_accepted_sequence","reset cannot replay an already accepted sequence")
        f.sequence+=1
        local accepted,receipt=f.adapter:adopt(token,tostring(f.sequence))
        check(accepted and receipt.authored_events==nil and f.adapter:status().issue=="none",
            "advancing ground prime clears the support issue without a catch")
    end)
    case("released hand is revoked and known air cannot resume its old gesture",function()
        local f=fixture(check)
        f:step(true);f:step(false);f:step(false,36)
        for _=1,12 do f:step(false,36) end
        local held=f.adapter:status()
        check(held.visual_targets.release_left_hand==1,"the actual channel reached its fully released hand")
        local old_source=f.last_raw.source
        local raw=f:next(false,36,{source=old_source})
        f:invalidate(raw)
        local revoked=f.adapter:status()
        neutral(check,revoked)
        check(revoked.accepted_sequence==held.accepted_sequence and revoked.serial==held.serial,
            "revoking a hand retains accepted high-water marks")
        local known,actions=f:next(false,36,{source=old_source})
        local out,token=f.adapter:preview(known,actions)
        check(out.valid==false and out.issue=="neutral_ground_prime_required" and token==nil,
            "the consumed held request cannot resume on clear airborne support")
        for _=1,3 do
            known,actions=f:next(false)
            out,token=f.adapter:preview(known,actions)
            check(out.valid==false and out.issue=="neutral_ground_prime_required" and token==nil,
                "new neutral air observations cannot invent a grounded prime or catch")
        end
        f:step(true,36)
        check(f.adapter:status().issue=="neutral_ground_prime_required","held ground gesture is not a neutral prime")
        f:step(true)
        check(f.adapter:status().issue=="none","known neutral ground restores the ordinary channel lifecycle")
        finish_bar(check,f)
        check(f.adapter:status().visual_targets.release_left_hand==0,"the old hand release does not return after a new catch")
    end)
    case("action observation high-water mark cannot be relabelled by invalidation",function()
        local f=fixture(check)
        f:step(true);f:step(false);f:step(false,34)
        local source=f.last_raw.source
        local bad=f:next(false,34,{source=source})
        f:invalidate(bad)
        local known,changed=f:next(true,255,{source=source})
        local out,token=f.adapter:preview(known,changed)
        check(out.valid==false and out.issue=="actions_duplicate_changed" and token==nil,
            "a previously consumed source observation cannot become a different neutral gesture")
        local _,original=f:make(f.n,true,34,{source=source})
        -- Actions bind this read's epoch, not another freshly manufactured one.
        original.physics_epoch=known.physics_epoch
        out,token=f.adapter:preview(known,original)
        check(out.valid==true and token~=nil,"the unchanged consumed action can still be observed on known ground")
        f.sequence+=1
        local ok=f.adapter:adopt(token,tostring(f.sequence))
        check(ok==true and f.adapter:status().issue=="neutral_ground_prime_required",
            "consumed action did not manufacture a neutral prime")
        f:step(true)
        check(f.adapter:status().issue=="none","a genuinely newer neutral source can prime")
    end)
    case("invalid reset observations neither advance chronology nor revoke a valid draft",function()
        local f=fixture(check)
        f:step(true)
        local raw,actions=f:next(false)
        local out,token=f.adapter:preview(raw,actions)
        check(out.valid and token~=nil,"eligible draft is retained before invalid reset attempts")
        local before=f.adapter:status()
        local ok,why=f.adapter:invalidate_support({valid=true},"malformed")
        check(ok==false and why=="invalid_frame","malformed reset frame is refused")
        local regressed=f:make(1,true)
        ok,why=f.adapter:invalidate_support(regressed,"regressed")
        check(ok==false and why=="source_observation_regressed","regressed source/body frame is refused")
        local wrong=f:make(3,false)
        local other=newproxy();wrong.body_handle=other;wrong.owner.body_handle=other
        ok,why=f.adapter:invalidate_support(wrong,"wrong_owner")
        check(ok==false and why=="body_or_source_identity_changed","another body cannot reset this accepted channel")
        local malformed=f:make(3,false);malformed.sample.mass=107
        ok,why=f.adapter:invalidate_support(malformed,"wrong_alias")
        check(ok==false and why=="body_alias_mismatch","incoherent measured body/sample cannot reset")
        check(f.adapter:status().revision==before.revision and f.adapter:status().accepted_sequence==before.accepted_sequence,
            "rejected reset observations leave model and acceptance high-water marks unchanged")
        f.sequence+=1
        local accepted=f.adapter:adopt(token,tostring(f.sequence))
        check(accepted==true,"invalid reset attempts did not revoke the valid draft")
        f:step(false)
    end)
    case("forward gap revokes intent without advancing authored model time",function()
        local f=fixture(check)
        f:step(true);f:step(false);f:step(false,34);f:step(false)
        local before=f.adapter:status()
        check(before.rotation_reserved and before.visual_targets.barspin_release>0,"a real turn is in progress before the gap")
        local gap=f:make(10,false)
        f:invalidate(gap)
        f.n=10
        local after=f.adapter:status()
        neutral(check,after)
        check(after.serial==before.serial and after.accepted_sequence==before.accepted_sequence,
            "a reset gap does not invent accepted model steps or catch commands")
        local raw,actions=f:next(false)
        local out,token=f.adapter:preview(raw,actions)
        check(out.valid==false and out.issue=="neutral_ground_prime_required" and token==nil,
            "successor after a reset gap stays unprimed in the air")
        f:step(true)
        finish_bar(check,f)
    end)
    case("terminal cancellation remains terminal",function()
        local f=fixture(check)
        f:step(true)
        f.adapter:cancel("constructed_ride_stop")
        local raw=f:next(true)
        local ok,why=f.adapter:invalidate_support(raw,"later_support")
        check(ok==false and why=="stopped" and f.adapter:status().stopped==true,
            "support invalidation cannot resurrect a stopped channel owner")
    end)
    return {cases=cases,assertions=n}
end
return table.freeze(Tests)
end)()
function Tests.run()
    local assertions=0
    local function check(v,why) assertions+=1;assert(v,why) end
    for _,channel in ipairs({{name="barspin",selection="bar_left",direction=-1},
        {name="tailwhip",selection="tail_right",direction=1}}) do
        local f=fixture();f.tick(true);f.tick(false)
        local selected=f.tick(false,channel.selection)
        check(selected.model.accepted_barspin.rotation_reserved,"fresh selection starts authored turn")
        local release=channel.name.."_release"
        local onset
        for _=1,40 do
            local row=f.tick(false)
            check(not row.stop_requested,"bounded constructed turn remains running")
            -- Smoothstep can round the wrapped angle to neutral one step before
            -- elapsed reaches the turn duration. Require the accepted phase too.
            if not row.model.accepted_barspin.rotation_reserved
                and math.abs(row.presentation_pose[channel.name])<1e-9 and row.presentation_pose[release]==1 then
                onset=row;break
            end
        end
        check(onset~=nil,"authored turn reaches wrapped neutral and starts its re-grip blend")
        check(events(onset)==nil,"starting a catch blend is not its completed authored catch")
        local busy=f.tick(false,channel.selection)
        check(not busy.stop_requested and not busy.model.accepted_barspin.rotation_reserved,
            "a fresh request cannot truncate the previous catch blend")
        check(math.abs(busy.presentation_pose[channel.name])<1e-9
            and busy.presentation_pose[release]>0 and busy.presentation_pose[release]<1,
            "accepted busy selection advances only the incomplete re-grip")
        check(events(busy)==nil,"partial catch blend emits no completion fact")
        local kept=busy.presentation_pose;local revision=busy.model.accepted_barspin.revision
        f.refusal="force_pipeline_full"
        local refused=f.tick(false,channel.selection)
        check(not refused.stop_requested and refused.presentation_pose==kept
            and refused.model.accepted_barspin.revision==revision,"refusal changes neither blend nor accepted facts")
        f.refusal=nil
        local held,completed,event_count,completion_source
        event_count=0
        for _=1,4 do
            held=f.tick(false,channel.selection)
            if events(held) then completed=held;completion_source=f.input_serial;event_count+=#events(held) end
        end
        check(completed~=nil and event_count==1,"re-grip completion emits exactly one accepted catch edge")
        local rows=events(completed)
        check(#rows==1 and rows[1].channel==channel.name and rows[1].direction==channel.direction,
            "one bounded fact names the completed channel and direction")
        local e=rows[1]
        check(e.kind=="authored_channel_catch" and e.scope=="mod_authored_accepted_step"
            and e.catch_phase=="regrip_complete" and e.authored_completion==true,
            "catch fact names the completed authored phase rather than native catch")
        check(e.body_serial==completed.model_history.serial and e.accepted_sequence==completed.model_history.sequence,
            "catch fact binds exact completion body and admission sequence")
        check(e.source_observation_serial==completion_source,"catch fact retains the exact completion source observation")
        check(e.prediction_only==true and e.native_application=="unobserved" and e.native_application_observed==false
            and e.native_catch==false and e.native_landing==false and e.landing_quality_available==false
            and e.completion_qualified==false and e.score==nil,"queued prediction fabricates no physical completion or score")
        check(table.isfrozen(rows) and table.isfrozen(e),"adopted catch facts are immutable")
        check(math.abs(completed.presentation_pose[channel.name])<1e-9 and completed.presentation_pose[release]==nil,
            "authored completion reaches neutral with zero release")
        check(not held.model.accepted_barspin.rotation_reserved and math.abs(held.presentation_pose[channel.name])<1e-9
            and held.presentation_pose[release]==nil,"busy held request stays consumed after the blend finishes")
        check(events(held)==nil,"completed catch edge does not repeat on the next accepted step")
        f.tick(false)
        local fresh=f.tick(false,channel.selection)
        check(fresh.model.accepted_barspin.rotation_reserved,"new neutral then selection starts the next turn")
        local count=#f.commands
        local stopped=f.ride:stop("constructed switch or recovery")
        check(stopped.model.accepted_barspin.stopped and stopped.presentation_trick==nil
            and stopped.presentation_pose[channel.name]==0,"stop cancels presentation and pending catch facts")
        check(#f.commands==count,"catch stop creates no additional physics command")
    end
    -- Offset starts by two accepted samples, the stick back in the middle
    -- between: the .34/.31 second turns take 21 and 19 samples, and with the
    -- original .06 second re-grip blends they complete together at this cadence.
    -- (Six samples apart for the .55/.45 turns of the 1 m hop.)
    local both=fixture();both.tick(true);both.tick(false);both.tick(false,"tail_right")
    both.tick(false)
    both.tick(false,"bar_left")
    local paired
    for _=1,45 do
        local row=both.tick(false)
        check(not row.stop_requested,"bounded paired turn remains running")
        if events(row) then paired=row;break end
    end
    check(paired~=nil and #events(paired)==2,"one accepted command carries at most two completed catch edges")
    local a,b=events(paired)[1],events(paired)[2]
    check(a.channel=="barspin" and b.channel=="tailwhip" and a.accepted_sequence==b.accepted_sequence
        and a.body_serial==b.body_serial,"paired catch facts retain stable order and exact common admission")
    local next_row=both.tick(false)
    check(events(next_row)==nil,"paired catch edges do not replay on the next accepted step")
    both.ride:stop("constructed paired cleanup")
    local support=SupportInvalidationTests.run()
    return {cases=3+support.cases,assertions=assertions+support.assertions}
end
return table.freeze(Tests)
