-- Constructed Core lifetime/guard tests. SDK-shaped userdata and DTOs are
-- fixtures, never native ownership, consumed input, force or gameplay evidence.
local BuildCore=require("./core_session_renewable_fixture")
local BuildFacade=require("./two_cycle_facade_fixture")
local Main=require("./playable_main_fixture")
local Entry=require("./bmx_playable_entry")
local Identity=require("./lease_identity")
local MP=require("./mounted_pose")
local V=require("./bike_visual")
local G=require("./bike_geometry")
local M=require("./force_math")
local Admission=require("./bike_admission")
local Tests={}
local function copy(row)
    if type(row)~="table" then return row end
    local out={};for k,v in pairs(row) do out[k]=copy(v) end;return out
end
local function fixture(session,options)
    options=options or {}
    local f={now=1000,vertical=0,body=newproxy(),follow=newproxy(),source_handle=newproxy(),epoch=nil,
        body_reads=0,renews=0,accepted=0,probes=0,authorizes=0,stops=0,acks=0,source_stops=0,
        focused=true,menu=false,level="constructed",context="13",park=options.park~=false,source_serial=1}
    local R={time={},input={},menu={},skater={},level={},json={},storage={},entities={},world={physics={}}}
    function R.time.now() return f.now end
    function R.input.focus() return {focused=f.focused,interface_open=f.menu,gameplay=true} end
    function R.input.allowed() return true end
    function R.menu.game() return {open=false} end
    function R.skater.get() return {airborne=false,position=vector.create(0,0,0),heading=0} end
    -- A case may change what the hidden on-foot rider reads: f.state, f.ragdoll, f.wipeouts, f.teleport, f.skater, f.valid.
    function R.skater.telemetry() return {skater=f.skater~=false,airborne=false,vertical=f.vertical,teleport_pending=f.teleport==true,
        watch={valid=f.valid~=false,state=f.state or 504,ragdoll_known=true,ragdoll=f.ragdoll==true,wipeouts=f.wipeouts or 0}} end
    function R.skater.pose(pose,weight)
        if options.real_pose then
            if weight==MP.PROBE_WEIGHT then error("place has a position, a rotation or both",0) end
            if pose==nil then f.pose_clears=(f.pose_clears or 0)+1
            else f.last_pose=pose;f.last_weight=weight;f.pose_sends=(f.pose_sends or 0)+1 end
        end
        return true
    end
    function R.level.current() return {name=f.level} end
    function R.json.encode() return "bounded constructed Core diagnostic" end
    function R.storage.get() return nil end
    function R.storage.set() end
    function R.entities.remove() end
    if options.floor_spawn then
        function R.world.raycast()
            f.floor_queries=(f.floor_queries or 0)+1
            return vector.create(0,0,0)
        end
    end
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
        local sample={serial=tostring(f.body_reads+1),epoch=not f.omit_epoch and f.epoch or nil,
            time=f.native_time or f.now/1000,seconds=options.real_pose and 1/60 or .2,
            position=f.body_position or vector.create(0,1,0),rotation=f.body_rotation or {0,0,0,1},
            velocity=vector.create(0,0,0),angular_velocity=vector.create(0,0,0),mass=106,inertia=vector.create(26,32,10)}
        f.sample=sample;return sample
    end
    function P.probe_batch(body,epoch)
        assert(body==f.body and epoch==f.epoch,"query keeps the same measured body/epoch")
        f.probes+=1;return {}
    end
    function P.stop_follow(handle) assert(handle==f.follow);f.stops+=1;return true end
    function P.acknowledge_follow(handle) assert(handle==f.follow);f.acks+=1;return true end
    function P.release(body) assert(body==f.body);return true end
    -- options.limits: this runtime's reskate.world.physics.limits. A runtime before the two-deep inbox has none.
    if options.limits then P.limits=options.limits end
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
    function source:arm() f.source_arms=(f.source_arms or 0)+1;return true end
    local spawn={phase="armed"}
    function spawn:request() return true end
    function spawn:update() self.phase="spawned" end
    function spawn:status() return {phase=self.phase,cleanup_unknown=false,creation_unknown=false,body=false,visual_remove_requested=false} end
    function spawn:handoff_follow()
        self.phase="follow_owned"
        if not options.real_pose then return f.body,{serial="1"},nil end
        -- Actual Spawn hands off the measured sample it has already validated and drawn.
        local sample={serial="1",epoch=newproxy(),time=f.now/1000,seconds=1/60,
            position=f.body_position or vector.create(0,1,0),rotation=f.body_rotation or {0,0,0,1},
            velocity=vector.create(0,0,0),angular_velocity=vector.create(0,0,0),
            mass=G.mass,inertia=vector.create(G.inertia[1],G.inertia[2],G.inertia[3])}
        self.sample=sample
        return f.body,sample,nil
    end
    function spawn:follow_visual(sample,_,pose)
        self.sample=sample
        if options.real_pose then
            f.visual_sample=sample;f.visual_pose=pose
            f.visual_matrices=assert(V.from_sample(sample,pose))
        end
        return true
    end
    function spawn:owned_measurement() return f.body,self.sample end
    function spawn:floor_height() return 0 end
    function spawn:actor_floor_clearance() return f.return_height end
    function spawn:stop() self.phase="closed";return true end
    local FakeRide={}
    function FakeRide.new(api)
        f.ride_api=api
        local ride={stopped=false}
        function ride:status() return {phase=self.stopped and "stopped" or "running",force_pending=false,
            unknown=false,stop_requested=self.stopped,submitted=0,acknowledged=0,presentation_pose=f.presentation_pose} end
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
        function poser:tick() return {ok=true,sent=false,state=self.state} end
        function poser:stop() self.state="off";api.skater.pose(nil) end
        function poser:status() return {state=self.state,blend=0,weight=0,qualified=true,capability=true,sends=0,ends=0} end
        return poser
    end
    local FakeBoard={}
    function FakeBoard.new()
        local board={state="held"}
        function board:drop() f.board_drops=(f.board_drops or 0)+1;self.state="dropped";return {called=true} end
        function board:restore() f.board_restores=(f.board_restores or 0)+1;self.state="restored";return {called=true} end
        function board:status() return {state=self.state,clear_result=self.state=="restored" and "cleared" or nil} end
        return board
    end
    local overrides={
        ["./lease_source"]={new=function(_,limits)
            assert(limits.setup_ms==15000 and limits.capture_ms==4000 and limits.cleanup_ms==4000,
                "Source watchdogs remain exact")
            return source
        end},
        ["./bike_spawn"]={new=function(api)f.spawn_api=api;return spawn end,
            floor_spawn_qualified=function()return options.floor_spawn==true end},
        ["./ride_runtime"]=FakeRide,["./mounted_pose"]=options.real_pose and MP or FakePose,["./board_drop"]=FakeBoard,
    }
    f.R=R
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
        assert(out.phase=="following",string.format("actual Core reserve/receipt/publish transition (phase=%s; stop=%s; pose=%s)",
            tostring(out.phase),string.sub(tostring(out.stop_reason),1,120),
            string.sub(tostring(out.pose and out.pose.issue),1,120)))
        f.published_at=f.now
        return out
    end
    return f
end

function Tests.run()
    local cases,assertions=0,0
    local function check(ok,why) assertions+=1;assert(ok,why) end
    local function case(name,fn) cases+=1;local ok,why=pcall(fn);assert(ok,name..": "..tostring(why)) end
    local function armed_fixture()
        local f=fixture(true)
        f.T.phase="armed";f.T.source_armed=false;f.T.effect_at=nil;f.T.spawn_requested=false
        f.T.ready_since=nil;f.T.ready_ticks=0;f.T.ready_last=nil;f.T.ready_unread=nil
        return f
    end
    case("Admission facts carry only finite vertical speed",function()
        local f=fixture(true)
        local function lookup(path)
            local value=f.R
            for part in path:gmatch("[^.]+") do value=value and value[part] end
            return value
        end
        local function call(_,fn,...) return table.pack(pcall(fn,...)) end
        for _,row in {{3.4,3.4},{-4.2,-4.2},{0,0},{math.huge,nil},{-math.huge,nil},{0/0,nil},{"3",nil}} do
            f.vertical=row[1]
            local facts=Admission.facts(call,lookup)
            check(facts and facts.vertical==row[2],"finite signed speed kept and unread speed omitted")
        end
        f.vertical=nil
        check(Admission.facts(call,lookup).vertical==nil,"absent reading stays absent")
    end)
    case("level rider arms after 200 ms and ten later ticks",function()
        local f=armed_fixture()
        for _=1,10 do f.tick(20) end
        check(not f.T.source_armed and f.source_arms==nil,"nine later ticks and 180 ms cannot arm")
        f.tick(20)
        check(f.T.source_armed and f.source_arms==1 and f.now-f.T.ready_since==200,"200 ms and ten ticks arm once")
        local g=armed_fixture();g.tick(20);g.now+=200;g.tick(20)
        check(not g.T.source_armed and g.T.ready_ticks==1,"elapsed time alone cannot replace ten ticks")
    end)
    case("both signed level bounds arm and just below the bound resets",function()
        for _,v in {.1,-.1} do
            local f=armed_fixture();f.vertical=v
            for _=1,10 do f.tick(20) end
            check(not f.T.source_armed,"ten ticks at the exact bound do not arm before 200 ms")
            f.tick(20)
            check(f.T.source_armed and f.now-f.T.ready_since==200,"exact level bound arms at 200 ms: "..v)
        end
        local f=armed_fixture()
        for _=1,5 do f.tick(20) end
        f.vertical=-.11;f.tick(20)
        check(f.T.ready_since==nil and not f.T.source_armed,"falling just past the bound clears the run")
    end)
    case("continuous nonlevel readiness uses a bounded unread dwell",function()
        for _,v in {.5,-.5} do
            local f=armed_fixture();f.vertical=v
            for _=1,100 do f.tick(20) end
            check(not f.T.source_armed and f.T.ready_level_wait_ms==2000 and f.T.ready_unread==true,
                "2000 ms of nonlevel ticks reaches the fallback but does not arm")
            for _=1,29 do f.tick(20) end
            check(not f.T.source_armed,"nonlevel fallback needs all 600 ms")
            f.tick(20)
            check(f.T.source_armed and f.source_arms==1 and f.now-f.T.ready_since==600,
                "nonlevel fallback arms at 600 ms and ten later ticks")
        end
    end)
    case("one jump stays below the nonlevel budget",function()
        local f=armed_fixture();f.vertical=.5
        for _=1,87 do f.tick(10) end
        f.vertical=0
        for _=1,10 do f.tick(20) end
        check(not f.T.source_armed and f.T.ready_level_wait_ms==1070,"a 0.87 s jump still needs a full level run")
        f.tick(20)
        check(f.T.source_armed and f.now-f.T.ready_since==200,"landing arms after 200 ms and ten later ticks")
    end)
    case("one level tick does not reset accumulated nonlevel time",function()
        local f=armed_fixture();f.vertical=.5
        for _=1,50 do f.tick(20) end
        f.vertical=0;f.tick(20)
        f.vertical=-.5
        for _=1,50 do f.tick(20) end
        check(f.T.ready_level_wait_ms==2020 and not f.T.source_armed,
            "separated nonlevel intervals share the same Mount budget")
        for _=1,29 do f.tick(20) end
        check(f.T.source_armed and f.now-f.T.ready_since==600,"the shared budget then uses the unread dwell")
    end)
    case("sparse nonlevel readings cannot hold the level rule past about 2.7 s",function()
        local f=armed_fixture()
        for i=1,100 do f.vertical=i%14==1 and .5 or 0;f.tick(16) end
        check(not f.T.source_armed,"sparse readings still need the budget and unread dwell")
        for i=101,169 do f.vertical=i%14==1 and .5 or 0;f.tick(16) end
        check(f.T.source_armed and f.now-f.T.arm_at<=2704,"sparse nonlevel ticks arm by about 2.7 s of ready time")
    end)
    case("only ready ticks fill the level wait budget",function()
        local f=armed_fixture();f.vertical=.5;f.menu=true
        for _=1,100 do f.tick(20) end
        check(not f.T.source_armed and (f.T.ready_level_wait_ms or 0)==0,"menu-open ticks add nothing")
        f.menu=false
        for _=1,99 do f.tick(20) end
        check(not f.T.source_armed and f.T.ready_level_wait_ms==1980,"1980 ms of ready ticks is below budget")
        for _=1,30 do f.tick(20) end
        check(not f.T.source_armed,"580 ms after reaching the budget is not enough")
        f.tick(20)
        check(f.T.source_armed and f.now-f.T.ready_since==600,"only ready time reaches budget and unread dwell")
    end)
    case("ticks that are not ready add nothing once the budget has started",function()
        local f=armed_fixture();f.vertical=.5
        f.tick(20)
        f.menu=true
        for _=1,250 do f.tick(20) end
        check(not f.T.source_armed and f.T.ready_level_wait_ms==20,"a menu opened after the first nonlevel tick adds nothing")
        f.menu=false
        for _=1,98 do f.tick(20) end
        check(not f.T.source_armed and f.T.ready_level_wait_ms==1980,"only ready time counts toward the budget")
    end)
    case("level ready time before the first nonlevel tick is not budget",function()
        local f=armed_fixture()
        for _=1,9 do f.tick(20) end
        check(not f.T.source_armed and f.T.ready_level_wait_ms==nil,"level ticks start no budget")
        f.vertical=.5
        for _=1,100 do f.tick(20) end
        check(not f.T.source_armed and f.T.ready_level_wait_ms==2000,"the budget starts at the first nonlevel tick")
    end)
    -- After the budget a rider who is not level arms on the old 600 ms dwell, and a ready run that is broken
    -- starts that dwell again, as every run did before the level rule.
    case("a ready run broken after the level budget needs the unread dwell again",function()
        local f=armed_fixture();f.vertical=.5
        for _=1,101 do f.tick(20) end
        for _=1,10 do
            for _=1,25 do f.tick(20) end
            f.menu=true;f.tick(20);f.menu=false
        end
        check(not f.T.source_armed,"breaks less than 600 ms apart keep a nonlevel rider unarmed after the budget")
        for _=1,31 do f.tick(20) end
        check(f.T.source_armed and f.now-f.T.ready_since==600,"an unbroken 600 ms then arms")
    end)
    case("on-foot jump speed pauses the armed dwell in both directions",function()
        local f=armed_fixture()
        for _=1,25 do f.vertical=3.4;f.tick(20) end
        for _=1,25 do f.vertical=-4.2;f.tick(20) end
        check(not f.T.source_armed and f.T.ready_since==nil,"grounded jump never arms while rising or falling")
        f.vertical=0
        for _=1,10 do f.tick(20) end
        check(not f.T.source_armed,"level recovery still needs the whole dwell")
        f.tick(20)
        check(f.T.source_armed and f.source_arms==1 and f.now-f.T.ready_since==200,"first level tick starts a new dwell")
    end)
    case("one vertical spike restarts a level armed run",function()
        local f=armed_fixture()
        for _=1,5 do f.tick(20) end
        f.vertical=.11;f.tick(20)
        check(f.T.ready_since==nil and not f.T.source_armed,"speed beyond the bound clears the run")
        f.vertical=0
        for _=1,10 do f.tick(20) end
        check(not f.T.source_armed,"earlier level ticks cannot finish the restarted run")
        f.tick(20)
        check(f.T.source_armed and f.now-f.T.ready_since==200,"new level run takes its own 200 ms")
    end)
    case("unread or mixed vertical readings keep the 600 ms dwell",function()
        for _,mixed in {false,true} do
            local f=armed_fixture()
            if not mixed then f.vertical=nil end
            for i=1,11 do
                if mixed and i==6 then f.vertical=nil end
                f.tick(20)
                if mixed and i==6 then f.vertical=0 end
            end
            check(not f.T.source_armed and f.T.ready_unread==true,"one unread tick blocks the 200 ms arm")
            for _=1,19 do f.tick(20) end
            check(not f.T.source_armed,"600 ms has not elapsed yet")
            f.tick(20)
            check(f.T.source_armed and f.source_arms==1 and f.now-f.T.ready_since==600,"unread run arms at 600 ms")
        end
    end)
    case("cleanup-owned reserve refusal reports its reason without publishing",function()
        local function refused(result,expected)
            local f=fixture(true)
            local reserve,publish,stop,ack,release=f.P.reserve_follow,f.P.publish_follow,f.P.stop_follow,f.P.acknowledge_follow,f.P.release
            local reserves,publishes,reads,releases=0,0,0,0
            local order={}
            function f.P.reserve_follow(body,attachment)
                reserves+=1;order[#order+1]="reserve"
                reserve(body,attachment)
                local values=result(f.follow)
                return table.unpack(values,1,values.n)
            end
            function f.P.publish_follow(handle) publishes+=1;return publish(handle) end
            function f.P.stop_follow(handle) order[#order+1]="stop";return stop(handle) end
            function f.P.read_follow(handle)
                check(handle==f.follow,"cleanup reads only the exact returned handle")
                reads+=1;order[#order+1]="read"
                return {phase="abandoned",reason="motion_owned",park_reason="unavailable",sequence="7",
                    final_revision="0",final_native_epoch="0",returned_revision="0",pending={},in_flight=0,
                    claim_known=false,orphaned=false,park_observed=false,native_retirement_known=false,terminal=true}
            end
            function f.P.acknowledge_follow(handle) order[#order+1]="ack";return ack(handle) end
            function f.P.release(body) releases+=1;order[#order+1]="release";return release(body) end
            local out=f.core:step(16)
            check(out.stop_latched and out.stop_reason==expected,"the strict reserve result is labeled accurately")
            check(reserves==1 and publishes==0 and not f.published and not out.publish_attempted and not out.published_seen,
                "a returned cleanup handle never authorizes publication")
            check(f.stops==1 and reads==1 and f.acks==1 and releases==1,
                "the exact returned handle is stopped, read, acknowledged and its unpublished body released once")
            check(table.concat(order,",")=="reserve,stop,read,ack,release","cleanup stops before receipt, ACK and ordinary release")
            check(out.phase=="done" and out.bike_cleanup_complete and not out.cleanup_unknown and not out.reserve_unknown and not out.reserve_refused
                and not out.bike_authority and out.terminal_receipt.reason=="motion_owned",
                "the native refusal is preserved without inventing authority or leaving cleanup unknown")
            f.tick()
            check(reserves==1 and publishes==0 and f.stops==1 and reads==1 and f.acks==1 and releases==1,
                "later ticks neither retry the reservation nor repeat cleanup")
        end
        for _,why in {"motion_owned","busy","unsupported_state","expired"} do
            refused(function(handle)return table.pack(handle,why)end,"follow reserve refused: "..why.."; cleanup still required")
        end
        for _,results in {
            function(handle)return table.pack(handle,"none")end,
            function(handle)return table.pack(handle,"unknown_native_reason")end,
            function(handle)return table.pack(handle,false)end,
            function(handle)return table.pack(handle)end,
            function(handle)return table.pack(handle,nil,"extra")end,
            function(handle)return table.pack(handle,"motion_owned","extra")end,
        } do
            refused(results,"partial or malformed follow reserve; never publish")
        end
    end)
    case("session report is explicit and legacy reports remain exact",function()
        local f=fixture(true);f.start();local row=f.P.read_follow_lease(f.follow)
        local until_ms,_,verdict=f.Core.lease_from_report(Identity,f.T.lease_until,"0",row,f.now,"7",true,true)
        check(until_ms==f.T.lease_until and verdict=="refined","new13-field session DTO is admitted")
        _,_,verdict=f.Core.lease_from_report(Identity,f.T.lease_until,"0",row,f.now,"7",true)
        check(verdict=="ignored","default validator refuses the extra session field")
        f.legacy_row=true;row=f.P.read_follow_lease(f.follow)
        _,_,verdict=f.Core.lease_from_report(Identity,f.T.lease_until,"0",row,f.now,"7",true,true)
        check(verdict=="ignored","opt-in cannot adopt an ordinary finite-lifetime DTO")
        _,_,verdict=f.Core.lease_from_report(Identity,f.T.lease_until,"0",row,f.now,"7",true)
        check(verdict=="refined","new13-field false renewable DTO remains valid")
        row.session_renewable=nil
        _,_,verdict=f.Core.lease_from_report(Identity,f.T.lease_until,"0",row,f.now,"7",true)
        check(verdict=="refined","old12-field renewable DTO remains valid")
        for _,value in {true,0,"false"} do
            row.session_renewable=value
            _,_,verdict=f.Core.lease_from_report(Identity,f.T.lease_until,"0",row,f.now,"7",true)
            check(verdict=="ignored","legacy mode refuses session true and nonboolean forgery")
        end
        row.session_renewable=false;row.extra=true
        _,_,verdict=f.Core.lease_from_report(Identity,f.T.lease_until,"0",row,f.now,"7",true)
        check(verdict=="ignored","legacy optional field never admits unrelated keys")
        row.extra=nil;row.renewable=false;row.lifetime_ms=3000;row.lifetime_remaining_ms=row.remaining_ms
        _,_,verdict=f.Core.lease_from_report(Identity,f.T.lease_until,"0",row,f.now,"7",false)
        check(verdict=="refined","new13-field false fixed DTO keeps the old finite lifetime")
    end)
    case("session renewal preserves initial base and strict maximum",function()
        local f=fixture(true)
        local packed=function(...)return table.pack(true,...)end
        local until_ms,verdict=f.Core.renewal_outcome(4000,1200,packed(true,2800),true)
        check(until_ms==4000 and verdict=="renewed","first native3s seed is never shortened")
        for _,remaining in {0,3001,500.5,math.huge} do
            local u,v=f.Core.renewal_outcome(4000,1200,packed(true,remaining),true)
            check(u==4000 and v=="wait","bad session remaining extends nothing")
        end
        until_ms,verdict=f.Core.renewal_outcome(4000,1200,packed(true,120000))
        check(until_ms==121200 and verdict=="renewed","legacy120s result bound is unchanged")
        check(f.Core.lease_live(130000,1000,131000,true) and not f.Core.lease_live(130000,1000,131000),
            "only explicit session policy crosses the old absolute ride bound")
    end)
    case("actual Core follows beyond120s with fresh DTO and body proof",function()
        local f=fixture(true);f.start();local out
        for _=1,626 do out=f.tick() end
        check(f.now-f.published_at>120000 and out.phase=="following" and not out.stop_latched,"no60s/65s/120s session ceiling")
        check(f.attachment.lifetime=="session_renewable" and out.session_renewable and out.ride_window_ms==0,"explicit mode is visible")
        check(f.accepted>500 and f.probes>600 and f.authorizes>600,"renewals use fresh epochs and original subordinate owner guards")
        check(out.lease_until_ms>f.now+150 and out.source.cleanup_pending==false,"only a live short native lease sustains authority")
        check(f.core:request_stop("explicit session stop"),"ordinary stop still accepted")
        out=f.tick()
        check(out.phase=="done" and out.bike_cleanup_complete and not out.cleanup_unknown,"same original cleanup conjunction finishes")
        check(f.stops==1 and f.acks==1 and f.source_stops>=1,"same Follow stop/terminal ACK and Source stop")
        check(not f.core:request_mount(0),"continuous following does not rearm a consumed Core")
    end)
    case("default Core still stops at60s",function()
        local f=fixture(false);f.start();local out
        for _=1,300 do out=f.tick() end
        check(out.stop_latched and out.stop_reason=="ride window or Follow lease ended","default ride window unchanged")
        check(f.attachment.lifetime=="renewable" and out.session_renewable==nil and out.ride_window_ms==60000,"default DTO/admission shape unchanged")
    end)
    case("removing renewal cannot sustain a session",function()
        local f=fixture(true);f.start();f.tick();local last=f.T.lease_until
        f.P.renew_follow=nil
        local out
        for _=1,20 do out=f.tick() end
        check(out.stop_latched and out.stop_reason:find("lease",1,true)~=nil,"missing renewal runs down the original lease")
        check(f.T.lease_until==last and out.phase=="done","no source report or option renews authority")
    end)
    case("missing or malformed session DTO stops before renewal",function()
        for _,mutate in {
            function(r)r.session_renewable=false end,
            function(r)r.lifetime_ms=120000 end,
            function(r)r.lifetime_remaining_ms=1 end,
            function(r)r.remaining_ms=3001 end,
            function(r)r.extra=true end,
        } do
            local f=fixture(true);f.start();f.mutate_row=mutate
            local out=f.tick()
            check(out.stop_latched and f.renews==0 and f.body_reads==0,"a malformed session proof cannot reach body/renewal")
        end
        local f=fixture(true);f.start();f.P.read_follow_lease=nil
        check(f.tick().stop_latched and f.renews==0,"session report availability is mandatory")
    end)
    case("menu and context loss still stop and clean",function()
        for _,gate in {
            {name="menu",change=function(f)f.menu=true end,why="ride menu/input gate lost"},
            {name="level",change=function(f)f.level="another" end,why="fresh sampled upright/focus/context/fall readiness lost"},
            {name="focus",change=function(f)f.focused=false end,why="fresh sampled upright/focus/context/fall readiness lost"},
        } do
            local f=fixture(true);f.start();f.tick()
            local reads,renews,probes=f.body_reads,f.renews,f.probes
            gate.change(f);local out=f.tick()
            check(out.stop_latched and out.stop_reason==gate.why and f.stops==1,gate.name.." readiness guard stops immediately")
            check(f.body_reads==reads and f.renews==renews and f.probes==probes,gate.name.." refuses before any ride work")
            check(out.phase=="done" and out.bike_cleanup_complete and not out.cleanup_unknown
                and out.force_cleanup_clear and f.acks==1 and f.source_stops>=1,gate.name.." finishes original cleanup conjunction")
            check(out.pose.stopped and out.pose.nil_accepted and out.board.state=="restored",gate.name.." releases pose and restores board")
        end
        local f=fixture(true);f.start();f.tick()
        local reads,renews,probes=f.body_reads,f.renews,f.probes
        f.context="14";local out=f.tick();local stopped_at=f.T.stop_at
        check(out.stop_latched and out.stop_reason=="current Core Source/Follow/body/epoch force guard refused"
            and f.stops==1,"selected context change stops at the original bound owner guard")
        check(f.body_reads==reads+1 and f.renews==renews and f.probes==probes,
            "changed context refuses SDK query; body "..f.body_reads.."/"..reads..", renew "..f.renews.."/"..renews..", query "..f.probes.."/"..probes)
        check(f.T.lease_until==f.published_at+3000,"context tick does not shorten or unnecessarily renew the original3s base")
        -- This guard runs after this tick's Follow read. Preserve Core's50ms
        -- cleanup poll interval: stop now, then observe the park and ACK later.
        check(out.phase=="stopping" and out.cleanup_pending and not out.bike_cleanup_complete
            and not out.cleanup_unknown and f.acks==0 and f.T.follow==f.follow,"no same-tick terminal receipt or ACK is fabricated")
        reads,renews=f.body_reads,f.renews
        out=f.tick(49)
        check(out.phase=="stopping" and f.acks==0 and not out.bike_cleanup_complete,"cleanup receipt poll remains throttled before50ms")
        out=f.tick(1)
        check(out.phase=="done" and out.bike_cleanup_complete and not out.cleanup_unknown
            and out.force_cleanup_clear and f.stops==1 and f.acks==1 and f.source_stops>=1,"first permitted50ms poll completes original cleanup")
        check(f.T.stop_at==stopped_at and f.now-stopped_at==50 and not f.T.cleanup_expired,"cleanup keeps its original stop time and20s watchdog")
        check(f.body_reads==reads and f.renews==renews and f.probes==probes,"stopped cleanup never reads, renews or queries another ride sample")
        check(out.pose.stopped and out.pose.nil_accepted and out.board.state=="restored","context stop releases pose and restores board")
    end)
    case("a knock-down mid-ride is its own stop, and every other readiness loss keeps its text",function()
        -- The user's beta sessions of 2026-11-02 and 2026-11-04: the game bailed the hidden on-foot rider mid-ride and
        -- the ride ended as 'readiness lost', which Entry cannot tell from an alt-tab.
        for _,knock in {
            {name="ragdoll",change=function(f)f.ragdoll=true end},
            {name="fallen state",change=function(f)f.state=300 end},
            {name="on the board",change=function(f)f.state=100 end},
            {name="wipeout",change=function(f)f.wipeouts=1 end},
        } do
            local f=fixture(true);f.start();f.tick()
            knock.change(f);local out=f.tick()
            check(out.stop_latched and out.stop_reason=="rider was knocked down" and f.stops==1,
                knock.name.." mid-ride is a knock-down: "..tostring(out.stop_reason))
            check(out.readiness.state==(f.state or 504) and out.readiness.ragdoll==(f.ragdoll==true)
                and out.readiness.wipeouts==(f.wipeouts or 0),knock.name.." leaves the facts that failed in readiness")
            check(out.phase=="done" and out.bike_cleanup_complete and not out.cleanup_unknown and f.acks==1,
                knock.name.." finishes the same cleanup")
        end
        -- A rider down while the game is out of front, in another level, being moved, or with no skater to read is
        -- not called a knock-down: it is the readiness text the tests above pin.
        for _,other in {
            {name="focus",change=function(f)f.ragdoll=true;f.focused=false end},
            {name="level",change=function(f)f.ragdoll=true;f.level="another" end},
            {name="teleport",change=function(f)f.ragdoll=true;f.teleport=true end},
            {name="no skater",change=function(f)f.state=0;f.skater=false end},
            {name="watch unreadable",change=function(f)f.state=0;f.valid=false end},
        } do
            local f=fixture(true);f.start();f.tick()
            other.change(f);local out=f.tick()
            check(out.stop_latched and out.stop_reason=="fresh sampled upright/focus/context/fall readiness lost",
                other.name.." keeps the readiness text: "..tostring(out.stop_reason))
        end
        -- Before the ride follows, the same reading is not a knock-down either.
        local g=fixture(true);g.ragdoll=true
        local out=g.core:step(16)
        check(out.stop_latched and out.stop_reason=="fresh sampled upright/focus/context/fall readiness lost",
            "a stop before following is never a knock-down: "..tostring(out.stop_reason))
    end)
    case("missing body epoch cannot bypass owner proof",function()
        local f=fixture(true);f.start();f.tick();f.omit_epoch=true
        local out=f.tick()
        check(out.stop_latched and f.stops==1,"same-read body epoch still required after opt-in")
    end)
    case("startup60s and pre-follow effect65s remain",function()
        local f=fixture(true)
        f.T.phase="armed";f.T.source_armed=false;f.T.arm_at=f.now-60000;f.menu=true
        local out=f.tick()
        check(out.stop_reason=="mount intent expired before acquisition","startup60s never becomes renewable")
        local g=fixture(true)
        g.T.phase="capturing";g.T.effect_at=g.now-65000
        out=g.tick()
        check(out.stop_reason=="total effect watchdog expired","only successful following can omit65s absolute stop")
    end)
    case("stalled ticks and original20s cleanup remain",function()
        local f=fixture(true);f.start()
        check(f.tick(251).stop_reason=="invalid, stalled or reversed wall tick","250ms tick cap unchanged")
        local g=fixture(true,{park=false});g.start();g.tick();g.core:request_stop("retained park")
        local stop=g.T.stop_at
        g.now=stop+20000;g.tick_renews=0
        local out=g.core:step(16)
        check(g.T.cleanup_expired and out.phase=="retained_unknown" and not out.bike_cleanup_complete,"20s retains unresolved native duty")
        check(g.acks==0 and g.T.stop_at==stop,"no fabricated terminal ACK or cleanup reset")
    end)
    case("parked presentation waits for the matched native park and Follow ACK",function()
        local writes=0
        local f
        local parked={leave=function(_,sample,pose,world)
            check(f.T.completed_ack==true and f.T.follow==nil and f.acks==1,"no entity lifetime changes before Follow ACK")
            check(sample.position==vector.create(0,1,0) and world=="constructed","parked model uses the last measured world position")
            writes+=1
            return true
        end}
        f=fixture(true,{park=false,parked_bike=parked});f.start();f.tick()
        check(writes==0,"following never publishes a parked duplicate")
        f.core:request_stop("rider was knocked down");f.tick()
        check(writes==0 and f.acks==0,"an unresolved native park leaves presentation untouched")
        f.park=true
        local out=f.tick()
        check(writes==1 and out.bike_cleanup_complete and out.phase=="done","confirmed cleanup parks one visual bike")
        f.tick();f.core:request_stop("same stopped ride");f.tick()
        check(writes==1,"later cleanup polls and repeated Stop never duplicate the parked bike")
    end)
    case("Main remains closed, finite and inert by default",function()
        local options_seen,menu,notes
        notes={}
        local object={step=function()end,unload=function()end,mount=function()error("draw never mounts")end,
            return_to_skateboard=function()error("draw never returns")end,cancel=function()error("draw never cancels")end,
            status=function()return{phase="idle",admitted=false,detail="closed",attempts_used=0,attempt_limit=2,
                terrain_refusal_count=0,terrain_refusal_limit=8,cleanup_pending=false,cleanup_unknown=false}end}
        local Runtime,Survey={},{}
        local modules={["./bike_runtime"]=Runtime,["./mount_surface"]=Survey,["./parked_bike"]=require("./parked_bike"),
            ["./y_button"]=require("./y_button"),["./score_line"]=require("./score_line"),["./tick_cost"]=require("./tick_cost"),
            ["./bmx_playable_entry"]={new=function(_,r,s,opts)
                check(r==Runtime and s==Survey,"same Main dependencies")
                options_seen=opts;return object
            end}}
        local binds={bmx_return="F8",bmx_recover="F9",bmx_recover_pad="Pad.LB+Pad.RB+Pad.L3",
            bmx_return_pad="Pad.LB+Pad.RB+Pad.R3",bmx_mount_pad="Pad.LB+Pad.A",bmx_y="Pad.Y"}
        Main({input={bind=function(name,key)
            check(binds[name]==key,"closed Main registers only the six remappable actions")
            binds[name]=nil;return true
        end},on=function()end,menu={page=function(_,fn)menu=fn end}},function(name)return modules[name]end)
        check(next(binds)==nil,"all six bindings registered exactly once")
        local ui={warn=function()end,info=function()end,button=function()return false end,toggle=function(_,_,_,on)return on end,
            note=function(_,text)notes[#notes+1]=text end}
        menu(ui)
        check(options_seen.admitted==false and options_seen.session_renewable==false
            and options_seen.experimental_two_cycle==true,"no source admission or continuous activation")
    end)
    case("Entry forwards only a boolean opt-in without admission",function()
        for _,value in {{},{value=false},{value=true},{value="true"},{value=1}} do
            local captured,calls=nil,0
            local Runtime={}
            function Runtime.new_experimental_two_cycle(_,opts)
                captured=opts;calls+=1;return {}
            end
            local entry=Entry.new({storage={keys=function()return {} end}},Runtime,{},
                {admitted=false,slot=0,experimental_two_cycle=true,session_renewable=value.value})
            local state=entry:status()
            check(calls==1 and captured.qualification_only==true and type(captured.session_renewable)=="boolean",
                "one inert constructor receives boolean options")
            check(captured.session_renewable==(value.value==true) and state.admitted==false and state.attempt_limit==8
                and state.body_reuse==nil,"only explicit true selects session; no option admits source or lifts the cap before a create")
        end
    end)
    case("facade forwards opt-in to first and successor Core only",function()
        local f={now=1000,state=504,seen={},count=0,done504=true}
        local Admission={}
        function Admission.snapshot(t)return{phase=t.phase,stock_toggle_blocked=false}end
        function Admission.ready(o)return o and o.grounded and o.upright_stock end
        function Admission.matches(a,b)return a.state==b.state and a.level==b.level end
        function Admission.bind(t)
            return {marker_clear=function()return true end,persist=function()return true end,available=function()return true end,
                clock=function()f.now+=16;t.now=f.now;return f.now end,
                facts=function()return{state=f.state,grounded=true,upright_stock=true,level="constructed",wipeouts=0}end}
        end
        local Core={}
        local function make(t,opts)
            f.seen[#f.seen+1]=copy(opts);f.count+=1
            local o={}
            function o:status()return{phase=t.phase,stock_toggle_blocked=false,bike_cleanup_complete=true,cleanup_unknown=false}end
            function o:prepare_backend()return true end
            function o:request_mount()t.phase="following";return true end
            function o:request_stock_toggle()return true end
            function o:request_stop()return true end
            function o:step()return self:status()end
            function o:unload()return self:status()end
            return o
        end
        function Core.new(_,opts,t)return make(t,opts)end
        function Core.experimental_two_cycle_owner()
            local owner={}
            function owner:first(_,opts,t)f.old=t;return make(t,opts)end
            function owner:can_archive_return()return true end
            function owner:archive_return()return true end
            function owner:ready()return true end
            function owner:abort_preparation()end
            function owner:successor(_,opts,t)return make(t,opts)end
            return owner
        end
        local Runtime=BuildFacade(function(name)
            if name=="./bike_admission"then return Admission elseif name=="./bike_runtime_core"then return Core end
            return {}
        end)
        local manager=assert(Runtime.new_experimental_two_cycle({}, {qualification_only=true,session_renewable=true}))
        check(manager:request_mount(0),"first facade request")
        for _=1,80 do manager:step(16)end
        check(f.count==1 and f.seen[1].session_renewable==true,"explicit option reaches first Core")
        f.old.phase="done";f.old.bike_cleanup_complete=true;f.state=100
        check(manager:prepare_next_mount(0),"unchanged second preparation")
        f.state=504
        check(manager:request_mount(0),"second facade request")
        for _=1,80 do manager:step(16)end
        check(f.count==2 and f.seen[2].session_renewable==true,"same opt-in reaches only the bounded successor")
        check(not manager:request_mount(0) and f.count==2,"two-attempt policy remains")
    end)
    case("Return captures a new live qualified ray and measured root height before park",function()
        local f=fixture(true);f.start()
        function f.R.skater.teleport() error("Core must not teleport before cleanup") end
        local reads=f.body_reads
        function f.P.read(body)
            check(body==f.body,"Return reads the same still-owned live body")
            f.body_reads+=1;f.epoch=newproxy()
            return {serial=tostring(f.body_reads+1),epoch=f.epoch,time=f.now/1000,seconds=1/60,
                position=vector.create(55,6,80),rotation={0,0,0,1},velocity=vector.create(0,0,0),
                angular_velocity=vector.create(0,0,0),mass=106,inertia=vector.create(26,32,10)}
        end
        function f.P.probe_batch(body,epoch,rays,options)
            check(body==f.body and epoch==f.epoch and #rays==4,"floor and three existing rider crossings use the NEW body epoch")
            check(options.require_contact and options.query_preset=="camera" and options.require_named_actor_categories_absent
                and options.exclude_local_actor==nil,"existing qualified lane retained without fabricated actor exclusion")
            local a,b=rays[1].from,rays[1].to
            local fraction=(a.y-5)/(a.y-b.y)
            return {status="available",epoch=epoch,native_casts=4,budget_exhausted=false,
                owned_bodies_excluded=true,local_actor_excluded=false,requested_query_preset="camera",named_actor_categories_absent=true,
                rays={{status="hit",position=vector.create(a.x,5,a.z),fraction=fraction,
                    normal_available=true,surface_velocity_available=true,motion="measured",normal=vector.create(0,1,0),surface_velocity=vector.create(0,0,0)},
                    {status="clear"},{status="clear"},{status="clear"}}}
        end
        -- This accessor stands for the actual .8m measured at pre-mount spawn,
        -- not a general guessed convention or a final park position.
        f.return_height=.8
        local accepted,plan=f.core:request_return()
        check(accepted and table.isfrozen(plan) and f.body_reads==reads+1,"exactly one new live capture precedes stop")
        check(plan.ground[1]>54 and plan.ground[3]>79 and plan.ground[2]==5 and plan.actor_floor_clearance_m==.8,
            "target uses NEW55m-away body+ground and measured root clearance, never old origin or COM height")
        check(plan.expires_ms-plan.stop_ms==20000 and f.stops==1,"normal Follow stop and original20s cleanup deadline preserved")
        check(not f.core:request_return() or f.body_reads==reads+1,"stopped Return does not recapture or replay a body query")
    end)
    -- The complete public Core wrapper drives the actual Poser and Visual maths here. Source, Ride,
    -- physics samples, board operations and skater.pose acceptance remain constructed SDK boundaries.
    local function pose_fixture()
        local f=fixture(true,{real_pose=true})
        f.presentation_pose=V.neutral();f.presentation_pose.crank_phase=.4;f.presentation_pose.steer=.1
        f.start()
        local out
        for _=1,7 do out=f.tick(50) end
        check(out.phase=="following" and out.pose.state=="mounted" and out.pose.weight==1,
            "actual Poser completes its existing mount blend in the full Core path")
        check(f.board_drops==1 and not f.board_restores,"mount still hides the board once")
        return f,out
    end
    local function aligned_pose(f,out)
        check(out.phase=="following" and not out.stop_latched and out.pose.issue==nil and f.last_weight==1,
            "a current full-weight request stays on the existing following path")
        check(f.visual_sample==f.sample and G.blueprints[8]=="reskate/bmx/right_pedal",
            "Core's visual boundary uses this same measured sample and the actual right-pedal geometry")
        local matrix=f.visual_matrices[8]
        local face=MP.CONTACTS.pedal_face.right
        local at={matrix[1]*face[1]+matrix[5]*face[2]+matrix[9]*face[3]+matrix[13],
            matrix[2]*face[1]+matrix[6]*face[2]+matrix[10]*face[3]+matrix[14],
            matrix[3]*face[1]+matrix[7]*face[2]+matrix[11]*face[3]+matrix[15]}
        local normal=assert(M.unit({matrix[5],matrix[6],matrix[7]}))
        local target=M.add(at,M.mul(normal,MP.CONTACTS.ankle_from_sole))
        local ankle=out.pose.plan.ankles[2]
        check(M.length(M.sub(ankle,target))<2e-6,
            "the actual Poser's right-ankle target meets the current Visual pedal-plane proxy in all three axes")
        check(math.abs(M.dot(M.sub(ankle,at),normal)-MP.CONTACTS.ankle_from_sole)<2e-6,
            "the requested ankle-to-pedal plane distance keeps the existing sole offset")
        check(f.last_pose[10].place.relative_to=="world" and f.last_pose[10].place.position==nil,
            "the right foot still requests a world rotation without a new foot position override")
        return ankle
    end
    case("public Core aligns current translations through a constructed descent and landing presentation",function()
        local f=pose_fixture()
        for _,height in ipairs({1.06,1,1.12,.98}) do
            f.body_position=vector.create(.06,height,.12)
            local out=f.tick(17)
            aligned_pose(f,out)
        end
        -- A missed native read and a landing's current pitch/lift/shift still use the actual current body.
        -- These supplied frames do not run the contact or landing producer and are not native landings.
        f.native_time=f.sample.time+4/60;f.body_position=vector.create(.12,.94,.18)
        f.presentation_pose.movement_bike_pitch=.06
        f.presentation_pose.movement_bike_lift=.02;f.presentation_pose.movement_bike_shift=-.01
        aligned_pose(f,f.tick(67))
        f.native_time=nil;f.body_position=vector.create(.15,.96,.21)
        f.presentation_pose=V.neutral();f.presentation_pose.crank_phase=.8;f.presentation_pose.steer=-.12
        aligned_pose(f,f.tick(17))
        check(f.board_drops==1,"fresh frames never remount or hide the board again")
    end)
    case("public Core keeps measured body rotation and current turning articulation",function()
        local f=pose_fixture()
        for _,direction in ipairs({-1,1}) do
            f.body_rotation=M.normalized({math.sin(math.rad(18)/2),direction*math.sin(math.rad(22)/2),
                direction*math.sin(math.rad(7)/2),math.cos(math.rad(18)/2)})
            local a=V.neutral();a.crank_phase=direction==1 and 1 or .6;a.steer=direction*.3
            a.movement_bike_pitch=.1;a.movement_bike_lift=.03;a.movement_bike_shift=-.02
            f.presentation_pose=a
            local out=f.tick(17)
            aligned_pose(f,out)
            local expected,why=MP.compose({bike={center_of_mass=f.sample.position,rotation=f.sample.rotation},
                articulation={crank_phase=a.crank_phase,steer=a.steer,movement_bike_pitch=a.movement_bike_pitch,
                    movement_bike_lift=a.movement_bike_lift,movement_bike_shift=a.movement_bike_shift}})
            check(expected~=nil,"actual MP.compose accepts the same supplied current body and articulation: "..tostring(why))
            for side=1,2 do
                check(M.length(M.sub(out.pose.plan.wrists[side],expected.targets.wrists[side]))<2e-6,
                    "the current turn keeps each wrist on the actual current mounted-pose target")
            end
            local q,want=f.last_pose[10].place.rotation,expected.pose[10].place.rotation
            local dot=0;for i=1,4 do dot+=q[i]*want[i] end
            check(math.abs(1-math.abs(dot))<1e-10,"the requested right-foot world turn uses current measured rotation")
        end
    end)
    case("public current-frame pose preserves stop and unload release lifecycle",function()
        for _,action in ipairs({"stop","unload"}) do
            local f=pose_fixture()
            f.body_position=vector.create(.06,1.06,.06);aligned_pose(f,f.tick(17))
            local out
            if action=="stop" then
                check(f.core:request_stop("current pose cleanup"),"ordinary explicit stop is still accepted")
                out=f.tick(200)
                check(out.phase=="done" and out.bike_cleanup_complete and not out.cleanup_unknown and f.acks==1,
                    "the existing terminal Follow receipt and ACK complete the constructed stop")
            else out=f.core:unload() end
            check(out.pose.stopped and out.pose.nil_accepted and f.pose_clears==1,
                action.." ends the held actual Poser request exactly once")
            check(out.board.state=="restored" and f.board_drops==1 and f.board_restores==1,
                action.." retains the existing one-time board restore")
            check(f.stops==1 and f.source_stops>=1,action.." still stops the original Follow and input Source")
            local sends,reads=f.pose_sends,f.body_reads
            f.core:unload();f.core:unload();f.tick(50)
            check(f.pose_clears==1 and f.board_restores==1 and f.pose_sends==sends and f.body_reads==reads,
                "repeated teardown cannot resend, reread, remount or clear the pose twice")
        end
    end)
    case("actual Core keeps seven floor queries only for its two explicit wheel-support surfaces",function()
        for _,row in ipairs({
            {grade={surface="wheel_support_v2"},limit=7},
            {grade={surface="long_platform_support_v3"},limit=7},
            {grade={surface="unknown_support"},limit=3},
            {grade={},limit=3},
            {limit=1},
        }) do
            local f=fixture(true,{floor_spawn=true})
            -- Constructed internal state tests the defensive budget, not grade admission.
            -- Actual Spawn's strict packet tests independently prove v3 admission.
            f.T.spawn_grade=row.grade
            local from,to=vector.create(0,1,0),vector.create(0,-1,0)
            for _=1,row.limit do
                local ok,hit=pcall(f.spawn_api.world.raycast,from,to)
                check(ok and typeof(hit)=="vector","recognized floor budget permits this actual proxy query")
            end
            check(f.floor_queries==row.limit,"proxy forwards exactly its selected bounded query count")
            local ok=pcall(f.spawn_api.world.raycast,from,to)
            check(not ok and f.floor_queries==row.limit,"the next query is refused before reaching the SDK-shaped callback")
        end
    end)
    case("the SDK's inbox limits reach Ride as its force api's, unread by Core, and only on a runtime that has them",function()
        -- Ride reads them once to learn whether the inbox holds a second command (ride_runtime.lua inbox_depth).
        local f=fixture(true)
        f.start();f.tick()
        check(type(f.ride_api)=="table" and type(f.ride_api.submit)=="function" and f.ride_api.limits==nil,
            "a runtime with no limits gives Ride none: "..type(f.ride_api and f.ride_api.limits))
        local reads,arguments=0,0
        f=fixture(true,{limits=function(...) reads+=1;arguments+=select("#",...);return {pending_commands=2} end})
        f.start();f.tick()
        check(type(f.ride_api.limits)=="function" and reads==0,"Core hands limits to Ride and does not call it itself: "..reads)
        local row=f.ride_api.limits()
        check(type(row)=="table" and row.pending_commands==2 and reads==1 and arguments==0,
            string.format("Ride's call reaches the SDK's limits with no argument: %s, %d reads, %d arguments",tostring(type(row)=="table" and row.pending_commands),reads,arguments))
        check(f.T.counts["ride.limits"]==1,"and is in Core's call ledger once: "..tostring(f.T.counts["ride.limits"]))
        f=fixture(true,{limits=function() error("limits unavailable") end})
        f.start();f.tick()
        check(not pcall(f.ride_api.limits) and not f.tick().stop_latched,"a limits that throws raises to Ride, which takes it for one, and stops nothing")
    end)
    case("the SDK's limits reach Spawn too, for the collision presets, through Core's ledger and only on a runtime that has them",function()
        -- Spawn reads them once a create to learn whether the runtime offers the camera preset (bike_spawn.lua camera_preset).
        local f=fixture(true)
        check(type(f.spawn_api)=="table" and type(f.spawn_api.world.physics.create)=="function"
            and f.spawn_api.world.physics.limits==nil,"a runtime with no limits gives Spawn none")
        local reads,arguments=0,0
        f=fixture(true,{limits=function(...) reads+=1;arguments+=select("#",...);return {pending_commands=2,collision_presets={"world","camera"}} end})
        check(type(f.spawn_api.world.physics.limits)=="function" and reads==0,"Core hands limits to Spawn and does not call it itself: "..reads)
        local row=f.spawn_api.world.physics.limits()
        check(type(row)=="table" and type(row.collision_presets)=="table" and row.collision_presets[2]=="camera"
            and reads==1 and arguments==0,"Spawn's call reaches the SDK's limits with no argument: "..reads..", "..arguments)
        check(f.T.counts["spawn.body.limits"]==1 and f.T.counts["ride.limits"]==nil,
            "and is in Core's call ledger once, under Spawn's name: "..tostring(f.T.counts["spawn.body.limits"]))
        f=fixture(true,{limits=function() error("limits unavailable") end})
        f.start()
        check(not pcall(f.spawn_api.world.physics.limits) and not f.tick().stop_latched,
            "a limits that throws raises to Spawn, which takes it for no preset, and stops nothing")
    end)
    return {cases=cases,assertions=assertions,constructed=true,native_authority=false}
end
return table.freeze(Tests)
