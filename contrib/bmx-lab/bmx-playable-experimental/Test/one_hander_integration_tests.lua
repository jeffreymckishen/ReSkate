-- One focused integration trace over the real Ride and selected-source mapper.
-- Every SDK/body/ray/receipt below is CONSTRUCTED; this is not game evidence.
local Fixtures=require("./ride_runtime_tests")
local Identity=require("./lease_identity")
local BuildCore=require("./core_session_renewable_fixture")
local MP=require("./mounted_pose")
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
    -- Explicit false bypasses the old fixture's optional observed-step mock;
    -- the new accepted-step adapter is the actual one constructed by Ride.
    local f=Fixtures.fixture({models={tricks=false}})
    local controls=f.mapping.controls
    function f.mapping:controls(...)
        local out=controls(self,...)
        -- Part I: f.corrupt asks for the Invert with a bar turn, which the adapter refuses
        -- (invalid_mapped_barspin_actions): a step admitted with no trick candidate.
        if f.corrupt and type(out)=="table" and type(out.actions)=="table" then
            out.actions.movement,out.actions.handlebar=22,"left"
        end
        f.mapped_actions=out.actions;return out
    end
    local decode=f.contact.decode
    function f.contact.decode(...)
        local out=decode(...)
        -- Match current planar Contact.decode metadata; support itself stays
        -- unknown here. Ride alone derives its distinct ray support record.
        out.status="available";out.query.accounting_known=true
        out.query.measurements_complete=true
        -- Part I: f.only_wheel keeps that one wheel's ray (1 front, 2 rear) and clears the other, a touch on one wheel.
        if f.only_wheel and not f.clear then
            for i=1,2 do if i~=f.only_wheel then out.rays[i]={status="clear"} end end
        end
        return out
    end
    f.native={};f.rows={};f.commands={};f.next_sequence="9007199254745001"
    local function refresh()
        for _,r in ipairs(f.native) do
            -- Part I: f.stall keeps every receipt queued, so Ride's command backpressure (native_inbox_queued) returns.
            if r.outcome=="queued" and Identity.compare(f.serial,r.produced)>=0 and not f.stall then r.outcome="applied" end
            if r.outcome=="applied" and not r.successor and Identity.compare(f.serial,r.produced)>0 then
                r.successor=copy(f.sample())
            end
        end
    end
    function f.api.submit(epoch,command)
        refresh()
        assert(epoch==f.read.epoch,"constructed admission names current read epoch")
        if f.refusal then return false,f.refusal end
        f.next_sequence=inc(f.next_sequence)
        local r={sequence=f.next_sequence,requested=f.serial,produced=inc(f.serial),outcome="queued"}
        f.rows[r.sequence]=r;f.native[#f.native+1]=r;f.commands[#f.commands+1]=copy(command)
        return true,nil,r.sequence
    end
    function f.api.receipt(sequence)
        refresh()
        local r=f.rows[sequence];assert(r,"retained exact constructed sequence")
        local applied=r.outcome=="applied"
        return {sequence=r.sequence,requested_serial=r.requested,produced_serial=applied and r.produced or "0",
            outcome=r.outcome,force_attempted=applied,torque_attempted=applied,retained=false,quarantined=false,
            cleanup_disposition="none",successor=r.successor}
    end
    function f.api.acknowledge(sequence)
        refresh();assert(f.native[1] and f.native[1].sequence==sequence,"oldest exact sequence only")
        table.remove(f.native,1);return true
    end
    function f.tick(grounded,selection)
        if f.started then f.advance() end
        f.started=true;f.clear=not grounded
        local tail=selection=="tail_right" or selection=="tail_left"
        local foot_left,foot_right=selection=="one_foot_left",selection=="one_foot_right"
        -- Slice 3: "crank" is both triggers with the stick straight back (the Crankflip, input.lua snap set 5 slot 4),
        -- "no_hand" LB and RB with the stick back (the Suicide No Hander, set 2 slot 4).
        local crank,no_hand=selection=="crank",selection=="no_hand"
        local invert=selection=="invert" or selection=="invert_left"
        f.pad.right_x=(selection=="tail_right" or selection=="one_hand_right" or foot_right or selection=="invert") and 1
            or (selection=="tail_left" or selection=="one_hand_left" or foot_left or selection=="invert_left") and -1 or 0
        f.pad.right_y=(selection=="bar_left" or crank or no_hand) and -1 or 0
        f.pad.buttons.lb=selection=="bar_left" or selection=="one_hand_left" or no_hand or invert
        f.pad.buttons.rb=selection=="one_hand_right" or no_hand or invert
        f.pad.left_trigger=(tail or foot_left or crank) and 1 or 0;f.pad.right_trigger=(tail or foot_right or crank) and 1 or 0
        return f.observe()
    end
    return f
end
local function core_fixture(session,options)
    options=options or {}
    local f={now=1000,body=newproxy(),follow=newproxy(),source_handle=newproxy(),epoch=nil,
        body_reads=0,renews=0,accepted=0,probes=0,authorizes=0,stops=0,acks=0,source_stops=0,
        focused=true,menu=false,level="constructed",context="13",park=options.park~=false,source_serial=1}
    local R={time={},input={},menu={},skater={},level={},json={},storage={},entities={},world={physics={}}}
    -- options.log: Core's log lines are kept in f.logs (the flight line's case).
    f.logs={}
    if options.log then R.log=function(line) f.logs[#f.logs+1]=line;return true end end
    function R.time.now() return f.now end
    function R.input.focus() return {focused=f.focused,interface_open=f.menu,gameplay=true} end
    function R.input.allowed() return true end
    function R.menu.game() return {open=false} end
    function R.skater.get() return {airborne=false,position=vector.create(0,0,0),heading=0} end
    function R.skater.telemetry() return {skater=true,airborne=false,teleport_pending=false,
        watch={valid=true,state=504,ragdoll_known=true,ragdoll=false,wipeouts=0}} end
    function R.skater.pose() return true end
    function R.level.current() return {name=f.level} end
    function R.json.encode() return "bounded constructed Core diagnostic" end
    function R.storage.get() return nil end
    function R.storage.set() end
    function R.entities.remove() end
    local P=R.world.physics
    function P.reserve_follow(body,attachment)
        assert(body==f.body,"same handed-off body")
        f.attachment=attachment;f.is_session=attachment.lifetime=="session_renewable"
        f.renewable=attachment.lifetime=="renewable" or f.is_session
        f.deadline=f.now+3000;f.ceiling=f.now+120000
        return f.follow,nil
    end
    function P.publish_follow(handle) assert(handle==f.follow);f.published=true;return true end
    function P.read_follow(handle)
        assert(handle==f.follow)
        local terminal=f.stops>0 and f.park
        local active=f.published
        local serial=tostring(f.body_reads+1)
        return {phase=terminal and "completed" or f.stops>0 and "retained" or active and "following" or "reserved",
            reason=terminal and "cancelled" or "none",park_reason="none",sequence="7",
            final_revision=active and serial or "0",final_native_epoch=active and serial or "0",
            returned_revision=active and serial or "0",pending={},in_flight=0,
            claim_known=not terminal,orphaned=false,park_observed=terminal,native_retirement_known=false,terminal=terminal}
    end
    function P.read_follow_lease(handle)
        assert(handle==f.follow)
        local remaining=math.max(0,f.deadline-f.now)
        local row={sequence="7",renewable=f.renewable,active=remaining>0,
            renewals=tostring(f.accepted),last_serial=f.accepted==0 and "0" or f.last_renew_serial,
            remaining_ms=remaining,base_ms=3000,renewal_ms=500,revocation="none",dispatch_busy="0"}
        if f.is_session and not f.legacy_row then
            row.session_renewable=true;row.lifetime_ms=0;row.lifetime_remaining_ms=0
        else
            row.session_renewable=false
            row.lifetime_ms=f.renewable and 120000 or 3000
            row.lifetime_remaining_ms=f.renewable and math.max(0,f.ceiling-f.now) or remaining
        end
        if f.mutate_row then f.mutate_row(row) end
        return row
    end
    function P.renew_follow(...)
        if select("#",...)~=2 then error("renew_follow takes one opaque follow handle and one measured body epoch",0) end
        local handle,epoch=...
        assert(handle==f.follow and typeof(epoch)=="userdata" and epoch==f.epoch,
            "renewal uses this tick's exact latest body epoch")
        assert(f.tick_renews==0,"one renewal per SDK-shaped tick")
        f.tick_renews+=1;f.renews+=1
        if f.refuse_renewal then return false,"sample_not_advanced" end
        if f.now>=f.deadline then return false,"expired" end
        if not f.is_session and f.now>=f.ceiling then return false,"lifetime_exhausted" end
        local proposed=f.now+500
        if not f.is_session then proposed=math.min(proposed,f.ceiling) end
        f.deadline=math.max(f.deadline,proposed);f.accepted+=1
        f.last_renew_serial=tostring(f.body_reads+1)
        return true,f.deadline-f.now
    end
    function P.read(body)
        assert(body==f.body)
        f.body_reads+=1;f.epoch=newproxy()
        -- Part I: f.body_position and f.body_rotation place the body away from the origin, and f.body_sample keeps
        -- the read the Core posed the rider on.
        f.body_sample={serial=tostring(f.body_reads+1),epoch=not f.omit_epoch and f.epoch or nil,
            time=f.now/1000,seconds=.2,position=f.body_position or vector.create(0,1,0),rotation=f.body_rotation or {0,0,0,1},
            velocity=vector.create(0,0,0),angular_velocity=vector.create(0,0,0),mass=106,inertia=vector.create(26,32,10)}
        return f.body_sample
    end
    function P.probe_batch(body,epoch)
        assert(body==f.body and epoch==f.epoch,"query keeps the same measured body/epoch")
        f.probes+=1;return {}
    end
    function P.stop_follow(handle) assert(handle==f.follow);f.stops+=1;return true end
    function P.acknowledge_follow(handle) assert(handle==f.follow);f.acks+=1;return true end
    function P.release(body) assert(body==f.body);return true end
    local function frame()
        local buttons={};for _,name in {"up","down","left","right","start","back","left_stick","right_stick","lb","rb","a","b","x","y"} do buttons[name]=false end
        f.source_serial+=1
        return {phase="capturing",input_ok=true,new_observation=true,generation=1,lease_handle=f.source_handle,
            cleanup_pending=false,cleanup_unknown=false,sample={user=0,sequence="11",source_epoch="12",
                context_generation=f.context,observation_serial=tostring(f.source_serial),observed_ms=tostring(f.now),
                neutral=true,pad={buttons=buttons,left_x=0,left_y=0,right_x=0,right_y=0,
                    left_trigger=0,right_trigger=0,playstation=false}}}
    end
    local source={};f.current_frame=frame()
    function source:status()
        if f.source_stopped then return {phase="complete",input_ok=false,cleanup_pending=false,cleanup_unknown=false,generation=1} end
        return f.current_frame
    end
    function source:step()
        if f.source_stopped then return self:status() end
        f.current_frame=frame();return f.current_frame
    end
    function source:authorize(actual)
        f.authorizes+=1
        return not f.source_stopped and actual==f.current_frame
    end
    function source:stop() f.source_stops+=1;f.source_stopped=true;return true end
    function source:arm() return true end
    local spawn={phase="armed"}
    function spawn:request() return true end
    function spawn:update() self.phase="spawned" end
    function spawn:status() return {phase=self.phase,cleanup_unknown=false,creation_unknown=false,body=false,visual_remove_requested=false} end
    function spawn:handoff_follow() self.phase="follow_owned";return f.body,{serial="1"},nil end
    -- As the real Spawn, the last sample and pose drawn, which the parked bike's first frame is made from.
    function spawn:follow_visual(sample,_,pose) self.sample,self.pose=sample,pose;return true end
    function spawn:owned_measurement() return f.body,self.sample end
    function spawn:floor_height() return 0 end
    function spawn:stop() self.phase="closed";return true end
    local FakeRide={}
    function FakeRide.new(api)
        local ride={stopped=false}
        function ride:status() return {phase=self.stopped and "stopped" or "running",force_pending=false,
            unknown=false,stop_requested=self.stopped,submitted=0,acknowledged=0,presentation_pose=f.presented_pose,
            -- Round nineteen: the rider's body cue Ride publishes beside the pose (rider_body_tests sets it).
            presentation_body=f.presented_body,air_tricks=f.air_tricks} end
        function ride:observe(_,sample)
            api.probe_batch(sample.epoch,{{}}, {require_contact=true,exclude_local_actor=true})
            return self:status()
        end
        function ride:stop() self.stopped=true;return self:status() end
        function ride:drain() return self:status() end
        return ride
    end
    local FakePose={}
    function FakePose.new(api)
        local poser={state="unmounted"}
        function poser:mount() self.state="mounted";return {ok=true} end
        function poser:tick(_,input) f.pose_input=input;return {ok=true,sent=false,state=self.state} end
        function poser:stop() self.state="off";api.skater.pose(nil) end
        function poser:status() return {state=self.state,blend=0,weight=0,qualified=true,capability=true,sends=0,ends=0} end
        return poser
    end
    local FakeBoard={}
    function FakeBoard.new()
        local board={state="held"}
        function board:drop() self.state="dropped";return {called=true} end
        function board:restore() self.state="restored";return {called=true} end
        function board:status() return {state=self.state,clear_result=self.state=="restored" and "cleared" or nil} end
        return board
    end
    local overrides={
        ["./lease_source"]={new=function(_,limits)
            assert(limits.setup_ms==15000 and limits.capture_ms==4000 and limits.cleanup_ms==4000,
                "Source watchdogs remain exact")
            return source
        end},
        ["./bike_spawn"]={new=function()return spawn end,floor_spawn_qualified=function()return false end},
        ["./ride_runtime"]=FakeRide,["./mounted_pose"]=FakePose,["./board_drop"]=FakeBoard,
    }
    f.Core=BuildCore(function(name) return overrides[name] or require(name) end)
    local state={phase="spawning",generation=1,cancel_version=1,counts={},calls={},receipts={},
        omitted_calls=0,omitted_receipts=0,remove_attempted={},remove_accepted={},used=true,
        active=true,source_armed=true,input_current=true,spawn_requested=true,ledger_owned=true,
        slot=0,level="constructed",wipeouts=0,arm_at=f.now,effect_at=f.now}
    f.T=state;f.P=P
    f.core=f.Core.new(R,{qualification_only=true,session_renewable=session,parked_bike=options.parked_bike},state)
    assert(f.core:prepare_backend(),"construct inert test dependencies")
    function f.tick(ms)
        ms=ms or 200;f.now+=ms;f.tick_renews=0
        return f.core:step(ms)
    end
    function f.start()
        f.tick_renews=0
        local out=f.core:step(16)
        assert(out.phase=="following","actual Core reserve/receipt/publish transition")
        f.published_at=f.now
        return out
    end
    return f
end

-- One accepted-step pose only: existing catalog/motions ID36, One Hander Left.
-- Existing constructed real Ride/mapper and Core wrapper fixtures are reused.
local function same(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~="table" then return a==b end
    for k,v in pairs(a) do if not same(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
local function fields(t) local n=0 for _ in pairs(t) do n+=1 end return n end
local function distance2(a,b)
    local n=0 for i=1,3 do n+=(a[i]-b[i])^2 end return n
end
local function normal(pose)
    return {barspin=0,tailwhip=0,movement_bike_pitch=0,movement_bike_roll=0,barspin_release=0,
        tailwhip_release=0,release_left_hand=0,release_right_hand=0,release_left_foot=0,release_right_foot=0,
        steer=pose.steer or 0,crank_phase=pose.crank_phase or 0,crankflip=0}
end
function Tests.run()
    local cases,assertions=1,0
    local function check(v,why) assertions+=1;assert(v,why) end
    local f=fixture()
    local neutral=f.tick(true)
    check(not neutral.stop_requested and fields(neutral.presentation_pose)==8,"normal riding keeps eight fields")
    f.tick(false)
    local prior=f.ride:status()
    f.refusal="force_pipeline_full"
    local refused=f.tick(false,"one_hand_left")
    check(f.mapped_actions.movement==36 and f.mapped_actions.handlebar=="none" and f.mapped_actions.tailwhip=="none"
        and f.pad.buttons.lb and not f.pad.buttons.rb and f.pad.right_x==-1
        and f.pad.left_trigger==0 and f.pad.right_trigger==0,
        "actual existing LB plus right-stick-left selects ID36 without new bindings")
    check(not refused.stop_requested and refused.presentation_pose==prior.presentation_pose
        and refused.model.accepted_barspin.revision==prior.model.accepted_barspin.revision,
        "refused pose candidate changes no accepted release/articulation state")
    f.refusal=nil
    local held=f.tick(false,"one_hand_left")
    check(not held.stop_requested and held.presentation_pose.release_left_hand==nil and fields(held.presentation_pose)==8,
        "held refused selector cannot replay a one-hander")
    f.tick(false)
    local start=f.tick(false,"one_hand_left")
    check(not start.stop_requested and start.presentation_pose.release_left_hand==nil,
        "fresh accepted selection starts pose at sample end")
    local posing
    for _=1,14 do posing=f.tick(false,"one_hand_left");check(not posing.stop_requested,"bounded held authored pose remains running") end
    local target=posing.presentation_trick.visual_targets
    check(posing.presentation_pose.release_left_hand==1 and target.release_left_hand==1,
        "existing .18 second entry and release-mask1 reach authored left-hand release")
    check(posing.presentation_pose.barspin==0 and posing.presentation_pose.tailwhip==0
        and posing.presentation_pose.release_right_hand==nil and posing.presentation_pose.barspin_release==nil
        and posing.presentation_pose.tailwhip_release==nil and posing.presentation_pose.release_left_foot==nil
        and posing.presentation_pose.release_right_foot==nil,"only the authored left hand is released")
    check(not posing.model.accepted_barspin.rotation_reserved,"pose adds no force/rotation reservation")
    check(posing.presentation_trick.accepted_sequence==posing.model_history.sequence,
        "hand target names the exact accepted advancing force command")
    local c=core_fixture(true);c.start()
    local function capture(pose)
        c.presented_pose=pose;c.pose_input=nil
        local status=c.tick(17)
        check(status.phase=="following" and c.pose_input~=nil,"unchanged actual Core forwards accepted pose to mounted poser")
        return c.pose_input
    end
    local function plan(input)
        local out,why=MP.compose(input);check(out~=nil,"existing mounted pose: "..tostring(why));return out
    end
    local input=capture(posing.presentation_pose)
    check(input.articulation.release_left_hand==1 and input.articulation.release_right_hand==0
        and input.articulation.barspin==0 and input.articulation.tailwhip==0,"unchanged Core forwards only accepted left release")
    local moved=plan(input)
    local base=plan({bike=input.bike,articulation=normal(posing.presentation_pose)})
    check(distance2(moved.targets.wrists[1],base.targets.wrists[1])>1e-8,
        "existing mounted_pose places the authored left hand away from its grip")
    check(same(moved.targets.wrists[2],base.targets.wrists[2]) and same(moved.targets.ankles,base.targets.ankles),
        "right hand and both foot target points remain at existing contacts")
    local recovering=f.tick(false)
    check(recovering.presentation_pose.release_left_hand==1,"neutral starts existing recover phase at sample end")
    local revision=recovering.model.accepted_barspin.revision
    local kept=recovering.presentation_pose
    f.refusal="force_pipeline_full"
    local recovery_refusal=f.tick(false,"one_hand_left")
    check(not recovery_refusal.stop_requested and recovery_refusal.presentation_pose==kept
        and recovery_refusal.model.accepted_barspin.revision==revision,
        "refused recovery/busy selection holds the previous accepted release")
    f.refusal=nil
    local resumed=f.tick(false,"one_hand_left")
    local p=f.read.seconds/.12;local expected=1-p*p*(3-2*p)
    check(math.abs(resumed.presentation_pose.release_left_hand-expected)<1e-9,
        "next acceptance advances one .12 second recover step without filling refused time")
    local finished
    for _=1,10 do
        local row=f.tick(false,"one_hand_left")
        check(not row.stop_requested,"bounded accepted recovery continues")
        if row.presentation_pose.release_left_hand==nil then finished=row;break end
    end
    check(finished~=nil and fields(finished.presentation_pose)==8,"existing recovery returns to normal eight-field pose")
    for _=1,3 do
        local row=f.tick(false,"one_hand_left")
        check(row.presentation_pose.release_left_hand==nil,"held busy/refused selection cannot start a late pose")
    end
    f.tick(false);f.tick(false,"one_hand_left")
    local fresh=f.tick(false,"one_hand_left")
    check((fresh.presentation_pose.release_left_hand or 0)>0,"new neutral/fresh source selection can start again")
    local commands=#f.commands
    local stopped=f.ride:stop("constructed switch or fall recovery")
    check(stopped.stop_requested and stopped.presentation_trick==nil and stopped.presentation_pose.release_left_hand==nil
        and fields(stopped.presentation_pose)==8,"existing stop/switch/recovery clears the sole authored hand release")
    check(same(capture(stopped.presentation_pose).articulation,normal(stopped.presentation_pose)),"unchanged Core restores normal contacts")
    check(#f.commands==commands,"pose cleanup adds no physics command")
    check(posing.presentation_trick.realized==false and posing.presentation_trick.completion_qualified==false
        and target.native_collision_contact==false and target.landing_quality_available==false
        and posing.presentation_trick.score==nil and posing.presentation_trick.model_events==nil,
        "pose never becomes physical completion/catch/landing or awarded score")
    local bar=fixture();bar.tick(true);bar.tick(false);bar.tick(false,"bar_left")
    -- The bar turns in .31 s and the tail in .34 s since the full hop came down to .61 m (.45 and .55 before).
    local b=bar.tick(false);local bp=bar.read.seconds/.31
    check(not b.stop_requested and math.abs(b.presentation_pose.barspin+2*math.pi*bp*bp*(3-2*bp))<1e-9,
        "existing barspin equation remains unchanged when one-hander is idle")
    local tail=fixture();tail.tick(true);tail.tick(false);tail.tick(false,"tail_right")
    local t=tail.tick(false);local tp=tail.read.seconds/.34
    check(not t.stop_requested and math.abs(t.presentation_pose.tailwhip-2*math.pi*tp*tp*(3-2*tp))<1e-9,
        "existing tailwhip equation remains unchanged when one-hander is idle")
    -- Four more constructed adapter paths; the original complete left trace above
    -- remains the compatibility oracle. Neither side proves physical catch/landing.
    local function one_event(row)
        local p=row.presentation_trick
        if p and p.authored_events then
            for _,e in ipairs(p.authored_events) do if e.channel=="one_hander" then return e end end
        end
        return nil
    end
    local function right_full()
        local r=fixture();r.tick(true);r.tick(false)
        local selected=r.tick(false,"one_hand_right")
        check(not selected.stop_requested and r.mapped_actions.movement==42 and r.pad.buttons.rb and not r.pad.buttons.lb
            and r.pad.right_x==1 and r.mapped_actions.handlebar=="none" and r.mapped_actions.tailwhip=="none",
            "existing RB plus right-stick-right mapping selects catalog ID42")
        check(selected.presentation_pose.release_right_hand==nil,"right selection arrives at accepted sample end")
        local held
        for _=1,12 do held=r.tick(false,"one_hand_right") end
        check(not held.stop_requested and held.presentation_pose.release_right_hand==1
            and held.presentation_pose.release_left_hand==nil and one_event(held)==nil,
            "full .18 second entry releases only the right hand without a completion event")
        return r,held
    end
    local function right_case(name,body)
        cases+=1;local ok,why=pcall(body);if not ok then error(name..": "..tostring(why),0) end
    end
    right_case("right full entry and accepted neutral recovery",function()
        local r,held=right_full()
        local received=capture(held.presentation_pose)
        check(received.articulation.release_right_hand==1 and received.articulation.release_left_hand==0,
            "existing Core forwards the right release through its existing field")
        local right_plan=plan(received)
        local right_base=plan({bike=received.bike,articulation=normal(held.presentation_pose)})
        check(distance2(right_plan.targets.wrists[2],right_base.targets.wrists[2])>1e-8
            and same(right_plan.targets.wrists[1],right_base.targets.wrists[1])
            and same(right_plan.targets.ankles,right_base.targets.ankles),
            "existing mounted pose moves the right wrist only")
        local onset=r.tick(false)
        check(onset.presentation_pose.release_right_hand==1 and one_event(onset)==nil,
            "neutral starts .12 second recovery at sample end rather than completing it")
        local completed,completion_source,count
        count=0
        for _=1,8 do
            local row=r.tick(false)
            local e=one_event(row)
            if e then completed=row;completion_source=r.input_serial;count+=1 end
        end
        check(completed~=nil and count==1,"one accepted recovery emits one right-hand completion")
        local e=one_event(completed)
        check(e.kind=="authored_pose_recovery" and e.channel=="one_hander" and e.movement_id==42
            and e.side=="right" and e.direction==nil and e.scope=="mod_authored_accepted_step",
            "right recovery preserves the existing bounded authored event schema")
        check(e.body_serial==completed.model_history.serial and e.accepted_sequence==completed.model_history.sequence
            and e.source_observation_serial==completion_source,"right event names exact accepted body/source/sequence")
        check(e.prediction_only and e.native_application=="unobserved" and e.native_application_observed==false
            and e.native_catch==false and e.native_landing==false and e.landing_quality_available==false
            and e.completion_qualified==false and table.isfrozen(e),"right authored event invents no native completion")
        check(completed.presentation_pose.release_right_hand==nil and fields(completed.presentation_pose)==8,
            "completed right recovery restores the unchanged normal pose")
        for _=1,3 do check(one_event(r.tick(false))==nil,"right completion never repeats") end
        r.ride:stop("constructed right full cleanup")
    end)
    -- Rewritten in slice 1 (2026-11-28): let go during the entry, the pose still enters all the way and then recovers
    -- (trick_adapter.lua OneHand let_go). Before, it recovered from part way with no event.
    right_case("a right hand let go part way still plays the whole pose",function()
        local r=fixture();r.tick(true);r.tick(false);r.tick(false,"one_hand_right")
        for _=1,4 do r.tick(false,"one_hand_right") end
        check((r.ride:status().presentation_pose.release_right_hand or 0)>0,
            "partial right entry has an authored release")
        local count,at,last=0,nil,nil
        for k=1,16 do
            last=r.tick(false)
            if k<=6 then check(last.presentation_pose.release_right_hand==1,"the entry goes on after the stick is let go") end
            if one_event(last) then count+=1;at=k;check(one_event(last).movement_id==42,"the right hand's pose") end
        end
        check(count==1 and at==15,"entered by step 11 after the pick, recovered 8 steps later: "..tostring(at))
        check(last.presentation_pose.release_right_hand==nil and last.presentation_pose.release_left_hand==nil,
            "the pose returns both hands to normal")
        r.ride:stop("constructed partial cleanup")
    end)
    right_case("busy opposite selection cannot switch or queue a hand",function()
        local r=fixture();r.tick(true);r.tick(false);r.tick(false,"one_hand_right")
        local held
        for _=1,12 do held=r.tick(false,"one_hand_left") end
        check(held.presentation_pose.release_right_hand==1 and held.presentation_pose.release_left_hand==nil,
            "opposite busy selections keep the original right side latched")
        r.tick(false)
        local count=0
        for _=1,8 do
            local row=r.tick(false,"one_hand_left");local e=one_event(row)
            check(row.presentation_pose.release_left_hand==nil,"opposite side stays gripped throughout right recovery")
            if e then count+=1;check(e.movement_id==42 and e.side=="right","recovery event retains its original side") end
        end
        check(count==1,"busy opposite selection does not replace or duplicate the right completion")
        for _=1,3 do
            local row=r.tick(false,"one_hand_left")
            check(row.presentation_pose.release_left_hand==nil and row.presentation_pose.release_right_hand==nil
                and one_event(row)==nil,"consumed opposite request cannot start later")
        end
        r.tick(false);r.tick(false,"one_hand_left")
        local fresh=r.tick(false,"one_hand_left")
        check((fresh.presentation_pose.release_left_hand or 0)>0 and fresh.presentation_pose.release_right_hand==nil,
            "new neutral then fresh selection may deliberately start the other hand")
        r.ride:stop("constructed side-change cleanup")
    end)
    right_case("refusal stop and measured recontact cancel right completion",function()
        local r=right_full();r.tick(false)
        for _=1,7 do r.tick(false) end
        local before_stop=r.ride:status()
        r.refusal="force_pipeline_full"
        local refused=r.tick(false)
        check(not refused.stop_requested and refused.presentation_pose==before_stop.presentation_pose
            and refused.model.accepted_barspin.revision==before_stop.model.accepted_barspin.revision
            and one_event(refused)==nil,"refused recovery cannot adopt its would-be completion")
        r.refusal=nil
        local commands=#r.commands
        local stopped_right=r.ride:stop("constructed switch or fall recovery")
        check(stopped_right.presentation_trick==nil and stopped_right.presentation_pose.release_right_hand==nil
            and fields(stopped_right.presentation_pose)==8 and #r.commands==commands,
            "stop clears right presentation without an extra force or completion")
        local landed=right_full()
        local ground=landed.tick(true)
        check(one_event(ground)==nil and ground.presentation_pose.release_right_hand==nil
            and ground.presentation_pose.release_left_hand==nil,"actual fixture recontact resets hand state without an airborne recovery event")
        landed.ride:stop("constructed recontact cleanup")
    end)
    -- The existing authored footer masks4/8 use the same .18/.12 pose phase.
    -- These four groups remain constructed Ride/Core/pose traces only.
    local function foot_event(row)
        local p=row.presentation_trick
        if p and p.authored_events then
            for _,e in ipairs(p.authored_events) do if e.channel=="one_footer" then return e end end
        end
        return nil
    end
    -- A single trigger waits four steps for the other one, which would make it a tailwhip (input.lua
    -- trick_modifier_post_seconds), so a footer is picked on the fourth tick after the stick goes out. Returns that
    -- tick's row. Picked at once, before that wait, LT and then RT 30 ms later was a Moto Left and no tailwhip.
    local function foot_pick(r,selection)
        for _=1,4 do
            r.tick(false,selection)
            check(r.mapped_actions.movement==255,"a single trigger waits for the other: "..r.mapped_actions.movement)
        end
        return r.tick(false,selection)
    end
    local function foot_full(side)
        local selection=side=="left" and "one_foot_left" or "one_foot_right"
        local r=fixture();r.tick(true);r.tick(false)
        local selected=foot_pick(r,selection)
        check(not selected.stop_requested and r.mapped_actions.movement==(side=="left" and 66 or 72)
            and not r.pad.buttons.lb and not r.pad.buttons.rb
            and r.pad.left_trigger==(side=="left" and 1 or 0) and r.pad.right_trigger==(side=="right" and 1 or 0)
            and r.pad.right_x==(side=="left" and -1 or 1)
            and r.mapped_actions.handlebar=="none" and r.mapped_actions.tailwhip=="none",
            "existing single trigger and lateral rear stick select the exact footer catalog ID")
        check(selected.presentation_pose.release_left_foot==nil and selected.presentation_pose.release_right_foot==nil,
            "footer selection starts at accepted sample end")
        local held
        for _=1,12 do held=r.tick(false,selection) end
        local release,opposite="release_"..side.."_foot","release_"..(side=="left" and "right" or "left").."_foot"
        check(not held.stop_requested and held.presentation_pose[release]==1 and held.presentation_pose[opposite]==nil
            and held.presentation_pose.release_left_hand==nil and held.presentation_pose.release_right_hand==nil
            and held.presentation_pose.barspin==0 and held.presentation_pose.tailwhip==0 and foot_event(held)==nil,
            "full footer entry releases only the selected foot without rotation or completion")
        return r,held,selection,release,opposite
    end
    local function complete_footer(side)
        local r,held,selection,release,opposite=foot_full(side)
        local input=capture(held.presentation_pose)
        check(input.articulation[release]==1 and input.articulation[opposite]==0,
            "unchanged Core forwards the existing independent footer pose field")
        local posed=plan(input);local normal_plan=plan({bike=input.bike,articulation=normal(held.presentation_pose)})
        local index=side=="left" and 1 or 2;local other=index==1 and 2 or 1
        check(distance2(posed.targets.ankles[index],normal_plan.targets.ankles[index])>1e-8
            and same(posed.targets.ankles[other],normal_plan.targets.ankles[other])
            and same(posed.targets.wrists,normal_plan.targets.wrists),
            "existing mounted pose moves the selected ankle while the other foot and both hands retain contacts")
        local onset=r.tick(false)
        check(onset.presentation_pose[release]==1 and foot_event(onset)==nil,
            "neutral begins the existing recovery rather than completing it immediately")
        local completed,count,completion_source
        count=0
        for _=1,8 do
            local row=r.tick(false);local e=foot_event(row)
            if e then completed=row;count+=1;completion_source=r.input_serial end
        end
        check(completed~=nil and count==1,"one full adopted footer recovery emits one bounded completion")
        local e=foot_event(completed)
        check(e.kind=="authored_pose_recovery" and e.scope=="mod_authored_accepted_step" and e.channel=="one_footer"
            and e.movement_id==(side=="left" and 66 or 72) and e.side==side and e.direction==nil and e.name==nil,
            "footer event names the latched catalog ID and side without extra metadata")
        check(e.body_serial==completed.model_history.serial and e.accepted_sequence==completed.model_history.sequence
            and e.source_observation_serial==completion_source and e.catch_phase=="regrip_complete" and e.authored_completion,
            "footer event binds exact adopted completion body source sequence and phase")
        check(e.prediction_only and e.native_application=="unobserved" and e.native_application_observed==false
            and e.native_catch==false and e.native_landing==false and e.landing_quality_available==false
            and e.completion_qualified==false and table.isfrozen(e),"footer authored completion grants no physical authority")
        check(fields(completed.presentation_pose)==8 and completed.presentation_pose[release]==nil
            and completed.presentation_pose[opposite]==nil,"full footer recovery restores the unchanged normal pose")
        for _=1,3 do check(foot_event(r.tick(false))==nil,"footer completion does not repeat") end
        r.ride:stop("constructed full footer cleanup")
    end
    right_case("left footer full entry recovery and existing ankle target",function() complete_footer("left") end)
    right_case("right footer full entry recovery and existing ankle target",function() complete_footer("right") end)
    -- The partial footer was rewritten in slice 1 (2026-11-28): let go part way, the footer still plays the whole pose,
    -- with one event (trick_adapter.lua OneHand let_go). The refused, stopped and recontact paths are as before.
    right_case("partial footer plays the whole pose; refused stopped and recontact footer paths never fabricate completion",function()
        local r=fixture();r.tick(true);r.tick(false);foot_pick(r,"one_foot_left")
        for _=1,4 do r.tick(false,"one_foot_left") end
        check((r.ride:status().presentation_pose.release_left_foot or 0)>0,"partial footer has an authored release")
        local last,count,at=nil,0,nil
        for k=1,16 do
            last=r.tick(false)
            local e=foot_event(last)
            if e then count+=1;at=k;check(e.movement_id==66 and e.side=="left","the left footer's pose") end
        end
        check(count==1 and at==15,"the let-go footer enters all the way and recovers once: "..tostring(at))
        check(fields(last.presentation_pose)==8,"the footer restores the normal pose")
        r.ride:stop("constructed partial footer cleanup")
        local refused=foot_full("right");refused.tick(false)
        for _=1,7 do refused.tick(false) end
        local previous=refused.ride:status();refused.refusal="force_pipeline_full"
        local blocked=refused.tick(false)
        check(not blocked.stop_requested and blocked.presentation_pose==previous.presentation_pose
            and blocked.model.accepted_barspin.revision==previous.model.accepted_barspin.revision and foot_event(blocked)==nil,
            "refused completion candidate changes no accepted footer phase or event")
        refused.refusal=nil
        local count=#refused.commands;local stopped=refused.ride:stop("constructed switch or fall recovery")
        check(stopped.presentation_trick==nil and fields(stopped.presentation_pose)==8 and #refused.commands==count,
            "stop clears footer presentation and candidate without an extra force command")
        local landed=foot_full("left");local ground=landed.tick(true)
        check(foot_event(ground)==nil and fields(ground.presentation_pose)==8,
            "measured fixture recontact resets footer state without an airborne recovery event")
        landed.ride:stop("constructed footer recontact cleanup")
    end)
    right_case("footer side is latched and busy hand or turn requests never queue",function()
        local r=foot_full("left");r.tick(false)
        local count=0
        for _=1,8 do
            local row=r.tick(false,"one_foot_right");local e=foot_event(row)
            check(row.presentation_pose.release_right_foot==nil,"opposite footer side stays held during original recovery")
            if e then count+=1;check(e.movement_id==66 and e.side=="left","footer event retains its original latched side") end
        end
        check(count==1,"opposite busy footer selection neither replaces nor duplicates the original completion")
        for _=1,3 do
            local row=r.tick(false,"one_foot_right")
            check(fields(row.presentation_pose)==8 and foot_event(row)==nil,"held busy footer selection cannot start later")
        end
        r.tick(false)
        local fresh=foot_pick(r,"one_foot_right");fresh=r.tick(false,"one_foot_right")
        check((fresh.presentation_pose.release_right_foot or 0)>0 and fresh.presentation_pose.release_left_foot==nil,
            "only a new neutral then fresh selection may deliberately choose the other foot")
        r.ride:stop("constructed latched footer cleanup")
        local busy=foot_full("left");busy.tick(false)
        local hand=busy.tick(false,"one_hand_right")
        check(busy.mapped_actions.movement==42 and hand.presentation_pose.release_right_hand==nil
            and (hand.presentation_pose.release_left_foot or 0)>0,"active footer consumes a fresh hand selection without releasing that hand")
        busy.tick(false)
        local bars=busy.tick(false,"bar_left")
        check(busy.mapped_actions.movement==34 and not bars.model.accepted_barspin.rotation_reserved
            and bars.presentation_pose.barspin==0,"active footer consumes fresh bar rotation selection")
        busy.tick(false)
        local tails=busy.tick(false,"tail_right")
        check(busy.mapped_actions.movement==52 and not tails.model.accepted_barspin.rotation_reserved
            and tails.presentation_pose.tailwhip==0,"active footer consumes fresh tail rotation selection")
        local events=0
        for _=1,5 do local row=busy.tick(false,"tail_right");if foot_event(row) then events+=1 end end
        check(events==1,"only the original footer recovery completes while busy turn selections stay consumed")
        local held=busy.tick(false,"tail_right")
        check(not held.model.accepted_barspin.rotation_reserved and fields(held.presentation_pose)==8,
            "a held busy turn does not start after footer recovery")
        busy.ride:stop("constructed busy footer cleanup")
    end)
    -- Slice 3 adds the Crankflip on both triggers straight back and the No Hander on LB+RB's back three slots, and
    -- nothing else: one pick on each back diagonal (slots 3 and 5, the stick at 135 and 225 degrees) of every chord set,
    -- through the real Input, Mapping and Ride, picks what 7d6fb151's snap picked there. LB+RB's diagonals picked
    -- nothing then and pick the No Hander now (the contract's snap: set 2 slots 3 to 5).
    right_case("one pick on each back diagonal of every chord set is what it was",function()
        local sets={{lb=true,rt=1},{rb=true,lt=1},{lb=true,rb=true},{lb=true},{rb=true},{lt=1,rt=1},{lt=1},{rt=1}}
        local was={[0]={255,255},{255,255},{255,255},{34,34},{44,44},{52,56},{66,66},{72,72}}
        local now={[2]={24,24}}
        local turns={[34]={"left","none"},[44]={"right","none"},[52]={"none","right"},[56]={"none","left"}}
        for set=0,7 do
            for i,x in ipairs({.7071,-.7071}) do
                local r=fixture();r.tick(true);r.tick(false)
                local chord=sets[set+1]
                local picked,actions=255,nil
                for _=1,6 do
                    r.advance();r.clear=true
                    r.pad.right_x,r.pad.right_y=x,-.7071
                    r.pad.buttons.lb,r.pad.buttons.rb=chord.lb==true,chord.rb==true
                    r.pad.left_trigger,r.pad.right_trigger=chord.lt or 0,chord.rt or 0
                    local row=r.observe()
                    check(not row.stop_requested,"the ride goes on")
                    if picked==255 and r.mapped_actions.movement~=255 then picked,actions=r.mapped_actions.movement,r.mapped_actions end
                end
                local want=(now[set] or was[set])[i]
                check(picked==want,string.format("set %d, slot %d: picks %d, wants %d",set,i==1 and 3 or 5,picked,want))
                local turn=turns[want] or {"none","none"}
                check(want==255 or actions.handlebar==turn[1] and actions.tailwhip==turn[2],
                    string.format("set %d: the pick's bar and tail turns",set))
                r.ride:stop("constructed diagonal cleanup")
            end
        end
    end)
    -- Core's flight line (slice 1): one line for each new flight record Ride publishes, never twice for the same one,
    -- at most 220 characters, and a record with missing or wrong values gives "?" rather than raising.
    right_case("core logs one bounded line per flight record and survives a malformed one",function()
        local k=core_fixture(true,{log=true});k.start()
        k.tick(17);check(#k.logs==0,"no flight record, no line")
        local entry=table.freeze({id=34,name="Barspin Left",at=.28,outcome="caught"})
        k.air_tricks=table.freeze({last_flight=table.freeze({number=1,air=.75,rise=.61,up=3.55,hop="quick",
            tricks=table.freeze({entry}),too_late=0,no_modifier=0,unbuilt=0,same=0,busy=0,unprimed=0,invalidated=0,
            not_started=0,mid_turn=0})})
        k.tick(17);k.tick(17)
        check(#k.logs==1,"one line for one record: "..#k.logs)
        check(k.logs[1]=="[BMX] Air 0.75 s, rise 0.61 m, up 3.55 m/s, hop R3: Barspin Left at 0.28 s caught; refused: "
            .."too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; "
            .."mid-turn touch 0","the line's exact text: "..k.logs[1])
        check(not k.logs[1]:lower():find("score"),"the line claims no score")
        local many={}
        for i=1,30 do many[i]={name="Tailwhip Right",at=i/10,outcome="cut"} end
        -- Core's copy refuses a value that is not finite before the line is built, so wrong types stand in here.
        k.air_tricks={last_flight={air="long",rise="high",up=true,hop="flick",hop_strength=nil,tricks=many,
            too_late=-1,busy=1.5}}
        k.tick(17)
        check(#k.logs==2 and #k.logs[2]<=220,"a long record is cut to 220 characters: "..#(k.logs[2] or ""))
        check(k.logs[2]:find("Air ? s, rise ? m, up ? m/s, hop flick ?",1,true)~=nil and k.logs[2]:find("more",1,true)~=nil,
            "bad values print ? and the tricks that do not fit are counted: "..tostring(k.logs[2]))
        k.air_tricks={last_flight={tricks={1,{name=false,outcome="won"}},hop=7}}
        local s=k.tick(17)
        check(s.phase=="following" and #k.logs==3 and k.logs[3]:find("no hop: ? at ? s ?, ? at ? s ?",1,true)~=nil,
            "a malformed record still gives a line and the ride goes on: "..tostring(k.logs[3]))
        k.air_tricks={last_flight=5};k.tick(17)
        check(#k.logs==3 and k.tick(17).phase=="following","a record that is not a table is skipped")
        k.air_tricks=table.freeze({last_flight=table.freeze({number=2,air=.43,rise=.21,up=2.13,hop="flick",hop_strength=.6,
            tricks=table.freeze({}),too_late=0,no_modifier=0,unbuilt=0,same=0,busy=0,unprimed=0,invalidated=0,
            not_started=0,mid_turn=0})})
        k.tick(17)
        check(#k.logs==4 and k.logs[4]:find("rise 0.21 m, up 2.13 m/s, hop flick 0.60: no trick; refused:",1,true)~=nil,
            "a flick names its strength: "..tostring(k.logs[4]))
        -- Slice 2: an early R3 hop (input.lua hop_early_seconds) says so, a landing manual ends the line, and a turn
        -- caught but still re-gripping at the touch (trick_adapter.lua, outcome "late") prints "caught late".
        local zeros={too_late=0,no_modifier=0,unbuilt=0,same=0,busy=0,unprimed=0,invalidated=0,not_started=0,mid_turn=0}
        local function record(fields)
            local r=table.clone(zeros)
            for key,value in pairs(fields) do r[key]=value end
            return table.freeze({last_flight=table.freeze(r)})
        end
        local refused="; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; "
            .."mid-turn touch 0"
        k.air_tricks=record({air=.75,rise=.61,up=3.55,hop="quick",hop_early=.07,early=1,released=0,
            tricks=table.freeze({table.freeze({id=34,name="Barspin Left",at=.33,outcome="late"})})})
        k.tick(17)
        check(#k.logs==5 and k.logs[5]=="[BMX] Air 0.75 s, rise 0.61 m, up 3.55 m/s, hop R3 early: Barspin Left at 0.33 s caught late"
            ..refused and #k.logs[5]<=220,"the early hop and the late catch: "..tostring(k.logs[5]))
        k.air_tricks=record({air=.75,rise=.61,up=3.55,hop="quick",land_manual=1,tricks=table.freeze({})})
        k.tick(17)
        check(#k.logs==6 and k.logs[6]=="[BMX] Air 0.75 s, rise 0.61 m, up 3.55 m/s, hop R3: no trick"..refused.."; landing manual 1",
            "the landing manual ends the line: "..tostring(k.logs[6]))
        -- Absent or zero, neither is printed; a flick is never early, and the suffix keeps its place at the end, the
        -- tricks giving way: with it a 220-character line has room for no 31-character trick here, only "+30 more".
        local long={}
        for i=1,30 do long[i]={name="Tailwhip Right",at=i/10,outcome="caught"} end
        k.air_tricks=table.freeze({last_flight=table.freeze({air=.43,rise=.21,up=2.13,hop="flick",hop_strength=.6,hop_early=.05,
            tricks=long,too_late=0,no_modifier=0,unbuilt=0,same=0,busy=0,unprimed=0,invalidated=0,not_started=0,mid_turn=0,
            land_manual=2})})
        k.tick(17)
        check(#k.logs==7 and #k.logs[7]<=220 and k.logs[7]:find("hop flick 0.60: +30 more; refused",1,true)~=nil
            and k.logs[7]:sub(-18)=="; landing manual 2",
            "a flick with an age is not early, and the suffix survives a long list: "..tostring(k.logs[7]))
        k.air_tricks=table.freeze({last_flight=table.freeze({air=.75,rise=.61,up=3.55,hop="quick",hop_early=0,
            tricks=table.freeze({}),land_manual=0})})
        k.tick(17)
        check(#k.logs==8 and k.logs[8]:find("hop R3: no trick;",1,true)~=nil and k.logs[8]:sub(-18)=="; mid-turn touch ?",
            "zero early and no landing manual print nothing: "..tostring(k.logs[8]))
        -- Both slice 2 words take no room from the tricks: in 220 characters this Barspin printed as "+1 more".
        k.air_tricks=record({air=.75,rise=.61,up=3.55,hop="quick",hop_early=.07,land_manual=1,
            tricks=table.freeze({table.freeze({id=34,name="Barspin Left",at=.33,outcome="late"})})})
        k.tick(17)
        check(#k.logs==9 and k.logs[9]=="[BMX] Air 0.75 s, rise 0.61 m, up 3.55 m/s, hop R3 early: Barspin Left at 0.33 s "
            .."caught late"..refused.."; landing manual 1","both words and the trick whole: "..tostring(k.logs[9]))
        -- Slice 3: the m/s an early or landing R3 hop got back (forces.lua hop_give_back) after the hop's words, and the
        -- take-off pitch at 5 degrees or more at the end. Under 0.005 m/s, under 5 degrees, on a flick, or absent,
        -- nothing is printed: the first record of this case, given both at nothing, prints its line byte for byte.
        local first=k.logs[1]
        k.air_tricks=table.freeze({last_flight=table.freeze({number=1,air=.75,rise=.61,up=3.55,hop="quick",
            tricks=table.freeze({entry}),too_late=0,no_modifier=0,unbuilt=0,same=0,busy=0,unprimed=0,invalidated=0,
            not_started=0,mid_turn=0,hop_give_back=0,takeoff_pitch=4.9})})
        k.tick(17)
        check(#k.logs==10 and k.logs[10]==first,"a record with nothing back and level ground prints as before: "..tostring(k.logs[10]))
        k.air_tricks=record({air=.75,rise=.61,up=3.39,hop="quick",hop_early=.08,hop_give_back=.2644,tricks=table.freeze({})})
        k.tick(17)
        check(#k.logs==11 and k.logs[11]=="[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3 early, back 0.26 m/s: no trick"
            ..refused,"the early hop's speed back: "..tostring(k.logs[11]))
        k.air_tricks=record({air=.73,rise=.61,up=3.39,hop="quick",hop_give_back=.5183,takeoff_pitch=-12.06,land_manual=1,
            tricks=table.freeze({table.freeze({id=54,name="Crankflip",at=.3,outcome="caught"})})})
        k.tick(17)
        check(#k.logs==12 and k.logs[12]=="[BMX] Air 0.73 s, rise 0.61 m, up 3.39 m/s, hop R3, back 0.52 m/s: Crankflip at 0.30 s "
            .."caught"..refused.."; landing manual 1; took off pitched -12 deg","a landing hop astride a step: "..tostring(k.logs[12]))
        k.air_tricks=record({air=.7,rise=.6,up=3.3,hop="quick",hop_give_back=.004,takeoff_pitch=5,
            tricks=table.freeze({table.freeze({id=24,name="Suicide",at=.3,outcome="done"})})})
        k.tick(17)
        check(#k.logs==13 and k.logs[13]=="[BMX] Air 0.70 s, rise 0.60 m, up 3.30 m/s, hop R3: Suicide at 0.30 s done"..refused
            .."; took off pitched 5 deg","under 0.005 back is not printed, 5 degrees is: "..tostring(k.logs[13]))
        k.air_tricks=record({air=.43,rise=.21,up=2.13,hop="flick",hop_strength=.6,hop_give_back=.3,takeoff_pitch=-4.99,
            tricks=table.freeze({})})
        k.tick(17)
        check(#k.logs==14 and k.logs[14]=="[BMX] Air 0.43 s, rise 0.21 m, up 2.13 m/s, hop flick 0.60: no trick"..refused,
            "a flick gets nothing back and under 5 degrees says nothing: "..tostring(k.logs[14]))
        -- Both words take no room from the tricks, as slice 2's: the list is cut where it is cut without them.
        k.air_tricks=table.freeze({last_flight=table.freeze({air=.43,rise=.21,up=2.13,hop="quick",tricks=long,too_late=0,
            no_modifier=0,unbuilt=0,same=0,busy=0,unprimed=0,invalidated=0,not_started=0,mid_turn=0})})
        k.tick(17)
        local plain=k.logs[15]
        k.air_tricks=table.freeze({last_flight=table.freeze({air=.43,rise=.21,up=2.13,hop="quick",tricks=long,too_late=0,
            no_modifier=0,unbuilt=0,same=0,busy=0,unprimed=0,invalidated=0,not_started=0,mid_turn=0,
            hop_give_back=.31,takeoff_pitch=-12.4})})
        k.tick(17)
        local words=k.logs[16]
        check(#k.logs==16 and words==plain:gsub("hop R3: ","hop R3, back 0.31 m/s: ",1).."; took off pitched -12 deg",
            "the same tricks fit with the words: "..tostring(words))
        k.air_tricks=record({air=.75,rise=.61,up=3.39,hop="quick",tricks={
            {name="One Hander Right",at=.05,outcome="done"},{name="Barspin Left",at=.4,outcome="caught"}}})
        k.tick(17)
        check(#k.logs[17]<=220 and k.logs[17]:find("One Hander Right at 0.05 s done, Barspin Left at 0.40 s caught",1,true),
            "both tricks and their outcomes fit in the flight line")
        for _,across in {-.454,.437} do
            k.air_tricks=record({air=.73,rise=.59,up=3.33,hop="quick",across=across,tricks=table.freeze({})})
            k.tick(17)
            check(k.logs[#k.logs]:find(across<0 and "; travel 0.454 m left" or "; travel 0.437 m right",1,true),
                "the hop line reports measured displacement in the original frame")
        end
    end)
    -- Every air trick through the real Ride, the unchanged Core's pose step and the real poser, tick by tick: no
    -- posed joint goes out and comes back on a single tick. A reversal is a tick whose step in and step out point
    -- opposite ways, sized by the smaller step, so a ramp's corner or a steady turn is not one. In t52 the hips
    -- went 2.1 cm up for one tick as a tailwhip was caught and 3.0 cm as a One Footer started; here, on a16f35c5,
    -- the hips rose 2.08 cm on the tailwhip's catch tick (release .722) and 1.54 cm on the footer's start tick
    -- (release .617), and the forearms turned 6.8 degrees out and back with them. What is left once that is gone
    -- is the hand following the bars' first .053 rad before letting go (1.39 degrees) and the foot the tail's
    -- (1.09 degrees), so a millimetre and two degrees.
    right_case("no posed joint jumps for one tick through any air trick",function()
        local function qmul(a,b)
            return {a[4]*b[1]+a[1]*b[4]+a[2]*b[3]-a[3]*b[2],a[4]*b[2]-a[1]*b[3]+a[2]*b[4]+a[3]*b[1],
                a[4]*b[3]+a[1]*b[2]-a[2]*b[1]+a[3]*b[4],a[4]*b[4]-a[1]*b[1]-a[2]*b[2]-a[3]*b[3]}
        end
        local function turn(a,b) -- the rotation from a to b as axis times angle
            local d=qmul(b,{-a[1],-a[2],-a[3],a[4]})
            if d[4]<0 then d={-d[1],-d[2],-d[3],-d[4]} end
            local s=math.sqrt(d[1]^2+d[2]^2+d[3]^2)
            if s<1e-12 then return {0,0,0} end
            local angle=2*math.atan2(s,d[4])
            return {d[1]/s*angle,d[2]/s*angle,d[3]/s*angle}
        end
        local function step(a,b) return {b[1]-a[1],b[2]-a[2],b[3]-a[3]} end
        local function reversal(d1,d2)
            if d1[1]*d2[1]+d1[2]*d2[2]+d1[3]*d2[3]>=0 then return 0 end
            return math.sqrt(math.min(d1[1]^2+d1[2]^2+d1[3]^2,d2[1]^2+d2[2]^2+d2[3]^2))
        end
        -- A joint's turn is sized against the turn it was already making: the smaller of the step out and the change
        -- of the step in from the step before it (d0). A foot on a crank the rider is backpedalling to level (a tenth
        -- of a second after the last push, gaining 60 rad/s^2) turns with it, 0.6, 0.9, 1.5 and 2.1 degrees a tick
        -- here, and turns round when a One Footer takes it off the pedal: four ticks one way and then the other, a
        -- corner, which the plain measure above sized at 2.10 degrees once a single trigger waited four ticks for the
        -- other one (input.lua trick_modifier_post_seconds) and the footer started in that backpedal, not before it.
        -- bd2fdf1f's files gave the same 2.10 with the footer started four ticks later. Only such a corner is sized
        -- so: a step out more than three times the step in, the start of a larger turn the other way (that footer's
        -- is 32.9 degrees against 2.10). A turn back of like size is a jump at its whole size however many ticks the
        -- way out took: sized against the step before alone, a joint ramped out over two ticks and back read 0 at any
        -- size (the review of 2026-11-28: bumps of 5 to 30 degrees in four to six ticks passed). This measure reads
        -- .58 degrees for that footer and the same 1.09 for the tailwhips and 1.39 for the barspin as the plain one.
        local function fresh_reversal(d0,d1,d2)
            if d1[1]*d2[1]+d1[2]*d2[2]+d1[3]*d2[3]>=0 then return 0 end
            local n1,n2=d1[1]^2+d1[2]^2+d1[3]^2,d2[1]^2+d2[2]^2+d2[3]^2
            if n2<9*n1 then return math.sqrt(math.min(n1,n2)) end
            local fresh=(d1[1]-d0[1])^2+(d1[2]-d0[2])^2+(d1[3]-d0[3])^2
            return math.sqrt(math.min(fresh,n2))
        end
        local STILL={0,0,0}
        check(math.abs(fresh_reversal(STILL,{.05,0,0},{-.05,0,0})-.05)<1e-9,"a turn out and back on one tick is a jump")
        check(math.abs(fresh_reversal({.01,0,0},{.06,0,0},{-.07,0,0})-.06)<1e-9,"and so is one on top of a steady turn")
        check(math.abs(fresh_reversal({.01,0,0},{-.06,0,0},{.02,0,0})-.02)<1e-9,"and one against the turn under way")
        check(math.abs(fresh_reversal({.04,0,0},{.04,0,0},{-.04,0,0})-.04)<1e-9,"a ramp out and back is a jump")
        check(math.abs(fresh_reversal({.037,0,0},{.037,0,0},{-.1,0,0})-.037)<1e-9,"and so is a turn back under three times it")
        check(math.abs(fresh_reversal(STILL,{.03,0,0},{-.57,0,0})-.03)<1e-9,"a jump into a larger turn is sized whole")
        check(fresh_reversal({.026,0,0},{.037,0,0},{-.57,0,0})<.012,
            "a joint already turning which starts a much larger turn the other way is a corner")
        check(fresh_reversal(STILL,{.05,0,0},{.05,0,0})==0,"a steady turn is no jump")
        local function v3(p) if typeof(p)=="vector" then return {p.x,p.y,p.z} end return {p[1],p[2],p[3]} end
        local api={skater={pose=function(_,weight)
            if weight==MP.PROBE_WEIGHT then error("a joint's place has a position, a rotation or both",0) end
            return true
        end}}
        local tricks={{"tail_left",11,"tailwhip_release"},{"tail_right",11,"tailwhip_release"},
            {"one_foot_left",18,"release_left_foot"},{"one_foot_right",18,"release_right_foot"},
            {"one_hand_left",18,"release_left_hand"},{"one_hand_right",18,"release_right_hand"},{"bar_left",11,"barspin_release"},
            -- Slice 3, through the same Core pose step and the real poser with the names 'hover' and 'behind': the
            -- Crankflip tapped (it turns once whatever the stick does), the No Hander tapped and held.
            {"crank",2,"release_left_foot"},{"crank",2,"release_right_foot"},
            {"no_hand",2,"release_left_hand"},{"no_hand",14,"release_right_hand"}}
        -- Slice 2: a turn caught near the touch re-grips in 3 or 2 steps, not 4 (trick_adapter.lua regrip). Each turn is
        -- also run on a gated flight whose take-off sample rises so that the predicted touch is that re-grip and 2.5
        -- steps after the step it comes round on (found from the ungated run): the margin of 2 and half a step, so the
        -- steps left less the margin round down to the re-grip. It is measured by the same limits.
        local runs={}
        for _,t in ipairs(tricks) do
            runs[#runs+1]=t
            if t[3]=="tailwhip_release" or t[3]=="barspin_release" then
                runs[#runs+1]={t[1],t[2],t[3],3};runs[#runs+1]={t[1],t[2],t[3],2}
            end
        end
        local rounds={}
        for _,t in ipairs(runs) do
            local selection,hold,field,regrip=t[1],t[2],t[3],t[4]
            local name=selection
            local r=fixture()
            -- The gated flight: the body is held at its height, rising at vy0 on every air step; only the take-off
            -- sample's upward speed and the time since it are read for the re-grip.
            if regrip then
                local vy0=(rounds[selection]+regrip+2.5)*(1/60)*9.8/(2*1.088)
                local sample=r.sample
                function r.sample()
                    local raw=sample()
                    if r.clear then raw.velocity=vector.create(0,vy0,0) end
                    return raw
                end
                name=string.format("%s with a %d-step re-grip",name,regrip)
            end
            local poser=MP.new(api);check(poser:mount(0).ok,name..": the poser mounts")
            local rows,peak,now={},0,0
            local air,around,caught=-1,nil,nil
            local turned=false
            local foot=selection=="one_foot_left" and 1 or selection=="one_foot_right" and 2
            local ankle,ankle_step=nil,0
            local function record(row)
                now+=1/60
                local input=capture(row.presentation_pose)
                peak=math.max(peak,input.articulation[field] or 0)
                local out=poser:tick(now,input)
                check(out.ok and out.plan~=nil,name..": the pose is planned: "..tostring(out.reason))
                if foot then
                    local point=v3(out.plan.targets.ankles[foot])
                    if ankle and (input.articulation[field] or 0)>rows[#rows].release then
                        ankle_step=math.max(ankle_step,math.sqrt(distance2(point,ankle)))
                    end
                    ankle=point
                end
                local joints={}
                for id,e in out.plan.pose do
                    local p=e.place
                    joints[id]={position=p.position and v3(p.position) or nil,rotation=p.rotation and {p.rotation[1],p.rotation[2],p.rotation[3],p.rotation[4]} or nil}
                end
                rows[#rows+1]={hips=v3(out.plan.targets.hips),joints=joints,release=input.articulation[field] or 0}
                -- The new tricks reach the poser by name, each only while its limbs are let go, and the cranks turn
                -- only in a Crankflip.
                local a=input.articulation
                if selection=="crank" or selection=="no_hand" then
                    local own,other="foot","hand"
                    if selection=="no_hand" then own,other="hand","foot" end
                    local named,let=a["left_"..own.."_target"],a["release_left_"..own]
                    check((named~=nil)==(let>0) and (named==nil or named==(own=="foot" and "hover" or "behind"))
                        and a["right_"..own.."_target"]==named and a["left_"..other.."_target"]==nil
                        and a["right_"..other.."_target"]==nil,
                        string.format("%s: the limbs are named only while let go: %s at %.3f",name,tostring(named),let))
                end
                check(math.abs(a.crankflip)<=math.pi and (a.crankflip==0 or selection=="crank"),
                    name..": the cranks turn only in a Crankflip: "..a.crankflip)
                if a.crankflip~=0 then turned=true end
                -- Air steps after the take-off sample: the step the turn came round on and the step of its catch event.
                if r.clear then air+=1 end
                if row.model.accepted_barspin.rotation_reserved then around=nil elseif around==nil and peak==1 then around=air end
                for _,e in ipairs(row.presentation_trick and row.presentation_trick.authored_events or {}) do
                    if e.kind=="authored_channel_catch" then caught=air end
                end
            end
            for _=1,3 do record(r.tick(true)) end
            for _=1,2 do record(r.tick(false)) end
            for _=1,hold do record(r.tick(false,selection)) end
            for _=1,40 do record(r.tick(false)) end
            check(peak==1 and rows[#rows].release==0,name..": the trick lets go all the way and comes back: "..peak)
            check(turned==(selection=="crank"),name..": a Crankflip turns the drawn cranks")
            if foot then
                check(ankle_step>0 and ankle_step<.10,string.format("%s: one footer entry moved the ankle %.1f cm in one tick",name,100*ankle_step))
            end
            if field=="tailwhip_release" or field=="barspin_release" then
                check(around~=nil and caught==around+(regrip or 4),string.format("%s: comes round on air step %s, caught on %s",
                    name,tostring(around),tostring(caught)))
                if not regrip then rounds[selection]=around end
                -- The re-grip is a one-way ramp, which the reversal measures below cannot see: a shorter one must still
                -- let the hands or feet back over all its steps, never by more than one step's share of its length a tick.
                local most,limit=0,(1/60)/((regrip or 4)*.015)
                for i=2,#rows do most=math.max(most,rows[i-1].release-rows[i].release) end
                check(most<=limit+1e-6,string.format("%s: the re-grip lets go at most %.3f a tick: %.3f",name,limit,most))
            end
            local hips,position,rotation,where=0,0,0,"none"
            for i=2,#rows-1 do
                local a,b,c=rows[i-1],rows[i],rows[i+1]
                local h=reversal(step(a.hips,b.hips),step(b.hips,c.hips))
                if h>hips then hips,where=h,string.format("tick %d, release %.3f",i,b.release) end
                for id,e in b.joints do
                    local ea,ec=a.joints[id],c.joints[id]
                    if ea and ec and e.position and ea.position and ec.position then
                        position=math.max(position,reversal(step(ea.position,e.position),step(e.position,ec.position)))
                    end
                    if ea and ec and e.rotation and ea.rotation and ec.rotation then
                        local ez=i>2 and rows[i-2].joints[id] or nil
                        local before=ez and ez.rotation and turn(ez.rotation,ea.rotation) or STILL
                        rotation=math.max(rotation,
                            fresh_reversal(before,turn(ea.rotation,e.rotation),turn(e.rotation,ec.rotation)))
                    end
                end
            end
            check(hips<=.001,string.format("%s: the hips never go out and back on one tick: %.4f m at %s",name,hips,where))
            check(position<=.001,string.format("%s: no joint's place goes out and back on one tick: %.4f m",name,position))
            check(rotation<=math.rad(2),string.format("%s: no joint turns out and back on one tick: %.2f degrees",name,math.deg(rotation)))
            r.ride:stop("constructed pose continuity cleanup")
        end
    end)
    -- Part I adds the Invert on LB+RB with the stick to the right, and F2 and F3 make the Crankflip and it wait two steps: every
    -- other cell of every chord set, at every 45 degrees, through the real Input, Mapping and Ride, picks what it
    -- picked at 1ab6e55d on the same step. The cells are two_hop_landing_tests' held_1ab6e55d table (measured on
    -- 1ab6e55d's input.lua) at 0, 45 .. 315 degrees, 0 forward and 90 right; "@1" is the first step the chord and the
    -- stick are out together, "@5" four steps later (a single trigger waits for the other, input.lua
    -- trick_modifier_post_seconds).
    right_case("the two sideways LB + RB cells pick mirrored Inverts, keeping the other chord selections",function()
        local sets={{"LB",{lb=true}},{"RB",{rb=true}},{"LT",{lt=1}},{"RT",{rt=1}},{"LT+RT",{lt=1,rt=1}},
            {"LB+RT",{lb=true,rt=1}},{"RB+LT",{rb=true,lt=1}},{"LB+RB",{lb=true,rb=true}}}
        local was={LB="- - 36@1 34@1 34@1 34@1 36@1 -",RB="- - 42@1 44@1 44@1 44@1 42@1 -",
            LT="- - 66@5 66@5 66@5 66@5 66@5 -",RT="- - 72@5 72@5 72@5 72@5 72@5 -",
            ["LT+RT"]="- - 52@1 52@1 54@1 56@1 56@1 -",["LB+RT"]="- - - - - - - -",["RB+LT"]="- - - - - - - -",
            ["LB+RB"]="- - - 24@1 24@1 24@1 - -"}
        -- Both Inverts and the Crankflip wait the same two steps.
        local now={["LB+RB"]={[3]="22@3",[7]="22@3"},["LT+RT"]={[5]="54@3"}}
        local wrong={}
        for _,row in ipairs(sets) do
            local name,chord=row[1],row[2]
            local want=string.split(was[name]," ")
            for slot,cell in pairs(now[name] or {}) do want[slot]=cell end
            local got={}
            for slot=1,8 do
                local deg=(slot-1)*45
                local r=fixture();r.tick(true);r.tick(false)
                local cell,rolled="-",nil
                for step=1,8 do
                    r.advance();r.clear=true
                    r.pad.right_x,r.pad.right_y=math.sin(math.rad(deg)),math.cos(math.rad(deg))
                    r.pad.buttons.lb,r.pad.buttons.rb=chord.lb==true,chord.rb==true
                    r.pad.left_trigger,r.pad.right_trigger=chord.lt or 0,chord.rt or 0
                    local out=r.observe()
                    check(not out.stop_requested,name.." at "..deg..": the ride goes on: "..tostring(out.issue))
                    if cell=="-" and r.mapped_actions.movement~=255 then cell=r.mapped_actions.movement.."@"..step end
                    rolled=rolled or out.presentation_pose.trick_roll
                end
                got[slot]=cell
                -- Only the Invert draws the bike rolled, and it does once it is picked.
                check((rolled~=nil)==(cell=="22@3") and (rolled==nil or rolled*(deg==270 and -1 or 1)>0),
                    name.." at "..deg..": rolled only in the Invert: "..tostring(rolled))
                r.ride:stop("constructed cell cleanup")
            end
            if table.concat(got," ")~=table.concat(want," ") then
                wrong[#wrong+1]=name.."="..table.concat(got," ").." (wants "..table.concat(want," ")..")"
            end
        end
        check(#wrong==0,"cells differ: "..table.concat(wrong,"; "))
    end)
    right_case("a left Invert stays on the selected side, recovers and completes once",function()
        local r=fixture();r.tick(true);r.tick(false)
        for _=1,3 do r.tick(false,"invert_left") end
        check(r.mapped_actions.movement==22 and r.mapped_actions.invert_side=="left","left selection reached Ride")
        local low=0
        for i=1,32 do
            local out=r.tick(false,i>=5 and i<=9 and "invert" or nil)
            local roll=out.presentation_pose.trick_roll or 0
            check(not out.stop_requested and roll<=0 and roll>=-math.pi/2,"opposite busy input cannot flip the pose")
            low=math.min(roll,low)
        end
        local out=r.tick(true)
        local counts=out.model.accepted_barspin.counts
        check(low==-math.pi/2 and out.presentation_pose.trick_roll==nil,"full left roll returns to level")
        check(counts.started_invert==1 and counts.scored_invert==1,"one completed Invert")
        r.ride:stop("left Invert cleanup")
    end)
    -- Part I: an Invert in a constructed flight with no landing prediction (the take-off sample does not rise, so the
    -- adapter's time_left gives nothing) is still rolled when the wheels touch. On that touching tick the drawing is the
    -- physics: the pose has no roll and the Core poses the rider on the body's own position and rotation. The flight's
    -- record says cut, the Core's line too, and nothing is scored. Known and accepted (part I's contract, "A touch while
    -- rolled"): the drawing goes back in that one tick, up to 1.36 m at a tyre, until landing rays predict such touches.
    right_case("an Invert the touch cuts is drawn on the physics on the touching tick and its line says cut",function()
        local r=fixture();r.tick(true);r.tick(true);r.tick(false);r.tick(false)
        local picked
        -- Held three steps: the Invert picks on the third (input.lua CELL_SETTLE_SECONDS, F3).
        for _=1,3 do
            r.tick(false,"invert")
            if not picked and r.mapped_actions.movement~=255 then picked=r.mapped_actions end
        end
        check(picked and picked.movement==22 and picked.handlebar=="none" and picked.tailwhip=="none",
            "LB, RB and the stick to the right pick the Invert with no bar or tail turn: "..tostring(picked and picked.movement))
        local rolled
        for _=1,6 do rolled=r.tick(false);check(not rolled.stop_requested,"the ride goes on in the air") end
        local roll=rolled.presentation_pose.trick_roll
        check(type(roll)=="number" and roll>.5 and roll<math.pi/2,"six steps on, the drawing is rolled: "..tostring(roll))
        local touch=r.tick(true)
        local p=touch.presentation_pose
        check(not touch.stop_requested and p.trick_roll==nil and fields(p)==8,
            "on the touching tick the pose has no roll and is ordinary riding's eight fields: "..tostring(p.trick_roll))
        local flight=touch.air_tricks and touch.air_tricks.last_flight
        check(flight and #flight.tricks==1 and flight.tricks[1].id==22 and flight.tricks[1].name=="Invert"
            and flight.tricks[1].outcome=="cut" and flight.not_started==0,
            "the record: the Invert, cut: "..tostring(flight and flight.tricks[1] and flight.tricks[1].outcome))
        local counts=touch.model.accepted_barspin.counts
        check(counts.started_invert==1 and counts.scored_invert==0,"started once and never scored")
        local k=core_fixture(true,{log=true});k.start()
        k.air_tricks=table.freeze({last_flight=flight});k.presented_pose=p;k.pose_input=nil;k.tick(17)
        -- Round eighteen: a real record now carries the landing rays' counts, so the landing line follows the flight line.
        check(#k.logs==2 and k.logs[1]:find(string.format(": Invert at %.2f s cut;",flight.tricks[1].at),1,true)~=nil
            and k.logs[2]:sub(1,20)=="[BMX] Landing rays: ",
            "the Core's line says cut, the landing line after it: "..tostring(k.logs[1]).." / "..tostring(k.logs[2]))
        check(k.pose_input.bike.center_of_mass==k.body_sample.position and rawequal(k.pose_input.bike.rotation,k.body_sample.rotation),
            "the Core poses the rider on the body's own position and rotation")
        k.core:request_stop("constructed cut Invert Core cleanup")
        r.ride:stop("constructed cut Invert cleanup")
    end)
    -- Part I's grounded clear (ride_runtime.lua): a step the wheels measure grounded never keeps the roll, whatever
    -- happens to its command. A refused command keeps the last pose (it does in the air, as for every trick), and a
    -- step admitted with no trick candidate keeps the last pose's fields in its presentation: without the clear, both
    -- drew the bike laid over on the ground. A backpressured step (receipts still queued) returns before admission, so
    -- the clear must sit above that return (review-ground's mutant with the clear moved below it passed every suite);
    -- and a touch on the front wheel alone is grounded too (review-ground's mutant needing rear support passed them).
    right_case("a grounded step whose command is refused, backpressured, or has no trick candidate, draws no roll",function()
        for _,how in ipairs({"refused","no candidate","backpressured","front wheel refused"}) do
            local r=fixture();r.tick(true);r.tick(true);r.tick(false);r.tick(false)
            r.tick(false,"invert");r.tick(false,"invert")
            local rolled
            for _=1,6 do rolled=r.tick(false) end
            local before=rolled.presentation_pose
            check(not rolled.stop_requested and (before.trick_roll or 0)>.5,how..": rolled in the air")
            local commands=#r.commands
            local touch
            if how=="refused" or how=="front wheel refused" then
                r.refusal="force_pipeline_full"
                local held=r.tick(false)
                check(not held.stop_requested and held.presentation_pose==before and #r.commands==commands,
                    "refused in the air, the step keeps the rolled pose")
                r.only_wheel=how=="front wheel refused" and 1 or nil
                touch=r.tick(true)
                check(#r.commands==commands,"the touching step is refused too")
                r.refusal=nil;r.only_wheel=nil
            elseif how=="backpressured" then
                r.stall=true
                local held=r.tick(false)
                check(not held.stop_requested and held.backpressure=="native_inbox_queued"
                    and held.presentation_pose==before and #r.commands==commands,
                    "the last command's receipt still queued: the air step is backpressured and keeps the rolled pose: "
                    ..tostring(held.backpressure))
                commands=#r.commands
                touch=r.tick(true)
                check(touch.backpressure=="native_inbox_queued" and #r.commands==commands,
                    "the touching step is backpressured too, and sends nothing: "..tostring(touch.backpressure))
                r.stall=nil
            else
                r.corrupt=true
                -- In the air such a step keeps the roll where it was (Ride's presentation carries it), as a crankflip's
                -- turn: the drawing is not stood up for a step.
                local air=r.tick(false)
                check(not air.stop_requested and #r.commands==commands+1 and air.model.barspin_issue~="predictive_accepted"
                    and air.presentation_pose.trick_roll==before.trick_roll,
                    "no candidate in the air: the roll is kept: "..tostring(air.presentation_pose.trick_roll))
                commands=#r.commands
                touch=r.tick(true)
                r.corrupt=false
                check(#r.commands==commands+1 and touch.model.barspin_issue~="candidate"
                    and touch.model.barspin_issue~="predictive_accepted",
                    "the touching step is admitted with no trick candidate: "..tostring(touch.model.barspin_issue))
            end
            local p=touch.presentation_pose
            check(not touch.stop_requested and p.trick_roll==nil,how..": on the ground the pose has no roll: "..tostring(p.trick_roll))
            check(p.steer==before.steer and p.barspin==0 and p.tailwhip==0 and p.crankflip==nil,how..": and nothing else turned")
            if how~="no candidate" then
                -- Everything but the roll is the refused (or backpressured) step's kept pose.
                local kept=table.clone(before);kept.trick_roll=nil
                check(same(kept,p),"refused: the kept pose less its roll")
            end
            local later=r.tick(true)
            check(not later.stop_requested and later.presentation_pose.trick_roll==nil,how..": and the next grounded step too")
            r.ride:stop("constructed grounded clear cleanup")
        end
    end)
    bar.ride:stop("constructed bar cleanup");tail.ride:stop("constructed tail cleanup");c.core:request_stop("constructed receiver cleanup")
    return {cases=cases,assertions=assertions}
end
-- The constructed Core above, for ride_score_wiring_tests' slice 3 cases: a real Ride's flight record through the
-- unchanged Core's flight line and pose step.
Tests.core_fixture=core_fixture
return table.freeze(Tests)
