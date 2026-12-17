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
        -- f.h, when set, is the step this fixture's frames carry in place of 1/60 (the game's float32 step).
        local H=self.h or H
        local epoch=newproxy()
        local z=2*n*H
        local source=options.source or {lease_handle=lease,generation=1,user=0,sequence="7",source_epoch="8",
            context_generation="9",observation_serial=tostring(500+n),observed_ms=tostring(1000+17*n),packet=n}
        -- options.y and options.vy give the centre of mass a height and upward speed (a constructed flight); by
        -- default it is held at 1 m with no upward speed, so the late refusal never acts.
        local y,vy=options.y or 1,options.vy or 0
        local body={mass=106,inertia_body={26,32,10},orientation={0,0,0,1},center_of_mass={0,y,z},
            linear_velocity={0,vy,2},angular_velocity={0,0,0}}
        local sample={epoch=epoch,serial=tostring(100+n),time=1+n*H,seconds=H,mass=106,
            inertia={x=26,y=32,z=10},rotation={0,0,0,1},position={x=0,y=y,z=z},
            velocity={x=0,y=vy,z=2},angular_velocity={x=0,y=0,z=0}}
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
        -- options.neutral=false keeps the stick out on a step with no selection (a trick held).
        local neutral=movement==255
        if options.neutral~=nil then neutral=options.neutral end
        local actions={active=true,physics_epoch=epoch,h=H,source=source,movement=movement,
            handlebar=movement==34 and "left" or movement==44 and "right" or "none",
            tailwhip=movement==56 and "left" or movement==52 and "right" or "none",
            bar_neutral=neutral,rear_neutral=neutral}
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
    -- Slice 1 (2026-11-28): the catch is automatic, a tap plays the whole pose, the take-off does not need the stick
    -- in the middle, and a trick that cannot finish before the touch is not started. Steps are 1/60 s: the bar turns
    -- in 19 and re-grips in 4, a pose enters in 11 and recovers in 8.
    local function catch_event(receipt)
        for _,e in ipairs(receipt.authored_events or {}) do if e.kind=="authored_channel_catch" then return e end end
        return nil
    end
    local function pose_event(receipt)
        for _,e in ipairs(receipt.authored_events or {}) do if e.kind=="authored_pose_recovery" then return e end end
        return nil
    end
    -- A bar picked on the step after the first air step, then k more steps with the stick as given: the step the
    -- turn came round (rotation released), the step its catch event came, and the last status.
    local function bar_trace(f,neutral_from,steps)
        f:step(true);f:step(false);f:step(false,34)
        local around,event,last
        for k=1,steps do
            local receipt=f:step(false,255,{neutral=k>=neutral_from})
            last=f.adapter:status()
            if not around and not last.rotation_reserved then around=k end
            if catch_event(receipt) then check(event==nil,"one catch event");event=k end
        end
        return around,event,last
    end
    case("a turn held with the stick out is caught as it comes round",function() -- case 13, fails on bd2fdf1f
        local f=fixture(check)
        local around,event,last=bar_trace(f,math.huge,30)
        check(around==19 and event==23,"caught on step 19 and re-gripped by step 23: "..tostring(around).." "..tostring(event))
        check(last.visual_targets.barspin_release==0 and math.abs(last.visual_targets.barspin)<1e-9,
            "the re-grip ends with the bars straight and the hands back")
        local c=last.counts
        check(c.started_barspin==1 and c.caught_barspin==1 and c.scored_barspin==1 and c.busy==0 and c.too_late==0,
            "started, caught and scored once")
    end)
    case("with the stick in the middle the catch falls on the same step as before",function() -- case 14, guard
        local f=fixture(check)
        -- The stick back in the middle 180 ms (11 steps) after the pick, as the chop-tricks pad lets go.
        local around,event=bar_trace(f,11,30)
        check(around==19 and event==23,"the old neutral catch timing: "..tostring(around).." "..tostring(event))
    end)
    case("a take-off with the stick out still arms the next step's pick",function() -- case 15, fails on bd2fdf1f
        local f=fixture(check)
        f:step(true);f:step(false,255,{neutral=false})
        f:step(false,34,{neutral=false})
        local st=f.adapter:status()
        check(st.rotation_reserved==true,"the pick on the step after the take-off sample starts the turn")
    end)
    case("a pick while the last turn re-grips is used up, not queued",function() -- case 16, guard
        local f=fixture(check)
        f:step(true);f:step(false);f:step(false,34)
        for _=1,19 do f:step(false) end
        check(not f.adapter:status().rotation_reserved,"the first turn has come round")
        f:step(false,34)
        local busy=f.adapter:status()
        check(not busy.rotation_reserved and math.abs(busy.visual_targets.barspin)<1e-9,"the busy pick starts nothing")
        for _=1,6 do f:step(false) end
        local after=f.adapter:status()
        check(not after.rotation_reserved and after.counts.busy==1 and after.counts.started_barspin==1,
            "nothing starts later from it, and it is counted busy")
    end)
    case("a tap of a one hander plays the whole pose",function() -- case 17, fails on bd2fdf1f
        local f=fixture(check)
        f:step(true);f:step(false);f:step(false,36)
        local recovering,event
        for k=1,24 do
            local receipt=f:step(false)
            local release=f.adapter:status().visual_targets.release_left_hand
            if k>=2 and k<=11 then check(release==1,"the hand is all the way off through the entry: step "..k) end
            if not recovering and k>11 and release<1 then recovering=k end
            if pose_event(receipt) then check(event==nil,"one pose event");event=k;check(release==0,"the hand is back") end
        end
        check(recovering==12 and event==19,"recovers from step 11 over 8 steps: "..tostring(recovering).." "..tostring(event))
        local c=f.adapter:status().counts
        check(c.started_one_hander==1 and c.scored_one_hander==1,"started and scored once")
        local flight=f.adapter:flight()
        check(#flight==1 and flight[1].id==36 and flight[1].name=="One Hander Left" and flight[1].outcome=="done"
            and math.abs(flight[1].at-H)<1e-9,"this flight's list names the pose, its start and that it was done")
    end)
    case("a one hander held longer is held until it is let go",function() -- case 18, guard
        local f=fixture(check)
        f:step(true);f:step(false);f:step(false,36)
        local event
        for k=1,40 do
            local receipt=f:step(false,255,{neutral=k>24})
            local release=f.adapter:status().visual_targets.release_left_hand
            if k>=2 and k<=25 then check(release==1,"held off while the stick is out: step "..k) end
            if pose_event(receipt) then event=k end
        end
        check(event==33,"recovers from the first step in the middle (25) over 8 steps: "..tostring(event))
        -- Slice 2: the held fixture is not gated, so the adapter never lets a pose go by itself on it.
        check(f.adapter:status().counts.released==0,"an ungated flight never lets go")
    end)
    -- A constructed hop on the flat: the centre of mass leaves 1 m at VY0 (a full hop's 3.55 m/s) on the take-off
    -- sample (k=0) and the wheels are back on the ground once it is below 1 m.
    local VY0=3.55
    local function fly(f,k,movement,options)
        options=options or {}
        local t=k*H
        options.y,options.vy=options.y or 1+VY0*t-4.9*t*t,VY0-9.8*t
        return f:step(k>0 and options.y<1,movement,options)
    end
    local C=Adapter.channels
    -- Slice 2 moved the bar's pick here from step 24 to 25: its need is now 19 + 2 re-grip steps + 2 (23 steps),
    -- and 24 steps in 23.3 are left on this flight, so a bar there is started (it is caught late, below).
    case("a trick picked too late for the touch is not started",function() -- case 19, fails on bd2fdf1f
        local t=25*H
        local left=C.time_left(1,VY0,1+VY0*t-4.9*t*t,t)
        check(math.abs(left-(1.088*2*VY0/9.8-t))<1e-9 and left<C.need.bar and left<C.need.tail,
            "25 steps into the flight .372 s are left, short of the bar's and the tail's needs")
        local f=fixture(check)
        f:step(true)
        local touched
        for k=0,60 do
            local movement=k==25 and 34 or k==28 and 52 or k==29 and 36 or 255
            local receipt=fly(f,k,movement)
            local st=f.adapter:status()
            check(not st.rotation_reserved and st.visual_targets.barspin==0 and st.visual_targets.tailwhip==0
                and st.visual_targets.release_left_hand==0,"nothing turns or lets go: step "..k)
            check(receipt.authored_events==nil,"no event")
            if k>0 and 1+VY0*k*H-4.9*(k*H)^2<1 then touched=k;break end
        end
        check(touched==44,"the constructed flight touches on step 44: "..tostring(touched))
        local c=f.adapter:status().counts
        check(c.too_late==3 and c.started_barspin==0 and c.started_tailwhip==0 and c.started_one_hander==0
            and c.busy==0,"the bar, the tail and the pose are each counted too_late")
    end)
    case("a trick picked as the chop-tricks pad picks it starts and is caught in the air",function() -- case 20, guard
        local f=fixture(check)
        f:step(true)
        local event
        for k=0,43 do
            local receipt=fly(f,k,k==17 and 34 or 255)
            if catch_event(receipt) then event=k end
        end
        check(event==17+23,"started on step 17 and re-gripped on step 40, before the touch on 44: "..tostring(event))
        local c=f.adapter:status().counts
        check(c.started_barspin==1 and c.caught_barspin==1 and c.scored_barspin==1 and c.too_late==0,"counted")
        local flight=f.adapter:flight()
        check(#flight==1 and flight[1].name=="Barspin Left" and flight[1].outcome=="caught"
            and math.abs(flight[1].at-17*H)<1e-9,"this flight's list: Barspin Left at 17 steps, caught")
    end)
    case("below the take-off height, or after a slow take-off, nothing is refused",function() -- case 21, guard
        check(C.time_left(1,VY0,1-.07,.5)==nil and C.too_late(C.need.bar,1,VY0,1-.07,.5)==false,
            "well below the take-off height the time left is unknown and the trick allowed")
        check(C.time_left(1,VY0,1-.05,.75)~=nil,"a flat landing's last steps are still predicted")
        check(C.time_left(nil,VY0,1,.1)==nil and C.time_left(1,VY0,0/0,.1)==nil and C.time_left(1,0,1,.1)==nil,
            "a missing value or no upward take-off is unknown")
        check(C.too_late(C.need.bar,1,.5,1.2,.6)==false,"a take-off slower than 1 m/s, rolling off a ledge, is not gated")
        -- Through the preview: a hop off a ledge, the body 30 cm under its take-off height 40 steps in.
        local f=fixture(check)
        f:step(true);fly(f,0)
        for k=1,40 do
            local t=k*H
            f:step(false,k==40 and 34 or 255,{y=k<20 and 1+VY0*t-4.9*t*t or .7,vy=VY0-9.8*t})
        end
        check(f.adapter:status().rotation_reserved,"the pick starts the turn")
        -- And on the held fixture, at one height with no upward speed, every pick starts as before.
        local g=fixture(check)
        g:step(true);g:step(false)
        for _=1,60 do g:step(false) end
        g:step(false,44)
        check(g.adapter:status().rotation_reserved and g.adapter:status().counts.too_late==0,"not gated")
    end)
    -- Slice 2 (round sixteen). Round fifteen's full hop: up 3.39 m/s on the take-off sample, the wheels back 44 steps
    -- after it in most launches (t972) and 45 in some; the adapter predicts the touch 45.16 steps up. The constructed
    -- flight comes back under the take-off height between steps touch-1 and touch.
    local GAME_VY=3.39
    -- The step the game sends (the float32 0x3C888888, 16666666 ns), and the shortest and the longest float32 Ride
    -- admits (within 1e-7 of 1/60: 0x3C888853 and 0x3C8888BE).
    local H32,HLOW,HHIGH=.01666666567325592,.01666656695306301,.01666676625609398
    -- One flight on a fresh adapter: picks[k] is the movement sent on step k, held(k) whether the stick is out on a
    -- step with no pick. Returns the step of the catch event and of the first pose event, and the adapter. vy is the
    -- take-off sample's upward speed, GAME_VY unless given; the flight touches on step touch whatever it is. h is the
    -- step every frame carries, 1/60 unless given.
    local function game_flight(touch,picks,held,watch,vy,h)
        local up=vy or GAME_VY
        local H=h or H
        local g_eff=2*up/((touch-.5)*H)
        local f=fixture(check)
        f.h=h
        f:step(true)
        local catch,pose,touched
        for k=0,60 do
            local t=k*H
            local y=1+up*t-g_eff/2*t*t
            local grounded=k>0 and y<1-1e-9
            local receipt=f:step(grounded,picks[k] or 255,{y=y,vy=up-g_eff*t,neutral=not (held and held(k))})
            check(f.last_raw.seconds==H and f.last_actions.h==H,"the frames carry the step this flight asks for: "
                ..tostring(f.last_raw.seconds))
            if catch_event(receipt) then check(catch==nil,"one catch event");catch=k end
            if pose_event(receipt) then pose=pose or k end
            if watch then watch(k,f.adapter:status(),grounded) end
            if grounded then touched=k;break end
        end
        check(touched==touch,"the constructed flight touches on step "..touch..": "..tostring(touched))
        return catch,pose,f.adapter
    end
    case("a fresh pick during the last four recovery steps follows at the first opening",function()
        -- A pose tapped on 1 recovers on 20. A bar picked on 1 turns on
        -- 20 and finishes re-gripping on 24, when a pose can start.
        for _,h in ipairs({H32,HLOW,HHIGH}) do
            for _,row in ipairs({{36,72,21,4},{36,42,21,4},{34,66,24,3},{54,36,23,3}}) do
                local from,to,at,window=row[1],row[2],row[3],row[4]
                for early=1,window do
                    local _,_,adapter=game_flight(44,{[1]=from,[at-early]=to},nil,nil,GAME_VY,h)
                    local flight,c=adapter:flight(),adapter:counts()
                    check(#flight==2 and flight[1].id==from and flight[2].id==to and flight[2].outcome=="done"
                        and math.abs(flight[2].at-at*h)<1e-8 and c.busy==0 and c.too_late==0,
                        string.format("%d then %d, %d steps early at %.12f",from,to,early,h))
                end
            end
        end
        local _,_,early=game_flight(44,{[1]=36,[16]=66})
        check(#early:flight()==1 and early:counts().busy==1,"five steps early is still busy")
        local _,_,late=game_flight(44,{[1]=36,[17]=52})
        check(#late:flight()==1 and late:counts().busy==1,"no room for the whip once the hand is back")
        local _,_,held=game_flight(44,{[1]=36,[17]=66},function(k) return k>=1 end)
        check(#held:flight()==1 and held:counts().busy==1,"a held pose has no known opening")
        local _,_,newer=game_flight(44,{[1]=36,[17]=66,[19]=42})
        check(#newer:flight()==2 and newer:flight()[2].id==42 and newer:counts().busy==1
            and newer:counts().scored_one_hander==2,"a newer pick replaces the waiting one once")
    end)
    case("a pick on the closing catch step starts from both hands and feet back",function()
        for _,h in ipairs({H32,HLOW,HHIGH}) do
            for _,row in ipairs({{2,34},{2,44},{3,54}}) do
                local start,first=unpack(row)
                for _,second in ipairs({36,42,66,72}) do
                    for _,touch in ipairs({44,45}) do
                        local line=first.." into "..second.." on the closing catch"
                        local caught,posed,adapter=game_flight(touch,{[start]=first,[24]=second},nil,function(k,st)
                            if k==24 then
                                for _,key in ipairs(RELEASES) do check(st.visual_targets[key]==0,line.." "..key) end
                            end
                        end,GAME_VY,h)
                        local c,flight=adapter:counts(),adapter:flight()
                        check(caught==24 and posed==43 and c.busy+c.too_late==0,line)
                        check(c.scored_barspin+c.scored_crankflip==1 and c.scored_one_hander+c.scored_one_footer==1
                            and #flight==2 and flight[2].id==second and flight[2].outcome=="done",line.." scores both once")
                    end
                    local caught,posed,low=game_flight(44,{[start]=first,[24]=second},nil,nil,3.36,h)
                    check(caught==25 and not posed and #low:flight()==1,"a lower hop must keep its original catch")
                end
            end
        end
    end)
    case("discarding a last-step pick preserves the original grip and its catch event",function()
        for _,row in ipairs({{2,34,72},{3,54,36}}) do
            local start,first,second=unpack(row)
            local f=fixture(check)
            f:step(true)
            for k=0,23 do
                local t=k*H
                f:step(false,k==start and first or 255,{y=1+GAME_VY*t-4.6*t*t,vy=GAME_VY-9.2*t})
            end
            local raw,pick=f:next(false,second)
            local candidate,token=f.adapter:preview(raw,pick)
            check(candidate.valid and candidate.visual_targets.barspin_release==0
                and candidate.visual_targets.release_left_foot==0,"the preview would finish the grip")
            check(f.adapter:discard(token),"discard the preview before adoption")
            local receipt=f:step(false)
            check(not catch_event(receipt) and #f.adapter:flight()==1,"the grip is still closing")
            receipt=f:step(false)
            check(catch_event(receipt) and #f.adapter:flight()==1,"only the original catch fires")
            check(not catch_event(f:step(false)),"no duplicate event")
        end
    end)
    case("a hand picked as the bars come round can use a shorter grip",function()
        for _,h in ipairs({H32,HLOW,HHIGH}) do
            for _,row in ipairs({{2,20},{2,23},{3,19},{3,20},{3,21},{3,22},{3,23}}) do
                local start,at=row[1],row[2]
                local around,prior,peak=nil,0,0
                local catch,pose,adapter=game_flight(44,{[start]=34,[at]=36},function(k) return k>=start end,function(k,st)
                    if k>start and not around and not st.rotation_reserved then around=k end
                    local release=st.visual_targets.barspin_release
                    peak=math.max(peak,prior-release);prior=release
                end,GAME_VY,h)
                local c=adapter:counts()
                check(around==start+19 and catch==24 and pose==43 and peak<.56,
                    "complete the turn, re-grip, then bring the hand back before step 44")
                check(c.scored_barspin==1 and c.scored_one_hander==1 and c.busy==0 and c.too_late==0,
                    "both completions score once")
            end
        end
        for _,row in ipairs({{3,18},{4,23},{3,24},{2,25}}) do
            local start,at=row[1],row[2]
            local catch,pose,adapter=game_flight(44,{[start]=34,[at]=36})
            local c=adapter:counts()
            check(catch==start+23 and not pose and c.started_one_hander==0 and c.busy+c.too_late==1,
                "a rotating bar or insufficient time leaves the original catch alone")
        end
    end)
    case("a one footer can wait for a complete crank catch",function()
        for _,h in ipairs({H32,HLOW,HHIGH}) do
            for _,row in ipairs({{3,20},{3,21},{3,23},{4,19},{4,20},{4,21},{4,22},{4,23}}) do
                local start,at=row[1],row[2]
                local around,previous,turn=nil,0,0
                local catch,pose,adapter=game_flight(44,{[start]=54,[at]=72},function(k) return k>=start end,function(k,st)
                    local angle=st.visual_targets.crankflip
                    turn+=(angle-previous+math.pi)%(2*math.pi)-math.pi
                    if previous~=0 and angle==0 then around=k end
                    previous=angle
                end,GAME_VY,h)
                local c=adapter:counts()
                check(around==start+18 and math.abs(turn+2*math.pi)<1e-6 and catch==24 and pose==43,
                    "full turn, both pedals caught, then the foot back before touch")
                check(c.scored_crankflip==1 and c.scored_one_footer==1 and c.busy==0 and c.too_late==0,
                    "one score for each completed trick")
            end
        end
        for _,row in ipairs({{3,17},{4,18},{5,22},{5,23},{4,24}}) do
            local start,at=row[1],row[2]
            local catch,pose,adapter=game_flight(44,{[start]=54,[at]=72})
            local c=adapter:counts()
            check(catch==start+22 and not pose and c.started_one_footer==0 and c.busy==1,
                "the cranks still turning or no time to re-grip leaves the foot on")
        end
    end)
    case("a hand after the cranks or a foot after the bars waits for the same catch",function()
        for _,row in ipairs({{54,36,4},{54,42,4},{34,66,3},{44,72,3}}) do
            local first,second,start=unpack(row)
            for _,h in ipairs({H32,HLOW,HHIGH}) do
                for at=18,24 do
                    local caught,posed,adapter=game_flight(44,{[start]=first,[at]=second},nil,nil,GAME_VY,h)
                    local c=adapter:counts()
                    local good=at>=19 and at<=23
                    local line=first.." into "..second.." at "..at
                    if good then
                        check(caught==24 and posed==43 and c.busy==0 and c.too_late==0,line.." waits for a clean catch")
                        check(#adapter:flight()==2 and adapter:flight()[2].id==second
                            and c.scored_one_hander+c.scored_one_footer==1,line.." scores the chosen pose once")
                    else
                        check(caught==26 and posed==nil and c.busy+c.too_late==1,line.." keeps the original catch")
                    end
                end
            end
        end
    end)
    case("a flick during a turn only shortens the catch while its request is live",function()
        for _,pair in ipairs({{34,36,3,19,20},{54,72,4,18,20},{34,72,3,19,19},{54,36,4,18,19}}) do
            local id,pose,start,duration,at=unpack(pair)
            for _,mode in ipairs({"discard","gap","unknown","new","touch","repeat"}) do
                local f=fixture(check)
                f:step(true)
                for k=0,at-1 do fly(f,k,k==start and id or 255) end
                local raw,actions=f:next(false,pose)
                if mode=="discard" then
                    local _,token=f.adapter:preview(raw,actions)
                    check(f.adapter:discard(token),"discard early gesture")
                else
                    f:commit(raw,actions)
                end
                if mode=="gap" then
                    local _,token=f.adapter:preview(f:next(false))
                    check(f.adapter:discard(token),"discard intervening tick")
                elseif mode=="unknown" then
                    f:step(false,255,{y=.8})
                elseif mode=="new" then
                    f:step(false,24)
                elseif mode=="touch" then
                    f:step(true)
                elseif mode=="repeat" then
                    f:step(false,pose,{source=raw.source})
                else
                    f:step(false)
                end
                local caught
                for k=at+2,46 do
                    local repeated=mode=="repeat" and k<=25
                    local receipt=f:step(false,repeated and pose or 255,repeated and {source=raw.source} or nil)
                    if catch_event(receipt) then caught=k end
                end
                local c=f.adapter:counts()
                local count=mode=="repeat" and 1 or 0
                check(c.started_one_footer+c.started_one_hander==count and c.scored_one_footer+c.scored_one_hander==count,
                    mode.." must not replay an early request")
                -- A discarded step does not advance the turn.
                local skipped=(mode=="discard" or mode=="gap") and 1 or 0
                if mode=="touch" then check(not caught,"no catch across touchdown")
                else check(caught==start+duration+skipped+(mode=="repeat" and 2 or 4),
                    mode.." must use the correct catch, got "..tostring(caught)) end
            end
        end
    end)
    case("a split landing can shorten the foot return without moving the start gate",function()
        local ground={status="hit",normal={0,1,0},surface_velocity={0,0,0}}
        for _,h in ipairs({H32,HLOW,HHIGH}) do
            for _,row in ipairs({{24,43,.278,.329,42},{24,44,.300,.315,43},
                -- Both wheel estimates rounded to ten ticks on these road turns.
                {24,43,.291,.316,42},{24,43,.293,.317,42},{24,43,.317,.293,42},
                {24,44,.310,.310,43},{24,44,.315,.300,43},
                {24,42,.270,.335},{25,44,.270,.335}}) do
                local start,touch,front,rear,done=unpack(row)
                local f=fixture(check)
                f.h=h
                f:step(true)
                local at,full=nil,0
                for k=0,touch do
                    local raw,actions=f:next(k==touch,k==start and 72 or 255,{vy=k==0 and GAME_VY or -2.34})
                    if k==35 then
                        raw.contact.samples={{separation=front,contact=ground},{separation=rear,contact=ground}}
                    end
                    local receipt=f:commit(raw,actions)
                    if f.adapter:status().visual_targets.release_right_foot==1 then full+=1 end
                    if pose_event(receipt) then check(not at,"only one foot event");at=k end
                end
                local c=f.adapter:counts()
                check(at==done and c.scored_one_footer==(done and 1 or 0),"only a complete airborne return scores")
                check(full==(start==24 and 2 or 0) and c.too_late==(start==25 and 1 or 0),
                    "retain the pause at full reach and decline a late pick")
            end
        end
    end)
    case("a waiting pick stays in one continuous, accepted flight",function()
        for _,mode in ipairs({"repeat","discard","lost","unknown","touch","gap"}) do
            local f=fixture(check)
            f:step(true)
            for k=0,16 do fly(f,k,k==1 and 36 or 255) end
            local raw,actions=f:next(false,72)
            if mode=="discard" then
                local _,token=f.adapter:preview(raw,actions)
                check(f.adapter:discard(token),"the preview was discarded")
            else
                f:commit(raw,actions)
            end
            if mode=="lost" then
                f:invalidate(f:next(false))
                f:step(true)
            elseif mode=="touch" then
                f:step(true)
            elseif mode=="gap" then
                local _,token=f.adapter:preview(f:next(false))
                check(f.adapter:discard(token),"an intervening frame was discarded")
            elseif mode=="unknown" then
                f:step(false,255,{y=.8})
            elseif mode=="repeat" then
                for _=1,6 do f:step(false,72,{source=raw.source}) end
            end
            for _=1,30 do f:step(false) end
            local c=f.adapter:counts()
            check(c.started_one_footer==(mode=="repeat" and 1 or 0) and c.scored_one_footer==c.started_one_footer,
                mode.." neither resurrects nor duplicates a follow-up")
        end
    end)
    case("a pose held into the touch lets go by itself and is done in the air",function() -- A1, fails on cae80884
        -- The edge review's prototype case (One Hander Right) and the brief's a1 (Left): picked 18 steps up and held
        -- to the end. The pose lets go 35 steps up (10.16 steps left, under 11) and is back on step 43.
        for _,touch in ipairs({44,45}) do
            for _,id in ipairs({42,36}) do
                local field=id==42 and "release_right_hand" or "release_left_hand"
                local back
                local _,event,adapter=game_flight(touch,{[18]=id},function(k) return k>=18 end,function(k,st)
                    if k==43 then back=st.visual_targets[field] end
                end)
                local what=string.format("%d held from step 18, touch on %d",id,touch)
                check(event==43,what..": let go by itself on step 35 and back on step 43: "..tostring(event))
                check(back==0,what..": the hand is back on the event step")
                local c=adapter:status().counts
                check(c.started_one_hander==1 and c.scored_one_hander==1 and c.released==1 and c.too_late==0,
                    what..": started, let go by the adapter and scored once")
                local flight=adapter:flight()
                check(#flight==1 and flight[1].id==id and flight[1].outcome=="done",what..": this flight's list says done")
            end
        end
    end)
    case("a one footer held through the touch is done too",function() -- A1 a2, fails if only the hand gets let_go_due
        for _,touch in ipairs({44,45}) do
            local _,event,adapter=game_flight(touch,{[21]=66},function(k) return k>=21 end)
            check(event==43,"picked 21 steps up and held, back on step 43: "..tostring(event))
            local c=adapter:status().counts
            check(c.started_one_footer==1 and c.scored_one_footer==1 and c.released==1,"let go by the adapter and scored")
            check(adapter:flight()[1].outcome=="done","done")
        end
    end)
    case("a pose let go by the stick before the let-go point is not counted released",function() -- A1 a3
        -- Picked 18 steps up, holding from step 29, the stick back on step 30: recovered by the stick, back on 38.
        local _,event,adapter=game_flight(44,{[18]=36},function(k) return k>=18 and k<30 end)
        check(event==38,"recovers from the stick on step 30, back on 38: "..tostring(event))
        local c=adapter:status().counts
        check(c.scored_one_hander==1 and c.released==0,"scored, not counted released: "..tostring(c.released))
        check(adapter:flight()[1].outcome=="done","done")
        -- A tap during the entry (the stick in the middle on steps 19 to 22), then the stick back over from step 23
        -- to the touch: the entry's end finds the stick out, but the tap let go, so the recovery is the rider's.
        local _,tapped,again=game_flight(44,{[18]=36},function(k) return k==18 or k>=23 end)
        local e=again:status().counts
        check(tapped==37 and e.scored_one_hander==1 and e.released==0,string.format(
            "a tap, then the stick back over: back on step %s, not counted released: %s",tostring(tapped),tostring(e.released)))
        check(again:flight()[1].outcome=="done","the tap is done: "..tostring(again:flight()[1].outcome))
        -- A tap early in the flight, then a second pose held to the end: only the second is let go by the adapter
        -- (the skeptic's A-1, a field left from the first pose).
        local _,_,two=game_flight(44,{[1]=36,[22]=42},function(k) return k>=22 end)
        local d=two:status().counts
        check(d.started_one_hander==2 and d.scored_one_hander==2 and d.released==1,
            "two poses scored, the held one counted released: "..tostring(d.scored_one_hander).." "..tostring(d.released))
        local flight=two:flight()
        check(#flight==2 and flight[1].outcome=="done" and flight[2].outcome=="done","both done")
    end)
    case("a pose held after a measured take-off under 1 m/s is not let go by itself",function() -- A1 a4
        -- A take-off sample rising at 0.8 m/s, as off a ledge, is under the gate's 1 m/s. The flat rule would put its
        -- touch 10.7 steps up, under the let-go's need from the first step, but the gate is off on it: the pose is held
        -- into the touch as on an ungated flight, so it is cut and nothing is counted released.
        local _,event,adapter=game_flight(44,{[2]=36},function(k) return k>=2 end,nil,.8)
        local c=adapter:status().counts
        check(event==nil and c.started_one_hander==1 and c.too_late==0 and c.released==0 and c.scored_one_hander==0,
            string.format("held to the touch, never let go: event %s, released %s",tostring(event),tostring(c.released)))
        local flight=adapter:flight()
        check(#flight==1 and flight[1].id==36 and flight[1].outcome=="cut",
            "this flight's list says cut: "..tostring(flight[1] and flight[1].outcome))
    end)
    case("every pick the refusal accepts finishes in the air on 44- and 45-step flights",function() -- A2 and A3
        -- Every pick step of a bar, a tail and a pose (tapped, and held to the end) on round fifteen's full hop. The
        -- last accepted step of each kind is the same on both flights: bar 22, tail 20, pose 24 (slice 1 accepted
        -- 21, 19 and 25, whose re-grip or recovery ended on the touch step of a 44-step flight).
        local kinds={{name="bar",id=34,last=22,count="started_barspin",score="scored_barspin"},
            {name="tail",id=52,last=20,count="started_tailwhip",score="scored_tailwhip"},
            {name="tapped pose",id=36,last=24,count="started_one_hander",score="scored_one_hander"},
            {name="held pose",id=42,last=24,count="started_one_hander",score="scored_one_hander",held=true}}
        for _,kind in ipairs(kinds) do
            for _,touch in ipairs({44,45}) do
                local last=0
                for p=1,30 do
                    local catch,pose,adapter=game_flight(touch,{[p]=kind.id},kind.held and function(k) return k>=p end or nil)
                    local c=adapter:status().counts
                    local where=string.format("a %s picked %d steps up, touch on %d",kind.name,p,touch)
                    local event=(kind.id==36 or kind.id==42) and pose or catch
                    if c[kind.count]==1 then
                        check(last==p-1,where..": accepted after a refused step")
                        last=p
                        check(event~=nil and event<touch and c[kind.score]==1,
                            where..": its event comes on an air step and scores: "..tostring(event))
                    else
                        check(c.too_late==1 and event==nil,where..": refused as too_late")
                    end
                end
                check(last==kind.last,string.format("a %s is accepted up to %d steps up and refused from %d, touch on %d: %s",
                    kind.name,kind.last,kind.last+1,touch,tostring(last)))
            end
        end
    end)
    case("every accepted pick finishes in the air when the touch comes a step before the predicted step",function()
        -- The margin of two steps (TOUCH_MARGIN_STEPS), at take-off speeds whose predicted touch ends in .5 of a step
        -- or more: 2.0 m/s (26.64 steps), 3.0 (39.97), 3.5 (46.63) and 4.2 (55.95), each touching one step before the
        -- predicted step as round fifteen's 3.39 m/s hop did (45.16 predicted, 44 flown). At 1.5 steps, which covers
        -- that hop, the last turns accepted here re-gripped on the touch step and a held pose was cut at every pick.
        local kinds={{name="bar",id=34,count="started_barspin",score="scored_barspin"},
            {name="tail",id=52,count="started_tailwhip",score="scored_tailwhip"},
            {name="tapped pose",id=36,count="started_one_hander",score="scored_one_hander"},
            {name="held pose",id=42,count="started_one_hander",score="scored_one_hander",held=true}}
        for _,vy in ipairs({2,3,3.5,4.2}) do
            local predicted=C.time_left(1,vy,1,0)/H
            local touch=math.floor(predicted)-1
            check(predicted%1>=.5,string.format("%.1f m/s: the predicted touch ends in .5 of a step or more: %.2f",vy,predicted))
            for _,kind in ipairs(kinds) do
                local last=0
                for p=1,touch-1 do
                    local held=kind.held and function(k) return k>=p end or nil
                    local catch,pose,adapter=game_flight(touch,{[p]=kind.id},held,nil,vy)
                    local c=adapter:status().counts
                    local where=string.format("%.1f m/s, touch on %d: a %s picked %d steps up",vy,touch,kind.name,p)
                    local event=(kind.id==36 or kind.id==42) and pose or catch
                    if c[kind.count]==1 then
                        check(last==p-1,where..": accepted after a refused step")
                        last=p
                        check(event~=nil and event<touch and c[kind.score]==1,
                            where..": its event comes on an air step and scores: "..tostring(event))
                    else
                        check(c.too_late==1 and event==nil,where..": refused as too_late")
                    end
                end
                check(last>=1,string.format("%.1f m/s, touch on %d: a %s picked one step up is accepted",vy,touch,kind.name))
            end
        end
    end)
    case("a turn caught near the touch re-grips in 2, 3 or 4 steps by the time left",function() -- A3
        check(C.regrip(1,GAME_VY,1,39*H)==C.catch_blend and math.abs(C.regrip(1,GAME_VY,1,40*H)-.045)<1e-12
            and math.abs(C.regrip(1,GAME_VY,1,41*H)-.03)<1e-12 and math.abs(C.regrip(1,GAME_VY,1,44*H)-.03)<1e-12
            and C.regrip(1,GAME_VY,1,10*H)==C.catch_blend,"6.16 steps left: 4; 5.16: 3; 4.16 and fewer: 2; early: 4")
        check(C.regrip(1,.5,1,41*H)==C.catch_blend and C.regrip(1,GAME_VY,.9,41*H)==C.catch_blend
            and C.regrip(nil,GAME_VY,1,41*H)==C.catch_blend,"an ungated or unknown flight keeps the 4-step re-grip")
        -- Through the preview on the 44-step flight: bars picked 20, 21 and 22 steps up come round on 39, 40 and 41.
        for _,row in ipairs({{20,4},{21,3},{22,2}}) do
            local around,release
            local catch=game_flight(44,{[row[1]]=34},nil,function(k,st)
                if k>row[1] and not around and not st.rotation_reserved then around=k;release=st.visual_targets.barspin_release end
            end)
            check(around==row[1]+19 and release==1,"comes round 19 steps after its pick, hands off: "..tostring(around))
            check(catch==around+row[2],string.format("picked %d steps up, re-gripped in %d steps: caught %s, event %s",
                row[1],row[2],tostring(around),tostring(catch)))
        end
        -- The held fixture, ungated: the catch comes 4 steps after the turn comes round, as in case 13.
        local f=fixture(check)
        local around,event=bar_trace(f,math.huge,30)
        check(around==19 and event==23,"ungated: round on 19, re-gripped on 23: "..tostring(around).." "..tostring(event))
    end)
    case("a turn caught whose re-grip the touch cut is late",function() -- A4
        -- Case 19's flight predicts the touch 47.3 steps up and touches on 44: a bar picked 24 steps up is started,
        -- comes round on 43 with a 2-step re-grip, and the wheels touch before it ends. A tail picked 22 steps up
        -- comes round on 43 too and is marked the same way.
        for _,t in ipairs({{id=34,pick=24,name="barspin"},{id=52,pick=22,name="tailwhip"}}) do
            local f=fixture(check)
            f:step(true)
            for k=0,44 do fly(f,k,k==t.pick and t.id or 255) end
            local c=f.adapter:status().counts
            check(c["started_"..t.name]==1 and c["caught_"..t.name]==1 and c["scored_"..t.name]==0,
                t.name..": caught, not scored")
            local flight=f.adapter:flight()
            check(#flight==1 and flight[1].id==t.id and flight[1].outcome=="late",t.name..": this flight's list says late: "
                ..tostring(flight[1] and flight[1].outcome))
        end
    end)
    case("refusals the old counters missed are counted once each",function()
        local f=fixture(check)
        local raw,actions=f:next(false,34)
        for _=1,2 do
            local out=f.adapter:preview(raw,actions)
            check(out.valid==false and out.issue=="neutral_ground_prime_required","not primed in the air")
        end
        check(f.adapter:counts().unprimed==1,"a pick before the ground prime is counted once, though previewed twice")
        local before=f.adapter:counts()
        check(rawequal(f.adapter:counts(),before) and rawequal(f.adapter:status().counts,before),
            "the same frozen counts come back while nothing changes")
        f:step(true);f:step(false);f:step(false,34);f:step(false)
        f:invalidate((f:next(false)))
        check(f.adapter:counts().invalidated==1 and not rawequal(f.adapter:counts(),before),
            "a turn still going when support proof is lost is counted invalidated")
    end)
    -- Slice 3 (round seventeen): the Crankflip (54), a third turn channel, the cranks once round backward in 18 steps
    -- with both feet off to 'hover', re-gripped in 2 to 4; and the Suicide No Hander (24), both hands to 'behind',
    -- entry 12 steps and recovery 9, held while the stick is held. Both exclusive with every other trick.
    local HAND_RELEASES={"release_left_hand","release_right_hand"}
    local FOOT_RELEASES={"release_left_foot","release_right_foot"}
    local TARGETS={"left_hand_target","right_hand_target","left_foot_target","right_foot_target"}
    -- Every target at rest: the angles 0, no target name, every release 0.
    local function at_rest(st,what)
        local v=st.visual_targets
        check(v.crankflip==0 and v.barspin==0 and v.tailwhip==0,what..": every angle at 0: "..tostring(v.crankflip))
        for _,name in ipairs(TARGETS) do check(v[name]==nil,what..": no target name: "..name) end
        for _,name in ipairs(RELEASES) do check(v[name]==0,what..": release at 0: "..name) end
    end
    -- One step of a crank in the air: the angle wraps within -pi .. pi, both feet go together and are named 'hover'
    -- exactly while they are off, and the hands, the bars and the frame stay as they are.
    local function crank_step(st,what)
        local v=st.visual_targets
        check(type(v.crankflip)=="number" and v.crankflip>=-math.pi and v.crankflip<=math.pi,what..": within -pi .. pi")
        check(v.release_left_foot==v.release_right_foot,what..": both feet together")
        local named=v.release_left_foot>0 and "hover" or nil
        check(v.left_foot_target==named and v.right_foot_target==named,what..": 'hover' while the feet are off")
        check(v.release_left_hand==0 and v.release_right_hand==0 and v.left_hand_target==nil
            and v.right_hand_target==nil,what..": the hands stay on")
        check(v.barspin==0 and v.tailwhip==0 and not st.rotation_reserved,what..": the bars and frame stay, the air turn is kept")
    end
    local function no_hand_step(st,what)
        local v=st.visual_targets
        check(v.release_left_hand==v.release_right_hand,what..": both hands together")
        local named=v.release_left_hand>0 and "behind" or nil
        check(v.left_hand_target==named and v.right_hand_target==named,what..": 'behind' while the hands are off")
        check(v.release_left_foot==0 and v.release_right_foot==0 and v.left_foot_target==nil
            and v.right_foot_target==nil and v.crankflip==0,what..": the feet stay on the pedals")
    end
    case("a crankflip turns the cranks once backward with the feet off and is caught in the air",function()
        -- Picked 18 steps up on the 44-step hop: turning on steps 19 to 36, caught on 36 with 9.16 steps left, so the
        -- re-grip takes 4 steps and its event comes on 40 (designer B's timing prototype: pick 18, event 40).
        local feet,turned,first_angle={},false,nil
        local catch,_,adapter=game_flight(44,{[18]=54},nil,function(k,st)
            if k>=44 then return end
            crank_step(st,"step "..k)
            feet[k]=st.visual_targets.release_left_foot
            if k<=18 then check(st.visual_targets.crankflip==0 and feet[k]==0,"at rest before the pick: step "..k) end
            if k==19 then first_angle=st.visual_targets.crankflip end
            if k>19 and k<36 and math.abs(st.visual_targets.crankflip)>3 then turned=true end
            if k>=40 then check(math.abs(st.visual_targets.crankflip)<1e-9 and feet[k]==0,"back at rest: step "..k) end
        end)
        check(first_angle<0,"the cranks turn backward: "..tostring(first_angle))
        check(turned,"the cranks pass half way round")
        -- The feet let go on a smoothstep over the first .30 of the turn (5.4 steps): not all at once.
        check(feet[19]>0 and feet[19]<.1 and feet[23]<1 and feet[25]==1,string.format(
            "the feet let go over 6 steps: %.3f %.3f %.3f",feet[19],feet[23],feet[25]))
        for k=25,30 do check(feet[k]==1,"the feet stay clear through the middle of the turn: step "..k) end
        for k=31,36 do
            check(feet[k]<feet[k-1] and feet[k-1]-feet[k]<.19 and feet[k]>=.4,
                "the feet approach the pedals together without snapping: step "..k)
        end
        -- The re-grip is CATCH_BLEND (.06 s) with 9.16 steps left: it ends on its 4th step.
        for k=37,39 do
            check(math.abs(feet[k]-.4*(1-(k-36)*H/C.catch_blend))<1e-9,"the re-grip brings the feet back: step "..k)
        end
        check(catch==40,"caught on 36 and re-gripped by 40: "..tostring(catch))
        local c=adapter:status().counts
        check(c.started_crankflip==1 and c.caught_crankflip==1 and c.scored_crankflip==1 and c.busy==0 and c.too_late==0
            and c.started_barspin==0 and c.started_tailwhip==0 and c.scored_barspin==0,"started, caught and scored once")
        local flight=adapter:flight()
        check(#flight==1 and flight[1].id==54 and flight[1].name=="Crankflip" and flight[1].outcome=="caught"
            and math.abs(flight[1].at-18*H)<1e-9,"this flight's list: Crankflip at 18 steps, caught")
    end)
    case("a crankflip's catch is one event on its own channel",function()
        local f=fixture(check)
        f:step(true);f:step(false);f:step(false,54)
        local rows={}
        for _=1,30 do
            local receipt=f:step(false)
            for _,e in ipairs(receipt.authored_events or {}) do rows[#rows+1]=e end
        end
        check(#rows==1,"one event: "..#rows)
        local e=rows[1]
        check(e.kind=="authored_channel_catch" and e.channel=="crankflip" and e.direction==-1 and e.movement_id==54
            and e.catch_phase=="regrip_complete" and e.prediction_only==true and e.native_catch==false
            and e.completion_qualified==false,"channel crankflip, direction -1, movement 54, an authored catch only")
        -- The bar's and the tail's events carry no movement id, as before (score_runtime keys them by direction).
        local g=fixture(check)
        g:step(true);g:step(false);g:step(false,34)
        local bar
        for _=1,30 do bar=bar or catch_event(g:step(false)) end
        check(bar.channel=="barspin" and bar.movement_id==nil,"the bar's event is as it was")
        at_rest(f.adapter:status(),"after the crank")
    end)
    case("a no hander takes both hands off together and a tap plays it whole",function()
        -- Tapped 18 steps up: entering on steps 19 to 30, recovering from 30 over 9 steps, back on 39 (B: 39).
        local hands={}
        local _,event,adapter=game_flight(44,{[18]=24},nil,function(k,st)
            if k>=44 then return end
            no_hand_step(st,"step "..k)
            hands[k]=st.visual_targets.release_left_hand
            if k<=18 then check(hands[k]==0,"on before the pick: step "..k) end
        end)
        -- The release is the pose's smoothstep phase, not the one hander's 2-step ramp: B drew the path by it.
        local phase=1/60/.19
        check(math.abs(hands[19]-phase*phase*(3-2*phase))<1e-9 and hands[29]<1,string.format(
            "the hands go out by the entry's smoothstep: %.4f %.4f",hands[19],hands[29]))
        for k=20,29 do check(hands[k]>hands[k-1],"out a little more each step: "..k) end
        check(hands[30]==1 and hands[31]<1,"the entry ends on 30 and the tap's recovery begins there")
        check(event==39 and hands[39]==0,"back on 39: "..tostring(event))
        local c=adapter:status().counts
        check(c.started_no_hander==1 and c.scored_no_hander==1 and c.released==0 and c.started_one_hander==0
            and c.scored_one_hander==0,"started and scored once, and a tap is not counted released")
        local flight=adapter:flight()
        check(#flight==1 and flight[1].id==24 and flight[1].name=="Suicide" and flight[1].outcome=="done"
            and math.abs(flight[1].at-18*H)<1e-9,"this flight's list: Suicide at 18 steps, done")
        -- Its event: the pose channel 'no_hander', movement 24, both sides.
        local f=fixture(check)
        f:step(true);f:step(false);f:step(false,24)
        local rows={}
        for _=1,30 do
            local receipt=f:step(false)
            for _,e in ipairs(receipt.authored_events or {}) do rows[#rows+1]=e end
        end
        check(#rows==1 and rows[1].kind=="authored_pose_recovery" and rows[1].channel=="no_hander"
            and rows[1].movement_id==24 and rows[1].side=="both" and rows[1].prediction_only==true
            and rows[1].native_landing==false,"one event: no_hander, movement 24, side both")
        at_rest(f.adapter:status(),"after the no hander")
    end)
    case("a no hander held lets go by itself before the touch and is done",function()
        -- Held from 18 steps up to the end: its own let-go (9 + 1 + 2 = 12 steps) lets go on 34, back on 43 (B: 34, 43).
        for _,touch in ipairs({44,45}) do
            -- The recovery begins on the let-go step with the hands still all the way off, and moves them from the next.
            local coming
            local _,event,adapter=game_flight(touch,{[18]=24},function(k) return k>=18 end,function(k,st)
                local r=st.visual_targets.release_left_hand
                if k>30 and not coming and r<1 then coming=k end
                if k<touch then no_hand_step(st,"held, step "..k) end
            end)
            local what="held from 18, touch on "..touch
            check(coming==35 and event==43,what..string.format(": let go on 34, coming back from %s, back on %s",
                tostring(coming),tostring(event)))
            local c=adapter:status().counts
            check(c.started_no_hander==1 and c.scored_no_hander==1 and c.released==1 and c.too_late==0,
                what..": let go by the adapter, counted released, scored once")
            check(adapter:flight()[1].outcome=="done",what..": done")
        end
        -- Let go by the stick before the let-go point: done, not counted released.
        local _,event,adapter=game_flight(44,{[18]=24},function(k) return k>=18 and k<31 end)
        local c=adapter:status().counts
        check(event==40 and c.scored_no_hander==1 and c.released==0,
            "let go by the stick on 31, back on 40, not released: "..tostring(event).." "..tostring(c.released))
    end)
    -- A walk of every pick step for one kind on one flight: the last accepted pick, each accepted pick's event on an
    -- air step and scored, each later one refused as too_late. watch checks every step of every walk.
    local function walk(kind,touch,vy,last_step,watch,h)
        local last=0
        for p=1,last_step do
            local held=kind.held and function(k) return k>=p end or nil
            local catch,pose,adapter=game_flight(touch,{[p]=kind.id},held,watch,vy,h)
            local c=adapter:status().counts
            local where=string.format("%.2f m/s, touch on %d: a %s picked %d steps up",vy or GAME_VY,touch,kind.name,p)
            local event=kind.pose and pose or catch
            if c[kind.count]==1 then
                check(last==p-1,where..": accepted after a refused step")
                last=p
                check(event~=nil and event<touch and c[kind.score]==1,where..": its event comes on an air step and scores: "
                    ..tostring(event))
                check(adapter:flight()[1].outcome==kind.outcome,where..": "..kind.outcome)
            else
                check(c.too_late==1 and event==nil and c.busy==0,where..": refused as too_late")
                check(#adapter:flight()==0,where..": nothing in the flight's list")
            end
        end
        return last
    end
    local NEW_KINDS={{name="crankflip",id=54,last=23,count="started_crankflip",score="scored_crankflip",outcome="caught"},
        {name="tapped no hander",id=24,last=22,count="started_no_hander",score="scored_no_hander",outcome="done",pose=true},
        {name="held no hander",id=24,last=22,count="started_no_hander",score="scored_no_hander",outcome="done",pose=true,
            held=true}}
    case("every crankflip and no hander the refusal accepts finishes in the air on 44- and 45-step flights",function()
        -- Crank need 18 + 2 + 2 = 22 steps: last pick 23 (caught on 41, a 2-step re-grip ends on 43). No hander need
        -- 12 + 9 + 2 = 23: last pick 22 (back on 43, tapped or held).
        check(math.abs(C.need.crank-22*H)<1e-12 and math.abs(C.need.no_hander-23*H)<1e-12
            and math.abs(C.need.no_hander_let_go-12*H)<1e-12,"the needs: 22, 23 and 12 steps")
        for _,kind in ipairs(NEW_KINDS) do
            for _,touch in ipairs({44,45}) do
                local last=walk(kind,touch,nil,30,function(k,st,grounded)
                    if not grounded then
                        if kind.pose then no_hand_step(st,kind.name.." step "..k) else crank_step(st,kind.name.." step "..k) end
                    end
                end)
                check(last==kind.last,string.format("a %s is accepted up to %d steps up and refused from %d, touch on %d: %s",
                    kind.name,kind.last,kind.last+1,touch,tostring(last)))
            end
        end
    end)
    case("the crankflip's last accepted pick is caught in the air at the game's own step",function()
        -- The game sends its own step, the float32 0x3C888888 = .01666666567 (16666666 ns): 18 of them come to
        -- .29999998 s, a hair under CRANK_SECONDS, and the turn came round on its 19th step. Picked 23 steps up, the
        -- last the refusal accepts, it came round on 42 and its re-grip ended on the touch step of a 44-step hop, with
        -- no catch event in the air: 'Crankflip at 0.38 s caught late' in t1044 and t1063 (2026-11-29, the bike astride
        -- a 0.2 m step), 'caught' on the 45-step hop of t1028. Every case above carries 1/60 as a double, whose 18
        -- steps come to .30 exactly. The turn's end is now counted as steps() counts it (TURN_SLACK): round on 41 and
        -- the re-grip's event on 43 at every step Ride admits (within 1e-7 of 1/60; the shortest and the longest
        -- float32 of those are HLOW and HHIGH).
        check(H32<H and H-H32<1e-7 and 18*H32<C.crank_seconds and 19*H32>C.crank_seconds,
            "the game's step is a hair under 1/60, and 18 of them a hair under the crank's time")
        check(HLOW<H32 and H-HLOW<1e-7 and 18*HLOW<C.crank_seconds-1e-6 and HHIGH>H and HHIGH-H<1e-7,
            "the shortest step admitted: 18 of them are more than 1e-6 s short of the crank's time")
        for _,touch in ipairs({44,45}) do
            for _,h in ipairs({H32,H,HLOW,HHIGH}) do
                local catch,_,adapter=game_flight(touch,{[23]=54},nil,nil,nil,h)
                local what=string.format("a crankflip picked 23 steps up, touch on %d, step %.12f",touch,h)
                check(catch==43,what..": its re-grip ends in the air, on 43: "..tostring(catch))
                local flight=adapter:flight()
                check(#flight==1 and flight[1].id==54 and flight[1].outcome=="caught",what..": caught, not late")
                local c=adapter:status().counts
                check(c.started_crankflip==1 and c.caught_crankflip==1 and c.scored_crankflip==1 and c.too_late==0,
                    what..": started, caught and scored once")
            end
        end
        -- Every pick of the Crankflip and the No Hander (tapped and held) at the game's step and at the shortest: the
        -- same last picks, each finishing in the air.
        for _,kind in ipairs(NEW_KINDS) do
            for _,touch in ipairs({44,45}) do
                for _,h in ipairs({H32,HLOW}) do
                    local last=walk(kind,touch,nil,30,nil,h)
                    check(last==kind.last,string.format("at step %.12f a %s is accepted up to %d steps up, touch on %d: %s",
                        h,kind.name,kind.last,touch,tostring(last)))
                end
            end
        end
    end)
    case("each turn channel comes round on the same step at the game's step as at 1/60",function()
        -- Picked 5 steps up on a 45-step flight, with time for the whole .06 s re-grip (4 steps): the bar's .31 s comes
        -- round on its 19th step, the tail's .34 on its 21st and the crank's .30 on its 18th, at every step. TURN_SLACK
        -- must reach the crank's 18 steps at the shortest step admitted and stay far under half a step, where the
        -- tail's 20.4 would come round on its 20th.
        for _,kind in ipairs({{name="barspin",id=34,turn=19},{name="tailwhip",id=52,turn=21},{name="crankflip",id=54,turn=18}}) do
            for _,h in ipairs({H,H32,HLOW,HHIGH}) do
                local catch,_,adapter=game_flight(45,{[5]=kind.id},nil,nil,nil,h)
                check(catch==5+kind.turn+4,string.format("a %s picked 5 steps up, step %.12f: round on %d, its event on %d: %s",
                    kind.name,h,5+kind.turn,5+kind.turn+4,tostring(catch)))
                check(adapter:flight()[1].outcome=="caught",kind.name..": caught")
            end
        end
    end)
    case("at the game's step the cranks are a whole turn round on the step the crankflip comes round",function()
        -- The catch step snaps the turn to a whole one: the drawn crank angle is 0 exactly from that step on, not the
        -- 6.7e-14 short of a turn that 18 float32 steps of .30 s give through the smoothstep.
        for _,h in ipairs({H,H32,HLOW}) do
            local seen=0
            game_flight(45,{[5]=54},nil,function(k,st,grounded)
                if not grounded and k>=5+18 then
                    check(st.visual_targets.crankflip==0,string.format("step %.12f, step %d: the cranks a whole turn round: %.3g",
                        h,k,st.visual_targets.crankflip))
                    seen+=1
                end
            end,nil,h)
            check(seen>=4,"the steps after the turn were watched: "..seen)
        end
    end)
    case("every accepted crankflip comes round on the same step at the game's step as at 1/60",function()
        -- Not only the last pick: each pick the refusal accepts on a 44- and a 45-step flight has its catch event on
        -- the same step at the game's float32 step as at the double 1/60.
        for _,touch in ipairs({44,45}) do
            for p=1,23 do
                local a=game_flight(touch,{[p]=54})
                local b=game_flight(touch,{[p]=54},nil,nil,nil,H32)
                check(a~=nil and a==b,string.format("touch on %d, a crankflip picked %d steps up: its event on %s and %s",
                    touch,p,tostring(a),tostring(b)))
            end
        end
    end)
    case("every accepted crankflip and no hander finishes in the air at the other take-off speeds",function()
        -- The four speeds the built tricks walk (2.0, 3.0, 3.5 and 4.2 m/s), each touching a step before the step
        -- of its predicted touch, which ends in .5 of a step or more.
        for _,vy in ipairs({2,3,3.5,4.2}) do
            local predicted=C.time_left(1,vy,1,0)/H
            local touch=math.floor(predicted)-1
            for _,kind in ipairs(NEW_KINDS) do
                local last=walk(kind,touch,vy,touch-1)
                local need=kind.pose and C.need.no_hander or C.need.crank
                -- The last accepted pick is the last whose predicted time left covers the need.
                check(last>=1 and last==math.floor(predicted-need/H+1e-9),string.format(
                    "%.1f m/s, touch on %d: a %s accepted up to %d steps up",vy,touch,kind.name,last))
            end
        end
    end)
    case("the crankflip and the no hander are busy both ways with every trick",function()
        local others={{id=34,name="barspin",count="started_barspin",score="scored_barspin"},
            {id=52,name="tailwhip",count="started_tailwhip",score="scored_tailwhip"},
            {id=36,name="one hander",count="started_one_hander",score="scored_one_hander"},
            {id=66,name="one footer",count="started_one_footer",score="scored_one_footer"},
            {id=54,name="crankflip",count="started_crankflip",score="scored_crankflip"},
            {id=24,name="no hander",count="started_no_hander",score="scored_no_hander"}}
        for _,new in ipairs({others[5],others[6]}) do
            for _,other in ipairs(others) do
                -- Each order: the first picked 2 steps up, the second 8 steps up while the first is still going.
                for _,pair in ipairs({{new,other},{other,new}}) do
                    local first,second=pair[1],pair[2]
                    local _,_,adapter=game_flight(44,{[2]=first.id,[8]=second.id})
                    local c=adapter:status().counts
                    local what=first.name.." then "..second.name
                    if first==second then
                        check(c[first.count]==1 and c[first.score]==1 and c.busy==1,what..": the second is busy")
                    else
                        check(c[first.count]==1 and c[first.score]==1 and c[second.count]==0 and c.busy==1
                            and c.too_late==0,what..": the first scores, the second is busy and starts nothing")
                    end
                    check(#adapter:flight()==1,what..": one trick in the flight's list")
                end
            end
        end
        -- The re-grips are busy too: a crank caught on 20 re-grips on 21 to 24, a bar caught on 21 on 22 to 25.
        local _,_,a=game_flight(44,{[2]=54,[21]=34})
        check(a:status().counts.busy==1 and a:status().counts.started_barspin==0,"a bar during the crank's re-grip is busy")
        local _,_,b=game_flight(44,{[2]=34,[22]=54})
        check(b:status().counts.busy==1 and b:status().counts.started_crankflip==0,"a crank during the bar's re-grip is busy")
        local _,_,d=game_flight(44,{[2]=54,[21]=24})
        check(d:status().counts.busy==1 and d:status().counts.started_no_hander==0,"a no hander during the crank's re-grip is busy")
        -- On the held fixture, ungated, the crank turns 18 steps after its pick and re-grips in 4: a bar on the 22nd
        -- step after is busy (the re-grip ends on it), on the 23rd it starts.
        for _,row in ipairs({{21,"busy"},{22,"started"}}) do
            local f=fixture(check)
            f:step(true);f:step(false);f:step(false,54)
            for _=1,row[1] do f:step(false) end
            f:step(false,34)
            local c=f.adapter:status().counts
            check(c.scored_crankflip==1 and (row[2]=="busy" and c.busy==1 and c.started_barspin==0
                or row[2]=="started" and c.busy==0 and c.started_barspin==1),
                string.format("a bar %d steps after the crank's pick is %s",row[1]+1,row[2]))
        end
    end)
    case("a stop or a lost support in the middle of a crankflip or a no hander leaves every target at rest",function()
        for _,t in ipairs({{id=54,mid=8,name="crankflip"},{id=54,mid=19,name="crankflip re-gripping"},
            {id=24,mid=6,name="no hander entering"},{id=24,mid=16,name="no hander held",held=true}}) do
            for _,how in ipairs({"stop","invalidate"}) do
                local f=fixture(check)
                f:step(true);f:step(false);f:step(false,t.id)
                for k=1,t.mid do f:step(false,255,{neutral=not t.held}) end
                local mid=f.adapter:status().visual_targets
                check((mid.left_foot_target or mid.left_hand_target)~=nil,t.name..": a target is named before the "..how)
                if how=="stop" then
                    f.adapter:cancel("constructed_ride_stop")
                    local st=f.adapter:status()
                    check(st.stopped==true,t.name..": stopped")
                    at_rest(st,t.name.." stopped")
                else
                    f:invalidate((f:next(false)))
                    local st=f.adapter:status()
                    neutral(check,st)
                    at_rest(st,t.name.." invalidated")
                    check(st.counts.invalidated==1,t.name..": counted invalidated")
                    -- Known neutral ground again, and a fresh trick runs from rest.
                    f:step(true);f:step(false);f:step(false,t.id)
                    for _=1,30 do f:step(false) end
                    at_rest(f.adapter:status(),t.name.." after a fresh one")
                end
                local c=f.adapter:status().counts
                check(c.scored_crankflip==(how=="invalidate" and t.id==54 and 1 or 0)
                    and c.scored_no_hander==(how=="invalidate" and t.id==24 and 1 or 0),t.name..": the cut one never scores")
            end
        end
    end)
    -- One preview refused for its actions in the middle of a trick (here a packet whose h is not the frame's) still
    -- observes the frame. Without that every later frame read as a gap after it and was refused (body_serial_gap), on
    -- the ground too, and Ride kept drawing the cranks half turned with the feet on 'hover' until a stop (round 17's
    -- tricks review, review_probe2 F; the bar froze the same way at 7d6fb151).
    case("one preview refused in the middle of a trick does not freeze the adapter",function()
        for _,t in ipairs({{id=54,name="crankflip",score="scored_crankflip"},{id=24,name="no hander",score="scored_no_hander"},
            {id=34,name="barspin",score="scored_barspin"}}) do
            local f=fixture(check)
            f:step(true);f:step(false);f:step(false,t.id)
            for _=1,6 do f:step(false) end
            local mid=f.adapter:status().visual_targets
            check(mid.crankflip~=0 or mid.release_left_hand>0 or mid.barspin~=0,t.name..": going before the refused step")
            local raw,actions=f:next(false);actions.h=1
            local out,token=f.adapter:preview(raw,actions)
            check(out.valid==false and out.issue=="invalid_mapped_barspin_actions" and token==nil,
                t.name..": the bad packet is refused: "..tostring(out.issue))
            -- f:step checks every later preview is a candidate and adopts it.
            for _=1,30 do f:step(false) end
            local st=f.adapter:status()
            at_rest(st,t.name.." after the refused step")
            check(st.counts[t.score]==1,t.name..": it finishes and scores once")
            for _=1,3 do f:step(true) end
            at_rest(f.adapter:status(),t.name.." on the ground")
        end
    end)
    case("a crankflip or no hander the touch cuts is late or cut in the flight's list",function()
        -- Case 19's flight predicts the touch 47.3 steps up and touches on 44. A crank picked 24 steps up is started
        -- (23.3 steps left, need 22), comes round on 42 with a 3-step re-grip and the wheels touch before it ends. A
        -- no hander tapped 24 steps up (need 23) would be back on 45.
        for _,t in ipairs({{id=54,outcome="late",count="started_crankflip",score="scored_crankflip"},
            {id=24,outcome="cut",count="started_no_hander",score="scored_no_hander"}}) do
            local f=fixture(check)
            f:step(true)
            for k=0,44 do fly(f,k,k==24 and t.id or 255) end
            local st=f.adapter:status()
            local c=st.counts
            check(c[t.count]==1 and c[t.score]==0 and c.too_late==0,t.outcome..": started, not scored")
            check(c.caught_crankflip==(t.id==54 and 1 or 0),t.outcome..": the crank was caught")
            local flight=f.adapter:flight()
            check(#flight==1 and flight[1].id==t.id and flight[1].outcome==t.outcome,"this flight's list says "..t.outcome..": "
                ..tostring(flight[1] and flight[1].outcome))
            at_rest(st,t.outcome.." on the ground")
        end
        -- Later each is refused: the crank from 26 steps up (21.3 left), the no hander from 25 (22.3).
        for _,row in ipairs({{54,26},{24,25}}) do
            local f=fixture(check)
            f:step(true)
            for k=0,44 do fly(f,k,k==row[2] and row[1] or 255) end
            check(f.adapter:status().counts.too_late==1 and #f.adapter:flight()==0,row[1]..": refused "..row[2].." steps up")
        end
    end)
    case("the crankflip's and no hander's requests are checked like the others",function()
        -- A changed action on an already seen observation is refused, as for every other request.
        local f
        for _,id in ipairs({54,24}) do
            f=fixture(check)
            f:step(true);f:step(false)
            local raw,actions=f:next(false,id)
            local out=f.adapter:preview(raw,actions)
            check(out.valid==true,id..": the request is admitted")
            local _,plain=f:make(f.n,false,255,{source=raw.source,neutral=false})
            plain.physics_epoch=raw.physics_epoch
            out=f.adapter:preview(raw,plain)
            check(out.valid==false and out.issue=="actions_duplicate_changed",id..": the same observation cannot lose it")
        end
        -- A crank id with a bar side is not a crank.
        local bad_raw,bad=f:next(false,54);bad.handlebar="left"
        check(f.adapter:preview(bad_raw,bad).issue=="invalid_mapped_barspin_actions","a crank id with a bar side is refused")
        -- The counts start at 0 and name every new trick.
        local c=fixture(check).adapter:counts()
        for _,name in ipairs({"started_crankflip","caught_crankflip","scored_crankflip","started_no_hander",
            "scored_no_hander"}) do check(c[name]==0,"counted from 0: "..name) end
        -- Before any trick the targets are at rest, and the crank's channel is exported for the timing suites.
        at_rest(fixture(check).adapter:status(),"a new adapter")
        check(C.crank_seconds==.30 and C.crank_foot_ramp==.30 and C.no_hander.enter_seconds==.19
            and C.no_hander.recover_seconds==.14,"the channels' times")
    end)
    -- Part I (round seventeen): the Invert (22), the whole drawn bike and rider rolled by pi/2 times the pose's phase
    -- while the body stays upright, on the shared pose machine with the no hander's times and one step held at full
    -- (least_hold_steps). Picked k: entering on k+1 .. k+12 (full on k+12), held on k+13, recovering over 9 steps.
    local ROLL=math.pi/2
    local function smooth(t) return t*t*(3-2*t) end
    -- One step of an Invert: nothing lets go, nothing is named, nothing turns; the roll is within 0 .. pi/2.
    local function invert_step(st,what)
        local v=st.visual_targets
        for _,name in ipairs(RELEASES) do check(v[name]==0,what..": nothing lets go: "..name) end
        for _,name in ipairs(TARGETS) do check(v[name]==nil,what..": no target name: "..name) end
        check(v.barspin==0 and v.tailwhip==0 and v.crankflip==0 and not st.rotation_reserved,what..": nothing turns")
        check(type(v.trick_roll)=="number" and v.trick_roll>=0 and v.trick_roll<=ROLL,what..": the roll within 0 .. pi/2: "
            ..tostring(v.trick_roll))
    end
    -- The phase an Invert picked on step pick has on step k, tapped, or held until the step release_at (its let-go):
    -- the entry's smoothstep over .19 s, full until the recovery begins, then down over .14 s.
    local function invert_phase(pick,k,release_at)
        local j=k-pick
        if j<=0 then return 0 end
        if j<12 then return smooth(j*H/.19) end
        local recover_from=math.max(pick+13,release_at or pick+13)
        if k<=recover_from then return 1 end
        return 1-smooth(math.min(1,(k-recover_from)*H/.14))
    end
    case("an Invert tapped rolls the drawing by pi/2 times its phase and is held one step at full",function()
        for _,pick in ipairs({18,21}) do
            local rolls={}
            local _,event,adapter=game_flight(44,{[pick]=22},nil,function(k,st,grounded)
                local v=st.visual_targets
                rolls[k]=v.trick_roll
                if grounded then check(v.trick_roll==0,"exactly 0 on the grounded step: "..tostring(v.trick_roll)) return end
                invert_step(st,"pick "..pick..", step "..k)
                check(math.abs(v.trick_roll-ROLL*invert_phase(pick,k))<1e-12,string.format(
                    "pick %d, step %d: pi/2 times the phase %.6f: %.6f",pick,k,invert_phase(pick,k),v.trick_roll/ROLL))
            end)
            local what="tapped "..pick.." steps up"
            -- Full on the entry's last step (k+12) and held there one step more (k+13): two steps at pi/2, no more.
            local full={}
            for k=0,43 do if rolls[k]==ROLL then full[#full+1]=k end end
            check(#full==2 and full[1]==pick+12 and full[2]==pick+13,what..": at full on "..table.concat(full," "))
            -- The phases never turn back before the held step: without the hold the tap went .996, 1, .961.
            for k=pick+1,pick+13 do check(rolls[k]>=rolls[k-1],what..": never turning back before the held step: "..k) end
            check(rolls[pick+14]<ROLL and rolls[pick+22]==0 and rolls[pick+21]>0,what..": recovering over 9 steps")
            check(event==pick+22,what..": its event on the step it is upright: "..tostring(event))
            local c=adapter:status().counts
            check(c.started_invert==1 and c.scored_invert==1 and c.released==0 and c.busy==0 and c.too_late==0
                and c.started_no_hander==0 and c.scored_no_hander==0,what..": started and scored once, not released")
            local flight=adapter:flight()
            check(#flight==1 and flight[1].id==22 and flight[1].name=="Invert" and flight[1].outcome=="done"
                and math.abs(flight[1].at-pick*H)<1e-9,what..": this flight's list: Invert, done")
        end
        -- Idle, and before any trick, the roll is exactly 0.
        local idle=fixture(check)
        check(idle.adapter:status().visual_targets.trick_roll==0,"a new adapter has no roll")
        idle:step(true);idle:step(false)
        for _=1,5 do check(idle:step(false).visual_targets.trick_roll==0,"an idle air step has no roll") end
        check(C.Model.target(C.Model.new(),nil,nil,nil,nil,nil,nil).trick_roll==0,"no Invert channel reads as no roll")
    end)
    case("an Invert's event is one, on its own channel, and a held one lets go by itself before the touch",function()
        local f=fixture(check)
        f:step(true);f:step(false);f:step(false,22)
        local rows={}
        for _=1,30 do
            local receipt=f:step(false)
            for _,e in ipairs(receipt.authored_events or {}) do rows[#rows+1]=e end
        end
        check(#rows==1 and rows[1].kind=="authored_pose_recovery" and rows[1].channel=="invert"
            and rows[1].movement_id==22 and rows[1].side=="both" and rows[1].prediction_only==true
            and rows[1].native_landing==false and rows[1].completion_qualified==false,
            "one event: invert, movement 22, side both, an authored prediction only")
        at_rest(f.adapter:status(),"after the Invert")
        check(f.adapter:status().visual_targets.trick_roll==0,"no roll after the Invert")
        -- Held from 18 steps up to the end: its let-go (9 + 1 + 2 = 12 steps) falls due 34 steps up, upright on 43.
        for _,touch in ipairs({44,45}) do
            local rolls={}
            local _,event,adapter=game_flight(touch,{[18]=22},function(k) return k>=18 end,function(k,st,grounded)
                rolls[k]=st.visual_targets.trick_roll
                if grounded then check(rolls[k]==0,"exactly 0 on the grounded step") return end
                invert_step(st,"held, step "..k)
                check(math.abs(rolls[k]-ROLL*invert_phase(18,k,34))<1e-12,"held, step "..k..": pi/2 times the phase")
            end)
            local what="held from 18, touch on "..touch
            check(rolls[34]==ROLL and rolls[35]<ROLL and rolls[42]>0 and rolls[43]==0 and event==43,
                what..": let go on 34, upright on 43: "..tostring(event))
            local c=adapter:status().counts
            check(c.started_invert==1 and c.scored_invert==1 and c.released==1 and c.too_late==0,
                what..": let go by the adapter, counted released, scored once")
            check(adapter:flight()[1].outcome=="done",what..": done")
        end
        -- Let go by the stick before the let-go point: done, not counted released.
        local _,event,adapter=game_flight(44,{[18]=22},function(k) return k>=18 and k<32 end)
        local c=adapter:status().counts
        check(event==41 and c.scored_invert==1 and c.released==0,
            "let go by the stick on 32, upright on 41, not released: "..tostring(event).." "..tostring(c.released))
    end)
    case("the least hold is the Invert's alone and holds against a let-go due during the entry",function()
        check(C.invert.id==22 and C.invert.enter_seconds==.19 and C.invert.recover_seconds==.14
            and C.invert.least_hold_steps==1 and C.no_hander.least_hold_steps==nil,"the Invert's spec; the no hander has no hold")
        check(math.abs(C.need.invert-24*H)<1e-12 and math.abs(C.need.invert_let_go-12*H)<1e-12,"the needs: 24 and 12 steps")
        -- The pure machine with the let-go due from the pick on: it still enters all the way, holds one step and
        -- recovers; the same spec without the hold recovers from the entry's last step, as the no hander does.
        local function phases(spec)
            local m=C.OneHand.advance(C.OneHand.new(),H,false,true,false,true,true,"both",false,spec)
            m=C.OneHand.advance(m,H,false,false,true,false,true,"both",false,spec)
            local out={}
            for k=1,30 do
                m=C.OneHand.advance(m,H,false,false,false,true,true,"both",true,spec)
                out[k]=m.phase
            end
            return out
        end
        local held,bare=phases(C.invert),phases({id=22,enter_seconds=.19,recover_seconds=.14})
        check(held[11]<1 and held[12]==1 and held[13]==1 and held[14]<1 and held[21]>0 and held[22]==0,
            string.format("held: entry to 12, held on 13, back on 22: %.4f %.4f %.4f %.4f",held[11],held[12],held[13],held[14]))
        check(bare[12]==1 and bare[13]<1 and bare[21]==0,string.format("without the hold: .996, 1, %.3f",bare[13]))
        -- Through the preview: a pick the late refusal could not see (the body 10 cm under its take-off height on the
        -- pick step only, so no time is predicted there) 23 steps up on a flight predicted to touch 45.16 steps up and
        -- touching on 46. Its let-go falls due 34 steps up, in the entry (24 .. 35): it enters, is held on 36 and is
        -- upright on 45, before the predicted touch.
        local g_eff=2*GAME_VY/((46-.5)*H)
        local f=fixture(check)
        f:step(true)
        local rolls,event={},nil
        for k=0,46 do
            local t=k*H
            local y=k==23 and .9 or 1+GAME_VY*t-g_eff/2*t*t
            local grounded=k==46
            local receipt=f:step(grounded,k==23 and 22 or 255,{y=y,vy=GAME_VY-g_eff*t,neutral=k<23})
            rolls[k]=f.adapter:status().visual_targets.trick_roll
            if pose_event(receipt) then event=k end
        end
        check(rolls[34]<ROLL and rolls[35]==ROLL and rolls[36]==ROLL and rolls[37]<ROLL and rolls[44]>0 and rolls[45]==0
            and event==45 and rolls[46]==0,string.format("entered on 35, held on 36, upright on 45: %.4f %.4f %s",
                rolls[34]/ROLL,rolls[37]/ROLL,tostring(event)))
        local c=f.adapter:status().counts
        check(c.started_invert==1 and c.scored_invert==1 and c.released==1,"let go by the adapter and scored")
    end)
    local INVERT_KINDS={{name="tapped Invert",id=22,last=21,count="started_invert",score="scored_invert",outcome="done",
        pose=true},{name="held Invert",id=22,last=21,count="started_invert",score="scored_invert",outcome="done",pose=true,
        held=true}}
    local function invert_watch(name)
        return function(k,st,grounded)
            if grounded then check(st.visual_targets.trick_roll==0,name.." step "..k..": exactly 0 on the ground")
            else invert_step(st,name.." step "..k) end
        end
    end
    case("every Invert the refusal accepts finishes in the air on 44- and 45-step flights",function()
        -- Need 12 + 1 + 9 + 2 = 24 steps: the last pick 21 (24.16 steps left) is upright on 43; 22 is refused.
        for _,kind in ipairs(INVERT_KINDS) do
            for _,touch in ipairs({44,45}) do
                local last=walk(kind,touch,nil,30,invert_watch(kind.name))
                check(last==kind.last,string.format("a %s is accepted up to %d steps up and refused from %d, touch on %d: %s",
                    kind.name,kind.last,kind.last+1,touch,tostring(last)))
            end
        end
    end)
    case("every accepted Invert finishes in the air at the other take-off speeds",function()
        for _,vy in ipairs({2,3,3.5,4.2}) do
            local predicted=C.time_left(1,vy,1,0)/H
            local touch=math.floor(predicted)-1
            for _,kind in ipairs(INVERT_KINDS) do
                local last=walk(kind,touch,vy,touch-1,invert_watch(kind.name))
                check(last>=1 and last==math.floor(predicted-C.need.invert/H+1e-9),string.format(
                    "%.1f m/s, touch on %d: a %s accepted up to %d steps up",vy,touch,kind.name,last))
            end
        end
    end)
    case("the Invert is busy both ways with every other trick",function()
        local others={{id=34,name="barspin left",count="started_barspin",score="scored_barspin"},
            {id=44,name="barspin right",count="started_barspin",score="scored_barspin"},
            {id=52,name="tailwhip right",count="started_tailwhip",score="scored_tailwhip"},
            {id=56,name="tailwhip left",count="started_tailwhip",score="scored_tailwhip"},
            {id=36,name="one hander left",count="started_one_hander",score="scored_one_hander"},
            {id=42,name="one hander right",count="started_one_hander",score="scored_one_hander"},
            {id=66,name="one footer left",count="started_one_footer",score="scored_one_footer"},
            {id=72,name="one footer right",count="started_one_footer",score="scored_one_footer"},
            {id=54,name="crankflip",count="started_crankflip",score="scored_crankflip"},
            {id=24,name="no hander",count="started_no_hander",score="scored_no_hander"},
            {id=22,name="Invert",count="started_invert",score="scored_invert"}}
        local inv=others[11]
        for _,other in ipairs(others) do
            -- Each order: the first picked 2 steps up, the second 8 steps up while the first is still going.
            for _,pair in ipairs({{inv,other},{other,inv}}) do
                local first,second=pair[1],pair[2]
                local what=first.name.." then "..second.name
                local _,_,adapter=game_flight(44,{[2]=first.id,[8]=second.id},nil,function(k,st)
                    if first~=inv then check(st.visual_targets.trick_roll==0,what..": no roll, step "..k) end
                end)
                local c=adapter:status().counts
                if first==second then
                    check(c[first.count]==1 and c[first.score]==1 and c.busy==1,what..": the second is busy")
                else
                    check(c[first.count]==1 and c[first.score]==1 and c[second.count]==0 and c.busy==1
                        and c.too_late==0,what..": the first scores, the second is busy and starts nothing")
                end
                check(#adapter:flight()==1,what..": one trick in the flight's list")
            end
        end
        -- A re-grip is busy too: a bar caught on 21 re-grips on 22 to 25, a crank caught on 20 on 21 to 24.
        local _,_,a=game_flight(44,{[2]=34,[22]=22})
        check(a:status().counts.busy==1 and a:status().counts.started_invert==0,"an Invert during the bar's re-grip is busy")
        local _,_,b=game_flight(44,{[2]=54,[21]=22})
        check(b:status().counts.busy==1 and b:status().counts.started_invert==0,"an Invert during the crank's re-grip is busy")
        -- And on its held step: picked 2 steps up, at full on 14 and 15, recovering from 16 to 24.
        for _,q in ipairs({15,23}) do
            local _,_,d=game_flight(44,{[2]=22,[q]=34})
            check(d:status().counts.busy==1 and d:status().counts.started_barspin==0,"a bar on step "..q.." is busy")
        end
        -- On the held fixture, ungated, a tap is upright on the 22nd step after its pick: a bar on that step is busy
        -- (the pose ends on it), on the 23rd it starts.
        for _,row in ipairs({{21,"busy"},{22,"started"}}) do
            local f=fixture(check)
            f:step(true);f:step(false);f:step(false,22)
            for _=1,row[1] do f:step(false) end
            f:step(false,34)
            local c=f.adapter:status().counts
            check(c.scored_invert==1 and (row[2]=="busy" and c.busy==1 and c.started_barspin==0
                or row[2]=="started" and c.busy==0 and c.started_barspin==1),
                string.format("a bar %d steps after the Invert's pick is %s",row[1]+1,row[2]))
        end
    end)
    case("a stop or a lost support in the middle of an Invert leaves the roll at 0",function()
        for _,t in ipairs({{mid=6,name="entering"},{mid=13,name="at full",held=true},{mid=17,name="recovering"}}) do
            for _,how in ipairs({"stop","invalidate"}) do
                local f=fixture(check)
                f:step(true);f:step(false);f:step(false,22)
                for k=1,t.mid do f:step(false,255,{neutral=not t.held}) end
                local mid=f.adapter:status().visual_targets.trick_roll
                check(mid>0 and (t.name~="at full" or mid==ROLL),t.name..": rolled before the "..how..": "..tostring(mid))
                if how=="stop" then
                    f.adapter:cancel("constructed_ride_stop")
                    local st=f.adapter:status()
                    check(st.stopped==true and st.visual_targets.trick_roll==0,t.name..": stopped, no roll")
                    at_rest(st,t.name.." stopped")
                else
                    f:invalidate((f:next(false)))
                    local st=f.adapter:status()
                    neutral(check,st)
                    at_rest(st,t.name.." invalidated")
                    check(st.visual_targets.trick_roll==0 and st.counts.invalidated==1,t.name..": no roll, counted invalidated")
                    -- Known neutral ground again, and a fresh one runs from rest.
                    f:step(true);f:step(false);f:step(false,22)
                    for _=1,30 do f:step(false) end
                    check(f.adapter:status().visual_targets.trick_roll==0,t.name..": no roll after a fresh one")
                end
                check(f.adapter:status().counts.scored_invert==(how=="invalidate" and 1 or 0),t.name..": the cut one never scores")
            end
        end
    end)
    case("an Invert the touch cuts is cut in the flight's list and too late after",function()
        -- Case 19's flight predicts the touch 47.3 steps up and touches on 44: tapped 23 steps up (24.3 left) it would
        -- be upright on 45. The grounded step's roll is exactly 0.
        local f=fixture(check)
        f:step(true)
        local touched
        for k=0,44 do
            fly(f,k,k==23 and 22 or 255)
            local v=f.adapter:status().visual_targets
            if k==43 then check(v.trick_roll>0,"still rolled on the last air step") end
            if k==44 then touched=v.trick_roll end
        end
        check(touched==0,"exactly 0 on the touch: "..tostring(touched))
        local c=f.adapter:status().counts
        check(c.started_invert==1 and c.scored_invert==0 and c.too_late==0,"started, not scored")
        local flight=f.adapter:flight()
        check(#flight==1 and flight[1].id==22 and flight[1].outcome=="cut","cut: "..tostring(flight[1] and flight[1].outcome))
        at_rest(f.adapter:status(),"cut on the ground")
        local g=fixture(check)
        g:step(true)
        for k=0,44 do fly(g,k,k==24 and 22 or 255) end
        check(g.adapter:status().counts.too_late==1 and #g.adapter:flight()==0,"refused 24 steps up (23.3 left)")
    end)
    case("an Invert's request is checked like the others and one refused preview does not freeze it",function()
        local f=fixture(check)
        f:step(true);f:step(false)
        local raw,actions=f:next(false,22)
        check(f.adapter:preview(raw,actions).valid==true,"the request is admitted")
        local opposite=table.clone(actions);opposite.invert_side="left"
        check(f.adapter:preview(raw,opposite).issue=="actions_duplicate_changed","a repeated sample cannot reverse the Invert")
        opposite.invert_side="both"
        check(f.adapter:preview(raw,opposite).issue=="invalid_mapped_barspin_actions","an ambiguous Invert is refused")
        local _,plain=f:make(f.n,false,255,{source=raw.source,neutral=false})
        plain.physics_epoch=raw.physics_epoch
        local out=f.adapter:preview(raw,plain)
        check(out.valid==false and out.issue=="actions_duplicate_changed","the same observation cannot lose it")
        local bad_raw,bad=f:next(false,22);bad.tailwhip="left"
        check(f.adapter:preview(bad_raw,bad).issue=="invalid_mapped_barspin_actions","an Invert id with a tail side is refused")
        local c=fixture(check).adapter:counts()
        check(c.started_invert==0 and c.scored_invert==0,"counted from 0")
        -- In the middle of the entry one packet whose h is not the frame's is refused; the Invert goes on and scores.
        local g=fixture(check)
        g:step(true);g:step(false);g:step(false,22)
        for _=1,6 do g:step(false) end
        check(g.adapter:status().visual_targets.trick_roll>0,"rolled before the refused step")
        local r,a=g:next(false);a.h=1
        local refused,token=g.adapter:preview(r,a)
        check(refused.valid==false and refused.issue=="invalid_mapped_barspin_actions" and token==nil,"the bad packet is refused")
        for _=1,30 do g:step(false) end
        local st=g.adapter:status()
        at_rest(st,"after the refused step")
        check(st.visual_targets.trick_roll==0 and st.counts.scored_invert==1,"it finishes, upright, and scores once")
        for _=1,3 do check(g:step(true).visual_targets.trick_roll==0,"no roll on the ground") end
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
        local onset_release=channel.name=="tailwhip" and .4 or 1
        local onset
        for _=1,40 do
            local row=f.tick(false)
            check(not row.stop_requested,"bounded constructed turn remains running")
            -- Smoothstep can round the wrapped angle to neutral one step before
            -- elapsed reaches the turn duration. Require the accepted phase too.
            if not row.model.accepted_barspin.rotation_reserved
                and math.abs(row.presentation_pose[channel.name])<1e-9 and row.presentation_pose[release]==onset_release then
                onset=row;break
            end
        end
        check(onset~=nil,"authored turn reaches wrapped neutral and starts its re-grip blend")
        check(events(onset)==nil,"starting a catch blend is not its completed authored catch")
        local busy=f.tick(false,channel.selection)
        check(not busy.stop_requested and not busy.model.accepted_barspin.rotation_reserved,
            "a fresh request cannot truncate the previous catch blend")
        check(math.abs(busy.presentation_pose[channel.name])<1e-9
            and busy.presentation_pose[release]>0 and busy.presentation_pose[release]<onset_release,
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
    -- Alternate directions and press again during the turn and catch. The feet
    -- should make one continuous trip out and back on each admitted whip.
    local channels=require("./trick_adapter").channels
    local model,h=channels.Model,1/60
    for _,ticks in {2,3,4} do
        local function step(state,request,ground)
            return assert(model.advance(state,h,ground==true,request or "none",true,channels.tail_seconds,true,ticks*.015))
        end
        local bar=model.new(true)
        local state=step(model.new(true))
        for _,direction in {"right","left","right"} do
            local last,descending=0,false
            for i=0,21+ticks do
                state=step(state,i==0 and direction or (i==9 or i==22) and "left" or "none")
                local pose=model.target(bar,state)
                local r=pose.tailwhip_release
                if r<last then descending=true end
                check(r==pose.release_left_foot and r==pose.release_right_foot and r>=0 and r<=1
                    and r-last<.34 and last-r<.23 and (not descending or r<=last),
                    "both feet leave and return together without a jump or reversal")
                if i==0 then check(state.rotating and state.elapsed==0 and r==0,"fresh whip begins on both pedals") end
                if i==4 then check(r==1,"fully clear before the frame sweeps past") end
                if i==21 then check(state.caught and r==.4,"part way back as the frame comes round") end
                if i==21+ticks then check(r==0 and state.blend_remaining==0,"both feet home at completion") end
                if i==2 or i==12 or i==20 or i==22 then
                    -- An early ground contact cancels the air pose immediately.
                    -- A later takeoff cannot resume a partial release or catch.
                    local cut=step(state,nil,true)
                    local fresh=step(step(cut),direction)
                    check(model.target(bar,cut).tailwhip_release==0 and model.target(bar,fresh).tailwhip_release==0
                        and fresh.rotating and not fresh.caught and fresh.elapsed==0,"an interrupted whip starts clean")
                end
                last=r
            end
        end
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
    -- Input's take-off step is the adapter's take-off sample: both read the frame's contact.grounded (rule B1, no
    -- carry). A stick already out on the take-off tick picks nothing (Input's baseline), and a pick on Input's
    -- second air step starts the turn on that same tick, one step after the adapter's take-off sample.
    local same=fixture();same.tick(true)
    local takeoff=same.tick(false,"bar_left")
    check(not takeoff.model.accepted_barspin.rotation_reserved,"a stick and LB out on the take-off tick pick nothing")
    check(same.mapping:status().trick_counts.committed==0,"Input sends no selection on the take-off tick")
    same.tick(false)
    local picked=same.tick(false,"bar_left")
    check(picked.model.accepted_barspin.rotation_reserved,"the next fresh push starts the turn on its own tick")
    local second=fixture();second.tick(true);second.tick(false)
    local early=second.tick(false,"bar_left")
    check(early.model.accepted_barspin.rotation_reserved,"a pick on Input's second air step starts the turn")
    for _=1,3 do second.tick(false) end
    local landed=second.tick(true)
    local flight=landed.air_tricks.last_flight
    check(flight~=nil and flight.number==1 and flight.hop=="none" and #flight.tricks==1
        and flight.tricks[1].name=="Barspin Left" and math.abs(flight.tricks[1].at-second.read.seconds)<1e-9
        and flight.tricks[1].outcome=="cut" and flight.mid_turn==1 and landed.air_tricks.landed_mid_turn==1,
        "the flight's record: Barspin Left one step after the take-off sample, cut by the touch")
    check(table.isfrozen(landed.air_tricks) and rawequal(second.ride:status().air_tricks,landed.air_tricks),
        "the record is frozen and shared, not copied, until the next flight")
    -- A flight with no hop and no trick input builds no record (and so Core logs no line), after a trick flight too:
    -- the adapter empties its list at the take-off, after Ride took the last flight's, and that empty list was read
    -- as trick input once.
    for _=1,6 do second.tick(false) end
    local quiet=second.tick(true).air_tricks
    check(quiet.flights==1 and rawequal(quiet.last_flight,flight),
        "a quiet flight after a trick flight gives no record: flights "..tostring(quiet.flights))
    local plain=fixture();plain.tick(true)
    for _=1,4 do plain.tick(false) end
    local plain_row=plain.tick(true).air_tricks
    check(plain_row==nil or plain_row.last_flight==nil and plain_row.flights==0,"a plain flight gives no record")
    same.ride:stop("constructed take-off cleanup");second.ride:stop("constructed take-off cleanup")
    plain.ride:stop("constructed plain flight cleanup")
    local support=SupportInvalidationTests.run()
    return {cases=5+support.cases,assertions=assertions+support.assertions}
end
return table.freeze(Tests)
